from pathlib import Path
import os
import sys
import tempfile
import unittest

sys.path.insert(0,str(Path(__file__).resolve().parents[1]))
import naut
from host.media import media_service as m
from host.files import variants_service as variants
from unittest.mock import Mock, patch


class Audio(unittest.TestCase):
    def test_path_scope(self):
        with tempfile.TemporaryDirectory() as folder:
            root=Path(folder)
            music=root/".local/share/pacific-native/Music"
            music.mkdir(parents=True)
            track=music/"One.wav"
            track.write_bytes(b"test")
            (music/"Link.mp3").symlink_to(track)
            os.mkfifo(music/"fifo.wav")
            for name in ("../One.wav","/etc/passwd",".hidden.wav","Link.mp3","fifo.wav","a\nb.wav","One.txt"):
                with self.assertRaises((OSError,ValueError)):
                    m.track(root,name)
            handle=m.track(root,track.name)
            self.assertEqual(os.read(handle,4),b"test")
            os.close(handle)
            os.link(track,music/"copy.wav")
            with self.assertRaises(ValueError):
                m.track(root,"One.wav")

    def test_shared_media_follows_finder_access(self):
        root=Path(self.enterContext(tempfile.TemporaryDirectory()))
        controller=variants.Controller(root,there=True)
        self.addCleanup(controller.finish)
        controller.open(root)
        for folder in ("Music","Videos","Documents"):
            (root/folder).mkdir()
        song=root/"Music/One song.mp3"
        song.write_bytes(b"shared")
        local=root/".local/share/pacific-native/Music"
        local.mkdir(parents=True)
        (local/song.name).write_bytes(b"private")
        name="Pacific-Hybrid/Music/"+song.name
        self.assertRaises(variants.Problem,m.track,root,name,controller)
        controller.allow("read")
        for key,expected in ((name,b"shared"),("Music/"+song.name,b"private")):
            with os.fdopen(m.track(root,key,controller),"rb") as f:
                self.assertEqual(f.read(),expected)
        (root/"Videos/Movie.mp4").write_bytes(b"movie")
        with os.fdopen(m.track(root,"Pacific-Hybrid/Videos/Movie.mp4",controller),"rb") as f:
            self.assertEqual(f.read(),b"movie")
        (root/"Music/Link.mp3").symlink_to(song)
        (root/"Documents/Other.mp3").write_bytes(b"other")
        for key in ("Music/Link.mp3","Music/../Documents/Other.mp3","Music/.private.mp3","Documents/Other.mp3",
                    "/Music/One song.mp3","One song.mp3","Music/One song.mp3\n"):
            with self.assertRaises((ValueError,OSError,variants.Problem)):
                m.track(root,"Pacific-Hybrid/"+key,controller)
        os.link(song,root/"Music/Copy.mp3")
        self.assertRaises(variants.Problem,m.track,root,name,controller)
        player=m.Controller(controller)
        self.addCleanup(player.finish)
        player.open(root)
        paused=player.playing=Mock(pause=1.,streams={"audio"})
        paused.name=name
        self.assertEqual(player.timeout(),.5)
        self.assertIsNone(player.handle(b"timeout"))
        paused.streams={"video"}
        (root/"video1").write_bytes(b"poster")
        paused.image=(1,True)
        paused.failed=False
        paused.workers=[Mock()]
        paused.offset=10
        paused.duration=20
        paused.levels=[]
        paused.elapsed.return_value=0
        self.assertEqual(player.timeout(),.03)
        self.assertEqual(player.handle(b"timeout"),"paused\t10000\t20000\t1\tvideo\n")
        self.assertEqual((root/"video1").read_bytes(),b"poster")
        self.assertEqual(player.timeout(),.5)
        controller.allow("off")
        self.assertEqual(player.handle(b"timeout"),"failed\n")
        paused.close.assert_called_once()
        self.assertFalse((root/"video1").exists())
        self.assertIsNone(player.playing)
        self.assertEqual(player.handle(b"play\t"+name.encode()),"failed\n")

    def test_decoder_scope(self):
        args=m.decoder()
        for item in ("--unshare-user","--unshare-net","--unshare-pid","--disable-userns","--clearenv","-fd","0"):
            self.assertIn(item,args)
        self.assertEqual(args[args.index("-protocol_whitelist")+1],"fd")
        self.assertNotIn("/run",args)
        self.assertNotIn(str(Path.home()),args)
        self.assertNotIn("--dev-bind",args)

    def test_mp3_unresponsive_or_invalid_worker_is_reaped_before_fallback(self):
        with tempfile.TemporaryFile() as track,patch.object(m,"MP3",Path(__file__)), \
             patch.object(m.subprocess,"Popen") as launch,patch.object(m,"stop") as stop:
            for reply in (None,b"",m.struct.pack("<qqq",100,50,6),m.struct.pack("<qqq",1,2,1)):
                reader,writer=os.pipe()
                proc=Mock(stdout=os.fdopen(reader,"rb"))
                launch.return_value=proc
                if reply is not None:os.write(writer,reply)
                os.close(writer)
                track.seek(0)
                ready=[reader] if reply is not None else []
                with patch.object(m.select,"select",return_value=(ready,[],[])):
                    self.assertIsNone(m.mp3(track.fileno(),0))
                self.assertTrue(proc.stdout.closed)
                stop.assert_called_with(proc)
                cmd=launch.call_args.args[0]
                self.assertIn("--unshare-net",cmd)
                self.assertNotIn("--dev-bind",cmd)
                self.assertIn("--disable-userns",cmd)

    def test_selected_library_and_audio_levels(self):
        with tempfile.TemporaryDirectory() as folder:
            root=Path(folder)
            videos=root/".local/share/pacific-native/Videos"
            videos.mkdir(parents=True)
            (videos/"Movie.mp4").write_bytes(b"test")
            fd=m.track(root,"Videos/Movie.mp4")
            os.close(fd)
            for name in ("Videos/../Movie.mp4","Videos/nested/Movie.mp4","Documents/Movie.mp4"):
                self.assertRaises(ValueError,m.track,root,name)
        pcm=m.array.array('h',[32700,-32700]*960).tobytes()
        self.assertEqual(m.samples(pcm,100)[1],[100]*48)
        self.assertEqual(m.samples(pcm,0)[0],bytes(len(pcm)))
        self.assertEqual(max(m.samples(pcm,50)[1]),50)

    def test_import_scope_and_no_overwrite(self):
        from host.media import media_import as imports
        self.assertEqual(imports.source("https://youtu.be/abcdefghijk?t=5")[0],"https://www.youtube.com/watch?v=abcdefghijk")
        for uri in ("file:///etc/passwd","https://localhost/test","https://youtu.be.evil/abcdefghijk","https://youtube.com/playlist?list=abc","https://user@vimeo.com/123"):
            self.assertRaises(ValueError,imports.source,uri)
        with tempfile.TemporaryDirectory() as folder,patch.dict(os.environ,HOME=folder):
            music=Path(folder)/".local/share/pacific-native/Music"
            music.mkdir(parents=True)
            file=Path(folder)/"data"
            file.write_bytes(b"demo")
            imports.save(file,"Music","Demo.m4a")
            self.assertRaises(FileExistsError,imports.save,file,"Music","Demo.m4a")
            self.assertEqual((music/"Demo.m4a").read_bytes(),b"demo")

