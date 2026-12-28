from pathlib import Path
from unittest.mock import patch
import hashlib
import io
import os
import struct
import sys
import tempfile
import unittest

sys.path.insert(0,str(Path(__file__).resolve().parents[1]))
import naut
from host.system import boot_media as writer, boot_service as boot


def stick():
    return {"type":"disk","name":"sdb","size":8<<30,"tran":"usb","disk-seq":2,"ro":False,"log-sec":512,
            "rm":True,"mountpoints":[],"model":"Test drive"}


def image():
    raw=bytearray(1<<20)
    raw[510:512]=b"\x55\xaa"
    raw[0]=0xeb
    raw[446]=128
    raw[450]=0x17
    raw[32769:32774]=b"CD001"
    struct.pack_into("<II",raw,454,0,2048)
    return bytes(raw)


class Media(unittest.TestCase):
    def test_fail_closed(self):
        self.assertEqual(writer.refusal(stick(),7<<30),"")
        for key,value in [("tran","sata"),("tran","nvme"),("rm",False),("ro",True),("size",512),("disk-seq",None),
                          ("fstype","iso9660"),("mountpoints",["/"]),("pttype","gpt"),("label","BOOT"),("log-sec",4096)]:
            self.assertTrue(writer.refusal({**stick(),key:value},7<<30),key)
        part=dict(stick(),name="sdb1",type="part",parttype="0xc",fstype="vfat",start=2048)
        d=dict(stick(),pttype="dos",children=[part])
        self.assertFalse(writer.refusal(d,7<<30))
        for key,value in [("partflags","0x80"),("parttype","c12a7328"),("fstype","ntfs"),("children",[{}]),("mountpoints",["/boot"])]:
            self.assertTrue(writer.refusal(dict(d,children=[{**part,key:value}]),7<<30))

    def test_unmount_only_removable_user_media(self):
        p=dict(stick(),name="sdb1",type="part",parttype="0xc",fstype="vfat",mountpoints=["/run/media/guest/card"])
        d=dict(stick(),pttype="dos",children=[p])
        self.assertEqual(boot.unmountable(d,1<<30),"sdb1")
        for path in ("/boot","/","/home","/media","/usr","/boot/efi"):
            self.assertIsNone(boot.unmountable(dict(d,children=[dict(p,mountpoints=[path])]),1<<30))
        for key,value in (("tran","sata"),("rm",False),("children",[p,p]),("ro",True)):
            self.assertIsNone(boot.unmountable({**d,key:value},1<<30))

    def test_raw_copy_flush_and_corruption(self):
        data=image()
        sha=hashlib.sha256(data).hexdigest()
        output=io.BytesIO()
        def transfer(flush):
            writer.copy_and_verify(io.BytesIO(data),output,len(data),sha,lambda *a:None,flush)
        transfer(lambda f:None)
        self.assertEqual(output.getvalue(),data)
        def corrupt(file):
            file.seek(33)
            file.write(b"X")
        with self.assertRaises(ValueError):transfer(corrupt)
        with patch.object(writer.disks,"scan") as scan:
            with self.assertRaises(ValueError):writer.write_usb(io.BytesIO(data),len(data),"0"*64,"sdb","",lambda *a:None)
            scan.assert_not_called()

    def test_malformed_images_and_optical_only(self):
        for position in (0,446,510):
            data=bytearray(image())
            data[position]=0
            with self.assertRaises(boot.Invalid):boot.inspect(io.BytesIO(data),len(data))
        data=bytearray(image())
        data[512:520]=b"EFI PART"
        with self.assertRaises(boot.Invalid):boot.inspect(io.BytesIO(data),len(data))
        with self.assertRaises(boot.Invalid):boot.inspect(io.BytesIO(b""),0)

    def test_compression_checksum_and_discard(self):
        import bz2,gzip,lzma
        from compression import zstd
        with tempfile.TemporaryDirectory() as temp,patch.dict(os.environ,HOME=temp,PACIFIC_TEST="1"):
            home=Path(temp)/"Downloads";home.mkdir()
            data=image()
            c=boot.Controller()
            for suffix,compress in [("",lambda x:x),(".xz",lzma.compress),(".gz",gzip.compress),(".bz2",bz2.compress),(".zst",zstd.compress)]:
                path=home/("hybrid.iso"+suffix)
                path.write_bytes(compress(data))
                check=Path(str(path)+".sha256")
                check.write_text(hashlib.sha256(path.read_bytes()).hexdigest())
                with patch.object(boot.disks,"scan",return_value={"sdb":stick()}),patch.object(boot.subprocess,"Popen") as launch:
                    key=c.handle(b"list").splitlines()[1].split("\t")[1]
                    result=c.handle(b"inspect\t"+key.encode())
                    self.assertIn("Hybrid ISO",result)
                    self.assertEqual(os.fstat(c.snapshot.fileno()).st_nlink,0)
                    self.assertEqual(c.snapshot.read(),data)
                    before=c.snapshot
                    c.handle(("write\t"+c.token+"\tsdb\tERASE sdb").encode())
                    self.assertTrue(before.closed)
                    launch.assert_not_called()
                    check.write_text("0"*64)
                    c.handle(b"list")
                    self.assertIn("mismatch",c.handle(("inspect\t"+next(iter(c.images))).encode()))
                    self.assertIsNone(c.snapshot)
                path.unlink()
                check.unlink()
