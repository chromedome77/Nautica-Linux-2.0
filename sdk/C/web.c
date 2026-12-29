#include "pacific.h"
#include "web.h"
#include <dlfcn.h>
#include <gtk/gtk.h>
#include <stdlib.h>
#include <string.h>
#define API __attribute__((visibility("default")))

/* WebKit's functions, found by name when the first web view is made. The types are only passed on. */
typedef void Web, Manager, Context, Value, Object;
#define FUNCTIONS(F) \
	F(GType, web_view_get_type, (void)) F(Manager *, user_content_manager_new, (void)) \
	F(void, web_view_load_uri, (Web *, const char *)) F(void, web_view_load_html, (Web *, const char *, const char *)) \
	F(void, web_view_reload, (Web *)) F(void, web_view_go_back, (Web *)) F(void, web_view_go_forward, (Web *)) F(void, web_view_stop_loading, (Web *)) \
	F(const char *, web_view_get_title, (Web *)) F(const char *, web_view_get_uri, (Web *)) F(double, web_view_get_estimated_load_progress, (Web *)) \
	F(gboolean, web_view_is_loading, (Web *)) F(gboolean, web_view_can_go_back, (Web *)) F(gboolean, web_view_can_go_forward, (Web *)) \
	F(double, web_view_get_zoom_level, (Web *)) F(void, web_view_set_zoom_level, (Web *, double)) F(Object *, web_view_get_settings, (Web *)) F(void, web_view_set_background_color, (Web *, const GdkRGBA *)) \
	F(void, web_view_evaluate_javascript, (Web *, const char *, gssize, const char *, const char *, GCancellable *, GAsyncReadyCallback, gpointer)) F(Value *, web_view_evaluate_javascript_finish, (Web *, GAsyncResult *, GError **)) \
	F(void, web_view_call_async_javascript_function, (Web *, const char *, gssize, GVariant *, const char *, const char *, GCancellable *, GAsyncReadyCallback, gpointer)) F(Value *, web_view_call_async_javascript_function_finish, (Web *, GAsyncResult *, GError **)) \
	F(void, web_view_get_snapshot, (Web *, int, int, GCancellable *, GAsyncReadyCallback, gpointer)) F(cairo_surface_t *, web_view_get_snapshot_finish, (Web *, GAsyncResult *, GError **)) \
	F(gboolean, user_content_manager_register_script_message_handler, (Manager *, const char *)) F(gboolean, user_content_manager_register_script_message_handler_with_reply, (Manager *, const char *, const char *)) \
	F(void *, user_script_new, (const char *, int, int, const char *const *, const char *const *)) F(void, user_content_manager_add_script, (Manager *, void *)) F(void, user_script_unref, (void *)) \
	F(Value *, javascript_result_get_js_value, (void *)) F(void, script_message_reply_return_value, (void *, Value *)) F(void, script_message_reply_return_error_message, (void *, const char *)) F(void *, script_message_reply_ref, (void *)) F(void, script_message_reply_unref, (void *)) \
	F(Object *, navigation_policy_decision_get_navigation_action, (Object *)) F(Object *, navigation_action_get_request, (Object *)) F(int, navigation_action_get_navigation_type, (Object *)) F(const char *, uri_request_get_uri, (Object *)) \
	F(void, policy_decision_use, (Object *)) F(void, policy_decision_ignore, (Object *)) \
	F(int, script_dialog_get_dialog_type, (void *)) F(const char *, script_dialog_get_message, (void *)) F(const char *, script_dialog_prompt_get_default_text, (void *)) F(void, script_dialog_confirm_set_confirmed, (void *, gboolean)) F(void, script_dialog_prompt_set_text, (void *, const char *)) \
	F(void *, script_dialog_ref, (void *)) F(void, script_dialog_unref, (void *)) F(void, script_dialog_close, (void *)) \
	F(const char *const *, file_chooser_request_get_mime_types, (Object *)) F(void, file_chooser_request_cancel, (Object *)) \
	F(gboolean, file_chooser_request_get_select_multiple, (Object *)) F(void, file_chooser_request_select_files, (Object *, const char *const *)) \
	F(Context *, web_context_new_ephemeral, (void)) F(Context *, web_context_new_with_website_data_manager, (Object *)) F(Object *, web_context_get_cookie_manager, (Context *)) F(void, cookie_manager_set_persistent_storage, (Object *, const char *, int)) \
	F(void, web_context_register_uri_scheme, (Context *, const char *, void (*)(Object *, gpointer), gpointer, GDestroyNotify)) F(GType, website_data_manager_get_type, (void)) \
	F(const char *, uri_scheme_request_get_uri, (Object *)) F(Web *, uri_scheme_request_get_web_view, (Object *)) F(void, uri_scheme_request_finish, (Object *, GInputStream *, gint64, const char *)) F(void, uri_scheme_request_finish_error, (Object *, GError *)) \
	F(void *, web_view_get_window_properties, (Web *)) F(void, window_properties_get_geometry, (void *, GdkRectangle *))
