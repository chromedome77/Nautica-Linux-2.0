// SPDX-License-Identifier: GPL-2.0-only
/* Apps in walls that have a window here, instead of a window server of their own. See "Sealed windows" in README.md. */
#define _POSIX_C_SOURCE 200809L
#include <assert.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>
#include <wlr/types/wlr_compositor.h>
#include <wlr/types/wlr_data_device.h>
#include <wlr/types/wlr_keyboard.h>
#include <wlr/types/wlr_seat.h>
#include <wlr/types/wlr_security_context_v1.h>
#include <wlr/util/log.h>
#include "common/macros.h"
#include "labwc.h"
#include "panes.h"
#include "view.h"

/* spaces.screen makes the connection for host/apps/app_sandbox.napp, and names it. The app can't: such a client has no way to make another one. */
#define SEALED "local.pacific.Sealed"
#define CLIPBOARD "clipboard-"
#define COPY_OUT "copy-out-"
#define PASSWORD "x-kde-passwordManagerHint"

/* What passes between such an app and the others, and the names of files. app-clipboard.c has the same lists. */
static const char *const plain[] = {
	"text/plain;charset=utf-8", "text/plain", "UTF8_STRING", "TEXT", "STRING", "text/html", "image/png",
};
static const char *const files[] = {
	"text/uri-list", "x-special/gnome-copied-files", "application/vnd.portal.filetransfer",
};

static struct {
	struct wlr_data_source *source;		/* what the seat shows again as soon as another app has the keyboard */
	struct wlr_data_source *lent;		/* its plain types, in its place until then. Without any, there is none. */
	struct wl_listener destroy;
} held;

static struct {
	struct wlr_data_source *source;		/* the clipboard, while it comes from such an app */
	struct wl_client *client;
	struct wl_listener destroy;
} theirs;

static const struct wlr_security_context_v1_state *
context_of(struct wl_client *client)
{
	return client ? wlr_security_context_manager_v1_lookup_client(
		server.security_context_manager_v1, client) : NULL;
}

static const struct wlr_security_context_v1_state *
sealed(struct wl_client *client)
{
	const struct wlr_security_context_v1_state *context = context_of(client);
	return context && context->sandbox_engine && !strcmp(context->sandbox_engine, SEALED) ? context : NULL;
}

static bool
may_read(const struct wlr_security_context_v1_state *context)
{
	return context->instance_id && !strncmp(context->instance_id, CLIPBOARD, strlen(CLIPBOARD));
}

/* A sealed window is always called what the launch service called it. No other app in walls is called like the desktop. */
const char *
sealed_app_id(struct view *view, const char *app_id)
{
	struct wl_client *client = view->surface ? wl_resource_get_client(view->surface->resource) : NULL;
	const struct wlr_security_context_v1_state *context = sealed(client);
	if (context) {
		return context->app_id ? context->app_id : "sealed";
	}
	bool desktop = !strcmp(app_id, "labwc") || !strncmp(app_id, "local.pacific.Native", strlen("local.pacific.Native"));
	return desktop && context_of(client) ? "sandboxed" : app_id;
}

static bool
is_plain(const char *type)
{
	for (size_t i = 0; i < ARRAY_SIZE(plain); i++) {
		if (!strcmp(type, plain[i])) {
			return true;
		}
	}
	return false;
}

static bool
is_file(const char *type)
{
	for (size_t i = 0; i < ARRAY_SIZE(files); i++) {
		if (!strcmp(type, files[i])) {
			return true;
		}
	}
	return false;
}

static bool
all_plain(struct wlr_data_source *source)
{
	char **type;
	wl_array_for_each(type, &source->mime_types) {
		if (!is_plain(*type)) {
			return false;
		}
	}
	return true;
}

static bool
sensitive(struct wlr_data_source *source)
{
	char **type;
	wl_array_for_each(type, &source->mime_types) {
		if (is_file(*type) || !strcmp(*type, PASSWORD)) {
			return true;
		}
	}
	return false;
}

