from pathlib import Path
import os,subprocess,sys,shutil,tempfile,plistlib
os.chdir(Path(__file__).resolve().parent)
stage=Path(".build").resolve()
stage.mkdir(exist_ok=True)
def run(*args,**kwargs):subprocess.run(args,check=True,**kwargs)
def compile_tool(name,*files):
    if name=="keyring":files=(*files,*[x for x in subprocess.check_output(["pkg-config","--cflags","libsecret-1"],text=True).split() if x.startswith("-I")])
    run("swiftc","-O","-I","Tools",*files,"-o",stage/name)
def build(key):
    src=Path(key)
    meta=plistlib.loads((src/"Info.plist").read_bytes())
    name=meta["CFBundleName"]
    tools=[]
    if key=="Review":
        compile_tool("check-plan","Shared/Command.swift","Review/Audit.swift","Review/Plan.swift","Tools/Check.swift")
        tools=["check-plan"]
    if key=="Archive":
        compile_tool("archive-tool","Tools/Archive.swift","Shared/Command.swift","Archive/Entry.swift")
        tools=["archive-tool"]
    if key=="Passwords":
        compile_tool("keyring","Tools/Keyring.swift","Shared/Command.swift","Passwords/Item.swift")
        tools=["keyring"]
    web=key=="Claude"
    with tempfile.TemporaryDirectory(dir=stage) as temp:
        source=Path(temp)/name
        shutil.copytree(src,source)
        for file in Path("Shared").glob("*.swift"):shutil.copy(file,source)
        if web:shutil.copy("Web/Client.swift",source)
        import json
        strings=dict(name=name,build=meta["CFBundleVersion"],developer=meta["CFBundleDeveloperName"],version=meta["CFBundleShortVersionString"],credit=meta["NSHumanReadableCopyright"],identifier=meta["CFBundleIdentifier"])
        (source/"Product.swift").write_text("enum Product {\n"+"".join("static let "+k+" = "+json.dumps(v,ensure_ascii=False)+"\n" for k,v in strings.items())+"}\n")
        run("pacific","convert",source,"--out",temp,env=dict(os.environ,PACIFIC_APP_DEVELOPER=strings["developer"]))
        bundle=source.with_suffix(".app")
        contents=bundle/"Contents"
        info=contents/"Info.plist"
        m=plistlib.loads(info.read_bytes())
        assert m["CFBundleIdentifier"]==strings["identifier"]
        m.update(meta)
        m["PKConvertedFrom"]=str(src.resolve())
        info.write_bytes(plistlib.dumps(m))
        resources=contents/"Resources"
        (resources/"AppIcon.svg").unlink(missing_ok=True)
        run("rsvg-convert",src/"Icon.svg","-o",resources/"AppIcon.png")
        if web:
            client=stage/"libpacificweb.so"
            if not client.is_file() or client.stat().st_mtime < max(p.stat().st_mtime for p in [Path("Web/client.patch"),Path("Web/build.sh"),*Path("../web/engine").glob("*")]):
                run("bash","Web/build.sh")
            assert b"chat_web_v1" in client.read_bytes()
            lib=contents/"Frameworks/libpacificweb.so"
            lib.unlink()
            shutil.copy2(client,lib)
        if tools:
            (contents/"Helpers").mkdir(exist_ok=True)
            for t in tools:shutil.copy2(stage/t,contents/"Helpers")
        if key=="Review" and (stage/"Inventory.json").exists():
            shutil.copy(stage/"Inventory.json",resources)
        target=stage/bundle.name
        if target.exists():shutil.rmtree(target)
        bundle.rename(target)
        print(target)
for key in sys.argv[1:] or ["Review","Archive","Passwords","Claude"]:build(key)
