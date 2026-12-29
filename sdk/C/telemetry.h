/* telemetry.h - measurements that need a kernel or driver interface instead of a file in /proc. Nothing here needs
 * administrator rights, and nothing needs a display. These functions may be called on any thread, one at a time. */
#ifndef PACIFIC_TELEMETRY_H
#define PACIFIC_TELEMETRY_H
#include <stdbool.h>
#include <stdint.h>
#ifdef __cplusplus
extern "C" {
#endif

/* ---- graphics cards, through NVIDIA's management library. Values that a card doesn't tell are negative. ---- */
typedef struct {
	char name[96], driver[32];
	double busy, memory_busy, encoder, decoder; /* percent */
	double memory_used, memory_total;           /* bytes */
	double temperature;                         /* degrees Celsius */
	double power, power_limit;                  /* watts */
	double clock, memory_clock;                 /* MHz */
	double fan;                                 /* percent */
} pk_gpu;
typedef struct { int32_t pid, card; double busy, memory; } pk_gpu_process; /* percent, or negative; bytes, or negative */
int32_t pk_gpus(pk_gpu *cards, int32_t most);
/* since: the newest time of an earlier call, in microseconds, or 0. It is brought up to date. */
int32_t pk_gpu_processes(int32_t card, uint64_t *since, pk_gpu_process *found, int32_t most);

/* ---- open TCP connections, from the kernel's socket statistics ---- */
typedef struct { uint64_t socket, sent, received, packets_out, packets_in; } pk_connection;
int32_t pk_connections(pk_connection *found, int32_t most);

/* ---- from the system's services, as lines of "name\tvalue". A blank line ends each drive or program. Free with pk_free. ---- */
char *pk_drives(void);     /* health of every disk, from UDisks */
char *pk_keeps_awake(void); /* programs that keep the computer from sleeping, from logind */

#ifdef __cplusplus
}
#endif
#endif
