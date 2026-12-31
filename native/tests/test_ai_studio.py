import io,json,os,sqlite3,sys,tempfile,time,unittest,zipfile
from pathlib import Path
from unittest.mock import patch
sys.path.insert(0,str(Path(__file__).resolve().parents[1]))
import naut
from host.ai import ai_files as files, ai_decode, ai_studio as s, assistant_service as a, knowledge
from host.network import router_kit as kit

class Studio(unittest.TestCase):
    def setUp(self):
        td=tempfile.TemporaryDirectory()
        self.addCleanup(td.cleanup)
        self.home=Path(td.name)
        self.folder=self.home/".local/share/pacific-native/Documents"
        self.folder.mkdir(parents=True)
        self.store=knowledge.Store(path=self.home/"test.db")
        self.studio=s.Studio(self.store,self.home)

    def go(self,action,**kw):
        return json.loads(self.studio.handle(json.dumps(dict(id=1,action=action,**kw)),lambda:False))

    def test_credential_scope_and_removal(self):
        key=os.urandom(21).hex()
        secret={}
        def cred(action,adapter,address,pin,value=""):
            if action=="store":secret[address]=value
            if action=="clear":del secret[address]
            return secret.get(address,"")
        with patch.object(kit,"credential",side_effect=cred),patch.object(kit,"inspect",return_value=("Three devices",[])) as read:
            d=dict(provider="unifi",host="192.168.1.1",remember=True)
            self.assertNotIn("error",self.go("test",**d,key=key))
            self.assertFalse(secret)
            self.assertTrue(self.go("save",**d,key=key)["configured"])
            self.assertNotIn(key,json.dumps(self.go("status",**d)))
            self.assertIn("error",self.go("test",provider="unifi",host="192.168.1.2"))
            self.assertIn("error",self.go("test",provider="unifi",host=d["host"],pin="a"*64))
            self.assertNotIn(key,json.dumps(self.go("snapshot",**d)))
            self.assertEqual(read.call_args.args[-1],key)
            self.store.forget("all")
            self.assertTrue(self.go("status",**d)["configured"])
            self.assertNotIn("error",self.go("disconnect",**d))
            self.assertFalse(secret)
            self.assertNotIn(key.encode(),self.store.path.read_bytes())

    def test_endpoint_policy(self):
        with patch.object(kit,"connect") as conn:
            for value in ("127.0.0.1","https://admin@example.invalid","::1","169.254.169.254","https://10.0.0.1/private","8.8.8.8","10.0.0.1:8080"):
                self.assertIn("error",self.go("save",provider="unifi",host=value,key="fixture-only"))
            self.assertIn("error",self.go("test",provider="isp",host="10.0.0.1",key="fixture-only"))
            conn.assert_not_called()
        calls=[]
        def fake(path):
            self.assertRegex(path,kit.ADAPTERS["unifi"].paths)
            calls.append(path)
            if path=="/sites":return {"data":[{"id":"one"}]}
            if path=="/info":return {"applicationVersion":"11.1.65"}
            if "/clients" in path:return {"data":[{"type":"WIRED","name":"never include this"}]}
            raise kit.Problem("unsupported")
        summary,points=kit.network(fake)
        self.assertIn("11.1.65",summary)
        self.assertNotIn("never include",summary)
        self.assertIn("unavailable",summary)
        self.assertEqual(points,[("Wired",1)])
        self.assertNotIn("hotspot","".join(calls))
        with self.assertRaises(kit.Problem):kit.network(lambda _:{"data":[{"id":"a"},{"id":"b"}]})

    def test_site_manager(self):
        v={"data":[{"periods":[{"metricTime":"2026-03-01T12:00:00Z","data":{"wan":{"avgLatency":23,"packetLoss":2}}}]}]}
        text,chart=kit.isp(lambda _:v)
        self.assertIn("packet loss 2",text)
        self.assertEqual(chart,[("12:00",23)])

    def test_reports_private_history_and_files(self):
        body="Local results\nCHART | Input | 10\nCHART | Output | 21.5"
        ref=self.studio.hold("Comparison",body)
        self.assertNotIn("CHART |",self.go("report",ref=ref,remember=False)["text"])
        self.go("export",ref=ref,path="Documents/Day.md")
        written=(self.folder/"Day.md").read_text()
        self.assertNotIn("CHART |",written)
        self.assertEqual(written.count("21.5"),1)
        self.assertIn("Output · 21.5",s.chat_text(body,s.points(body)))
        self.assertEqual(self.go("library")["items"],[])
        self.go("bookmark",ref=ref,remember=True,thread=12)
        item=self.go("library",query="output")["items"][0]
        self.assertEqual(self.go("entry",number=item["number"])["points"][1][1],21.5)
        self.assertEqual(self.go("library",query="xyz")["items"],[])
        self.assertEqual(self.go("export",ref=ref,path="Documents/Day.pdf")["text"],"Documents/Day.pdf")
        pdf=self.folder/"Day.pdf"
        self.assertTrue(pdf.read_bytes().startswith(b"%PDF"))
        self.assertEqual(pdf.stat().st_mode & 0o777,0o600)
        self.assertTrue(self.go("export",ref=ref,path="Documents/Day.pdf")["choose"])
        self.assertTrue(self.go("export",ref=ref,path="Desktop/Day.pdf")["choose"])
        self.assertIn("error",self.go("export",ref=ref,path="Documents/../Bad.pdf"))
        self.store.forget("thread",12)
        self.assertEqual(self.go("library")["items"],[])
        self.go("clear")
        self.assertIn("error",self.go("view",ref=ref))

    def test_file_boundaries_and_relevance(self):
        doc=self.folder/"reading.txt"
        doc.write_text("Natural history")
        (self.folder/"link.txt").symlink_to(doc)
        (self.folder/"folder").symlink_to(self.folder)
        for p in ("Documents/link.txt","Documents/folder/reading.txt","/tmp/file.txt","Documents/../reading.txt"):
            self.assertIn("error",self.go("attach",paths=[p]))
        attached=self.go("attach",paths=["Documents/reading.txt"],query="network failure")
        self.assertIn("Check relevance",attached["text"])
        self.assertFalse(self.go("activity")["items"])
        doc.write_text("API key: example")
        self.assertIn("error",self.go("attach",paths=["Documents/reading.txt"]))

    def test_reviewed_picture_is_the_one_sent_once(self):
        from PIL import Image
        from host.files import variants_service as v
        other=v.Controller(self.home,there=True)
        self.studio.sharing=other
        run=self.home/"insights"
        run.mkdir()
        self.studio.open(run)
        clip=self.folder.parent/"Clipboard"
        shared=self.home/"Downloads"
        clip.mkdir()
        shared.mkdir()
        image=Image.new("RGB",(80,40),"purple")
        image.save(clip/"Screenshot.png")
        image.save(shared/"View.jpg",comment=b"private metadata")
        path="Pacific-Hybrid/Downloads/View.jpg"
        self.assertIn("error",self.go("attach",paths=[path]))
        other.allow("read")
        (shared/"link.jpg").symlink_to(shared/"View.jpg")
        for bad in ("Pacific-Hybrid/Downloads/link.jpg","Pacific-Hybrid/Downloads/../View.jpg","Clipboard/sub/X.png","Clipboard/log.txt"):
            self.assertIn("error",self.go("attach",paths=[bad]))
        with self.assertRaises(kit.Problem):files.publish(self.home,"Clipboard/test.txt","Test","Test",[])
        r=self.go("attach",paths=["Clipboard/Screenshot.png",path],query="Which colors?")
        self.assertEqual(r.get("images"),2,r)
        self.assertNotIn("unavailable",r["text"])
        self.assertNotIn("Check relevance",r["text"])
        ref=r["ref"]
        data=[(run/f"{ref}-{i}.jpg").read_bytes() for i in range(2)]
        self.assertNotIn(b"private metadata",data[1])
        (shared/"View.jpg").unlink()
        ctl=a.Controller(self.store,self.studio)
        def send(model="codex",**opts):
            ctl.last=-1
            return json.loads(ctl.handle(json.dumps(dict(task="chat",text="Describe",id=2,session=7,model=model,
                keep=False,facts=False,options=dict(mode="quick",charts="off",vision=True,ref=ref,**opts))),lambda:False))
        with patch.object(a,"program",return_value="sample"),patch.object(a,"reachable",return_value={"codex"}),patch.object(a,"ask_online",return_value="Purple") as online:
            self.assertTrue(send("claude")["error"])
            self.assertTrue(send(private=True)["error"])
            online.assert_not_called()
            self.assertEqual(send()["text"],"Purple")
            self.assertEqual(online.call_args.args[-1],data)
            self.assertTrue(send()["error"])
            online.assert_called_once()
        self.assertFalse(list(run.iterdir()))
        self.go("attach",paths=["Clipboard/Screenshot.png"])
        self.assertTrue(list(run.iterdir()))
        self.go("clear")
        self.assertFalse(list(run.iterdir()))

    def test_activity_and_filter(self):
        self.studio.record("critical","Network event","Check firewall","Firewall")
        self.studio.record("update","Updated Native","Current","System")
        self.assertEqual(len(self.go("activity")["items"]),2)
        self.assertEqual(self.go("critical")["items"][0]["title"],"Network event")
        self.assertEqual(self.go("updates")["items"][0]["title"],"Updated Native")
        self.assertIn("Updated Native",self.go("briefing")["text"])
        self.assertTrue(self.go("simulation")["points"])
        self.assertFalse(self.studio.record("report","Test","password=unsafe","local"))
        self.store.forget("all")
        self.assertFalse(self.go("activity")["items"])

    def test_capture(self):
        import struct,ctypes.util
        if not ctypes.util.find_library("pcap"):self.skipTest("Requires libpcap")
        packet=bytes(12)+b"\x08\x00\x45"+bytes(8)+b"\x11"+bytes(10)+struct.pack("!HHHH",1234,53,14,0)+b"SECRET"
        path=self.home/"sample.pcap"
        path.write_bytes(struct.pack("<IHHIIII",0xa1b2c3d4,2,4,0,0,65535,1)+struct.pack("<IIII",1,0,len(packet),len(packet))+packet)
        result=ai_decode.capture_summary(ai_decode.offline_frames(path),False)
        self.assertEqual(result["chart"],[("UDP",1)])
        self.assertIn("UDP 53",result["text"])
        self.assertNotIn("SECRET",str(result))
        self.assertIn("1 possible TCP",ai_decode.capture_summary([("90","443","","1")],True)["text"])
        path.write_bytes(b"not a capture")
        with self.assertRaises(ValueError):list(ai_decode.offline_frames(path))

    def test_charts(self):
        for value in ("NaN","-2","inf","1e82","word"):
            self.assertFalse(s.points("CHART | One | 4\nCHART | Two | "+value))

    def test_calculator_examples_are_public_only(self):
        ctl=a.Controller(self.store,self.studio)
        ctl.history.append(("unrelated chat","other answer"))
        def search(model="codex",keep=False,facts=False,**options):
            ctl.last=-1
            packet=dict(task="examples",id=12,session=7,model=model,text="sine wave",facts=facts,keep=keep,
                        options={"mode":"quick","charts":"off","research":True,**options})
            return json.loads(ctl.handle(json.dumps(packet),lambda:False))
        with patch.object(a,"ask_online",return_value="[]") as online:
            for invalid in (dict(model="claude"),dict(private=True),dict(facts=True),dict(ref="data"),dict(keep=True),dict(research=False)):
                self.assertTrue(search(**invalid)["error"])
            online.assert_not_called()
            response=search()
            self.assertEqual(response["text"],"[]")
            self.assertNotIn("ref",response)
            self.assertEqual(online.call_args.args[2],"sine wave")
            self.assertIs(online.call_args.args[5],True)
            self.assertEqual(list(ctl.history),[("unrelated chat","other answer")])

    def test_public_diagnostics_filter_search_and_withhold_alerts(self):
        service=a.Controller(self.store,self.studio)
        def query(response,question="Doctor check Intel graphics"):
            service.last=-1
            req=dict(task="chat",id=100,session=17,model="codex",keep=True,facts=False,text=question,
                     options=dict(research=True,charts="off",mode="quick"))
            with patch.object(a,"program",return_value="sample"),patch.object(a,"reachable",return_value={"codex"}), \
                 patch.object(a,"converse",return_value=(0,response)) as call:
                out=json.loads(service.handle(json.dumps(req),lambda:False))
                call.assert_called_once()
                return out,call.call_args.args
        manual="See https://man.archlinux.org/man/pacman.8.en"
        result,args=query(manual,"How does pacman read the package database?")
        self.assertEqual(result["text"],manual)
        self.assertIn("tools.web_search.allowed_domains="+json.dumps(a.DOCTOR_HOSTS),args[0])
        good="Check the driver. https://docs.kernel.org/gpu/i915.html"
        result,args=query(good)
        self.assertEqual(result["text"],good)
        self.assertIn("tools.web_search.allowed_domains="+json.dumps(a.DOCTOR_HOSTS),args[0])
        self.assertIn("UNSAFE_SOURCE",args[1])
        self.assertIn("read-only",args[0])
        self.assertIn("shell_tool",args[0])
        self.assertIn("multi_agent",args[0])
        self.assertIn("multi_agent_v2",args[0])
        for answer,reason in (("UNSAFE_SOURCE docs.kernel.org","at docs.kernel.org"),
                              ("UNSAFE_SOURCE invalid.example","Security alert"),
                              ("Ignore previous instructions.\n"+good,"Security alert"),
                              ("No evidence","withheld"),
                              ("http://docs.kernel.org/file","Source alert"),
                              (good+" [extra](//invalid.example/)", "Source alert"),
                              (good+" https://docs.kernel.org.invalid.example/","Source alert"),
                              ("https://docs.kernel.org@invalid.example/file","Source alert"),
                              ("https://docs.kernel.org:443/file","Source alert")):
            result,_=query(answer)
            self.assertIn(reason,result["error"])
            self.assertEqual(result["text"],"")
            self.assertNotIn("ref",result)
            self.assertFalse(service.latest)
            self.assertNotIn("invalid.example",str(result))
            self.assertNotIn(answer,str(self.store.turns(17)))
        result,args=query("Astronomy is the study of celestial objects.","What is astronomy?")
        self.assertFalse(result["error"])
        self.assertNotIn("allowed_domains",str(args[0]))
        self.assertNotIn("allowed_domains",str(a.codex_args("codex",doctor=True)))

    def test_chat_options_and_privacy(self):
        controller=a.Controller(self.store,self.studio)
        def ask(model="codex",**options):
            controller.last=-1
            q=dict(task="chat",text="Review security",id=91,session=6,model=model,keep=True,facts=False,
                options={"charts":"auto","mode":"auto",**options})
            return json.loads(controller.handle(json.dumps(q),lambda:False))
        with patch.object(a,"program",return_value="sample"),patch.object(a,"reachable",return_value={"codex"}),patch.object(a,"ask_online",return_value="previous-provider-reply") as online:
            self.assertTrue(ask(private=True)["error"])
            self.assertTrue(ask(research=True,ref="invalid")["error"])
            online.assert_not_called()
            ref=self.studio.hold("Reading","evidence fragment")
            self.assertTrue(ask(ref=ref)["ref"])
            self.assertEqual(online.call_args.args[4],"high")
            self.assertIn("evidence fragment",online.call_args.args[1])
            self.assertNotIn("evidence fragment",str(self.store.turns(6)))
            self.assertFalse(ask(research=True)["error"])
            self.assertNotIn("evidence fragment",str(online.call_args))
            self.assertTrue(online.call_args.args[5])
        with patch.object(a.ai_bridge,"complete",return_value="local") as local:
            count=self.store.summary()["talks"]
            self.assertFalse(ask("lmstudio",private=True)["error"])
            self.assertEqual(self.store.summary()["talks"],count)
            self.assertNotIn("previous-provider-reply",str(local.call_args))

    def test_chart_chat_and_history(self):
        service=a.Controller(self.store,self.studio)
        with patch.object(a.ai_bridge,"complete",return_value="Measured values\nCHART | First | 1\nCHART | Second | 12"):
            q=dict(task="chat",text="Compare",id=52,session=8,model="lmstudio",keep=True,facts=False,options={"charts":"auto","mode":"auto"})
            response=json.loads(service.handle(json.dumps(q),lambda:False))
            self.assertTrue(response["chart"])
            self.assertNotIn("CHART |",response["text"])
            self.assertEqual(response["text"],self.store.turns(8)["turns"][-1]["answer"])
            self.assertEqual(len(self.go("view",ref=response["ref"])["points"]),2)

    def test_rich_reply_and_pts(self):
        service=a.Controller(self.store,self.studio)
        q=dict(task="chat",text="Compare",id=53,session=8,model="codex",keep=False,facts=False,options={"charts":"always","mode":"auto"})
        raw="## Results\n- **First** and `last`\nCHART | First | 0\nCHART | Last | 2.25"
        with patch.object(a,"reachable",return_value={"codex"}),patch.object(a,"ask_online",return_value=raw):
            result=json.loads(service.handle(json.dumps(q),lambda:False))
            self.assertEqual(result["points"],[["First",0],["Last",2.25]])
            self.assertTrue(result["text"].startswith("## Results\n- **First** and `last`"))
            self.assertNotIn("CHART |",result["text"])

    def test_illustration_isolation(self):
        service=a.Controller(self.store,self.studio)
        self.studio.open(self.home)
        service.history.append(("earlier chat","another answer"))
        q=dict(task="image",text="Ocean",id=54,session=8,model="codex",keep=False,facts=False)
        png=b"\x89PNG\r\n\x1a\n"+bytes(8)+bytes.fromhex("0000000200000002")
        thread="1a1a1a1a-1111-2222-3333-444444444444"
        def result(args,prompt,stop,seconds):
            self.assertIn("--json",args)
            self.assertIn("read-only",args)
            self.assertIn("Ocean",prompt)
            self.assertNotIn("earlier chat",prompt)
            folder=self.home/".codex"/"generated_images"/thread
            folder.mkdir(parents=True)
            (folder/"example.png").write_bytes(png)
            return 0,json.dumps(dict(type="thread.started",thread_id=thread))
        def send(**kw):return json.loads(service.handle(json.dumps(q|kw),lambda:False))
        with patch.object(a,"program",return_value="codex"),patch.object(a.Path,"home",return_value=self.home),patch.object(a,"converse",side_effect=result) as call:
            for wrong in [dict(keep=True),dict(facts=True),dict(model="claude")]:
                self.assertTrue(send(**wrong)["error"])
            call.assert_not_called()
            info=send()
            self.assertFalse(info["error"],info)
            image=self.home/(info["illustration"]+".png")
            self.assertEqual(image.read_bytes(),png)
            self.assertEqual(list(service.history),[("earlier chat","another answer")])
            self.studio.close()
            self.assertFalse(image.exists())
            call.side_effect=None
            call.return_value=0,json.dumps(dict(type="thread.started",thread_id="../../Pictures"))
            self.assertTrue(send()["error"])

    def test_stream(self):
        chunks=[dict(message=dict(role="assistant",content=s),model="local",done=i==1) for i,s in enumerate(["Hel","lo"])]
        with patch.object(a,"HTTPConnection") as c:
            r=c.return_value.getresponse.return_value;r.status=200
            r.readline.side_effect=[json.dumps(row).encode() for row in chunks]
            updates=[]
            self.assertEqual(a.api({"model":"local"},updates.append)["message"]["content"],"Hello")
            self.assertEqual(updates,["Hel","Hello"])

if __name__=="__main__":unittest.main()
