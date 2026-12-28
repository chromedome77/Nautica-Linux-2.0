from pathlib import Path
import os
import sys
import tempfile
import unittest

sys.path.insert(0,str(Path(__file__).resolve().parents[1]))
import naut
from host.media import media_service as m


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
        from unittest.mock import patch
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
        from unittest.mock import Mock
        p=m.Playback.__new__(m.Playback)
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
        from unittest.mock import Mock,patch
        streams=[dict(codec_type="audio"),dict(codec_type="video",disposition={"attached_pic":1})]
        def probe():
            return m.json.dumps(dict(streams=streams,format={"duration":7}))
        with patch.object(m,"track",return_value=4),patch.object(m.os,"close"),patch.object(m.subprocess,"check_output",side_effect=lambda *a,**kw:probe()):
            c=m.Controller()
            p=c.playing=Mock(pause=None,failed=False,workers=[Mock()],image=None,levels=[10,20],duration=7,offset=0)
            p.elapsed.return_value=0.0
            p.streams,_=m.probe(None,"track")
            self.assertEqual(c.process(b"",lambda:False),"playing\t0\t7000\t0\t10\t20\taudio\n")
            streams[-1]["disposition"]["attached_pic"]=0
            p.streams,_=m.probe(None,"track")
            self.assertEqual(c.process(b"",lambda:False),"playing\t0\t7000\t0\t10\t20\tvideo\n")
            p.pause=1
            self.assertTrue(c.process(b"",lambda:False).endswith("\tvideo\n"))
