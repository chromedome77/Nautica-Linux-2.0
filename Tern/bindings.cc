// Pacific-Hybrid asks the app for 'close-tab' before sending the whole window a close request.
#include <gio/gio.h>
extern "C" __attribute__((visibility("default"))) void tern_bind_close(void (*close_tab)()) {
    auto *app = g_application_get_default();
    if (!app) return;
    g_autoptr(GSimpleAction) action = g_simple_action_new("close-tab", nullptr);
    g_signal_connect_swapped(action, "activate", G_CALLBACK(close_tab), nullptr);
    g_action_map_add_action(G_ACTION_MAP(app), G_ACTION(action));
}
