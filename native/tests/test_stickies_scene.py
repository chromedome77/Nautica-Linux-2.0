import os,sys,unittest,plistlib,socket,threading,tempfile
from pathlib import Path
sys.path.insert(0,str(Path(__file__).resolve().parents[1]))
import naut
from host.desktop import notes_window as notes

def encode(text):
    return plistlib.dumps({'version':1,'values':{'note.1':{'text':text},'order':['1']}},fmt=plistlib.FMT_BINARY)

class NoteStore(unittest.TestCase):
    def setUp(self):
        temp=tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.base=Path(temp.name)
        self.docs=self.base/'Documents'
        self.prefs=self.base/'Preferences'
        for p in (self.docs,self.prefs):p.mkdir(mode=0o700)
        self.path=self.prefs/notes.DOMAIN
        self.grant=notes.Grant(self.base)
    def test_save_restore_and_conflict(self):
        one,two=encode('First'),encode('Second π')
        with self.assertRaises(ValueError):self.grant.request(b'W'+one)
        self.assertEqual(self.grant.request(b'R'),b'')
        self.grant.request(b'W'+one)
        other=notes.Grant(self.base)
        self.assertEqual(other.request(b'R'),one)
        other.request(b'W'+two)
        with self.assertRaises(ValueError):self.grant.request(b'W'+one)
        self.assertEqual(self.path.read_bytes(),two)
        self.assertEqual(self.path.stat().st_mode&0o777,0o600)
        self.assertEqual(list(self.prefs.iterdir()),[self.path])
    def test_corrupt_or_oversize_cannot_replace_notes(self):
        self.grant.request(b'R')
        body=encode('Retain me')
        self.grant.request(b'W'+body)
        for bad in [b'bad',b'bplist00',b'bplist00'+b'a'*notes.LIMIT,plistlib.dumps({'version':2,'values':{}},fmt=plistlib.FMT_BINARY)]:
            with self.assertRaises(ValueError):self.grant.request(b'W'+bad)
            self.assertEqual(self.path.read_bytes(),body)
    def test_bad_paths_and_exports(self):
        for op in [b'X',b'Rignored',b'E../a.txt\0bad',b'Ea\0bad',b'Ea.txt\0b\0c',b'Ea.txt\0\xff',b'Ea.txt\0'+b'a'*(notes.LIMIT+1)]:
            with self.assertRaises(ValueError):self.grant.request(op)
        self.grant.request(b'ENote.txt\0original')
        with self.assertRaises(FileExistsError):self.grant.request(b'ENote.txt\0replaced')
        self.assertEqual((self.docs/'Note.txt').read_bytes(),b'original')
        self.path.symlink_to(self.docs/'Note.txt')
        with self.assertRaises(OSError):self.grant.request(b'R')
        self.path.unlink()
        os.link(self.docs/'Note.txt',self.path)
        with self.assertRaises(OSError):self.grant.request(b'R')
    def test_short_packet_never_commits(self):
        local,remote=socket.socketpair()
        worker=threading.Thread(target=self.grant.serve,args=(local,))
        worker.start()
        with remote:
            remote.sendall(b'\1\0\0\0R')
            self.assertEqual(remote.recv(5),b'\1\0\0\0+')
            remote.sendall(b'\x40\0\0\0Wbplist00')
        worker.join(1)
        self.assertFalse(worker.is_alive())
        self.assertFalse(self.path.exists())
