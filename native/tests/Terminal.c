// In-process ABI test. The dummy master never starts a program.
#include <assert.h>
#include <pty.h>
#include <stdio.h>
#include "../Swift/Bridge/Terminal.c"
static int started;
static double now;
double frame_time(void) {return now;}
void dirty(void) {}
void input(int type,int desktop,int status) {
    assert(type==20 && !desktop && (status==1 || status==3));
    started=status;
}
static void feed(const char *s) {
    say(cur,s);
}
static void check_links(void) {
    cur=sessions[0]=calloc(1,sizeof(Session));
    cur->master=cur->request=-1;cur->rows=3;cur->cols=20;
    screen_for(cur);
    const char *dest="file:///home/test/photo.png";
    feed("\033]8;id=1;file:///home/");
    feed("test/photo.png\033\\View the screenshot\033]8;;\033\\.");
    assert(terminal_link(0,0) && !strcmp(terminal_link(0,18),dest) && !terminal_link(0,19));
    feed("\r\nnext\r\nline\r\nlast");
    assert(!terminal_link(0,0) && terminal_scroll(1)==1 && !strcmp(terminal_link(0,2),dest));
    terminal_scroll(-1);
    feed("\033[?1049h\033[H\033]8;;https://example.org/a;b\aGo\033]8;;\a");
    assert(!strcmp(terminal_link(0,0),"https://example.org/a;b"));
    feed("\033[Hx");
    assert(!terminal_link(0,0) && terminal_link(0,1));
    feed("\033[2J");
    assert(!terminal_link(0,1));
    feed("\033[?1049l\033[H\033]8;;file:///home/a\aA\033]8;;\a");
    for (int i=0;i<DESTINATIONS;i++) feed("\033[2;1H\033]8;;file:///home/b\aB\033]8;;\a");
    assert(!terminal_link(0,0) && terminal_link(1,0) && !terminal_link(1,1));
    terminal_size(10,40);
    assert(!terminal_link(1,0));
    feed("\033[H\033]8;;file:///home/");
    for(int i=0;i<MAX_URI;i++) feed("x");
    feed("\aToo long\033]8;;\a");
    assert(!terminal_link(0,0));
    terminal_close();
}
static void check_frames(void) {
    Session *t=cur=sessions[0]=calloc(1,sizeof(Session));
    cur->master=cur->request=-1;cur->rows=3;cur->cols=20;
    screen_for(t);
    struct pollfd fds[2+2*TERMINALS];
    const char *start="\033[?2026h\033[3;1H\033[2K";
    const char *end="B\033[?2026l";
    // A background redraw may happen at every possible byte boundary.
    feed("\033[3;1HA");
    for (const char *c=start;*c;c++) {
        receive(t,c,1);
        assert(terminal_cell(2,0).chars[0]=='A');
    }
    assert(terminal_watch(fds,5000)==1000 && terminal_watch(fds,5)==5);
    for (const char *c=end;*c;c++) {
        assert(terminal_cell(2,0).chars[0]=='A');
        receive(t,c,1);
    }
    assert(terminal_cell(2,0).chars[0]=='B');
    const char *batch="\033[?2026h\rC\033[?2026l\033[?2026h\rD";
    receive(t,batch,strlen(batch));
    assert(terminal_cell(2,0).chars[0]=='C');
    now+=1;
    assert(!terminal_watch(fds,5000) && terminal_cell(2,0).chars[0]=='D');
    receive(t,"\rE",2);
    assert(terminal_cell(2,0).chars[0]=='E');
    receive(t,batch,strlen(batch));
    terminal_size(3,22);
    assert(!t->held && !t->deadline);
    // Oversized or unfinished updates must not wedge the terminal or lose bytes.
    receive(t,start,strlen(start));
    char block[16384];
    memset(block,'\r',sizeof block);
    for (int i=0;i<FRAME_LIMIT/(int)sizeof block;i++) receive(t,block,sizeof block);
    receive(t,"F",1);
    assert(!t->deadline && !t->held && terminal_cell(2,0).chars[0]=='F');
    terminal_close();
}
int main(void) {
    check_frames();
    check_links();
    cur=sessions[0]=calloc(1,sizeof(Session));
    cur->master=cur->request=-1;cur->rows=4;cur->cols=12;
    screen_for(cur);
    feed("\033[18;36mTab\033[0m \033[36mC\033[0m");
    assert(terminal_cell(0,0).font==8 && terminal_cell(0,4).font==0);
    assert(terminal_cell(0,0).foreground==terminal_cell(0,4).foreground);
    feed("\033[2J\033[H");
    feed("\033[19;34m📁\033[0m ~ \033[19;36m>\033[0m >");
    assert(terminal_cell(0,0).font==9 && terminal_cell(0,0).width==2);
    assert(terminal_cell(0,2).font==0 && terminal_cell(0,3).chars[0]=='~');
    assert(terminal_cell(0,5).font==9 && terminal_cell(0,7).font==0);
    feed("\r\n\r\n\r\n\r\n");
    assert(terminal_scroll(1)==1 && terminal_cell(0,0).font==9);
    feed("\033[3J\033[2J\033[H");
    feed("https://exam" "ple.org/a?b=1\r\nhard");
    assert(!terminal_continuation(0) && terminal_continuation(1) && terminal_continuation(2) && !terminal_continuation(3));
    feed("\r\nmore\r\nmore");
    assert(terminal_scroll(2)==2 && !terminal_continuation(0) && terminal_continuation(1) && terminal_continuation(2) && !terminal_continuation(3));
    terminal_close();
    int pair[2],pty,slave;
    assert(!socketpair(AF_UNIX,SOCK_SEQPACKET,0,pair));
    assert(!openpty(&pty,&slave,NULL,NULL,NULL));
    cur=sessions[0]=calloc(1,sizeof(Session));
    cur->master=-1;cur->rows=30;cur->cols=100;cur->request=pair[0];
    screen_for(cur);
    char packet[]="pty\0/tmp/Test Files";
    struct iovec vec={.iov_base=packet,.iov_len=sizeof packet-1};
    union {struct cmsghdr header;char bytes[CMSG_SPACE(sizeof(int))];} buf={0};
    struct msghdr msg={.msg_iov=&vec,.msg_iovlen=1,.msg_control=&buf,.msg_controllen=sizeof(buf)};
    struct cmsghdr *header=CMSG_FIRSTHDR(&msg);
    header->cmsg_len=CMSG_LEN(sizeof(int));
    header->cmsg_level=SOL_SOCKET;
    header->cmsg_type=SCM_RIGHTS;
    memcpy(CMSG_DATA(header),&pty,sizeof(int));
    assert(sendmsg(pair[1],&msg,0)==sizeof packet-1);
    reply(0);
    assert(started==1 && terminal_running() && !strcmp(terminal_files(),"/tmp/Test Files"));
    assert(!terminal_click_label(2,5));
    feed("\033[?1000h\033[?1006h");
    assert(terminal_click_label(2,5));
    const char *click="\033[<0;6;3M\033[<0;6;3m";
    assert(cur->pending==strlen(click) && !memcmp(cur->queue,click,cur->pending));
    cur->pending=0;
    feed("\033[?1000l\033[?1006l");
    assert(!terminal_click_label(2,5));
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
    assert(!terminal_key(XKB_KEY_Control_L,0,0) && !terminal_key(XKB_KEY_Shift_L,0,VTERM_MOD_CTRL));
    assert(terminal_key(XKB_KEY_ISO_Left_Tab,0,VTERM_MOD_SHIFT));
    assert(cur->pending==3 && !memcmp(cur->queue,"\033[Z",3));
    cur->pending=0;
    assert(terminal_key(XKB_KEY_c,'c',VTERM_MOD_CTRL));
    terminal_key(XKB_KEY_Up,0,0);
    assert(cur->pending==4 && !memcmp(cur->queue,"\003\033[A",4));
    cur->pending=0;
    feed("\033[?2004h");
    assert(terminal_paste("code") && cur->pending==16 && !memcmp(cur->queue,"\033[200~code\033[201~",16));
    for (int i=0;i<2100;i++) feed("\r\nline");
    assert(terminal_history()==2000 && terminal_scroll(3000)==2000);
    assert(terminal_cell(1,0).chars[0]=='l');
    // The marks of the shell: a program runs, its name, and the prompt again.
    feed("\033]2;Projects\a\033]133;C;vi");
    feed("m\a");
    assert(terminal_busy() && !strcmp(terminal_program(),"vim") && !strcmp(terminal_title(),"Projects"));
    feed("\033]133;A\a");
    assert(!terminal_busy() && !*terminal_program());
    // A second window has a screen of its own.
    Session *first=cur;
    cur=sessions[3]=calloc(1,sizeof(Session));
    cur->master=cur->request=-1;cur->rows=24;cur->cols=80;
    screen_for(cur);
    feed("other");
    assert(terminal_cell(0,0).chars[0]=='o' && !terminal_running() && terminal_history()==0);
    terminal_theme(1,-1,-1,-1);
    assert(terminal_cell(0,20).background==0xffffff && terminal_cell(0,0).foreground==0x1d1d22);
    terminal_theme(0,0x10241f,0xe0f6e9,0x71e0ac);
    feed("\033[34m+\033[m");
    assert(terminal_cell(0,20).background==0x10241f && terminal_cell(0,0).foreground==0xe0f6e9);
    assert(terminal_cell(0,5).foreground==0x71e0ac);
    assert(terminal_select(0) && terminal_paper()==0x14171d);
    assert(terminal_select(3) && terminal_paper()==0x10241f);
    terminal_theme(0,-1,-1,-1);
    terminal_close();
    assert(!terminal_select(3) && terminal_select(0) && cur==first && terminal_history()==2000);
    // The shell ends: its last lines stay to be read.
    terminal_scroll(-HISTORY);
    const char *last="\033[?2026h\033[H!";
    receive(cur,last,strlen(last));
    assert(cur->held);
    close(slave);
    struct pollfd fds[2+2*TERMINALS];
    terminal_watch(fds,1000);
    fds[2].revents=POLLHUP;
    terminal_dispatch(fds);
    assert(started==3 && !terminal_running() && terminal_history()>=1999);
    assert(!cur->held && !cur->deadline && terminal_cell(0,0).chars[0]=='!');
    terminal_size(29,114);
    terminal_close();
    assert(!terminal_running() && terminal_history()==0);
    close(pair[1]);close(pty);
    puts("PTY handoff, resize, colors, alternate screen, control keys, paste, scrollback and several windows passed.");
}
