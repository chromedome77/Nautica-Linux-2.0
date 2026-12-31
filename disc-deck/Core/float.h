#pragma once
#include "device.h"
#ifdef __cplusplus
extern "C" {
#endif
struct pk_window;
/// For a device without a window around it. The pointer belongs to the window only where the last picture is solid; everything else, the shadow too, is for what lies behind.
/// The picture lies at x, y in the window. `also`: another area for the pointer (x, y, width, height), or null.
void floatShape(struct pk_window *, Device *, int x, int y, const float *also);
/// Size of the screen the window is on.
void floatScreen(struct pk_window *, int *w, int *h);
/// Whether windows made from now on get the kit's frame and shadow. It has to be known before the window exists: changed later, GTK moves the content by the old shadow's width.
void floatFrame(int on);
/// The window follows the pointer until the button is up. Call it while a press or a drag is handled.
void floatCarry(struct pk_window *);
/// Puts a window that was just shown into the layer in front of all others, also of a full-screen desktop, at x, y (or, if they are below 0, in the middle). For good: to leave it, make a new window.
void floatFront(struct pk_window *, int x, int y, int w, int h);
/// How far a window in front is from its own left side to the right side of the screen. Plenty for other windows, whose place nobody knows.
int floatRoom(struct pk_window *);
/// Lets this app's dialogs lie over a window in front while they are open.
void floatYield(struct pk_window *, int on);
/// Moves a window in front by x, y, keeping a part on the screen, and gives its new place back.
void floatMove(struct pk_window *, int *x, int *y);
#ifdef __cplusplus
}
#endif
