#!/usr/bin/python3 -I
"""Strict DNS over TLS for the system resolver. Only manage our own drop-in and stock NetworkManager DNS."""
import base64,fcntl,json,os,re,secrets,socket,ssl,stat,subprocess,sys,tempfile
from pathlib import Path

HELPER=Path("/usr/lib/pacific-native/dns_shield.py")
STUB="/run/systemd/resolve/stub-resolv.conf"
UNIT="systemd-resolved.service"
ENV={"PATH":"/usr/bin","LC_ALL":"C","SYSTEMD_PAGER":""}
PROVIDERS={"auto":("p2.freedns.controld.com",("76.76.2.11","76.76.10.11")),
           "control":("dns.controld.com",("76.76.2.22","76.76.10.22")),
           "next":("dns.nextdns.io",("45.90.28.0","45.90.30.0"))}


def endpoint(provider,identifier):
    pattern={"auto":"","next":"[a-f0-9]{6}","control":"[a-zA-Z0-9]{6,32}"}.get(provider)
    if pattern is None or not re.fullmatch(pattern,identifier):raise ValueError
    suffix,ips=PROVIDERS[provider]
    return (identifier+"." if identifier else "")+suffix,ips


def settings(provider,identifier):
    host,ips=endpoint(provider,identifier)
    servers=" ".join(ip+"#"+host for ip in ips)
    return f"# Nautica DNS Shield {provider}\n[Resolve]\nDNS=\nDNS={servers}\nFallbackDNS=\nDomains=~.\nDNSOverTLS=yes\n"


def probe(provider,identifier):
    # Check a real response through the selected TLS name, before changing the computer's resolver.
    host,ips=endpoint(provider,identifier)
    ctx=ssl.create_default_context()
    for ip in ips:
        try:
            with socket.create_connection((ip,853),timeout=4) as sock,ctx.wrap_socket(sock,server_hostname=host) as tls:
                tag=secrets.token_bytes(2)
                question=tag+b"\x01\x00\x00\x01"+bytes(6)+b"\x07example\x03org\x00\x00\x01\x00\x01"
                tls.sendall(len(question).to_bytes(2)+question)
                with tls.makefile("rb") as f:
                    length=int.from_bytes(f.read(2))
                    answer=f.read(length)
                if (len(answer)==length and length>=12 and answer[:2]==tag and answer[2]&128 and
                    not answer[3]&15 and int.from_bytes(answer[6:8])):return
        except OSError:continue
    raise OSError


def run(tool,*args):
    result=subprocess.run(["/usr/bin/"+tool,*args],env=ENV,timeout=18,stdin=subprocess.DEVNULL,capture_output=True)
    text=result.stdout.decode().strip()
    if result.returncode and not (args[0] in ("is-active","is-enabled") and text in ("disabled","inactive")):raise OSError
    return text


def verify(provider,identifier):
    host,ips=endpoint(provider,identifier)
    status=run("resolvectl","status")
    if host not in status or "+DNSOverTLS" not in status:raise OSError
    run("resolvectl","query","--cache=no","--protocol=dns","example.org")


def atomic(path,data,mode=0o644):
    with tempfile.TemporaryDirectory(dir=path.parent) as tmp:
        staged=Path(tmp)/"new"
        if data is None:staged.symlink_to(STUB)
        else:
            staged.write_bytes(data)
            staged.chmod(mode)
            with staged.open("rb") as f:os.fsync(f.fileno())
        os.replace(staged,path)


def regular(path):
    s=path.lstat()
    if not stat.S_ISREG(s.st_mode) or s.st_uid!=os.geteuid() or s.st_mode&0o022 or s.st_size>16384:raise ValueError
    return path.read_bytes()


