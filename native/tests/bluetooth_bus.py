"""python3 -IB native/tests/bluetooth_bus.py · private D-Bus, no physical adapter."""
from pathlib import Path
import os,subprocess,sys
import dbus,dbus.service
from dbus.mainloop.glib import DBusGMainLoop
from gi.repository import GLib
sys.path.insert(0,str(Path(__file__).resolve().parents[1]))
import naut
from host.system.bluetooth_service import ADAPTER,DEVICE,BlueZ,Controller

if len(sys.argv)==1:
    sys.exit(subprocess.call(["dbus-run-session","--",sys.executable,"-IB",__file__,"test"],
                             env={"PATH":"/usr/bin","LANG":"C.UTF-8"}))

class Fixture(dbus.service.Object):
    SUPPORTS_MULTIPLE_OBJECT_PATHS=True
    owner=""
    saved=True
    @dbus.service.method("org.freedesktop.DBus.ObjectManager",out_signature="a{oa{sa{sv}}}")
    def GetManagedObjects(self):
        rows={"/radio":{ADAPTER:dict(Alias="Radio",Powered=True,Discovering=bool(self.owner))},
              "/radio/key":{DEVICE:dict(Adapter=dbus.ObjectPath("/radio"),Alias="Keyboard",Paired=True,Connected=True)},
              "/radio/old":{DEVICE:dict(Adapter=dbus.ObjectPath("/radio"),Alias="Out of range")}}
        if not self.saved:del rows["/radio/key"]
        if self.owner:
            rows["/radio/new"]={DEVICE:dict(Adapter=dbus.ObjectPath("/radio"),Alias="Headset",RSSI=dbus.Int16(-41))}
        return rows

    @dbus.service.method(ADAPTER,in_signature="o",out_signature="")
    def RemoveDevice(self,path):
        assert not self.owner and self.saved and path=="/radio/key"
        self.saved=False

    @dbus.service.method(ADAPTER,sender_keyword="sender")
    def StartDiscovery(self,sender=None):
        assert not self.owner
        self.owner=sender

    @dbus.service.method(ADAPTER,sender_keyword="sender")
    def StopDiscovery(self,sender=None):
        assert sender==self.owner
        self.owner=""

if sys.argv[1]=="server":
    DBusGMainLoop(set_as_default=True)
    name=dbus.service.BusName("org.bluez",dbus.SessionBus())
    fixture=Fixture(name,"/")
    fixture.add_to_connection(name.get_bus(),"/radio")
    print("ready",flush=True)
    GLib.MainLoop().run()
else:
    server=subprocess.Popen([sys.executable,"-IB",__file__,"server"],stdout=subprocess.PIPE)
    try:
        assert server.stdout.readline()==b"ready\n"
        # Always bind both private clients to the new test bus.
        dbus.SystemBus=dbus.SessionBus
        observer=BlueZ()
        def active():return bool(observer.snapshot()["/radio"][ADAPTER]["Discovering"])
        c=Controller()
        c.bus=BlueZ()
        def send(command):return c.handle(command,lambda:False)
        assert "Keyboard" in send(b"status") and not active()
        reply=send(b"scan")
        assert active() and "Headset" in reply and "Out of range" not in reply and "/radio" not in reply,reply
        assert send(b"timeout") is None
        send(b"stop")
        assert not active()
        send(b"scan")
        assert active()
        key=next(row.split("\t")[1] for row in reply.splitlines() if "Keyboard" in row)
        assert "Keyboard" not in send(b"forget:"+key.encode()) and "/radio/key" not in observer.snapshot()
        assert not active()
        send(b"scan")
        send(b"leave")
        assert not active()
        observer.close()
        print("BlueZ D-Bus discovery, saved and nearby results, stop, rescan and pane exit passed.")
    finally:
        server.terminate();server.wait(3)
