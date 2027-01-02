import fcntl
import os
from pathlib import Path
import sys
import tempfile
from unittest import TestCase, mock

sys.path.insert(0,str(Path(__file__).resolve().parents[1]))
import naut
from host.files import file_transfer as f


class Transfer(TestCase):
    def setUp(self):
        tmp = self.enterContext(tempfile.TemporaryDirectory())
        root = Path(tmp)
        (root/"Desktop").mkdir()
        self.names = [f"Desktop/{i}.txt" for i in range(17)]
        for i,name in enumerate(self.names):
            (root/name).write_text(str(i))
        self.exports = f.Exports(root,None)
        self.addCleanup(self.exports.close)
        self.messages = []
        self.bus = mock.Mock()
        self.bus.call_with_unix_fd_list_sync.side_effect = self.receive
        self.exports.connection = lambda:self.bus

    def receive(self, bus, path, interface, method, args, reply, flags, timeout, handles, cancel):
        self.assertEqual((bus,path,interface),(f.DOCUMENTS,f.PATH,f.FACE))
        self.messages.append(method)
        if method=="StartTransfer":
            self.assertEqual(args.unpack(),({"writable":False,"autostop":True},))
            return f.V("(s)",("transfer",)),None
        if method=="AddFiles":
            index = self.messages.count("AddFiles")-1
            self.assertEqual(handles.get_length(),[16,1][index])
            key,indices,options = args.unpack()
            self.assertEqual((key,indices,options),("transfer",list(range(handles.get_length())),{}))
            for i in indices:
                with os.fdopen(handles.get(i),"r") as source:
                    self.assertEqual(fcntl.fcntl(source,fcntl.F_GETFL)&os.O_ACCMODE,os.O_RDONLY)
                    self.assertEqual(source.read(),str(16*index+i))
        else:
            self.assertEqual((method,args.unpack()),("StopTransfer",("transfer",)))
        return f.V("()",()),None

    def test_read_only_batches_and_expiry(self):
        self.assertEqual(self.exports.offer(self.names,True),b"transfer")
        self.exports.expire()
        self.assertEqual(self.messages,["StartTransfer","AddFiles","AddFiles"])
        with mock.patch.object(f.time,"monotonic",return_value=float("inf")):
            self.exports.expire()
            self.exports.expire()
        self.assertEqual(self.messages[3:],["StopTransfer"])

    def test_abort_partial_transfer(self):
        def fail(*args):
            result = self.receive(*args)
            if self.messages==["StartTransfer","AddFiles","AddFiles"]:
                raise OSError
            return result
        self.bus.call_with_unix_fd_list_sync.side_effect = fail
        with self.assertRaises(OSError):
            self.exports.offer(self.names,True)
        self.assertEqual(self.messages[-1],"StopTransfer")
        self.assertFalse(self.exports.pending)

    def test_whole_selection_must_be_visible(self):
        base = self.exports.own.root
        (base/"Desktop/link").symlink_to(base/self.names[0])
        for bad in ("",self.names[0],"Desktop/../Documents","Desktop/link","Preferences","Pacific-Hybrid/Documents","/etc"):
            with self.assertRaises((ValueError,OSError,f.Problem)):
                self.exports.offer([self.names[0],bad],True)
        self.assertFalse(self.messages)

    def test_files_from_another_program_get_names_in_native(self):
        root = self.exports.own.root
        urls = "\r\n".join(["# a comment", *((root/n).as_uri() for n in self.names[:2]), ""])
        self.assertEqual(self.exports.arrive(urls), "\t".join(self.names[:2]).encode())
        for bad in ("", "https://example.org/a", "file:///etc/passwd", "file://elsewhere"+str(root/self.names[0]), (root/"Desktop/none").as_uri(),
                    root.as_uri()+"/Desktop/../../x", urls+"file:///etc/passwd"):
            with self.assertRaises((ValueError, OSError, f.Problem, AttributeError)):
                self.exports.arrive(bad)
