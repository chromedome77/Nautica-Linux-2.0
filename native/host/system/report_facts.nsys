"""What System Report says about each kind of device, as one property list: Categories → items → facts in order.

Everything comes from /sys, /proc, udev and BlueZ, without administrator rights. Serial numbers and addresses stay out,
because reports are shared in screenshots. A category without devices says so; an empty page never means "not looked at".
"""
import os
from pathlib import Path
import plistlib
import re
import time
from host.network import network_service as nm
from host.system import processes
from host.core import safety

PROC=Path("/proc")

SYS=Path("/sys")
BLUETOOTH={6:"4.0",7:"4.1",8:"4.2",9:"5.0",10:"5.1",11:"5.2",12:"5.3",13:"5.4",14:"6.0"}
KINDS={"input-keyboard":"Keyboard","input-mouse":"Mouse","input-gaming":"Game controller","input-tablet":"Tablet",
       "audio-headset":"Headset","audio-headphones":"Headphones","audio-card":"Speaker","audio-speakers":"Speaker",
       "phone":"Phone","computer":"Computer"}
NONE={"thermal":"No temperature sensors found","network":"No network adapters found","audio":"No sound cards found","bluetooth":"No Bluetooth adapter found","camera":"No cameras connected",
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
        from host.system.bluetooth_service import ADAPTER,DEVICE,connection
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
                       ("Connection",link(device)),*bus_ids(device),("Power state",read(device/"power_state")),
                       ("Video memory",size(n) if (n:=number(read(device/"mem_info_vram_total"))) else ""))
    for port in sorted((SYS/"class/drm").glob("card*-*")):
        connected=read(port/"status")=="connected"
        yield item(port.name.partition("-")[2],("Display","Connected" if connected else "Nothing connected"),
                   ("Highest mode",read(port/"modes").partition("\n")[0].replace("x"," × ") if connected else ""))


def memory(names):
    """udev reads the memory modules from the firmware at start, for everyone. The tables themselves need an administrator."""
    try:text=Path("/run/udev/data/+dmi:id").read_text(errors="replace")
    except OSError:return
    found=dict(re.findall(r"^E:MEMORY_(\w+)=(.*)$",text,re.M))
    for i in range(min(128,number(found.get("ARRAY_NUM_DEVICES")))):
        def get(key):
            value=found.get(f"DEVICE_{i}_{key}","").strip()
            return "" if re.fullmatch(r"not specified|unknown|none|<out of spec>|undefined",value,re.I) else value
        slot=get("LOCATOR") or f"Slot {i+1}"
        if get("PRESENT")=="0" or not get("SIZE").isdecimal():
            yield item(slot,("State","Empty"))
            continue
        speed=get("CONFIGURED_SPEED_MTS") or get("SPEED_MTS")
        yield item(slot,("Size",f"{int(get('SIZE'))/2**30:g} GB"),("Type",get("TYPE")),("Speed",speed and speed+" MT/s"),("Rated speed",unit(get("SPEED_MTS"),"MT/s")),
                   ("Manufacturer",get("MANUFACTURER")),("Part number",get("PART_NUMBER")))


def capacity(block):
    sectors=read(block/"size")
    return size(int(sectors)*512) if sectors.isdecimal() else ""


def nvme(names):
    for drive in sorted((SYS/"class/nvme").glob("nvme*")):
        blocks=[p for p in (SYS/"block").glob(drive.name+"n*")]
        yield item(read(drive/"model") or drive.name,("Capacity",capacity(blocks[0]) if blocks else ""),("Firmware",read(drive/"firmware_rev")),
                   ("State",read(drive/"state").capitalize()),("Connection",link(drive/"device")),("Controller",names.pci(drive/"device")[0]),
                   ("Transport",read(drive/"transport")),("Queue count",read(drive/"queue_count")),*temperatures(drive))


