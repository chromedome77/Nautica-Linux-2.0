// The parts of the tests that the processor and the graphics card run from the same text, so that both do the same work.
// It is C++ for the processor and OpenCL C for the graphics card.
#ifdef __OPENCL_VERSION__
#define ON_GPU 1
#define FAR __global
#define FIXED __constant
#define ROOT sqrt
#define RISE pow
#else
#define ON_GPU 0
#define FAR
#define FIXED static const
#define ROOT __builtin_sqrtf
#define RISE __builtin_powf
#endif

// ---------------------------------------------------------------- SHA-256 of 1 KB messages
FIXED unsigned int SHA_K[64] = {
    0x428a2f98,0x71374491,0xb5c0fbcf,0xe9b5dba5,0x3956c25b,0x59f111f1,0x923f82a4,0xab1c5ed5,0xd807aa98,0x12835b01,0x243185be,0x550c7dc3,0x72be5d74,0x80deb1fe,0x9bdc06a7,0xc19bf174,
    0xe49b69c1,0xefbe4786,0x0fc19dc6,0x240ca1cc,0x2de92c6f,0x4a7484aa,0x5cb0a9dc,0x76f988da,0x983e5152,0xa831c66d,0xb00327c8,0xbf597fc7,0xc6e00bf3,0xd5a79147,0x06ca6351,0x14292967,
    0x27b70a85,0x2e1b2138,0x4d2c6dfc,0x53380d13,0x650a7354,0x766a0abb,0x81c2c92e,0x92722c85,0xa2bfe8a1,0xa81a664b,0xc24b8b70,0xc76c51a3,0xd192e819,0xd6990624,0xf40e3585,0x106aa070,
    0x19a4c116,0x1e376c08,0x2748774c,0x34b0bcb5,0x391c0cb3,0x4ed8aa4a,0x5b9cca4f,0x682e6ff3,0x748f82ee,0x78a5636f,0x84c87814,0x8cc70208,0x90befffa,0xa4506ceb,0xbef9a3f7,0xc67178f2};

#define TURN(x,n) (((x)>>(n))|((x)<<(32-(n))))

static inline void sha_block(unsigned int* h, unsigned int* w) {
    unsigned int a=h[0],b=h[1],c=h[2],d=h[3],e=h[4],f=h[5],g=h[6],i=h[7];
    for (int t=0; t<64; ++t) {
        if (t>=16) {
            unsigned int p=w[(t+1)&15], q=w[(t+14)&15];
            w[t&15]+=(TURN(p,7)^TURN(p,18)^(p>>3))+w[(t+9)&15]+(TURN(q,17)^TURN(q,19)^(q>>10));
        }
        unsigned int x=i+(TURN(e,6)^TURN(e,11)^TURN(e,25))+((e&f)^(~e&g))+SHA_K[t]+w[t&15];
        unsigned int y=(TURN(a,2)^TURN(a,13)^TURN(a,22))+((a&b)^(a&c)^(b&c));
        i=g; g=f; f=e; e=d+x; d=c; c=b; b=a; a=x+y;
    }
    h[0]+=a; h[1]+=b; h[2]+=c; h[3]+=d; h[4]+=e; h[5]+=f; h[6]+=g; h[7]+=i;
}

// words are the message's 32-bit words, first byte highest. blocks of 64 bytes, then the padding.
static inline void sha_message(FAR const unsigned int* words, int blocks, unsigned int* h) {
    unsigned int w[16];
    h[0]=0x6a09e667; h[1]=0xbb67ae85; h[2]=0x3c6ef372; h[3]=0xa54ff53a; h[4]=0x510e527f; h[5]=0x9b05688c; h[6]=0x1f83d9ab; h[7]=0x5be0cd19;
    for (int n=0; n<blocks; ++n) {
        for (int t=0; t<16; ++t) w[t]=words[n*16+t];
        sha_block(h,w);
    }
    for (int t=0; t<16; ++t) w[t]=0;
    w[0]=0x80000000u; w[15]=(unsigned int)blocks*512u;
    sha_block(h,w);
}

