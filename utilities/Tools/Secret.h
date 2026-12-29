#include <libsecret/secret.h>
static inline const char *itemPath(SecretItem *item) { return g_dbus_proxy_get_object_path(G_DBUS_PROXY(item)); }
static inline GHashTable *attributes(void) { return g_hash_table_new_full(g_str_hash,g_str_equal,g_free,g_free); }
static inline void pair(GHashTable *table,const char *key,const char *value) { g_hash_table_insert(table,g_strdup(key),g_strdup(value)); }
static inline gboolean owned(SecretItem *item) {
    GHashTable *attrs = secret_item_get_attributes(item);
    gboolean ok = attrs && !g_strcmp0(g_hash_table_lookup(attrs,"application"),"local.nautica.Passwords");
    if (attrs) g_hash_table_unref(attrs); return ok;
}
