"""Read-only machine inventory and reversible Wayland output previews for Native Settings."""
from dataclasses import dataclass, replace
import json
import safety
import os
from pathlib import Path
import re
import secrets
import subprocess
import time

RANDR = "/usr/bin/wlr-randr"
TRANSFORMS = ("normal", "90", "180", "270")
SCALES = (1, 1.25, 1.5, 1.75, 2)
PREVIEW = 15


def read(path):
    try:
        with open(path, errors="replace") as f:
            value = f.read(512).strip()
        if value.lower() not in ("default string", "to be filled by o.e.m.", "unknown", "system product name"):
            return value
    except OSError:
        pass
    return ""


def clean(value):
    return "".join(c if c.isprintable() else " " for c in str(value))[:150]


def first(root, pattern, attr, limit=32):
    for path in sorted(Path(root).glob(pattern))[:limit]:
        title = read(path/attr)
        if title:
            yield path.name, title


def machine():
    for name,count in safety.diagnostic_counts():
        yield "diagnostics",name.replace("_"," ").capitalize(),str(count)
    dmi=Path("/sys/class/dmi/id")
    board=read(dmi/"board_name")
    model=read(dmi/"product_name")
    vendor=read(dmi/"sys_vendor")
    laptop=read(dmi/"chassis_type") in {"8","9","10","14","30","31","32"}
    desktop="Notebook" if laptop else "Desktop"
    heading=(model if laptop else board) or model or board or "Pacific "+desktop
    yield "hardware","Model Name",heading
    yield "hardware","Model Identifier",model
    yield "hardware","Manufacturer",vendor
    yield "hardware","Computer Type",desktop
    maker=read(dmi/"board_vendor")
    if board and not re.search(r"to be filled|default string|not specified|o\.e\.m\.",maker+board,re.I):
        yield "hardware","Main Board",(maker+" "+board).strip()
    yield "hardware","Architecture",os.uname().machine
    cores=set()
    for path in Path("/sys/devices/system/cpu").glob("cpu[0-9]*/topology"):
        core=read(path/"core_id")
        if core:
            cores.add((read(path/"physical_package_id"),core))
    yield "hardware","Physical Cores",len(cores)
    yield "hardware","Logical Processors",os.cpu_count()
    yield "hardware","System Firmware",read(dmi/"bios_version")
    yield "hardware","Firmware Date",read(dmi/"bios_date")
    yield "hardware","Boot Mode","UEFI" if Path("/sys/firmware/efi").is_dir() else "Legacy / unavailable"
    yield "software","Kernel",os.uname().release
    yield "software","Computer Name",os.uname().nodename
    try:
        name=next(s.split("=",1)[1].strip('"') for s in Path("/etc/os-release").read_text().splitlines()
                  if s.startswith("PRETTY_NAME="))
        yield "software","Operating System",name
    except (OSError, StopIteration):
        pass
    yield "software","Window Server","Wayland"
    yield "software","Compositor","Labwc"
    yield "software","Desktop","Pacific-Native"
    for key, label in (("MemTotal","Physical Memory"), ("MemAvailable","Available Memory"),
                       ("Cached","Cached Files"), ("SwapTotal","Swap Space"), ("SwapFree","Free Swap")):
        for line in read("/proc/meminfo").splitlines():
            if line.startswith(key+":") and len(line.split())>=2:
                yield "memory",label, f"{int(line.split()[1])/1048576:.2f} GiB"
    for category, root, pattern, attr in (
        ("audio","/proc/asound","card[0-9]*","id"), ("camera","/sys/class/video4linux","video*","name"),
        ("usb","/sys/bus/usb/devices","*","product"), ("bluetooth","/sys/class/bluetooth","hci*","name"),
        ("nvme","/sys/class/nvme","nvme*","model"), ("storage","/sys/block","*","device/model"),
        ("power","/sys/class/power_supply","*","type"), ("network","/sys/class/net","*","operstate"),
        ("thunderbolt","/sys/bus/thunderbolt/devices","*","device_name"),
        ("pci","/sys/bus/pci/devices","*","class"), ("graphics","/sys/class/drm","card*-*","status")):
        for ident, value in first(root,pattern,attr,96):
            if category=="pci":
                driver=Path(root,ident,"driver")
                value=(driver.resolve().name if driver.is_symlink() else "No driver")+"  ·  "+value
            yield category,ident,value
    for interface in sorted(Path("/sys/class/net").glob("*")):
        if interface.name=="lo":
            continue
        kind="wifi" if (interface/"wireless").exists() else "ethernet"
        if kind=="ethernet" and not (interface/"device").exists():
            continue
        yield kind,interface.name,read(interface/"operstate")
        speed=read(interface/"speed")
        if speed.isdecimal():
            yield kind,"Link speed",speed+" Mb/s"
        yield kind,"MTU",read(interface/"mtu")
    yield "power","Sleep States",read("/sys/power/state")
    yield "power","Suspend Mode",read("/sys/power/mem_sleep")


def volume():
    usage=os.statvfs(Path.home())
    unit=usage.f_frsize
    return (usage.f_blocks*unit, (usage.f_blocks-usage.f_bfree)*unit, usage.f_bavail*unit)


