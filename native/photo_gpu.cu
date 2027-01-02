// Preview's colours on an NVIDIA card. The same steps, in the same order and precision, as colours() in photo_engine.py,
// which stays the reference. Only pixels and tables of numbers come in here, never a file.
#include <cuda_runtime.h>
#include <cstddef>
#include <cstdint>

#define API extern "C" __attribute__((visibility("default")))
#define TRY(call) do { const cudaError_t e=(call); if(e!=cudaSuccess) return int(e); } while(0)

constexpr int STEPS=16384, REGIONS=2048;
constexpr float TOP=2.f, WR=.2126f, WG=.7152f, WB=.0722f;

struct Recipe {             // photo_gpu.py fills in the same order
    int width,height,deep_in,deep_out;
    int tones,map,mapWidth,mapHeight,points,look;       // tones: use the table. map: Shadows, Highlights or Clarity
    float noiseTone,noiseColour,clarity,regions,saturation,vibrance,sharpness,vignette;
    float m[6],det,frameWidth,frameHeight,crop[4];
};              // deep_out: 0 for 8 bits, 1 for 16 bits, 2 for the screen: BGRA in its own colours, 3: the same as RGBA
struct Tables {             // on the card
    const float *first,*neutral,*tones,*regions,*a,*b;
    const double *x,*y;
};

__device__ inline float clip(float v,float low,float high) {return fminf(fmaxf(v,low),high);}
__device__ inline int edge(int v,int n) {return v<0 ? 0:v>=n ? n-1:v;}
__device__ inline float bright(float3 c) {return c.x*WR+c.y*WG+c.z*WB;}

