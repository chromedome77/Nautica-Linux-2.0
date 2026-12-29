import os
from pathlib import Path
import signal
import subprocess
import sys
import tempfile
import time
import unittest
from unittest.mock import patch

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import naut
from host.system import process_apps
from host.system import process_control as control
from host.system import processes

HERE = Path(__file__).resolve().parents[1]


def rows(answer, kind="p"):
    return [r.split("\t") for r in answer.splitlines() if r.split("\t")[0] == kind]


class Reading(unittest.TestCase):
    def test_widget_skips_process_inventory_and_never_replaces_full_sample(self):
        controller=processes.Controller()
        with patch.object(controller,"processes",side_effect=AssertionError):
            data=controller.handle(b"summary;",lambda: False)
            for kind in ("cpu","mem","net","summary"):
                self.assertTrue(rows(data,kind))
            self.assertFalse(rows(data))
            self.assertIs(controller.handle(b"summary;",lambda: False),data)
        full=controller.handle(b"sample\t0\t0;",lambda: False)
        self.assertTrue(rows(full))
        self.assertFalse(rows(full,"summary"))

    def test_a_name_can_hold_anything(self):
        raw = b"21 (na)me\t\nbad) S "+b" ".join(str(i).encode() for i in range(4, 26))
        p = processes.process(raw)
        self.assertEqual((p["name"], p["state"], p["parent"], p["start"], p["ticks"], p["rss"], p["threads"]),
                         ("na)me??bad", "S", 4, 22, 29, 24*processes.PAGE, 20))

    def test_sample_has_no_arguments_or_environment(self):
        child = subprocess.Popen(["/usr/bin/sleep", "60.0001928374"], env={"SECRET_WORD": "opensesame"})
        try:
            controller = processes.Controller()
            answer = controller.handle(b"sample\t0\t0;", lambda: False)
            start = control.identity(child.pid)[0]
            shown = controller.handle(f"sample\t{child.pid}\t{start};".encode(), lambda: False)
        finally:
            child.kill()
            child.wait()
        for text in (answer, shown):
            self.assertNotIn("opensesame", text)
            self.assertNotIn("1928374", text)
            self.assertLess(len(text), 1024*1024)
        self.assertTrue(all(len(r) == 32 for r in rows(answer)))
        self.assertEqual(sum(r[1] == "0" for r in rows(answer)), 1)
        self.assertEqual(rows(shown, "detail")[0][6], os.path.realpath("/usr/bin/sleep"))
        self.assertTrue(rows(shown, "open"))

    def test_rates_need_two_samples(self):
        controller = processes.Controller()
        first = controller.handle(b"sample\t0\t0;", lambda: False)
        self.assertTrue(all(float(r[14]) == 0 for r in rows(first)))
        self.assertIs(controller.handle(b"sample\t0\t0;", lambda: False), first)
        end = time.monotonic()+0.9
        while time.monotonic() < end:
            pass
        mine = next(r for r in rows(controller.handle(b"sample\t0\t0;", lambda: False)) if r[1] == str(os.getpid()))
        self.assertGreater(float(mine[14]), 50)
        self.assertLess(float(mine[14]), 160)

    def test_a_process_that_began_in_between(self):
        controller = processes.Controller()
        controller.handle(b"sample\t0\t0;", lambda: False)
        child = subprocess.Popen([sys.executable, "-c", "while True: pass"])
        try:
            time.sleep(0.9)
            new = next(r for r in rows(controller.handle(b"sample\t0\t0;", lambda: False)) if r[1] == str(child.pid))
        finally:
            child.kill()
            child.wait()
        self.assertGreater(float(new[14]), 50)

    def test_bad_requests(self):
        controller = processes.Controller()
        for packet in (b"kill 123", b"sample", b"sample\tcpu", b"quit", b"timeout"):
            self.assertEqual(controller.handle(packet, lambda: False), "error\n")
        for packet in (b"quit\t-1:5", b"quit\t1", b"force\ta:b", b"quit\t"):
            with self.assertRaises(ValueError):
                controller.handle(packet, lambda: False)

    def test_ended_process(self):
        self.assertTrue(processes.Controller().detail(2**22-1, 5).startswith("gone\t"))


class Names(unittest.TestCase):
    def test_apps(self):
        with tempfile.TemporaryDirectory() as home:
            (Path(home)/"applications").mkdir()
            for ident, name, command in (("web", "Web Browser", "/usr/bin/webby %U"), ("notes", "Notes", "python3 /opt/notes/main.py"),
                                         ("stop", "Stop It", "pkill --all"), ("hidden", "Hidden", "ghost\nNoDisplay=true")):
                (Path(home)/"applications"/(ident+".desktop")).write_text(f"[Desktop Entry]\nType=Application\nName={name}\nExec={command}\n")
            apps = process_apps.Apps([home])
        self.assertEqual(apps.describe("webby", ["/usr/bin/webby"], "/usr/bin/webby"), ("Web Browser", "Web Browser"))
        self.assertEqual(apps.describe("webby", ["webby", "--type=renderer"], "/usr/bin/webby")[0], "Web Browser Helper (Renderer)")
        self.assertEqual(apps.describe("python3", ["python3", "/opt/notes/main.py"], "/usr/bin/python3.14"), ("Notes", "Notes"))
        self.assertEqual(apps.describe("pkill", ["pkill"], "/usr/bin/pkill"), ("pkill", ""))
        for words in (["python3", "-c", "MARK/x.y"], ["bash", "-lc", "curl a/MARK.z"], ["perl", "-ne", "MARK/x.y"], ["node", "--eval", "MARK/x.y"],
                      ["env", "TOKEN=a/MARK.b", "sleep"], ["python3", "--key=MARK/x.y"], ["python3", "/opt/tool.py", "--key", "MARK"],
                      ["python3", "-m", "tool", "MARK"], ["bash", "a/MARK $(x).y"], ["webby", "--type=MARK"], ["webby", "https://a/MARK"]):
            name = apps.describe(words[0], words, "/usr/bin/"+words[0])
            self.assertNotIn("MARK", " ".join(name), words)
        self.assertEqual(apps.describe("ghost", ["ghost"], "/usr/bin/ghost"), ("ghost", ""))
        self.assertEqual(apps.describe("2.1.9", ["tool"], "/opt/tool/versions/2.1.9")[0], "tool")


