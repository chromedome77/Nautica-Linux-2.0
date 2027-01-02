#include "PlayerVideo.h"
#include <sys/socket.h>
#include <sys/un.h>
#include <unistd.h>

static int channel=-1;

int player_surface_open(void) {
    if(channel>=0) close(channel);
    channel=-1;
    if(!player_gpu_supported()) return 0;
    struct sockaddr_un addr={.sun_family=AF_UNIX,.sun_path="/run/player/surfaces"};
    int fd=socket(AF_UNIX,SOCK_SEQPACKET|SOCK_CLOEXEC|SOCK_NONBLOCK,0);
    if(fd<0) return 0;
    if(connect(fd,(const struct sockaddr *)&addr,sizeof addr)<0) {close(fd);return 0;}
    channel=fd;
    return 1;
}

int player_surface_show(unsigned texture, uint32_t ticket) {
    for(int attempt=0;attempt<4 && channel>=0;++attempt){
        uint32_t frame[16];
        struct iovec io={frame,sizeof frame};
        union {struct cmsghdr align; char bytes[CMSG_SPACE(2*sizeof(int))];} control;
        struct msghdr m={.msg_iov=&io,.msg_iovlen=1,.msg_control=control.bytes,.msg_controllen=sizeof control};
        ssize_t size=recvmsg(channel,&m,MSG_DONTWAIT|MSG_CMSG_CLOEXEC);
        if(size<=0) return 0;
        struct cmsghdr *hdr=CMSG_FIRSTHDR(&m);
        if(!hdr || hdr->cmsg_type!=SCM_RIGHTS || hdr->cmsg_level!=SOL_SOCKET) return 0;
        int *fds=(int*)CMSG_DATA(hdr);
        size_t n=(hdr->cmsg_len-CMSG_LEN(0))/sizeof(int);
        int current=size==sizeof frame && frame[15]==ticket;
        int ok=current && n==2 && !(m.msg_flags&(MSG_TRUNC|MSG_CTRUNC)) && player_gpu_video(texture,fds[0],fds[1],frame);
        for(size_t i=0;i<n;++i)close(fds[i]);
        if(!current)continue;
        uint32_t reply=ok?ticket:0;
        return send(channel,&reply,sizeof reply,MSG_NOSIGNAL)==sizeof reply && ok;
    }
    return 0;
}
