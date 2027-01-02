"""Run with a Native source or installed directory. Exercise the actual isolated decoder without a device."""
import os
from pathlib import Path
import sys,tempfile,time,wave
from unittest.mock import patch
import numpy as np
sys.path.insert(0,sys.argv[1])
import naut
from host.media import media_service as media

with tempfile.TemporaryDirectory() as temp,patch.dict(os.environ,HOME=temp,PACIFIC_TEST="1"):
    home=Path(temp)
    music=home/".local/share/pacific-native/Music"
    music.mkdir(parents=True)
    def fixture(channels,channel):
        raw=np.zeros((media.AUDIO_FRAMES,channels),dtype="<i2")
        raw[0,channel]=16000
        with wave.open(str(music/"Test.wav"),"wb") as f:
            f.setparams((channels,2,48000,0,"NONE","NONE"))
            f.writeframes(raw.tobytes()*200)
        return raw

    frames=[]
    def collect(data,level):
        frames.append(np.frombuffer(data,dtype="<i2").reshape(-1,2).astype(float))
        return samples(data,level)
    def first():
        stop=time.monotonic()+2
        while not frames and time.monotonic()<stop:time.sleep(.002)
        assert frames and not player.playing.failed
        return frames[0]

    samples=media.samples
    player=media.Controller()
    player.open(home)
    with patch.object(media,"samples",side_effect=collect):
        try:
            stereo=fixture(2,0)
            assert player.handle(b"volume\t100\x1eplay\tMusic/Test.wav").startswith("playing")
            np.testing.assert_array_equal(first(),stereo)
            session=player.playing
            assert player.handle(b"output\tliving").startswith("playing")
            assert session is player.playing and session.spatial
            assert player.handle(b"output\tcathedral").startswith("playing")
            assert session is player.playing and session.spatial.room=="cathedral"
            frames.clear()
            assert first()[:,1].any()
            assert player.handle(b"output\tstereo").startswith("playing")
            assert session is player.playing and session.spatial is None
            time.sleep(.04)
            frames.clear()
            np.testing.assert_array_equal(first(),stereo)
            player.handle(b"stop")
            assert all(p.poll() is not None for p in session.children)
            assert player.handle(b"output\tliving") is None
            fixture(6,5)
            frames.clear()
            assert player.handle(b"play\tMusic/Test.wav").startswith("playing")
            left,right=np.linalg.norm(first(),axis=0)
            assert player.playing.channels==6 and right>left>0
            player.handle(b"pause")
            assert player.handle(b"seek\t1200").startswith("paused\t1200\t")
            assert player.playing.channels==6
            assert player.handle(b"output\tstereo").startswith("paused\t1200\t")
            assert player.playing.channels==2
            assert player.handle(b"resume").startswith("playing")
            assert player.handle(b"stop")=="stopped\n"
            (music/"Test.wav").write_bytes(b"invalid")
            assert player.handle(b"play\tMusic/Test.wav")=="failed\n"
            assert player.playing is None
        finally:player.close()
print("Exact stereo, live 3D switching, 5.1 rear right, paused switching, seek, cleanup and damaged input passed.")
