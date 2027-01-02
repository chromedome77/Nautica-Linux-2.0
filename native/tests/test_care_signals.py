import io, os, sqlite3, sys, time, tempfile, unittest
from collections import deque
from pathlib import Path
from unittest.mock import patch
sys.path.insert(0,str(Path(__file__).resolve().parents[1]))
import naut
from host.system import health

class Care(unittest.TestCase):
    def setUp(self):
        d=tempfile.TemporaryDirectory()
        self.addCleanup(d.cleanup)
        self.home=Path(d.name)
        self.health=h=health.Health(self.home)
        self.addCleanup(h.close)
        self.now=time.monotonic()
        h.device=self.now+1000

    def test_hung_idle_recovery_close_and_restart(self):
        h,t=self.health,self.now
        h.begin('notes')
        h.receive('shell',b'beat 65',t)
        h.receive('notes',b'beat 13',t)
        for i in range(1,8):
            h.receive('shell',b'beat 65',t+i)
            h.check(t+i)
        self.assertEqual(h.stalled,{'notes'})
        self.assertEqual(h.totals[1],1)
        h.receive('notes',b'beat 13',t+8)
        self.assertFalse(h.stalled)
        self.assertIn('responding again',h.events[0][-1])
        h.receive('shell',b'beat 67',t+8)
        self.assertIn('restarted',h.events[0][-1])
        h.end('notes')
        h.receive('notes',b'beat 34',t+9)
        self.assertNotIn('notes',h.clients)

    def test_fixed_codes_only(self):
        h,t=self.health,self.now
        h.begin('activity')
        for record in (b'beat -8',b'beat 1 2',b'beat 0',b'beat 999999999999999999',b'notes saved',b'editor failed',b'/private/test'):
            h.receive('activity',record,t)
        self.assertFalse(h.events)
        h.receive('shell',b'editor failed',t)
        h.receive('shell',b'notes saved',t)
        self.assertIn('Write failed',h.status(t))
        h.receive('shell',b'editor verified',t+1)
        self.assertNotIn('Write failed',h.status(t+1))
        self.assertEqual(h.totals[2:4],[2,1])
        self.assertNotIn('/private/test',h.status(t+2))
        self.assertEqual(sum(r.startswith('now\t') for r in h.status(t+3).splitlines()),6)

    def test_gpu_forecast_requires_growth_and_known_capacity(self):
        readings=deque()
        self.assertEqual(health.forecast(readings)[0],'none')
        readings.extend([(0,250,1000),(3,300,1000)])
        self.assertEqual(health.forecast(readings)[0],'ok')
        readings.append((6,500,1000))
        self.assertIn('~12 s',health.forecast(readings)[1])
        readings.append((9,497,1000))
        self.assertEqual(health.forecast(readings)[0],'ok')
        readings.append((12,970,1000))
        self.assertEqual(health.forecast(readings)[0],'bad')

    def test_audio_counters_use_delta_not_graph_lifetime(self):
        a=self.health.audio
        a.read(io.BytesIO(b'S ID QUANT RATE WAIT BUSY W/Q B/Q ERR\nR 12 128 48000 --- --- 0 0 25 Secret\nS ID\nR 12 128 48000 --- --- 0 0 27 X\nS ID\n'))
        self.assertAlmostEqual(a.latest[1],2.666667,places=5)
        self.assertEqual(a.errors,2)
        a.sample({12:(64,48000,1)})
        self.assertEqual(a.errors,2)
        self.assertNotIn('Secret',self.health.status(self.now))
        self.assertIn('No PipeWire',self.health.status(self.now+12))

    def test_history_is_bounded_and_separates_versions(self):
        h=health.History(self.home,'old')
        h.open()
        h.append(600,[0,1,1,0,0],None,None)
        h.db.close()
        h=health.History(self.home,'new')
        h.open()
        self.addCleanup(h.db.close)
        self.assertEqual(h.compare()[0],'none')
        h.append(601,[0,1,1,1,0],100,200)
        self.assertEqual(h.compare()[0],'warn')
        with h.db:
            h.db.executemany("INSERT INTO samples(t,build) VALUES(0,'old')",[()]*8641)
        h.append(10,[0]*5,None,None)
        self.assertEqual(h.db.execute('SELECT count(*) FROM samples').fetchone()[0],8640)

    def test_malformed_history_does_not_stop_health(self):
        p=self.home/'.local/state/pacific-native'
        p.mkdir(parents=True,mode=0o700)
        (p/'health.sqlite3').symlink_to(self.home/'leave-alone')
        self.assertIn('History unavailable',self.health.status(self.now))
        self.assertFalse((self.home/'leave-alone').exists())
