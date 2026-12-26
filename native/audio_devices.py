"""Host audio endpoints and event-driven capture activity. The observer never opens a stream."""
import json
import os
import subprocess
import threading

SOURCES=("mic","system")
RUNTIME=f"/run/user/{os.getuid()}"
HOST={"PATH":"/usr/bin","XDG_RUNTIME_DIR":RUNTIME,"PULSE_SERVER":"unix:"+RUNTIME+"/pulse/native"}
PCM=["--format=s16le","--channels=2","--rate=48000","--latency-msec=60","--raw"]


def endpoint(source,env):
    def query(*args):
        return subprocess.check_output(["/usr/bin/pactl",*args],text=True,env=env,timeout=2,stderr=subprocess.DEVNULL).strip()
    if source not in SOURCES:
        raise ValueError
    name=query("get-default-source") if source=="mic" else query("get-default-sink")+".monitor"
    for device in json.loads(query("-f","json","list","sources")):
        monitor=device["name"].endswith(".monitor") or device.get("monitor_of_sink") not in (None,"n/a",4294967295)
        if name==device["name"] and monitor==(source=="system") and name and not name.startswith("-"):
            return name
    raise ValueError("unavailable input")


def stream(source,title,*,env=HOST,pipe=subprocess.PIPE):
    command=["/usr/bin/pacat","--client-name="+title,"--stream-name="+title,*PCM]
    if source=="sound":
        return subprocess.Popen([*command,"--playback"],env=env,stdin=pipe,stdout=subprocess.DEVNULL,stderr=subprocess.DEVNULL)
    device=endpoint(source,env)
    return subprocess.Popen([*command,"--record","--device="+device,"--property=node.dont-fallback=true",
                             "--property=node.dont-reconnect=true"],env=env,stdin=subprocess.DEVNULL,
                            stdout=pipe,stderr=subprocess.DEVNULL)


class Graph:
    def __init__(self):
        self.nodes={}
        self.links={}

    def update(self,changes):
        for change in changes:
            key,info=change["id"],change.get("info")
            if info is None:
                self.nodes.pop(key,None)
                self.links.pop(key,None)
            elif change.get("type","").endswith(":Node"):
                self.nodes.setdefault(key,{}).update(info.get("props") or {})
            elif change.get("type","").endswith(":Link"):
                self.links.setdefault(key,{}).update(info)
        active=set()
        for link in self.links.values():
            if link.get("state")!="active":
                continue
            src=self.nodes.get(link.get("output-node-id"),{})
            dst=self.nodes.get(link.get("input-node-id"),{})
            if dst.get("media.class")!="Stream/Input/Audio":
                continue
            name=dst.get("application.name") or dst.get("node.name") or "Unknown app"
            title="".join(ch for ch in str(name) if ch.isprintable())[:72] or "Unknown app"
            kind=src.get("media.class","")
            active.add((title,"System audio" if "Sink" in kind else "Microphone" if "Source" in kind else "Audio input"))
        return sorted(active)


class Monitor:
    def __init__(self,path):
        self.path=path
        self.stopping=threading.Event()
        self.child=None
        self.last=None
        self.worker=threading.Thread(target=self.watch,daemon=True)
        self.worker.start()

    def publish(self,rows=None):
        data="offline\n" if rows is None else "ready\n"+"".join(f"{app}\t{kind}\n" for app,kind in rows[:96])
        if self.last!=data:
            (self.path/"observed").write_text(data)
            os.replace(self.path/"observed",self.path/"listeners")
            self.last=data

    def watch(self):
        while not self.stopping.is_set():
            try:
                graph=Graph()
                with subprocess.Popen(["/usr/bin/pw-dump","-m","-N"],env=HOST,stdin=subprocess.DEVNULL,
                                      stdout=subprocess.PIPE,stderr=subprocess.DEVNULL,text=True,errors="replace") as proc:
                    self.child=proc
                    try:
                        packet=[]
                        if self.stopping.is_set():
                            return
                        for line in proc.stdout:
                            packet.append(line)
                            if line.rstrip()=="]":
                                self.publish(graph.update(json.loads("".join(packet))))
                                packet=[]
                    finally:
                        if proc.poll() is None:
                            proc.terminate()
                        self.child=None
            except (OSError,ValueError,KeyError,TypeError):
                pass
            if not self.stopping.is_set():
                self.publish()
                self.stopping.wait(8)

    def finish(self):
        self.stopping.set()
        child=self.child
        if child and child.poll() is None:
            child.terminate()
        self.worker.join(2)
