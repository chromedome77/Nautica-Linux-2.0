// In-process ABI test. The dummy master never starts a program.
#include <assert.h>
#include <pty.h>
#include <stdio.h>
#include "../Swift/Terminal.c"
static int started;
void dirty(void) {}
void input(int type,int desktop,int status) {
    assert(type==20 && !desktop && status==1);
    started=1;
}
static void feed(const char *s) {
    vterm_input_write(term,s,strlen(s));
    vterm_screen_flush_damage(screen);
}
int main(void) {
    int pair[2],pty,slave;
    assert(!socketpair(AF_UNIX,SOCK_SEQPACKET,0,pair));
    assert(!openpty(&pty,&slave,NULL,NULL,NULL));
    request=pair[0];
    struct iovec vec={.iov_base="pty",.iov_len=3};
    union {struct cmsghdr header;char bytes[CMSG_SPACE(sizeof(int))];} buf={0};
    struct msghdr msg={.msg_iov=&vec,.msg_iovlen=1,.msg_control=&buf,.msg_controllen=sizeof(buf)};
    struct cmsghdr *header=CMSG_FIRSTHDR(&msg);
    header->cmsg_len=CMSG_LEN(sizeof(int));
    header->cmsg_level=SOL_SOCKET;
    header->cmsg_type=SCM_RIGHTS;
    memcpy(CMSG_DATA(header),&pty,sizeof(int));
    assert(sendmsg(pair[1],&msg,0)==3);
    reply();
    assert(started && terminal_running());
    terminal_size(24,109);
    struct winsize size;
    assert(!ioctl(slave,TIOCGWINSZ,&size) && size.ws_row==24 && size.ws_col==109);
    feed("\033[1;38;2;120;170;220mHello\033[0m");
    TerminalCell cell=terminal_cell(0,0);
    assert(cell.bold && cell.chars[0]=='H' && cell.foreground==0x78aadc && terminal_cursor()==5);
    feed("\033[?1049h\033[2J\033[3;2H!\033[?25l");
    assert(terminal_cursor()==-1 && terminal_cell(2,1).chars[0]=='!');
    feed("\033[?25h\033[?1049l");
    assert(terminal_cell(0,0).chars[0]=='H');
    terminal_key(XKB_KEY_c,'c',VTERM_MOD_CTRL);
    terminal_key(XKB_KEY_Up,0,0);
    assert(pending==4 && !memcmp(queue,"\003\033[A",4));
    pending=0;
    feed("\033[?2004h");
    assert(terminal_paste("code") && pending==16 && !memcmp(queue,"\033[200~code\033[201~",16));
    for (int i=0;i<2100;i++) feed("\r\nline");
    assert(terminal_history()==2000 && terminal_scroll(3000)==2000);
    assert(terminal_cell(1,0).chars[0]=='l');
    terminal_size(29,114);
    terminal_close();
    assert(!terminal_running() && terminal_history()==0);
    close(pair[1]);close(pty);close(slave);
    puts("PTY handoff, resize, colors, alternate screen, control keys, paste and scrollback passed.");
}
