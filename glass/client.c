/* Asks the compositor to frost what is behind part of a window, with the standard
 * ext-background-effect-v1 protocol. pacifickit/glass.py calls these three functions. */
#include <gdk/gdkwayland.h>
#include <string.h>
#include "effect-client.h"

static struct ext_background_effect_manager_v1 *manager;
static struct wl_compositor *compositor;
static int can_blur;

typedef struct {
	struct ext_background_effect_surface_v1 *effect;
} Glass;

static void capabilities(void *data, struct ext_background_effect_manager_v1 *m, uint32_t flags) {
	can_blur = (flags & EXT_BACKGROUND_EFFECT_MANAGER_V1_CAPABILITY_BLUR) != 0;
}
static const struct ext_background_effect_manager_v1_listener manager_listener = { capabilities };

static void offered(void *data, struct wl_registry *registry, uint32_t name, const char *interface, uint32_t version) {
	if (!strcmp(interface, ext_background_effect_manager_v1_interface.name) && !manager) {
		manager = wl_registry_bind(registry, name, &ext_background_effect_manager_v1_interface, 1);
		ext_background_effect_manager_v1_add_listener(manager, &manager_listener, NULL);
	}
}
static void withdrawn(void *data, struct wl_registry *registry, uint32_t name) {}
static const struct wl_registry_listener registry_listener = { offered, withdrawn };

/* 1 if the compositor can blur. Uses a queue of its own, so GTK's events stay in order. */
__attribute__((visibility("default"))) int pacific_glass_start(void) {
	GdkDisplay *display = gdk_display_get_default();
	if (manager || !display || !GDK_IS_WAYLAND_DISPLAY(display))
		return can_blur;
	struct wl_display *link = gdk_wayland_display_get_wl_display(display);
	compositor = gdk_wayland_display_get_wl_compositor(display);
	struct wl_event_queue *queue = wl_display_create_queue(link);
	struct wl_display *wrapped = wl_proxy_create_wrapper(link);
	wl_proxy_set_queue((struct wl_proxy *)wrapped, queue);
	struct wl_registry *registry = wl_display_get_registry(wrapped);
	wl_registry_add_listener(registry, &registry_listener, NULL);
	wl_display_roundtrip_queue(link, queue);
	if (manager) {
		wl_display_roundtrip_queue(link, queue);
		wl_proxy_set_queue((struct wl_proxy *)manager, NULL);
	}
	wl_registry_destroy(registry);
	wl_proxy_wrapper_destroy(wrapped);
	wl_event_queue_destroy(queue);
	return can_blur;
}

static void release(gpointer data) {
	Glass *glass = data;
	ext_background_effect_surface_v1_destroy(glass->effect);
	g_free(glass);
}

/* Call it before GTK destroys the surface, which is when the window is hidden. */
__attribute__((visibility("default"))) void pacific_glass_clear(GdkWindow *window) {
	g_object_set_data(G_OBJECT(window), "pacific-glass", NULL);
}

/* rows holds count rectangles of x, y, width, height. They apply when the window is drawn next. */
__attribute__((visibility("default"))) int pacific_glass_set(GdkWindow *window, const int *rows, int count) {
	if (!can_blur || !GDK_IS_WAYLAND_WINDOW(window))
		return 0;
	struct wl_surface *surface = gdk_wayland_window_get_wl_surface(window);
	if (!surface)
		return 0;
	Glass *glass = g_object_get_data(G_OBJECT(window), "pacific-glass");
	if (!glass) {
		glass = g_new0(Glass, 1);
		glass->effect = ext_background_effect_manager_v1_get_background_effect(manager, surface);
		g_object_set_data_full(G_OBJECT(window), "pacific-glass", glass, release);
	}
	struct wl_region *region = wl_compositor_create_region(compositor);
	for (int n = 0; n < count; n++, rows += 4)
		wl_region_add(region, rows[0], rows[1], rows[2], rows[3]);
	ext_background_effect_surface_v1_set_blur_region(glass->effect, region);
	wl_region_destroy(region);
	return 1;
}
