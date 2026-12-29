// Fixed-size canvas and fixed operations only. Device descriptors stay in init.
#include <linux/fs.h>
#include <deque>
#include "desk_wire.hpp"

#ifndef NAUTICA_HARDWARE
static bool boot_usb() {
    // Only the disposable QEMU stick on the dedicated offline profile.
    string source=line("/sys/block/vdb/serial")=="NAUTICA-MEDIA"?"vdb":"vdc";
    if(line("/proc/cmdline").find(" nautica.media=1")==string::npos ||
       line("/sys/block/"+source+"/serial")!="NAUTICA-MEDIA" || line("/sys/block/"+source+"/ro")!="1" ||
       line("/sys/block/sda/removable")!="1" || line("/sys/block/sda/ro")!="0")return false;
    error_code ec;
    auto path=fs::canonical("/sys/block/sda/device",ec);
    bool found=false;
    while(!ec && path.has_relative_path()){
        if(line(path.string()+"/serial")=="NAUTICA-BLANK" && line(path.string()+"/idVendor")=="46f4")found=true;
        path=path.parent_path();
    }
    if(!found)return false;
    int src=open(("/dev/"+source).c_str(),O_RDONLY|O_CLOEXEC);
    int dst=open("/dev/sda",O_RDWR|O_EXCL|O_CLOEXEC);
    uint64_t size=0,capacity=0;
    if(src<0 || dst<0 || ioctl(src,BLKGETSIZE64,&size) || ioctl(dst,BLKGETSIZE64,&capacity) ||
       size!=(access("/run/installer",F_OK)?128ULL<<20:7ULL<<30) || capacity!=size)return false;
    vector<char> a(1<<20),b(a.size());
    for(size_t i=0;i<size;i+=a.size())
        if(pread(dst,a.data(),a.size(),i)!=ssize_t(a.size()) || a!=b)return false;
    // Commit the partition table and boot sector last.
    for(size_t i=a.size();i<=size;i+=a.size()) {
        auto pos=i%size;
        if((!pos && fsync(dst)) || pread(src,a.data(),a.size(),pos)!=ssize_t(a.size()) ||
           pwrite(dst,a.data(),a.size(),pos)!=ssize_t(a.size()))return false;
    }
    if(fsync(dst) || ioctl(dst,BLKFLSBUF))return false;
    for(size_t i=0;i<size;i+=a.size())
        if(pread(src,a.data(),a.size(),i)!=ssize_t(a.size()) ||
           pread(dst,b.data(),b.size(),i)!=ssize_t(b.size()) || a!=b)return false;
    return true;
}

