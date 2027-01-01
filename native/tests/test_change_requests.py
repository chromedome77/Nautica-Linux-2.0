"""What Nautica AI may ask for, and that asking never changes anything by itself."""
import json
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest
from unittest.mock import patch

sys.path.insert(0,str(Path(__file__).resolve().parents[1]))
import naut
from host.ai import ai_studio, assistant_service as service, change_requests as c
from host.ai.knowledge import Store
from host.apps import app_permissions,app_service



def app(key,name,mode="isolated",*more):
    return [f"permission\t{key}\tauto\talways\talways\tselected\talways\t1\talways",f"access\t{key}\t{mode}\t"+"a"*64,*more,f"{key}\t{name}\tyes\tLinux\t0\t0\t\t"]


ROWS=["refresh",*app("blender","Blender","isolated","directGPU\tblender"),*app("shared-1","VLC media player","network","busyApp\tshared-1"),
      *app("shared-2","Steam","account"),"steam2\tGone\tmissing\tLinux\t0\t0\t\t"]
class Apps:
    """The real vocabulary of the app service, with sample apps."""
    known=tuple(ROWS)
    choices,reach=app_service.Controller.choices,app_service.Controller.reach
SENT=[dict(id="dark",title="Dark appearance",now="1",values=["0","1"]),dict(id="dock_size",title="Dock size",now="52",low=32,high=96),
      dict(id="accent",title="Accent color",now="teal",values=["teal","rust"])]
NET='NAUTICA_REQUEST {"app":"Blender","permission":"network","value":"internet","duration":"once"}'


