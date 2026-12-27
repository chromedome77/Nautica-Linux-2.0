"""The module “pacific” that an extension imports. It only talks to Pacific; it has no rights of its own.

    import pacific
    while True:
        heat = pacific.temperature()
        pacific.menu(f"{heat:.0f}°")
        pacific.wait(pacific.settings["Seconds"])

Extensions.md describes every function. This file is copied into the sandbox and may be read, but not changed, there."""
import collections
import json
import os
import socket
import time

INTERFACE = 1


class Error(Exception):
    """Pacific said no, and why."""


class NotAllowed(Error):
    """Permissions.plist doesn't ask for this."""


Event = collections.namedtuple("Event", "name value")
settings, folders = {}, []
_line = socket.socket(fileno=os.dup(0))
_waiting, _next = collections.deque(), 0


def _receive(seconds):
    """One message, or None when the time is over."""
    _line.settimeout(seconds)
    try:
        data, files, _, _ = socket.recv_fds(_line, 65536, 1)
    except (TimeoutError, BlockingIOError):
        return None
    if not data:
        raise SystemExit(0)              # Pacific has ended, or the user turned this extension off
    message = json.loads(data)
    if files:
        with open(files[0], "rb") as file:
            message["value"] = file.read()
    return message


def _note(message):
    if message.get("event") == "settings":
        settings.clear()
        settings.update(message["value"])
    _waiting.append(Event(message["event"], message["value"]))


def _ask(do, **more):
    global _next
    _next += 1
    _line.settimeout(None)
    _line.send(json.dumps({"id": _next, "do": do, **more}).encode())
    while True:
        message = _receive(None)
        if message.get("id") == _next:
            if "error" in message:
                raise (NotAllowed if message["error"] == "permission" else Error)(message["text"])
            return message.get("value")
        if "event" in message:
            _note(message)


def menu(text, lines=(), buttons=()):
    """The item in the menu bar: a short text. A click on it shows the lines, and the buttons that you can wait() for."""
    _ask("menu", text=str(text), lines=[str(line) for line in lines], buttons=[str(button) for button in buttons])


def notify(title, text=""):
    """A notification. Pacific puts the name of the extension in front."""
    _ask("notify", title=str(title), text=str(text))


def temperatures():
    """A list of {"name", "kind", "celsius"}. The kinds are "processor", "graphics", "disk" and "other"."""
    return _ask("temperatures")


def temperature(kind="processor"):
    """The highest temperature of this kind in degrees Celsius, or None if the computer doesn't tell."""
    return max((t["celsius"] for t in temperatures() if t["kind"] == kind), default=None)


def memory():
    """{"total", "available"} in bytes."""
    return _ask("memory")


def load(address):
    """The contents of an https page, as bytes. Only from the hosts that Permissions.plist names."""
    return _ask("load", url=str(address))


def wait(seconds=None):
    """Sleep. Something that happens ends it early and is returned: Event("settings", {…}) or Event("button", "Reset").
    Otherwise the result is None."""
    if _waiting:
        return _waiting.popleft()
    end = None if seconds is None else time.monotonic()+seconds
    while True:
        message = _receive(None if end is None else max(0.0, end-time.monotonic()) or 0.001)
        if message is None:
            return None
        if "event" in message:
            _note(message)
            return _waiting.popleft()


def _begin():
    hello = _ask("hello", interface=INTERFACE)
    settings.update(hello["settings"])
    folders.extend(hello["folders"])


_begin()
