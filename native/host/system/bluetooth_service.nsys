"""One BlueZ discovery lease per visible Settings pane. Device paths never cross the pipe."""
import os
import secrets
import time
from host.core.settings_channel import framed
from host.system.system_service import clean

ADAPTER="org.bluez.Adapter1"
DEVICE="org.bluez.Device1"
ICONS={"input-keyboard":"keyboard","input-mouse":"mouse","input-gaming":"gamepad",
       "audio-headset":"headphones","audio-headphones":"headphones","audio-card":"speaker",
       "phone":"phone","computer":"screen","audio-speakers":"speaker","input-tablet":"mouse"}

class BlueZ:
    def __init__(self):
        import dbus
        self.dbus=dbus
        # Discovery belongs to the calling connection, including when another app is scanning.
        self.bus=dbus.SystemBus(private=True)

    def interface(self,path,api):
        return self.dbus.Interface(self.bus.get_object("org.bluez",path,introspect=False),api)

    def snapshot(self):
        return self.interface("/","org.freedesktop.DBus.ObjectManager").GetManagedObjects(timeout=3)

    def call(self,path,verb):
        if verb in ("enable","disable"):
            self.interface(path,"org.freedesktop.DBus.Properties").Set(
                ADAPTER,"Powered",self.dbus.Boolean(verb=="enable"),timeout=5)
        elif verb in ("start","stop"):
            radio=self.interface(path,ADAPTER)
            (radio.StartDiscovery if verb=="start" else radio.StopDiscovery)(timeout=5)
        else:
            device=self.interface(path,DEVICE)
            if verb=="pair":device.Pair(timeout=60)
            elif verb=="connect":device.Connect(timeout=12)
            elif verb=="disconnect":device.Disconnect(timeout=10)
            else:raise ValueError

    def close(self):
        self.bus.close()

def connection():
    if os.getenv("PACIFIC_TEST")!="1":return BlueZ()
    from pathlib import Path
    import runpy
    samples=Path(__file__).resolve().parents[2]/"tests/bluetooth_samples.py"
    if os.getenv("PACIFIC_SAMPLES")!="1" or not samples.is_file():raise OSError
    return runpy.run_path(str(samples))["Sample"]()

class Controller:
    def __init__(self):
        self.bus=None
        self.leases=set()
        self.targets={}
        self.seen=set()
        self.deadline=0
        self.previous=None

    def timeout(self):
        if self.leases:return max(0,min(1,self.deadline-time.monotonic()))

    def stop(self):
        try:
            for path in self.leases:self.bus.call(path,"stop")
        finally:
            self.leases.clear()

    def close(self):
        if self.bus:
            try:self.stop()
            except Exception:pass
            self.bus.close()
        self.bus=None
        self.seen.clear()
        self.targets.clear()
        self.previous=None

    def items(self,objects):
        radios={p:v[ADAPTER] for p,v in objects.items() if ADAPTER in v}
        for p,d in radios.items():
            on=bool(d.get("Powered"))
            yield (p,"enable" if not on else "disable",str(d.get("Alias") or "Bluetooth")),(
                "adapter",int(on),"bluetooth",-1)
        rows=[]
        for p,info in objects.items():
            d=info.get(DEVICE)
            if not d or d.get("Adapter") not in radios:continue
            on=radios[d["Adapter"]].get("Powered")
            saved=bool(d.get("Paired") or d.get("Bonded"))
            connected=bool(d.get("Connected"))
            if not saved and not connected:
                if not on or d.get("Blocked"):continue
                if d["Adapter"] in self.leases and "RSSI" in d:self.seen.add(p)
                if p not in self.seen:continue
            name=str(d.get("Alias") or d.get("Name") or "Bluetooth Device")
            level=int(info.get("org.bluez.Battery1",{}).get("Percentage",-1))
            verb="disconnect" if connected else "connect" if saved else "pair"
            if not on or d.get("Blocked"):verb="unavailable"
            rows.append(((p,verb,name),("saved" if saved or connected else "nearby",int(connected),
                                         ICONS.get(d.get("Icon"),"bluetooth"),level)))
        yield from sorted(rows,key=lambda r:(r[1][0]=="nearby",-r[1][1],r[0][2].casefold(),r[0][0]))[:96]

    def render(self,objects,message=""):
        rows=[("state",int(bool(self.leases)),message)]
        old={target:key for key,target in self.targets.items()}
        self.targets={}
        for target,(kind,on,icon,level) in self.items(objects):
            key=old.get(target) or secrets.token_hex(12)
            self.targets[key]=target
            rows.append((kind,key,target[2],on,icon,level,target[1]))
        return "".join("\t".join(map(clean,row))+"\n" for row in rows)

    @framed
    def handle(self,packet,stopped=lambda:False):
        if packet==b"leave" or stopped():
            self.close()
            return "hidden\n"
        if packet==b"timeout" and not self.leases:return
        command=packet.decode("ascii")
        objects={}
        try:
            if self.bus is None:self.bus=connection()
            objects=self.bus.snapshot()
            note=""
            if command in ("scan","status","stop"):
                self.stop()
                if command!="stop":self.seen.clear()
            elif command=="timeout":
                if time.monotonic()>=self.deadline:self.stop()
                elif any(not objects.get(p,{}).get(ADAPTER,{}).get("Discovering") for p in self.leases):
                    self.stop()
                    note="Discovery stopped. Try scanning again."
            else:
                target=self.targets.get(command)
                if not target or target not in dict(self.items(objects)) or target[1]=="unavailable" or stopped():
                    return self.render(objects,"Device changed. Check the list and try again.")
                path,verb,_=target
                self.stop()
                self.bus.call(path,verb)
                self.targets.pop(command,None)
                objects=self.bus.snapshot()
                if verb=="enable":command="scan"
            if command=="scan":
                for path,props in objects.items():
                    if props.get(ADAPTER,{}).get("Powered") and not stopped():
                        self.bus.call(path,"start")
                        self.leases.add(path)
                self.deadline=time.monotonic()+30
                if self.leases:objects=self.bus.snapshot()
            text=self.render(objects,note)
            if command=="timeout" and text==self.previous:return
            self.previous=text
            return text
        except Exception as error:
            name=getattr(error,"get_dbus_name",lambda:"")() or ""
            if name.endswith(("AccessDenied","NotAuthorized","NotPermitted")):
                note="Bluetooth access denied. Check your account permissions."
            elif name.endswith("NotReady"):note="Bluetooth isn’t ready. Check the radio and try again."
            elif command in self.targets and self.targets[command][1]=="pair":
                note="Pairing failed. Check pairing mode and the system pairing agent."
            elif command in self.targets:note="Couldn’t change the device. Check its power and try again."
            elif self.bus is None or name.endswith(("ServiceUnknown","NameHasNoOwner")):
                note="Bluetooth unavailable. Check the BlueZ service and Python D-Bus."
            else:note="Couldn’t scan. Check the adapter and try again."
            self.close()
            return self.render(objects,note)
