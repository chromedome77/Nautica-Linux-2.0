"""All host changes and eligibility probes are simulated."""
import os
from pathlib import Path
import sys,unittest
from unittest.mock import patch

sys.path.insert(0,str(Path(__file__).resolve().parents[1]))
import naut
from host.system import user_accounts as users
from host.system import hardware_service


class Users(unittest.TestCase):
    def setUp(self):
        self.people={i:users.Person(i,"test"+str(i),"Example","/bin/bash",i<1002) for i in (1000,1001,1002)}
        self.enterContext(patch.object(users,"people",side_effect=lambda:self.people.copy()))
        self.run=self.enterContext(patch.object(users,"run",return_value=0))
        self.usable=self.enterContext(patch.object(users,"usable",return_value=False))
        self.enterContext(patch.object(users,"shells",return_value=["/bin/bash","/bin/sh"]))

    def test_last_admin_and_recheck(self):
        for action,value in (("role","standard"),("remove","")):
            self.assertEqual(users.change(1000,action,1001,"test1001",value),11)
        self.assertEqual(users.change(1000,"remove",1000,"test1000",""),10)
        self.assertEqual(users.change(1002,"role",1002,"test1002","admin"),15)
        self.assertEqual(users.change(1000,"role",1002,"different","admin"),10)
        self.run.assert_not_called()
        self.usable.return_value=True
        self.assertEqual(users.change(1000,"role",1001,"test1001","standard"),0)
        self.run.assert_called_once_with("gpasswd","-d","test1001","wheel")
        self.assertEqual(users.change(1000,"role",1002,"test1002","admin"),0)
        self.run.assert_called_with("gpasswd","-a","test1002","wheel")
        self.assertEqual(users.change(1000,"remove",1001,"test1001",""),0)
        self.run.assert_called_with("userdel","test1001")
        self.people.pop(1001)
        self.assertEqual(users.change(1000,"role",1000,"test1000","standard"),11)

    def test_eligible_admin(self):
        with patch.object(users,"trusted",return_value=True),patch.object(users.subprocess,"check_output") as read:
            current="Account expires : never\nPassword expires : never\nPassword inactive : never"
            for status,expiry,expected in (("L",current,False),("P",current,True),("P",current.replace("never","2000-01-01",1),False)):
                read.side_effect=["test1000 "+status,expiry]
                self.assertEqual(self.usable_impl(self.people[1000]),expected)

    usable_impl=staticmethod(users.usable)

    def test_actions(self):
        me=self.people[1002]
        self.assertFalse(users.allowed(me,self.people[1001],"password",""))
        self.assertFalse(users.allowed(me,me,"role","admin"))
        self.assertFalse(users.allowed(me,me,"shell","/usr/bin/false"))
        self.assertFalse(users.allowed(me,me,"shell","/bin/bash -c pwd"))
        self.assertTrue(users.allowed(me,me,"shell","/bin/sh"))
        self.assertFalse(users.allowed(self.people[1000],me,"full","Example:extra"))
        self.assertEqual(users.change(1000,"shell",1002,"test1002","/bin/sh"),0)
        self.run.assert_called_with("usermod","-s","/bin/sh","test1002")
        with patch.object(users,"available",return_value=True):
            self.run.side_effect=[0,1]
            self.assertEqual(users.change(1000,"add",0,"","sample"),13)
            self.run.assert_called_with("passwd","sample")
        self.assertFalse(users.allowed(self.people[1000],None,"add","--test"))

    def test_no_side_effect_in_test_or_stale_session(self):
        c=hardware_service.Controller()
        with patch.dict(os.environ,PACIFIC_TEST="1"),patch.object(os,"getuid",return_value=1000),patch.object(users.subprocess,"run") as run:
            resp=c.handle(b"refresh\tusers")
            self.assertIn("account\t1000",resp)
            self.assertIn("shell\t/bin/sh",resp)
            def apply():
                return c.handle((resp.split("\t")[1]+"\tusers\tremove\t1001\t").encode())
            self.assertIn("Test desktop",apply())
            self.assertIn("Accounts changed",apply())
            resp=c.handle(b"refresh\tusers")
            self.people.pop(1001)
            self.assertIn("Accounts changed",apply())
            run.assert_not_called()
