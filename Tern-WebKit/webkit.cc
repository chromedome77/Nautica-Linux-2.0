// pacificweb.h on WebKitGTK (GTK 3, webkit2gtk-4.1) instead of CEF. Same ABI, so Swift apps take it by swapping the library.
//
// Everything is on the main thread. Two rules of the header shape this file:
//  - Swift's initialiser hasn't stored the page yet while pw_page_new runs, so nothing may call back from inside it: the
//    first load waits for the main loop.
//  - The app may free a page from inside a callback. Page is counted, and `on` is emptied when the app lets go.
// strict (Tern): HTTPS only, and new windows only after a click. tern.cc holds what only Tern uses.
#include "pacificweb.h"
#include <gdk/gdkkeysyms.h>
#include <gtk/gtk.h>
#include <webkit2/webkit2.h>
#include <cmath>
#include <functional>
#include <map>
#include <memory>
#include <set>
#include <string>
#include <utility>
#include <vector>
#include <algorithm>
#include <unistd.h>
#define API extern "C" __attribute__((visibility("default")))

#ifdef STRICT
static constexpr bool strict = true;
#else
static constexpr bool strict = false;
#endif

struct pw_answer { std::function<void(bool, const char *, const char *)> give; };
struct pw_space { WebKitWebContext *context; };
struct Identity { std::string agent, script; };
static pw_space *usual;
static std::map<int, Identity> identities;
static std::string own_agent;
static std::vector<std::string> languages;

struct Page;
struct pw_page { std::shared_ptr<Page> page; };
struct Page : std::enable_shared_from_this<Page> {
	pw_page *self = nullptr;
	pw_events on = {};
	void *owner = nullptr;
	WebKitWebView *view = nullptr;
	WebKitUserContentManager *manager = nullptr;
	std::vector<std::string> scripts;
	std::string hovered, failed, wanted, searched;
	int identity = 0, found = 0, current = 0;
	bool insecure = false, change_waits = false, taken = false;
	guint first = 0;
};
using P = std::shared_ptr<Page>;

static const char *s(const char *t) { return t ? t : ""; }
static void later(std::function<void()> f) {
	g_idle_add_full(G_PRIORITY_DEFAULT, [](void *d) -> gboolean { (*static_cast<std::function<void()> *>(d))(); return FALSE; }, new std::function<void()>(std::move(f)),
	                [](void *d) { delete static_cast<std::function<void()> *>(d); });
}
// A signal's handler. It holds the page weakly, so nothing arrives after the app let go of it.
template <typename R, typename... A> static void hear(void *object, const char *signal, Page *page, R (*f)(Page *, A...)) {
	struct Held { std::weak_ptr<Page> page; R (*f)(Page *, A...); };
	auto call = +[](void *, A... a, void *d) -> R { auto *h = static_cast<Held *>(d); auto p = h->page.lock(); if (!p || !p->view) return R(); return h->f(p.get(), a...); };
	g_signal_connect_data(object, signal, G_CALLBACK(call), new Held{page->weak_from_this(), f}, [](void *d, GClosure *) { delete static_cast<Held *>(d); }, GConnectFlags(0));
}
static std::string site_of(const char *address) {
	g_autoptr(GUri) u = g_uri_parse(s(address), G_URI_FLAGS_NONE, nullptr);
	return u ? s(g_uri_get_host(u)) : "";
}

API bool pw_can_navigate(const char *address) {
	if (!address || strpbrk(address, "\\\r\n\t"))
		return false;
	g_autoptr(GUri) u = g_uri_parse(address, G_URI_FLAGS_NONE, nullptr);
	if (!u)
		return false;
	if (strict)
		return !g_ascii_strcasecmp(g_uri_get_scheme(u), "https") && *s(g_uri_get_host(u)) && !g_uri_get_userinfo(u);
	return true;
}
static bool known(const char *address) {
	static const char *schemes[] = {"http", "https", "about", "data", "blob", "file", nullptr};
	g_autofree char *scheme = g_uri_parse_scheme(s(address));
	g_autofree char *low = scheme ? g_ascii_strdown(scheme, -1) : nullptr;
	return low && g_strv_contains(schemes, low);
}

