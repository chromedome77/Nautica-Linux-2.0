/* What the browser needs of Linux that Swift can't call by itself: the database, the keychain, and coming to the front. */
#ifndef PACIFIC_BROWSER_H
#define PACIFIC_BROWSER_H
#include <sqlite3.h>
#include <stdbool.h>
#include <stdint.h>

/* Passwords of websites, in the Secret Service, locked with the person's keychain. Every call answers later, on the main thread. */
/* done gets lines: name, a tab, the password. NULL if the keychain is closed or there is none. */
void pb_keys_find(const char *site, void (*done)(void *data, const char *lines), void *data);
/* Only the sites and names, for the list in the settings: site, a tab, the name on each line. */
void pb_keys_list(void (*done)(void *data, const char *lines), void *data);
void pb_keys_keep(const char *site, const char *name, const char *password, void (*done)(void *data, bool ok), void *data);
void pb_keys_drop(const char *site, const char *name, void (*done)(void *data, bool ok), void *data);

/* Brings a GtkWindow to the front with the token that another program was given for it. */
void pb_present(void *window, const char *token);
/* Something that the desktop may ask for by name. It leaves ⌘W to an app that has "close-tab". */
void pb_action(const char *name, void (*act)(void));
#endif
