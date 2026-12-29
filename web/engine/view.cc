// The widget that a page lives in: where it is, the pointer, two fingers, the keyboard, other writing systems, and dragging.
#include "page.h"
#include "include/cef_stream.h"
#include "include/cef_image.h"
#include <gdk/gdkkeysyms.h>
#include <cmath>
#include <glib/gstdio.h>

typedef std::function<void(CefRefPtr<CefBrowser>)> Act;
static Page *of(gpointer page) { return static_cast<Page *>(page); }

static uint32_t flags(guint state) {
	uint32_t f = 0;
	if (state & GDK_SHIFT_MASK) f |= CEF_EVENTFLAG_SHIFT_DOWN;
	if (state & GDK_CONTROL_MASK) f |= CEF_EVENTFLAG_CONTROL_DOWN;
	if (state & GDK_MOD1_MASK) f |= CEF_EVENTFLAG_ALT_DOWN;
	if (state & (GDK_SUPER_MASK | GDK_MOD4_MASK | GDK_META_MASK)) f |= CEF_EVENTFLAG_COMMAND_DOWN;
	if (state & GDK_LOCK_MASK) f |= CEF_EVENTFLAG_CAPS_LOCK_ON;
	if (state & GDK_MOD2_MASK) f |= CEF_EVENTFLAG_NUM_LOCK_ON;
	if (state & GDK_BUTTON1_MASK) f |= CEF_EVENTFLAG_LEFT_MOUSE_BUTTON;
	if (state & GDK_BUTTON2_MASK) f |= CEF_EVENTFLAG_MIDDLE_MOUSE_BUTTON;
	if (state & GDK_BUTTON3_MASK) f |= CEF_EVENTFLAG_RIGHT_MOUSE_BUTTON;
	return f;
}

// ---- where it is -----------------------------------------------------------------------------------------------

void Page::placed() {
	GdkWindow *own = gtk_widget_get_window(widget);
	if (!own || !gtk_widget_get_mapped(widget))
		return;
	int x = 0, y = 0;
	GdkWindow *top = own;
	while (gdk_window_get_window_type(top) == GDK_WINDOW_CHILD) {
		int a, b;
		gdk_window_get_position(top, &a, &b);
		x += a, y += b, top = gdk_window_get_parent(top);
	}
	int w = MAX(1, gtk_widget_get_allocated_width(widget)), h = MAX(1, gtk_widget_get_allocated_height(widget)), s = gtk_widget_get_scale_factor(widget), hertz = 60;
	if (GdkMonitor *m = gdk_display_get_monitor_at_window(gdk_window_get_display(top), top))
		hertz = MAX(30, (int)lround(gdk_monitor_get_refresh_rate(m) / 1000.));
	bool moved, sized, scaled, paced;
	{
		std::lock_guard<std::mutex> hold(lock);
		moved = x != left || y != top_edge, sized = w != width || h != height, scaled = s != scale, paced = hertz != rate;
		left = x, top_edge = y, width = w, height = h, scale = s, rate = hertz;
	}
	if (moved || !positioned) {
		if (part)
			wl_subsurface_set_position(part, x, y), gtk_widget_queue_draw(gtk_widget_get_toplevel(widget));
		positioned = part != nullptr;
	}
	if (!sized && !scaled && !paced)
		return;
	CefRefPtr<Page> me = this;
	on_ui([me, scaled, paced, s] {
		if (scaled && me->view.surface)
			wl_surface_set_buffer_scale(me->view.surface, s);
		me->redraw();
		if (!me->browser)
			return;
		auto host = me->browser->GetHost();
		if (scaled)
			host->NotifyScreenInfoChanged();
		if (paced)
			host->SetWindowlessFrameRate(me->rate);
		host->WasResized();
	});
}
static void sized(GtkWidget *, GdkRectangle *, gpointer p) { of(p)->placed(); }
static gboolean top_changed(GtkWidget *, GdkEvent *, gpointer p) {
	of(p)->placed();
	return FALSE;
}

static gboolean mapped(GtkWidget *w, GdkEvent *, gpointer p) {
	Page *page = of(p);
	if (!page->part) {
		GdkWindow *top = gdk_window_get_effective_toplevel(gtk_widget_get_window(w));
		int s = gtk_widget_get_scale_factor(w);
		Layer fresh;
		fresh.make(top, s);
		page->part = fresh.sub, page->positioned = false;
		CefRefPtr<Page> me = page;
		on_ui([me, fresh] {
			Layer &v = me->view;
			v.surface = fresh.surface, v.sub = fresh.sub, v.native = fresh.native, v.target = fresh.target;
			v.shown = false, v.shown_width = v.shown_height = 0;
		});
	}
	page->placed();
	page->seen(true);
	return FALSE;
}
void Page::seen(bool yes) {
	{
		std::lock_guard<std::mutex> hold(lock);
		visible = yes;
	}
	if (!yes) {
		gliding_stop();
		if (typing)
			gtk_im_context_reset(typing);
	}
	CefRefPtr<Page> me = this;
	on_ui([me, yes] {
		if (yes)
			me->redraw();
		else
			me->view.hide(), me->popup_open = false, me->popup.hide();
		if (me->browser) {
			me->browser->GetHost()->WasHidden(!yes);
			if (yes)
				me->browser->GetHost()->WasResized();
		}
	});
}
static void unmapped(GtkWidget *, gpointer p) { of(p)->seen(false); }
static void unrealized(GtkWidget *, gpointer p) {
	Page *page = of(p);
	page->part = page->popup_part = nullptr;
	gtk_im_context_set_client_window(page->typing, nullptr);
	CefRefPtr<Page> me = page;
	on_ui([me] { me->view.drop(), me->popup.drop(); });
}

static gboolean drawn(GtkWidget *w, cairo_t *c, gpointer p) {
	// Seen only until the first picture is there, and at the edge while the window grows.
	Page *page = of(p);
	double wide = gtk_widget_get_allocated_width(w), high = gtk_widget_get_allocated_height(w), l, r;
	{
		std::lock_guard<std::mutex> hold(page->lock);
		l = page->radius[0], r = page->radius[1];
	}
	cairo_new_path(c);
	cairo_move_to(c, 0, 0), cairo_line_to(c, wide, 0);
	cairo_arc(c, wide - r, high - r, r, 0, G_PI / 2), cairo_arc(c, l, high - l, l, G_PI / 2, G_PI);
	cairo_close_path(c);
	double g = page->backdrop >= 0 ? -1 : dark_look ? .118 : 1;
	if (g < 0)
		cairo_set_source_rgb(c, (page->backdrop >> 16) / 255., (page->backdrop >> 8 & 255) / 255., (page->backdrop & 255) / 255.);
	else
		cairo_set_source_rgb(c, g, g, g);
	cairo_fill(c);
	return FALSE;
}

// ---- the pointer ------------------------------------------------------------------------------------------------

