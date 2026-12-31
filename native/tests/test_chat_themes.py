"""Text in every chat theme reads well: at least 4.5 to 1 on each surface it is drawn on."""
import plistlib
from pathlib import Path
import re
import unittest

ROOT=Path(__file__).resolve().parents[1]
ROW=re.compile(r'"(\w+)":\(0x(\w{6}),\(Tone\(([^)]*)\),0x(\w{6})\),\s*\(Tone\(([^)]*)\),0x(\w{6})\)\)')


def ratio(a,b):
    def light(rgb):
        parts=[((rgb>>s)&255)/255 for s in (16,8,0)]
        r,g,b=(v/12.92 if v<=.04045 else ((v+.055)/1.055)**2.4 for v in parts)
        return .2126*r+.7152*g+.0722*b
    x,y=light(a),light(b)
    return (max(x,y)+.05)/(min(x,y)+.05)


class Themes(unittest.TestCase):
    def test_contrast_and_names(self):
        rows=ROW.findall((ROOT/"Swift/Apps/Assistant/ChatTheme.swift").read_text())
        fields=plistlib.loads((ROOT/"PreferenceDefaults.plist").read_bytes())["appearance"]
        self.assertEqual([r[0] for r in rows]+["Graphite"],next(f["options"] for f in fields if f["key"]=="aiTheme"))
        for name,mine,dark,darkcode,light,lightcode in rows:
            self.assertGreaterEqual(ratio(0xffffff,int(mine,16)),4.5,name)
            for ink,tone,code in ((0xf2f2f5,dark,darkcode),(0x1e1f24,light,lightcode)):
                page,window,surface,key,edge,line,dim=(int(v,16) for v in tone.split(","))
                for text,ground in [(ink,g) for g in (page,window,surface,key)]+[(dim,g) for g in (page,window,surface)]+[(int(code,16),surface)]:
                    self.assertGreaterEqual(ratio(text,ground),4.5,f"{name} {text:06x} on {ground:06x}")


if __name__=="__main__":unittest.main()
