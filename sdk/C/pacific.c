/* pacific.c - what pacific.h promises, on GTK 3, cairo and Wayland.
 *
 * It uses the style sheet, colours, icons and menu bar of the Python PacificKit, so that an app looks the same in either.
 * build.sh writes the colours to style/ next to the library.
 */
#define _GNU_SOURCE
#include <dlfcn.h>
#include <errno.h>
#include <gdk/gdkwayland.h>
#include <gtk-layer-shell.h>
#include <gtk/gtk.h>
#include <glib-unix.h>
#include <math.h>
#include <string.h>
#include <unistd.h>
#include "pacific.h"
#include "symbols.h"
#include "userfiles.h"
#define API __attribute__((visibility("default")))

int pacific_glass_start(void); /* ../../glass/client.c */
int pacific_glass_set(GdkWindow *window, const int *rows, int count);
void pacific_glass_clear(GdkWindow *window);

enum { LIGHT = 12, PITCH = 20, CORNER = 10, SAMPLES = 4096 }; /* the same as in pacifickit/titlebar.py */
static const double NONE[4];

typedef struct { void (*call)(void *); void *data; } Hook;
typedef struct { pk_window *window; int64_t id; guint tick; gint64 start, last; bool (*frame)(void *, double); void *data; } Motion;
typedef struct { pk_window *window; int64_t id; int32_t kind; bool seen, quiet, accessibility_hidden; GtkWidget *widget, *cage; /* cage: the small window a control that can scroll lies in */ char *title; int64_t count; } Control;
struct pk_window {
	GtkWidget *window, *box, *bar, *lights, *canvas;
	pk_window_events on;
	void *owner;
	uint32_t style;
	GHashTable *controls;
	GList *motions;
	GtkCssProvider *shadow;
	double glass[5], tint[4];
	int frosted[10];
	bool edited, over_lights, gone, leaving;
	double beak, aim[2];
	int beak_edge, wanted_edge;
	int pressed_light, clicks, held;
	GdkEventKey *pressing; /* while the program is told of it */
	GtkIMContext *typing; /* puts an accent and a letter together */
	GString *typed;
	gint64 input, draw_began;
	bool asked; /* a new picture was asked for since the input */
	guint unmoved;
	GBytes *peeked; /* the files that hang on the pointer, as soon as they are known */
	gpointer peeks; /* their drag, only to compare */
	GdkAtom dropped; /* the form that was asked for at the drop */
	guint left;
	float draws[SAMPLES], inputs[SAMPLES];
	int64_t drawn, answered, late;
};
struct pk_text { PangoLayout *layout; double smallest_size; PangoAttrList *marks; char *plain; double blur, down, shade; cairo_surface_t *shadow; int shadow_for; };
struct pk_image { GdkPixbuf *picture; cairo_surface_t *ready, *half[8]; /* each half the size of the one before */ char *symbol; double size; struct pk_mark *mark; };

static GtkApplication *app;
static GMenu *bar;
static GPtrArray *hooks;
static GtkCssProvider *provider;
static GHashTable *palette;
static GSettings *desktop;
static double (*turn)(void);
static GList *windows;
static GtkWidget *measures[9];

/* ---------------------------------------------------------------- the application */
API int32_t pk_version(void) { return PK_VERSION; }

static int32_t look_wanted;
API bool pk_dark(void) {
	if (look_wanted)
		return look_wanted == 2;
	if (!desktop)
		return false;
	g_autofree char *now = g_settings_get_string(desktop, "color-scheme");
	return !strcmp(now, "prefer-dark");
}

API uint32_t pk_features(void) { return (pacific_glass_start() ? PK_GLASS : 0) | (gtk_layer_is_supported() ? PK_LAYERS : 0); }

static char *resource(const char *name) {
	Dl_info self;
	dladdr((void *)pk_version, &self);
	g_autofree char *real = g_canonicalize_filename(self.dli_fname, NULL), *folder = g_path_get_dirname(real);
	return g_build_filename(folder, "style", name, NULL);
}

static void redraw_all(void) {
	for (GList *w = windows; w; w = w->next)
		gtk_widget_queue_draw(((pk_window *)w->data)->window);
}

static void apply_style(void) {
	g_autofree char *name = g_strdup_printf("%s%s.css", pk_dark() ? "dark" : "light", pacific_glass_start() ? "-glass" : "");
	g_autofree char *path = resource(name), *text = NULL;
	if (!g_file_get_contents(path, &text, NULL, NULL)) {
		g_warning("PacificKit's style is missing: %s", path);
		return;
	}
	GdkScreen *screen = gdk_screen_get_default();
	if (provider) {
		gtk_style_context_remove_provider_for_screen(screen, GTK_STYLE_PROVIDER(provider));
		g_object_unref(provider);
	}
	provider = gtk_css_provider_new();
	gtk_css_provider_load_from_data(provider, text, -1, NULL);
	gtk_style_context_add_provider_for_screen(screen, GTK_STYLE_PROVIDER(provider), GTK_STYLE_PROVIDER_PRIORITY_USER + 20);
	g_object_set(gtk_settings_get_default(), "gtk-application-prefer-dark-theme", pk_dark(), NULL);
	g_hash_table_remove_all(palette);
	g_auto(GStrv) lines = g_strsplit(text, "\n", 0);
	for (char **line = lines; *line; line++) {
		char key[40], value[60];
		GdkRGBA *rgba = g_new0(GdkRGBA, 1);
		if (sscanf(*line, "@define-color pk_%39s %59[^;];", key, value) == 2 && gdk_rgba_parse(rgba, value))
			g_hash_table_insert(palette, g_strdup(key), rgba);
		else
			g_free(rgba);
	}
}

static void appearance_changed(void) {
	apply_style();
	for (guint n = 0; n < hooks->len; n++)
		((Hook *)hooks->pdata[n])->call(((Hook *)hooks->pdata[n])->data);
	redraw_all();
}

API void pk_appearance(int32_t wanted) {
	bool was = pk_dark();
	look_wanted = wanted;
	if (pk_dark() != was)
		appearance_changed();
}

API void pk_on_appearance(void (*call)(void *), void *data) {
	Hook *hook = g_new(Hook, 1);
	*hook = (Hook){ call, data };
	g_ptr_array_add(hooks, hook);
}

API bool pk_color(const char *name, double rgba[4]) {
	GdkRGBA *found = palette ? g_hash_table_lookup(palette, name) : NULL;
	if (found)
		memcpy(rgba, found, sizeof(double[4]));
	return found != NULL;
}

/* Swift and other languages put work for the main thread into libdispatch's main queue. */
typedef struct { GSource source; gpointer tag; int wakes; void (*drain)(void *); } MainQueue;
/* Timers belong to the program's own run loop. turn() runs those that are due, and says when the next one is. Somebody's timer may open
 * an alert, which has a main loop of its own, so this must happen while a source is dispatched and not while the loop gets ready.
 * Whatever runs may set a timer. So after each thing that happened, and when nothing else waits, it is asked once more. */
static bool turned;
static gint64 turn_due = -1;
static gboolean turn_prepare(GSource *source, gint *timeout) {
	if (!turn || (turned && turn_due < 0)) {
		*timeout = -1;
		return !!turn && !turned;
	}
	gint64 wait = turned ? (turn_due - g_get_monotonic_time() + 999) / 1000 : 0;
	*timeout = (gint)CLAMP(wait, 0, 3600000);
	return wait <= 0;
}
static gboolean turn_check(GSource *source) { return turn && turn_due >= 0 && g_get_monotonic_time() >= turn_due; } /* not because of what is about to run: that comes first */
static gboolean turn_dispatch(GSource *source, GSourceFunc call, gpointer data) {
	turned = true;
	double wait = turn();
	turn_due = wait < 0 ? -1 : g_get_monotonic_time() + (gint64)(MIN(wait, 3600) * G_USEC_PER_SEC);
	return G_SOURCE_CONTINUE;
}
static GSourceFuncs turn_functions = { turn_prepare, turn_check, turn_dispatch };
static gboolean woke_prepare(GSource *source, gint *timeout) { *timeout = -1; return FALSE; }
static gboolean woke_check(GSource *source) { turned = false; return FALSE; }
static gboolean woke_dispatch(GSource *source, GSourceFunc call, gpointer data) { return G_SOURCE_CONTINUE; }
static GSourceFuncs woke_functions = { woke_prepare, woke_check, woke_dispatch };

static gboolean queue_prepare(GSource *source, gint *timeout) { *timeout = -1; return FALSE; }
static gboolean queue_check(GSource *source) {
	MainQueue *queue = (MainQueue *)source;
	return queue->tag && g_source_query_unix_fd(source, queue->tag);
}
static gboolean queue_dispatch(GSource *source, GSourceFunc call, gpointer data) {
	MainQueue *queue = (MainQueue *)source;
	uint64_t times;
	if (queue->wakes >= 0 && read(queue->wakes, &times, sizeof times) < 0 && errno != EAGAIN)
		return G_SOURCE_REMOVE;
	queue->drain(NULL);
	return G_SOURCE_CONTINUE;
}
static GSourceFuncs queue_functions = { queue_prepare, queue_check, queue_dispatch };

static int (*given_handle)(void);
static void (*given_drain)(void *);
API void pk_main_queue(int (*handle)(void), void (*drain)(void *)) { given_handle = handle, given_drain = drain; }
static void attach_main_queue(void) {
	int (*handle)(void) = given_handle ? given_handle : dlsym(RTLD_DEFAULT, "_dispatch_get_main_queue_handle_4CF");
	MainQueue *queue = (MainQueue *)g_source_new(&queue_functions, sizeof(MainQueue));
	queue->drain = given_drain ? given_drain : dlsym(RTLD_DEFAULT, "_dispatch_main_queue_callback_4CF");
	queue->wakes = handle && queue->drain ? handle() : -1;
	if (queue->wakes >= 0)
		queue->tag = g_source_add_unix_fd((GSource *)queue, queue->wakes, G_IO_IN);
	g_source_set_can_recurse((GSource *)queue, TRUE);
	g_source_attach((GSource *)queue, NULL);
	GSource *after = g_source_new(&turn_functions, sizeof(GSource)), *woke = g_source_new(&woke_functions, sizeof(GSource));
	g_source_set_priority(after, G_PRIORITY_DEFAULT + 1), g_source_set_priority(woke, G_MININT); /* it has to see every round */
	g_source_set_can_recurse(after, TRUE), g_source_set_can_recurse(woke, TRUE);
	g_source_attach(after, NULL), g_source_attach(woke, NULL);
}
API void pk_on_turn(double (*call)(void)) { turn = call; }

/* Foundation takes the home folder from the list of users. Everything else here goes by $HOME, and so do tests and boxes. */
extern void _swift_stdlib_overrideUnsafeArgvArgc(char **argv, int argc) __attribute__((weak));
__attribute__((constructor)) static void home(int argc, char **argv) {
	const char *home = getenv("HOME");
	if (!home || !*home || !_swift_stdlib_overrideUnsafeArgvArgc)
		return;
	/* Swift finds a program's arguments next to the environment, and setenv moves that away. So it is told where they are. */
	_swift_stdlib_overrideUnsafeArgvArgc(argv, argc);
	setenv("CFFIXED_USER_HOME", home, 1); /* also over what a program before this one left */
}

API bool pk_start(const char *identifier, const char *name) {
	if (app)
		return true;
	g_set_prgname(identifier);
	g_set_application_name(name);
	if (!gtk_init_check(NULL, NULL))
		return false;
	hooks = g_ptr_array_new();
	palette = g_hash_table_new_full(g_str_hash, g_str_equal, g_free, g_free);
	GSettingsSchema *schema = g_settings_schema_source_lookup(g_settings_schema_source_get_default(), "org.gnome.desktop.interface", TRUE);
	if (schema) {
		desktop = g_settings_new("org.gnome.desktop.interface");
		g_signal_connect(desktop, "changed::color-scheme", appearance_changed, NULL);
		g_settings_schema_unref(schema);
	}
	GtkSettings *settings = gtk_settings_get_default();
	if (g_file_test("/usr/share/icons/WhiteSur/index.theme", G_FILE_TEST_EXISTS))
		g_object_set(settings, "gtk-icon-theme-name", "WhiteSur", NULL);
	g_object_set(settings, "gtk-font-name", "Inter 10", "gtk-theme-name", "Adwaita", NULL);
	g_autofree char *symbols = resource("symbols"), *drawings = resource("symbols.txt");
	pk_mark_file(drawings);
	gtk_icon_theme_append_search_path(gtk_icon_theme_get_default(), symbols);
	apply_style();
	app = gtk_application_new(identifier, G_APPLICATION_NON_UNIQUE);
	g_application_register(G_APPLICATION(app), NULL, NULL);
	/* Pacific's menu bar looks for an app's menus under its name. A second copy of the app gets the name after the first one. */
	GDBusConnection *bus = g_application_get_dbus_connection(G_APPLICATION(app));
	if (bus)
		g_bus_own_name_on_connection(bus, identifier, G_BUS_NAME_OWNER_FLAGS_NONE, NULL, NULL, NULL, NULL);
	bar = g_menu_new();
	gtk_application_set_menubar(app, G_MENU_MODEL(bar));
	attach_main_queue();
	return true;
}

static int depth;
static bool quitting;
API void pk_run(void) {
	depth++;
	while (!quitting)
		g_main_context_iteration(NULL, TRUE);
	depth--;
}
/* One round of the main loop, for a window that has to be answered first. */
API void pk_turn(void) { g_main_context_iteration(NULL, TRUE); }
API void pk_quit(void) { quitting = true; g_main_context_wakeup(NULL); }

static gboolean run_later(gpointer data) {
	Hook *hook = data;
	hook->call(hook->data);
	return G_SOURCE_REMOVE;
}
API void pk_later(void (*call)(void *), void *data, double seconds) {
	Hook *hook = g_new(Hook, 1);
	*hook = (Hook){ call, data };
	g_timeout_add_full(G_PRIORITY_DEFAULT, (guint)(MAX(seconds, 0) * 1000), run_later, hook, g_free);
}
API void pk_open_url(const char *url) { gtk_show_uri_on_window(NULL, url, GDK_CURRENT_TIME, NULL); }
API void pk_sound_bell(void) { gdk_display_beep(gdk_display_get_default()); }

/* ---------------------------------------------------------------- windows */
static void add_class(GtkWidget *widget, const char *name) { gtk_style_context_add_class(gtk_widget_get_style_context(widget), name); }

static void rounded(cairo_t *cr, double x, double y, double w, double h, double r) {
	r = MAX(0, MIN(r, MIN(w / 2, h / 2)));
	cairo_new_sub_path(cr);
	cairo_arc(cr, x + w - r, y + r, r, -M_PI / 2, 0);
	cairo_arc(cr, x + w - r, y + h - r, r, 0, M_PI / 2);
	cairo_arc(cr, x + r, y + h - r, r, M_PI / 2, M_PI);
	cairo_arc(cr, x + r, y + r, r, M_PI, 3 * M_PI / 2);
	cairo_close_path(cr);
}

/* Nautica OS puts its own title bar over other apps' windows. Then ours would be a second one. As in pacifickit. */
static bool framed(void) { return g_strcmp0(g_getenv("PACIFIC_FRAMED"), "1") == 0; }
static bool square(pk_window *w) { return (framed() && w->style & PK_TITLED) || (pk_window_state(w) & (PK_ZOOMED | PK_FULL)) || (w->style & PK_SCREEN); }

/* A popover: a round sheet with a beak that points at what it belongs to. beak is its place along that edge. */
enum { BEAK = 14 };
static bool frost(pk_window *w);
/* A quiet one has no beak and is only as large as its glass, so it can grow and shrink while somebody types elsewhere. */
static void draw_quiet(GtkWidget *box, cairo_t *cr, pk_window *w) {
	double x = BEAK + w->glass[0], y = BEAK + w->glass[1], W = w->glass[2], H = w->glass[3], r = w->glass[4], paper[4] = { 1, 1, 1, 1 };
	if (W <= 0 || H <= 0)
		return;
	cairo_rectangle(cr, 0, 0, gtk_widget_get_allocated_width(box), gtk_widget_get_allocated_height(box));
	rounded(cr, x, y, W, H, r);
	cairo_set_fill_rule(cr, CAIRO_FILL_RULE_EVEN_ODD);
	cairo_save(cr);
	cairo_clip(cr); /* the shadow lies around it, not under the glass */
	for (int n = 6; n; n--) {
		rounded(cr, x - n, y - n + 2, W + 2 * n, H + 2 * n, r + n);
		cairo_set_source_rgba(cr, 0, 0, 0, .024);
		cairo_fill(cr);
	}
	cairo_restore(cr);
	cairo_new_path(cr);
	rounded(cr, x, y, W, H, r);
	if (!frost(w) && pk_color("window", paper)) {
		cairo_set_source_rgba(cr, paper[0], paper[1], paper[2], 1);
		cairo_fill_preserve(cr);
	}
	cairo_set_line_width(cr, 1);
	cairo_set_source_rgba(cr, pk_dark() ? 1 : 0, pk_dark() ? 1 : 0, pk_dark() ? 1 : 0, .16);
	cairo_stroke(cr);
}
static gboolean draw_popover(GtkWidget *box, cairo_t *cr, pk_window *w) {
	if (w->style & PK_QUIET) {
		draw_quiet(box, cr, w);
		return FALSE;
	}
	double W = gtk_widget_get_allocated_width(box) - 2 * BEAK, H = gtk_widget_get_allocated_height(box) - 2 * BEAK, r = 11, half = 9, high = 9, at = w->beak;
	for (int pass = 0; pass < 2; pass++) {
		cairo_save(cr);
		cairo_translate(cr, BEAK, BEAK);
		at = CLAMP(at, r + half + 2, (w->beak_edge < 2 ? W : H) - r - half - 2);
		cairo_new_sub_path(cr);
		cairo_arc(cr, r, r, r, M_PI, 3 * M_PI / 2);
		if (w->beak_edge == 0)
			cairo_line_to(cr, at - half, 0), cairo_line_to(cr, at - 1.5, -high), cairo_curve_to(cr, at - .8, -high - 1, at + .8, -high - 1, at + 1.5, -high), cairo_line_to(cr, at + half, 0);
		cairo_arc(cr, W - r, r, r, -M_PI / 2, 0);
		if (w->beak_edge == 3)
			cairo_line_to(cr, W, at - half), cairo_line_to(cr, W + high, at), cairo_line_to(cr, W, at + half);
		cairo_arc(cr, W - r, H - r, r, 0, M_PI / 2);
		if (w->beak_edge == 1)
			cairo_line_to(cr, at + half, H), cairo_line_to(cr, at + 1.5, H + high), cairo_curve_to(cr, at + .8, H + high + 1, at - .8, H + high + 1, at - 1.5, H + high), cairo_line_to(cr, at - half, H);
		cairo_arc(cr, r, H - r, r, M_PI / 2, M_PI);
		if (w->beak_edge == 2)
			cairo_line_to(cr, 0, at + half), cairo_line_to(cr, -high, at), cairo_line_to(cr, 0, at - half);
		cairo_close_path(cr);
		double paper[4] = { 1, 1, 1, 1 };
		if (!pass) {
			/* a soft shadow: the same shape a few times, wider and weaker */
			cairo_path_t *shape = cairo_copy_path(cr);
			for (int n = 4; n; n--) {
				cairo_new_path(cr);
				cairo_append_path(cr, shape);
				cairo_set_line_width(cr, n * 3);
				cairo_set_line_join(cr, CAIRO_LINE_JOIN_ROUND);
				cairo_set_source_rgba(cr, 0, 0, 0, .035);
				cairo_stroke(cr);
			}
			cairo_path_destroy(shape);
		} else {
			pk_color("window", paper);
			cairo_set_source_rgba(cr, paper[0], paper[1], paper[2], 1);
			cairo_fill_preserve(cr);
			cairo_set_line_width(cr, 1);
			cairo_set_source_rgba(cr, pk_dark() ? 1 : 0, pk_dark() ? 1 : 0, pk_dark() ? 1 : 0, .16);
			cairo_stroke(cr);
		}
		cairo_restore(cr);
	}
	return FALSE;
}
static void close_window(pk_window *w) {
	if (w->style & PK_POPOVER && !(w->style & PK_QUIET) && gtk_widget_get_visible(w->window)) { /* it held the pointer and the keys; without this they never come back */
		gtk_grab_remove(w->window);
		gdk_seat_ungrab(gdk_display_get_default_seat(gtk_widget_get_display(w->window)));
	}
	gtk_widget_destroy(w->window);
}
static gboolean close_later(gpointer data) {
	pk_window *w = data;
	if (g_list_find(windows, w) && !w->gone)
		close_window(w);
	return G_SOURCE_REMOVE;
}
static void popover_gone(pk_window *w) {
	if (w->gone || w->leaving)
		return;
	w->leaving = true;
	if (!w->on.should_close || w->on.should_close(w->owner))
		g_idle_add_full(G_PRIORITY_DEFAULT, close_later, w, NULL);
	w->leaving = false;
}
static gboolean popover_press(GtkWidget *window, GdkEventButton *event, pk_window *w) {
	/* Everything that is pressed while it is open comes here. */
	GdkWindow *own = gtk_widget_get_window(window);
	double x = event->x, y = event->y;
	for (GdkWindow *at = event->window; at && at != own; at = gdk_window_get_parent(at)) {
		int dx, dy;
		gdk_window_get_position(at, &dx, &dy);
		x += dx, y += dy;
		if (!gdk_window_get_parent(at) || gdk_window_get_toplevel(event->window) != own)
			goto outside;
	}
	if (x >= BEAK && y >= BEAK && x < gdk_window_get_width(own) - BEAK && y < gdk_window_get_height(own) - BEAK)
		return FALSE;
outside:
	popover_gone(w);
	return TRUE;
}
static gboolean popover_lost(GtkWidget *window, GdkEvent *event, pk_window *w) { popover_gone(w); return FALSE; }
static void popover_moved(GdkWindow *surface, GdkRectangle *flipped, GdkRectangle *final, gboolean over_x, gboolean over_y, pk_window *w) {
	if (w->beak_edge < 2) {
		w->beak = w->aim[0] - final->x - BEAK;
		w->beak_edge = over_y ? !w->wanted_edge : w->wanted_edge;
	} else {
		w->beak = w->aim[1] - final->y - BEAK;
		w->beak_edge = over_x ? 5 - w->wanted_edge : w->wanted_edge;
	}
	gtk_widget_queue_draw(w->window);
}
API void pk_window_child(pk_window *w, pk_window *parent) {
	gtk_window_set_transient_for(GTK_WINDOW(w->window), GTK_WINDOW(parent->window));
	gtk_window_set_modal(GTK_WINDOW(w->window), TRUE);
	gtk_window_set_destroy_with_parent(GTK_WINDOW(w->window), TRUE);
	gtk_window_set_type_hint(GTK_WINDOW(w->window), GDK_WINDOW_TYPE_HINT_DIALOG);
	gtk_window_set_skip_taskbar_hint(GTK_WINDOW(w->window), TRUE);
}
API void pk_popover_show(pk_window *w, pk_window *parent, double x, double y, double width, double height, int32_t edge) {
	static const struct { GdkGravity there, here; GdkAnchorHints flips; } places[4] = {
		{ GDK_GRAVITY_SOUTH, GDK_GRAVITY_NORTH, GDK_ANCHOR_FLIP_Y | GDK_ANCHOR_SLIDE_X }, { GDK_GRAVITY_NORTH, GDK_GRAVITY_SOUTH, GDK_ANCHOR_FLIP_Y | GDK_ANCHOR_SLIDE_X },
		{ GDK_GRAVITY_EAST, GDK_GRAVITY_WEST, GDK_ANCHOR_FLIP_X | GDK_ANCHOR_SLIDE_Y }, { GDK_GRAVITY_WEST, GDK_GRAVITY_EAST, GDK_ANCHOR_FLIP_X | GDK_ANCHOR_SLIDE_Y } };
	edge = CLAMP(edge, 0, 3); /* the popover is 0 below, 1 above, 2 right of, 3 left of the place */
	w->wanted_edge = w->beak_edge = edge;
	int left = 0, top = 0;
	gtk_widget_translate_coordinates(parent->canvas, parent->window, 0, 0, &left, &top);
	GdkRectangle place = { left + (int)x, top + (int)y, MAX(1, (int)width), MAX(1, (int)height) };
	w->aim[0] = place.x + place.width / 2., w->aim[1] = place.y + place.height / 2.;
	GtkWindow *window = GTK_WINDOW(w->window);
	gtk_window_set_transient_for(window, GTK_WINDOW(parent->window));
	gtk_window_set_attached_to(window, parent->window);
	gtk_window_set_destroy_with_parent(window, TRUE);
	gtk_widget_realize(w->window);
	GdkWindow *surface = gtk_widget_get_window(w->window);
	GtkRequisition size;
	gtk_widget_get_preferred_size(w->window, NULL, &size);
	gtk_window_resize(window, MAX(1, size.width), MAX(1, size.height));
	gdk_window_resize(surface, MAX(1, size.width), MAX(1, size.height));
	w->beak = edge < 2 ? size.width / 2. - BEAK : size.height / 2. - BEAK;
	g_signal_connect(surface, "moved-to-rect", G_CALLBACK(popover_moved), w);
	int gap = w->style & PK_QUIET ? BEAK : BEAK - 11;
	gdk_window_move_to_rect(surface, &place, places[edge].there, places[edge].here, places[edge].flips, edge == 2 ? -gap : edge == 3 ? gap : 0, edge == 0 ? -gap : edge == 1 ? gap : 0);
	if (w->style & PK_QUIET) { /* the keys stay where they are */
		gtk_window_set_accept_focus(window, FALSE);
		gtk_widget_show(w->window);
		return;
	}
	g_signal_connect(window, "button-press-event", G_CALLBACK(popover_press), w);
	g_signal_connect(window, "grab-broken-event", G_CALLBACK(popover_lost), w);
	gtk_widget_show(w->window);
	gtk_grab_add(w->window);
	g_autoptr(GdkEvent) event = gtk_get_current_event();
	gdk_seat_grab(gdk_display_get_default_seat(gtk_widget_get_display(w->window)), surface, GDK_SEAT_CAPABILITY_ALL, TRUE, NULL, event, NULL, NULL);
	gtk_window_set_focus(window, NULL);
}

