import contextlib,io,os,plistlib,sys,tempfile,unittest
from pathlib import Path
from unittest.mock import patch
sys.path.insert(0,str(Path(__file__).resolve().parents[1]))
from host.system import cleanup as c

class Cleanup(unittest.TestCase):
    def setUp(self):
        tmp=tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.home=Path(tmp.name)
        self.trash=self.make(c.TRASH+"/Folder/old")
        self.cache=self.make(".cache/thumbnails/normal/item.png")
        self.profile=self.make(".cache/mozilla/firefox/profile/cache2/entries/a")
        self.extra=self.make(".cache/pacific-browser/webkit/CacheStorage/data")
        self.settings=self.make(c.SERVICES)
        active=patch.object(c,"running",return_value=set())
        active.start();self.addCleanup(active.stop)
    def make(self,key):
        path=self.home/key
        path.parent.mkdir(parents=True,exist_ok=True)
        path.write_bytes(b"data")
        os.utime(path,(1,1))
        return path
    def test_opt_in_age_and_scope(self):
        fresh=self.make(".cache/thumbnails/normal/recent.png")
        os.utime(fresh,None)
        keep=[self.trash,self.extra,fresh,self.make(".cache/toolchain/bin/app"),self.make(".cache/thumbnails/normal/document")]
        self.assertEqual(c.automatic(self.home),0)
        for flag,count in [(False,0),("true",0),(True,2),(True,0)]:
            self.settings.write_bytes(plistlib.dumps({"values":{"autoClearCaches":flag}}))
            self.assertEqual(c.automatic(self.home),count)
        self.assertTrue(all(p.exists() for p in keep))
        self.assertFalse(self.cache.exists() or self.profile.exists())
        with self.assertRaises(ValueError):c.scan(self.home,"both",1)
    def test_trash_snapshot_and_no_link_traversal(self):
        rows=c.scan(self.home,"trash")
        (self.trash.parent/"link").symlink_to(self.extra)
        os.link(self.extra,self.trash.parent/"hard")
        self.trash.write_bytes(b"changed")
        self.assertEqual(c.apply(self.home,"trash",c.signature(rows)),3)
        self.assertTrue(self.trash.exists())
        self.assertEqual(c.remove(self.home,c.scan(self.home,"trash")),1)
        self.assertTrue(self.extra.exists() and self.cache.exists() and self.trash.parent.is_dir())
    def test_replaced_parent_and_busy_browser(self):
        rows=c.scan(self.home,"caches",active={"firefox"})
        self.assertEqual(len(rows),1)
        self.cache.parent.rename(self.home/"old")
        self.cache.parent.symlink_to(self.home/"old")
        self.assertEqual(c.remove(self.home,rows),0)
        self.assertTrue(self.cache.is_file())
        self.assertEqual(c.scan(self.home,"caches",active={"firefox"}),[])
    def test_terminal_review_cancel_and_explicit_application(self):
        strange=self.make(c.TRASH+"/a\033[2J")
        out=io.StringIO()
        with patch("builtins.input",side_effect=["LIST",""]),patch.object(c.subprocess,"run") as run,contextlib.redirect_stdout(out):
            self.assertEqual(c.review(self.home,"both"),0)
            run.assert_not_called()
        self.assertIn(str(self.cache),out.getvalue())
        self.assertNotIn("\033",out.getvalue())
        self.assertTrue(strange.exists())
        rows=c.scan(self.home,"trash")
        self.assertEqual(c.apply(self.home,"trash",c.signature(rows)),0)
        self.assertFalse(strange.exists() or self.trash.parent.exists())
        self.assertTrue(self.profile.exists() and self.cache.exists())
