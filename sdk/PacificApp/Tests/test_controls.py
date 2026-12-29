from dataclasses import replace
from pathlib import Path
from types import SimpleNamespace
from unittest.mock import Mock, patch
import sys
import tempfile
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parents[1]/"Testing"))
from controls import Control, Controls


class ControlQueries(unittest.TestCase):
    def setUp(self):
        self.ui = object.__new__(Controls)
        self.ui.app = "fixture"
        self.ui.glib = SimpleNamespace(Error=OSError)
        self.ui.read = Mock()
        self.button = Control("button","Test",(4,6,32,24),True,False,False,False,True,Mock())

    def test_no_fallback_to_session_bus(self):
        with tempfile.TemporaryDirectory() as folder:
            desk = SimpleNamespace(run=folder,env={"PACIFIC_TEST":"1"})
            with self.assertRaises(RuntimeError):
                Controls(desk,"fixture")
            desk.env.clear()
            with self.assertRaises(RuntimeError):
                Controls(desk,"fixture")

    def test_ambiguous_or_changed_control_cannot_dispatch(self):
        button = self.button
        for rows in ([],[button,replace(button,node=Mock())],[replace(button,node=Mock())],
                     [replace(button,focused=True)],[replace(button,bounds=(5,6,32,24))]):
            self.ui.read.return_value = rows
            with self.assertRaises((ValueError,TimeoutError)):
                self.ui.press(button)
        for control in (replace(button,enabled=False),replace(button,actionable=False),replace(button,bounds=(1,1,0,24))):
            self.ui.read.return_value = [control]
            with self.assertRaises(ValueError):
                self.ui.press(control)
        button.node.get_action_iface.assert_not_called()

    def test_stability_resets_after_missing_nodes_and_transport_errors(self):
        final = self.button
        first = replace(final,bounds=(2,2,30,26))
        self.ui.read.side_effect = [[first],[final],[],[final],OSError(),[final],[final]]
        with patch("controls.time.sleep"):
            self.assertEqual(self.ui.find("Test", enabled=True, stable=True),final)
        self.assertEqual(self.ui.read.call_count,7)

    def test_refusal_is_never_automatically_retried(self):
        button = self.button
        self.ui.read.return_value = [button,replace(button,role="label")]
        action = button.node.get_action_iface.return_value.do_action
        action.return_value = False
        with self.assertRaises(RuntimeError):
            self.ui.press(self.ui.find("Test"))
        action.assert_called_once_with(0)


if __name__=="__main__":
    unittest.main()