static CefMouseInputEvent mouse(cef_mouse_input_event_type_t type, double x, double y, guint state) {
	CefMouseInputEvent e;
	e.type = type;
	e.x = e.screen_x = (float)x, e.y = e.screen_y = (float)y;
	e.modifiers = flags(state);
	e.button = CEF_MOUSE_BUTTON_NONE;
	e.pointer_type = CEF_POINTER_TYPE_MOUSE;
	return e;
}
/// The pointer on a scroll bar is nothing for the page.
bool Page::on_bar(GdkEvent *event) {
	double x = 0, y = 0;
	gdk_event_get_coords(event, &x, &y);
	double w = gtk_widget_get_allocated_width(widget), h = gtk_widget_get_allocated_height(widget);
	int old = bar_hover, now = bar_held;
	if (!now && !(event->type == GDK_MOTION_NOTIFY && event->motion.state & (GDK_BUTTON1_MASK | GDK_BUTTON3_MASK)) && event->type != GDK_LEAVE_NOTIFY)
		for (int n = 1; n <= 2; n++) {
			Knob k = knob(n, w, h, seen_scroll);
			double across = n == 1 ? w - x : h - y, along = n == 1 ? y : x;
			if (k.length > 0 && bars_strength() > 0 && across >= 0 && across < (old == n ? 15 : 11) && along >= k.at - 4 && along <= k.at + k.length + 4)
				now = n;
		}
	if (now != old) {
		bar_hover = now;
		CefRefPtr<Page> me = this;
		on_ui([me, now] { now ? me->redraw() : me->show_bars(true); });
		if (now)
			gdk_window_set_cursor(gtk_widget_get_window(widget), nullptr);
	}
	if (event->type == GDK_BUTTON_PRESS && now && event->button.button == 1) {
		bar_held = now, bar_from = now == 1 ? y : x, bar_start = now == 1 ? seen_scroll.y : seen_scroll.x;
		return true;
	}
	if (event->type == GDK_BUTTON_RELEASE && bar_held) {
		bar_held = 0;
		return true;
	}
	if (event->type == GDK_MOTION_NOTIFY && bar_held) {
		Knob k = knob(bar_held, w, h, seen_scroll);
		double to = MAX(0, bar_start + ((bar_held == 1 ? y : x) - bar_from) * k.each) / zoom;
		g_autofree char *code = g_strdup_printf("scrollTo({%s:%d,behavior:'instant'})", bar_held == 1 ? "top" : "left", (int)to);
		std::string text = code;
		CefRefPtr<Page> me = this;
		with([me, text](auto) { me->evaluate(text, nullptr); });
	}
	return now != 0;
}
static gboolean moved(GtkWidget *, GdkEventMotion *event, gpointer p) {
	Page *page = of(p);
	page->pointer_x = event->x, page->pointer_y = event->y;
	if (page->on_bar((GdkEvent *)event))
		return TRUE;
	CefMouseInputEvent e = mouse(CEF_MOUSE_EVENT_MOVE, event->x, event->y, event->state);
	if (page->as_right)
		e.modifiers = (e.modifiers & ~(CEF_EVENTFLAG_LEFT_MOUSE_BUTTON | CEF_EVENTFLAG_CONTROL_DOWN)) | CEF_EVENTFLAG_RIGHT_MOUSE_BUTTON;
	e.button = e.modifiers & CEF_EVENTFLAG_LEFT_MOUSE_BUTTON ? CEF_MOUSE_BUTTON_LEFT : e.modifiers & CEF_EVENTFLAG_MIDDLE_MOUSE_BUTTON ? CEF_MOUSE_BUTTON_MIDDLE : e.modifiers & CEF_EVENTFLAG_RIGHT_MOUSE_BUTTON ? CEF_MOUSE_BUTTON_RIGHT : CEF_MOUSE_BUTTON_NONE;
	page->with([e](auto b) { b->GetHost()->SendMouseEvent(e); });
	return TRUE;
}
static gboolean left(GtkWidget *, GdkEventCrossing *event, gpointer p) {
	if (event->type == GDK_LEAVE_NOTIFY && !of(p)->bar_held)
		of(p)->on_bar((GdkEvent *)event);
	if (event->mode != GDK_CROSSING_NORMAL || event->state & (GDK_BUTTON1_MASK | GDK_BUTTON3_MASK))
		return FALSE;
	CefMouseInputEvent e = mouse(event->type == GDK_LEAVE_NOTIFY ? CEF_MOUSE_EVENT_LEAVE : CEF_MOUSE_EVENT_MOVE, event->x, event->y, event->state);
	of(p)->with([e](auto b) { b->GetHost()->SendMouseEvent(e); });
	return FALSE;
}
void Page::within_press(std::function<void()> f) {
	if (!last_press) {
		f();
		return;
	}
	inside_press = std::move(f);
	GdkEvent *again = gdk_event_copy(last_press);
	gtk_main_do_event(again);
	gdk_event_free(again);
	if (inside_press) // something else has the pointer
		std::exchange(inside_press, nullptr)();
}
static gboolean clicked(GtkWidget *w, GdkEventButton *event, gpointer p) {
	if (of(p)->inside_press) {
		std::exchange(of(p)->inside_press, nullptr)();
		return TRUE;
	}
	Page *page = of(p);
	bool down = event->type == GDK_BUTTON_PRESS;
	if (!down && event->type != GDK_BUTTON_RELEASE) // GTK's own idea of a double click
		return TRUE;
	page->gliding_stop();
	if (page->on_bar((GdkEvent *)event))
		return TRUE;
	if (event->button == 8 || event->button == 9) {
		if (down)
			pw_page_go(&page->self, event->button == 8 ? -1 : 1);
		return TRUE;
	}
	if (event->button > 3)
		return FALSE;
	guint button = event->button;
	uint32_t f = flags(event->state);
	if (button == 1 && (down ? event->state & GDK_CONTROL_MASK : page->as_right)) { // ⌃ and a click, as on a Mac
		button = 3;
		f &= ~CEF_EVENTFLAG_CONTROL_DOWN;
		page->as_right = down;
	}
	if (down) {
		g_clear_pointer(&page->last_press, gdk_event_free);
		page->last_press = gdk_event_copy((GdkEvent *)event);
		if (!gtk_widget_has_focus(w))
			gtk_widget_grab_focus(w);
		int wait = 400, far = 5;
		g_object_get(gtk_widget_get_settings(w), "gtk-double-click-time", &wait, "gtk-double-click-distance", &far, nullptr);
		bool again = button == page->click_button && event->time - page->click_time < (guint32)wait && fabs(event->x - page->click_x) <= far && fabs(event->y - page->click_y) <= far;
		page->clicks = again ? page->clicks + 1 : 1;
		page->click_button = button, page->click_time = event->time, page->click_x = event->x, page->click_y = event->y;
	}
	CefMouseInputEvent e = mouse(down ? CEF_MOUSE_EVENT_DOWN : CEF_MOUSE_EVENT_UP, event->x, event->y, 0);
	uint32_t own = button == 1 ? CEF_EVENTFLAG_LEFT_MOUSE_BUTTON : button == 2 ? CEF_EVENTFLAG_MIDDLE_MOUSE_BUTTON : CEF_EVENTFLAG_RIGHT_MOUSE_BUTTON;
	const uint32_t buttons = CEF_EVENTFLAG_LEFT_MOUSE_BUTTON | CEF_EVENTFLAG_MIDDLE_MOUSE_BUTTON | CEF_EVENTFLAG_RIGHT_MOUSE_BUTTON;
	e.modifiers = down ? f | own : button == event->button ? f & ~own : f & ~buttons;
	if (f & CEF_EVENTFLAG_COMMAND_DOWN) // the engine asks for ⌃ when a link should open in a new tab
		e.modifiers |= CEF_EVENTFLAG_CONTROL_DOWN;
	e.button = button == 1 ? CEF_MOUSE_BUTTON_LEFT : button == 2 ? CEF_MOUSE_BUTTON_MIDDLE : CEF_MOUSE_BUTTON_RIGHT;
	e.click_count = page->clicks;
	page->with([e](auto b) { b->GetHost()->SendMouseEvent(e); });
	return TRUE;
}

