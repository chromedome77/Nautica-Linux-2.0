/* desktop.c - what desktop.h promises. */
#define _GNU_SOURCE
#include <gdk/gdkwayland.h>
#include <gtk/gtk.h>
#include <string.h>
#include <time.h>
#include "desktop.h"
#include "presentation-time-client.h"
#define API __attribute__((visibility("default")))

static void dress(GtkWidget *widget, const char *name) { gtk_style_context_add_class(gtk_widget_get_style_context(widget), name); }

/* ---------------------------------------------------------------- menus */
typedef struct { char *title, *shape; GPtrArray *actions; void (*chosen)(void *, int64_t); void *data; } Bar;
typedef struct { Bar *bar; int64_t row; } Pick;
static void bar_chosen(GSimpleAction *action, GVariant *value, gpointer data) { Pick *p = data; p->bar->chosen(p->bar->data, p->row); }
static void free_pick(gpointer data, GClosure *closure) { g_free(data); }

void pk_item_keys(GtkApplication *app, GMenuItem *item, const char *full, const char *keys); /* pacific.c */

/* Rows from *at that are at least this deep. Lines divide a menu into sections. */
static GMenu *fill(GtkApplication *app, Bar *bar, const pk_menu_row *rows, int64_t count, int64_t *at, int depth) {
	GMenu *menu = g_menu_new();
	g_autoptr(GMenu) part = g_menu_new();
	while (*at < count && rows[*at].depth >= depth) {
		int64_t n = (*at)++;
		const pk_menu_row *r = rows + n;
		if (!strcmp(r->title, "-")) {
			g_menu_append_section(menu, NULL, G_MENU_MODEL(part));
			g_object_unref(part);
			part = g_menu_new();
			continue;
		}
		if (*at < count && rows[*at].depth > depth) {
			g_autoptr(GMenu) inner = fill(app, bar, rows, count, at, depth + 1);
			g_menu_append_submenu(part, r->title, G_MENU_MODEL(inner));
			continue;
		}
		static int serial;
		g_autofree char *name = g_strdup_printf("pkd-%d", ++serial), *full = g_strdup_printf("app.%s", name);
		GSimpleAction *action = r->state ? g_simple_action_new_stateful(name, NULL, g_variant_new_boolean(r->state == 2)) : g_simple_action_new(name, NULL);
		Pick *pick = g_new(Pick, 1);
		*pick = (Pick){ bar, n };
		g_signal_connect_data(action, "activate", G_CALLBACK(bar_chosen), pick, free_pick, 0);
		g_simple_action_set_enabled(action, r->enabled);
		g_action_map_add_action(G_ACTION_MAP(app), G_ACTION(action));
		bar->actions->pdata[n] = action; /* the map owns a reference, and so do we */
		g_autoptr(GMenuItem) item = g_menu_item_new(r->title, full);
		if (r->keys && *r->keys)
			pk_item_keys(app, item, full, r->keys);
		g_menu_append_item(part, item);
	}
	g_menu_append_section(menu, NULL, G_MENU_MODEL(part));
	return menu;
}

API void pk_live_menu(const char *title, const pk_menu_row *rows, int64_t count, void (*chosen)(void *, int64_t), void *data) {
	static GPtrArray *bars; /* in the order of the menu bar */
	GtkApplication *app = GTK_APPLICATION(g_application_get_default());
	GMenuModel *model = app ? gtk_application_get_menubar(app) : NULL;
	if (!model)
		return;
	if (!bars)
		bars = g_ptr_array_new();
	g_autoptr(GString) shape = g_string_new(NULL);
	for (int64_t n = 0; n < count; n++)
		g_string_append_printf(shape, "%d\t%s\t%s\t%d\n", rows[n].depth, rows[n].title, rows[n].keys ? rows[n].keys : "", rows[n].state > 0);
	Bar *bar = NULL;
	guint place = 0;
	for (; place < bars->len && !bar; place++)
		if (!strcmp(((Bar *)bars->pdata[place])->title, title))
			bar = bars->pdata[place];
	if (bar) {
		place--;
		bar->chosen = chosen, bar->data = data;
		if (!strcmp(bar->shape, shape->str)) {
			for (int64_t n = 0; n < count; n++) {
				GSimpleAction *action = bar->actions->pdata[n];
				if (!action)
					continue;
				if (g_action_get_enabled(G_ACTION(action)) != rows[n].enabled)
					g_simple_action_set_enabled(action, rows[n].enabled);
				g_autoptr(GVariant) now = g_action_get_state(G_ACTION(action));
				if (now && g_variant_get_boolean(now) != (rows[n].state == 2))
					g_simple_action_set_state(action, g_variant_new_boolean(rows[n].state == 2));
			}
			return;
		}
		for (guint n = 0; n < bar->actions->len; n++)
			if (bar->actions->pdata[n]) {
				g_autofree char *full = g_strdup_printf("app.%s", g_action_get_name(bar->actions->pdata[n]));
				gtk_application_set_accels_for_action(app, full, (const char *[]){ NULL });
				g_action_map_remove_action(G_ACTION_MAP(app), g_action_get_name(bar->actions->pdata[n]));
				g_object_unref(bar->actions->pdata[n]);
			}
		g_menu_remove(G_MENU(model), g_menu_model_get_n_items(model) - bars->len + place);
		g_free(bar->shape);
		g_ptr_array_unref(bar->actions);
	} else {
		bar = g_new0(Bar, 1);
		*bar = (Bar){ .title = g_strdup(title), .chosen = chosen, .data = data };
		g_ptr_array_add(bars, bar);
		place = bars->len - 1;
	}
	bar->shape = g_strdup(shape->str);
	bar->actions = g_ptr_array_new();
	g_ptr_array_set_size(bar->actions, (int)count);
	int64_t at = 0;
	g_autoptr(GMenu) menu = fill(app, bar, rows, count, &at, 0);
	/* Menus from here come after any that pk_menu made. Without this bar's own, bars->len - 1 of ours are there now. */
	g_menu_insert_submenu(G_MENU(model), g_menu_model_get_n_items(model) - (bars->len - 1) + place, title, G_MENU_MODEL(menu));
}

