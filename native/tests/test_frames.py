"""Frame contracts that need neither a display nor applications."""
import os
from pathlib import Path
import sys
import tempfile
from unittest import TestCase, mock, skipUnless
import xml.etree.ElementTree as ET

ROOT=Path(__file__).resolve().parents[1]
sys.path.insert(0,str(ROOT))
import naut
from host.desktop import front_service as front
from host.desktop import session


class Frames(TestCase):
    def test_layout_and_actions(self):
        for folder in ("labwc","labwc-windows"):
            config=ET.parse(ROOT/folder/"rc.xml")
            self.assertEqual(config.findtext("core/decoration"),"server")
            self.assertEqual(config.findtext("theme/titlebar/layout"),"close,iconify,max:")
            self.assertEqual(config.findtext("theme/name"),"PacificNativeDark")
            rule=config.find("windowRules/windowRule")
            self.assertEqual((rule.get("identifier"),rule.get("type"),rule.get("serverDecoration")),("*","normal","yes"))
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
                with mock.patch.object(Path,"resolve",return_value=session.PATCHED):
                    send(b"frame PacificNativeGrayAcrylicMonochromeDark 460;")
                    config=ET.parse(rc)
                    self.assertEqual(config.findtext("theme/cornerRadius"),"17")
                    self.assertEqual([n.text for n in config.findall("theme/font/size")],["9","9"])
                    # No button may take the frame away (2026-12-31, a covered desktop had no way back). Old rules are healed.
                    green=lambda:[(m.get("button"),a.get("name")) for m in ET.parse(rc).findall("mouse/context[@name='Maximize']/mousebind") for a in m]
                    self.assertEqual(green(),[("Left","ToggleMaximize")])
                    old=b'<mousebind button="Left" action="Click"><action name="ToggleMaximize"/></mousebind>'
                    was=rc.read_bytes(); self.assertIn(old,was)
                    rc.write_bytes(was.replace(old,old.replace(b"ToggleMaximize",b"ToggleFullscreen")+old.replace(b'"Left"',b'"A-Left"')))
                    send(b"frame PacificNativeGrayAcrylicMonochromeDark 460;")
                    self.assertEqual(green(),[("Left","ToggleMaximize")])
                    override=rc.with_name("themerc-override")
                    for invalid in (b"#12345",b"#AB1234\n",b"red",b"../path"):
                        send(b"frame PacificNativeGrayAcrylicMonochromeDark "+invalid+b" 460;")
                    send(b"frame PacificNativeUnknownLight #123456 460;")
                    self.assertFalse(override.exists())
                    for style in (b"",b"ClassicColor",b"GraphiteMonochrome",b"CrystalColor",b"SolidColor",b"MinimalMonochrome"):
                        send(b"frame PacificNative"+style+b"Light #DDF5F1 460;")
                        self.assertIn(b"window.active.title.bg.color: #DDF5F1",override.read_bytes())
                        self.assertIn(b"window.inactive.label.text.color: #000000",override.read_bytes())
                        send(b"frame PacificNative"+style+b"Light 460;")
                        self.assertFalse(override.exists())
                    send(b"frame PacificNativeLight stroke #FFFFFF 460;")
                    calls=reload.call_count
                    for value in (b"0", b"-250", b"399", b"1501", b"1000text", b"1.5", b"../other"):
                        send(b"frame PacificNativeDark buttons "+value+b" 460;")
                    send(b"frame PacificNativeSolidColorLight buttons 1500 460;")
                    self.assertEqual(reload.call_count,calls)
                    self.assertFalse((Path(d)/"themes").exists())
                    self.assertEqual(override.read_bytes(),b"window.active.border.color: #FFFFFF\n")
                    for invalid in (b"#ABCDEFx",b"red",b"#12345",b"#001200\n"):
                        send(b"frame PacificNativeLight stroke "+invalid+b" 460;")
                        self.assertEqual(override.read_bytes(),b"window.active.border.color: #FFFFFF\n")
                    send(b"frame PacificNativeSolidColorDark #123456 stroke #FFEEDD 460;")
                    lines=override.read_bytes().splitlines()
                    self.assertIn(b"window.active.border.color: #FFEEDD",lines)
                    self.assertIn(b"window.inactive.border.color: #123456",lines)
                    self.assertEqual(len(lines),6)
                    for invalid in (b"0", b"23", b"41", b"33x"):
                        send(b"frame PacificNativeSolidColorDark pitch "+invalid+b" 460;")
                    send(b"frame PacificNativeLight pitch 32 460;")
                    self.assertEqual(override.read_bytes().splitlines(),lines)
                    send(b"frame PacificNativeSolidColorDark pitch 36 460;")
                    self.assertEqual(override.read_bytes(),b"window.button.width: 36\n")
                    for rgb in (b"#234567",b"#123456"):
                        send(b"frame PacificNativeGrayAcrylicMonochromeDark "+rgb+b" 460;")
                        self.assertIn(b"window.active.title.bg.color: "+rgb,override.read_bytes())
                        self.assertIn(b"window.inactive.label.text.color: #ffffff",override.read_bytes())
                    send(b"frame PacificNativeGrayAcrylicMonochromeDark 460;")
                    self.assertFalse(override.exists())
                    send(b"frame PacificNativeDark 460;")
                    self.assertEqual(rc.read_bytes(),initial)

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

    @skipUnless(os.environ.get("PACIFIC_FRAME_THEMES"),"run tests/check-frames.sh for generated art")
    def test_compact_themes(self):
        import re
        themes=Path(os.environ["PACIFIC_FRAME_THEMES"])
        variants=[d for d in themes.glob("PacificNative*") if "Monochrome" in d.name or "Color" in d.name]
        acrylics=["Neutral","Gray","Ocean","Lagoon","Sage","Honey","Rose","Iris"]
        styles=[c+"Acrylic" for c in acrylics]+["Classic","Graphite","Crystal","Solid","Minimal"]
        self.assertEqual({d.name for d in variants},{"PacificNative"+style+controls+shade+contrast for style in styles
                          for controls in ("Color","Monochrome") for shade in ("Dark","Light") for contrast in ("","Contrast")})
        for theme in variants:
            self.assertTrue(re.fullmatch(front.THEME,theme.name.encode()))
            lab=theme/"labwc"
            values=dict(line.split(": ",1) for line in (lab/"themerc").read_text().splitlines())
            if not theme.name.endswith("Contrast"):
                for state in ("active","inactive"):
                    self.assertEqual(values[f"window.{state}.border.color"],values[f"window.{state}.title.bg.color"])
            self.assertEqual(values["window.label.text.justify"],"left")
            self.assertEqual(values["window.button.width"],"28")
            self.assertEqual(values["window.button.spacing"],"0")
            self.assertEqual(values["border.width"],"1")
            self.assertEqual(int(values["window.titlebar.padding.width"])+1,6)
            self.assertEqual(1+2*int(values["window.titlebar.padding.height"])+int(values["window.button.height"]),31)
            for i in range(3):
                for state in ("idle","marked","restore"):
                    self.assertTrue((themes.parent/"icons"/f"{theme.name}-{i}-{state}.png").is_file())
            for part in ("close","iconify","max","max_toggled"):
                for state in ("active","inactive"):
                    for suffix in ("","_hover"):
                        self.assertEqual(ET.parse(lab/f"{part}{suffix}-{state}.svg").getroot().get("viewBox"),"0 0 28 26")
        for name in (b"PacificNativeUnknownColorLight",b"PacificNativeGrayAcrylicLight",b"PacificNative../Light"):
            self.assertIsNone(re.fullmatch(front.THEME,name))

    @skipUnless(os.environ.get("PACIFIC_FRAME_THEMES"),"run tests/check-frames.sh for generated art")
    def test_centered_marks(self):
        import cairo
        import numpy as np
        icons=Path(os.environ["PACIFIC_FRAME_THEMES"]).parent/"icons"
        for style,diameter in (("Minimal",37.4),("GrayAcrylic",45.6)):
            for shade in ("Light","Dark"):
                for mode in ("Monochrome","Color"):
                    for role in range(3):
                        for state in ("idle","marked","restore"):
                            path=icons/f"PacificNative{style}{mode}{shade}-{role}-{state}.png"
                            image=cairo.ImageSurface.create_from_png(str(path))
                            pixels=np.frombuffer(image.get_data(),dtype=np.uint8).reshape(50,48,4)
                            alpha=pixels[:,:,3].astype(float)/255
                            self.assertAlmostEqual(alpha[:,23].sum(),diameter,delta=.25)
                            # Both the disk and the symbol should have 180° symmetry about the tile midpoint.
                            rgb=pixels[:,:,:3].astype(float)
                            self.assertLess(np.abs(rgb-rgb[::-1,::-1]).mean(),1.0,path.name)