// ---- scrolling --------------------------------------------------------------------------------------------------

const double STEP = 80;    // of a wheel. Most have 15 degrees for one click, which GTK calls 1.5
const double FINGER = 15;  // GTK's unit for two fingers
const double SETTLE = .325; // seconds until two thirds of the speed are gone, as on a Mac

static void wheel(Page *page, double x, double y, double dx, double dy, guint state, int phase, int momentum) {
	CefWheelInputEvent e;
	e.x = e.screen_x = (float)x, e.y = e.screen_y = (float)y;
	e.modifiers = flags(state);
	bool smooth = phase || momentum;
	if (smooth)
		e.modifiers |= CEF_EVENTFLAG_PRECISION_SCROLLING_DELTA;
	double unit = smooth ? 1 : STEP;
	e.delta_x = (float)(-dx * unit), e.delta_y = (float)(-dy * unit);
	e.wheel_ticks_x = (float)(smooth ? -dx / STEP : -dx), e.wheel_ticks_y = (float)(smooth ? -dy / STEP : -dy);
	// A wheel step is already in pixels. Let it reach the page in the next
	// frame, without Chromium easing it over the following 180 ms.
	e.delta_units = CEF_GESTURE_SCROLL_PRECISE_PIXEL;
	e.phase = (cef_wheel_event_phase_t)phase, e.momentum_phase = (cef_wheel_event_phase_t)momentum;
	page->with([e](auto b) { b->GetHost()->SendWheelEvent(e); });
}
void Page::gliding_stop() {
	if (!gliding)
		return;
	gtk_widget_remove_tick_callback(widget, gliding);
	gliding = 0;
	wheel(this, pointer_x, pointer_y, 0, 0, 0, 0, CEF_WHEEL_PHASE_ENDED);
}
static gboolean glide(GtkWidget *, GdkFrameClock *clock, gpointer p) {
	Page *page = of(p);
	gint64 now = gdk_frame_clock_get_frame_time(clock);
	double passed = CLAMP((now - page->glide_at) / 1e6, 0, .1), left = exp(-passed / SETTLE);
	if (passed == 0)
		return G_SOURCE_CONTINUE;
	page->glide_at = now;
	double dx = page->glide_x * SETTLE * (1 - left), dy = page->glide_y * SETTLE * (1 - left);
	page->glide_x *= left, page->glide_y *= left;
	if (hypot(page->glide_x, page->glide_y) < 12) {
		page->gliding = 0;
		wheel(page, page->pointer_x, page->pointer_y, dx, dy, 0, 0, CEF_WHEEL_PHASE_ENDED);
		return G_SOURCE_REMOVE;
	}
	wheel(page, page->pointer_x, page->pointer_y, dx, dy, 0, 0, page->glide_begun ? CEF_WHEEL_PHASE_CHANGED : CEF_WHEEL_PHASE_BEGAN);
	page->glide_begun = true;
	return G_SOURCE_CONTINUE;
}
static gboolean scrolled(GtkWidget *w, GdkEventScroll *event, gpointer p) {
	Page *page = of(p);
	double dx = 0, dy = 0;
	if (!gdk_event_get_scroll_deltas((GdkEvent *)event, &dx, &dy)) {
		dy = event->direction == GDK_SCROLL_DOWN ? 1 : event->direction == GDK_SCROLL_UP ? -1 : 0;
		dx = event->direction == GDK_SCROLL_RIGHT ? 1 : event->direction == GDK_SCROLL_LEFT ? -1 : 0;
	}
	GdkDevice *device = gdk_event_get_source_device((GdkEvent *)event);
	GdkInputSource source = device ? gdk_device_get_source(device) : GDK_SOURCE_MOUSE;
	bool finger = source == GDK_SOURCE_TOUCHPAD || source == GDK_SOURCE_TRACKPOINT, over = gdk_event_is_scroll_stop_event((GdkEvent *)event);
	page->pointer_x = event->x, page->pointer_y = event->y;
	page->gliding_stop();
	if (!finger && !over) {
		if (event->state & GDK_SHIFT_MASK && !dx)
			dx = dy, dy = 0;
		wheel(page, event->x, event->y, dx, dy, event->state & ~GDK_SHIFT_MASK, 0, 0);
		return TRUE;
	}
	gint64 now = g_get_monotonic_time();
	if (!over) {
		dx *= FINGER, dy *= FINGER;
		if (!page->fingers)
			page->strokes.clear(), page->way_x = page->way_y = 0;
		page->way_x += fabs(dx), page->way_y += fabs(dy);
		if (page->way_y > 2 * page->way_x) // a finger is never quite straight
			dx = 0;
		else if (page->way_x > 2 * page->way_y)
			dy = 0;
		page->strokes.push_back({now, {dx, dy}});
		if (page->strokes.size() > 24)
			page->strokes.erase(page->strokes.begin());
		wheel(page, event->x, event->y, dx, dy, event->state, page->fingers ? CEF_WHEEL_PHASE_CHANGED : CEF_WHEEL_PHASE_BEGAN, 0);
		page->fingers = true;
		return TRUE;
	}
	if (!page->fingers)
		return TRUE;
	page->fingers = false;
	wheel(page, event->x, event->y, 0, 0, event->state, CEF_WHEEL_PHASE_ENDED, 0);
	double sum_x = 0, sum_y = 0;
	gint64 first = now;
	for (auto &s : page->strokes)
		if (now - s.first < 90000)
			sum_x += s.second.first, sum_y += s.second.second, first = MIN(first, s.first);
	double span = MAX(.016, (now - first) / 1e6);
	page->glide_x = sum_x / span, page->glide_y = sum_y / span;
	if (page->strokes.empty() || now - page->strokes.back().first > 60000 || hypot(page->glide_x, page->glide_y) < 60)
		return TRUE;
	page->glide_at = gdk_frame_clock_get_frame_time(gtk_widget_get_frame_clock(w)), page->glide_begun = false;
	page->gliding = gtk_widget_add_tick_callback(w, glide, page, nullptr);
	return TRUE;
}
static gboolean gesture(GtkWidget *, GdkEvent *event, gpointer p) {
	if (event->type != GDK_TOUCHPAD_PINCH)
		return FALSE;
	Page *page = of(p);
	GdkEventTouchpadPinch *two = &event->touchpad_pinch;
	CefGestureInputEvent e;
	bool begin = two->phase == GDK_TOUCHPAD_GESTURE_PHASE_BEGIN, going = two->phase == GDK_TOUCHPAD_GESTURE_PHASE_UPDATE;
	e.type = begin ? CEF_GESTURE_EVENT_PINCH_BEGIN : going ? CEF_GESTURE_EVENT_PINCH_UPDATE : CEF_GESTURE_EVENT_PINCH_END;
	e.source_device = CEF_GESTURE_DEVICE_TOUCHPAD;
	e.x = e.screen_x = (float)two->x, e.y = e.screen_y = (float)two->y;
	e.modifiers = flags(two->state);
	if (begin)
		page->pinched = 1;
	double to = going ? two->scale : page->pinched;
	e.scale = (float)(to / page->pinched);
	page->pinched = to;
	page->with([e](auto b) { b->GetHost()->SendGestureEvent(e); });
	return TRUE;
}

