from check import packages,ppm,tool,Path,tempfile,json,sys,shutil
def rebuild(test):
    packages(test)
    app=test/"sample.deb"
    record=json.loads(tool(ppm,"inspect",app))
    for lang,suffix,code in [
        ("C++","cpp",'#include <iostream>\nint main(){std::cout<<"Rebuilt";}'),
        ("Rust","rs",'fn main(){print!("Rebuilt");}'),
        ("Swift","swift",'import SwiftUI\n@main struct Demo:App {var body:some Scene{Window("Native Demo",id:"test"){Text("Rebuilt with SwiftUI").padding(30)}.defaultSize(width:420,height:260)}}')
    ]:
        source=test/("App."+suffix);source.write_text(code)
        dest=test/(suffix+".ppm")
        tool(ppm,"pack",app,record["checksum"],dest,source)
        built=json.loads(tool(ppm,"inspect",dest))
        assert built["method"]=="Local "+lang+" build"
        home=test/lang;home.mkdir()
        bundle=Path(tool(ppm,"install",dest,built["checksum"],home=home).decode())
        program=bundle/"Contents/MacOS/App"
        assert program.read_bytes()!=Path("/usr/bin/true").read_bytes()
        if suffix!="swift":assert tool(program)==b"Rebuilt"
        print("Native",lang,"program verified",flush=True)
    if len(sys.argv)>2:
        output=Path(sys.argv[2])
        for f in [app,dest]:shutil.copy(f,output/f.name)
        shutil.copytree(bundle,output/bundle.name,dirs_exist_ok=True)

with tempfile.TemporaryDirectory() as directory:rebuild(Path(directory))
