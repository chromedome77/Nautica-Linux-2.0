// Sysfs and procfs only. No filesystems are mounted to inspect disks.
#include <charconv>
#include <cstdint>
#include <sys/mman.h>

struct Inventory {
    struct Device {string name,model,kind,detail;};
    vector<Device> storage,devices;
    string board,bios,cpu,release;
    unsigned cores=0,drives=0;
    static string value(string s) {
        auto i=s.find_first_not_of(" \t");
        return i==string::npos?"":s.substr(i,s.find_last_not_of(" \t")-i+1);
    }
    static uint64_t number(const string &s){
        uint64_t n=0;
        auto r=from_chars(s.data(),s.data()+s.size(),n);
        return r.ec==errc() && r.ptr==s.data()+s.size()?n:0;
    }
    static string capacity(uint64_t mib){
        if(mib<1024)return to_string(mib)+" MiB";
        char b[40];
        snprintf(b,sizeof b,"%.1f GiB",mib/1024.);
        return b;
    }
    static vector<string> entries(string dir){
        vector<string> result;
        error_code ec;
        fs::directory_iterator it(dir,ec);
        for(;!ec && it!=fs::directory_iterator();it.increment(ec))
            result.push_back(it->path().filename());
        sort(result.begin(),result.end());
        return result;
    }
    void scan(){
        release=first("/proc/sys/kernel/osrelease");
        board=first("/sys/class/dmi/id/board_name");
        if(board.empty())board=first("/sys/class/dmi/id/product_name");
        bios=first("/sys/class/dmi/id/bios_vendor");
        auto version=first("/sys/class/dmi/id/bios_version");
        if(!version.empty() && version!="unknown")bios+="   "+version;
        cores=sysconf(_SC_NPROCESSORS_ONLN);
        ifstream info("/proc/cpuinfo");
        for(string line;getline(info,line);)if(line.starts_with("model name")){
            cpu=value(safe(line.substr(line.find(':')+1)));break;
        }
        drives=0;storage.clear();devices.clear();
        for(const auto &id:entries("/sys/class/block")){
            if(id.starts_with("loop") || id.starts_with("ram") || id.starts_with("zram"))continue;
            string path="/sys/class/block/"+id+"/";
            auto size=number(first(path+"size"));
            if(!size)continue;
            string part=first(path+"partition");
            string name=value(first(path+"device/model"));
            if(!part.empty())name="Partition "+part;
            else ++drives;
            string kind=part.empty()?(first(path+"removable")=="1"?"Removable":"Disk"):"Volume";
            if(name.empty())name=first(path+"device/vendor");
            string amount=size<2048?to_string(size/2)+" KiB":capacity(size/2048);
            storage.push_back({id,name,kind,amount});
        }
        for(auto &id:entries("/sys/bus/pci/devices")){
            string p="/sys/bus/pci/devices/"+id+"/";
            auto type=first(p+"class");
            if(type.size()<4)continue;
            string family=type.substr(2,2);
            string kind=family=="01"?"Storage":family=="02"?"Network":family=="03"?"Display":
                family=="04"?"Audio":family=="0c"?"Serial bus":family=="06"?"Bridge":"Other";
            error_code ec;
            auto driver=fs::read_symlink(p+"driver",ec).filename().string();
            auto hex=[](string v){return v.starts_with("0x")?v.substr(2):v;};
            devices.push_back({id,kind,hex(first(p+"vendor"))+":"+hex(first(p+"device")),ec?"Unbound":driver});
        }
        stable_partition(devices.begin(),devices.end(),[](const Device &d){return d.model!="Bridge" && d.model!="Other";});
    }
    static uint64_t memory(const string &field){
        ifstream in("/proc/meminfo");
        for(string line;getline(in,line);)if(line.starts_with(field+":")){
            string v=value(line.substr(field.size()+1));
            return number(v.substr(0,v.find(' ')))/1024;
        }
        return 0;
    }
    static string temperature(){
        for(auto &id:entries("/sys/class/hwmon")){
            string p="/sys/class/hwmon/"+id+"/";
            if(first(p+"name")!="coretemp")continue;
            auto t=number(first(p+"temp1_input"));
            if(t && t<=150000)return to_string(t/1000)+" C";
        }
        return "Unavailable";
    }
};

static string memory_test(){
    constexpr size_t bytes=32<<20;
    if(Inventory::memory("MemAvailable")<128)return "Skipped - free memory is low";
    void *map=mmap(nullptr,bytes,PROT_READ|PROT_WRITE,MAP_PRIVATE|MAP_ANONYMOUS,-1,0);
    if(map==MAP_FAILED)return "Allocation failed";
    auto mem=static_cast<volatile uint64_t*>(map);
    bool ok=true;
    for(uint64_t pattern:{0x5555555555555555ULL,0xaaaaaaaaaaaaaaaaULL}){
        for(size_t i=0;i<bytes/8;++i)mem[i]=pattern^i;
        for(size_t i=0;i<bytes/8;++i)if(mem[i]!=(pattern^i))ok=false;
    }
    munmap(map,bytes);
    return ok?"Passed   /   32 MiB":"Memory mismatch";
}
