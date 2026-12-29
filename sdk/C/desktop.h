/* desktop.h - what a program asks of the desktop around its windows: menus with check marks and submenus, the icons of
 * installed apps, and when its pictures reached the screen. The rules of pacific.h apply here too. */
#ifndef PACIFIC_DESKTOP_H
#define PACIFIC_DESKTOP_H
#include "pacific.h"
#ifdef __cplusplus
extern "C" {
#endif

/* ---- menus ---- */
typedef struct {
	const char *title;       /* "-" is a line */
	const char *keys;        /* "cmd+shift+n" or "" */
	int32_t depth;           /* rows that follow with a greater depth are this row's submenu */
	int32_t state;           /* 0 no mark, 1 can have one, 2 has one */
	bool enabled;
} pk_menu_row;
/* Puts a menu in the menu bar, or brings the one with this title up to date. Marks and enabled rows change in place, so a menu that is open stays open. chosen gets the row's number. */
void pk_live_menu(const char *title, const pk_menu_row *rows, int64_t count, void (*chosen)(void *data, int64_t row), void *data);
/* Opens a menu under the rectangle of the content, or at the pointer when width is 0. */
void pk_menu_under(pk_window *, const pk_menu_row *rows, int64_t count, double x, double y, double width, double height, void (*chosen)(void *data, int64_t row), void *data);

/* ---- icons ---- */
/* An icon in colour as PNG, by its name in the icon theme or by its path. Free it with pk_free. NULL if there is none. */
void *pk_icon(const char *name, int32_t pixels, int64_t *length);

/* ---- when pictures reach the screen ---- */
typedef struct {
	size_t size;
	int64_t presented, dropped;        /* pictures that were shown, and those that never were */
	double mean, middle, most, worst;  /* milliseconds from the start of drawing to the screen; 95 of 100 were faster than most */
	double refresh;                    /* milliseconds between two refreshes, 0 if the desktop doesn't say */
	bool in_step, by_hardware, direct; /* shown without tearing; the time comes from the display; shown without a copy */
	double last;                       /* the newest one */
} pk_presentation;
/* Starts measuring with the first call. False if the desktop can't tell. */
bool pk_window_presentation(pk_window *, pk_presentation *, bool reset);

#ifdef __cplusplus
}
#endif
#endif
