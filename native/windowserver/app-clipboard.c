// SPDX-License-Identifier: GPL-2.0-only
/* One isolated app per nested compositor. The ordinary parent data device
 * sees only its own focused surface. Never mount the parent display or pass
 * a client-supplied descriptor across the boundary. */
#define _GNU_SOURCE
#include <errno.h>
#include <fcntl.h>
#include <glib.h>
#include <poll.h>
#include <sys/stat.h>
#include <unistd.h>
#include <wayland-client.h>
#include <wlr/backend/wayland.h>
#include <wlr/types/wlr_data_device.h>
#include "labwc.h"
#include "panes.h"

static const char *const types[] = {
	"text/plain;charset=utf-8", "text/plain", "UTF8_STRING", "TEXT", "STRING",
	"text/html", "image/png",
};
enum { HTML = 5, PNG = 6 };
struct formats {
	unsigned mask;
	bool blocked, echo;
};
static struct {
	struct wl_display *display;
	struct wl_surface *surface;
	struct wl_registry *registry;
	struct wl_seat *seat;
	struct wl_data_device_manager *manager;
	struct wl_data_device *device;
	struct wl_data_offer *pending;
	struct wl_data_source *published;
	struct wl_listener changed, destroy;
	struct wl_event_source *release;
	struct wl_keyboard *keyboard;
	struct wl_pointer *pointer;
	uint32_t serial;
	bool focused, importing, export_only;
	char *marker;
} clip;

static void
include(struct formats *f, const char *type)
{
	if (!strcmp(type, "x-kde-passwordManagerHint") || !strcmp(type, "text/uri-list")
			|| !strcmp(type, "x-special/gnome-copied-files")
			|| !strcmp(type, "application/vnd.portal.filetransfer")) {
		f->blocked = true;
	}
	if (!strcmp(type, clip.marker)) f->echo = true;
	for (unsigned i = 0; i < G_N_ELEMENTS(types); ++i) {
		if (!strcmp(type, types[i])) f->mask |= 1u << i;
	}
}

/* Give GTK, Xwayland and Chromium the same UTF-8 text under their aliases. */
static int
match(const struct formats *f, const char *type)
{
	if (f->blocked) return -1;
	for (unsigned i = 0; i < G_N_ELEMENTS(types); ++i) {
		if (strcmp(type, types[i])) continue;
		if (f->mask & (1u << i)) return i;
		if (i < HTML) {
			for (unsigned j = 0; j < HTML; ++j) {
				if (f->mask & (1u << j)) return j;
			}
		}
	}
	return -1;
}

struct copy {
	int in, out;
	size_t limit;
};
static int jobs;
static bool
ready(int fd, short events, gint64 until)
{
	int left = (until - g_get_monotonic_time()) / 1000;
	struct pollfd p = { .fd = fd, .events = events };
	return left > 0 && poll(&p, 1, left) > 0 && !(p.revents & (POLLERR | POLLNVAL));
}

static void *
relay(void *data)
{
	struct copy *c = data;
	gint64 until = g_get_monotonic_time() + 5 * G_TIME_SPAN_SECOND;
	GByteArray *bytes = g_byte_array_new();
	uint8_t buf[16384];
	for (;;) {
		if (!ready(c->in, POLLIN, until)) goto done;
		ssize_t n = read(c->in, buf, sizeof buf);
		if (n < 0 || bytes->len + (size_t)n > c->limit) goto done;
		if (!n) break;
		g_byte_array_append(bytes, buf, n);
	}
	until = g_get_monotonic_time() + 10 * G_TIME_SPAN_SECOND;
	for (size_t pos = 0; pos < bytes->len;) {
		if (!ready(c->out, POLLOUT, until)) break;
		ssize_t n = write(c->out, bytes->data + pos, bytes->len - pos);
		if (n < 0 && errno == EAGAIN) continue;
		if (n <= 0) break;
		pos += n;
	}
done:
	g_byte_array_unref(bytes);
	close(c->in);
	close(c->out);
	g_free(c);
	g_atomic_int_add(&jobs, -1);
	return NULL;
}