// ---- the keyboard -------------------------------------------------------------------------------------------------

static uint32_t physical(guint16 keycode) {
#define DOM_CODE(usb, evdev, xkb, win, mac, code, id) {xkb, usb}
#define DOM_CODE_DECLARATION static const struct { uint32_t key, usb; } all[] =
#include "include/base/internal/cef_dom_code_data.inc"
#undef DOM_CODE_DECLARATION
#undef DOM_CODE
	for (auto &one : all)
		if (one.key == keycode && keycode)
			return one.usb;
	return 0;
}
static CefKeyboardInputEvent letter(cef_key_event_type_t type, const GdkEventKey *event, const std::string &text) {
	CefKeyboardInputEvent e;
	e.type = type;
	e.modifiers = flags(event->state);
	// The state is from before the key
	uint32_t own = event->keyval == GDK_KEY_Shift_L || event->keyval == GDK_KEY_Shift_R ? CEF_EVENTFLAG_SHIFT_DOWN : event->keyval == GDK_KEY_Control_L || event->keyval == GDK_KEY_Control_R ? CEF_EVENTFLAG_CONTROL_DOWN
		: event->keyval == GDK_KEY_Alt_L || event->keyval == GDK_KEY_Alt_R ? CEF_EVENTFLAG_ALT_DOWN : event->keyval == GDK_KEY_Super_L || event->keyval == GDK_KEY_Super_R || event->keyval == GDK_KEY_Meta_L ? CEF_EVENTFLAG_COMMAND_DOWN : 0;
	e.modifiers = type == CEF_KEY_EVENT_KEYUP ? e.modifiers & ~own : e.modifiers | own;
	e.dom_code = physical(event->hardware_keycode);
	e.dom_key = CefNonPrintableDomKeyFromXKeysym(event->keyval);
	gunichar c = gdk_keyval_to_unicode(event->keyval);
	if (!e.dom_key && c)
		e.dom_key = CEF_DOM_KEY_UNICODE_FLAG | c;
	e.windows_key_code = CefWindowsKeyCodeFromDomCodeAndKey(e.dom_code, e.dom_key);
	if (event->keyval >= GDK_KEY_KP_Space && event->keyval <= GDK_KEY_KP_9)
		e.modifiers |= CEF_EVENTFLAG_IS_KEY_PAD;
	if (type != CEF_KEY_EVENT_KEYUP && !text.empty()) {
		g_autofree gunichar2 *wide = g_utf8_to_utf16(text.c_str(), -1, nullptr, nullptr, nullptr);
		for (int n = 0; wide && wide[n] && n < 3; n++)
			e.text[n] = e.unmodified_text[n] = wide[n];
	}
	return e;
}

