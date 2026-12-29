// A page: what Chromium tells and asks about it, passed on to the app.
#include "page.h"
#include "../../sdk/C/userfiles.h"
#include "include/cef_download_item.h"
#include "include/cef_image.h"
#include "include/cef_ssl_info.h"
#include "include/wrapper/cef_stream_resource_handler.h"
#include <algorithm>
#include <cmath>

std::string utf8(const CefString &s) { return s.ToString(); }
pw_answer *answer(std::function<void(bool, const char *, const char *)> give) { return new pw_answer{std::move(give)}; }
static std::string path_of(const std::string &address) {
	size_t at = address.find("://"), slash = at == std::string::npos ? at : address.find('/', at + 3);
	return slash == std::string::npos ? "/" : address.substr(slash);
}
static std::string host_of(const std::string &address) {
	CefURLParts parts;
	return CefParseURL(address, parts) ? utf8(CefString(&parts.host)) : "";
}
static std::string site_of(CefRefPtr<CefFrame> frame) {
	std::string host = frame ? host_of(utf8(frame->GetURL())) : "";
	return host;
}

/// Whole numbers come as another type.
static double number_in(CefRefPtr<CefDictionaryValue> d, const char *key) { return d->GetType(key) == VTYPE_INT ? d->GetInt(key) : d->GetDouble(key); }

// ---- threads -----------------------------------------------------------------------------------------------------

void on_main(std::function<void()> f) {
	g_idle_add_full(G_PRIORITY_DEFAULT, [](gpointer p) -> gboolean {
		(*static_cast<std::function<void()> *>(p))();
		return G_SOURCE_REMOVE;
	}, new std::function<void()>(std::move(f)), [](gpointer p) { delete static_cast<std::function<void()> *>(p); });
}
class Work : public CefTask {
public:
	explicit Work(std::function<void()> f) : f(std::move(f)) {}
	void Execute() override { f(); }
private:
	std::function<void()> f;
	IMPLEMENT_REFCOUNTING(Work);
};
void on_ui(std::function<void()> f, int64_t later) {
	if (later)
		CefPostDelayedTask(TID_UI, new Work(std::move(f)), later);
	else
		CefPostTask(TID_UI, new Work(std::move(f)));
}
void Page::tell(std::function<void(Page *)> f) {
	CefRefPtr<Page> me = this;
	on_main([me, f] {
		if (!me->freed)
			f(me.get());
	});
}
void Page::changed() {
	if (change_told.exchange(true))
		return;
	tell([](Page *me) {
		me->change_told = false;
		if (me->on.changed)
			me->on.changed(me->owner);
	});
}
void Page::with(std::function<void(CefRefPtr<CefBrowser>)> f) {
	CefRefPtr<Page> me = this;
	on_ui([me, f] {
		if (me->browser)
			f(me->browser);
		else if (!me->over)
			me->waiting.push_back([me, f] { f(me->browser); });
	});
}

// ---- beginning and end -----------------------------------------------------------------------------------------------

CefBrowserSettings Page::settings() const {
	CefBrowserSettings s;
	s.windowless_frame_rate = rate;
	s.background_color = 0xffffffff; // also in the dark look: a page that says nothing about colours has black letters
	CefString(&s.standard_font_family) = "Times New Roman";
	CefString(&s.sans_serif_font_family) = "Helvetica";
	CefString(&s.serif_font_family) = "Times New Roman";
	CefString(&s.fixed_font_family) = "Menlo";
	s.default_fixed_font_size = 13;
	return s;
}
CefWindowInfo Page::window() {
	CefWindowInfo i;
	i.SetAsWindowless(0);
	i.shared_texture_enabled = true;
	i.runtime_style = CEF_RUNTIME_STYLE_ALLOY;
	return i;
}
void Page::create(const std::string &first) {
	CefRefPtr<Page> me = this;
	on_ui([me, first] {
		if (!CefBrowserHost::CreateBrowser(window(), me, first.empty() ? "about:blank" : first, me->settings(), me->extra, me->context))
			g_printerr("PacificWeb: no page was made\n");
	});
}
static std::atomic<int> alive{0};
std::atomic<int> &pages_alive() { return alive; }
void Page::OnAfterCreated(CefRefPtr<CefBrowser> b) {
	alive++;
	browser = b;
	{
		std::lock_guard<std::mutex> hold(lock);
		number = b->GetIdentifier();
	}
	identify();
	watching = b->GetHost()->AddDevToolsMessageObserver(this);
	hold();
	if (dark_look != dark_start)
		look();
	auto host = b->GetHost();
	host->WasHidden(!visible);
	host->SetFocus(focused);
	host->SetAudioMuted(muted);
	if (zoom != 1)
		host->SetZoomLevel(log(zoom) / log(1.2));
	auto all = std::move(waiting);
	waiting.clear();
	for (auto &f : all)
		f();
	if (over)
		host->CloseBrowser(true);
}
void Page::OnBeforeClose(CefRefPtr<CefBrowser>) {
	watching = nullptr, browser = nullptr, over = true;
	waiting.clear();
	for (auto &one : results)
		one.second(nullptr, "The page was closed");
	results.clear();
	view.drop(), popup.drop(), view.forget(), popup.forget();
	alive--;
	tell([](Page *me) {
		if (me->on.closed)
			me->on.closed(me->owner);
	});
}
void Page::identify() {
	if (!browser)
		return;
	shared->identity[browser->GetIdentifier() % sizeof shared->identity] = (uint8_t)identity;
	std::string agent = agent_of(identity);
	if (agent.empty())
		return;
	auto d = CefDictionaryValue::Create();
	d->SetString("userAgent", agent);
	if (agent.find("iPhone") != std::string::npos)
		d->SetString("platform", "iPhone");
	else if (agent.find("Macintosh") != std::string::npos)
		d->SetString("platform", "MacIntel");
	devtools("Emulation.setUserAgentOverride", d);
}
/// The engine takes the desktop's look when it starts. Later ones are told to each page.
void Page::look() {
	auto d = CefDictionaryValue::Create();
	auto all = CefListValue::Create();
	if (dark_look != dark_start) {
		auto one = CefDictionaryValue::Create();
		one->SetString("name", "prefers-color-scheme"), one->SetString("value", dark_look ? "dark" : "light");
		all->SetDictionary(0, one);
	}
	d->SetString("media", ""), d->SetList("features", all);
	devtools("Emulation.setEmulatedMedia", d);
}

