// Only the local installer supplies both IDs. No search for an arbitrary Linux root.
#include <blkid/blkid.h>
#include <sstream>
#include <sys/statvfs.h>

static string arch_partition(){
    istringstream args(line("/proc/cmdline"));
    string pair;
    for(string item;args>>item;)if(item.starts_with("nautica.arch=")){
        if(!pair.empty())return {};
        pair=item.substr(13);
    }
    if(pair.size()!=73 || pair[36]!=',')return {};
    string device;
    error_code ec;
    for(auto &entry:fs::directory_iterator("/sys/class/block",ec)){
        string id=entry.path().filename();
        if(!id.starts_with("nvme") || line(entry.path().string()+"/partition").empty())continue;
        ifstream info(entry.path()/"uevent");
        for(string s;getline(info,s);)if(s=="PARTUUID="+pair.substr(0,36)){
            if(!device.empty())return {};
            device="/dev/"+id;
        }
    }
    if(ec || device.empty())return {};
    auto probe=blkid_new_probe_from_filename(device.c_str());
    if(!probe)return {};
    const char *type=nullptr,*uuid=nullptr;
    bool match=!blkid_do_safeprobe(probe) &&
        !blkid_probe_lookup_value(probe,"TYPE",&type,nullptr) && !strcmp(type,"ext4") &&
        !blkid_probe_lookup_value(probe,"UUID",&uuid,nullptr) && pair.substr(37)==uuid;
    blkid_free_probe(probe);
    return match?device:string{};
}

static bool admin_login(int logfd){
    // Only the account databases come from disk. PAM policy and code stay in RAM.
    struct stat st{};
    if(lstat("/mnt/etc",&st) || !S_ISDIR(st.st_mode) || st.st_uid || st.st_mode&022)return false;
    for(auto file:{"/etc/passwd","/etc/group","/etc/shadow"}){
        string source=string("/mnt")+file;
        if(lstat(source.c_str(),&st) || !S_ISREG(st.st_mode) || st.st_uid || st.st_mode&022 ||
           mount(source.c_str(),file,nullptr,MS_BIND,nullptr))return false;
    }
    pam_conv conv{misc_conv,nullptr};
    pam_handle_t *pam=nullptr;
    int rc=pam_start("nautica-repair",nullptr,&conv,&pam);
    if(rc==PAM_SUCCESS)rc=pam_authenticate(pam,PAM_DISALLOW_NULL_AUTHTOK);
    if(rc==PAM_SUCCESS)rc=pam_acct_mgmt(pam,0);
    if(rc!=PAM_SUCCESS)dprintf(logfd,"PAM result %d\n",rc);
    if(pam)pam_end(pam,rc);
    for(auto file:{"/etc/shadow","/etc/group","/etc/passwd"})if(umount(file))return false;
    return rc==PAM_SUCCESS;
}

static void repair_arch(int logfd){
    termios mode{};
    check(!tcgetattr(0,&mode),"terminal");
    mode.c_lflag|=ECHO|ICANON|ISIG;
    check(!tcsetattr(0,TCSAFLUSH,&mode),"reset tty");
    printf("\033[0m\033[?25h\033[H\033[2J  Repair Arch   /   Sign in with a local administrator account. Ctrl+C cancels.\n");
    const string disk=arch_partition();
    constexpr unsigned long flags=MS_NOSUID|MS_NODEV;
    if(disk.empty() || disk!=line("/run/arch-root") || unshare(CLONE_NEWNS|CLONE_NEWNET) ||
       mount(nullptr,"/",nullptr,MS_PRIVATE|MS_REC,nullptr) ||
       mount(disk.c_str(),"/mnt","ext4",flags|MS_RDONLY|MS_NOEXEC,"noload")){
        puts("Cannot inspect the installed Arch root. Disk left offline.");return;
    }
    if(!admin_login(logfd)){
        dprintf(logfd,"REPAIR DENIED\n");
        puts("Sign-in unavailable or refused. No changes made.");return;
    }
    struct statvfs mounted{};
    if(umount("/mnt") || disk!=arch_partition() ||
       mount(disk.c_str(),"/mnt","ext4",flags,"errors=remount-ro") ||
       statvfs("/mnt",&mounted) || (mounted.f_flag&ST_RDONLY)){
        puts("Cannot mount Arch read/write. No repair was attempted.");return;
    }
    // When the shell exits the kernel terminates its background children too.
    check(!unshare(CLONE_NEWPID),"repair session");
    pid_t shell=fork();
    check(shell>=0,"repair shell");
    if(!shell){
        check(!mount("proc","/proc","proc",flags|MS_NOEXEC,nullptr),"private proc");
        check(!chdir("/mnt"),"Arch root");
        setenv("PS1","repair \\w # ",1);
        setenv("HOME","/root",1);setenv("USER","root",1);setenv("HISTFILE","/dev/null",1);
        puts("Arch is read/write at /mnt. You are root. Other disks and EFI remain offline.");
        puts("lsblk -f    findmnt /mnt    journalctl --root=/mnt -b -1    nano /mnt/etc/fstab");
        puts("Type exit to sync, unmount and return to Recovery Desk.");
        dprintf(logfd,"REPAIR READY\n");
        launch({"/usr/bin/bash","--noprofile","--norc","-i"});
    }
    int status;
    while(waitpid(shell,&status,0)<0 && errno==EINTR){}
    sync();
    if(umount("/mnt"))puts("Closing the private mount namespace.");
    dprintf(logfd,"REPAIR END\n");
}
