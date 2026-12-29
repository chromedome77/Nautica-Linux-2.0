"""The native focusable game surface, hosted by PacificUI's WidgetView."""
from time import monotonic
from pacifickit import Gtk, Gdk, GLib
from pacifickit.ui import WindowGroup
from art import paint
from pieces import draw_board


class Board(Gtk.DrawingArea):
    def __init__(self, screen):
        super().__init__()
        self.screen = screen
        self.game = screen.game
        self.hover = self.cursor = self.flash = self.last_click = None
        self.animation = 0
        self.drag = set()
        self.set_can_focus(True)
        self.add_events(Gdk.EventMask.BUTTON_PRESS_MASK | Gdk.EventMask.BUTTON_RELEASE_MASK |
                        Gdk.EventMask.POINTER_MOTION_MASK | Gdk.EventMask.LEAVE_NOTIFY_MASK)
        self.connect("draw", self.draw_game)
        self.connect("button-press-event", self.press)
        self.connect("button-release-event", self.lift)
        self.connect("motion-notify-event", self.motion)
        self.connect("leave-notify-event", self.leave)
        self.connect("destroy", self.stop)
        self.connect("realize", self.pointer)
        self.update()

    def pointer(self, *_):
        self.get_window().set_cursor(Gdk.Cursor.new_from_name(self.get_display(), "pointer"))

    def stop(self, *_):
        if self.animation:
            GLib.source_remove(self.animation)
            self.animation = 0

    def update(self):
        if self.game is not self.screen.game:
            self.game = self.screen.game
            self.hover = self.cursor = self.flash = self.last_click = None
            self.drag.clear()
        self.auto, self.labels = self.screen.auto, self.screen.labels
        self.describe()
        self.queue_draw()

    def describe(self):
        desc = f"{self.game.n} by {self.game.n} puzzle"
        if self.cursor is not None:
            i = self.cursor
            r,c,t = self.game.groups[i]
            state = (self.screen.look.noun if i in self.game.cats else "incorrect" if i in self.game.errors else
                     "marked" if i in self.game.marks or (self.auto and i in self.game.blocked()) else "empty")
            desc += f", row {r+1}, column {c+1}, region {chr(65+t)}, {state}"
        self.get_accessible().set_name(desc)

    def celebrate(self, cell):
        self.stop()
        self.flash = cell
        self.start = monotonic()
        def tick():
            if monotonic()-self.start >= .28:
                self.flash = None
                self.animation = 0
            self.queue_draw()
            return bool(self.animation)
        self.animation = GLib.timeout_add(16, tick)

    def bounds(self):
        w,h = self.get_allocated_width(), self.get_allocated_height()
        side = min(w,h)
        return (w-side)//2, (h-side)//2, side

    def draw_game(self, _, cr):
        x,y,size = self.bounds()
        if size < 10:
            return False
        cr.translate(x,y)
        marked = self.game.marks
        if self.drag:
            marked = marked | self.drag if self.adding else marked - self.drag
        progress = min(1,(monotonic()-self.start)/.28) if self.flash is not None else 1
        draw_board(cr, self.game, size, self.screen.look, self.screen.p, self.auto, self.labels,
                   self.hover if self.screen.playing else None, self.cursor if self.screen.playing else None,
                   self.flash, progress, marked)
        return False

    def cell(self, event):
        x,y,size = self.bounds()
        n = self.game.n
        r = int((event.y-y-2)*n//(size-6))
        c = int((event.x-x-3)*n//(size-6))
        return r*n+c if 0 <= r < n and 0 <= c < n else None

    def move(self, dr, dc):
        self.grab_focus()
        self.last_click = None
        self.hover = None
        n = self.game.n
        if self.cursor is None:
            self.cursor = 0
        else:
            r,c = divmod(self.cursor,n)
            self.cursor = ((r+dr)%n)*n+(c+dc)%n
        self.describe()
        self.queue_draw()

    def press(self, _, event):
        i = self.cell(event)
        if not self.screen.playing or i is None:
            return True
        self.grab_focus()
        self.cursor = None
        if event.button == 3 and event.type == Gdk.EventType.BUTTON_PRESS:
            self.drag.clear()
            self.last_click = None
            self.screen.place(i)
        elif event.button == 1:
            if event.type == Gdk.EventType.DOUBLE_BUTTON_PRESS:
                self.drag.clear()
                # A double click already sent one full single click. Fold both into one undo step.
                if self.last_click == i:
                    self.game.undo()
                self.last_click = None
                self.screen.place(i)
            elif event.type == Gdk.EventType.BUTTON_PRESS:
                self.adding = i not in self.game.marks
                self.drag = {i}
                self.queue_draw()
        return True

    def motion(self, _, event):
        i = self.cell(event)
        if i != self.hover:
            if self.drag and i is not None and self.screen.playing:
                if self.hover is not None:
                    n = self.game.n
                    a,b = divmod(self.hover,n)
                    r,c = divmod(i,n)
                    length = max(abs(a-r),abs(b-c))
                    for t in range(1,length):
                        self.drag.add(round(a+(r-a)*t/length)*n + round(b+(c-b)*t/length))
                self.drag.add(i)
            self.hover = i
            self.queue_draw()
        return True

    def leave(self, *_):
        self.hover = None
        self.queue_draw()
        return False

    def lift(self, _, event):
        if event.button == 1 and self.drag and self.screen.playing:
            cells, self.drag = self.drag, set()
            self.last_click = None
            if self.screen.mark(cells,self.adding) and len(cells) == 1:
                self.last_click = next(iter(cells))
            self.queue_draw()
        return True

class FitBoard(Gtk.Bin):
    """Keep the board and its controls together when the window is wide or very tall."""
    def __init__(self, screen):
        super().__init__()
        self.screen = screen
        self.set_has_window(False)

    def do_size_allocate(self, area):
        self.set_allocation(area)
        child = self.get_child()
        if child is None:
            return
        # The side panel and gutters use 340px, header and footer use 132px.
        side = min(area.width-340, area.height-132)
        box = Gdk.Rectangle()
        minimum, _ = child.get_preferred_size()
        box.width = min(area.width,max(minimum.width,side+340))
        box.height = min(area.height,max(minimum.height,side+132))
        box.x = area.x + (area.width-box.width)//2
        box.y = area.y + (area.height-box.height)//2
        child.size_allocate(box)

    def do_draw(self, cr):
        paint(cr,self.screen.p.bg)
        cr.paint()
        return Gtk.Bin.do_draw(self,cr)


class GameWindow(WindowGroup):
    def open(self,app,path=None):
        window = super().open(app,path)
        root = window.content.get_children()[0]
        box = FitBoard(window.node.element)
        window.content.remove(root)
        box.add(root)
        window.content.pack_start(box,True,True,0)
        return window
