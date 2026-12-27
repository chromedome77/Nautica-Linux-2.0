"""What System Report says about each kind of device, as one property list: Categories → items → facts in order.

Everything comes from /sys, /proc, udev and BlueZ, without administrator rights. Serial numbers and addresses stay out,
because reports are shared in screenshots. A category without devices says so; an empty page never means "not looked at".
"""
import os
from pathlib import Path
import plistlib
import re

SYS=Path("/sys")
BLUETOOTH={6:"4.0",7:"4.1",8:"4.2",9:"5.0",10:"5.1",11:"5.2",12:"5.3",13:"5.4",14:"6.0"}
KINDS={"input-keyboard":"Keyboard","input-mouse":"Mouse","input-gaming":"Game controller","input-tablet":"Tablet",
       "audio-headset":"Headset","audio-headphones":"Headphones","audio-card":"Speaker","audio-speakers":"Speaker",
       "phone":"Phone","computer":"Computer"}
NONE={"audio":"No sound cards found","bluetooth":"No Bluetooth adapter found","camera":"No cameras connected",
      "graphics":"No display connectors found","nvme":"No NVMe drives found","pci":"No PCI devices found",
      "power":"No power information","storage":"No drives found","thunderbolt":"No Thunderbolt or USB4 ports found",
      "usb":"No USB devices connected","ethernet":"No Ethernet adapters found","wifi":"No Wi-Fi adapters found"}


def read(path,limit=512):
    try:
        with open(path,errors="replace") as f:
            return f.read(limit).strip()
    except OSError:
        return ""


def item(name,*facts):
    return {"Name":name,"Facts":[{"Key":k,"Value":str(v)} for k,v in facts if v not in ("",None)]}


def yes(value):
    return "Yes" if value else "No"


def size(count):
    n=float(count)
    for unit in ("bytes","KB","MB","GB","TB","PB"):
        if n<1000 or unit=="PB":
            return f"{n:.0f} {unit}" if unit=="bytes" else f"{n:.2f} {unit}"
        n/=1000


def driver(device):
    link=device/"driver"
    return link.resolve().name if link.is_symlink() else ""


class Names:
    """The names behind PCI numbers, from the hwdata package. Without it the numbers are shown. usb.ids has the same form."""
    def __init__(self,file=Path("/usr/share/hwdata/pci.ids")):
        self.file=file
        self.vendors,self.devices,self.classes={}, {}, {}
        vendor=kind=None
        try:
            with open(file,errors="replace") as lines:
                for line in lines:
                    if line[0] in "#\n" or line.startswith("\t\t"):
                        continue
                    if line.startswith("C "):
                        vendor,kind=None,line[2:4]
                        self.classes[kind]=line[6:].strip()
                    elif line[0]=="\t":
                        if kind:self.classes[kind+line[1:3]]=line[5:].strip()
                        else:self.devices[vendor,line[1:5]]=line[7:].strip()
                    else:
                        vendor,kind=line[:4],None
                        self.vendors[vendor]=line[6:].strip()
        except OSError:
            pass

    def pci(self,device):
        """Name, maker and kind of a PCI device."""
        v,d,c=(read(device/n).removeprefix("0x") for n in ("vendor","device","class"))
        return (self.devices.get((v,d)) or f"PCI device {v}:{d}",self.vendors.get(v,v),
                self.classes.get(c[:4]) or self.classes.get(c[:2]) or c)

    def usb(self,device):
        """Name and maker of a USB device. What it says about itself comes first."""
        name,maker=read(device/"product"),read(device/"manufacturer")
        if not (name and maker) and self.file.name=="pci.ids":
            self.more=getattr(self,"more",None) or Names(self.file.with_name("usb.ids"))
            v,d=read(device/"idVendor"),read(device/"idProduct")
            name,maker=name or self.more.devices.get((v,d),""),maker or self.more.vendors.get(v,"")
        return name,maker

    def behind(self,node):
        """Name and maker of the PCI or USB device that a network card or radio belongs to."""
        device=(node/"device").resolve()
        if read(device/"vendor").startswith("0x") and (device/"class").exists():
            return self.pci(device)[:2]
        for parent in (device,device.parent):
            if (parent/"idVendor").exists():
                return self.usb(parent)
        return "",""


