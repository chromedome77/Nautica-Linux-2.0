// Starting and ending, places for cookies, identities, what is blocked, the clipboard, and the functions for the app.
#include "page.h"
#include "../../sdk/C/userfiles.h"
#include "include/cef_version_info.h"
#include "include/wrapper/cef_stream_resource_handler.h"
#include <cmath>
#include <dlfcn.h>
#include <fcntl.h>
#include <signal.h>
#include <gdk-pixbuf/gdk-pixbuf.h>
#include <sys/mman.h>
#include <unistd.h>
#include <unordered_map>
#define API extern "C" __attribute__((visibility("default")))

Shared *shared;
bool dark_look, dark_start;
static bool started, quiet;
static std::string root_folder, languages, shared_file;
static bool root_is_ours; // nothing is kept
static std::string agents[8];
using Blocked = std::unordered_map<std::string, std::vector<std::string>>; // beginnings of paths, "" for all
static std::shared_ptr<Blocked> blocked_hosts;
static std::mutex setup_lock;
struct pw_space { CefRefPtr<CefRequestContext> context; };
static std::set<pw_page *> pages;

// ---- start and end -----------------------------------------------------------------------------------------------------

/// Chromium's own switch from http to https ends in an error where there is no https, because it can't show its question. The app decides about it.
static void plain(CefRefPtr<CefRequestContext> context) {
	for (const char *name : {"https_upgrades.policy.upgrades_enabled", "https_only_mode_enabled", "https_first_balanced_mode_enabled", "https_first_mode_incognito_enabled"}) {
		auto no = CefValue::Create();
		no->SetBool(false);
		CefString why;
		if (context->CanSetPreference(name) && !context->SetPreference(name, no, why))
			g_printerr("PacificWeb: %s: %s\n", name, why.ToString().c_str());
		if (getenv("PACIFICWEB_CONSOLE"))
			g_printerr("PacificWeb: %s can be set: %d\n", name, context->CanSetPreference(name));
	}
}
struct Plain : public CefRequestContextHandler {
	void OnRequestContextInitialized(CefRefPtr<CefRequestContext> context) override { plain(context); }
	IMPLEMENT_REFCOUNTING(Plain);
};

