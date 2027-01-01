from pathlib import Path
import os,sys,subprocess as sp,shutil,tempfile,plistlib,json
os.chdir(Path(__file__).parent)
out=Path(".build").resolve()
out.mkdir(exist_ok=True)
def run(*cmd):sp.run(cmd,check=True)
for key in sys.argv[1:] or ("Roller","Installer","PlistExplorer"):
    folder=Path(key)
    info=plistlib.loads((folder/"Info.plist").read_bytes())
    name=info["CFBundleName"]
    with tempfile.TemporaryDirectory(dir=out) as parent:
        source=Path(parent)/name
        shutil.copytree(folder,source)
        shutil.copy("Shared/Tools.swift",source)
        module=Path("../sdk/PacificApp").resolve()
        ident=[info["CFBundle"+field] for field in ("Name","Identifier","DeveloperName","ShortVersionString")]
        (source/"Product.swift").write_text(
            'import PacificApp\nlet product = AppIdentity(%s, identifier: %s, developer: %s, version: %s, build: %d)\n'
            % (*map(json.dumps,ident),int(info["CFBundleVersion"])))
        (source/"Package.swift").write_text(f'''// swift-tools-version: 5.10
import PackageDescription
let package = Package(name: "{name}",
    dependencies: [.package(name: "PacificApp", path: "{os.path.relpath(module,source)}")],
    targets: [.executableTarget(name: "{key}", dependencies: [.product(name: "PacificApp", package: "PacificApp")], path: ".")])
''')
        run(module/"bundle",source,"--out",parent)
        app=Path(parent)/(name+".app")
        data=app/"Contents"
        plist=data/"Info.plist"
        fields=plistlib.loads(plist.read_bytes())
        fields.update(info)
        plist.write_bytes(plistlib.dumps(fields))
        (data/"Helpers").mkdir(exist_ok=True)
        if key=="PlistExplorer":
            libs=["-lplist-2.0",*sp.check_output(["pkg-config","--cflags","--libs","libxml-2.0"],text=True).split()]
            run("g++","-O2","-std=c++20","-Wall","-Wextra","-Werror","-fstack-protector-strong","-D_FORTIFY_SOURCE=3","-Wl,-z,relro,-z,now","Core/plistexplorer.cpp",*libs,"-lcrypto","-o",data/"Helpers/worker")
        else:
            run("Core/build",key.lower(),data/"Helpers/worker")
        run("rsvg-convert",folder/"Icon.svg","-o",data/"Resources/AppIcon.png")
        if key=="PlistExplorer":shutil.copyfile(folder/"Icon.svg",data/"Resources/AppIcon.svg")
        target=out/app.name
        if target.exists():shutil.rmtree(target)
        app.rename(target)
        print(target)