/* Tells the compositor which part is glass, in pixel rows as glass/client.c wants them. */
static bool frost(pk_window *w) {
	GdkWindow *surface = gtk_widget_get_window(w->window);
	if (!surface || !pacific_glass_start())
		return false;
	int x = 0, y = 0;
	if (w->canvas)
		gtk_widget_translate_coordinates(w->canvas, w->window, 0, 0, &x, &y);
	int bx = 0, by = 0, all_w = 0, all_h = 0, corner = 0;
	if (w->box && !(w->style & (PK_CLEAR | PK_SCREEN)) && !square(w)) { /* glass that reaches a corner of the window keeps to its shape */
		gtk_widget_translate_coordinates(w->box, w->window, 0, 0, &bx, &by);
		all_w = gtk_widget_get_allocated_width(w->box), all_h = gtk_widget_get_allocated_height(w->box), corner = CORNER;
	}
	int shape[10] = { x + w->glass[0], y + w->glass[1], w->glass[2], w->glass[3], w->glass[4], bx, by, all_w, all_h, corner };
	if (!memcmp(shape, w->frosted, sizeof shape))
		return true;
	int radius = MAX(0, MIN(shape[4], MIN(shape[2], shape[3]) / 2)), low = shape[1] + shape[3], count = 0;
	int first = MAX(shape[1] + radius, corner ? MIN(by + corner, low) : 0), last = MAX(first, MIN(low - radius, corner ? by + all_h - corner : low));
	g_autofree int *rows = g_new(int, 4 * (first - shape[1] + MAX(0, low - last) + 1));
	for (int at = shape[1]; at < low; at++) {
		if (at == first && last > first) {
			int row[4] = { shape[0], first, shape[2], last - first };
			memcpy(rows + 4 * count++, row, sizeof row);
			at = last;
			if (at >= low)
				break;
		}
		int n = MIN(at - shape[1], low - 1 - at), inset = n < radius ? n ? (int)round(radius - sqrt(radius * radius - pow(radius - n - .5, 2))) : radius : 0;
		int left = shape[0] + inset, right = shape[0] + shape[2] - inset, m = MIN(at - by, by + all_h - 1 - at);
		if (corner && m < corner) {
			int cut = m > 0 ? (int)round(corner - sqrt(corner * corner - pow(corner - m - .5, 2))) : corner;
			left = MAX(left, bx + cut), right = MIN(right, bx + all_w - cut);
		}
		if (right > left) {
			int row[4] = { left, at, right - left, 1 };
			memcpy(rows + 4 * count++, row, sizeof row);
		}
	}
	pacific_glass_set(surface, rows, count);
	memcpy(w->frosted, shape, sizeof shape);
	return true;
}

static void set_color(cairo_t *cr, const double c[4]) { cairo_set_source_rgba(cr, c[0], c[1], c[2], c[3]); }

static gboolean draw_shape(GtkWidget *box, cairo_t *cr, pk_window *w) {
	int width = gtk_widget_get_allocated_width(box), height = gtk_widget_get_allocated_height(box);
	if (!square(w)) {
		rounded(cr, 0, 0, width, height, CORNER);
		cairo_clip(cr); /* only for the paper: GTK restores cr after every handler, so the bar has its own corners in the style sheet and draw_canvas clips too */
	}
	double paper[4] = { 1, 1, 1, 1 };
	if (!(w->style & (PK_CLEAR | PK_SCREEN)) && pk_color("window", paper)) {
		set_color(cr, paper);
		if (w->glass[2] > 0 && frost(w)) {
			/* leave the glass open */
			int x = 0, y = 0;
			gtk_widget_translate_coordinates(w->canvas, box, 0, 0, &x, &y);
			cairo_rectangle(cr, 0, 0, width, height);
			rounded(cr, x + w->glass[0], y + w->glass[1], w->glass[2], w->glass[3], w->glass[4]);
			cairo_set_fill_rule(cr, CAIRO_FILL_RULE_EVEN_ODD);
			cairo_fill(cr);
			cairo_set_fill_rule(cr, CAIRO_FILL_RULE_WINDING);
		} else {
			cairo_paint(cr);
		}
	}
	return FALSE;
}

static gboolean draw_edge(GtkWidget *box, cairo_t *cr, pk_window *w) {
	if (square(w) || (w->style & PK_CLEAR))
		return FALSE;
	rounded(cr, .5, .5, gtk_widget_get_allocated_width(box) - 1, gtk_widget_get_allocated_height(box) - 1, CORNER - .5);
	cairo_set_source_rgba(cr, 1, 1, 1, pk_dark() ? .13 : .5);
	cairo_set_line_width(cr, 1);
	cairo_stroke(cr);
	return FALSE;
}

static gboolean draw_canvas(GtkWidget *canvas, cairo_t *cr, pk_window *w) {
	if (!gtk_cairo_should_draw_window(cr, gtk_layout_get_bin_window(GTK_LAYOUT(canvas))))
		return FALSE;
	gint64 began = g_get_monotonic_time();
	double width = gtk_widget_get_allocated_width(canvas), height = gtk_widget_get_allocated_height(canvas);
	if (w->glass[2] > 0) {
		double tint[4];
		memcpy(tint, w->tint, sizeof tint);
		if (!frost(w))
			tint[3] = 1 - (1 - tint[3]) * .15;
		cairo_save(cr);
		if (!square(w) && !(w->style & (PK_CLEAR | PK_SCREEN))) {
			int x = 0, y = 0;
			gtk_widget_translate_coordinates(canvas, w->box, 0, 0, &x, &y);
			rounded(cr, -x, -y, gtk_widget_get_allocated_width(w->box), gtk_widget_get_allocated_height(w->box), CORNER);
			cairo_clip(cr);
		}
		rounded(cr, w->glass[0], w->glass[1], w->glass[2], w->glass[3], w->glass[4]);
		set_color(cr, tint);
		cairo_fill(cr);
		cairo_restore(cr);
	}
	if (w->on.draw) {
		cairo_save(cr);
		if (!square(w) && !(w->style & (PK_CLEAR | PK_SCREEN))) {
			/* keep to the window's corners, if this drawing comes near one */
			int x = 0, y = 0;
			gtk_widget_translate_coordinates(canvas, w->box, 0, 0, &x, &y);
			double all_w = gtk_widget_get_allocated_width(w->box), all_h = gtk_widget_get_allocated_height(w->box), left, top, right, low;
			cairo_clip_extents(cr, &left, &top, &right, &low);
			bool side = left + x < CORNER || right + x > all_w - CORNER, end = low + y > all_h - CORNER || top + y < CORNER;
			if (side && end) {
				rounded(cr, -x, -y, all_w, all_h, CORNER);
				cairo_clip(cr);
			}
		}
		w->on.draw(w->owner, (pk_context *)cr, width, height);
		cairo_restore(cr);
	}
	w->draws[w->drawn++ % SAMPLES] = (g_get_monotonic_time() - began) / 1000.;
	return FALSE;
}

static void after_paint(GdkFrameClock *clock, pk_window *w) {
	if (w->input) {
		w->inputs[w->answered++ % SAMPLES] = (g_get_monotonic_time() - w->input) / 1000.;
		w->input = 0;
	}
}

static uint32_t modifiers(guint state) {
	return (state & GDK_SHIFT_MASK ? PK_SHIFT : 0) | (state & GDK_CONTROL_MASK ? PK_CONTROL : 0) | (state & GDK_MOD1_MASK ? PK_OPTION : 0) |
	       (state & (GDK_SUPER_MASK | GDK_MOD4_MASK) ? PK_COMMAND : 0);
}

/* Everything that the input set off is done. If it asked for no new picture, there is nothing to measure. */
static gboolean unmoved(gpointer data) {
	pk_window *w = data;
	w->unmoved = 0;
	if (!w->asked)
		w->input = 0;
	return G_SOURCE_REMOVE;
}
static void stamp(pk_window *w) {
	if (w->input)
		return;
	w->input = g_get_monotonic_time();
	w->asked = false;
	if (!w->unmoved)
		w->unmoved = g_idle_add_full(G_PRIORITY_LOW, unmoved, w, NULL);
}

static gboolean button(GtkWidget *canvas, GdkEventButton *event, pk_window *w) {
	if (event->window != gtk_layout_get_bin_window(GTK_LAYOUT(canvas)))
		return FALSE;
	stamp(w);
	bool down = event->type != GDK_BUTTON_RELEASE;
	if (down) {
		w->clicks = event->type == GDK_2BUTTON_PRESS ? 2 : event->type == GDK_3BUTTON_PRESS ? 3 : 1;
		gtk_window_set_focus(GTK_WINDOW(w->window), NULL);
	}
	if (w->on.pointer)
		w->on.pointer(w->owner, down ? PK_DOWN : PK_UP, event->button, event->x, event->y, w->clicks, modifiers(event->state));
	return TRUE;
}
static gboolean motion(GtkWidget *canvas, GdkEventMotion *event, pk_window *w) {
	if (event->window != gtk_layout_get_bin_window(GTK_LAYOUT(canvas)))
		return FALSE;
	int held = event->state & GDK_BUTTON1_MASK ? 1 : event->state & GDK_BUTTON3_MASK ? 3 : 0;
	if (held)
		stamp(w);
	if (w->on.pointer)
		w->on.pointer(w->owner, held ? PK_DRAG : PK_MOVE, held, event->x, event->y, 0, modifiers(event->state));
	return FALSE;
}
static gboolean leave(GtkWidget *canvas, GdkEventCrossing *event, pk_window *w) {
	/* Onto a control or a page in the canvas: the pointer is over the view that has it now, and no longer over the one before. */
	if (w->on.pointer)
		w->on.pointer(w->owner, event->detail == GDK_NOTIFY_INFERIOR ? PK_MOVE : PK_LEAVE, 0, event->x, event->y, 0, modifiers(event->state));
	return FALSE;
}
static gboolean scrolled(GtkWidget *canvas, GdkEventScroll *event, pk_window *w) {
	double dx = 0, dy = 0;
	if (!gdk_event_get_scroll_deltas((GdkEvent *)event, &dx, &dy)) {
		dy = event->direction == GDK_SCROLL_DOWN ? 1 : event->direction == GDK_SCROLL_UP ? -1 : 0;
		dx = event->direction == GDK_SCROLL_RIGHT ? 1 : event->direction == GDK_SCROLL_LEFT ? -1 : 0;
	}
	stamp(w);
	if (w->on.scroll)
		w->on.scroll(w->owner, event->x, event->y, dx, dy);
	return TRUE;
}
static gboolean pinched(GtkWidget *canvas, GdkEvent *event, pk_window *w) {
	static double turned;
	if (event->type != GDK_TOUCHPAD_PINCH || !w->on.pinch)
		return FALSE;
	GdkEventTouchpadPinch *two = &event->touchpad_pinch;
	turned = two->phase == GDK_TOUCHPAD_GESTURE_PHASE_BEGIN ? 0 : turned + two->angle_delta;
	stamp(w);
	w->on.pinch(w->owner, two->phase == GDK_TOUCHPAD_GESTURE_PHASE_BEGIN ? 0 : two->phase == GDK_TOUCHPAD_GESTURE_PHASE_UPDATE ? 1 : 2, two->x, two->y, two->phase == GDK_TOUCHPAD_GESTURE_PHASE_BEGIN ? 1 : two->scale, turned);
	return TRUE;
}
static gboolean tell_key(GtkWidget *window, GdkEventKey *event, pk_window *w) {
	uint32_t with = modifiers(event->state) | (w->held == event->hardware_keycode ? PK_REPEAT : 0);
	w->held = event->hardware_keycode;
	gunichar letter = gdk_keyval_to_unicode(event->keyval);
	char text[8] = "";
	if (letter && !g_unichar_iscntrl(letter))
		text[g_unichar_to_utf8(letter, text)] = 0;
	if (w->typing) {
		g_string_truncate(w->typed, 0);
		if (gtk_im_context_filter_keypress(w->typing, event)) {
			/* nothing yet after an accent; the next letter brings both */
			bool used = !w->typed->len || (w->on.key && w->on.key(w->owner, event->keyval, w->typed->str, with));
			memset(w->typed->str, 0, w->typed->allocated_len); /* it may be part of a password */
			g_string_truncate(w->typed, 0);
			return used;
		}
	}
	return w->on.key && w->on.key(w->owner, event->keyval, text, with);
}
static gboolean key(GtkWidget *window, GdkEventKey *event, pk_window *w) {
	stamp(w);
	w->pressing = event;
	bool used = tell_key(window, event, w);
	if (g_list_find(windows, w)) /* the key may have closed it */
		w->pressing = NULL;
	return used;
}
API bool pk_window_shortcut(pk_window *w) { return w->pressing && gtk_window_activate_key(GTK_WINDOW(w->window), w->pressing); }
static gboolean key_up(GtkWidget *window, GdkEventKey *event, pk_window *w) {
	if (w->held == event->hardware_keycode)
		w->held = 0;
	if (w->typing)
		gtk_im_context_filter_keypress(w->typing, event);
	return FALSE;
}
static void composed(GtkIMContext *typing, const char *text, pk_window *w) { g_string_append(w->typed, text); }

static gboolean closing(GtkWidget *window, GdkEvent *event, pk_window *w) { return w->on.should_close && !w->on.should_close(w->owner); }

static void destroyed(GtkWidget *window, pk_window *w) {
	w->gone = true;
	windows = g_list_remove(windows, w);
	while (w->motions)
		pk_window_stop(w, ((Motion *)w->motions->data)->id);
	if (w->unmoved)
		g_source_remove(w->unmoved);
	if (w->left)
		g_source_remove(w->left);
	g_clear_pointer(&w->peeked, g_bytes_unref);
	void (*closed)(void *) = w->on.closed;
	void *owner = w->owner;
	g_hash_table_destroy(w->controls);
	g_clear_object(&w->typing);
	if (w->typed)
		g_string_free(w->typed, TRUE);
	g_clear_object(&w->shadow);
	g_free(w);
	if (closed)
		closed(owner);
}
static void unmapped(GtkWidget *window, pk_window *w) {
	if (gtk_widget_get_window(window))
		pacific_glass_clear(gtk_widget_get_window(window));
	memset(w->frosted, 0, sizeof w->frosted);
}
static gboolean state_changed(GtkWidget *window, GdkEvent *event, pk_window *w) {
	if (w->lights)
		gtk_widget_queue_draw(w->lights);
	if (w->on.changed)
		w->on.changed(w->owner);
	return FALSE;
}
static void resized(GtkWidget *canvas, GdkRectangle *size, pk_window *w) {
	if (w->on.changed)
		w->on.changed(w->owner);
}
static void realized(GtkWidget *window, pk_window *w) { g_signal_connect(gtk_widget_get_frame_clock(window), "after-paint", G_CALLBACK(after_paint), w); }
static void unrealized(GtkWidget *window, pk_window *w) { g_signal_handlers_disconnect_by_data(gtk_widget_get_frame_clock(window), w); }

/* The lights, as pacifickit/titlebar.py draws them */
static gboolean draw_lights(GtkWidget *area, cairo_t *cr, pk_window *w) {
	static const unsigned FILL[3] = { 0xff5f57, 0xfebc2e, 0x28c840 }, EDGE[3] = { 0xe2463f, 0xdfa023, 0x1dad2b }, MARK[3] = { 0x7e0a08, 0x8f5a14, 0x0c5f15 };
	bool dark = pk_dark(), active = gtk_window_is_active(GTK_WINDOW(w->window));
#define RGB(c) cairo_set_source_rgb(cr, ((c) >> 16 & 255) / 255., ((c) >> 8 & 255) / 255., ((c) & 255) / 255.)
	for (int n = 0; n < 3; n++) {
		bool usable = n != 2 || (w->style & PK_RESIZABLE), live = (active || w->over_lights) && usable;
		cairo_save(cr);
		cairo_translate(cr, n * PITCH + LIGHT / 2., gtk_widget_get_allocated_height(area) / 2.);
		cairo_arc(cr, 0, 0, LIGHT / 2., 0, 2 * M_PI);
		RGB(live ? EDGE[n] : dark ? 0x626269u : 0xc3c3c8u);
		cairo_fill(cr);
		cairo_arc(cr, 0, 0, LIGHT / 2. - .5, 0, 2 * M_PI);
		RGB(live ? FILL[n] : dark ? 0x55555bu : 0xd5d5d9u);
		cairo_fill(cr);
		if (w->pressed_light == n + 1) {
			cairo_arc(cr, 0, 0, LIGHT / 2., 0, 2 * M_PI);
			cairo_set_source_rgba(cr, 0, 0, 0, .22);
			cairo_fill(cr);
		}
		RGB(MARK[n]);
		cairo_scale(cr, LIGHT / 14., LIGHT / 14.); /* the signs are drawn for a light of 14 */
		cairo_set_line_width(cr, 1.5);
		cairo_set_line_cap(cr, CAIRO_LINE_CAP_ROUND);
		if (w->over_lights && usable) {
			if (n == 0) {
				cairo_move_to(cr, -2.6, -2.6); cairo_line_to(cr, 2.6, 2.6);
				cairo_move_to(cr, 2.6, -2.6); cairo_line_to(cr, -2.6, 2.6);
				cairo_stroke(cr);
			} else if (n == 1) {
				cairo_move_to(cr, -3.3, 0); cairo_line_to(cr, 3.3, 0);
				cairo_stroke(cr);
			} else {
				bool full = pk_window_state(w) & PK_FULL;
				double near = full ? -.6 : -3.4, far = full ? -4.6 : 1.5;
				for (int half = 0; half < 2; half++) {
					cairo_move_to(cr, near, near); cairo_line_to(cr, far, near); cairo_line_to(cr, near, far);
					cairo_close_path(cr);
					cairo_fill(cr);
					cairo_rotate(cr, M_PI);
				}
			}
		} else if (n == 0 && w->edited && live) {
			cairo_arc(cr, 0, 0, 2.2, 0, 2 * M_PI);
			cairo_fill(cr);
		}
		cairo_restore(cr);
	}
	return FALSE;
}
static gboolean lights_event(GtkWidget *area, GdkEvent *event, pk_window *w) {
	if (event->type == GDK_ENTER_NOTIFY || event->type == GDK_LEAVE_NOTIFY)
		w->over_lights = event->type == GDK_ENTER_NOTIFY;
	else if ((event->type == GDK_BUTTON_PRESS || event->type == GDK_BUTTON_RELEASE) && event->button.button == 1) {
		int at = (int)floor(event->button.x / PITCH), hit = event->button.x >= 0 && at < 3 && event->button.x - at * PITCH <= LIGHT ? at + 1 : 0;
		if (event->type == GDK_BUTTON_PRESS)
			w->pressed_light = hit;
		else if (w->pressed_light) {
			bool same = hit == w->pressed_light;
			w->pressed_light = 0;
			gtk_widget_queue_draw(area);
			if (same && hit == 1)
				gtk_window_close(GTK_WINDOW(w->window));
			else if (same && hit == 2)
				gtk_window_iconify(GTK_WINDOW(w->window));
			else if (same && (w->style & PK_RESIZABLE)) {
				if (event->button.state & GDK_MOD1_MASK) pk_window_zoom(w); else pk_window_full(w, !(pk_window_state(w) & PK_FULL));
			}
			return TRUE;
		}
	} else
		return FALSE;
	gtk_widget_queue_draw(area);
	return TRUE;
}

/* An ordinary titlebar has no surface of its own in GTK, so clicks on it reach the window. */
static double grip[2];
static gboolean bar_event(GtkWidget *window, GdkEvent *event, pk_window *w) {
	if (event->any.window != gtk_widget_get_window(window) || !w->bar)
		return FALSE;
	static bool held;
	if (event->type == GDK_BUTTON_PRESS || event->type == GDK_2BUTTON_PRESS) {
		int x, y;
		gtk_widget_translate_coordinates(window, w->bar, (int)event->button.x, (int)event->button.y, &x, &y);
		held = event->button.button == 1 && x >= 0 && y >= 0 && x < gtk_widget_get_allocated_width(w->bar) && y < gtk_widget_get_allocated_height(w->bar);
		if (held && event->type == GDK_2BUTTON_PRESS) {
			held = false;
			pk_window_zoom(w);
		}
		grip[0] = event->button.x_root, grip[1] = event->button.y_root;
	} else if (event->type == GDK_BUTTON_RELEASE)
		held = false;
	else if (event->type == GDK_MOTION_NOTIFY && held && MAX(fabs(event->motion.x_root - grip[0]), fabs(event->motion.y_root - grip[1])) >= 3) {
		held = false;
		gtk_window_begin_move_drag(GTK_WINDOW(window), 1, (int)event->motion.x_root, (int)event->motion.y_root, event->motion.time);
	}
	return FALSE;
}

/* GTK still draws and dispatches pointer input to internal children. Exclude them
 * from ordinary enumeration, including GtkContainerAccessible and Tab order. */
typedef GtkLayout PacificCanvas;
typedef GtkLayoutClass PacificCanvasClass;
G_DEFINE_TYPE(PacificCanvas, pacific_canvas, GTK_TYPE_LAYOUT)
typedef struct { GtkCallback visit; gpointer data; } CanvasWalk;
static void canvas_visit(GtkWidget *child, gpointer data) {
	CanvasWalk *walk = data;
	if (!g_object_get_data(G_OBJECT(child), "pk-internal"))
		walk->visit(child, walk->data);
}
static void canvas_forall(GtkContainer *container, gboolean internal, GtkCallback visit, gpointer data) {
	CanvasWalk walk = { visit, data };
	GTK_CONTAINER_CLASS(pacific_canvas_parent_class)->forall(container, internal,
		internal ? visit : canvas_visit, internal ? data : &walk);
}
static void pacific_canvas_class_init(PacificCanvasClass *klass) {
	GTK_CONTAINER_CLASS(klass)->forall = canvas_forall;
}
static void pacific_canvas_init(PacificCanvas *canvas) {}

static void free_control(gpointer data) {
	Control *c = data;
	if (c->kind == PK_FOREIGN) { /* it belongs to somebody else and outlives the window */
		GtkWidget *around = gtk_widget_get_parent(c->widget);
		if (around && (around == c->cage || around == c->window->canvas)) /* and not in another window by now */
			gtk_container_remove(GTK_CONTAINER(around), c->widget);
		g_object_unref(c->widget);
		if (c->cage && !c->window->gone)
			gtk_widget_destroy(c->cage);
	} else if (!c->window->gone)
		gtk_widget_destroy(c->cage ? c->cage : c->widget);
	g_free(c->title);
	g_free(c);
}

