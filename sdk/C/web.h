/* Web pages inside an app, with WebKit. The library is only loaded when an app asks for a web view, and may be missing. */
#pragma once
#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>
#ifdef __cplusplus
extern "C" {
#endif
typedef struct pk_web pk_web;
struct pk_image;

typedef struct {
	size_t size;
	/* 0 started, 1 sent on, 2 content arrives, 3 finished, 4 failed. text is the address, or why it failed */
	void (*loading)(void *owner, int32_t phase, const char *text);
	/* Title, address or progress changed. */
	void (*changed)(void *owner);
	/* May it go there? kind: 0 link, 1 form, 2 back or forward, 3 reload, 4 form again, 5 other. */
	bool (*decide)(void *owner, const char *address, int32_t kind, bool new_window);
	/* The page sent a message. With reply the page waits for pk_web_reply. */
	void (*message)(void *owner, const char *name, const char *json, void *reply);
	/* kind 0 alert, 1 question, 2 text. The answer is given with pk_web_dialog. false shows PacificKit's own box. */
	bool (*dialog)(void *owner, int32_t kind, const char *text, const char *start, void *dialog);
	/* Files for the page. pk_web_files answers. false shows PacificKit's own panel. */
	bool (*choose)(void *owner, bool several, void *request);
	/* The page opens a window. Returns a new pk_web, or NULL. */
	pk_web *(*create)(void *owner, const char *address, double width, double height);
	/* The page closed itself. */
	void (*closed)(void *owner);
	/* An address of one of the app's own schemes. pk_web_answer answers. */
	void (*scheme)(void *owner, const char *address, void *request);
} pk_web_events;

/* Whether WebKit is there. */
bool pk_web_there(void);
/* messages: names the page can send to; one that begins with "?" gets replies. scripts run in every page; the first letter is S for at its start or E for at its end, the second A for all frames or M for the main one.
 * folder keeps cookies and what pages store, NULL keeps nothing. */
pk_web *pk_web_new(const pk_web_events *, void *owner, const char *const *messages, int64_t message_count, const char *const *scripts, int64_t script_count, const char *const *schemes, int64_t scheme_count, const char *folder);
void pk_web_free(pk_web *);
/* For pk_control.widget */
void *pk_web_widget(pk_web *);
void pk_web_load(pk_web *, const char *address);
void pk_web_html(pk_web *, const char *html, const char *base);
/* what: "reload", "back", "forward", "stop" */
void pk_web_do(pk_web *, const char *what);
/* what: "title", "address", "agent". Free it with free(). */
char *pk_web_text(pk_web *, const char *what);
/* what: "progress", "loading", "can go back", "can go forward", "zoom" */
double pk_web_number(pk_web *, const char *what);
/* what: "zoom", "inspector", "agent" (text), "transparent" */
void pk_web_set(pk_web *, const char *what, double number, const char *text);
/* Runs JavaScript. done gets the result as JSON, or what went wrong. With body, code is the body of an async function. */
void pk_web_run(pk_web *, const char *code, bool body, void (*done)(void *data, const char *json, const char *problem), void *data);
void pk_web_picture(pk_web *, void (*done)(void *data, struct pk_image *), void *data);
void pk_web_reply(void *reply, const char *json, const char *problem);
void pk_web_dialog(void *dialog, bool yes, const char *text);
const char *const *pk_web_mimes(void *request);
void pk_web_files(void *request, const char *const *files, int64_t count);
void pk_web_answer(void *request, const void *bytes, int64_t length, const char *type, const char *problem);
#ifdef __cplusplus
}
#endif
