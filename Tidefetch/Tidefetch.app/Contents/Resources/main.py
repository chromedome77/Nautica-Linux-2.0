"""Tidefetch for Pacific."""
from pacifickit import Gdk, GLib, Gtk, dark
from pacifickit.ui import *

from identity import THEMES
from illustration import glyph, landscape, meter
from readings import row_text, snapshot, update


def mono(value, size, color, weight="regular"):
    return Text(value).font(Font.system(size, weight, "monospaced")).foregroundStyle(Color(color))


class Content(View):
    info = State(None)
    theme = AppStorage("theme", "Ocean")
    busy = State(False)
    copied = State(False)
    refreshed = State(False)
    failure = State(False)

    def load(self):
        if self.busy:
            return
        self.busy = True
        background(snapshot, self.loaded, lambda error: self.set(busy=False, failure=True))

    def loaded(self, info):
        if self.info:
            self.flash("refreshed")
        self.set(info=info, busy=False, failure=False)

    def tick(self):
        if self.info and not self.busy:
            self.info = update(self.info)

    def flash(self, key):
        timers = self.__dict__.setdefault("_timers", {})
        if key in timers:
            GLib.source_remove(timers[key])

        def clear():
            timers.pop(key)
            setattr(self, key, False)
            return False

        setattr(self, key, True)
        timers[key] = GLib.timeout_add(1600, clear)

    def copy(self):
        lines = [self.info.title, "-" * len(self.info.title)]
        for group in self.info.groups:
            lines.extend(f"{r.name}: {row_text(r)}" for r in group)
        clipboard = Gtk.Clipboard.get(Gdk.SELECTION_CLIPBOARD)
        clipboard.set_text("\n".join(lines), -1)
        clipboard.store()
        self.flash("copied")

    def theme_menu(self):
        def choice(name):
            return Toggle(name, isOn=Binding(lambda: self.theme == name,
                                             lambda value: self.set(theme=name)))
        return Menu("Color theme", *[choice(name) for name in THEMES],
                    systemImage="paintpalette").help("Color theme")

    def heading(self, colors, text):
        return HStack(
            mono("❯", 21, colors[2], "bold").padding("trailing", 10),
            mono(self.info.user, 21, colors[0], "bold"),
            mono("@", 21, text, "medium"),
            mono(self.info.host, 21, colors[1], "bold"),
            HStack().frame(width=10, height=20)
                .background(Color(colors[0]).opacity(.70)).padding("leading", 8),
            spacing=0,
        ).frame(height=32)

    def row(self, item, accent, text, night):
        icon = Canvas(lambda cr, w, h: glyph(cr, w, h, item.name, accent))
        name = mono(item.name, 14, accent, "bold")
        value = mono(item.value, 14, text, "medium").textSelection()
        extra = []
        if item.fraction is not None:
            extra = [
                Spacer(),
                Canvas(lambda cr, w, h: meter(cr, w, h, item.fraction, accent, night))
                    .frame(width=112, height=16),
                mono(f"{item.fraction:.0%}", 14, accent, "semibold")
                    .frame(width=39, alignment="trailing"),
            ]
        return HStack(
            icon.frame(width=18, height=18),
            name.frame(width=84, alignment="leading"),
            value, *extra, spacing=10,
        ).frame(height=28, maxWidth=infinity)

    def details(self, colors, night):
        text = "#e4eaf6" if night else "#253145"
        if self.failure:
            return VStack(Text("Couldn’t read system information."), Button("Try Again", self.load))
        if not self.info:
            return mono("Reading system information…", 14, text)
        children = [self.heading(colors, text)]
        for group, accent in zip(self.info.groups, colors):
            children.append(
                HStack().frame(height=1, maxWidth=infinity)
                .background(Color(text).opacity(.15)).padding("vertical", 10))
            children.extend(self.row(item, accent, text, night) for item in group)
        return VStack(*children, alignment="leading", spacing=0).frame(width=430)

    def body(self):
        night = dark()
        colors = THEMES.get(self.theme, THEMES["Ocean"])[night]
        art = Canvas(lambda cr, w, h: landscape(cr, w, h, colors, night))
        body = HStack(
            Spacer(), art.frame(width=340, height=410).accessibilityLabel("Arch Linux in ASCII"),
            self.details(colors, night), Spacer(), spacing=32,
        )
        refresh = Button("Refreshed" if self.refreshed else "Refresh", self.load,
                         systemImage="checkmark" if self.refreshed else "arrow.clockwise")
        copy = Button("Copied" if self.copied else "Copy", self.copy,
                      systemImage="checkmark" if self.copied else "doc.on.doc")
        return (VStack(Spacer(), body, Spacer(), spacing=19)
                .frame(maxWidth=infinity, maxHeight=infinity).background(Color(colors[-1]))
                .toolbar(self.theme_menu(),
                         refresh.help("Refresh system information (⌘R)").keyboardShortcut("r").disabled(self.busy),
                         copy.help("Copy system information (⇧⌘C)").keyboardShortcut("c", ("shift", "command")).disabled(not self.info))
                .onAppear(self.load).onTimer(5, self.tick))


class Tidefetch(App):
    about = "Version 1.0\nSystem information for Pacific."

    def body(self):
        return WindowGroup(Content).defaultSize(882, 540)


Tidefetch.main()
