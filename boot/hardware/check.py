"""Boot both profiles and the EFI image. Only temporary sentinel disks are writable."""
import argparse
import hashlib
import json
import os
from pathlib import Path
import shutil
import socket
import subprocess as sp
import sys
import tempfile
import time

sys.path.insert(0,str(Path(__file__).resolve().parents[1]))
from check import Guest,require


class Workstation(Guest):
    def boot(self,mode,tag,net=False,plain=False):
        self.serial=self.proof/(tag+".log")
        self.tag=tag
        (self.root/"monitor").unlink(missing_ok=True)
        (self.root/"input").unlink(missing_ok=True)
        rt=self.runtime
        cmd=[rt/"bin/ld-linux-x86-64.so.2","--inhibit-cache","--library-path",rt/"lib",
             rt/"bin/qemu-system-x86_64","-no-user-config","-L",rt/"firmware","-machine","q35",
             "-accel","kvm","-cpu","host","-smp","20","-m","6144","-display","none","-nic","none",
             "-serial","stdio","-no-reboot","-qmp","unix:input,server=on,wait=off","-monitor","unix:monitor,server=on,wait=off","-vga","std",
             "-device","qemu-xhci,id=xhci","-device","usb-kbd,bus=xhci.0","-device","usb-tablet,bus=xhci.0",
             "-drive","file=nvme.raw,if=none,format=raw,id=ssd","-device","nvme,serial=NAUTICATEST,drive=ssd",
             "-drive","file=sata.raw,if=none,format=raw,id=hdd","-device","ide-hd,drive=hdd,bus=ide.0"]
        if tag=="efi":
            shutil.copyfile(rt/"firmware/OVMF_VARS.4m.fd",self.root/"vars")
            cmd+=["-drive","if=pflash,readonly=on,format=raw,file="+str(rt/"firmware/OVMF_CODE.4m.fd").replace(",",",,"),
                  "-drive","if=pflash,format=raw,file=vars","-drive","if=none,id=esp,format=raw,readonly=on,file=efi.img","-device","virtio-blk-pci,drive=esp,bootindex=1"]
        else:
            cmd+=["-kernel","linux" if mode=="normal" else "linux-lts","-initrd","initrd" if mode=="normal" else "recovery-initrd",
                  "-append","console=ttyS0,115200 quiet panic=1 nautica.proof=1 nautica.mode="+mode]
        print("Boot",tag,flush=True)
        with self.serial.open("xb") as out:
            self.proc=sp.Popen(cmd,cwd=self.root,stdout=out,stderr=sp.STDOUT,env={"QEMU_MODULE_DIR":str(rt/"modules")})

    def login(self,number):
        if number!=10 or self.tag!="main":return super().login(number)
        self.key("a")
        one=self.shot("one")
        self.key("backspace")
        empty=self.shot("erased")
        require(one.crop((470,460,750,496)).tobytes()!=empty.crop((470,460,750,496)).tobytes(),"No typing feedback")
        self.text(self.code)
        with socket.socket(socket.AF_UNIX) as q:
            q.settimeout(5)
            q.connect(str(self.root/"input"))
            io=q.makefile('rwb',0)
            assert "QMP" in json.loads(io.readline())
            def call(name,**args):
                io.write(json.dumps(dict(execute=name,arguments=args)).encode()+b"\n")
                while True:
                    r=json.loads(io.readline())
                    if "event" not in r:break
                assert "return" in r,r
            call("qmp_capabilities")
            call("input-send-event",events=[dict(type="abs",data=dict(axis=k,value=v)) for k,v in (("x",20327),("y",19580))])
            time.sleep(.4)
            self.shot("typed")
            call("input-send-event",events=[dict(type="btn",data=dict(button="left",down=True))])
            time.sleep(.25)
            call("input-send-event",events=[dict(type="btn",data=dict(button="left",down=False))])
            io.close()
        self.wait("SIGNED IN 10",timeout=6)

    def verify(self,release):
        log=self.log()
        for match in ("NAUTICA "+release,"KEYBOARD USB","DEVICE CPUs online 0-19","DEVICE block   nvme0n1",
                      "DEVICE block   sda","DEVICE RAM session. No system disk mounted."):
            require(match in log,match)
        require(" unavailable" not in log and "SYSTEM verified" not in log,"Driver or isolation failure")


if __name__=="__main__":
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument("directory",type=Path)
    parser.add_argument("proof",type=Path)
    parser.add_argument("--runtime",type=Path,default=Path.home()/"Downloads/Pacific Arch Desktop VM/runtime")
    args=parser.parse_args()
    args.proof.mkdir(mode=0o700)
    with tempfile.TemporaryDirectory() as temp:
        folder=Path(temp)
        source=args.directory.resolve()
        record=json.loads((source/"inventory.json").read_text())
        for name,digest in record["digests"].items():
            with (source/name).open("rb") as f:
                require(hashlib.file_digest(f,"sha256").hexdigest()==digest,"Checksum "+name)
            (folder/("efi.img" if name.endswith(".img") else name)).symlink_to(source/name)
        shutil.copyfile(source/"guest-code",folder/"guest-code")
        disks={folder/name:os.urandom(8<<20) for name in ("sata.raw","nvme.raw")}
        for disk,data in disks.items(): disk.write_bytes(data)
        guest=Workstation(folder,args.runtime.resolve(),args.proof.resolve())
        try:
            for mode,tag in [("normal","main"),("backup","lts"),("normal","efi")]:
                guest.start(mode,tag,negative=tag=="main",login_timeout=55,desktop_pattern="Swift shell" if tag=="efi" else "first frame")
                guest.verify(record["kernels"]["linux" if mode=="normal" else "linux-lts"])
                # Non-instrumented EFI boots announce Swift before presentation.
                for _ in range(35):
                    frame=guest.shot("desktop")
                    if frame.convert("L").getextrema()[1]>150 and frame.getcolors(512) is None:
                        break
                    time.sleep(.2)
                else: raise RuntimeError("Desktop never presented")
                guest.vt(1)
                guest.login(1)
                guest.key("4",.4)
                guest.shot("devices")
                guest.key("q")
                guest.shutdown(volume=False)
                for disk,data in disks.items(): require(disk.read_bytes()==data,"Changed "+disk.name)
        finally:
            guest.stop()
    print("Hardware boot suite passed")