int pacific_glass_start(void); /* ../../glass/client.c */
int pacific_glass_set(GdkWindow *window, const int *rows, int count);
/* A menu is as clear as style.css makes it, so the desktop has to frost what is behind. Rows of pixels make the round shape. */
static gboolean frost(GtkWidget *menu, cairo_t *cr, gpointer data) {
	enum { R = 11 };
	GdkWindow *surface = gtk_widget_get_window(gtk_widget_get_toplevel(menu));
	GtkAllocation box;
	gtk_widget_get_allocation(menu, &box);
	GtkAllocation *last = g_object_get_data(G_OBJECT(menu), "pk-frosted");
	if (!surface || !pacific_glass_start() || box.width < 2 * R || box.height < 2 * R || (last && !memcmp(last, &box, sizeof box)))
		return FALSE;
	int rows[4 * (2 * R + 1)], count = 0;
	for (int n = 0; n < R; n++) {
		double up = R - n - .5, inset = R - __builtin_sqrt(R * R - up * up);
		for (int side = 0; side < 2; side++, count++)
			memcpy(rows + 4 * count, (int[]){ box.x + (int)(inset + .5), side ? box.y + box.height - 1 - n : box.y + n, box.width - 2 * (int)(inset + .5), 1 }, 4 * sizeof(int));
	}
	memcpy(rows + 4 * count++, (int[]){ box.x, box.y + R, box.width, box.height - 2 * R }, 4 * sizeof(int));
	pacific_glass_set(surface, rows, count);
	g_object_set_data_full(G_OBJECT(menu), "pk-frosted", g_memdup2(&box, sizeof box), g_free);
	return FALSE;
}
static void frost_again(GtkWidget *menu, gpointer data) { g_object_set_data(G_OBJECT(menu), "pk-frosted", NULL); }