def link(device):
    width,speed=read(device/"current_link_width"),read(device/"current_link_speed")
    return f"{width} lane{'s'*(width!='1')} at {speed}" if width.isdecimal() and 0<int(width)<63 and speed[:1].isdecimal() else ""


def audio(names):
    for number,name,kind,title in re.findall(r"^\s*(\d+)\s*\[(\S+)\s*\]:\s*(.+?) - (.+)$",read("/proc/asound/cards",8192),re.M):
        card=Path("/proc/asound")/("card"+number)
        codecs=[line.split(":",1)[1].strip() for p in sorted(card.glob("codec#*")) for line in [read(p).partition("\n")[0]] if ":" in line]
        yield item(title,("Connection",{"USB-Audio":"USB","HDA-Intel":"Built-in or graphics card (HD Audio)"}.get(kind,kind)),
                   ("Codec",", ".join(codecs)),("Outputs",len(list(card.glob("pcm*p")))),("Inputs",len(list(card.glob("pcm*c")))),
                   ("Driver",driver(SYS/f"class/sound/card{number}/device")))


def bluetooth(names):
    radios=sorted(p for p in (SYS/"class/bluetooth").glob("hci*") if ":" not in p.name)
    try:
        from bluetooth_service import ADAPTER,DEVICE,connection
        bus=connection()
        try:objects=bus.snapshot()
        finally:bus.close()
    except Exception:           # dbus missing, or BlueZ not running
        for radio in radios:
            name,maker=names.behind(radio)
            yield item(name or "Bluetooth adapter",("Manufacturer",maker),("State","The Bluetooth service isn’t running"))
        return
    for path,faces in objects.items():
        if not (d:=faces.get(ADAPTER)):
            continue
        name,maker=names.behind(SYS/"class/bluetooth"/Path(str(path)).name)
        yield item(name or "Bluetooth adapter",("Manufacturer",maker),("Shown to others as",str(d.get("Alias") or "")),
                   ("Bluetooth version",BLUETOOTH.get(int(d.get("Version",-1)),"")),("Power","On" if d.get("Powered") else "Off"),
                   ("Discoverable",yes(d.get("Discoverable"))),("Searching for devices",yes(d.get("Discovering"))))
    known=[f for f in objects.values() if (d:=f.get(DEVICE)) and (d.get("Paired") or d.get("Bonded") or d.get("Connected"))]
    for faces in sorted(known,key=lambda f:(not f[DEVICE].get("Connected"),str(f[DEVICE].get("Alias")).casefold())):
        d,level=faces[DEVICE],faces.get("org.bluez.Battery1",{}).get("Percentage")
        yield item(str(d.get("Alias") or d.get("Name") or "Bluetooth device"),("Kind",KINDS.get(str(d.get("Icon")),"")),
                   ("Connected",yes(d.get("Connected"))),("Paired",yes(d.get("Paired") or d.get("Bonded"))),
                   ("Battery","" if level is None else f"{int(level)} %"))


def camera(names):
    for node in sorted((SYS/"class/video4linux").glob("video*")):
        if read(node/"index")=="0":     # the others are the same camera's side channels
            name,maker=names.behind(node)
            yield item(read(node/"name") or name,("Manufacturer",maker),("Driver",driver(node/"device")))


