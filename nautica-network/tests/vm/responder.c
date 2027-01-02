#include <arpa/inet.h>
#include <openssl/ssl.h>
#include <unistd.h>
#include <stdio.h>
#include <signal.h>
#include <string.h>

int main(int argc,char **argv){
    signal(SIGPIPE, SIG_IGN);
    SSL_CTX *ctx=SSL_CTX_new(TLS_server_method());
    if(!ctx || !SSL_CTX_use_certificate_file(ctx,"/run/resolver.crt",SSL_FILETYPE_PEM) ||
       !SSL_CTX_use_PrivateKey_file(ctx,"/run/resolver.key",SSL_FILETYPE_PEM)) return 1;
    struct sockaddr_in local={.sin_family=AF_INET,.sin_port=htons(853)};
    int fd=socket(AF_INET,SOCK_STREAM,0);
    int reuse=1;
    if(fd<0 || setsockopt(fd,SOL_SOCKET,SO_REUSEADDR,&reuse,sizeof reuse) || inet_pton(AF_INET,"198.51.100.2",&local.sin_addr)!=1 ||
       bind(fd,(void*)&local,sizeof local) || listen(fd,1))return 1;
    if(argc>1){
        FILE *ready=fopen("/run/tls-ready","w");
        if(!ready) return 1;
        fclose(ready);
    }
    for(;;){
        int c=accept(fd,NULL,NULL);
        if(c<0)return 1;
        SSL *ssl=SSL_new(ctx);
        unsigned char data[530];
        uint16_t length;
        if(ssl && SSL_set_fd(ssl,c) && SSL_accept(ssl)==1 && (argc==1 ||
           (SSL_get_servername(ssl,TLSEXT_NAMETYPE_host_name) &&
            !strcmp(SSL_get_servername(ssl,TLSEXT_NAMETYPE_host_name), argv[1]))) &&
           SSL_read(ssl,&length,2)==2){
            int n=ntohs(length);
            if(n>=12 && n<=512 && SSL_read(ssl,data,n)==n){
                // NetworkManager may ask for a PTR before the A probe. Return NODATA for it.
                int end=12;
                while(end<n && data[end] && data[end]<=63) end+=1+data[end];
                if(end+5>n || data[end]) return 1;
                int address=!memcmp(data+end+1,"\0\1\0\1",4);
                n=end+5;
                data[10]=data[11]=0;
                data[2]=0x81;
                data[3]=0x80;
                data[7]=address;
                unsigned char rr[]={0xc0,12,0,1,0,1,0,0,0,20,0,4,192,0,2,45};
                if(address){ memcpy(data+n,rr,sizeof rr); n+=sizeof rr; }
                length=htons(n);
                SSL_write(ssl,&length,2);
                SSL_write(ssl,data,n);
                SSL_shutdown(ssl);
            }
        }
        SSL_free(ssl);
        close(c);
    }
}
