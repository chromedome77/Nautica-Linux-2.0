#pragma once
#include <filesystem>
#include <fstream>
#include <regex>
#include <set>
#include <unistd.h>

namespace fs=std::filesystem;
using namespace std;
inline string readLine(const fs::path &path) {
    string line;
    getline(ifstream(path),line);
    return line;
}
struct Arc {
    string status;
    vector<string> devices{};
    bool ready() const { return devices.size()==2; }
};

// On this board audio and graphics sit behind different downstream ports on the same switch.
inline Arc inspectArc(const fs::path &root="/") try {
    auto bus=root/"sys/bus/pci/devices";
    vector<fs::path> graphics,sound,display;
    for(auto &e:fs::directory_iterator(bus)) {
        auto p=e.path();
        string id=readLine(p/"vendor")+":"+readLine(p/"device");
        if(id=="0x8086:0x56a5" && readLine(p/"class").starts_with("0x03")) graphics.push_back(p);
        if(id=="0x8086:0x4f92" && readLine(p/"class")=="0x040300") sound.push_back(p);
        if(id=="0x10de:0x2c02" && readLine(p/"boot_vga")=="1" && fs::exists(p/"driver")) display.push_back(p);
    }
    if(graphics.size()!=1 || sound.size()!=1) return {"No unique Arc A380 and audio pair"};
    if(display.size()!=1) return {"Host RTX display is unconfirmed"};
    auto g=graphics.front(),a=sound.front();
    auto switchOf=[](auto p){return fs::canonical(p).parent_path().parent_path();};
    if(switchOf(g)!=switchOf(a) || readLine(g/"boot_vga")!="0") return {"Arc may be a host display"};
    for(auto key:{"subsystem_vendor","subsystem_device"})
        if(readLine(g/key).empty() || readLine(g/key)!=readLine(a/key)) return {"Different Arc board IDs"};
    auto modules=root/"sys/module";
    for(auto flag:{"vfio/parameters/enable_unsafe_noiommu_mode","vfio_iommu_type1/parameters/allow_unsafe_interrupts"}) {
        auto p=modules/flag;
        if(fs::exists(p) && readLine(p)!="N" && readLine(p)!="0") return {"Unsafe VFIO settings"};
    }
    set<string> pair={g.filename(),a.filename()};
    if(pair.size()!=2) return {"Invalid GPU pair"};
    bool bound=true,accessible=true;
    for(const auto &p:{g,a}) {
        if(!regex_match(p.filename().string(),regex("[0-9a-f]{4}:[0-9a-f]{2}:[0-9a-f]{2}\\.[0-7]")))
            return {"Invalid device identifier"};
        if(!readLine(p/"reset_method").starts_with("flr")) return {"Function reset unavailable"};
        auto group=fs::canonical(p/"iommu_group");
        if(group.parent_path()!=fs::canonical(root/"sys/kernel/iommu_groups") ||
           !regex_match(group.filename().string(),regex("[0-9]+"))) return {"IOMMU group missing"};
        set<string> members;
        for(auto &member:fs::directory_iterator(group/"devices")) members.insert(member.path().filename());
        if(!members.contains(p.filename())) return {"IOMMU membership changed"};
        for(auto &name:members) if(!pair.contains(name)) return {"IOMMU group shared with host"};
        if(!fs::exists(p/"driver") || fs::canonical(p/"driver").filename()!="vfio-pci") bound=false;
        if(access((root/"dev/vfio"/group.filename()).c_str(),R_OK|W_OK)) accessible=false;
    }
    if(!bound) return {"Arc A380 + audio isolated, awaiting VFIO"};
    if(!accessible || access((root/"dev/vfio/vfio").c_str(),R_OK|W_OK)) return {"No access to VFIO group"};
    return {"Arc A380 + audio ready",{g.filename().string(),a.filename().string()}};
} catch(const fs::filesystem_error &) { return {"Device isolation unavailable"}; }