#endif
struct Desks {
    struct Seat {
        int fd=-1,peer=-1,memory=-1;
        void *frame=MAP_FAILED;
        // Allow one outstanding motion. Preserve press/release order even during a long repaint.
        bool wanted=false,inFlight=false;
        deque<Message> queue;
        bool edge=false;
        int lastButtons=0;
        void pump(){
            if(!inFlight && !queue.empty()){
                send(queue.front());queue.pop_front();inFlight=true;
            }
        }
        void pointer(Message m){
            if(m.op==Op::reset)queue.clear();
            if(!edge && !queue.empty() && m.op==Op::move && queue.back().op==Op::move &&
               queue.back().buttons==m.buttons){
                auto &last=queue.back();
                last.x=clamp(last.x+m.x,-32768,32768);
                last.y=clamp(last.y+m.y,-32768,32768);
                last.wheel=clamp(last.wheel+m.wheel,-128,128);
            }else{
                if(queue.size()>=64){queue.clear();m={Op::reset};}
                edge=m.op==Op::reset || lastButtons!=m.buttons;
                lastButtons=m.buttons;
                queue.push_back(m);
            }
            pump();
        }
        void clear() {
            if(frame!=MAP_FAILED)munmap(frame,deskBytes);
            for(int n:{fd,peer,memory})if(n>=0)close(n);
            *this={};
        }
        void create(bool plain) {
            clear();
            int pair[2];
            if(socketpair(AF_UNIX,SOCK_SEQPACKET|SOCK_CLOEXEC,0,pair))return;
            fd=pair[0];peer=pair[1];
            if(plain)return;
            memory=memfd_create("TTY",MFD_CLOEXEC|MFD_ALLOW_SEALING);
            if(memory>=0 && !ftruncate(memory,deskBytes) &&
               !fcntl(memory,F_ADD_SEALS,F_SEAL_SHRINK|F_SEAL_GROW|F_SEAL_SEAL))
                frame=mmap(nullptr,deskBytes,PROT_READ,MAP_SHARED,memory,0);
        }
        void inherit() {
            if(peer<0)return;
            if(!fcntl(peer,F_SETFD,0))setenv("NAUTICA_CHANNEL",to_string(peer).c_str(),1);
            if(frame!=MAP_FAILED && !fcntl(memory,F_SETFD,0))setenv("NAUTICA_CANVAS",to_string(memory).c_str(),1);
        }
        void send(Message m) {
            if(fd>=0 && ::send(fd,&m,sizeof m,MSG_NOSIGNAL|MSG_DONTWAIT)!=sizeof m) {
                // A stalled consumer must never replay an incomplete gesture.
                shutdown(fd,SHUT_RDWR);
            }
        }
    } seat[11];
    Display display;
    int owner=0,jobVT=0;
    pid_t job=-1;
    void hide() {
        if(!owner)return;
        int fd=tty(owner);
        display.release();
        if(fd>=0){ioctl(fd,KDSETMODE,KD_TEXT);close(fd);}
        seat[owner].pointer({Op::reset});
        owner=0;
    }
    void paint(int vt) {
        auto &s=seat[vt];
        if(!s.wanted || current_vt()!=vt)return;
        if(!owner) {
            int fd=tty(vt);
            bool ok=fd>=0 && s.frame!=MAP_FAILED && display.setup() && !ioctl(fd,KDSETMODE,KD_GRAPHICS) &&
                !drmModeSetCrtc(display.card,display.crtc,display.fb,0,0,&display.output,1,&display.mode);
            if(!ok) {
                display.release();
                if(fd>=0)ioctl(fd,KDSETMODE,KD_TEXT);
                s.wanted=false;s.send({Op::text});
            } else {owner=vt;s.send({Op::ready});}
            if(fd>=0)close(fd);
        }
        if(owner!=vt)return;
        display.present(s.frame);
        // Bochs scans out a shadow copy. The initial modeset alone only presents the empty buffer.
        if(drmModeDirtyFB(display.card,display.fb,nullptr,0) &&
           drmModeSetCrtc(display.card,display.crtc,display.fb,0,0,&display.output,1,&display.mode)) {
            hide();s.wanted=false;s.send({Op::text});
        }
    }
    void detach(int vt) {
        if(owner==vt)hide();
        if(jobVT==vt)jobVT=0;
        seat[vt].clear();
    }
    void command(int vt,bool console) {
        auto &s=seat[vt];
        Message m{};
        if(recv(s.fd,&m,sizeof m,MSG_DONTWAIT|MSG_TRUNC)!=sizeof m) {detach(vt);return;}
        if(m.op==Op::consumed){s.inFlight=false;s.pump();return;}
        if(m.op==Op::close) {
            if(owner==vt)hide();
            s.wanted=false;s.send({Op::done});
        } else if(m.op==Op::open || m.op==Op::paint) {
            if(m.op==Op::open)s.wanted=true;
            paint(vt);
        } else if(m.op==Op::repair || m.op==Op::check || m.op==Op::usb) {
#ifdef NAUTICA_HARDWARE
            (void)console;
            s.send({Op::result,2});
#else
            if(job>0 || vt!=current_vt() || (m.op==Op::repair && !console)) {
                s.send({Op::result,2});return;
            }
            job=fork();
            if(job<0){s.send({Op::result,1});return;}
            if(!job) {
                bool ok=m.op==Op::usb?boot_usb():verify_system(m.op==Op::repair);
                if(m.op!=Op::usb)ofstream("/run/check")<<(ok?"System files verified":"System files need review");
                _exit(ok?0:1);
            }
            jobVT=vt;
#endif
        }
    }
    void complete(int status) {
        if(jobVT)seat[jobVT].send({Op::result,status?1:0});
        printf("RESCUE JOB %s\n",status?"failed":"verified");
        job=-1;jobVT=0;
    }
};
