"""Measure Player request to a private PipeWire monitor. Never route to a physical sink."""
from pathlib import Path
import array,json,os,statistics,subprocess as sp,sys,tempfile,threading,time
from unittest.mock import patch

sys.path.insert(0,sys.argv[1])
import naut
from host.apps import windows_audio
from host.core.isolation import stop
from host.core.settings_channel import serve
from host.media import media_service as m

def monitor(env,folder,trials):
    play=m.Controller()
    play.open(folder)
    request,send=os.pipe()
    shutdown=threading.Event()
    service=threading.Thread(target=serve,args=(folder,request,shutdown,play))
    recorder=sp.Popen(["pacat","--record","--device=latency.monitor","--latency-msec=6","--raw",
                       "--format=s16le","--channels=2","--rate=48000"],env=env,stdout=sp.PIPE)
    edge=threading.Event()
    def listen():
        while data:=recorder.stdout.read1(4096):
            if max(array.array("h",data))>256:edge.set()
    capture=threading.Thread(target=listen)
    capture.start()
    service.start()
    try:
        time.sleep(.2)
        values={k:[] for k in ("play","resume","seek")}
        def measure(action,suffix=b""):
            edge.clear()
            start=time.perf_counter()
            os.write(send,action.encode()+suffix+b"\x1e")
            assert edge.wait(2),action
            values[action].append(round((time.perf_counter()-start)*1000,3))
        for i in range(trials):
            measure("play",b"\tMusic/Noise.mp3")
            time.sleep(.09)
            os.write(send,b"pause\x1e")
            time.sleep(.16)
            measure("resume")
            time.sleep(.09)
            os.write(send,b"volume\t0\x1e")
            time.sleep(.16)
            # Arm while muted. Change volume on the paused player and seek before resuming.
            os.write(send,b"pause\x1evolume\t80\x1e")
            time.sleep(.07)
            measure("seek",b"\t1200\x1eresume")
            time.sleep(.07)
            os.write(send,b"stop\x1e")
            time.sleep(.13)
        for action,v in values.items():
            print(action,len(v),"median / p90 ms",round(statistics.median(v),2),
                round(statistics.quantiles(v,n=10,method="inclusive")[8],2),v)
    finally:
        stop(recorder)
        capture.join()
        shutdown.set()
        os.write(send,b"quit")
        service.join()
        os.close(request)
        os.close(send)

with tempfile.TemporaryDirectory(dir="/tmp") as tmp:
    root=Path(tmp)
    cmd=windows_audio.graph(root,[])
    conf=root/"config/pipewire/pipewire.conf.d/80-pacific.conf"
    with conf.open("a") as f:
        f.write("""
context.objects = [
    { factory = adapter args = {
         factory.name = support.null-audio-sink
         node.name = latency
         media.class = Audio/Sink
         audio.position = [ FL FR ]
         audio.rate = 48000
    } }
]
""")
    env={"HOME":tmp,"PATH":"/usr/bin","XDG_RUNTIME_DIR":tmp,"PULSE_SERVER":"unix:"+tmp+"/pulse/native","PULSE_SINK":"latency"}
    music=root/".local/share/pacific-native/Music"
    music.mkdir(parents=True)
    sp.run(["ffmpeg","-v","error","-nostdin","-f","lavfi","-i","anoisesrc=r=44100:d=4:c=pink:a=0.4:s=172",
            "-ac","2","-c:a","libmp3lame","-q:a","3",music/"Noise.mp3"],check=True)
    server=sp.Popen([*cmd,"pipewire"],env={"PATH":"/usr/bin"},stdin=sp.DEVNULL,stdout=sp.DEVNULL,stderr=sp.DEVNULL)
    stream=m.audio_devices.stream
    try:
        for i in range(100):
            assert server.poll() is None
            if (root/"pulse/native").is_socket():
                sinks=json.loads(sp.check_output(["pactl","-f","json","list","sinks"],env=env,timeout=2))
                if [s["name"] for s in sinks]==["latency"]:break
            time.sleep(.04)
        else:raise RuntimeError("missing isolated sink")
        with patch.dict(os.environ,HOME=tmp,PACIFIC_TEST="0"),patch.object(m.audio_devices,"stream",lambda s,t:stream(s,t,env=env)):
            monitor(env,root,int(sys.argv[2]) if len(sys.argv)>2 else 10)
    finally:stop(server)