class App : public CefApp, public CefBrowserProcessHandler {
	void OnContextInitialized() override { plain(CefRequestContext::GetGlobalContext()); }
	CefRefPtr<CefBrowserProcessHandler> GetBrowserProcessHandler() override { return this; }
	void OnBeforeCommandLineProcessing(const CefString &kind, CefRefPtr<CefCommandLine> c) override {
		if (!kind.empty())
			return;
		c->AppendSwitchWithValue("ozone-platform", "wayland");
		if (quiet)
			c->AppendSwitchWithValue("password-store", "basic");
		else if (!c->HasSwitch("password-store"))
			c->AppendSwitchWithValue("password-store", "gnome-libsecret");
		c->AppendSwitch("enable-smooth-scrolling");
		c->AppendSwitch("disable-chrome-login-prompt"); // the app asks for names and passwords
		if (dark_start)
			c->AppendSwitch("force-dark-mode"); // for what pages are told and for their own fields. It changes no colours
		c->AppendSwitchWithValue("disable-features", "UserAgentClientHint,ClientHintsFormFactors,MediaRouter,DialMediaRouteProvider,GlobalMediaControls,HardwareMediaKeyHandling,AutofillServerCommunication");
		c->AppendSwitchWithValue("enable-features", "OverlayScrollbar,AcceleratedVideoDecodeLinuxGL,VaapiOnNvidiaGPUs,ClipboardChangeEvent");
		c->AppendSwitchWithValue("enable-blink-features", "ClipboardChangeEvent");
		g_auto(GStrv) more = g_strsplit(g_getenv("PACIFICWEB_SWITCHES") ? g_getenv("PACIFICWEB_SWITCHES") : "", " ", 0);
		for (char **s = more; *s; s++)
			if (**s) {
				g_auto(GStrv) pair = g_strsplit(*s, "=", 2);
				pair[1] ? c->AppendSwitchWithValue(pair[0], pair[1]) : c->AppendSwitch(pair[0]);
			}
	}
	bool OnAlreadyRunningAppRelaunch(CefRefPtr<CefCommandLine>, const CefString &) override { return true; }
	IMPLEMENT_REFCOUNTING(App);
};
/// Only a folder that this file made itself.
static void clear_folder(const std::string &folder) {
	g_autoptr(GDir) d = g_dir_open(folder.c_str(), 0, nullptr);
	while (const char *name = d ? g_dir_read_name(d) : nullptr) {
		std::string path = folder + "/" + name;
		if (g_file_test(path.c_str(), G_FILE_TEST_IS_DIR) && !g_file_test(path.c_str(), G_FILE_TEST_IS_SYMLINK))
			clear_folder(path);
		else
			unlink(path.c_str());
	}
	rmdir(folder.c_str());
}
API bool pw_start(const pw_options *given) {
	if (started)
		return true;
	pw_options o = {};
	if (given)
		memcpy(&o, given, MIN(given->size, sizeof o));
	if (!gtk_init_check(nullptr, nullptr) || !draw_start()) {
		g_printerr("PacificWeb: pages need a Wayland desktop and a graphics card\n");
		return false;
	}
	// For the engine's other processes, which open it before they lock themselves in. They may not look into this process.
	if (GDir *all = g_dir_open(g_get_user_runtime_dir(), 0, nullptr)) { // of programs that ended badly
		while (const char *name = g_dir_read_name(all))
			if (g_str_has_prefix(name, "pacificweb-") && atoi(name + 11) > 0 && kill(atoi(name + 11), 0) < 0 && errno == ESRCH) {
				g_autofree char *left = g_build_filename(g_get_user_runtime_dir(), name, nullptr);
				unlink(left);
			}
		g_dir_close(all);
	}
	g_autofree char *named = g_strdup_printf("%s/pacificweb-%d", g_get_user_runtime_dir(), getpid());
	unlink(named);
	int memory = open(named, O_RDWR | O_CREAT | O_EXCL | O_CLOEXEC, 0600);
	if (memory < 0 || ftruncate(memory, sizeof(Shared)) < 0)
		return false;
	shared = (Shared *)mmap(nullptr, sizeof(Shared), PROT_READ | PROT_WRITE, MAP_SHARED, memory, 0);
	close(memory);
	if (shared == MAP_FAILED)
		return false;
	shared_file = named;
	atexit([] { unlink(shared_file.c_str()); });
	g_setenv("PACIFICWEB_SHARED", named, TRUE);

	shared->bars = 1;
	dark_start = dark_look;
	quiet = o.quiet_keyring;
	if (o.agent)
		agents[0] = o.agent;
	root_is_ours = !o.folder;
	if (o.folder)
		root_folder = o.folder;
	else {
		g_autofree char *base = g_build_filename(g_get_user_cache_dir(), "pacific-web", nullptr);
		g_mkdir_with_parents(base, 0700);
		g_autofree char *own = g_strdup_printf("%s/%d-%" G_GINT64_FORMAT, base, getpid(), g_get_real_time());
		root_folder = own;
	}
	g_mkdir_with_parents(root_folder.c_str(), 0700);

	Dl_info here;
	std::string helper = o.helper ? o.helper : "", folder = o.engine ? o.engine : "";
	if (helper.empty() && dladdr((void *)pw_start, &here)) {
		g_autofree char *dir = g_path_get_dirname(here.dli_fname);
		helper = std::string(dir) + "/pacificweb-helper";
	}
	if (folder.empty()) {
		Dl_info at;
		if (dladdr(dlsym(RTLD_DEFAULT, "cef_initialize"), &at)) {
			g_autofree char *real = realpath(at.dli_fname, nullptr), *dir = g_path_get_dirname(real ? real : at.dli_fname);
			folder = dir;
		}
	}
	if (o.languages)
		languages = o.languages;
	else {
		std::set<std::string> had;
		for (const char *const *l = g_get_language_names(); *l; l++) {
			std::string one = *l;
			if (one == "C" || one.find('.') != std::string::npos || one.find('@') != std::string::npos)
				continue;
			std::replace(one.begin(), one.end(), '_', '-');
			if (had.insert(one).second)
				languages += (languages.empty() ? "" : ",") + one;
		}
		if (languages.empty())
			languages = "en-US,en";
	}

	CefSettings s;
	s.windowless_rendering_enabled = true, s.multi_threaded_message_loop = true, s.command_line_args_disabled = true;
	s.disable_signal_handlers = true, s.persist_session_cookies = true;
	s.log_severity = g_getenv("PACIFICWEB_LOG") ? LOGSEVERITY_INFO : LOGSEVERITY_ERROR;
	s.background_color = 0xffffffff;
	CefString(&s.browser_subprocess_path) = helper;
	CefString(&s.resources_dir_path) = folder, CefString(&s.locales_dir_path) = folder + "/locales";
	CefString(&s.root_cache_path) = root_folder;
	if (!root_is_ours)
		CefString(&s.cache_path) = root_folder + "/Default";
	CefString(&s.log_file) = root_folder + "/engine.log";
	if (!agents[0].empty())
		CefString(&s.user_agent) = agents[0];
	CefString(&s.accept_language_list) = languages;
	char name[] = "PacificWeb", *words[] = {name, nullptr};
	CefMainArgs args(1, words);
	if (!CefInitialize(args, s, new App, nullptr)) {
		g_printerr("PacificWeb: Chromium didn't start (%d)\n", CefGetExitCode());
		return false;
	}
	started = true;
	return true;
}
API void pw_stop(void) {
	if (!started)
		return;
	started = false;
	for (pw_page *p : std::set<pw_page *>(pages))
		pw_page_free(p);
	clipboard_stop();
	// They end on Chromium's own thread, and tell the main one. Files are written in the same time.
	for (gint64 until = g_get_monotonic_time() + 4 * G_USEC_PER_SEC; pages_alive() && g_get_monotonic_time() < until;) {
		while (g_main_context_iteration(nullptr, FALSE)) {}
		g_usleep(2000);
	}
	if (pages_alive()) {
		g_printerr("PacificWeb: %d pages didn't end\n", pages_alive().load());
		return;
	}
	CefShutdown();
	if (root_is_ours)
		clear_folder(root_folder);
}
API const char *pw_engine(void) {
	static char text[64];
	if (!*text)
		g_snprintf(text, sizeof text, "Chromium %d.%d.%d.%d", cef_version_info(4), cef_version_info(5), cef_version_info(6), cef_version_info(7));
	return text;
}
API void pw_dark(bool dark) {
	if (dark_look == dark)
		return;
	dark_look = dark;
	if (!started)
		return;
	for (pw_page *p : pages) {
		CefRefPtr<Page> page = p->page;
		on_ui([page] { page->look(); });
		gtk_widget_queue_draw(page->widget);
	}
}