def pci(names):
    for device in sorted((SYS/"bus/pci/devices").glob("*"))[:160]:
        name,maker,kind=names.pci(device)
        yield item(name,("Kind",kind),("Manufacturer",maker),("Driver",driver(device) or "None"),("Connection",link(device)),("Slot",device.name),*bus_ids(device))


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
                   ("Connected",yes(online=="1") if online else ""),
                   *[(k.replace("_"," ").capitalize(),f"{number(v)/1e6:g} {suffix}") for k,suffix in
                     (("power_now","W"),("voltage_now","V"),("energy_now","Wh"),("energy_full","Wh"),("energy_full_design","Wh"))
                     if (v:=read(supply/k)).isdecimal()])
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
                   ("Partitions",len(list(block.glob(block.name+"*")))),("Device",block.name),
                   ("Logical sector",unit(read(block/"queue/logical_block_size"),"bytes")),
                   ("Physical sector",unit(read(block/"queue/physical_block_size"),"bytes")),
                   ("Discard / TRIM","Supported" if number(read(block/"queue/discard_max_bytes")) else ""),
                   *drive_fields(block))


def thunderbolt(names):
    for device in sorted((SYS/"bus/thunderbolt/devices").glob("*-*")):
        if name:=read(device/"device_name"):
            generation=read(device/"generation")
            yield item(name,("Manufacturer",read(device/"vendor_name")),("Kind","Built-in controller" if device.name.endswith("-0") else "Connected device"),
                       ("Generation",{"4":"USB4 / Thunderbolt 4"}.get(generation,generation and "Thunderbolt "+generation)),
                       ("Ports",len(list(device.glob("usb4_port*"))) or ""),
                       ("Receive speed",read(device/"rx_speed")),("Transmit speed",read(device/"tx_speed")),
                       ("Firmware",read(device/"nvm_version")),
                       ("Allowed","" if device.name.endswith("-0") else yes(read(device/"authorized")!="0")))


def usb(names):
    for device in sorted((SYS/"bus/usb/devices").glob("[0-9]*")):
        if ":" in device.name:
            continue                    # one function of a device
        speed=read(device/"speed")
        name,maker=names.usb(device)
        yield item(name or "USB device",("Manufacturer",maker),
                   ("Speed",(f"{float(speed)/1000:g} Gb/s" if float(speed)>=1000 else speed+" Mb/s") if re.fullmatch(r"\d+(?:\.\d+)?",speed) else ""),
                   ("USB version",read(device/"version")),("Highest current",read(device/"bMaxPower").replace("mA"," mA")),
                   ("Drivers",", ".join(sorted({driver(p) for p in device.glob(device.name+":*")}-{""}))),("Port",device.name),("Device version",read(device/"bcdDevice")),
                   ("Vendor / product",read(device/"idVendor")+" / "+read(device/"idProduct")))


def number(s):
    return int(s) if s and len(s) <= 22 and s.isascii() and s.isdigit() else 0


def unit(s, suffix):
    return f"{s} {suffix}" if s else ""


def health(sample):
    yield "Memory pressure", ("Normal","Elevated","Critical")[sample[9]]
    yield "Available RAM", size(sample[1])
    yield "Swap in use", size(sample[4])
    yield "Load (1, 5, 15 min)", "  ·  ".join(read(PROC/"loadavg").split()[:3])
    seconds = number(read(PROC/"uptime").split(".")[0])
    yield "Uptime", f"{seconds//86400} d  {seconds//3600%24} h  {seconds//60%60} min"
    for line in read(PROC/"vmstat",16384).splitlines():
        if line.startswith("oom_kill "):
            yield "Out-of-memory kills", line.split()[-1]+" since boot"
    for line in read(PROC/"self/status",4096).splitlines():
        if line.startswith(("VmRSS:", "VmHWM:")):
            yield "Host service RAM" if line.startswith("VmRSS") else "Host service peak", size(number(line.split()[1])*1024)


def temperatures(p):
    for f in sorted(p.glob("hwmon*/temp*_input" if p.name.startswith("nvme") else "temp*_input")):
        v = read(f)
        if re.fullmatch(r"-?\d{1,6}",v) and -50000 <= int(v) < 200000:
            stem = f.name.split("_")[0]
            yield read(f.with_name(stem+"_label")) or stem, f"{int(v)/1000:g} °C"
    for f in sorted(p.glob("fan*_input")):
        yield f.name.split("_")[0].capitalize(), unit(read(f), "RPM")


