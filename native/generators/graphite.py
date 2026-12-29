"""Client header bars share the server's Graphite artwork, including the restore state."""
from pathlib import Path
import cairo

TOOL = "window headerbar button:not(.titlebutton):not(.close):not(.minimize):not(.maximize):not(.suggested-action):not(.destructive-action)"
HEADER = """
window headerbar {
  background: #2e3238;
  color: #f5f7fa;
  border: none;
  box-shadow: none;
  min-height: 31px;
  padding-top: 0;
  padding-bottom: 0;
}
window headerbar:backdrop { background: #444b54; color: #eef1f5; }
window headerbar .title, window headerbar .subtitle { color: inherit; padding: 0; margin: 0; }
window headerbar .titlebutton image { padding: 0; margin: 0; min-height: 0; min-width: 0; }
@tool {
  background: transparent;
  border-color: transparent;
  box-shadow: none;
  color: #f5f7fa;
  min-height: 22px;
  padding-top: 0;
  padding-bottom: 0;
  margin-top: 0;
  margin-bottom: 0;
}
@tool:hover {
  background-color: rgba(255,255,255,0.12);
}
@tool:checked,
@tool:active {
  background-color: rgba(255,255,255,0.21);
}
"""

def export(folder:Path, material, draw):
    folder.mkdir(exist_ok=True,parents=True)
    # Chromium can fit the whole SVG into the hit target. Give it explicit transparent gutters.
    for version,hit in ((3,22),(4,25)):
        group = "button.titlebutton." if version==3 else "windowcontrols button."
        css=[HEADER.replace("@tool",TOOL)]
        if version==4:
            css.append("""
window toolbarview > .top-bar { background-color: #2e3238; padding: 0; }
window toolbarview > .top-bar headerbar { min-height: 25px; }
window headerbar > windowhandle > box { padding-top: 0; padding-bottom: 0; }
window headerbar windowcontrols button > image { padding: 0; margin: 0; min-height: 0; min-width: 0; }
""")
        for role,button in (("close","close"),("minimize","minimize"),("zoom","maximize"),("restore","maximize")):
            svg=f"{role}-{version}.svg"
            with cairo.SVGSurface(str(folder/svg),hit,hit) as surface:
                surface.set_document_unit(cairo.SVGUnit.PX)
                cr=cairo.Context(surface)
                cr.translate(hit/2,hit/2)
                cr.scale(13/22.8,13/22.8)
                draw(cr,"zoom" if role=="restore" else role,0,0,material,restore=role=="restore")
            window="window.maximized" if role=="restore" else "window"
            key=f"{window} headerbar {group}{button}"
            css.append(f"""{key} {{
  background: url("{svg}") center no-repeat;
  border: none; box-shadow: none; color: transparent;
  min-width: {hit}px; min-height: {hit}px; padding: 0; margin: 0;
}}
{key}:hover {{ background-color: rgba(255,255,255,0.11); }}
{key}:active {{ background-color: rgba(0,0,0,0.22); }}
{key} image {{
  background: none; box-shadow: none; border: none;
  opacity: 0; color: transparent; -gtk-icon-shadow: none; -gtk-icon-transform: scale(0);
}}""")
        (folder/f"gtk-{version}.css").write_text("\n".join(css)+"\n")
