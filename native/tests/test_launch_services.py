from pathlib import Path
import sys,unittest
sys.path.insert(0,str(Path(__file__).resolve().parents[1]))
import naut
from host.apps import launch_services as ls
from host.files import variants_service as other
from host.media import media_service,photo_service

class DocumentTypes(unittest.TestCase):
    def test_single_owner(self):
        for field,index in (("CFBundleTypeExtensions",ls.EXT),("CFBundleTypeMIMETypes",ls.MIME)):
            keys=[v for row in ls.HANDLERS for v in row[field]]
            self.assertEqual(len(index),len(keys))
        self.assertNotIn("application/octet-stream",ls.MIME)
        self.assertNotIn("exe",ls.EXT)
        self.assertNotIn("ppm",ls.EXT)  # Portable pixmaps also use this suffix.
        for row in ls.HANDLERS:
            self.assertTrue(bool(row.get("LSHandlerRoleViewer"))!=bool(row.get("LSHandlerRoleEditor")))
            self.assertTrue(all(ls.preferred(mime).startswith(("local.pacific.","local.nautica.")) for mime in row["CFBundleTypeMIMETypes"]))
            for ext in row["CFBundleTypeExtensions"]:
                self.assertIs(ls.declaration("Folder.plist/document."+ext.upper()),row)

    def test_supported_formats(self):
        def formats(bundle):
            return {ext for ext,row in ls.EXT.items() if bundle in (row.get("LSHandlerRoleViewer"),row.get("LSHandlerRoleEditor"))}
        self.assertEqual(formats("local.pacific.Player"),media_service.FORMATS)
        self.assertEqual({"."+x for x in formats("local.pacific.Preview")},photo_service.PHOTOS)
        self.assertFalse({"."+x for x in formats("local.pacific.TextEdit")}-set(other.TEXTS))
        self.assertTrue(set(other.PREVIEW_TEXT).isdisjoint(other.TEXTS))

    def test_name_and_content_must_both_allow_inspection(self):
        self.assertTrue(ls.inspection("document.deb","application/vnd.debian.binary-package"))
        for ext,kind in (("txt","application/x-rpm"),("deb","application/x-shellscript"),("rpm","application/x-deb"),("deb.sh","application/x-deb")):
            self.assertFalse(ls.inspection("file."+ext,kind))
