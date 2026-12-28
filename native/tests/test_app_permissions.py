import os
from pathlib import Path
import socket
import subprocess
import sys
import tempfile
import time
import unittest
from unittest.mock import patch

sys.path.insert(0,str(Path(__file__).resolve().parents[1]))
import naut
from host.apps import app_activity, app_network, app_permissions, app_sandbox


class Scoped(unittest.TestCase):
    def setUp(self):
        self.home=Path(self.enterContext(tempfile.TemporaryDirectory()))
        self.store=app_permissions.Permissions()
        self.stamp="a"*64

    def decide(self,stamp=None):
        return self.store.resolve("art",stamp or self.stamp,"network",True,False,app_permissions.snapshot(self.home))

    def test_off_overrides_automatic_and_survives_reinstall(self):
        app_permissions.edit(self.home,lambda data:data.update(auto=True))
        self.assertTrue(self.decide()[0])
        self.store.change(self.home,"art",self.stamp,"gpu","off","always",False)
        self.assertFalse(self.decide()[0])
        self.assertFalse(self.decide("b"*64)[0])
        self.store.change(self.home,"art",self.stamp,"gpu","auto","always",False)
        self.assertTrue(self.decide()[0])

    def test_restriction_does_not_broaden_on_upgrade(self):
        self.store.change(self.home,"art",self.stamp,"network","local","always",False)
        self.assertEqual(self.decide()[1],"local")
        self.assertEqual(self.decide("b"*64)[1],"isolated")
        f=self.home/app_permissions.FILE
        self.assertEqual(f.stat().st_mode&0o777,0o600)
        f.write_text("oops")
        self.assertEqual(self.decide()[:3],(False,"isolated",""))

    def test_no_links_and_changed_folder_blocked(self):
        pics=self.home/".local/share/pacific-native/Pictures"
        pics.parent.mkdir(parents=True)
        pics.symlink_to(self.home)
        self.assertRaises(PermissionError,app_permissions.shared_folder,self.home,"Pictures")
        self.assertRaises(PermissionError,app_permissions.shared_folder,self.home,"../Documents")
        pics.unlink()
        pics.mkdir()
        saved=app_permissions.shared_folder(self.home,"Pictures")
        pics.rename(pics.with_name("old"))
        pics.mkdir()
        with socket.socket(socket.AF_UNIX) as sock:
            sock.bind(str(self.home/"wayland-0"))
            plan=dict(args=["/usr/bin/true"],store=str(self.home),bundle="",network=False,folder=saved)
            self.assertRaises(PermissionError,app_sandbox.command,self.home,plan,"wayland-0","")

    def test_no_unfiltered_fallback(self):
        with socket.socket(socket.AF_UNIX) as sock:
            sock.bind(str(self.home/"wayland-0"))
            plan=dict(args=["/usr/bin/true"],store=str(self.home),bundle="",network=True,scope="internet")
            self.assertRaises(PermissionError,app_sandbox.command,self.home,plan,"wayland-0","")
        with patch.object(sys,"argv",["probe","filter",str(os.stat("/proc/self/ns/net").st_ino),"0","0"]):
            self.assertRaises(PermissionError,app_network.install,self.home)

    def test_output_filter_in_disposable_namespace(self):
        # No packets leave this namespace. A dummy route exercises a real kernel verdict, including numeric IPs.
        for scope,expected in (("local","10"),("internet","01")):
            rules=app_network.rules(scope,[],[])
            script="""import socket
for ip in ('10.0.0.2','1.1.1.1'):
    with socket.socket(socket.AF_INET,socket.SOCK_DGRAM) as s:
        try:s.sendto(b'x',(ip,443))
        except OSError:print('0',end='')
        else:print('1',end='')
"""
            cmd=["/usr/bin/unshare","-Urn","--","/bin/sh","-ec",
                 'ip link add test0 type dummy; ip link set test0 up; ip addr add 10.0.0.1/24 dev test0; ip route add default dev test0; nft -f -; exec python3 -IB -c "$1"',"_",script]
            result=subprocess.run(cmd,input=rules,text=True,capture_output=True,timeout=5,check=True)
            self.assertEqual(result.stdout,expected)

    def test_activity_belongs_to_selected_process(self):
        nodes=[dict(id=1,info={"props":{"media.class":"Audio/Source"}}),
               dict(id=2,info={"props":{"client.id":3}}),dict(id=3,info={"props":{"pipewire.sec.pid":123}}),
               dict(id=4,info={"state":"active","input-node-id":2,"output-node-id":1})]
        self.assertEqual(app_activity.capture(nodes,{"123"}),{"mic"})
        self.assertFalse(app_activity.capture(nodes,{"124"}))
        sample=app_activity.Activity()
        self.assertEqual(len(sample.sample("art",[]).split("\t")),7)
        self.assertIn(os.getpid(),app_activity.tree([os.getpid()]))
