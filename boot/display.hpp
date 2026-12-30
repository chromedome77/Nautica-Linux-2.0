// One logical canvas for startup, sign-in and the desk. Firmware framebuffers
// often expose only the panel's native mode. Keep input in canvas coordinates.
#include <xf86drm.h>
#include <xf86drmMode.h>
#include <sys/mman.h>

struct Display {
    static constexpr unsigned width=deskWidth,height=deskHeight;
    int card=-1;
    drm_mode_create_dumb buffer{};
    uint32_t output=0,crtc=0,fb=0;
    drmModeModeInfo mode{};
    void *pixels=MAP_FAILED;
    unsigned w=0,h=0;
    vector<unsigned> columns;
    vector<uint32_t> previous;
    bool active=false;
    void release(){
        if(pixels!=MAP_FAILED) munmap(pixels,buffer.size);
        pixels=MAP_FAILED;
        active=false;previous.clear();
        if(card>=0)close(card);
        card=-1;output=crtc=fb=0;buffer={};
    }
    ~Display(){release();}
    bool connect(int index){
        card=open(("/dev/dri/card"+to_string(index)).c_str(),O_RDWR|O_CLOEXEC);
        if(card<0 || !drmIsMaster(card))return false;
        auto r=drmModeGetResources(card);
        if(!r)return false;
        int best=-1;
        for(int i=0;i<r->count_connectors;++i){
            auto conn=drmModeGetConnector(card,r->connectors[i]);
            if(!conn)continue;
            uint32_t controller=0;
            if(conn->connection==DRM_MODE_CONNECTED)for(int j=-1;!controller && j<conn->count_encoders;j++){
                auto id=j<0?conn->encoder_id:conn->encoders[j];
                auto enc=id?drmModeGetEncoder(card,id):nullptr;
                if(!enc)continue;
                controller=enc->crtc_id;
                for(int k=0;!controller && k<min(32,r->count_crtcs);k++)
                    if(enc->possible_crtcs&(1U<<k))controller=r->crtcs[k];
                drmModeFreeEncoder(enc);
            }
            for(int j=0;controller && j<conn->count_modes;j++){
                auto m=conn->modes[j];
                if(m.hdisplay<640 || m.vdisplay<400 || uint64_t(m.hdisplay)*m.vdisplay>16777216)continue;
                int rank=m.hdisplay==width && m.vdisplay==height?3:(m.type&DRM_MODE_TYPE_PREFERRED)?2:1;
                if(rank>best){best=rank;crtc=controller;output=conn->connector_id;mode=m;}
            }
            drmModeFreeConnector(conn);
        }
        drmModeFreeResources(r);
        if(!crtc || !output)return false;
        buffer.width=mode.hdisplay;buffer.height=mode.vdisplay;buffer.bpp=32;
        if(drmIoctl(card,DRM_IOCTL_MODE_CREATE_DUMB,&buffer) || buffer.pitch<buffer.width*4 ||
           buffer.size<uint64_t(buffer.pitch)*buffer.height || buffer.size>68*1024*1024 ||
           drmModeAddFB(card,buffer.width,buffer.height,24,32,buffer.pitch,buffer.handle,&fb))return false;
        drm_mode_map_dumb map{};
        map.handle=buffer.handle;
        if(drmIoctl(card,DRM_IOCTL_MODE_MAP_DUMB,&map))return false;
        pixels=mmap(nullptr,buffer.size,PROT_READ|PROT_WRITE,MAP_SHARED,card,map.offset);
        if(pixels==MAP_FAILED)return false;
        w=min(buffer.width,buffer.height*width/height);
        h=min(buffer.height,buffer.width*height/width);
        columns.resize(w);
        for(unsigned x=0;x<w;x++)columns[x]=x*width/w;
        memset(pixels,0,buffer.size);
        if(getpid()==1)printf("SCANOUT %ux%u\n",buffer.width,buffer.height);
        return true;
    }
    bool setup(){
        for(int i=0;i<8;i++){if(connect(i))return true;release();}
        return false;
    }
    bool present(const void *frame){
        const auto *src=static_cast<const uint32_t*>(frame);
        unsigned top=0,end=height;
        if(active){
            while(top<height && !memcmp(src+top*width,previous.data()+top*width,width*4))++top;
            if(top==height)return true;
            while(end>top && !memcmp(src+(end-1)*width,previous.data()+(end-1)*width,width*4))--end;
        }else previous.resize(width*height);
        memcpy(previous.data()+top*width,src+top*width,(end-top)*width*4);
        unsigned x0=(buffer.width-w)/2,y0=(buffer.height-h)/2;
        unsigned first=(top*h+height-1)/height,last=(end*h+height-1)/height;
        for(unsigned y=first;y<last;y++){
            auto row=previous.data()+size_t(y*height/h)*width;
            auto dst=reinterpret_cast<uint32_t*>(static_cast<char*>(pixels)+size_t(y+y0)*buffer.pitch)+x0;
            if(w==width)memcpy(dst,row,width*4);
            else for(unsigned x=0;x<w;x++)dst[x]=row[columns[x]];
        }
        // Never scan out a cleared canvas or modeset again just to move the pointer.
        if(!active){
            active=!drmModeSetCrtc(card,crtc,fb,0,0,&output,1,&mode);
            return active;
        }
        if(first==last)return true;
        drmModeClip clip{uint16_t(x0),uint16_t(y0+first),uint16_t(x0+w),uint16_t(y0+last)};
        // Direct scanout has no dirty callback. Shadow drivers need the damage.
        return !drmModeDirtyFB(card,fb,&clip,1) || errno==ENOSYS || errno==EOPNOTSUPP;
    }
    bool draw(int fd,int n){
        if(card<0 && !setup()){release();return false;}
        ifstream frame("/etc/nautica/"+to_string(n),ios::binary);
        vector<uint32_t> raw(width*height);
        if(!frame.read(reinterpret_cast<char*>(raw.data()),deskBytes) ||
           (!active && ioctl(fd,KDSETMODE,KD_GRAPHICS)) || !present(raw.data())){
            release();ioctl(fd,KDSETMODE,KD_TEXT);return false;
        }
        return true;
    }
};