class Acting(unittest.TestCase):
    def setUp(self):
        # Not a child of this process, because Native's own children are protected.
        script = "import subprocess;p=subprocess.Popen(['/usr/bin/sleep','60'],start_new_session=True,stdout=subprocess.DEVNULL);print(p.pid)"
        self.pid = int(subprocess.run([sys.executable, "-c", script], stdout=subprocess.PIPE, text=True, check=True).stdout)
        self.start = control.identity(self.pid)[0]
        self.guard = control.Guard()
        environment = patch.dict(os.environ, PACIFIC_TEST="0")
        environment.start()
        self.addCleanup(environment.stop)
        self.addCleanup(self.end)

    def end(self):
        try:
            if control.identity(self.pid)[0] == self.start:
                os.kill(self.pid, signal.SIGKILL)
        except OSError:
            pass

    def state(self):
        time.sleep(0.05)
        try:
            return processes.process(Path(f"/proc/{self.pid}/stat").read_bytes())["state"]
        except OSError:
            return "gone"

    def act(self, action, start=None):
        return control.act(action, [(self.pid, self.start if start is None else start)], self.guard)

    def test_pause_resume_quit(self):
        self.assertEqual(self.act("pause"), (1, ""))
        self.assertEqual(self.state(), "T")
        self.assertEqual(self.act("resume"), (1, ""))
        self.assertEqual(self.state(), "S")
        self.assertEqual(self.act("quit"), (1, ""))
        self.assertIn(self.state(), ("gone", "Z"))
        self.assertEqual(self.act("quit")[0], 0)

    def test_priority(self):
        self.assertEqual(self.act("lower")[0], 1)
        self.assertEqual(os.getpriority(os.PRIO_PROCESS, self.pid), control.LOWER)
        if control.reversible():
            self.assertEqual(self.act("normal")[0], 1)
            self.assertEqual(os.getpriority(os.PRIO_PROCESS, self.pid), 0)

    def test_another_process_with_the_same_number(self):
        self.assertEqual(self.act("force", self.start+1)[0], 0)
        self.assertEqual(self.state(), "S")

    def test_protected(self):
        own = subprocess.Popen(["/usr/bin/sleep", "60"])
        try:
            for pid in (os.getpid(), os.getppid(), own.pid):
                done, trouble = control.act("resume", [(pid, control.identity(pid)[0])], self.guard)
                self.assertEqual((done, trouble), (0, "This process keeps the desktop running."))
            self.assertEqual(control.act("resume", [(1, control.identity(1)[0])], self.guard)[0], 0)
        finally:
            own.kill()
            own.wait()

    def test_the_desktop_around_it(self):
        with tempfile.TemporaryDirectory() as folder, patch.object(control, "PROC", Path(folder)):
            words = {20: b"python3\0/usr/lib/pacific-shell/run.py\0dock", 21: b"python3\0/usr/lib/pacific-shell/run.py\0finder",
                     22: b"vim\0/home/me/run.py", 23: b"python3\0/usr/lib/pacific-shell/run.py"}
            for pid, line in words.items():
                (Path(folder)/str(pid)).mkdir()
                (Path(folder)/str(pid)/"cmdline").write_bytes(line)
            guard = object.__new__(control.Guard)
            guard.fixed, guard.shell = {1}, 10
            parents = {20: 10, 21: 20, 22: 10, 23: 99, 24: 10}
            self.assertEqual([guard.around(pid, parents) for pid in (20, 21, 22, 23, 24)], [True, True, False, False, False])
            guard.shell = 0
            self.assertFalse(guard.around(20, parents))

    def test_trials_only_watch(self):
        with patch.dict(os.environ, PACIFIC_TEST="1"):
            os.environ.pop("PACIFIC_CONTROL", None)
            self.assertEqual(self.act("force")[0], 0)
            self.assertEqual(self.state(), "S")

    def test_through_the_service(self):
        controller = processes.Controller()
        controller.handle(b"sample\t0\t0;", lambda: False)
        answer = controller.handle(f"pause\t{self.pid}:{self.start};".encode(), lambda: False)
        self.assertEqual(rows(answer, "act")[0][2:], ["pause", "1", "-"])
        self.assertEqual(self.state(), "T")

    def test_unknown_action(self):
        for action, targets in (("stop", [(self.pid, self.start)]), ("quit", []), ("quit", [(1, 1)]*65)):
            with self.assertRaises(ValueError):
                control.act(action, targets, self.guard)


if __name__ == "__main__":
    unittest.main()
