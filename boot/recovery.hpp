#include <filesystem>
namespace fs=std::filesystem;

static void modules(const string &name,const string &release) {
    for(int i=0;;++i) {
        string path="/"+name+"-"+release+"-"+to_string(i)+".ko";
        int fd=open(path.c_str(),O_RDONLY|O_CLOEXEC);
        if (fd<0 && errno==ENOENT) return;
        check(fd>=0 && !syscall(SYS_finit_module,fd,"",0),name.c_str());
        close(fd);
    }
}

static bool equal_file(const string &a,const string &b) {
    ifstream x(a,ios::binary),y(b,ios::binary);
    if(!x || !y) return false;
    char one[65536],two[65536];
    while(x && y) {
        x.read(one,sizeof one);
        y.read(two,sizeof two);
        if(x.gcount()!=y.gcount() || memcmp(one,two,x.gcount())) return false;
    }
    return x.eof() && y.eof() && !x.bad() && !y.bad();
}

static bool system_file(const string &path,struct stat &st) {
    return !lstat(path.c_str(),&st) && S_ISREG(st.st_mode) && st.st_uid==0 &&
           st.st_nlink==1 && !(st.st_mode&0022);
}

// A power cut can leave the replacement or its backup in place. Reuse
// either only if it has the expected metadata and exactly the intended bytes.
static bool prepare_copy(const string &path,const string &source,bool executable) {
    struct stat st{};
    error_code ec;
    if(lstat(path.c_str(),&st) && (errno!=ENOENT || !fs::copy_file(source,path,fs::copy_options::none,ec)))
        return false;
    return system_file(path,st) && (!executable || (st.st_mode&0111)==0111) && equal_file(path,source);
}

static bool restore(const string &name,const string &source,bool repair) {
    string dst="/system/"+name, prev=dst+".previous", tmp=dst+".new";
    struct stat st{};
    bool present=!lstat(dst.c_str(),&st);
    if(present ? !system_file(dst,st) : errno!=ENOENT) return false;
    bool executable=name!="rc.xml";
    if(present && equal_file(dst,source) && (!executable || (st.st_mode&0111)==0111)) return true;
    if(!repair || (present && !prepare_copy(prev,dst,false))) return false;
    if(!prepare_copy(tmp,source,executable)) return false;
    sync();
#ifdef NAUTICA_TEST_CUT
    puts("STAGED BEFORE RENAME");
    for(;;) pause();
#endif
    if(rename(tmp.c_str(),dst.c_str())) return false;
    sync();
    ofstream("/run/repairs",ios::app)<<"Restored "<<name<<(present?" and saved a previous copy.":".")<<"\n";
    printf("RESTORED %s\n",name.c_str());
    return equal_file(dst,source);
}

static bool verify_system(bool repair) {
    struct stat st{};
    if(line("/sys/block/vda/serial")!="NAUTICA-TEST" || lstat("/system",&st) || st.st_uid || st.st_mode&0022 ||
       !system_file("/system/.format",st) || line("/system/.format")!="nautica-v1")return false;
    if(repair) printf("ADMIN uid=%d\n",geteuid());
    return restore("labwc",SERVER,repair) && restore("rc.xml",APP "/labwc/rc.xml",repair) &&
        restore("PacificNative",APP "/PacificNative",repair);
}

static bool volume(bool repair) {
    if(line("/sys/block/vda/serial")!="NAUTICA-TEST" ||
       mount("/dev/vda","/system","ext4",MS_NODEV|MS_NOSUID,nullptr)) return false;
    struct stat st{};
    if (lstat("/system",&st) || st.st_uid || st.st_mode&0022 ||
       !system_file("/system/.format",st) || line("/system/.format")!="nautica-v1") {
        umount("/system");
        return false;
    }
    return verify_system(repair);
}

static bool recovery(const string &release,bool valid,bool direct=false) {
    string disk=line("/sys/block/vda/serial")=="NAUTICA-TOOLS"?"vda":"vdb";
    if(!direct && (line("/sys/block/"+disk+"/serial")!="NAUTICA-TOOLS" ||
       mount(("/dev/"+disk).c_str(),"/rescue","ext4",MS_RDONLY|MS_NOSUID|MS_NODEV,"noload"))) return false;
    ofstream report("/run/recovery");
    report<<(valid?"  System files match the boot archive.":"  Review needed. The system volume could not be verified.")<<"\n";
    modules("virtio_net",release);
    finish(spawn({"/usr/bin/ip","link","set","lo","up"}));
    if (!access("/sys/class/net/eth0",F_OK)) {
        auto ip=[](string args) {
            vector<string> cmd{"/usr/bin/ip"};
            istringstream input(args);
            for(string arg;input>>arg;) cmd.push_back(arg);
            int status;
            return waitpid(spawn(cmd),&status,0)>0 && !status;
        };
        bool up=ip("link set eth0 up") && ip("addr add 10.0.2.15/24 dev eth0") &&
                ip("route add default via 10.0.2.2");
        if (up) ofstream("/etc/resolv.conf")<<"nameserver 10.0.2.3\n";
        report<<(up?"  Virtual Ethernet configured.":"  Link unavailable. Local tools remain usable.")<<"\n";
    } else report<<"  Offline. Editors and local AI are available.\n";
    return true;
}
