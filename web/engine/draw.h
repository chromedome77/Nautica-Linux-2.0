#pragma once
#include "include/cef_render_handler.h"
#include <EGL/egl.h>
#include <EGL/eglext.h>
#include <GLES3/gl3.h>
#include <GLES2/gl2ext.h>
#include <gtk/gtk.h>
#include <vector>
#include <wayland-client.h>
#include <wayland-egl.h>

bool draw_start(); // main thread

/// A scroll bar's knob, drawn over the page.
struct Bar { float x, y, width, height, grey, alpha; };

/// A part of a window that shows Chromium's pictures. make and place are for the main thread, the rest for Chromium's UI thread.
struct Layer {
	wl_surface *surface = nullptr;
	wl_subsurface *sub = nullptr;
	wl_egl_window *native = nullptr;
	EGLSurface target = EGL_NO_SURFACE;
	int shown_width = 0, shown_height = 0;
	bool shown = false, had_bars = false;
	CefRect history[3]; // previous swaps, for EGL buffer age
	// The last picture stays, to be shown again at once when the place changes or the page comes back.
	GLuint texture = 0, frame = 0;
	CefRect changed;
	int image_width = 0, image_height = 0;
	void make(GdkWindow *parent, int scale);
	void place(int x, int y);
	bool use();
	bool keep(const CefAcceleratedPaintInfo &, const CefRenderHandler::RectList &);
	bool show(int width, int height, const double radius[2] /* lower left and right corner */, const Bar *bars = nullptr, int count = 0, bool new_frame = false); // in real pixels
	void hide();
	void drop();   // off the window
	void forget(); // the picture
	std::vector<uint8_t> read(int width, int height, bool edge = false);
};