def graphics(names):
    for device in sorted((SYS/"bus/pci/devices").glob("*")):
        if read(device/"class").startswith("0x03"):
            name,maker,kind=names.pci(device)
            used=driver(device)
            yield item(name,("Manufacturer",maker),("Kind",kind),("Driver"," ".join(filter(None,(used,read(SYS/"module"/(used or "-")/"version"))))),
                       ("Connection",link(device)))
    for port in sorted((SYS/"class/drm").glob("card*-*")):
        connected=read(port/"status")=="connected"
        yield item(port.name.partition("-")[2],("Display","Connected" if connected else "Nothing connected"),
                   ("Highest mode",read(port/"modes").partition("\n")[0].replace("x"," × ") if connected else ""))


def memory(names):
    """udev reads the memory modules from the firmware at start, for everyone. The tables themselves need an administrator."""
    try:text=Path("/run/udev/data/+dmi:id").read_text(errors="replace")
    except OSError:return
    found=dict(re.findall(r"^E:MEMORY_(\w+)=(.*)$",text,re.M))
    for i in range(int(found.get("ARRAY_NUM_DEVICES","0")) if found.get("ARRAY_NUM_DEVICES","").isdecimal() else 0):
        def get(key):
            value=found.get(f"DEVICE_{i}_{key}","").strip()
            return "" if re.fullmatch(r"not specified|unknown|none|<out of spec>|undefined",value,re.I) else value
        slot=get("LOCATOR") or f"Slot {i+1}"
        if get("PRESENT")=="0" or not get("SIZE").isdecimal():
            yield item(slot,("State","Empty"))
            continue
        speed=get("CONFIGURED_SPEED_MTS") or get("SPEED_MTS")
        yield item(slot,("Size",f"{int(get('SIZE'))/2**30:g} GB"),("Type",get("TYPE")),("Speed",speed and speed+" MT/s"),
                   ("Manufacturer",get("MANUFACTURER")),("Part number",get("PART_NUMBER")))


def capacity(block):
    sectors=read(block/"size")
    return size(int(sectors)*512) if sectors.isdecimal() else ""


def nvme(names):
    for drive in sorted((SYS/"class/nvme").glob("nvme*")):
        blocks=[p for p in (SYS/"block").glob(drive.name+"n*")]
        yield item(read(drive/"model") or drive.name,("Capacity",capacity(blocks[0]) if blocks else ""),("Firmware",read(drive/"firmware_rev")),
                   ("State",read(drive/"state").capitalize()),("Connection",link(drive/"device")),("Controller",names.pci(drive/"device")[0]))


def pci(names):
    for device in sorted((SYS/"bus/pci/devices").glob("*"))[:160]:
        name,maker,kind=names.pci(device)
        yield item(name,("Kind",kind),("Manufacturer",maker),("Driver",driver(device) or "None"),("Connection",link(device)),("Slot",device.name))


def power(names):
    battery=False
    for supply in sorted((SYS/"class/power_supply").glob("*")):
        kind=read(supply/"type")
        battery|=kind=="Battery" and read(supply/"scope")!="Device"
        level=read(supply/"capacity")
        online=read(supply/"online")
        yield item(read(supply/"model_name") or supply.name,("Kind",kind),("Manufacturer",read(supply/"manufacturer")),
                   ("Charge",level and level+" %"),("State",read(supply/"status")),("Condition",read(supply/"health")),
                   ("Charge cycles","" if read(supply/"cycle_count")=="0" else read(supply/"cycle_count")),
                   ("Connected",yes(online=="1") if online else ""))
    chosen=re.search(r"\[(\S+)\]",read(SYS/"power/mem_sleep"))
    states={"freeze":"Idle","standby":"Standby","mem":"Memory","disk":"Hibernate"}
    yield item("Sleep",("Power source","" if battery else "Power cable, no battery"),
               ("Available",", ".join(states.get(s,s) for s in read(SYS/"power/state").split())),
               ("Sleep mode",{"deep":"Deep (S3)","s2idle":"Light (idle)","shallow":"Standby"}.get(chosen[1],chosen[1]) if chosen else ""))


