// Verify the readable RAM-resident tools against the manifest packed with this kernel.
static bool verify_kit(){
    pid_t child=fork();
    if(child<0)return false;
    if(!child){
        int fd=open("/dev/null",O_WRONLY|O_CLOEXEC);
        if(fd<0 || dup2(fd,1)<0 || dup2(fd,2)<0)_exit(127);
        execl("/usr/bin/sha256sum","sha256sum","-c","/etc/nautica/kit.sha256",nullptr);
        _exit(127);
    }
    int status=0;
    return waitpid(child,&status,0)==child && status==0;
}
