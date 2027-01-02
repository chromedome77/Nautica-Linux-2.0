// Single length-prefixed DNS-over-TLS exchange, only to the fixed guest fixture.
#include <arpa/inet.h>
#include <net/if.h>
#include <openssl/ssl.h>
#include <stdio.h>
#include <string.h>
#include <unistd.h>

int main(int argc,char **argv){
    if(argc!=2 || access("/etc/guest-bus.conf",F_OK)) return 1;
    int provider=!strcmp(argv[1],"provider");
    if(!provider && strcmp(argv[1],"tunnel")) return 1;
    const char *dev=provider ? "lo" : "wg-lab";
    alarm(2);
    unsigned char buf[4096];
    size_t n=fread(buf,1,sizeof buf,stdin);
    if (n<12 || n>=sizeof buf || !if_nametoindex(dev)) return 1;
    SSL_CTX *ctx=SSL_CTX_new(TLS_client_method());
    if(!ctx || !SSL_CTX_set_min_proto_version(ctx,TLS1_2_VERSION) ||
       !SSL_CTX_load_verify_locations(ctx,"/run/resolver.crt",NULL)) return 1;
    SSL_CTX_set_verify(ctx,SSL_VERIFY_PEER,NULL);
    SSL *ssl=SSL_new(ctx);
    const char *host=provider ? "profile.dns.nextdns.test" : "resolver.vpn.test";
    int fd=socket(AF_INET,SOCK_STREAM|SOCK_CLOEXEC,0);
    struct sockaddr_in to={.sin_family=AF_INET,.sin_port=htons(853)};
    if(!ssl || fd<0 || inet_pton(AF_INET,"198.51.100.2",&to.sin_addr)!=1 ||
       setsockopt(fd,SOL_SOCKET,SO_BINDTODEVICE,dev,strlen(dev)+1) || connect(fd,(void*)&to,sizeof to) ||
       !SSL_set_fd(ssl,fd) || !SSL_set1_dnsname(ssl,host) || !SSL_set_tlsext_host_name(ssl,host)) return 1;
    if(SSL_connect(ssl)!=1 || SSL_get_verify_result(ssl)!=X509_V_OK){
        if(SSL_get_verify_result(ssl)==X509_V_ERR_HOSTNAME_MISMATCH)
            fputs("DNS over TLS rejected a hostname mismatch\n",stderr);
        return 1;
    }
    uint16_t size=htons(n);
    if(SSL_write(ssl,&size,2)!=2 || SSL_write(ssl,buf,n)!=(int)n) return 1;
    unsigned char frame[4098];
    size_t total=0,want=2;
    while(total<want){
        int got=SSL_read(ssl,frame+total,want-total);
        if(got<=0) return 1;
        total+=got;
        if(total==2){
            want=2+((unsigned)frame[0]<<8)+frame[1];
            if(want<14 || want>sizeof frame)return 1;
        }
    }
    SSL_shutdown(ssl);
    SSL_free(ssl);
    SSL_CTX_free(ctx);
    close(fd);
    return fwrite(frame+2,1,want-2,stdout)!=want-2;
}