static void takes_drops(pk_window *w);
API pk_window *pk_window_new(const char *title, double width, double height, uint32_t style, const pk_window_events *events, void *owner) {
	pk_window *w = g_new0(pk_window, 1);
	if (events)
		memcpy(&w->on, events, MIN(events->size, sizeof w->on));
	w->owner = owner;
	w->style = style;
	w->controls = g_hash_table_new_full(g_int64_hash, g_int64_equal, NULL, free_control);
	w->window = style & PK_POPOVER ? gtk_window_new(GTK_WINDOW_POPUP) : gtk_application_window_new(app);
	GtkWindow *window = GTK_WINDOW(w->window);
	if (!(style & PK_POPOVER))
		gtk_application_window_set_show_menubar(GTK_APPLICATION_WINDOW(window), FALSE);
	gtk_window_set_title(window, title);
	GdkVisual *visual = gdk_screen_get_rgba_visual(gdk_screen_get_default());
	if (visual)
		gtk_widget_set_visual(w->window, visual);
	if (style & (PK_SCREEN | PK_PANEL)) {
		add_class(w->window, "pk-layer");
		gtk_window_set_decorated(window, FALSE);
		if (gtk_layer_is_supported()) {
			gtk_layer_init_for_window(window);
			gtk_layer_set_namespace(window, g_get_prgname());
			gtk_layer_set_layer(window, style & PK_SCREEN ? GTK_LAYER_SHELL_LAYER_OVERLAY : GTK_LAYER_SHELL_LAYER_TOP);
			gtk_layer_set_keyboard_mode(window, style & PK_QUIET ? GTK_LAYER_SHELL_KEYBOARD_MODE_NONE : style & PK_SCREEN ? GTK_LAYER_SHELL_KEYBOARD_MODE_EXCLUSIVE : GTK_LAYER_SHELL_KEYBOARD_MODE_ON_DEMAND);
			if (style & PK_SCREEN) {
				for (int edge = 0; edge < GTK_LAYER_SHELL_EDGE_ENTRY_NUMBER; edge++)
					gtk_layer_set_anchor(window, edge, TRUE);
				gtk_layer_set_exclusive_zone(window, -1);
			}
		} else if (style & PK_SCREEN)
			gtk_window_fullscreen(window);
	} else if (style & PK_POPOVER) {
		add_class(w->window, "pk-window");
		add_class(w->window, "pk-popover");
		gtk_window_set_decorated(window, FALSE);
	} else {
		add_class(w->window, "pk-window");
		if (!(framed() && style & PK_TITLED)) {
			GtkWidget *nothing = gtk_box_new(GTK_ORIENTATION_HORIZONTAL, 0);
			add_class(nothing, "pk-void");
			gtk_window_set_titlebar(window, nothing); /* keeps GTK's shadow and resize edges */
		}
		gtk_window_set_position(window, GTK_WIN_POS_CENTER);
	}
	w->box = gtk_box_new(GTK_ORIENTATION_VERTICAL, 0);
	gtk_container_add(GTK_CONTAINER(window), w->box);
	if (style & PK_TITLED && !framed()) {
		if (!(style & PK_UNIFIED)) {
			w->bar = gtk_header_bar_new();
			add_class(w->bar, "pk-title");
			gtk_header_bar_set_title(GTK_HEADER_BAR(w->bar), title);
			gtk_header_bar_set_has_subtitle(GTK_HEADER_BAR(w->bar), FALSE);
		}
		w->lights = gtk_event_box_new();
		gtk_event_box_set_visible_window(GTK_EVENT_BOX(w->lights), FALSE);
		gtk_widget_set_size_request(w->lights, 2 * PITCH + LIGHT, LIGHT + 4);
		gtk_widget_set_valign(w->lights, GTK_ALIGN_CENTER);
		gtk_widget_add_events(w->lights, GDK_ENTER_NOTIFY_MASK | GDK_LEAVE_NOTIFY_MASK | GDK_BUTTON_PRESS_MASK | GDK_BUTTON_RELEASE_MASK);
		g_signal_connect(w->lights, "draw", G_CALLBACK(draw_lights), w);
		g_signal_connect(w->lights, "event", G_CALLBACK(lights_event), w);
		if (w->bar) {
			gtk_header_bar_pack_start(GTK_HEADER_BAR(w->bar), w->lights);
			gtk_box_pack_start(GTK_BOX(w->box), w->bar, FALSE, FALSE, 0);
		}
	}
	w->canvas = g_object_new(pacific_canvas_get_type(), NULL);
	add_class(w->canvas, "pk-canvas");
	gtk_widget_set_size_request(w->canvas, (int)width, (int)height);
	gtk_widget_add_events(w->canvas, GDK_BUTTON_PRESS_MASK | GDK_BUTTON_RELEASE_MASK | GDK_POINTER_MOTION_MASK | GDK_LEAVE_NOTIFY_MASK | GDK_SCROLL_MASK | GDK_SMOOTH_SCROLL_MASK | GDK_TOUCHPAD_GESTURE_MASK);
	gtk_box_pack_start(GTK_BOX(w->box), w->canvas, TRUE, TRUE, 0);
	if (style & PK_POPOVER)
		g_object_set(w->canvas, "margin", BEAK, NULL);
	if (w->lights && !w->bar)
		gtk_layout_put(GTK_LAYOUT(w->canvas), w->lights, 12, 10);
	gtk_window_set_resizable(window, (style & PK_RESIZABLE) || (style & PK_SCREEN));
	gtk_widget_add_events(w->window, GDK_BUTTON_PRESS_MASK | GDK_BUTTON_RELEASE_MASK | GDK_BUTTON1_MOTION_MASK);
	g_signal_connect(w->box, "draw", style & PK_POPOVER ? G_CALLBACK(draw_popover) : G_CALLBACK(draw_shape), w);
	if (!(style & PK_POPOVER))
		g_signal_connect_after(w->box, "draw", G_CALLBACK(draw_edge), w);
	g_signal_connect(w->canvas, "draw", G_CALLBACK(draw_canvas), w);
	g_signal_connect(w->canvas, "button-press-event", G_CALLBACK(button), w);
	g_signal_connect(w->canvas, "button-release-event", G_CALLBACK(button), w);
	g_signal_connect(w->canvas, "motion-notify-event", G_CALLBACK(motion), w);
	g_signal_connect(w->canvas, "leave-notify-event", G_CALLBACK(leave), w);
	g_signal_connect(w->canvas, "scroll-event", G_CALLBACK(scrolled), w);
	g_signal_connect(w->canvas, "event", G_CALLBACK(pinched), w);
	g_signal_connect(w->canvas, "size-allocate", G_CALLBACK(resized), w);
	if (w->on.drop)
		takes_drops(w);
	g_signal_connect(window, "event", G_CALLBACK(bar_event), w);
	g_signal_connect(window, "key-press-event", G_CALLBACK(key), w);
	g_signal_connect(window, "key-release-event", G_CALLBACK(key_up), w);
	if (style & PK_SCREEN && !(style & PK_QUIET)) {
		w->typing = gtk_im_context_simple_new();
		w->typed = g_string_new(NULL);
		g_signal_connect(w->typing, "commit", G_CALLBACK(composed), w);
	}
	g_signal_connect(window, "delete-event", G_CALLBACK(closing), w);
	g_signal_connect(window, "destroy", G_CALLBACK(destroyed), w);
	g_signal_connect(window, "unmap", G_CALLBACK(unmapped), w);
	g_signal_connect(window, "window-state-event", G_CALLBACK(state_changed), w);
	g_signal_connect(window, "notify::is-active", G_CALLBACK(state_changed), w);
	g_signal_connect(window, "realize", G_CALLBACK(realized), w);
	g_signal_connect(window, "unrealize", G_CALLBACK(unrealized), w);
	gtk_widget_show_all(w->box);
	windows = g_list_append(windows, w);
	return w;
}

static gboolean let_shrink(gpointer data) {
	pk_window *w = data;
	if (g_list_find(windows, w) && !w->gone) {
		int *least = g_object_get_data(G_OBJECT(w->window), "pk-minimum");
		gtk_widget_set_size_request(w->canvas, least ? least[0] : 80, least ? least[1] : 40);
	}
	return G_SOURCE_REMOVE;
}
API void pk_window_show(pk_window *w) {
	gtk_window_present(GTK_WINDOW(w->window));
	if (w->style & PK_RESIZABLE)
		g_timeout_add(250, let_shrink, w); /* the first size was a request, from now on it may get smaller */
}
API void pk_window_hide(pk_window *w) { gtk_widget_hide(w->window); }
API void pk_window_close(pk_window *w) { close_window(w); }
API void pk_window_title(pk_window *w, const char *title) {
	gtk_window_set_title(GTK_WINDOW(w->window), title);
	if (w->bar)
		gtk_header_bar_set_title(GTK_HEADER_BAR(w->bar), title);
}
API void pk_window_edited(pk_window *w, bool edited) {
	w->edited = edited;
	if (w->lights)
		gtk_widget_queue_draw(w->lights);
}
API void pk_window_resize(pk_window *w, double width, double height) {
	if (!(w->style & PK_RESIZABLE) || !gtk_widget_get_mapped(w->window))
		gtk_widget_set_size_request(w->canvas, (int)width, (int)height);
	if (w->style & PK_RESIZABLE && gtk_widget_get_mapped(w->window)) {
		let_shrink(w); /* a size asked for right after the window opened may be smaller, too */
		gtk_window_resize(GTK_WINDOW(w->window), (int)width, (int)height + (w->bar ? gtk_widget_get_allocated_height(w->bar) : 0));
	}
}
API void pk_window_minimum(pk_window *w, double width, double height) {
	int *least = g_new(int, 2);
	least[0] = (int)width, least[1] = (int)height;
	g_object_set_data_full(G_OBJECT(w->window), "pk-minimum", least, g_free);
	if (gtk_widget_get_mapped(w->window) && (w->style & PK_RESIZABLE))
		gtk_widget_set_size_request(w->canvas, least[0], least[1]);
}
API void pk_window_size(pk_window *w, double *width, double *height) {
	*width = gtk_widget_get_allocated_width(w->canvas);
	*height = gtk_widget_get_allocated_height(w->canvas);
}
API void pk_window_minimize(pk_window *w) { gtk_window_iconify(GTK_WINDOW(w->window)); }
API void pk_window_zoom(pk_window *w) {
	if (w->style & PK_RESIZABLE)
		(pk_window_state(w) & PK_ZOOMED ? gtk_window_unmaximize : gtk_window_maximize)(GTK_WINDOW(w->window));
}
API void pk_window_full(pk_window *w, bool full) { (full ? gtk_window_fullscreen : gtk_window_unfullscreen)(GTK_WINDOW(w->window)); }
API void pk_window_drag(pk_window *w) {
	GdkEvent *event = gtk_get_current_event();
	if (event && event->type == GDK_BUTTON_PRESS)
		gtk_window_begin_move_drag(GTK_WINDOW(w->window), event->button.button, (int)event->button.x_root, (int)event->button.y_root, event->button.time);
	else if (event && event->type == GDK_MOTION_NOTIFY)
		gtk_window_begin_move_drag(GTK_WINDOW(w->window), 1, (int)event->motion.x_root, (int)event->motion.y_root, event->motion.time);
	if (event)
		gdk_event_free(event);
}
API void pk_window_above(pk_window *w, bool above) {
	if (gtk_layer_is_layer_window(GTK_WINDOW(w->window)))
		return;
	gtk_window_set_keep_above(GTK_WINDOW(w->window), above);
	/* Wayland lets a program order only its own windows: a child stays above its parent. */
	GtkWindow *front = above ? gtk_application_get_active_window(app) : NULL;
	if (front && front != GTK_WINDOW(w->window) && !gtk_window_get_transient_for(GTK_WINDOW(w->window)))
		gtk_window_set_transient_for(GTK_WINDOW(w->window), front);
}
API void pk_window_resizable(pk_window *w, bool may) {
	if (gtk_window_get_resizable(GTK_WINDOW(w->window)) == may)
		return;
	w->style = may ? w->style | PK_RESIZABLE : w->style & ~PK_RESIZABLE;
	gtk_window_set_resizable(GTK_WINDOW(w->window), may);
	gtk_widget_queue_draw(w->window);
}
API void pk_window_lights(pk_window *w, double x, double y) {
	if (w->lights && !w->bar)
		gtk_layout_move(GTK_LAYOUT(w->canvas), w->lights, (int)x, (int)y);
}
API void *pk_window_native(pk_window *w) { return w->window; }
API uint32_t pk_window_state(pk_window *w) {
	GdkWindow *surface = gtk_widget_get_window(w->window);
	GdkWindowState s = surface ? gdk_window_get_state(surface) : 0;
	return (gtk_window_is_active(GTK_WINDOW(w->window)) ? PK_ACTIVE : 0) | (s & (GDK_WINDOW_STATE_MAXIMIZED | GDK_WINDOW_STATE_TILED) ? PK_ZOOMED : 0) |
	       (s & GDK_WINDOW_STATE_FULLSCREEN ? PK_FULL : 0) | (gtk_widget_get_mapped(w->window) ? PK_VISIBLE : 0);
}
API void pk_window_redraw(pk_window *w) {
	w->asked = true;
	gtk_widget_queue_draw(w->glass[2] > 0 ? w->window : w->canvas);
}
API bool pk_window_picture(pk_window *w, const char *path) {
	int width = gtk_widget_get_allocated_width(w->box), height = gtk_widget_get_allocated_height(w->box), scale = gtk_widget_get_scale_factor(w->box);
	cairo_surface_t *surface = cairo_image_surface_create(CAIRO_FORMAT_ARGB32, width * scale, height * scale);
	cairo_surface_set_device_scale(surface, scale, scale);
	cairo_t *cr = cairo_create(surface);
	gtk_widget_draw(w->box, cr);
	bool ok = cairo_surface_write_to_png(surface, path) == CAIRO_STATUS_SUCCESS;
	cairo_destroy(cr);
	cairo_surface_destroy(surface);
	return ok;
}

/* ---------------------------------------------------------------- effects */
API void pk_window_glass(pk_window *w, double x, double y, double width, double height, double radius, const double tint[4]) {
	double area[5] = { x, y, width, height, radius };
	if (!memcmp(area, w->glass, sizeof area) && (!tint || !memcmp(tint, w->tint, sizeof w->tint)))
		return;
	memcpy(w->glass, area, sizeof area);
	memcpy(w->tint, tint ? tint : NONE, sizeof w->tint);
	if (width <= 0)
		unmapped(w->window, w);
	if (w->style & PK_POPOVER && w->style & PK_QUIET) { /* clicks beside it belong to what is under it */
		cairo_region_t *shape = cairo_region_create_rectangle(&(cairo_rectangle_int_t){ BEAK + (int)x, BEAK + (int)y, MAX(0, (int)width), MAX(0, (int)height) });
		gtk_widget_input_shape_combine_region(w->window, shape);
		cairo_region_destroy(shape);
	}
	gtk_widget_queue_draw(w->window);
}
API void pk_window_opacity(pk_window *w, double opacity) { gtk_widget_set_opacity(w->window, opacity); }
API void pk_window_shadow(pk_window *w, double radius, double down, double opacity) {
	if (!w->shadow) {
		w->shadow = gtk_css_provider_new();
		gtk_style_context_add_provider_for_screen(gdk_screen_get_default(), GTK_STYLE_PROVIDER(w->shadow), GTK_STYLE_PROVIDER_PRIORITY_USER + 30);
		g_autofree char *name = g_strdup_printf("pk-window-%p", (void *)w);
		gtk_widget_set_name(w->window, name);
	}
	char dark[G_ASCII_DTOSTR_BUF_SIZE];
	g_ascii_formatd(dark, sizeof dark, "%.3f", CLAMP(opacity, 0, 1));
	g_autofree char *css = g_strdup_printf("#%s decoration { margin: 7px; box-shadow: 0 %dpx %dpx rgba(0,0,0,%s); }", gtk_widget_get_name(w->window), (int)down, (int)radius, dark);
	gtk_css_provider_load_from_data(w->shadow, css, -1, NULL);
}

static gboolean tick(GtkWidget *widget, GdkFrameClock *clock, gpointer data) {
	Motion *m = data;
	gint64 now = gdk_frame_clock_get_frame_time(clock), interval = 0;
	if (!m->start)
		m->start = now;
	gdk_frame_clock_get_refresh_info(clock, now, &interval, NULL);
	if (m->last && now - m->last > interval * 3 / 2)
		m->window->late++;
	m->last = now;
	if (m->frame(m->data, (now - m->start) / 1e6))
		return G_SOURCE_CONTINUE;
	m->window->motions = g_list_remove(m->window->motions, m);
	return G_SOURCE_REMOVE;
}
API void pk_window_animate(pk_window *w, int64_t id, bool (*frame)(void *, double), void *data) {
	pk_window_stop(w, id);
	Motion *m = g_new0(Motion, 1);
	*m = (Motion){ .window = w, .id = id, .frame = frame, .data = data };
	w->motions = g_list_append(w->motions, m);
	m->tick = gtk_widget_add_tick_callback(w->canvas, tick, m, g_free);
}
API void pk_window_stop(pk_window *w, int64_t id) {
	for (GList *l = w->motions; l; l = l->next) {
		Motion *m = l->data;
		if (m->id == id) {
			w->motions = g_list_delete_link(w->motions, l);
			if (w->canvas && GTK_IS_WIDGET(w->canvas))
				gtk_widget_remove_tick_callback(w->canvas, m->tick);
			return;
		}
	}
}

static int by_size(const void *a, const void *b) { return (*(float *)a > *(float *)b) - (*(float *)a < *(float *)b); }
static void summary(const float *all, int64_t count, double *mean, double *worst, double *half, double *most, double *nearly) {
	int n = (int)MIN(count, SAMPLES);
	if (!n)
		return;
	g_autofree float *sorted = g_memdup2(all, n * sizeof(float));
	qsort(sorted, n, sizeof(float), by_size);
	double sum = 0;
	for (int i = 0; i < n; i++)
		sum += sorted[i];
	*mean = sum / n, *worst = sorted[n - 1], *half = sorted[(n - 1) / 2], *most = sorted[(int)((n - 1) * .95)], *nearly = sorted[(int)((n - 1) * .99)];
}
API void pk_window_stats(pk_window *w, pk_frame_stats *out, bool reset) {
	pk_frame_stats s = { .size = out->size, .frames = w->drawn, .inputs = w->answered, .late = w->late };
	summary(w->draws, w->drawn, &s.draw_mean, &s.draw_worst, &s.draw_50, &s.draw_95, &s.draw_99);
	summary(w->inputs, w->answered, &s.input_mean, &s.input_worst, &s.input_50, &s.input_95, &s.input_99);
	memcpy(out, &s, MIN(out->size, sizeof s));
	if (reset)
		w->drawn = w->answered = w->late = 0;
}

/* ---------------------------------------------------------------- drawing */
#define CR ((cairo_t *)c)
static void trace(cairo_t *cr, const double *p, int64_t steps) {
	cairo_new_path(cr);
	for (; steps-- > 0; p += 7) {
		double x, y;
		switch ((int)p[0]) {
		case 0: cairo_move_to(cr, p[1], p[2]); break;
		case 1: cairo_line_to(cr, p[1], p[2]); break;
		case 2:
			if (!cairo_has_current_point(cr))
				cairo_move_to(cr, p[1], p[2]);
			cairo_get_current_point(cr, &x, &y);
			cairo_curve_to(cr, x + 2 * (p[1] - x) / 3, y + 2 * (p[2] - y) / 3, p[3] + 2 * (p[1] - p[3]) / 3, p[4] + 2 * (p[2] - p[4]) / 3, p[3], p[4]);
			break;
		case 3: cairo_curve_to(cr, p[1], p[2], p[3], p[4], p[5], p[6]); break;
		default: cairo_close_path(cr);
		}
	}
}
/* alpha draws into a group, and the matching restore puts the group on the picture. */
static double fades[256];
static int level;
API void pk_save(pk_context *c) {
	cairo_save(CR);
	if (++level < 256)
		fades[level] = -1;
}
API void pk_alpha(pk_context *c, double alpha) {
	if (level < 1 || level > 255)
		return;
	if (fades[level] < 0) {
		cairo_push_group(CR);
		fades[level] = 1;
	}
	fades[level] *= CLAMP(alpha, 0, 1);
}
API void pk_restore(pk_context *c) {
	if (level < 1)
		return;
	if (level < 256 && fades[level] >= 0) {
		cairo_pop_group_to_source(CR);
		cairo_paint_with_alpha(CR, fades[level]);
	}
	level--;
	cairo_restore(CR);
}
API void pk_clip(pk_context *c, const double *path, int64_t steps) { trace(CR, path, steps); cairo_clip(CR); }
API void pk_clip_rect(pk_context *c, double x, double y, double w, double h) { cairo_new_path(CR); cairo_rectangle(CR, x, y, w, h); cairo_clip(CR); }
API void pk_fill_rect(pk_context *c, double x, double y, double w, double h, const double rgba[4]) {
	set_color(CR, rgba);
	cairo_new_path(CR);
	cairo_rectangle(CR, x, y, w, h);
	cairo_fill(CR);
}
API void pk_fill(pk_context *c, const double *path, int64_t steps, const double rgba[4], bool even_odd) {
	trace(CR, path, steps);
	set_color(CR, rgba);
	cairo_set_fill_rule(CR, even_odd ? CAIRO_FILL_RULE_EVEN_ODD : CAIRO_FILL_RULE_WINDING);
	cairo_fill(CR);
	cairo_set_fill_rule(CR, CAIRO_FILL_RULE_WINDING);
}
API void pk_stroke(pk_context *c, const double *path, int64_t steps, double width, const double rgba[4]) {
	trace(CR, path, steps);
	set_color(CR, rgba);
	cairo_set_line_width(CR, width);
	cairo_stroke(CR);
}
API void pk_soft_shadow(pk_context *c, double x, double y, double w, double h, double corner, double blur, const double rgba[4]) {
	int rings = (int)CLAMP(blur, 1, 40);
	for (int n = rings; n > 0; n--) { /* layers that add up to a soft falloff */
		double out = blur * n / rings - blur / 2, share = rgba[3] * 2 * (1 - (n - .5) / rings) / rings;
		rounded(CR, x - out, y - out, w + 2 * out, h + 2 * out, MAX(corner + out, 0));
		cairo_set_source_rgba(CR, rgba[0], rgba[1], rgba[2], share);
		cairo_fill(CR);
	}
}
API bool pk_top_down(pk_context *c) {
	cairo_matrix_t m;
	cairo_get_matrix(CR, &m);
	return m.yy > 0;
}
API void pk_transform(pk_context *c, double a, double b, double cc, double d, double tx, double ty) {
	cairo_matrix_t m;
	cairo_matrix_init(&m, a, b, cc, d, tx, ty);
	cairo_transform(CR, &m);
}

