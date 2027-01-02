#pragma once
#include <stdint.h>
#include <stddef.h>
#include <stdbool.h>

typedef struct {
    uint32_t offset, length;
    bool ascii;
} FileNameRow;

typedef bool (*UnicodeMatch)(const uint8_t *, size_t, const uint8_t *, size_t);

#ifdef __cplusplus
extern "C" {
#endif
size_t matching_names(const uint8_t *bytes, size_t size, const FileNameRow *rows, size_t count,
                      const uint8_t *query, size_t length, int *hits, size_t limit, UnicodeMatch unicode);
#ifdef __cplusplus
}
#endif
