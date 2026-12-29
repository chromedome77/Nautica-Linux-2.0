"""Input and turn handling for one local game."""
import random
from pacifickit import Gdk,Gtk,GLib
from pacifickit.ui import FileManager,background
from game import Match,evaluate,Invalid,SIZE,CELLS,step
from computer import choose


class Session:
    def setup(self):
        self.path=FileManager.default.applicationSupport()/"match.json"
        self.game=Match.load(self.path)
        self.selected=self.cursor=None
        self.direction=1
        self.page=""
        self.exchange=set()
        self.swapping=False
        self.work=False
        self.closed=False
        self.error=self.notice=""
        self.history_page=0
        self.choice=self.game.rank

    def attach(self):
        self.window.connect("key-press-event",self.keyboard)
        self.window.connect("destroy",self.close_game)
        self.save()
        if self.game.turn==1 and not self.game.over:
            self.computer()

    def close_game(self,*_):
        self.closed=True

    @property
    def interactive(self):
        return not (self.page or self.game.over or self.game.turn or self.work)

    def save(self):
        try:
            self.game.save(self.path)
            self.error=""
        except OSError:
            self.error="Couldn’t save this match."
        self.version+=1

    def reset_selection(self):
        self.notice=""
        self.cursor=self.selected=None
        self.direction=1
        self.swapping=False
        self.exchange.clear()

    def show(self,page=''):
        if self.work:
            return
        self.page=page
        self.choice=self.game.rank
        self.history_page=0
        self.notice=""
        self.version+=1

    def apply(self):
        if self.page=="new":
            self.game=Match(self.choice)
            self.reset_selection()
        else:
            self.game.rank=self.choice
        self.show()
        self.save()

    def remove(self,i=None):
        if not self.interactive or self.swapping:
            return
        p=self.game.pending
        if i is None and p:
            i=next(reversed(p))
        if i is not None and i in p:
            del p[i]
            self.cursor=i
        self.selected=None
        self.notice=""
        self.save()

    def pick(self,kind,index):
        g=self.game
        self.notice=""
        if self.swapping:
            if kind=="rack":
                self.exchange.symmetric_difference_update({index})
            self.version+=1
            return
        if kind=="rack":
            old=next((i for i,v in g.pending.items() if v==index),None)
            if old is not None:
                self.remove(old)
            elif self.cursor is not None:
                self.place(index,self.cursor)
            else:
                self.selected=None if self.selected==index else index
        elif index in g.pending:
            self.remove(index)
        elif g.board[index]:
            self.notice="Choose a free square beside a word."
        elif self.selected is not None:
            self.place(self.selected,index)
        else:
            if self.cursor==index:
                self.direction=SIZE if self.direction==1 else 1
            self.cursor=index
        self.version+=1

    def place(self,slot,cell):
        g=self.game
        if g.board[cell] or cell in g.pending:
            self.notice="Choose an empty square."
            self.version+=1
            return
        g.pending={i:s for i,s in g.pending.items() if s!=slot}
        g.pending[cell]=slot
        self.selected=None
        self.notice=""
        j=step(cell,self.direction)
        while j>=0 and (g.board[j] or j in g.pending):
            j=step(j,self.direction)
        self.cursor=j if j>=0 else None
        self.save()

    def drop(self,source,target):
        if self.swapping:
            return
        a,start=source
        b,end=target
        g=self.game
        slot=g.pending.get(start) if a=='board' else start
        if slot is None:
            return
        if b=='board':
            self.place(slot,end)
        elif a=='board':
            self.remove(start)
        else:
            rack=g.racks[0]
            rack[start],rack[end]=rack[end],rack[start]
            g.pending={i:end if v==start else start if v==end else v for i,v in g.pending.items()}
            self.selected=None
            self.save()

    def type_letter(self,letter):
        g=self.game
        if self.cursor is None:
            self.notice="Click an empty square to start typing."
        else:
            for j,c in enumerate(g.racks[0]):
                if letter==c and j not in g.pending.values():
                    self.place(j,self.cursor)
                    return
            self.notice=f"No {letter} left on your rack."
        self.version+=1

    def keyboard(self,_,event):
        k=Gdk.keyval_name(event.keyval) or ''
        if event.state & (Gdk.ModifierType.SUPER_MASK|Gdk.ModifierType.CONTROL_MASK):
            if k.lower()=="z" and self.interactive:
                self.remove()
                return True
            return False
        if k=="Escape":
            if self.page:
                self.show()
            elif self.swapping:
                self.swap()
            elif self.interactive:
                self.recall()
            return True
        if not self.interactive or self.swapping:
            return False
        if k in ("Return","KP_Enter"):
            if isinstance(self.window.get_focus(),Gtk.Button) and self.window.get_focus().has_visible_focus():
                return False
            self.play()
        elif len(k)==1 and k.isascii() and k.isalpha():
            self.type_letter(k.upper())
        elif k in ("BackSpace","Delete"):
            self.remove()
        elif k=="space":
            self.direction=SIZE if self.direction==1 else 1
            self.version+=1
        elif k in ("Left","Right","Up","Down"):
            delta={"Left":-1,"Right":1,"Up":-SIZE,"Down":SIZE}[k]
            self.direction=abs(delta)
            j=step(self.cursor,delta) if self.cursor is not None else CELLS//2-SIZE
            while j>=0 and (self.game.board[j] or j in self.game.pending):
                j=step(j,delta)
            if j>=0:
                self.cursor=j
            self.selected=None
            self.version+=1
        else:
            return False
        return True

    def recall(self):
        self.reset_selection()
        self.game.pending.clear()
        self.save()

    def shuffle(self):
        rack=self.game.racks[0]
        slots=[i for i in range(len(rack)) if i not in self.game.pending.values()]
        letters=[rack[j] for j in slots]
        random.shuffle(letters)
        for j,c in zip(slots,letters):
            rack[j]=c
        self.selected=None
        self.save()

    def swap(self):
        if self.swapping:
            self.reset_selection()
        else:
            self.recall()
            self.swapping=True
        self.version+=1

    def pass_turn(self):
        self.page=""
        try:
            self.game.skip(self.exchange)
        except Invalid as problem:
            self.notice=str(problem)
            self.version+=1
            return
        self.end_turn()

    def play(self):
        if not self.interactive or self.swapping:
            return
        try:
            self.game.play(self.game.draft)
        except Invalid as problem:
            self.notice=str(problem)
            self.version+=1
            return
        self.end_turn()

    def end_turn(self):
        self.reset_selection()
        self.save()
        if not self.game.over:
            self.computer()

    def computer(self):
        # Save before search, so a quit at this point resumes exactly one computer turn.
        if self.work or self.closed:
            return
        self.work=True
        self.version+=1
        game=self.game
        def done(move):
            if self.closed or game is not self.game:
                return
            if move:
                game.play(move)
            else:
                game.skip(range(min(3,len(game.bag),len(game.racks[1]))))
            self.work=False
            self.notice=""
            self.save()
        def failed(_):
            self.work=False
            self.notice="Search interrupted. Try again."
            self.version+=1
        def start():
            if not self.closed:
                background(lambda:choose(tuple(game.board),tuple(game.racks[1]),game.rank),done,failed)
            return False
        GLib.timeout_add(500,start)

    def status(self):
        g=self.game
        if self.error or self.notice:
            return self.error or self.notice,False
        if g.over:
            return "Rack deductions included",False
        if self.work:
            return f"{g.rival} is thinking…",False
        if self.swapping:
            return f"Select up to {min(7,len(g.bag))} tiles to swap.",False
        if g.pending:
            try:
                move=evaluate(g.board,g.draft,g.racks[0])
            except Invalid as problem:
                return str(problem),False
            words=" + ".join(move.words)
            if len(words)>18:
                words=f"{len(move.words)} words"
            return f"{words}   ·   +{move.points} points",True
        if self.selected is not None:
            return "Choose a square for your tile.",False
        if self.cursor is not None:
            return "Type letters. Space turns the arrow.",False
        return "Drag tiles or click a square and type.",False