#define JSC(F) F(char *, to_json, (Value *, unsigned)) F(gboolean, is_undefined, (Value *)) F(void *, get_context, (Value *)) F(Value *, new_from_json, (void *, const char *)) F(Value *, new_undefined, (void *))
#define FIELD(result, name, arguments) result (*name) arguments;
static struct { FUNCTIONS(FIELD) } wk;
static struct { JSC(FIELD) } js;

struct pk_web {
	GtkWidget *widget;
	Web *view; /* NULL: WebKit isn't there */
	Manager *manager;
	pk_web_events on;
	void *owner;
	bool gone;
};
typedef struct { void *what; pk_web *web; void *context; bool answered; } Waiting;
pk_image *pk_image_surface(cairo_surface_t *);
static pk_web *opener; /* a window that a page opens belongs to that page's process */

API bool pk_web_there(void) {
	static int known = -1;
	if (known < 0) {
		known = 0;
		void *library = dlopen("libwebkit2gtk-4.1.so.0", RTLD_NOW | RTLD_GLOBAL);
		if (library) {
			known = 1;
#define FIND(result, name, arguments) if (!(wk.name = (result (*) arguments)dlsym(library, "webkit_" #name))) g_printerr("WebKit has no webkit_" #name "\n"), known = 0;
#define FIND_JS(result, name, arguments) if (!(js.name = (result (*) arguments)dlsym(library, "jsc_value_" #name))) g_printerr("WebKit has no jsc_value_" #name "\n"), known = 0;
			FUNCTIONS(FIND)
			JSC(FIND_JS)
		}
	}
	return known;
}

