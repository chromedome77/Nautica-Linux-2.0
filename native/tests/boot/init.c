// PID 1 in the diskless test initramfs. Only ever create two fixed variables
// in a fresh OVMF store. Refuse to run outside the dedicated QEMU machine.
#include <err.h>
#include <fcntl.h>
#include <stdio.h>
#include <string.h>
#include <sys/mount.h>
#include <sys/reboot.h>
#include <sys/utsname.h>
#include <uchar.h>
#include <unistd.h>

#define VENDOR "-4a67b082-0a4c-41cf-b6c7-440b29bb8c4f"

static void create(const char *file, const char16_t *entry, size_t size) {
    unsigned char data[128] = {7}; // NV | BOOTSERVICE_ACCESS | RUNTIME_ACCESS
    memcpy(data+4, entry, size);
    int fd = open(file, O_WRONLY|O_CREAT|O_EXCL, 0600);
    if (fd < 0 || write(fd, data, size+4) != (ssize_t)size+4 || close(fd))
        err(1, "%s", file);
}

int main(int argc, char **argv) {
    if (getpid() != 1 || mount("sysfs","/sys","sysfs",MS_RDONLY,NULL)) return 1;
    FILE *dmi = fopen("/sys/class/dmi/id/product_name", "r");
    char product[64];
    if (!dmi || !fgets(product,sizeof product,dmi) || strcmp(product,"Nautica Boot Test\n"))
        errx(1,"Wrong machine");
    struct utsname u;
    if (uname(&u) || mount("efivarfs","/vars","efivarfs",0,NULL) || chdir("/vars"))
        err(1,"No EFI support");
    printf("KERNEL %s\n",u.release);
    const char *names[] = {"LoaderInfo","LoaderEntries","LoaderEntrySelected","LoaderEntryDefault","LoaderEntryOneShot"};
    for (size_t i=0;i<sizeof names/sizeof *names;i++) {
        char file[128];
        snprintf(file,sizeof file,"%s" VENDOR,names[i]);
        FILE *f = fopen(file,"rb");
        if (!f) continue;
        printf("EFI %s ",names[i]);
        for (int c; (c=fgetc(f))!=EOF;) printf("%02x",c);
        puts("");
        fclose(f);
    }
    if (argc==2 && !strcmp(argv[1],"stage") && access("LoaderEntryDefault" VENDOR,F_OK)) {
        create("LoaderEntryDefault" VENDOR,u"absent.conf",sizeof u"absent.conf");
        create("LoaderEntryOneShot" VENDOR,u"lts.conf",sizeof u"lts.conf");
        puts("STAGED");
    }
    if (argc==2 && !strcmp(argv[1],"fail")) {
        puts("TRIAL REJECTED");
        fflush(stdout);
        return 1; // PID 1 exit causes a kernel panic before marking the boot good.
    }
    puts("BOOT OK");
    fflush(stdout);
    reboot(RB_POWER_OFF);
    return 1;
}
