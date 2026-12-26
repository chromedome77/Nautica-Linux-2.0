"""Router Kit v1. Adapters receive a scoped JSON reader, never a credential."""
from dataclasses import dataclass
import hashlib, http.client, ipaddress, json, re, ssl, subprocess, time

class Problem(Exception):
    pass

@dataclass(frozen=True)
class Adapter:
    name: str
    prefix: str
    paths: re.Pattern
    inspect: object
    cloud: str = ""
    version: int = 1

def address(adapter, value):
    if adapter.cloud:
        if value != adapter.cloud:
            raise Problem("Use the Site Manager endpoint only with a Site Manager key.")
        return value
    try:
        host = ipaddress.ip_address(value.removeprefix("https://").rstrip("/"))
    except ValueError:
        raise Problem("Enter the router’s private LAN address.")
    networks=("10.0.0.0/8","172.16.0.0/12","192.168.0.0/16","fc00::/7")
    if not any(host in ipaddress.ip_network(n) for n in networks):
        raise Problem("Only a private LAN address is allowed.")
    return str(host)

def credential(action, adapter, host, pin, value=""):
    attrs=["application","org.pacific.nautica.router","extension",adapter.name,"host",host,"certificate",pin or "system"]
    args=["/usr/bin/secret-tool",action]
    if action=="store":
        args+=["--label=Nautica AI · "+adapter.name]
    try:
        p=subprocess.run(args+attrs,input=value.encode(),capture_output=True,timeout=15)
    except (OSError,subprocess.TimeoutExpired):
        raise Problem("Unlock the desktop keyring or install libsecret and retry.")
    if p.returncode:
        raise Problem("Keyring unavailable or no key saved for this endpoint.")
    if action=="lookup":
        return p.stdout.decode().strip()

def connect(host,pin):
    ctx=ssl.create_default_context()
    if pin:
        ctx.check_hostname=False
        ctx.verify_mode=ssl.CERT_NONE
    c=http.client.HTTPSConnection(host,timeout=4,context=ctx)
    try:
        c.connect()
        if pin and hashlib.sha256(c.sock.getpeercert(True)).hexdigest()!=pin:
            raise Problem("Certificate changed. Verify it on the console before reconnecting.")
        return c
    except BaseException:
        c.close()
        raise

def fingerprint(host):
    # No HTTP or key is sent until the user verifies the certificate.
    ctx=ssl.SSLContext(ssl.PROTOCOL_TLS_CLIENT)
    ctx.check_hostname=False
    ctx.verify_mode=ssl.CERT_NONE
    c=http.client.HTTPSConnection(host,timeout=4,context=ctx)
    try:
        c.connect()
        return hashlib.sha256(c.sock.getpeercert(True)).hexdigest()
    finally:
        c.close()

def inspect(adapter, host, pin, key):
    if not re.fullmatch(r"[!-~]{8,512}",key):
        raise Problem("Enter a valid API key without spaces.")
    if adapter.cloud and pin:
        raise Problem("Site Manager requires a trusted certificate.")
    end=time.monotonic()+24
    def read(path):
        if not adapter.paths.fullmatch(path) or time.monotonic()>end:
            raise Problem("Unsupported request or time limit reached.")
        c=connect(host,pin)
        try:
            c.request("GET",adapter.prefix+path,headers={"X-API-Key":key,"Accept":"application/json"})
            r=c.getresponse()
            if r.status!=200:
                raise Problem("Access denied. Check the key and site permissions." if r.status in (401,403) else f"Unavailable (HTTP {r.status}).")
            data=r.read(1048577)
            if len(data)>1048576:
                raise Problem("Router response exceeds 1 MB.")
            obj=json.loads(data)
            if not isinstance(obj,dict):
                raise Problem("Unexpected router response.")
            return obj
        finally:
            c.close()
    return adapter.inspect(read)

def page(data):
    rows=data.get("data")
    if not isinstance(rows,list) or any(not isinstance(x,dict) for x in rows):
        raise Problem("This API version returned an unfamiliar result.")
    return rows