// ---- talking to the page -----------------------------------------------------------------------------------------------

void Page::devtools(const char *method, CefRefPtr<CefDictionaryValue> d, std::function<void(const char *, const char *)> done) {
	if (!browser) {
		if (done)
			done(nullptr, "The page was closed");
		return;
	}
	int id = next_result++;
	if (done)
		results[id] = std::move(done);
	if (!browser->GetHost()->ExecuteDevToolsMethod(id, method, d)) {
		auto it = results.find(id);
		if (it != results.end()) {
			auto f = std::move(it->second);
			results.erase(it);
			f(nullptr, "The page doesn't answer");
		}
	}
}
void Page::OnDevToolsMethodResult(CefRefPtr<CefBrowser>, int id, bool success, const void *result, size_t length) {
	auto it = results.find(id);
	if (it == results.end())
		return;
	auto f = std::move(it->second);
	results.erase(it);
	std::string text((const char *)result, length);
	success ? f(text.c_str(), nullptr) : f(nullptr, text.c_str());
}
void Page::evaluate(const std::string &code, std::function<void(const char *, const char *)> done, bool gesture) {
	auto d = CefDictionaryValue::Create();
	d->SetString("expression", code);
	d->SetBool("returnByValue", true), d->SetBool("awaitPromise", true), d->SetBool("userGesture", gesture);
	devtools("Runtime.evaluate", d, [done](const char *json, const char *problem) {
		if (!done)
			return;
		if (!json) {
			done(nullptr, problem);
			return;
		}
		auto all = CefParseJSON(json, JSON_PARSER_RFC);
		auto map = all && all->GetType() == VTYPE_DICTIONARY ? all->GetDictionary() : nullptr;
		if (map && map->HasKey("exceptionDetails")) {
			auto what = map->GetDictionary("exceptionDetails");
			auto thrown = what->GetDictionary("exception");
			std::string text = thrown ? utf8(thrown->GetString("description")) : "";
			if (text.empty())
				text = thrown && thrown->GetType("value") == VTYPE_STRING ? utf8(thrown->GetString("value")) : utf8(what->GetString("text"));
			done(nullptr, text.c_str());
			return;
		}
		auto result = map ? map->GetDictionary("result") : nullptr;
		auto value = result && result->HasKey("value") ? result->GetValue("value") : nullptr;
		std::string out = value ? utf8(CefWriteJSON(value, JSON_WRITER_DEFAULT)) : "null";
		done(out.c_str(), nullptr);
	});
}
bool Page::OnProcessMessageReceived(CefRefPtr<CefBrowser>, CefRefPtr<CefFrame> frame, CefProcessId, CefRefPtr<CefProcessMessage> message) {
	std::string name = utf8(message->GetName());
	auto args = message->GetArgumentList();
	if (name == "field") {
		bool yes = args->GetBool(0);
		tell([yes](Page *me) { me->in_field = yes; });
		return true;
	}
	if (name == "painted") {
		release();
		return true;
	}
	if (name != "post")
		return false;
	std::string to = utf8(args->GetString(0)), json = utf8(args->GetString(1)), site = site_of(frame);
	if (args->GetBool(2) && !open_names.count(to)) // a page may only use what the app opened for it
		return true;
	tell([=](Page *me) {
		if (me->on.message)
			me->on.message(me->owner, to.c_str(), json.c_str(), site.c_str());
	});
	return true;
}

// ---- drawing --------------------------------------------------------------------------------------------------------------

void Page::GetViewRect(CefRefPtr<CefBrowser>, CefRect &r) {
	std::lock_guard<std::mutex> hold(lock);
	r = CefRect(0, 0, width, height);
}
bool Page::GetScreenPoint(CefRefPtr<CefBrowser>, int x, int y, int &sx, int &sy) {
	std::lock_guard<std::mutex> hold(lock);
	sx = x + left, sy = y + top_edge;
	return true;
}
bool Page::GetScreenInfo(CefRefPtr<CefBrowser>, CefScreenInfo &i) {
	std::lock_guard<std::mutex> hold(lock);
	i.device_scale_factor = (float)scale;
	i.depth = 24, i.depth_per_component = 8, i.is_monochrome = false;
	i.rect = i.available_rect = screen.width > 0 ? screen : CefRect(0, 0, width, height);
	return true;
}
void Page::OnPaint(CefRefPtr<CefBrowser>, PaintElementType, const RectList &, const void *, int, int) {
	static bool said;
	if (!said)
		g_printerr("PacificWeb: the graphics card doesn't give its pictures. Pages can't be shown.\n");
	said = true;
}
void Page::OnAcceleratedPaint(CefRefPtr<CefBrowser>, PaintElementType type, const RectList &dirty, const CefAcceleratedPaintInfo &i) {
	if (type == PET_POPUP) {
		const double around[2] = {5 * scale, 5 * scale};
		if (popup_open && popup.surface && popup.keep(i, dirty))
			popup.show(popup.image_width, popup.image_height, around);
		return;
	}
	if (!view.keep(i, dirty))
		return;
	pictures++;
	measure();
	redraw(true);
	if (!wanted_pictures.empty())
		take_pictures();
	if (holds || (view.changed.y > 0 && edge_told != -2))
		return;
	gint64 now = g_get_monotonic_time();
	if (edge_waits)
		return;
	if (now - edge_at > 200000)
		edge_at = now, look_at_edge();
	else { // sample the latest frame once at the end of the interval
		edge_waits = true;
		CefRefPtr<Page> me = this;
		on_ui([me] { me->edge_waits = false, me->edge_at = g_get_monotonic_time(), me->look_at_edge(); }, MAX(1, (200000 - (now - edge_at)) / 1000));
	}
}
/// In the dark look the empty ground of a page that isn't there yet would be a white flash. What was shown before stays until something is painted, but never long.
void Page::hold(int most) {
	if (!dark_look)
		return;
	holds = true;
	if (!most)
		return;
	int turn = ++holding;
	CefRefPtr<Page> me = this;
	on_ui([me, turn] {
		if (turn == me->holding)
			me->release();
	}, most);
}
void Page::release() {
	if (!holds)
		return;
	holds = false;
	redraw();
	edge_at = g_get_monotonic_time(), look_at_edge();
}
void Page::redraw(bool new_frame) {
	if (holds)
		return;
	int w, h;
	double r[2];
	{
		std::lock_guard<std::mutex> hold(lock);
		if (!visible)
			return;
		w = (int)lround(width * scale), h = (int)lround(height * scale), r[0] = radius[0] * scale, r[1] = radius[1] * scale;
	}
	auto all = bars(w, h, scale);
	view.show(w, h, r, all.data(), (int)all.size(), new_frame);
}

