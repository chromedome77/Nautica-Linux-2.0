import json
import os
from pathlib import Path
import socket
import sys
import tempfile
import unittest
from unittest.mock import Mock, patch

sys.path.insert(0,str(Path(__file__).resolve().parents[1]))
import naut
from host.apps import app_service as apps, app_sandbox, direct_gpu, spaces, shared_apps


class GPU(unittest.TestCase):
    def setUp(self):
        tmp=tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.home=Path(tmp.name)
        self.item=shared_apps.Shared("studio","Studio",("/usr/bin/true",),str(self.home))
        self.key=self.item.key
        self.studio=dict(launcher="studio",name="Studio",argv=list(self.item.argv),kinds=["Graphics"],folder=str(self.home))
        for m in (patch.dict(os.environ,HOME=tmp.name,XDG_RUNTIME_DIR=tmp.name,PACIFIC_TEST="0"),
                  patch.object(shared_apps,"scan",return_value={self.key:self.item}),
                  patch.object(spaces,"scan",return_value={"studio":self.studio}),
                  patch.object(spaces,"rooms",return_value=self.home/"catalogue"),
                  patch.object(apps,"display",return_value="/display"),patch.object(apps,"audit"),
                  patch.object(apps,"stop"),patch.object(apps.os,"geteuid",return_value=1000)):
            m.start()
            self.addCleanup(m.stop)
        self.open()
        self.stamp=self.service.spec(self.key,self.item)[1]

    def open(self):
        self.service=apps.Controller()
        self.addCleanup(self.service.close)
        self.service.look()
        self.service.spawn=Mock(side_effect=lambda *a:Mock(poll=lambda:None))

    def change(self,verb,mode,expected="changed",stamp=None):
        packet=f"{verb} {self.key}\t{stamp or self.stamp}\t{mode}"
        result=self.service.handle(packet.encode(),lambda:False)
        self.assertEqual(result.splitlines()[0],expected)
        return result.splitlines()

    def plan(self):
        return json.loads((self.service.spawn.call_args.args[2]/"plan.json").read_text())

    def policy(self):
        return self.service.policy(self.key,self.stamp,self.item.argv,"studio")

    def test_grant_once_and_until_last_quit(self):
        self.change("permit","gpu\ton\tonce")
        self.change("permit","network\tinternet\tquit")
        self.assertTrue(self.policy().gpu)
        self.assertTrue(self.policy().gpu)
        self.service.launch(self.key,lambda:False)
        self.assertEqual(self.plan()["scope"],"internet")
        self.assertTrue(self.plan()["gpu"])
        self.assertFalse(self.policy().gpu)
        self.assertEqual(self.policy().mode,"internet")
        self.change("permit","gpu\ton\tquit","denied")
        doc=self.home/"file.png"
        doc.touch()
        target=dict(self.studio,id="studio")
        with patch.object(self.service,"catalogue",return_value=target):
            self.service.target("studio",doc)
        self.assertEqual(self.plan()["scope"],"internet")
        self.assertFalse(self.plan()["gpu"])
        child=self.service.children[self.key][0]
        child.poll=Mock(return_value=0);child.returncode=0
        self.service.reap()
        self.assertEqual(self.policy().mode,"internet")
        second=next(iter(self.service.files))
        second.poll=Mock(return_value=0)
        self.service.reap()
        self.assertEqual(self.policy().mode,"isolated")

    def test_automatic_uses_fixed_profiles_and_revocation_keeps_storage(self):
        self.service.handle(b"automaticGPU 1",lambda:False)
        self.assertFalse(self.policy().gpu)
        self.change("permit","gpu\ton\talways")
        self.change("permit","network\tlocal\talways")
        folder=self.home/".local/share/pacific-native/Pictures"
        folder.mkdir(parents=True)
        self.change("permit","folder\tPictures\talways")
        self.open()
        self.assertEqual((self.policy().gpu,self.policy().mode,self.policy().folder),(True,"local","Pictures"))
        root=Path(app_sandbox.private(self.home,self.key))
        (root/"saved").write_text("keep")
        self.change("access","account")
        self.assertEqual(self.policy().mode,"account")
        reply=self.service.handle(f"revoke {self.key}\t{self.stamp}".encode(),lambda:False)
        self.assertTrue(reply.startswith("revoked"))
        self.open()
        plan=self.policy()
        self.assertEqual((plan.mode,plan.gpu,plan.folder,plan.clipboard),("isolated",False,"",False))
        self.assertTrue((root/"saved").exists())
        self.service.launch(self.key,lambda:False)
        self.assertNotIn("PACIFIC_APP_CLIPBOARD",self.service.spawn.call_args.args[1])

    def test_invalid_grants_and_stale_identity_are_rejected(self):
        for value in ("network\tunknown\talways","gpu\ton\tnever","folder\t../\talways","camera\ton\tquit"):
            self.change("permit",value,"denied")
        self.change("permit","network\tnetwork\talways","denied","obsolete")
        self.assertEqual(self.policy().mode,"isolated")

    def test_toggle_persists_exact_install_and_selected_document(self):
        self.assertIn("graphics\t"+self.key,self.service.status("refresh"))
        self.assertFalse(direct_gpu.grants(self.home))
        self.assertIn("directGPU\t"+self.key,self.change("gpu","1"))
        self.open()
        self.assertEqual(self.service.launch(self.key,lambda:False),"started")
        first=self.plan()
        self.assertEqual((first["gpu"],first["network"]),(True,False))
        self.assertNotIn("WLR_RENDERER",self.service.spawn.call_args.args[1])
        self.assertNotIn("directGPU\tmpv",self.service.status("refresh"))
        selected=self.home/"Book.png"
        selected.touch()
        target=dict(self.studio,id="studio")
        with patch.object(self.service,"catalogue",return_value=target):
            self.service.target("studio",selected)
            self.assertTrue(self.plan()["gpu"])
            self.assertEqual(first["store"],self.plan()["store"])
            self.assertEqual(self.plan()["args"][-1],"/selected/Book.png")
            target["argv"]=["/usr/bin/false"]
            self.service.target("studio",selected)
            self.assertFalse(self.plan()["gpu"])
        self.change("gpu","0")
        self.assertFalse(direct_gpu.grants(self.home))

    def test_independent_network_and_gpu(self):
        self.change("access","network")
        for value in ("1","0","1"):
            self.change("gpu",value)
            policy=self.service.policy(self.key,self.stamp,self.item.argv,"studio")
            self.assertEqual((policy.gpu,policy.mode),(value=="1","network"))
        self.change("access","isolated")
        self.assertIn("directGPU\t"+self.key,self.service.status("refresh"))
        self.change("access","closed")
        self.change("gpu","0","denied")
        self.assertEqual(self.service.mode(self.key,self.stamp),"closed")

    def test_bad_request_and_program_replaced(self):
        self.change("gpu","1","denied","stale")
        self.change("gpu","true","denied")
        self.assertFalse(direct_gpu.grants(self.home))
        self.change("gpu","1")
        changed=shared_apps.Shared("studio","Studio",("/usr/bin/false",),str(self.home))
        self.service.shared[self.key]=changed
        self.assertNotIn("directGPU\t"+self.key,self.service.status("refresh"))
        saved=self.home/".local/state/pacific-native/direct-gpu.plist"
        self.assertEqual(saved.stat().st_mode & 0o777,0o600)
        saved.write_text("bad")
        self.assertFalse(direct_gpu.grants(self.home))

    def test_mounts_and_software_switches(self):
        with socket.socket(socket.AF_UNIX) as sock:
            sock.bind(str(self.home/"wayland-0"))
            for program in ("/usr/bin/blender","/usr/bin/chromium","/usr/bin/code","/usr/bin/pacific-browser"):
                for enabled in (False,True):
                    plan=dict(args=[program],store=str(self.home),bundle="",network=False,gpu=enabled)
                    command=app_sandbox.command(self.home,plan,"wayland-0","")
                    self.assertIn("--unshare-all",command)
                    self.assertNotIn("--share-net",command)
                    self.assertNotIn("/dev/dri",command)
                    self.assertNotIn("/dev/input",command)
                    self.assertEqual("LIBGL_ALWAYS_SOFTWARE" in command,not enabled)
                    self.assertEqual("/dev/nvidia-modeset" in command,enabled)
                    self.assertEqual("--disable-gpu" in command,not enabled and program in ("/usr/bin/chromium","/usr/bin/code"))
                    self.assertEqual("PACIFICWEB_SWITCHES" in command,not enabled and program=="/usr/bin/pacific-browser")