class PlaybackLayout(unittest.TestCase):
    def test_paused_seek_publishes_one_frame_then_sleeps(self):
        p=m.Playback.__new__(m.Playback)
        p.name="Videos/Private.mp4"
        p.pause=p.start=1.
        p.image=None
        p.frames=0
        p.hardware=None
        p.folder=None
        p.cancel=m.threading.Event()
        p.clock=m.threading.Condition()
        p.ready=os.eventfd(0)
        self.addCleanup(os.close,p.ready)
        p.clock.wait=Mock(side_effect=p.cancel.set)
        source=Mock()
        source.stdout.read.return_value=b"a"*m.SIZE
        p.streams={"video"}
        c=m.Controller()
        c.playing=p
        self.assertEqual(c.timeout(),.03)
        p.pump(source,True,None)
        p.clock.wait.assert_called_once_with()
        self.assertEqual(os.eventfd_read(p.ready),1)
        self.assertEqual(p.frames,1)
        self.assertEqual(p.image,(1,source.stdout.read.return_value))
        c.published=1
        self.assertIsNone(c.timeout())


    def test_attached_picture_is_audio_and_video_precedes_first_frame(self):
        streams=[dict(codec_type="audio"),dict(codec_type="video",disposition={"attached_pic":1})]
        def probe():
            return m.json.dumps(dict(streams=streams,format={"duration":7}))
        with patch.object(m.subprocess,"check_output",side_effect=lambda *a,**kw:probe()):
            c=m.Controller()
            p=c.playing=Mock(pause=None,failed=False,workers=[Mock()],image=None,levels=[10,20],duration=7,offset=0)
            p.name="Music/Private.mp3"
            p.elapsed.return_value=0.0
            p.streams,_,_=m.probe(4)
            self.assertEqual(c.process(b"",lambda:False),"playing\t0\t7000\t0\t10\t20\taudio\n")
            streams[-1]["disposition"]["attached_pic"]=0
            p.streams,_,_=m.probe(4)
            self.assertEqual(c.process(b"",lambda:False),"playing\t0\t7000\t0\t10\t20\tvideo\n")
            p.pause=1
            self.assertTrue(c.process(b"",lambda:False).endswith("\tvideo\n"))