// ---- scroll bars -----------------------------------------------------------------------------------------------------------

const gint64 STAY = 900000, FADE = 250000;
double Page::bars_strength() {
	gint64 now = g_get_monotonic_time();
	return bar_hover || now < bars_until ? 1 : now < bars_until + FADE ? 1 - (double)(now - bars_until) / FADE : 0;
}
std::vector<Bar> Page::bars(int w, int h, double s) {
	std::vector<Bar> all;
	double strength = bars_strength();
	if (strength <= 0 || scroll.high <= 0)
		return all;
	int color = backdrop_now();
	bool dark = color >= 0 ? (color >> 16) * .3 + (color >> 8 & 255) * .59 + (color & 255) * .11 < 110 : dark_look;
	for (int n = 1; n <= 2; n++) {
		Knob k = knob(n, w / s, h / s, scroll);
		if (k.length <= 0)
			continue;
		bool wide = bar_hover == n;
		double thick = wide ? 11 : 7;
		Bar b = {0, 0, 0, 0, dark ? 1.f : 0.f, (float)(strength * (wide ? .6 : .48))};
		if (n == 1)
			b.x = (float)(w - (2 + thick) * s), b.y = (float)(k.at * s), b.width = (float)(thick * s), b.height = (float)(k.length * s);
		else
			b.y = (float)(h - (2 + thick) * s), b.x = (float)(k.at * s), b.height = (float)(thick * s), b.width = (float)(k.length * s);
		all.push_back(b);
	}
	return all;
}
/// Where the knob is along its edge: n 1 for the upright one, 2 for the one below.
Page::Knob Page::knob(int n, double w, double h, const Scroll &s) {
	double room = n == 1 ? h : w, all = n == 1 ? s.high : s.wide, at = n == 1 ? s.y : s.x;
	if (all <= room + 1 || room < 40)
		return {0, 0, 0};
	double length = MAX(30, (room - 6) * room / all), free = room - 6 - length;
	return {3 + free * CLAMP(at / (all - room), 0, 1), length, (all - room) / MAX(1, free)};
}
void Page::show_bars(bool longer) {
	if (longer)
		bars_until = g_get_monotonic_time() + STAY;
	if (bars_fading)
		return;
	bars_fading = true;
	fade();
}
void Page::fade() {
	gint64 now = g_get_monotonic_time();
	if (over) {
		bars_fading = false;
		return;
	}
	if (now >= bars_until)
		redraw();
	if (bars_strength() <= 0 || (bar_hover && now >= bars_until)) {
		bars_fading = false;
		return;
	}
	CefRefPtr<Page> me = this;
	on_ui([me] { me->fade(); }, now < bars_until ? MAX(1, (bars_until - now) / 1000) : 8);
}
void Page::OnScrollOffsetChanged(CefRefPtr<CefBrowser>, double x, double y) {
	bool moved = fabs(x - scroll.x) > .5 || fabs(y - scroll.y) > .5;
	scroll.x = x, scroll.y = y;
	measure();
	if (moved)
		show_bars(true);
	share_scroll();
}
/// How large the page is. It can change at any time, so this is asked while it scrolls and after it has drawn.
void Page::measure() {
	gint64 now = g_get_monotonic_time();
	if (now - sized_at < 250000 || !browser)
		return;
	sized_at = now;
	CefRefPtr<Page> me = this;
	devtools("Page.getLayoutMetrics", nullptr, [me](const char *json, const char *) {
			auto v = json ? CefParseJSON(json, JSON_PARSER_RFC) : nullptr;
		auto d = v && v->GetType() == VTYPE_DICTIONARY ? v->GetDictionary()->GetDictionary("cssContentSize") : nullptr;
		if (!d)
			return;
		double z = me->zoom, wide = number_in(d, "width") * z, high = number_in(d, "height") * z;
		if (wide == me->scroll.wide && high == me->scroll.high)
			return;
		me->scroll.wide = wide, me->scroll.high = high;
		me->share_scroll();
		if (me->bars_strength() > 0)
			me->redraw();
	});
}
void Page::share_scroll() {
	Scroll now = scroll;
	tell([now](Page *me) { me->seen_scroll = now; });
}
void Page::look_at_edge() {
	if (!view.texture || !visible)
		return;
	auto row = view.read(16, 1, true);
	if (row.size() < 64)
		return;
	int color = row[0] << 16 | row[1] << 8 | row[2];
	for (int n = 1; n < 16; n++)
		for (int c = 0; c < 3; c++)
			if (abs(row[n * 4 + c] - row[c]) > 6)
				color = -1;
	if (color == edge_told)
		return;
	edge_told = color;
	if (color >= 0)
		edge_color = color;
	tell([color](Page *me) {
		if (color >= 0)
			me->backdrop = color;
		if (me->on.edge)
			me->on.edge(me->owner, color);
	});
}
void Page::take_pictures() {
	auto all = std::move(wanted_pictures);
	wanted_pictures.clear();
	for (auto &one : all) {
		int w = view.image_width, h = view.image_height;
		if (one.width > 0 && w > one.width)
			h = MAX(1, (int)lround((double)h * one.width / w)), w = one.width;
		auto pixels = view.read(w, h);
		on_main([one, pixels = std::move(pixels), w, h] { one.done(one.data, pixels.empty() ? nullptr : pixels.data(), pixels.empty() ? 0 : w, pixels.empty() ? 0 : h); });
	}
}
void Page::OnPopupShow(CefRefPtr<CefBrowser>, bool show) {
	popup_open = show;
	if (!show)
		popup.hide(), popup.forget();
}
void Page::OnPopupSize(CefRefPtr<CefBrowser>, const CefRect &r) {
	popup_place = r;
	CefRefPtr<Page> me = this;
	tell([r](Page *me) {
		if (!me->part || !gtk_widget_get_mapped(me->widget))
			return;
		int s = gtk_widget_get_scale_factor(me->widget), x = me->left + r.x, y = me->top_edge + r.y;
		GtkWidget *top = gtk_widget_get_toplevel(me->widget);
		if (!me->popup_part) {
			Layer fresh;
			fresh.make(gdk_window_get_effective_toplevel(gtk_widget_get_window(me->widget)), s);
			me->popup_part = fresh.sub;
			CefRefPtr<Page> self = me;
			on_ui([self, fresh] {
				Layer &v = self->popup;
				v.surface = fresh.surface, v.sub = fresh.sub, v.native = fresh.native, v.target = fresh.target, v.shown = false, v.shown_width = v.shown_height = 0;
				if (self->popup_open && self->browser)
					self->browser->GetHost()->Invalidate(PET_POPUP);
			});
		}
		wl_subsurface_set_position(me->popup_part, x, y);
		gtk_widget_queue_draw(top);
	});
}

