"""Host-only monitoring. No content capture, credential prompts or outbound probes."""
from collections import Counter,deque
from pathlib import Path
import ipaddress,json,os,re,socket,struct,subprocess,threading,time
from host.ai import knowledge
from host.core import safety
from host.network.router_kit import Problem

PORT=49273
QUIET=600
SSH=re.compile(r"^(Accepted|Failed) (?:password|publickey|keyboard-interactive(?:/pam)?|none) for (?:invalid user )?\S+ from ([\da-fA-F:.]+) port \d+\b")
LAN=tuple(map(ipaddress.ip_network,("10.0.0.0/8","172.16.0.0/12","192.168.0.0/16")))

def source(row):
    if row.get("_UID")!="0":return
    msg=row.get("MESSAGE","")
    match=SSH.match(msg)
    if match and row.get("_COMM") in ("sshd","sshd-session","sshd-auth"):
        verdict="accepted" if match[1]=="Accepted" else "failed"
        service="SSH"
        host=match[2]
    elif (m:=knowledge.FAILED.search(msg)) and m[1] in ("sshd","xrdp-sesman","xrdp","login"):
        verdict,service,host="failed",m[1],m[3]
    else:return
    try:ip=ipaddress.ip_address(host)
    except ValueError:return
    if ip.is_loopback or ip.is_unspecified or ip.is_multicast:return
    return verdict,service,str(ip)

def pressure():
    lines=Path("/proc/net/netstat").read_text().splitlines()
    for names,values in zip(lines[::2],lines[1::2]):
        if names.startswith("TcpExt:"):
            counts=dict(zip(names.split(),values.split()))
            return tuple(int(counts[name]) for name in ("ListenOverflows","SyncookiesSent"))
    raise ValueError

def notification(db,now,title,success=False):
    slot="watch.success" if success else "watch.warning"
    previous=db.execute("SELECT value FROM meta WHERE key=?",(slot,)).fetchone()
    if previous and 0<=now-int(previous[0])<QUIET:return
    db.execute("INSERT OR REPLACE INTO meta VALUES(?,?)",(slot,str(now)))
    return slot+"."+str(now),title,"Review local evidence in Critical. Repeated alerts are grouped for 10 minutes.","/critical"

def sample(store,now,events,excess=0):
    # One record per class per collection, independent of the number of sources.
    totals=Counter()
    samples={}
    for kind,service,host in events:
        totals[kind]+=1
        if len(samples.setdefault(kind,set()))<5:samples[kind].add(service+" · "+host)
    if excess:totals["pressure"]=excess
    if not totals:return
    labels={"failed":"Remote sign-in attempt failed","accepted":"Remote sign-in accepted",
            "pressure":"Possible traffic flood","trip":"Decoy contacted","denied":"Repeated decoy connections"}
    with store.change() as db:
        for k,n in totals.items():
            body=f"{n} observed event(s). "+"\n".join(sorted(samples.get(k,())))
            if k=="pressure":body+="TCP queue pressure or a burst of blocked requests. Heavy legitimate traffic can also cause this."
            if k=="denied":body+="\nDecoy locked for 15 minutes. Review before blocking other incoming connections."
            db.execute("INSERT OR IGNORE INTO entries(time,kind,title,body,source) VALUES(?,?,?,?,?)",
                       (now,"critical",labels[k],body,"Security watch"))
        # Keep recent evidence bounded even under sustained pressure with facts disabled.
        db.execute("DELETE FROM entries WHERE id IN (SELECT id FROM entries WHERE kind='critical' AND source='Security watch' ORDER BY id DESC LIMIT 64 OFFSET 5000)")
        priority=next(k for k in ("accepted","denied","pressure","failed","trip") if totals[k])
        return notification(db,now,labels[priority],priority=="accepted")

def route():
    def ip(*words):
        return json.loads(safety.output(["/usr/bin/ip","-j","-4",*words],timeout=2))
    routes=[x for x in ip("route","show","default") if x.get("gateway")]
    if len(routes)!=1:raise Problem("A single home LAN route is required.")
    dev=routes[0]["dev"]
    if not re.fullmatch(r"[a-zA-Z0-9_.-]{1,15}",dev) or not Path("/sys/class/net",dev,"device").exists():
        raise Problem("Choose a physical home network first.")
    gateway=ipaddress.IPv4Address(routes[0]["gateway"])
    for item in ip("addr","show","dev",dev)[0]["addr_info"]:
        local=ipaddress.IPv4Interface(f"{item['local']}/{item['prefixlen']}")
        if gateway in local.network and any(local.network.subnet_of(n) for n in LAN):
            return local,gateway
    raise Problem("The current network is not a private home LAN.")

