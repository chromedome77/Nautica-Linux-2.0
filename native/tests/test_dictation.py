from pathlib import Path
import sys
import tempfile
import unittest
from unittest.mock import patch
import wave

sys.path.insert(0,str(Path(__file__).resolve().parents[1]))
import naut
from host.media import dictation,voice_engine,recorder_service,audio_devices

class Dictation(unittest.TestCase):
    def setUp(self):
        temp=tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.home=Path(temp.name)
        self.controller=recorder_service.Controller(None,self.home,True)
        self.addCleanup(self.controller.finish)
        self.voice=self.controller.voice

    def send(self,msg):
        return self.controller.handle(("voice "+msg+";").encode(),lambda:False).splitlines()[2].split("\t")

    def test_probe_never_records_and_no_implicit_grant(self):
        self.voice.simulation=False
        with patch.object(audio_devices,"stream") as stream:
            self.assertEqual(self.send("5 start")[2],"idle")
            self.assertEqual(self.send("5 probe")[2],"missing")
            self.assertEqual(self.send("5 start")[2],"missing")
            with patch.object(voice_engine,"ready",return_value=True):
                self.assertEqual(self.send("6 probe")[2],"ready")
                self.assertEqual(self.send("5 start")[2],"ready")
                self.assertEqual(self.send("6 cancel")[2],"idle")
                self.send("6 start")
            stream.assert_not_called()
        self.assertFalse(self.controller.allowed)

    def test_discard_silence_and_preserve_recorder(self):
        self.controller.clip=b"a"*192
        with wave.open(str(self.home/"DictationTest.wav"),"wb") as f:
            f.setparams((1,2,16000,0,"NONE",""))
            f.writeframes(bytes(32000))
        with patch.object(voice_engine,"ready",return_value=True):
            self.send("7 probe")
            self.assertEqual(self.send("7 start")[2],"listening")
            self.assertEqual(self.send("3 cancel")[2],"listening")
            self.assertEqual(self.send("7 cancel")[2],"idle")
            self.assertFalse(self.voice.data)
            self.send("8 probe")
            self.send("8 start")
            self.voice.until=0
            self.assertEqual(self.send("8 finish")[2],"error")
            self.assertFalse(self.voice.data)
        self.assertEqual(self.controller.clip,b"a"*192)
        self.assertFalse(self.controller.settings.exists())

    def test_tagged_reply_and_control_characters(self):
        self.assertEqual(dictation.clean("show\nprojects\t\x1b files\u202e"),"show projects files")
        with self.assertRaises(ValueError):dictation.clean("a"*1800)
        self.voice.serial="14"
        self.voice.end("draft","review this")
        self.assertEqual(self.send("14 cancel")[4],"")
        self.assertFalse(self.voice.data)

    def test_refuse_corrupt_model_before_execution(self):
        for name in voice_engine.DIGESTS:(self.home/name).write_bytes(b"changed")
        with patch("subprocess.run") as run:
            with self.assertRaises(ValueError):voice_engine.decode(self.home)
            run.assert_not_called()