__device__ int3 number(const void* pixels,int deep,size_t at) {
    if (deep) {const uint16_t* p=(const uint16_t*)pixels+at*3; return make_int3(p[0],p[1],p[2]);}
    const uint8_t* p=(const uint8_t*)pixels+at*3; return make_int3(p[0],p[1],p[2]);
}
__global__ void enter(const void* pixels,float3* rgb,Recipe r,Tables t) {
    const int x=blockIdx.x*blockDim.x+threadIdx.x, y=blockIdx.y*blockDim.y+threadIdx.y;
    if (x>=r.width || y>=r.height) return;
    const size_t at=size_t(y)*r.width+x;
    const int3 n=number(pixels,r.deep_in,at);
    const int count=r.deep_in ? 65536:256;
    rgb[at]=make_float3(t.first[n.x],t.first[count+n.y],t.first[2*count+n.z]);
}
// Which plane: brightness, or how far red or blue is from it.
__global__ void split(const float3* rgb,float* plane,int which,int w,int h) {
    const int x=blockIdx.x*blockDim.x+threadIdx.x, y=blockIdx.y*blockDim.y+threadIdx.y;
    if (x>=w || y>=h) return;
    const size_t at=size_t(y)*w+x;
    const float l=bright(rgb[at]);
    plane[at]=which==0 ? l:(which==1 ? rgb[at].x:rgb[at].z)-l;
}
__global__ void soften(const float* in,float* out,int step,int across,int w,int h) {
    const int x=blockIdx.x*blockDim.x+threadIdx.x, y=blockIdx.y*blockDim.y+threadIdx.y;
    if (x>=w || y>=h) return;
    auto v=[&](int by) {return across ? in[size_t(y)*w+edge(x+by,w)]:in[size_t(edge(y+by,h))*w+x];};
    out[size_t(y)*w+x]=v(0)*.375f+(v(-step)+v(step))*.25f+(v(-2*step)+v(2*step))*.0625f;
}
// Small differences go, large ones stay.
__global__ void keep(const float* rest,const float* soft,float* kept,float limit,int first,int w,int h) {
    const int x=blockIdx.x*blockDim.x+threadIdx.x, y=blockIdx.y*blockDim.y+threadIdx.y;
    if (x>=w || y>=h) return;
    const size_t at=size_t(y)*w+x;
    const float fine=rest[at]-soft[at];
    kept[at]=(first ? 0.f:kept[at])+copysignf(fmaxf(fabsf(fine)-limit,0.f),fine);
}
__global__ void join(float3* rgb,const float* l,const float* red,const float* blue,int w,int h) {
    const int x=blockIdx.x*blockDim.x+threadIdx.x, y=blockIdx.y*blockDim.y+threadIdx.y;
    if (x>=w || y>=h) return;
    const size_t at=size_t(y)*w+x;
    const float r=l[at]+red[at], b=l[at]+blue[at];
    rgb[at]=make_float3(r,(l[at]-WR*r-WB*b)/WG,b);
}
__global__ void add(float* sum,const float* more,int w,int h) {
    const int x=blockIdx.x*blockDim.x+threadIdx.x, y=blockIdx.y*blockDim.y+threadIdx.y;
    if (x<w && y<h) sum[size_t(y)*w+x]+=more[size_t(y)*w+x];
}
// The soft map, enlarged as Pillow does it: linear between the middles of its pixels.
__device__ float enlarged(const float* map,int mw,int mh,int w,int h,int x,int y) {
    const double px=(x+.5)*mw/w-.5, py=(y+.5)*mh/h-.5;
    const int x0=int(floor(px)), y0=int(floor(py));
    const float fx=float(px-x0), fy=float(py-y0);
    auto at=[&](int i,int j) {return map[size_t(edge(j,mh))*mw+edge(i,mw)];};
    const float top=at(x0,y0)*(1-fx)+at(x0+1,y0)*fx, low=at(x0,y0+1)*(1-fx)+at(x0+1,y0+1)*fx;
    return top*(1-fy)+low*fy;
}
__device__ float after(double v,const double* x,const double* y,int n) {
    if (v<=x[0]) return float(y[0]);
    if (v>=x[n-1]) return float(y[n-1]);
    int low=0, high=n-1;
    while (high-low>1) {const int mid=(low+high)/2; if (x[mid]<=v) low=mid; else high=mid;}
    return float(y[low]+(y[high]-y[low])/(x[high]-x[low])*(v-x[low]));
}
__global__ void tones(const void* pixels,float3* rgb,Recipe r,Tables t) {
    const int x=blockIdx.x*blockDim.x+threadIdx.x, y=blockIdx.y*blockDim.y+threadIdx.y;
    if (x>=r.width || y>=r.height) return;
    const size_t at=size_t(y)*r.width+x;
    float3 c=rgb[at];
    if (r.map) {
        const int3 n=number(pixels,r.deep_in,at);
        const int count=r.deep_in ? 65536:256;
        const float neutral=t.neutral[n.x]*WR+t.neutral[count+n.y]*WG+t.neutral[2*count+n.z]*WB;
        const float ground=after(enlarged(t.a,r.mapWidth,r.mapHeight,r.width,r.height,x,y)*neutral
                                 +enlarged(t.b,r.mapWidth,r.mapHeight,r.width,r.height,x,y),t.x,t.y,r.points);
        if (r.clarity!=0) {
            const float l=bright(c), off=fabsf(2*l-1);
            const float more=(l-ground)*r.clarity*clip(1-off*off*off,0,1);
            c.x+=more; c.y+=more; c.z+=more;
        }
        if (r.regions!=0) {
            const float by=t.regions[int(clip(ground*((REGIONS-1)/TOP),0,REGIONS-1))];
            c.x*=by; c.y*=by; c.z*=by;
        }
    }
    if (r.tones) {
        auto tone=[&](float v) {return t.tones[int(clip(v*((STEPS-1)/TOP)+.5f,0,STEPS-1))];};
        c=make_float3(tone(c.x),tone(c.y),tone(c.z));
    } else c=make_float3(clip(c.x,0,1),clip(c.y,0,1),clip(c.z,0,1));
    if (r.saturation!=1 || r.vibrance!=0) {
        const float l=bright(c);
        float by=r.saturation;
        if (r.vibrance!=0) {
            const float strong=fmaxf(c.x,fmaxf(c.y,c.z))-fminf(c.x,fminf(c.y,c.z));
            by=r.saturation*(1+r.vibrance*(1-strong)*(r.vibrance>0 ? .9f:.8f));
        }
        c=make_float3(l+(c.x-l)*by,l+(c.y-l)*by,l+(c.z-l)*by);
    }
    switch (r.look) {       // the order of LOOKS
    case 2: c.x*=1.06f; c.z*=.86f; break;
    case 3: c.x*=.90f; c.z*=1.08f; break;
    case 4: c=make_float3(.07f+c.x*.86f,.07f+c.y*.86f,.07f+c.z*.86f); break;
    case 5: case 6: case 7: {
        float l=clip(c.x*.35f+c.y*.5f+c.z*.15f,0,1);
        if (r.look==6) l=l<.5f ? .5f*powf(2*l,1.7f):1-.5f*powf(2-2*l,1.7f);
        c=r.look==7 ? make_float3(powf(l,.86f),l,powf(l,1.22f)):make_float3(l,l,l);
    }}
    rgb[at]=c;
}
__global__ void leave(const float3* rgb,const float* light,const float* soft,void* out,Recipe r,const uint8_t* screen,uint32_t* bars) {
    const int x=blockIdx.x*blockDim.x+threadIdx.x, y=blockIdx.y*blockDim.y+threadIdx.y;
    if (x>=r.width || y>=r.height) return;
    const size_t at=size_t(y)*r.width+x;
    float3 c=rgb[at];
    if (r.sharpness>0) {
        float fine=light[at]-soft[at];
        fine*=clip(fabsf(fine)*60,0,1);
        const float more=clip(fine,-.12f,.12f)*r.sharpness;
        c.x+=more; c.y+=more; c.z+=more;
    }
    if (r.vignette!=0) {
        const float X=x+.5f-r.m[2], Y=y+.5f-r.m[5];
        float u=(r.m[4]*X-r.m[1]*Y)/r.det/r.frameWidth, v=(-r.m[3]*X+r.m[0]*Y)/r.det/r.frameHeight;
        u=(u-(r.crop[0]+r.crop[2])/2)/(r.crop[2]-r.crop[0])*2; v=(v-(r.crop[1]+r.crop[3])/2)/(r.crop[3]-r.crop[1])*2;
        const float far=clip((sqrtf(u*u+v*v)/1.41421356237f-.35f)/.65f,0,1.2f);
        const float by=1+r.vignette*far*far*(3-2*clip(far,0,1))*.75f;
        c.x*=by; c.y*=by; c.z*=by;
    }
    if (r.deep_out>=2) {
        int n[3]={int(clip(c.x,0,1)*255+.5f),int(clip(c.y,0,1)*255+.5f),int(clip(c.z,0,1)*255+.5f)};
        const int sx=max(1,r.width/400), sy=max(1,r.height/400);        // the histogram takes the same few pixels as the processor's
        if (x%sx==0 && y%sy==0) {
            atomicAdd(bars+(n[0]>>1),1u); atomicAdd(bars+128+(n[1]>>1),1u); atomicAdd(bars+256+(n[2]>>1),1u);
        }
        if (screen) {
            const uint8_t* p=screen+3*(size_t(n[0])<<16|n[1]<<8|n[2]);
            n[0]=p[0]; n[1]=p[1]; n[2]=p[2];
        }
        const int red=r.deep_out==2 ? 0:2;
        ((uint32_t*)out)[at]=0xff000000u|uint32_t(n[red])<<16|uint32_t(n[1])<<8|uint32_t(n[2-red]);
        return;
    }
    const float full=r.deep_out ? 65535.f:255.f, v[3]={c.x,c.y,c.z};
    for (int i=0;i<3;++i) {
        const float n=clip(v[i],0,1)*full+.5f;
        if (r.deep_out) ((uint16_t*)out)[at*3+i]=uint16_t(n); else ((uint8_t*)out)[at*3+i]=uint8_t(n);
    }
}

