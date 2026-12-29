// SPDX-License-Identifier: GPL-2.0-or-later
#include "arc.hpp"
#include <libvirt/libvirt.h>
#include <libvirt/virterror.h>
#include <nlohmann/json.hpp>
#include <openssl/evp.h>
#include <fcntl.h>
#include <sys/file.h>
#include <sys/stat.h>
#include <sys/wait.h>
#include <iostream>
#include <iomanip>
#include <thread>
using json=nlohmann::json;
using namespace std::chrono_literals;

static fs::path tools,library,images,runDir,wayland;
static string env(const char *name) {auto p=getenv(name);return p?p:"";}
static void require(bool ok,string why) { if(!ok) throw runtime_error(why); }
static void checked(int code) {
    if(code<0) throw runtime_error(virGetLastErrorMessage());
}
static void atomicWrite(fs::path path,const string &content) {
    auto tmp=path;
    tmp+=".new";
    ofstream f;
    f.exceptions(ios::failbit|ios::badbit);
    f.open(tmp); f<<content; f.close();
    fs::rename(tmp,path);
}
static pid_t spawn(vector<string> args,bool daemon=false) {
    vector<char*> argv;
    for(auto &s:args) argv.push_back(s.data());
    argv.push_back(nullptr);
    pid_t child=fork();
    require(child>=0,"Cannot start helper");
    if(child==0) {
        if(daemon) {setsid();alarm(0);}
        int fd=open((library/(daemon?"session.log":"disk.log")).c_str(),O_CREAT|O_TRUNC|O_WRONLY,0600);
        if(fd<0 || dup2(fd,1)<0 || dup2(fd,2)<0) _exit(126);
        close(fd);
        int input=open("/dev/null",O_RDONLY);
        if(input>=0) {dup2(input,0);close(input);}
        if(close_range(3,~0u,0)<0) _exit(126);
        execv(argv.front(),argv.data());_exit(127);
    }
    return child;
}
static void imageTool(vector<string> job) {
    auto rt=tools/"runtime";
    vector<string> cmd={rt/"bin/ld-linux-x86-64.so.2","--inhibit-cache","--library-path",rt/"lib",rt/"bin/qemu-img"};
    cmd.insert(cmd.end(),job.begin(),job.end());
    int status=0;
    auto child=spawn(cmd);
    require(waitpid(child,&status,0)==child && !status,"Disk operation failed. See disk.log in the VM library.");
}
static string digest(fs::path p) {
    require(fs::is_regular_file(fs::symlink_status(p)),"Missing image "+p.filename().string());
    unique_ptr<EVP_MD_CTX,decltype(&EVP_MD_CTX_free)> c(EVP_MD_CTX_new(),EVP_MD_CTX_free);
    require(c && EVP_DigestInit_ex(c.get(),EVP_sha256(),nullptr)==1,"Cannot initialize checksum");
    ifstream f(p,ios::binary);
    array<char,65536> buf;
    while(f) {
        f.read(buf.data(),buf.size());
        require(EVP_DigestUpdate(c.get(),buf.data(),f.gcount())==1,"Image read failed");
    }
    unsigned char hash[32];
    require(f.eof() && EVP_DigestFinal_ex(c.get(),hash,nullptr)==1,"Image checksum failed");
    ostringstream out;
    for(auto ch:hash) out<<hex<<setw(2)<<setfill('0')<<int(ch);
    return out.str();
}
static string xml(string s) {
    string r;
    for(char c:s) switch(c) {
        case '&':r+="&amp;";break;
        case '<':r+="&lt;";break;
        case '>':r+="&gt;";break;
        case '\'':r+="&apos;";break;
        case '"':r+="&quot;";break;
        default:require((unsigned char)c>=32,"Invalid path");r+=c;
    }
    return r;
}
static void setup() {
    require(geteuid()!=0,"Run as a desktop user");
    umask(0077);
    tools=fs::canonical("/proc/self/exe").parent_path();
    fs::path home=env("HOME"),runtime=env("XDG_RUNTIME_DIR");
    require(home.is_absolute() && runtime.is_absolute(),"Missing desktop session");
    if(!env("WAYLAND_DISPLAY").empty()) wayland=runtime/env("WAYLAND_DISPLAY");
    library=home/".local/share/nautica-vm";
    images=home/"Projects/NauticaOS/Previews/Hardware-7.3.11-nautica";
    runDir=runtime/"nautica-vm";
    for(auto &p:{library,runDir,library/"machines",library/"config/libvirt",library/"cache",library/"data"}) {
        fs::create_directories(p);
        struct stat st{};
        require(lstat(p.c_str(),&st)==0 && S_ISDIR(st.st_mode) && st.st_uid==geteuid() && !(st.st_mode&0077),
                "VM library must be private");
    }
    int lock=open((runDir/"lock").c_str(),O_CREAT|O_RDWR|O_CLOEXEC|O_NOFOLLOW,0600);
    require(lock>=0 && !flock(lock,LOCK_EX|LOCK_NB),"Another VM operation is in progress");
    setenv("XDG_CONFIG_HOME",(library/"config").c_str(),1);
    setenv("XDG_CACHE_HOME",(library/"cache").c_str(),1);
    setenv("XDG_DATA_HOME",(library/"data").c_str(),1);
    setenv("XDG_RUNTIME_DIR",runDir.c_str(),1);
    setenv("LIBVIRT_AUTOSTART","0",1);
    unsetenv("LD_PRELOAD");unsetenv("LD_LIBRARY_PATH");
    virSetErrorFunc(nullptr,[](void*,virErrorPtr){});
}
using Connection=unique_ptr<virConnect,decltype(&virConnectClose)>;
using Domain=unique_ptr<virDomain,decltype(&virDomainFree)>;
static Connection connectSession(bool &started) {
    auto socket=runDir/"libvirt/virtqemud-sock";
    require(socket.string().size()<106,"Session path too long");
    string uri="qemu+unix:///session?socket="+socket.string();
    auto openSession=[&](){return Connection(virConnectOpen(uri.c_str()),virConnectClose);};
    if(auto conn=openSession()) return conn;
    atomicWrite(library/"config/libvirt/qemu.conf","stdio_handler=\"file\"\nmax_core=0\n");
    auto child=spawn({tools/"session"},true);
    started=true;
    for(int i=0;i<80;i++) {
        this_thread::sleep_for(75ms);
        if(auto conn=openSession()) return conn;
        int status=0;
        if(waitpid(child,&status,WNOHANG)>0 && i>2) break;
    }
    throw runtime_error("Cannot open the local libvirt session. See session.log.");
}
static void standalone(const fs::path &file) {
    // Never follow a QCOW backing store or an external data file from an imported header.
    array<unsigned char,104> h{};
    ifstream in(file,ios::binary);
    require(bool(in.read((char*)h.data(),h.size())),"Disk header is incomplete");
    auto number=[&](int start,int length) {
        uint64_t n=0;
        while(length-->0) n=(n<<8)|h[start++];
        return n;
    };
    auto v=number(4,4);
    require(number(0,4)==0x514649fb && (v==2 || v==3) && number(8,8)==0 && number(16,4)==0 &&
            number(32,4)==0 && (v==2 || (number(72,8)&7)==0),"Choose a clean, standalone QCOW2 disk");
}
static string importDisk(const string &path) {
    fs::path src=fs::canonical(path);
    require(fs::is_regular_file(src) && fs::file_size(src)>0,"Select a regular disk image");
    string ext=src.extension();
    transform(ext.begin(),ext.end(),ext.begin(),[](unsigned char c){return tolower(c);});
    bool iso=ext==".iso",qcow=ext==".qcow2";
    require(qcow || iso || ext==".raw" || ext==".img","Choose ISO, QCOW2, IMG or RAW");
    if(qcow) standalone(src);
    string id=readLine("/proc/sys/kernel/random/uuid");
    auto dir=library/"machines"/id;
    require(id.size()==36 && fs::create_directory(dir),"Cannot allocate VM directory");
    try {
        auto disk=dir/"system.qcow2";
        if(iso) imageTool({"create","-f","qcow2",disk,"48G"});
        else imageTool({"convert","-f",qcow?"qcow2":"raw","-O","qcow2",src,disk});
        imageTool({"check","-f","qcow2",disk});
        json profile={{"id",id},{"name",src.stem().string()},{"kind","disk"},{"media",iso?src.string():""},
                      {"ram",4},{"cpus",4},{"arc",false},{"net",false}};
        atomicWrite(dir/"profile.json",profile.dump());
    } catch(...) {fs::remove_all(dir);throw;}
    return id;
}
static bool validProfile(const json &p,const string &id,const string &kind) {
    if(!p.is_object() || !p.contains("id") || !p.contains("kind") || p["kind"]!=kind || p["id"]!=id ||
       !regex_match(id,regex("[0-9a-f]{8}(-[0-9a-f]{4}){3}-[0-9a-f]{12}"))) return false;
    for(auto k:{"net","arc"}) if(!p.contains(k) || !p[k].is_boolean()) return false;
    for(auto k:{"name","media"}) if(!p.contains(k) || !p[k].is_string()) return false;
    for(auto k:{"cpus","ram"}) if(!p.contains(k) || !p[k].is_number_integer() ||
                                  (p[k]!=2 && p[k]!=4 && p[k]!=8)) return false;
    return true;
}
static vector<json> profiles(string &note) {
    vector<json> all;
    for(string key:{"primary","backup"}) {
        bool main=key=="primary";
        string id=main?"d9bb4cf2-f90e-443a-9570-a5917b8cd624":"a3220cab-33c9-4bd6-8c70-17586f48ea26";
        auto dir=library/"machines"/id;
        fs::create_directories(dir);
        json row={{"id",id},{"name",main?"Nautica OS":"Nautica OS LTS"},{"kind",key},{"media",""},
                  {"net",false},{"arc",false},{"cpus",4},{"ram",4}};
        if(fs::exists(dir/"profile.json")) {
            auto prefs=json::parse(ifstream(dir/"profile.json"),nullptr,false);
            if(validProfile(prefs,id,key)) {
                for(auto option:{"arc","ram","cpus"}) row[option]=prefs[option];
            } else note="Invalid trial settings. Using safe defaults.";
        }
        all.push_back(row);
    }
    for(auto &e:fs::directory_iterator(library/"machines")) {
        auto f=e.path()/"profile.json";
        if(e.is_symlink() || !fs::is_regular_file(fs::symlink_status(f))) continue;
        string id=e.path().filename();
        if(all[0]["id"]==id || all[1]["id"]==id) continue;
        auto row=json::parse(ifstream(f),nullptr,false);
        if(validProfile(row,id,"disk")) all.push_back(row);
        else note="Skipped an unreadable VM profile. Disk preserved.";
    }
    sort(all.begin()+2,all.end(),[](const json &a,const json &b){return a["name"]<b["name"];});
    return all;
}
static fs::path verified(const string &name) {
    auto record=json::parse(ifstream(images/"inventory.json"));
    auto path=images/name;
    require(digest(path)==record.at("digests").at(name).get<string>(),"Image checksum mismatch. Boot stopped.");
    return path;
}
static string config(const json &p,const Arc &arc,bool graphical) {
    const string id=p.at("id"),kind=p.at("kind"),media=p.at("media");
    auto folder=library/"machines"/id,fw=tools/"runtime/firmware";
    int cpus=p.at("cpus"),ram=p.at("ram");
    require(cpus>=1 && cpus<=16 && ram>=2 && ram<=32,"Invalid memory or CPU limit");
    string os,devices,extra;
    if(kind=="disk") {
        auto disk=folder/"system.qcow2",vars=folder/"variables.fd";
        require(fs::is_regular_file(fs::symlink_status(disk)),"VM disk missing. Original file preserved.");
        standalone(disk);
        if(!fs::exists(vars)) fs::copy_file(fw/"OVMF_VARS.4m.fd",vars);
        require(fs::is_regular_file(fs::symlink_status(vars)) && fs::file_size(vars)==fs::file_size(fw/"OVMF_VARS.4m.fd"),
                "Review damaged EFI variables before boot");
        os="<loader readonly='yes' type='pflash'>"+xml(fw/"OVMF_CODE.4m.fd")+"</loader><nvram>"+xml(vars)+"</nvram>";
        devices="<disk type='file' device='disk'><driver name='qemu' type='qcow2'/><source file='"+xml(disk)+
                "'/><target dev='sda' bus='sata'/></disk>";
        if(!media.empty()) {
            require(fs::is_regular_file(media),"Installer is missing. Eject it or restore the ISO.");
            os+="<boot dev='cdrom'/>";
            devices+="<disk type='file' device='cdrom'><driver name='qemu' type='raw'/><source file='"+xml(media)+
                     "'/><target dev='sdb' bus='sata'/><readonly/></disk>";
        }
        os+="<boot dev='hd'/>";
    } else {
        bool main=kind=="primary";
        os="<kernel>"+xml(verified(main?"linux":"linux-lts"))+"</kernel><initrd>"+
           xml(verified(main?"initrd":"recovery-initrd"))+"</initrd><cmdline>console=ttyS0,115200 quiet nautica.mode=desktop</cmdline>";
    }
    if(p.at("net")==true) devices+="<interface type='user'><model type='virtio'/><rom enabled='no'/></interface>";
    if(p.at("arc")==true && arc.ready()) {
        for(auto &s:arc.devices)
            devices+="<hostdev mode='subsystem' type='pci' managed='no'><source><address domain='0x"+s.substr(0,4)+
                     "' bus='0x"+s.substr(5,2)+"' slot='0x"+s.substr(8,2)+"' function='0x"+s.substr(11,1)+"'/></source></hostdev>";
    }
    if(graphical) {
        require(wayland.is_absolute() && fs::is_socket(wayland),"No Wayland display available");
        extra="<qemu:commandline><qemu:arg value='-display'/><qemu:arg value='gtk,gl=off,zoom-to-fit=on,clipboard=off'/>"
              "<qemu:env name='WAYLAND_DISPLAY' value='"+xml(wayland)+"'/><qemu:env name='GDK_BACKEND' value='wayland'/></qemu:commandline>";
    }
    return "<domain type='kvm' xmlns:qemu='http://libvirt.org/schemas/domain/qemu/1.0'><name>nautica-"+id.substr(0,8)+
        "</name><uuid>"+id+"</uuid><memory unit='GiB'>"+to_string(ram)+"</memory><vcpu>"+to_string(cpus)+
        "</vcpu><os><type arch='x86_64' machine='q35'>hvm</type>"+os+"</os><features><acpi/><apic/></features>"
        "<cpu mode='host-passthrough'/><devices><emulator>"+xml(tools/"qemu-system-x86_64")+
        "</emulator><input type='keyboard' bus='usb'/><input type='tablet' bus='usb'/><video><model type='vga'/></video>"+
        devices+"</devices>"+extra+"</domain>";
}
static string status(virDomainPtr vm) {
    if(!vm) return "Off";
    int state,reason;
    checked(virDomainGetState(vm,&state,&reason,0));
    switch(state) {
        case VIR_DOMAIN_RUNNING:return "Running";
        case VIR_DOMAIN_PAUSED:return "Paused";
        case VIR_DOMAIN_SHUTDOWN:return "Stopping";
        case VIR_DOMAIN_SHUTOFF:return "Off";
        default:return "Check guest";
    }
}
static Domain lookup(virConnectPtr c,const string &id) {
    auto vm=Domain(virDomainLookupByUUIDString(c,id.c_str()),virDomainFree);
    if(!vm && virGetLastErrorCode()!=VIR_ERR_NO_DOMAIN) checked(-1);
    return vm;
}
static json perform(string op,string key) {
    setup();
    bool started=false;
    auto conn=connectSession(started);
    bool kvm=access("/dev/kvm",R_OK|W_OK)==0;
    auto gpu=inspectArc();
    string note=started?"Local session connected":"";
    if(op=="import") {
        key=importDisk(key);
        op="list";
        note="Private disk ready. Original unchanged.";
    }
    auto rows=profiles(note);
    bool handled=op=="list";
    for(auto &p:rows) {
        string id=p.at("id");
        auto vm=lookup(conn.get(),id);
        auto dir=library/"machines"/id;
        if(id==key && op!="list") {
            handled=true;
            auto state=status(vm.get());
            if(op=="pause" || op=="resume" || op=="shutdown") {
                require(vm!=nullptr,"Guest already stopped");
                if(op=="shutdown") {
                    require(state=="Running","Resume before shutdown");
                    checked(virDomainShutdownFlags(vm.get(),VIR_DOMAIN_SHUTDOWN_ACPI_POWER_BTN));
                    note="Shutdown requested. Waiting for the guest.";
                } else if(op=="pause") checked(virDomainSuspend(vm.get()));
                else checked(virDomainResume(vm.get()));
            } else {
                require(!vm,"Stop this guest before changing it");
                if(op=="start" || op=="headless") {
                    require(kvm,"KVM access unavailable");
                    bool preferred=p["arc"]==true;
                    auto launch=[&](const Arc &candidate){
                        auto text=config(p,candidate,op=="start");
                        vm.reset(virDomainCreateXML(conn.get(),text.c_str(),0));
                    };
                    launch(gpu);
                    if(!vm && preferred && gpu.ready()) {
                        vm=lookup(conn.get(),id);
                        if(!vm) {launch(Arc{});note="Arc unavailable. Retried with virtual graphics.";}
                    } else if(preferred && !gpu.ready()) note="Using virtual graphics. "+gpu.status;
                    if(!vm) checked(-1);
                } else if(op=="check") {
                    if(p["kind"]=="disk") {
                        standalone(dir/"system.qcow2");
                        imageTool({"check","-f","qcow2",dir/"system.qcow2"});
                        note="Disk check passed. No changes made.";
                    } else {
                        config(p,{},false);
                        note="Kernel and boot archive verified.";
                    }
                } else {
                    if(op=="arc") p["arc"]=!p["arc"].get<bool>();
                    else if(op=="net" && p["kind"]=="disk") p["net"]=!p["net"].get<bool>();
                    else if(op=="eject" && p["kind"]=="disk") p["media"]="";
                    else if(op=="ram" || op=="cpus") {
                        int n=p.at(op);
                        p[op]=n>=8?2:n*2;
                    } else throw runtime_error("Unknown operation");
                    atomicWrite(dir/"profile.json",p.dump());
                }
            }
        }
        p["state"]=status(vm.get());
        p["attached"]=false;
        if(vm) {
            unique_ptr<char,decltype(&free)> desc(virDomainGetXMLDesc(vm.get(),0),free);
            if(desc) p["attached"]=string_view(desc.get()).find("<hostdev ")!=string_view::npos;
        }
    }
    require(handled,"Select a VM");
    unsigned long version=0;
    checked(virConnectGetLibVersion(conn.get(),&version));
    auto format=[](unsigned long n){return to_string(n/1000000)+"."+to_string(n/1000%1000)+"."+to_string(n%1000);};
    string qemu=readLine(tools/"qemu.version");
    return {{"machines",rows},{"session",format(version)},{"qemu",qemu},{"kvm",kvm},{"gpu",gpu.status},
            {"ready",gpu.ready()},{"selected",key},{"note",note}};
}
int main(int argc,char **argv) {
    try {
        alarm(argc>=2 && string(argv[1])=="import"?3600:40);
        cout<<perform(argc>=2?argv[1]:"list",argc>=3?argv[2]:"").dump()<<endl;
    } catch(const exception &e) {
        cout<<json{{"error",e.what()}}.dump(-1,' ',false,json::error_handler_t::replace)<<endl;
        return 1;
    }
}
