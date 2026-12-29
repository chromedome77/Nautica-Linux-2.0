// The graphics card's side of the tests. shared.h comes before it.
__kernel void sha(__global const uint* words, __global uint* out, int blocks) {
    size_t n=get_global_id(0);
    uint h[8];
    sha_message(words+n*blocks*16,blocks,h);
    for (int i=0; i<8; ++i) out[n*8+i]=h[i];
}

__kernel void rays(__global float4* out, int w, int h) {
    int x=get_global_id(0), y=get_global_id(1);
    V c=ray_colour(((float)x+0.5f-(float)w*0.5f)/((float)h*0.5f),((float)h*0.5f-(float)y-0.5f)/((float)h*0.5f));
    out[y*w+x]=(float4)(c.x,c.y,c.z,1.0f);
}

__kernel void blur_across(__global const float4* in, __global float4* out, int w, int h) {
    int x=get_global_id(0), y=get_global_id(1);
    float4 sum=in[y*w+x]*SOFT[0];
    for (int i=1; i<=REACH; ++i) sum+=(in[y*w+max(x-i,0)]+in[y*w+min(x+i,w-1)])*SOFT[i];
    out[y*w+x]=sum;
}

__kernel void blur_down(__global const float4* in, __global float4* out, int w, int h) {
    int x=get_global_id(0), y=get_global_id(1);
    float4 sum=in[y*w+x]*SOFT[0];
    for (int i=1; i<=REACH; ++i) sum+=(in[max(y-i,0)*w+x]+in[min(y+i,h-1)*w+x])*SOFT[i];
    float grey=sum.x*0.2126f+sum.y*0.7152f+sum.z*0.0722f;
    out[y*w+x]=(float4)(tone(grey+(sum.x-grey)*1.2f),tone(grey+(sum.y-grey)*1.2f),tone(grey+(sum.z-grey)*1.2f),sum.w);
}

__kernel void bodies(__global const float4* at, __global float4* pull, int n) {
    float4 me=at[get_global_id(0)];
    float3 sum=(float3)(0.0f);
    for (int j=0; j<n; ++j) {
        float4 other=at[j];
        float3 d=other.xyz-me.xyz;
        float r=dot(d,d)+0.01f, i=native_rsqrt(r);
        sum+=d*(other.w*i*i*i);
    }
    pull[get_global_id(0)]=(float4)(sum,0.0f);
}

#define TILE 16
__kernel __attribute__((reqd_work_group_size(TILE,TILE,1)))
void matrix(__global const float* a, __global const float* b, __global float* c, int n, __local float* la, __local float* lb) {
    int x=get_global_id(0), y=get_global_id(1), lx=get_local_id(0), ly=get_local_id(1);
    float sum=0.0f;
    for (int k=0; k<n; k+=TILE) {
        la[ly*TILE+lx]=a[y*n+k+lx];
        lb[ly*TILE+lx]=b[(k+ly)*n+x];
        barrier(CLK_LOCAL_MEM_FENCE);
        for (int i=0; i<TILE; ++i) sum=mad(la[ly*TILE+i],lb[i*TILE+lx],sum);
        barrier(CLK_LOCAL_MEM_FENCE);
    }
    c[y*n+x]=sum;
}

__kernel void heat(__global const float* in, __global float* out, int w, int h) {
    int x=get_global_id(0)+1, y=get_global_id(1)+1, i=y*w+x;
    out[i]=in[i]+0.2f*(in[i-1]+in[i+1]+in[i-w]+in[i+w]-4.0f*in[i]);
}

// Fourier transform of 1,024 points in each group, Stockham's way.
kernel void fft(global const float2* in, global float2* out, local float2* a, local float2* b) {
    int me=get_local_id(0), start=get_group_id(0)*1024;
    for(int i=me;i<1024;i+=256) a[i]=in[start+i];
    barrier(CLK_LOCAL_MEM_FENCE);
    local float2 *x=a,*y=b;
    for(int s=0;s<10;++s) {
        int m=1<<s, l=512>>s;
        for(int i=me;i<512;i+=256) {
            int k=i&(m-1), j=i>>s; float2 p=x[j*m+k], q=x[j*m+k+l*m], d=p-q; float c, n=sincos(-6.28318530718f*(j*m)/1024.0f,&c);
            y[2*j*m+k]=p+q; y[2*j*m+k+m]=(float2)(c*d.x-n*d.y,c*d.y+n*d.x);
        }
        barrier(CLK_LOCAL_MEM_FENCE); local float2* t=x; x=y; y=t;
    }
    for(int i=me;i<1024;i+=256) out[start+i]=x[i];
}

// A free filter of 7 x 7.
kernel void filter7(global const float* in, global float* out, constant float* f, int w) {
    int x=get_global_id(0)+3, y=get_global_id(1)+3; float s=0;
    for(int j=0;j<7;++j) for(int i=0;i<7;++i) s+=f[j*7+i]*in[(y+j-3)*w+x+i-3];
    out[y*w+x]=s;
}
