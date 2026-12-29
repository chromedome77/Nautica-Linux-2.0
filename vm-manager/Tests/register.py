from pathlib import Path
import runpy
import tempfile

register=runpy.run_path(str(Path(__file__).resolve().parents[1]/"register"))["register"]
with tempfile.TemporaryDirectory() as folder:
    root=Path(folder)
    app=b"[Desktop Entry]\nType=Application\nName=VM\nExec=/bin/true\n"
    register(root,{"vm.desktop":app})
    register(root,{"vm.desktop":app})
    vm=root/"applications/vm.desktop"
    vm.write_bytes(b"edited")
    try:register(root,{"fw.desktop":app,"vm.desktop":app})
    except FileExistsError:pass
    else:raise AssertionError("Collision accepted")
    assert vm.read_bytes()==b"edited" and not (vm.parent/"fw.desktop").exists()
