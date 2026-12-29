from pathlib import Path
import os, sys, pty, subprocess as sp, json, tempfile, zipfile, hashlib, plistlib, struct, gzip, shutil

root=Path(__file__).resolve().parents[1]
apps=Path(sys.argv[1]).absolute() if len(sys.argv)>1 else root/".build"
roller=apps/"Roller.app/Contents/Helpers/worker"
ppm=apps/"Pacific Installer.app/Contents/Helpers/worker"

def tool(*args,fail=False,home=None):
    p=sp.run(args,capture_output=True,env=dict(os.environ,HOME=str(home)) if home else None,timeout=150)
    assert bool(p.returncode)==fail,(args,p.returncode,p.stdout[:320],p.stderr[:750])
    return p.stdout

def rpm(path,tree):
    # Minimal v3 lead and headers around a gzip-compressed newc desktop payload.
    lead=struct.pack(">4sBBHH66sHH16s",bytes.fromhex("edabeedb"),3,0,0,1,b"nautica-demo-1.0-1",1,5,b"")
    def header(tags):
        data=bytearray();index=bytearray()
        for tag,text in tags:
            index.extend(struct.pack(">IIII",tag,6,len(data),1))
            data.extend(text.encode()+b"\0")
        return bytes.fromhex("8eade80100000000")+struct.pack(">II",len(tags),len(data))+index+data
    archive=tool("bsdtar","-c","--format=newc","-C",tree,"usr")
    path.write_bytes(lead+header([])+header([(1000,"nautica-demo"),(1001,"1.0"),(1002,"1"),(1021,"linux"),(1022,"x86_64"),(1124,"cpio"),(1125,"gzip")])+gzip.compress(archive))

def packages(folder):
    data=folder/"files"
    program=data/"usr/bin/demo"
    launcher=data/"usr/share/applications/nautica-demo.desktop"
    for f in (program,launcher):f.parent.mkdir(parents=True)
    shutil.copy("/usr/bin/true",program)
    launcher.write_text("[Desktop Entry]\nName=Sample App\nType=Application\nExec=demo %F\n")
    meta=folder/"meta";meta.mkdir()
    (meta/"control").write_text("Package: sample\nVersion: 1.2.0\nArchitecture: amd64\nDepends: libc6\nDescription: Test fixture\n")
    (folder/"debian-binary").write_bytes(b"2.0\n")
    tool("bsdtar","-czf",folder/"control.tar.gz","-C",meta,".")
    tool("bsdtar","-czf",folder/"data.tar.gz","-C",data,".")
    tool("ar","rc",folder/"sample.deb",folder/"debian-binary",folder/"control.tar.gz",folder/"data.tar.gz")
    rpm(folder/"sample.rpm",data)
    (data/".PKGINFO").write_text("pkgname = sample\npkgver = 1.2.0-1\ndepend = glibc\n")
    def pkg():tool("bsdtar","-caf",folder/"sample.pkg.tar.zst","-C",data,".")
    pkg()
    return data,program,launcher,pkg

