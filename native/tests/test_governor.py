import json
import os
from pathlib import Path
import signal
import sys
import tempfile
import threading
import time
import unittest
from unittest.mock import patch

sys.path.insert(0,str(Path(__file__).resolve().parents[1]))
import naut
from host.ai import assistant_service
from host.core import scheduling
from host.system import governor
from host.desktop import monitor_window


def gpu(free,size=16384):
    return ["GPU",0,(size-free)<<20,size<<20]+[0]*7


class Governor(unittest.TestCase):
    def test_headroom(self):
        for card in (None,gpu(0,0),gpu(1,0),gpu(-1)):
            self.assertIsNone(governor.pressure(card))
        for remaining,level in ((2049,0),(2048,1),(1025,1),(1024,2),(0,2)):
            self.assertEqual(governor.pressure(gpu(remaining)),level)
        self.assertEqual(governor.pressure(gpu(1025,4096)),0)
        self.assertEqual(governor.pressure(gpu(512,4096)),2)

    def test_release_only_the_requested_model(self):
        request=dict(keep_alive="3m",model="A")
        with patch.object(assistant_service,"HTTPConnection") as http:
            conn=http.return_value
            conn.getresponse.return_value.status=200
            conn.getresponse.return_value.read.return_value=b"{}"
            for card,expected in ((None,"3m"),(gpu(8000),"3m"),(gpu(1200),0),(gpu(50),0)):
                with patch.object(governor.gpu,"exchange",return_value=governor.retention(1,card,{})==0):
                    assistant_service.api(request)
                conn.request.assert_called_once()
                method,path,data,_=conn.request.call_args.args
                self.assertEqual((method,path,json.loads(data)),("POST","/api/chat",dict(model="A",keep_alive=expected)))
                conn.request.reset_mock()
        self.assertEqual(request["keep_alive"],"3m")
        with patch.object(Path,"read_bytes",return_value=b"blender\n"):
            self.assertEqual(governor.retention("3m",gpu(8000),{123:(1,100)}),0)
        with patch.object(Path,"read_bytes",side_effect=FileNotFoundError):
            self.assertEqual(governor.retention("3m",gpu(8000),{123:(1,100)}),"3m")

    def test_private_loader(self):
        with tempfile.TemporaryDirectory() as folder:
            proc=Path(folder)
            prefix=b"/Engine/Runtime/ld-linux-x86-64.so.2\0--inhibit-cache\0--library-path\0/Engine/Runtime\0"
            for binary in (b"Blender",b"Other",b"Blender2"):
                (proc/"cmdline").write_bytes(prefix+b"/Engine/"+binary+b"\0--background\0")
                self.assertEqual(governor.private_cycles(proc),binary==b"Blender")

    def test_only_new_worker_yields(self):
        def state():
            return os.getpriority(os.PRIO_PROCESS,0),sorted(os.sched_getaffinity(0))
        before,worker=state(),[]
        def run():
            scheduling.batch()
            worker.append(state())
        t=threading.Thread(target=run)
        t.start()
        t.join()
        self.assertEqual(state(),before)
        priority,cpus=before
        self.assertEqual(worker,[(max(10,priority),cpus[2:] if len(cpus)>=4 else cpus)])

    def test_sampler_stop_crash_and_recovery(self):
        sampler=governor.Sampler()
        self.addCleanup(sampler.close)
        sampler.sample()
        child=sampler.proc
        self.assertIsNone(child.poll())
        os.kill(child.pid,signal.SIGSTOP)
        started=time.monotonic()
        self.assertEqual(sampler.sample(),(None,{}))
        self.assertLess(time.monotonic()-started,1.5)
        self.assertIsNotNone(child.poll())
        self.assertEqual(sampler.sample(),(None,{}))
        self.assertIsNone(sampler.proc)
        self.assertEqual(sampler.keep_alive("1m"),"1m")
        sampler.retry=0
        sampler.sample()
        child=sampler.proc
        child.kill()
        child.wait(2)
        sampler.sample()
        self.assertIsNot(sampler.proc,child)
        self.assertIsNone(sampler.proc.poll())

    def test_launch_channel_accepts_only_open(self):
        monitor=monitor_window.Monitor(True)
        with patch.object(monitor_window,"window") as launch:
            for packet in (b"",b"open;/tmp",b"open;open;",b"timeout",b"kill;"):
                monitor.handle(packet,lambda:False)
            monitor.handle(b"open;",lambda:True)
            launch.assert_not_called()