// ---- places for cookies ------------------------------------------------------------------------------------------------------

API pw_space *pw_space_new(const char *folder) {
	CefRequestContextSettings s;
	s.persist_session_cookies = folder != nullptr;
	if (folder)
		CefString(&s.cache_path) = root_folder + "/" + folder;
	CefString(&s.accept_language_list) = languages;
	auto *space = new pw_space{CefRequestContext::CreateContext(s, new Plain)};
	return space;
}
API void pw_space_free(pw_space *space) {
	delete space;
}
class Gone : public CefDeleteCookiesCallback, public CefCompletionCallback {
public:
	explicit Gone(std::function<void()> f) : f(std::move(f)) {}
	void OnComplete(int) override { finish(); }
	void OnComplete() override { finish(); }
private:
	void finish() {
		if (f)
			on_main(f);
		f = nullptr;
	}
	std::function<void()> f;
	IMPLEMENT_REFCOUNTING(Gone);
};
class SiteCookies : public CefCookieVisitor {
public:
	SiteCookies(std::string site, std::function<void()> f) : site(std::move(site)), f(std::move(f)) {}
	~SiteCookies() override { on_main(f); }
	bool Visit(const CefCookie &c, int, int, bool &drop) override {
		std::string domain = utf8(CefString(&c.domain));
		if (!domain.empty() && domain[0] == '.')
			domain.erase(0, 1);
		drop = domain == site || (domain.size() > site.size() && domain.compare(domain.size() - site.size() - 1, std::string::npos, "." + site) == 0);
		return true;
	}
private:
	std::string site;
	std::function<void()> f;
	IMPLEMENT_REFCOUNTING(SiteCookies);
};
API void pw_space_clear(pw_space *space, uint32_t what, const char *site, void (*done)(void *), void *data) {
	auto context = space ? space->context : CefRequestContext::GetGlobalContext();
	auto left = std::make_shared<int>(1);
	auto one = [left, done, data] {
		if (!--*left && done)
			done(data);
	};
	if (what & PW_COOKIES) {
		++*left;
		auto cookies = context->GetCookieManager(nullptr);
		if (site && *site)
			cookies->VisitAllCookies(new SiteCookies(site, one));
		else
			cookies->DeleteCookies("", "", new Gone(one));
	}
	if (what & PW_CACHE && !(site && *site)) {
		++*left;
		context->ClearHttpCache(new Gone(one));
	}
	if (what & PW_STORAGE) { // only a page can ask for it
		for (pw_page *p : pages)
			if (p->page->context == context || (!p->page->context && !space)) {
				++*left;
				CefRefPtr<Page> page = p->page;
				std::string origin = site && *site ? std::string("https://") + site : "*";
				on_ui([page, origin, one] {
					auto d = CefDictionaryValue::Create();
					d->SetString("origin", origin), d->SetString("storageTypes", "local_storage,indexeddb,service_workers,cache_storage,websql,file_systems,shared_storage");
					page->devtools("Storage.clearDataForOrigin", d, [one](const char *, const char *) { on_main(one); });
				});
				break;
			}
	}
	on_main(one);
}

// ---- identities and what is blocked ---------------------------------------------------------------------------------------------

API void pw_identity(int32_t number, const char *agent, const char *script) {
	if (number < 0 || number > 7)
		return;
	{
		std::lock_guard<std::mutex> hold(setup_lock);
		agents[number] = agent ? agent : "";
	}
	if (!shared || !script)
		return;
	auto &place = shared->scripts[number];
	size_t length = strlen(script);
	if (length >= sizeof place.script) {
		g_printerr("PacificWeb: the script of identity %d is too long\n", number);
		return;
	}
	place.length = 0;
	memcpy(place.script, script, length + 1);
	place.length = (uint32_t)length;
}
std::string agent_of(int identity) {
	std::lock_guard<std::mutex> hold(setup_lock);
	return agents[identity];
}
API void pw_block(const char *hosts) {
	auto all = std::make_shared<Blocked>();
	g_auto(GStrv) lines = g_strsplit(hosts ? hosts : "", "\n", 0);
	for (char **l = lines; *l; l++)
		if (*g_strstrip(*l) && **l != '#') {
			std::string one = *l;
			size_t slash = one.find('/');
			auto &paths = (*all)[one.substr(0, slash)];
			paths.push_back(slash == std::string::npos ? "" : one.substr(slash));
		}
	std::lock_guard<std::mutex> hold(setup_lock);
	blocked_hosts = all->empty() ? nullptr : all;
}
std::string blocked_host(const std::string &host, const std::string &path) {
	std::shared_ptr<Blocked> all;
	{
		std::lock_guard<std::mutex> hold(setup_lock);
		all = blocked_hosts;
	}
	if (!all)
		return "";
	for (size_t at = 0; at != std::string::npos && at < host.size();) {
		std::string part = host.substr(at);
		auto found = all->find(part);
		if (found != all->end())
			for (auto &begin : found->second)
				if (!path.compare(0, begin.size(), begin))
					return part;
		at = host.find('.', at);
		if (at != std::string::npos)
			at++;
	}
	return "";
}

// ---- the clipboard ---------------------------------------------------------------------------------------------------------------

