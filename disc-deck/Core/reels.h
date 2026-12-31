#pragma once
#ifdef __cplusplus
extern "C" {
#endif
/// Two reels and the tape between them. `share` is how much of the tape is on a reel, 0 to 1. The right side mirrors the left.
typedef struct { float full, empty, hubX, hubY, rollerX, rollerY, rollerR, strand; } Reels;
/// Tape has a constant thickness, so its area grows evenly, not its radius.
float reelRadius(Reels, float share);
/// The free tape from roller to reel, side -1 or 1: moved by x,y from the roller, turned by degrees, stretched.
typedef struct { float x, y, angle, stretch; } Strand;
Strand reelStrand(Reels, float radius, int side);
#ifdef __cplusplus
}
#endif