// ---- the engine
static void download(WebKitWebContext *, WebKitDownload *d, void *);
static std::set<pw_page *> pages;
static void apply_settings(WebKitSettings *);
static void apply_context(WebKitWebContext *);
static void dress(Page *);
static void block(const char *);
static void fail(Page *, const char *, int, const char *);
static void refuse(Page *, const char *);
static WebKitMemoryPressureSettings *strength();
static pw_space *space(const char *folder) {
	WebKitWebContext *context;
	static WebKitMemoryPressureSettings *memory = strength();
	if (folder) {
		g_autofree char *data = g_build_filename(folder, "webkit", nullptr), *cache = g_build_filename(folder, "webkit-cache", nullptr), *jar = g_build_filename(data, "cookies.sqlite", nullptr);
		g_mkdir_with_parents(data, 0700);
		g_mkdir_with_parents(cache, 0700);
		g_autoptr(WebKitWebsiteDataManager) manager = webkit_website_data_manager_new("base-data-directory", data, "base-cache-directory", cache, nullptr);
		context = WEBKIT_WEB_CONTEXT(memory ? g_object_new(WEBKIT_TYPE_WEB_CONTEXT, "website-data-manager", manager, "memory-pressure-settings", memory, nullptr) : g_object_new(WEBKIT_TYPE_WEB_CONTEXT, "website-data-manager", manager, nullptr));
		webkit_web_context_set_cache_model(context, WEBKIT_CACHE_MODEL_WEB_BROWSER);
		webkit_cookie_manager_set_persistent_storage(webkit_web_context_get_cookie_manager(context), jar, WEBKIT_COOKIE_PERSISTENT_STORAGE_SQLITE);
		webkit_web_context_set_favicon_database_directory(context, nullptr);
	} else
		context = webkit_web_context_new_ephemeral();
	webkit_website_data_manager_set_tls_errors_policy(webkit_web_context_get_website_data_manager(context), WEBKIT_TLS_ERRORS_POLICY_FAIL);
	webkit_web_context_set_sandbox_enabled(context, TRUE); // off by default in GTK 3, and only possible before the first page
	if (!languages.empty()) {
		std::vector<const char *> list;
		for (auto &l : languages) list.push_back(l.c_str());
		list.push_back(nullptr);
		webkit_web_context_set_preferred_languages(context, list.data());
	}
	apply_context(context);
	g_signal_connect(context, "download-started", G_CALLBACK(download), nullptr);
	return new pw_space{context};
}
API bool pw_start(const pw_options *o) {
	if (usual)
		return true;
	if (!gtk_init_check(nullptr, nullptr))
		return false;
	static bool marked = [] { // a chosen menu row carries a filled circle, as everywhere in our apps
		GtkCssProvider *css = gtk_css_provider_new();
		gtk_css_provider_load_from_data(css, "menuitem check, menuitem check:checked { -gtk-icon-source: none; background: currentColor; border: none; box-shadow: none; border-radius: 99px; min-width: 9px; min-height: 9px; margin: 0 3px; }", -1, nullptr);
		gtk_style_context_add_provider_for_screen(gdk_screen_get_default(), GTK_STYLE_PROVIDER(css), GTK_STYLE_PROVIDER_PRIORITY_USER);
		g_object_unref(css); return true; }();
	(void)marked;
	own_agent = o && o->agent ? o->agent : "";
	if (o && o->languages) {
		g_auto(GStrv) parts = g_strsplit(o->languages, ",", -1);
		for (char **p = parts; *p; p++)
			if (*g_strstrip(*p)) languages.push_back(*p);
	}
	usual = space(o ? o->folder : nullptr);
	return true;
}
API void pw_page_free(pw_page *);
API void pw_stop(void) {
	while (!pages.empty()) pw_page_free(*pages.begin());
	if (usual) g_clear_object(&usual->context);
}
API const char *pw_engine(void) {
	static std::string name = "WebKit " + std::to_string(webkit_get_major_version()) + "." + std::to_string(webkit_get_minor_version()) + "." + std::to_string(webkit_get_micro_version());
	return name.c_str();
}
API void pw_dark(bool dark) {
	if (auto *settings = gtk_settings_get_default())
		g_object_set(settings, "gtk-application-prefer-dark-theme", gboolean(dark), nullptr); // where WebKit takes prefers-color-scheme from
}
API pw_space *pw_space_new(const char *folder) { return space(folder); }
API void pw_space_free(pw_space *p) { if (p && p != usual) { g_object_unref(p->context); delete p; } }
API void pw_space_clear(pw_space *p, uint32_t what, const char *site, void (*done)(void *), void *data) {
	int types = (what & PW_COOKIES ? WEBKIT_WEBSITE_DATA_COOKIES : 0) | (what & PW_CACHE ? WEBKIT_WEBSITE_DATA_MEMORY_CACHE | WEBKIT_WEBSITE_DATA_DISK_CACHE : 0)
		| (what & PW_STORAGE ? WEBKIT_WEBSITE_DATA_LOCAL_STORAGE | WEBKIT_WEBSITE_DATA_SESSION_STORAGE | WEBKIT_WEBSITE_DATA_INDEXEDDB_DATABASES | WEBKIT_WEBSITE_DATA_SERVICE_WORKER_REGISTRATIONS | WEBKIT_WEBSITE_DATA_DOM_CACHE : 0);
	auto *m = webkit_web_context_get_website_data_manager((p ? p : usual)->context);
	struct Job { WebKitWebsiteDataTypes types; std::string site; void (*done)(void *); void *data; void end() { if (done) done(data); delete this; } };
	auto *job = new Job{WebKitWebsiteDataTypes(types), s(site), done, data};
	if (job->site.empty())
		return webkit_website_data_manager_clear(m, job->types, 0, nullptr, [](GObject *o, GAsyncResult *r, void *d) {
			webkit_website_data_manager_clear_finish(WEBKIT_WEBSITE_DATA_MANAGER(o), r, nullptr); static_cast<Job *>(d)->end(); }, job);
	webkit_website_data_manager_fetch(m, job->types, nullptr, [](GObject *o, GAsyncResult *r, void *d) {
		auto *job = static_cast<Job *>(d);
		GList *all = webkit_website_data_manager_fetch_finish(WEBKIT_WEBSITE_DATA_MANAGER(o), r, nullptr), *mine = nullptr;
		for (GList *l = all; l; l = l->next)
			if (job->site == s(webkit_website_data_get_name(static_cast<WebKitWebsiteData *>(l->data)))) mine = g_list_prepend(mine, l->data);
		if (mine)
			webkit_website_data_manager_remove(WEBKIT_WEBSITE_DATA_MANAGER(o), job->types, mine, nullptr, [](GObject *o, GAsyncResult *r, void *d) {
				webkit_website_data_manager_remove_finish(WEBKIT_WEBSITE_DATA_MANAGER(o), r, nullptr); static_cast<Job *>(d)->end(); }, job);
		else
			job->end();
		g_list_free(mine);
		g_list_free_full(all, GDestroyNotify(webkit_website_data_unref));
	}, job);
}
API void pw_identity(int32_t n, const char *agent, const char *script) { identities[n] = {s(agent), s(script)}; }
API void pw_block(const char *hosts) { block(hosts); }