static const char *const NOTES = "<!doctype html><meta charset=utf-8><title>Clipboard</title><div id=t contenteditable></div><script>"
	"let own=0,give={},take;const b64=async f=>{const a=new Uint8Array(await f.arrayBuffer());let s='';for(let i=0;i<a.length;i+=32768)s+=String.fromCharCode(...a.subarray(i,i+32768));return btoa(s)};"
	"addEventListener('paste',async e=>{e.preventDefault();const d=e.clipboardData,f=[...d.files].find(f=>f.type=='image/png');const o={text:d.getData('text/plain'),html:d.getData('text/html')};if(f)o.png=await b64(f);take&&take(o)});"
	"addEventListener('copy',e=>{e.preventDefault();for(const k in give)e.clipboardData.setData(k,give[k])});"
	"window.put=o=>{give=o;own=performance.now();return document.execCommand('copy')};"
	"window.putPicture=async(p,html)=>{own=performance.now();const b=await (await fetch('data:image/png;base64,'+p)).blob(),o={'image/png':b};if(html)o['text/html']=new Blob([html],{type:'text/html'});await navigator.clipboard.write([new ClipboardItem(o)]);own=performance.now();return true};"
	"window.get=()=>new Promise(r=>{take=r;t.focus();document.execCommand('paste')||r({})});"
	"try{navigator.clipboard.addEventListener('clipboardchange',()=>{if(performance.now()-own>400)console.log('copied')})}catch{}</script>";

/// A page that nobody sees. It is the only way to Chromium's clipboard, which other programs can't see and which doesn't see theirs.
class Notes : public Page {
public:
	bool OnConsoleMessage(CefRefPtr<CefBrowser>, cef_log_severity_t, const CefString &text, const CefString &, int) override {
		if (utf8(text) == "copied")
			clipboard_from_pages();
		return true;
	}
	void OnAcceleratedPaint(CefRefPtr<CefBrowser>, PaintElementType, const RectList &, const CefAcceleratedPaintInfo &) override {}
	void OnPaint(CefRefPtr<CefBrowser>, PaintElementType, const RectList &, const void *, int, int) override {}
	void OnLoadEnd(CefRefPtr<CefBrowser> b, CefRefPtr<CefFrame>, int) override {
		b->GetHost()->SetFocus(true);
		ready = true;
		for (auto &f : after)
			f();
		after.clear();
	}
	void when(std::function<void()> f) { ready ? f() : after.push_back(std::move(f)); } // UI thread
private:
	bool ready = false;
	std::vector<std::function<void()>> after;
};
static CefRefPtr<Notes> notes;
static GtkClipboard *board;
static bool stale = true, from_us, picture_stale;
static std::string last_text, last_html;
static std::string *board_text, *board_html, *board_png;

