// What only Tern uses, on top of pacificweb.h. Included by webkit.cc, and found by Swift through dlsym.
// tern_set takes its values before the first page (threads, memory, languages) or at any time (the rest).
static std::map<std::string, std::string> choices;
static std::string choice(const char *k, const char *other = "") { auto i = choices.find(k); return i == choices.end() ? other : i->second; }
static bool yes(const char *k, bool other) { auto i = choices.find(k); return i == choices.end() ? other : i->second == "1"; }
static std::vector<std::string> lines(const std::string &t) {
	std::vector<std::string> out;
	g_auto(GStrv) parts = g_strsplit(t.c_str(), "\n", -1);
	for (char **p = parts; *p; p++) if (*g_strstrip(*p)) out.push_back(*p);
	return out;
}
static void apply_settings(WebKitSettings *s) {
	g_object_set(s, "enable-developer-extras", gboolean(yes("inspector", false)), "enable-media-stream", gboolean(yes("calls", true)), "enable-webrtc", gboolean(yes("calls", true)),
		"enable-javascript", gboolean(yes("javascript", true)), "auto-load-images", gboolean(yes("images", true)), "media-playback-requires-user-gesture", gboolean(!yes("autoplay", false)),
		"default-font-size", guint(std::max(9, atoi(choice("font", "16").c_str()))), nullptr);
	webkit_settings_set_hardware_acceleration_policy(s, yes("graphics", true) && !g_getenv("LIBGL_ALWAYS_SOFTWARE") && !strstr(::s(g_getenv("PACIFICWEB_SWITCHES")), "disable-gpu")
		? WEBKIT_HARDWARE_ACCELERATION_POLICY_ALWAYS : WEBKIT_HARDWARE_ACCELERATION_POLICY_NEVER);
}
static void apply_context(WebKitWebContext *c) {
	auto *data = webkit_web_context_get_website_data_manager(c);
	webkit_website_data_manager_set_itp_enabled(data, yes("tracking", true));
	webkit_cookie_manager_set_accept_policy(webkit_web_context_get_cookie_manager(c), yes("thirdparty", false) ? WEBKIT_COOKIE_POLICY_ACCEPT_ALWAYS : WEBKIT_COOKIE_POLICY_ACCEPT_NO_THIRD_PARTY);
	std::string proxy = choice("proxy");
	if (proxy.empty()) webkit_website_data_manager_set_network_proxy_settings(data, WEBKIT_NETWORK_PROXY_MODE_DEFAULT, nullptr);
	else if (proxy == "none") webkit_website_data_manager_set_network_proxy_settings(data, WEBKIT_NETWORK_PROXY_MODE_NO_PROXY, nullptr);
	else { auto *p = webkit_network_proxy_settings_new(proxy.c_str(), nullptr); webkit_website_data_manager_set_network_proxy_settings(data, WEBKIT_NETWORK_PROXY_MODE_CUSTOM, p); webkit_network_proxy_settings_free(p); }
	auto list = lines(choice("languages")); // en-US for pages, en_US for the dictionaries
	if (!list.empty()) {
		std::vector<std::string> words = list;
		for (auto &w : words) for (char &c : w) if (c == '-') c = '_';
		std::vector<const char *> a, b;
		for (auto &l : list) a.push_back(l.c_str());
		for (auto &w : words) if (w.find('_') != std::string::npos) b.push_back(w.c_str());
		a.push_back(nullptr); b.push_back(nullptr);
		webkit_web_context_set_preferred_languages(c, a.data());
		webkit_web_context_set_spell_checking_languages(c, b.data());
	}
	webkit_web_context_set_spell_checking_enabled(c, yes("spelling", true));
}

