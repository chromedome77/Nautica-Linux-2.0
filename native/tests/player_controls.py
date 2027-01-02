"""Use a disposable home, synthetic audio and an attached test pattern. No sound device."""
from pathlib import Path
from unittest.mock import patch
import os,subprocess,sys,tempfile,time
sys.path.insert(0,sys.argv[1])
import naut
from host.media import media_service as media

with tempfile.TemporaryDirectory() as temp,patch.dict(os.environ,HOME=temp,PACIFIC_TEST="1"):
    root=Path(temp)
    music=root/".local/share/pacific-native/Music"
    music.mkdir(parents=True)
    player=media.Controller()
    player.open(root)
    command=["ffmpeg","-v","error","-nostdin","-f","lavfi","-i","anoisesrc=d=12:r=48000:a=0.15"]
    subprocess.run(command+[music/"Noise.wav"],check=True)
    subprocess.run(command+["-f","lavfi","-i","testsrc2=s=384x216:r=1:d=0.1","-map","0:a","-map","1:v",
                            "-c:v","mjpeg","-disposition:v:0","attached_pic",music/"Study.mp3"],check=True)
    def expect(fragment):
        until=time.monotonic()+2
        while time.monotonic()<until:
            reply=player.handle(b"timeout") or ""
            if fragment in reply and (fragment!=",0\taudio" or "LR0,0" not in reply):return reply
            time.sleep(.01)
        raise AssertionError((fragment,reply))
    try:
        assert player.handle(b"mix\t101\t0\t0\t0")=="failed\n"
        assert player.handle(b"mix\t0\t0\t0\t-13")=="failed\n"
        assert player.handle(b"mix\t0\t0\t0\t0\x1eplay\tMusic/Study.mp3").endswith("\taudio\n")
        session=player.playing
        assert session.art is None and not (root/"cover").exists()
        player.handle(b"mix\t-100\t4\t-1\t3")
        assert player.playing is session
        row=expect(",0\taudio")
        assert "LR0,0" not in row
        player.handle(b"pause")
        player.handle(b"seek\t1200")
        assert player.playing.mixer.controls==(-100,4,-1,3)
        player.handle(b"cover")
        assert expect("\tcover\t").startswith("paused\t1200\t")
        assert (root/"cover").stat().st_size==media.SIZE
        assert player.handle(b"play\tMusic/Noise.wav").startswith("playing")
        assert not (root/"cover").exists()
        player.handle(b"cover")
        assert expect("noArt").startswith("playing")
        assert player.handle(b"stop")=="stopped\n"
    finally:
        player.close()
        player.finish()
print("Mixer, paused seek, on-demand cover art, no-cover fallback and cleanup passed.")
