#include <arpa/inet.h>
#include <openssl/ssl.h>
#include <unistd.h>
#include <string.h>

int main(void){
    SSL_CTX *ctx=SSL_CTX_new(TLS_server_method());
    if(!ctx || !SSL_CTX_use_certificate_file(ctx,"/run/resolver.crt",SSL_FILETYPE_PEM) ||
       !SSL_CTX_use_PrivateKey_file(ctx,"/run/resolver.key",SSL_FILETYPE_PEM)) return 1;
    struct sockaddr_in local={.sin_family=AF_INET,.sin_port=htons(853)};
    int fd=socket(AF_INET,SOCK_STREAM,0);
    int reuse=1;
    if(fd<0 || setsockopt(fd,SOL_SOCKET,SO_REUSEADDR,&reuse,sizeof reuse) || inet_pton(AF_INET,"198.51.100.2",&local.sin_addr)!=1 ||
       bind(fd,(void*)&local,sizeof local) || listen(fd,1))return 1;
    for(;;){
        int c=accept(fd,NULL,NULL);
        if(c<0)return 1;
        SSL *ssl=SSL_new(ctx);
        unsigned char data[530];
        uint16_t length;
        if(ssl && SSL_set_fd(ssl,c) && SSL_accept(ssl)==1 && SSL_read(ssl,&length,2)==2){
            int n=ntohs(length);
            if(n>=12 && n<=512 && SSL_read(ssl,data,n)==n){
                data[2]=0x81;
                data[3]=0x80;
                data[7]=1;
                unsigned char rr[]={0xc0,12,0,1,0,1,0,0,0,20,0,4,192,0,2,45};
                memcpy(data+n,rr,sizeof rr);
                length=htons(n+sizeof rr);
                SSL_write(ssl,&length,2);
                SSL_write(ssl,data,n+sizeof rr);
                SSL_shutdown(ssl);
            }
        }
        SSL_free(ssl);
        close(c);
    }
}
