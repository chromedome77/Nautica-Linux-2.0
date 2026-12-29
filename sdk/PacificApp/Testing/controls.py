"""Exact AT-SPI queries on a private Pacific test desktop. Use one sandbox per process."""
from dataclasses import dataclass, field
from pathlib import Path
import os
import time


@dataclass(frozen=True)
class Control:
    role: str
    name: str
    bounds: tuple
    enabled: bool
    focused: bool
    checked: bool
    selected: bool
    actionable: bool
    node: object = field(repr=False)


class Controls:
    _bus = None

    def __init__(self, desk, app):
        # libatspi caches its first connection. Never let a missing private socket fall back to the host.
        bus = Path(desk.run)/"at-spi/bus"
        if desk.env.get("PACIFIC_TEST") != "1" or not bus.is_socket() or self._bus not in (None, bus):
            raise RuntimeError("Expected a single private desktop with its own accessibility bus")
        Controls._bus = bus
        os.environ["AT_SPI_BUS_ADDRESS"] = "unix:path="+str(bus)
        import gi
        gi.require_version("Atspi", "2.0")
        from gi.repository import Atspi, GLib
        self.api, self.glib, self.app = Atspi, GLib, app

    def read(self):
        api = self.api
        root = api.get_desktop(0)
        pending = self.glib.MainContext.default()
        for _ in range(64):
            if not pending.pending():
                break
            pending.iteration(False)
        matches = [n for i in range(root.get_child_count())
                   if (n := root.get_child_at_index(i)) and n.get_name() == self.app]
        if len(matches) > 1:
            raise ValueError("Ambiguous application")
        if not matches:
            return []
        stack = [(matches[0], 0)]
        rows = []
        visited = 0
        while stack:
            node, depth = stack.pop()
            visited += 1
            if not node or depth > 32 or visited > 2048:
                raise RuntimeError("Incomplete accessibility tree")
            node.clear_cache()
            state = node.get_state_set()
            has = lambda name: state.contains(getattr(api.StateType, name))
            if has("DEFUNCT") or (depth > 1 and not has("SHOWING")):
                continue
            if depth and has("SHOWING") and (name := node.get_name()):
                box = node.get_extents(api.CoordType.WINDOW)
                action = node.get_action_iface()
                rows.append(Control(node.get_role_name(), name, (box.x, box.y, box.width, box.height),
                                    has("SENSITIVE") and has("ENABLED"), has("FOCUSED"), has("CHECKED"),
                                    has("SELECTED"), bool(action and action.get_n_actions()), node))
            count = node.get_child_count()
            if not 0 <= count <= 2048 - visited - len(stack):
                raise RuntimeError("Invalid or oversized accessibility tree")
            stack.extend((node.get_child_at_index(i), depth+1) for i in reversed(range(count)))
        return rows

    def find(self, name, role="button", *, timeout=5, stable=False, **states):
        previous = None
        end = time.monotonic()+timeout
        while True:
            try:
                matches = [c for c in self.read() if (c.role, c.name) == (role, name)]
            except self.glib.Error:
                matches = []
            if len(matches) > 1:
                raise ValueError(f"Ambiguous {role} named {name}")
            if matches and all(getattr(matches[0], k) == v for k, v in states.items()):
                # A SwiftUI layout change can replace or move a button while the name stays the same.
                if not stable or previous == matches[0]:
                    return matches[0]
                previous = matches[0]
            else:
                previous = None
            if time.monotonic() >= end:
                raise TimeoutError((self.app, role, name, states, matches))
            time.sleep(.05)

    def press(self, control):
        # Never resolve a stale child index to whatever occupies its former position.
        current = self.find(control.name, control.role, timeout=0)
        if current != control:
            raise ValueError("Control was replaced or its state changed")
        if not current.enabled or not current.actionable or min(current.bounds[2:]) <= 0:
            raise ValueError("Control cannot be activated")
        if not current.node.get_action_iface().do_action(0):
            raise RuntimeError("Application refused the action")