def network(read):
    sites=page(read("/sites"))
    if len(sites)!=1:
        raise Problem("Use a key scoped to a single site.")
    site=sites[0].get("id","")
    if not re.fullmatch("[a-zA-Z0-9-]{1,64}",site):
        raise Problem("Missing site identifier.")
    base="/sites/"+site+"/"
    lines=["UniFi Network · read only"]
    try:
        version=read("/info").get("applicationVersion","")
        if re.fullmatch(r"[0-9.]{1,25}",version):
            lines.append("Network version "+version)
    except Problem:
        pass
    chart=[]
    for path,name in (("clients","Clients"),("devices","Devices"),("networks","Networks"),("wifi/broadcasts","Wi-Fi broadcasts"),("firewall/zones","Firewall zones"),("firewall/policies","Firewall policies"),("wans","WAN interfaces"),("vpn/servers","VPN servers"),("dns/policies","DNS policies")):
        try:
            obj=read(base+path+"?limit=100")
            rows=page(obj)
            n=int(obj.get("totalCount",len(rows)))
            if n<0 or n>1000000:raise ValueError
            lines.append(f"{name} · {n}")
            if path=="clients":
                for kind in ("WIRED","WIRELESS","VPN","TELEPORT"):
                    k=sum(r.get("type")==kind for r in rows)
                    if k:chart.append((kind.title(),k))
                if n>len(rows):lines.append(f"Connection types cover the first {len(rows)} clients.")
                for label,num in chart:lines.append(f"  {label} · {num}")
            if path=="devices":
                offline=sum(x.get("state")=="OFFLINE" for x in rows)
                lines.append(f"  Offline among {len(rows)} checked · {offline}")
                if any(x.get("firmwareUpdatable") is True for x in rows):
                    lines.append("  Firmware update available")
            if path=="firewall/policies":
                lines.append("  Disabled in sample · "+str(sum(x.get("enabled") is False for x in rows)))
        except (Problem,ValueError,TypeError):
            lines.append(name+" · unavailable")
    if not any(re.search(" · [0-9]+$",s) for s in lines):
        raise Problem("No readable statistics. Verify Network version and access.")
    lines.append("Policy counts alone cannot establish protection. Intrusion alerts need system logs.")
    return "\n".join(lines),chart

def isp(read):
    sites=page(read("/isp-metrics/5m"))
    if len(sites)!=1:raise Problem("Use a Site Manager key scoped to one site.")
    periods=sites[0].get("periods",[])
    rows=[(p["metricTime"],p["data"]["wan"]) for p in periods if isinstance(p.get("data",{}).get("wan"),dict)]
    rows.sort(key=lambda x:x[0])
    if not rows:raise Problem("No primary WAN history returned.")
    lines=["Site Manager · 5-minute WAN samples","Times in UTC"]
    chart=[]
    for t,w in rows[-10:]:
        if not re.fullmatch(r"[0-9:T.Z+-]{16,32}",t):continue
        ms,loss=w.get("avgLatency"),w.get("packetLoss")
        if type(ms) in (int,float) and 0<=ms<100000:
            chart.append((t[11:16],ms))
            lines.append(f"{t[:16]} · {ms:g} ms"+(f" · packet loss {loss:g}" if type(loss) in (int,float) else ""))
    if not chart:raise Problem("No latency measurements available.")
    return "\n".join(lines),chart

ADAPTERS={
    "unifi": Adapter("UniFi Network","/proxy/network/integration/v1",re.compile(r"/(?:info|sites(?:/[a-zA-Z0-9-]{1,64}/(?:clients|devices|networks|wifi/broadcasts|firewall/zones|firewall/policies|wans|vpn/servers|dns/policies)\?limit=100)?)"),network),
    "isp": Adapter("UniFi Site Manager","/v1",re.compile("/isp-metrics/5m"),isp,"api.ui.com")
}

def configure(store, action, name, value="", key="", pin=""):
    adapter=ADAPTERS[name]
    field="router."+name
    with store.open() as db:
        row=db.execute("SELECT value FROM meta WHERE key=?",(field,)).fetchone()
    saved=json.loads(row[0]) if row else ["",""]
    if action=="status":
        return dict(host=saved[0] or adapter.cloud,pin=saved[1],configured=bool(row))
    if action in ("disconnect","snapshot"):
        if not row:raise Problem("Configure this extension first.")
        value,pin=saved
    host=address(adapter,value)
    if action=="fingerprint" and not adapter.cloud:
        return dict(host=host,pin=fingerprint(host))
    if pin and (not re.fullmatch("[a-f0-9]{64}",pin) or adapter.cloud):
        raise Problem("Invalid certificate fingerprint.")
    if action=="disconnect":
        credential("clear",adapter,host,pin)
        with store.change() as db:db.execute("DELETE FROM meta WHERE key=?",(field,))
        return dict(text="Disconnected. Key removed.")
    if action not in ("test","save","snapshot"):raise Problem("Unknown operation.")
    if not key:
        if saved!=[host,pin]:raise Problem("Enter a key for this endpoint.")
        key=credential("lookup",adapter,host,pin)
    if action=="save" and row and saved!=[host,pin]:
        raise Problem("Remove the old connection before saving another endpoint.")
    try:
        text,chart=inspect(adapter,host,pin,key)
    except ssl.SSLCertVerificationError:
        raise Problem("Untrusted certificate. Verify the console fingerprint first.")
    if action=="save":
        credential("store",adapter,host,pin,key)
        with store.change() as db:
            db.execute("INSERT OR REPLACE INTO meta VALUES(?,?)",(field,json.dumps([host,pin])))
    return dict(text=text,points=chart,host=host,pin=pin,configured=action=="save" or bool(row))
