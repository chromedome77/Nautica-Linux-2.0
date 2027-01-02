from pathlib import Path
import re
import sys
import tempfile
import unittest
from unittest import mock
import wave

sys.path.insert(0,str(Path(__file__).resolve().parents[1]))
import naut
from host.media import sound_service as s
from generators import sounds


class Playing:
    ended = None
    def poll(self): return self.ended
    def terminate(self): self.ended = -15
    def wait(self, seconds=None): return self.ended


class Sound(unittest.TestCase):
    def heard(self, *packets):
        out = []
        c = s.Controller(lambda name, level: out.append((name, level)))
        for packet in packets:
            self.assertIsNone(c.handle(packet, lambda: False))
        return out

    def test_only_known_names_and_levels(self):
        self.assertEqual(self.heard(b"trash\t75;shutter\t100;"), [("trash",75),("shutter",100)])
        self.assertEqual(self.heard(b"../trash\t50;", b"/etc/passwd\t50;", b"trash.wav\t50;", b"trash\t0;", b"trash\t101;", b"trash\t-5;",
                                    b"trash\t1 --help;", b"trash", b"\xff\xfe\t9;", "trash\t\u0665;".encode(), b"timeout"), [])

    def test_repeats_and_crowds(self):
        self.assertEqual(self.heard(b"pebble\t50;pebble\t50;"), [("pebble",50)])
        made = []
        c = s.Controller(lambda *_: made.append(Playing()) or made[-1])
        c.handle(b"pebble\t9;trash\t9;done\t9;drop\t9;poof\t9;notice\t9;", lambda: False)
        self.assertEqual(len(made), s.TOGETHER)
        self.assertEqual(c.timeout(), 1)
        made[0].ended = 0
        c.handle(b"notice\t9;", lambda: False)
        self.assertEqual(len(made), s.TOGETHER+1)
        c.close()
        self.assertTrue(all(p.ended is not None for p in made))
        self.assertIsNone(c.timeout())

    def test_no_player_is_no_problem(self):
        c = s.Controller(mock.Mock(side_effect=FileNotFoundError))
        self.assertIsNone(c.handle(b"trash\t50;", lambda: False))

    def test_hidden_tests_are_silent(self):
        with mock.patch.dict("os.environ", {"PACIFIC_TEST":"1"}):
            self.assertIs(s.Controller().player, s.note)

    def test_names_agree(self):
        swift = next((Path(__file__).resolve().parents[1]/"Kit").rglob("Sounds.swift")).read_text()
        names = {n for line in re.findall(r"^    case ([a-z,]+)$", swift, re.M) for n in line.split(",")}
        self.assertEqual(names, s.NAMES)
        self.assertEqual(set(sounds.SOUNDS), s.NAMES)

    def test_files(self):
        with tempfile.TemporaryDirectory() as folder:
            sounds.main(Path(folder))
            for name in s.NAMES:
                with wave.open(folder+"/"+name+".wav") as w:
                    self.assertEqual((w.getframerate(), w.getnchannels(), w.getsampwidth()), (48000,2,2))
                    self.assertLess(w.getnframes(), 48000*1.5)
                    data = sounds.np.frombuffer(w.readframes(w.getnframes()), "<i2")
                    self.assertTrue(16000 < abs(data.astype(int)).max() < 27000, name)
                    self.assertLess(abs(int(data[-1])), 40)


if __name__ == "__main__":
    unittest.main()