// ---------------------------------------------------------------- memory
struct Memory {             // grows when needed, and is only given back on request
    void* at=nullptr; size_t size=0;
    int want(size_t n) {
        if (n<=size) return 0;
        drop();
        TRY(cudaMalloc(&at,n));
        size=n; return 0;
    }
    void drop() {if (at) cudaFree(at); at=nullptr; size=0;}
};
static Memory source[2],work[6],extra,numbers,result,columns,screen;      // work: colours, then five planes
static int wide[2],high[2],depth[2];

static void drop_work() {for (auto& m:work) m.drop(); extra.drop(); result.drop();}

API int photo_start() {
    int n=0; TRY(cudaGetDeviceCount(&n));
    if (n<1) return int(cudaErrorNoDevice);
    void* p; TRY(cudaMalloc(&p,1<<20)); cudaFree(p);
    return 0;
}
API const char* photo_error(int code) {return cudaGetErrorString(cudaError_t(code));}
API size_t photo_recipe() {return sizeof(Recipe);}
// Gives all memory back, when no photo is open any more.
API void photo_rest() {cudaDeviceSynchronize(); drop_work(); numbers.drop(); columns.drop(); screen.drop(); for (int i=0;i<2;++i) {source[i].drop(); wide[i]=0;}}

API int photo_load(int slot,const void* pixels,size_t length,int w,int h,int deep) {
    if (slot<0 || slot>1 || !pixels || w<1 || h<1 || length!=size_t(w)*h*(deep ? 6:3)) return int(cudaErrorInvalidValue);
    wide[slot]=0; source[slot].drop();
    if (int e=source[slot].want(length)) return e;
    TRY(cudaMemcpy(source[slot].at,pixels,length,cudaMemcpyHostToDevice));
    wide[slot]=w; high[slot]=h; depth[slot]=deep;
    return 0;
}

