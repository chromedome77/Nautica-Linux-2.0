"""The rules cloned from Hybrid, and that Native no longer reads Hybrid's code for them."""
import json
import os
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest
from unittest.mock import patch

sys.path.insert(0,str(Path(__file__).resolve().parents[1]))
import naut
from host.apps import catalogue, shared_apps


class Info:
    def __init__(self, kinds="", bundle=None):
        self.kinds, self.bundle = kinds, bundle

    def get_categories(self):
        return self.kinds

    def get_string(self, key):
        return self.bundle if key=="X-Pacific-Bundle" else None


class Catalogue(unittest.TestCase):
    def test_what_is_offered(self):
        with patch.object(catalogue,"native_only",return_value=False):
            for name, info, wanted in (("firefox",Info("Network;"),True),("cosmic-term",Info(),False),("com.system76.CosmicFiles",Info(),False),
                                       ("nemo",Info(),False),("thunar",Info("System;FileManager;"),False),("my.Files",Info("FileManager;","/a/My.app"),True)):
                self.assertEqual(catalogue.offered(name,info),wanted,name)
        with patch.object(catalogue,"native_only",return_value=True):
            self.assertFalse(catalogue.offered("firefox",Info()))
            self.assertTrue(catalogue.offered("local.app.Tern",Info(bundle="/a/Tern.app")))

    def test_utilities(self):
        self.assertTrue(catalogue.utility("local.example.Tool",Info("Utility;","/a/Tool.app")))
        self.assertFalse(catalogue.utility("external",Info("Utility;")))
        self.assertFalse(catalogue.utility("local.example.Game",Info("Game;Utility;","/a/Game.app")))
        for name, kinds, wanted in (("htop","System;",True),("x","System;Game;",False),("x","Office;",False),("local.pacific.Settings","Settings;",False)):
            self.assertEqual(catalogue.utility(name,Info(kinds)),wanted,(name,kinds))

    def test_works_with_nothing_of_hybrid(self):
        """Apps and file openers from an invented home, in a helper that fails if it touches Hybrid's code."""
        with tempfile.TemporaryDirectory() as root:
            root = Path(root); apps = root/".local/share/applications"; apps.mkdir(parents=True); (root/"data").mkdir(); (root/"data/mime").symlink_to("/usr/share/mime")
            for name, more in (("one.Garden",""),("cosmic-x",""),("nemo","")):
                (apps/(name+".desktop")).write_text(f"[Desktop Entry]\nType=Application\nName={name}\nExec=/usr/bin/true %f\nMimeType=application/pdf;\n{more}")
            (apps/"mimeinfo.cache").write_text("[MIME Cache]\napplication/pdf=one.Garden.desktop;cosmic-x.desktop;\n")
            (root/"x.pdf").write_bytes(b"%PDF-1.4\n")
            env = dict(HOME=str(root),PATH="/usr/bin",XDG_DATA_DIRS=str(root/"data"),XDG_CURRENT_DESKTOP=shared_apps.DESKTOP)
            guard = ("import sys,runpy\nsys.addaudithook(lambda e,a: e=='open' and '/usr/lib/pacific-shell' in str(a[0]) and sys.exit('read '+str(a[0])))\n"
                     "sys.argv=sys.argv[1:]\nsys.path.insert(0,sys.argv[0].rsplit('/',1)[0])\nrunpy.run_path(sys.argv[0],run_name='__main__')")
            def ask(*words):
                done = subprocess.run([sys.executable,"-I","-B","-c",guard,str(naut.__file__),shared_apps.__file__,*words],env=env,capture_output=True,text=True)
                self.assertEqual(done.returncode,0,done.stderr)
                return done.stdout
            self.assertEqual([json.loads(l)["launcher"] for l in ask("list").splitlines()],["one.Garden"])
            self.assertEqual([a["id"] for a in json.loads(ask("openers",str(root/"x.pdf")))["apps"]],["one.Garden.desktop"])


if __name__ == "__main__":
    unittest.main()
