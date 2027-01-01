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
    def test_visible_owners_only(self):
        source=Sources()
        line="tcp ESTAB 0 0 192.0.2.2:5000 "+PEER+':443 users:(("Browser",pid=11,fd=9)) ino:12 sk:a\n'
        with patch("host.core.safety.output",side_effect=[line.encode(),line.replace("Browser","bad\tname").encode()]):
            source.sockets(NOW)
            self.assertEqual(source.owners,{(PEER,"TCP",5000,443):{"Browser"}})
            source.sockets(NOW+1)
            self.assertFalse(source.owners)

    def test_system_services_and_closed_connections_keep_their_names(self):
        source=Sources()
        line="udp ESTAB 0 0 192.0.2.2:68 192.0.2.1:67 uid:%d ino:7 sk:c cgroup:%s <->\n"
        def owners(text,at=NOW):
            with patch("host.core.safety.output",return_value=text.encode()):source.sockets(at)
            return source.owners
        dhcp=("192.0.2.1","UDP",68,67)
        self.assertEqual(owners(line%(0,"/system.slice/NetworkManager.service")),{dhcp:{"NetworkManager"}})
        self.assertEqual(owners("",NOW+100),{dhcp:{"NetworkManager"}})
        self.assertFalse(owners("",NOW+301))
        # Another person's program isn't a system service and stays unnamed.
        self.assertFalse(owners(line%(1001,"/user.slice/user-1001.slice/app.service")))
        owners(line%(0,"/system.slice/a.service"))
        self.assertFalse(owners(line%(1001,"/user.slice/other.scope"),NOW+1))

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

    def test_group_before_paging_keep_processes_separate(self):
        h=History(self.folder)
        self.addCleanup(h.close)
        h.record(NOW,[event(port=i) for i in range(8)]+[event(port=20),event(port=21)])
        owners={(PEER,"TCP",i,53100):{"Browser" if i<8 else "Mail"} for i in range(8+13)}
        chart,rows,_=h.report(NOW,0,0,"",0,1,"summary",owners=owners)
        self.assertEqual(rows[0][6:],(8,96,72,"","Browser",3))
        self.assertEqual(sum(b[0] for b in chart),10)
        self.assertEqual(len(h.report(NOW,0,0,"browser",0,10,"ports",owners=owners)[1]),8)
        self.assertEqual(h.report(NOW,4,0,"",0,10,"summary",owners=owners)[1][0][6:],(10,120,90,"","",1))
        self.assertNotIn(b"Browser",(self.folder/"history.sqlite").read_bytes())

    def test_sort_by_every_column_before_paging(self):
        h=History()
        self.addCleanup(h.close)
        seen=[("10.0.0.1",443,3,10),("9.0.0.1",853,1,900),("2001:db8::1",53,2,50)]
        h.record(NOW,[Observation(NOW,ip,"TCP",5000+i,port,"Connected",n,volume,0) for i,(ip,port,n,volume) in enumerate(seen)])
        owners={(ip,"TCP",5000+i,port):{name} for i,((ip,port,_,_),name) in enumerate(zip(seen,("zed","Alpha")))}
        def order(by,size=9,page=0):return [r[1] for r in h.report(NOW,0,0,"",page,size,"summary",by,owners)[1]]
        a,b,c=(s[0] for s in seen)
        for by,want in ((1,[b,a,c]),(2,[b,a,c]),(-2,[c,a,b]),(3,[c,a,b]),(5,[b,c,a]),(-5,[a,c,b]),(-6,[b,c,a])):
            self.assertEqual(order(by),want,by)
        self.assertEqual(order(2,1,1),[a])
        self.assertEqual(len(order(4)),3)
        for mode,period in (("view",0),("ports",2),("summary",4)):
            for by in range(-6,7):self.assertEqual(len(h.report(NOW,period,0,"",0,9,mode,by)[1]),3)

    def test_history_size_prunes_oldest_first(self):
        with patch("host.network.traffic_service.TRAFFIC_LIMIT",2<<20):
            h=History(self.folder)
            self.addCleanup(h.close)
            for i in range(40):
                at=NOW+i*60
                h.record(at,[event(at=at,port=p) for p in range(650)])
            self.assertLessEqual((self.folder/"history.sqlite").stat().st_size,2<<20)
            first,last=h.db.execute("select min(minute),max(minute) from events").fetchone()
            self.assertGreater(first,NOW)
            self.assertEqual(last,at)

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

    def test_names_are_opt_in_per_page_and_never_written_to_history(self):
        c=Controller(self.folder,Samples())
        self.addCleanup(c.close)
        c.test=True
        view=b"ports\t0\t0\t\t0\t3\t2"
        def fields(report,tag):return [line.split("\t") for line in report.splitlines() if line.startswith(tag+"\t")]
        with patch("host.network.traffic_service.lookup",side_effect=AssertionError):
            self.assertFalse(fields(c.run(view),"name"))
            c.run(b"record")
            for page in (0,1,2):
                reply=c.run(b"both\twlan0\t"+view.replace(b"\t0\t3\t",f"\t{page}\t3\t".encode())+b"\tnames")
                self.assertTrue(reply.startswith("dashboard"))
                seen={r[2] for r in fields(reply,"peer")}
                names=fields(reply,"name")
                self.assertEqual([r[1] for r in names],list(dict.fromkeys(r[2] for r in fields(reply,"peer"))))
                self.assertTrue(seen)
            self.assertNotIn(b".example",(self.folder/"history.sqlite").read_bytes())
            self.assertFalse(fields(c.run(view),"name"))
            self.assertFalse(c.names.cache)
            self.assertTrue(c.handle(view+b"\tother",None).startswith("error"))
            c.run(view+b"\tnames")
            c.run(b"analysis\twlan0")
            self.assertFalse(c.names.cache or c.peers)
            c.run(view+b"\tnames")
            c.run(b"leave")
            self.assertFalse(c.names.cache or c.report)

    def test_slow_lookup_does_not_delay_sampling_or_follow_a_hidden_page(self):
        from threading import Event
        c=Controller(self.folder,Samples())
        self.addCleanup(c.close)
        c.test=False
        started,release=Event(),Event()
        def slow(ip):
            started.set()
            self.assertTrue(release.wait(3))
            return "late.example"
        view=b"summary\t0\t0\t\t0\t10\t0"
        with patch("host.network.traffic_service.lookup",side_effect=slow) as lookup:
            try:
                self.assertIn("peer\t",c.run(view))
                lookup.assert_not_called()
                c.run(view+b"\tnames")
                self.assertTrue(started.wait(1))
                self.assertEqual(len(c.names.jobs),3)
                jobs=list(c.names.jobs.values())
                self.assertLessEqual(c.timeout(),.2)
                c.next=0
                with patch.object(c.source,"sample",wraps=c.source.sample) as sample:
                    self.assertNotIn("name\t",c.run(b"timeout"))
                    sample.assert_called_once()
                c.run(view)
                self.assertFalse(c.names.jobs)
            finally:release.set()
            for job in jobs:
                if not job.cancelled():job.result(timeout=1)
            self.assertNotIn("late.example",c.run(b"timeout"))
            self.assertFalse(c.names.cache)
            self.assertLessEqual(lookup.call_count,3)

    def test_one_lookup_per_peer_and_cached_failure(self):
        c=Controller(self.folder,Samples())
        self.addCleanup(c.close)
        c.test=False
        view=b"ports\t4\t0\t192.0.2.3\t0\t10\t0"
        with patch("host.network.traffic_service.lookup",return_value="No name available") as lookup:
            report=c.run(view+b"\tnames")
            self.assertEqual(report.count("peer\t"),2)
            for job in c.names.jobs.values():job.result(timeout=1)
            with patch.object(c.history,"report",side_effect=AssertionError):
                self.assertIn("name\t192.0.2.3\tNo name available",c.run(b"timeout"))
            self.assertIn("No name available",c.run(view+b"\tnames"))
            lookup.assert_called_once_with("192.0.2.3")
            c.run(view)
            c.run(b"resolve\t192.0.2.3")
            for job in c.names.jobs.values():job.result(timeout=1)
            self.assertIn("No name available",c.run(b"timeout"))
            c.names.cache.clear()
            self.assertIsNone(c.run(b"timeout"))
            self.assertEqual(lookup.call_count,2)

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

    def test_analysis_and_monitor_share_a_single_live_sample(self):
        c=Controller(self.folder,Samples())
        self.addCleanup(c.close)
        c.test=True
        self.assertTrue(c.handle(b"analysis\twlan0",None).startswith("dashboard"))
        active=c.dashboard
        with patch.object(c.source,"sample",wraps=c.source.sample) as sample:
            c.next=0
            reply=c.handle(b"both\twlan0\tsummary\t0\t0\t\t0\t6\t0",None)
            for field in ("dashboard","scan","flow","state","chart","peer"):
                self.assertIn(field,[line.split("\t")[0] for line in reply.splitlines()])
            self.assertIs(c.dashboard,active)
            sample.assert_called_once()
        self.assertIn("state\t",c.handle(b"both\twlan0\tports\t4\t0\t\t0\t6\t0",None))
        self.assertTrue(c.handle(b"timeout",None).startswith("dashboard"))
        self.assertNotIn("state\t",c.handle(b"analysis\twlan0",None))
        self.assertTrue(c.handle(b"summary\t0\t0\t\t0\t6\t0",None).startswith("state"))
        self.assertIsNone(c.dashboard)
        self.assertFalse((self.folder/"history.sqlite").exists())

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
