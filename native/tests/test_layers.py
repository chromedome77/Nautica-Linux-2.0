"""The order of the layers. A module belongs to one folder of host/, and loads only from its own or a lower one."""
import ast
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


class Layers(unittest.TestCase):
    def test_services_load_downwards(self):
        self.assertEqual({p.name for p in (ROOT/"host").iterdir() if p.name != "__pycache__"}, set(ORDER))
        self.assertEqual({p.stem for p in ROOT.glob("*.py") if not p.is_symlink()} - ALONE, {"start", "broker", "naut"})
        modules = [p for p in ROOT.glob("host/*/*") if p.is_file()]
        self.assertEqual({p.stem for p in modules if p.suffix != naut.ENDINGS[p.parent.name]}, ALONE, "the ending is that of the layer")
        names = [p.stem for p in modules]
        self.assertEqual(len(names), len(set(names)), "one name, one module")
        for path in modules:
            here = ORDER.index(path.parent.name)
            for node in ast.parse(path.read_text()).body:
                for name in [a.name for a in node.names] if isinstance(node, ast.Import) else [node.module or ""] if isinstance(node, ast.ImportFrom) else []:
                    if name.startswith("host."):
                        with self.subTest(module=path.stem, loads=name):
                            self.assertLessEqual(ORDER.index(name.split(".")[1]), here)
                            self.assertNotIn(path.stem, ALONE)

    @unittest.skipUnless((ROOT/"Swift").is_dir(), "the source is needed")
    def test_every_swift_file_has_a_place(self):
        self.assertEqual([p.name for p in (ROOT/"Swift").glob("*.swift")], ["main.swift"])
        self.assertEqual(list((ROOT/"Kit").glob("*.swift")), [])
        self.assertIsNone(re.search(r"^(@\w+ )*(private )?(func|var|let|struct|class|enum) ", (ROOT/"Swift/main.swift").read_text(), re.M), "main.swift only starts the desktop")


if __name__ == "__main__":
    unittest.main()
