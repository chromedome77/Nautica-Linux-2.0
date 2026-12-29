import os,sys,tempfile,unittest
from pathlib import Path
sys.path.insert(0,str(Path(__file__).resolve().parents[1]))
import naut
from host.core import diagnostics as logs

class Diagnostics(unittest.TestCase):
    def setUp(self):
        tmp=tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.home=Path(tmp.name)
        self.state=self.home/".local/state/pacific-native"
        self.library=self.home/"Library/Logs"
        for folder in (self.state,self.library):folder.mkdir(parents=True,mode=0o700)

    def test_trim_at_combined_limit_keep_newest_complete_lines(self):
        old,new=self.state/"older.log",self.library/"Pacific Desktop.log"
        old.write_bytes(b"old!\n"*10+b"tail\n"*5)
        os.utime(old,(1,1))
        new.write_bytes(b"new!\n"*5)
        self.assertEqual(logs.prune(self.home,101),100)
        self.assertEqual(logs.prune(self.home,100),75)
        self.assertEqual(old.read_bytes(),b"old!\n"*5+b"tail\n"*5)
        self.assertEqual(new.read_bytes(),b"new!\n"*5)

    def test_ignore_backups_links_and_unrelated_data(self):
        backup=self.state/"backups"
        backup.mkdir()
        data=[backup/"save.log",self.library/"Other.log",self.state/"knowledge.sqlite3"]
        for path in data:path.write_bytes(b"data")
        (self.state/"link.log").symlink_to(data[1])
        os.link(data[2],self.state/"copy.log")
        self.assertEqual(logs.prune(self.home,1),0)
        self.assertTrue(all(f.read_bytes()==b"data" for f in data))
        self.assertLess(logs.RESERVED+logs.TEXT_LIMIT,1_000_000_001)