class Output(unittest.TestCase):
    def test_default_stereo_is_exact_and_missing_profile_preserves_playback(self):
        pcm=m.array.array('h',[32767,-32768,0,1]*480).tobytes()
        self.assertEqual(m.samples(pcm,100)[0],pcm)
        player=m.Controller()
        self.assertIsNone(player.room)
        track=player.playing=Mock(pause=3,failed=False,workers=[Mock()],levels=[],image=None,original_channels=2,
                                  offset=1,duration=42,streams={"audio"},spatial=None)
        track.name="Music/Tone.wav"
        track.elapsed.return_value=2
        with patch.object(m,"headphones",return_value=None):
            self.assertEqual(player.handle(b"output\thall"),"stereoOnly\n")
            self.assertIsNone(track.spatial)
            self.assertIsNone(player.room)
        with patch.object(m,"headphones",return_value=object()):
            self.assertTrue(player.handle(b"output\thall").startswith("paused\t3000\t"))
            self.assertIsNotNone(track.spatial)
            self.assertTrue(player.handle(b"output\tstereo").startswith("paused\t3000\t"))
            self.assertIsNone(track.spatial)
        track.close.assert_not_called()
        self.assertEqual(player.handle(b"output\t../hall"),"failed\n")
        self.assertIsNone(player.room)
        with patch.object(m,"headphones",return_value=None):
            player.handle(b"output\thall")
            self.assertEqual([player.handle(b"timeout"),player.handle(b"timeout")],["stereoOnly\n",None])

    def test_parallel_music_open_is_scoped_and_failed_probe_stops_decoder(self):
        home=Path(self.enterContext(tempfile.TemporaryDirectory()))
        music=home/".local/share/pacific-native/Music"
        music.mkdir(parents=True)
        song=music/"One.flac"
        song.write_bytes(b"audio")
        source=Mock()
        def decoder(*args,stdin,**kw):
            self.assertEqual(stdin.read(),b"audio")
            song.rename(music/"Renamed.flac")
            song.write_bytes(b"other")
            return source
        def reject(fd):
            self.assertEqual(os.read(fd,5),b"audio")
            raise ValueError
        with patch.object(m.subprocess,"Popen",side_effect=decoder),patch.object(m,"probe",side_effect=reject),patch.object(m,"stop") as stop:
            self.assertRaises(ValueError,m.Playback,home,"One.flac",100)
            stop.assert_called_once_with(source)
            source.stdout.close.assert_called_once()

    def test_every_room_keeps_the_balance_of_stereo_and_differs_from_the_others(self):
        # The raw head measurement was 16 dB louder at 2-4 kHz than below 1 kHz and sounded like a tin.
        from host.media import spatial_audio as s
        np=s.np
        f=np.fft.rfftfreq(1<<18,1/48000)
        tails=[]
        for room in s.rooms():
            k=np.fft.irfft(s.matrix(room,2),s.FFT)[...,:s.BLOCK].reshape(2,2,-1)
            for vector in ([1,1],[1,-1]):
                power=(abs(np.fft.rfft(np.tensordot(vector,k,1),1<<18))**2).mean(0)
                bands=[10*np.log10(power[(f>=c/1.42)&(f<c*1.42)].mean()) for c in (125,250,500,1000,2000,4000,8000,12000)]
                self.assertLess(max(bands)-min(bands),4,(room,vector,bands))
                self.assertLess(abs(np.mean(bands)),1.5,room)
            energy=np.cumsum((k**2).sum((0,1))[::-1])[::-1]
            tails.append(np.argmax(energy<energy[0]*1e-4)/48000)
        self.assertEqual(tails,sorted(tails[:4])+tails[4:])
        self.assertGreater(tails[-1],tails[-2]);self.assertGreater(tails[-2],tails[4])
        # The rear pair carries a real share of what differs between both channels.
        side=s.matrix("direct",6)
        self.assertGreater(float((abs(side[4])**2).sum()),.5*float((abs(side[0])**2).sum()))

    def test_change_of_room_crosses_without_a_step(self):
        old,new=(m.array.array("h",[v]*960).tobytes() for v in (8000,-8000))
        out=m.array.array("h",m.blend(old,new))
        self.assertLess(max(abs(a-b) for a,b in zip([8000]+out[::2].tolist(),out[::2])),70)
        self.assertEqual(out[-1],-8000)
        self.assertEqual(out[::2],out[1::2])

    def test_surround_separates_front_back_and_ears_and_handles_partial_blocks(self):
        from host.media import spatial_audio as s
        np=s.np
        def impulse(channels,index):
            v=np.zeros((960,channels),dtype="<i2")
            v[0,index]=24000
            out=s.Headphones().render(v.tobytes(),channels)
            self.assertEqual(len(out),3840)
            return np.frombuffer(out,dtype="<i2").reshape(-1,2).astype(float)
        for pair in [impulse(2,0),impulse(6,0),impulse(6,4)]:
            left,right=pair.T
            self.assertGreater(np.linalg.norm(left),np.linalg.norm(right)*1.5)
            self.assertGreater(np.linalg.norm(right),0)
            self.assertLess(abs(left).argmax(),abs(right).argmax())
        for channels,index in [(2,1),(6,1),(6,5)]:
            left,right=impulse(channels,index).T
            self.assertGreater(np.linalg.norm(right),np.linalg.norm(left)*1.5)
        self.assertFalse(np.array_equal(impulse(6,0),impulse(6,4)))
        for i in (2,3):
            left,right=impulse(6,i).T
            self.assertTrue(left.any())
            np.testing.assert_array_equal(left,right)
        # Splitting across the rear delay and the convolution must not reset either.
        src=np.random.default_rng(1).integers(-16000,16000,(960,2),dtype="<i2").tobytes()
        r=s.Headphones()
        pieces=b"".join(r.render(src[a:b],2) for a,b in [(0,16),(16,2172),(2172,len(src))])
        reference=s.Headphones().render(src,2)
        np.testing.assert_allclose(np.frombuffer(reference,dtype="<i2"),np.frombuffer(pieces,dtype="<i2"),atol=1)
        self.assertEqual(s.Headphones().render(bytes(3840),2),bytes(3840))
        # Convolution in parts equals the whole one, however the stream is cut.
        kernel=np.fft.irfft(s.matrix("club",2),s.FFT)[...,:s.BLOCK].reshape(2,2,-1)
        x=np.random.default_rng(2).integers(-2500,2500,(20000,2),dtype="<i2")
        whole=np.fft.irfft((np.fft.rfft(x.T.astype(float),1<<17)[:,None]*np.fft.rfft(kernel,1<<17)).sum(0),1<<17)[:,:20000]*.8
        r=s.Headphones("club")
        cut=[0,1,480,1300,2260,*range(2700,20000,700),20000]
        got=np.frombuffer(b"".join(r.render(x[a:b].tobytes(),2) for a,b in zip(cut,cut[1:])),dtype="<i2").reshape(-1,2).T
        self.assertLess(abs(got-whole).max(),1.01)
        # Loud material is turned down, not wrapped around or left silent.
        loud=np.full((480,2),32767,dtype="<i2")*np.where(np.arange(480)//40%2,1,-1)[:,None].astype("<i2")
        r=s.Headphones("hall")
        out=np.frombuffer(b"".join(r.render(loud.tobytes(),2) for _ in range(40)),dtype="<i2")
        self.assertLess(r.gain,1)
        self.assertGreater(abs(out[-960:].astype(int)).max(),20000)
        r.render(bytes(1920),2)
        self.assertRaises(ValueError,r.render,bytes(3844),2)
        self.assertRaises(ValueError,r.render,b"\0",6)
