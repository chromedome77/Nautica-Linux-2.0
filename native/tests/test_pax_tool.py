"""The example that comes with Pacific, and the commands for people who make extensions."""
import contextlib
import io
import os
from pathlib import Path
import runpy
import sys
import tempfile
import types
import unittest
from collections import namedtuple
from unittest.mock import patch

HERE = Path(__file__).resolve().parent
sys.path[:0] = [str(HERE.parent), str(HERE)]
import naut
from host.extensions import pax_format as pax
from host.extensions import pax_tool
from pax_samples import make

EXAMPLE = HERE.parent/"extensions/Temperature.pax"
Event = namedtuple("Event", "name value")


class Example(unittest.TestCase):
    def play(self, steps, **settings):
        """Runs its Main.py with measurements instead of a computer. Gives the menus and the notifications."""
        extension = pax.read(EXAMPLE, pax.pacific_version(), code=True)
        menus, notes, steps = [], [], iter(steps)
        class Over(Exception): pass
        def temperatures():
            step = next(steps, None)
            if step is None:
                raise Over
            return [{"name": kind, "kind": kind, "celsius": celsius} for kind, celsius in step.items()]
        fake = types.SimpleNamespace(settings={**extension.values({}), **settings}, temperatures=temperatures, wait=lambda seconds: self.event,
                                     menu=lambda *what: menus.append(what), notify=lambda *what: notes.append(what))
        with patch.dict(sys.modules, pacific=fake), self.assertRaises(Over):
            runpy.run_path(str(EXAMPLE/"Main.py"), run_name="__main__")
        return menus, notes

    event = None

    def test_it_is_in_order_and_asks_only_for_what_it_uses(self):
        extension = pax.read(EXAMPLE, pax.pacific_version(), code=True)
        self.assertEqual({p.name for p in extension.permissions}, {"MenuBar", "Sensors", "Notifications"})
        self.assertFalse(extension.remarks)

    def test_menu(self):
        menus, _ = self.play([{"processor": 41.6, "disk": 50}, {"processor": 39, "disk": 50}])
        self.assertEqual([menu[0] for menu in menus], ["42 °C", "39 °C"])
        self.assertEqual(menus[1][1], ["Processor: 39 °C, highest 42 °C", "Disk: 50 °C, highest 50 °C"])
        self.assertEqual(self.play([{"processor": 100}], Unit="°F")[0][0][0], "212 °F")
        self.assertEqual(self.play([{"processor": 40, "disk": 50}], Show="Highest")[0][0][0], "50 °C")
        self.assertEqual(self.play([{"processor": 40}, {}], Show="Graphics")[0], [("– °", ["This computer doesn't tell this temperature."])]*2)
        self.assertEqual(self.play([{}], Show="Highest")[0][0][0], "– °")

    def test_one_message_until_it_has_cooled_down(self):
        heat = lambda *values: [{"processor": value} for value in values]
        self.assertEqual(self.play(heat(95, 60, 95, 60))[1], [])                 # short peaks
        self.assertEqual(self.play(heat(95, 96, 97, 88, 95, 96))[1], [("It is getting hot", "Processor: 96 °C, limit 90 °C.")])
        self.assertEqual(len(self.play(heat(95, 96, 84, 95, 96))[1]), 2)
        self.assertEqual(self.play(heat(95, 96, 97), Warn=False)[1], [])

    def test_the_button_forgets_the_highest(self):
        self.event = Event("button", "Forget the Highest")
        self.assertIn("highest 40 °C", self.play([{"processor": 80}, {"processor": 40}])[0][1][1][0])


class Tool(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.addCleanup(os.chdir, os.getcwd())
        os.chdir(tmp.name)

    def run_it(self, *arguments):
        out = io.StringIO()
        with contextlib.redirect_stdout(out), contextlib.redirect_stderr(out):
            code = pax_tool.main(list(arguments))
        return code, out.getvalue()

    def test_new_check_and_pack(self):
        for name in ("My Helper", "7 Things", "Größe {x} \"y\""):
            self.assertEqual(self.run_it("new", name)[0], 0)
            code, said = self.run_it("check", name+".pax")
            self.assertEqual((code, "in order" in said), (0, True), said)
        code, said = self.run_it("new", "My Helper")
        self.assertEqual((code, "already exists" in said), (1, True))
        self.assertEqual(self.run_it("pack", "My Helper.pax")[0], 0)
        packed = pax.read(Path("My Helper-1.0.pax"), pax.pacific_version())
        self.assertEqual(packed.digest, pax.read(Path("My Helper.pax"), pax.pacific_version()).digest)
        self.assertIn("already exists", self.run_it("pack", "My Helper.pax")[1])
        for name in ("a/b", "", ".hidden", "x"*41):
            self.assertEqual(self.run_it("new", name)[0], 1)

    def test_it_says_what_is_wrong(self):
        make(".", permissions={"Menubar": "Shows a text."}, code="def x(:\n")
        code, said = self.run_it("check", "Sample.pax")
        self.assertEqual(code, 1)
        self.assertIn("Did you mean “MenuBar”?", said)
        self.assertIn("line 1", said)
        self.assertEqual(self.run_it("pack", "Sample.pax")[0], 1)
        self.assertEqual(self.run_it("check", "nothing.pax")[0], 1)

    def test_nothing_starts_without_a_yes(self):
        make(".", permissions={"MenuBar": "Shows a text."})
        with patch.object(pax_tool, "watch") as watch:
            for answer in ("", "n", "maybe"):
                with patch("builtins.input", return_value=answer):
                    self.assertEqual(self.run_it("test", "Sample.pax")[0], 1)
            watch.assert_not_called()
            watch.return_value = 0
            with patch("builtins.input", return_value="y"):
                self.assertEqual(self.run_it("test", "Sample.pax")[0], 0)

    def test_a_folder_has_to_be_asked_for(self):
        make(".", permissions={"MenuBar": "Shows a text."})
        code, said = self.run_it("test", "Sample.pax", "--yes", "--folder", ".")
        self.assertEqual((code, "doesn't ask for folders" in said), (1, True))

    def test_in_the_real_sandbox(self):
        Path("Things").mkdir()
        Path("Things/note.txt").write_text("hello")
        make(".", permissions={"MenuBar": "Shows a text.", "Folders": {"Reason": "Reads a note.", "Access": "Read"}},
             settings=[{"Key": "Size", "Title": "Size", "Type": "Number", "Minimum": 1, "Maximum": 9, "Default": 1}],
             code="""
                import pacific
                print("  printed")
                pacific.menu(open(pacific.folders[0]+"/note.txt").read()+str(pacific.settings["Size"]))
                pacific.wait(0.2)
                """)
        with patch.object(sys, "stdin", io.StringIO("")):
            code, said = self.run_it("test", "Sample.pax", "--yes", "--folder", "Things", "--set", "Size=7")
        self.assertEqual(code, 0, said)
        self.assertIn("menu bar: hello7", said)
        self.assertIn("prints:   printed", said)
        self.assertIn("finished its work", said)
        self.assertEqual(self.run_it("test", "Sample.pax", "--yes", "--set", "Size=70")[0], 1)
        self.assertEqual(self.run_it("test", "Sample.pax", "--yes", "--set", "Length=7")[0], 1)


if __name__ == "__main__":
    unittest.main()
