"""Pawprint • a native Pacific desktop logic game."""
from datetime import date
from time import monotonic
from weakref import ref

from pacifickit.ui import (App, AppStorage, Button, Canvas, Color, FileManager, Font,
                            HStack, Image, Spacer, State, Text, Toggle, VStack, View,
                            WidgetView, infinity, pk)
from art import stamp, paint, dot
from pieces import piece
from themes import THEMES
from puzzles import Book, LEVELS, DIFFICULTIES
from board import Board, GameWindow


def duration(seconds):
    return f"{seconds//60:02}:{seconds%60:02}"


def words(text, size=14, weight="medium", color=None):
    view = Text(text).font(Font.system(size,weight))
    if color:
        view.foregroundStyle(Color(color))
    return view


def glyph(name, size, color):
    return Canvas(lambda cr,w,h:stamp(cr,w/2,h/2,min(w,h),name,color)).frame(size,size)


def key(label, action, content, w, h, fill, line=None, radius=12, enabled=True):
    face = HStack(VStack(content,spacing=0).frame(width=w-(2 if line else 0)),spacing=0)
    b = (Button(face,action).buttonStyle("plain").accessibilityLabel(label)
         .frame(width=w,height=h).cornerRadius(radius).background(Color(fill)))
    if line:
        b.border(Color(line))
    return b.disabled(not enabled).opacity(1 if enabled else .5)


