"""One local PipeWire graph per Wine prefix. Only named PCM pipes cross into the host."""
from contextlib import contextmanager,ExitStack
import json
import os
from pathlib import Path
import subprocess
import tempfile
import threading
import time

from host.media.audio_devices import stream,HOST
from host.core.isolation import stop

CHANNELS=("sound","mic","system")


def graph(folder,channels):
    # No host runtime, bus, /dev/snd, card enumeration, or client module loading.
    modules=[]
    for source in channels:
        mode="sink" if source=="sound" else "source"
        label={"sound":"Speakers","mic":"Microphone","system":"System Audio"}[source]
        modules.append(f"""
            {{ name = libpipewire-module-pipe-tunnel args = {{
                 tunnel.mode = {mode}
                 pipe.filename = "/run/graph/{source}"
                 audio.format = S16LE
                 audio.rate = 48000
                 audio.channels = 2
                 audio.position = [ FL FR ]
                 stream.props = {{ node.name = pacific.{source} node.description = "{label}" }}
            }} }}
        """)
    config=folder/"config/pipewire"
    for file,settings in [
        ("pipewire","context.modules = ["+"".join(modules)+"""]
        context.exec = [
            { path = "/usr/bin/wireplumber" args = [ "-p" "policy" ] }
            { path = "/usr/bin/pipewire-pulse" }
        ]
        """),
        ("pipewire-pulse","pulse.properties = { pulse.allow-module-loading = false pulse.cmd.always-sink = false }")]:
        directory=config/(file+".conf.d")
        directory.mkdir(mode=0o700,parents=True)
        (directory/"80-pacific.conf").write_text(settings)
    command=["/usr/bin/bwrap","--unshare-all","--die-with-parent","--new-session","--cap-drop","ALL",
             "--ro-bind","/usr","/usr","--symlink","usr/lib","/lib","--symlink","usr/lib","/lib64",
             "--proc","/proc","--dev","/dev","--tmpfs","/tmp","--bind",str(folder),"/run/graph",
             "--setenv","HOME","/run/graph","--setenv","XDG_CONFIG_HOME","/run/graph/config",
             "--setenv","XDG_RUNTIME_DIR","/run/graph","--chdir","/run/graph","--"]
    return command


@contextmanager
def server(folder,channels,log=subprocess.DEVNULL):
    command=graph(folder,channels)
    proc=subprocess.Popen([*command,"pipewire"],stdin=subprocess.DEVNULL,stdout=log,stderr=log,env={"PATH":"/usr/bin"})
    try:
        for _ in range(150):
            if (folder/"pulse/native").is_socket():break
            if proc.poll() is not None:raise OSError("private audio unavailable")
            time.sleep(.02)
        else:raise TimeoutError
        yield folder/"pulse/native"
    finally:
        stop(proc)


def active(socket):
    data=subprocess.check_output(["/usr/bin/pactl","-f","json","list"],timeout=1,
         env={"PATH":"/usr/bin","PULSE_SERVER":"unix:"+str(socket)},stderr=subprocess.DEVNULL)
    doc=json.loads(data)
    return {item["name"].removeprefix("pacific.") for item in doc["sources"]+doc["sinks"]
            if item["state"]=="RUNNING" and item["name"].startswith("pacific.")}


def forward(socket,channels,load,stopping,env=HOST):
    players={}
    try:
        while not stopping.is_set():
            try:
                app=load()
                needed=active(socket).intersection(key for key in channels if getattr(app,key))
            except (OSError,ValueError,KeyError,subprocess.SubprocessError):
                needed=set()
            for key in list(players):
                if key not in needed or players[key].poll() is not None:
                    stop(players.pop(key))
            for key in needed-players.keys():
                try:
                    fd=os.open(socket.parent.parent/key,os.O_RDWR|os.O_NOFOLLOW)
                    try:
                        players[key]=stream(key,app.name,env=env,pipe=fd)
                    finally:
                        os.close(fd)
                except (OSError,ValueError,subprocess.SubprocessError):
                    continue
            stopping.wait(.4)
    finally:
        for player in players.values():stop(player)


@contextmanager
def sound_server(app,load):
    channels=[key for key in CHANNELS if getattr(app,key)]
    with ExitStack() as stack:
        if not channels:
            yield None
            return
        try:
            folder=Path(stack.enter_context(tempfile.TemporaryDirectory(prefix="win-audio-")))
            socket=stack.enter_context(server(folder,channels))
        except OSError:
            yield None
            return
        stopping=threading.Event()
        worker=threading.Thread(target=forward,args=(socket,channels,load,stopping),daemon=True)
        worker.start()
        try:
            yield socket
        finally:
            stopping.set()
            worker.join(9)