/* ---- layers ---- */
/* Three box blurs come close to a Gaussian. bytes: 1 for a mask, 4 for a picture. */
static void blur_lines(uint8_t *data, int count, int step, int lines, int apart, int bytes, int wide, uint8_t *line) {
	int half = wide / 2, after = wide - half;
	uint32_t factor = (1u << 24) / (uint32_t)wide;
	for (int l = 0; l < lines; l++, data += apart)
		for (int b = 0; b < bytes; b++) {
			uint8_t *p = data + b;
			for (int pass = 0; pass < 3; pass++) {
				uint32_t sum = 0;
				for (int n = 0; n < count; n++)
					line[n] = p[(size_t)n * step];
				for (int n = 0; n < after && n < count; n++)
					sum += line[n];
				for (int n = 0; n < count; n++) {
					p[(size_t)n * step] = (uint8_t)(((uint64_t)sum * factor + (1u << 23)) >> 24);
					if (n + after < count)
						sum += line[n + after];
					if (n - half >= 0)
						sum -= line[n - half];
				}
			}
		}
}
static void blur_surface(cairo_surface_t *s, double spread, int bytes) {
	int w = cairo_image_surface_get_width(s), h = cairo_image_surface_get_height(s), stride = cairo_image_surface_get_stride(s);
	int wide = (int)lround(sqrt(4 * spread * spread + 1));
	if (wide < 2 || w < 1 || h < 1)
		return;
	cairo_surface_flush(s);
	uint8_t *data = cairo_image_surface_get_data(s), *line = g_malloc((size_t)MAX(w, h));
	blur_lines(data, w, bytes, h, stride, bytes, wide, line);
	blur_lines(data, h, stride, w, bytes, bytes, wide, line);
	g_free(line);
	cairo_surface_mark_dirty(s);
}
/* A smaller copy, so that wide blurs stay cheap. tint: only its shape, as a mask. */
static cairo_surface_t *smaller(cairo_surface_t *from, int by, bool mask) {
	int w = cairo_image_surface_get_width(from), h = cairo_image_surface_get_height(from), stride = cairo_image_surface_get_stride(from);
	int sw = (w + by - 1) / by, sh = (h + by - 1) / by, bytes = mask ? 1 : 4;
	cairo_surface_t *to = cairo_image_surface_create(mask ? CAIRO_FORMAT_A8 : CAIRO_FORMAT_ARGB32, sw, sh);
	uint8_t *out = cairo_image_surface_get_data(to);
	const uint8_t *in = cairo_image_surface_get_data(from);
	int out_stride = cairo_image_surface_get_stride(to);
	if (!out || !in)
		return to;
	for (int y = 0; y < sh; y++)
		for (int x = 0; x < sw; x++) {
			uint32_t sum[4] = { 0 };
			int rows = MIN(by, h - y * by), columns = MIN(by, w - x * by);
			for (int v = 0; v < rows; v++) {
				const uint8_t *p = in + (size_t)(y * by + v) * stride + (size_t)(x * by) * 4;
				for (int u = 0; u < columns; u++, p += 4)
					if (mask)
						sum[0] += p[3];
					else
						for (int b = 0; b < 4; b++)
							sum[b] += p[b];
			}
			for (int b = 0; b < bytes; b++)
				out[(size_t)y * out_stride + (size_t)x * bytes + b] = (uint8_t)(sum[b] / (uint32_t)(by * by));
		}
	double across, down, left, top;
	cairo_surface_get_device_scale(from, &across, &down);
	cairo_surface_get_device_offset(from, &left, &top);
	cairo_surface_set_device_scale(to, across / by, down / by);
	cairo_surface_set_device_offset(to, left / by, top / by);
	cairo_surface_mark_dirty(to);
	return to;
}
static int shrink_for(double pixels) { return pixels < 5 ? 1 : pixels < 14 ? 2 : pixels < 36 ? 4 : 8; }

static void recolour(cairo_surface_t *s, const double m[20]) {
	int w = cairo_image_surface_get_width(s), h = cairo_image_surface_get_height(s), stride = cairo_image_surface_get_stride(s);
	float f[20];
	for (int n = 0; n < 20; n++)
		f[n] = (float)m[n];
	uint8_t *data = cairo_image_surface_get_data(s);
	uint32_t last = 0, made = 0;
	if (f[19] > 0)
		last = 1; /* even what is clear gets a colour */
	for (int y = 0; y < h; y++) {
		uint32_t *p = (uint32_t *)(void *)(data + (size_t)y * stride);
		for (int x = 0; x < w; x++) {
			if (p[x] == last) {
				p[x] = made;
				continue;
			}
			uint32_t v = last = p[x];
			float a = (float)(v >> 24) / 255, one = a > 0 ? 1 / (a * 255) : 0, c[4] = { (float)(v >> 16 & 255) * one, (float)(v >> 8 & 255) * one, (float)(v & 255) * one, a }, o[4];
			for (int n = 0; n < 4; n++)
				o[n] = CLAMP(f[n * 5] * c[0] + f[n * 5 + 1] * c[1] + f[n * 5 + 2] * c[2] + f[n * 5 + 3] * c[3] + f[n * 5 + 4], 0, 1);
			float full = o[3] * 255;
			p[x] = made = (uint32_t)(full + .5f) << 24 | (uint32_t)(o[0] * full + .5f) << 16 | (uint32_t)(o[1] * full + .5f) << 8 | (uint32_t)(o[2] * full + .5f);
		}
	}
	cairo_surface_mark_dirty(s);
}
/* Moves every point of the picture to where warp sends it. */
static cairo_surface_t *warp(cairo_surface_t *s, const double m[9]) {
	int w = cairo_image_surface_get_width(s), h = cairo_image_surface_get_height(s), stride = cairo_image_surface_get_stride(s);
	double across, down, left, top;
	cairo_surface_get_device_scale(s, &across, &down);
	cairo_surface_get_device_offset(s, &left, &top);
	cairo_surface_t *to = cairo_image_surface_create(CAIRO_FORMAT_ARGB32, w, h);
	double a = m[4] * m[8] - m[5] * m[7], b = m[5] * m[6] - m[3] * m[8], c = m[3] * m[7] - m[4] * m[6], det = m[0] * a + m[1] * b + m[2] * c;
	if (fabs(det) > 1e-9) {
		double back[9] = { a, m[2] * m[7] - m[1] * m[8], m[1] * m[5] - m[2] * m[4], b, m[0] * m[8] - m[2] * m[6], m[2] * m[3] - m[0] * m[5], c, m[1] * m[6] - m[0] * m[7], m[0] * m[4] - m[1] * m[3] };
		const uint8_t *in = cairo_image_surface_get_data(s);
		uint8_t *out = cairo_image_surface_get_data(to);
		int out_stride = cairo_image_surface_get_stride(to);
		for (int y = 0; y < h; y++)
			for (int x = 0; x < w; x++) {
				double X = (x + .5 - left) / across, Y = (y + .5 - top) / down, d = back[6] * X + back[7] * Y + back[8];
				if (d * det <= 0)
					continue; /* behind the eye */
				double u = (back[0] * X + back[1] * Y + back[2]) / d * across + left - .5, v = (back[3] * X + back[4] * Y + back[5]) / d * down + top - .5;
				int iu = (int)floor(u), iv = (int)floor(v);
				if (iu < -1 || iv < -1 || iu >= w || iv >= h)
					continue;
				float fu = (float)(u - iu), fv = (float)(v - iv), sum[4] = { 0 };
				for (int q = 0; q < 4; q++) {
					int pu = iu + (q & 1), pv = iv + (q >> 1);
					if (pu < 0 || pv < 0 || pu >= w || pv >= h)
						continue;
					float share = (q & 1 ? fu : 1 - fu) * (q >> 1 ? fv : 1 - fv);
					const uint8_t *p = in + (size_t)pv * stride + (size_t)pu * 4;
					for (int n = 0; n < 4; n++)
						sum[n] += share * p[n];
				}
				for (int n = 0; n < 4; n++)
					out[(size_t)y * out_stride + (size_t)x * 4 + n] = (uint8_t)(sum[n] + .5f);
			}
	}
	cairo_surface_set_device_scale(to, across, down);
	cairo_surface_set_device_offset(to, left, top);
	cairo_surface_mark_dirty(to);
	return to;
}

API void pk_layer(pk_context *c, const double box[4]) {
	cairo_save(CR);
	cairo_rectangle(CR, box[0], box[1], box[2], box[3]);
	cairo_clip(CR);
	cairo_push_group(CR);
}
API void pk_layer_end(pk_context *c, const pk_layer_look *given) {
	pk_layer_look look = { 0 };
	memcpy(&look, given, MIN(given->size, sizeof look));
	cairo_pattern_t *group = cairo_pop_group(CR);
	cairo_surface_t *s = NULL;
	cairo_pattern_get_surface(group, &s);
	if (s && cairo_surface_get_type(s) == CAIRO_SURFACE_TYPE_IMAGE && cairo_image_surface_get_format(s) == CAIRO_FORMAT_ARGB32 && cairo_image_surface_get_width(s) > 0 && cairo_image_surface_get_height(s) > 0) {
		double scale = 1, down = 1;
		cairo_surface_get_device_scale(s, &scale, &down);
		cairo_matrix_t at, ctm;
		cairo_get_matrix(CR, &ctm);
		double grown = sqrt(fabs(ctm.xx * ctm.yy - ctm.xy * ctm.yx));
		cairo_pattern_get_matrix(group, &at);
		cairo_surface_flush(s);
		cairo_surface_t *own = NULL;
		if (look.recolour)
			recolour(s, look.matrix);
		if (look.warped) { /* from the caller's coordinates to those of the picture */
			cairo_matrix_t to = at, from = at;
			if (cairo_matrix_invert(&from) == CAIRO_STATUS_SUCCESS) {
				double a[9] = { to.xx, to.xy, to.x0, to.yx, to.yy, to.y0, 0, 0, 1 }, b[9] = { from.xx, from.xy, from.x0, from.yx, from.yy, from.y0, 0, 0, 1 }, half[9] = { 0 }, all[9] = { 0 };
				for (int n = 0; n < 27; n++)
					half[n / 9 * 3 + n % 3] += a[n / 9 * 3 + n / 3 % 3] * look.warp[n / 3 % 3 * 3 + n % 3];
				for (int n = 0; n < 27; n++)
					all[n / 9 * 3 + n % 3] += half[n / 9 * 3 + n / 3 % 3] * b[n / 3 % 3 * 3 + n % 3];
				own = warp(s, all);
			}
		}
		if (look.blur > 0.05) {
			double pixels = look.blur * scale * grown;
			int by = shrink_for(pixels);
			cairo_surface_t *soft = by > 1 ? smaller(own ? own : s, by, false) : NULL;
			blur_surface(soft ? soft : own ? own : s, pixels / by, 4);
			if (soft) {
				g_clear_pointer(&own, cairo_surface_destroy);
				own = soft;
			}
		}
		if (own) {
			cairo_pattern_destroy(group);
			group = cairo_pattern_create_for_surface(own);
			cairo_pattern_set_matrix(group, &at);
			cairo_surface_destroy(own);
			cairo_pattern_get_surface(group, &s);
		}
		if (look.shadow_rgba[3] > 0) {
			double pixels = look.shadow[0] * scale * grown;
			cairo_surface_t *mask = smaller(s, shrink_for(pixels), true);
			blur_surface(mask, pixels / shrink_for(pixels), 1);
			cairo_pattern_t *shape = cairo_pattern_create_for_surface(mask);
			cairo_pattern_set_matrix(shape, &at);
			cairo_save(CR);
			cairo_translate(CR, look.shadow[1], look.shadow[2]);
			cairo_set_source_rgba(CR, look.shadow_rgba[0], look.shadow_rgba[1], look.shadow_rgba[2], look.shadow_rgba[3] * look.opacity);
			cairo_mask(CR, shape);
			cairo_restore(CR);
			cairo_pattern_destroy(shape);
			cairo_surface_destroy(mask);
		}
	}
	static const cairo_operator_t operators[] = { CAIRO_OPERATOR_OVER, CAIRO_OPERATOR_MULTIPLY, CAIRO_OPERATOR_SCREEN, CAIRO_OPERATOR_OVERLAY, CAIRO_OPERATOR_DARKEN, CAIRO_OPERATOR_LIGHTEN, CAIRO_OPERATOR_COLOR_DODGE, CAIRO_OPERATOR_COLOR_BURN, CAIRO_OPERATOR_SOFT_LIGHT, CAIRO_OPERATOR_HARD_LIGHT, CAIRO_OPERATOR_DIFFERENCE, CAIRO_OPERATOR_EXCLUSION, CAIRO_OPERATOR_HSL_HUE, CAIRO_OPERATOR_HSL_SATURATION, CAIRO_OPERATOR_HSL_COLOR, CAIRO_OPERATOR_HSL_LUMINOSITY, CAIRO_OPERATOR_ATOP, CAIRO_OPERATOR_DEST_OVER, CAIRO_OPERATOR_DEST_OUT, CAIRO_OPERATOR_COLOR_BURN, CAIRO_OPERATOR_ADD };
	cairo_set_operator(CR, operators[look.blend >= 0 && look.blend < (int)G_N_ELEMENTS(operators) ? look.blend : 0]);
	cairo_set_source(CR, group);
	if (look.opacity >= 1)
		cairo_paint(CR);
	else
		cairo_paint_with_alpha(CR, MAX(look.opacity, 0));
	cairo_pattern_destroy(group);
	cairo_restore(CR);
}
API void pk_layer_mask(pk_context *c) {
	cairo_pattern_t *mask = cairo_pop_group(CR);
	cairo_restore(CR);
	cairo_pattern_t *group = cairo_pop_group(CR);
	cairo_set_source(CR, group);
	cairo_mask(CR, mask);
	cairo_pattern_destroy(mask);
	cairo_pattern_destroy(group);
	cairo_restore(CR);
}

API void pk_shade_mesh(pk_context *c, const double *path, int64_t steps, const double *p, int64_t count, double line) {
	double x0, y0, x1, y1;
	trace(CR, path, steps);
	if (line > 0) {
		cairo_set_line_width(CR, line);
		cairo_stroke_extents(CR, &x0, &y0, &x1, &y1);
	} else
		cairo_fill_extents(CR, &x0, &y0, &x1, &y1);
	cairo_new_path(CR);
	if (x1 <= x0 || y1 <= y0)
		return;
	cairo_pattern_t *mesh = cairo_pattern_create_mesh();
	for (int64_t n = 0; n < count; n++, p += 24) {
		cairo_mesh_pattern_begin_patch(mesh);
		cairo_mesh_pattern_move_to(mesh, p[0], p[1]);
		for (int k = 1; k < 4; k++)
			cairo_mesh_pattern_line_to(mesh, p[2 * k], p[2 * k + 1]);
		for (int k = 0; k < 4; k++)
			cairo_mesh_pattern_set_corner_color_rgba(mesh, k, p[8 + 4 * k], p[9 + 4 * k], p[10 + 4 * k], p[11 + 4 * k]);
		cairo_mesh_pattern_end_patch(mesh);
	}
	/* The colours become a picture first, since patches have hard edges of their own. */
	cairo_save(CR);
	cairo_rectangle(CR, x0 - 1, y0 - 1, x1 - x0 + 2, y1 - y0 + 2);
	cairo_clip(CR);
	cairo_push_group(CR);
	cairo_set_source(CR, mesh);
	cairo_paint(CR);
	cairo_pop_group_to_source(CR);
	trace(CR, path, steps);
	if (line > 0)
		cairo_stroke(CR);
	else
		cairo_fill(CR);
	cairo_restore(CR);
	cairo_pattern_destroy(mesh);
}

/* ---- text ---- */
static void text_face(PangoFontDescription *font, const pk_run_of_text *run) {
	const char *family = run->family;
	PangoWeight weight = run->weight ? run->weight : PANGO_WEIGHT_NORMAL;
	if (!family || !*family || *family == '.') {
		if (run->design == 1)
			family = "Noto Serif, Serif";
		else if (run->design == 3)
			family = "JetBrains Mono, Monospace";
		else if (run->size >= 20)
			family = "Inter Display, Inter, Sans";
		else if (run->size <= 16 && weight == PANGO_WEIGHT_NORMAL) {
			/* A little extra ink keeps the narrow strokes of small labels legible at 1x. */
			family = "Inter Variable, Inter, Sans";
			weight = 440;
		} else
			family = "Inter, Sans";
	}
	pango_font_description_set_family(font, family);
	pango_font_description_set_weight(font, weight);
	pango_font_description_set_absolute_size(font, run->size * PANGO_SCALE);
	pango_font_description_set_style(font, run->italic ? PANGO_STYLE_ITALIC : PANGO_STYLE_NORMAL);
}
static void mark(PangoAttrList *list, PangoAttribute *attribute, guint from, guint to) {
	attribute->start_index = from, attribute->end_index = to;
	pango_attr_list_insert(list, attribute);
}
API pk_text *pk_text_new(const pk_run_of_text *runs, int64_t count) {
	static PangoContext *context;
	if (!context) {
		context = gdk_pango_context_get();
		/* Keep the same fractional advances for measurement, hit testing and drawing.
		 * Grayscale coverage also works on translucent backgrounds and scaled displays. */
		const cairo_font_options_t *defaults = pango_cairo_context_get_font_options(context);
		cairo_font_options_t *options = defaults ? cairo_font_options_copy(defaults) : cairo_font_options_create();
		cairo_font_options_set_antialias(options, CAIRO_ANTIALIAS_GRAY);
		cairo_font_options_set_hint_style(options, CAIRO_HINT_STYLE_NONE);
		pango_cairo_context_set_font_options(context, options);
		cairo_font_options_destroy(options);
		pango_context_set_round_glyph_positions(context, FALSE);
	}
	pk_text *t = g_new0(pk_text, 1);
	t->marks = pango_attr_list_new();
	GString *all = g_string_new(NULL);
	for (int64_t n = 0; n < count; n++) {
		const pk_run_of_text *run = runs + n;
		guint from = all->len;
		g_string_append(all, run->text ? run->text : "");
		guint to = all->len;
		g_autoptr(PangoFontDescription) font = pango_font_description_new();
		text_face(font, run);
		mark(t->marks, pango_attr_font_desc_new(font), from, to);
		mark(t->marks, pango_attr_foreground_new(run->rgba[0] * 65535, run->rgba[1] * 65535, run->rgba[2] * 65535), from, to);
		mark(t->marks, pango_attr_foreground_alpha_new(MAX(1, run->rgba[3] * 65535)), from, to);
		if (run->spacing)
			mark(t->marks, pango_attr_letter_spacing_new(run->spacing * PANGO_SCALE), from, to);
		if (run->rise)
			mark(t->marks, pango_attr_rise_new(run->rise * PANGO_SCALE), from, to);
		if (run->back[3] > 0) {
			mark(t->marks, pango_attr_background_new(run->back[0] * 65535, run->back[1] * 65535, run->back[2] * 65535), from, to);
			mark(t->marks, pango_attr_background_alpha_new(run->back[3] * 65535), from, to);
		}
		if (run->design == 4 || run->digits)
			mark(t->marks, pango_attr_font_features_new("tnum=1"), from, to);
		if (run->underline)
			mark(t->marks, pango_attr_underline_new(PANGO_UNDERLINE_SINGLE), from, to);
		if (run->strike)
			mark(t->marks, pango_attr_strikethrough_new(TRUE), from, to);
	}
	t->plain = g_string_free(all, FALSE);
	t->layout = pango_layout_new(context);
	pango_layout_set_text(t->layout, t->plain, -1);
	pango_layout_set_attributes(t->layout, t->marks);
	return t;
}
API void pk_text_free(pk_text *t) {
	if (!t)
		return;
	g_object_unref(t->layout);
	g_clear_pointer(&t->shadow, cairo_surface_destroy);
	pango_attr_list_unref(t->marks);
	g_free(t->plain);
	g_free(t);
}
static double lay_out(pk_text *t, const pk_text_layout *l) {
	PangoLayout *p = t->layout;
	pango_layout_set_wrap(p, PANGO_WRAP_WORD_CHAR);
	pango_layout_set_spacing(p, l->line_spacing * PANGO_SCALE);
	pango_layout_set_alignment(p, l->alignment == 1 ? PANGO_ALIGN_CENTER : l->alignment == 2 ? PANGO_ALIGN_RIGHT : PANGO_ALIGN_LEFT);
	pango_layout_set_ellipsize(p, PANGO_ELLIPSIZE_NONE);
	pango_layout_set_height(p, -1);
	pango_layout_set_width(p, -1);
	if (l->width < 0)
		return 1;
	int natural;
	pango_layout_get_size(p, &natural, NULL);
	double room = ceil(l->width) * PANGO_SCALE;
	if (natural <= room + PANGO_SCALE / 2 && !strchr(t->plain, '\n'))
		return 1;
	if (l->lines == 1 && l->smallest > 0 && l->smallest < 1 && room / natural >= l->smallest)
		return room / natural;
	pango_layout_set_width(p, (int)room);
	if (l->lines > 0) {
		pango_layout_set_height(p, -l->lines);
		pango_layout_set_ellipsize(p, l->truncation == 1 ? PANGO_ELLIPSIZE_START : l->truncation == 2 ? PANGO_ELLIPSIZE_MIDDLE : PANGO_ELLIPSIZE_END);
	}
	return 1;
}
static void text_shadow(pk_text *t, cairo_t *cr);
API pk_text_size pk_text_measure(pk_text *t, const pk_text_layout *l) {
	double scale = lay_out(t, l);
	PangoRectangle box;
	pango_layout_get_extents(t->layout, NULL, &box);
	PangoLayoutIter *i = pango_layout_get_iter(t->layout);
	while (pango_layout_iter_next_line(i)) {}
	pk_text_size size = { box.width * scale / PANGO_SCALE, box.height * scale / PANGO_SCALE, pango_layout_get_baseline(t->layout) * scale / PANGO_SCALE,
		pango_layout_iter_get_baseline(i) * scale / PANGO_SCALE, pango_layout_get_line_count(t->layout) };
	pango_layout_iter_free(i);
	return size;
}
API int64_t pk_text_at(pk_text *t, double x, double y, double box_width, const pk_text_layout *l) {
	double scale = lay_out(t, l);
	if (pango_layout_get_width(t->layout) < 0 && l->alignment) {
		int width;
		pango_layout_get_size(t->layout, &width, NULL);
		x -= (box_width - width * scale / PANGO_SCALE) * (l->alignment == 1 ? .5 : 1);
	}
	int index, trailing;
	return pango_layout_xy_to_index(t->layout, x / scale * PANGO_SCALE, y / scale * PANGO_SCALE, &index, &trailing) ? index : -1;
}
API void pk_text_draw(pk_text *t, pk_context *c, double x, double y, double box_width, const pk_text_layout *l) {
	double scale = lay_out(t, l);
	if (pango_layout_get_width(t->layout) < 0 && l->alignment) {
		int width;
		pango_layout_get_size(t->layout, &width, NULL);
		x += (box_width - width * scale / PANGO_SCALE) * (l->alignment == 1 ? .5 : 1);
	}
	cairo_save(CR);
	cairo_translate(CR, x, y);
	cairo_scale(CR, scale, scale);
	if (t->shade > 0)
		text_shadow(t, CR);
	cairo_move_to(CR, 0, 0);
	pango_cairo_show_layout(CR, t->layout);
	cairo_restore(CR);
}