// ---- loading ----------------------------------------------------------------------------------------------------------------

void Page::OnLoadingStateChange(CefRefPtr<CefBrowser> b, bool loading, bool back, bool forward) {
	{
		std::lock_guard<std::mutex> hold(lock);
		is_loading = loading, can_back = back, can_forward = forward;
		if (!loading)
			progress = 1;
	}
	if (!loading)
		check_lock(b);
	changed();
}
void Page::check_lock(CefRefPtr<CefBrowser> b) {
	int state = 0;
	if (auto entry = b->GetHost()->GetVisibleNavigationEntry(); entry && entry->IsValid())
		if (auto ssl = entry->GetSSLStatus(); ssl && ssl->IsSecureConnection())
			state = ssl->GetCertStatus() & 0xffff || ssl->GetContentStatus() & (SSL_CONTENT_DISPLAYED_INSECURE_CONTENT | SSL_CONTENT_RAN_INSECURE_CONTENT) ? -1 : 1;
	std::lock_guard<std::mutex> hold(lock);
	secure = state;
}
void Page::OnLoadStart(CefRefPtr<CefBrowser> b, CefRefPtr<CefFrame> frame, TransitionType) {
	if (!frame->IsMain())
		return;
	check_lock(b);
	std::string at = utf8(frame->GetURL());
	if (at != "about:blank")
		hold(450);
	edge_told = -2; // the new page's is told, also when it is the same
	tell([at](Page *me) {
		me->in_field = false;
		if (me->on.loading)
			me->on.loading(me->owner, 1, at.c_str());
	});
}
void Page::OnLoadEnd(CefRefPtr<CefBrowser>, CefRefPtr<CefFrame> frame, int) {
	if (!frame->IsMain())
		return;
	std::string at = utf8(frame->GetURL());
	if (at != "about:blank")
		release();
	get_icon();
	tell([at](Page *me) {
		if (me->on.loading)
			me->on.loading(me->owner, 2, at.c_str());
	});
}
void Page::OnLoadError(CefRefPtr<CefBrowser>, CefRefPtr<CefFrame> frame, ErrorCode code, const CefString &text, const CefString &failed) {
	if (!frame->IsMain() || code == ERR_ABORTED)
		return;
	std::string at = utf8(failed), why = utf8(text);
	tell([=](Page *me) {
		if (me->on.failed)
			me->on.failed(me->owner, at.c_str(), code, why.c_str());
	});
}
void Page::OnAddressChange(CefRefPtr<CefBrowser>, CefRefPtr<CefFrame> frame, const CefString &url) {
	if (!frame->IsMain())
		return;
	{
		std::lock_guard<std::mutex> hold(lock);
		address = utf8(url);
	}
	changed();
}
void Page::OnTitleChange(CefRefPtr<CefBrowser>, const CefString &text) {
	{
		std::lock_guard<std::mutex> hold(lock);
		title = utf8(text);
	}
	changed();
}
void Page::OnLoadingProgressChange(CefRefPtr<CefBrowser>, double now) {
	{
		std::lock_guard<std::mutex> hold(lock);
		progress = now;
	}
	changed();
}
/// A page that changes while its icon is on the way never gets it, so it is asked for once more at the end of loading.
class Icon : public CefDownloadImageCallback {
public:
	explicit Icon(CefRefPtr<Page> page, std::string address) : page(page), address(std::move(address)) {}
	void OnDownloadImageFinished(const CefString &, int, CefRefPtr<CefImage> image) override {
		std::vector<uint8_t> png;
		int w = 0, h = 0;
		if (image && !image->IsEmpty())
			if (auto data = image->GetAsPNG(2, true, w, h)) {
				png.resize(data->GetSize());
				data->GetData(png.data(), png.size(), 0);
			}
		if (png.empty())
			return;
		if (address == page->icon_address)
			page->icon_there = true;
		page->tell([png](Page *me) {
			if (me->on.icon)
				me->on.icon(me->owner, png.empty() ? nullptr : png.data(), (int64_t)png.size());
		});
	}
private:
	CefRefPtr<Page> page;
	std::string address;
	IMPLEMENT_REFCOUNTING(Icon);
};
void Page::get_icon() {
	if (browser && !icon_there && !icon_address.empty())
		browser->GetHost()->DownloadImage(icon_address, true, 64, false, new Icon(this, icon_address));
}
void Page::OnFaviconURLChange(CefRefPtr<CefBrowser> b, const std::vector<CefString> &all) {
	std::string best = all.empty() ? "" : utf8(all.front());
	for (auto &one : all) { // a drawing is sharp at every size
		std::string a = utf8(one);
		if (a.size() > 4 && a.compare(a.size() - 4, 4, ".png") == 0 && best.find(".ico") != std::string::npos)
			best = a;
	}
	if (best.empty() || best == icon_address)
		return;
	icon_address = best, icon_there = false;
	get_icon();
}
void Page::OnFullscreenModeChange(CefRefPtr<CefBrowser>, bool full) {
	tell([full](Page *me) {
		if (me->on.full)
			me->on.full(me->owner, full);
	});
}
bool Page::OnTooltip(CefRefPtr<CefBrowser>, CefString &text) {
	std::string now = utf8(text);
	tell([now](Page *me) { gtk_widget_set_tooltip_text(me->widget, now.empty() ? nullptr : now.c_str()); });
	return true;
}
void Page::OnStatusMessage(CefRefPtr<CefBrowser>, const CefString &text) {
	std::string now = utf8(text);
	tell([now](Page *me) {
		if (me->on.hover)
			me->on.hover(me->owner, now.c_str());
	});
}
bool Page::OnConsoleMessage(CefRefPtr<CefBrowser>, cef_log_severity_t, const CefString &message, const CefString &source, int line) {
	static const bool aloud = g_getenv("PACIFICWEB_CONSOLE") != nullptr;
	if (aloud)
		g_printerr("page: %s (%s:%d)\n", utf8(message).c_str(), utf8(source).substr(0, 120).c_str(), line);
	return true; // what a page writes isn't the app's
}