class Requests(unittest.TestCase):
    def setUp(self):
        self.home=Path(self.enterContext(tempfile.TemporaryDirectory()))

    def ask(self,question,previous="",facts=True):
        r=c.Requests(question,previous,Apps,self.home,facts,SENT)
        r.text=r.guide()
        return r

    def test_ordinary_questions_get_nothing(self):
        self.assertEqual(self.ask("What is the capital of France?").text,"")
        self.assertNotIn("SETTINGS",self.ask("Is Blender allowed online?").text)

    def test_present_permissions_are_explained(self):
        said=self.ask("What permissions does VLC have?").text
        self.assertIn("VLC media player (running): network network",said)
        self.assertNotIn("Blender:",said)
        self.assertIn("whole Linux account until logout",self.ask("Which access does Steam have?").text)
        self.assertNotIn("PERMISSIONS NOW",self.ask("Allow Blender online",facts=False).text)

    def test_camera_and_microphone_of_an_app_with_its_own_space(self):
        rows=["refresh",*app("fox","Firefox","closed","space\tfox","devices\tfox\t0\t1")]
        with patch.object(Apps,"known",tuple(rows)):
            asked=self.ask("Let Firefox use the camera")
            self.assertIn("; camera off; microphone on",asked.text)
            request=asked.take('NAUTICA_REQUEST {"app":"Firefox","permission":"camera","value":"on","duration":"once"}')[1]
        self.assertEqual(request,dict(kind="app",id="fox",field="camera",value="on",life="always"))

    def test_app_request(self):
        for question in ("Allow Blender to use the internet once","Erlaube Blender das Internet"):
            shown,request=self.ask(question).take("Blender can then load add-ons.\n\n"+NET)
            self.assertEqual(request,dict(kind="app",id="blender",field="network",value="internet",life="once"))
            self.assertNotIn(c.MARK,shown)
            self.assertIn("until you approve",shown)

    def test_follow_up_keeps_the_app(self):
        self.assertTrue(self.ask("Yes, do it","Can you allow Blender online?").take(NET)[1])
        self.assertTrue(self.ask("Give it internet access","What is Blender?").take(NET)[1])
        self.assertIsNone(self.ask("Turn on dark mode","Allow Blender online").take(NET)[1])

    def test_only_the_persons_words_start_a_request(self):
        """An answer that was steered by a file, a fact or a page reaches nobody."""
        for question in ("What does this log say?","Why is Blender slow?","Allow VLC online"):
            shown,request=self.ask(question).take("Sure.\n"+NET)
            self.assertIsNone(request,question)
            self.assertNotIn(c.MARK,shown)
            self.assertIn("nothing was changed",shown)

    def test_refused_shapes(self):
        ask=self.ask("Allow Blender the network and turn on dark mode")
        for line in ('{"app":"Blender","permission":"network","value":"everything"}','{"app":"Blender","permission":"root","value":"on"}',
                     '{"app":"Steam","permission":"network","value":"internet"}','{"setting":"noSelfRepair","value":"1"}','{"setting":"dark","value":"2"}',
                     '{"setting":"dock_size","value":"5"}','{"setting":"brightness","value":"50"}','{"page":"../x"}','{"command":"rm"}','{"app":["Blender"],"permission":"network","value":"internet"}',
                     '{"app":"Blender","permission":"network","value":"internet","duration":"forever"}','{"app":"Blender","permission":"network","value":"internet","sudo":"1"}','oops',"["*5000):
            self.assertIsNone(ask.take("x\n"+c.MARK+" "+line)[1],line[:60])
        self.assertIsNone(ask.take(NET+"\n"+NET)[1])

    def test_lines_in_other_dress(self):
        ask=self.ask("Turn on dark mode")
        for text in ('```\nNAUTICA_REQUEST {"setting":"dark","value":"1"}\n```','**NAUTICA_REQUEST {"setting":"dark","value":1}**','- `NAUTICA_REQUEST: {"setting":"dark","value":true}`'):
            shown,request=ask.take("Dark it is.\n"+text)
            self.assertEqual(request,dict(kind="setting",id="dark",value="1"),text)
            self.assertNotIn("`",shown)
        self.assertEqual(c.partial("Dark it is.\nNAUTICA_RE"),"Dark it is.")

    def test_removing_is_kept_and_broad_access_has_no_duration(self):
        ask=self.ask("Change Blender")
        def life(field,value):return ask.take(c.MARK+json.dumps(dict(app="Blender",permission=field,value=value,duration="once")).join((" ","")))[1]["life"]
        self.assertEqual([life(*p) for p in (("network","isolated"),("gpu","off"),("all","off"),("access","account"),("pages","on"),("gpu","on"))],["always"]*5+["once"])

    def test_values_come_from_the_running_desktop(self):
        """Whatever the desktop sends is on offer, also a color nobody wrote down here."""
        import plistlib
        folder=self.home/".local/share/pacific-native/Preferences"
        folder.mkdir(parents=True)
        (folder/"org.pacific.appearance.plist").write_bytes(plistlib.dumps({"widgetTheme":"Ink","systemFont":"nonsense"}))
        ask=self.ask("Change the look")
        for line in ("dark: Dark appearance [0 off, 1 on] now 1","accent: Accent color [teal, rust] now teal","dock_size: Dock size [32-96] now 52"):
            self.assertIn(line,ask.text)
        self.assertRegex(ask.text,r"(?m)^widgetTheme: .* now Ink$")
        self.assertRegex(ask.text,r"(?m)^systemFont: .*\]$")
        self.assertEqual(ask.take(c.MARK+' {"setting":"accent","value":"rust"}')[1]["value"],"rust")
        self.assertIsNone(ask.take(c.MARK+' {"setting":"accent","value":"blue"}')[1])
        self.assertLess(len(ask.text),9000)

    def test_damaged_settings_are_refused(self):
        for bad in ({},[1],[dict(id="x",title="X")],[SENT[0]|{"id":"a b"}],[SENT[0]|{"title":"a\nb"}],[SENT[1]|{"high":10**9}],[SENT[0]|{"values":["1"]*99}],[SENT[0]]*17):
            with self.assertRaises(ValueError):c.live(bad)

    def test_permissions_are_those_of_the_store(self):
        self.assertEqual({k:Apps.choices[k] for k in app_permissions.VALUES},app_permissions.VALUES)
        self.assertEqual(set(Apps.reach),{*app_permissions.BROAD,"build"})
        self.assertIn("network: "+", ".join(app_permissions.VALUES["network"]),self.ask("Allow Blender online").text)