static int
pipe_to(int out, int type)
{
	struct stat st;
	int pair[2];
	if (type >= 0 && g_atomic_int_get(&jobs) < 4 && !fstat(out, &st)
			&& (S_ISFIFO(st.st_mode) || S_ISSOCK(st.st_mode))
			&& !fcntl(out, F_SETFL, fcntl(out, F_GETFL) | O_NONBLOCK)
			&& !pipe2(pair, O_CLOEXEC)) {
		struct copy *c = g_new(struct copy, 1);
		*c = (struct copy){ pair[0], out, (type == PNG ? 64u : type == HTML ? 4u : 1u) << 20 };
		g_atomic_int_inc(&jobs);
		GThread *thread = g_thread_try_new("app paste", relay, c, NULL);
		if (thread) {
			g_thread_unref(thread);
			return pair[1];
		}
		g_atomic_int_add(&jobs, -1);
		close(pair[0]);
		close(pair[1]);
		g_free(c);
	}
	close(out);
	return -1;
}

static void
discard(struct wl_data_offer *offer)
{
	if (!offer) return;
	g_free(wl_data_offer_get_user_data(offer));
	wl_data_offer_destroy(offer);
}

struct incoming {
	struct wlr_data_source base;
	struct wl_data_offer *offer;
};

static void
import_send(struct wlr_data_source *source, const char *mime, int fd)
{
	struct incoming *item = wl_container_of(source, item, base);
	int index = clip.focused ? match(wl_data_offer_get_user_data(item->offer), mime) : -1;
	int write_end = pipe_to(fd, index);
	if (write_end < 0) return;
	wl_data_offer_receive(item->offer, types[index], write_end);
	close(write_end);
	wl_display_flush(clip.display);
}
static void
import_destroy(struct wlr_data_source *source)
{
	struct incoming *item = wl_container_of(source, item, base);
	discard(item->offer);
	g_free(item);
}
static const struct wlr_data_source_impl imported = {
	.send = import_send, .destroy = import_destroy,
};

static void
apply(struct wl_data_offer *offer)
{
	struct wlr_seat *seat = server.seat.wlr_seat;
	struct formats *f = offer ? wl_data_offer_get_user_data(offer) : NULL;
	if (f && f->echo) {
		discard(offer);
		return;
	}
	struct wlr_data_source *source = NULL;
	if (f && f->mask && !f->blocked) {
		struct incoming *item = g_new0(struct incoming, 1);
		source = &item->base;
		wlr_data_source_init(source, &imported);
		item->offer = offer;
		for (unsigned i = 0; i < G_N_ELEMENTS(types); ++i) {
			if (match(f, types[i]) < 0) continue;
			char **slot = wl_array_add(&source->mime_types, sizeof *slot);
			if (slot) *slot = g_strdup(types[i]);
		}
	} else {
		discard(offer);
		if (!seat->selection_source || seat->selection_source->impl != &imported) return;
	}
	clip.importing = true;
	wlr_seat_set_selection(seat, source, wl_display_next_serial(server.wl_display));
	clip.importing = false;
}

static void
type_offered(void *data, struct wl_data_offer *offer, const char *mime)
{
	include(data, mime);
}
static const struct wl_data_offer_listener announced = { .offer = type_offered };
static void
data_offer(void *d, struct wl_data_device *dev, struct wl_data_offer *offer)
{
	wl_data_offer_add_listener(offer, &announced, g_new0(struct formats, 1));
}
static void
selection(void *d, struct wl_data_device *dev, struct wl_data_offer *offer)
{
	discard(clip.pending);
	clip.pending = NULL;
	if (clip.export_only) discard(offer);
	else if (clip.focused) apply(offer);
	else clip.pending = offer;
}
static void
drag_enter(void *d, struct wl_data_device *dev, uint32_t serial, struct wl_surface *s,
		wl_fixed_t x, wl_fixed_t y, struct wl_data_offer *offer)
{
	discard(offer);
}
static void ignore(void *d, struct wl_data_device *dev) {}
static void motion(void *d, struct wl_data_device *dev, uint32_t t, wl_fixed_t x, wl_fixed_t y) {}
static const struct wl_data_device_listener receiving = {
	.data_offer = data_offer, .selection = selection, .enter = drag_enter,
	.leave = ignore, .motion = motion, .drop = ignore,
};

