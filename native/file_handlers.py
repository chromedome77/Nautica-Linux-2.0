"""File associations shared by the independently installable Native and Hybrid packages."""
from pathlib import Path
import re

# Pacific seeds these at login. Only a deliberate choice takes priority over a Swift app.
SEEDED = frozenset("local.pacific."+name+".desktop" for name in ("Pictures","Player","TextEdit"))
RUNNERS = {"wine.desktop","local.pacific.RunScript.desktop"}


def swift(app):
    key = app.get_id() or ""
    if key == "org.pacific.WebBrowser.desktop" or key.startswith("local.swift."):
        return True
    read = getattr(app,"get_string",lambda key:None)
    return any((read(field) or "").lower()=="true" for field in ("X-Pacific-Swift","X-Pacific-Converted"))


def chosen(kind, config):
    from gi.repository import GLib
    data=GLib.KeyFile()
    try:
        data.load_from_file(str(config),GLib.KeyFileFlags.NONE)
        app=data.get_string("Default Applications",kind).split(";")[0]
        if app not in SEEDED or data.get_string("Pacific Choices",kind)==app:
            return app
    except GLib.Error:
        pass
    return None


def ordered(kind, default, others, config, eligible):
    """A handler must already be registered. A toolkit marker never makes a file executable."""
    seen={}
    for app in ([default] if default else [])+list(others):
        key=app.get_id()
        if not key or key in seen or key in RUNNERS or not eligible(app):
            continue
        if (getattr(app,"get_string",lambda key:None)("Terminal") or "").lower()=="true":
            continue
        seen[key]=app
    preferred=chosen(kind,config) if seen else None
    return sorted(seen.values(),key=lambda app:(app.get_id()!=preferred,not swift(app)))


def request(kind):
    if not re.fullmatch(r"[a-zA-Z0-9.+_-]+/[a-zA-Z0-9.+_-]+",kind or ""):
        kind="this file type"
    return f"Build a Swift viewer for {kind} using Pacific AppKit. Register its supported document types, open documents read-only by default and test it with sample files."
