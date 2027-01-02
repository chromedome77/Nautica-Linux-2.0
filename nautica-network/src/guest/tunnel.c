// Guest-only bridge to the kernel's WireGuard API. No key files or key arguments.
#include <arpa/inet.h>
#include <linux/wireguard.h>
#include <net/if.h>
#include <netlink/genl/ctrl.h>
#include <netlink/genl/genl.h>
#include <openssl/evp.h>
#include <stdio.h>
#include <unistd.h>

#define REQUIRE(test) do { if (!(test)) { fprintf(stderr, "Peer configuration failed at %d\n", __LINE__); return 1; } } while (0)

static int configure(struct nl_sock *sock, int family, const char *dev, uint16_t port,
                     EVP_PKEY *ours, EVP_PKEY *theirs, const char *remote, int remote_port) {
    unsigned char key[WG_KEY_LEN];
    size_t len=sizeof key;
    struct nl_msg *msg=nlmsg_alloc();
    REQUIRE(msg && genlmsg_put(msg,NL_AUTO_PORT,NL_AUTO_SEQ,family,0,NLM_F_REQUEST|NLM_F_ACK,
                               WG_CMD_SET_DEVICE,WG_GENL_VERSION));
    REQUIRE(nla_put_string(msg,WGDEVICE_A_IFNAME,dev)==0);
    REQUIRE(nla_put_u16(msg,WGDEVICE_A_LISTEN_PORT,port)==0);
    REQUIRE(EVP_PKEY_get_raw_private_key(ours,key,&len) && len==sizeof key);
    REQUIRE(nla_put(msg,WGDEVICE_A_PRIVATE_KEY,len,key)==0);
    OPENSSL_cleanse(key,sizeof key);
    struct nlattr *peers=nla_nest_start(msg,WGDEVICE_A_PEERS);
    struct nlattr *peer=nla_nest_start(msg,0);
    REQUIRE(peers && peer && EVP_PKEY_get_raw_public_key(theirs,key,&len) && len==sizeof key);
    REQUIRE(nla_put(msg,WGPEER_A_PUBLIC_KEY,len,key)==0);
    struct sockaddr_in endpoint={.sin_family=AF_INET,.sin_port=htons(remote_port),.sin_addr.s_addr=htonl(INADDR_LOOPBACK)};
    REQUIRE(nla_put(msg,WGPEER_A_ENDPOINT,sizeof endpoint,&endpoint)==0);
    struct nlattr *allowed=nla_nest_start(msg,WGPEER_A_ALLOWEDIPS);
    struct nlattr *ip=nla_nest_start(msg,0);
    struct in_addr address;
    REQUIRE(allowed && ip && inet_pton(AF_INET,remote,&address)==1);
    REQUIRE(nla_put_u16(msg,WGALLOWEDIP_A_FAMILY,AF_INET)==0);
    REQUIRE(nla_put(msg,WGALLOWEDIP_A_IPADDR,sizeof address,&address)==0);
    REQUIRE(nla_put_u8(msg,WGALLOWEDIP_A_CIDR_MASK,32)==0);
    nla_nest_end(msg,ip);
    nla_nest_end(msg,allowed);
    nla_nest_end(msg,peer);
    nla_nest_end(msg,peers);
    int sent=nl_send_auto(sock,msg);
    OPENSSL_cleanse(nlmsg_hdr(msg),nlmsg_hdr(msg)->nlmsg_len);
    nlmsg_free(msg);
    REQUIRE(sent>0 && nl_wait_for_ack(sock)==0);
    return 0;
}
int main(void){
    alarm(2);
    REQUIRE(access("/etc/guest-bus.conf",F_OK)==0 && if_nametoindex("wg-lab") && if_nametoindex("wg-peer"));
    struct nl_sock *sock=nl_socket_alloc();
    REQUIRE(sock && genl_connect(sock)==0);
    int family=genl_ctrl_resolve(sock,WG_GENL_NAME);
    REQUIRE(family>=0);
    EVP_PKEY *a=EVP_PKEY_Q_keygen(NULL,NULL,"X25519"), *b=EVP_PKEY_Q_keygen(NULL,NULL,"X25519");
    REQUIRE(a && b);
    int rc=configure(sock,family,"wg-lab",51001,a,b,"198.51.100.2",51002)
        || configure(sock,family,"wg-peer",51002,b,a,"198.51.100.1",51001);
    EVP_PKEY_free(a);
    EVP_PKEY_free(b);
    nl_socket_free(sock);
    return rc;
}