typedef struct { void (*chosen)(void *, int64_t); void *data; int64_t row; } Choice;
static void popup_chosen(GtkWidget *widget, Choice *c) { c->chosen(c->data, c->row); }
static GtkWidget *popup(const pk_menu_row *rows, int64_t count, int64_t *at, int depth, void (*chosen)(void *, int64_t), void *data) {
	GtkWidget *menu = gtk_menu_new();
	dress(menu, "pk-dropdown");
	g_signal_connect(menu, "draw", G_CALLBACK(frost), NULL);
	g_signal_connect(menu, "unmap", G_CALLBACK(frost_again), NULL);
	bool marks = false;
	while (*at < count && rows[*at].depth >= depth) {
		int64_t n = (*at)++;
		const pk_menu_row *r = rows + n;
		GtkWidget *row;
		if (!strcmp(r->title, "-"))
			row = gtk_separator_menu_item_new();
		else if (r->state) {
			row = gtk_check_menu_item_new_with_label(r->title);
			gtk_check_menu_item_set_active(GTK_CHECK_MENU_ITEM(row), r->state == 2);
			marks = true;
		} else
			row = gtk_menu_item_new_with_label(r->title);
		gtk_widget_set_sensitive(row, r->enabled || !strcmp(r->title, "-"));
		if (*at < count && rows[*at].depth > depth)
			gtk_menu_item_set_submenu(GTK_MENU_ITEM(row), popup(rows, count, at, depth + 1, chosen, data));
		else if (strcmp(r->title, "-")) {
			Choice *choice = g_new(Choice, 1);
			*choice = (Choice){ chosen, data, n };
			g_signal_connect_data(row, "activate", G_CALLBACK(popup_chosen), choice, free_pick, 0);
		}
		gtk_menu_shell_append(GTK_MENU_SHELL(menu), row);
	}
	gtk_menu_set_reserve_toggle_size(GTK_MENU(menu), marks);
	return menu;
}
API void pk_menu_under(pk_window *w, const pk_menu_row *rows, int64_t count, double x, double y, double width, double height, void (*chosen)(void *, int64_t), void *data) {
	int64_t at = 0;
	GtkWidget *window = pk_window_native(w), *menu = popup(rows, count, &at, 0, chosen, data);
	gtk_widget_show_all(menu);
	gtk_menu_attach_to_widget(GTK_MENU(menu), window, NULL);
	g_signal_connect_after(menu, "selection-done", G_CALLBACK(gtk_widget_destroy), NULL);
	if (width <= 0) {
		gtk_menu_popup_at_pointer(GTK_MENU(menu), NULL);
		return;
	}
	int left = 0, top = 0;
	GList *parts = gtk_container_get_children(GTK_CONTAINER(gtk_bin_get_child(GTK_BIN(window)))); /* the title bar, if there is one, and the content */
	gtk_widget_translate_coordinates(g_list_last(parts)->data, window, 0, 0, &left, &top);
	g_list_free(parts);
	GdkRectangle below = { (int)(left + x), (int)(top + y), (int)width, (int)height };
	gtk_menu_popup_at_rect(GTK_MENU(menu), gtk_widget_get_window(window), &below, GDK_GRAVITY_SOUTH_WEST, GDK_GRAVITY_NORTH_WEST, NULL);
}

/* ---------------------------------------------------------------- icons */
API void *pk_icon(const char *name, int32_t pixels, int64_t *length) {
	*length = 0;
	if (!name || !*name || pixels < 1)
		return NULL;
	g_autoptr(GdkPixbuf) picture = *name == '/' ? gdk_pixbuf_new_from_file_at_scale(name, pixels, pixels, TRUE, NULL)
	                                           : gtk_icon_theme_load_icon(gtk_icon_theme_get_default(), name, pixels, GTK_ICON_LOOKUP_FORCE_SIZE, NULL);
	char *bytes = NULL;
	gsize count = 0;
	if (!picture || !gdk_pixbuf_save_to_buffer(picture, &bytes, &count, "png", NULL, "compression", "1", NULL))
		return NULL;
	*length = (int64_t)count;
	return bytes;
}

/* ---------------------------------------------------------------- when pictures reach the screen */
enum { KEPT = 1024 };
typedef struct {
	GtkWidget *window;
	struct wl_event_queue *queue;
	gint64 began, counted;
	float took[KEPT];
	int64_t presented, dropped;
	double refresh, last;
	uint32_t flags;
	GList *asked; /* those that the desktop has not answered yet */
} Watch;
typedef struct { Watch *watch; gint64 began; struct wp_presentation_feedback *feedback; } Asked;
static struct wp_presentation *presentation;
static struct wl_event_queue *queue;
static uint32_t screen_clock = CLOCK_MONOTONIC;

static void answered(Asked *a) {
	if (a->watch)
		a->watch->asked = g_list_remove(a->watch->asked, a);
	wp_presentation_feedback_destroy(a->feedback);
	g_free(a);
}
static void on_output(void *data, struct wp_presentation_feedback *f, struct wl_output *output) {}
static void on_presented(void *data, struct wp_presentation_feedback *f, uint32_t high, uint32_t low, uint32_t nano, uint32_t refresh, uint32_t seq_high, uint32_t seq_low, uint32_t flags) {
	Asked *a = data;
	Watch *w = a->watch;
	if (w) {
		double shown = ((double)(((uint64_t)high << 32) + low)) * 1e3 + nano / 1e6, took = shown - a->began / 1e3;
		if (took >= 0 && took < 1e4) {
			w->took[w->presented++ % KEPT] = (float)took;
			w->last = took;
		}
		w->refresh = refresh / 1e6, w->flags = flags;
	}
	answered(a);
}
static void on_discarded(void *data, struct wp_presentation_feedback *f) {
	Asked *a = data;
	if (a->watch)
		a->watch->dropped++;
	answered(a);
}
static const struct wp_presentation_feedback_listener feedback_events = { on_output, on_presented, on_discarded };
static void on_clock(void *data, struct wp_presentation *p, uint32_t id) { screen_clock = id; }
static const struct wp_presentation_listener clock_events = { on_clock };
static void on_global(void *data, struct wl_registry *registry, uint32_t name, const char *interface, uint32_t version) {
	if (!strcmp(interface, wp_presentation_interface.name))
		presentation = wl_registry_bind(registry, name, &wp_presentation_interface, 1);
}
static void on_gone(void *data, struct wl_registry *registry, uint32_t name) {}
static const struct wl_registry_listener registry_events = { on_global, on_gone };

