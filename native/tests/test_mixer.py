import json
import os
import subprocess
from pathlib import Path
import sys
import tempfile
import time
import unittest
from unittest.mock import patch

sys.path.insert(0,str(Path(__file__).resolve().parents[1]))
import naut
from host.apps import windows_audio
from host.media import mixer, recorder_service
from host.system import hardware_service as hw


class Mixer(unittest.TestCase):
    def test_private_seat_and_test_boundary(self):
        with patch.dict(os.environ,PACIFIC_TEST="0",XDG_RUNTIME_DIR="/private-seat",PULSE_SERVER="ignore"), \
             patch.object(hw.safety,"output",return_value=b"") as output:
            hw.run("pactl","info")
            hw.apply(hw.Device("source","usb","Line",True),"mute")
            for call in output.call_args_list:
                self.assertEqual(call.kwargs["env"]["PULSE_SERVER"],mixer.HOST["PULSE_SERVER"])
                self.assertNotIn("DBUS_SESSION_BUS_ADDRESS",call.kwargs["env"])
            hw.run("powerprofilesctl","get")
            self.assertNotIn("PULSE_SERVER",output.call_args.kwargs["env"])
            with patch.dict(os.environ,PACIFIC_TEST="1",PACIFIC_SOUNDS="0"):
                with self.assertRaises(PermissionError):hw.run("pactl","info")
                with self.assertRaises(PermissionError):hw.apply(hw.Device("sink-input","7","App",True),"20")

    def test_multiple_devices_and_bad_entries(self):
        props={"volume":{"left":{"value":16384},"right":{"value":32768}},"mute":True}
        data={"info":{"default_sink_name":"bluez_output.headset","default_source_name":"usb"},
              "sinks":[{},None,{"name":"-bad"},{"name":"@DEFAULT_SINK@"},
                       {"name":"monitor","description":"Digital Stereo HDMI [Display]"},
                       {"name":"bluez_output.headset","description":"Bluetooth",**props}],
              "sources":[{"name":"out.monitor"},{"name":"speaker","monitor_of_sink":4},
                         {"name":"usb","monitor_of_sink":"n/a",**props}],
              "sink-inputs":[{"index":3,"properties":{"media.role":"event"}},
                             {"index":4,"properties":{"application.name":"Web"},**props},
                             {"index":"-1"}]}
        result=mixer.read(lambda *cmd:json.dumps(data[cmd[-1]]))
        self.assertEqual([(d.label,d.active,d.volume) for d in result],
                         [("Display (HDMI)",False,-1),("Bluetooth",True,50),("usb",True,50),("Web",True,50)])
        self.assertTrue(result[2].muted)
        del data["info"]["default_source_name"]
        data["sources"]=[]
        self.assertEqual(mixer.read(lambda *cmd:json.dumps(data[cmd[-1]]))[1],result[1])
        with patch.dict(os.environ,PACIFIC_TEST="0"),patch.object(hw,"run") as run:
            hw.apply(result[-1],"30")
            self.assertEqual([c.args[1:] for c in run.call_args_list],
                             [("set-sink-input-volume","4","30%"),("set-sink-input-mute","4","0")])
            with self.assertRaises(ValueError):hw.apply(result[-1],"select")

    def test_hotplug_and_stream_id_reuse_do_not_redirect_a_drag(self):
        def app(serial):
            return mixer.Channel("sink-input","10","Music",True,31,False,serial)
        a,b=app("1"),app("2")
        other=hw.Device("sink","screen","HDMI",True)
        c=hw.Controller()
        with patch.object(hw,"devices",side_effect=[[a],[other,a],[other,b],[]]),patch.object(hw,"apply") as write:
            one=c.handle(b"refresh\tsound").splitlines()[-1].split("\t")[-1]
            two=c.handle(b"refresh\tsound").splitlines()[-1].split("\t")[-1]
            self.assertEqual(one,two)
            reply=c.handle((c.token+"\tsound\t1\t77").encode())
            self.assertNotIn(one,reply)
            self.assertIn("changed",reply)
            write.assert_not_called()
            self.assertIn("status",c.handle(b"leave\x1erefresh\tsound\x1e"))

    def test_output_test_requires_current_audible_sink(self):
        sink=hw.Device("sink","usb","Headset",True,65)
        with patch.dict(os.environ,PACIFIC_TEST="0"),patch.object(subprocess,"run") as play:
            for item in [hw.Device("source","mic","Mic",True,60),hw.Device("sink-input","2","App",True,70),
                         hw.Device("sink","hdmi","Display",False,40),hw.Device("sink","usb","Headset",True,65,True),
                         hw.Device("sink","usb","Headset",True,0)]:
                with self.assertRaises(ValueError):hw.apply(item,"test")
            c=hw.Controller()
            with patch.object(hw,"devices",return_value=[sink]):
                c.handle(b"refresh\tsound")
                with patch.object(hw,"devices",return_value=[]):
                    self.assertIn("changed",c.handle(f"{c.token}\tsound\t0\ttest".encode()))
                play.assert_not_called()
                c.handle(b"refresh\tsound")
                play.side_effect=subprocess.TimeoutExpired("paplay",4)
                reply=c.handle(f"{c.token}\tsound\t0\ttest".encode())
                self.assertIn("Couldn’t play",reply)
                self.assertEqual(c.items,[sink])
                cmd=play.call_args.args[0]
                self.assertEqual(cmd[0],"/usr/bin/paplay")
                self.assertIn("--device=usb",cmd)
                self.assertIn("--property=node.dont-fallback=true",cmd)
                self.assertEqual(play.call_args.kwargs["env"]["PULSE_SERVER"],mixer.HOST["PULSE_SERVER"])

    def test_meter_failure_does_not_grant_permission(self):
        with tempfile.TemporaryDirectory() as tmp,patch.object(recorder_service.devices,"stream",side_effect=PermissionError):
            c=recorder_service.Controller(None,Path(tmp),False)
            reply=c.handle(b"allow-meter",lambda:False)
            self.assertIn("unavailable",reply)
            self.assertEqual((c.state,c.peak),("idle",0))
            self.assertFalse(c.allowed or c.settings.exists())

    def test_meter_is_transient_and_cannot_replace_a_clip(self):
        with tempfile.TemporaryDirectory() as tmp:
            c=recorder_service.Controller(None,Path(tmp),True)
            c.replace(bytes(1920))
            original=c.clip,c.revision,c.undo,c.edited
            c.handle(b"meter",lambda:False)
            self.assertEqual(c.state,"idle")
            c.handle(b"allow-meter",lambda:False)
            self.assertEqual(c.state,"meter")
            c.tick()
            self.assertGreater(c.peak,0)
            self.assertFalse(c.allowed or c.settings.exists())
            c.until=time.monotonic()-1
            c.tick()
            self.assertEqual((c.state,c.peak),("idle",0))
            c.handle(b"allow-meter;end-meter",lambda:False)
            self.assertEqual(c.state,"idle")
            # Renewing keeps the one stream. Dictation and the recorder take over from the level.
            c.handle(b"allow-meter",lambda:False)
            c.peak=7;c.until=0
            c.handle(b"allow-meter",lambda:False)
            self.assertEqual((c.state,c.peak),("meter",7))
            self.assertLess(c.until-time.monotonic(),3.1)
            c.tick()
            self.assertEqual(c.state,"meter")
            with patch.object(c.voice,"request") as voice:
                c.handle(b"voice 1 start",lambda:False)
                voice.assert_called_once_with("1","start",True)
            self.assertEqual(c.state,"idle")
            with patch.object(type(c.voice),"active",True):c.command(["allow-meter"])
            self.assertEqual((c.state,c.note),("idle",""))
            self.assertEqual(original,(c.clip,c.revision,c.undo,c.edited))
            c.handle(b"allow-meter;allow-record mic;allow-meter;end-meter",lambda:False)
            self.assertEqual(c.state,"recording")
            c.finish()

    def test_isolated_server_notifications_and_writes(self):
        with tempfile.TemporaryDirectory() as tmp,windows_audio.server(Path(tmp),["sound","mic"]) as socket, \
             patch.dict(mixer.HOST,PULSE_SERVER="unix:"+str(socket),XDG_RUNTIME_DIR=tmp), \
             patch.dict(os.environ,PACIFIC_TEST="1",PACIFIC_SOUNDS="1"):
            c=hw.Controller()
            c.open(Path(tmp))
            try:
                for _ in range(40):
                    c.handle(b"refresh\tsound")
                    if {i.kind for i in c.items if i.active}=={"sink","source"}:break
                    time.sleep(.05)
                self.assertEqual({d.kind for d in c.items},{"sink","source"})
                for kind in ("sink","source"):
                    for action in ("mute","38"):
                        idx=next(i for i,d in enumerate(c.items) if d.active and d.kind==kind)
                        c.handle(f"{c.token}\tsound\t{idx}\t{action}".encode())
                        self.assertEqual(c.items[idx].muted,action=="mute")
                    self.assertEqual(c.items[idx].volume,38)
                for _ in range(40):
                    c.handle(b"timeout")
                    if (Path(tmp)/"sound").exists():break
                    time.sleep(.05)
                self.assertTrue((Path(tmp)/"sound").exists())
                proc=c.changes.process
                c.handle(b"leave")
                self.assertIsNotNone(proc.poll())
                self.assertIsNone(c.timeout())
            finally:
                c.close()