def active_links(names):
    # Only the associated AP. No scan, saved profiles, SSIDs, hardware or IP addresses.
    result = {}
    if nm.dbus is None or os.getenv("PACIFIC_TEST")=="1":
        return result
    manager = None
    try:
        manager = nm.Manager()
        for path in manager.properties(nm.ROOT).get("Devices", [])[:64]:
            dev = manager.properties(path, ".Device")
            name = str(dev.get("Interface"))
            if name not in names:
                continue
            info = result[name] = [("Firmware",dev.get("FirmwareVersion")), ("Kernel driver version",dev.get("DriverVersion"))]
            if dev.get("DeviceType") != 2:
                continue
            radio = manager.properties(path, ".Device.Wireless")
            active = radio.get("ActiveAccessPoint", "/")
            point = None
            if active and active!="/":
                ap = manager.properties(active, ".AccessPoint")
                point = dict(frequency=int(ap.get("Frequency",0)), security=nm.access_security(ap))
                info += [("Signal",unit(str(ap["Strength"]),"%")), ("Frequency",unit(point["frequency"],"MHz"))]
            data = nm.wifi_link(radio, point)
            info.extend((title,data.get(k)) for k,title in (("band","Band"),("channel","Channel"),
                                                           ("linkSpeed","Link speed"),("security","AP security")))
            if len(result)==len(names):
                break
    except (nm.dbus.DBusException, OSError, KeyError, TypeError, ValueError):
        pass
    finally:
        if manager:
            manager.bus.close()
    return result

def bus_ids(d):
    for title,left,right in (("Vendor / device","vendor","device"),("Subsystem","subsystem_vendor","subsystem_device")):
        a,b=read(d/left),read(d/right)
        if a and b and a.startswith("0x"):
            yield title,a+" / "+b
    yield "Revision",read(d/"revision")
    width,speed=read(d/"max_link_width"),read(d/"max_link_speed")
    if number(width) and speed[:1].isdecimal():
        yield "Maximum link",f"×{width}  ·  {speed}"


def drive_fields(block):
    stats=read(block/"stat").split()
    if len(stats)>=7:
        yield "Written since attach",size(number(stats[6])*512)
    for p in sorted(block.glob(block.name+"*")):
        if (p/"partition").exists():
            yield p.name,capacity(p)


def counters(node):
    for prefix,title in (("rx","Received"),("tx","Sent")):
        values=[read(node/"statistics"/(prefix+"_"+k)) for k in ("bytes","packets","errors","dropped")]
        if all(values):
            count,packets,errors,dropped=values
            yield title,f"{size(number(count))}  ·  {number(packets):,} packets"
            yield title+" errors / drops",errors+" / "+dropped


def network(names,wireless=None):
    nodes=[]
    for node in sorted((SYS/"class/net").glob("*")):
        wifi=(node/"wireless").exists() or (node/"phy80211").exists()
        if wireless is not None and wireless!=wifi or not (node/"device").exists():
            continue
        if wifi or read(node/"type")=="1":
            nodes.append((node,wifi))
    links=active_links({p.name for p,_ in nodes}) if nodes else {}
    for node,wifi in nodes:
        name,maker=names.behind(node)
        speed=read(node/"speed")
        dev=node/"device"
        yield item(name or node.name,("Manufacturer",maker),("Interface",node.name),
                   ("State",{"up":"Connected","down":"Not connected","dormant":"Waiting"}.get(read(node/"operstate"),read(node/"operstate"))),
                   ("Driver",driver(dev)),*links.get(node.name,()),
                   ("Link speed",speed+" Mb/s" if not wifi and speed.isdecimal() else ""),
                   ("Duplex",read(node/"duplex") if not wifi else ""),("MTU",unit(read(node/"mtu"),"bytes")),
                   ("PCIe link",link(dev)),*bus_ids(dev),*counters(node))


def processor(names):
    yield item("CPU 0",*cpu_fields())


def cpu_fields():
    base = SYS/"devices/system/cpu"
    fields = dict((k.strip(), v.strip()) for line in read(PROC/"cpuinfo", 4096).split("\n\n")[0].splitlines()
                  for k,sep,v in [line.partition(":")] if sep)
    for k in ("model name","vendor_id","cpu family","model","stepping","microcode"):
        yield k.replace("_"," ").capitalize(), fields.get(k)
    yield "Online CPUs", read(base/"online")
    cpu = base/"cpu0"
    for name,k in (("Base clock","base_frequency"), ("Maximum clock","cpuinfo_max_freq")):
        if khz := number(read(cpu/"cpufreq"/k)):
            yield name, f"{khz/1e6:g} GHz"
    yield "Frequency driver", read(cpu/"cpufreq/scaling_driver")
    yield "Governor", read(cpu/"cpufreq/scaling_governor")
    for c in sorted((cpu/"cache").glob("index*")):
        yield "L"+read(c/"level")+" "+read(c/"type")+" cache", read(c/"size")

