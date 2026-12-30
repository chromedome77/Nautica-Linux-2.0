"""Boot a disposable NVMe installation behind the real Desk and local PAM prompt."""
from pathlib import Path
import argparse,os,secrets,shutil,socket,subprocess as sp,sys,tempfile,time,uuid
sys.path.insert(0,str(Path(__file__).resolve().parents[1]))
from check import Guest,require
from startup.preview import checked,command

def run(preview,runtime,proof,console=False,primary=False):
    proof.mkdir(mode=0o700)
    with tempfile.TemporaryDirectory() as tmp:
        root=Path(tmp)
        part,vol=str(uuid.uuid4()),str(uuid.uuid4())
        password=secrets.token_hex(6)
        hashed=sp.check_output(["openssl","passwd","-6","-stdin"],input=password+"\n",text=True).strip()
        disk=root/"nvme.raw"
        with disk.open("xb") as f:f.truncate(68<<20)
        sp.run(["sfdisk","--quiet",disk],input=f"label: gpt\nstart=2048, size=131072, uuid={part}\n",text=True,check=True)
        fs=root/"test.ext4"
        sp.run(["mkfs.ext4","-q","-U",vol,fs,"64M"],check=True)
        commands=["mkdir /etc","set_inode_field /etc uid 0"]
        for name,data in (("passwd","root:x:0:0::/root:/bin/bash\nrepair:x:1000:1000::/:/bin/bash\nnormal:x:1001:1001::/:/bin/bash\n"),
                          ("group","root:x:0:\nwheel:x:998:repair\n"),("shadow","root:!:::::::\nrepair:"+hashed+":::::::\nnormal:"+hashed+":::::::\n")):
            (root/name).write_text(data)
            commands+=["write "+name+" /etc/"+name,"set_inode_field /etc/"+name+" uid 0"]
        sp.run(["debugfs","-w","-f","-",fs],input="\n".join(commands)+"\n",text=True,check=True,cwd=root,stdout=sp.DEVNULL)
        with disk.open("r+b") as f,fs.open("rb") as source:
            f.seek(1<<20);shutil.copyfileobj(source,f)
        original=disk.read_bytes()
        target=root/"boot.img"
        shutil.copyfile(checked(preview),target)
        fat=str(target)+"@@1M"
        conf=root/"test.conf"
        conf.write_text("title Test recovery\nlinux /linux-lts\ninitrd /recovery-initrd\noptions console=tty0 console=ttyS0,115200 quiet loglevel=3 nautica.mode=desk nautica.arch="+part+","+vol+(" nautica.boot=plain" if console else "")+"\n")
        if primary:
            conf.write_text(conf.read_text().replace("/linux-lts","/linux").replace("/recovery-initrd","/initrd"))
        sp.run(["mcopy","-o","-i",fat,conf,"::/loader/entries/startup.conf"],check=True)
        g=Guest(root,runtime,proof,public=True)
        g.tag="repair"
        g.serial=proof/"repair.log"
        cmd=command(runtime,target,root,True)+["-drive","file=nvme.raw,if=none,format=raw,id=ssd","-device","nvme,serial=NAUTICATEST,drive=ssd"]
        try:
            with g.serial.open("xb") as log:
                g.proc=sp.Popen(cmd,cwd=root,env={"QEMU_MODULE_DIR":str(runtime/"modules")},stdout=log,stderr=sp.STDOUT)
            g.wait("RAM DESK UID 1000",timeout=50)
            g.sock=socket.socket(socket.AF_UNIX)
            g.sock.settimeout(5)
            g.sock.connect(str(root/"monitor"));g.prompt()
            time.sleep(1)
            g.shot("welcome")
            def enter(value,delay=.35):
                g.text(value);g.key("ret",delay)
            g.key("7",.55)
            enter("id")
            enter("lsblk")
            g.shot("bash")
            enter("exit",.6)
            g.key("a",.7);g.shot("login")
            for login,secret in (("repair","invalid"),("normal",password)):
                start=len(g.log())
                enter(login);enter(secret)
                g.wait("REPAIR DENIED",start,timeout=8)
                g.wait("RAM DESK UID 1000",g.log().index("REPAIR DENIED",start))
                require(disk.read_bytes()==original,"Unconfirmed login wrote to disk")
                time.sleep(.6);g.key("a",.7)
            enter("repair");enter(password)
            g.wait("REPAIR READY",timeout=8)
            time.sleep(.4)
            enter("id")
            enter("findmnt /mnt")
            enter("echo verified > /mnt/proof")
            g.shot("mounted")
            enter("exit")
            g.wait("REPAIR END")
            g.wait("RAM DESK UID 1000",g.log().index("REPAIR END"))
            time.sleep(.6);g.shot("returned");g.shutdown(menu=True,volume=False)
            fs.write_bytes(disk.read_bytes()[1<<20:65<<20])
            sp.run(["e2fsck","-fn",fs],check=True)
            require(sp.check_output(["debugfs","-R","cat /proof",fs])==b"verified\n","Missing persistent write")
        finally:g.stop()
        print("Bash, failed login disk isolation, authenticated repair, sync, shutdown and ext4 readback passed")

if __name__=="__main__":
    p=argparse.ArgumentParser(description=__doc__)
    for name in ("preview","runtime","proof"):p.add_argument(name,type=Path)
    p.add_argument("--console",action="store_true")
    p.add_argument("--primary",action="store_true")
    a=p.parse_args()
    run(a.preview.resolve(),a.runtime.resolve(),a.proof.resolve(),a.console,a.primary)