/* ---- pictures ---- */
API pk_image *pk_image_file(const char *path) {
	GdkPixbuf *picture = gdk_pixbuf_new_from_file(path, NULL);
	if (!picture)
		return NULL;
	pk_image *i = g_new0(pk_image, 1);
	i->picture = gdk_pixbuf_apply_embedded_orientation(picture);
	g_object_unref(picture);
	return i;
}
API pk_image *pk_image_data(const void *bytes, int64_t length) {
	g_autoptr(GdkPixbufLoader) loader = gdk_pixbuf_loader_new();
	bool ok = gdk_pixbuf_loader_write(loader, bytes, length, NULL);
	if (!gdk_pixbuf_loader_close(loader, NULL) || !ok)
		return NULL;
	pk_image *i = g_new0(pk_image, 1);
	i->picture = g_object_ref(gdk_pixbuf_loader_get_pixbuf(loader));
	return i;
}
static int by_name(const void *a, const void *b) { return g_utf8_collate(*(char *const *)a, *(char *const *)b); }
API void *pk_fonts(int64_t *length) {
	PangoFontFamily **all;
	int n;
	pango_font_map_list_families(pango_cairo_font_map_get_default(), &all, &n);
	g_autofree const char **names = g_new0(const char *, n + 1);
	for (int k = 0; k < n; k++)
		names[k] = pango_font_family_get_name(all[k]);
	qsort(names, (size_t)n, sizeof *names, by_name);
	char *out = g_strjoinv("\n", (char **)names);
	g_free(all);
	*length = (int64_t)strlen(out);
	return out;
}
/* ---- pictures made here ---- */
API pk_context *pk_canvas(int32_t width, int32_t height, double scale) {
	if (width < 1 || height < 1 || width > 32767 || height > 32767)
		return NULL;
	cairo_surface_t *s = cairo_image_surface_create(CAIRO_FORMAT_ARGB32, width, height);
	cairo_surface_set_device_scale(s, scale, scale);
	cairo_t *cr = cairo_create(s);
	cairo_surface_destroy(s);
	if (cairo_status(cr) != CAIRO_STATUS_SUCCESS) {
		cairo_destroy(cr);
		return NULL;
	}
	return (pk_context *)cr;
}
API void pk_clear_rect(pk_context *c, double x, double y, double width, double height) {
	cairo_save(CR);
	cairo_set_operator(CR, CAIRO_OPERATOR_CLEAR);
	cairo_new_path(CR);
	cairo_rectangle(CR, x, y, width, height);
	cairo_fill(CR);
	cairo_restore(CR);
}
API void pk_canvas_free(pk_context *c) { cairo_destroy((cairo_t *)c); }
static pk_image *pixbuf_image(GdkPixbuf *picture) {
	if (!picture)
		return NULL;
	pk_image *i = g_new0(pk_image, 1);
	i->picture = picture;
	return i;
}
API pk_image *pk_canvas_image(pk_context *c) {
	cairo_surface_t *s = cairo_get_target((cairo_t *)c);
	int w = cairo_image_surface_get_width(s), h = cairo_image_surface_get_height(s);
	GdkPixbuf *p = gdk_pixbuf_new(GDK_COLORSPACE_RGB, TRUE, 8, w, h);
	if (p)
		pk_canvas_pixels(c, gdk_pixbuf_get_pixels(p), gdk_pixbuf_get_rowstride(p), false, false);
	return pixbuf_image(p);
}
API void pk_canvas_pixels(pk_context *c, void *pixels, int64_t row, bool premultiplied, bool put) {
	cairo_surface_t *s = cairo_get_target((cairo_t *)c);
	cairo_surface_flush(s);
	int w = cairo_image_surface_get_width(s), h = cairo_image_surface_get_height(s), stride = cairo_image_surface_get_stride(s);
	for (int y = 0; y < h; y++) {
		uint32_t *in = (uint32_t *)(void *)(cairo_image_surface_get_data(s) + (size_t)y * (size_t)stride);
		uint8_t *out = (uint8_t *)pixels + y * row;
		for (int x = 0; x < w; x++, out += 4) {
			if (put) {
				uint32_t a = out[3], r = out[0], g = out[1], b = out[2];
				if (!premultiplied && a < 255) {
					r = (r * a + 127) / 255;
					g = (g * a + 127) / 255;
					b = (b * a + 127) / 255;
				}
				in[x] = a << 24 | r << 16 | g << 8 | b;
				continue;
			}
			uint32_t v = in[x], a = v >> 24, r = v >> 16 & 255, g = v >> 8 & 255, b = v & 255;
			if (!premultiplied && a && a < 255) {
				r = MIN(255, (r * 255 + a / 2) / a);
				g = MIN(255, (g * 255 + a / 2) / a);
				b = MIN(255, (b * 255 + a / 2) / a);
			}
			out[0] = (uint8_t)r, out[1] = (uint8_t)g, out[2] = (uint8_t)b, out[3] = (uint8_t)a;
		}
	}
	if (put)
		cairo_surface_mark_dirty(s);
}
API pk_image *pk_image_pixels(const void *pixels, int32_t width, int32_t height, int64_t row, bool premultiplied) {
	GdkPixbuf *p = width > 0 && height > 0 ? gdk_pixbuf_new(GDK_COLORSPACE_RGB, TRUE, 8, width, height) : NULL;
	for (int y = 0; p && y < height; y++) {
		const uint8_t *in = (const uint8_t *)pixels + y * row;
		uint8_t *out = gdk_pixbuf_get_pixels(p) + y * gdk_pixbuf_get_rowstride(p);
		for (int x = 0; x < width; x++, in += 4, out += 4) {
			int a = in[3];
			for (int k = 0; k < 3; k++)
				out[k] = (uint8_t)(premultiplied && a && a < 255 ? MIN(255, (in[k] * 255 + a / 2) / a) : in[k]);
			out[3] = (uint8_t)a;
		}
	}
	return pixbuf_image(p);
}
/* A symbol has no pixels until it is drawn. */
static GdkPixbuf *pixels_of(pk_image *i) {
	if (i->picture)
		return g_object_ref(i->picture);
	int side = MAX(16, (int)ceil(i->size));
	pk_context *c = pk_canvas(side, side, 1);
	pk_image_draw(i, c, 0, 0, side, side, NULL);
	pk_image *drawn = pk_canvas_image(c);
	GdkPixbuf *p = g_object_ref(drawn->picture);
	pk_image_free(drawn);
	pk_canvas_free(c);
	return p;
}
API void pk_image_read(pk_image *i, void *pixels) {
	g_autoptr(GdkPixbuf) p = pixels_of(i);
	int w = gdk_pixbuf_get_width(p), h = gdk_pixbuf_get_height(p), n = gdk_pixbuf_get_n_channels(p);
	uint8_t *out = pixels;
	for (int y = 0; y < h; y++) {
		const uint8_t *in = gdk_pixbuf_read_pixels(p) + y * gdk_pixbuf_get_rowstride(p);
		for (int x = 0; x < w; x++, in += n, out += 4)
			out[0] = in[0], out[1] = in[1], out[2] = in[2], out[3] = n == 4 ? in[3] : 255;
	}
}
API void *pk_image_encode(pk_image *i, const char *type, double quality, int64_t *length) {
	g_autoptr(GdkPixbuf) p = pixels_of(i);
	char *bytes = NULL, percent[8];
	gsize size = 0;
	snprintf(percent, sizeof percent, "%d", (int)round(CLAMP(quality, 0, 1) * 100));
	bool ok = !strcmp(type, "jpeg") ? gdk_pixbuf_save_to_buffer(p, &bytes, &size, "jpeg", NULL, "quality", percent, NULL) : gdk_pixbuf_save_to_buffer(p, &bytes, &size, type, NULL, NULL);
	*length = ok ? (int64_t)size : 0;
	return ok ? bytes : NULL;
}
API pk_image *pk_image_part(pk_image *i, int32_t x, int32_t y, int32_t width, int32_t height) {
	g_autoptr(GdkPixbuf) p = pixels_of(i);
	int w = gdk_pixbuf_get_width(p), h = gdk_pixbuf_get_height(p), left = MAX(0, x), top = MAX(0, y), right = MIN(w, x + width), bottom = MIN(h, y + height);
	if (right <= left || bottom <= top)
		return NULL;
	g_autoptr(GdkPixbuf) part = gdk_pixbuf_new_subpixbuf(p, left, top, right - left, bottom - top);
	return pixbuf_image(gdk_pixbuf_copy(part));
}
API pk_image *pk_image_sized(pk_image *i, int32_t width, int32_t height) {
	g_autoptr(GdkPixbuf) p = pixels_of(i);
	return width > 0 && height > 0 ? pixbuf_image(gdk_pixbuf_scale_simple(p, width, height, GDK_INTERP_HYPER)) : NULL;
}
/* style/symbols.tsv: an SF Symbols name, a tab, and the icon that PacificUI uses for it */
static const char *icon_name(const char *symbol) {
	static GHashTable *names;
	if (!names) {
		names = g_hash_table_new(g_str_hash, g_str_equal);
		g_autofree char *path = resource("symbols.tsv"), *text = NULL;
		if (g_file_get_contents(path, &text, NULL, NULL))
			for (char *line = strtok(text, "\n"); line; line = strtok(NULL, "\n")) {
				char *tab = strchr(line, '\t');
				if (tab) {
					*tab = 0;
					g_hash_table_insert(names, g_strdup(line), g_strdup(tab + 1));
				}
			}
	}
	const char *found = g_hash_table_lookup(names, symbol);
	return found ? found : symbol;
}
API pk_image *pk_image_symbol(const char *name, double size) {
	struct pk_mark *mark = pk_mark_find(name);
	if (mark) {
		pk_image *i = g_new0(pk_image, 1);
		i->mark = mark;
		i->symbol = g_strdup(name);
		i->size = size;
		return i;
	}
	const char *icon = icon_name(name);
	/* PacificKit's own symbols exist only as outlines. gtk_icon_theme_has_icon doesn't see them, because they belong to no theme. */
	g_autofree char *outline = g_strconcat(icon, "-symbolic", NULL);
	if (!gtk_icon_theme_has_icon(gtk_icon_theme_get_default(), icon)) {
		g_autoptr(GtkIconInfo) own = gtk_icon_theme_lookup_icon(gtk_icon_theme_get_default(), outline, 16, 0);
		if (!own)
			return NULL;
		icon = outline;
	}
	pk_image *i = g_new0(pk_image, 1);
	i->symbol = g_strdup(icon);
	i->size = size;
	return i;
}
API void pk_image_bounds(pk_image *i, double box[4]) {
	box[0] = box[1] = 0, box[2] = box[3] = 1;
	if (i->mark)
		pk_mark_bounds(i->mark, box);
}
pk_image *pk_image_surface(cairo_surface_t *surface) {
	double across = 1, down = 1;
	cairo_surface_get_device_scale(surface, &across, &down);
	pk_image *i = g_new0(pk_image, 1);
	i->picture = gdk_pixbuf_get_from_surface(surface, 0, 0, cairo_image_surface_get_width(surface) / across, cairo_image_surface_get_height(surface) / down);
	return i;
}
API void pk_image_free(pk_image *i) {
	if (!i)
		return;
	g_clear_object(&i->picture);
	g_clear_pointer(&i->ready, cairo_surface_destroy);
	for (int n = 0; n < 8; n++)
		g_clear_pointer(&i->half[n], cairo_surface_destroy);
	g_free(i->symbol);
	g_free(i);
}
API void pk_image_size(pk_image *i, double *width, double *height) {
	*width = i->symbol ? i->size : gdk_pixbuf_get_width(i->picture);
	*height = i->symbol ? i->size : gdk_pixbuf_get_height(i->picture);
}
/* A photo has many more pixels than the screen shows. Reading them all for every picture of a zoom takes 100 ms, so copies of
 * half, a quarter and so on are kept, and the nearest larger one is drawn. Together they need a third of the photo's memory. */
static cairo_surface_t *halved(cairo_surface_t *from) {
	int w = cairo_image_surface_get_width(from), h = cairo_image_surface_get_height(from), tw = (w + 1) / 2, th = (h + 1) / 2;
	cairo_surface_t *to = cairo_image_surface_create(cairo_image_surface_get_format(from), tw, th);
	if (cairo_surface_status(to))
		return to;
	cairo_surface_flush(from);
	const unsigned char *in = cairo_image_surface_get_data(from);
	unsigned char *out = cairo_image_surface_get_data(to);
	ptrdiff_t si = cairo_image_surface_get_stride(from), so = cairo_image_surface_get_stride(to);
	for (int y = 0; y < th; y++) {
		const uint32_t *a = (const uint32_t *)(in + si * (2 * y)), *b = (const uint32_t *)(in + si * MIN(2 * y + 1, h - 1));
		uint32_t *o = (uint32_t *)(out + so * y);
		for (int x = 0; x < w / 2; x++) {
			uint32_t p = a[2 * x], q = a[2 * x + 1], r = b[2 * x], s = b[2 * x + 1], m = 0xff00ff;
			o[x] = ((((p & m) + (q & m) + (r & m) + (s & m) + 0x20002) >> 2) & m) | (((((p >> 8) & m) + ((q >> 8) & m) + ((r >> 8) & m) + ((s >> 8) & m) + 0x20002) >> 2 & m) << 8);
		}
		if (w % 2)
			o[tw - 1] = a[w - 1];
	}
	cairo_surface_mark_dirty(to);
	return to;
}
static bool hard; /* enlarged pictures keep hard pixels */
API void pk_image_hard(bool on) { hard = on; }
API void pk_image_draw(pk_image *i, pk_context *c, double x, double y, double width, double height, const double *tint) {
	cairo_save(CR);
	cairo_translate(CR, x, y);
	if (i->mark) {
		double side = MIN(width, height);
		cairo_translate(CR, (width - side) / 2, (height - side) / 2);
		cairo_scale(CR, side / 56, side / 56);
		pk_mark_draw(i->mark, CR, tint ? tint : (const double[]){ 0, 0, 0, 1 });
	} else if (i->symbol) {
		double sx = 1, sy = 1;
		cairo_surface_get_device_scale(cairo_get_target(CR), &sx, &sy);
		int scale = MAX(1, (int)ceil(sx)), side = MAX(1, (int)round(MIN(width, height)));
		GdkRGBA color = tint ? (GdkRGBA){ tint[0], tint[1], tint[2], tint[3] } : (GdkRGBA){ 0, 0, 0, 1 };
		/* Loading a symbol starts a program of its own on newer systems, so each one is drawn once for a size and colour. */
		static GHashTable *ready;
		if (!ready)
			ready = g_hash_table_new_full(g_str_hash, g_str_equal, g_free, (GDestroyNotify)cairo_surface_destroy);
		g_autofree char *key = g_strdup_printf("%s %d %d %02x%02x%02x%02x", i->symbol, side, scale, (int)(color.red * 255), (int)(color.green * 255), (int)(color.blue * 255), (int)(color.alpha * 255));
		cairo_surface_t *surface = g_hash_table_lookup(ready, key);
		if (!surface) {
			g_autoptr(GtkIconInfo) info = gtk_icon_theme_lookup_icon_for_scale(gtk_icon_theme_get_default(), i->symbol, side, scale, GTK_ICON_LOOKUP_FORCE_SIZE);
			g_autoptr(GdkPixbuf) picture = info ? gtk_icon_info_load_symbolic(info, &color, NULL, NULL, NULL, NULL, NULL) : NULL;
			if (picture) {
				if (g_hash_table_size(ready) > 500)
					g_hash_table_remove_all(ready);
				surface = gdk_cairo_surface_create_from_pixbuf(picture, scale, NULL);
				g_hash_table_insert(ready, g_strdup(key), surface);
			}
		}
		if (surface) {
			cairo_set_source_surface(CR, surface, (width - side) / 2, (height - side) / 2);
			cairo_paint(CR);
		}
	} else {
		int w = gdk_pixbuf_get_width(i->picture), h = gdk_pixbuf_get_height(i->picture);
		static GMutex making; /* two threads may draw the same photo */
		g_mutex_lock(&making);
		if (!i->ready)
			i->ready = gdk_cairo_surface_create_from_pixbuf(i->picture, 1, NULL);
		cairo_rectangle(CR, 0, 0, width, height);
		cairo_clip(CR);
		double across = width / w, rise = 0, lean = 0, down = height / h, sx = 1, sy = 1;
		cairo_user_to_device_distance(CR, &across, &rise);
		cairo_user_to_device_distance(CR, &lean, &down);
		cairo_surface_get_device_scale(cairo_get_target(CR), &sx, &sy);
		double least = MAX(hypot(across, rise) * sx, hypot(lean, down) * sy); /* pixels of the screen for one of the photo */
		cairo_surface_t *from = i->ready;
		int times = 1;
		for (int n = 0; n < 8 && least <= .5 && cairo_surface_get_type(from) == CAIRO_SURFACE_TYPE_IMAGE && MIN(cairo_image_surface_get_width(from), cairo_image_surface_get_height(from)) > 1; n++, least *= 2, times *= 2)
			from = i->half[n] ? i->half[n] : (i->half[n] = halved(from));
		g_mutex_unlock(&making);
		cairo_scale(CR, width / w * times, height / h * times);
		cairo_set_source_surface(CR, from, 0, 0);
		/* a copy that is already the right size needs no work, and no soft edge either */
		cairo_pattern_set_filter(cairo_get_source(CR), hard || (fabs(width - w) < .01 && fabs(height - h) < .01) ? CAIRO_FILTER_NEAREST
			: times > 1 && width * height > 200000 ? CAIRO_FILTER_BILINEAR : CAIRO_FILTER_GOOD); /* the copy is at most twice as large, so four pixels say enough */
		cairo_pattern_set_extend(cairo_get_source(CR), CAIRO_EXTEND_PAD);
		cairo_paint(CR);
	}
	cairo_restore(CR);
}

/* ---------------------------------------------------------------- blur, shades, screens and lines */
/* Three passes of a box in each direction come close to a real Gaussian blur. step: bytes of a pixel. */
static void box_blur(unsigned char *pixels, int count, int lines, int step, int stride, int along, int radius) {
	g_autofree unsigned char *line = g_malloc(count);
	for (int l = 0; l < lines; l++)
		for (int channel = 0; channel < step; channel++) {
			unsigned char *at = pixels + (size_t)l * stride + channel;
			int sum = 0, span = 2 * radius + 1;
			for (int n = 0; n < count; n++)
				line[n] = at[(size_t)n * along];
			for (int n = -radius; n <= radius; n++)
				sum += line[CLAMP(n, 0, count - 1)];
			for (int n = 0; n < count; n++) {
				at[(size_t)n * along] = (sum + span / 2) / span;
				sum += line[MIN(n + radius + 1, count - 1)] - line[MAX(n - radius, 0)];
			}
		}
}
static void soften(unsigned char *pixels, int width, int height, int stride, int step, double blur) {
	int radius = (int)round(blur / 2);
	for (int pass = 0; pass < 3 && radius > 0; pass++) {
		box_blur(pixels, width, height, step, stride, step, radius);
		box_blur(pixels, height, width, step, step, stride, radius);
	}
}

API pk_image *pk_image_filled(pk_image *from, int32_t width, int32_t height, double blur) {
	if (!from || !from->picture || width < 1 || height < 1 || width > 16384 || height > 16384)
		return NULL;
	int w = gdk_pixbuf_get_width(from->picture), h = gdk_pixbuf_get_height(from->picture);
	double scale = MAX((double)width / w, (double)height / h);
	pk_image *i = g_new0(pk_image, 1);
	i->picture = gdk_pixbuf_new(GDK_COLORSPACE_RGB, gdk_pixbuf_get_has_alpha(from->picture), 8, width, height);
	gdk_pixbuf_scale(from->picture, i->picture, 0, 0, width, height, (width - w * scale) / 2, (height - h * scale) / 2, scale, scale, scale < .5 ? GDK_INTERP_HYPER : GDK_INTERP_BILINEAR);
	soften(gdk_pixbuf_get_pixels(i->picture), width, height, gdk_pixbuf_get_rowstride(i->picture), gdk_pixbuf_get_n_channels(i->picture), blur);
	return i;
}

API void pk_text_shadow(pk_text *t, double blur, double down, double opacity) {
	t->blur = blur, t->down = down, t->shade = opacity;
	g_clear_pointer(&t->shadow, cairo_surface_destroy);
}

static void text_shadow(pk_text *t, cairo_t *cr) {
	PangoRectangle box;
	double sx = 1, sy = 1;
	pango_layout_get_pixel_extents(t->layout, &box, NULL);
	cairo_surface_get_device_scale(cairo_get_target(cr), &sx, &sy);
	int pad = (int)ceil(t->blur * 2) + 1, width = (int)ceil((box.width + 2 * pad) * sx), height = (int)ceil((box.height + 2 * pad) * sy);
	int made_for = pango_layout_get_width(t->layout) * 4 + (int)sx;
	if (box.width < 1 || width > 8000 || height > 4000)
		return;
	if (!t->shadow || t->shadow_for != made_for) {
		g_clear_pointer(&t->shadow, cairo_surface_destroy);
		t->shadow = cairo_image_surface_create(CAIRO_FORMAT_A8, width, height);
		t->shadow_for = made_for;
		cairo_surface_set_device_scale(t->shadow, sx, sy);
		cairo_t *in = cairo_create(t->shadow);
		cairo_move_to(in, pad - box.x, pad - box.y);
		pango_cairo_layout_path(in, t->layout);
		cairo_fill(in);
		cairo_destroy(in);
		cairo_surface_flush(t->shadow);
		soften(cairo_image_surface_get_data(t->shadow), width, height, cairo_image_surface_get_stride(t->shadow), 1, t->blur * sx);
		cairo_surface_mark_dirty(t->shadow);
	}
	cairo_set_source_rgba(cr, 0, 0, 0, t->shade);
	cairo_mask_surface(cr, t->shadow, box.x - pad, box.y - pad + t->down);
}

API void pk_fill_shade(pk_context *c, const double *path, int64_t steps, double x, double y, const double from[4], double to_x, double to_y, const double to[4]) {
	cairo_pattern_t *shade = cairo_pattern_create_linear(x, y, to_x, to_y);
	cairo_pattern_add_color_stop_rgba(shade, 0, from[0], from[1], from[2], from[3]);
	cairo_pattern_add_color_stop_rgba(shade, 1, to[0], to[1], to[2], to[3]);
	trace(CR, path, steps);
	cairo_set_source(CR, shade);
	cairo_fill(CR);
	cairo_pattern_destroy(shade);
}

API void pk_fill_gradient(pk_context *c, const double *path, int64_t steps, int32_t kind, const double at[4], const double *stops, int64_t count, bool even_odd) {
	cairo_pattern_t *shade = kind ? cairo_pattern_create_radial(at[0], at[1], at[2], at[0], at[1], at[3]) : cairo_pattern_create_linear(at[0], at[1], at[2], at[3]);
	for (int64_t n = 0; n < count; n++, stops += 5)
		cairo_pattern_add_color_stop_rgba(shade, stops[0], stops[1], stops[2], stops[3], stops[4]);
	trace(CR, path, steps);
	cairo_set_source(CR, shade);
	cairo_set_fill_rule(CR, even_odd ? CAIRO_FILL_RULE_EVEN_ODD : CAIRO_FILL_RULE_WINDING);
	cairo_fill(CR);
	cairo_set_fill_rule(CR, CAIRO_FILL_RULE_WINDING);
	cairo_pattern_destroy(shade);
}
API void pk_stroke_gradient(pk_context *c, const double *path, int64_t steps, int32_t kind, const double at[4], const double *stops, int64_t count, double line) {
	cairo_pattern_t *shade = kind ? cairo_pattern_create_radial(at[0], at[1], at[2], at[0], at[1], at[3]) : cairo_pattern_create_linear(at[0], at[1], at[2], at[3]);
	for (int64_t n = 0; n < count; n++, stops += 5)
		cairo_pattern_add_color_stop_rgba(shade, stops[0], stops[1], stops[2], stops[3], stops[4]);
	trace(CR, path, steps);
	cairo_set_source(CR, shade);
	cairo_set_line_width(CR, line);
	cairo_stroke(CR);
	cairo_pattern_destroy(shade);
}
API void pk_antialias(pk_context *c, bool on) { cairo_set_antialias(CR, on ? CAIRO_ANTIALIAS_DEFAULT : CAIRO_ANTIALIAS_NONE); }
API void pk_line_dash(pk_context *c, const double *lengths, int64_t count, double phase) { cairo_set_dash(CR, lengths, (int)count, phase); }
API void pk_line_style(pk_context *c, int32_t ends, int32_t corners) {
	cairo_set_line_cap(CR, ends == 1 ? CAIRO_LINE_CAP_ROUND : ends == 2 ? CAIRO_LINE_CAP_SQUARE : CAIRO_LINE_CAP_BUTT);
	cairo_set_line_join(CR, corners == 1 ? CAIRO_LINE_JOIN_ROUND : corners == 2 ? CAIRO_LINE_JOIN_BEVEL : CAIRO_LINE_JOIN_MITER);
}
API void pk_window_redraw_part(pk_window *w, double x, double y, double width, double height) {
	int left = (int)floor(x), top = (int)floor(y);
	w->asked = true;
	gtk_widget_queue_draw_area(w->canvas, left, top, (int)ceil(x + width) - left, (int)ceil(y + height) - top);
}
API double pk_window_scale(pk_window *w) { return gtk_widget_get_scale_factor(w->window); }

API bool pk_screen(int32_t screen, double whole[4], double room[4], double *scale) {
	GdkDisplay *display = gdk_display_get_default();
	GdkMonitor *m = !display ? NULL : screen >= 0 ? gdk_display_get_monitor(display, screen) : gdk_display_get_primary_monitor(display);
	if (!m && display)
		m = gdk_display_get_monitor(display, 0);
	if (!m)
		return false;
	GdkRectangle a, b;
	gdk_monitor_get_geometry(m, &a);
	gdk_monitor_get_workarea(m, &b);
	memcpy(whole, (double[]){ a.x, a.y, a.width, a.height }, sizeof(double) * 4);
	memcpy(room, (double[]){ b.x, b.y, b.width, b.height }, sizeof(double) * 4);
	*scale = gdk_monitor_get_scale_factor(m);
	return true;
}
API int32_t pk_screens(void) { return gdk_display_get_n_monitors(gdk_display_get_default()); }
static void screens_changed(Hook *hook) { hook->call(hook->data); }
API void pk_on_screens(void (*call)(void *), void *data) {
	Hook *hook = g_new(Hook, 1);
	*hook = (Hook){ call, data };
	GdkDisplay *display = gdk_display_get_default();
	g_signal_connect_swapped(display, "monitor-added", G_CALLBACK(screens_changed), hook);
	g_signal_connect_swapped(display, "monitor-removed", G_CALLBACK(screens_changed), hook);
}
API void pk_window_screen(pk_window *w, int32_t screen) {
	GdkMonitor *monitor = gdk_display_get_monitor(gdk_display_get_default(), screen);
	if (monitor && gtk_layer_is_layer_window(GTK_WINDOW(w->window)))
		gtk_layer_set_monitor(GTK_WINDOW(w->window), monitor);
}

