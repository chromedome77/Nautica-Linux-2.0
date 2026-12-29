#pragma once
#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

// All callbacks are synchronous. Strings and byte ranges are borrowed for one call.
typedef void (*DeskRow)(void *, const char *, const char *, const char *);
bool desk_catalog(const uint8_t *bytes, size_t length, bool stores, DeskRow emit, void *context);
bool desk_work_email(const uint8_t *bytes, size_t length);

enum { DeskSpawn = -1, DeskRead = -2, DeskCancelled = -3, DeskTimeout = -4, DeskTooLarge = -5 };
int desk_run(char *const argv[], char *const env[], int timeout_ms, bool (*cancelled)(void),
             void (*append)(void *, const uint8_t *, size_t), void *context);

#ifdef __cplusplus
}
#endif
