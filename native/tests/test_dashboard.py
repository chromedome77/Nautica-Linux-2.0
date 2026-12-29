import sys,tempfile,unittest
from pathlib import Path
from unittest.mock import patch
sys.path.insert(0,str(Path(__file__).resolve().parents[1]))
import naut
from host.network.dashboard import Dashboard,counters
from host.network.traffic_service import Controller
from host.network.traffic_sources import Sources,Samples

class NetworkOverview(unittest.TestCase):
    def test_link_rates_median_resets_and_owners(self):
        source=Sources()
        sample='tcp ESTAB 0 0 192.0.2.2:5000 198.51.100.1:443 users:(("Browser",pid=11,fd=9)) sk:b rtt:21.50/0.4\n'
        with patch("host.core.safety.output",return_value=(sample+sample.replace("5000","5001").replace("21.50","30.5")).encode()):
            events=source.sockets(30)
        panel=Dashboard()
        with patch("host.network.dashboard.counters",side_effect=[(400,500),(800,1300),(0,0),(5,10),None]):
            panel.update(source,events,1)
            self.assertFalse(panel.points)
            panel.update(source,events,3)
            self.assertEqual((list(panel.points),panel.delay,panel.holders,len(panel.destinations)),([(200,400)],26,{"Browser":2},1))
            for clock in (5,19,21):
                panel.update(source,events,clock)
                self.assertFalse(panel.points)
        for name in ("","lo","..","../device"):self.assertIsNone(counters(name))

    def test_view_transitions_and_no_history_without_consent(self):
        with tempfile.TemporaryDirectory() as temp:
            folder=Path(temp)/"traffic"
            c=Controller(folder,Samples())
            self.addCleanup(c.close)
            c.test=True
            self.assertTrue(c.handle(b"dashboard\t../x",None).startswith("error"))
            lines=c.handle(b"dashboard\twlan0",None).splitlines()
            self.assertEqual(lines[0].split("\t")[3:],["24","3","2","1","3"])
            self.assertIn("app\tBrowser\t2",lines)
            self.assertTrue(c.handle(b"summary\t0\t0\t\t0\t10",None).startswith("state"))
            self.assertIsNone(c.dashboard)
            c.handle(b"dashboard\twlan0",None)
            c.handle(b"leave",None)
            self.assertIsNone(c.dashboard)
            self.assertIsNone(c.history)
            self.assertFalse(folder.exists())