static Notes *clip() {
	if (notes)
		return notes.get();
	notes = new Notes;
	notes->own_address = "https://clipboard.pacific.invalid/", notes->own_html = NOTES;
	notes->width = notes->height = 8, notes->rate = 1, notes->visible = true, notes->focused = true;
	CefRequestContextSettings s;
	notes->context = CefRequestContext::CreateContext(s, nullptr);
	CefRefPtr<Notes> n = notes;
	on_ui([n] {
		CefBrowserSettings s = n->settings();
		s.javascript_access_clipboard = STATE_ENABLED, s.javascript_dom_paste = STATE_ENABLED;
		n->context->SetContentSetting("https://clipboard.pacific.invalid/", "https://clipboard.pacific.invalid/", CEF_CONTENT_SETTING_TYPE_CLIPBOARD_READ_WRITE, CEF_CONTENT_SETTING_VALUE_ALLOW);
		CefWindowInfo i;
		i.SetAsWindowless(0), i.runtime_style = CEF_RUNTIME_STYLE_ALLOY;
		CefBrowserHost::CreateBrowser(i, n, n->own_address, s, nullptr, n->context);
	});
	return notes.get();
}
static std::string quoted(const std::string &text) {
	auto v = CefValue::Create();
	v->SetString(text);
	std::string s = utf8(CefWriteJSON(v, JSON_WRITER_DEFAULT));
	return s.empty() ? "\"\"" : s;
}
static void board_changed(GtkClipboard *, GdkEvent *, gpointer) {
	if (from_us)
		return;
	stale = picture_stale = true;
	for (pw_page *p : pages)
		if (p->page->widget && gtk_widget_has_focus(p->page->widget)) {
			clipboard_to_pages(nullptr);
			break;
		}
}
static void board_start() {
	if (board)
		return;
	board = gtk_clipboard_get(GDK_SELECTION_CLIPBOARD);
	g_signal_connect(board, "owner-change", G_CALLBACK(board_changed), nullptr);
}
void clipboard_to_pages(std::function<void()> then) {
	board_start();
	clip();
	if (!stale || from_us) {
		if (then)
			then();
		return;
	}
	stale = false;
	auto *next = new std::function<void()>(std::move(then));
	gtk_clipboard_request_contents(board, gdk_atom_intern_static_string("text/html"), [](GtkClipboard *c, GtkSelectionData *d, gpointer p) {
		const guchar *raw = gtk_selection_data_get_data(d);
		int length = gtk_selection_data_get_length(d);
		auto *html = new std::string(raw && length > 0 ? std::string((const char *)raw, (size_t)length) : "");
		if (html->size() > 1 && ((guchar)(*html)[0] == 0xff || (guchar)(*html)[0] == 0xfe)) { // some write it so
			g_autofree char *plain = g_convert(html->data(), (gssize)html->size(), "UTF-8", "UTF-16", nullptr, nullptr, nullptr);
			*html = plain ? plain : "";
		}
		auto *both = new std::pair<std::function<void()> *, std::string *>((std::function<void()> *)p, html);
		gtk_clipboard_request_text(c, [](GtkClipboard *, const char *text, gpointer p) {
			auto *both = (std::pair<std::function<void()> *, std::string *> *)p;
			std::string words = text ? text : "", html = *both->second;
			std::function<void()> then = *both->first;
			delete both->first, delete both->second, delete both;
			CefRefPtr<Notes> n = clip();
			if (words.empty() && html.empty()) { // a picture, perhaps. It is only fetched when somebody pastes it
				if (then)
					then();
				return;
			}
			last_text = words, last_html = html;
			std::string code = "put({'text/plain':" + quoted(words) + (html.empty() ? "" : ",'text/html':" + quoted(html)) + "})";
			on_ui([n, code, then] {
				n->when([n, code, then] {
					n->evaluate(code, [then](const char *, const char *) {
						if (then)
							on_main(then);
					}, true);
				});
			});
		}, both);
	}, next);
}
// CEF's windowless clipboard only mirrors text and images. On explicit Paste, let
// Chromium construct real File objects on a detached input, in a separate world.
// No path or file contents go into page scripts or the shared Notes clipboard.
static CefRefPtr<CefDictionaryValue> reply_dict(const char *json) {
	auto v = json ? CefParseJSON(json, JSON_PARSER_RFC) : nullptr;
	return v && v->GetType() == VTYPE_DICTIONARY ? v->GetDictionary() : nullptr;
}
static void paste_into(CefRefPtr<Page> page, CefRefPtr<CefListValue> paths, int context) {
	auto d = CefDictionaryValue::Create();
	d->SetInt("contextId", context);
	d->SetString("expression", "document.hasFocus() && Object.assign(document.createElement('input'),{type:'file',multiple:true})");
	page->devtools("Runtime.evaluate", d, [page, paths](auto json, auto) {
		auto r = reply_dict(json);
		auto input = r ? r->GetDictionary("result") : nullptr;
		if (!input || !input->HasKey("objectId") || r->HasKey("exceptionDetails"))
			return;
		auto id = input->GetString("objectId");
		auto set = CefDictionaryValue::Create();
		set->SetString("objectId", id), set->SetList("files", paths);
		page->devtools("DOM.setFileInputFiles", set, [page, id](auto result, auto) {
			if (result) {
				auto call = CefDictionaryValue::Create();
				call->SetString("objectId", id);
				call->SetString("functionDeclaration", R"(function(){
					if (!document.hasFocus() || !this.files.length) return;
					const files = new DataTransfer();
					for (const f of this.files) files.items.add(f);
					const target = document.activeElement || document.body;
					target.dispatchEvent(new ClipboardEvent('paste', {clipboardData:files, bubbles:true, cancelable:true, composed:true}));
				})");
				page->devtools("Runtime.callFunctionOn", call);
			}
			auto release = CefDictionaryValue::Create();
			release->SetString("objectId", id);
			page->devtools("Runtime.releaseObject", release);
		});
	});
}
bool paste_files(CefRefPtr<Page> page) {
	board_start();
	if (from_us || !gtk_clipboard_wait_is_uris_available(board))
		return false;
	g_auto(GStrv) uris = gtk_clipboard_wait_for_uris(board);
	if (!uris || !*uris)
		return false;
	auto paths = CefListValue::Create();
	for (char **u = uris; *u; u++) {
		g_autofree char *host = nullptr;
		g_autofree char *path = g_filename_from_uri(*u, &host, nullptr);
		if (!path || (host && *host && g_ascii_strcasecmp(host, "localhost")) || !panel_file(path, false, false) || paths->GetSize() >= 500)
			return false;
		paths->SetString(paths->GetSize(), path);
	}
	page->with([page, paths](auto browser) {
		auto frame = browser->GetFocusedFrame();
		if (!frame || !frame->IsMain())
			return;
		auto address = frame->GetURL();
		page->devtools("Page.getFrameTree", nullptr, [page, paths, frame, address](auto json, auto) {
			auto r = reply_dict(json);
			auto tree = r ? r->GetDictionary("frameTree") : nullptr;
			auto main = tree ? tree->GetDictionary("frame") : nullptr;
			if (!main || !frame->IsValid() || !frame->IsFocused() || frame->GetURL() != address)
				return;
			auto d = CefDictionaryValue::Create();
			d->SetString("frameId", main->GetString("id")), d->SetString("worldName", "Pacific Paste");
			page->devtools("Page.createIsolatedWorld", d, [page, paths, frame, address](auto json, auto) {
				auto world = reply_dict(json);
				if (world && frame->IsValid() && frame->IsFocused() && frame->GetURL() == address)
					paste_into(page, paths, world->GetInt("executionContextId"));
			});
		});
	});
	return true;
}