static struct formats
local_types(struct wlr_data_source *source)
{
	struct formats f = {0};
	char **mime;
	wl_array_for_each(mime, &source->mime_types) include(&f, *mime);
	return f;
}

static void
export_send(void *d, struct wl_data_source *proxy, const char *mime, int fd)
{
	struct wlr_data_source *source = server.seat.wlr_seat->selection_source;
	if (proxy != clip.published || !source || source->impl == &imported) {
		close(fd);
		return;
	}
	struct formats f = local_types(source);
	int index = match(&f, mime);
	int write_end = pipe_to(fd, index);
	if (write_end >= 0) wlr_data_source_send(source, types[index], write_end);
}
static void
cancel(void *d, struct wl_data_source *source)
{
	if (source == clip.published) clip.published = NULL;
	wl_data_source_destroy(source);
}
static void target(void *d, struct wl_data_source *source, const char *mime) {}
static const struct wl_data_source_listener sending = {
	.target = target, .cancelled = cancel, .send = export_send,
};
/* Clients can drop the previous owner immediately before setting the new
 * one. Defer that clear until the request batch ends, or a desktop clipboard
 * manager can restore the previous copy over the new one. */
static void
release(void *data)
{
	clip.release = NULL;
	if (clip.published) cancel(NULL, clip.published);
}

static void
changed(struct wl_listener *listener, void *data)
{
	struct wlr_data_source *source = server.seat.wlr_seat->selection_source;
	struct wl_data_source *old = clip.published;
	if (clip.release) {
		wl_event_source_remove(clip.release);
		clip.release = NULL;
	}
	if (!source && old) {
		clip.release = wl_event_loop_add_idle(server.wl_event_loop, release, NULL);
		if (clip.release) return;
	}
	struct formats f = {0};
	if (!clip.importing && clip.focused && source && source->impl != &imported) {
		f = local_types(source);
	}
	if (!f.mask || f.blocked) {
		if (old) cancel(NULL, old);
		return;
	}
	clip.published = wl_data_device_manager_create_data_source(clip.manager);
	wl_data_source_add_listener(clip.published, &sending, NULL);
	for (unsigned i = 0; i < G_N_ELEMENTS(types); ++i) {
		if (match(&f, types[i]) >= 0) wl_data_source_offer(clip.published, types[i]);
	}
	wl_data_source_offer(clip.published, clip.marker);
	wl_data_device_set_selection(clip.device, clip.published, clip.serial);
	/* Replacing an offer must not briefly clear the host clipboard. */
	if (old) cancel(NULL, old);
	wl_display_flush(clip.display);
}

static void
enter(void *d, struct wl_keyboard *k, uint32_t serial, struct wl_surface *s, struct wl_array *keys)
{
	clip.focused = s == clip.surface;
	clip.serial = serial;
	if (clip.focused && clip.pending) {
		apply(clip.pending);
		clip.pending = NULL;
	}
}
static void
leave(void *d, struct wl_keyboard *k, uint32_t serial, struct wl_surface *s)
{
	clip.focused = false;
	discard(clip.pending);
	clip.pending = NULL;
	apply(NULL);
}
static void keymap(void *d, struct wl_keyboard *k, uint32_t format, int fd, uint32_t size) { close(fd); }
static void key(void *d, struct wl_keyboard *k, uint32_t serial, uint32_t t, uint32_t code, uint32_t state) { clip.serial = serial; }
static void mods(void *d, struct wl_keyboard *k, uint32_t serial, uint32_t a, uint32_t b, uint32_t c, uint32_t group) {}
static const struct wl_keyboard_listener keyboard = {
	.keymap = keymap, .enter = enter, .leave = leave, .key = key, .modifiers = mods,
};

/* Right-click Copy can be the first interaction after an outside copy.
 * Use the current input serial for the parent data device in that case too. */
