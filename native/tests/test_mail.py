import os,sys,tempfile,unittest
from pathlib import Path
from unittest.mock import patch,Mock
sys.path.insert(0,str(Path(__file__).resolve().parents[1]))
import naut
from host.network import mail_service as mail
from host.files.variants_service import Controller

class Share(unittest.TestCase):
    def setUp(self):
        self.folder=Path(self.enterContext(tempfile.TemporaryDirectory(dir="/dev/shm")))
        self.sharing=Controller(self.folder,False)
        self.c=mail.Controller(self.sharing,None)
        self.c.open(self.folder)
        self.sender="sender"+"@"+"example.invalid"
        self.to="recipient"+"@"+"example.invalid"
        self.password="a"*16
        self.enterContext(patch.dict(os.environ,PACIFIC_TEST="0"))
        self.store=self.enterContext(patch.object(mail,"keyring",return_value=(self.sender,self.password)))
        self.smtp=self.enterContext(patch.object(mail,"gmail"))
        self.c.handle(b"refresh")

    def command(self,*args):return self.c.handle("\t".join(args).encode())
    def prepare(self,key=""):
        self.c.body.write_text("Hello\nWorld")
        result=self.command("prepare",self.to,"Subject",key)
        self.assertEqual(self.c.body.stat().st_size,0)
        return result.strip().split("\t")[-1]

    def test_verify_before_saving(self):
        result=self.command("save",self.sender,self.password)
        self.assertNotIn(self.password,result)
        self.smtp.assert_called_once_with(self.sender,self.password)
        self.store.assert_called_with("store",self.sender+"\t"+self.password)
        self.store.reset_mock()
        self.smtp.side_effect=mail.smtplib.SMTPAuthenticationError(535,b"Denied")
        self.assertIn("rejected",self.command("save",self.sender,self.password))
        self.store.assert_not_called()
        self.assertNotIn(self.password,self.command("save",self.sender,self.password+"anything"))
        with patch.dict(os.environ,PACIFIC_TEST="1"):
            self.smtp.reset_mock()
            self.command("save",self.sender,self.password)
            self.smtp.assert_not_called()
            self.store.assert_not_called()

    def test_cancel_stale_and_duplicate(self):
        for command in ("cancel","refresh"):
            token=self.prepare()
            self.command(command)
            self.command("send",token)
        token=self.prepare()
        self.store.return_value=(self.to,self.password)
        self.command("send",token)
        self.store.return_value=(self.sender,self.password)
        token=self.prepare()
        self.smtp.assert_not_called()
        self.command("send",token)
        self.command("send",token)
        self.smtp.assert_called_once()
        message=self.smtp.call_args.args[-1]
        self.assertEqual(message["To"],self.to)
        self.assertEqual(message.get_content(),"Hello\nWorld\n")

    def test_files_are_snapshots_and_headers_are_safe(self):
        path=self.sharing.own.root/"Documents"/"Selected.txt"
        path.parent.mkdir(mode=0o700,parents=True)
        path.write_text("Before")
        path.chmod(0o600)
        path.with_suffix(".link").symlink_to(path)
        for key in ("local:Documents/../Selected.txt","local:Documents/Selected.link","other:Pacific-Hybrid/Documents/Selected.txt"):
            self.prepare(key)
            self.assertIsNone(self.c.pending)
        for to in (self.to+"\rBcc: other",self.to+","+self.sender,"-x",self.to+" "):
            self.assertNotIn("review\t",self.command("prepare",to,"Safe",""))
        token=self.prepare("local:Documents/Selected.txt")
        path.write_text("After")
        self.command("send",token)
        attachment=next(self.smtp.call_args.args[-1].iter_attachments())
        self.assertEqual(attachment.get_payload(decode=True),b"Before")

    def test_verified_tls_and_secret_pipe(self):
        server=Mock()
        with patch.object(mail.smtplib,"SMTP_SSL",return_value=server) as connect:
            self.smtp_impl(self.sender,self.password)
            self.assertEqual(connect.call_args.args,("smtp.gmail.com",465))
            self.assertTrue(connect.call_args.kwargs["context"].check_hostname)
            server.send_message.assert_not_called()
        with patch.object(mail.subprocess,"run",return_value=Mock(returncode=0)) as run:
            self.store_impl("store",self.password)
            self.assertNotIn(self.password,str(run.call_args.args))
            self.assertEqual(run.call_args.kwargs["input"],self.password.encode())
    smtp_impl=staticmethod(mail.gmail)
    store_impl=staticmethod(mail.keyring)
