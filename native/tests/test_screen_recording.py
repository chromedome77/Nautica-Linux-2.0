import os, signal, sys, tempfile, unittest
from pathlib import Path
from unittest.mock import patch
sys.path.insert(0,str(Path(__file__).resolve().parents[1]))
import naut
from host.desktop.front_service import Controller
from host.media.screen_recorder import Recorder


class Recording(unittest.TestCase):
    def setUp(self):
        root=Path(self.enterContext(tempfile.TemporaryDirectory()))
        self.enterContext(patch.dict(os.environ,HOME=str(root),PACIFIC_NATIVE_SEAT="0"))
        self.desktop=root/".local/share/pacific-native/Desktop"
        self.desktop.mkdir(parents=True)
        self.spawn=self.enterContext(patch("host.media.screen_recorder.subprocess.Popen"))

    def test_window_and_links(self):
        self.assertIn("window",Controller().handle(b"record;",lambda:False))
        self.desktop.rmdir()
        self.desktop.symlink_to(self.desktop.parent)
        self.assertEqual(Recorder().start(),"failed")
        self.spawn.assert_not_called()

    def test_single_recorder_and_stop(self):
        recorder=Recorder()
        self.assertEqual(recorder.start(),"started")
        self.assertEqual(recorder.start(),"started")
        self.spawn.assert_called_once()
        os.write(self.spawn.call_args.kwargs["pass_fds"][0],b"movie")
        process=self.spawn.return_value
        process.poll.return_value=None
        process.returncode=0
        self.assertEqual(recorder.stop(),"saved")
        process.send_signal.assert_called_once_with(signal.SIGINT)
        self.assertEqual(next(self.desktop.iterdir()).read_bytes(),b"movie")
        self.assertIsNone(recorder.process)