// ---- blocking: private pages use only built-in hosts, without extension rules or saved site exceptions
struct Rules {
	const char *name;
	std::string hosts;
	WebKitUserContentFilter *filter = nullptr;
	unsigned turn = 0;
	void compile(std::string);
	void use(WebKitUserContentFilter *);
};
static Rules regular{"tern"}, hidden{"tern-private"};
static std::string quoted(const std::string &host) { std::string o; for (char c : host) { if (c == '.') o += "\\\\"; if (g_ascii_isalnum(c) || c == '.' || c == '-') o += c; } return o; }
static void dress(Page *p);
static void block(const char *hosts) {
	regular.compile(s(hosts));
	hidden.compile(choice("private-blocks"));
}
void Rules::use(WebKitUserContentFilter *f) {
	if (filter) webkit_user_content_filter_unref(filter);
	filter = f;
	for (auto *h : pages) dress(h->page.get());
}
void Rules::compile(std::string input) {
	if (input == hosts) return;
	hosts = std::move(input);
	++turn;
	std::string rules, free;
	for (auto &h : lines(hosts))
		if (h[0] == '!') free += (free.empty() ? "\"*" : ",\"*") + h.substr(1) + "\"";
		else rules += (rules.empty() ? "" : ",") + std::string("{\"trigger\":{\"url-filter\":\"^https?://([^/:]*\\\\.)?") + quoted(h) + "[/:]\",\"load-type\":[\"third-party\"]},\"action\":{\"type\":\"block\"}}";
	if (rules.empty()) return use(nullptr);
	if (!free.empty()) rules += ",{\"trigger\":{\"url-filter\":\".*\",\"if-domain\":[" + free + "]},\"action\":{\"type\":\"ignore-previous-rules\"}}";
	std::string folder = choice("folder"); if (folder.empty()) return;
	static auto *store = webkit_user_content_filter_store_new((folder + "/filters").c_str());
	std::string all = "[" + rules + "]";
	g_autoptr(GBytes) bytes = g_bytes_new(all.data(), all.size());
	struct Job { Rules *list; unsigned mine; };
	webkit_user_content_filter_store_save(store, name, bytes, nullptr, [](GObject *o, GAsyncResult *r, void *d) {
		std::unique_ptr<Job> job(static_cast<Job *>(d));
		g_autoptr(GError) e = nullptr;
		auto *f = webkit_user_content_filter_store_save_finish(WEBKIT_USER_CONTENT_FILTER_STORE(o), r, &e);
		if (job->mine != job->list->turn) { if (f) webkit_user_content_filter_unref(f); return; }
		if (!f) { job->list->hosts.clear(); return g_warning("Tern's block list: %s", e->message); }
		job->list->use(f);
	}, new Job{this, turn});
}

// ---- Tern's own extensions. Each runs in a world of its own: it sees the page, and the page's scripts don't see it.
struct Extension { std::string world, script, style; std::vector<std::string> sites; bool start; };
static std::vector<Extension> extensions;
static void dress(Page *p) {
	webkit_user_content_manager_remove_all_filters(p->manager);
	webkit_user_content_manager_remove_all_scripts(p->manager);
	webkit_user_content_manager_remove_all_style_sheets(p->manager);
	// Refreshing extension rules must preserve the selected identity and the app's own scripts.
	auto script = [&](const char *code, bool start, bool all) {
		auto *x = webkit_user_script_new(code, all ? WEBKIT_USER_CONTENT_INJECT_ALL_FRAMES : WEBKIT_USER_CONTENT_INJECT_TOP_FRAME, start ? WEBKIT_USER_SCRIPT_INJECT_AT_DOCUMENT_START : WEBKIT_USER_SCRIPT_INJECT_AT_DOCUMENT_END, nullptr, nullptr);
		webkit_user_content_manager_add_script(p->manager, x);
		webkit_user_script_unref(x);
	};
	if (auto i = identities.find(p->identity); i != identities.end() && !i->second.script.empty()) script(i->second.script.c_str(), true, true);
	for (auto &c : p->scripts) script(c.c_str() + 2, c[0] == 'S', c[1] == 'A');
	bool ephemeral = webkit_web_view_is_ephemeral(p->view);
	if (auto *f = (ephemeral ? hidden : regular).filter) webkit_user_content_manager_add_filter(p->manager, f);
	if (ephemeral) return;
	for (auto &x : extensions) {
		std::vector<std::string> patterns;
		for (auto &h : x.sites) patterns.push_back(h == "*" ? "https://*/*" : "https://*." + h + "/*"); // *. also means the host itself
		std::vector<const char *> allow;
		for (auto &a : patterns) allow.push_back(a.c_str());
		if (allow.empty()) continue; // an empty list would mean every site
		allow.push_back(nullptr);
		if (!x.script.empty()) {
			auto *u = webkit_user_script_new_for_world(x.script.c_str(), WEBKIT_USER_CONTENT_INJECT_TOP_FRAME, x.start ? WEBKIT_USER_SCRIPT_INJECT_AT_DOCUMENT_START : WEBKIT_USER_SCRIPT_INJECT_AT_DOCUMENT_END, x.world.c_str(), allow.data(), nullptr);
			webkit_user_content_manager_add_script(p->manager, u); webkit_user_script_unref(u);
		}
		if (!x.style.empty()) {
			auto *u = webkit_user_style_sheet_new_for_world(x.style.c_str(), WEBKIT_USER_CONTENT_INJECT_TOP_FRAME, WEBKIT_USER_STYLE_LEVEL_USER, x.world.c_str(), allow.data(), nullptr);
			webkit_user_content_manager_add_style_sheet(p->manager, u); webkit_user_style_sheet_unref(u);
		}
	}
}
API void tern_extensions_begin() { extensions.clear(); }
API void tern_extension(const char *id, const char *sites, const char *script, const char *style, bool start) { extensions.push_back({std::string("tern.") + s(id), s(script), s(style), lines(s(sites)), start}); }
API void tern_extensions_end() { for (auto *h : pages) dress(h->page.get()); }

