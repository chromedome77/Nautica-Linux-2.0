#include "../World/World.h"
#include <algorithm>
#include <cassert>
#include <epoxy/gl.h>
#include "../World/Terrain.hpp"
#include <set>
static void terrainChecks(){
    for(int step:{1,2,4,8}){
        auto ix=wild::pattern(step);
        std::set<int> rim;
        int area=0;
        for(size_t i=0;i<ix.size();i+=3){
            int a=ix[i],b=ix[i+1],c=ix[i+2];
            for(int v:{a,b,c}){
                assert(v<wild::page);
                if(!((v%17)%16)||!((v/17)%16))rim.insert(v);
            }
            int w=(b/17-a/17)*(c%17-a%17)-(c/17-a/17)*(b%17-a%17);
            assert(w>0);area+=w;
        }
        assert(area==512 && rim.size()==64);
    }
    wild::Tile tile({0,0,12,12,4},0,0,.25,.25);
    assert(tile.select(.01f)==3 && tile.select(1e5)==0);
    assert(wild::visible(glm::mat4(1),V(0),1)&&!wild::visible(glm::mat4(1),V(4),1));
}
#include <chrono>
#include <cstdio>
#include <vector>
int main(int argc,char** argv){
    if(argc!=2)return 1;
    terrainChecks();
    auto c=coastCreate(argv[1]);
    if(!c)return 1;
    Frame f{};
    f.ramp={36,7,9.81,10};f.camera={-17,7,0,40,1,0,0,0};
    f.waves=1;f.scene=4;
    using namespace std::chrono;
    for(int mode:{0,1})for(int n:{0,4096,32768,100000}){
        f.ultra=mode;f.hour=14;f.wind=6;
        f.particles=n;
        std::vector<double> times;
        for(int i=0;i<110;i++){
            f.clock=f.cloudTime=f.windTime=f.airTime=i/60.f;
            auto start=steady_clock::now();
            coastDraw(c,f,nullptr,0,0,900,522);
            assert(glGetError()==GL_NO_ERROR);
            if(i>=10)times.push_back(duration<double,std::milli>(steady_clock::now()-start).count());
        }
        std::sort(times.begin(),times.end());
        printf("%s %6d particles   median %.2f ms   p95 %.2f ms\n",mode?"Ultra":"Classic",n,(times[49]+times[50])*.5,times[94]);
    }
    coastFree(c);
}
