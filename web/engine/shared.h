// Memory that every process of the engine can read, so that a page's identity is known before its first script runs.
#pragma once
#include <cstdint>
struct Shared {
	uint32_t bars;               // 1: the engine draws the page's own scroll bar
	uint8_t identity[8192];      // of the browser with that number, by its remainder
	struct { uint32_t length; char script[32760]; } scripts[8];
};