/* Another app must not take files because this one names them. A copy keeps its plain types, and the mark of a password. */
static void
strip(struct wlr_data_source *source, bool copy)
{
	char **types = source->mime_types.data;
	size_t kept = 0, all = source->mime_types.size / sizeof(*types);
	for (size_t i = 0; i < all; i++) {
		if (copy ? !is_plain(types[i]) && strcmp(types[i], PASSWORD) : is_file(types[i])) {
			free(types[i]);
		} else {
			types[kept++] = types[i];
		}
	}
	source->mime_types.size = kept * sizeof(*types);
}

/* An app can ask for types that it wasn't offered. So this looks once more. */
static void
lent_send(struct wlr_data_source *source, const char *type, int fd)
{
	if (held.source && is_plain(type)) {
		wlr_data_source_send(held.source, type, fd);
	} else {
		close(fd);
	}
}

static const struct wlr_data_source_impl lent_impl = { .send = lent_send };

static struct wlr_data_source *
lend(struct wlr_data_source *source)
{
	struct wlr_data_source *lent = calloc(1, sizeof(*lent));
	if (!lent) {
		return NULL;
	}
	wlr_data_source_init(lent, &lent_impl);
	char **type;
	wl_array_for_each(type, &source->mime_types) {
		char *name = is_plain(*type) ? strdup(*type) : NULL;
		char **slot = name ? wl_array_add(&lent->mime_types, sizeof(*slot)) : NULL;
		if (slot) {
			*slot = name;
		} else {
			free(name);
		}
	}
	if (!lent->mime_types.size) {
		wlr_data_source_destroy(lent);
		return NULL;
	}
	return lent;
}

static void
let_go(void)
{
	struct wlr_data_source *lent = held.lent;
	wl_list_remove(&held.destroy.link);
	held.source = NULL;
	held.lent = NULL;
	wlr_data_source_destroy(lent);		/* what the app was offered ends with it */
}

static void
release(void)
{
	if (held.source) {
		server.seat.wlr_seat->selection_source = held.source;
		let_go();
	}
}

static void
handle_held_destroy(struct wl_listener *listener, void *data)
{
	struct wlr_seat *seat = server.seat.wlr_seat;
	if (seat->selection_source == held.lent) {
		seat->selection_source = NULL;
	}
	let_go();
}

static void
hold(struct wl_client *client)
{
	struct wlr_seat *seat = server.seat.wlr_seat;
	const struct wlr_security_context_v1_state *context = sealed(client);
	bool own = theirs.source && theirs.client == client;
	assert(!held.source);
	if (!seat->selection_source || !context || own) {
		return;
	}
	bool open = may_read(context) && !sensitive(seat->selection_source);
	if (!open || !all_plain(seat->selection_source)) {
		held.source = seat->selection_source;
		held.destroy.notify = handle_held_destroy;
		wl_signal_add(&held.source->events.destroy, &held.destroy);
		held.lent = open ? lend(held.source) : NULL;
		seat->selection_source = held.lent;
	}
}

static void
forget(void)
{
	if (theirs.source) {
		wl_list_remove(&theirs.destroy.link);
		theirs.source = NULL;
	}
}

static void
handle_theirs_destroy(struct wl_listener *listener, void *data)
{
	forget();
}

/*
 * An app gets the clipboard when it gets the keyboard, and once more for each data device that it makes while it has it.
 * So the seat has none, or the lent one, for all of that time, not only for the moment.
 */
void
sealed_focus(struct wlr_surface *surface)
{
	struct wlr_seat *seat = server.seat.wlr_seat;
	if (seat->keyboard_state.grab != seat->keyboard_state.default_grab) {
		return;		/* the keyboard stays where it is, for example during a drag */
	}
	release();
	if (theirs.source) {
		strip(theirs.source, true);	/* an app can add types later on */
	}
	hold(surface ? wl_resource_get_client(surface->resource) : NULL);
}

