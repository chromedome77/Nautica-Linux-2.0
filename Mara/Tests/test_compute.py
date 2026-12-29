import sys, unittest, json, time
from unittest.mock import patch
from pathlib import Path
sys.path.insert(0,str(Path(__file__).resolve().parents[1]/"Guard"))
import brain, compute as c, heartbeat as h, vigilance

def sensor(free=14900,**other):
    return dict(dict(free=free,total=16303,known=True,util=10,busy=False,steam=False),**other)

def ok(body):
    return dict(model=body["model"],done=True,done_reason="stop",message=dict(role="assistant",content='{"first":"sources"}'))

class Compute(unittest.TestCase):
    def setUp(self):
        self.s=h.initial()
        self.s["checks"]=[dict(title="Package sources",status="changed",priority="urgent",detail="NOT_FOR_MODEL"),
                      dict(title="Login apps",status="changed",priority="review",detail="NOT_FOR_MODEL")]
        self.s["streak"]=2
        for owner,attr,value in [(c,"service",{"models":[]}), (c.gpu,"sample",sensor()), (c.weights,"verified",True),
                                  (c,"chat",None),(c.subprocess,"run",None)]:
            p=patch.object(owner,attr,return_value=value)
            self.addCleanup(p.stop)
            setattr(self,attr,p.start())
        self.chat.side_effect=lambda payload,interrupt:ok(payload)

    def test_limits(self):
        for free,model,low in [(c.NEED_LARGE,c.LARGE,False),(c.NEED_LARGE-1,c.SMALL,True),
                                  (c.NEED_SMALL,c.SMALL,True),(c.NEED_SMALL-1,"",True)]:
            measured,_,warning=c.decide(sensor(free))
            self.assertEqual((measured,warning),(model,low))
        self.assertEqual(c.decide(sensor(known=False))[0],"")
        self.assertEqual(c.decide(sensor(util=45))[0],c.SMALL)
        self.assertEqual(c.decide(sensor(busy=True))[0],c.SMALL)
        self.assertEqual(c.decide(sensor(8500,steam=True))[0],"")

    def test_low_memory_wait_and_deduplicate(self):
        self.sample.return_value=sensor(256)
        self.assertFalse(brain.choose(self.s))
        c.warn(self.s,30000)
        c.warn(self.s,36000)
        self.run.assert_called_once()
        self.chat.assert_not_called()
        self.s["alerts"]=False
        c.warn(self.s,90000)
        self.run.assert_called_once()

    def test_priority_and_redaction(self):
        self.assertEqual(brain.choose(self.s),"sources")
        payload=self.chat.call_args.args[0]
        self.assertEqual(payload["model"],c.LARGE)
        self.assertNotIn("NOT_FOR_MODEL",json.dumps(payload))
        self.assertNotIn("tools",payload)
        self.assertFalse(payload["think"])
        self.assertEqual(payload["keep_alive"],0)
        self.assertEqual(payload["options"]["num_gpu"],c.LAYERS)
        self.assertEqual(payload["format"]["properties"]["first"]["enum"],["sources"])
        self.chat.side_effect=lambda p,i:dict(ok(p),message=dict(role="assistant",content='{"first":"login"}'))
        self.assertEqual(brain.choose(self.s),"")
        self.chat.side_effect=lambda p,i:dict(ok(p),message=dict(role="assistant",content='{"first":"sources","action":"exec"}'))
        self.assertEqual(brain.choose(self.s),"")
        self.chat.side_effect=lambda p,i:dict(ok(p),message=dict(role="assistant",content='{"first":"sources"}',tool_calls=[{}]))
        self.assertEqual(brain.choose(self.s),"")
        self.assertEqual(self.s["checks"][0]["priority"],"urgent")

    def test_begin_with_steam(self):
        self.sample.return_value=sensor(steam=True)
        self.assertEqual(brain.choose(self.s),"sources")
        self.assertEqual(self.s["lastModel"],c.SMALL)
        self.assertIn("Steam",self.s["compute"]["reason"])
        self.assertTrue(self.chat.call_args.args[0]["think"])

    def test_interrupt_during_large(self):
        seen=[]
        def simulate(payload,interrupt):
            seen.append(payload["model"])
            if len(seen)==1:
                self.sample.return_value=sensor(steam=True)
                interrupt.append("Steam started.")
                raise ConnectionResetError
            return ok(payload)
        self.chat.side_effect=simulate
        self.assertEqual(brain.choose(self.s),"sources")
        self.assertEqual(seen,[c.LARGE,c.SMALL])
        self.assertEqual(self.s["lastModel"],c.SMALL)

    def test_user_model_unaffected(self):
        self.service.return_value={"models":[{"name":"another"}]}
        self.assertFalse(brain.choose(self.s))
        self.chat.assert_not_called()
        self.service.assert_called_once_with("/api/ps")

    def test_missing_assets_no_network_retrieval(self):
        self.verified.return_value=False
        self.assertFalse(brain.choose(self.s))
        self.chat.assert_not_called()
        self.assertTrue(all(x.args[0] in ("/api/ps","/api/tags") for x in self.service.call_args_list))

    def test_uncorroborated_never_passed(self):
        self.s["alerts"]=False
        self.assertFalse(vigilance.update(self.s,[],100000,lambda:False))
        self.assertIn("differed",self.s["advice"])
        self.chat.assert_not_called()

    def test_event_rechecks_and_alerts_once(self):
        confirmed=[]
        old=[]
        for i in range(3):
            ask=vigilance.update(self.s,old,50000+i*900,lambda:confirmed.append(True) or True)
            if ask:vigilance.advise(self.s,50000+i*900)
            old=self.s["checks"]
        self.assertEqual(confirmed,[True])
        self.chat.assert_called_once()
        self.run.assert_called_once()
        self.assertEqual(self.s["streak"],3)
        self.assertIn("Gemma",self.s["advice"])

if __name__=="__main__":unittest.main()
