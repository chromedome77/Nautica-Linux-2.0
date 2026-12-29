#!/usr/bin/python3 -IB
"""Build in a temporary folder. Keep the shared SDK libraries untouched."""
from pathlib import Path
import json, os, plistlib, shutil, subprocess, sys, tempfile

here = Path(__file__).resolve().parent
bridge = Path(sys.argv[1]).resolve()
output = Path(sys.argv[2]).resolve()
output.mkdir(exist_ok=True)
meta = plistlib.loads((here/"App/Info.plist").read_bytes())
name = meta["CFBundleName"]
target = output/(name+".app")
if target.exists():
    raise FileExistsError(target)
with tempfile.TemporaryDirectory(dir=output) as tmp:
    root = Path(tmp)
    engine = root/"Engine"
    engine.mkdir()
    for f in ("build.sh","pacificweb.h","webkit.cc"):
        shutil.copyfile(bridge/f,engine/f)
    subprocess.run(["sha256sum","-c",here/"engine.sha256"],cwd=engine,check=True)
    subprocess.run(["bash","build.sh"],env=dict(os.environ,STRICT="-DSTRICT"),cwd=engine,check=True)
    src = root/name
    shutil.copytree(here/"App",src)
    (src/"Info.plist").write_bytes(plistlib.dumps(dict(meta,CFBundleDisplayName=name)))
    fields = dict(name=name,build=meta["CFBundleVersion"],developer=meta["CFBundleDeveloperName"],
                  version=meta["CFBundleShortVersionString"],credit=meta["NSHumanReadableCopyright"],identifier=meta["CFBundleIdentifier"])
    (src/"Product.swift").write_text("enum Product {\n"+"".join(f"static let {k} = {json.dumps(v,ensure_ascii=False)}\n" for k,v in fields.items())+"}\n")
    # Pacific's default PacificWeb linker forces libcef into the process even with a private engine.
    # Select the pinned engine for this conversion only. Keep the normal Swift app packaging.
    sys.path.insert(0, "/usr/lib/pacific-shell")
    from pacifickit import swiftapps
    class WebKit(swiftapps.Kit):
        def engine(self, files):
            return ["-lPacificWeb", engine/".build/libpacificweb.so"]
    swiftapps.Kit = WebKit
    report = swiftapps.convert(src,out=root)
    if report["left"]:
        raise RuntimeError(report["left"])
    app = root/target.name
    contents = app/"Contents"
    plist = contents/"Info.plist"
    generated = plistlib.loads(plist.read_bytes())
    generated.update(meta,PKConvertedFrom="ChatGPT Swift")
    plist.write_bytes(plistlib.dumps(generated))
    lib = contents/"Frameworks/libpacificweb.so"
    lib.unlink()  # pacific convert shares the SDK inode
    shutil.copy2(engine/".build/libpacificweb.so",lib)
    (contents/"Frameworks/pacificweb-helper").unlink(missing_ok=True)
    (contents/"Resources/AppIcon.svg").unlink(missing_ok=True)
    subprocess.run(["rsvg-convert",src/"Icon.svg","-o",contents/"Resources/AppIcon.png"],check=True)
    libs = subprocess.check_output(["ldd",contents/"Linux"/name],text=True)
    assert "not found" not in libs and "libwebkit2gtk-4.1.so" in libs and "libcef.so" not in libs
    loaded = next(line.split(" => ")[1].rsplit(" (",1)[0] for line in libs.splitlines() if line.startswith("\tlibpacificweb.so "))
    assert lib.samefile(loaded)
    subprocess.run(["pacific","build",app,"--json"],check=True)
    app.rename(target)
    print(target)