def storage(names):
    for block in sorted((SYS/"block").glob("*")):
        place=str(block.resolve())
        if "/virtual/" in place and not block.name.startswith("nvme"):
            continue                    # loop devices, compressed memory and mapped volumes
        way="NVMe" if block.name.startswith("nvme") else "USB" if "/usb" in place else "SATA" if "/ata" in place else "Card reader" if block.name.startswith("mmc") else ""
        maker=read(block/"device/vendor")
        yield item(read(block/"device/model") or read(block/"device/name") or block.name,
                   ("Manufacturer","" if maker=="ATA" or maker.startswith("0x") else maker),("Capacity",capacity(block)),
                   ("Kind","Hard disk" if read(block/"queue/rotational")=="1" else "Solid state"),("Connection",way),
                   ("Removable",yes(read(block/"removable")=="1")),("Firmware",read(block/"device/rev") or read(block/"device/firmware_rev")),
                   ("Partitions",len(list(block.glob(block.name+"*")))),("Device",block.name))


def thunderbolt(names):
    for device in sorted((SYS/"bus/thunderbolt/devices").glob("*-*")):
        if name:=read(device/"device_name"):
            generation=read(device/"generation")
            yield item(name,("Manufacturer",read(device/"vendor_name")),("Kind","Built-in controller" if device.name.endswith("-0") else "Connected device"),
                       ("Generation",{"4":"USB4 / Thunderbolt 4"}.get(generation,generation and "Thunderbolt "+generation)),
                       ("Ports",len(list(device.glob("usb4_port*"))) or ""),
                       ("Allowed","" if device.name.endswith("-0") else yes(read(device/"authorized")!="0")))


def usb(names):
    for device in sorted((SYS/"bus/usb/devices").glob("[0-9]*")):
        if ":" in device.name:
            continue                    # one function of a device
        speed=read(device/"speed")
        name,maker=names.usb(device)
        yield item(name or "USB device",("Manufacturer",maker),
                   ("Speed",(f"{float(speed)/1000:g} Gb/s" if float(speed)>=1000 else speed+" Mb/s") if re.fullmatch(r"[\d.]+",speed) else ""),
                   ("USB version",read(device/"version")),("Highest current",read(device/"bMaxPower").replace("mA"," mA")),
                   ("Drivers",", ".join(sorted({driver(p) for p in device.glob(device.name+":*")}-{""}))),("Port",device.name))


def network(names,wireless):
    for node in sorted((SYS/"class/net").glob("*")):
        if (node/"wireless").exists()!=wireless or not (node/"device").exists():
            continue
        name,maker=names.behind(node)
        speed=read(node/"speed")
        yield item(name or node.name,("Manufacturer",maker),("State",{"up":"Connected","down":"Not connected","dormant":"Waiting"}.get(read(node/"operstate"),"")),
                   ("Link speed",speed+" Mb/s" if speed.isdecimal() else ""),("Largest packet",read(node/"mtu")+" bytes"),
                   ("Driver",driver(node/"device")),("Interface",node.name))


SECTIONS={"audio":audio,"bluetooth":bluetooth,"camera":camera,"graphics":graphics,"memory":memory,"nvme":nvme,"pci":pci,
          "power":power,"storage":storage,"thunderbolt":thunderbolt,"usb":usb,
          "ethernet":lambda n:network(n,False),"wifi":lambda n:network(n,True)}


def text(value):
    return "".join(c if c.isprintable() else " " for c in value)[:150]


def report():
    names,found=Names(),{}
    for key,look in SECTIONS.items():
        try:rows=list(look(names))
        except (OSError,ValueError):rows=[item("This information couldn’t be read")]
        if not rows and key in NONE:rows=[item(NONE[key])]
        found[key]=[{"Name":text(r["Name"]),"Facts":[{k:text(v) for k,v in f.items()} for f in r["Facts"]]} for r in rows]
    return {"Version":1,"Categories":found}


def write(folder):
    (folder/"Report.next").write_bytes(plistlib.dumps(report(),fmt=plistlib.FMT_BINARY))
    os.replace(folder/"Report.next",folder/"Report.plist")
