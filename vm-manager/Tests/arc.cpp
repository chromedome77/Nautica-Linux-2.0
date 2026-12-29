#include "../core/arc.hpp"
#include <cassert>

int main(int argc,char **argv) {
    assert(argc==2);
    fs::path root=argv[1];
    auto pci=root/"sys/bus/pci/devices",iommu=root/"sys/kernel/iommu_groups";
    auto driver=root/"drivers/vfio-pci";
    fs::create_directories(driver);
    fs::create_directories(root/"dev/vfio");
    fs::create_directories(pci);
    ofstream(root/"dev/vfio/vfio").put('0');
    auto add=[&](string slot,string id,string group,string cls) {
        auto card=root/"switch"/group/slot;
        auto isolation=iommu/group;
        fs::create_directories(card);
        fs::create_directories(isolation/"devices");
        fs::create_directory_symlink(card,pci/slot);
        fs::create_directory_symlink(card,isolation/"devices"/slot);
        fs::create_directory_symlink(isolation,card/"iommu_group");
        ofstream(card/"vendor")<<(id=="0x2c02"?"0x10de":"0x8086");
        ofstream(card/"device")<<id;
        ofstream(card/"class")<<cls;
        ofstream(card/"reset_method")<<"flr bus";
        ofstream(card/"boot_vga")<<(id=="0x2c02"?"1":"0");
        ofstream(card/"subsystem_vendor")<<"test";
        ofstream(card/"subsystem_device")<<"test";
        ofstream(root/"dev/vfio"/group).put('0');
        return card;
    };
    auto display=add("0000:01:00.0","0x2c02","1","0x030000");
    fs::create_directories(root/"drivers/nvidia");
    fs::create_directory_symlink(root/"drivers/nvidia",display/"driver");
    auto g=add("0000:02:00.0","0x56a5","2","0x030000");
    assert(!inspectArc(root).ready());
    auto a=add("0000:03:00.0","0x4f92","3","0x040300");
    fs::create_directory_symlink(driver,g/"driver");
    assert(!inspectArc(root).ready());
    fs::create_directory_symlink(driver,a/"driver");
    auto pair=inspectArc(root);
    assert(pair.ready() && pair.devices[0]==g.filename() && pair.devices[1]==a.filename());
    auto shared=iommu/"3/devices/other";
    ofstream(shared).put('0');
    assert(!inspectArc(root).ready());
    fs::remove(shared);
    for(auto [path,value]:vector<std::pair<fs::path,string>>{{a/"reset_method","bus"},{g/"boot_vga","1"},
         {a/"subsystem_device","foreign"},{display/"boot_vga","0"}}) {
        string old=readLine(path);
        ofstream(path)<<value;
        assert(!inspectArc(root).ready());
        ofstream(path)<<old;
    }
    auto unsafe=root/"sys/module/vfio_iommu_type1/parameters/allow_unsafe_interrupts";
    fs::create_directories(unsafe.parent_path());
    ofstream(unsafe)<<"Y";
    assert(!inspectArc(root).ready());
    fs::remove(unsafe);
    assert(inspectArc(root).ready());
    fs::remove(root/"dev/vfio/2");
    assert(!inspectArc(root).ready());
}