// ---------------------------------------------------------------- ray tracing: 27 mirroring balls over a chequered floor
typedef struct { float x,y,z; } V;
static inline V v3(float x,float y,float z) { V v; v.x=x; v.y=y; v.z=z; return v; }
static inline V add(V a,V b) { return v3(a.x+b.x,a.y+b.y,a.z+b.z); }
static inline V sub(V a,V b) { return v3(a.x-b.x,a.y-b.y,a.z-b.z); }
static inline V mul(V a,float s) { return v3(a.x*s,a.y*s,a.z*s); }
static inline float dot3(V a,V b) { return a.x*b.x+a.y*b.y+a.z*b.z; }
static inline V unit(V a) { return mul(a,1.0f/ROOT(dot3(a,a))); }

#define BALLS 27
static inline V ball(int n) { return v3((float)(n%3)*2.2f-2.2f,(float)(n/9)*1.9f+0.2f,(float)(n/3%3)*2.2f+4.0f); }

// The distance to the nearest ball, or a large number. which is the ball.
static inline float nearest(V from, V way, float far_end, int* which) {
    float best=far_end;
    *which=-1;
    for (int n=0; n<BALLS; ++n) {
        V to=sub(ball(n),from);
        float along=dot3(to,way), off=dot3(to,to)-along*along;
        if (along>0.0f && off<0.81f) {
            float t=along-ROOT(0.81f-off);
            if (t>0.001f && t<best) { best=t; *which=n; }
        }
    }
    return best;
}

static inline V ray_colour(float px, float py) {      // px and py go from -1 to 1 over the height
    V from=v3(0.0f,2.2f,-3.5f), way=unit(v3(px,py-0.08f,1.6f)), light=unit(v3(-0.5f,0.9f,-0.55f));
    V got=v3(0.0f,0.0f,0.0f);
    float share=1.0f;
    for (int depth=0; depth<5; ++depth) {
        int n;
        float floor_at=way.y<-0.0001f?(-0.9f-from.y)/way.y:1e9f;
        float t=nearest(from,way,floor_at<200.0f?floor_at:200.0f,&n);
        if (n<0 && floor_at>=200.0f) {                // the sky
            float up=way.y>0.0f?way.y:0.0f;
            got=add(got,mul(v3(0.75f-0.45f*up,0.85f-0.3f*up,1.0f),share));
            break;
        }
        V at=add(from,mul(way,t)), normal, paint;
        float mirror;
        if (n>=0) {
            normal=mul(sub(at,ball(n)),1.0f/0.9f);
            paint=v3(0.3f+0.3f*(float)(n%3),0.3f+0.3f*(float)(n/3%3),0.3f+0.3f*(float)(n/9));
            mirror=0.45f;
        } else {
            int cx=(int)(at.x+1000.0f), cz=(int)(at.z+1000.0f);
            normal=v3(0.0f,1.0f,0.0f);
            paint=((cx+cz)&1)?v3(0.85f,0.85f,0.85f):v3(0.25f,0.25f,0.3f);
            mirror=0.15f;
        }
        int blocked;
        float lit=dot3(normal,light), shine=0.0f;
        if (lit>0.0f) {
            nearest(at,light,100.0f,&blocked);
            if (blocked>=0) lit=0.0f;
            else {
                float r=dot3(sub(mul(normal,2.0f*dot3(normal,light)),light),mul(way,-1.0f));
                if (r>0.0f) { r*=r; r*=r; r*=r; r*=r; r*=r; shine=r*0.6f; }
            }
        } else lit=0.0f;
        got=add(got,mul(add(mul(paint,0.12f+0.88f*lit),v3(shine,shine,shine)),share*(1.0f-mirror)));
        share*=mirror;
        way=unit(sub(way,mul(normal,2.0f*dot3(way,normal))));
        from=at;
    }
    return got;
}

// ---------------------------------------------------------------- photo: a soft blur, then exposure, contrast and saturation
#define REACH 8
FIXED float SOFT[REACH+1] = {0.10209f,0.09895f,0.09010f,0.07706f,0.06192f,0.04674f,0.03315f,0.02209f,0.01382f};

static inline float tone(float v) {
    v*=1.25f;
    v=v/(1.0f+v)*1.6f;
    return v<0.0f?0.0f:v>1.0f?1.0f:v*v*(3.0f-2.0f*v);
}
