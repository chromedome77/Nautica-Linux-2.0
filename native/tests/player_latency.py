"""python3 -IB tests/player_latency.py /usr/lib/pacific-native [trials]. No audio device."""
from pathlib import Path
import os,statistics,subprocess,sys,tempfile,threading,time
from unittest.mock import patch
import numpy as np

sys.path.insert(0,sys.argv[1])
import naut
from host.media import media_service as m

trials=int(sys.argv[2]) if len(sys.argv)>2 else 5
native=hasattr(m,"MP3")
with tempfile.TemporaryDirectory() as tmp,patch.dict(os.environ,HOME=tmp,PACIFIC_TEST="1"):
    root=Path(tmp)
    music=root/".local/share/pacific-native/Music"
    music.mkdir(parents=True)
    def encode(name,source,*args):
        subprocess.run(["ffmpeg","-v","error","-nostdin","-f","lavfi","-i",source,*args,music/name],check=True)

    clips=["CBR.mp3","VBR.mp3","Mono.mp3","NoIndex.mp3"]
    for name,rate,channels,opts in zip(clips,[48000,44100,22050,44100],[2,2,1,2],
        [["-b:a","192k"],["-q:a","4"],["-q:a","3"],["-q:a","4","-write_xing","0"]]):
        encode(name,f"anoisesrc=r={rate}:d=3:c=pink:a=0.1:s=750","-ac",str(channels),"-c:a","libmp3lame",*opts)
    samples=m.samples
    arrived=threading.Event()
    excluded=()
    def report(block,level):
        result=samples(block,level)
        if threading.current_thread() not in excluded:arrived.set()
        return result
    player=m.Controller()
    player.open(root)
    stats={action:[] for action in ("play","seek","resume")}
    def timed(action,arg=""):
        global excluded
        excluded=tuple(player.playing.workers) if action=="seek" else ()
        arrived.clear()
        start=time.perf_counter()
        state=player.handle((action+arg).encode())
        assert state.startswith("playing"),state
        assert arrived.wait(2) and not player.playing.failed
        stats[action].append((time.perf_counter()-start)*1000)

    with patch.object(m,"samples",report):
        try:
            for i in range(trials):
                for name in clips:
                    timed("play","\tMusic/"+name)
                    if native:
                        assert player.playing.fast and abs(player.playing.duration-3)<.08,name
                    old=player.playing
                    # Pause first so the old worker cannot satisfy the next block notification.
                    assert player.handle(b"pause").startswith("paused")
                    time.sleep(.035)
                    timed("resume")
                    time.sleep(.003)
                    timed("seek","\t1200")
                    assert all(child.poll() is not None for child in old.children)
                    assert player.handle(b"pause").startswith("paused")
                    assert player.handle(b"seek\t1500").startswith("paused\t1500\t")
                    arrived.clear()
                    assert not arrived.wait(.025)
                    player.handle(b"stop")
            for action,values in stats.items():
                print(action,len(values),"median and p90 ms",round(statistics.median(values),3),
                      round(statistics.quantiles(values,n=10,method="inclusive")[8],3))
            encode("Change.wav","anullsrc=d=2")
            with patch.object(m,"probe",wraps=m.probe) as probe:
                assert player.handle(b"play\tMusic/Change.wav").startswith("playing")
                assert player.handle(b"seek\t800").startswith("playing")
                if native:assert probe.call_count==1
                encode("New.wav","anullsrc=d=1")
                (music/"New.wav").replace(music/"Change.wav")
                assert player.handle(b"seek\t500").startswith("playing")
                assert player.playing.duration==1
                if native:assert probe.call_count==2
                player.handle(b"stop")
            (music/"Broken.mp3").write_bytes(b"invalid")
            assert player.handle(b"play\tMusic/Broken.mp3")=="failed\n"
            encode("Renamed.mp3","anullsrc=d=1","-f","wav")
            assert player.handle(b"play\tMusic/Renamed.mp3").startswith("playing")
            if native:assert not player.playing.fast
            player.handle(b"stop")
        finally:player.close()
    if native:
        assert m.pcm_kernel()
        def decode(name,ms):
            with (music/name).open("rb") as f:
                data=subprocess.check_output([m.MP3,str(ms)],stdin=f,timeout=3)
            return np.frombuffer(data,dtype="<i2",offset=24).reshape(-1,2).astype(float)
        for name in clips:
            full=decode(name,0)
            assert abs(len(full)-144000)<3840 and full.any()
            for ms in (1,850,1473,2923):
                tail=decode(name,ms)
                expected=full[ms*48:]
                assert abs(len(expected)-len(tail))<=1
                n=min(len(expected),len(tail))
                np.testing.assert_allclose(tail[:n],expected[:n],atol=2)
            if name=="Mono.mp3":
                ref=np.frombuffer(subprocess.check_output(["ffmpeg","-v","error","-i",music/name,
                    "-ar","48000","-ch_layout","stereo","-f","s16le","pipe:1"]),dtype="<i2").astype(float)
                assert abs(np.std(full)/np.std(ref)-1)<.03
                np.testing.assert_array_equal(full[:,0],full[:,1])
        encode("Silent.mp3","anullsrc=r=44100:d=0.071")
        assert not decode("Silent.mp3",0).any()
        with patch.object(m,"MP3",root/"missing"):
            try:
                assert player.handle(b"play\tMusic/CBR.mp3").startswith("playing")
                assert not player.playing.fast
            finally:player.close()
    print("Playback transport and fallback passed. Native MP3 and PCM checked:",native)