// ---- what a page tells
static void changed(Page *p) { // several properties change together, and Swift reads them all each time
	if (std::exchange(p->change_waits, true)) return;
	later([w = p->weak_from_this()] { if (auto p = w.lock()) { p->change_waits = false; if (p->on.changed) p->on.changed(p->owner); } });
}
static void fail(Page *p, const char *address, int code, const char *text) { if (p->on.failed) p->on.failed(p->owner, s(address), code, s(text)); }
static void refuse(Page *p, const char *text) { fail(p, "", -20, text); }
static void noticed(Page *p, GParamSpec *) { changed(p); }
static void loading(Page *p, WebKitLoadEvent e) {
	const char *address = s(webkit_web_view_get_uri(p->view));
	if (e == WEBKIT_LOAD_STARTED) p->failed.clear(), p->insecure = false;
	if (e == WEBKIT_LOAD_REDIRECTED || (e == WEBKIT_LOAD_FINISHED && !p->failed.empty())) return;
	if (p->on.loading) p->on.loading(p->owner, e == WEBKIT_LOAD_STARTED ? 0 : e == WEBKIT_LOAD_COMMITTED ? 1 : 2, address);
}
static gboolean load_failed(Page *p, WebKitLoadEvent, char *address, GError *e) {
	p->failed = s(address);
	// Stopped, taken over by a policy or turned into a download: the page didn't fail.
	if (g_error_matches(e, WEBKIT_NETWORK_ERROR, WEBKIT_NETWORK_ERROR_CANCELLED) || g_error_matches(e, WEBKIT_POLICY_ERROR, WEBKIT_POLICY_ERROR_FRAME_LOAD_INTERRUPTED_BY_POLICY_CHANGE))
		return TRUE;
	int code = -2; // Chromium's numbers, which WebError and apps know
	if (e->domain == G_RESOLVER_ERROR) code = -105;
	else if (g_error_matches(e, G_IO_ERROR, G_IO_ERROR_NETWORK_UNREACHABLE) || g_error_matches(e, G_IO_ERROR, G_IO_ERROR_HOST_UNREACHABLE)) code = -106;
	else if (g_error_matches(e, G_IO_ERROR, G_IO_ERROR_CONNECTION_REFUSED)) code = -102;
	else if (g_error_matches(e, G_IO_ERROR, G_IO_ERROR_TIMED_OUT)) code = -118;
	else if (e->domain == G_TLS_ERROR) code = -200;
	fail(p, address, code, e->message);
	return TRUE; // no error page of WebKit's own
}
static gboolean tls_failed(Page *p, char *address, GTlsCertificate *certificate, GTlsCertificateFlags) {
	p->failed = s(address);
	std::string where = s(address), why = "The certificate isn't valid.";
	auto give = [w = p->weak_from_this(), where, why, c = std::shared_ptr<GTlsCertificate>(G_TLS_CERTIFICATE(g_object_ref(certificate)), g_object_unref)](bool yes, const char *, const char *) {
		auto p = w.lock();
		if (!p || !p->view) return;
		if (yes) {
			webkit_web_context_allow_tls_certificate_for_host(webkit_web_view_get_context(p->view), c.get(), site_of(where.c_str()).c_str());
			webkit_web_view_load_uri(p->view, where.c_str());
			p->insecure = true;
		} else
			later([w, where, why] { if (auto p = w.lock()) fail(p.get(), where.c_str(), -201, why.c_str()); });
	};
	if (p->on.certificate) p->on.certificate(p->owner, where.c_str(), why.c_str(), new pw_answer{give});
	else give(false, nullptr, nullptr);
	return TRUE;
}
static void crashed(Page *p, WebKitWebProcessTerminationReason why) {
	if (p->on.crashed) p->on.crashed(p->owner, why == WEBKIT_WEB_PROCESS_EXCEEDED_MEMORY_LIMIT ? "It needed too much memory." : "WebKit's process for this page ended.");
}
static void icon(Page *p, GParamSpec *) {
	if (!p->on.icon) return;
	cairo_surface_t *picture = webkit_web_view_get_favicon(p->view);
	g_autoptr(GByteArray) png = g_byte_array_new();
	if (picture) cairo_surface_write_to_png_stream(picture, [](void *d, const unsigned char *b, unsigned n) { g_byte_array_append(static_cast<GByteArray *>(d), b, n); return CAIRO_STATUS_SUCCESS; }, png);
	p->on.icon(p->owner, png->len ? png->data : nullptr, png->len);
}
static void hover(Page *p, WebKitHitTestResult *hit, guint) {
	const char *link = webkit_hit_test_result_context_is_link(hit) ? s(webkit_hit_test_result_get_link_uri(hit)) : "";
	if (p->hovered == link) return;
	p->hovered = link;
	if (p->on.hover) p->on.hover(p->owner, link);
}
// Navigations, also those of frames and after a redirect of the server, are allowed here or not at all.
static gboolean decide(Page *p, WebKitPolicyDecision *d, WebKitPolicyDecisionType type) {
	if (type == WEBKIT_POLICY_DECISION_TYPE_RESPONSE) {
		if (webkit_response_policy_decision_is_mime_type_supported(WEBKIT_RESPONSE_POLICY_DECISION(d))) return FALSE;
		webkit_policy_decision_download(d);
		return TRUE;
	}
	auto *action = webkit_navigation_policy_decision_get_navigation_action(WEBKIT_NAVIGATION_POLICY_DECISION(d));
	std::string to = s(webkit_uri_request_get_uri(webkit_navigation_action_get_request(action)));
	bool gesture = webkit_navigation_action_is_user_gesture(action);
	guint mods = webkit_navigation_action_get_modifiers(action), button = webkit_navigation_action_get_mouse_button(action);
	if (type == WEBKIT_POLICY_DECISION_TYPE_NEW_WINDOW_ACTION) return FALSE; // "create" follows
	if (gesture && (button == 2 || (button == 1 && mods & (GDK_MOD4_MASK | GDK_SUPER_MASK | GDK_META_MASK))) && pw_can_navigate(to.c_str())) {
		webkit_policy_decision_ignore(d);
		if (p->on.open) p->on.open(p->owner, to.c_str(), mods & GDK_SHIFT_MASK ? PW_TAB : PW_TAB_BEHIND);
		return TRUE;
	}
	if (strict && !pw_can_navigate(to.c_str())) {
		if (to == "about:blank" || to.starts_with("about:srcdoc") || to.starts_with("blob:https://")) return FALSE;
		webkit_policy_decision_ignore(d);
		refuse(p, "HTTPS only");
		return TRUE;
	}
	if (!known(to.c_str())) {
		webkit_policy_decision_ignore(d);
		if (gesture && p->on.external) p->on.external(p->owner, to.c_str());
		return TRUE;
	}
	return FALSE;
}
static P make(WebKitWebContext *, WebKitWebView *related, const pw_page_options *);
static GtkWidget *create(Page *p, WebKitNavigationAction *action) {
	std::string to = s(webkit_uri_request_get_uri(webkit_navigation_action_get_request(action)));
	bool gesture = webkit_navigation_action_is_user_gesture(action);
	if (!gesture) { if (p->on.popup) p->on.popup(p->owner, strict ? "" : to.c_str()); return nullptr; }
	if (strict && !pw_can_navigate(to.c_str()) && !to.empty() && to != "about:blank") { if (p->on.popup) p->on.popup(p->owner, ""); return nullptr; }
	if (!p->on.opened) return nullptr;
	auto child = make(webkit_web_view_get_context(p->view), p->view, nullptr);
	p->on.opened(p->owner, child->self, PW_TAB, 0, 0);
	if (child->taken) return GTK_WIDGET(child->view);
	pw_page_free(child->self);
	return nullptr;
}
static void closed(Page *p) { later([w = p->weak_from_this()] { if (auto p = w.lock()) if (p->on.closed) p->on.closed(p->owner); }); }
static gboolean menu(Page *p, WebKitContextMenu *m, GdkEvent *event, WebKitHitTestResult *hit) {
	if (!p->on.menu) return FALSE;
	pw_menu out = {};
	out.size = sizeof out;
	guint c = webkit_hit_test_result_get_context(hit);
	if (c & WEBKIT_HIT_TEST_RESULT_CONTEXT_LINK) out.flags |= PW_LINK, out.link = webkit_hit_test_result_get_link_uri(hit);
	if (c & WEBKIT_HIT_TEST_RESULT_CONTEXT_IMAGE) out.flags |= PW_IMAGE, out.source = webkit_hit_test_result_get_image_uri(hit);
	if (c & WEBKIT_HIT_TEST_RESULT_CONTEXT_MEDIA) out.flags |= PW_MEDIA, out.source = webkit_hit_test_result_get_media_uri(hit);
	if (c & WEBKIT_HIT_TEST_RESULT_CONTEXT_SELECTION) out.flags |= PW_SELECTION | PW_CAN_COPY;
	if (c & WEBKIT_HIT_TEST_RESULT_CONTEXT_EDITABLE) out.flags |= PW_EDITABLE | PW_CAN_UNDO | PW_CAN_REDO | PW_CAN_CUT | PW_CAN_COPY | PW_CAN_PASTE;
	std::string guesses;
	for (GList *l = webkit_context_menu_get_items(m); l; l = l->next)
		if (auto *item = WEBKIT_CONTEXT_MENU_ITEM(l->data); webkit_context_menu_item_get_stock_action(item) == WEBKIT_CONTEXT_MENU_ACTION_SPELLING_GUESS)
			if (auto *a = webkit_context_menu_item_get_gaction(item)) guesses += std::string(guesses.empty() ? "" : "\n") + s(g_action_get_name(a));
	out.guesses = guesses.c_str();
	if (event) gdk_event_get_coords(event, &out.x, &out.y);
	out.address = webkit_web_view_get_uri(p->view);
	out.text = out.frame = out.misspelled = "";
	// The page answers later, when GTK no longer knows about the click, and Wayland opens a menu only for a click.
	// So the click is handed out once more, and caught before the page sees it.
	if (event && event->type == GDK_BUTTON_PRESS && event->button.window) {
		struct Again { Page *p; pw_menu *m; } again{p, &out};
		gulong h = g_signal_connect(p->view, "button-press-event", G_CALLBACK(+[](GtkWidget *, GdkEvent *, Again *a) -> gboolean { if (auto *m = std::exchange(a->m, nullptr)) a->p->on.menu(a->p->owner, m); return TRUE; }), &again);
		auto *view = g_object_ref(p->view);
		GdkEvent *copy = gdk_event_copy(event);
		gtk_main_do_event(copy);
		gdk_event_free(copy);
		if (g_signal_handler_is_connected(view, h)) g_signal_handler_disconnect(view, h);
		g_object_unref(view);
		if (!again.m) return TRUE;
	}
	p->on.menu(p->owner, &out);
	return TRUE;
}
static gboolean dialog(Page *p, WebKitScriptDialog *d) {
	auto kind = webkit_script_dialog_get_dialog_type(d);
	if (!p->on.dialog) return FALSE;
	webkit_script_dialog_ref(d);
	auto *a = new pw_answer{[d, kind](bool yes, const char *text, const char *) {
		if (kind == WEBKIT_SCRIPT_DIALOG_CONFIRM || kind == WEBKIT_SCRIPT_DIALOG_BEFORE_UNLOAD_CONFIRM) webkit_script_dialog_confirm_set_confirmed(d, yes);
		else if (kind == WEBKIT_SCRIPT_DIALOG_PROMPT && yes) webkit_script_dialog_prompt_set_text(d, s(text));
		webkit_script_dialog_close(d);
		webkit_script_dialog_unref(d);
	}};
	p->on.dialog(p->owner, kind == WEBKIT_SCRIPT_DIALOG_ALERT ? PW_ALERT : kind == WEBKIT_SCRIPT_DIALOG_CONFIRM ? PW_CONFIRM : kind == WEBKIT_SCRIPT_DIALOG_PROMPT ? PW_PROMPT : PW_LEAVE_PAGE,
	             site_of(webkit_web_view_get_uri(p->view)).c_str(), s(webkit_script_dialog_get_message(d)), kind == WEBKIT_SCRIPT_DIALOG_PROMPT ? s(webkit_script_dialog_prompt_get_default_text(d)) : "", a);
	return TRUE;
}
// Inside the app's walls the kit's dialog can't reach Finder; then Tern asks in its own window.
typedef void (*Asker)(int kind, const char *title, const char *name, const char *types, pw_answer *);
static Asker asker;
static void ask_files(Page *p, int kind, const char *title, const char *name, const char *types, pw_answer *a) {
	if (asker) asker(kind, title, name, types, a); else p->on.files(p->owner, kind, title, name, types, a);
}
static gboolean files(Page *p, WebKitFileChooserRequest *r) {
	if (!p->on.files) return FALSE;
	std::string types;
	if (auto *list = webkit_file_chooser_request_get_mime_types(r)) for (; *list; list++) types += std::string(types.empty() ? "" : "\n") + *list;
	g_object_ref(r);
	ask_files(p, webkit_file_chooser_request_get_select_multiple(r) ? PW_OPEN_FILES : PW_OPEN_FILE, "", "", types.c_str(), new pw_answer{[r](bool yes, const char *paths, const char *) {
		g_auto(GStrv) list = g_strsplit(s(paths), "\n", -1);
		if (yes && *s(paths)) webkit_file_chooser_request_select_files(r, list); else webkit_file_chooser_request_cancel(r);
		g_object_unref(r);
	}});
	return TRUE;
}
static gboolean permission(Page *p, WebKitPermissionRequest *r) {
	uint32_t what = PW_OTHER;
	if (WEBKIT_IS_GEOLOCATION_PERMISSION_REQUEST(r)) what = PW_LOCATION;
	else if (WEBKIT_IS_NOTIFICATION_PERMISSION_REQUEST(r)) what = PW_NOTIFY;
	else if (WEBKIT_IS_USER_MEDIA_PERMISSION_REQUEST(r)) {
		auto *u = WEBKIT_USER_MEDIA_PERMISSION_REQUEST(r);
		what = webkit_user_media_permission_is_for_display_device(u) ? PW_SCREEN : (webkit_user_media_permission_is_for_audio_device(u) ? PW_MICROPHONE : 0) | (webkit_user_media_permission_is_for_video_device(u) ? PW_CAMERA : 0);
	}
	if (!p->on.permission) { webkit_permission_request_deny(r); return TRUE; }
	g_object_ref(r);
	p->on.permission(p->owner, what, site_of(webkit_web_view_get_uri(p->view)).c_str(), new pw_answer{[r](bool yes, const char *, const char *) {
		yes ? webkit_permission_request_allow(r) : webkit_permission_request_deny(r); g_object_unref(r); }});
	return TRUE;
}
static gboolean sign_in(Page *p, WebKitAuthenticationRequest *r) {
	if (!p->on.sign_in) { webkit_authentication_request_cancel(r); return TRUE; }
	g_object_ref(r);
	p->on.sign_in(p->owner, s(webkit_authentication_request_get_host(r)), s(webkit_authentication_request_get_realm(r)), webkit_authentication_request_is_for_proxy(r), new pw_answer{[r](bool yes, const char *name, const char *word) {
		if (yes) { auto *c = webkit_credential_new(s(name), s(word), WEBKIT_CREDENTIAL_PERSISTENCE_FOR_SESSION); webkit_authentication_request_authenticate(r, c); webkit_credential_free(c); }
		else webkit_authentication_request_cancel(r);
		g_object_unref(r); }});
	return TRUE;
}
static gboolean fill(Page *p) { if (p->on.full) p->on.full(p->owner, true); return FALSE; }
static gboolean unfill(Page *p) { if (p->on.full) p->on.full(p->owner, false); return FALSE; }
static void counted(Page *p, guint n) { p->found = int(n); if (p->on.found) p->on.found(p->owner, p->found, p->found ? p->current + 1 : 0, true); }
static void nothing(Page *p) { p->found = 0; if (p->on.found) p->on.found(p->owner, 0, 0, true); }
// ⌘ stays with the app, except for editing, where WebKit only knows Control. Unwanted keys go on to the window by GTK's own way.
static gboolean key(Page *p, GdkEventKey *e) {
	bool command = e->state & (GDK_MOD4_MASK | GDK_SUPER_MASK | GDK_META_MASK);
	if (!command) return FALSE;
	const char *what = nullptr;
	switch (gdk_keyval_to_lower(e->keyval)) {
		case GDK_KEY_c: what = WEBKIT_EDITING_COMMAND_COPY; break;
		case GDK_KEY_x: what = WEBKIT_EDITING_COMMAND_CUT; break;
		case GDK_KEY_v: what = e->state & GDK_SHIFT_MASK ? WEBKIT_EDITING_COMMAND_PASTE_AS_PLAIN_TEXT : WEBKIT_EDITING_COMMAND_PASTE; break;
		case GDK_KEY_a: what = WEBKIT_EDITING_COMMAND_SELECT_ALL; break;
		case GDK_KEY_z: what = e->state & GDK_SHIFT_MASK ? WEBKIT_EDITING_COMMAND_REDO : WEBKIT_EDITING_COMMAND_UNDO; break;
		case GDK_KEY_Left: what = "MoveToBeginningOfLine"; break;
		case GDK_KEY_Right: what = "MoveToEndOfLine"; break;
		case GDK_KEY_Up: what = "MoveToBeginningOfDocument"; break;
		case GDK_KEY_Down: what = "MoveToEndOfDocument"; break;
	}
	if (!what) return FALSE;
	webkit_web_view_execute_editing_command(p->view, what);
	return TRUE;
}