// ---- downloads. Nothing is ever overwritten or opened: a taken name gets a number.
struct Load { guint32 number; WebKitDownload *download; WebKitWebContext *context; std::weak_ptr<Page> page; std::string address, path, name, type; gint64 begun, told = 0; int state = PW_GOING; bool over = false; };
static std::map<guint32, std::shared_ptr<Load>> loads;
static void tell(Load *l, bool now) {
	gint64 t = g_get_monotonic_time();
	if (!now && t - l->told < 200000) return;
	l->told = t;
	auto p = l->page.lock();
	// A closed tab may hand off progress only inside its own browsing session.
	if (!p || !p->on.download) {
		p = nullptr;
		for (auto *h : pages)
			if (h->page->on.download && webkit_web_view_get_context(h->page->view) == l->context) { p = h->page; break; }
	}
	if (!p) return;
	auto *r = webkit_download_get_response(l->download);
	pw_download d = {};
	d.size = sizeof d; d.number = l->number; d.state = l->state;
	d.address = l->address.c_str(); d.path = l->path.c_str(); d.name = l->name.c_str(); d.type = l->type.c_str();
	d.done = int64_t(webkit_download_get_received_data_length(l->download)); d.total = r ? int64_t(webkit_uri_response_get_content_length(r)) : 0;
	d.speed = int64_t(double(d.done) / std::max(.2, double(t - l->begun) / 1e6));
	p->on.download(p->owner, &d);
}
static std::string free_name(const std::string &folder, const char *wish) {
	g_autofree char *base = g_path_get_basename(*s(wish) ? wish : "Download");
	std::string n;
	for (unsigned char c : std::string(base)) n += c < 32 || c == 127 || c == '/' ? '_' : char(c);
	while (!n.empty() && n[0] == '.') n.erase(0, 1); // never a hidden file
	if (n.size() > 180) { auto dot = n.rfind('.'); std::string end = dot != std::string::npos && n.size() - dot < 12 ? n.substr(dot) : ""; n = n.substr(0, 180 - end.size()); while (!n.empty() && !g_utf8_validate(n.c_str(), -1, nullptr)) n.pop_back(); n += end; }
	if (n.empty()) n = "Download";
	auto taken = [&](const std::string &x) {
		std::string p = folder + "/" + x;
		for (auto &[k, l] : loads) if (!l->over && l->path == p) return true;
		return g_file_test(p.c_str(), G_FILE_TEST_EXISTS) || g_file_test(p.c_str(), G_FILE_TEST_IS_SYMLINK);
	};
	if (!taken(n)) return n;
	auto dot = n.rfind('.'); if (dot == std::string::npos || dot == 0) dot = n.size();
	if (dot != n.size() && dot > 4 && n.compare(dot - 4, 4, ".tar") == 0) dot -= 4; // notes 2.tar.gz
	for (int i = 2;; i++)
		if (std::string x = n.substr(0, dot) + " " + std::to_string(i) + n.substr(dot); !taken(x)) return x;
}
static void aim(Load *l, const std::string &path) {
	g_autofree char *uri = g_filename_to_uri(path.c_str(), nullptr, nullptr);
	if (!uri) return webkit_download_cancel(l->download);
	l->path = path; l->name = path.substr(path.rfind('/') + 1);
	webkit_download_set_destination(l->download, uri);
	tell(l, true);
}
static gboolean decide_place(WebKitDownload *, char *wish, Load *l) {
	std::string folder = choice("downloads");
	if (auto *r = webkit_download_get_response(l->download)) l->type = s(webkit_uri_response_get_mime_type(r));
	if (folder.empty() || g_mkdir_with_parents(folder.c_str(), 0700) || access(folder.c_str(), W_OK)) { if (auto p = l->page.lock()) refuse(p.get(), "The download folder can’t be written to. Choose another one in Settings."); webkit_download_cancel(l->download); return TRUE; }
	std::string name = free_name(folder, wish);
	auto p = l->page.lock();
	if (!yes("ask", false) || !p || !p->on.files) { aim(l, folder + "/" + name); return TRUE; }
	ask_files(p.get(), PW_SAVE_FILE, "Save As", name.c_str(), "", new pw_answer{[n = l->number](bool ok, const char *path, const char *) {
		auto i = loads.find(n); if (i == loads.end() || i->second->over) return;
		if (!ok || !*s(path)) return webkit_download_cancel(i->second->download);
		std::string p = path; auto cut = p.rfind('/');
		aim(i->second.get(), p.substr(0, cut) + "/" + free_name(p.substr(0, cut), p.c_str()));
	}});
	return TRUE;
}
static void download(WebKitWebContext *context, WebKitDownload *d, void *) {
	static guint32 next = 0;
	auto l = std::make_shared<Load>();
	l->number = ++next; l->download = d; l->begun = g_get_monotonic_time();
	l->address = s(webkit_uri_request_get_uri(webkit_download_get_request(d)));
	if (auto *v = webkit_download_get_web_view(d)) for (auto *h : pages) if (h->page->view == v) l->page = h->page;
	if (!pw_can_navigate(l->address.c_str()) && !l->address.starts_with("blob:https://") && !l->address.starts_with("data:")) return webkit_download_cancel(d);
	l->context = WEBKIT_WEB_CONTEXT(g_object_ref(context));
	g_object_ref(d);
	loads[l->number] = l;
	webkit_download_set_allow_overwrite(d, FALSE);
	auto *raw = l.get();
	g_signal_connect(d, "decide-destination", G_CALLBACK(decide_place), raw);
	g_signal_connect(d, "received-data", G_CALLBACK(+[](void *, guint64, Load *l) { if (!l->over) tell(l, false); }), raw);
	g_signal_connect(d, "failed", G_CALLBACK(+[](void *, GError *e, Load *l) { l->over = true; l->state = g_error_matches(e, WEBKIT_DOWNLOAD_ERROR, WEBKIT_DOWNLOAD_ERROR_CANCELLED_BY_USER) ? PW_STOPPED : PW_FAILED; if (!l->path.empty()) tell(l, true); }), raw);
	g_signal_connect(d, "finished", G_CALLBACK(+[](void *, Load *l) { if (!l->over) { l->over = true; l->state = PW_DONE; tell(l, true); }
		later([n = l->number] {
			auto i = loads.find(n);
			if (i == loads.end()) return;
			g_signal_handlers_disconnect_by_data(i->second->download, i->second.get());
			g_object_unref(i->second->download);
			g_object_unref(i->second->context);
			loads.erase(i);
		});
	}), raw);
}
API void pw_download_do(uint32_t n, const char *what) { if (auto i = loads.find(n); i != loads.end() && !i->second->over && !strcmp(s(what), "stop")) webkit_download_cancel(i->second->download); }