static void load_changed(Web *view, int event, pk_web *w) {
	const char *address = wk.web_view_get_uri(view);
	if (!w->gone)
		w->on.loading(w->owner, event, address ? address : "");
}
static gboolean load_failed(Web *view, int event, char *address, GError *error, pk_web *w) {
	/* A page that was left for another one didn't fail, and neither did one that the app answered for itself. */
	if (!w->gone && !g_error_matches(error, g_quark_from_static_string("WebKitNetworkError"), 302) && error->code != 102)
		w->on.loading(w->owner, 4, error->message);
	return FALSE;
}
static void noticed(GObject *view, GParamSpec *what, pk_web *w) {
	if (!w->gone)
		w->on.changed(w->owner);
}
static gboolean decide(Web *view, Object *decision, int type, pk_web *w) {
	if (type > 1 || w->gone)
		return FALSE;
	Object *action = wk.navigation_policy_decision_get_navigation_action(decision);
	const char *address = wk.uri_request_get_uri(wk.navigation_action_get_request(action));
	bool yes = w->on.decide(w->owner, address ? address : "", wk.navigation_action_get_navigation_type(action), type == 1);
	(yes ? wk.policy_decision_use : wk.policy_decision_ignore)(decision);
	return TRUE;
}
static GtkWidget *create(Web *view, Object *action, pk_web *w) {
	if (w->gone || !w->on.create)
		return NULL;
	const char *address = wk.uri_request_get_uri(wk.navigation_action_get_request(action));
	GdkRectangle r = { 0 };
	wk.window_properties_get_geometry(wk.web_view_get_window_properties(view), &r);
	opener = w;
	pk_web *new = w->on.create(w->owner, address ? address : "", r.width, r.height);
	opener = NULL;
	return new && new->view ? GTK_WIDGET(new->view) : NULL;
}
static void closed(Web *view, pk_web *w) {
	if (!w->gone)
		w->on.closed(w->owner);
}
static gboolean script_dialog(Web *view, void *dialog, pk_web *w) {
	int kind = wk.script_dialog_get_dialog_type(dialog);
	const char *text = wk.script_dialog_get_message(dialog);
	if (w->gone || kind > 2)
		return FALSE;
	if (w->on.dialog(w->owner, kind, text ? text : "", kind == 2 ? wk.script_dialog_prompt_get_default_text(dialog) : "", wk.script_dialog_ref(dialog)))
		return TRUE;
	wk.script_dialog_unref(dialog);
	if (kind == 2)
		return FALSE; /* WebKit's own box has a field */
	const char *buttons[] = { kind ? "Cancel" : "OK", "OK" };
	int64_t answer = pk_ask(NULL, text ? text : "", "", buttons, kind ? 2 : 1);
	if (kind)
		wk.script_dialog_confirm_set_confirmed(dialog, answer == 1);
	return TRUE;
}
static gboolean choose(Web *view, Object *request, pk_web *w) {
	if (w->gone)
		return FALSE;
	g_object_ref(request);
	if (w->on.choose(w->owner, wk.file_chooser_request_get_select_multiple(request), request))
		return TRUE;
	g_object_unref(request);
	return FALSE;
}
static gboolean no_menu(Web *view, void *menu, void *event, void *hit, pk_web *w) { return FALSE; }

