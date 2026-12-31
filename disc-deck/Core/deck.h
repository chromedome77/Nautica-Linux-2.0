#pragma once
#include "tone.h"
#ifdef __cplusplus
extern "C" {
#endif
/// Plays one file at a time. ffmpeg decodes in a process of its own, PulseAudio's interface (PipeWire here) plays. All calls return at once.
typedef struct Deck Deck;
Deck *deckCreate(void);
void deckPlay(Deck *, const char *path, double from);
void deckPause(Deck *, int paused);
void deckStop(Deck *);
void deckVolume(Deck *, float volume);
double deckTime(Deck *);
float deckLevel(Deck *);
/// Bass, balance, filters and the rest. Used from the next block on.
void deckSound(Deck *, Sound);
/// What is heard at this moment, after the tone controls and before the volume: the loudness of `count` bands from 50 to 16000 Hz, and of left and right, in dB. 0 when nothing plays.
int deckScope(Deck *, float *bands, int count, float sides[2]);
/// 0 stopped, 1 playing, 2 paused, 3 reached the end, 4 the file can't be read, 5 no sound output.
int deckState(Deck *);
void deckFree(Deck *);
#ifdef __cplusplus
}
#endif