// ---- requests ---------------------------------------------------------------------------------------------------------------

static bool known(const std::string &scheme) {
	static const std::set<std::string> own = {"http", "https", "about", "data", "blob", "file", "chrome", "devtools", "javascript", "view-source", "filesystem", "ws", "wss", "chrome-devtools", "chrome-untrusted", "chrome-error"};
	return own.count(scheme) > 0;
}
static std::string scheme_of(const std::string &address) {
	std::string s = address.substr(0, address.find(':'));
	std::transform(s.begin(), s.end(), s.begin(), ::tolower);
	return s;
}
// A file URL must name a regular document in a visible part of Home.
// Check Chromium's parsed URL, including resource requests, not only the text in the address field.
extern "C" __attribute__((visibility("default"))) bool pw_can_navigate(const char *address) {
	if (!browser_files())
		return true;
	if (!address)
		return false;
	if (!g_ascii_strncasecmp(address, "view-source:", 12))
		return !g_ascii_strncasecmp(address+12, "https://", 8) || !g_ascii_strncasecmp(address+12, "http://", 7);
	if (g_ascii_strncasecmp(address, "file:", 5))
		return true;
	CefURLParts parts;
	if (!CefParseURL(address, parts) || parts.host.length || parts.username.length || parts.password.length || parts.port.length)
		return false;
	g_autofree char *path = g_uri_unescape_string(utf8(CefString(&parts.path)).c_str(), "/\\");
	if (!path)
		return false;
	// The only bundled local page is Help. Match that file exactly, beside this executable.
	if (g_str_has_suffix(path, "/Data/help.html")) {
		g_autofree char *exe = g_file_read_link("/proc/self/exe", nullptr);
		if (exe) {
			g_autofree char *dir = g_path_get_dirname(exe);
			g_autofree char *help = g_build_filename(dir, "Data", "help.html", nullptr);
			g_autofree char *real = realpath(path, nullptr);
			if (real && !strcmp(path, help) && !strcmp(real, help))
				return true;
		}
	}
	return user_file(path, false, false);
}
bool Page::OnBeforeBrowse(CefRefPtr<CefBrowser>, CefRefPtr<CefFrame> frame, CefRefPtr<CefRequest> request, bool gesture, bool) {
	std::string to = utf8(request->GetURL());
	if (!pw_can_navigate(to.c_str()))
		return true;
	if (!known(scheme_of(to))) {
		if (gesture || frame->IsMain())
			tell([to](Page *me) {
				if (me->on.external)
					me->on.external(me->owner, to.c_str());
			});
		return true;
	}
	if (frame->IsMain()) {
		{
			std::lock_guard<std::mutex> hold(lock);
			blocked.clear(), blocked_addresses.clear(), blocked_count = 0;
			progress = 0;
		}
		icon_address.clear();
		scroll = Scroll(), sized_at = 0, bars_until = 0;
		tell([to](Page *me) {
			me->gliding_stop();
			if (me->on.loading)
				me->on.loading(me->owner, 0, to.c_str());
		});
	}
	return false;
}
static int32_t place(CefLifeSpanHandler::WindowOpenDisposition d) { return d == CEF_WOD_NEW_BACKGROUND_TAB ? PW_TAB_BEHIND : d == CEF_WOD_NEW_FOREGROUND_TAB || d == CEF_WOD_SINGLETON_TAB ? PW_TAB : d == CEF_WOD_NEW_POPUP || d == CEF_WOD_NEW_WINDOW ? PW_WINDOW : PW_HERE; }
bool Page::OnOpenURLFromTab(CefRefPtr<CefBrowser>, CefRefPtr<CefFrame>, const CefString &url, WindowOpenDisposition how, bool) {
	std::string to = utf8(url);
	if (!pw_can_navigate(to.c_str()))
		return true;
	int32_t where = place(how);
	if (how == CEF_WOD_SAVE_TO_DISK) {
		with([to](auto b) { b->GetHost()->StartDownload(to); });
		return true;
	}
	tell([=](Page *me) {
		if (me->on.open)
			me->on.open(me->owner, to.c_str(), where);
	});
	return true;
}
CefResourceRequestHandler::ReturnValue Page::OnBeforeResourceLoad(CefRefPtr<CefBrowser>, CefRefPtr<CefFrame> frame, CefRefPtr<CefRequest> request, CefRefPtr<CefCallback>) {
	std::string whole = utf8(request->GetURL());
	if (!pw_can_navigate(whole.c_str()))
		return RV_CANCEL;
	if (request->GetResourceType() == RT_MAIN_FRAME)
		return RV_CONTINUE;
	std::string found = blocked_host(host_of(whole), path_of(whole));
	if (found.empty())
		return RV_CONTINUE;
	std::string page = host_of(utf8(request->GetFirstPartyForCookies()));
	if (page == found || (page.size() > found.size() && page.compare(page.size() - found.size() - 1, std::string::npos, "." + found) == 0))
		return RV_CONTINUE; // its own site
	{
		std::lock_guard<std::mutex> hold(lock);
		if (!blocked_addresses.insert(std::hash<std::string>()(whole)).second)
			return RV_CANCEL; // asked again: first while it reads ahead, then for the page itself
		blocked.insert(found), blocked_count++;
	}
	changed();
	return RV_CANCEL;
}
CefRefPtr<CefResourceHandler> Page::GetResourceHandler(CefRefPtr<CefBrowser>, CefRefPtr<CefFrame> frame, CefRefPtr<CefRequest> request) {
	std::string text;
	{
		std::lock_guard<std::mutex> hold(lock);
		if (own_address.empty() || request->GetResourceType() != RT_MAIN_FRAME || utf8(request->GetURL()) != own_address)
			return nullptr;
		text = own_html;
	}
	return new CefStreamResourceHandler(200, "OK", "text/html", {{"Content-Type", "text/html; charset=utf-8"}, {"Cache-Control", "no-store"}}, CefStreamReader::CreateForData((void *)text.data(), text.size()));
}
void Page::OnProtocolExecution(CefRefPtr<CefBrowser>, CefRefPtr<CefFrame>, CefRefPtr<CefRequest>, bool &allow) { allow = false; }
bool Page::OnBeforePopup(CefRefPtr<CefBrowser>, CefRefPtr<CefFrame>, int, const CefString &url, const CefString &, WindowOpenDisposition how, bool gesture, const CefPopupFeatures &f, CefWindowInfo &info, CefRefPtr<CefClient> &client, CefBrowserSettings &s, CefRefPtr<CefDictionaryValue> &more, bool *) {
	std::string to = utf8(url);
	if (!pw_can_navigate(to.c_str()))
		return true;
	if (!gesture) {
		tell([to](Page *me) {
			if (me->on.popup)
				me->on.popup(me->owner, to.c_str());
		});
		return true;
	}
	if (!to.empty() && !known(scheme_of(to))) {
		tell([to](Page *me) {
			if (me->on.external)
				me->on.external(me->owner, to.c_str());
		});
		return true;
	}
	CefRefPtr<Page> child = new Page;
	child->inherit(*this);
	info = window(), client = child, s = child->settings(), more = child->extra;
	hand_over(child, place(how), f.widthSet ? f.width : 0, f.heightSet ? f.height : 0);
	return false;
}
void Page::inherit(Page &from) {
	std::lock_guard<std::mutex> hold(from.lock);
	context = from.context, extra = from.extra, identity = from.identity, open_names = from.open_names;
	downloads = from.downloads, ask_downloads = from.ask_downloads;
	width = from.width, height = from.height, scale = from.scale, rate = from.rate, screen = from.screen;
}
/// Gives a page that another one opened to the app.
void Page::hand_over(CefRefPtr<Page> child, int32_t where, int w, int h) {
	tell([=](Page *me) {
		child->make_widget();
		child->held = child;
		if (me->on.opened)
			me->on.opened(me->owner, &child->self, where, w, h);
		if (!child->owner && !child->taken)
			pw_page_free(&child->self);
	});
}
bool Page::GetAuthCredentials(CefRefPtr<CefBrowser>, const CefString &, bool proxy, const CefString &host, int, const CefString &realm, const CefString &, CefRefPtr<CefAuthCallback> callback) {
	std::string at = utf8(host), what = utf8(realm);
	tell([=](Page *me) {
		if (!me->on.sign_in) {
			callback->Cancel();
			return;
		}
		me->on.sign_in(me->owner, at.c_str(), what.c_str(), proxy, answer([callback](bool yes, const char *name, const char *password) { yes ? callback->Continue(name ? name : "", password ? password : "") : callback->Cancel(); }));
	});
	return true;
}
bool Page::OnCertificateError(CefRefPtr<CefBrowser>, cef_errorcode_t code, const CefString &url, CefRefPtr<CefSSLInfo>, CefRefPtr<CefCallback> callback) {
	std::string at = utf8(url), why = code == ERR_CERT_DATE_INVALID ? "expired" : code == ERR_CERT_COMMON_NAME_INVALID ? "another name" : code == ERR_CERT_AUTHORITY_INVALID ? "unknown issuer" : code == ERR_CERT_REVOKED ? "revoked" : "not valid";
	tell([=](Page *me) {
		if (!me->on.certificate) {
			callback->Cancel();
			return;
		}
		me->on.certificate(me->owner, at.c_str(), why.c_str(), answer([callback](bool yes, const char *, const char *) { yes ? callback->Continue() : callback->Cancel(); }));
	});
	return true;
}
bool Page::OnRenderProcessUnresponsive(CefRefPtr<CefBrowser>, CefRefPtr<CefUnresponsiveProcessCallback> callback) {
	tell([=](Page *me) {
		if (!me->on.hangs) {
			callback->Wait();
			return;
		}
		me->on.hangs(me->owner, answer([callback](bool yes, const char *, const char *) { yes ? callback->Terminate() : callback->Wait(); }));
	});
	return true;
}
void Page::OnRenderProcessTerminated(CefRefPtr<CefBrowser>, TerminationStatus status, int, const CefString &text) {
	std::string why = status == TS_PROCESS_OOM ? "out of memory" : utf8(text);
	tell([why](Page *me) {
		if (me->on.crashed)
			me->on.crashed(me->owner, why.c_str());
	});
}