static struct wl_display *server(void) {
	GdkDisplay *display = gdk_display_get_default();
	return display && GDK_IS_WAYLAND_DISPLAY(display) ? gdk_wayland_display_get_wl_display(display) : NULL;
}
static bool find_presentation(void) {
	static bool looked;
	struct wl_display *d = server();
	if (looked || !d)
		return presentation != NULL;
	looked = true;
	queue = wl_display_create_queue(d);
	struct wl_display *mine = wl_proxy_create_wrapper(d);
	wl_proxy_set_queue((struct wl_proxy *)mine, queue);
	struct wl_registry *registry = wl_display_get_registry(mine);
	wl_proxy_wrapper_destroy(mine);
	wl_registry_add_listener(registry, &registry_events, NULL);
	wl_display_roundtrip_queue(d, queue);
	if (presentation) {
		wp_presentation_add_listener(presentation, &clock_events, NULL);
		wl_display_roundtrip_queue(d, queue);
	}
	wl_registry_destroy(registry);
	if (presentation && screen_clock != CLOCK_MONOTONIC)
		g_clear_pointer(&presentation, wp_presentation_destroy); /* its times can't be compared with ours */
	return presentation != NULL;
}

static gboolean drawing_begins(GtkWidget *window, cairo_t *cr, Watch *w) { w->began = g_get_monotonic_time(); return FALSE; }
/* GTK commits the surface right after this, and the question belongs to the next commit. */
static gboolean drawing_ends(GtkWidget *window, cairo_t *cr, Watch *w) {
	wl_display_dispatch_queue_pending(server(), queue);
	struct wl_surface *surface = gtk_widget_get_window(window) ? gdk_wayland_window_get_wl_surface(gtk_widget_get_window(window)) : NULL;
	if (!surface || w->counted == w->began || g_list_length(w->asked) > 32 || !gtk_cairo_should_draw_window(cr, gtk_widget_get_window(window)))
		return FALSE;
	w->counted = w->began;
	Asked *a = g_new0(Asked, 1);
	a->watch = w, a->began = w->began, a->feedback = wp_presentation_feedback(presentation, surface);
	wp_presentation_feedback_add_listener(a->feedback, &feedback_events, a);
	w->asked = g_list_prepend(w->asked, a);
	return FALSE;
}
static void watch_ends(GtkWidget *window, Watch *w) {
	for (GList *l = w->asked; l; l = l->next)
		((Asked *)l->data)->watch = NULL; /* the answer still comes, and then frees it */
	g_list_free(w->asked);
	g_free(w);
}
static int smaller(const void *a, const void *b) { return (*(float *)a > *(float *)b) - (*(float *)a < *(float *)b); }
API bool pk_window_presentation(pk_window *window, pk_presentation *out, bool reset) {
	GtkWidget *native = pk_window_native(window);
	Watch *w = g_object_get_data(G_OBJECT(native), "pk-presentation");
	pk_presentation p = { .size = out->size };
	if (!find_presentation()) {
		memcpy(out, &p, MIN(out->size, sizeof p));
		return false;
	}
	if (!w) {
		w = g_new0(Watch, 1);
		w->window = native;
		g_object_set_data(G_OBJECT(native), "pk-presentation", w);
		g_signal_connect(native, "draw", G_CALLBACK(drawing_begins), w);
		g_signal_connect_after(native, "draw", G_CALLBACK(drawing_ends), w);
		g_signal_connect(native, "destroy", G_CALLBACK(watch_ends), w);
	}
	wl_display_dispatch_queue_pending(server(), queue);
	p.presented = w->presented, p.dropped = w->dropped, p.refresh = w->refresh, p.last = w->last;
	p.in_step = w->flags & WP_PRESENTATION_FEEDBACK_KIND_VSYNC, p.by_hardware = w->flags & WP_PRESENTATION_FEEDBACK_KIND_HW_CLOCK, p.direct = w->flags & WP_PRESENTATION_FEEDBACK_KIND_ZERO_COPY;
	int n = (int)MIN(w->presented, KEPT);
	if (n) {
		g_autofree float *all = g_memdup2(w->took, n * sizeof(float));
		qsort(all, n, sizeof(float), smaller);
		for (int i = 0; i < n; i++)
			p.mean += all[i] / n;
		p.middle = all[(n - 1) / 2], p.most = all[(n * 95 + 99) / 100 - 1], p.worst = all[n - 1];
	}
	if (reset)
		w->presented = w->dropped = 0;
	memcpy(out, &p, MIN(out->size, sizeof p));
	return true;
}
