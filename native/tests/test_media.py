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
        player.open(root)
        paused=player.playing=Mock(pause=1.,streams={"audio"})
        paused.name=name
        self.assertEqual(player.timeout(),.5)
        self.assertIsNone(player.handle(b"timeout"))
        paused.streams={"video"}
        paused.image=(1,b"poster")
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
        p.cancel=Mock()
        p.cancel.is_set.return_value=False
        p.cancel.wait.return_value=True
        source=Mock()
        source.stdout.read.return_value=b"a"*m.SIZE
        p.streams={"video"}
        c=m.Controller()
        c.playing=p
        self.assertEqual(c.timeout(),.03)
        p.pump(source,True,None)
        self.assertEqual(p.frames,1)
        self.assertEqual(p.image,(1,source.stdout.read.return_value))
        c.published=1
        self.assertIsNone(c.timeout())


    def test_attached_picture_is_audio_and_video_precedes_first_frame(self):
        streams=[dict(codec_type="audio"),dict(codec_type="video",disposition={"attached_pic":1})]
        def probe():
            return m.json.dumps(dict(streams=streams,format={"duration":7}))
        with patch.object(m,"track",return_value=4),patch.object(m.os,"close"),patch.object(m.subprocess,"check_output",side_effect=lambda *a,**kw:probe()):
            c=m.Controller()
            p=c.playing=Mock(pause=None,failed=False,workers=[Mock()],image=None,levels=[10,20],duration=7,offset=0)
            p.name="Music/Private.mp3"
            p.elapsed.return_value=0.0
            p.streams,_=m.probe(None,"track")
            self.assertEqual(c.process(b"",lambda:False),"playing\t0\t7000\t0\t10\t20\taudio\n")
            streams[-1]["disposition"]["attached_pic"]=0
            p.streams,_=m.probe(None,"track")
            self.assertEqual(c.process(b"",lambda:False),"playing\t0\t7000\t0\t10\t20\tvideo\n")
            p.pause=1
            self.assertTrue(c.process(b"",lambda:False).endswith("\tvideo\n"))
