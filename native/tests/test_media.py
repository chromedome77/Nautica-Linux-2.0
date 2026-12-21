from pathlib import Path
import os
import sys
import tempfile
import unittest

sys.path.insert(0,str(Path(__file__).resolve().parents[1]))
import media_service as m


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
        for item in ("--unshare-user","--unshare-net","--unshare-pid","--disable-userns","--clearenv","-nostdin","pipe:0","pipe:1"):
            self.assertIn(item,args)
        self.assertEqual(args[args.index("-protocol_whitelist")+1],"pipe")
        self.assertNotIn("/run",args)
        self.assertNotIn(str(Path.home()),args)
        self.assertNotIn("--dev-bind",args)