typedef struct { void (*call)(void *, const char *); void *data; GString *text; } Lines;
static gboolean read_lines(gint file, GIOCondition why, gpointer data) {
	Lines *lines = data;
	char part[4096];
	ssize_t size = read(file, part, sizeof part);
	if (size < 0 && (errno == EINTR || errno == EAGAIN))
		return G_SOURCE_CONTINUE;
	if (size <= 0) {
		lines->call(lines->data, NULL);
		g_string_free(lines->text, TRUE);
		g_free(lines);
		return G_SOURCE_REMOVE;
	}
	g_string_append_len(lines->text, part, size);
	for (char *end; (end = memchr(lines->text->str, '\n', lines->text->len));) {
		g_autofree char *line = g_strndup(lines->text->str, end - lines->text->str);
		g_string_erase(lines->text, 0, end - lines->text->str + 1);
		lines->call(lines->data, line);
	}
	return G_SOURCE_CONTINUE;
}
API void pk_on_lines(int32_t file, void (*call)(void *, const char *), void *data) {
	Lines *lines = g_new(Lines, 1);
	*lines = (Lines){ call, data, g_string_new(NULL) };
	g_unix_fd_add(file, G_IO_IN | G_IO_HUP | G_IO_ERR, read_lines, lines);
}

/* ---------------------------------------------------------------- controls */
static void tell(Control *c, int event, double number, const char *text) {
	if (!c->quiet && !c->window->gone && c->window->on.control) {
		stamp(c->window);
		c->window->on.control(c->window->owner, c->id, event, number, text);
	}
}
static void pressed(GtkWidget *widget, Control *c) { tell(c, PK_PRESSED, 0, NULL); }
static void held(GtkWidget *widget, GtkStateFlags before, Control *c) {
	bool down = gtk_widget_get_state_flags(widget) & GTK_STATE_FLAG_ACTIVE;
	if (down != !!(before & GTK_STATE_FLAG_ACTIVE))
		tell(c, PK_HELD, down, NULL);
}
static void toggled(GtkWidget *widget, Control *c) { tell(c, PK_NUMBER, gtk_toggle_button_get_active(GTK_TOGGLE_BUTTON(widget)), NULL); }
static void switched(GObject *widget, GParamSpec *what, Control *c) { tell(c, PK_NUMBER, gtk_switch_get_active(GTK_SWITCH(widget)), NULL); }
static void typed(GtkWidget *widget, Control *c) { tell(c, PK_TEXT, 0, gtk_entry_get_text(GTK_ENTRY(widget))); }
static void submitted(GtkWidget *widget, Control *c) { tell(c, PK_SUBMIT, 0, gtk_entry_get_text(GTK_ENTRY(widget))); }
static void slid(GtkWidget *widget, Control *c) { tell(c, PK_NUMBER, gtk_range_get_value(GTK_RANGE(widget)), NULL); }
static void picked(GtkWidget *widget, Control *c) { tell(c, PK_CHOSEN, gtk_combo_box_get_active(GTK_COMBO_BOX(widget)), NULL); }
static gboolean focused(GtkWidget *widget, GdkEvent *event, Control *c) { tell(c, PK_FOCUS, event->focus_change.in, NULL); return FALSE; }
static void edited(GtkTextBuffer *buffer, Control *c) {
	GtkTextIter from, to;
	gtk_text_buffer_get_bounds(buffer, &from, &to);
	g_autofree char *text = gtk_text_buffer_get_text(buffer, &from, &to, TRUE);
	tell(c, PK_TEXT, 0, text);
}

/* ---- undo, which GTK's fields and editors don't have. What is typed in one go is undone in one go. */
typedef struct { bool insert; int at, length, group; char *text; } Edit;
typedef struct { GtkWidget *view; GArray *done, *undone; int group; guint32 when; bool busy; Control *owner; } History;
static void clear_edit(gpointer e) { g_free(((Edit *)e)->text); }
static void free_history(gpointer h) { g_array_unref(((History *)h)->done), g_array_unref(((History *)h)->undone), g_free(h); }
static void remember(History *h, bool insert, int at, const char *text, int bytes) {
	if (h->busy)
		return;
	g_array_set_size(h->undone, 0);
	if (h->owner && h->owner->quiet) { /* the app put another text in */
		g_array_set_size(h->done, 0);
		return;
	}
	guint32 now = gtk_get_current_event_time();
	int length = (int)g_utf8_strlen(text, bytes);
	Edit *last = h->done->len ? &g_array_index(h->done, Edit, h->done->len-1) : NULL;
	bool typed = length == 1 && *text != '\n', deleted = !insert && last && !last->insert && length == 1 && (at+1 == last->at || at == last->at);
	if (last && h->group == last->group && typed && insert && last->insert && last->at+last->length == at && !strchr(last->text, '\n')) {
		char *whole = g_strdup_printf("%s%.*s", last->text, bytes, text);
		g_free(last->text), last->text = whole, last->length++;
	} else if (deleted && h->group == last->group) {
		char *whole = at == last->at ? g_strdup_printf("%s%.*s", last->text, bytes, text) : g_strdup_printf("%.*s%s", bytes, text, last->text);
		g_free(last->text), last->text = whole, last->length++, last->at = at;
	} else {
		if (!now || now != h->when || !last)
			h->group++; /* replacing a selection deletes and inserts in one event */
		Edit e = { insert, at, length, h->group, g_strndup(text, bytes) };
		g_array_append_val(h->done, e);
		if (h->done->len > 400)
			g_array_remove_index(h->done, 0);
	}
	h->when = now;
}
static void entry_inserts(GtkEditable *e, const char *text, int length, int *at, History *h) { remember(h, true, *at, text, length < 0 ? (int)strlen(text) : length); }
static void entry_deletes(GtkEditable *e, int from, int to, History *h) {
	g_autofree char *text = gtk_editable_get_chars(e, from, to);
	if (*text)
		remember(h, false, from, text, (int)strlen(text));
}
static void buffer_inserts(GtkTextBuffer *b, GtkTextIter *at, const char *text, int length, GtkWidget *view) { remember(g_object_get_data(G_OBJECT(view), "pk-history"), true, gtk_text_iter_get_offset(at), text, length < 0 ? (int)strlen(text) : length); }
static void buffer_deletes(GtkTextBuffer *b, GtkTextIter *from, GtkTextIter *to, GtkWidget *view) {
	g_autofree char *text = gtk_text_buffer_get_text(b, from, to, TRUE);
	remember(g_object_get_data(G_OBJECT(view), "pk-history"), false, gtk_text_iter_get_offset(from), text, (int)strlen(text));
}
static void keep_history(GtkWidget *view, Control *owner) {
	History *h = g_new0(History, 1);
	h->view = view, h->owner = owner, h->done = g_array_new(FALSE, FALSE, sizeof(Edit)), h->undone = g_array_new(FALSE, FALSE, sizeof(Edit));
	g_array_set_clear_func(h->done, clear_edit), g_array_set_clear_func(h->undone, clear_edit);
	g_object_set_data_full(G_OBJECT(view), "pk-history", h, free_history);
	if (GTK_IS_ENTRY(view)) {
		g_signal_connect(view, "insert-text", G_CALLBACK(entry_inserts), h);
		g_signal_connect(view, "delete-text", G_CALLBACK(entry_deletes), h);
	} else {
		GtkTextBuffer *b = gtk_text_view_get_buffer(GTK_TEXT_VIEW(view));
		g_signal_connect_object(b, "insert-text", G_CALLBACK(buffer_inserts), view, 0), g_signal_connect_object(b, "delete-range", G_CALLBACK(buffer_deletes), view, 0);
	}
}
static bool step_back(GtkWidget *view, bool again) {
	History *h = g_object_get_data(G_OBJECT(view), "pk-history");
	if (!h)
		return false;
	GArray *from = again ? h->undone : h->done, *to = again ? h->done : h->undone;
	if (!from->len)
		return false;
	int group = g_array_index(from, Edit, from->len-1).group;
	h->busy = true;
	while (from->len && g_array_index(from, Edit, from->len-1).group == group) {
		Edit e = g_array_index(from, Edit, from->len-1);
		bool put = e.insert == again;
		int end = e.at+e.length;
		if (GTK_IS_ENTRY(view)) {
			int at = e.at;
			if (put)
				gtk_editable_insert_text(GTK_EDITABLE(view), e.text, -1, &at);
			else
				gtk_editable_delete_text(GTK_EDITABLE(view), e.at, end);
			gtk_editable_set_position(GTK_EDITABLE(view), put ? end : e.at);
		} else {
			GtkTextBuffer *b = gtk_text_view_get_buffer(GTK_TEXT_VIEW(view));
			GtkTextIter a, z;
			gtk_text_buffer_get_iter_at_offset(b, &a, e.at);
			if (put)
				gtk_text_buffer_insert(b, &a, e.text, -1);
			else {
				gtk_text_buffer_get_iter_at_offset(b, &z, end);
				gtk_text_buffer_delete(b, &a, &z);
			}
			gtk_text_buffer_get_iter_at_offset(b, &a, put ? end : e.at);
			gtk_text_buffer_place_cursor(b, &a);
			gtk_text_view_scroll_mark_onscreen(GTK_TEXT_VIEW(view), gtk_text_buffer_get_insert(b));
		}
		Edit kept = { e.insert, e.at, e.length, e.group, g_strdup(e.text) };
		g_array_append_val(to, kept);
		g_array_set_size(from, from->len-1);
	}
	h->busy = false, h->group++, h->when = 0;
	return true;
}

static GtkWidget *make(int32_t kind) {
	GtkWidget *widget;
	switch (kind) {
	case PK_LABEL:
		widget = gtk_drawing_area_new();
		gtk_widget_set_has_window(widget, FALSE);
		atk_object_set_role(gtk_widget_get_accessible(widget), ATK_ROLE_LABEL);
		break;
	case PK_CHECK: widget = gtk_check_button_new(); add_class(widget, "pk-check"); break;
	case PK_FIELD: case PK_SECURE: case PK_SEARCH:
		widget = kind == PK_SEARCH ? gtk_search_entry_new() : gtk_entry_new();
		add_class(widget, kind == PK_SEARCH ? "pk-filter" : "pk-field");
		gtk_entry_set_visibility(GTK_ENTRY(widget), kind != PK_SECURE);
		gtk_entry_set_width_chars(GTK_ENTRY(widget), 1);
		break;
	case PK_SLIDER:
		widget = gtk_scale_new_with_range(GTK_ORIENTATION_HORIZONTAL, 0, 1, .01);
		gtk_scale_set_draw_value(GTK_SCALE(widget), FALSE);
		add_class(widget, "pk-slider");
		break;
	case PK_POPUP: {
		widget = gtk_combo_box_text_new();
		add_class(widget, "pk-popup");
		g_autoptr(GList) cells = gtk_cell_layout_get_cells(GTK_CELL_LAYOUT(widget));
		if (cells)
			g_object_set(cells->data, "ellipsize", PANGO_ELLIPSIZE_END, NULL);
		break;
	}
	case PK_SWITCH: widget = gtk_switch_new(); add_class(widget, "pk-switch"); break;
	case PK_EDITOR: {
		widget = gtk_scrolled_window_new(NULL, NULL);
		add_class(widget, "pk-scroll");
		GtkWidget *text = gtk_text_view_new();
		gtk_text_view_set_wrap_mode(GTK_TEXT_VIEW(text), GTK_WRAP_WORD_CHAR);
		gtk_text_view_set_left_margin(GTK_TEXT_VIEW(text), 5);
		add_class(text, "pk-editor");
		gtk_container_add(GTK_CONTAINER(widget), text);
		break;
	}
	default: {
		/* symbol, title, arrow. What isn't used is hidden */
		widget = gtk_button_new();
		add_class(widget, "pk-button");
		GtkWidget *box = gtk_box_new(GTK_ORIENTATION_HORIZONTAL, 5), *label = gtk_label_new(NULL), *arrow = pk_mark_widget(pk_mark_find("chevron.down"), 10);
		gtk_widget_set_halign(box, GTK_ALIGN_CENTER);
		add_class(arrow, "pk-arrow");
		gtk_box_pack_start(GTK_BOX(box), label, FALSE, FALSE, 0);
		gtk_box_pack_start(GTK_BOX(box), arrow, FALSE, FALSE, 0);
		gtk_container_add(GTK_CONTAINER(widget), box);
		g_object_set_data(G_OBJECT(widget), "pk-box", box), g_object_set_data(G_OBJECT(widget), "pk-label", label), g_object_set_data(G_OBJECT(widget), "pk-arrow", arrow);
		gtk_widget_show(box);
		gtk_widget_set_no_show_all(box, TRUE);
	}
	}
	gtk_widget_show_all(widget);
	return widget;
}

static void set_class(GtkWidget *widget, const char *name, bool on) {
	(on ? gtk_style_context_add_class : gtk_style_context_remove_class)(gtk_widget_get_style_context(widget), name);
}
static void set_scale(GtkWidget *widget, int32_t scale) {
	set_class(widget, "pk-small", scale == 1), set_class(widget, "pk-mini", scale == 2), set_class(widget, "pk-large", scale == 3);
}
static void set_title(GtkWidget *button, const char *title, const char *symbol, bool pulldown) {
	GObject *o = G_OBJECT(button);
	GtkWidget *label = g_object_get_data(o, "pk-label"), *icon = g_object_get_data(o, "pk-icon");
	if (strcmp(gtk_label_get_text(GTK_LABEL(label)), title))
		gtk_label_set_text(GTK_LABEL(label), title);
	gtk_widget_set_visible(label, *title);
	const char *had = g_object_get_data(o, "pk-symbol");
	if (g_strcmp0(had, symbol)) {
		g_clear_pointer(&icon, gtk_widget_destroy);
		struct pk_mark *mark = symbol && *symbol ? pk_mark_find(symbol) : NULL;
		if (mark) {
			icon = pk_mark_widget(mark, 15);
			GtkBox *box = g_object_get_data(o, "pk-box");
			gtk_box_pack_start(box, icon, FALSE, FALSE, 0);
			gtk_box_reorder_child(box, icon, 0);
			gtk_widget_show(icon);
		}
		g_object_set_data(o, "pk-icon", icon);
		g_object_set_data_full(o, "pk-symbol", g_strdup(symbol), g_free);
	}
	gtk_widget_set_visible(g_object_get_data(o, "pk-arrow"), pulldown);
}

API void pk_control_measure(const pk_control *given, double *width, double *height) {
	pk_control s = { 0 };
	memcpy(&s, given, MIN(given->size, sizeof s));
	if (s.kind != PK_BUTTON && s.kind != PK_POPUP) {
		static GtkWidget *scaled[9][4];
		int kind = CLAMP(s.kind, 0, 8), scale = CLAMP(s.scale, 0, 3);
		if (!scaled[kind][scale]) {
			scaled[kind][scale] = g_object_ref_sink(make(kind));
			set_scale(scaled[kind][scale], scale);
		}
		GtkRequisition size;
		gtk_widget_get_preferred_size(scaled[kind][scale], NULL, &size);
		*width = kind == PK_FIELD || kind == PK_SECURE || kind == PK_SEARCH ? 160 : kind == PK_SLIDER ? 120 : size.width;
		*height = size.height;
		return;
	}
	/* Titles repeat, and asking GTK for a size is slow. */
	static GHashTable *known;
	if (!known)
		known = g_hash_table_new_full(g_str_hash, g_str_equal, g_free, g_free);
	g_autofree char *key = g_strdup_printf("%d|%d|%d|%s|%s", s.kind, s.scale, s.pulldown, s.symbol ? s.symbol : "", s.title ? s.title : "");
	GtkRequisition *found = g_hash_table_lookup(known, key);
	if (!found) {
		GtkWidget *widget = g_object_ref_sink(make(s.kind));
		set_scale(widget, s.scale);
		if (s.kind == PK_BUTTON)
			set_title(widget, s.title ? s.title : "", s.symbol, s.pulldown);
		else {
			GtkCellRenderer *cell = NULL;
			g_autoptr(GList) cells = gtk_cell_layout_get_cells(GTK_CELL_LAYOUT(widget));
			if (cells && (cell = cells->data))
				g_object_set(cell, "ellipsize", PANGO_ELLIPSIZE_NONE, NULL);
			gtk_combo_box_text_append_text(GTK_COMBO_BOX_TEXT(widget), s.title ? s.title : "");
			gtk_combo_box_set_active(GTK_COMBO_BOX(widget), 0);
		}
		gtk_widget_show_all(widget);
		found = g_new0(GtkRequisition, 1);
		gtk_widget_get_preferred_size(widget, NULL, found);
		gtk_widget_destroy(widget);
		g_object_unref(widget);
		if (g_hash_table_size(known) > 4000)
			g_hash_table_remove_all(known);
		g_hash_table_insert(known, g_steal_pointer(&key), found);
	}
	*width = found->width, *height = found->height;
}

API void pk_control_natural(int32_t kind, const char *title, double *width, double *height) {
	kind = CLAMP(kind, 0, 8);
	if (!measures[kind])
		measures[kind] = g_object_ref_sink(make(kind));
	GtkWidget *widget = measures[kind];
	if (kind == PK_BUTTON)
		set_title(widget, title ? title : "", NULL, false);
	if (kind == PK_POPUP) {
		gtk_combo_box_text_remove_all(GTK_COMBO_BOX_TEXT(widget));
		gtk_combo_box_text_append_text(GTK_COMBO_BOX_TEXT(widget), title ? title : "");
		gtk_combo_box_set_active(GTK_COMBO_BOX(widget), 0);
	}
	GtkRequisition size;
	gtk_widget_get_preferred_size(widget, NULL, &size);
	*width = kind == PK_FIELD || kind == PK_SECURE || kind == PK_SEARCH ? 160 : kind == PK_SLIDER ? 120 : size.width;
	*height = size.height;
}

API void pk_controls_begin(pk_window *w) {
	GHashTableIter i;
	Control *c;
	g_hash_table_iter_init(&i, w->controls);
	while (g_hash_table_iter_next(&i, NULL, (gpointer *)&c))
		c->seen = false;
}

API void pk_controls_add(pk_window *w, const pk_control *given) {
	pk_control s = { 0 };
	memcpy(&s, given, MIN(given->size, sizeof s));
	Control *c = g_hash_table_lookup(w->controls, &s.control);
	if (s.kind == PK_FOREIGN && !s.widget)
		return;
	if (c && (c->kind != s.kind || (s.kind == PK_FOREIGN && c->widget != s.widget))) {
		g_hash_table_remove(w->controls, &s.control);
		c = NULL;
	}
	GtkLayout *canvas = GTK_LAYOUT(w->canvas);
	bool boxed = s.clip[2] > 0 && s.clip[3] > 0;
	if (s.kind == PK_FOREIGN) { /* its view may come from another window, which hasn't let go of it yet */
		GtkWidget *around = gtk_widget_get_parent(s.widget);
		if (around && (!c || (around != w->canvas && around != c->cage))) {
			g_object_ref(s.widget);
			gtk_container_remove(GTK_CONTAINER(around), s.widget);
			g_object_unref(s.widget);
			if (c)
				g_hash_table_remove(w->controls, &s.control);
			c = NULL;
		}
	}
	/* Revoke old accessible references when visibility changes. */
	if (c && (boxed != !!c->cage || c->accessibility_hidden != s.accessibility_hidden)) {
		g_hash_table_remove(w->controls, &s.control);
		c = NULL;
	}
	if (!c) {
		c = g_new0(Control, 1);
		c->window = w, c->id = s.control, c->kind = s.kind, c->widget = s.kind == PK_FOREIGN ? g_object_ref(s.widget) : make(s.kind);
		if (s.kind == PK_FIELD || s.kind == PK_SEARCH || s.kind == PK_EDITOR) /* not of passwords */
			keep_history(s.kind == PK_EDITOR ? gtk_bin_get_child(GTK_BIN(c->widget)) : c->widget, c);
		c->accessibility_hidden = s.accessibility_hidden;
		if (c->accessibility_hidden && s.kind != PK_FOREIGN)
			gtk_widget_set_can_focus(s.kind == PK_EDITOR ? gtk_bin_get_child(GTK_BIN(c->widget)) : c->widget, FALSE);
		g_hash_table_insert(w->controls, &c->id, c);
		if (boxed) {
			c->cage = gtk_layout_new(NULL, NULL);
			add_class(c->cage, "pk-canvas");
			gtk_widget_add_events(c->cage, GDK_SCROLL_MASK | GDK_SMOOTH_SCROLL_MASK);
			gtk_layout_put(GTK_LAYOUT(c->cage), c->widget, 0, 0);
			gtk_widget_show(c->cage);
		}
		GtkWidget *outer = boxed ? c->cage : c->widget;
		g_object_set_data(G_OBJECT(outer), "pk-internal", GINT_TO_POINTER(s.accessibility_hidden));
		gtk_layout_put(canvas, outer, (int)(boxed ? s.clip[0] : s.x), (int)(boxed ? s.clip[1] : s.y));
		switch (s.kind) {
		case PK_CHECK: g_signal_connect(c->widget, "toggled", G_CALLBACK(toggled), c); break;
		case PK_SWITCH: g_signal_connect(c->widget, "notify::active", G_CALLBACK(switched), c); break;
		case PK_FIELD: case PK_SECURE: case PK_SEARCH:
			g_signal_connect(c->widget, "changed", G_CALLBACK(typed), c);
			g_signal_connect(c->widget, "activate", G_CALLBACK(submitted), c);
			g_signal_connect(c->widget, "focus-in-event", G_CALLBACK(focused), c);
			g_signal_connect(c->widget, "focus-out-event", G_CALLBACK(focused), c);
			break;
		case PK_SLIDER: g_signal_connect(c->widget, "value-changed", G_CALLBACK(slid), c); break;
		case PK_POPUP: g_signal_connect(c->widget, "changed", G_CALLBACK(picked), c); break;
		case PK_EDITOR:
			g_signal_connect(gtk_text_view_get_buffer(GTK_TEXT_VIEW(gtk_bin_get_child(GTK_BIN(c->widget)))), "changed", G_CALLBACK(edited), c);
			g_signal_connect(gtk_bin_get_child(GTK_BIN(c->widget)), "focus-in-event", G_CALLBACK(focused), c);
			g_signal_connect(gtk_bin_get_child(GTK_BIN(c->widget)), "focus-out-event", G_CALLBACK(focused), c);
			break;
		case PK_LABEL: case PK_FOREIGN: break;
		default:
			g_signal_connect(c->widget, "clicked", G_CALLBACK(pressed), c);
			g_signal_connect(c->widget, "state-flags-changed", G_CALLBACK(held), c);
		}
	}
	c->seen = c->quiet = true;
	if (c->cage) {
		int left = (int)round(MAX(s.x, s.clip[0])) - 3, top = (int)round(MAX(s.y, s.clip[1])) - 3, right = (int)round(MIN(s.x + s.width, s.clip[0] + s.clip[2])) + 3, bottom = (int)round(MIN(s.y + s.height, s.clip[1] + s.clip[3])) + 3;
		/* 3 around it for the ring of a field that has the keyboard, but not over the edge */
		left = MAX(left, (int)floor(s.clip[0])), top = MAX(top, (int)floor(s.clip[1])), right = MIN(right, (int)ceil(s.clip[0] + s.clip[2])), bottom = MIN(bottom, (int)ceil(s.clip[1] + s.clip[3]));
		gtk_layout_move(canvas, c->cage, left, top);
		gtk_widget_set_size_request(c->cage, MAX(1, right - left), MAX(1, bottom - top));
		gtk_layout_move(GTK_LAYOUT(c->cage), c->widget, (int)round(s.x) - left, (int)round(s.y) - top);
	} else
		gtk_layout_move(canvas, c->widget, (int)round(s.x), (int)round(s.y));
	gtk_widget_set_size_request(c->widget, (int)round(s.width), (int)round(s.height));
	gtk_widget_set_sensitive(c->widget, s.enabled);
	if (fabs(gtk_widget_get_opacity(c->widget) - (1 - s.faded)) > .002)
		gtk_widget_set_opacity(c->widget, CLAMP(1 - s.faded, 0, 1));
	if (s.kind == PK_FOREIGN) {
		c->quiet = false;
		return;
	}
	set_scale(c->widget, s.scale);
	gtk_widget_set_tooltip_text(c->widget, s.help);
	const char *title = s.title ? s.title : "", *text = s.text ? s.text : "";
	AtkObject *peer = gtk_widget_get_accessible(s.kind == PK_EDITOR ? gtk_bin_get_child(GTK_BIN(c->widget)) : c->widget);
	const char *name = s.accessibility_label ? s.accessibility_label : *title ? title : s.placeholder;
	name = !s.accessibility_hidden && name ? name : "";
	const char *hint = s.accessibility_hidden ? "" : s.accessibility_hint ? s.accessibility_hint : s.help ? s.help : "";
	if (g_strcmp0(atk_object_get_name(peer), name)) atk_object_set_name(peer, name);
	if (g_strcmp0(atk_object_get_description(peer), hint)) atk_object_set_description(peer, hint);
	switch (s.kind) {
	case PK_LABEL: break;
	case PK_CHECK: gtk_toggle_button_set_active(GTK_TOGGLE_BUTTON(c->widget), s.on); break;
	case PK_SWITCH: gtk_switch_set_active(GTK_SWITCH(c->widget), s.on); break;
	case PK_FIELD: case PK_SECURE: case PK_SEARCH:
		if (strcmp(gtk_entry_get_text(GTK_ENTRY(c->widget)), text))
			gtk_entry_set_text(GTK_ENTRY(c->widget), text);
		gtk_entry_set_placeholder_text(GTK_ENTRY(c->widget), s.placeholder);
		set_class(c->widget, "pk-bare", s.plain);
		break;
	case PK_SLIDER:
		gtk_range_set_range(GTK_RANGE(c->widget), s.least, MAX(s.most, s.least + 1e-9));
		if (s.step > 0)
			gtk_range_set_increments(GTK_RANGE(c->widget), s.step, s.step);
		gtk_range_set_value(GTK_RANGE(c->widget), s.value);
		break;
	case PK_POPUP: {
		g_autoptr(GString) all = g_string_new(NULL);
		for (int64_t n = 0; n < s.count; n++)
			g_string_append_printf(all, "%s\n", s.items[n]);
		if (!c->title || strcmp(c->title, all->str)) {
			gtk_combo_box_text_remove_all(GTK_COMBO_BOX_TEXT(c->widget));
			for (int64_t n = 0; n < s.count; n++)
				gtk_combo_box_text_append_text(GTK_COMBO_BOX_TEXT(c->widget), s.items[n]);
			g_free(c->title);
			c->title = g_strdup(all->str);
		}
		gtk_combo_box_set_active(GTK_COMBO_BOX(c->widget), (int)s.chosen);
		break;
	}
	case PK_EDITOR: {
		GtkTextBuffer *buffer = gtk_text_view_get_buffer(GTK_TEXT_VIEW(gtk_bin_get_child(GTK_BIN(c->widget))));
		GtkTextIter from, to;
		gtk_text_buffer_get_bounds(buffer, &from, &to);
		g_autofree char *now = gtk_text_buffer_get_text(buffer, &from, &to, TRUE);
		if (strcmp(now, text))
			gtk_text_buffer_set_text(buffer, text, -1);
		set_class(c->widget, "pk-boxed", s.bordered);
		break;
	}
	default:
		set_title(c->widget, title, s.symbol, s.pulldown);
		set_class(c->widget, "pk-primary", s.prominent);
		set_class(c->widget, "pk-destructive", s.destructive);
		set_class(c->widget, "pk-button", !s.plain);
		set_class(c->widget, "pk-hit", s.plain);
	}
	c->quiet = false;
}

