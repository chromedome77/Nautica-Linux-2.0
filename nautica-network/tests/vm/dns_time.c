// Same warm loopback A lookup on both sides of the guest's handoff.
#include <arpa/inet.h>
#include <arpa/nameser.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <time.h>
#include <unistd.h>

static long long now(void) {
    struct timespec ts;
    if(clock_gettime(CLOCK_MONOTONIC,&ts)) exit(1);
    return ts.tv_sec*1000000000LL+ts.tv_nsec;
}
static int compare(const void *a,const void *b) {
    long long x=*(const long long *)a,y=*(const long long *)b;
    return (x>y)-(x<y);
}
int main(int argc,char **argv) {
    alarm(5);
    unsigned char q[] = "\0\0\1\0\0\1\0\0\0\0\0\0\4link\7nautica\4test\0\0\1\0\1";
    unsigned char b[512];
    struct sockaddr_in dst={.sin_family=AF_INET,.sin_port=htons(53)};
    int fd=socket(AF_INET,SOCK_DGRAM,0);
    if(argc!=2 || fd<0 || inet_pton(AF_INET,"127.0.0.53",&dst.sin_addr)!=1 ||
       connect(fd,(void*)&dst,sizeof dst))return 1;
    long long times[1000];
    for(int i=0;i<1050;i++){
        q[0]=i>>8;
        q[1]=i;
        long long start=now();
        if(send(fd,q,sizeof q-1,0)!=sizeof q-1)return 1;
        int n=recv(fd,b,sizeof b,0);
        long long elapsed=now()-start;
        ns_msg msg;
        ns_rr rr;
        if(n<12 || ns_initparse(b,n,&msg) || ns_msg_id(msg)!=i ||
           ns_msg_getflag(msg,ns_f_rcode) || ns_msg_count(msg,ns_s_an)!=1 ||
           ns_parserr(&msg,ns_s_an,0,&rr) || ns_rr_type(rr)!=ns_t_a ||
           strcmp(ns_rr_name(rr),"link.nautica.test") || ns_rr_rdlen(rr)!=4 ||
           memcmp(ns_rr_rdata(rr),(unsigned char[]){192,0,2,31},4)) return 1;
        if(i>=50)times[i-50]=elapsed;
    }
    qsort(times,1000,sizeof *times,compare);
    printf("PASS: %s local UDP DNS (1000 verified) median %.2f us p95 %.2f us\n",argv[1],
           (times[499]+times[500])/2000.,times[949]/1000.);
    return 0;
}
