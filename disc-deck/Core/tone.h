#pragma once
#ifdef __cplusplus
extern "C" {
#endif
/// What an amplifier does to the sound. All zero leaves every sample as it is. balance -1 to 1, bass, treble and loud in dB, low and high cut in Hz,
/// tape 0 plain, 1 the shorter 70 µs playback curve (softer treble), 2 gentle saturation.
typedef struct { float balance, bass, treble, loud, low, high; int tape; } Sound;
typedef struct Tone Tone;
Tone *toneCreate(void);
/// Stereo at 48000 Hz, in place. Changes glide, so that a turning knob doesn't click.
void toneRun(Tone *, Sound, float *stereo, int frames);
void toneFree(Tone *);
/// Loudness in dB of `count` bands, evenly spaced by ear from `low` to `high` Hz. A full sine gives 0. `n` samples, a power of two.
void toneBands(const float *mono, int n, float low, float high, float *out, int count);
#ifdef __cplusplus
}
#endif