// ---- questions ----------------------------------------------------------------------------------------------------------------

bool Page::RunContextMenu(CefRefPtr<CefBrowser>, CefRefPtr<CefFrame>, CefRefPtr<CefContextMenuParams> p, CefRefPtr<CefMenuModel>, CefRefPtr<CefRunContextMenuCallback> callback) {
	callback->Cancel(); // the app shows its own menu and then says what to do
	uint32_t types = p->GetTypeFlags(), edit = p->GetEditStateFlags(), f = 0;
	if (types & CM_TYPEFLAG_LINK) f |= PW_LINK;
	if (types & CM_TYPEFLAG_FRAME) f |= PW_FRAME;
	if (p->GetMediaType() == CM_MEDIATYPE_IMAGE) f |= PW_IMAGE;
	if (p->GetMediaType() == CM_MEDIATYPE_VIDEO || p->GetMediaType() == CM_MEDIATYPE_AUDIO) f |= PW_MEDIA;
	if (types & CM_TYPEFLAG_SELECTION) f |= PW_SELECTION;
	if (p->IsEditable()) f |= PW_EDITABLE;
	if (edit & CM_EDITFLAG_CAN_UNDO) f |= PW_CAN_UNDO;
	if (edit & CM_EDITFLAG_CAN_REDO) f |= PW_CAN_REDO;
	if (edit & CM_EDITFLAG_CAN_CUT) f |= PW_CAN_CUT;
	if (edit & CM_EDITFLAG_CAN_COPY) f |= PW_CAN_COPY;
	if (p->IsEditable()) f |= PW_CAN_PASTE; // the engine asks its own clipboard, which may not know yet
	double x = p->GetXCoord(), y = p->GetYCoord();
	std::string link = utf8(p->GetLinkUrl()), source = utf8(p->GetSourceUrl()), text = utf8(p->GetSelectionText()), at = utf8(p->GetPageUrl()), frame = utf8(p->GetFrameUrl()), wrong = utf8(p->GetMisspelledWord()), guesses;
	std::vector<CefString> all;
	p->GetDictionarySuggestions(all);
	for (auto &one : all)
		guesses += utf8(one) + "\n";
	tell([=](Page *me) {
		if (!me->on.menu)
			return;
		pw_menu m = {sizeof m, f, x, y, link.c_str(), source.c_str(), text.c_str(), at.c_str(), frame.c_str(), wrong.c_str(), guesses.c_str()};
		me->within_press([&] { me->on.menu(me->owner, &m); });
	});
	return true;
}
bool Page::OnJSDialog(CefRefPtr<CefBrowser>, const CefString &origin, JSDialogType type, const CefString &text, const CefString &start, CefRefPtr<CefJSDialogCallback> callback, bool &) {
	int32_t kind = type == JSDIALOGTYPE_ALERT ? PW_ALERT : type == JSDIALOGTYPE_CONFIRM ? PW_CONFIRM : PW_PROMPT;
	std::string site = host_of(utf8(origin)), what = utf8(text), begin = utf8(start);
	tell([=](Page *me) {
		if (!me->on.dialog) {
			callback->Continue(false, "");
			return;
		}
		me->on.dialog(me->owner, kind, site.c_str(), what.c_str(), begin.c_str(), answer([callback](bool yes, const char *said, const char *) { callback->Continue(yes, said ? said : ""); }));
	});
	return true;
}
bool Page::OnBeforeUnloadDialog(CefRefPtr<CefBrowser>, const CefString &, bool, CefRefPtr<CefJSDialogCallback> callback) {
	tell([=](Page *me) {
		if (!me->on.dialog) {
			callback->Continue(true, "");
			return;
		}
		me->on.dialog(me->owner, PW_LEAVE_PAGE, "", "", "", answer([callback](bool yes, const char *, const char *) { callback->Continue(yes, ""); }));
	});
	return true;
}
bool Page::OnFileDialog(CefRefPtr<CefBrowser>, FileDialogMode mode, const CefString &title, const CefString &path, const std::vector<CefString> &filters, const std::vector<CefString> &extensions, const std::vector<CefString> &, CefRefPtr<CefFileDialogCallback> callback) {
	int32_t kind = mode == FILE_DIALOG_OPEN ? PW_OPEN_FILE : mode == FILE_DIALOG_OPEN_MULTIPLE ? PW_OPEN_FILES : mode == FILE_DIALOG_OPEN_FOLDER ? PW_OPEN_FOLDER : PW_SAVE_FILE;
	std::string name = utf8(path), says = utf8(title), types;
	for (auto &one : filters)
		types += utf8(one) + "\n";
	for (auto &one : extensions) // ".png;.jpg"
		types += utf8(one) + "\n";
	std::replace(types.begin(), types.end(), ';', '\n');
	tell([=](Page *me) {
		if (!me->on.files) {
			callback->Cancel();
			return;
		}
		me->on.files(me->owner, kind, says.c_str(), name.c_str(), types.c_str(), answer([callback, kind](bool yes, const char *paths, const char *) {
			std::vector<CefString> all;
			g_auto(GStrv) lines = g_strsplit(yes && paths ? paths : "", "\n", 0);
			for (char **l = lines; *l; l++) {
				if (!**l)
					continue;
				if (browser_files() && !panel_file(*l, kind == PW_OPEN_FOLDER, kind == PW_SAVE_FILE)) {
					callback->Cancel();
					return;
				}
				all.push_back(*l);
			}
			all.empty() ? callback->Cancel() : callback->Continue(all);
		}));
	});
	return true;
}
bool Page::OnRequestMediaAccessPermission(CefRefPtr<CefBrowser>, CefRefPtr<CefFrame>, const CefString &origin, uint32_t wanted, CefRefPtr<CefMediaAccessCallback> callback) {
	uint32_t what = (wanted & CEF_MEDIA_PERMISSION_DEVICE_VIDEO_CAPTURE ? PW_CAMERA : 0) | (wanted & CEF_MEDIA_PERMISSION_DEVICE_AUDIO_CAPTURE ? PW_MICROPHONE : 0) | (wanted & (CEF_MEDIA_PERMISSION_DESKTOP_VIDEO_CAPTURE | CEF_MEDIA_PERMISSION_DESKTOP_AUDIO_CAPTURE) ? PW_SCREEN : 0);
	std::string site = host_of(utf8(origin));
	tell([=](Page *me) {
		if (!me->on.permission) {
			callback->Cancel();
			return;
		}
		me->on.permission(me->owner, what, site.c_str(), answer([callback, wanted](bool yes, const char *, const char *) { yes ? callback->Continue(wanted) : callback->Cancel(); }));
	});
	return true;
}
bool Page::OnShowPermissionPrompt(CefRefPtr<CefBrowser>, uint64_t, const CefString &origin, uint32_t wanted, CefRefPtr<CefPermissionPromptCallback> callback) {
	uint32_t what = 0, known = CEF_PERMISSION_TYPE_CAMERA_STREAM | CEF_PERMISSION_TYPE_MIC_STREAM | CEF_PERMISSION_TYPE_GEOLOCATION | CEF_PERMISSION_TYPE_NOTIFICATIONS | CEF_PERMISSION_TYPE_CLIPBOARD | CEF_PERMISSION_TYPE_MULTIPLE_DOWNLOADS;
	if (wanted & CEF_PERMISSION_TYPE_CAMERA_STREAM) what |= PW_CAMERA;
	if (wanted & CEF_PERMISSION_TYPE_MIC_STREAM) what |= PW_MICROPHONE;
	if (wanted & CEF_PERMISSION_TYPE_GEOLOCATION) what |= PW_LOCATION;
	if (wanted & CEF_PERMISSION_TYPE_NOTIFICATIONS) what |= PW_NOTIFY;
	if (wanted & CEF_PERMISSION_TYPE_CLIPBOARD) what |= PW_CLIPBOARD;
	if (wanted & CEF_PERMISSION_TYPE_MULTIPLE_DOWNLOADS) what |= PW_DOWNLOADS;
	if (wanted & ~known) what |= PW_OTHER;
	std::string site = host_of(utf8(origin));
	tell([=](Page *me) {
		if (!me->on.permission) {
			callback->Continue(CEF_PERMISSION_RESULT_DENY);
			return;
		}
		me->on.permission(me->owner, what, site.c_str(), answer([callback](bool yes, const char *said, const char *) { callback->Continue(yes ? CEF_PERMISSION_RESULT_ACCEPT : said && !strcmp(said, "later") ? CEF_PERMISSION_RESULT_DISMISS : CEF_PERMISSION_RESULT_DENY); }));
	});
	return true;
}