struct Editing { uint32_t with; guint key; const char *name, *code, *command; };
static const uint32_t OPTION = CEF_EVENTFLAG_ALT_DOWN, COMMAND = CEF_EVENTFLAG_COMMAND_DOWN, CONTROL = CEF_EVENTFLAG_CONTROL_DOWN;
static const Editing editing[] = { // what these do in a field on a Mac
	{OPTION, GDK_KEY_Left, "ArrowLeft", "ArrowLeft", "MoveWordLeft"}, {OPTION, GDK_KEY_Right, "ArrowRight", "ArrowRight", "MoveWordRight"},
	{OPTION, GDK_KEY_Up, "ArrowUp", "ArrowUp", "MoveParagraphBackward"}, {OPTION, GDK_KEY_Down, "ArrowDown", "ArrowDown", "MoveParagraphForward"},
	{COMMAND, GDK_KEY_Left, "ArrowLeft", "ArrowLeft", "MoveToLeftEndOfLine"}, {COMMAND, GDK_KEY_Right, "ArrowRight", "ArrowRight", "MoveToRightEndOfLine"},
	{COMMAND, GDK_KEY_Up, "ArrowUp", "ArrowUp", "MoveToBeginningOfDocument"}, {COMMAND, GDK_KEY_Down, "ArrowDown", "ArrowDown", "MoveToEndOfDocument"},
	{OPTION, GDK_KEY_BackSpace, "Backspace", "Backspace", "DeleteWordBackward"}, {OPTION, GDK_KEY_Delete, "Delete", "Delete", "DeleteWordForward"},
	{COMMAND, GDK_KEY_BackSpace, "Backspace", "Backspace", "DeleteToBeginningOfLine"}, {COMMAND, GDK_KEY_Delete, "Delete", "Delete", "DeleteToEndOfLine"},
	{CONTROL, GDK_KEY_a, "a", "KeyA", "MoveToBeginningOfParagraph"}, {CONTROL, GDK_KEY_e, "e", "KeyE", "MoveToEndOfParagraph"},
	{CONTROL, GDK_KEY_k, "k", "KeyK", "DeleteToEndOfParagraph"}, {CONTROL, GDK_KEY_f, "f", "KeyF", "MoveForward"}, {CONTROL, GDK_KEY_b, "b", "KeyB", "MoveBackward"},
	{CONTROL, GDK_KEY_n, "n", "KeyN", "MoveDown"}, {CONTROL, GDK_KEY_p, "p", "KeyP", "MoveUp"}, {CONTROL, GDK_KEY_d, "d", "KeyD", "DeleteForward"}, {CONTROL, GDK_KEY_h, "h", "KeyH", "DeleteBackward"},
};
/// These belong to the app and never reach a page.
static bool reserved(guint key, uint32_t f) {
	key = gdk_keyval_to_lower(key);
	if (f & COMMAND)
		return key == GDK_KEY_q || key == GDK_KEY_w || key == GDK_KEY_t || key == GDK_KEY_n || key == GDK_KEY_m || key == GDK_KEY_h || key == GDK_KEY_l || key == GDK_KEY_comma || key == GDK_KEY_Tab;
	return f & CONTROL && (key == GDK_KEY_Tab || key == GDK_KEY_ISO_Left_Tab);
}
static bool press(Page *page, GdkEventKey *event) {
	uint32_t f = flags(event->state), with = f & (OPTION | COMMAND | CONTROL);
	if (reserved(event->keyval, f))
		return false;
	if ((with == COMMAND || with == CONTROL) && !(f & CEF_EVENTFLAG_SHIFT_DOWN) && gdk_keyval_to_lower(event->keyval) == GDK_KEY_v && paste_files(page))
		return true;
	bool again = page->key_held == event->hardware_keycode;
	page->key_held = event->hardware_keycode;
	if (page->in_field && with)
		for (auto &one : editing)
			if (one.with == with && one.key == (one.key < 128 ? gdk_keyval_to_lower(event->keyval) : event->keyval)) {
				bool shift = f & CEF_EVENTFLAG_SHIFT_DOWN;
				if (shift && with == CONTROL)
					break;
				std::string command = one.command;
				if (shift && command.compare(0, 4, "Move") == 0)
					command += "AndModifySelection";
				CefKeyboardInputEvent e = letter(CEF_KEY_EVENT_RAWKEYDOWN, event, "");
				int code = e.windows_key_code, modifiers = (f & OPTION ? 1 : 0) | (f & CONTROL ? 2 : 0) | (f & COMMAND ? 4 : 0) | (shift ? 8 : 0);
				CefRefPtr<Page> me = page;
				page->with([me, command, &one, code, modifiers, again](auto) {
					auto d = CefDictionaryValue::Create();
					d->SetString("type", "rawKeyDown"), d->SetInt("modifiers", modifiers), d->SetInt("windowsVirtualKeyCode", code), d->SetInt("nativeVirtualKeyCode", code);
					d->SetString("key", one.name), d->SetString("code", one.code), d->SetBool("autoRepeat", again);
					auto all = CefListValue::Create();
					all->SetString(0, command);
					d->SetList("commands", all);
					me->devtools("Input.dispatchKeyEvent", d);
				});
				return true;
			}
	page->committed.clear(), page->handling = true;
	bool composed = !(f & (COMMAND | CONTROL)) && gtk_im_context_filter_keypress(page->typing, event);
	page->handling = false;
	std::string text = page->committed;
	gunichar c = gdk_keyval_to_unicode(event->keyval);
	if (!composed && c && !(f & (COMMAND | CONTROL)) && !g_unichar_iscntrl(c)) {
		char one[8];
		one[g_unichar_to_utf8(c, one)] = 0;
		text = one;
	}
	if (event->keyval == GDK_KEY_Return || event->keyval == GDK_KEY_KP_Enter || event->keyval == GDK_KEY_ISO_Enter)
		text = "\r";
	if (composed && text.empty()) // an accent, or the middle of a word in another writing system
		return true;
	if (composed && (!page->composing.empty() || g_utf8_strlen(text.c_str(), -1) > 2)) {
		page->composing.clear();
		page->with([text](auto b) { b->GetHost()->ImeCommitText(text, CefRange::InvalidRange(), 0); });
		return true;
	}
	CefKeyboardInputEvent down = letter(CEF_KEY_EVENT_RAWKEYDOWN, event, text);
	if (again)
		down.modifiers |= CEF_EVENTFLAG_IS_REPEAT;
	bool type = !text.empty() && !(f & COMMAND);
	CefKeyboardInputEvent character = down;
	character.type = CEF_KEY_EVENT_CHAR;
	if (type) {
		g_autofree gunichar2 *wide = g_utf8_to_utf16(text.c_str(), -1, nullptr, nullptr, nullptr);
		character.windows_key_code = wide ? wide[0] : 0;
	}
	page->asked.push_back({down.windows_key_code, gdk_event_copy((GdkEvent *)event)});
	if (page->asked.size() > 12)
		gdk_event_free(page->asked.front().second), page->asked.erase(page->asked.begin());
	page->with([down, character, type](auto b) {
		b->GetHost()->SendKeyboardEvent(down);
		if (type)
			b->GetHost()->SendKeyboardEvent(character);
	});
	return true;
}
/// A key that the page has no use for goes to the app's menus, as if the page had never been asked.
bool Page::OnKeyEvent(CefRefPtr<CefBrowser>, const CefKeyEvent &e, CefEventHandle) {
	if (e.type != KEYEVENT_RAWKEYDOWN)
		return false;
	int code = e.windows_key_code;
	tell([code](Page *me) {
		for (size_t n = me->asked.size(); n-- > 0;)
			if (me->asked[n].first == code) {
				GdkEvent *event = me->asked[n].second;
				me->asked.erase(me->asked.begin() + n);
				GtkWidget *top = gtk_widget_get_toplevel(me->widget);
				if (GTK_IS_WINDOW(top) && gtk_widget_get_window(top)) {
					CefRefPtr<Page> alive = me;
					me->passing = true;
					gtk_widget_event(top, event);
					me->passing = false;
				}
				gdk_event_free(event);
				return;
			}
	});
	return false;
}
static gboolean key(GtkWidget *, GdkEvent *event, gpointer p) {
	Page *page = of(p);
	if ((event->type != GDK_KEY_PRESS && event->type != GDK_KEY_RELEASE) || page->passing || !gtk_widget_has_focus(page->widget))
		return FALSE;
	if (event->type == GDK_KEY_PRESS)
		return press(page, &event->key);
	page->key_held = 0;
	gtk_im_context_filter_keypress(page->typing, &event->key);
	CefKeyboardInputEvent up = letter(CEF_KEY_EVENT_KEYUP, &event->key, "");
	page->with([up](auto b) { b->GetHost()->SendKeyboardEvent(up); });
	return FALSE;
}
static void committed(GtkIMContext *, char *text, gpointer p) {
	Page *page = of(p);
	page->committed += text;
	if (page->handling)
		return;
	std::string all = text; // chosen from a list, with the pointer perhaps
	page->committed.clear(), page->composing.clear();
	page->with([all](auto b) { b->GetHost()->ImeCommitText(all, CefRange::InvalidRange(), 0); });
}
static void preedit(GtkIMContext *typing, gpointer p) {
	Page *page = of(p);
	g_autofree char *text = nullptr;
	int at = 0;
	gtk_im_context_get_preedit_string(typing, &text, nullptr, &at);
	std::string now = text ? text : "";
	if (now == page->composing && now.empty())
		return;
	page->composing = now;
	page->with([now, at](auto b) {
		if (now.empty()) {
			b->GetHost()->ImeCancelComposition();
			return;
		}
		CefString wide = now;
		CefCompositionUnderline line;
		line.range = CefRange(0, (uint32_t)wide.length());
		line.color = 0xff808080, line.style = CEF_CUS_SOLID;
		b->GetHost()->ImeSetComposition(wide, {line}, CefRange::InvalidRange(), CefRange(at, at));
	});
}
static gboolean focused(GtkWidget *, GdkEventFocus *event, gpointer p) {
	Page *page = of(p);
	bool in = event->in;
	page->key_held = 0;
	in ? gtk_im_context_focus_in(page->typing) : gtk_im_context_focus_out(page->typing);
	{
		std::lock_guard<std::mutex> hold(page->lock);
		page->focused = in;
	}
	if (in)
		clipboard_to_pages(nullptr);
	page->with([in](auto b) { b->GetHost()->SetFocus(in); });
	return FALSE;
}
static void hierarchy(GtkWidget *w, GtkWidget *, gpointer p) {
	Page *page = of(p);
	if (page->toplevel) {
		g_signal_handlers_disconnect_by_data(page->toplevel, page);
		g_object_remove_weak_pointer(G_OBJECT(page->toplevel), (gpointer *)&page->toplevel);
		page->toplevel = nullptr;
	}
	GtkWidget *top = gtk_widget_get_toplevel(w);
	if (!GTK_IS_WINDOW(top))
		return;
	page->toplevel = top;
	g_object_add_weak_pointer(G_OBJECT(top), (gpointer *)&page->toplevel);
	g_signal_connect(top, "event", G_CALLBACK(key), page); // before the window looks for shortcuts
	g_signal_connect(top, "configure-event", G_CALLBACK(top_changed), page);
}
void Page::OnImeCompositionRangeChanged(CefRefPtr<CefBrowser>, const CefRange &, const RectList &all) {
	if (all.empty())
		return;
	CefRect r = all.front();
	tell([r](Page *me) {
		GdkRectangle at = {r.x, r.y, r.width, r.height};
		gtk_im_context_set_cursor_location(me->typing, &at);
	});
}

