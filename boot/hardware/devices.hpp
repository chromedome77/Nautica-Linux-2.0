// A read-only hardware trial never opens block devices for mounting or repair.
#include <filesystem>
#include <set>
namespace fs=std::filesystem;

static void workstation(bool basic,bool startup) {
    ofstream report("/run/hardware");
    auto note=[&](const string &text) {
        report<<text<<"\n";
        printf("DEVICE %s\n",text.c_str());
    };
    auto load=[&](const string &driver) {
        int status=0;
        pid_t job=spawn({"/usr/bin/modprobe",driver});
        if(waitpid(job,&status,0)!=job || status) note(driver+" unavailable");
    };
    set<string> devices;
    vector<fs::path> pci;
    for(const auto &entry:fs::directory_iterator("/sys/bus/pci/devices")) {
        const string path=entry.path();
        devices.insert(line(path+"/vendor")+":"+line(path+"/device"));
        pci.push_back(entry.path());
    }
    if(startup)for(auto name:{"hid_logitech_dj","hid_logitech_hidpp","hid_logitech"})load(name);
    for(const auto &name:{"nvme","ahci","sd_mod","xhci_pci","usbhid","hid_generic","usb_storage","uas",
                          "psmouse","uinput","virtio_pci","virtio_blk","bochs"}) load(name);
    if(startup) {
        for(auto name:{"coretemp","vmd"})load(name);
    } else if(!basic) {
        if(devices.contains("0x10de:0x2c02")) load("nvidia_drm");
        if(devices.contains("0x8086:0x56a5")) load("i915");
    }
    if(!startup){
        load("virtio_net");
        if(devices.contains("0x10ec:0x8126")) {load("realtek");load("r8169");}
        if(devices.contains("0x8086:0x2725")) {load("iwlwifi");load("iwlmvm");}
        for(const auto &name:{"btusb","snd_hda_intel","snd_hda_codec_nvhdmi",
                              "snd_hda_codec_intelhdmi","snd_usb_audio"}) load(name);
    }
    // A keyboard may be behind a hub. Wait for enumeration before choosing a seat.
    for(int i=0;i<40;++i) {
        int fd=input_device(false,BUS_USB);
        if(fd>=0) {close(fd);break;}
        usleep(100000);
    }
    note("CPUs online "+line("/sys/devices/system/cpu/online"));
    for(const auto &path:pci) {
        string type=line(path.string()+"/class").substr(2,2);
        if(type!="01" && type!="02" && type!="03" && type!="04" && type!="0c") continue;
        error_code ec;
        string driver=fs::read_symlink(path/"driver",ec).filename();
        note(line(path.string()+"/vendor")+":"+line(path.string()+"/device")+"   "+(ec?"unbound":driver));
    }
    for(auto dir:{"block","net","drm","sound"})
        if(fs::exists(string("/sys/class/")+dir))
            for(const auto &entry:fs::directory_iterator(string("/sys/class/")+dir)) {
                string name=entry.path().filename();
                if(name.starts_with("loop") || name.starts_with("ram") || name=="lo") continue;
                if(string(dir)=="sound" && !name.starts_with("card")) continue;
                note(string(dir)+"   "+name);
            }
    note("RAM session. No system disk mounted.");
}