static gboolean unseen(gpointer id, gpointer control, gpointer none) { return !((Control *)control)->seen; }
API void pk_controls_end(pk_window *w) { g_hash_table_foreach_remove(w->controls, unseen, NULL); }
API void pk_control_focus(pk_window *w, int64_t id) {
	Control *c = g_hash_table_lookup(w->controls, &id);
	if (c && !c->accessibility_hidden)
		gtk_widget_grab_focus(c->kind == PK_EDITOR ? gtk_bin_get_child(GTK_BIN(c->widget)) : c->widget);
}

API bool pk_window_edit(pk_window *w, const char *what) {
	GtkWidget *focus = gtk_window_get_focus(GTK_WINDOW(w->window));
	if (!focus || !(GTK_IS_ENTRY(focus) || GTK_IS_TEXT_VIEW(focus)))
		return false;
	if (!strcmp(what, "undo") || !strcmp(what, "redo"))
		return step_back(focus, *what == 'r');
	if (strcmp(what, "select all")) {
		g_autofree char *signal = g_strconcat(what, "-clipboard", NULL);
		g_signal_emit_by_name(focus, signal);
	} else if (GTK_IS_ENTRY(focus))
		gtk_editable_select_region(GTK_EDITABLE(focus), 0, -1);
	else
		g_signal_emit_by_name(focus, "select-all", TRUE);
	return true;
}

/* ---------------------------------------------------------------- menus */
typedef struct { void (*chosen)(void *, int64_t); void *data; int64_t item; } Choice;
static void menu_chosen(GSimpleAction *action, GVariant *value, gpointer data) {
	Choice *c = data;
	c->chosen(c->data, c->item);
}
static void free_closure(gpointer data, GClosure *closure) { g_free(data); }

API void pk_menu(const char *title, const char *const *titles, const char *const *keys, int64_t count, void (*chosen)(void *, int64_t), void *data) {
	GMenu *menu = g_menu_new(), *part = g_menu_new();
	static int serial;
	for (int64_t n = 0; n <= count; n++) {
		if (n == count || !strcmp(titles[n], "-")) {
			g_menu_append_section(menu, NULL, G_MENU_MODEL(part));
			part = g_menu_new();
			continue;
		}
		g_autofree char *name = g_strdup_printf("pk-%d", ++serial), *full = g_strdup_printf("app.%s", name);
		Choice *choice = g_new(Choice, 1);
		*choice = (Choice){ chosen, data, n };
		GSimpleAction *action = g_simple_action_new(name, NULL);
		g_signal_connect_data(action, "activate", G_CALLBACK(menu_chosen), choice, free_closure, 0);
		g_action_map_add_action(G_ACTION_MAP(app), G_ACTION(action));
		g_autoptr(GMenuItem) item = g_menu_item_new(titles[n], full);
		if (keys && keys[n] && *keys[n]) {
			g_autoptr(GString) accel = g_string_new(NULL), plain = g_string_new(NULL);
			g_auto(GStrv) parts = g_strsplit(keys[n], "+", 0);
			for (char **p = parts; *p; p++) {
				const char *a = !strcmp(*p, "cmd") ? "<Super>" : !strcmp(*p, "shift") ? "<Shift>" : !strcmp(*p, "opt") ? "<Alt>" : !strcmp(*p, "ctrl") ? "<Primary>" : *p;
				g_string_append(accel, a);
				g_string_append(plain, !strcmp(*p, "cmd") ? "<Primary>" : a);
			}
			g_menu_item_set_attribute(item, "accel", "s", accel->str);
			gtk_application_set_accels_for_action(app, full, (const char *[]){ accel->str, plain->str, NULL });
		}
		g_menu_append_item(part, item);
	}
	g_menu_append_submenu(bar, title, G_MENU_MODEL(menu));
}

/* The menus of the program, by title. The same title again replaces what is in the menu. */
typedef struct { GMenu *menu; GPtrArray *names; void *data; void (*drop)(void *); } Shown;
static GHashTable *shown_menus;
static void shown_free(Shown *s) {
	for (guint n = 0; n < s->names->len; n++)
		g_action_map_remove_action(G_ACTION_MAP(app), s->names->pdata[n]);
	g_ptr_array_set_size(s->names, 0);
	if (s->drop)
		s->drop(s->data);
}
/* What a key gives with Shift, if that is another sign and not only the capital letter. */
static const char *with_shift(const char *name) {
	GdkKeymap *map = gdk_keymap_get_for_display(gdk_display_get_default());
	guint plain = gdk_keyval_from_name(name), shifted = 0;
	GdkKeymapKey *keys = NULL;
	int count = 0;
	if (gdk_keymap_get_entries_for_keyval(map, plain, &keys, &count) && count)
		gdk_keymap_translate_keyboard_state(map, keys[0].keycode, GDK_SHIFT_MASK, keys[0].group, &shifted, NULL, NULL, NULL);
	g_free(keys);
	return shifted && shifted != plain && gdk_keyval_to_lower(shifted) != plain ? gdk_keyval_name(shifted) : NULL;
}
/* The shortcut of an item in a menu: "cmd+shift+p" and the like, with the same key under Control for other keyboards. */
void pk_item_keys(GtkApplication *app, GMenuItem *item, const char *full, const char *keys) {
	g_autoptr(GString) accel = g_string_new(NULL), plain = g_string_new(NULL);
	g_auto(GStrv) parts = g_strsplit(keys, "+", 0);
	for (char **p = parts; *p; p++) {
		if (!**p) /* ⌘+ is "cmd++", with two empty parts at its end */
			continue;
		const char *a = !strcmp(*p, "cmd") ? "<Super>" : !strcmp(*p, "shift") ? "<Shift>" : !strcmp(*p, "opt") ? "<Alt>" : !strcmp(*p, "ctrl") ? "<Primary>" : !strcmp(*p, "\r") ? "Return" : !strcmp(*p, "\033") ? "Escape" : !strcmp(*p, "\b") || !strcmp(*p, "\177") ? "BackSpace" : !strcmp(*p, "\t") ? "Tab" : !strcmp(*p, " ") ? "space" : *p;
		g_autofree char *named = !a[1] && g_ascii_ispunct(*a) ? g_strdup(gdk_keyval_name(gdk_unicode_to_keyval((guchar)*a))) : g_strdup(a);
		g_string_append(accel, named);
		g_string_append(plain, !strcmp(*p, "cmd") ? "<Primary>" : named);
	}
	if (g_str_has_suffix(keys, "+"))
		g_string_append(accel, "plus"), g_string_append(plain, "plus");
	g_menu_item_set_attribute(item, "accel", "s", accel->str);
	/* as on a Mac, the key with = and + does it without Shift, too, and ⇧⌘1 is one although the keyboard says ! then */
	const char *end = strrchr(accel->str, '>'), *other = !end ? NULL : !strcmp(end, ">plus") ? "equal" : strstr(accel->str, "<Shift>") ? with_shift(end + 1) : NULL;
	g_autofree char *same = other ? g_strdup_printf("%.*s%s", (int)(end + 1 - accel->str), accel->str, other) : NULL;
	g_autofree char *same_plain = other ? g_strdup_printf("%.*s%s", (int)(strrchr(plain->str, '>') + 1 - plain->str), plain->str, other) : NULL;
	gtk_application_set_accels_for_action(app, full, (const char *[]){ accel->str, plain->str, same, same_plain, NULL });
}
static GMenuItem *shown_item(Shown *s, const pk_menu_item *i, int64_t n, void (*chosen)(void *, int64_t), void *data) {
	static int serial;
	char *name = g_strdup_printf("pm-%d", ++serial);
	g_autofree char *full = g_strdup_printf("app.%s", name);
	g_ptr_array_add(s->names, name);
	Choice *choice = g_new(Choice, 1);
	*choice = (Choice){ chosen, data, n };
	GSimpleAction *action = i->on ? g_simple_action_new_stateful(name, NULL, g_variant_new_boolean(TRUE)) : g_simple_action_new(name, NULL);
	g_simple_action_set_enabled(action, i->enabled);
	g_signal_connect_data(action, "activate", G_CALLBACK(menu_chosen), choice, free_closure, 0);
	g_action_map_add_action(G_ACTION_MAP(app), G_ACTION(action));
	g_object_unref(action);
	GMenuItem *item = g_menu_item_new(i->title, full);
	if (i->key && *i->key) {
		pk_item_keys(app, item, full, i->key);
	}
	return item;
}
API void pk_menu_set(const char *title, const pk_menu_item *items, int64_t count, void (*chosen)(void *, int64_t), void (*drop)(void *), void *data) {
	if (!shown_menus)
		shown_menus = g_hash_table_new(g_str_hash, g_str_equal);
	Shown *s = g_hash_table_lookup(shown_menus, title);
	if (!s) {
		s = g_new0(Shown, 1);
		s->menu = g_menu_new();
		s->names = g_ptr_array_new_with_free_func(g_free);
		g_hash_table_insert(shown_menus, g_strdup(title), s);
		g_menu_append_submenu(bar, title, G_MENU_MODEL(s->menu));
	} else
		shown_free(s);
	s->data = data, s->drop = drop;
	g_autoptr(GMenu) fresh = g_menu_new();
	GMenu *level[8] = { fresh }, *part[8] = { g_menu_new() };
	int depth = 0;
	for (int64_t n = 0; n <= count; n++) {
		int to = n < count ? CLAMP(items[n].depth, 0, MIN(depth, 7)) : 0;
		for (; depth > to; depth--)
			g_menu_append_section(level[depth], NULL, G_MENU_MODEL(part[depth]));
		if (n == count)
			break;
		if (!strcmp(items[n].title, "-")) {
			g_menu_append_section(level[depth], NULL, G_MENU_MODEL(part[depth]));
			part[depth] = g_menu_new();
			continue;
		}
		if (n + 1 < count && items[n + 1].depth > to && depth < 7) {
			level[depth + 1] = g_menu_new();
			part[depth + 1] = g_menu_new();
			g_menu_append_submenu(part[depth], items[n].title, G_MENU_MODEL(level[depth + 1]));
			depth++;
			continue;
		}
		g_autoptr(GMenuItem) item = shown_item(s, &items[n], n, chosen, data);
		g_menu_append_item(part[depth], item);
	}
	g_menu_append_section(fresh, NULL, G_MENU_MODEL(part[0]));
	g_menu_remove_all(s->menu);
	for (int n = 0; n < g_menu_model_get_n_items(G_MENU_MODEL(fresh)); n++) {
		g_autoptr(GMenuItem) item = g_menu_item_new_from_model(G_MENU_MODEL(fresh), n);
		g_menu_append_item(s->menu, item);
	}
}

static void popup_chosen(GtkWidget *row, Choice *c) { c->chosen(c->data, c->item); }
API void pk_menu_popup(pk_window *w, const char *const *titles, int64_t count, void (*chosen)(void *, int64_t), void *data) {
	GtkWidget *menu = gtk_menu_new();
	add_class(menu, "pk-dropdown");
	gtk_menu_set_reserve_toggle_size(GTK_MENU(menu), FALSE);
	for (int64_t n = 0; n < count; n++) {
		GtkWidget *row = strcmp(titles[n], "-") ? gtk_menu_item_new_with_label(titles[n]) : gtk_separator_menu_item_new();
		if (strcmp(titles[n], "-")) {
			Choice *choice = g_new(Choice, 1);
			*choice = (Choice){ chosen, data, n };
			g_signal_connect_data(row, "activate", G_CALLBACK(popup_chosen), choice, free_closure, 0);
		}
		gtk_menu_shell_append(GTK_MENU_SHELL(menu), row);
	}
	gtk_widget_show_all(menu);
	gtk_menu_attach_to_widget(GTK_MENU(menu), w->window, NULL);
	gtk_menu_popup_at_pointer(GTK_MENU(menu), NULL);
}

typedef struct { void (*chosen)(void *, int64_t); void (*closed)(void *); void *data; } Opened;
static void opened_chosen(GtkWidget *row, Opened *o) { o->chosen(o->data, GPOINTER_TO_INT(g_object_get_data(G_OBJECT(row), "pk-item"))); }
static gboolean opened_done(gpointer menu) { gtk_widget_destroy(menu); return G_SOURCE_REMOVE; }
static void opened_hidden(GtkWidget *menu, Opened *o) {
	/* GTK hides the menu before it tells which item was chosen. */
	g_idle_add(opened_done, menu);
}
static void opened_gone(GtkWidget *menu, Opened *o) {
	if (o->closed)
		o->closed(o->data);
	g_free(o);
}
static GtkWidget *menu_row(const pk_menu_item *i) {
	if (!strcmp(i->title, "-"))
		return gtk_separator_menu_item_new();
	GtkWidget *row = i->on ? gtk_check_menu_item_new() : gtk_menu_item_new(), *box = gtk_box_new(GTK_ORIENTATION_HORIZONTAL, 7), *label = gtk_label_new(i->title);
	if (i->on)
		gtk_check_menu_item_set_active(GTK_CHECK_MENU_ITEM(row), TRUE);
	if (i->symbol && *i->symbol) {
		struct pk_mark *mark = pk_mark_find(i->symbol);
		if (mark)
			gtk_box_pack_start(GTK_BOX(box), pk_mark_widget(mark, 16), FALSE, FALSE, 0);
	}
	gtk_label_set_xalign(GTK_LABEL(label), 0);
	gtk_box_pack_start(GTK_BOX(box), label, TRUE, TRUE, 0);
	if (i->key && *i->key) {
		g_autoptr(GString) shown = g_string_new(NULL);
		g_auto(GStrv) parts = g_strsplit(i->key, "+", 0);
		for (char **p = parts; *p; p++) {
			const char *sign = !strcmp(*p, "cmd") ? "⌘" : !strcmp(*p, "shift") ? "⇧" : !strcmp(*p, "opt") ? "⌥" : !strcmp(*p, "ctrl") ? "⌃" : !strcmp(*p, "\r") ? "↩" : !strcmp(*p, "\033") ? "⎋" : !strcmp(*p, "\b") || !strcmp(*p, "\177") ? "⌫" : NULL;
			g_autofree char *upper = sign ? NULL : g_utf8_strup(*p, -1);
			g_string_append(shown, sign ? sign : upper);
		}
		GtkWidget *keys = gtk_label_new(shown->str);
		add_class(keys, "pk-shortcut");
		gtk_box_pack_end(GTK_BOX(box), keys, FALSE, FALSE, 0);
	}
	if (i->destructive)
		add_class(row, "pk-destructive");
	gtk_container_add(GTK_CONTAINER(row), box);
	atk_object_set_name(gtk_widget_get_accessible(row), i->title);
	return row;
}
API void pk_menu_open(pk_window *w, const pk_menu_item *items, int64_t count, double x, double y, double width, void (*chosen)(void *, int64_t), void (*closed)(void *), void *data) {
	GtkWidget *levels[8] = { gtk_menu_new() }, *last = NULL;
	Opened *o = g_new(Opened, 1);
	*o = (Opened){ chosen, closed, data };
	int32_t depth = 0;
	bool checks = false;
	for (int64_t n = 0; n < count; n++)
		checks |= items[n].on && items[n].depth == 0;
	for (int64_t n = 0; n < count; n++) {
		pk_menu_item i = { 0 };
		memcpy(&i, &items[n], MIN(items[n].size, sizeof i));
		int32_t to = CLAMP(i.depth, 0, MIN(depth + 1, 7));
		if (to > depth && last) {
			levels[to] = gtk_menu_new();
			add_class(levels[to], "pk-dropdown");
			gtk_menu_set_reserve_toggle_size(GTK_MENU(levels[to]), FALSE);
			gtk_menu_item_set_submenu(GTK_MENU_ITEM(last), levels[to]);
		}
		depth = to;
		last = menu_row(&i);
		gtk_widget_set_sensitive(last, i.enabled);
		g_object_set_data(G_OBJECT(last), "pk-item", GINT_TO_POINTER((int)n));
		bool parent = n + 1 < count && items[n + 1].depth > to;
		if (strcmp(i.title, "-") && !parent)
			g_signal_connect(last, "activate", G_CALLBACK(opened_chosen), o);
		gtk_menu_shell_append(GTK_MENU_SHELL(levels[to]), last);
	}
	GtkMenu *menu = GTK_MENU(levels[0]);
	add_class(levels[0], "pk-dropdown");
	gtk_menu_set_reserve_toggle_size(menu, checks);
	g_signal_connect(menu, "hide", G_CALLBACK(opened_hidden), o);
	g_signal_connect(menu, "destroy", G_CALLBACK(opened_gone), o);
	gtk_widget_show_all(levels[0]);
	gtk_menu_attach_to_widget(menu, w->window, NULL);
	if (x < 0) {
		gtk_menu_popup_at_pointer(menu, NULL);
		return;
	}
	int left = 0, top = 0;
	gtk_widget_translate_coordinates(w->canvas, w->window, 0, 0, &left, &top);
	GdkRectangle place = { left + (int)x, top + (int)y, MAX(1, (int)width), 1 };
	gtk_widget_set_size_request(levels[0], (int)width, -1);
	gtk_menu_popup_at_rect(menu, gtk_widget_get_window(w->window), &place, GDK_GRAVITY_SOUTH_WEST, GDK_GRAVITY_NORTH_WEST, NULL);
}