// ---- dragging -----------------------------------------------------------------------------------------------------

enum { LINKS = 1, TEXT, HTML, PICTURE };
static int to_cef(GdkDragAction a) { return (a & GDK_ACTION_COPY ? 1 : 0) | (a & GDK_ACTION_LINK ? 2 : 0) | (a & GDK_ACTION_MOVE ? 16 : 0); }
static GdkDragAction to_gdk(int ops) { return (GdkDragAction)((ops & 1 ? GDK_ACTION_COPY : 0) | (ops & 2 ? GDK_ACTION_LINK : 0) | (ops & 16 ? GDK_ACTION_MOVE : 0)); }

bool Page::StartDragging(CefRefPtr<CefBrowser>, CefRefPtr<CefDragData> data, DragOperationsMask ops, int, int) {
	CefRefPtr<CefDragData> copy = data->Clone();
	tell([copy, ops](Page *me) {
		if (!me->last_press) {
			me->with([](auto b) { b->GetHost()->DragSourceSystemDragEnded(); });
			return;
		}
		GtkTargetList *list = gtk_target_list_new(nullptr, 0);
		me->dragged_file.clear();
		bool file = !copy->GetFileName().empty();
		if (file || !copy->GetLinkURL().empty())
			gtk_target_list_add_uri_targets(list, LINKS);
		if (!copy->GetFragmentHtml().empty())
			gtk_target_list_add(list, gdk_atom_intern_static_string("text/html"), 0, HTML);
		if (!copy->GetFragmentText().empty() || !copy->GetLinkURL().empty())
			gtk_target_list_add_text_targets(list, TEXT);
		gtk_target_list_add(list, gdk_atom_intern_static_string("application/x-pacific-web"), GTK_TARGET_SAME_APP, 99);
		me->dragged = copy, me->dragged_ops = ops;
		GdkDragContext *context = gtk_drag_begin_with_coordinates(me->widget, list, to_gdk(ops), 1, me->last_press, -1, -1);
		gtk_target_list_unref(list);
		if (!context) {
			me->dragged = nullptr;
			me->with([](auto b) { b->GetHost()->DragSourceSystemDragEnded(); });
			return;
		}
		if (copy->HasImage()) {
			int w = 0, h = 0;
			CefPoint spot = copy->GetImageHotspot();
			int s = gtk_widget_get_scale_factor(me->widget);
			if (auto pixels = copy->GetImage()->GetAsBitmap(s, CEF_COLOR_TYPE_RGBA_8888, CEF_ALPHA_TYPE_POSTMULTIPLIED, w, h)) {
				g_autoptr(GdkPixbuf) icon = gdk_pixbuf_new(GDK_COLORSPACE_RGB, TRUE, 8, w, h);
				std::vector<uint8_t> all(pixels->GetSize());
				pixels->GetData(all.data(), all.size(), 0);
				for (int y = 0; y < h; y++)
					memcpy(gdk_pixbuf_get_pixels(icon) + y * gdk_pixbuf_get_rowstride(icon), all.data() + (size_t)y * w * 4, (size_t)w * 4);
				cairo_surface_t *sheet = gdk_cairo_surface_create_from_pixbuf(icon, s, gtk_widget_get_window(me->widget));
				cairo_surface_set_device_offset(sheet, -spot.x * s, -spot.y * s);
				gtk_drag_set_icon_surface(context, sheet);
				cairo_surface_destroy(sheet);
			}
		}
	});
	return true;
}
void Page::UpdateDragCursor(CefRefPtr<CefBrowser>, DragOperation op) {
	allowed = op;
	tell([](Page *me) {
		if (me->hovering)
			gdk_drag_status(me->hovering, to_gdk(me->allowed), me->hovering_time);
	});
}
static void drag_get(GtkWidget *, GdkDragContext *, GtkSelectionData *to, guint what, guint, gpointer p) {
	Page *page = of(p);
	if (!page->dragged)
		return;
	auto d = page->dragged;
	if (what == LINKS) {
		std::string link = utf8(d->GetLinkURL()), name = utf8(d->GetFileName());
		if (!name.empty() && page->dragged_file.empty()) { // others want a file, so it becomes one
			g_autofree char *folder = g_dir_make_tmp("pacific-web-XXXXXX", nullptr), *plain = g_path_get_basename(name.c_str());
			g_autofree char *path = folder ? g_build_filename(folder, plain, nullptr) : nullptr;
			if (path && d->GetFileContents(CefStreamWriter::CreateForFile(path)))
				page->dragged_file = path;
		}
		g_autofree char *file = page->dragged_file.empty() ? nullptr : g_filename_to_uri(page->dragged_file.c_str(), nullptr, nullptr);
		const char *all[] = {file ? file : link.c_str(), nullptr};
		gtk_selection_data_set_uris(to, (char **)all);
	} else if (what == TEXT) {
		std::string text = utf8(d->GetFragmentText());
		if (text.empty())
			text = utf8(d->GetLinkURL());
		gtk_selection_data_set_text(to, text.c_str(), (int)text.size());
	} else if (what == HTML) {
		std::string html = utf8(d->GetFragmentHtml());
		gtk_selection_data_set(to, gdk_atom_intern_static_string("text/html"), 8, (const guchar *)html.data(), (int)html.size());
	}
}
static void drag_ended(GtkWidget *, GdkDragContext *context, gpointer p) {
	Page *page = of(p);
	page->dragged = nullptr;
	int x = (int)page->pointer_x, y = (int)page->pointer_y, op = to_cef(gdk_drag_context_get_selected_action(context));
	page->with([x, y, op](auto b) {
		b->GetHost()->DragSourceEndedAt(x, y, (CefBrowserHost::DragOperationsMask)op);
		b->GetHost()->DragSourceSystemDragEnded();
	});
}