// ---- downloads ------------------------------------------------------------------------------------------------------------------

static std::mutex download_lock;
static std::map<uint32_t, CefRefPtr<CefDownloadItemCallback>> running;
static std::map<uint32_t, std::string> paths;
static std::set<std::string> promised; // names that are taken before their file is there
extern "C" __attribute__((visibility("default"))) void pw_download_do(uint32_t number, const char *what) {
	std::lock_guard<std::mutex> hold(download_lock);
	auto it = running.find(number);
	if (it != running.end())
		!strcmp(what, "stop") ? it->second->Cancel() : !strcmp(what, "pause") ? it->second->Pause() : it->second->Resume();
}
static std::string free_path(const std::string &folder, const std::string &wanted) {
	g_autofree char *plain = g_path_get_basename(wanted.empty() ? "download" : wanted.c_str());
	std::string name = plain;
	if (name[0] == '.') // neither "..", nor a file that nobody sees
		name = "download" + name;
	size_t dot = name.size() > 7 && name.compare(name.size() - 7, 4, ".tar") == 0 ? name.size() - 7 : name.rfind('.');
	std::string stem = name.substr(0, dot), end = dot == std::string::npos ? "" : name.substr(dot);
	for (int n = 1;; n++) {
		std::string path = folder + "/" + (n == 1 ? name : stem + "-" + std::to_string(n) + end);
		if (!promised.count(path) && !g_file_test(path.c_str(), GFileTest(G_FILE_TEST_EXISTS | G_FILE_TEST_IS_SYMLINK)) && !g_file_test((path + ".download").c_str(), GFileTest(G_FILE_TEST_EXISTS | G_FILE_TEST_IS_SYMLINK)))
			return path;
	}
}
bool Page::OnBeforeDownload(CefRefPtr<CefBrowser>, CefRefPtr<CefDownloadItem> item, const CefString &suggested, CefRefPtr<CefBeforeDownloadCallback> callback) {
	if (!pw_can_navigate(utf8(item->GetURL()).c_str()))
		return true;
	std::string folder, name = utf8(suggested);
	bool ask;
	{
		std::lock_guard<std::mutex> hold(lock);
		folder = downloads, ask = ask_downloads;
	}
	if (folder.empty()) {
		const char *usual = g_get_user_special_dir(G_USER_DIRECTORY_DOWNLOAD);
		folder = usual ? usual : std::string(g_get_home_dir()) + "/Downloads";
	}
	uint32_t number = item->GetId();
	if (ask) {
		tell([=](Page *me) {
			if (!me->on.files)
				return;
			me->on.files(me->owner, PW_SAVE_FILE, "", name.c_str(), "", answer([callback, number](bool yes, const char *path, const char *) {
				if (!yes || !path || !*path || (browser_files() && !panel_file(path, false, true)))
					return; // Chromium drops a download that nobody answers for
				{
					std::lock_guard<std::mutex> hold(download_lock);
					paths[number] = path;
				}
				callback->Continue(path, false);
			}));
		});
		return true;
	}
	if (browser_files() && !user_file(folder.c_str(), true, true))
		return true;
	g_mkdir_with_parents(folder.c_str(), 0700);
	std::string path;
	{
		std::lock_guard<std::mutex> hold(download_lock);
		path = free_path(folder, name);
		if (browser_files() && !user_file(path.c_str(), false, true))
			return true;
		promised.insert(path), paths[number] = path;
	}
	callback->Continue(path, false);
	return true;
}
void Page::OnDownloadUpdated(CefRefPtr<CefBrowser>, CefRefPtr<CefDownloadItem> item, CefRefPtr<CefDownloadItemCallback> callback) {
	uint32_t number = item->GetId();
	int32_t state = item->IsComplete() ? PW_DONE : item->IsCanceled() ? PW_STOPPED : item->IsInterrupted() ? PW_FAILED : item->IsPaused() ? PW_PAUSED : PW_GOING;
	std::string path = utf8(item->GetFullPath());
	{
		std::lock_guard<std::mutex> hold(download_lock);
		if (path.empty() && paths.count(number))
			path = paths[number];
		if (state == PW_GOING || state == PW_PAUSED)
			running[number] = callback;
		else
			running.erase(number), promised.erase(path), paths.erase(number);
	}
	if (path.empty())
		return;
	std::string at = utf8(item->GetURL()), type = utf8(item->GetMimeType());
	int64_t done = item->GetReceivedBytes(), total = item->GetTotalBytes(), speed = item->GetCurrentSpeed();
	tell([=](Page *me) {
		if (!me->on.download)
			return;
		g_autofree char *name = g_path_get_basename(path.c_str());
		pw_download d = {sizeof d, number, state, at.c_str(), path.c_str(), name, type.c_str(), done, total, speed};
		me->on.download(me->owner, &d);
	});
}
void Page::OnFindResult(CefRefPtr<CefBrowser>, int, int count, const CefRect &, int current, bool final) {
	tell([=](Page *me) {
		if (me->on.found)
			me->on.found(me->owner, count, current, final);
	});
}
bool Page::OnSetFocus(CefRefPtr<CefBrowser>, FocusSource source) { return source == FOCUS_SOURCE_NAVIGATION; } // a page that loads doesn't take the keyboard
