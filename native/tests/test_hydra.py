"""Terminal nodes with real programs: what wires carry, how jobs end, and who may open more terminals."""
import json
import os
from pathlib import Path
import socket
import subprocess
import sys
import tempfile
import threading
import time
import unittest
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import naut
from host.ai import change_requests
from host.apps import terminal_nodes as t


class Hydra(unittest.TestCase):
    def setUp(self):
        self.home = Path(self.enterContext(tempfile.TemporaryDirectory()))
        (self.home/"bin").mkdir()
        self.nodes = t.Nodes()
        self.addCleanup(self.nodes.close)

    def program(self, name, text):
        path = self.home/"bin"/name
        path.write_text("#!/bin/bash\n"+text)
        path.chmod(0o755)

    def start(self, **job):
        job = dict(id="a", kind="command", task="true", folder=".", edits=False, opens=False, first=True, keep=True,
                   tell=False, given=[], rows=24, columns=80)|{"from": []}|job
        ours, theirs = socket.socketpair(socket.AF_UNIX, socket.SOCK_SEQPACKET)
        self.addCleanup(ours.close)
        ours.settimeout(8)
        env = dict(PATH=f"{self.home}/bin:/usr/bin", TERM="xterm", HOME=str(self.home))
        with theirs:
            self.nodes.start(theirs, json.dumps(job).encode(), lambda: env, lambda text: self.home)
        word, fds, *_ = socket.recv_fds(ours, 64, 1)
        self.assertEqual(word, b"pty\0")
        self.addCleanup(os.close, fds[0])
        return ours, fds[0]

    def run_job(self, **job):
        line, pty = self.start(**job)
        self.live = []
        while (words := line.recv(32768)).startswith(b"live "):
            self.live.append(json.loads(words[5:]))
        status, _, news = words.partition(b"\n")
        os.set_blocking(pty, False)
        try:
            shown = os.read(pty, 65536)
        except OSError:
            shown = b""
        return int(status.split()[1]), json.loads(news), shown

    def text(self, name="a"):
        return self.nodes.texts[name][1]

    def test_project_alias_cannot_select_home(self):
        job=dict(id="a",kind="claude",task="test",folder="~/link",projectOnly=True)
        job["from"]=[]
        ours,theirs=socket.socketpair(socket.AF_UNIX,socket.SOCK_SEQPACKET)
        with ours,theirs:
            self.nodes.start(theirs,json.dumps(job).encode(),lambda:dict(HOME=str(self.home)),lambda _:self.home)
            self.assertEqual(ours.recv(32),b"folder")

    def test_text_is_input_and_never_a_command(self):
        status, _, shown = self.run_job(task="printf 'one\\n$(touch oops)\\n'; echo aside >&2")
        self.assertEqual((status, self.text()), (0, b"one\n$(touch oops)\n"))
        self.assertIn(b"aside", shown)
        self.assertIn(b"one\r\n", shown)
        self.run_job(id="b", task="test ! -t 0 && test -e /dev/tty && wc -l", **{"from": [["a", "Command"]]})
        self.assertEqual(self.text("b").strip(), b"2")
        self.assertFalse((self.home/"oops").exists())

    def test_ends(self):
        self.assertEqual(self.run_job(task="exit 3")[0], 3)
        self.assertEqual(self.run_job(task="printf 'ended 0\\n'; kill -9 $$")[0], 137)
        self.assertEqual(self.run_job(kind="claude", task="x")[0], 127)
        begun = time.monotonic()
        self.assertEqual(self.run_job(task="sleep 60 & echo up")[0], 0)
        self.assertLess(time.monotonic()-begun, 3)

    def test_hanging_up_ends_everything(self):
        line, _ = self.start(task="setsid -f sleep 61; sleep 62 & echo $$ > leader; wait")
        until = time.monotonic()+3
        while not (self.home/"leader").exists() or not (self.home/"leader").read_text():
            self.assertLess(time.monotonic(), until)
            time.sleep(.02)
        leader = int((self.home/"leader").read_text())
        self.assertGreater(len(list(t.session_members(leader))), 1)
        line.close()
        self.nodes.threads[0].join(4)
        self.assertEqual(list(t.session_members(leader)), [])
        subprocess.run(["pkill", "-xf", "sleep 61"])

    def test_talk_remembers_and_rights_stay_narrow(self):
        self.program("claude", 'printf "%s\\n" "$*" > args; cat > in; echo "claude $(grep -c . in)"')
        self.program("codex", 'printf "%s\\n" "$*" > cargs; cat > cin; echo "codex says"')
        self.run_job(id="a", kind="claude", task="Discuss")
        self.run_job(id="b", kind="codex", task="Check", **{"from": [["a", "Claude · Discuss"]]})
        self.assertIn("### Claude · Discuss\n\nclaude 0", (self.home/"cin").read_text())
        self.assertIn("--sandbox read-only", (self.home/"cargs").read_text())
        self.run_job(id="a", kind="claude", task="Discuss", first=False, **{"from": [["b", "Codex"]]})
        said = (self.home/"in").read_text()
        self.assertEqual(said, "### You, earlier\n\nclaude 0\n\n### Codex\n\ncodex says")
        args = (self.home/"args").read_text()
        self.assertIn("--permission-mode default", args)
        self.assertNotIn("OPEN CLAUDE", args)
        self.run_job(id="a", kind="claude", task="Discuss", **{"from": [["b", "Codex"]]})
        self.assertNotIn("You, earlier", (self.home/"in").read_text())

    def test_review_tail_preserves_wire_bytes(self):
        job={"kind":"codex","id":"review","from":[]}
        history=self.nodes.talks["review"]=[]
        for n in (0,5,7,8,9,11,12,20,21,22,23,35,100,4096):
            history.append((None,"Peer · test",b"  "+b"x"*n+b"\n"))
            raw=b"\n\n".join(b"### "+name.encode()+b"\n\n"+body.strip() for _,name,body in history)
            for limit in (1,17,19,20,21,len(raw)-1,len(raw),len(raw)+1):
                with patch.object(t,"READ",limit):
                    expected=raw if len(raw)<=limit else b"[Earlier text left out]\n"+raw[-limit:]
                    self.assertEqual(self.nodes.input(job),expected)

    def test_helpers_only_when_allowed(self):
        self.program("claude", 'echo "Plan"; echo "OPEN CODEX: read a"; echo "- OPEN CLAUDE: read b"; echo "OPEN COMMAND: rm -rf x"; for i in 1 2 3 4; do echo "OPEN CODEX: n$i"; done')
        self.assertNotIn("open", self.run_job(kind="claude", task="x")[1])
        news = self.run_job(kind="claude", task="x", opens=True)[1]
        self.assertEqual([row[:2] for row in news["open"]], [["codex", "read a"], ["claude", "read b"], ["codex", "n1"], ["codex", "n2"]])
        self.assertNotIn("open", self.run_job(task="echo OPEN CODEX: x", opens=True)[1])

    def test_alone_has_wider_but_bounded_rights(self):
        self.program("claude", 'printf "%s\\n" "$*" > args; for i in $(seq 20); do echo "OPEN CODEX: n$i"; done')
        news = self.run_job(kind="claude", task="x", opens=True, alone=True, left=15)[1]
        self.assertEqual(len(news["open"]), 15)
        said = (self.home/"args").read_text()
        self.assertIn("--permission-mode auto", said)
        self.assertIn("up to 15 more", said)
        self.assertEqual(len(self.run_job(kind="claude", task="x", opens=True, alone=True, left=99)[1]["open"]), t.CAP-1)
        self.assertEqual(self.run_job(kind="claude", task="x", opens=True, alone=True, left=0)[1].get("open"), None)
        self.assertNotIn("more helpers", (self.home/"args").read_text())
        for kind in t.AI:
            self.assertNotRegex(" ".join(t.arguments(kind, "x", True, 15, True)), "bypass|danger|skip-permissions")
        self.assertIn("workspace-write", t.arguments("codex", "x", False, 0, True))

    def test_live_progress_answer_and_saved_result(self):

        edit = dict(type="assistant", session_id="s1", message=dict(content=[dict(type="tool_use", name="Edit", input=dict(file_path=str(self.home/"a.py")))]))
        sub = edit | dict(parent_tool_use_id="x", session_id="other")
        text = dict(type="assistant", session_id="s1", message=dict(content=[dict(type="text", text="All \033]0;evil\007 good")]))
        end = dict(type="result", subtype="success", is_error=False, session_id="s1", result="All good\nOPEN CODEX: look")
        (self.home/"lines").write_text("\n".join(json.dumps(e) for e in (dict(type="system"), edit, sub, text, end)))
        self.program("claude", "cat lines")
        status, news, shown = self.run_job(id="a", kind="claude", task="Edit a", opens=True, run="r", title="Two edit a.py")
        self.assertEqual((status, news["files"], news["clash"]), (0, ["a.py"], []))
        self.assertEqual(news["open"][0][:2], ["codex", "look"])
        self.assertEqual(news["excerpt"],"All good")
        self.assertEqual(news["actions"],"Edits 1")
        self.assertIn(b"Edit ", shown)
        self.assertEqual(self.live[-1]["files"], 1)
        self.assertNotIn(b"\033]0", shown)
        self.assertTrue(self.text("a").decode().startswith("All good\nOPEN CODEX: look"))
        (self.home/"more").write_text("\n".join(json.dumps(e) for e in (dict(type="thread.started", thread_id="t"), dict(type="item.completed", item=dict(type="file_change", changes=[dict(path="a.py")])),
            dict(type="item.completed", item=dict(type="agent_message", text="Hm", phase="commentary")), dict(type="item.completed", item=dict(type="agent_message", text="Done", phase="final_answer")))))
        self.program("codex", "cat more")
        status, news, _ = self.run_job(id="b", kind="codex", task="Edit a too", run="r", title="Two edit a.py")
        self.assertEqual((status, news["clash"]), (0, ["a.py"]))
        self.assertEqual(news["excerpt"],"Done")
        self.assertIn("another agent edited them too: a.py (Claude)", self.text("b").decode())
        saved = sorted((self.home/"Library/Application Support/local.pacific.Galley/Runs").glob("* Two edit a.py/*.md"))
        self.assertEqual([p.name for p in saved], ["01 Claude.md", "02 Codex.md"])
        self.assertTrue(saved[1].read_text().endswith("Done"))
        self.assertEqual(saved[0].stat().st_mode & 0o777, 0o600)

    def test_activity_excludes_raw_output(self):
        self.program("codex", "echo raw")
        self.assertNotIn("excerpt", self.run_job(kind="codex",task="Check")[1])
        self.assertNotIn("excerpt", self.run_job(task="echo raw")[1])

    def test_progress_skips_repeated_updates(self):
        self.program("claude", """echo '{"type":"system"}'
sleep 1.2
echo '{"type":"system"}'
sleep .3""")
        self.run_job(kind="claude",task="Review")
        self.assertEqual(len(self.live),1)
        with patch.object(t,"HEARTBEAT",1):
            self.run_job(kind="claude",task="Review")
            self.assertEqual(len(self.live),2)

    def test_a_silent_agent_is_given_up(self):
        self.program("codex", "echo start; sleep 30")
        quiet, t.QUIET = t.QUIET, .6
        try:
            begin = time.monotonic()
            status = self.run_job(kind="codex", task="x", alone=True)[0]
        finally:
            t.QUIET = quiet
        self.assertEqual(status, 124)
        self.assertLess(time.monotonic()-begin, 5)
        self.assertIn(b"without a sign of life", self.text())

    def test_a_long_job_reaches_the_helper_whole(self):
        long = "Look " + "at every part "*300 + "END"
        self.program("claude", f'printf "OPEN CODEX: %s\\n" "{long}"')
        self.program("codex", 'printf "%s" "$*" > cargs')
        row = self.run_job(kind="claude", task="x", opens=True, alone=True, left=15)[1]["open"][0]
        self.assertEqual(len(row[1]), t.SHORT)
        self.run_job(id="h", kind="codex", task=row[1], whole=row[2])
        self.assertTrue((self.home/"cargs").read_text().endswith(long))

    def test_chat(self):
        self.run_job(id="b", task="cat", given=[["assistant", 1, "Grüße"]], tell=True, **{"from": [["assistant", "Nautica AI"]]})
        self.assertEqual(self.text("b").decode(), "Grüße")
        self.assertEqual(len(self.run_job(task="printf %05000d 1", tell=True)[1]["text"]), t.TOLD)

    def test_program_asks_and_gets_the_answer(self):
        place = str(self.home/"control")
        threading.Thread(target=self.nodes.listen, args=(place,), daemon=True).start()
        desk, self.nodes.desk = socket.socketpair(socket.AF_UNIX, socket.SOCK_SEQPACKET)
        until = time.monotonic()+2
        while not os.path.exists(place) and time.monotonic() < until:
            time.sleep(.01)
        main = subprocess.Popen([sys.executable, "-IB", str(Path(t.__file__).parents[2]/"start.py"), "hydra", "command", "echo done; exit 4", "--folder", self.home],
                                env=dict(os.environ, PACIFIC_HYDRA=place), stdout=subprocess.PIPE)
        desk.settimeout(8)
        ask = json.loads(desk.recv(4096))
        self.assertEqual((ask["kind"], ask["task"], ask["edits"]), ("command", "echo done; exit 4", False))
        self.run_job(task=ask["task"], token=ask["token"], keep=False)
        self.assertEqual(main.communicate(timeout=8)[0], b"done\n")
        self.assertEqual(main.returncode, 4)
        desk.close()

    def test_mcp(self):
        from host.apps import galley_mcp
        gate = threading.Event()
        class Ask:
            def __init__(self, *given):
                self.given = given
            def answer(self):
                gate.wait(3)
                return 0, repr(self.given).encode()
        galley = galley_mcp.Galley(Ask)
        def call(name, **given):
            answer = galley.reply(dict(method="tools/call", params=dict(name=name, arguments=given)))
            return answer["isError"], answer["content"][0]["text"]
        self.assertEqual([tool["name"] for tool in galley.reply(dict(method="tools/list"))["tools"]], ["open", "result", "list"])
        self.assertFalse(call("open", kind="codex", job="Look", folder="/x")[0])
        self.assertEqual(call("result", id="1", wait=0), (False, "working"))
        gate.set()
        self.assertEqual(call("result", id="1", wait=3), (False, "passed\n\n('codex', 'Look', '/x', False)"))
        self.assertIn("1 · passed", call("list")[1])
        for bad in (dict(kind="chat", job="x", folder="/x"), dict(kind="codex", job=" ", folder="/x"), dict(kind="codex", job="x", folder="x"), dict(kind="codex")):
            self.assertTrue(call("open", **bad)[0])
        self.assertTrue(call("result", id="9")[0])
        self.assertIsNone(galley.reply(dict(method="nothing")))

    def test_bad_jobs(self):
        for bad in (dict(kind="chat"), dict(task=" "), dict(task="a\0b"), dict(task="x"*4001)):
            with self.assertRaises(PermissionError):
                self.start(**bad)

    def test_chat_proposes_only_what_the_person_named(self):
        class Apps:
            known, choices, reach = ("refresh",), {}, {}
        line = 'NAUTICA_REQUEST {"terminal":"codex","job":"Read the tests.","folder":"~/Projects/x"}'
        def check(question, line=line):
            return change_requests.Requests(question, "", Apps, self.home, False).take("Here.\n"+line)[1]
        self.assertEqual(check("Let Codex check ~/Projects/x in a terminal"), dict(kind="terminal", id="codex", field="~/Projects/x", value="Read the tests."))
        self.assertIsNone(check("Let Codex check my project"))
        self.assertIsNone(check("What is in ~/Projects/x?"))
        self.assertIsNone(check("Let Codex check ~/Projects/x", line.replace("codex", "bash")))
        self.assertIsNone(check("Let Codex check ~/Projects/x", line.replace("Read", "R"*181)))


if __name__ == "__main__":
    unittest.main()
