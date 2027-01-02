// Only the separately enabled action channel is duplex. No text, keycodes or coordinates as input.
#pragma once
#include <stdint.h>
#include <time.h>
typedef struct {
    uint64_t frame, slot, deadline;
} ControlPress;
static inline uint64_t control_time(void) {
    struct timespec now;
    clock_gettime(CLOCK_MONOTONIC,&now);
    return (uint64_t)now.tv_sec*1000 + now.tv_nsec/1000000;
}
