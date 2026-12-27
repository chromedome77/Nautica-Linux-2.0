"""Synthetic journal events. No real router, journal, admin prompts or machine rules."""
import ipaddress,os,sys,tempfile,time,unittest
from pathlib import Path
from unittest.mock import patch,Mock
sys.path.insert(0,str(Path(__file__).resolve().parents[1]))
import naut
from host.ai import security_watch as g, knowledge, knowledge_service

def record(success=False):
    return dict(_COMM="sshd-session",_UID="0",MESSAGE=("Accepted publickey" if success else "Failed password")+" for test from 192.0.2.41 port 12000 ssh2",__CURSOR="c")

class Security(unittest.TestCase):
    def setUp(self):
        env=patch.dict(os.environ,PACIFIC_TEST="0");env.start();self.addCleanup(env.stop)
        folder=tempfile.TemporaryDirectory()
        self.addCleanup(folder.cleanup)
        self.store=knowledge.Store(path=Path(folder.name)/"test.db")

    def test_trust(self):
        self.assertEqual(g.source(record()),("failed","SSH","192.0.2.41"))
        for attr in ({"_UID":"1000"},{"_COMM":"fake"},{"MESSAGE":record()["MESSAGE"].replace("192.0.2.41","127.0.0.1")}):
            self.assertIsNone(g.source(record()|attr))
        self.assertIsNone(g.source({"_UID":"0","MESSAGE":"pam_unix(login:auth): authentication failure; x tty=tty3 ruser= rhost=  user=test"}))

    def test_cooldown_evidence_and_escalation(self):
        event=g.source(record())
        now=1_800_000_000
        self.assertEqual(g.sample(self.store,now,[event]*900)[3],"/critical")
        self.assertIsNone(g.sample(self.store,now+10,[event],100))
        self.assertIn("accepted",g.sample(self.store,now+11,[g.source(record(True))])[1])
        self.assertIsNone(g.sample(self.store,now+12,[g.source(record(True))]))
        self.assertIsNone(g.sample(self.store,now+599,[event]))
        self.assertTrue(g.sample(self.store,now+600,[event]))
        with self.store.open() as db:
            rows=db.execute("SELECT body FROM entries WHERE kind='critical' ORDER BY id").fetchall()
        self.assertEqual(len(rows),7)
        self.assertIn("900 observed",rows[0][0])
        self.assertNotIn("test",rows[0][0])

    def test_signal(self):
        controller=knowledge_service.Controller(self.store)
        controller.handle(b"monitor;",lambda:False)
        controller.check_at=0
        with patch.object(g.knowledge,"journal",return_value=[(record(),int(time.time()))]),patch.object(g,"pressure",return_value=(0,0)):
            r=controller.handle(b"timeout",lambda:False)
            self.assertIn("alert\twatch.warning.",r)
            self.assertIn("/critical",r)
        controller.handle(b"pause;",lambda:False)
        self.assertIsNone(controller.timeout())

    def test_counter_reset_and_pressure(self):
        watcher=g.Watch(self.store,g.Trap())
        with patch.object(g.knowledge,"journal",return_value=[]),patch.object(g,"pressure",side_effect=[(11,1),(0,0),(50,1)]):
            self.assertIsNone(watcher.poll())
            self.assertIsNone(watcher.poll())
            self.assertIn("Possible traffic flood",watcher.poll()[1])

    def test_slow_and_fast_warnings_share_cooldown(self):
        now=int(time.time())
        self.assertIsNotNone(g.sample(self.store,now,[g.source(record())]))
        with self.store.change() as db:
            self.assertIsNone(g.notification(db,now+120,"Connection attempts were blocked"))
        self.assertIsNotNone(g.sample(self.store,now+121,[g.source(record(True))]))

    def test_blocked_breakout(self):
        self.assertIn("_TRANSPORT",knowledge.FIELDS.split(","))
        watcher=g.Watch(self.store,g.Trap())
        now=int(time.time())
        packet={"_TRANSPORT":"kernel","__CURSOR":"one","MESSAGE":"[UFW BLOCK] IN=eth0 OUT= SRC=192.0.2.43 DST=192.0.2.41 PROTO=TCP SPT=40512 DPT=22 SYN"}
        with patch.object(g.knowledge,"journal",return_value=[(packet,now)]*50),patch.object(g,"pressure",return_value=(0,0)):
            self.assertIn("Possible traffic flood",watcher.poll()[1])

    def test_honeypot_lan_bound_and_timeout(self):
        t=g.Trap()
        t.local=ipaddress.ip_interface("192.168.20.4/24")
        t.gateway=ipaddress.ip_address("192.168.20.1")
        now=time.monotonic()
        for ip in ("192.168.20.1","192.168.20.4","192.0.2.12","192.168.20.255"):
            for i in range(4):t.observe(ip,now)
        self.assertFalse(t.drain())
        peer="192.168.20.14"
        for i in range(1000):t.observe(peer,now)
        self.assertEqual(len(t.drain()),3)
        self.assertEqual(t.denied[peer],now+900)
        t.sock=Mock()
        with patch.object(g,"route",return_value=(t.local,t.gateway)),patch.dict(os.environ,PACIFIC_TEST="0"),patch.object(g.subprocess,"run",return_value=Mock(returncode=0)) as run:
            for ip in ("192.168.20.1","192.168.20.2","invalid"):
                with self.assertRaises(g.Problem):t.block(ip)
            run.assert_not_called()
            t.block(peer)
            argv=run.call_args.args[0]
            self.assertEqual(argv[0],"/usr/bin/pacific-admin")
            self.assertIn("timeout 15m",argv[-1])
            self.assertIn("ct state new",argv[-1])
            self.assertNotIn("flush ruleset",argv[-1])
            t.observe(peer,now+901)
            self.assertEqual(len(t.drain()),1)
            t.close()
            with self.assertRaises(g.Problem):t.block(peer)
        self.assertFalse(t.denied)

if __name__=="__main__":unittest.main()
