import json,os,sys,tempfile,unittest
from pathlib import Path
from unittest.mock import patch
sys.path.insert(0,str(Path(__file__).resolve().parents[1]))
import naut
from host.network.traffic_sources import Sources,Samples,Observation,journal_row
from host.network.traffic_service import History,Controller,DAY

NOW=1800000000
PEER="198.51.100.11"
def event(kind="Connected",at=NOW,port=443):
    return Observation(at,PEER,"TCP",port,53100,kind,1,12,9)

class Capture(unittest.TestCase):
    def test_socket_deltas(self):
        sample="tcp ESTAB 0 0 192.0.2.2:5000 "+PEER+":443 ino:12 sk:a bytes_sent:7 bytes_received:90\n"
        v6="udp ESTAB 0 0 [::]:5001 [2001:db8::2]:53 sk:b\n"
        source=Sources()
        with patch("host.core.safety.output",side_effect=[(sample+v6).encode(),sample.replace(":90",":135").encode()]):
            a,b=source.sockets(NOW)
            self.assertEqual((a.count,a.rx,a.tx,b.proto,b.remote),(1,0,0,"UDP",53))
            c,=source.sockets(NOW+1)
            self.assertEqual((c.count,c.rx,c.tx),(0,45,0))

    def test_kernel_and_login(self):
        row=dict(_TRANSPORT="kernel")
        packet=f"IN=eth0 OUT= SRC={PEER} DST=192.0.2.2 PROTO=TCP SPT=50123 DPT=80"
        for prefix,kind in (("[UFW BLOCK]","Blocked"),("IN_public_REJECT:","Rejected"),("nft input","Logged"),("ACCEPT","Allowed")):
            m=journal_row(dict(row,MESSAGE=prefix+" "+packet),NOW)
            self.assertEqual((m.kind,m.ip,m.local,m.remote),(kind,PEER,80,50123))
        self.assertIsNone(journal_row(dict(MESSAGE=packet),NOW))
        self.assertIsNone(journal_row(dict(row,MESSAGE=packet.replace("DPT=80","DPT=80000")),NOW))
        outgoing=journal_row(dict(row,MESSAGE=packet.replace("IN=eth0 OUT=","IN= OUT=eth0")),NOW)
        self.assertEqual((outgoing.ip,outgoing.remote),("192.0.2.2",80))
        ssh=dict(_UID="0",_COMM="sshd-session",MESSAGE=f"Failed password for test from {PEER} port 50000 ssh2")
        self.assertEqual(journal_row(ssh,NOW).kind,"Failed")
        self.assertIsNone(journal_row(ssh|{"_UID":"1001"},NOW))

    def test_journal_overlap_and_failure(self):
        source=Sources()
        data=json.dumps({"__CURSOR":"one","__REALTIME_TIMESTAMP":NOW*1000000,"_TRANSPORT":"kernel",
            "MESSAGE":f"DROP IN=eth0 OUT= SRC={PEER} DST=192.0.2.2 PROTO=TCP SPT=51234 DPT=80"}).encode()
        with patch("host.core.safety.output",side_effect=[b"{}",data,data]):
            self.assertEqual(len(source.logs(NOW)[0]),1)
            self.assertFalse(source.logs(NOW+1)[0])
        with patch("host.core.safety.output",side_effect=PermissionError):
            self.assertEqual(source.sample(NOW+2),([],"Sockets unavailable · Logs unavailable"))