def thermal(names):
    for p in sorted((SYS/"class/hwmon").glob("hwmon*")):
        values=list(temperatures(p))
        if values:
            yield item(read(p/"name") or p.name,*values)


def memory_usage(sample):
    total,available,used,files,swap,capacity,app,wired,compressed,level,some,*_=sample
    yield item("Memory pressure  ·  "+("Normal","Elevated","Critical")[level],
               ("Usable RAM",size(total)),("Available",size(available)),("In use",size(used)),
               ("Cached files",size(files)),("Apps and shared",size(app)),("Wired / other",size(wired)),
               ("Compressed",size(compressed)),("Swap used / total",size(swap)+" / "+size(capacity)),
               ("Memory stalls (10 s)",f"{some:g}%"))


def diagnostics(sample):
    yield item("System health",*[(k,v) for k,v in health(sample) if k])
    events=safety.recent_failures()
    if events:
        yield item("Recent failures  ·  local time",*((time.strftime("%b %d, %H:%M",time.localtime(minute*60)),
                   kind.replace("_"," ").capitalize()+f"  ×{count}") for minute,kind,count in events))
    else:
        yield item("Recent failures",("Log","Unavailable" if events is None else "No failures in retained events"))
    yield item("Current session",*((name.replace("_"," ").capitalize(),count) for name,count in safety.diagnostic_counts()))


SECTIONS={"audio":audio,"bluetooth":bluetooth,"camera":camera,"graphics":graphics,"memory":memory,"nvme":nvme,"pci":pci,
          "power":power,"storage":storage,"thunderbolt":thunderbolt,"usb":usb,"processor":processor,"thermal":thermal,
          "network":network,"ethernet":lambda n:network(n,False),"wifi":lambda n:network(n,True),"diagnostics":diagnostics}


def text(value):
    return "".join(c if c.isprintable() else " " for c in value[:200]).strip()


class Inventory:
    """One page in tmpfs. Keep the name databases only when Activity Monitor reports headroom."""
    def __init__(self,folder):
        self.folder,self.last,self.revision=folder,None,0
        self.names=self.stamp=None

    def release(self):
        self.names=self.last=None
        (self.folder/"Report.plist").unlink(missing_ok=True)

    def page(self,key):
        sample=processes.memory_sample()
        cache=sample[9]==0 and sample[0]>=4<<30 and sample[1]>=1<<30
        if not cache:
            self.names=None
        if key in ("pci","graphics","nvme","usb","bluetooth","camera","wifi","ethernet","network"):
            stamp=tuple(p.stat().st_mtime_ns if p.exists() else 0 for p in
                        (Path("/usr/share/hwdata/pci.ids"),Path("/usr/share/hwdata/usb.ids")))
            if self.names is None or stamp!=self.stamp:
                self.names,self.stamp=Names(),stamp
        try:
            if key=="diagnostics":
                yield from diagnostics(sample)
                yield item("Report cache",("Device names","Cached in RAM" if self.names else "On demand"),
                           ("Snapshot","One page in shared memory"),("Event log","512 entries · 256 KiB limit"))
            else:
                if key=="memory":
                    yield from memory_usage(sample)
                yield from SECTIONS[key](self.names)
        finally:
            if not cache:
                self.names=None

    def publish(self,key):
        rows=[]
        try:
            for row in self.page(key):
                facts=[{"Key":text(f["Key"]),"Value":text(f["Value"])} for f in row["Facts"][:128]]
                rows.append({"Name":text(row["Name"]),"Facts":facts})
                if len(rows)>=512:
                    rows.append(item("Showing the first 512 devices"))
                    break
        except (OSError,ValueError):
            rows=[item("This information couldn’t be read")]
        if not rows:
            rows=[item(NONE.get(key,"No information available"))]
        if self.last!=(key,rows):
            data=plistlib.dumps({"Version":1,"Categories":{key:rows}},fmt=plistlib.FMT_BINARY)
            if len(data)>1048576:
                raise ValueError
            tmp=self.folder/"Report.next"
            tmp.write_bytes(data)
            os.replace(tmp,self.folder/"Report.plist")
            self.revision+=1
            self.last=key,rows
        return self.revision