/* The request doesn't say who copied. Its serial does: wlroots only passes on one that this app was given. */
static struct wlr_seat_client *
sealed_copier(struct wlr_seat *seat, uint32_t serial)
{
	struct wlr_seat_client *client;
	wl_list_for_each(client, &seat->clients, link) {
		if (sealed(client->client) && wlr_seat_client_validate_event_serial(client, serial)) {
			return client;
		}
	}
	return NULL;
}

void
sealed_set_selection(struct wlr_data_source *source, uint32_t serial)
{
	struct wlr_seat *seat = server.seat.wlr_seat;
	struct wlr_seat_client *front = seat->keyboard_state.focused_client;
	struct wlr_seat_client *copier = sealed_copier(seat, serial);
	const struct wlr_security_context_v1_state *origin = copier ? sealed(copier->client) : NULL;
	bool out = origin && origin->instance_id && !strncmp(origin->instance_id, COPY_OUT, strlen(COPY_OUT));
	if (copier && (copier != front || (out ? (!source || sensitive(source)) : !may_read(origin)))) {
		wlr_data_source_destroy(source);	/* tells the app that its copy has ended */
		return;
	}
	release();
	if (source && source == seat->selection_source) {
		seat->selection_serial = serial;
		hold(front ? front->client : NULL);
		return;
	}
	forget();
	if (copier && source) {
		strip(source, true);
		theirs.source = source;
		theirs.client = copier->client;
		theirs.destroy.notify = handle_theirs_destroy;
		wl_signal_add(&source->events.destroy, &theirs.destroy);
	}
	const struct wlr_security_context_v1_state *context = front ? sealed(front->client) : NULL;
	if (!source || copier || !context || (may_read(context) && all_plain(source))) {
		wlr_seat_set_selection(seat, source, serial);
		return;
	}
	/* Something else copied while the app is in front. Clipboard managers hear of all of it, the app of the plain types. */
	wlr_seat_set_selection(seat, NULL, serial);
	seat->keyboard_state.focused_client = NULL;
	wlr_seat_set_selection(seat, source, serial);
	seat->keyboard_state.focused_client = front;
	hold(front->client);
	if (held.lent) {
		/* An app hears of a copy when it gets the keyboard. */
		struct wlr_surface *surface = seat->keyboard_state.focused_surface;
		struct wlr_keyboard *keyboard = seat->keyboard_state.keyboard;
		wlr_seat_keyboard_clear_focus(seat);
		wlr_seat_keyboard_enter(seat, surface, NULL, 0, keyboard ? &keyboard->modifiers : NULL);
	}
}

void
sealed_drag(struct wlr_drag *drag)
{
	if (drag->source && drag->seat_client && sealed(drag->seat_client->client)) {
		strip(drag->source, false);
	}
}

/* What is dragged is open to every window on its way, not only to the one where it's dropped. */
bool
sealed_takes_drag(struct wlr_surface *surface)
{
	struct wlr_drag *drag = server.seat.wlr_seat->drag;
	struct wl_client *client = wl_resource_get_client(surface->resource);
	return !drag || !sealed(client) || (drag->seat_client && drag->seat_client->client == client);
}

/* Text that is only selected goes to other apps without a copy. */
bool
sealed_allows(const struct wlr_security_context_v1_state *context, const char *protocol)
{
	return !context->sandbox_engine || strcmp(context->sandbox_engine, SEALED)
		|| strcmp(protocol, "zwp_primary_selection_device_manager_v1");
}

/* The launch service only opens such windows on a server that says so, with the name of its display. */
void
sealed_init(const char *display)
{
	if (setenv("PACIFIC_SEALED", display, true) < 0) {
		wlr_log_errno(WLR_ERROR, "unable to set PACIFIC_SEALED");
	}
}

void
sealed_finish(void)
{
	release();
	forget();
}