@dataclass(frozen=True)
class Screen:
    name: str
    title: str
    inches: int
    modes: tuple
    current: int
    scale: float
    rotation: str
    x: int
    y: int

    def flags(self, before):
        args=["--output",self.name]
        if self.current!=before.current:
            w,h,hz,_=self.modes[self.current]
            args+=["--mode",f"{w}x{h}@{hz:.6f}Hz"]
        if self.rotation!=before.rotation:
            args+=["--transform",self.rotation]
        if self.scale!=before.scale:
            args+=["--scale",str(self.scale)]
        if (self.x,self.y)!=(before.x,before.y):
            args+=["--pos",f"{self.x},{self.y}"]
        return args if len(args)>2 else []


def parse_screen(data):
    name=data["name"]
    if not re.fullmatch(r"[a-zA-Z0-9][a-zA-Z0-9._:-]{0,63}",name):
        raise ValueError
    size=data.get("physical_size") or {}
    inches=round((size.get("width",0)**2+size.get("height",0)**2)**0.5/25.4)
    modes=[]
    current=-1
    for mode in data["modes"][:512]:
        w,h,hz=int(mode["width"]),int(mode["height"]),float(mode["refresh"])
        if 0<w<=65535 and 0<h<=65535 and 0<=hz<=2000:
            if mode.get("current"):
                current=len(modes)
            modes.append((w,h,hz,bool(mode.get("preferred"))))
    if current<0 or not 0.1<=data["scale"]<=8:
        raise ValueError
    built_in=name.startswith(("eDP","LVDS","DSI"))
    title="Built-in Display" if built_in else data.get("model") or name
    pos=data["position"]
    return Screen(name,title,inches,tuple(modes),current,float(data["scale"]),data["transform"],
                  int(pos["x"]),int(pos["y"]))


def screens():
    try:
        outputs=json.loads(safety.output([RANDR,"--json"],timeout=3))
        return tuple(parse_screen(v) for v in outputs[:16] if v.get("enabled"))
    except (ValueError,TypeError,KeyError,subprocess.SubprocessError,OSError):
        return ()


def propose(current, fields):
    index,kind,value=fields
    if not index.isdecimal() or int(index)>=len(current):
        raise ValueError
    i=int(index)
    screen=current[i]
    result=list(current)
    if kind=="mode" and value.isdecimal() and int(value)<len(screen.modes):
        result[i]=replace(screen,current=int(value))
    elif kind=="scale" and float(value) in SCALES:
        result[i]=replace(screen,scale=float(value))
    elif kind=="rotate" and value in TRANSFORMS and screen.rotation in TRANSFORMS:
        result[i]=replace(screen,rotation=value)
    elif kind=="arrange" and sorted(value.split(","))==sorted(map(str,range(len(current)))) and len(current)>1:
        x=0
        for item in map(int,value.split(",")):
            output=current[item]
            result[item]=replace(output,x=x,y=0)
            w,h=output.modes[output.current][:2]
            x+=round((h if output.rotation.endswith(("90","270")) else w)/output.scale)
    else:
        raise ValueError
    if tuple(result)==current:
        raise ValueError
    return tuple(result)


def configure(before, target):
    if os.environ.get("PACIFIC_TEST")=="1":
        return False
    args=[RANDR]
    for a,b in zip(before,target):
        args+=b.flags(a)
    try:
        return len(args)>1 and subprocess.run(args,stdin=subprocess.DEVNULL,stdout=subprocess.DEVNULL,
                                             stderr=subprocess.DEVNULL,timeout=4).returncode==0
    except (OSError,subprocess.SubprocessError):
        return False


class Controller:
    def __init__(self):
        self.inventory=None
        self.token=""
        self.current=()
        self.previous=()
        self.deadline=0

    def timeout(self):
        return max(0,self.deadline-time.monotonic()) if self.previous else None

    def close(self):
        if not self.previous:
            return True
        try:
            restored=configure(self.current,self.previous)
            safety.audit("display_revert" if restored else "display_revert_failed")
            return restored
        finally:
            self.previous=()
            self.deadline=0

    def handle(self, packet, stopped=lambda:False):
        message=""
        if self.previous:
            if packet==(self.token+"\tkeep").encode() and self.timeout()>0 and not stopped():
                self.previous=()
                self.deadline=0
                message="Display settings kept for this session."
            else:
                message="Previous settings restored." if self.close() else "Could not restore the previous display settings."
        else:
            found=screens()
            if packet!=b"refresh":
                try:
                    token,command,*fields=packet.decode("ascii").split("\t")
                    if not self.token or self.token!=token or command!="preview" or not found or self.current!=found:
                        raise ValueError
                    target=propose(found,fields)
                    if not stopped() and configure(found,target):
                        self.previous=found
                        self.current=target
                        self.deadline=time.monotonic()+PREVIEW
                    else:
                        message="This display change was unavailable."
                except (ValueError, IndexError):
                    message="Display information changed. Review and try again."
            if not self.previous:
                self.current=found
        if not self.previous and packet!=b"refresh":
            self.current=screens()
        self.token=secrets.token_hex(12)
        if self.inventory is None or packet==b"refresh":
            self.inventory=list(machine())
        rows=[("status",self.token,int(bool(self.previous)),message),("volume",*volume())]
        rows.extend(("info",key,name,value) for key,name,value in self.inventory if value)
        for i,s in enumerate(self.current):
            rows.append(("screen",s.name,s.title,s.inches,s.current,s.scale,s.rotation,s.x,s.y))
            rows.extend(("mode",w,h,hz,int(preferred)) for w,h,hz,preferred in s.modes)
        return "".join("\t".join(map(clean,row))+"\n" for row in rows)