static char *json_of(Value *value) {
	if (!value || js.is_undefined(value))
		return g_strdup("null");
	char *json = js.to_json(value, 0);
	return json ? json : g_strdup("null");
}
typedef struct { pk_web *web; char name[]; } Handler;
static void message(Manager *manager, void *result, Handler *h) {
	g_autofree char *json = json_of(wk.javascript_result_get_js_value(result));
	if (!h->web->gone)
		h->web->on.message(h->web->owner, h->name, json, NULL);
}
static gboolean message_reply(Manager *manager, Value *value, void *reply, Handler *h) {
	g_autofree char *json = json_of(value);
	if (h->web->gone)
		return FALSE;
	Waiting *waiting = g_new0(Waiting, 1);
	waiting->what = wk.script_message_reply_ref(reply), waiting->context = g_object_ref(js.get_context(value));
	h->web->on.message(h->web->owner, h->name, json, waiting);
	return TRUE;
}
API void pk_web_reply(void *given, const char *json, const char *problem) {
	Waiting *reply = given;
	if (problem)
		wk.script_message_reply_return_error_message(reply->what, problem);
	else {
		g_autoptr(GObject) value = json ? js.new_from_json(reply->context, json) : NULL;
		g_autoptr(GObject) nothing = value ? NULL : js.new_undefined(reply->context);
		wk.script_message_reply_return_value(reply->what, value ? value : nothing);
	}
	wk.script_message_reply_unref(reply->what);
	g_object_unref(reply->context);
	g_free(reply);
}
API void pk_web_dialog(void *dialog, bool yes, const char *text) {
	int kind = wk.script_dialog_get_dialog_type(dialog);
	if (kind == 1)
		wk.script_dialog_confirm_set_confirmed(dialog, yes);
	if (kind == 2 && yes && text)
		wk.script_dialog_prompt_set_text(dialog, text);
	wk.script_dialog_close(dialog);
	wk.script_dialog_unref(dialog);
}
API const char *const *pk_web_mimes(void *request) { return wk.file_chooser_request_get_mime_types(request); }
API void pk_web_files(void *request, const char *const *files, int64_t count) {
	if (count > 0) {
		g_autofree const char **all = g_new0(const char *, count + 1);
		for (int64_t n = 0; n < count; n++)
			all[n] = files[n];
		wk.file_chooser_request_select_files(request, all);
	} else wk.file_chooser_request_cancel(request);
	g_object_unref(request);
}
static void scheme(Object *request, gpointer none) {
	Web *view = wk.uri_scheme_request_get_web_view(request);
	pk_web *w = view ? g_object_get_data(G_OBJECT(view), "pk-web") : NULL;
	if (!w || w->gone) {
		g_autoptr(GError) error = g_error_new_literal(G_IO_ERROR, G_IO_ERROR_CLOSED, "The view is gone");
		wk.uri_scheme_request_finish_error(request, error);
		return;
	}
	w->on.scheme(w->owner, wk.uri_scheme_request_get_uri(request), g_object_ref(request));
}
API void pk_web_answer(void *request, const void *bytes, int64_t length, const char *type, const char *problem) {
	if (problem) {
		g_autoptr(GError) error = g_error_new_literal(G_IO_ERROR, G_IO_ERROR_FAILED, problem);
		wk.uri_scheme_request_finish_error(request, error);
	} else {
		g_autoptr(GInputStream) stream = g_memory_input_stream_new_from_data(g_memdup2(bytes, (gsize)length), (gssize)length, g_free);
		wk.uri_scheme_request_finish(request, stream, length, type);
	}
	g_object_unref(request);
}

static Context *context(const char *folder, const char *const *schemes, int64_t count) {
	static GHashTable *all;
	if (!all)
		all = g_hash_table_new(g_str_hash, g_str_equal);
	Context *c = folder ? g_hash_table_lookup(all, folder) : NULL;
	if (!c) {
		if (folder) {
			g_autofree char *cache = g_build_filename(g_get_user_cache_dir(), "pacific-web", g_path_get_basename(folder), NULL), *cookies = g_build_filename(folder, "cookies.sqlite", NULL);
			g_mkdir_with_parents(folder, 0700);
			g_autoptr(GObject) data = g_object_new(wk.website_data_manager_get_type(), "base-data-directory", folder, "base-cache-directory", cache, NULL);
			c = wk.web_context_new_with_website_data_manager(data);
			wk.cookie_manager_set_persistent_storage(wk.web_context_get_cookie_manager(c), cookies, 1);
			g_hash_table_insert(all, g_strdup(folder), c);
		} else
			c = wk.web_context_new_ephemeral();
	}
	for (int64_t n = 0; n < count; n++) {
		g_autofree char *mark = g_strconcat("pk-scheme-", schemes[n], NULL);
		if (!g_object_get_data(c, mark)) {
			g_object_set_data(c, mark, c);
			wk.web_context_register_uri_scheme(c, schemes[n], scheme, NULL, NULL);
		}
	}
	return c;
}

