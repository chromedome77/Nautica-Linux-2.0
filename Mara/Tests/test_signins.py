import sys, json, os, unittest, subprocess
from pathlib import Path
from unittest.mock import patch
sys.path.insert(0,str(Path(__file__).resolve().parents[1]/"Guard"))
import signins as s

NOW=1800000000
NAMES={"member":1000,"root":0,"greeter":50}
def row(msg,exe="/usr/lib/ssh/sshd-session",age=1,pid=1,uid=0):
    return {"__REALTIME_TIMESTAMP":str((NOW-age)*1000000),"_BOOT_ID":"boot","_PID":str(pid),
            "_EXE":exe,"_UID":str(uid),"MESSAGE":msg}
def show(*rows):
    return s.summarize(rows,NAMES,NOW)

class Evidence(unittest.TestCase):
    def test_source_and_outcome(self):
        text=show(row("Failed password for member from ::ffff:192.0.2.10 port 5588 ssh2",age=5),
                  row("Accepted publickey for member from 192.0.2.10 port 5789 ssh2: PRIVATE"),
                  row("Failed keyboard-interactive/pam for invalid user SECRET from 2001:db8::3 port 99 ssh2"))
        self.assertIn("2 failed · 1 accepted",text)
        self.assertIn("2 distinct IPs",text)
        self.assertIn("192.0.2.10 · member · publickey",text)
        self.assertIn("2001:db8::3 · unknown account · keyboard-interactive/pam",text)
        self.assertIn("Review success at",text)
        for word in ("PRIVATE","SECRET","5789"):self.assertNotIn(word,text)

    def test_no_false_correlation(self):
        text=show(row("Failed password for member from 192.0.2.1 port 45",age=5),
                  row("Accepted publickey for root from 192.0.2.1 port 46"),
                  row("Accepted password for member from 192.0.2.2 port 47"),
                  row("Accepted password for member from 192.0.2.1 port 48",age=6))
        self.assertNotIn("Review success",text)

    def test_greeter_review_only_within_half_hour(self):
        attempt=row("pam_unix(greetd:auth): authentication failure; user=member", "/usr/bin/greetd",age=21)
        msg="pam_unix(greetd:session): session opened for user member(uid=1000)"
        self.assertIn("Review success",show(attempt,row(msg,"/usr/bin/greetd",age=11)))
        self.assertNotIn("Review success",show(attempt,row(msg.replace("member","root"),"/usr/bin/greetd")))
        self.assertNotIn("Review success",show(dict(attempt,__REALTIME_TIMESTAMP=str((NOW-2000)*1000000)),row(msg,"/usr/bin/greetd")))

    def test_local_records_without_duplicate_pam(self):
        local="/usr/bin/login"
        text=show(row("pam_unix(login:auth): authentication failure; tty=/dev/tty5 rhost= user=member",local,5),
                  row("FAILED LOGIN 1 FROM tty5 FOR member, Authentication failure",local,4),
                  row("FAILED LOGIN 2 FROM tty5 FOR (unknown), Other",local,3),
                  row("pam_unix(greetd:session): session opened for user greeter(uid=50)", "/usr/bin/greetd"),
                  row("pam_unix(greetd:session): session opened for user member(uid=1000)", "/usr/bin/greetd"),
                  row("pam_unix(gtklock:auth): authentication failure; user=member", "/usr/bin/gtklock",uid=os.getuid()))
        self.assertIn("3 failures · 1 user sessions opened",text)
        self.assertIn("Console · tty5 · member",text)
        self.assertIn("Screen unlock",text)
        self.assertNotIn("greeter(uid",text)

    def test_invalid_username_and_pam_dedup(self):
        text=show(row("Invalid user SECRET from 192.0.2.2 port 1",age=3),
                  row("pam_unix(sshd:auth): authentication failure; rhost=192.0.2.2 user=SECRET",age=2),
                  row("Failed password for invalid user SECRET from 192.0.2.2 port 1"),
                  row("Invalid user SECOND from 192.0.2.2 port 2",pid=2),
                  row("pam_unix(xrdp-sesman:auth): authentication failure; rhost=2001:db8::5 user=root","/usr/bin/xrdp-sesman"))
        self.assertIn("2 failed · 0 accepted · 1 invalid-name",text)
        self.assertIn("Remote desktop · 2001:db8::5 · root",text)
        for marker in ("SECRET","SECOND"):self.assertNotIn(marker,text)

    def test_untrusted_and_out_of_window(self):
        msg="Failed password for member from 192.0.2.3 port 1234"
        text=show(row(msg,uid=1001),row(msg,exe="/tmp/sshd"),row(msg,age=s.WINDOW+2),
                  row(msg.replace("192.0.2.3","999.0.2.3")),row(msg,age=-2),row([7,8]),{})
        self.assertNotIn("member",text)
        self.assertIn("Coverage incomplete",text)
        self.assertIn("0 distinct IPs",text)

    def test_unavailable_and_limited(self):
        with patch.object(s,"output",side_effect=subprocess.TimeoutExpired("journalctl",4)):
            self.assertIn("unavailable",s.review(NOW))
        data=b"\n".join(json.dumps(row(f"Failed password for member from 192.0.2.{i} port 10")).encode() for i in range(1,50))
        with patch.object(s,"output",side_effect=[b"{}",data]),patch.object(s,"accounts",return_value=NAMES),patch.object(s,"LIMIT",40):
            text=s.review(NOW)
        self.assertIn("40 failed",text)
        self.assertIn("8 more groups",text)
        self.assertIn("Coverage incomplete",text)
        self.assertNotIn("192.0.2.1 ·",text)
