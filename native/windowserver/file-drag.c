// SPDX-License-Identifier: GPL-2.0-only
/* The inner compositor owns the parent surface and its press serial. While the
 * parent runs a drag, pointer events stop. Relay its local drag motions back
 * into Finder, and finish exactly once, locally OR outside the desktop. */
#define _GNU_SOURCE
#include <fcntl.h>
#include <glib.h>
#include <linux/input-event-codes.h>
#include <poll.h>
#include <sys/socket.h>
#include <sys/stat.h>
#include <sys/un.h>
#include <unistd.h>
#include <wayland-client.h>
#include <wlr/backend/wayland.h>
#include <wlr/types/wlr_cursor.h>
#include <wlr/types/wlr_seat.h>
#include "input/cursor.h"
#include "labwc.h"
#include "panes.h"

#define URIS "text/uri-list"
#define PORTAL "application/vnd.portal.filetransfer"
#define REQUEST "/run/pacific/request"
#define EXPORT "/run/clipboard/drag"
#define COPY WL_DATA_DEVICE_MANAGER_DND_ACTION_COPY

struct transfer {
	struct wl_data_source *source;
	bool dropped;
	char names[];
};
static struct {
	struct wl_display *display;
	struct wl_surface *surface;
	struct wl_data_device_manager *manager;
	struct wl_seat *seat;
	struct wl_data_device *device;
	struct wl_data_offer *local;
	struct transfer *active;
	uint32_t press, serial, button;
} hand;

/* Neither a slow recipient nor the document portal can stall the compositor.
 * The host only receives names. In particular, no outside fd crosses the broker. */
static gint sending;
struct delivery {
	int fd;
	char packet[];
};
static gpointer
deliver(gpointer data)
{
	struct delivery *job = data;
	struct sockaddr_un addr = { .sun_family = AF_UNIX, .sun_path = EXPORT };
	int sock = socket(AF_UNIX, SOCK_SEQPACKET | SOCK_CLOEXEC, 0);
	struct timeval timeout = { .tv_sec = 5 };
	if (sock >= 0 && !setsockopt(sock, SOL_SOCKET, SO_RCVTIMEO, &timeout, sizeof timeout)
			&& !connect(sock, (void *)&addr, sizeof addr)
			&& send(sock, job->packet, strlen(job->packet), MSG_NOSIGNAL) > 0) {
		char bytes[65536];
		ssize_t n = recv(sock, bytes, sizeof bytes, 0);
		struct pollfd out = { .fd = job->fd, .events = POLLOUT };
		fcntl(job->fd, F_SETFL, O_NONBLOCK);
		for (ssize_t at = 0; at < n && poll(&out, 1, 2000) > 0;) {
			ssize_t sent = write(job->fd, bytes + at, n - at);
			if (sent <= 0) break;
			at += sent;
		}
	}
	if (sock >= 0) close(sock);
	close(job->fd);
	g_free(job);
	g_atomic_int_add(&sending, -1);
	return NULL;
}

static void
supply(void *data, struct wl_data_source *source, const char *mime, int fd)
{
	struct transfer *drag = data;
	if ((strcmp(mime, URIS) && strcmp(mime, PORTAL)) || g_atomic_int_get(&sending) >= 8) {
		close(fd);
		return;
	}
	/* Chromium reads every offer before accepting a drag. Finish that probe
	 * immediately. Only a recipient asking after drop gets a portal grant. */
	if (!strcmp(mime, PORTAL) && !drag->dropped) {
		close(fd);
		return;
	}
	struct delivery *job = g_malloc(sizeof *job + strlen(drag->names) + 2);
	job->fd = fd;
	job->packet[0] = !strcmp(mime, PORTAL) ? 'p' : 'u';
	strcpy(job->packet + 1, drag->names);
	g_atomic_int_inc(&sending);
	GThread *thread = g_thread_try_new("Finder drop", deliver, job, NULL);
	if (thread) {
		g_thread_unref(thread);
	} else {
		g_atomic_int_add(&sending, -1);
		close(fd);
		g_free(job);
	}
}

static void
lift(struct transfer *drag, bool here)
{
	if (hand.active != drag) return;
	hand.active = NULL;
	uint32_t now = g_get_monotonic_time() / 1000;
	if (!here) {
		/* A release outside has no local destination, including the desktop. */
		wlr_seat_pointer_notify_motion(server.seat.wlr_seat, now, -1, -1);
	}
	cursor_emulate_button(&server.seat, hand.button, WL_POINTER_BUTTON_STATE_RELEASED, now);
	hand.button = 0;
}

static void
finished(void *data, struct wl_data_source *source)
{
	lift(data, false);
	wl_data_source_destroy(source);
	g_free(data);
}
static void
dropped(void *data, struct wl_data_source *source)
{
	struct transfer *drag = data;
	drag->dropped = true;
	lift(data, false);
}
static void target(void *d, struct wl_data_source *s, const char *type) {}
static void action(void *d, struct wl_data_source *s, uint32_t a) {}
static const struct wl_data_source_listener sending_events = {
	.target = target, .send = supply, .cancelled = finished,
	.dnd_drop_performed = dropped, .dnd_finished = finished, .action = action
};