class Pilot(unittest.TestCase):
    def test_disposable_home_cannot_replace_another_catalogue(self):
        with tempfile.TemporaryDirectory() as temp,patch.dict(os.environ,PACIFIC_TEST="0"):
            first,second=Path(temp)/"a",Path(temp)/"b"
            spaces.publish([],{"WAYLAND_DISPLAY":"one"},first)
            spaces.publish([],{"WAYLAND_DISPLAY":"two"},second)
            self.assertNotEqual(spaces.rooms(first),spaces.rooms(second))
            for home,display in ((first,"one"),(second,"two")):
                self.assertEqual(json.loads((spaces.rooms(home)/"apps.json").read_bytes())["env"]["WAYLAND_DISPLAY"],display)

    def test_pilot_catalogue_does_not_replace_login(self):
        with tempfile.TemporaryDirectory() as temp,patch.dict(os.environ,PACIFIC_TEST="1",XDG_RUNTIME_DIR=temp):
            rooms=spaces.rooms()
            self.assertEqual(rooms.parent,Path(temp))
            spaces.publish([],{},Path(temp))
            self.assertTrue((rooms/"apps.json").is_file())
            with patch.dict(os.environ,PACIFIC_TEST="0"):
                self.assertNotEqual(rooms,spaces.rooms())
