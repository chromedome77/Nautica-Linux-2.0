import time
import naut
from host.system.bluetooth_service import ADAPTER, DEVICE

class Sample:
    def __init__(self):
        self.radio={"Powered":True,"Alias":"Test Desktop"}
        self.objects={"radio":{ADAPTER:self.radio},
            "keyboard":{DEVICE:dict(Adapter="radio",Alias="Wireless Keyboard",Icon="input-keyboard",
                Paired=True,Connected=True),"org.bluez.Battery1":{"Percentage":82}},
            "mouse":{DEVICE:dict(Adapter="radio",Alias="Travel Mouse",Icon="input-mouse",Paired=True)}}
    def snapshot(self):
        if self.radio.get("Discovering") and time.monotonic()-self.start>1:
            self.objects.setdefault("audio",{DEVICE:dict(Adapter="radio",Alias="Studio Headphones",
                Icon="audio-headphones",RSSI=-54)})
        return self.objects
    def forget(self,adapter,path):
        assert self.objects[path][DEVICE]["Adapter"]==adapter
        del self.objects[path]
    def call(self,path,verb):
        if verb in ("start","stop"):
            self.start=time.monotonic()
            self.radio["Discovering"]=verb=="start"
        elif verb in ("enable","disable"):
            self.radio["Powered"]=verb=="enable"
        else:
            device=self.objects[path][DEVICE]
            if verb=="pair":device["Paired"]=True
            device["Connected"]=verb!="disconnect"
    def close(self):pass
