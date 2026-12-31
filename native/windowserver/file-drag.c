// SPDX-License-Identifier: GPL-2.0-only
/* The inner compositor owns the parent surface and its press serial. While the
 * parent runs a drag, pointer events stop. Relay its local drag motions back
 * into Finder, and finish exactly once, locally OR outside the desktop.
 * A drag of another program over Native goes the same way: Finder follows its
 * motions, and after the drop the contents wait in a folder for it. */
#define _GNU_SOURCE
#include <fcntl.h>
#include <glib.h>
#include <linux/input-event-codes.h>
#include <poll.h>
#include <stdio.h>
#include <sys/mman.h>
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
#define VISIT "/run/pacific/visit"
#define PROMISE "application/x-moz-file-promise-dest-filename"
#define NAMED "application/octet-stream;name="
#define COPY WL_DATA_DEVICE_MANAGER_DND_ACTION_COPY

struct transfer {
	struct wl_data_source *source;
	struct wl_surface *icon;
	bool dropped;
	char names[];
};
struct visit {
	struct wl_display *display;
	struct wl_data_offer *offer;
	unsigned int number;
	char *types;
};
static struct {
	struct wl_display *display;
	struct wl_surface *surface;
	struct wl_compositor *compositor;
	struct wl_shm *shm;
	struct wl_data_device_manager *manager;
	struct wl_seat *seat;
	struct wl_data_device *device;
	struct wl_data_offer *local;
	struct transfer *active;
	/* What another program drags over Native, by number */
	bool visited;
	unsigned int visits;
	int landed[2];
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
	if (drag->icon) wl_surface_destroy(drag->icon);
	uint32_t now = g_get_monotonic_time() / 1000;
	if (!here) {
		/* DesktopDrag distinguishes an accepted external drop from cancellation. */
		int outside = drag->dropped ? -2 : -1;
		wlr_seat_pointer_notify_motion(server.seat.wlr_seat, now, outside, outside);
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

/* One representation, at most `most` bytes. NULL when there is none. */
static GByteArray *
fetch(struct visit *v, const char *type, size_t most, gint64 until)
{
	int ends[2];
	if (!type || pipe2(ends, O_CLOEXEC)) return NULL;
	wl_data_offer_receive(v->offer, type, ends[1]);
	wl_display_flush(v->display);
	close(ends[1]);
	GByteArray *bytes = g_byte_array_new();
	char part[65536];
	ssize_t n = -1;
	for (;;) {
		struct pollfd in = { .fd = ends[0], .events = POLLIN };
		gint64 left = (until - g_get_monotonic_time()) / 1000;
		if (left <= 0 || poll(&in, 1, left) <= 0) { n = -1; break; }
		n = read(ends[0], part, sizeof part);
		if (n <= 0) break;
		if (bytes->len + (size_t)n > most) { n = -1; break; }
		g_byte_array_append(bytes, (guint8 *)part, n);
	}
	close(ends[0]);
	if (n < 0 || !bytes->len) {
		g_byte_array_unref(bytes);
		return NULL;
	}
	return bytes;
}
static const char *
having(char **types, const char *start)
{
	for (; *types; types++) {
		if (g_str_has_prefix(*types, start)) return *types;
	}
	return NULL;
}
static bool
put(const char *folder, const char *name, GByteArray *bytes)
{
	if (!bytes) return false;
	char *path = g_build_filename(folder, name, NULL);
	bool ok = g_file_set_contents(path, (char *)bytes->data, bytes->len, NULL);
	g_free(path);
	g_byte_array_unref(bytes);
	return ok;
}
/* The host turns file addresses into names inside the folders that Native may
 * use. Native itself never learns another path. */
static GByteArray *
own_names(const GByteArray *uris)
{
	struct sockaddr_un addr = { .sun_family = AF_UNIX, .sun_path = EXPORT };
	struct timeval timeout = { .tv_sec = 5 };
	char bytes[4096] = "i";
	ssize_t n = -1;
	if (!uris || uris->len >= sizeof bytes || !g_strstr_len((char *)uris->data, uris->len, "file://")) return NULL;
	memcpy(bytes + 1, uris->data, uris->len);
	int sock = socket(AF_UNIX, SOCK_SEQPACKET | SOCK_CLOEXEC, 0);
	if (sock >= 0 && !setsockopt(sock, SOL_SOCKET, SO_RCVTIMEO, &timeout, sizeof timeout)
			&& !connect(sock, (void *)&addr, sizeof addr)
			&& send(sock, bytes, uris->len + 1, MSG_NOSIGNAL) > 0) {
		n = recv(sock, bytes, sizeof bytes, 0);
	}
	if (sock >= 0) close(sock);
	return n > 0 ? g_byte_array_append(g_byte_array_new(), (guint8 *)bytes, n) : NULL;
}
/* Browsers make the data only when it is asked for. Of a photo Firefox gives
 * any kind, so the one that it was is chosen by its name. */
static gpointer
collect(gpointer data)
{
	struct visit *v = data;
	char **types = g_strsplit(v->types, "\n", -1);
	char *part = g_strdup_printf("%s-%u.part", VISIT, v->number);
	char *ready = g_strdup_printf("%s-%u", VISIT, v->number);
	gint64 until = g_get_monotonic_time() + 20 * G_USEC_PER_SEC;
	if (!mkdir(part, 0700)) {
		GByteArray *uris = fetch(v, having(types, URIS), 65536, until);
		put(part, "files", own_names(uris));
		put(part, "uris", uris);
		const char *plain = having(types, "text/plain;charset=utf-8");
		put(part, "text", fetch(v, plain ? plain : having(types, "UTF8_STRING"), 1 << 20, until));
		const char *named = having(types, NAMED), *kind = named;
		GByteArray *name = NULL;
		if (named) {
			name = g_byte_array_append(g_byte_array_new(), (guint8 *)named + strlen(NAMED), strlen(named) - strlen(NAMED));
		} else if (having(types, "image/")) {
			name = fetch(v, having(types, PROMISE), 1024, until);
			char *utf8 = name ? g_utf16_to_utf8((gunichar2 *)name->data, name->len / 2, NULL, NULL, NULL) : NULL;
			if (name) g_byte_array_unref(name);
			name = utf8 ? g_byte_array_append(g_byte_array_new(), (guint8 *)utf8, strlen(utf8)) : NULL;
			char *lower = utf8 ? g_ascii_strdown(utf8, -1) : NULL;
			bool photo = lower && (g_str_has_suffix(lower, ".jpg") || g_str_has_suffix(lower, ".jpeg"));
			kind = photo ? having(types, "image/jpeg") : NULL;
			if (!kind) kind = having(types, "image/png");
			if (!kind) kind = having(types, "image/");
			g_free(lower);
			g_free(utf8);
		}
		put(part, "name", name);
		put(part, "data", fetch(v, kind, 64 << 20, until));
		rename(part, ready);
	}
	g_free(part);
	g_free(ready);
	g_strfreev(types);
	if (write(hand.landed[1], &v, sizeof v) != sizeof v) { /* the pipe only ends with the desktop */ }
	return NULL;
}
static int
landed(int fd, uint32_t mask, void *d)
{
	struct visit *v;
	if (read(fd, &v, sizeof v) != sizeof v) return 0;
	wl_data_offer_finish(v->offer);
	wl_data_offer_destroy(v->offer);
	wl_display_flush(v->display);
	g_free(v->types);
	g_free(v);
	return 0;
}
/* Finder looks at this file when the pointer moves without a button of its own */
static void
tell(const char *state, const char *types)
{
	char *text = g_strdup_printf("%s %u\n%s", state, hand.visits, types);
	g_file_set_contents(VISIT, text, -1, NULL);
	g_free(text);
}

static void
let_go(struct wl_data_offer *offer)
{
	GString *types = wl_data_offer_get_user_data(offer);
	if (types) g_string_free(types, TRUE);
	wl_data_offer_destroy(offer);
}

static void
move(void *d, struct wl_data_device *device, uint32_t t, wl_fixed_t x, wl_fixed_t y)
{
	if (!hand.local || (!hand.active && !hand.visited)) return;
	struct wlr_cursor *c = server.seat.cursor;
	cursor_emulate_move(&server.seat, NULL, wl_fixed_to_double(x) - c->x, wl_fixed_to_double(y) - c->y, t);
}
static void
enter(void *d, struct wl_data_device *device, uint32_t serial, struct wl_surface *surface,
		wl_fixed_t x, wl_fixed_t y, struct wl_data_offer *offer)
{
	if (!offer) return;
	GString *types = wl_data_offer_get_user_data(offer);
	const char *kind = URIS;
	if (!hand.active && types) {
		char **all = g_strsplit(types->str, "\n", -1);
		const char *wanted[] = { NAMED, "image/", URIS, "text/plain;charset=utf-8", "UTF8_STRING" };
		kind = NULL;
		for (size_t i = 0; i < G_N_ELEMENTS(wanted) && !kind; i++) {
			kind = having(all, wanted[i]);
		}
		kind = kind ? g_intern_string(kind) : NULL;
		g_strfreev(all);
	}
	if (surface != hand.surface || !kind) {
		let_go(offer);
		return;
	}
	hand.local = offer;
	hand.visited = !hand.active;
	wl_data_offer_set_actions(offer, COPY, COPY);
	wl_data_offer_accept(offer, serial, kind);
	if (hand.visited) {
		hand.visits++;
		tell("over", types->str);
	}
	move(d, device, g_get_monotonic_time()/1000, x, y);
}
static void
leave(void *d, struct wl_data_device *device)
{
	if (hand.visited) unlink(VISIT);
	if (hand.local && (hand.active || hand.visited)) {
		wlr_seat_pointer_notify_motion(server.seat.wlr_seat, g_get_monotonic_time()/1000, -1, -1);
		wlr_seat_pointer_notify_frame(server.seat.wlr_seat);
	}
	if (hand.local) let_go(hand.local);
	hand.local = NULL;
	hand.visited = false;
}
static void
drop(void *d, struct wl_data_device *device)
{
	if (!hand.local) return;
	if (hand.visited) {
		GString *types = wl_data_offer_get_user_data(hand.local);
		struct visit *v = g_new(struct visit, 1);
		*v = (struct visit){ hand.display, hand.local, hand.visits, g_strdup(types->str) };
		wl_data_offer_set_user_data(hand.local, NULL);
		g_string_free(types, TRUE);
		tell("drop", v->types);
		wlr_seat_pointer_notify_motion(server.seat.wlr_seat, g_get_monotonic_time() / 1000,
			server.seat.cursor->x + 0.01, server.seat.cursor->y);	/* the same place again is never sent */
		wlr_seat_pointer_notify_frame(server.seat.wlr_seat);
		hand.local = NULL;
		hand.visited = false;
		g_thread_unref(g_thread_new("drop", collect, v));
		return;
	}
	if (hand.active) lift(hand.active, true);
	wl_data_offer_finish(hand.local);
	leave(d, device);
}
static void selection(void *d, struct wl_data_device *device, struct wl_data_offer *o) { if (o) let_go(o); }
static void
kind(void *data, struct wl_data_offer *offer, const char *type)
{
	/* The user data moves on with a drop, so it is asked for each time */
	GString *types = wl_data_offer_get_user_data(offer);
	if (types && types->len + strlen(type) < 3000 && !strchr(type, '\n')) {
		g_string_append_printf(types, "%s%s", types->len ? "\n" : "", type);
	}
}
static void o_actions(void *d, struct wl_data_offer *o, uint32_t a) {}
static void o_action(void *d, struct wl_data_offer *o, uint32_t a) {}
static const struct wl_data_offer_listener kinds = { .offer = kind, .source_actions = o_actions, .action = o_action };
static void
offer(void *d, struct wl_data_device *device, struct wl_data_offer *o)
{
	wl_data_offer_add_listener(o, &kinds, g_string_new(NULL));
}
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
	if (!strcmp(name, "wl_compositor") && !hand.compositor) {
		hand.compositor = wl_registry_bind(registry, id, &wl_compositor_interface, 1);
	}
	if (!strcmp(name, "wl_shm") && !hand.shm) {
		hand.shm = wl_registry_bind(registry, id, &wl_shm_interface, 1);
	}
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

/* Optional :width:height:base64-RGB before the first tab. The icon belongs to
 * the parent drag, never to the set of surfaces eligible to receive it. */
static struct wl_buffer *
screenshot_icon(char *header, int *width, int *height)
{
	int w, h, offset = 0;
	if (!hand.compositor || !hand.shm || sscanf(header, ":%2d:%2d:%n", &w, &h, &offset) != 2
			|| !offset || w < 1 || w > 40 || h < 1 || h > 24) return NULL;
	gsize count;
	g_autofree guchar *rgb = g_base64_decode(header + offset, &count);
	if (count != (gsize)w * h * 3) return NULL;

	/* Two contrasting edges keep the picture visible on dark and light pages. */
	*width = w + 4;
	*height = h + 4;
	uint32_t pixels[44 * 28];
	for (int y = 0; y < *height; y++) {
		for (int x = 0; x < *width; x++) {
			int edge = MIN(MIN(x, *width - 1 - x), MIN(y, *height - 1 - y));
			uint32_t color = edge ? 0xffffffff : 0xff343439;
			if (edge >= 2) {
				const guchar *p = rgb + ((y - 2) * w + x - 2) * 3;
				color = 0xff000000 | (p[0] << 16) | (p[1] << 8) | p[2];
			}
			pixels[y * *width + x] = color;
		}
	}
	int fd = memfd_create("screenshot-drag", MFD_CLOEXEC);
	if (fd < 0) return NULL;
	int size = *width * *height * 4;
	struct wl_buffer *buffer = NULL;
	if (write(fd, pixels, size) == size) {
		struct wl_shm_pool *pool = wl_shm_create_pool(hand.shm, fd, size);
		buffer = wl_shm_pool_create_buffer(pool, 0, *width, *height, *width * 4, WL_SHM_FORMAT_ARGB8888);
		wl_shm_pool_destroy(pool);
	}
	close(fd);
	return buffer;
}

static int
request(int fd, uint32_t mask, void *d)
{
	char line[4097];
	ssize_t n = read(fd, line, sizeof line - 1);
	if (n < 2 || !hand.device || !hand.button || hand.active) return 0;
	line[n] = 0;
	char *names;
	unsigned long press = strtoul(line, &names, 10);
	if (press != hand.press || strchr(line, '\n')) return 0;
	char *tab = strchr(names, '\t');
	if (!tab || !tab[1] || (tab != names && *names != ':')) return 0;
	*tab = 0;
	int w = 0, h = 0;
	struct wl_buffer *buffer = tab == names ? NULL : screenshot_icon(names, &w, &h);
	struct transfer *drag = g_malloc(sizeof *drag + strlen(tab + 1) + 1);
	strcpy(drag->names, tab + 1);
	drag->icon = buffer ? wl_compositor_create_surface(hand.compositor) : NULL;
	drag->dropped = false;
	hand.active = drag;
	drag->source = wl_data_device_manager_create_data_source(hand.manager);
	wl_data_source_add_listener(drag->source, &sending_events, drag);
	wl_data_source_offer(drag->source, URIS);
	wl_data_source_offer(drag->source, PORTAL);
	wl_data_source_set_actions(drag->source, COPY);
	wl_data_device_start_drag(hand.device, drag->source, hand.surface, drag->icon, hand.serial);
	if (buffer) {
		wl_surface_attach(drag->icon, buffer, 8, 8);
		wl_surface_damage(drag->icon, 0, 0, w, h);
		wl_surface_commit(drag->icon);
		wl_buffer_destroy(buffer);
	}
	wl_display_flush(hand.display);
	return 0;
}

void
finder_drag_init(struct wlr_output *output)
{
	if (hand.display || !getenv("PACIFIC_FINDER_DRAG") || mkfifo(REQUEST, 0600)) return;
	int fd = open(REQUEST, O_RDWR | O_NONBLOCK | O_CLOEXEC | O_NOFOLLOW);
	if (fd < 0) return;
	if (pipe2(hand.landed, O_CLOEXEC)) return;
	hand.display = wlr_wl_backend_get_remote_display(output->backend);
	hand.surface = wlr_wl_output_get_surface(output);
	wl_registry_add_listener(wl_display_get_registry(hand.display), &globals, NULL);
	wl_event_loop_add_fd(server.wl_event_loop, fd, WL_EVENT_READABLE, request, NULL);
	wl_event_loop_add_fd(server.wl_event_loop, hand.landed[0], WL_EVENT_READABLE, landed, NULL);
}
