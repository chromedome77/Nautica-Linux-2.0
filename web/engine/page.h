// What the parts of the engine share. GTK belongs to the main thread; Chromium and everything with GL to Chromium's UI thread.
#pragma once
#include "pacificweb.h"
#include "include/cef_app.h"
#include "include/cef_browser.h"
#include "include/cef_client.h"
#include "include/cef_command_line.h"
#include "include/cef_devtools_message_observer.h"
#include "include/cef_parser.h"
#include "include/cef_request_context.h"
#include "include/cef_input_event_utils.h"
#include "include/wrapper/cef_helpers.h"
#include "draw.h"
#include <atomic>
#include <functional>
#include <map>
#include <mutex>
#include <set>
#include <string>
#include <vector>
#include "shared.h"

void on_main(std::function<void()>);
void on_ui(std::function<void()>, int64_t later = 0);
std::string utf8(const CefString &);
extern bool dark_look, dark_start; // now, and when the engine started
std::string agent_of(int identity);
std::string blocked_host(const std::string &host, const std::string &path); // the one on the list that it belongs to, or ""
std::atomic<int> &pages_alive();
extern Shared *shared; // what the engine's other processes read

struct Picture { int width; void (*done)(void *, const void *, int32_t, int32_t); void *data; };

struct pw_page { class Page *page; };
class Page : public CefClient, public CefRenderHandler, public CefLifeSpanHandler, public CefLoadHandler, public CefDisplayHandler, public CefRequestHandler, public CefResourceRequestHandler,
             public CefContextMenuHandler, public CefJSDialogHandler, public CefDialogHandler, public CefDownloadHandler, public CefPermissionHandler, public CefFindHandler, public CefKeyboardHandler,
             public CefDevToolsMessageObserver, public CefFocusHandler {
public:
	using WindowOpenDisposition = cef_window_open_disposition_t;
	Page() = default;
	struct Scroll { double x = 0, y = 0, wide = 0, high = 0; }; // where the page is, and how large
	pw_page self = {this};     // what the app holds
	// ---- main thread
	pw_events on = {};
	void *owner = nullptr;
	bool freed = false, taken = false;
	CefRefPtr<Page> held;      // as long as the app has it
	GtkWidget *widget = nullptr, *toplevel = nullptr;
	wl_subsurface *part = nullptr, *popup_part = nullptr; bool positioned = false;
	int backdrop = -1;
	GtkIMContext *typing = nullptr;
	std::string committed, composing;
	bool handling = false, passing = false, as_right = false, in_field = false;
	guint key_held = 0;
	std::vector<std::pair<int, GdkEvent *>> asked; // keys that the page may not want
	GdkEvent *last_press = nullptr;
	std::function<void()> inside_press;
	void within_press(std::function<void()>); // GTK opens a menu only while it handles a click, so this hands it the last one again
	guint click_button = 0; guint32 click_time = 0; double click_x = 0, click_y = 0; int clicks = 1;
	double pointer_x = 0, pointer_y = 0;
	std::vector<std::pair<gint64, std::pair<double, double>>> strokes; // of two fingers, for letting go
	bool fingers = false; double way_x = 0, way_y = 0, pinched = 1;
	guint gliding = 0; bool glide_begun = false; double glide_x = 0, glide_y = 0; gint64 glide_at = 0;
	CefRefPtr<CefDragData> dragged; int dragged_ops = 0; std::string dragged_file; // begun here
	CefRefPtr<CefDragData> incoming; std::set<std::string> formats;
	bool inside = false, dropping = false, asking = false; int wanted_ops = 0, drop_x = 0, drop_y = 0;
	GdkDragContext *hovering = nullptr; guint hovering_time = 0;
	std::atomic<int> allowed{0};
	void make_widget();
	void drop_widget();
	void placed();
	void seen(bool);
	void gliding_stop();
	int bar_held = 0; double bar_from = 0, bar_start = 0; // the pointer moves a scroll bar
	bool on_bar(GdkEvent *);
	Scroll seen_scroll; // for the main thread
	void tell(std::function<void(Page *)>); // does it on the main thread, if the app still has the page
	void changed();

	// ---- both, under lock
	std::mutex lock;
	int width = 800, height = 600, rate = 60; double scale = 1;
	int left = 0, top_edge = 0;
	std::string title, address, icon_address; bool icon_there = false;
	double progress = 0, zoom = 1, radius[2] = {0, 0}; // of the lower corners, left and right
	bool is_loading = false, can_back = false, can_forward = false, visible = false, muted = false, focused = false;
	int secure = 0, identity = 0;
	int number = 0;
	CefRect screen;
	std::string own_address, own_html; // what the app gave to be shown
	std::set<std::string> blocked; std::set<size_t> blocked_addresses; int blocked_count = 0;
	std::string downloads; bool ask_downloads = false;
	std::atomic<bool> change_told{false};
	std::atomic<int64_t> pictures{0};

	// ---- UI thread
	CefRefPtr<CefBrowser> browser;
	CefRefPtr<CefRequestContext> context;
	CefRefPtr<CefDictionaryValue> extra;
	std::set<std::string> open_names; // that pages themselves may send to
	bool over = false;
	CefRefPtr<CefRegistration> watching;
	std::vector<std::function<void()>> waiting; // for the browser to be there
	Layer view, popup;
	CefRect popup_place; bool popup_open = false;
	std::vector<Picture> wanted_pictures;
	std::map<int, std::function<void(const char *, const char *)>> results; int next_result = 100;
	bool holds = false; int holding = 0; // the last picture, until the next page has one
	void hold(int most = 0);
	void release();
	gint64 edge_at = 0; int edge_told = -2; bool edge_waits = false;
	CefBrowserSettings settings() const;
	static CefWindowInfo window();
	void create(const std::string &address);
	void with(std::function<void(CefRefPtr<CefBrowser>)>); // from any thread
	void evaluate(const std::string &code, std::function<void(const char *json, const char *problem)>, bool gesture = false);
	void devtools(const char *method, CefRefPtr<CefDictionaryValue>, std::function<void(const char *, const char *)> = nullptr);
	void redraw(bool new_frame = false);
	// The page's own scroll bars. Places are in points.
	Scroll scroll;
	gint64 bars_until = 0, sized_at = 0; bool bars_fading = false;
	std::atomic<int> bar_hover{0};  // 1: the pointer is over the upright one, 2: the other one
	void show_bars(bool longer);
	void measure();
	std::vector<Bar> bars(int width, int height, double scale);
	double bars_strength();
	void fade();
	void share_scroll();
	struct Knob { double at, length, each; }; // each: how far the page moves for one point
	static Knob knob(int n, double width, double height, const Scroll &);
	int edge_color = -1;
	int backdrop_now() const { return edge_color; }
	void look_at_edge();
	void take_pictures();
	void get_icon();
	void identify();
	void look();
	void check_lock(CefRefPtr<CefBrowser>);
	void inherit(Page &from);
	void hand_over(CefRefPtr<Page> child, int32_t where, int width, int height);

	// ---- Chromium asks
	CefRefPtr<CefRenderHandler> GetRenderHandler() override { return this; }
	CefRefPtr<CefLifeSpanHandler> GetLifeSpanHandler() override { return this; }
	CefRefPtr<CefLoadHandler> GetLoadHandler() override { return this; }
	CefRefPtr<CefDisplayHandler> GetDisplayHandler() override { return this; }
	CefRefPtr<CefRequestHandler> GetRequestHandler() override { return this; }
	CefRefPtr<CefContextMenuHandler> GetContextMenuHandler() override { return this; }
	CefRefPtr<CefJSDialogHandler> GetJSDialogHandler() override { return this; }
	CefRefPtr<CefDialogHandler> GetDialogHandler() override { return this; }
	CefRefPtr<CefDownloadHandler> GetDownloadHandler() override { return this; }
	CefRefPtr<CefPermissionHandler> GetPermissionHandler() override { return this; }
	CefRefPtr<CefFindHandler> GetFindHandler() override { return this; }
	CefRefPtr<CefKeyboardHandler> GetKeyboardHandler() override { return this; }
	CefRefPtr<CefFocusHandler> GetFocusHandler() override { return this; }
	CefRefPtr<CefResourceRequestHandler> GetResourceRequestHandler(CefRefPtr<CefBrowser>, CefRefPtr<CefFrame>, CefRefPtr<CefRequest>, bool, bool, const CefString &, bool &) override { return this; }
	bool OnProcessMessageReceived(CefRefPtr<CefBrowser>, CefRefPtr<CefFrame>, CefProcessId, CefRefPtr<CefProcessMessage>) override;
	// drawing
	void GetViewRect(CefRefPtr<CefBrowser>, CefRect &) override;
	bool GetScreenPoint(CefRefPtr<CefBrowser>, int x, int y, int &sx, int &sy) override;
	bool GetScreenInfo(CefRefPtr<CefBrowser>, CefScreenInfo &) override;
	void OnPopupShow(CefRefPtr<CefBrowser>, bool) override;
	void OnPopupSize(CefRefPtr<CefBrowser>, const CefRect &) override;
	void OnPaint(CefRefPtr<CefBrowser>, PaintElementType, const RectList &, const void *, int, int) override;
	void OnAcceleratedPaint(CefRefPtr<CefBrowser>, PaintElementType, const RectList &, const CefAcceleratedPaintInfo &) override;
	bool StartDragging(CefRefPtr<CefBrowser>, CefRefPtr<CefDragData>, DragOperationsMask, int x, int y) override;
	void UpdateDragCursor(CefRefPtr<CefBrowser>, DragOperation) override;
	void OnScrollOffsetChanged(CefRefPtr<CefBrowser>, double x, double y) override;
	void OnImeCompositionRangeChanged(CefRefPtr<CefBrowser>, const CefRange &, const RectList &) override;
	// life
	bool OnBeforePopup(CefRefPtr<CefBrowser>, CefRefPtr<CefFrame>, int, const CefString &, const CefString &, WindowOpenDisposition, bool, const CefPopupFeatures &, CefWindowInfo &, CefRefPtr<CefClient> &, CefBrowserSettings &, CefRefPtr<CefDictionaryValue> &, bool *) override;
	void OnAfterCreated(CefRefPtr<CefBrowser>) override;
	bool DoClose(CefRefPtr<CefBrowser>) override { return false; }
	void OnBeforeClose(CefRefPtr<CefBrowser>) override;
	// loading
	void OnLoadingStateChange(CefRefPtr<CefBrowser>, bool, bool, bool) override;
	void OnLoadStart(CefRefPtr<CefBrowser>, CefRefPtr<CefFrame>, TransitionType) override;
	void OnLoadEnd(CefRefPtr<CefBrowser>, CefRefPtr<CefFrame>, int) override;
	void OnLoadError(CefRefPtr<CefBrowser>, CefRefPtr<CefFrame>, ErrorCode, const CefString &, const CefString &) override;
	void OnAddressChange(CefRefPtr<CefBrowser>, CefRefPtr<CefFrame>, const CefString &) override;
	void OnTitleChange(CefRefPtr<CefBrowser>, const CefString &) override;
	void OnFaviconURLChange(CefRefPtr<CefBrowser>, const std::vector<CefString> &) override;
	void OnFullscreenModeChange(CefRefPtr<CefBrowser>, bool) override;
	bool OnTooltip(CefRefPtr<CefBrowser>, CefString &) override;
	void OnStatusMessage(CefRefPtr<CefBrowser>, const CefString &) override;
	bool OnConsoleMessage(CefRefPtr<CefBrowser>, cef_log_severity_t, const CefString &, const CefString &, int) override;
	void OnLoadingProgressChange(CefRefPtr<CefBrowser>, double) override;
	bool OnCursorChange(CefRefPtr<CefBrowser>, CefCursorHandle, cef_cursor_type_t, const CefCursorInfo &) override;
	// requests
	bool OnBeforeBrowse(CefRefPtr<CefBrowser>, CefRefPtr<CefFrame>, CefRefPtr<CefRequest>, bool, bool) override;
	bool OnOpenURLFromTab(CefRefPtr<CefBrowser>, CefRefPtr<CefFrame>, const CefString &, WindowOpenDisposition, bool) override;
	ReturnValue OnBeforeResourceLoad(CefRefPtr<CefBrowser>, CefRefPtr<CefFrame>, CefRefPtr<CefRequest>, CefRefPtr<CefCallback>) override;
	CefRefPtr<CefResourceHandler> GetResourceHandler(CefRefPtr<CefBrowser>, CefRefPtr<CefFrame>, CefRefPtr<CefRequest>) override;
	void OnProtocolExecution(CefRefPtr<CefBrowser>, CefRefPtr<CefFrame>, CefRefPtr<CefRequest>, bool &) override;
	bool GetAuthCredentials(CefRefPtr<CefBrowser>, const CefString &, bool, const CefString &, int, const CefString &, const CefString &, CefRefPtr<CefAuthCallback>) override;
	bool OnCertificateError(CefRefPtr<CefBrowser>, cef_errorcode_t, const CefString &, CefRefPtr<CefSSLInfo>, CefRefPtr<CefCallback>) override;
	bool OnRenderProcessUnresponsive(CefRefPtr<CefBrowser>, CefRefPtr<CefUnresponsiveProcessCallback>) override;
	void OnRenderProcessTerminated(CefRefPtr<CefBrowser>, TerminationStatus, int, const CefString &) override;
	// questions
	bool RunContextMenu(CefRefPtr<CefBrowser>, CefRefPtr<CefFrame>, CefRefPtr<CefContextMenuParams>, CefRefPtr<CefMenuModel>, CefRefPtr<CefRunContextMenuCallback>) override;
	bool OnJSDialog(CefRefPtr<CefBrowser>, const CefString &, JSDialogType, const CefString &, const CefString &, CefRefPtr<CefJSDialogCallback>, bool &) override;
	bool OnBeforeUnloadDialog(CefRefPtr<CefBrowser>, const CefString &, bool, CefRefPtr<CefJSDialogCallback>) override;
	bool OnFileDialog(CefRefPtr<CefBrowser>, FileDialogMode, const CefString &, const CefString &, const std::vector<CefString> &, const std::vector<CefString> &, const std::vector<CefString> &, CefRefPtr<CefFileDialogCallback>) override;
	bool OnBeforeDownload(CefRefPtr<CefBrowser>, CefRefPtr<CefDownloadItem>, const CefString &, CefRefPtr<CefBeforeDownloadCallback>) override;
	void OnDownloadUpdated(CefRefPtr<CefBrowser>, CefRefPtr<CefDownloadItem>, CefRefPtr<CefDownloadItemCallback>) override;
	bool OnRequestMediaAccessPermission(CefRefPtr<CefBrowser>, CefRefPtr<CefFrame>, const CefString &, uint32_t, CefRefPtr<CefMediaAccessCallback>) override;
	bool OnShowPermissionPrompt(CefRefPtr<CefBrowser>, uint64_t, const CefString &, uint32_t, CefRefPtr<CefPermissionPromptCallback>) override;
	void OnFindResult(CefRefPtr<CefBrowser>, int, int, const CefRect &, int, bool) override;
	bool OnKeyEvent(CefRefPtr<CefBrowser>, const CefKeyEvent &, CefEventHandle) override;
	bool OnSetFocus(CefRefPtr<CefBrowser>, FocusSource) override;
	void OnDevToolsMethodResult(CefRefPtr<CefBrowser>, int, bool, const void *, size_t) override;
	IMPLEMENT_REFCOUNTING(Page);
};
struct pw_answer { std::function<void(bool, const char *, const char *)> give; };
pw_answer *answer(std::function<void(bool, const char *, const char *)>);

// The clipboard. Chromium's own stays inside, because only the window with the keyboard may offer something to others.
bool paste_files(CefRefPtr<Page>);
void clipboard_to_pages(std::function<void()> then); // main thread; then runs when pages can paste what others copied
void clipboard_from_pages();                        // any thread: a page has copied something
void clipboard_stop();
