// What every part of the engine shares: time, numbers that are the same everywhere, vectors, and what a task is.
#pragma once
#include <algorithm>
#include <array>
#include <atomic>
#include <barrier>
#include <chrono>
#include <cmath>
#include <cstdint>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <fstream>
#include <functional>
#include <map>
#include <memory>
#include <queue>
#include <string>
#include <thread>
#include <vector>
#include "shared.h"
using std::string, std::vector;
typedef uint8_t u8; typedef uint16_t u16; typedef uint32_t u32; typedef uint64_t u64; typedef int32_t i32;
typedef float F8 __attribute__((vector_size(32)));
typedef float F4 __attribute__((vector_size(16)));

inline double now() { return std::chrono::duration<double>(std::chrono::steady_clock::now().time_since_epoch()).count(); }
struct Dice {                       // the same numbers on every computer
    u64 s;
    u64 next() { s+=0x9e3779b97f4a7c15ull; u64 z=s; z=(z^(z>>30))*0xbf58476d1ce4e5b9ull; z=(z^(z>>27))*0x94d049bb133111ebull; return z^(z>>31); }
    float real() { return float(next()>>40)/float(1<<24); }
};
inline u64 mix(u64 a,u64 b) { return (a^b)*0x100000001b3ull; }
inline u64 sum_of(const void* p,size_t n) { u64 h=1469598103934665603ull; const u8* b=(const u8*)p; for(size_t i=0;i+8<=n;i+=8){u64 v;memcpy(&v,b+i,8);h=mix(h,v);h^=h>>29;} return h?h:1; }
template<class T> u64 sum_of(const vector<T>& v) { return sum_of(v.data(),v.size()*sizeof(T)); }
inline float clamp01(float v) { return v<0?0:v>1?1:v; }

struct Work { virtual ~Work() {} virtual u64 run()=0; };          // run() always does the same, and returns a sum of its answer. 0 is a mistake

struct Test {
    const char *id,*name,*group,*kind,*unit; double amount;       // amount: how much of the unit one run does
    std::unique_ptr<Work>(*make)();
    double(*own)(const vector<int>& cores,double seconds,bool& right)=nullptr;      // for tasks in which the cores work together
    const char* where="";                                         // "": one fast core, one efficient core and all cores. "all", "one", or "-" for a reference only
};
template<class T> std::unique_ptr<Work> made() { return std::make_unique<T>(); }

struct Checks { int bad=0,all=0; void operator()(const string& what,bool good,double by=0) { ++all; bad+=!good; printf("%-5s %s (%.2g)\n",good?"right":"WRONG",what.c_str(),by); fflush(stdout); } };

void pin(int cpu);
struct Settled { char was[128]; Settled(); ~Settled(); };           // keeps this thread on one fast core for as long as it exists
void tell(const char* group,const string& mode,const char* id,const char* name,const char* kind,const char* unit,double rate,bool valid);
void png(const string& path,const vector<u8>& rgb,int w,int h);

void cpu_tests(vector<Test>&); void photo_tests(vector<Test>&); void video_tests(vector<Test>&); void model_tests(vector<Test>&); void desktop_tests(vector<Test>&); void memory_tests(vector<Test>&);
void cpu_checks(Checks&); void photo_checks(Checks&); void video_checks(Checks&); void model_checks(Checks&); void desktop_checks(Checks&); void memory_checks(Checks&); void opencl_checks(Checks&); void vulkan_checks(Checks&);
int storage(double seconds); int opencl(double seconds); int vulkan(double seconds);
void photo_scene(const string& path); void desktop_scene(const string& path); void particle_scene(const string& path); bool vulkan_scene(const string& path);
string opencl_name(); bool vulkan_there();
struct Load { virtual ~Load() {} virtual double step()=0; };      // step() works for a moment and returns how much it did
std::unique_ptr<Load> opencl_load();

// The processor's own way of the tasks that the graphics card does too, to compare the answers.
V ray_at(int x,int y,int w,int h);
vector<F4> picture(int w,int h); void photo(const vector<F4>& in,vector<F4>& out,int w,int h);
vector<F4> stars(int n); vector<float> table_of(int n,u64 seed);
vector<F4> cpu_stars(); vector<float> cpu_matrix(); vector<float> cpu_heat(); vector<float> cpu_fft(const vector<float>& in,int n); vector<float> convolve(const vector<float>& in,int w,int h);
vector<float> filter7();
constexpr int STARS=1024,MATRIX=240,HEAT=256,HEAT_STEPS=32,FFT=1024;