static void
move(void *d, struct wl_data_device *device, uint32_t t, wl_fixed_t x, wl_fixed_t y)
{
	if (!hand.local || !hand.active) return;
	struct wlr_cursor *c = server.seat.cursor;
	cursor_emulate_move(&server.seat, NULL, wl_fixed_to_double(x) - c->x, wl_fixed_to_double(y) - c->y, t);
}
static void
enter(void *d, struct wl_data_device *device, uint32_t serial, struct wl_surface *surface,
		wl_fixed_t x, wl_fixed_t y, struct wl_data_offer *offer)
{
	if (!offer) return;
	if (!hand.active || surface != hand.surface) {
		wl_data_offer_destroy(offer);
		return;
	}
	hand.local = offer;
	wl_data_offer_set_actions(offer, COPY, COPY);
	wl_data_offer_accept(offer, serial, URIS);
	move(d, device, g_get_monotonic_time()/1000, x, y);
}
static void
leave(void *d, struct wl_data_device *device)
{
	if (hand.local && hand.active) {
		wlr_seat_pointer_notify_motion(server.seat.wlr_seat, g_get_monotonic_time()/1000, -1, -1);
		wlr_seat_pointer_notify_frame(server.seat.wlr_seat);
	}
	if (hand.local) wl_data_offer_destroy(hand.local);
	hand.local = NULL;
}
static void
drop(void *d, struct wl_data_device *device)
{
	if (!hand.local) return;
	if (hand.active) lift(hand.active, true);
	wl_data_offer_finish(hand.local);
	leave(d, device);
}
static void selection(void *d, struct wl_data_device *device, struct wl_data_offer *o) { if (o) wl_data_offer_destroy(o); }
static void offer(void *d, struct wl_data_device *device, struct wl_data_offer *o) {}
static const struct wl_data_device_listener receiving = {
	.data_offer = offer, .enter = enter, .motion = move, .leave = leave, .drop = drop, .selection = selection
};

static void
button(void *d, struct wl_pointer *p, uint32_t serial, uint32_t t, uint32_t code, uint32_t state)
{
	if (code != BTN_LEFT && code != BTN_RIGHT) return;
	if (state == WL_POINTER_BUTTON_STATE_PRESSED) {
		hand.button = code;
		hand.serial = serial;
		hand.press = t;
	} else if (code == hand.button) {
		hand.button = 0;
	}
}
static void p_enter(void *d, struct wl_pointer *p, uint32_t serial, struct wl_surface *s, wl_fixed_t x, wl_fixed_t y) {}
static void p_leave(void *d, struct wl_pointer *p, uint32_t serial, struct wl_surface *s) {}
static void p_move(void *d, struct wl_pointer *p, uint32_t t, wl_fixed_t x, wl_fixed_t y) {}
static void p_axis(void *d, struct wl_pointer *p, uint32_t t, uint32_t a, wl_fixed_t v) {}
static const struct wl_pointer_listener pointer = {
	.enter = p_enter, .leave = p_leave, .motion = p_move, .button = button, .axis = p_axis
};
static void
found(void *d, struct wl_registry *registry, uint32_t id, const char *name, uint32_t v)
{
	if (!strcmp(name, "wl_seat") && !hand.seat) {
		hand.seat = wl_registry_bind(registry, id, &wl_seat_interface, 1);
		wl_pointer_add_listener(wl_seat_get_pointer(hand.seat), &pointer, NULL);
	}
	if (!strcmp(name, "wl_data_device_manager") && v >= 3 && !hand.manager) {
		hand.manager = wl_registry_bind(registry, id, &wl_data_device_manager_interface, 3);
	}
	if (!hand.device && hand.seat && hand.manager) {
		hand.device = wl_data_device_manager_get_data_device(hand.manager, hand.seat);
		wl_data_device_add_listener(hand.device, &receiving, NULL);
	}
}
static void removed(void *d, struct wl_registry *registry, uint32_t id) {}
static const struct wl_registry_listener globals = { found, removed };

static int
request(int fd, uint32_t mask, void *d)
{
	char line[4097];
	ssize_t n = read(fd, line, sizeof line - 1);
	if (n < 2 || !hand.device || !hand.button || hand.active) return 0;
	line[n] = 0;
	char *names;
	unsigned long press = strtoul(line, &names, 10);
	if (press != hand.press || *names != '\t' || !names[1] || strchr(line, '\n')) return 0;
	struct transfer *drag = g_malloc(sizeof *drag + strlen(names));
	strcpy(drag->names, names + 1);
	drag->dropped = false;
	hand.active = drag;
	drag->source = wl_data_device_manager_create_data_source(hand.manager);
	wl_data_source_add_listener(drag->source, &sending_events, drag);
	wl_data_source_offer(drag->source, URIS);
	wl_data_source_offer(drag->source, PORTAL);
	wl_data_source_set_actions(drag->source, COPY);
	wl_data_device_start_drag(hand.device, drag->source, hand.surface, NULL, hand.serial);
	wl_display_flush(hand.display);
	return 0;
}

void
finder_drag_init(struct wlr_output *output)
{
	if (hand.display || !getenv("PACIFIC_FINDER_DRAG") || mkfifo(REQUEST, 0600)) return;
	int fd = open(REQUEST, O_RDWR | O_NONBLOCK | O_CLOEXEC | O_NOFOLLOW);
	if (fd < 0) return;
	hand.display = wlr_wl_backend_get_remote_display(output->backend);
	hand.surface = wlr_wl_output_get_surface(output);
	wl_registry_add_listener(wl_display_get_registry(hand.display), &globals, NULL);
	wl_event_loop_add_fd(server.wl_event_loop, fd, WL_EVENT_READABLE, request, NULL);
}