class Trap:
    def __init__(self):
        self.lock=threading.RLock()
        self.sock=None
        self.until=0
        self.events=deque(maxlen=256)
        self.recent={}
        self.denied={}

    def close(self):
        with self.lock:
            if self.sock:self.sock.close()
            self.sock=None
            self.until=0
            self.recent.clear()
            self.denied.clear()

    def arm(self):
        with self.lock:
            if self.sock:raise Problem("Decoy already active.")
            local,gateway=route()
            if os.getenv("PACIFIC_TEST")=="1":raise Problem("Physical LAN unavailable in a test desktop.")
            sock=socket.socket()
            try:
                sock.setblocking(False)
                sock.bind((str(local.ip),PORT))
                sock.listen(8)
            except OSError:
                sock.close()
                raise Problem("Decoy unavailable. Check the LAN or port.")
            self.local,self.gateway=local,gateway
            self.sock=sock
            self.until=time.monotonic()+3600

    def observe(self,host,now):
        ip=ipaddress.IPv4Address(host)
        if ip not in self.local.network or ip in (self.gateway,self.local.ip,self.local.network.network_address,self.local.network.broadcast_address):return
        if self.denied.get(host,0)>now:return
        if len(self.recent)>=256 and host not in self.recent:return
        hits=[at for at in self.recent.get(host,[]) if now-at<60]+[now]
        self.recent[host]=hits
        if len(hits)>=3 and len(self.denied)<256:
            self.denied[host]=now+900
            self.recent.pop(host,None)
            self.events.append(("denied","TCP "+str(PORT),host))
        else:self.events.append(("trip","TCP "+str(PORT),host))

    def tick(self):
        with self.lock:
            if not self.sock:return
            now=time.monotonic()
            if now>=self.until:self.close();return
            self.recent={k:v for k,v in self.recent.items() if now-v[-1]<60}
            self.denied={k:v for k,v in self.denied.items() if v>now}
            for _ in range(32):
                try:c,(host,_)=self.sock.accept()
                except BlockingIOError:break
                except OSError:self.close();break
                # A completed TCP handshake provides the peer address. Never read the stream.
                with c:
                    if self.denied.get(host,0)>now:
                        try:c.setsockopt(socket.SOL_SOCKET,socket.SO_LINGER,struct.pack("ii",1,0))
                        except OSError:pass
                        continue
                    self.observe(host,now)

    def drain(self):
        with self.lock:
            events=list(self.events)
            self.events.clear()
            return events

    def review(self,action):
        if action=="arm":self.arm()
        with self.lock:
            if action=="disarm":self.close()
            peers=[h for h,t in self.denied.items() if t>time.monotonic()]
            return dict(text=(f"LAN decoy · TCP {PORT} · {max(0,int(self.until-time.monotonic()))} seconds left" if self.sock else "Decoy is off.")+
                        "\nNo firewall ports are opened. A closed firewall can prevent contacts.\nOnly completed local TCP connections count. No payloads are read.\nThree connections within a minute trigger 15 minutes of immediate rejection by the decoy.\n\nRecent repeat sources\n"+("\n".join(peers) or "None"),armed=bool(self.sock),peer=peers[0] if peers else "")

    def block(self,peer):
        with self.lock:
            if not self.sock or self.denied.get(peer,0)<=time.monotonic() or (self.local,self.gateway)!=route():
                raise Problem("Stale evidence or network change. Refresh before blocking.")
            ip=ipaddress.IPv4Address(peer)
            if ip not in self.local.network or ip in (self.local.ip,self.gateway):raise Problem("Protected address.")
            dest=self.local.ip
        if os.getenv("PACIFIC_TEST")=="1":raise Problem("Firewall unavailable in tests.")
        # Only a verified repeat peer and the bound local IP enter this private, expiring set.
        table="inet nautica_decoy_"+str(os.getuid())
        script=(f"add table {table}; add set {table} peers {{ type ipv4_addr . ipv4_addr; flags timeout; timeout 15m; size 256; }}; "
                f"add chain {table} incoming {{ type filter hook input priority -5; policy accept; }}; "
                f"flush chain {table} incoming; add rule {table} incoming ct state new ip saddr . ip daddr @peers "
                f"tcp dport != {{ 22, 3389, 5900 }} drop; add element {table} peers {{ {ip} . {dest} timeout 15m }}")
        args=["/usr/bin/pacific-admin","--why",f"Temporarily deny new incoming TCP from {ip} for 15 minutes. Preserve SSH, RDP, VNC and existing connections.","/usr/bin/nft",script]
        result=subprocess.run(args,timeout=90,stdin=subprocess.DEVNULL,stdout=subprocess.DEVNULL,stderr=subprocess.DEVNULL)
        if result.returncode:raise Problem("Block cancelled or unavailable. Check firewall settings.")
        return dict(text="Temporary TCP block applied for 15 minutes.")

class Watch:
    def __init__(self,store,trap):
        self.store=store
        self.trap=trap
        self.last=None
        self.blocks=deque(maxlen=2048)
        self.cursor=""
        self.since=int(time.time())-15

    def poll(self,now=None):
        now=int(now or time.time())
        seen=self.trap.drain()
        try:
            if self.trap.sock and (self.trap.local,self.trap.gateway)!=route():self.trap.close()
        except (OSError,ValueError,Problem,subprocess.SubprocessError):self.trap.close()
        delta=0
        try:
            counts=pressure()
            if self.last:delta=max((a-b for a,b in zip(counts,self.last)),default=0)
            self.last=counts
        except (OSError,KeyError,ValueError):self.last=None
        if os.getenv("PACIFIC_TEST")=="1":return sample(self.store,now,seen)
        match=["--grep=^(Accepted |Failed |pam_unix\\(|\\[UFW BLOCK\\])"]
        for row,at in knowledge.journal(match,max(self.since,now-90),self.cursor,most=4096,seconds=2):
            self.cursor=row["__CURSOR"]
            if not now-90<=at<=now+2:continue
            if row.get("_TRANSPORT")=="kernel":
                p=knowledge.packet(row["MESSAGE"])
                if p and p[1]!="announcement" and at>=now-60:self.blocks.append(at)
            elif entry:=source(row):seen.append(entry)
        self.since=now
        while self.blocks and self.blocks[0]<now-60:self.blocks.popleft()
        burst=len(self.blocks) if len(self.blocks)>=40 else 0
        if burst:self.blocks.clear()
        return sample(self.store,now,seen,max(burst,delta if delta>=20 else 0))
