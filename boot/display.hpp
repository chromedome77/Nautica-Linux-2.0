// The QEMU appliance exposes one Bochs KMS output. Leave PAM in charge of the TTY,
// and hand the display descriptor to the login child only until authentication.
#include <xf86drm.h>
#include <xf86drmMode.h>
#include <sys/mman.h>

struct Display {
    static constexpr unsigned width=1280,height=800;
    int card=-1;
    drm_mode_create_dumb buffer{};
    uint32_t output=0,crtc=0,fb=0;
    drmModeModeInfo mode{};
    void *pixels=MAP_FAILED;
    void release(){
        if(pixels!=MAP_FAILED) munmap(pixels,buffer.size);
        pixels=MAP_FAILED;
        if(card>=0)close(card);
        card=-1;output=crtc=fb=0;buffer={};
    }
    ~Display(){release();}
    bool setup(){
        card=open("/dev/dri/card0",O_RDWR|O_CLOEXEC);
        if(card<0 || !drmIsMaster(card))return false;
        auto resources=drmModeGetResources(card);
        if(!resources)return false;
        if(resources->count_crtcs)crtc=resources->crtcs[0];
        for(int i=0;!output && i<resources->count_connectors;++i){
            auto conn=drmModeGetConnector(card,resources->connectors[i]);
            if(!conn)continue;
            if(conn->connection==DRM_MODE_CONNECTED)for(int j=0;j<conn->count_modes;j++){
                auto m=conn->modes[j];
                if(m.hdisplay==width && m.vdisplay==height){output=conn->connector_id;mode=m;break;}
            }
            drmModeFreeConnector(conn);
        }
        drmModeFreeResources(resources);
        if(!crtc || !output)return false;
        buffer.width=width;buffer.height=height;buffer.bpp=32;
        if(drmIoctl(card,DRM_IOCTL_MODE_CREATE_DUMB,&buffer) || buffer.pitch<width*4 ||
           buffer.size<uint64_t(buffer.pitch)*height || buffer.size>16*1024*1024 ||
           drmModeAddFB(card,width,height,24,32,buffer.pitch,buffer.handle,&fb))return false;
        drm_mode_map_dumb map{};
        map.handle=buffer.handle;
        if(drmIoctl(card,DRM_IOCTL_MODE_MAP_DUMB,&map))return false;
        pixels=mmap(nullptr,buffer.size,PROT_READ|PROT_WRITE,MAP_SHARED,card,map.offset);
        return pixels!=MAP_FAILED;
    }
    bool draw(int fd,int n){
        if(card<0 && !setup()){release();return false;}
        ifstream frame("/etc/nautica/"+to_string(n),ios::binary);
        for(unsigned y=0;y<height && frame;y++)
            frame.read(static_cast<char*>(pixels)+size_t(y)*buffer.pitch,width*4);
        if(!frame || ioctl(fd,KDSETMODE,KD_GRAPHICS) ||
           drmModeSetCrtc(card,crtc,fb,0,0,&output,1,&mode)){
            release();ioctl(fd,KDSETMODE,KD_TEXT);return false;
        }
        return true;
    }
};
