"""Build the standalone app, keeping Pacific's libraries and other converted apps untouched."""
from pathlib import Path
import json, os, plistlib, shutil, subprocess, tempfile

os.chdir(Path(__file__).resolve().parent)
cargo = shutil.which("cargo") or Path.home()/".cargo/bin/cargo"
subprocess.run([cargo,"build","--locked","--offline","--release"],cwd="Core",check=True)
Path("Stage").mkdir(exist_ok=True)
output = Path("Stage/Tern.app")
source = plistlib.loads(Path("App/Info.plist").read_bytes())
with tempfile.TemporaryDirectory(dir="Stage") as tmp:
    subprocess.run(["pacific","convert","App","--out",tmp],check=True,
                   env=dict(os.environ, PACIFIC_APP_DEVELOPER=source["CFBundleDeveloperName"]))
    app = Path(tmp)/"Tern.app"
    contents = app/"Contents"
    plist = contents/"Info.plist"
    info = plistlib.loads(plist.read_bytes())
    assert info["CFBundleIdentifier"] == source["CFBundleIdentifier"]
    info.update(source)
    info.pop("PKConvertedFrom",None)
    plist.write_bytes(plistlib.dumps(info))
    shutil.copyfile("App/Resources/AppIcon.png", contents/"Resources/AppIcon.png")
    (contents/"Resources/AppIcon.svg").unlink(missing_ok=True)
    shutil.copyfile("Resources/trackers.txt",contents/"Resources/trackers.txt")
    shutil.copyfile("Resources/Windows.js",contents/"Resources/Windows.js")
    shutil.copytree("Resources/Extensions",contents/"Resources/Extensions")
    packages = json.loads(subprocess.check_output([cargo,"metadata","--locked","--offline","--format-version","1",
        "--filter-platform","x86_64-unknown-linux-gnu"],cwd="Core"))["packages"]
    with (contents/"Resources/Rust acknowledgements.txt").open("w") as notices:
        for package in packages:
            if not package["source"]:continue
            print(package["name"],package["version"],package["license"],file=notices)
            print(package["repository"] or "",file=notices)
            for entry in sorted(Path(package["manifest_path"]).parent.iterdir()):
                if entry.is_file() and entry.name.upper().startswith(("LICENSE","COPYING","NOTICE")):
                    print(entry.read_text(errors="replace"),file=notices)
            print(file=notices)
    shutil.copy2("Core/target/release/libtern_core.so",contents/"Frameworks/libtern_core.so")
    shutil.copy2("Core/target/release/tern-reader",contents/"Linux/tern-reader")
    shutil.copy2("Tools/tern-windows",contents/"Linux/tern-windows")
    client = contents/"Frameworks/libpacificweb.so"
    # pacific convert uses hard links to share unmodified libraries.
    client.unlink()
    shutil.copy2(".build/libpacificweb.so",client)
    libs = subprocess.check_output(["ldd",contents/"Linux/Tern"],text=True,env=dict(os.environ,LD_LIBRARY_PATH=os.path.abspath(".engine/root/usr/lib")))
    assert "not found" not in libs
    loaded = next(s.split(" => ")[1].rsplit(" (",1)[0] for s in libs.splitlines() if s.startswith("\tlibpacificweb.so "))
    assert client.samefile(loaded)
    if output.exists(): shutil.rmtree(output)
    app.rename(output)
print(output.resolve())
