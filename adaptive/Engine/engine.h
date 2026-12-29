/* engine.h - the few calls of the engine that Swift can't make well itself. Nothing here needs administrator rights or a display. */
#pragma once
#include <stdbool.h>
#include <stdint.h>
enum { PAE_WORDS = 16 }; /* 1024 processors */

void pk_free(void *p); /* for telemetry.h */

/* Which processors a program may use, for all of its threads. They return how many threads were read or changed, or -1. */
int32_t pae_affinity_get(int32_t pid, uint64_t mask[PAE_WORDS]);  /* of its first thread */
int32_t pae_affinity_set(int32_t pid, const uint64_t from[PAE_WORDS], const uint64_t to[PAE_WORDS]); /* only threads that have from */
bool pae_is_mine(int32_t pid);
uint64_t pae_started(int32_t pid); /* clock ticks since the computer started, or 0: a number can be given to a new program */
int32_t pae_group(int32_t pid);
double pae_used(int32_t pid); /* seconds of processor time, with that of its children that ended */

/* The kernel says when programs waited for longer than stall within window (microseconds). A descriptor for pae_wait, or -1. */
int32_t pae_pressure(const char *what, int32_t stall, int32_t window);
int32_t pae_watch(const char *folder); /* files that were changed in this folder */
/* Sleeps until one of them says something, or for that many milliseconds. Returns a bit for each, 0 after the time. The first is
 * that of pae_watch. The others are those of pae_pressure, which always look as if there was something to read: only their alarm counts. */
uint32_t pae_wait(const int32_t *descriptors, int32_t count, int32_t milliseconds);

/* power-profiles-daemon. It gives the profile back by itself when this program ends, however it ends. 0 if it was refused. */
uint32_t pae_power_hold(const char *profile);
void pae_power_release(uint32_t cookie);
char *pae_power_now(void); /* free with pk_free */

/* Other programs. Foundation's Process needs an internet socket to notice an end, and the service may not have one: it then waits forever.
 * The program gets no input, its output goes into a pipe, and its errors nowhere. It is in a group of its own. bound: it ends with this
 * program. Returns its number, or -1 if it can't be started. */
int32_t pae_start(const char *const *words, const char *folder, bool bound, int32_t *output);
/* Reads what it says and waits for its end, at most that long. Then it is ended, with all that it started. Returns the text, for pk_free.
 * status: how it ended, 128 and the signal, or -1 if the time was over. */
char *pae_finish(int32_t pid, int32_t output, int32_t milliseconds, int32_t *status);

void pae_calm(void);                /* this program may be woken up a little late, together with others */
void pae_tell(const char *state);   /* to systemd, for its watchdog */
bool pae_save(const char *path, const char *text); /* whole or not at all, and on the disk when it returns */
bool pae_append(const char *path, const char *line);
double pae_probe(int32_t rounds);   /* how long small steps after a short sleep take, in ms: 95 of 100 are faster */
/* Keeps that many threads busy until the program gets SIGTERM, then says how much was done in a second and how many answers were wrong.
 * pae_mark asks it for a line with the time in ms and what was done until then. */
void pae_mark(int32_t pid);
/* Works like a desktop that shows 120 pictures in a second, until SIGTERM. Then it says how many there were, and how many came late,
 * and the same for each mark. */
int32_t pae_pictures(void);
int32_t pae_work(int32_t threads);
