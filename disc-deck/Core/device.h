#pragma once
#ifdef __cplusplus
extern "C" {
#endif
struct pk_context;
typedef struct Device Device;
/// A solid in the space of its node. x,y,z is the middle of its back face, w,h its size across, d its depth along `axis` (0 front +z, 1 up +y, 2 right +x, 3 back -z, 4 left -x).
/// kind 0 plate, 1 plate with a hole (a,b middle, c,e size, f corner), 2 turned body (r corner of the rim, a inner radius), 3 bent sheet (a sag, along h),
/// 4 any outline with holes: `a` is where it starts in the outlines: loops, then for each loop the number of corners and x,y,radius of each. The first loop is the outside; w,h only have to hold it.
typedef struct { int node, kind, material, axis; float x, y, z, w, h, d, r, bevel, a, b, c, e, f; } Solid;
/// finish: 0 plain, 1 moulded, 2 turned metal, 3 knurled, 4 brushed, 5 wood, 6 disc, 7 perforated, 8 clear plastic: bends what is behind it at its edges, blurs it when rough, 9 wound tape. `size` is the pitch of the finish.
/// 10 a light display: `metal` columns, 40 rows of lamps, `size` and `grain` their pitch across and up, lit by lights 0 to 47. 11 a lamp, `size` is its light, 48 to 61.
typedef struct { float r, g, b, rough, metal, grain, size, glow, alpha; int finish; } Material;
/// Lettering on a rectangle facing `axis`. `size` is the height of the letters in units; weight 400 or 700; align -1, 0, 1.
typedef struct { int node, axis; float x, y, z, w, h, size, r, g, b, glow; int weight, align; const char *text; } Label;
/// How a node stands now: turned by `angle` degrees about ax,ay,az through px,py,pz, then moved. gx,gy,gz stretch it first, from the same point; 0 means 1. Parents come before their children.
typedef struct { int parent; float px, py, pz, ax, ay, az, angle, mx, my, mz, gx, gy, gz; } Pose;
/// flat 1 is the straight view of the same model. fov in degrees, distance and target in units.
typedef struct { float yaw, pitch, roll, fov, distance, tx, ty, tz, sx, sy; int flat; } Eye;
/// `reach`: how far from the middle the shadow is drawn. bare 1 leaves out the table: only the device and its shadow, see-through everywhere else.
typedef struct { float key[3], fill, ground[3], shadow, reach; int bare; } Studio;
Device *deviceCreate(const char *shaders);
const char *deviceError(void);
const char *deviceName(Device *);
int deviceSoftware(Device *);
/// Replaces the model. Returns 0 when a number can't be used.
int deviceModel(Device *, const Solid *, int, const Material *, int, const Label *, int, const float *outlines, int);
/// Pairs: how far a column is lit, in rows, and the row of the lamp that stays behind; a lamp takes its brightness, 0 to 1, from the first. 62 turns the display's colour over, 63 is the power for all glowing letters and lamps. Lights not given are off, 62 and 63 are 0 and 1.
void deviceLights(Device *, const float *pairs, int count);
int deviceText(Device *, int label, const char *text);
void deviceMaterials(Device *, const Material *, int);
/// Draws into the window's context, or only renders when `context` is null.
int deviceDraw(Device *, const Pose *, int nodes, Eye, Studio, struct pk_context *context, int x, int y, int w, int h, float density);
/// The solid under a point of the last picture, or -1. `hit` gets the place in the space of the solid's node.
int devicePick(Device *, float x, float y, float hit[3]);
/// The last picture as RGBA from the top, for tests and saving. Returns its width, or 0.
int devicePixels(Device *, unsigned char *out, int capacity, int *height);
/// Size of the last picture in the window's units, and whether it is solid at a point: not clear, and not just the shadow of a bare picture.
void deviceSize(Device *, int *w, int *h);
/// The smallest box (x, y, width, height) around the device in the last picture, without its shadow. 0 if there is none.
int deviceBounds(Device *, float box[4]);
int deviceSolid(Device *, int x, int y);
/// Keeps the last picture under a number, 0 to 15, and draws a kept one: small views that don't change.
void deviceKeep(Device *, int slot);
void deviceShow(Device *, int slot, struct pk_context *context, float x, float y, float w, float h);
void deviceFree(Device *);
#ifdef __cplusplus
}
#endif
