"""Read socket counters and explicit local log records. No packet contents or rule changes."""
import ipaddress,json,re,subprocess
from collections import namedtuple
from host.core import safety

Observation=namedtuple("Observation","at ip proto local remote kind count rx tx",defaults=(1,0,0))
FAULT=(OSError,subprocess.SubprocessError)
GREP=r"(\bSRC=\S+ .*\bDST=|^Failed (password|publickey|keyboard-interactive|none))"
VERBS={"DROP":"Blocked","DROPPED":"Blocked","DENY":"Blocked","DENIED":"Blocked","BLOCK":"Blocked","BLOCKED":"Blocked",
       "REJECT":"Rejected","REJECTED":"Rejected","ALLOW":"Allowed","ACCEPT":"Allowed","ACCEPTED":"Allowed"}
def address(value):
    ip=ipaddress.ip_address(value.strip("[]").split("%")[0])
    ip=getattr(ip,"ipv4_mapped",None) or ip
    if ip.is_loopback or ip.is_unspecified or ip.is_multicast:raise ValueError
    return str(ip)

def port(value):
    n=int(value)
    if not 0<=n<=65535:raise ValueError
    return n

def socket_rows(text):
    for line in text.splitlines():
        try:
            proto,state,_,_,local,peer,info=(line+" -").split(None,6)
            if state!="ESTAB" or proto not in ("tcp","udp"):continue
            host,r=peer.rsplit(":",1)
            key=(address(host),proto.upper(),port(local.rsplit(":",1)[1]),port(r))
            fields=dict(re.findall(r"\b(sk|ino|bytes_received|bytes_sent):([0-9a-f]+)",info))
            ident=(fields.get("sk") or fields.get("ino"),local,*key)
            yield ident,(key,int(fields.get("bytes_received",0)),int(fields.get("bytes_sent",0)))
        except ValueError:continue

def journal_row(row,at):
    message=row.get("MESSAGE")
    if not isinstance(message,str) or len(message)>8192:return
    try:
        if row.get("_TRANSPORT")=="kernel":
            fields=dict(re.findall(r"\b(IN|OUT|SRC|DST|PROTO|SPT|DPT)=([^\s]*)",message))
            if bool(fields.get("IN"))==bool(fields.get("OUT")):return
            outbound=bool(fields.get("OUT"))
            peer=address(fields["DST" if outbound else "SRC"])
            proto=fields.get("PROTO","").upper()
            if proto not in {"TCP","UDP","ICMP","ICMPV6","SCTP"}:return
            local,remote=port(fields.get("DPT",0)),port(fields.get("SPT",0))
            # LOG is independent of the firewall verdict. Only trust explicit labels.
            prefix=re.split(r"\b(?:IN|OUT|SRC)=",message,maxsplit=1)[0].upper()
            kinds={VERBS[word] for word in re.findall("[A-Z]+",prefix) if word in VERBS}
            kind=kinds.pop() if len(kinds)==1 else "Logged"
            return Observation(at,peer,proto,remote if outbound else local,local if outbound else remote,kind)
        if row.get("_UID")=="0" and row.get("_COMM") in ("sshd","sshd-session","sshd-auth"):
            m=re.match(r"^Failed (?:password|publickey|keyboard-interactive(?:/pam)?|none) for .+? from ([\da-fA-F:.]+) port (\d+)\b",message)
            if m:return Observation(at,address(m[1]),"SSH",0,port(m[2]),"Failed")
    except (ValueError,KeyError):pass

def lookup(ip):
    try:
        # Numeric input only. Never run a lookup for text entered in the filter.
        value=safety.output(["/usr/bin/getent","hosts",address(ip)],timeout=2,limit=16384).decode("ascii").split()[1]
        if re.fullmatch(r"[a-zA-Z0-9_.-]{1,253}",value):return value
    except (OSError,subprocess.SubprocessError,ValueError,IndexError):pass
    return "No name available"

class Sources:
    def __init__(self):
        self.previous=None
        self.last=None
        self.seen=set()
        self.readable=None
        self.checked=0
    def sockets(self,now):
        raw=safety.output(["/usr/bin/ss","-HntuiOe"],timeout=2,limit=8<<20)
        current=dict(socket_rows(raw.decode(errors="replace")))
        rows=[]
        for ident,(key,rx,tx) in current.items():
            old=(self.previous or {}).get(ident)
            base=old[1:] if old else (rx,tx) if self.previous is None else (0,0)
            rows.append(Observation(now,*key,"Connected",int(not old),max(0,rx-base[0]),max(0,tx-base[1])))
        self.previous=current
        return rows

    def logs(self,now):
        cmd=["/usr/bin/journalctl","--system","--quiet","--no-pager","-o","json"]
        if now-self.checked>=300 or self.readable is None:
            self.readable=bool(safety.output(cmd+["--output-fields=_TRANSPORT","-n1","_TRANSPORT=kernel"],timeout=2,limit=4096).strip())
            self.checked=now
        since=max(now-60,self.last-1 if self.last else now)
        try:
            raw=safety.output(cmd+["--output-fields=_COMM,_UID,_TRANSPORT,MESSAGE","--since=@"+str(since),
                "--grep="+GREP,"-n2000","_TRANSPORT=kernel","+","_COMM=sshd","+","_COMM=sshd-session","+","_COMM=sshd-auth"],timeout=3,limit=4<<20)
        except subprocess.CalledProcessError as error:
            if error.returncode!=1:raise
            raw=b""
        rows,seen=[],set()
        for line in raw.splitlines():
            try:
                row=json.loads(line)
                cursor=row["__CURSOR"]
                at=int(row["__REALTIME_TIMESTAMP"])//1_000_000
                if not isinstance(cursor,str) or not since<=at<=now:continue
                if cursor not in self.seen and cursor not in seen:
                    event=journal_row(row,at)
                    if event:rows.append(event)
                if at>=now-1:seen.add(cursor)
            except (TypeError,KeyError,ValueError):continue
        self.last,self.seen=now,seen
        note="Log limit reached" if raw.count(b"\n")>=2000 else "System journal" if self.readable else "Kernel logs unavailable"
        return rows,note
    def sample(self,now):
        try:rows=self.sockets(now);status="Sockets"
        except FAULT:rows=[];status="Sockets unavailable";self.previous=None
        try:logs,note=self.logs(now)
        except FAULT:logs=[];note="Logs unavailable"
        return rows+logs,status+" · "+note

class Samples:
    """Private desktop fixtures use documentation ranges exclusively."""
    def sample(self,now):
        return ([Observation(now,"192.0.2.3","TCP",51000,443,"Connected",1,12000,3100),
                 Observation(now,"2001:db8::42","UDP",44010,53,"Connected"),
                 Observation(now,"203.0.113.18","TCP",443,50900,"Allowed"),
                 Observation(now,"203.0.113.6","TCP",22,48000,"Blocked")]+
                [Observation(now,"198.51.100.7","SSH",0,41000+i,"Failed") for i in range(3)],"Sample data · offline")
