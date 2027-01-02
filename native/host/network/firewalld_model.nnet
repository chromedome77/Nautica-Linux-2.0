"""One firewalld zone and one configuration at a time. Never reload other rules."""
from dataclasses import dataclass
import re

TOOL="/usr/bin/firewall-cmd"
NAME=re.compile(r"[A-Za-z0-9][A-Za-z0-9_.-]{0,63}")
COMMON=("ssh","http","https","dns","mdns","ipp","samba","samba-client","dhcpv6-client","wireguard","openvpn","cockpit")
MODES=("runtime","permanent")

def valid_port(value):
    if not re.fullmatch(r"[1-9]\d{0,4}(?:-[1-9]\d{0,4})?/(?:tcp|udp|sctp|dccp)",value,re.ASCII):return False
    ports=list(map(int,value.partition("/")[0].split("-")))
    return 1<=ports[0]<=ports[-1]<=65535

@dataclass(frozen=True)
class Zone:
    name:str
    mode:str
    zones:tuple
    services:tuple
    ports:tuple
    available:tuple
    helper:bool
    def rows(self,token,note):
        yield ("status",token,"firewalld","yes","","",1,int(self.helper),"",note,"firewalld")
        yield ("zone",self.name,self.mode,*self.zones)
        for item in self.available:yield ("service",item)
        for idx,service in enumerate(self.services):
            yield ("rule",idx,service,"Service in "+self.name,"service")
        for idx,port in enumerate(self.ports,len(self.services)):
            yield ("rule",idx,port,"Open port in "+self.name,"port")
    def command(self,fields):
        if not self.helper or len(fields)!=2 or not NAME.fullmatch(self.name) or self.name not in self.zones or self.mode not in MODES:raise ValueError
        verb,value=fields
        if verb=="remove" and value.isdecimal() and len(value)<4:
            i=int(value)
            rules=self.services+self.ports
            if i>=len(rules):raise ValueError
            kind="service" if i<len(self.services) else "port"
            value=rules[i]
        elif verb=="service" and value in self.available and value not in self.services:
            verb,kind="add","service"
        elif verb=="port" and value.endswith(("/tcp","/udp")) and value not in self.ports:
            verb,kind="add","port"
        else:raise ValueError
        if not (valid_port(value) if kind=="port" else NAME.fullmatch(value)):raise ValueError
        return [TOOL,*(["--permanent"] if self.mode=="permanent" else []),"--zone="+self.name,f"--{verb}-{kind}={value}"]

def read(output,helper,zone="",mode="runtime"):
    if mode not in MODES:return None
    def query(*args):
        value=output(TOOL,*args)
        if value is None:raise ValueError
        return tuple(value.split())
    try:
        options=("--permanent",) if mode=="permanent" else ()
        zones=query(*options,"--get-zones")
        if not 0<len(zones)<=32 or not all(NAME.fullmatch(x) for x in zones):return None
        if not zone:zone,=query("--get-default-zone")
        if zone not in zones:return None
        args=(*options,"--zone="+zone)
        services=query(*args,"--list-services")
        ports=query(*args,"--list-ports")
        offered=query(*options,"--get-services")
        if len(services)+len(ports)>256 or not all(NAME.fullmatch(x) for x in services) or not all(map(valid_port,ports)):return None
        return Zone(zone,mode,zones,services,ports,tuple(s for s in COMMON if s in offered and s not in services),helper)
    except ValueError:return None