API pk_web *pk_web_new(const pk_web_events *events, void *owner, const char *const *messages, int64_t message_count, const char *const *scripts, int64_t script_count, const char *const *schemes, int64_t scheme_count, const char *folder) {
	pk_web *w = g_new0(pk_web, 1);
	memcpy(&w->on, events, MIN(events->size, sizeof w->on));
	w->owner = owner;
	if (!pk_web_there()) {
		GtkWidget *label = gtk_label_new("Web pages inside apps need WebKit.\nInstall the package webkit2gtk-4.1.");
		gtk_label_set_justify(GTK_LABEL(label), GTK_JUSTIFY_CENTER);
		gtk_style_context_add_class(gtk_widget_get_style_context(label), "pk-dim");
		gtk_widget_show(label);
		w->widget = g_object_ref_sink(label);
		return w;
	}
	w->manager = wk.user_content_manager_new();
	for (int64_t n = 0; n < message_count; n++) {
		bool reply = messages[n][0] == '?';
		const char *name = messages[n]+reply;
		Handler *h = g_malloc0(sizeof *h + strlen(name) + 1);
		h->web = w;
		strcpy(h->name, name);
		g_autofree char *signal = g_strconcat(reply ? "script-message-with-reply-received::" : "script-message-received::", name, NULL);
		g_signal_connect_data(w->manager, signal, reply ? G_CALLBACK(message_reply) : G_CALLBACK(message), h, (GClosureNotify)g_free, 0);
		if (reply)
			wk.user_content_manager_register_script_message_handler_with_reply(w->manager, name, NULL);
		else
			wk.user_content_manager_register_script_message_handler(w->manager, name);
	}
	for (int64_t n = 0; n < script_count; n++) {
		void *script = wk.user_script_new(scripts[n] + 2, scripts[n][1] == 'M', scripts[n][0] == 'E', NULL, NULL);
		wk.user_content_manager_add_script(w->manager, script);
		wk.user_script_unref(script);
	}
	if (opener)
		w->view = g_object_new(wk.web_view_get_type(), "user-content-manager", w->manager, "related-view", opener->view, NULL);
	else
		w->view = g_object_new(wk.web_view_get_type(), "user-content-manager", w->manager, "web-context", context(folder, schemes, scheme_count), NULL);
	g_object_ref_sink(w->view);
	w->widget = GTK_WIDGET(w->view);
	g_object_set_data(w->view, "pk-web", w);
	/* As on a Mac, a page from a file may read the files beside it. */
	g_object_set(wk.web_view_get_settings(w->view), "allow-file-access-from-file-urls", TRUE, "allow-universal-access-from-file-urls", TRUE, "default-font-family", "Inter", "enable-smooth-scrolling", TRUE, NULL);
	g_signal_connect(w->view, "load-changed", G_CALLBACK(load_changed), w);
	g_signal_connect(w->view, "load-failed", G_CALLBACK(load_failed), w);
	g_signal_connect(w->view, "notify::title", G_CALLBACK(noticed), w);
	g_signal_connect(w->view, "notify::uri", G_CALLBACK(noticed), w);
	g_signal_connect(w->view, "notify::estimated-load-progress", G_CALLBACK(noticed), w);
	g_signal_connect(w->view, "decide-policy", G_CALLBACK(decide), w);
	g_signal_connect(w->view, "create", G_CALLBACK(create), w);
	g_signal_connect(w->view, "close", G_CALLBACK(closed), w);
	g_signal_connect(w->view, "script-dialog", G_CALLBACK(script_dialog), w);
	g_signal_connect(w->view, "run-file-chooser", G_CALLBACK(choose), w);
	g_signal_connect(w->view, "context-menu", G_CALLBACK(no_menu), w);
	gtk_widget_show(w->widget);
	return w;
}
static gboolean freed(gpointer w) { g_free(w); return G_SOURCE_REMOVE; }
API void pk_web_free(pk_web *w) {
	w->gone = true;
	if (w->view) {
		g_signal_handlers_disconnect_by_data(w->view, w);
		g_object_set_data(w->view, "pk-web", NULL);
		g_object_unref(w->manager);
	}
	gtk_widget_destroy(w->widget);
	g_object_unref(w->widget);
	g_timeout_add_seconds(10, freed, w); /* a message may still be on its way */
}
API void *pk_web_widget(pk_web *w) { return w->widget; }
API void pk_web_load(pk_web *w, const char *address) {
	if (w->view)
		wk.web_view_load_uri(w->view, address);
	else
		w->on.loading(w->owner, 4, "WebKit isn't installed");
}
API void pk_web_html(pk_web *w, const char *html, const char *base) {
	if (w->view)
		wk.web_view_load_html(w->view, html, base);
}
API void pk_web_do(pk_web *w, const char *what) {
	if (w->view)
		(!strcmp(what, "reload") ? wk.web_view_reload : !strcmp(what, "back") ? wk.web_view_go_back : !strcmp(what, "forward") ? wk.web_view_go_forward : wk.web_view_stop_loading)(w->view);
}
API char *pk_web_text(pk_web *w, const char *what) {
	if (!w->view)
		return NULL;
	const char *text = !strcmp(what, "title") ? wk.web_view_get_title(w->view) : wk.web_view_get_uri(w->view);
	return text ? strdup(text) : NULL;
}
API double pk_web_number(pk_web *w, const char *what) {
	return !w->view ? 0 : !strcmp(what, "progress") ? wk.web_view_get_estimated_load_progress(w->view) : !strcmp(what, "loading") ? wk.web_view_is_loading(w->view) : !strcmp(what, "can go back") ? wk.web_view_can_go_back(w->view) : !strcmp(what, "can go forward") ? wk.web_view_can_go_forward(w->view) : wk.web_view_get_zoom_level(w->view);
}
API void pk_web_set(pk_web *w, const char *what, double number, const char *text) {
	if (!w->view)
		return;
	if (!strcmp(what, "zoom"))
		wk.web_view_set_zoom_level(w->view, number);
	else if (!strcmp(what, "transparent"))
		wk.web_view_set_background_color(w->view, &(GdkRGBA){ 1, 1, 1, number ? 0 : 1 });
	else if (!strcmp(what, "inspector"))
		g_object_set(wk.web_view_get_settings(w->view), "enable-developer-extras", number != 0, NULL);
	else if (!strcmp(what, "agent"))
		g_object_set(wk.web_view_get_settings(w->view), "user-agent", text, NULL);
}
typedef struct { void (*done)(void *, const char *, const char *); void *data; bool body; } Run;
static void ran(GObject *view, GAsyncResult *result, gpointer data) {
	Run *r = data;
	g_autoptr(GError) error = NULL;
	g_autoptr(GObject) value = (r->body ? wk.web_view_call_async_javascript_function_finish : wk.web_view_evaluate_javascript_finish)(view, result, &error);
	g_autofree char *json = error ? NULL : json_of(value);
	if (r->done)
		r->done(r->data, json, error ? error->message : NULL);
	g_free(r);
}
API void pk_web_run(pk_web *w, const char *code, bool body, void (*done)(void *, const char *, const char *), void *data) {
	if (!w->view) {
		if (done)
			done(data, NULL, "WebKit isn't installed");
		return;
	}
	Run *r = g_new(Run, 1);
	*r = (Run){ done, data, body };
	if (body)
		wk.web_view_call_async_javascript_function(w->view, code, -1, NULL, NULL, NULL, NULL, ran, r);
	else
		wk.web_view_evaluate_javascript(w->view, code, -1, NULL, NULL, NULL, ran, r);
}
typedef struct { void (*done)(void *, pk_image *); void *data; } Picture;
static void pictured(GObject *view, GAsyncResult *result, gpointer data) {
	Picture *p = data;
	cairo_surface_t *surface = wk.web_view_get_snapshot_finish(view, result, NULL);
	pk_image *image = NULL;
	if (surface) {
		image = pk_image_surface(surface);
		cairo_surface_destroy(surface);
	}
	p->done(p->data, image);
	g_free(p);
}
API void pk_web_picture(pk_web *w, void (*done)(void *, pk_image *), void *data) {
	if (!w->view) {
		done(data, NULL);
		return;
	}
	Picture *p = g_new(Picture, 1);
	*p = (Picture){ done, data };
	wk.web_view_get_snapshot(w->view, 0, 0, NULL, pictured, p);
}
