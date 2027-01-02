#!/usr/bin/bash
# Integration test. All services, profiles and interfaces live in a new namespace.
set -eu
cd "$(dirname "$0")/.."
exec bwrap --unshare-all --die-with-parent --new-session --clearenv \
    --uid 0 --gid 0 --cap-add CAP_NET_ADMIN --cap-add CAP_NET_RAW \
    --setenv PATH /usr/bin --setenv LANG C.UTF-8 --setenv HOME /root \
    --ro-bind /usr /usr --symlink usr/lib /lib --symlink usr/lib /lib64 \
    --symlink usr/bin /bin --symlink usr/bin /sbin --ro-bind /sys /sys \
    --ro-bind /etc/passwd /etc/passwd --ro-bind /etc/group /etc/group \
    --ro-bind "$PWD" /test \
    --proc /proc --dev /dev --tmpfs /tmp --tmpfs /run --dir /root \
    --dir /var/lib/NetworkManager --dir /etc/NetworkManager/system-connections \
    --chdir /test -- /usr/bin/bash -eu <<'INSIDE'
test "$(ip -o link show | cut -d: -f2 | xargs)" = lo
mkdir /run/dbus
dbus-uuidgen --ensure=/etc/machine-id
dbus-daemon --session --address=unix:path=/run/dbus/system_bus_socket --fork
umask 077
nmcli --offline connection add type ethernet ifname demo0 con-name Studio \
    connection.autoconnect no > /etc/NetworkManager/system-connections/studio.nmconnection
printf '[main]\nplugins=keyfile\nno-auto-default=*\ndns=none\nrc-manager=unmanaged\nauth-polkit=false\n' >/etc/NetworkManager/NetworkManager.conf
NetworkManager --no-daemon --log-level=WARN >/tmp/nm.log 2>&1 &
server=$!
trap 'kill "$server" 2>/dev/null || true' EXIT
for i in {1..30}; do
    if nmcli -g NAME connection show 2>/dev/null | grep -qx Studio; then break; fi
    sleep .1
done
if ! nmcli -g NAME connection show | grep -qx Studio; then cat /tmp/nm.log;exit 1;fi
python3 -I - <<'PY'
import sys
sys.path.insert(0,"/test")
from host.network import network_service as n
state=n.snapshot()
assert state.managed, state.notice
uid, item=next((uid,s) for uid,s in state.services.items() if s["name"]=="Studio")
assert item.get("edit")=="yes",item
controller=n.Controller()
controller.handle(b"refresh")
def save(item, **kwargs):
    draft=dict(item,**kwargs)
    packet="\t".join([controller.token,"save",uid,*[draft[k] for k in n.FIELDS]])
    result=controller.handle(packet.encode())
    assert "Profile saved" in result,result
    return controller.current.services[uid]
test=save(item,method4="manual",ip4="192.0.2.95",mask="255.255.255.0",router4="192.0.2.1",
          dns4="192.0.2.2",domains="example.org",metric="301",mtu="1420",proxy="https://example.org/proxy.pac")
for key,value in dict(ip4="192.0.2.95",mask="255.255.255.0",dns4="192.0.2.2",domains="example.org",
                      metric="301",mtu="1420",proxy="https://example.org/proxy.pac").items():
    assert test[key]==value,(key,test[key])
again=save(test,method4="auto",ip4="",mask="",router4="",dns4="",domains="",metric="-1",mtu="0",proxy="")
assert again["method4"]=="auto" and not again["ip4"] and not again["dns4"]
manual=save(again,http="cache.example.org:8888",https="proxy.example.org:443",socks="localhost:5080",exclude="*.example.org, localhost")
assert manual["http"]=="cache.example.org:8888" and manual["socks"]=="localhost:5080" and "proxyLocked" not in manual
save(manual,http="",https="",socks="",exclude="")
import base64
def sample_key(n):
    return base64.b64encode(bytes([n])*32).decode()
for kind,iface,params in [("bridge","brTest",[]),("bond","bondTest",[]),
                          ("wireguard","wgTest",["192.0.2.1/24",sample_key(1),sample_key(2),"example.org:51820","192.0.2.0/24"])]:
    result=controller.handle("\t".join([controller.token,"create",kind,kind,iface,*params]).encode())
    assert "Profile saved" in result,result.splitlines()[0]
    created=next(i for i in controller.current.services.values() if i["name"]==kind)
    assert created["state"]=="Disconnected" and created["auto"]=="no"
    assert sample_key(1) not in result and sample_key(2) not in result
print("Saved inactive Bridge, Bond and WireGuard profiles in a disposable namespace.")
print("Passed isolated NetworkManager D-Bus profile read, static configuration and DHCP restoration.")
PY
INSIDE
