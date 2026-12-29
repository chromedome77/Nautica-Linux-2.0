#include "World.h"
#include <PxPhysicsAPI.h>
#include <vector>
#include <cmath>
#include <algorithm>
using namespace physx;
namespace {
constexpr float hz=480, radius=.265f;
struct Engine {
    PxDefaultAllocator allocator;
    PxDefaultErrorCallback errors;
    PxFoundation *foundation=PxCreateFoundation(PX_PHYSICS_VERSION,allocator,errors);
    PxPhysics *sdk=PxCreatePhysics(PX_PHYSICS_VERSION,*foundation,PxTolerancesScale());
    PxDefaultCpuDispatcher *queue=PxDefaultCpuDispatcherCreate(0);
    PxMaterial *rubber=sdk->createMaterial(.44f,.34f,.42f);
    ~Engine(){rubber->release();queue->release();sdk->release();foundation->release();}
};
}
struct Flight {
    std::vector<Sample> path;
    float distance=0,impact=-1;
    bool hit=false;
};
float runway(Ramp r){return std::min(5.8f,1.6f/sinf(r.angle*float(M_PI/180)));}
Flight* simulate(Ramp r){
    static Engine e;
    PxSceneDesc desc(e.sdk->getTolerancesScale());
    desc.gravity=PxVec3(0,-r.gravity,0);
    desc.cpuDispatcher=e.queue;
    desc.filterShader=PxDefaultSimulationFilterShader;
    auto scene=e.sdk->createScene(desc);
    // The launch origin and landing reference are the ball's centre at deck height.
    auto deck=PxCreateStatic(*e.sdk,PxTransform(PxVec3(r.target,-radius-.145f,0)),
                             PxBoxGeometry(1.45f,.145f,1.45f),*e.rubber);
    auto ball=PxCreateDynamic(*e.sdk,PxTransform(PxIdentity),PxSphereGeometry(radius),*e.rubber,30);
    scene->addActor(*deck);scene->addActor(*ball);
    float a=r.angle*float(M_PI/180);
    ball->setRigidDynamicLockFlags(PxRigidDynamicLockFlag::eLOCK_LINEAR_Z | PxRigidDynamicLockFlag::eLOCK_ANGULAR_X | PxRigidDynamicLockFlag::eLOCK_ANGULAR_Y);
    ball->setMaxAngularVelocity(100);
    ball->setAngularVelocity(PxVec3(0,0,-r.speed/radius));
    ball->setLinearVelocity(PxVec3(r.speed*cosf(a),r.speed*sinf(a),0));
    auto flight=new Flight;
    float spin=0;
    for(int i=0;i<=hz*32;i++){
        auto p=ball->getGlobalPose().p,v=ball->getLinearVelocity();
        auto &path=flight->path;
        if(i){
            const auto &last=path.back();
            bool contact=v.y>last.vy+.01f || v.x<last.vx-.01f;
            if(!flight->distance && last.y>0 && (p.y<=0 || contact)){
                float u=p.y<=0?last.y/(last.y-p.y):0;
                flight->distance=last.x+(p.x-last.x)*u;
            }
            if(flight->impact<0 && (contact || p.y<=-2.45f)){
                flight->hit=contact;
                flight->impact=i/hz;
            }
        }
        path.push_back({p.x,p.y,v.x,v.y,spin});
        if(p.y<=-2.45f || (flight->impact>=0 && i/hz>flight->impact+2))break;
        spin+=ball->getAngularVelocity().z/hz;
        scene->simulate(1/hz);scene->fetchResults(true);
    }
    ball->release();deck->release();scene->release();
    return flight;
}
Sample sampleAt(const Flight* f,float t){
    auto &v=f->path;
    float k=std::clamp(t*hz,0.f,float(v.size()-1));
    Sample a=v[int(k)],b=v[std::min(size_t(k)+1,v.size()-1)];
    float u=k-int(k);
    return {a.x+(b.x-a.x)*u,a.y+(b.y-a.y)*u,a.vx,a.vy,a.spin+(b.spin-a.spin)*u};
}
float crossing(const Flight* f){return f->distance;}
float landing(const Flight* f){return f->impact;}
int hitDeck(const Flight* f){return f->hit;}
void releaseFlight(Flight* f){delete f;}
