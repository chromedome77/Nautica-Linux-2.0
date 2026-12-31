#include "float.h"
#include <gtk/gtk.h>
#include <gtk-layer-shell.h>
#include <algorithm>
extern "C" void *pk_window_native(pk_window *);
extern "C" void pk_window_drag(pk_window *);
void floatFrame(int on) {
    static GtkCssProvider *none = nullptr; auto screen = gdk_screen_get_default(); if (!screen) return;
    if (!none) { none = gtk_css_provider_new(); gtk_css_provider_load_from_data(none, "window.pk-window:not(.pk-popover) decoration, window.pk-window:not(.pk-popover) decoration:backdrop { box-shadow: none; border: none; margin: 0; background: none; }", -1, nullptr); }
    gtk_style_context_remove_provider_for_screen(screen, GTK_STYLE_PROVIDER(none)); if (!on) gtk_style_context_add_provider_for_screen(screen, GTK_STYLE_PROVIDER(none), GTK_STYLE_PROVIDER_PRIORITY_USER+40);
}
static GdkRectangle screenOf(GtkWidget *w) { auto d = gtk_widget_get_display(w); auto s = gtk_widget_get_window(w); auto m = s ? gdk_display_get_monitor_at_window(d, s) : nullptr; if (!m) m = gdk_display_get_monitor(d, 0); GdkRectangle r{0, 0, 1440, 900}; if (m) gdk_monitor_get_geometry(m, &r); return r; }
/// A bubble over a front window is told no final place, and the kit up to pacific-swift of 2026-12-31 reads it all the same (popover_moved). Its beak then keeps the side that was asked for.
static gboolean placeless(GSignalInvocationHint *hint, guint n, const GValue *v, gpointer) { if (n > 2 && !g_value_get_pointer(v+2)) g_signal_handlers_block_matched(g_value_get_object(v), G_SIGNAL_MATCH_ID, hint->signal_id, 0, nullptr, nullptr, nullptr); return TRUE; }
void floatFront(pk_window *window, int x, int y, int w, int h) {
    auto g = window ? static_cast<GtkWidget *>(pk_window_native(window)) : nullptr; if (!g || !gtk_layer_is_supported()) return;
    static gulong guard = g_signal_add_emission_hook(g_signal_lookup("moved-to-rect", GDK_TYPE_WINDOW), 0, placeless, nullptr, nullptr); (void)guard;
    auto s = screenOf(g); auto t = GTK_WINDOW(g); if (x == -1 && y == -1) x = (s.width-w)/2, y = (s.height-h)/2;
    gtk_widget_hide(g); gtk_widget_unrealize(g); gtk_layer_init_for_window(t); gtk_layer_set_namespace(t, g_get_prgname()); gtk_layer_set_layer(t, GTK_LAYER_SHELL_LAYER_OVERLAY); gtk_layer_set_keyboard_mode(t, GTK_LAYER_SHELL_KEYBOARD_MODE_ON_DEMAND); gtk_layer_set_exclusive_zone(t, -1);
    gtk_layer_set_anchor(t, GTK_LAYER_SHELL_EDGE_LEFT, TRUE); gtk_layer_set_anchor(t, GTK_LAYER_SHELL_EDGE_TOP, TRUE); gtk_layer_set_margin(t, GTK_LAYER_SHELL_EDGE_LEFT, std::clamp(x, -w/2, std::max(0, s.width-w/2))); gtk_layer_set_margin(t, GTK_LAYER_SHELL_EDGE_TOP, std::clamp(y, -h/2, std::max(0, s.height-h/2)));
    g_object_set_data(G_OBJECT(g), "device-outline", nullptr); gtk_widget_show(g);
}
void floatYield(pk_window *window, int on) { auto g = window ? static_cast<GtkWidget *>(pk_window_native(window)) : nullptr; if (g && gtk_layer_is_layer_window(GTK_WINDOW(g))) { gtk_layer_set_layer(GTK_WINDOW(g), on ? GTK_LAYER_SHELL_LAYER_BOTTOM : GTK_LAYER_SHELL_LAYER_OVERLAY); gtk_layer_try_force_commit(GTK_WINDOW(g)); /* a covered window is never redrawn, and would stay down there */ } }
int floatRoom(pk_window *window) { auto g = window ? static_cast<GtkWidget *>(pk_window_native(window)) : nullptr; return g && gtk_layer_is_layer_window(GTK_WINDOW(g)) ? screenOf(g).width-gtk_layer_get_margin(GTK_WINDOW(g), GTK_LAYER_SHELL_EDGE_LEFT) : 1<<20; }
void floatMove(pk_window *window, int *x, int *y) {
    auto g = window ? static_cast<GtkWidget *>(pk_window_native(window)) : nullptr; if (!g || !gtk_layer_is_layer_window(GTK_WINDOW(g))) return; auto t = GTK_WINDOW(g); auto s = screenOf(g); int w = gtk_widget_get_allocated_width(g), h = gtk_widget_get_allocated_height(g);
    *x = std::clamp(gtk_layer_get_margin(t, GTK_LAYER_SHELL_EDGE_LEFT)+*x, -w/2, std::max(0, s.width-w/2)); *y = std::clamp(gtk_layer_get_margin(t, GTK_LAYER_SHELL_EDGE_TOP)+*y, -h/2, std::max(0, s.height-h/2));
    gtk_layer_set_margin(t, GTK_LAYER_SHELL_EDGE_LEFT, *x); gtk_layer_set_margin(t, GTK_LAYER_SHELL_EDGE_TOP, *y);
}
void floatCarry(pk_window *w) { if (w) pk_window_drag(w); }
void floatShape(pk_window *window, Device *d) {
    auto w = window ? static_cast<GtkWidget *>(pk_window_native(window)) : nullptr; if (!w || !d) return;
    int dx = 0, dy = 0, W, H; deviceSize(d, &W, &H); if (auto in = gtk_bin_get_child(GTK_BIN(w))) gtk_widget_translate_coordinates(in, w, 0, 0, &dx, &dy);
    auto r = cairo_region_create(); constexpr int S = 4; // rows of 4: a rough outline is enough, and quick
    for (int y = 0; y < H; y += S) for (int x = 0; x < W;) { if (!deviceSolid(d, x+S/2, y+S/2)) { x += S; continue; } int from = x; while (x < W && deviceSolid(d, x+S/2, y+S/2)) x += S; cairo_rectangle_int_t q{dx+from, dy+y, x-from, S}; cairo_region_union_rectangle(r, &q); }
    auto last = static_cast<cairo_region_t *>(g_object_get_data(G_OBJECT(w), "device-outline"));
    if (last && cairo_region_equal(last, r)) { cairo_region_destroy(r); return; }
    gtk_widget_input_shape_combine_region(w, r); g_object_set_data_full(G_OBJECT(w), "device-outline", r, [](gpointer p) { cairo_region_destroy(static_cast<cairo_region_t *>(p)); });
}