class Play(View):
    theme = AppStorage("theme","cats")
    preview = State("cats")
    auto = AppStorage("automaticMarks",False)
    labels = AppStorage("showLetters",False)
    clock = AppStorage("showTime",True)
    version = State(0)
    page = State("")
    group = State(0)
    message = State("")

    def __init__(self):
        super().__init__()
        self.book = Book(FileManager.default.applicationSupport()/"games.json")
        self.game = self.book.current
        self.board = None
        self.last = monotonic()
        self.until = 0
        self.started = self.game.seconds > 0 or bool(self.game.history or self.game.errors)

    @property
    def playing(self):
        return not self.page and not self.game.over

    def attach(self):
        self.window.connect("key-press-event", self.keypress)
        self.window.connect("set-focus", self.set_focus)
        self.set_focus(self.window, self.window.get_focus())
        self.window.connect("delete-event", self.closing)
        weak = ref(self)
        def changed():
            view = weak()
            if view:
                view.version += 1
        pk.on_appearance(changed)

    def set_focus(self, window, widget):
        if widget:
            widget.pk_edit = self.edit_command

    def edit_command(self, name):
        if name == "undo":
            self.undo()
            return True
        return False

    def closing(self, *_):
        self.advance()
        self.book.save()
        return False

    def advance(self):
        now = monotonic()
        if self.playing and self.started:
            elapsed = int(now-self.last)
            if elapsed > 0:
                self.last += elapsed
                before = self.game.seconds
                self.game.seconds += elapsed
                if before//15 != self.game.seconds//15:
                    self.book.save()
                self.version += 1
        else:
            self.last = now
        if self.message and now >= self.until:
            self.message = ""

    def notify(self, text):
        self.message = text
        self.until = monotonic()+2.2

    def refresh(self):
        if not self.started:
            self.last = monotonic()
            self.started = True
        self.version += 1
        self.book.save()

    def themes(self):
        self.preview = self.theme if self.theme in THEMES else "cats"
        self.change_page("themes")

    def apply_theme(self):
        self.theme = self.preview
        self.change_page()

    def change_page(self, page=""):
        self.advance()
        self.message = ""
        self.page = page if self.page != page else ""
        self.last = monotonic()
        if self.page == "levels":
            self.group = (self.book.level-1)//16
        self.book.save()

    def choose(self, key, fresh=False):
        self.advance()
        self.book.save()
        if fresh:
            self.book.games.pop(str(key),None)
        self.game = self.book.choose(key)
        self.message = self.page = ""
        self.last = monotonic()
        self.started = bool(self.game.seconds or self.game.history or self.game.errors)
        self.version += 1
        self.book.save()

    def restart(self):
        self.choose(self.game.key, True)

    def switch_daily(self):
        key = self.book.level if self.game.daily else date.today().isoformat()
        self.choose(key)

    def mark(self, cells, adding):
        if not self.playing:
            return False
        if self.auto:
            cells = cells - self.game.blocked()
        if self.game.mark(cells, adding):
            self.refresh()
            return True
        return False

    def place(self, cell):
        if not self.playing:
            return
        self.advance()
        result = self.game.place(cell)
        if result is None:
            return
        if result:
            self.message = ""
            self.board.celebrate(cell)
        elif not self.game.over:
            self.notify(f"No {self.look.noun} here. One heart lost.")
        self.refresh()

    def hint(self):
        if self.playing:
            self.advance()
            cell = self.game.hint()
            self.board.celebrate(cell)
            self.board.last_click = None
            self.notify(f"{self.look.noun.title()} found in row {cell//self.game.n+1}, column {cell%self.game.n+1}.")
            self.refresh()

    def undo(self):
        if self.playing and self.game.undo():
            self.message = ""
            self.board.last_click = None
            self.refresh()

    def pause(self):
        if not self.game.over:
            self.change_page("pause")

    def keypress(self, _, event):
        name = pk.Gdk.keyval_name(event.keyval) or ""
        command = pk.Gdk.ModifierType.CONTROL_MASK | pk.Gdk.ModifierType.SUPER_MASK
        if event.state & command:
            if name.lower() == "z":
                self.undo()
                return True
            if name == "comma":
                self.change_page("settings")
                return True
            return False
        if name == "Escape":
            if self.page:
                self.change_page()
            else:
                self.pause()
            return True
        if name.lower() == "t":
            self.themes()
            return True
        if self.page == "themes":
            if name in ("Return","KP_Enter"):
                self.apply_theme()
                return True
            if name in ("Left","Up","Right","Down"):
                choices = list(THEMES)
                delta = -1 if name in ("Left","Up") else 1
                self.preview = choices[(choices.index(self.preview)+delta) % len(choices)]
                return True
            return False
        if name.lower() == "p" and self.page in ("", "pause"):
            self.pause()
            return True
        if not self.playing:
            return False
        directions = {"Up":(-1,0),"Left":(0,-1),"Right":(0,1),"Down":(1,0)}
        if name in directions:
            self.board.move(*directions[name])
        elif name == "h":
            self.hint()
        elif name in ("x","space","Return","KP_Enter","BackSpace"):
            focus = self.window.get_focus()
            if isinstance(focus, pk.Gtk.Button) and focus.has_visible_focus() and name != "x":
                return False
            if self.board.cursor is None:
                self.board.move(0,0)
            i = self.board.cursor
            if name in ("Return","KP_Enter"):
                self.place(i)
            else:
                self.mark({i},name != "BackSpace" and i not in self.game.marks)
        else:
            return False
        return True

    def heading(self, text, size, weight="bold"):
        design = "serif" if self.look.symbol=="burst" else "default"
        return Text(text).font(Font.system(size,weight,design)).foregroundStyle(Color(self.p.ink))

    def header(self):
        p,g = self.p,self.game
        title = "Daily puzzle" if g.daily else f"Level {g.key}"
        tag = date.fromisoformat(g.key).strftime("%b %d") if g.daily else DIFFICULTIES[g.n-6]
        badge = words(tag,13,"bold",p.accent).padding("horizontal",11).padding("vertical",5)
        hearts = HStack(*(glyph("heart",23,p.red if i < g.lives else p.empty) for i in range(3)),
                        spacing=3).accessibilityLabel(f"{g.lives} hearts left")
        timer = HStack(glyph("time",18,p.note),words(duration(g.seconds),16,"semibold",p.ink),spacing=6)
        pause = key("Pause",self.pause,glyph("pause",19,p.ink),36,36,p.paper,p.line,18,
                    not g.over and not self.page).help("Pause  (P)")
        close = key("Back to puzzle",self.change_page,glyph("cross",16,p.ink),36,36,p.paper,p.line,18)
        return HStack(self.heading(title,28,"heavy"),badge.background(Color(p.wash)).cornerRadius(15),
                      Spacer(),hearts, timer if self.clock else None, close if self.page else pause,
                      spacing=13).frame(height=40,maxWidth=infinity)

    def navigation(self):
        p = self.p
        def item(label, symbol, w, action, active=False):
            color = p.accent if active else p.ink
            text = words(label,13,"semibold",color) if w>40 else None
            return key(label,action,HStack(glyph(symbol,19 if not text else 16,color),text,spacing=5),
                       w,38,p.wash if active else p.paper,p.line,11)
        return HStack(item("Levels","levels",84,lambda:self.change_page("levels"),self.page=="levels"),
                      item("Back" if self.game.daily else "Daily","undo" if self.game.daily else "calendar",74,
                           self.switch_daily,self.game.daily),
                      item("Themes","palette",38,self.themes,self.page=="themes").help("Themes  (T)"),
                      item("Settings","gear",38,lambda:self.change_page("settings"),self.page=="settings")
                      .help("Game settings and keyboard controls"),spacing=8).frame(height=40)

    def choices(self):
        p = self.p
        def card(name, theme):
            selected = name == self.preview
            colors = theme.palette(pk.dark())
            def swatches(cr,w,h):
                for i,c in enumerate(colors.regions[:6]):
                    paint(cr,c)
                    dot(cr,6+i*14,h/2,5.5)
            label = VStack(words(theme.name,16,"bold",p.ink),
                           Canvas(swatches).frame(83,13),alignment="leading",spacing=6)
            picture = Image(theme.image).resizable().scaledToFit().frame(width=99,height=53)
            check = glyph("check",19,p.accent).opacity(1 if selected else 0)
            return key(theme.name,lambda:self.set(preview=name),
                       HStack(picture,label,check,spacing=13),258,76,
                       p.wash if selected else p.paper,p.accent if selected else p.line,14)
        return VStack(self.heading("Choose a theme",20),Spacer(),
                      *(item for k,v in THEMES.items() for item in (card(k,v),Spacer())),
                      HStack(key("Cancel",self.change_page,words("Cancel",14,"semibold",p.ink),
                                 95,45,p.paper,p.line),self.primary("Apply theme",self.apply_theme,152),spacing=11),
                      spacing=8).frame(width=258,maxHeight=infinity)

    def tracker(self):
        p,g = self.p,self.game
        count = len(g.cats)
        noun = self.look.noun
        title = f"All {noun}s found!" if g.won else "Out of hearts" if g.lost else f"{count} of {g.n} {noun}s found"
        size = 24 if g.n <= 8 else 21
        icons = [glyph(self.look.symbol,size,p.accent if i < count else p.empty) for i in range(g.n)]
        return VStack(Image(self.look.image).resizable().scaledToFit().frame(width=246,height=118),
                      self.heading(title,20),HStack(*icons,spacing=7),spacing=11)

    def actions(self):
        p,g = self.p,self.game
        if g.over:
            if g.lost:
                title, action = "Try again",self.restart
            elif g.daily:
                title, action = "Back to levels",self.switch_daily
            elif g.key < LEVELS:
                title, action = "Next level", lambda:self.choose(g.key+1)
            else:
                title, action = "Choose a level", lambda:self.change_page("levels")
            return VStack(self.primary(title,action,254),
                          self.link("Play again",self.restart) if g.won else None,spacing=10)
        def action(name, icon, func, help_text, enabled=True, main=False):
            color = "#FFFFFF" if main else p.ink
            content = VStack(glyph(icon,24,color if main else p.accent),words(name,13,"semibold",color),spacing=6)
            return key(name,func,content,80,72,p.action if main else p.paper,
                       None if main else p.line,15,enabled and not self.page).help(help_text)
        return HStack(action("Undo","undo",self.undo,"Undo your last move  (⌘Z)",bool(g.history)),
                      action("Restart","restart",lambda:self.change_page("reset"),"Restart this puzzle"),
                      action("Hint","hint",self.hint,f"Reveal one {self.look.noun}  (H)",main=True),spacing=9)

    def guide(self):
        p = self.p
        def rule(icon, text):
            return HStack(glyph(icon,21,p.accent),words(text,13,"medium",p.ink),spacing=9)
        return (VStack(self.heading("How to play",16),
                       rule("rows",f"One {self.look.noun} per row and column"),
                       rule("colors",f"One {self.look.noun} per color"),
                       rule("apart","No touching, even diagonally"),
                       spacing=14,alignment="leading").padding("vertical",17).padding("horizontal",15).frame(width=258)
                .background(Color(p.paper)).cornerRadius(17).border(Color(p.line)))

    def footer(self):
        p,g = self.p,self.game
        if self.book.failed:
            return words("Couldn’t save progress on this device.",13,"bold",p.red)
        if self.page == "themes":
            def sample(kind):
                return Canvas(lambda cr,w,h:piece(cr,w/2,h/2,min(w,h),self.look,kind)).frame(20,20)
            return HStack(words(f"{self.look.name} preview",14,"semibold",p.note),
                          *(sample(k) for k in range(4)),spacing=7)
        if self.page:
            return words("Press Esc to return to the puzzle",13,"medium",p.note)
        if g.over:
            return words(f"{duration(g.seconds)}   ·   {g.hints} hint{'s' if g.hints != 1 else ''} used" if g.won
                         else "Try again with three fresh hearts.",14,"semibold",p.note)
        if self.message:
            return words(self.message,14,"semibold",p.accent)
        return HStack(glyph("click",18,p.note),words("Click or drag to mark",13,"medium",p.note),
                      words("·",14,"bold",p.note),glyph("double",18,p.note),
                      words(f"Double-click to place {self.look.object_name}",13,"medium",p.note),spacing=8)

    def primary(self,title,action,width=206):
        return key(title,action,words(title,15,"bold","#FFFFFF"),width,45,self.p.action)

    def link(self,title,action):
        return Button(words(title,14,"semibold",self.p.accent),action).buttonStyle("plain").accessibilityLabel(title)

    def levels(self):
        p = self.p
        completed = sum(str(i) in self.book.records for i in range(1,LEVELS+1))
        def number(i):
            done = str(i) in self.book.records
            current = i == self.game.key
            color = "#FFFFFF" if current else p.mint if done else p.ink
            fill = p.action if current else p.pale if done else p.bg
            return key(f"Level {i}",lambda:self.choose(i),HStack(words(str(i),17,"bold",color),
                       glyph("check",14,color) if done else None,spacing=4),70,49,fill,
                       None if current else p.line)
        def tab(i, label):
            chosen = self.group == i
            return key(label,lambda:self.set(group=i),words(label,13,"bold",p.accent if chosen else p.note),
                       84,34,p.wash if chosen else p.paper)
        return VStack(words("Choose a level",24,"heavy",p.ink),
                      words(f"{completed} of {LEVELS} complete   ·   {6+self.group} × {6+self.group} grid",14,"medium",p.note),
                      HStack(*(tab(i,d) for i,d in enumerate(DIFFICULTIES)),spacing=3),
                      *(HStack(*(number(self.group*16+r*4+c+1) for c in range(4)),spacing=13) for r in range(4)),
                      spacing=13)

    def settings(self):
        p = self.p
        def switch(title, name):
            return HStack(words(title,14,"semibold",p.ink),Spacer(),
                          Toggle("",isOn=self.bind(name)).toggleStyle("switch").accessibilityLabel(title),
                          spacing=12).frame(width=306)
        def command(label, keys):
            return HStack(words(label,13,"medium",p.note),Spacer(),words(keys,13,"semibold",p.ink)).frame(width=306)
        return VStack(self.heading("Game settings",24,"heavy"),
                      key("Choose theme",self.themes,
                          HStack(glyph("palette",19,p.accent),
                                 words(f"Theme   ·   {self.look.name}",14,"semibold",p.accent)),
                          230,35,p.wash),
                      switch("Mark blocked cells automatically","auto"),
                      switch("Show region letters","labels"),switch("Show timer","clock"),
                      Canvas(lambda cr,w,h:None).frame(height=1,maxWidth=infinity).background(Color(p.line)),
                      command("Move selection","Arrow keys"),command("Mark a cell","Space or X"),
                      command(f"Place {self.look.object_name}","Enter or right-click"),command("Undo   /   Hint   /   Pause","⌘Z   /   H   /   P"),
                      self.primary("Done",self.change_page),spacing=13).padding("horizontal",35)

    def panel(self):
        p = self.p
        if self.page == "levels":
            content = self.levels()
        elif self.page == "settings":
            content = self.settings()
        else:
            paused = self.page == "pause"
            content = VStack(glyph(self.look.symbol if paused else "restart",45,p.accent),
                             words("Game paused" if paused else "Restart puzzle?",25,"bold",p.ink),
                             words(f"Your {self.look.noun}s are waiting." if paused else "This will clear your moves and reset the timer.",14,"medium",p.note),
                             self.primary("Resume" if paused else "Start over",self.change_page if paused else self.restart),
                             None if paused else self.link("Cancel",self.change_page),spacing=18)
        return (VStack(Spacer(),content,Spacer(),spacing=0).frame(minWidth=396,minHeight=398,
                maxWidth=infinity,maxHeight=infinity).background(Color(p.paper)).cornerRadius(18).border(Color(p.line)))

    def surface(self):
        def build():
            self.board = Board(self)
            return self.board
        return WidgetView(build,lambda widget:widget.update()).frame(minWidth=396,minHeight=398,
                                                                      maxWidth=infinity,maxHeight=infinity)

    def body(self):
        choosing = self.page == "themes"
        self.look = THEMES.get(self.preview if choosing else self.theme, THEMES["cats"])
        palette = self.look.palette(pk.dark())
        if getattr(self,"p",None) != palette:
            self.p = palette
            if self.window:
                self.window.queue_draw()
        show_board = choosing or not self.page
        left = VStack(self.header(),self.surface() if show_board else self.panel(),
                      self.footer().frame(height=20),spacing=16).frame(maxWidth=infinity,maxHeight=infinity)
        tools = [self.choices()] if choosing else [Spacer(),self.tracker(),Spacer(),
                                                  self.actions(),Spacer(),self.guide()]
        right = VStack(self.navigation(),*tools,spacing=16 if choosing else 9).frame(width=258,maxHeight=infinity)
        return (HStack(left,right,spacing=28).padding("horizontal",27).padding("vertical",20)
                .background(Color(self.p.bg)).frame(maxWidth=infinity,maxHeight=infinity)
                .onAppear(self.attach).onTimer(.5,self.advance))


class Pawprint(App):
    about = "A logic game with four themes. Find one piece in every row, column and color."

    def body(self):
        return GameWindow(Play).defaultSize(834,660)


Pawprint.main()
