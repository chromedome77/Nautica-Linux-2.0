"""Read-only smoke test. Run after building in a temporary directory."""
import json,os,plistlib,subprocess,sys,tempfile
from pathlib import Path
app=Path(sys.argv[1]).resolve()/"Contents"
meta=plistlib.loads((app/"Info.plist").read_bytes())
assert meta["CFBundleDeveloperName"]=="User 0101 + Codex"
assert (meta["CFBundleShortVersionString"],meta["CFBundleVersion"])==("1.4.0","5")
exe=app/"MacOS"/meta["CFBundleExecutable"]
assert plistlib.loads(subprocess.check_output([exe,"--pacific-app-info"])).items()<=meta.items()
with tempfile.TemporaryDirectory() as home:
    cmd=[app/"Helpers/package-review"]
    env=dict(os.environ,HOME=home)
    raw=json.loads(subprocess.check_output(cmd+["--show"],env=env))
    for program in [app/"Linux"/meta["CFBundleExecutable"],cmd[0],app/"Helpers/package-maintain",app/"Helpers/repack"]:
        with program.open("rb") as f:assert f.read(5)==b"\x7fELF\x02"
    assert raw["processes"]["names"]==[]
    proc=json.loads(subprocess.check_output(cmd+["--processes"],env=env))
    assert proc["native"]>0 and min(proc[k] for k in ["small","unknown","kernel"])>=0
    assert len(proc["names"])<=proc["small"]
    installed={i["name"] for i in raw["rows"] if i["scope"]=="Installed"}
    assert installed==set(subprocess.check_output(["/usr/bin/pacman","-Qq"],text=True).splitlines())
    pending={p["name"] for p in raw["rows"] if p["scope"]=="Pending"}
    for p in raw["rows"]:
        if p["scope"]=="Config":continue
        if p["name"].startswith("lib32-"):assert isinstance(p["compat"],list)
        assert set(p["users"]) <= (pending if p["scope"]=="Pending" and not p["before"] else installed)
        assert p["runtimeChecked"] and len(set(p["missing"]))==len(p["missing"])
        assert not set(p["covered"]) & set(p["runtimeMissing"])
        if p["scope"]=="Installed":
            assert p["role"] in {"Explicit","Dependency"} and not p["covered"]
            assert set(p["users"]+p["optionalUsers"])<=installed
    config={i["name"] for i in raw["rows"] if i["scope"]=="Config"}
    assert {"/etc/pacman.conf","/usr/bin/pacman","/etc/makepkg.conf"}<=config
    assert not raw["full"] and not raw["feeds"]["arch"] and not raw["feeds"]["kev"]
    assert subprocess.run(cmd+["--preflight",str(raw["at"])],env=env,stderr=subprocess.PIPE).returncode!=0
    assert subprocess.run(cmd+["--install"],env=env,stderr=subprocess.PIPE).returncode!=0
    target=next(p for p in raw["rows"] if p["scope"]=="Installed" and p["name"]==("gtk4" if "gtk4" in installed else "pacman"))
    preview=json.loads(subprocess.check_output(cmd+["--impact",target["name"],target["version"]],env=env))
    expected=subprocess.check_output(["/usr/bin/pacman","--print","--remove","--cascade","--print-format","%n","--",target["name"]],text=True).splitlines()
    assert set(preview["affected"])==set(expected)
    assert all(entry["package"] in expected for entry in preview["direct"]+preview["indirect"])
    for arg in ["--help","../fake",target["name"]]:
        assert subprocess.run(cmd+["--impact",arg,"invalid-version"],env=env,stderr=subprocess.PIPE).returncode!=0
    assert subprocess.run(cmd+["--ask"],input=b"{}",env=env,stderr=subprocess.PIPE).returncode!=0
    maintain=[app/"Helpers/package-maintain","--preview"]
    refused=[["remove","--help","1-1"],["disable","extra","0"*64]]
    if target["users"]:refused.append(["remove",target["name"],target["version"]])
    for args in refused:
        assert subprocess.run(maintain+args,env=env,stderr=subprocess.PIPE).returncode!=0
    print("Metadata, navigation targets, inventory, impact and invalid request refusals passed")
