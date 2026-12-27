import re
import runpy
import subprocess
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

root = Path(__file__).resolve().parents[2]


class ArchSetup(unittest.TestCase):
    def test_source_plan(self):
        script = root/"system/Prepare-Pacific-Arch.sh"
        recipe = (root/"native/PKGBUILD").read_text()
        with tempfile.TemporaryDirectory() as tmp:
            tree = Path(tmp)
            (tree/"system").mkdir()
            (tree/"native").mkdir()
            plan = tree/"system"/script.name
            plan.write_bytes(script.read_bytes())
            plan.chmod(0o700)
            for rel in (None, "40", "40.1", "40.1.2"):
                with self.subTest(release=rel):
                    (tree/"native/PKGBUILD").write_text(
                        re.sub(r"(?m)^pkgrel=.*$", f"pkgrel={rel}", recipe) if rel else recipe)
                    result = subprocess.run([plan,"plan"], capture_output=True, text=True)
                    if rel == "40.1.2":
                        self.assertNotEqual(result.returncode, 0)
                    else:
                        self.assertEqual(result.returncode, 0, result.stderr)
                        self.assertIn("meson", result.stdout.split())
                        self.assertIn("labwc", result.stdout.split())

    def test_offline_providers(self):
        resolve = runpy.run_path(root/"installer/native-offline.py")["resolve"]
        for name in ("gtk3", "gtk-layer-shell", "gtk4", "qt6-base", "pacific-shell"):
            info = f"{name} 1-1 {name}.pkg.tar.zst " + "f"*64
            with self.subTest(name=name), patch.object(subprocess, "check_output", return_value=info):
                if name in ("gtk3","gtk-layer-shell"):
                    self.assertIn(name, resolve(root,[name]))
                else:
                    with self.assertRaisesRegex(ValueError, "Unexpected provider"):
                        resolve(root,[name])
