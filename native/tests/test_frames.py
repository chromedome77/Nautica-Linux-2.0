"""Frame contracts that need neither a display nor applications."""
import os
from pathlib import Path
import sys
import tempfile
from unittest import TestCase, mock, skipUnless
import xml.etree.ElementTree as ET

ROOT=Path(__file__).resolve().parents[1]
sys.path.insert(0,str(ROOT))
import front_service as front
import session


class Frames(TestCase):
    def test_layout_and_actions(self):
        for folder in ("labwc","labwc-windows"):
            config=ET.parse(ROOT/folder/"rc.xml")
            self.assertEqual(config.findtext("core/decoration"),"server")
            self.assertEqual(config.findtext("theme/titlebar/layout"),"close,iconify,max:")
            self.assertEqual(config.findtext("theme/name"),"PacificNativeDark")
            bindings={(c.get("name"),b.get("action")):b.find("action").get("name")
                      for c in config.findall("mouse/context") for b in c.findall("mousebind")}
            for context, gesture, action in (("Title","Drag","Move"), ("Border","Drag","Resize"),
                    ("Title","DoubleClick","ToggleMaximize"), ("Close","Click","Close"),
                    ("Iconify","Click","Iconify"), ("Maximize","Click","ToggleMaximize")):
                self.assertEqual(bindings[context,gesture],action)
            self.assertNotIn(("TitleBar","Drag"),bindings)
            self.assertNotIn(("TitleBar","DoubleClick"),bindings)
        main=ET.parse(ROOT/"labwc/rc.xml")
        self.assertEqual({k.get("key") for k in main.findall("keyboard/framebind")},{"W-m","C-W-f","A-F10"})
        self.assertFalse({"W-m","C-W-f","W-w","W-q"} & {k.get("key") for k in main.findall("keyboard/keybind")})
        self.assertEqual(main.find("windowRules/windowRule[@identifier='local.pacific.Native']").get("serverDecoration"),"no")

    def test_only_a_seat_can_switch_themes(self):
        with tempfile.TemporaryDirectory() as d, mock.patch.dict(os.environ, XDG_RUNTIME_DIR=d, LABWC_PID="1234"):
            rc=session.seat_settings(d)/"rc.xml"
            initial=rc.read_bytes()
            c=front.Controller()
            def send(msg):
                c.handle(msg,lambda:False)
            with mock.patch.object(front.os,"pidfd_open") as pin, mock.patch.object(front.signal,"pidfd_send_signal") as reload:
                os.environ.pop("PACIFIC_NATIVE_SEAT",None)
                send(b"frame PacificNativeLight 200;")
                os.environ["PACIFIC_NATIVE_SEAT"]="1"
                send(b"frame PacificNativeDark 460;frame /tmp/other 240;frame PacificNativeLight 801;frame PacificNativeLight 199;")
                send(b"frame PacificNativeLight 300;frame PacificNativeDark 460;")
                pin.assert_not_called()
                self.assertEqual(rc.read_bytes(),initial)
                pin.side_effect=lambda pid:os.open(os.devnull,os.O_RDONLY)
                with mock.patch.object(Path,"resolve",return_value=Path("/usr/bin/other")):
                    send(b"frame PacificNativeLight 200;")
                    self.assertEqual(rc.read_bytes(),initial)
                with mock.patch.object(Path,"resolve",return_value=session.PATCHED):
                    send(b"frame PacificNativeLight 200;frame PacificNativeLightContrast 800;")
                    send(b"frame PacificNativeLightContrast 800;")
                reload.assert_called_once_with(mock.ANY,front.signal.SIGHUP)
                self.assertEqual(rc.read_bytes(),initial.replace(b"PacificNativeDark",b"PacificNativeLightContrast")
                                 .replace(b">460<",b">800<"))

    @skipUnless(os.environ.get("PACIFIC_FRAME_THEMES"),"run tests/check-frames.sh for generated art")
    def test_compiled_themes(self):
        themes=Path(os.environ["PACIFIC_FRAME_THEMES"])
        for shade in ("Dark","Light"):
            for contrast in ("","Contrast"):
                folder=themes/("PacificNative"+shade+contrast)/"labwc"
                values=dict(line.split(": ",1) for line in (folder/"themerc").read_text().splitlines())
                w,h=[int(values["window.button."+key]) for key in ("width","height")]
                self.assertGreaterEqual(min(w,h),20)
                self.assertEqual(h+2*int(values["window.titlebar.padding.height"])+int(values["border.width"]),34)
                self.assertEqual(w+int(values["window.button.spacing"]),20)
                for kind in ("close","iconify","max","max_toggled"):
                    for state in ("active","inactive"):
                        for hover in ("","_hover"):
                            svg=ET.parse(folder/f"{kind}{hover}-{state}.svg").getroot()
                            self.assertEqual(svg.get("viewBox"),f"0 0 {w} {h}")
                if contrast:
                    self.assertEqual(values["window.active.border.color"],values["window.inactive.label.text.color"])