/// Before a page pastes, also with a picture.
static void clipboard_for_paste(std::function<void()> then) {
	board_start();
	if (from_us || !picture_stale || !gtk_clipboard_wait_is_image_available(board)) {
		clipboard_to_pages(then);
		return;
	}
	picture_stale = false, stale = false;
	auto *next = new std::function<void()>(std::move(then));
	gtk_clipboard_request_image(board, [](GtkClipboard *, GdkPixbuf *picture, gpointer p) {
		auto *next = (std::function<void()> *)p;
		std::function<void()> then = *next;
		delete next;
		g_autofree char *png = nullptr;
		gsize length = 0;
		if (!picture || !gdk_pixbuf_save_to_buffer(picture, &png, &length, "png", nullptr, "compression", "1", nullptr)) {
			if (then)
				then();
			return;
		}
		g_autofree char *text = g_base64_encode((const guchar *)png, length);
		std::string code = std::string("putPicture('") + text + "')";
		CefRefPtr<Notes> n = clip();
		on_ui([n, code, then] {
			n->when([n, code, then] {
				n->evaluate(code, [then](const char *, const char *) {
					if (then)
						on_main(then);
				}, true);
			});
		});
	}, next);
}
void clipboard_from_pages() {
	on_ui([] {
		CefRefPtr<Notes> n = notes;
		if (!n)
			return;
		n->when([n] {
			n->evaluate("get()", [](const char *json, const char *) {
				auto v = json ? CefParseJSON(json, JSON_PARSER_RFC) : nullptr;
				auto d = v && v->GetType() == VTYPE_DICTIONARY ? v->GetDictionary() : nullptr;
				if (!d)
					return;
				std::string text = utf8(d->GetString("text")), html = utf8(d->GetString("html")), png64 = utf8(d->GetString("png"));
				on_main([=] {
					std::string png;
					if (!png64.empty()) {
						gsize length = 0;
						g_autofree guchar *raw = g_base64_decode(png64.c_str(), &length);
						png.assign((const char *)raw, length);
					}
					if (text.empty() && html.empty() && png.empty())
						return;
					board_start();
					delete board_text, delete board_html, delete board_png;
					board_text = new std::string(text), board_html = new std::string(html), board_png = new std::string(png);
					GtkTargetList *list = gtk_target_list_new(nullptr, 0);
					if (!text.empty())
						gtk_target_list_add_text_targets(list, 1);
					if (!html.empty())
						gtk_target_list_add(list, gdk_atom_intern_static_string("text/html"), 0, 2);
					if (!png.empty())
						gtk_target_list_add(list, gdk_atom_intern_static_string("image/png"), 0, 3);
					int count = 0;
					GtkTargetEntry *entries = gtk_target_table_new_from_list(list, &count);
					from_us = true;
					gtk_clipboard_set_with_data(board, entries, (guint)count, [](GtkClipboard *, GtkSelectionData *to, guint what, gpointer) {
						if (what == 1)
							gtk_selection_data_set_text(to, board_text->c_str(), (int)board_text->size());
						else {
							const std::string &s = what == 2 ? *board_html : *board_png;
							gtk_selection_data_set(to, gtk_selection_data_get_target(to), 8, (const guchar *)s.data(), (int)s.size());
						}
					}, [](GtkClipboard *, gpointer) { from_us = false, stale = picture_stale = true; }, nullptr);
					gtk_clipboard_set_can_store(board, nullptr, 0);
					gtk_target_table_free(entries, count);
					gtk_target_list_unref(list);
				});
			}, true);
		});
	});
}
void clipboard_stop() {
	if (!notes)
		return;
	CefRefPtr<Notes> n = notes;
	notes = nullptr;
	on_ui([n] {
		n->over = true;
		if (n->browser)
			n->browser->GetHost()->CloseBrowser(true);
	});
	if (board)
		gtk_clipboard_store(board);
}

// ---- pages -------------------------------------------------------------------------------------------------------------------------

