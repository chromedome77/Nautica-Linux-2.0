"""Check the package with the same Naut that ships in this collection."""
import json, os, shutil, subprocess, tarfile, tempfile
from pathlib import Path

root=Path(__file__).resolve().parent
with tempfile.TemporaryDirectory() as work:
    home=Path(work)
    library=home/"library"
    library.mkdir()
    for name in ("naut","catalog.json","repo.conf","repository.py"):
        shutil.copy(root.parent/"Naut"/name,library)
    def call(*args,ok=True):
        result=subprocess.run(args,env=dict(os.environ,HOME=str(home)),text=True,capture_output=True)
        assert (result.returncode==0)==ok,result
        return result.stdout
    package=library/"Packages/hydra.tar.zst"
    catalog=library/"catalog.json"
    original=json.loads(catalog.read_bytes())
    call(root/"pack",library)
    updated=json.loads(catalog.read_bytes())
    entry=updated["packages"].pop("hydra")
    assert original==updated
    with tarfile.open(package,"r:zst") as files:
        assert files.getnames()==entry["targets"]
        cmd=files.getmember(entry["links"]["hydra-headless"])
        assert cmd.isfile() and cmd.mode==0o755
        assert files.extractfile(cmd).read()==(root/"hydra-headless").read_bytes()
    first=package.read_bytes()
    call(root/"pack",library)
    assert package.read_bytes()==first
    call(library/"naut","check","hydra")
    assert "INSTALL hydra " in call(library/"naut","--dry-run","install","hydra-headless")
    package.write_bytes(first+b"x")
    call(library/"naut","check","hydra",ok=False)
    call(root/"pack",library,ok=False)
    package.write_bytes(first)
    catalog.write_bytes(catalog.read_bytes()+b" ")
    call(root/"pack",library,ok=False)
    print("Hydra package, contents, repeatability, dry run and tamper refusals passed")