API void tern_files(Asker a) { asker = a; }
API void tern_set(const char *key, const char *value) {
	choices[s(key)] = s(value);
	if (usual) {
		std::set<WebKitWebContext *> contexts{usual->context};
		for (auto *h : pages) {
			contexts.insert(webkit_web_view_get_context(h->page->view));
			apply_settings(webkit_web_view_get_settings(h->page->view));
		}
		for (auto *context : contexts) apply_context(context);
	}
}
// WebKit divides painting, JavaScript compiling and garbage collection among the cores itself. More threads through its
// environment settings made Speedometer 3.1 no faster (13.6 and 14.1 against 14.5 and 14.4, 20 cores, 2027-01-01).
// Only its memory limit for a page doesn't follow the computer.
static WebKitMemoryPressureSettings *strength() {
	guint64 ram = guint64(sysconf(_SC_PHYS_PAGES)) * guint64(sysconf(_SC_PAGESIZE)) >> 20;
	if (!yes("strong", true)) return nullptr;
	auto *m = webkit_memory_pressure_settings_new();
	webkit_memory_pressure_settings_set_memory_limit(m, guint(std::clamp<guint64>(ram / 8, 2048, 16384))); // for one page's process
	return m;
}
API bool tern_playing(const char *address) { for (auto *h : pages) if (!strcmp(s(webkit_web_view_get_uri(h->page->view)), s(address)) && webkit_web_view_is_playing_audio(h->page->view)) return true; return false; }