class Retention(unittest.TestCase):
    def setUp(self):
        root=tempfile.TemporaryDirectory()
        self.addCleanup(root.cleanup)
        self.folder=Path(root.name)/"traffic"

    def test_history(self):
        h=History(self.folder)
        self.addCleanup(h.close)
        h.record(NOW,[event(),event(),event("Failed"),event(at=NOW-29*DAY),event(at=NOW-31*DAY)])
        self.assertEqual(h.report(NOW,0,4,"443",0,5)[1][0][6:9],(2,24,18))
        self.assertEqual(h.report(NOW,4,4,PEER,0,5)[1][0][6],3)
        self.assertFalse(h.report(NOW,4,1,"",0,5)[1])
        h.record(NOW+60,[event("Failed",NOW+60),event("Failed",NOW+60)])
        self.assertEqual(h.report(NOW+60,4,1,"53100",0,1)[1][0][6],3)
        h.record(NOW+31*DAY,[])
        self.assertEqual(h.db.execute("SELECT count(*) FROM events").fetchone(),(0,))
        self.assertEqual((self.folder/"history.sqlite").stat().st_mode&0o777,0o600)
        with self.assertRaises(BlockingIOError):History(self.folder)

    def test_reason_and_page(self):
        h=History()
        self.addCleanup(h.close)
        h.record(NOW,[event("Blocked",port=i) for i in range(1,9)]+[event()])
        self.assertEqual(h.report(NOW,0,1,"",1,5)[1][0][-2: ],("Multiple blocked ports",8))
        self.assertFalse(h.report(NOW,0,2,"443",0,5)[1])
        self.assertEqual(h.report(NOW,0,2,"tcp",9,5)[2],0)
        self.assertEqual(sum(r[0] for r in h.report(NOW,0,0,"",0,5)[0]),9)

    def test_exact_boundary_merges_latest_minute(self):
        h=History()
        self.addCleanup(h.close)
        h.record(NOW,[event(at=NOW-60),event()])
        for interval in range(5):
            bins,rows,_=h.report(NOW,interval,0,"",0,10)
            self.assertEqual(sum(b[0] for b in bins),sum(r[6] for r in rows))
            self.assertEqual(sum(b[2] for b in bins),42)

    def test_lifecycle(self):
        def new():
            c=Controller(self.folder,Samples())
            self.addCleanup(c.close)
            c.test=True
            return c
        c=new()
        path=self.folder/"history.sqlite"
        view=b"view\t0\t0\t\t0\t10"
        self.assertIsNone(c.timeout())
        self.assertIn("Sample data",c.handle(view,None))
        self.assertFalse(path.exists())
        self.assertIn("sample.example",c.handle(b"resolve\t192.0.2.3",None))
        self.assertTrue(c.handle(b"resolve\t192.0.2.99",None).startswith("error"))
        self.assertTrue(c.handle(b"record",None).startswith("state\t1"))
        c.handle(b"leave",None)
        c.close()
        c=new()
        self.assertIsNotNone(c.timeout())
        self.assertIsNone(c.handle(b"timeout",None))
        self.assertTrue(c.handle(view,None).startswith("state\t1"))
        self.assertTrue(c.handle(b"erase",None).startswith("state\t0"))
        self.assertFalse(path.exists())
        c.handle(b"leave",None)
        self.assertIsNone(c.history)
        for packet in [b"record",b"resolve\texample.org",b"view\t0\t7\t\t0\t5",b"view\t0\t1\t;\t1\t5"]:
            self.assertTrue(c.handle(packet,None).startswith("error"))

    def test_combined_capture_and_refresh(self):
        c=Controller(self.folder,Samples())
        self.addCleanup(c.close)
        view=b"view\t0\t0\t\t0\t6\x1e"
        for command,enabled in [(view,False),(b"record\x1e"+view,True),(b"erase\x1e"+view,False)]:
            self.assertTrue(c.handle(command,None).startswith("state\t"+str(int(enabled))))
            self.assertEqual((self.folder/"history.sqlite").exists(),enabled)

    def test_refuse_untrusted_store(self):
        self.folder.mkdir(mode=0o700)
        original=self.folder/"file"
        original.write_bytes(b"unchanged")
        (self.folder/"history.sqlite").symlink_to(original)
        c=Controller(self.folder,Samples())
        self.assertIn("unavailable",c.handle(b"timeout",None))
        self.assertEqual(original.read_bytes(),b"unchanged")