// Memory that the card may write to directly, for the pictures of the screen, whose places are used again and again.
API int photo_pin(void* at,size_t length) {return int(cudaHostRegister(at,length,cudaHostRegisterDefault));}
API int photo_unpin(void* at) {return int(cudaHostUnregister(at));}
// The screen's own colour for each of the 256*256*256 colours. Anything shorter is visibly wrong in dark tones.
API int photo_screen(const uint8_t* colours,size_t length) {
    if (!colours || length!=size_t(3)<<24) return int(cudaErrorInvalidValue);
    if (int e=screen.want(length)) return e;
    TRY(cudaMemcpy(screen.at,colours,length,cudaMemcpyHostToDevice));
    return 0;
}

static int softened(float* in,float* half,float* out,int step,dim3 blocks,dim3 threads,int w,int h) {
    soften<<<blocks,threads>>>(in,half,step,0,w,h);
    soften<<<blocks,threads>>>(half,out,step,1,w,h);
    return int(cudaGetLastError());
}

// tables: first (3 tables), neutral (3 tables), tones, regions, map a, map b. steps: x and y of the steps.
// For the screen also shown, whether to use the colours of photo_screen, and bars, which gets the histogram: three times 128 columns.
API int photo_run(int slot,const Recipe* wish,const float* tables,size_t tableLength,const double* steps,size_t stepLength,void* out,size_t length,
                  int shown,uint32_t* bars) {
    if (slot<0 || slot>1 || !wish || !tables || !steps || !out || !wide[slot]) return int(cudaErrorInvalidValue);
    Recipe r=*wish;
    const int w=wide[slot], h=high[slot], count=depth[slot] ? 65536:256;
    if (r.width!=w || r.height!=h || r.deep_in!=depth[slot] || r.mapWidth<1 || r.mapHeight<1 || r.mapWidth>4096 || r.mapHeight>4096
        || r.points<2 || r.points>4096 || r.look<0 || r.look>7 || r.deep_out<0 || r.deep_out>3 || (r.deep_out>=2 && !bars)
        || (shown && !screen.at)) return int(cudaErrorInvalidValue);
    const size_t area=size_t(w)*h, map=size_t(r.mapWidth)*r.mapHeight, floats=size_t(count)*6+STEPS+REGIONS+2*map;
    if (tableLength!=floats || stepLength!=size_t(r.points)*2 || length!=area*(r.deep_out>=2 ? 4:r.deep_out ? 6:3)) return int(cudaErrorInvalidValue);
    // Doubles first, so that they stay aligned.
    if (int e=numbers.want(stepLength*8+floats*4)) return e;
    double* d=(double*)numbers.at; float* f=(float*)(d+stepLength);
    TRY(cudaMemcpy(d,steps,stepLength*8,cudaMemcpyHostToDevice));
    TRY(cudaMemcpy(f,tables,floats*4,cudaMemcpyHostToDevice));
    const Tables t={f,f+3*count,f+6*count,f+6*count+STEPS,f+6*count+STEPS+REGIONS,f+6*count+STEPS+REGIONS+map,d,d+r.points};
    const bool quiet=r.noiseTone>0 || r.noiseColour>0;
    const int planes=quiet ? 5:r.sharpness>0 ? 3:0;
    int e=work[0].want(area*sizeof(float3));
    for (int i=0;i<planes && !e;++i) e=work[i+1].want(area*4);
    if (!e) e=result.want(length);
    if (e) {drop_work(); return e;}
    float3* rgb=(float3*)work[0].at;
    float* p[5]; for (int i=0;i<5;++i) p[i]=(float*)work[i+1].at;
    const dim3 threads(16,16), blocks((w+15)/16,(h+15)/16);
    enter<<<blocks,threads>>>(source[slot].at,rgb,r,t);
    if (quiet) {
        // p[0..2] become brightness, red and blue without noise; p[3] and p[4] help. One more is the place for the softer copy.
        if (int e=extra.want(area*4)) {drop_work(); return e;}
        float* soft=(float*)extra.at;
        for (int n=0;n<3;++n) {
            float* rest=p[3]; float* next=soft;
            split<<<blocks,threads>>>(rgb,rest,n,w,h);
            for (int level=0;level<(n ? 3:2);++level) {
                if (int e=softened(rest,p[4],next,1<<level,blocks,threads,w,h)) return e;
                const float limit=n ? r.noiseColour:r.noiseTone/(level ? 1.6f:1.f);
                keep<<<blocks,threads>>>(rest,next,p[n],limit,level==0,w,h);
                float* old=rest; rest=next; next=old;
            }
            add<<<blocks,threads>>>(p[n],rest,w,h);
        }
        join<<<blocks,threads>>>(rgb,p[0],p[1],p[2],w,h);
    }
    tones<<<blocks,threads>>>(source[slot].at,rgb,r,t);
    if (r.sharpness>0) {
        split<<<blocks,threads>>>(rgb,p[0],0,w,h);
        if (int e=softened(p[0],p[2],p[1],1,blocks,threads,w,h)) return e;
    }
    const size_t bytes=3*128*4;
    if (int e=columns.want(bytes)) return e;
    TRY(cudaMemset(columns.at,0,bytes));
    leave<<<blocks,threads>>>(rgb,p[0],p[1],result.at,r,shown ? (const uint8_t*)screen.at:nullptr,(uint32_t*)columns.at);
    TRY(cudaGetLastError());
    TRY(cudaMemcpy(out,result.at,length,cudaMemcpyDeviceToHost));
    if (r.deep_out>=2) TRY(cudaMemcpy(bars,columns.at,bytes,cudaMemcpyDeviceToHost));
    if (slot==1) drop_work();       // a whole photo needs a lot, and seldom
    return 0;
}