/* ---------------------------------------------------------------- dragging to and from other programs */
typedef struct { GPtrArray *types; GPtrArray *bytes; void (*done)(void *, bool); void *data; } Carried;
static void carried_free(gpointer data) {
	Carried *c = data;
	g_ptr_array_unref(c->types);
	g_ptr_array_unref(c->bytes);
	g_free(c);
}
static void carried_get(GtkWidget *canvas, GdkDragContext *context, GtkSelectionData *to, guint info, guint time, pk_window *w) {
	Carried *c = g_object_get_data(G_OBJECT(canvas), "pk-carried");
	if (c && info < c->bytes->len) {
		GBytes *b = c->bytes->pdata[info];
		gtk_selection_data_set(to, gtk_selection_data_get_target(to), 8, g_bytes_get_data(b, NULL), (gint)g_bytes_get_size(b));
	}
}
static void carried_end(GtkWidget *canvas, GdkDragContext *context, pk_window *w) {
	Carried *c = g_object_get_data(G_OBJECT(canvas), "pk-carried");
	if (c && c->done)
		c->done(c->data, gdk_drag_context_get_selected_action(context) != 0);
	g_object_set_data(G_OBJECT(canvas), "pk-carried", NULL);
}
API bool pk_drag(pk_window *w, const char *const *types, const void *const *bytes, const int64_t *lengths, int64_t count, pk_image *picture, double scale, double hot_x, double hot_y, void (*done)(void *, bool), void *data) {
	g_autoptr(GdkEvent) event = gtk_get_current_event();
	if (count < 1 || !event)
		return false;
	Carried *c = g_new0(Carried, 1);
	c->types = g_ptr_array_new_with_free_func(g_free);
	c->bytes = g_ptr_array_new_with_free_func((GDestroyNotify)g_bytes_unref);
	c->done = done, c->data = data;
	GtkTargetList *targets = gtk_target_list_new(NULL, 0);
	for (int64_t n = 0; n < count; n++) {
		g_ptr_array_add(c->types, g_strdup(types[n]));
		g_ptr_array_add(c->bytes, g_bytes_new(bytes[n], (gsize)lengths[n]));
		if (g_str_has_prefix(types[n], "text/plain"))
			gtk_target_list_add_text_targets(targets, (guint)n);
		else
			gtk_target_list_add(targets, gdk_atom_intern(types[n], FALSE), 0, (guint)n);
	}
	g_object_set_data_full(G_OBJECT(w->canvas), "pk-carried", c, carried_free);
	if (!g_object_get_data(G_OBJECT(w->canvas), "pk-carries")) {
		g_object_set_data(G_OBJECT(w->canvas), "pk-carries", w);
		g_signal_connect(w->canvas, "drag-data-get", G_CALLBACK(carried_get), w);
		g_signal_connect(w->canvas, "drag-end", G_CALLBACK(carried_end), w);
	}
	double x = 0, y = 0;
	gdk_event_get_coords(event, &x, &y);
	GdkDragContext *context = gtk_drag_begin_with_coordinates(w->canvas, targets, GDK_ACTION_COPY, 1, event, (int)x, (int)y);
	gtk_target_list_unref(targets);
	if (context && picture && picture->picture && scale > 0) {
		cairo_surface_t *face = gdk_cairo_surface_create_from_pixbuf(picture->picture, (int)ceil(scale), NULL);
		cairo_surface_set_device_offset(face, -hot_x * scale, -hot_y * scale);
		gtk_drag_set_icon_surface(context, face);
		cairo_surface_destroy(face);
	} else if (context && picture && picture->picture) {
		int width = gdk_pixbuf_get_width(picture->picture), height = gdk_pixbuf_get_height(picture->picture);
		double scale = MIN(1, MIN(128. / width, 96. / height));
		g_autoptr(GdkPixbuf) small = gdk_pixbuf_scale_simple(picture->picture, MAX(1, (int)(width * scale)), MAX(1, (int)(height * scale)), GDK_INTERP_BILINEAR);
		gtk_drag_set_icon_pixbuf(context, small, 12, 12);
	}
	return context != NULL;
}
/* The forms of a drag by their MIME types: files first, then what only some apps know, words last. */
#define LIST "text/uri-list"
#define WORDS "text/plain;charset=utf-8"
#define PORTAL "application/vnd.portal.filetransfer"
static bool is_words(const char *name) { return !strcmp(name, "UTF8_STRING") || g_str_has_prefix(name, "text/plain"); }
static GList *forms_of(GdkDragContext *context) {
	GList *first = NULL, *middle = NULL, *last = NULL;
	for (GList *t = gdk_drag_context_list_targets(context); t; t = t->next) {
		g_autofree char *name = gdk_atom_name(GDK_POINTER_TO_ATOM(t->data));
		if (!strcmp(name, LIST))
			first = g_list_append(first, t->data);
		else if (is_words(name))
			last = strcmp(name, WORDS) ? g_list_append(last, t->data) : g_list_prepend(last, t->data);
		else if (strchr(name, '/') && strcmp(name, PORTAL))
			middle = g_list_append(middle, t->data);
	}
	return g_list_concat(first, g_list_concat(middle, last));
}
static bool has_form(GdkDragContext *context, const char *name) { return g_list_find(gdk_drag_context_list_targets(context), GDK_ATOM_TO_POINTER(gdk_atom_intern(name, FALSE))) != NULL; }
static bool would_take(pk_window *w, int phase, int x, int y, const char *types) {
	gsize length = 0;
	const void *files = w->peeked ? g_bytes_get_data(w->peeked, &length) : NULL;
	return *types && w->on.drop && w->on.drop(w->owner, phase, x, y, types, files, (int64_t)length);
}
static void forget_drop(pk_window *w) {
	g_clear_pointer(&w->peeked, g_bytes_unref);
	w->peeks = NULL;
	w->dropped = GDK_NONE;
}
static gboolean drop_gone(gpointer data) {
	pk_window *w = data;
	w->left = 0;
	forget_drop(w);
	if (w->on.drop)
		w->on.drop(w->owner, 1, 0, 0, "", NULL, 0);
	return G_SOURCE_REMOVE;
}
static gboolean drop_over(GtkWidget *canvas, GdkDragContext *context, int x, int y, guint time, pk_window *w) {
	if (w->left)
		g_source_remove(w->left), drop_gone(w);
	if (w->peeks != context) {
		forget_drop(w);
		w->peeks = context;
		if (has_form(context, LIST))
			gtk_drag_get_data(canvas, context, gdk_atom_intern_static_string(LIST), time);
	}
	bool words = false;
	g_autoptr(GString) types = g_string_new(NULL);
	g_autoptr(GList) forms = forms_of(context);
	for (GList *f = forms; f; f = f->next) {
		g_autofree char *name = gdk_atom_name(GDK_POINTER_TO_ATOM(f->data));
		if (is_words(name) && words)
			continue; /* the same words under another name */
		words |= is_words(name);
		g_string_append_printf(types, "%s%s", types->len ? "\n" : "", is_words(name) ? WORDS : name);
	}
	gdk_drag_status(context, would_take(w, 0, x, y, types->str) ? GDK_ACTION_COPY : 0, time);
	return TRUE;
}
static void drop_left(GtkWidget *canvas, GdkDragContext *context, guint time, pk_window *w) {
	/* GTK says this before a drop too, and once more after it, and a Mac doesn't. So wait whether one follows. */
	if (!w->left && w->dropped == GDK_NONE)
		w->left = g_idle_add(drop_gone, w);
}
/* Files that this program may not see come through the desktop's portal, which lends them to it. */
static bool hidden_files(pk_window *w) {
	gsize length = 0;
	const char *all = w->peeked ? g_bytes_get_data(w->peeked, &length) : NULL;
	if (!length)
		return false;
	g_autofree char *list = g_strndup(all, length);
	g_auto(GStrv) addresses = g_uri_list_extract_uris(list);
	for (char **a = addresses; *a; a++) {
		g_autofree char *path = g_filename_from_uri(*a, NULL, NULL);
		if (path && access(path, F_OK))
			return true;
	}
	return false;
}
static GBytes *from_portal(GBytes *key) {
	gsize length = 0;
	const char *raw = g_bytes_get_data(key, &length);
	g_autofree char *name = g_strndup(raw, length);
	g_autoptr(GDBusConnection) bus = g_bus_get_sync(G_BUS_TYPE_SESSION, NULL, NULL);
	g_autoptr(GVariant) told = bus ? g_dbus_connection_call_sync(bus, "org.freedesktop.portal.Documents", "/org/freedesktop/portal/documents", "org.freedesktop.portal.FileTransfer", "RetrieveFiles",
		g_variant_new("(sa{sv})", name, NULL), G_VARIANT_TYPE("(as)"), G_DBUS_CALL_FLAGS_NONE, 3000, NULL, NULL) : NULL;
	if (!told)
		return NULL;
	GString *list = g_string_new(NULL);
	g_autoptr(GVariant) paths = g_variant_get_child_value(told, 0);
	for (gsize n = 0; n < g_variant_n_children(paths); n++) {
		g_autoptr(GVariant) one = g_variant_get_child_value(paths, n);
		g_autofree char *address = g_filename_to_uri(g_variant_get_string(one, NULL), NULL, NULL);
		if (address)
			g_string_append_printf(list, "%s\r\n", address);
	}
	return g_string_free_to_bytes(list);
}
static gboolean drop_here(GtkWidget *canvas, GdkDragContext *context, int x, int y, guint time, pk_window *w) {
	if (w->left)
		g_source_remove(w->left), w->left = 0;
	g_autoptr(GList) forms = forms_of(context);
	for (GList *f = forms; f; f = f->next) {
		GdkAtom form = GDK_POINTER_TO_ATOM(f->data);
		g_autofree char *name = gdk_atom_name(form);
		if (!would_take(w, 3, x, y, is_words(name) ? WORDS : name))
			continue;
		if (!strcmp(name, LIST) && has_form(context, PORTAL) && hidden_files(w))
			form = gdk_atom_intern_static_string(PORTAL);
		w->dropped = form;
		gtk_drag_get_data(canvas, context, form, time);
		return TRUE;
	}
	gtk_drag_finish(context, FALSE, FALSE, time);
	drop_gone(w);
	return TRUE;
}
static void drop_data(GtkWidget *canvas, GdkDragContext *context, int x, int y, GtkSelectionData *got, guint info, guint time, pk_window *w) {
	int length = gtk_selection_data_get_length(got);
	GdkAtom form = gtk_selection_data_get_target(got);
	if (w->dropped != form) {
		/* Only a look at what it is. GTK fetches one thing at a time, so a drop that came meanwhile asks again. */
		if (context == w->peeks && length > 0) {
			g_clear_pointer(&w->peeked, g_bytes_unref);
			w->peeked = g_bytes_new(gtk_selection_data_get_data(got), (gsize)length);
		}
		if (w->dropped != GDK_NONE)
			gtk_drag_get_data(canvas, context, w->dropped, time);
		return;
	}
	g_autofree char *type = gdk_atom_name(form);
	g_autoptr(GBytes) bytes = length > 0 ? g_bytes_new(gtk_selection_data_get_data(got), (gsize)length) : NULL;
	if (bytes && !strcmp(type, PORTAL)) {
		GBytes *list = from_portal(bytes);
		g_bytes_unref(g_steal_pointer(&bytes));
		bytes = list;
		g_free(type);
		type = g_strdup(LIST);
	}
	gsize size = 0;
	const void *data = bytes ? g_bytes_get_data(bytes, &size) : NULL;
	bool ok = size && w->on.drop && w->on.drop(w->owner, 2, x, y, is_words(type) ? WORDS : type, data, (int64_t)size);
	gtk_drag_finish(context, ok, FALSE, time);
	forget_drop(w);
}
static void takes_drops(pk_window *w) {
	gtk_drag_dest_set(w->canvas, 0, NULL, 0, GDK_ACTION_COPY | GDK_ACTION_MOVE);
	g_signal_connect(w->canvas, "drag-motion", G_CALLBACK(drop_over), w);
	g_signal_connect(w->canvas, "drag-leave", G_CALLBACK(drop_left), w);
	g_signal_connect(w->canvas, "drag-drop", G_CALLBACK(drop_here), w);
	g_signal_connect(w->canvas, "drag-data-received", G_CALLBACK(drop_data), w);
}

API void pk_window_help(pk_window *w, const char *text) {
	if (g_strcmp0(gtk_widget_get_tooltip_text(w->canvas), text))
		gtk_widget_set_tooltip_text(w->canvas, text);
}
API void pk_window_cursor(pk_window *w, const char *name) {
	GdkWindow *bin = gtk_layout_get_bin_window(GTK_LAYOUT(w->canvas));
	if (!bin)
		return;
	g_autoptr(GdkCursor) cursor = name ? gdk_cursor_new_from_name(gtk_widget_get_display(w->canvas), name) : NULL;
	gdk_window_set_cursor(bin, cursor);
}

static void ask_answer(GtkWidget *button, gpointer number) { gtk_dialog_response(GTK_DIALOG(gtk_widget_get_toplevel(button)), GPOINTER_TO_INT(number)); }
static gboolean ask_move(GtkWidget *dialog, GdkEventButton *event, gpointer none) {
	if (event->button != 1 || event->window != gtk_widget_get_window(dialog))
		return FALSE;
	gtk_window_begin_move_drag(GTK_WINDOW(dialog), 1, (int)event->x_root, (int)event->y_root, event->time);
	return TRUE;
}
/* The same alert as ask() in PacificKit: the app's icon, both texts, and the buttons below each other. The last one is the default and stands on top. */
API int32_t pk_ask(pk_window *w, const char *title, const char *message, const char *const *buttons, int64_t count) {
	GtkWidget *dialog = gtk_dialog_new(), *nothing = gtk_box_new(GTK_ORIENTATION_HORIZONTAL, 0), *body = gtk_box_new(GTK_ORIENTATION_VERTICAL, 9);
	GdkVisual *clear = gdk_screen_get_rgba_visual(gtk_widget_get_screen(dialog));
	if (clear)
		gtk_widget_set_visual(dialog, clear);
	gtk_window_set_title(GTK_WINDOW(dialog), title);
	gtk_window_set_modal(GTK_WINDOW(dialog), TRUE);
	gtk_window_set_resizable(GTK_WINDOW(dialog), FALSE);
	if (w)
		gtk_window_set_transient_for(GTK_WINDOW(dialog), GTK_WINDOW(w->window));
	gtk_window_set_position(GTK_WINDOW(dialog), w ? GTK_WIN_POS_CENTER_ON_PARENT : GTK_WIN_POS_CENTER);
	add_class(dialog, "pk-alert"), add_class(nothing, "pk-void");
	gtk_window_set_titlebar(GTK_WINDOW(dialog), nothing);
	gtk_widget_set_size_request(body, 290, -1);
	g_object_set(body, "margin", 20, NULL);
	g_autoptr(GtkIconInfo) icon = gtk_icon_theme_lookup_icon(gtk_icon_theme_get_default(), g_application_get_application_id(G_APPLICATION(app)), 52, 0);
	GtkWidget *picture = gtk_image_new_from_icon_name(icon ? g_application_get_application_id(G_APPLICATION(app)) : "dialog-information", GTK_ICON_SIZE_DIALOG);
	gtk_image_set_pixel_size(GTK_IMAGE(picture), 52);
	gtk_box_pack_start(GTK_BOX(body), picture, FALSE, FALSE, 0);
	const char *texts[] = { title, message }, *roles[] = { "pk-alert-title", "pk-alert-text" };
	for (int n = 0; n < 2; n++)
		if (texts[n] && *texts[n]) {
			GtkWidget *line = gtk_label_new(texts[n]);
			add_class(line, roles[n]);
			gtk_label_set_line_wrap(GTK_LABEL(line), TRUE);
			gtk_label_set_max_width_chars(GTK_LABEL(line), 38);
			gtk_label_set_justify(GTK_LABEL(line), GTK_JUSTIFY_CENTER);
			gtk_box_pack_start(GTK_BOX(body), line, FALSE, FALSE, 0);
		}
	GtkWidget *first = NULL;
	for (int64_t n = count - 1; n >= 0; n--) {
		GtkWidget *b = gtk_button_new_with_label(buttons[n]);
		add_class(b, "pk-button"), add_class(b, "pk-wide");
		g_signal_connect(b, "clicked", G_CALLBACK(ask_answer), GINT_TO_POINTER((int)n));
		gtk_box_pack_start(GTK_BOX(body), b, FALSE, FALSE, 0);
		if (!first) {
			first = b;
			add_class(b, "pk-primary");
			gtk_widget_set_can_default(b, TRUE);
		}
	}
	GtkWidget *area = gtk_dialog_get_content_area(GTK_DIALOG(dialog));
	gtk_container_set_border_width(GTK_CONTAINER(area), 0);
	gtk_container_add(GTK_CONTAINER(area), body);
	gtk_widget_add_events(dialog, GDK_BUTTON_PRESS_MASK);
	g_signal_connect(dialog, "button-press-event", G_CALLBACK(ask_move), NULL);
	gtk_widget_show_all(dialog);
	if (first)
		gtk_window_set_default(GTK_WINDOW(dialog), first), gtk_widget_grab_focus(first);
	int answer = gtk_dialog_run(GTK_DIALOG(dialog));
	gtk_widget_destroy(dialog);
	return answer >= 0 ? answer : -1;
}

/* ---------------------------------------------------------------- files and the clipboard */
API void pk_free(void *memory) { g_free(memory); }

/* Finder is the panel of every app here. pacificapps/filepanel.py shows it and answers the calls that the desktop portal
   makes, so an app asks it the same way. */
typedef struct { GMainLoop *loop; GVariant *answer; char *parent; } finder_wait;
static void finder_answered(GObject *bus, GAsyncResult *result, gpointer data) {
	finder_wait *wait = data;
	wait->answer = g_dbus_connection_call_finish(G_DBUS_CONNECTION(bus), result, NULL);
	g_main_loop_quit(wait->loop);
}
static void finder_parent(GdkWindow *window, const char *handle, gpointer data) {
	finder_wait *wait = data;
	wait->parent = g_strconcat("wayland:", handle, NULL);
	g_main_loop_quit(wait->loop);
}
static gboolean finder_late(gpointer data) {
	g_main_loop_quit(((finder_wait *)data)->loop);
	return G_SOURCE_CONTINUE;
}

/* The paths, none of them after Cancel. FALSE when Finder can't be asked, as without pacific-shell. */
static gboolean finder_files(GtkWindow *over, int32_t kind, const char *title, const char *button, const char *folder, const char *name, const char *types, gboolean several, GSList **chosen) {
	GDBusConnection *bus = g_bus_get_sync(G_BUS_TYPE_SESSION, NULL, NULL);
	if (!bus)
		return FALSE;
	finder_wait wait = {g_main_loop_new(NULL, FALSE), NULL, NULL};
	g_autoptr(GdkWindow) window = over && gtk_widget_get_window(GTK_WIDGET(over)) ? g_object_ref(gtk_widget_get_window(GTK_WIDGET(over))) : NULL;
	gboolean exported = FALSE;
	if (window && GDK_IS_WAYLAND_WINDOW(window) && (exported = gdk_wayland_window_export_handle(window, finder_parent, &wait, NULL))) {
		guint late = g_timeout_add(600, finder_late, &wait);
		g_main_loop_run(wait.loop);
		g_source_remove(late);
	}
	GVariantBuilder options;
	g_variant_builder_init(&options, G_VARIANT_TYPE_VARDICT);
	g_variant_builder_add(&options, "{sv}", "modal", g_variant_new_boolean(TRUE));
	if (button && *button)
		g_variant_builder_add(&options, "{sv}", "accept_label", g_variant_new_string(button));
	if (folder && *folder)
		g_variant_builder_add(&options, "{sv}", "current_folder", g_variant_new_bytestring(folder));
	if (kind == PK_SAVE || kind == PK_SAVE_TYPED)
		g_variant_builder_add(&options, "{sv}", "current_name", g_variant_new_string(name && *name ? name : "Untitled"));
	else {
		g_variant_builder_add(&options, "{sv}", "multiple", g_variant_new_boolean(several));
		g_variant_builder_add(&options, "{sv}", "directory", g_variant_new_boolean(kind == PK_OPEN_FOLDER));
	}
	if (types && *types && kind != PK_OPEN_FOLDER) {
		GVariantBuilder rules;
		g_variant_builder_init(&rules, G_VARIANT_TYPE("a(us)"));
		g_auto(GStrv) endings = g_strsplit(types, ";", 0);
		if (kind == PK_SAVE_TYPED && endings[0] && *endings[0] && !strpbrk(endings[0], "/*?[]"))
			g_variant_builder_add(&options, "{sv}", "pacific_extension", g_variant_new_string(endings[0]));
		for (char **ending = endings; *ending; ending++) {
			gboolean mime = strchr(*ending, '/') != NULL;
			g_autofree char *pattern = mime ? g_strdup(*ending) : g_strconcat("*.", *ending, NULL);
			g_variant_builder_add(&rules, "(us)", mime ? 1u : 0u, pattern);
		}
		GVariant *filter = g_variant_new("(sa(us))", "", &rules);
		g_variant_builder_add(&options, "{sv}", "filters", g_variant_new_array(NULL, &filter, 1));
	}
	static int number;
	g_autofree char *handle = g_strdup_printf("/org/freedesktop/portal/desktop/request/pacific/p%d_%d", (int)getpid(), ++number);
	/* Nothing else in this app takes clicks and keys while the panel is open */
	GtkWidget *grab = g_object_ref_sink(gtk_invisible_new());
	gtk_grab_add(grab);
	const char *provider = g_strcmp0(g_getenv("PACIFIC_NATIVE_PANEL"), "1") == 0
		? "org.freedesktop.impl.portal.desktop.pacificnative" : "org.freedesktop.impl.portal.desktop.pacific";
	g_dbus_connection_call(bus, provider, "/org/freedesktop/portal/desktop", "org.freedesktop.impl.portal.FileChooser", (kind == PK_SAVE || kind == PK_SAVE_TYPED) ? "SaveFile" : "OpenFile",
		g_variant_new("(osssa{sv})", handle, g_get_prgname() ?: "", wait.parent ?: "", title ?: "", &options), G_VARIANT_TYPE("(ua{sv})"), G_DBUS_CALL_FLAGS_NONE, G_MAXINT, NULL, finder_answered, &wait);
	g_main_loop_run(wait.loop);
	gtk_grab_remove(grab);
	g_object_unref(grab);
	if (exported && !gdk_window_is_destroyed(window))
		gdk_wayland_window_unexport_handle(window);
	g_free(wait.parent);
	g_main_loop_unref(wait.loop);
	g_object_unref(bus);
	if (!wait.answer)
		return FALSE;
	guint32 response;
	g_variant_get_child(wait.answer, 0, "u", &response);
	g_autoptr(GVariant) results = g_variant_get_child_value(wait.answer, 1);
	g_autoptr(GVariant) uris = response == 0 ? g_variant_lookup_value(results, "uris", G_VARIANT_TYPE_STRING_ARRAY) : NULL;
	for (gsize n = 0; uris && n < g_variant_n_children(uris); n++) {
		const char *uri;
		g_variant_get_child(uris, n, "&s", &uri);
		char *path = g_filename_from_uri(uri, NULL, NULL);
		if (path)
			*chosen = g_slist_append(*chosen, path);
	}
	g_variant_unref(wait.answer);
	return TRUE;
}

/* What was chosen, one path in each line. Reject paths that would split into two answers. */
static char *files_answer(pk_window *w, int32_t kind, GSList *chosen) {
	GString *all = g_string_new(NULL);
	for (GSList *one = chosen; one; one = one->next) {
		const char *path = one->data;
		if (strpbrk(path, "\r\n") || (browser_files() && !panel_file(path, kind == PK_OPEN_FOLDER, kind == PK_SAVE || kind == PK_SAVE_TYPED))) {
			g_string_truncate(all, 0);
			const char *ok[] = {"OK"};
			pk_ask(w, "This location is restricted", "Choose a visible file or folder in a shared location.", ok, 1);
			break;
		}
		g_string_append_printf(all, "%s%s", all->len ? "\n" : "", path);
	}
	g_slist_free_full(chosen, g_free);
	return g_string_free(all, all->len == 0);
}

API char *pk_files(pk_window *w, int32_t kind, const char *title, const char *button, const char *folder, const char *name, const char *types, bool several) {
	GSList *found = NULL;
	if (browser_files() && !user_file(folder, TRUE, FALSE))
		folder = g_strcmp0(g_getenv("PACIFIC_NATIVE_PANEL"), "1") == 0 ? "" : g_get_home_dir();
	if (finder_files(w ? GTK_WINDOW(w->window) : NULL, kind, title, button, folder, name, types, several, &found))
		return files_answer(w, kind, found);
	return NULL;  /* No alternate provider if Finder is unavailable. */
}

static GHashTable *copied; /* what this program put on the clipboard: type and GBytes */
static int64_t clip_changes;
static void clip_changed(void) { clip_changes++; }
static GtkClipboard *clipboard(void) {
	static GtkClipboard *board;
	if (!board && gdk_display_get_default()) {
		board = gtk_clipboard_get(GDK_SELECTION_CLIPBOARD);
		g_signal_connect(board, "owner-change", G_CALLBACK(clip_changed), NULL);
		copied = g_hash_table_new_full(g_str_hash, g_str_equal, g_free, (GDestroyNotify)g_bytes_unref);
	}
	return board;
}
static void clip_give(GtkClipboard *board, GtkSelectionData *to, guint info, gpointer data) {
	g_autofree char *type = gdk_atom_name(gtk_selection_data_get_target(to));
	bool text = !strncmp(type, "text/plain", 10) || !strcmp(type, "UTF8_STRING") || !strcmp(type, "TEXT") || !strcmp(type, "STRING");
	GBytes *bytes = g_hash_table_lookup(copied, text ? "text/plain" : type);
	if (!bytes)
		return;
	gsize length;
	const void *from = g_bytes_get_data(bytes, &length);
	if (text)
		gtk_selection_data_set_text(to, from, (int)length);
	else
		gtk_selection_data_set(to, gtk_selection_data_get_target(to), 8, from, (int)length);
}
static void clip_offer(void) {
	GtkTargetList *list = gtk_target_list_new(NULL, 0);
	GHashTableIter each;
	gpointer type;
	g_hash_table_iter_init(&each, copied);
	while (g_hash_table_iter_next(&each, &type, NULL))
		if (!strcmp(type, "text/plain"))
			gtk_target_list_add_text_targets(list, 0);
		else
			gtk_target_list_add(list, gdk_atom_intern(type, FALSE), 0, 0);
	int count;
	GtkTargetEntry *entries = gtk_target_table_new_from_list(list, &count);
	gtk_clipboard_set_with_data(clipboard(), entries, count, clip_give, NULL, NULL);
	gtk_clipboard_set_can_store(clipboard(), NULL, 0); /* the clipboard keeps it after this program ends */
	gtk_target_table_free(entries, count);
	gtk_target_list_unref(list);
	clip_changes++;
}
API int64_t pk_clip_changes(void) { return clipboard() ? clip_changes : 0; }
API void pk_clip_clear(void) {
	if (!clipboard())
		return;
	g_hash_table_remove_all(copied);
	gtk_clipboard_clear(clipboard());
	clip_changes++;
}
API void pk_clip_add(const char *type, const void *bytes, int64_t length) {
	if (!clipboard())
		return;
	g_hash_table_insert(copied, g_strdup(type), g_bytes_new(bytes, (gsize)length));
	clip_offer();
}
API void *pk_clip_get(const char *type, int64_t *length) {
	*length = 0;
	if (!clipboard())
		return NULL;
	if (!strcmp(type, "text/plain")) {
		char *text = gtk_clipboard_wait_for_text(clipboard());
		*length = text ? (int64_t)strlen(text) : 0;
		return text;
	}
	GtkSelectionData *got = gtk_clipboard_wait_for_contents(clipboard(), gdk_atom_intern(type, FALSE));
	if (!got)
		return NULL;
	int size = gtk_selection_data_get_length(got);
	void *copy = size > 0 ? g_memdup2(gtk_selection_data_get_data(got), (gsize)size) : NULL;
	*length = copy ? size : 0;
	gtk_selection_data_free(got);
	return copy;
}