static void listen(Page *page, const pw_events *events, void *owner) {
	page->on = {};
	if (events)
		memcpy(&page->on, events, MIN(events->size, sizeof page->on));
	page->owner = owner, page->taken = true;
}
API pw_page *pw_page_new(const pw_page_options *given, const pw_events *events, void *owner) {
	if (!started && !pw_start(nullptr))
		return nullptr;
	pw_page_options o = {};
	if (given)
		memcpy(&o, given, MIN(given->size, sizeof o));
	CefRefPtr<Page> page = new Page;
	page->held = page;
	if (o.space)
		page->context = o.space->context;
	page->identity = CLAMP(o.identity, 0, 7);
	page->zoom = o.zoom > 0 ? o.zoom : 1;
	if (o.downloads)
		page->downloads = o.downloads;
	page->ask_downloads = o.ask_downloads;
	if (o.messages) {
		g_auto(GStrv) names = g_strsplit(o.messages, "\n", 0);
		for (char **n = names; *n; n++)
			if (**n)
				page->open_names.insert(*n);
	}
	page->extra = CefDictionaryValue::Create();
	auto scripts = CefListValue::Create();
	for (int64_t n = 0; n < o.script_count; n++)
		scripts->SetString((size_t)n, o.scripts[n]);
	page->extra->SetList("scripts", scripts);
	page->extra->SetBool("post", !page->open_names.empty());
	if (GdkMonitor *m = gdk_display_get_primary_monitor(gdk_display_get_default()) ?: gdk_display_get_monitor(gdk_display_get_default(), 0)) {
		GdkRectangle r;
		gdk_monitor_get_geometry(m, &r);
		page->screen = CefRect(0, 0, r.width, r.height), page->scale = gdk_monitor_get_scale_factor(m), page->rate = MAX(30, (int)lround(gdk_monitor_get_refresh_rate(m) / 1000.));
	}
	listen(page.get(), events, owner);
	page->make_widget();
	pages.insert(&page->self);
	page->create(o.address ? o.address : "");
	return &page->self;
}
API void pw_page_take(pw_page *p, const pw_events *events, void *owner) {
	listen(p->page, events, owner);
	pages.insert(p);
	p->page->changed();
}
API void pw_page_free(pw_page *p) {
	CefRefPtr<Page> page = p->page;
	if (page->freed)
		return;
	page->freed = true;
	pages.erase(p);
	page->drop_widget();
	on_ui([page] {
		page->over = true;
		if (page->browser)
			page->browser->GetHost()->CloseBrowser(true);
	});
	page->held = nullptr;
}
API void pw_page_close(pw_page *p) {
	p->page->with([](auto b) { b->GetHost()->CloseBrowser(false); });
}
API void *pw_page_widget(pw_page *p) { return p->page->widget; }
API void pw_page_load(pw_page *p, const char *address) {
	if (!pw_can_navigate(address))
		return;
	std::string to = address;
	p->page->with([to](auto b) { b->GetMainFrame()->LoadURL(to); });
}
API void pw_page_html(pw_page *p, const char *html, const char *address) {
	std::string to = address && *address ? address : "https://page.pacific.invalid/";
	{
		std::lock_guard<std::mutex> hold(p->page->lock);
		p->page->own_address = to, p->page->own_html = html;
	}
	p->page->with([to](auto b) { b->GetMainFrame()->LoadURL(to); });
}
API void pw_page_do(pw_page *p, const char *what) {
	std::string w = what;
	Page *page = p->page;
	if (w == "focus") {
		gtk_widget_grab_focus(page->widget);
		return;
	}
	auto act = [w, page = CefRefPtr<Page>(page)] {
		page->with([w](CefRefPtr<CefBrowser> b) {
			auto frame = b->GetFocusedFrame() ? b->GetFocusedFrame() : b->GetMainFrame();
			if (w == "reload") b->Reload();
			else if (w == "reload all") b->ReloadIgnoreCache();
			else if (w == "stop") b->StopLoad();
			else if (w == "back") b->GoBack();
			else if (w == "forward") b->GoForward();
			else if (w == "undo") frame->Undo();
			else if (w == "redo") frame->Redo();
			else if (w == "cut") frame->Cut();
			else if (w == "copy") frame->Copy();
			else if (w == "paste") frame->Paste();
			else if (w == "paste plain") frame->PasteAndMatchStyle();
			else if (w == "select all") frame->SelectAll();
			else if (w == "delete") frame->Delete();
			else if (w == "unfocus") b->GetHost()->SetFocus(false);
			else if (w == "leave full screen") b->GetHost()->ExitFullscreen(true);
			else g_printerr("PacificWeb: a page can't \"%s\"\n", w.c_str());
		});
	};
	if (w == "paste" && paste_files(page))
		return;
	if (w == "copy" || w == "cut")
		clip(), act();
	else if (w == "paste" || w == "paste plain")
		clipboard_for_paste(act);
	else
		act();
}
API void pw_page_go(pw_page *p, int32_t steps) {
	if (steps == -1 || steps == 1) {
		p->page->with([steps](auto b) { steps < 0 ? b->GoBack() : b->GoForward(); });
		return;
	}
	CefRefPtr<Page> page = p->page;
	page->with([page, steps](auto) {
		page->devtools("Page.getNavigationHistory", nullptr, [page, steps](const char *json, const char *) {
			auto v = json ? CefParseJSON(json, JSON_PARSER_RFC) : nullptr;
			auto d = v ? v->GetDictionary() : nullptr;
			if (!d)
				return;
			int to = d->GetInt("currentIndex") + steps;
			auto all = d->GetList("entries");
			if (to < 0 || to >= (int)all->GetSize())
				return;
			auto go = CefDictionaryValue::Create();
			go->SetInt("entryId", all->GetDictionary((size_t)to)->GetInt("id"));
			page->devtools("Page.navigateToHistoryEntry", go);
		});
	});
}
class Entries : public CefNavigationEntryVisitor {
public:
	bool Visit(CefRefPtr<CefNavigationEntry> e, bool, int index, int) override {
		std::string title = utf8(e->GetTitle());
		std::replace(title.begin(), title.end(), '\n', ' '), std::replace(title.begin(), title.end(), '\t', ' ');
		rows.push_back({index, title, utf8(e->GetDisplayURL())});
		return true;
	}
	struct Row { int index; std::string title, address; };
	std::vector<Row> rows;
	IMPLEMENT_REFCOUNTING(Entries);
};
API char *pw_page_text(pw_page *p, const char *what) {
	Page *page = p->page;
	std::string w = what;
	if (w == "history") { // with a line for the page that is shown, which begins with *
		auto all = std::make_shared<std::pair<std::string, GAsyncQueue *>>("", g_async_queue_new());
		CefRefPtr<Page> me = page;
		on_ui([me, all] {
			if (me->browser) {
				CefRefPtr<Entries> e = new Entries;
				me->browser->GetHost()->GetNavigationEntries(e, false);
				CefRefPtr<Entries> now = new Entries;
				me->browser->GetHost()->GetNavigationEntries(now, true);
				int current = now->rows.empty() ? -1 : now->rows.front().index;
				for (auto &r : e->rows)
					all->first += (r.index == current ? "*" : "") + std::to_string(r.index) + "\t" + r.title + "\t" + r.address + "\n";
			}
			g_async_queue_push(all->second, GINT_TO_POINTER(1));
		});
		g_async_queue_timeout_pop(all->second, G_USEC_PER_SEC / 2);
		return g_strdup(all->first.c_str());
	}
	std::lock_guard<std::mutex> hold(page->lock);
	if (w == "title")
		return g_strdup(page->title.c_str());
	if (w == "address")
		return g_strdup(page->address.c_str());
	std::string out;
	if (w == "blocked")
		for (auto &one : page->blocked)
			out += one + "\n";
	return g_strdup(out.c_str());
}
API double pw_page_number(pw_page *p, const char *what) {
	Page *page = p->page;
	std::string w = what;
	std::lock_guard<std::mutex> hold(page->lock);
	return w == "progress" ? page->progress : w == "loading" ? page->is_loading : w == "back" ? page->can_back : w == "forward" ? page->can_forward : w == "zoom" ? page->zoom
		: w == "blocked" ? page->blocked_count : w == "secure" ? page->secure : w == "identity" ? page->identity : w == "muted" ? page->muted : w == "pictures" ? (double)page->pictures.load() : 0;
}
API void pw_page_set(pw_page *p, const char *what, double number) {
	CefRefPtr<Page> page = p->page;
	std::string w = what;
	{
		std::lock_guard<std::mutex> hold(page->lock);
		if (w == "zoom") page->zoom = CLAMP(number, .25, 5);
		else if (w == "muted") page->muted = number != 0;
		else if (w == "identity") page->identity = CLAMP((int)number, 0, 7);
		else if (w == "left corner") page->radius[0] = number;
		else if (w == "right corner") page->radius[1] = number;
	}
	if (w == "zoom")
		page->with([page](auto b) { b->GetHost()->SetZoomLevel(log(page->zoom) / log(1.2)); });
	else if (w == "muted")
		page->with([number](auto b) { b->GetHost()->SetAudioMuted(number != 0); });
	else if (w == "identity")
		page->with([page](auto b) { page->identify(), b->ReloadIgnoreCache(); });
	else if (w == "left corner" || w == "right corner") {
		gtk_widget_queue_draw(page->widget);
		on_ui([page] { page->redraw(); });
	}
}
API void pw_page_run(pw_page *p, const char *code, void (*done)(void *, const char *, const char *), void *data) {
	CefRefPtr<Page> page = p->page;
	std::string text = code;
	page->with([=](auto) {
		page->evaluate(text, [done, data](const char *json, const char *problem) {
			if (!done)
				return;
			std::string j = json ? json : "", w = problem ? problem : "";
			bool fine = json != nullptr;
			on_main([=] { done(data, fine ? j.c_str() : nullptr, fine ? nullptr : w.c_str()); });
		});
	});
}
API void pw_page_find(pw_page *p, const char *text, bool forward, bool again, bool match_case) {
	std::string t = text ? text : "";
	p->page->with([=](auto b) { t.empty() ? b->GetHost()->StopFinding(false) : b->GetHost()->Find(t, forward, match_case, again); });
}
API void pw_page_picture(pw_page *p, int32_t width, void (*done)(void *, const void *, int32_t, int32_t), void *data) {
	CefRefPtr<Page> page = p->page;
	on_ui([=] {
		if (!page->view.texture) {
			on_main([=] { done(data, nullptr, 0, 0); });
			return;
		}
		page->wanted_pictures.push_back({width, done, data});
		page->take_pictures();
	});
}
class Printed : public CefPdfPrintCallback {
public:
	Printed(void (*done)(void *, bool), void *data) : done(done), data(data) {}
	void OnPdfPrintFinished(const CefString &, bool ok) override {
		auto d = done;
		auto a = data;
		on_main([d, a, ok] {
			if (d)
				d(a, ok);
		});
	}
private:
	void (*done)(void *, bool);
	void *data;
	IMPLEMENT_REFCOUNTING(Printed);
};
API void pw_page_pdf(pw_page *p, const char *path, void (*done)(void *, bool), void *data) {
	std::string to = path;
	p->page->with([=](auto b) {
		CefPdfPrintSettings s;
		s.print_background = true;
		b->GetHost()->PrintToPDF(to, s, new Printed(done, data));
	});
}
API void pw_page_save(pw_page *p, const char *address) {
	if (!pw_can_navigate(address))
		return;
	std::string to = address;
	p->page->with([to](auto b) { b->GetHost()->StartDownload(to); });
}
API void pw_page_spelling(pw_page *p, const char *word, bool learn) {
	std::string w = word;
	p->page->with([=](auto b) { learn ? b->GetHost()->AddWordToDictionary(w) : b->GetHost()->ReplaceMisspelling(w); });
}
/// The inspector is a window of its own, which Chromium makes. It is only counted, so that the engine ends after it.
class Inspector : public CefClient, public CefLifeSpanHandler {
	CefRefPtr<CefLifeSpanHandler> GetLifeSpanHandler() override { return this; }
	void OnAfterCreated(CefRefPtr<CefBrowser>) override { pages_alive()++; }
	void OnBeforeClose(CefRefPtr<CefBrowser>) override { pages_alive()--; }
	IMPLEMENT_REFCOUNTING(Inspector);
};
API void pw_page_inspect(pw_page *p, double x, double y) {
	p->page->with([=](auto b) { b->GetHost()->ShowDevTools(CefWindowInfo(), new Inspector, CefBrowserSettings(), x < 0 ? CefPoint() : CefPoint((int)x, (int)y)); });
}
API void pw_answer_give(pw_answer *a, bool yes, const char *text, const char *more) {
	a->give(yes, text, more);
	delete a;
}
API void pw_free(void *p) { g_free(p); }