static void button(void *d, struct wl_pointer *p, uint32_t serial, uint32_t t, uint32_t code, uint32_t state)
{
	if (clip.focused) clip.serial = serial;
}
static void p_enter(void *d, struct wl_pointer *p, uint32_t serial, struct wl_surface *s, wl_fixed_t x, wl_fixed_t y) {}
static void p_leave(void *d, struct wl_pointer *p, uint32_t serial, struct wl_surface *s) {}
static void p_move(void *d, struct wl_pointer *p, uint32_t t, wl_fixed_t x, wl_fixed_t y) {}
static void p_axis(void *d, struct wl_pointer *p, uint32_t t, uint32_t a, wl_fixed_t v) {}
static const struct wl_pointer_listener pointer = {
	.enter = p_enter, .leave = p_leave, .motion = p_move, .button = button, .axis = p_axis
};
static void
capabilities(void *d, struct wl_seat *seat, uint32_t caps)
{
	if ((caps & WL_SEAT_CAPABILITY_POINTER) && !clip.pointer) {
		clip.pointer = wl_seat_get_pointer(seat);
		wl_pointer_add_listener(clip.pointer, &pointer, NULL);
	} else if (!(caps & WL_SEAT_CAPABILITY_POINTER) && clip.pointer) {
		wl_pointer_release(clip.pointer);
		clip.pointer = NULL;
	}
	if ((caps & WL_SEAT_CAPABILITY_KEYBOARD) && !clip.keyboard) {
		clip.keyboard = wl_seat_get_keyboard(seat);
		wl_keyboard_add_listener(clip.keyboard, &keyboard, NULL);
	} else if (!(caps & WL_SEAT_CAPABILITY_KEYBOARD) && clip.keyboard) {
		leave(NULL, clip.keyboard, 0, clip.surface);
		wl_keyboard_release(clip.keyboard);
		clip.keyboard = NULL;
	}
}
static void seat_name(void *d, struct wl_seat *s, const char *name) {}
static const struct wl_seat_listener seat_events = { .capabilities = capabilities, .name = seat_name };

static void
finish(struct wl_listener *listener, void *data)
{
	/* The backend disconnects before the seat dies. Relinquish incoming
	 * sources while the parent's offer objects are still valid. */
	clip.focused = false;
	if (clip.device) wl_list_remove(&clip.changed.link);
	wl_list_remove(&clip.destroy.link);
	if (clip.release) wl_event_source_remove(clip.release);
	apply(NULL);
	discard(clip.pending);
	if (clip.published) cancel(NULL, clip.published);
	if (clip.device) wl_data_device_destroy(clip.device);
	if (clip.pointer) wl_pointer_release(clip.pointer);
	if (clip.keyboard) wl_keyboard_release(clip.keyboard);
	if (clip.seat) wl_seat_destroy(clip.seat);
	if (clip.manager) wl_data_device_manager_destroy(clip.manager);
	wl_registry_destroy(clip.registry);
	g_free(clip.marker);
}

static void
found(void *d, struct wl_registry *r, uint32_t id, const char *name, uint32_t v)
{
	if (!strcmp(name,"wl_seat") && v >= 3 && !clip.seat) {
		clip.seat = wl_registry_bind(r, id, &wl_seat_interface, 3);
		wl_seat_add_listener(clip.seat, &seat_events, NULL);
	}
	if (!strcmp(name,"wl_data_device_manager") && !clip.manager) {
		clip.manager = wl_registry_bind(r, id, &wl_data_device_manager_interface, 1);
	}
	if (!clip.device && clip.seat && clip.manager) {
		clip.device = wl_data_device_manager_get_data_device(clip.manager, clip.seat);
		wl_data_device_add_listener(clip.device, &receiving, NULL);
		clip.changed.notify = changed;
		wl_signal_add(&server.seat.wlr_seat->events.set_selection, &clip.changed);
	}
}
static void removed(void *d, struct wl_registry *r, uint32_t id) {}
static const struct wl_registry_listener globals = { found, removed };

void
app_clipboard_init(struct wlr_output *output)
{
	if (clip.display) return;
	clip.export_only = getenv("PACIFIC_APP_COPY_OUT") != NULL;
	if (!clip.export_only && !getenv("PACIFIC_APP_CLIPBOARD")) return;
	clip.destroy.notify = finish;
	wl_signal_add(&output->events.destroy, &clip.destroy);
	clip.display = wlr_wl_backend_get_remote_display(output->backend);
	clip.surface = wlr_wl_output_get_surface(output);
	clip.marker = g_strdup_printf("application/x-nautica-clipboard-%08x%08x", g_random_int(), g_random_int());
	clip.registry = wl_display_get_registry(clip.display);
	wl_registry_add_listener(clip.registry, &globals, NULL);
}
