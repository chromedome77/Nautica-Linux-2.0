from pathlib import Path
import sys,tempfile,subprocess,tarfile,zipfile,io
binary=Path(sys.argv[1] if len(sys.argv)>1 else ".build/archive-tool").resolve()
def run(*args,success=True):
    p=subprocess.run([binary,*args],capture_output=True,text=True,timeout=10)
    assert (p.returncode==0)==success,(args,p.stdout,p.stderr)
    return p.stdout
with tempfile.TemporaryDirectory() as folder:
    d=Path(folder)
    a=d/"- ☕.txt";a.write_text("test")
    b=d/"Guest";b.mkdir();(b/"Zero").touch()
    for suffix in ("zip","tar.gz"):
        z=d/("A."+suffix)
        run("create",z,a,b)
        assert "Zero" in run("list",z)
        run("create",z,a,success=False)
        out=d/("unpacked "+suffix)
        run("extract",z,out)
        assert (out/a.name).read_bytes()==a.read_bytes() and (out/"Guest/Zero").is_file()
        run("extract",z,out,success=False)
        assert (out/a.name).read_bytes()==a.read_bytes()
    for name in ["../escaped","/absolute","a/../../escaped","a\\..\\bad","file","sym","hard","fifo","file/nested"]:
        with tarfile.open(d/"fixture.tar","w") as t:
            t.add(a,arcname="file")
            f=tarfile.TarInfo(name)
            if name in ("sym","hard","fifo"):
                f.type={"sym":tarfile.SYMTYPE,"hard":tarfile.LNKTYPE,"fifo":tarfile.FIFOTYPE}[name];f.linkname="../escaped"
            t.addfile(f,io.BytesIO())
        run("extract",d/"fixture.tar",d/"fail",success=False)
        assert not (d/"fail").exists() and not (d/"escaped").exists()
    run("list",a,success=False)
    print("ZIP, tar.gz, Unicode, folders, conflicts, corruption, links, traversal and partial failure passed")