def test(work):
    for key,app in [('Roller','Roller'),('Installer','Pacific Installer')]:
        expected=plistlib.loads((root/key/"Info.plist").read_bytes())
        actual=plistlib.loads((apps/(app+".app/Contents/Info.plist")).read_bytes())
        for k,v in expected.items():assert actual[k]==v,k
    src=work/"Folder";src.mkdir()
    (src/"α.txt").write_text("one")
    (src/"empty").mkdir()
    text=work/"Two.txt";text.write_text("two")
    for i,ext in enumerate(("zip","7z","tar","tar.xz","tar.gz","tar.zst")):
        file=work/("Sample."+ext)
        tool(roller,"create",file,src,text)
        entries=json.loads(tool(roller,"list",file))
        assert len(entries)==4,entries
        tool(roller,"test",file)
        dest=work/("out"+str(i))
        tool(roller,"extract",file,dest,"Folder")
        assert (dest/"Folder/α.txt").read_text()=="one" and not (dest/"Two.txt").exists()
        tool(roller,"extract",file,dest,fail=True)
        tool(roller,"create",file,text,fail=True)
        other=work/("all"+str(i))
        tool(roller,"extract",file,other)
        assert (other/"Two.txt").read_text()=="two"
    for name in ("/tmp/escape","../escape","foo/../../escape","a\\..\\..\\escape"):
        with zipfile.ZipFile(work/"bad.zip","w") as archive:archive.writestr(name,b"bad")
        tool(roller,"extract",work/"bad.zip",work/"outside",fail=True)
        assert not (work/"outside").exists()
    (work/"bad.zip").write_bytes(b"broken")
    tool(roller,"test",work/"bad.zip",fail=True)
    (src/"s").symlink_to(text)
    tool(roller,"create",work/"link.zip",src,fail=True)
    print("Roller passed six formats, Unicode, selection, duplicates, links, traversal and damage.",flush=True)
    data,program,launcher,pkg=packages(work)
    for kind,ext in (("Debian","deb"),("RPM","rpm"),("Pacman","pkg.tar.zst")):
        file=work/("sample."+ext)
        p=json.loads(tool(ppm,"inspect",file))
        assert p["format"]==kind and p["program"]=="usr/bin/demo"
        assert p["checksum"]==hashlib.sha256(file.read_bytes()).hexdigest()
        out=work/(kind+".ppm")
        tool(ppm,"pack",file,"old",out,fail=True)
        tool(ppm,"pack",file,p["checksum"],out)
        record=json.loads(tool(ppm,"inspect",out))
        assert record["name"]=="Sample App" and record["format"]=="Pacific"
        home=work/kind;home.mkdir()
        tool(ppm,"install",out,"old",home=home,fail=True)
        bundle=Path(tool(ppm,"install",out,record["checksum"],home=home).decode())
        assert bundle==home/"Applications/Sample App.app"
        assert (bundle/"Contents/MacOS/App").read_bytes()==program.read_bytes()
        assert plistlib.loads((bundle/"Contents/Info.plist").read_bytes())["CFBundleExecutable"]=="App"
        tool(ppm,"install",out,record["checksum"],home=home,fail=True)
        assert len(list((home/".local/share/applications").glob("*.desktop")))==1
        print(kind,"to PPM and disposable installation passed",flush=True)
    command=work/"Host.ppm"
    tool(ppm,"build",work/"sample.deb",command)
    assert json.loads(tool(ppm,"inspect",command))["method"]=="Imported binary"
    home=work/"Host";home.mkdir()
    for reply in ("n","y"):
        master,slave=pty.openpty()
        try:
            os.write(master,(reply+"\n").encode())
            result=sp.run([ppm,"install",command],stdin=slave,capture_output=True,timeout=10,env=dict(os.environ,HOME=str(home)))
            assert b"Unverified publisher" in result.stdout and result.returncode==int(reply=="n")
            assert (home/"Applications/Sample App.app/Contents/MacOS/App").is_file()==(reply=="y")
        finally:
            os.close(master);os.close(slave)
    print("Interactive decline and install passed in a disposable home.",flush=True)
    for path in ("etc/config","boot/item","usr/lib/systemd/user/demo.service","usr/bin/other",".INSTALL","usr/share/polkit-1/actions/X.policy"):
        item=data/path;item.parent.mkdir(exist_ok=True,parents=True);item.write_text("blocked");pkg()
        tool(ppm,"inspect",file,fail=True);item.unlink()
    launcher.write_text("[Desktop Entry]\nType=Application\nName=Demo\nExec=demo --launch\n")
    pkg();tool(ppm,"inspect",file,fail=True)
    launcher.unlink();pkg();tool(ppm,"inspect",file,fail=True)
    print("Rejected system content, hooks, extra commands, custom launcher arguments and missing desktop files.",flush=True)

if __name__=="__main__":
    with tempfile.TemporaryDirectory() as folder:test(Path(folder))