static CefMouseEvent over(Page *page, int x, int y) {
	CefMouseEvent e;
	e.x = x, e.y = y, e.modifiers = CEF_EVENTFLAG_LEFT_MOUSE_BUTTON;
	page->pointer_x = x, page->pointer_y = y;
	return e;
}
static void drag_enter(Page *page, int x, int y) {
	auto data = page->incoming;
	CefMouseEvent e = over(page, x, y);
	int ops = page->wanted_ops;
	page->inside = true;
	page->with([data, e, ops](auto b) { b->GetHost()->DragTargetDragEnter(data, e, (CefBrowserHost::DragOperationsMask)ops); });
}
static gboolean drag_motion(GtkWidget *w, GdkDragContext *context, int x, int y, guint time, gpointer p) {
	Page *page = of(p);
	page->hovering = context, page->hovering_time = time;
	page->wanted_ops = to_cef(gdk_drag_context_get_actions(context));
	page->drop_x = x, page->drop_y = y;
	if (!page->inside) {
		if (page->dragged) {
			page->incoming = page->dragged->Clone();
			page->incoming->ResetFileContents();
			drag_enter(page, x, y);
		} else if (!page->asking) {
			GdkAtom best = GDK_NONE;
			page->incoming = CefDragData::Create();
			for (GList *l = gdk_drag_context_list_targets(context); l; l = l->next) {
				g_autofree char *name = gdk_atom_name((GdkAtom)l->data);
				for (const char *wanted : {"text/uri-list", "text/html", "text/plain;charset=utf-8", "UTF8_STRING", "text/plain"})
					if (!strcmp(name, wanted))
						page->formats.insert(name);
			}
			for (const char *wanted : {"text/uri-list", "text/html", "text/plain;charset=utf-8", "UTF8_STRING", "text/plain"})
				if (page->formats.count(wanted)) {
					if (best == GDK_NONE)
						best = gdk_atom_intern(wanted, FALSE);
				}
			if (best == GDK_NONE) {
				gdk_drag_status(context, (GdkDragAction)0, time);
				return FALSE;
			}
			page->asking = true;
			gtk_drag_get_data(w, context, best, time);
		}
	} else {
		CefMouseEvent e = over(page, x, y);
		int ops = page->wanted_ops;
		page->with([e, ops](auto b) { b->GetHost()->DragTargetDragOver(e, (CefBrowserHost::DragOperationsMask)ops); });
	}
	gdk_drag_status(context, to_gdk(page->allowed), time);
	return TRUE;
}
static void drag_received(GtkWidget *w, GdkDragContext *context, int, int, GtkSelectionData *got, guint, guint time, gpointer p) {
	Page *page = of(p);
	if (!page->asking || !page->incoming)
		return;
	g_autofree char *kind = gdk_atom_name(gtk_selection_data_get_target(got));
	page->formats.erase(kind);
	if (g_auto(GStrv) uris = gtk_selection_data_get_uris(got)) {
		for (char **u = uris; *u; u++)
			if (g_autofree char *path = g_filename_from_uri(*u, nullptr, nullptr)) {
				g_autofree char *name = g_filename_display_basename(path);
				page->incoming->AddFile(path, name);
			} else if (u == uris)
				page->incoming->SetLinkURL(*u);
	} else if (const guchar *raw = gtk_selection_data_get_data(got)) {
		std::string text((const char *)raw, (size_t)MAX(0, gtk_selection_data_get_length(got)));
		if (!strcmp(kind, "text/html"))
			page->incoming->SetFragmentHtml(text);
		else
			page->incoming->SetFragmentText(text), page->formats.erase("UTF8_STRING"), page->formats.erase("text/plain"), page->formats.erase("text/plain;charset=utf-8");
	}
	if (!page->formats.empty()) {
		gtk_drag_get_data(w, context, gdk_atom_intern(page->formats.begin()->c_str(), FALSE), time);
		return;
	}
	page->asking = false;
	drag_enter(page, page->drop_x, page->drop_y);
	if (page->dropping) {
		page->dropping = false;
		CefMouseEvent e = over(page, page->drop_x, page->drop_y);
		int ops = page->wanted_ops;
		page->with([e, ops](auto b) { b->GetHost()->DragTargetDragOver(e, (CefBrowserHost::DragOperationsMask)ops), b->GetHost()->DragTargetDrop(e); });
		page->inside = false, page->hovering = nullptr;
		gtk_drag_finish(context, TRUE, FALSE, time);
	}
}
static void drag_left(GtkWidget *, GdkDragContext *, guint, gpointer p) {
	Page *page = of(p);
	page->hovering = nullptr;
	// GTK says this before a drop as well, so wait for what comes next
	CefRefPtr<Page> me = page;
	on_main([me] {
		if (me->freed || me->hovering || me->dropping || !me->inside) {
			if (!me->dropping && !me->hovering)
				me->asking = false, me->formats.clear();
			return;
		}
		me->inside = false;
		me->with([](auto b) { b->GetHost()->DragTargetDragLeave(); });
	});
}
static gboolean drag_drop(GtkWidget *, GdkDragContext *context, int x, int y, guint time, gpointer p) {
	Page *page = of(p);
	page->drop_x = x, page->drop_y = y;
	if (page->asking) { // what it holds is still on its way
		page->dropping = true;
		return TRUE;
	}
	if (!page->inside)
		return FALSE;
	CefMouseEvent e = over(page, x, y);
	int ops = page->wanted_ops;
	page->with([e, ops](auto b) { b->GetHost()->DragTargetDragOver(e, (CefBrowserHost::DragOperationsMask)ops), b->GetHost()->DragTargetDrop(e); });
	page->inside = false, page->hovering = nullptr;
	gtk_drag_finish(context, TRUE, page->allowed == 16, time);
	return TRUE;
}

// ---- the pointer's shape --------------------------------------------------------------------------------------------

