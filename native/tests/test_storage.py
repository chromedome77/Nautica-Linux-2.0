from copy import deepcopy
from pathlib import Path
import os
import sys
import unittest
from unittest.mock import patch

sys.path.insert(0,str(Path(__file__).resolve().parents[1]))
import naut
from host.system import disk_edit as disk, storage_service as service


def fixture():
    child={"name":"vda1","type":"part","size":192*disk.MIB,"start":2048,"partn":1,"ro":False,
           "fstype":"ext4","mountpoints":[],"parttype":disk.LINUX,"partuuid":"00000000-0000-0000-0000-000000000002",
           "label":"Samples","partlabel":"Media"}
    return {"name":"vda","type":"disk","size":640*disk.MIB,"model":"Test SSD","ro":False,"tran":"usb",
            "log-sec":512,"disk-seq":3,"pttype":"gpt","ptuuid":"00000000-0000-0000-0000-000000000001",
            "mountpoints":[],"children":[child]}


class Protection(unittest.TestCase):
    def test_whole_drive_locked_for_sibling(self):
        for field,values in (("parttype",list(disk.ROLES)+[None,"unknown"]),
                             ("partflags",["0x4","0x8000000000000000"]),("ro",[True]),
                             ("label",["BOOT","Windows","recovery","Linux root"]),
                             ("fstype",["vfat","ntfs","crypto_LUKS","apfs","swap","LVM2_member","linux_raid_member","?"]),
                             ("mountpoints",[["/"],["/boot"],["/efi"],["/var/lib"],["[SWAP]"],["/run/media/card"]])):
            for value in values:
                with self.subTest(field=field,value=value):
                    d=fixture()
                    sibling=dict(d["children"][0],name="vda2",partn=2,start=193*2048)
                    d["children"].append(sibling)
                    sibling[field]=value
                    self.assertTrue(disk.protection(d))
                    with self.assertRaises(ValueError):disk.plan(d,"delete",1,"erase")
                    self.assertEqual(service.actions(d,None),[])

    def test_mounted_and_nested(self):
        d=fixture()
        p=d["children"][0]
        p["mountpoints"]=["/run/media/card"]
        self.assertEqual(service.actions(d,p),["unmount"])
        p["children"]=[{"mountpoints":["/"]}]
        self.assertEqual(disk.protection(d),disk.SYSTEM)
        self.assertEqual(service.actions(d,p),[])
        for key,value in (("disk-seq",None),("ptuuid",None),("log-sec",4096),("pttype","dos"),("ro",True)):
            self.assertTrue(disk.protection({**fixture(),key:value}))

    def test_extent_bounds_and_names(self):
        d=fixture()
        self.assertEqual(list(disk.gaps(d)),[(193,446)])
        for op,n,v in [("move",1,"447"),("create",193,"446"),("rename",1,"Photo roll"),
                       ("resize",1,"64"),("resize",1,"638"),("format",1,"ext4"),("format",1,"exfat")]:
            disk.plan(d,op,n,v)
        for op,n,v in [("move",1,"448"),("move",1,"0"),("create",192,"64"),("create",193,"447"),("delete",0,"erase"),
                       ("resize",1,"63"),("resize",1,"640"),("format",1,"other"),("format",2,"ext4"),
                       ("rename",1,"x\ny"),("rename",1,"--help"),("rename",1,"!"),("shell",1,"x")]:
            with self.assertRaises(ValueError,msg=op+" "+v):disk.plan(d,op,n,v)
        d["children"][0]["fstype"]="exfat"
        with self.assertRaises(ValueError):disk.plan(d,"resize",1,"80")

    def test_review_expired_or_disk_swapped_at_approval(self):
        for key,value in (("disk-seq",4),("mountpoints",["/"]),("ptuuid","different")):
            d=fixture()
            with patch.object(disk,"scan",return_value={"vda":{**d,key:value}}),patch.object(disk,"execute") as edit:
                with self.assertRaises(ValueError):disk.apply("vda",disk.identity(d),"delete","1","erase")
                edit.assert_not_called()


class Channel(unittest.TestCase):
    def setUp(self):
        self.d=fixture()
        self.ctrl=service.Controller()
        self.ctrl.testing=False
        for obj,key,val in [(disk,"scan",{"vda":self.d}),(service,"health",{})]:
            mock=patch.object(obj,key,return_value=val)
            mock.start()
            self.addCleanup(mock.stop)
        run=patch.object(service.subprocess,"run")
        self.run=run.start()
        self.addCleanup(run.stop)
        self.run.return_value.returncode=126
        self.ctrl.handle(b"scan")

    def packet(self,fields="delete\t1\terase\tDELETE vda1"):
        return (self.ctrl.token+"\tvda\t"+fields).encode()

    def test_cancel_replay_and_scope(self):
        packet=self.packet()
        self.assertIn("cancelled",self.ctrl.handle(packet))
        cmd=self.run.call_args.args[0]
        self.assertEqual(cmd[0],service.ADMIN)
        self.assertEqual(cmd[3:],[service.HELPER,"vda",disk.identity(self.d),"delete","1","erase"])
        self.assertIn("blocked",self.ctrl.handle(packet))
        self.run.assert_called_once()

    def test_no_effect_after_change_or_bad_request(self):
        for bad in ["format\t1\text4\tDELETE vda1","delete\t1\terase\tDELETE vda2","delete","eject\t1\t-\t-"]:
            self.assertIn("blocked",self.ctrl.handle(self.packet(bad)))
        self.ctrl.until=0
        self.assertIn("blocked",self.ctrl.handle(self.packet()))
        other=deepcopy(self.d)
        other["children"][0]["mountpoints"]=["/boot"]
        with patch.object(disk,"scan",return_value={"vda":other}):
            self.assertIn("blocked",self.ctrl.handle(self.packet()))
            self.assertIn("blocked",self.ctrl.handle(self.packet()))
        self.ctrl.handle(b"scan")
        self.assertIn("blocked",self.ctrl.handle(self.packet(),lambda:True))
        self.ctrl.testing=True
        self.assertIn("blocked",self.ctrl.handle(self.packet()))
        self.run.assert_not_called()

    def test_labels_do_not_inject_rows(self):
        self.d["children"][0]["partlabel"]="bad\npart\tnew\x1e"
        rows=self.ctrl.handle(b"scan").splitlines()
        self.assertEqual([line.split("\t")[0] for line in rows],["status","disk","part","free"])
        self.assertEqual(len(rows[2].split("\t")),9)