class Chat(unittest.TestCase):
    """Through the real assistant service, with a stand-in for the online model."""
    def setUp(self):
        self.home=Path(self.enterContext(tempfile.TemporaryDirectory()))
        self.enterContext(patch.object(Path,"home",return_value=self.home))
        self.store=Store(self.home)
        self.ctrl=service.Controller(self.store,ai_studio.Studio(self.store),apps=Apps)

    def say(self,text,answer,**options):
        opts=dict(mode="quick",charts="off",ref="",report=False,research=False,investigate=False,private=False,vision=False)|options
        packet=json.dumps(dict(model="codex",task="chat",text=text,id=1,session=5,facts=False,keep=False,options=opts,live=SENT))
        self.ctrl.last=-1
        with patch.object(service,"program",return_value="/usr/bin/codex"),patch.object(service,"reachable",return_value={"codex"}),patch.object(service,"ask_online",return_value=answer) as sent:
            return json.loads(self.ctrl.handle(packet,lambda:False)),sent.call_args.args[1]

    def test_request_reaches_the_desktop(self):
        reply,system=self.say("Allow Blender online once","Fine.\n"+NET)
        self.assertEqual(reply["request"]["id"],"blender")
        self.assertIn("NAUTICA_REQUEST",system)
        self.assertNotIn(c.MARK,reply["text"]+str(self.ctrl.history))

    def test_a_real_address_is_not_called_a_label(self):
        """The model works with a placeholder and is told so. The person reads the real address."""
        sent=[]
        def answer(model,system,prompt,*rest):
            sent.append((system,prompt))
            return "Run nmap network-address-1"
        opts=dict(mode="quick",charts="off",ref="",report=False,research=False,investigate=False,private=False,vision=False)
        packet=json.dumps(dict(model="codex",task="chat",text="How do I scan 10.0.10.11?",id=1,session=5,facts=False,keep=False,options=opts))
        with patch.object(service,"program",return_value="/usr/bin/codex"),patch.object(service,"reachable",return_value={"codex"}),patch.object(service,"ask_online",side_effect=answer):
            reply=json.loads(self.ctrl.handle(packet,lambda:False))
        system,prompt=sent[0]
        self.assertNotIn("10.0.10.11",system+prompt)
        self.assertIn("These names stand for real values: network-address-1.",system)
        self.assertIn("nmap 10.0.10.11",reply["text"])

    def test_public_research_cannot_request(self):
        reply,system=self.say("Allow Blender online once","Fine. https://docs.kernel.org/\n",research=True)
        self.assertIsNone(reply["request"])
        self.assertNotIn(c.MARK,system)


class Approval(unittest.TestCase):
    """Broad access waits for the administrator's dialog and compares the app again afterwards."""
    def setUp(self):
        self.home=Path(self.enterContext(tempfile.TemporaryDirectory()))
        self.enterContext(patch.object(Path,"home",return_value=self.home))
        self.ctrl=app_service.Controller()
        self.stamp="a"*64
        self.enterContext(patch.object(self.ctrl,"spec",lambda key,shared=None:(("/usr/bin/true",),self.stamp)))
        self.enterContext(patch.object(self.ctrl,"publish"))
        self.enterContext(patch.object(self.ctrl,"look"))

    def dialog(self,code):
        file=self.home/"admin"
        file.write_text(f"#!/bin/sh\nprintf '%s\\n' \"$@\" > {self.home}/asked\nexit {code}\n")
        file.chmod(0o700)
        return patch.object(app_service.app_management,"ADMIN",file)

    def ask(self,mode="account",stamp=None):
        return self.ctrl.handle(f"approve 7\tsteam\t{stamp or self.stamp}\t{mode}".encode(),lambda:False).split("\n")[0]

    def finish(self):
        self.ctrl.approval[0].wait(5)
        return self.ctrl.handle(b"timeout",lambda:False).split("\n")[0]

    def test_approved_declined_and_no_dialog(self):
        for code,answer,mode in ((126,"declined","isolated"),(125,"unavailable","isolated"),(1,"unavailable","isolated"),(0,"allowed","account")):
            with patch.dict("os.environ",PACIFIC_TEST="0"),self.dialog(code):
                self.assertEqual(self.ask(),"approvalWaiting\t7")
                self.assertEqual(self.ctrl.timeout(),.5)
                self.assertEqual(self.ctrl.grants.mode("steam",self.stamp),"isolated")
                self.assertEqual(self.finish(),"approval\t7\t"+answer)
                self.assertEqual(self.ctrl.grants.mode("steam",self.stamp),mode)
        said=(self.home/"asked").read_text()
        self.assertIn("let Steam use your whole Linux account until logout",said)
        self.assertIn("/usr/bin/true",said)

    def test_app_that_changes_during_the_dialog(self):
        with patch.dict("os.environ",PACIFIC_TEST="0"),self.dialog(0):
            self.ask()
            self.stamp="b"*64
            self.assertEqual(self.finish(),"approval\t7\tchanged")
            self.assertEqual(self.ctrl.grants.mode("steam",self.stamp),"isolated")
            self.assertEqual(self.ask(stamp="a"*64),"approval\t7\tchanged")

    def test_one_dialog_and_no_dialog_from_a_test_desktop(self):
        with patch.dict("os.environ",PACIFIC_TEST="1"),self.dialog(0):
            self.assertEqual(self.ask(),"approval\t7\tunavailable")
            self.assertFalse((self.home/"asked").exists())
        with patch.dict("os.environ",PACIFIC_TEST="0"),self.dialog(0):
            self.ask()
            self.assertEqual(self.ask(),"approval\t7\tbusy")
            self.finish()
        for bad in ("network","isolated","root"):
            self.assertEqual(self.ask(bad),"denied")


if __name__=="__main__":unittest.main()
