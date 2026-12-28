"""Build the separate read-only rescue volume. No accounts or profiles from the host."""
from pathlib import Path
import hashlib
import shutil
import subprocess as sp
import sys
import tempfile
import tarfile
sys.path.insert(0,str(Path(__file__).resolve().parent))
from build import copy,write,closure,ENV

MODEL="3d0b790534fe4b79525fc3692950408dca41171676ed7e21db57af5c65ef6ab6"


def create(output):
    output=output.resolve()
    with tempfile.TemporaryDirectory(dir=output.parent) as work:
        root=Path(work)
        tern=Path.home()/"Applications/Tern.app"
        copy(tern,root/"Tern.app")
        for folder in (root/"Tern.app",*(root/"Tern.app").rglob("*")):
            if folder.is_symlink():
                raise ValueError("Unexpected app link")
            folder.chmod(0o755 if folder.is_dir() or folder.stat().st_mode&0o111 else 0o644)
        commands=["foot","wl-copy","wl-paste","nano","curl","ip","jq"]
        for name in commands:
            copy(Path("/usr/bin")/name,root/"bin"/name)
        for path in ("usr/share/fonts/TTF/JetBrainsMono-Regular.ttf","usr/share/terminfo/f/foot",
                     "usr/share/terminfo/x/xterm-256color","usr/share/terminfo/l/linux","usr/share/glib-2.0/schemas/gschemas.compiled",
                     "etc/ssl/certs/ca-certificates.crt","usr/share/mime/mime.cache","usr/share/X11/locale/locale.alias"):
            copy(Path("/")/path,root/path)
        runner=Path("/usr/lib/ollama/llama-server")
        copy(runner,root/"bin/llama-server")
        for lib in runner.parent.glob("libggml-cpu-*.so"):
            copy(lib,root/"bin"/lib.name)
        app=tern/"Contents/Linux"
        libs=closure(root,[Path("/usr/bin")/p for p in commands]+[runner,app/"Tern",app/"tern-reader"],tern)
        source=Path.home()/"Projects/NauticaOS/Installers/1.3.0/pacific-ai-model.tar"
        with tarfile.open(source) as t:
            with t.extractfile("blobs/sha256-"+MODEL) as blob, (root/"qwen.gguf").open("xb") as out:
                shutil.copyfileobj(blob,out)
        with (root/"qwen.gguf").open("rb") as f:
            if hashlib.file_digest(f,"sha256").hexdigest()!=MODEL:
                raise ValueError("Unexpected model")
        for name in ("ai","browser"):
            copy(Path(__file__).with_name("tools")/name,root/"bin"/name)
        with output.open("xb") as f:
            f.truncate(3<<30)
        sp.run(["mkfs.ext4","-q","-F","-L","NAUTICA-TOOLS","-E","root_owner=0:0","-d",root,output],check=True,env=ENV)
        with output.open("rb") as f:
            output.with_suffix(".sha256").write_text(hashlib.file_digest(f,"sha256").hexdigest()+"\n")
        print(len(libs),"runtime dependencies")


if __name__=="__main__":
    create(Path(sys.argv[1]))
