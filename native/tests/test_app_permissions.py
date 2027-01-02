import os
import plistlib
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

    def test_linux_clipboard_reads_require_a_grant_for_this_build(self):
        clip=app_permissions.Clipboard
        def change(value="on",life="always"):
            self.store.change(self.home,"art",self.stamp,"clipboard",value,life,False)
        self.assertEqual(self.decide()[7],clip.OUT)
        self.store.change(self.home,"art",self.stamp,"network","network","always",False)
        self.assertEqual(self.decide()[7],clip.OUT)
        for life in ("once","quit"):
            change(life=life)
            self.assertEqual(self.decide()[7:],(clip.BOTH,life))
            self.store.launched("art",self.stamp)
            running=self.store.resolve("art",self.stamp,"network",True,True,app_permissions.snapshot(self.home))
            self.assertEqual(running[7],clip.BOTH if life=="quit" else clip.OUT)
            self.assertEqual(self.decide()[7],clip.OUT)
        change()
        self.store=app_permissions.Permissions()
        self.assertEqual(self.decide()[7:],(clip.BOTH,"always"))
        self.assertEqual(self.decide("b"*64)[7],clip.OUT)
        change("off")
        self.assertEqual(self.decide()[7],clip.OFF)
        change()
        self.store.revoke(self.home,"art",self.stamp)
        self.assertEqual(self.decide()[7],clip.OFF)

    def test_sharing_switch_masks_choices_and_preserves_restrictions(self):
        clip=app_permissions.Clipboard
        def set_mode(mode):self.store.change(self.home,"art",self.stamp,"clipboard",mode,"always",False)
        def swift(stamp=self.stamp):
            return self.store.resolve("art",stamp,"isolated",False,False,app_permissions.snapshot(self.home),standalone=True)[7]
        def switch(value):app_permissions.edit(self.home,lambda data:data.update(shareClipboard=value))
        self.assertEqual(swift(),clip.BOTH)
        set_mode("out")
        self.assertEqual(swift("new"),clip.OUT)
        switch(False)
        self.assertEqual(swift(),clip.OFF)
        self.assertRaises(PermissionError,set_mode,"on")
        switch(True)
        self.assertEqual(swift(),clip.OUT)
        set_mode("off")
        self.assertEqual(swift("new"),clip.OFF)
        self.store.change(self.home,"art",self.stamp,"clipboard","on","once",False)
        switch(False)
        self.assertEqual(swift(),clip.OFF)
        self.store.launched("art",self.stamp)
        switch(True)
        self.assertEqual(swift(),clip.OFF)
        set_mode("on")
        switch("yes")
        self.assertEqual(swift(),clip.OFF)
        (self.home/app_permissions.FILE).write_bytes(b"invalid")
        self.assertEqual(swift(),clip.OFF)

    def test_standalone_uses_actual_installed_program(self):
        root=self.home/"Applications/Sample.app"
        program=root/"Contents/Linux/Sample"
        program.parent.mkdir(parents=True)
        args=("/usr/bin/pacific","open",str(root))
        def check():return app_permissions.standalone(self.home,args)
        for marker in (b"swift5_types",b"rust_eh_personality"):
            program.write_bytes(b"\x7fELF"+marker)
            program.chmod(0o755)
            self.assertTrue(check())
            self.assertFalse(app_permissions.standalone(self.home,args+("unexpected",)))
            program.chmod(0o777)
            self.assertFalse(check())
        program.chmod(0o755)
        program.write_bytes(b"\x7fELFother")
        self.assertFalse(check())
        other=self.home/"other"
        other.write_bytes(b"\x7fELFswift_retain")
        other.chmod(0o755)
        program.unlink()
        program.symlink_to(other)
        self.assertFalse(check())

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
        ask=lambda stamp,argv:self.store.resolve("art",stamp,"isolated",False,False,app_permissions.snapshot(self.home),app_permissions.program(argv))[1]
        put=lambda stamp,field,value:self.store.change(self.home,"art",stamp,field,value,"always",False,None,app_permissions.program(["/app"]))
        put("a"*64,"network","internet")
        self.assertEqual((ask("b"*64,["/app"]),ask("b"*64,["/other"])),("internet","isolated"))
        put("b"*64,"clipboard","off")
        self.assertEqual(ask("c"*64,["/app"]),"internet")
        put("c"*64,"network","isolated")
        self.assertEqual(ask("d"*64,["/app"]),"isolated")
        f=self.home/app_permissions.FILE
        self.assertEqual(f.stat().st_mode&0o777,0o600)
        f.write_text("oops")
        self.assertEqual(self.decide()[:3],(False,"isolated",""))

    def test_json_moves_into_a_property_list(self):
        new=self.home/app_permissions.FILE
        old=new.with_suffix(".json")
        old.parent.mkdir(parents=True,mode=0o700)
        old.write_text('{"auto":true,"apps":{"art":{"stamp":"'+self.stamp+'","network":"internet"}}}')
        self.assertEqual(self.decide()[1],"internet")
        self.store.change(self.home,"art",self.stamp,"clipboard","off","always",False)
        self.assertEqual(plistlib.loads(new.read_bytes())["apps"]["art"]["network"],"internet")
        self.assertFalse(old.exists())
        new.unlink()
        self.assertEqual(app_permissions.read(self.home)["apps"],{})

    def test_own_folder_in_downloads(self):
        downloads=self.home/".local/share/pacific-native/Downloads"
        downloads.mkdir(parents=True,mode=0o700)
        (downloads/"mine.txt").write_text("mine")
        (downloads/"Tern").mkdir()                          # the person's own, never given to the app
        store=self.home/"store";store.mkdir()
        plan=dict(args=["/bin/sh","-c","cd ~/Downloads; ls -A; echo new>got.txt; echo $PACIFIC_SAVES; ls /shared 2>&1"],store=str(store),bundle="",network=False,
                  saves=app_permissions.own_folder(self.home,"art","Tern"))
        self.assertEqual(Path(plan["saves"][0]).name,"Tern 2")
        self.assertEqual(app_permissions.own_folder(self.home,"art","Tern"),plan["saves"])
        self.assertEqual(Path(app_permissions.own_folder(self.home,"other","Tern")[0]).name,"Tern 3")
        self.assertEqual(Path(app_permissions.own_folder(self.home,"x","../..")[0]).name,"App")
        with tempfile.TemporaryDirectory() as tmp,socket.socket(socket.AF_UNIX) as s:
            s.bind(tmp+"/w")
            for name in ("passwd","group","hosts","gtk.ini","defaults"):(Path(tmp)/name).write_text("")
            out=subprocess.run(app_sandbox.command(Path(tmp),plan,"w",""),capture_output=True,text=True,close_fds=False)
            self.assertNotIn("mine.txt",out.stdout)
            self.assertIn("Downloads/Tern 2",out.stdout,out.stderr)
            self.assertEqual((downloads/"Tern 2/got.txt").read_text(),"new\n")
            (store/"Downloads").rmdir();(store/"Downloads").symlink_to("/usr")
            self.assertRaises(PermissionError,app_sandbox.command,Path(tmp),plan,"w","")
        put=lambda stamp,value:self.store.change(self.home,"art",stamp,"folder",value,"always",False,None,app_permissions.program(["/app"]))
        ask=lambda stamp,argv:self.store.resolve("art",stamp,"isolated",False,False,app_permissions.snapshot(self.home),app_permissions.program(argv))[2]
        put("a"*64,"saves")
        self.assertEqual((ask("b"*64,["/app"]),ask("b"*64,["/other"])),("saves",""))
        put("a"*64,"Pictures") if (downloads.parent/"Pictures").mkdir() is None else None
        self.assertEqual((ask("a"*64,["/app"]),ask("b"*64,["/app"])),("Pictures",""))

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

    def test_page_sandbox_belongs_to_one_exact_bundle(self):
        app=self.home/"Applications/Web.app"
        (app/"Contents/Frameworks").mkdir(parents=True)
        engine=app/"Contents/Frameworks/libweb.so"
        engine.write_bytes(b"one")
        ask=lambda stamp=self.stamp:self.store.pages("web",stamp,str(app),app_permissions.snapshot(self.home))
        allow=lambda value="on",life="always":self.store.change(self.home,"web",self.stamp,"pages",value,life,False,str(app))
        self.assertIs(ask(),False)
        self.assertRaises(PermissionError,allow,"on","once")
        self.assertRaises(PermissionError,self.store.change,self.home,"web",self.stamp,"pages","on","always",False)
        allow()
        self.store.change(self.home,"web",self.stamp,"network","network","always",False)
        self.assertIs(ask(),True)
        self.assertIsNone(ask("b"*64))
        same=app_permissions.program(["/app"])        # the contents decide, not the time stamp of a file
        self.assertIs(self.store.pages("web","b"*64,str(app),app_permissions.snapshot(self.home),same),True)
        os.link(engine,self.home/"shared.so")       # another converted app shares the library: only its ctime moves
        self.assertIs(ask(),True)
        old=engine.stat()
        engine.write_bytes(b"two")
        os.utime(engine,ns=(old.st_atime_ns,old.st_mtime_ns))
        self.assertIsNone(ask())
        engine.write_bytes(b"one")
        self.assertIs(ask(),True)
        extra=app/"Contents/Frameworks/more.so"
        extra.symlink_to("/usr/lib/libc.so.6")
        self.assertIsNone(ask())
        extra.unlink()
        allow("off")
        self.assertIs(ask(),False)
        allow()
        self.store.revoke(self.home,"web",self.stamp)
        self.assertIs(ask(),False)

    def test_page_sandbox_reaches_only_a_granted_bundle(self):
        with socket.socket(socket.AF_UNIX) as sock:
            sock.bind(str(self.home/"wayland-0"))
            base=dict(args=["/application/Contents/Linux/Web"],store=str(self.home),bundle=str(self.home),network=False)
            closed=app_sandbox.command(self.home,base,"wayland-0","")
            opened=app_sandbox.command(self.home,dict(base,pages=True),"wayland-0","")
            extra=[w for name in ("block","bus","class","dev","devices") for w in ("--dir","/sys/"+name)]
            at=opened.index("/sys/block")-1
            self.assertEqual(opened[at:at+10],extra)        # empty folders, never the real /sys
            self.assertEqual([w for w in closed if w!="--disable-userns"],opened[:at]+opened[at+10:])
            self.assertIn("--disable-userns",closed)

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