class Installation:
    def __init__(self,root=Path("/etc")):
        self.resolv=root/"resolv.conf"
        self.drop=root/"systemd/resolved.conf.d/90-nautica-dns.conf"
        self.backup=root/"nautica-dns.backup"

    def current(self):
        if not os.path.lexists(self.drop):
            if os.path.lexists(self.backup):raise ValueError
            return "off"
        if self.drop.is_symlink():raise ValueError
        data=self.drop.read_text()
        header,_,_=data.partition("\n")
        provider=header.split(" ")[-1]
        match=re.search(r"#([A-Za-z0-9]+)\.dns\.",data)
        if data!=settings(provider,match[1] if match else ""):raise ValueError
        return provider

    def restore(self,saved):
        if saved["file"] is not None:atomic(self.resolv,base64.b64decode(saved["file"]),saved["mode"])
        self.drop.unlink(missing_ok=True)
        try:run("nmcli","general","reload")
        finally:self.restore_unit(saved)
        self.backup.unlink()

    def restore_unit(self,saved):
        if not saved["enabled"]:run("systemctl","disable",UNIT)
        run("systemctl","restart" if saved["active"] else "stop",UNIT)

    def change(self,provider,identifier,expected):
        old=self.current()
        if old!=expected:raise ValueError
        prior=None
        if old!="off":
            prior=regular(self.drop)
            if not self.resolv.is_symlink() or os.readlink(self.resolv)!=STUB:raise ValueError
            saved=json.loads(regular(self.backup))
        if provider=="off":
            if identifier or not prior:raise ValueError
            self.restore(saved)
            return
        config=settings(provider,identifier).encode()
        probe(provider,identifier)
        if not prior:
            if os.path.lexists(self.backup):raise ValueError
            data=None
            if self.resolv.is_symlink():
                if os.readlink(self.resolv)!=STUB:raise ValueError
            else:
                data=regular(self.resolv)
                if not data.startswith(b"# Generated by NetworkManager\n"):raise ValueError
            enabled=run("systemctl","is-enabled",UNIT)
            if enabled not in ("enabled","disabled"):raise ValueError
            saved={"file":base64.b64encode(data).decode() if data else None,"mode":self.resolv.lstat().st_mode&0o777,
                   "enabled":enabled=="enabled","active":run("systemctl","is-active",UNIT)=="active"}
            self.drop.parent.mkdir(exist_ok=True)
            atomic(self.backup,json.dumps(saved).encode(),0o600)
        try:
            atomic(self.drop,config)
            if not prior and not saved["enabled"]:run("systemctl","enable",UNIT)
            run("systemctl","restart",UNIT)
            if not prior and saved["file"] is not None:
                if regular(self.resolv)!=data:raise ValueError
                atomic(self.resolv,None)
            run("nmcli","general","reload")
            verify(provider,identifier)
        except Exception:
            if prior:
                atomic(self.drop,prior)
                run("systemctl","restart",UNIT)
            else:self.restore(saved)
            raise


class Controller:
    def __init__(self):
        self.token=""
        self.selected="off"

    def handle(self,packet,stopped=lambda:False):
        from host.core import access
        note=""
        try:
            if packet!=b"refresh":
                token,verb,provider,identifier=packet.decode("ascii").split("\t")
                if not self.token or token!=self.token or stopped():raise ValueError
                self.token=""
                if provider!="off":endpoint(provider,identifier)
                if os.getenv("PACIFIC_TEST")=="1":note="Test desktop. No DNS changes."
                elif verb=="probe":
                    probe(provider,identifier)
                    note="Encrypted DNS test passed."
                elif verb=="apply" and access.admin() and HELPER.is_file():
                    why="Restore previous DNS settings" if provider=="off" else "Enable DNS over TLS for all users and save the previous settings"
                    result=subprocess.run(["/usr/bin/pacific-admin","--why",why,str(HELPER),provider,identifier,self.selected],
                        stdin=subprocess.DEVNULL,stdout=subprocess.DEVNULL,stderr=subprocess.DEVNULL,timeout=230)
                    note="DNS settings updated." if result.returncode==0 else "Couldn’t apply. Check the resolver and permissions."
                else:note="Administrator access and the installed desktop are required."
        except (OSError,subprocess.SubprocessError):note="No verified response. Check DNS over TLS on port 853."
        except ValueError:note="Check the profile ID and try again."
        try:self.selected=Installation().current()
        except (OSError,ValueError):self.selected="unknown"
        self.token=secrets.token_hex(12)
        return f"shield\t{self.token}\t{self.selected}\t{note}\n"


if __name__=="__main__":
    if os.geteuid()!=0 or Path(__file__)!=HELPER or len(sys.argv)!=4:sys.exit(1)
    try:
        import grp,pwd
        user=pwd.getpwuid(int(os.environ["SUDO_UID"]))
        if grp.getgrnam("wheel").gr_gid not in os.getgrouplist(user.pw_name,user.pw_gid):sys.exit(1)
        with open("/run/pacific-native-dns.lock","a") as lock:
            fcntl.flock(lock,fcntl.LOCK_EX|fcntl.LOCK_NB)
            Installation().change(*sys.argv[1:])
    except (OSError,ValueError,KeyError,subprocess.SubprocessError):sys.exit(1)