// ---- pages
static void agent(Page *p, int n) {
	bool changed = p->identity != n;
	p->identity = n;
	auto i = identities.find(n);
	std::string a = i != identities.end() && !i->second.agent.empty() ? i->second.agent : own_agent;
	webkit_settings_set_user_agent(webkit_web_view_get_settings(p->view), a.empty() ? nullptr : a.c_str());
	if (changed) dress(p);
}
static P make(WebKitWebContext *context, WebKitWebView *related, const pw_page_options *o) {
	auto p = std::make_shared<Page>();
	p->manager = webkit_user_content_manager_new();
	p->identity = o ? o->identity : 0;
	for (int64_t i = 0; o && i < o->script_count; i++) if (strlen(o->scripts[i]) > 2) p->scripts.emplace_back(o->scripts[i]);
	g_autoptr(WebKitSettings) settings = webkit_settings_new_with_settings("enable-back-forward-navigation-gestures", TRUE, "enable-smooth-scrolling", TRUE,
		"enable-javascript", TRUE, "javascript-can-open-windows-automatically", FALSE, "allow-file-access-from-file-urls", FALSE, nullptr);
	apply_settings(settings);
	p->view = WEBKIT_WEB_VIEW(related ? g_object_new(WEBKIT_TYPE_WEB_VIEW, "related-view", related, "user-content-manager", p->manager, "settings", settings, nullptr)
	                                  : g_object_new(WEBKIT_TYPE_WEB_VIEW, "web-context", context, "user-content-manager", p->manager, "settings", settings, nullptr));
	g_object_ref_sink(p->view);
	auto *v = p->view;
	Page *q = p.get();
	for (const char *n : {"notify::title", "notify::uri", "notify::estimated-load-progress", "notify::is-loading"}) hear(v, n, q, noticed);
	g_signal_connect_data(webkit_web_view_get_back_forward_list(v), "changed", G_CALLBACK(+[](void *, void *, void *, void *d) { if (auto p = static_cast<std::weak_ptr<Page> *>(d)->lock()) changed(p.get()); }),
		new std::weak_ptr<Page>(p), [](void *d, GClosure *) { delete static_cast<std::weak_ptr<Page> *>(d); }, GConnectFlags(0));
	hear(v, "load-changed", q, loading); hear(v, "load-failed", q, load_failed); hear(v, "load-failed-with-tls-errors", q, tls_failed); hear(v, "web-process-terminated", q, crashed);
	hear(v, "notify::favicon", q, icon); hear(v, "mouse-target-changed", q, hover); hear(v, "decide-policy", q, decide); hear(v, "create", q, create); hear(v, "close", q, closed);
	hear(v, "context-menu", q, menu); hear(v, "script-dialog", q, dialog); hear(v, "run-file-chooser", q, files); hear(v, "permission-request", q, permission); hear(v, "authenticate", q, sign_in);
	hear(v, "enter-fullscreen", q, fill); hear(v, "leave-fullscreen", q, unfill); hear(v, "key-press-event", q, key);
	auto *find = webkit_web_view_get_find_controller(v);
	hear(find, "counted-matches", q, counted); hear(find, "failed-to-find-text", q, nothing);
	p->self = new pw_page{p};
	pages.insert(p->self);
	dress(q);
	agent(q, p->identity);
	if (o && o->zoom > 0) webkit_web_view_set_zoom_level(v, o->zoom);
	gtk_widget_show(GTK_WIDGET(v));
	return p;
}
static void take(Page *p, const pw_events *e, void *owner) {
	p->on = {};
	if (e) memcpy(&p->on, e, std::min(e->size, sizeof p->on));
	p->owner = owner;
	p->taken = true;
}
API pw_page *pw_page_new(const pw_page_options *o, const pw_events *e, void *owner) {
	pw_start(nullptr);
	auto p = make((o && o->space ? o->space : usual)->context, nullptr, o);
	take(p.get(), e, owner);
	if (o && o->address && *o->address) pw_page_load(p->self, o->address);
	return p->self;
}
API void pw_page_take(pw_page *h, const pw_events *e, void *owner) { take(h->page.get(), e, owner); }
API void pw_page_free(pw_page *h) {
	if (!h || !pages.erase(h)) return;
	auto p = h->page;
	p->on = {};
	if (p->first) g_source_remove(std::exchange(p->first, 0));
	auto *view = std::exchange(p->view, nullptr);
	webkit_web_view_stop_loading(view);
	gtk_widget_destroy(GTK_WIDGET(view));
	g_object_unref(view);
	g_clear_object(&p->manager);
	delete h;
}
API void pw_page_close(pw_page *h) { webkit_web_view_try_close(h->page->view); }
API void *pw_page_widget(pw_page *h) { return h->page->view; }
API void pw_page_load(pw_page *h, const char *address) {
	auto *p = h->page.get();
	p->wanted = s(address);
	if (!p->first) p->first = g_idle_add([](void *d) -> gboolean {
		auto *p = static_cast<Page *>(d);
		p->first = 0;
		if (pw_can_navigate(p->wanted.c_str()) || !strict) webkit_web_view_load_uri(p->view, p->wanted.c_str()); else refuse(p, "HTTPS only");
		return FALSE;
	}, p);
}
API void pw_page_html(pw_page *h, const char *html, const char *address) { webkit_web_view_load_html(h->page->view, s(html), address); }
API void pw_page_do(pw_page *h, const char *what) {
	auto *v = h->page->view;
	std::string w = s(what);
	static const std::map<std::string, const char *> editing = {{"undo", "Undo"}, {"redo", "Redo"}, {"cut", "Cut"}, {"copy", "Copy"}, {"paste", "Paste"}, {"paste plain", "PasteAsPlainText"}, {"select all", "SelectAll"}, {"delete", "Delete"}};
	if (auto e = editing.find(w); e != editing.end()) webkit_web_view_execute_editing_command(v, e->second);
	else if (w == "reload") webkit_web_view_reload(v);
	else if (w == "reload all") webkit_web_view_reload_bypass_cache(v);
	else if (w == "stop") webkit_web_view_stop_loading(v);
	else if (w == "back") webkit_web_view_go_back(v);
	else if (w == "forward") webkit_web_view_go_forward(v);
	else if (w == "focus") gtk_widget_grab_focus(GTK_WIDGET(v));
	else if (w == "unfocus") { auto *top = gtk_widget_get_toplevel(GTK_WIDGET(v)); if (GTK_IS_WINDOW(top) && gtk_window_get_focus(GTK_WINDOW(top)) == GTK_WIDGET(v)) gtk_window_set_focus(GTK_WINDOW(top), nullptr); }
	else if (w == "leave full screen") webkit_web_view_evaluate_javascript(v, "document.exitFullscreen&&document.exitFullscreen()", -1, nullptr, nullptr, nullptr, nullptr, nullptr);
	else if (w == "print") { g_autoptr(WebKitPrintOperation) print = webkit_print_operation_new(v); auto *top = gtk_widget_get_toplevel(GTK_WIDGET(v)); webkit_print_operation_run_dialog(print, GTK_IS_WINDOW(top) ? GTK_WINDOW(top) : nullptr); }
}
API void pw_page_go(pw_page *h, int32_t steps) {
	if (auto *item = webkit_back_forward_list_get_nth_item(webkit_web_view_get_back_forward_list(h->page->view), steps)) webkit_web_view_go_to_back_forward_list_item(h->page->view, item);
}
API char *pw_page_text(pw_page *h, const char *what) {
	auto *v = h->page->view;
	std::string w = s(what), out;
	if (w == "title") out = s(webkit_web_view_get_title(v));
	else if (w == "address") out = s(webkit_web_view_get_uri(v));
	else if (w == "history") {
		auto *list = webkit_web_view_get_back_forward_list(v);
		for (int i = -50; i <= 50; i++)
			if (auto *item = i ? webkit_back_forward_list_get_nth_item(list, i) : nullptr) {
				std::string title = s(webkit_back_forward_list_item_get_title(item));
				for (char &c : title) if (c == '\t' || c == '\n') c = ' ';
				out += std::to_string(i) + "\t" + title + "\t" + s(webkit_back_forward_list_item_get_uri(item)) + "\n";
			}
	}
	return strdup(out.c_str());
}
API double pw_page_number(pw_page *h, const char *what) {
	auto *p = h->page.get();
	auto *v = p->view;
	std::string w = s(what);
	if (w == "progress") return webkit_web_view_get_estimated_load_progress(v);
	if (w == "loading") return webkit_web_view_is_loading(v);
	if (w == "back") return webkit_web_view_can_go_back(v);
	if (w == "forward") return webkit_web_view_can_go_forward(v);
	if (w == "zoom") return webkit_web_view_get_zoom_level(v);
	if (w == "muted") return webkit_web_view_get_is_muted(v);
	if (w == "identity") return p->identity;
	if (w == "secure") {
		GTlsCertificateFlags wrong = GTlsCertificateFlags(0);
		return webkit_web_view_get_tls_info(v, nullptr, &wrong) ? (wrong || p->insecure ? -1 : 1) : 0;
	}
	return 0;
}
API void pw_page_set(pw_page *h, const char *what, double n) {
	std::string w = s(what);
	if (w == "zoom") webkit_web_view_set_zoom_level(h->page->view, n);
	else if (w == "muted") webkit_web_view_set_is_muted(h->page->view, n != 0);
	else if (w == "identity") agent(h->page.get(), int(n));
}
API void pw_page_run(pw_page *h, const char *code, void (*done)(void *, const char *, const char *), void *data) {
	struct Job { void (*done)(void *, const char *, const char *); void *data; };
	webkit_web_view_evaluate_javascript(h->page->view, s(code), -1, nullptr, nullptr, nullptr, [](GObject *o, GAsyncResult *r, void *d) {
		std::unique_ptr<Job> job(static_cast<Job *>(d));
		g_autoptr(GError) e = nullptr;
		g_autoptr(JSCValue) value = webkit_web_view_evaluate_javascript_finish(WEBKIT_WEB_VIEW(o), r, &e);
		if (!job->done) return;
		g_autofree char *json = value && !jsc_value_is_undefined(value) ? jsc_value_to_json(value, 0) : nullptr;
		e ? job->done(job->data, nullptr, e->message) : job->done(job->data, json ? json : "null", nullptr);
	}, new Job{done, data});
}
API void pw_page_find(pw_page *h, const char *text, bool forward, bool again, bool match) {
	auto *p = h->page.get();
	auto *f = webkit_web_view_get_find_controller(p->view);
	if (!text || !*text) { p->searched.clear(); return webkit_find_controller_search_finish(f); }
	guint how = WEBKIT_FIND_OPTIONS_WRAP_AROUND | (match ? 0 : WEBKIT_FIND_OPTIONS_CASE_INSENSITIVE) | (forward ? 0 : WEBKIT_FIND_OPTIONS_BACKWARDS);
	if (again && p->searched == text && p->found) {
		p->current = (p->current + (forward ? 1 : p->found - 1)) % p->found;
		forward ? webkit_find_controller_search_next(f) : webkit_find_controller_search_previous(f);
		return counted(p, guint(p->found));
	}
	p->searched = text;
	p->current = 0;
	webkit_find_controller_search(f, text, how, G_MAXUINT);
	webkit_find_controller_count_matches(f, text, how, G_MAXUINT);
}
API void pw_page_picture(pw_page *h, int32_t width, void (*done)(void *, const void *, int32_t, int32_t), void *data) {
	struct Job { int width; void (*done)(void *, const void *, int32_t, int32_t); void *data; };
	webkit_web_view_get_snapshot(h->page->view, WEBKIT_SNAPSHOT_REGION_VISIBLE, WEBKIT_SNAPSHOT_OPTIONS_NONE, nullptr, [](GObject *o, GAsyncResult *r, void *d) {
		std::unique_ptr<Job> job(static_cast<Job *>(d));
		cairo_surface_t *from = webkit_web_view_get_snapshot_finish(WEBKIT_WEB_VIEW(o), r, nullptr);
		if (!from) return job->done(job->data, nullptr, 0, 0);
		int w = cairo_image_surface_get_width(from), h = cairo_image_surface_get_height(from), to = std::min(job->width, w), high = std::max(1, int(std::lround(double(h) * to / std::max(1, w))));
		double sx = 1, sy = 1;
		cairo_surface_get_device_scale(from, &sx, &sy);
		cairo_surface_t *image = cairo_image_surface_create(CAIRO_FORMAT_ARGB32, to, high);
		cairo_t *c = cairo_create(image);
		cairo_scale(c, double(to) / w * sx, double(high) / h * sy);
		cairo_set_source_surface(c, from, 0, 0);
		cairo_paint(c);
		cairo_destroy(c);
		cairo_surface_destroy(from);
		cairo_surface_flush(image);
		std::vector<uint8_t> out(size_t(to) * high * 4);
		const uint8_t *in = cairo_image_surface_get_data(image);
		int stride = cairo_image_surface_get_stride(image);
		for (int y = 0; y < high; y++) for (int x = 0; x < to; x++) {
			const uint8_t *a = in + y * stride + x * 4; uint8_t *b = &out[(size_t(y) * to + x) * 4];
			b[0] = a[2], b[1] = a[1], b[2] = a[0], b[3] = a[3];
		}
		cairo_surface_destroy(image);
		job->done(job->data, out.data(), to, high);
	}, new Job{width, done, data});
}
API void pw_page_pdf(pw_page *h, const char *path, void (*done)(void *, bool), void *data) {
	struct Job { void (*done)(void *, bool); void *data; bool bad = false; };
	auto *job = new Job{done, data};
	auto *print = webkit_print_operation_new(h->page->view);
	g_autoptr(GtkPrintSettings) settings = gtk_print_settings_new();
	g_autofree char *uri = g_filename_to_uri(path, nullptr, nullptr);
	gtk_print_settings_set(settings, GTK_PRINT_SETTINGS_PRINTER, "Print to File");
	gtk_print_settings_set(settings, GTK_PRINT_SETTINGS_OUTPUT_FILE_FORMAT, "pdf");
	gtk_print_settings_set(settings, GTK_PRINT_SETTINGS_OUTPUT_URI, uri);
	webkit_print_operation_set_print_settings(print, settings);
	g_signal_connect(print, "failed", G_CALLBACK(+[](void *, GError *, Job *j) { j->bad = true; }), job);
	g_signal_connect(print, "finished", G_CALLBACK(+[](GObject *o, Job *j) { if (j->done) j->done(j->data, !j->bad); delete j; g_object_unref(o); }), job);
	webkit_print_operation_print(print);
}
API void pw_page_save(pw_page *h, const char *address) { webkit_web_view_download_uri(h->page->view, s(address)); }
API void pw_page_spelling(pw_page *, const char *, bool) {} // WebKitGTK only corrects through its own menu
#include "tern.cc"
API void pw_page_inspect(pw_page *h, double, double) { if (yes("inspector", false)) webkit_web_inspector_show(webkit_web_view_get_inspector(h->page->view)); }
API void pw_answer_give(pw_answer *a, bool yes, const char *text, const char *more) { if (a) { auto give = std::move(a->give); delete a; give(yes, text, more); } }
API void pw_free(void *p) { free(p); }

// What Tern's Swift asks of its own library.
API int tern_restricted_v1() { return strict; }
API void tern_bind_close(void (*close_tab)()) {
	auto *app = g_application_get_default();
	if (!app) return;
	g_autoptr(GSimpleAction) action = g_simple_action_new("close-tab", nullptr);
	g_signal_connect_swapped(action, "activate", G_CALLBACK(close_tab), nullptr);
	g_action_map_add_action(G_ACTION_MAP(app), G_ACTION(action));
}
