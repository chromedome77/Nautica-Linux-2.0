#pragma once
#ifdef __cplusplus
extern "C" {
#endif
struct pk_context;
typedef struct Flight Flight;
typedef struct Coast Coast;
typedef struct {float x,y,vx,vy,spin;} Sample;
typedef struct {float angle,speed,gravity,target;} Ramp;
typedef struct {float yaw,pitch,roll,fov,zoom,panX,panY; int view; float x,y,z; int focused;} Camera;
typedef struct {
    Ramp ramp;
    Camera camera;
    Sample ball;
    float airTime,clock,waves,sunset,impactTime,impactX;
    int particles,showPath,rain,hit;
    int scene;float burn;int ultra;float hour,cloudTime,windTime,wind;
} Frame;
typedef struct {int type;float x,y,z,scale;} Prop;
void coastProps(Coast*,const Prop*,int count);
typedef struct {float x,y;} Point2;
float runway(Ramp ramp);
Flight* simulate(Ramp ramp);
Sample sampleAt(const Flight*,float time);
float crossing(const Flight*);
float landing(const Flight*);
int hitDeck(const Flight*);
void releaseFlight(Flight*);
Coast* coastCreate(const char* assets);
const char* coastDevice(Coast*);
void coastDraw(Coast*,Frame frame,struct pk_context*,int x,int y,int w,int h);
Point2 projectXY(Coast*,float x,float y);
int coastPreview(Coast*,Frame frame,const char *path);
void coastFree(Coast*);
#ifdef __cplusplus
}
#endif