static const char *shape(cef_cursor_type_t type) {
	switch (type) {
	case CT_CROSS: return "crosshair";
	case CT_HAND: return "pointer";
	case CT_IBEAM: return "text";
	case CT_VERTICALTEXT: return "vertical-text";
	case CT_WAIT: return "wait";
	case CT_PROGRESS: return "progress";
	case CT_HELP: return "help";
	case CT_EASTRESIZE: return "e-resize";
	case CT_WESTRESIZE: return "w-resize";
	case CT_NORTHRESIZE: return "n-resize";
	case CT_SOUTHRESIZE: return "s-resize";
	case CT_NORTHEASTRESIZE: return "ne-resize";
	case CT_NORTHWESTRESIZE: return "nw-resize";
	case CT_SOUTHEASTRESIZE: return "se-resize";
	case CT_SOUTHWESTRESIZE: return "sw-resize";
	case CT_NORTHSOUTHRESIZE: return "ns-resize";
	case CT_EASTWESTRESIZE: return "ew-resize";
	case CT_NORTHEASTSOUTHWESTRESIZE: return "nesw-resize";
	case CT_NORTHWESTSOUTHEASTRESIZE: return "nwse-resize";
	case CT_COLUMNRESIZE: return "col-resize";
	case CT_ROWRESIZE: return "row-resize";
	case CT_MOVE: case CT_MIDDLEPANNING: return "move";
	case CT_CELL: return "cell";
	case CT_CONTEXTMENU: return "context-menu";
	case CT_ALIAS: case CT_DND_LINK: return "alias";
	case CT_COPY: case CT_DND_COPY: return "copy";
	case CT_NODROP: case CT_DND_NONE: return "no-drop";
	case CT_NOTALLOWED: return "not-allowed";
	case CT_ZOOMIN: return "zoom-in";
	case CT_ZOOMOUT: return "zoom-out";
	case CT_GRAB: return "grab";
	case CT_GRABBING: return "grabbing";
	case CT_NONE: return "none";
	default: return "default";
	}
}
bool Page::OnCursorChange(CefRefPtr<CefBrowser>, CefCursorHandle, cef_cursor_type_t type, const CefCursorInfo &own) {
	std::vector<uint8_t> pixels;
	int w = 0, h = 0, x = 0, y = 0;
	double s = 1;
	if (type == CT_CUSTOM && own.buffer && own.size.width > 0 && own.size.width <= 256 && own.size.height > 0 && own.size.height <= 256) {
		w = own.size.width, h = own.size.height, x = own.hotspot.x, y = own.hotspot.y, s = own.image_scale_factor > 0 ? own.image_scale_factor : 1;
		pixels.assign((const uint8_t *)own.buffer, (const uint8_t *)own.buffer + (size_t)w * h * 4);
	}
	tell([=](Page *me) {
		GdkWindow *window = gtk_widget_get_window(me->widget);
		if (!window)
			return;
		GdkDisplay *d = gdk_window_get_display(window);
		g_autoptr(GdkCursor) cursor = nullptr;
		if (!pixels.empty()) {
			cairo_surface_t *sheet = cairo_image_surface_create(CAIRO_FORMAT_ARGB32, w, h);
			for (int row = 0; row < h; row++)
				memcpy(cairo_image_surface_get_data(sheet) + row * cairo_image_surface_get_stride(sheet), pixels.data() + (size_t)row * w * 4, (size_t)w * 4);
			cairo_surface_mark_dirty(sheet);
			cairo_surface_set_device_scale(sheet, s, s);
			cursor = gdk_cursor_new_from_surface(d, sheet, x, y);
			cairo_surface_destroy(sheet);
		} else
			cursor = gdk_cursor_new_from_name(d, shape(type));
		gdk_window_set_cursor(window, cursor);
	});
	return true;
}

// ---- putting it together ---------------------------------------------------------------------------------------------

void Page::make_widget() {
	widget = gtk_drawing_area_new();
	g_object_ref_sink(widget);
	gtk_widget_set_can_focus(widget, TRUE);
	gtk_widget_set_name(widget, "PacificWeb");
	gtk_widget_add_events(widget, GDK_POINTER_MOTION_MASK | GDK_BUTTON_PRESS_MASK | GDK_BUTTON_RELEASE_MASK | GDK_SCROLL_MASK | GDK_SMOOTH_SCROLL_MASK | GDK_TOUCHPAD_GESTURE_MASK | GDK_ENTER_NOTIFY_MASK | GDK_LEAVE_NOTIFY_MASK | GDK_FOCUS_CHANGE_MASK | GDK_STRUCTURE_MASK | GDK_KEY_PRESS_MASK);
	typing = gtk_im_multicontext_new();
	g_signal_connect(typing, "commit", G_CALLBACK(::committed), this);
	g_signal_connect(typing, "preedit-changed", G_CALLBACK(preedit), this);
	g_signal_connect(widget, "realize", G_CALLBACK(+[](GtkWidget *w, gpointer p) { gtk_im_context_set_client_window(of(p)->typing, gtk_widget_get_window(w)); }), this);
	g_signal_connect(widget, "unrealize", G_CALLBACK(unrealized), this);
	g_signal_connect(widget, "size-allocate", G_CALLBACK(sized), this);
	g_signal_connect_after(widget, "map", G_CALLBACK(+[](GtkWidget *w, gpointer p) { mapped(w, nullptr, p); }), this);
	g_signal_connect(widget, "unmap", G_CALLBACK(unmapped), this);
	g_signal_connect(widget, "draw", G_CALLBACK(drawn), this);
	g_signal_connect(widget, "hierarchy-changed", G_CALLBACK(hierarchy), this);
	g_signal_connect(widget, "notify::scale-factor", G_CALLBACK(+[](GObject *, GParamSpec *, gpointer p) { of(p)->placed(); }), this);
	g_signal_connect(widget, "motion-notify-event", G_CALLBACK(moved), this);
	g_signal_connect(widget, "leave-notify-event", G_CALLBACK(::left), this);
	g_signal_connect(widget, "enter-notify-event", G_CALLBACK(::left), this);
	g_signal_connect(widget, "button-press-event", G_CALLBACK(clicked), this);
	g_signal_connect(widget, "button-release-event", G_CALLBACK(clicked), this);
	g_signal_connect(widget, "scroll-event", G_CALLBACK(scrolled), this);
	g_signal_connect(widget, "event", G_CALLBACK(gesture), this);
	g_signal_connect(widget, "focus-in-event", G_CALLBACK(::focused), this);
	g_signal_connect(widget, "focus-out-event", G_CALLBACK(::focused), this);
	gtk_drag_dest_set(widget, (GtkDestDefaults)0, nullptr, 0, (GdkDragAction)(GDK_ACTION_COPY | GDK_ACTION_MOVE | GDK_ACTION_LINK));
	gtk_drag_dest_set_track_motion(widget, TRUE);
	g_signal_connect(widget, "drag-motion", G_CALLBACK(drag_motion), this);
	g_signal_connect(widget, "drag-leave", G_CALLBACK(drag_left), this);
	g_signal_connect(widget, "drag-drop", G_CALLBACK(drag_drop), this);
	g_signal_connect(widget, "drag-data-received", G_CALLBACK(drag_received), this);
	g_signal_connect(widget, "drag-data-get", G_CALLBACK(drag_get), this);
	g_signal_connect(widget, "drag-end", G_CALLBACK(drag_ended), this);
	gtk_widget_show(widget);
}
void Page::drop_widget() {
	gliding_stop();
	if (toplevel) {
		g_signal_handlers_disconnect_by_data(toplevel, this);
		g_object_remove_weak_pointer(G_OBJECT(toplevel), (gpointer *)&toplevel);
		toplevel = nullptr;
	}
	if (!widget)
		return;
	g_signal_handlers_disconnect_by_data(typing, this);
	if (gtk_widget_get_realized(widget))
		seen(false), unrealized(widget, this);
	g_signal_handlers_disconnect_by_data(widget, this);
	if (GtkWidget *parent = gtk_widget_get_parent(widget))
		gtk_container_remove(GTK_CONTAINER(parent), widget);
	g_clear_object(&typing);
	g_clear_object(&widget);
	g_clear_pointer(&last_press, gdk_event_free);
	for (auto &one : asked)
		gdk_event_free(one.second);
	asked.clear();
}
