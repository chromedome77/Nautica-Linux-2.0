// The parts of Vulkan 1.3 that PacificBench uses, written after the public specification, so that it can be built without the package vulkan-headers.
#pragma once
#include <cstddef>
#include <cstdint>
#include <dlfcn.h>
namespace vk {
typedef uint32_t U; typedef uint64_t Z; typedef struct H_* Handle; typedef Z Object;      // Handle: instance, device, queue, command buffer. Object: everything else
struct App { U type=0; const void* next=nullptr; const char* name; U version; const char* engine; U engineVersion,api; };
struct InstanceInfo { U type=1; const void* next=nullptr; U flags=0; const App* app; U layers=0; const char* const* layerNames=nullptr; U extensions=0; const char* const* extensionNames=nullptr; };
struct Family { U flags,count,bits,grain[3]; };
struct QueueInfo { U type=2; const void* next=nullptr; U flags=0,family,count=1; const float* priority; };
struct DeviceInfo { U type=3; const void* next=nullptr; U flags=0,queues=1; const QueueInfo* queue; U layers=0; const char* const* layerNames=nullptr; U extensions=0; const char* const* extensionNames=nullptr; const U* features=nullptr; };
struct Submit { U type=4; const void* next=nullptr; U waits=0; const Object* wait=nullptr; const U* stage=nullptr; U count=1; const Handle* commands; U signals=0; const Object* signal=nullptr; };
struct Allocate { U type=5; const void* next=nullptr; Z size; U kind; };
struct AllocateFlags { U type=1000060000; const void* next=nullptr; U flags=2,mask=0; };
struct FenceInfo { U type=8; const void* next=nullptr; U flags=0; };
struct BufferInfo { U type=12; const void* next=nullptr; U flags=0; Z size; U usage,sharing=0,families=0; const U* family=nullptr; };
struct AddressInfo { U type=1000244001; const void* next=nullptr; Object buffer; };
struct ImageInfo { U type=14; const void* next=nullptr; U flags=0,kind=1,format,w,h,depth=1,mips=1,layers=1,samples=1,tiling=0,usage,sharing=0,families=0; const U* family=nullptr; U layout=0; };
struct Range { U aspect=1,mip=0,mips=1,layer=0,layers=1; };
struct ViewInfo { U type=15; const void* next=nullptr; U flags=0; Object image; U kind=1,format,swizzle[4]={0,0,0,0}; Range range; };
struct SamplerInfo { U type=31; const void* next=nullptr; U flags=0,mag=1,min=1,mip=1,u=0,v=0,w=0; float bias=0; U aniso=0; float most=1; U compare=0,op=0; float low=0,high=16; U border=4,plain=0; };
struct ModuleInfo { U type=16; const void* next=nullptr; U flags=0; size_t size; const U* code; };
struct Stage { U type=18; const void* next=nullptr; U flags=0,stage; Object module; const char* name="main"; const void* special=nullptr; };
struct Push { U stages,offset,size; };
struct LayoutInfo { U type=30; const void* next=nullptr; U flags=0,sets=0; const Object* set=nullptr; U pushes=1; const Push* push; };
struct ComputeInfo { U type=29; const void* next=nullptr; U flags=0; Stage stage; Object layout,base=0; int32_t index=-1; };
struct Binding { U binding,type,count,stages; const Object* samplers=nullptr; };
struct SetLayoutInfo { U type=32; const void* next=nullptr; U flags=0,count; const Binding* bindings; };
struct PoolSize { U type,count; }; struct SetPoolInfo { U type=33; const void* next=nullptr; U flags=0,sets,sizes=1; const PoolSize* size; };
struct SetAllocate { U type=34; const void* next=nullptr; Object pool; U count=1; const Object* layouts; };
struct ImageUse { Object sampler,view; U layout=1; };
struct WriteSet { U type=35; const void* next=nullptr; Object set; U binding,element=0,count=1,kind=1; const ImageUse* image; const void* buffer=nullptr; const void* texel=nullptr; };
struct PoolInfo { U type=39; const void* next=nullptr; U flags=2,family; };
struct CommandInfo { U type=40; const void* next=nullptr; Object pool; U level=0,count=1; };
struct Begin { U type=42; const void* next=nullptr; U flags=1; const void* inherit=nullptr; };
struct Barrier { U type=46; const void* next=nullptr; U from=0x10000,to=0x18000; };
struct ImageBarrier { U type=45; const void* next=nullptr; U from=0,to=0x18000,old=0,layout=1,fromFamily=~0u,toFamily=~0u; Object image; Range range; };
struct Part { U aspect=1,mip=0,layer=0,layers=1; };
struct BufferCopy { Z offset=0; U row=0,height=0; Part part; int32_t at[3]={0,0,0}; U size[3]; };
struct Blit { Part from; int32_t a[2][3]; Part to; int32_t b[2][3]; };
struct Attachment { U type=1000044001; const void* next=nullptr; Object view; U layout=1,resolve=0; Object resolveView=0; U resolveLayout=0,load=1,store=0; float clear[4]={0,0,0,0}; };
struct Rendering { U type=1000044000; const void* next=nullptr; U flags=0; int32_t x=0,y=0; U w,h,layers=1,views=0,colours; const Attachment* colour; const Attachment* depth; const Attachment* stencil=nullptr; };
struct PipelineRendering { U type=1000044002; const void* next=nullptr; U views=0,colours; const U* formats; U depth,stencil=0; };
struct VertexInput { U type=19; const void* next=nullptr; U flags=0,bindings=0; const void* binding=nullptr; U attributes=0; const void* attribute=nullptr; };
struct Assembly { U type=20; const void* next=nullptr; U flags=0,topology=3,restart=0; };
struct Viewports { U type=22; const void* next=nullptr; U flags=0,views=1; const void* view=nullptr; U cuts=1; const void* cut=nullptr; };
struct Raster { U type=23; const void* next=nullptr; U flags=0,clamp=0,discard=0,polygon=0,cull=0,front=0,bias=0; float constant=0,most=0,slope=0,line=1; };
struct Samples { U type=24; const void* next=nullptr; U flags=0,samples=1,shading=0; float least=0; const U* mask=nullptr; U coverage=0,one=0; };
struct Depth { U type=25; const void* next=nullptr; U flags=0,test=1,write=1,op=1,bounds=0,stencil=0,front[7]={},back[7]={}; float low=0,high=1; };
struct Mixing { U enable=0,sc=0,dc=0,oc=0,sa=0,da=0,oa=0,mask=15; };
struct Blend { U type=26; const void* next=nullptr; U flags=0,logic=0,op=0,count; const Mixing* parts; float constant[4]={}; };
struct Dynamic { U type=27; const void* next=nullptr; U flags=0,count=2; const U* states; };
struct GraphicsInfo { U type=28; const void* next; U flags=0,stages; const Stage* stage; const VertexInput* input; const Assembly* assembly; const void* tessellation=nullptr; const Viewports* views; const Raster* raster; const Samples* samples; const Depth* depth; const Blend* blend; const Dynamic* dynamic; Object layout,pass=0; U subpass=0; Object base=0; int32_t index=-1; };
struct Need { Z size,align; U kinds; };
struct MemoryKinds { U count; struct { U flags,heap; } kind[32]; U heaps; struct { Z size; U flags; } heap[16]; };
struct AddressFeatures { U type=1000257000; void* next=nullptr; U on=1,replay=0,several=0; };
struct RenderingFeatures { U type=1000044003; void* next=nullptr; U on=1; };
struct View { float x=0,y=0,w,h,low=0,high=1; }; struct Rect { int32_t x=0,y=0; U w,h; };

#define VK_CALLS(X) X(EnumeratePhysicalDevices,int,Handle,U*,Handle*) X(GetPhysicalDeviceProperties,void,Handle,void*) X(GetPhysicalDeviceQueueFamilyProperties,void,Handle,U*,Family*) X(GetPhysicalDeviceMemoryProperties,void,Handle,MemoryKinds*) X(CreateDevice,int,Handle,const DeviceInfo*,const void*,Handle*) \
 X(GetDeviceQueue,void,Handle,U,U,Handle*) X(QueueSubmit,int,Handle,U,const Submit*,Object) X(DeviceWaitIdle,int,Handle) X(AllocateMemory,int,Handle,const Allocate*,const void*,Object*) X(FreeMemory,void,Handle,Object,const void*) X(MapMemory,int,Handle,Object,Z,Z,U,void**) \
 X(CreateBuffer,int,Handle,const BufferInfo*,const void*,Object*) X(DestroyBuffer,void,Handle,Object,const void*) X(GetBufferMemoryRequirements,void,Handle,Object,Need*) X(BindBufferMemory,int,Handle,Object,Object,Z) X(GetBufferDeviceAddress,Z,Handle,const AddressInfo*) \
 X(CreateImage,int,Handle,const ImageInfo*,const void*,Object*) X(GetImageMemoryRequirements,void,Handle,Object,Need*) X(BindImageMemory,int,Handle,Object,Object,Z) X(CreateImageView,int,Handle,const ViewInfo*,const void*,Object*) X(CreateSampler,int,Handle,const SamplerInfo*,const void*,Object*) \
 X(CreateShaderModule,int,Handle,const ModuleInfo*,const void*,Object*) X(CreatePipelineLayout,int,Handle,const LayoutInfo*,const void*,Object*) X(CreateComputePipelines,int,Handle,Object,U,const ComputeInfo*,const void*,Object*) X(CreateGraphicsPipelines,int,Handle,Object,U,const GraphicsInfo*,const void*,Object*) \
 X(CreateDescriptorSetLayout,int,Handle,const SetLayoutInfo*,const void*,Object*) X(CreateDescriptorPool,int,Handle,const SetPoolInfo*,const void*,Object*) X(AllocateDescriptorSets,int,Handle,const SetAllocate*,Object*) X(UpdateDescriptorSets,void,Handle,U,const WriteSet*,U,const void*) \
 X(CreateCommandPool,int,Handle,const PoolInfo*,const void*,Object*) X(AllocateCommandBuffers,int,Handle,const CommandInfo*,Handle*) X(BeginCommandBuffer,int,Handle,const Begin*) X(EndCommandBuffer,int,Handle) X(CreateFence,int,Handle,const FenceInfo*,const void*,Object*) X(WaitForFences,int,Handle,U,const Object*,U,Z) X(ResetFences,int,Handle,U,const Object*) \
 X(CmdBindPipeline,void,Handle,U,Object) X(CmdPushConstants,void,Handle,Object,U,U,U,const void*) X(CmdDispatch,void,Handle,U,U,U) X(CmdPipelineBarrier,void,Handle,U,U,U,U,const Barrier*,U,const void*,U,const ImageBarrier*) X(CmdCopyBuffer,void,Handle,Object,Object,U,const Z*) X(CmdCopyBufferToImage,void,Handle,Object,Object,U,U,const BufferCopy*) X(CmdCopyImageToBuffer,void,Handle,Object,U,Object,U,const BufferCopy*) X(CmdBlitImage,void,Handle,Object,U,Object,U,U,const Blit*,U) \
 X(CmdBindDescriptorSets,void,Handle,U,Object,U,U,const Object*,U,const U*) X(CmdSetViewport,void,Handle,U,U,const View*) X(CmdSetScissor,void,Handle,U,U,const Rect*) X(CmdDraw,void,Handle,U,U,U,U) X(CmdBeginRendering,void,Handle,const Rendering*) X(CmdEndRendering,void,Handle)
#define X(name,back,...) inline back(*name)(__VA_ARGS__)=nullptr;
VK_CALLS(X)
#undef X
inline Handle instance=nullptr;
inline bool open() {                                             // false on a computer without Vulkan 1.3
    static const bool good=[]{ void* lib=dlopen("libvulkan.so.1",RTLD_NOW|RTLD_LOCAL); if(!lib) return false; auto get=(void*(*)(Handle,const char*))dlsym(lib,"vkGetInstanceProcAddr"); if(!get) return false; auto make=(int(*)(const InstanceInfo*,const void*,Handle*))get(nullptr,"vkCreateInstance"); App a{.name="PacificBench",.version=1,.engine="PacificBench",.engineVersion=1,.api=(1u<<22)|(3u<<12)}; InstanceInfo i{.app=&a}; if(!make||make(&i,nullptr,&instance)) return false;
#define X(name,back,...) if(!(name=(back(*)(__VA_ARGS__))get(instance,"vk" #name))) return false;
        VK_CALLS(X)
#undef X
        return true; }(); return good;
}
}
