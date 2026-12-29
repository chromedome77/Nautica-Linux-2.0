#include "browser.h"
#include <gtk/gtk.h>
#define SECRET_API_SUBJECT_TO_CHANGE
#include <libsecret/secret.h>
#include <string.h>

static const SecretSchema schema = { "org.pacific.WebBrowser.Password", SECRET_SCHEMA_NONE,
	{ { "site", SECRET_SCHEMA_ATTRIBUTE_STRING }, { "name", SECRET_SCHEMA_ATTRIBUTE_STRING }, { NULL, 0 } } };
typedef struct { void (*lines)(void *, const char *); void (*ok)(void *, bool); void *data; bool secrets; } Call;

static void found(GObject *source, GAsyncResult *result, gpointer data) {
	Call *c = data;
	g_autoptr(GError) problem = NULL;
	GList *items = secret_password_search_finish(result, &problem);
	GString *all = g_string_new(NULL);
	for (GList *i = items; i; i = i->next) {
		g_autoptr(GHashTable) about = secret_retrievable_get_attributes(i->data);
		const char *name = g_hash_table_lookup(about, "name"), *site = g_hash_table_lookup(about, "site");
		if (!c->secrets) {
			g_string_append_printf(all, "%s\t%s\n", site ? site : "", name ? name : "");
			continue;
		}
		g_autoptr(SecretValue) value = secret_retrievable_retrieve_secret_sync(i->data, NULL, NULL);
		const char *text = value ? secret_value_get_text(value) : NULL;
		if (text && !strpbrk(text, "\t\n"))
			g_string_append_printf(all, "%s\t%s\n", name ? name : "", text);
	}
	g_list_free_full(items, g_object_unref);
	c->lines(c->data, problem ? NULL : all->str);
	explicit_bzero(all->str, all->len);
	g_string_free(all, TRUE);
	g_free(c);
}
void pb_keys_find(const char *site, void (*done)(void *, const char *), void *data) {
	Call *c = g_new0(Call, 1);
	c->lines = done, c->data = data, c->secrets = true;
	secret_password_search(&schema, SECRET_SEARCH_ALL | SECRET_SEARCH_UNLOCK | SECRET_SEARCH_LOAD_SECRETS, NULL, found, c, "site", site, NULL);
}
void pb_keys_list(void (*done)(void *, const char *), void *data) {
	Call *c = g_new0(Call, 1);
	c->lines = done, c->data = data;
	secret_password_search(&schema, SECRET_SEARCH_ALL, NULL, found, c, NULL);
}
static void kept(GObject *source, GAsyncResult *result, gpointer data) {
	Call *c = data;
	c->ok(c->data, secret_password_store_finish(result, NULL));
	g_free(c);
}
void pb_keys_keep(const char *site, const char *name, const char *password, void (*done)(void *, bool), void *data) {
	Call *c = g_new0(Call, 1);
	c->ok = done, c->data = data;
	g_autofree char *label = g_strdup_printf("%s (%s)", site, name);
	secret_password_store(&schema, SECRET_COLLECTION_DEFAULT, label, password, NULL, kept, c, "site", site, "name", name, NULL);
}
static void dropped(GObject *source, GAsyncResult *result, gpointer data) {
	Call *c = data;
	c->ok(c->data, secret_password_clear_finish(result, NULL));
	g_free(c);
}
void pb_keys_drop(const char *site, const char *name, void (*done)(void *, bool), void *data) {
	Call *c = g_new0(Call, 1);
	c->ok = done, c->data = data;
	secret_password_clear(&schema, NULL, dropped, c, "site", site, "name", name, NULL);
}

void pb_present(void *window, const char *token) {
	if (token && *token)
		gtk_window_set_startup_id(GTK_WINDOW(window), token);
	gtk_window_present(GTK_WINDOW(window));
}

static void asked(GSimpleAction *action, GVariant *value, gpointer act) { ((void (*)(void))act)(); }
void pb_action(const char *name, void (*act)(void)) {
	GApplication *app = g_application_get_default();
	if (!app)
		return;
	g_autoptr(GSimpleAction) action = g_simple_action_new(name, NULL);
	g_signal_connect(action, "activate", G_CALLBACK(asked), act);
	g_action_map_add_action(G_ACTION_MAP(app), G_ACTION(action));
}
