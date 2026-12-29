from pathlib import Path
import json
import os
import subprocess
import sys
import tempfile
import time
import unittest
from unittest.mock import patch

sys.path.insert(0,str(Path(__file__).resolve().parents[1]))
import naut
from host.media import audio_clip as clip
from host.media import audio_devices as devices
from host.media import recorder_service as r
from host.apps import windows_audio as wa
from host.apps import windows_service as win


class Recorder(unittest.TestCase):
    def setUp(self):
        folder=tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.home=Path(folder.name)
        self.service=r.Controller(None,self.home,True)
        self.addCleanup(self.service.finish)

    def send(self,command):
        return self.service.handle(command.encode(),lambda:False).splitlines()[0].split("\t")

    def test_no_grant_no_capture(self):
        with patch.object(devices,"stream") as stream:
            self.service.simulation=False
            for key in ("mic","system","missing"):
                self.assertEqual(self.send("record "+key)[0],"idle")
            stream.assert_not_called()
        self.assertFalse(self.service.settings.exists())

    def test_stop_on_revoke_and_no_implicit_save(self):
        self.assertEqual(self.send("allow-record mic")[0],"recording")
        self.service.started-=.12
        self.send("timeout")
        self.assertEqual(self.send("permission mic off")[0],"idle")
        self.assertFalse(self.service.allowed)
        self.assertTrue(self.service.clip)
        self.assertFalse((self.home/".local/share/pacific-native/Music").exists())
        self.send("permission system on")
        self.assertEqual(r.Controller(None,self.home,True).allowed,{"system"})
        self.assertEqual(self.service.settings.stat().st_mode&0o777,0o600)
        self.assertEqual(self.send("record mic")[0],"idle")
        self.assertEqual(self.send("record system")[0],"recording")
        self.service.close()
        self.assertEqual(self.service.state,"idle")

    def test_save_trim_undo_and_preview(self):
        self.send("allow-record system")
        self.service.started-=.4
        self.send("timeout")
        self.send("stop")
        before=self.service.clip
        self.send("trim -1 320")
        self.assertEqual(before,self.service.clip)
        self.send("trim 40 320")
        value=self.service.clip
        self.assertEqual(value,before[40*clip.MS:320*clip.MS])
        self.assertEqual(self.send("play 0 280")[0],"playing")
        self.assertEqual(self.send("stop")[0],"idle")
        self.assertEqual(self.send("save")[6],"0")
        self.send("save")
        files=list((self.home/".local/share/pacific-native/Music").glob("*.wav"))
        self.assertEqual(len(files),2)
        self.assertEqual(files[0].stat().st_mode&0o777,0o600)
        self.assertEqual(clip.decode(clip.WAV,files[0].read_bytes()),value)
        self.send("undo")
        self.assertEqual(self.service.clip,before)

    def test_music_cannot_be_a_link(self):
        base=self.home/".local/share/pacific-native"
        base.mkdir(parents=True)
        (base/"Music").symlink_to(self.home)
        with self.assertRaises(OSError):r.save(self.home,bytes(192))
        self.assertFalse(list(self.home.glob("*.wav")))

    def test_bounds(self):
        with self.assertRaises(ValueError):clip.decode(clip.NATIVE,b"random")
        with self.assertRaises(ValueError):clip.wav(b"")
        with self.assertRaises(ValueError):clip.wav(b"x")
        self.assertLessEqual(len(r.peaks(bytes(96000))),240)
        with patch.object(clip,"LIMIT",192*12):
            self.send("allow-record mic")
            self.service.started-=1
            self.assertEqual(self.send("timeout")[0],"idle")
            self.assertEqual(len(self.service.clip),clip.LIMIT)

    def test_kind_and_clean_names(self):
        g=devices.Graph()
        def node(i,role):
            return {"type":"PipeWire:Interface:Node","id":i,"info":{"props":{"application.name":"App\tOne","media.class":role}}}
        links=[{"type":"PipeWire:Interface:Link","id":i,"info":{"output-node-id":1,"input-node-id":2,"state":"active"}} for i in (3,4)]
        self.assertEqual(g.update([node(1,"Audio/Source"),node(2,"Stream/Input/Audio"),*links]),[("AppOne","Microphone")])
        self.assertEqual(g.update([node(1,"Audio/Sink")]),[("AppOne","System audio")])
        self.assertEqual(g.update([{"id":3},{"id":4}]),[])
        self.assertEqual(g.update([node(2,"Stream/Output/Audio"),*links]),[])


    def test_playback_latency_leaves_capture_alone(self):
        with patch.object(devices,"endpoint",return_value="checked") as endpoint,patch.object(subprocess,"Popen") as launch:
            for source,delay in (("sound",20),("mic",60),("system",60)):
                devices.stream(source,"Test")
                args=launch.call_args.args[0]
                self.assertEqual([v for v in args if v.startswith("--latency")],[f"--latency-msec={delay}"])
                if source=="sound":
                    endpoint.assert_not_called()
                    self.assertIn("--playback",args)
                else:
                    endpoint.assert_called_with(source,devices.HOST)
                    self.assertIn("--device=checked",args)
                    self.assertIn("--record",args)

    def test_refuse_a_monitor_as_the_microphone(self):
        with patch.object(subprocess,"check_output",side_effect=["out.monitor",json.dumps([{"name":"out.monitor"}])]):
            with self.assertRaises(ValueError):devices.endpoint("mic",{})

    def test_legacy_playback_grants_neither_input(self):
        app=win.App("test","Test",sound=True)
        old=win.plistlib.loads(app.pack())
        del old["Microphone"],old["SystemAudio"]
        app=win.App.unpack(app.id,win.plistlib.dumps(old,fmt=win.plistlib.FMT_BINARY))
        self.assertTrue(app.sound)
        self.assertFalse(app.mic or app.system)
        app.mic=True
        app=win.App.unpack(app.id,app.pack())
        self.assertTrue(app.mic)
        self.assertFalse(app.system)
        args=wa.graph(self.home,["sound"])
        self.assertNotIn(devices.RUNTIME," ".join(args))
        conf=(self.home/"config/pipewire/pipewire.conf.d/80-pacific.conf").read_text()
        self.assertNotIn("tunnel.mode = source",conf)
        self.assertNotIn("pulse/native",conf)

    def test_private_playback_sees_no_host_source(self):
        with wa.server(self.home,["sound"]) as sock:
            env={"PATH":"/usr/bin","PULSE_SERVER":"unix:"+str(sock)}
            for _ in range(30):
                sources=subprocess.check_output(["pactl","-f","json","list","sources"],env=env,timeout=2)
                names=[d["name"] for d in json.loads(sources)]
                if names==["pacific.sound.monitor"]:break
                time.sleep(.05)
            self.assertEqual(names,["pacific.sound.monitor"])
            self.assertFalse(wa.active(sock))

    def test_compressed_round_trip(self):
        wave=clip.wav(b"\x10\0\x05\x00"*48000)
        data=clip.convert(wave,True)
        self.assertTrue(data.startswith(b"OggS"))
        self.assertEqual(len(clip.decode(clip.OGG,data)),192000)

    def test_session_entrypoint_compiles_with_all_channels(self):
        script=Path(__file__).resolve().parents[1]/"start.py"
        compile(script.read_bytes(),str(script),"exec")
