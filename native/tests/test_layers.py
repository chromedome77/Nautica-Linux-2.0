"""The order of the layers. A module belongs to one folder of host/, and loads only from its own or a lower one."""
import ast
from graphlib import TopologicalSorter
from importlib.util import resolve_name
from pathlib import Path
import re
import sys
import unittest

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT))
import naut

ORDER = tuple(naut.ENDINGS)
# Root starts these alone, at a fixed place outside host/. So they load nothing of ours at the top.
ALONE = {"access", "user_accounts", "app_management", "dns_shield", "ufw_model", "disk_edit", "boot_media", "cleanup"}


def dependencies(tree, layer, names):
    for node in ast.walk(tree):
        if isinstance(node, ast.Import):
            targets = [a.name for a in node.names]
        elif isinstance(node, ast.ImportFrom):
            base = resolve_name("."*node.level + (node.module or ""), "host."+layer)
            targets = [base+"."+a.name for a in node.names]
        else:
            continue
        for target in targets:
            parts = target.split(".")
            if parts[0]=="host":
                if len(parts)<3:
                    raise AssertionError(f"Import a specific host module at line {node.lineno}")
                yield node, parts[1], parts[2]
            elif parts[0] in names:  # helpers that also run as standalone scripts
                yield node, layer, parts[0]


class Layers(unittest.TestCase):
    def test_deferred_and_relative_imports(self):
        tree=ast.parse("""if flag:
    import host.media.camera_files as files
def deferred():
    from host.ai import ai_studio, knowledge
    from ..desktop.session import login
    from . import boot_media
""")
        self.assertEqual([(layer,key) for _,layer,key in dependencies(tree,"system",{})],
                         [("media","camera_files"),("ai","ai_studio"),("ai","knowledge"),
                          ("desktop","session"),("system","boot_media")])

    def test_services_load_downwards(self):
        self.assertEqual({p.name for p in (ROOT/"host").iterdir() if p.name != "__pycache__"}, set(ORDER))
        self.assertEqual({p.stem for p in ROOT.glob("*.py") if not p.is_symlink()} - ALONE, {"start", "broker", "naut"})
        modules = [p for p in ROOT.glob("host/*/*") if p.is_file()]
        self.assertEqual({p.stem for p in modules if p.suffix != naut.ENDINGS[p.parent.name]}, ALONE, "the ending is that of the layer")
        names = [p.stem for p in modules]
        self.assertEqual(len(names), len(set(names)), "one name, one module")
        layers = {p.stem:p.parent.name for p in modules}
        graph = TopologicalSorter()
        for path in modules:
            tree = ast.parse(path.read_text(), filename=str(path))
            for node,layer,key in dependencies(tree, path.parent.name, layers):
                with self.subTest(module=path.name, line=node.lineno, loads=key):
                    self.assertEqual(layers.get(key), layer, "missing or misplaced host module")
                    self.assertLessEqual(ORDER.index(layer), ORDER.index(path.parent.name))
                    if path.stem in ALONE and node in tree.body:
                        self.fail("standalone helpers cannot depend on the host loader at startup")
                    graph.add(path.stem, key)
        graph.prepare()  # also reject cycles inside a single layer

    @unittest.skipUnless((ROOT/"Swift").is_dir(), "the source is needed")
    def test_every_swift_file_has_a_place(self):
        self.assertEqual([p.name for p in (ROOT/"Swift").glob("*.swift")], ["main.swift"])
        self.assertEqual(list((ROOT/"Kit").glob("*.swift")), [])
        for path in (ROOT/"Kit").rglob("*.swift"):
            self.assertNotRegex(path.read_text(), r'"/run/(?!native-data/)', f"{path.name} names a desktop service")
        self.assertIsNone(re.search(r"^(@\w+ )*(private )?(func|var|let|struct|class|enum) ", (ROOT/"Swift/main.swift").read_text(), re.M), "main.swift only starts the desktop")


if __name__ == "__main__":
    unittest.main()
