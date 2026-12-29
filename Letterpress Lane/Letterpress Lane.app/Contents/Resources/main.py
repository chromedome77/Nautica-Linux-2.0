"""Letterpress Lane, a single-player word board game for Pacific Desktop."""
import textwrap
from pacifickit.ui import (App, Button, Canvas, Color, Font, HStack, Image, Spacer, State,
                           Text, VStack, View, WidgetView, WindowGroup, infinity, pk)
from game import NAMES,RANKS
from session import Session
from surface import Table,symbol,BONUSES


def label(value,size=14,weight="medium",color=None,serif=False):
    out=Text(str(value)).font(Font.system(size,weight,"serif" if serif else "default"))
    return out.foregroundStyle(Color(color)) if color else out


def icon(name,size,color):
    return Canvas(lambda cr,w,h:symbol(cr,w,h,name,color)).frame(size,size)


def button(title,action,content,width,height,fill,border=None,enabled=True,radius=11):
    face=HStack(VStack(content,spacing=0).frame(width=width-(2 if border else 0)),spacing=0)
    out=(Button(face,action).buttonStyle("plain").accessibilityLabel(title)
         .frame(width,height).background(Color(fill)).cornerRadius(radius))
    if border:
        out.border(Color(border))
    return out.disabled(not enabled).opacity(1 if enabled else .52)


class Palette:
    def __init__(self):
        night=pk.dark()
        self.bg='#192828' if night else '#F8F6EF'
        self.card='#243937' if night else '#FFFEF9'
        self.line='#3D5550' if night else '#DCDDD1'
        self.ink='#FBF9EF' if night else '#162F2D'
        self.dim='#B7CBC7' if night else '#516B65'
        self.accent='#79E2C8' if night else '#096654'
        self.primary='#097663' if night else '#08634E'
        self.shade='#244B44' if night else '#DEF0E8'
        self.warn='#FFBC9E' if night else '#A04023'
        self.amber='#FFD782'
        self.white='#FFFDF3'


class Play(View,Session):
    version=State(0)

    def __init__(self):
        super().__init__()
        self.setup()

    def action(self,title,fn,width=300,enabled=True,primary=False,height=44):
        p=self.p
        tint=p.white if primary else p.ink
        return button(title,fn,label(title,16 if primary else 14,"bold",tint),width,height,
                      p.primary if primary else p.card,None if primary else p.line,enabled)

    def tiny(self,title,fn,ico=None):
        p=self.p
        face=HStack(icon(ico,16,p.accent) if ico else None,label(title,13,"semibold",p.accent),spacing=6)
        return Button(face,fn).accessibilityLabel(title).buttonStyle("plain").disabled(self.work)

    def score(self):
        p,g=self.p,self.game
        def column(title,score,tint):
            return VStack(label(title,14,"semibold",tint),label(score,34,"bold",p.white),spacing=2).frame(width=64)
        return (HStack(column("You",g.scores[0],p.amber),label("vs",13,"bold","#ACD1BD"),
                       column(g.rival,g.scores[1],"#D3E7DB"),
                       Image("Finch" if g.rank<3 else "Professor").resizable().scaledToFit().frame(94,94),
                       spacing=10).padding("horizontal",16).padding("vertical",6).frame(width=300,height=108)
                .background(Color("#12493F")).cornerRadius(17))

    def difficulty(self):
        p=self.p
        content=HStack(icon('level',21,p.accent),label(RANKS[self.game.rank],14,"semibold",p.ink),
                       icon("chevron",16,p.dim),spacing=13)
        return button("Opponent level",lambda:self.show('rank'),content,300,42,p.card,p.line,not self.work)

    def turn_header(self):
        p,g=self.p,self.game
        title="Your turn" if not g.turn else f"{g.rival}’s turn"
        if g.over:
            title="You win!" if g.scores[0]>g.scores[1] else f"{g.rival} wins" if g.scores[1]>g.scores[0] else "It’s a tie!"
        return HStack(label(title,23,"bold",p.ink,True).frame(width=189,alignment="leading"),icon("bag",18,p.dim),
                      label(f"{len(g.bag)} tiles left",13,"semibold",p.dim),spacing=7).frame(height=34,width=300)

    def log_rows(self,start,limit):
        p,g=self.p,self.game
        turns=(g.history[::-1]+[[-1,g.opening,0]])[start:start+limit]
        def row(side,word,score,name=None):
            who=name or (("You" if side==0 else g.rival) if side>=0 else "Starter")
            return HStack(label(who,13,"semibold",p.dim).frame(width=58,alignment="leading"),
                          label(word,13,"bold",p.ink).frame(width=151,alignment="leading"),
                          label(f"+{score}" if score else "—",14,"bold",p.accent).frame(width=47,alignment="trailing"),spacing=6).frame(width=268)
        return [row(*turn) for turn in turns]

    def recent(self):
        p=self.p
        head=HStack(label("Recent moves",15,"bold",p.ink).frame(width=211,alignment="leading"),
                    self.tiny("View all",lambda:self.show("history")),spacing=4).frame(width=268)
        return (VStack(head,*self.log_rows(0,2),spacing=8).padding(13).frame(width=300)
                .background(Color(p.card)).cornerRadius(13).border(Color(p.line)))

    def bonuses(self,full=False):
        def chip(value):
            bg,fg=BONUSES[value]
            return label(value,12,"bold",fg).frame(33,25).background(Color(bg)).cornerRadius(6)
        if full:
            return VStack(*(HStack(chip(k),label(('Double' if k[0]=='2' else 'Triple')+
                          (' letter' if k[1]=='L' else ' word'),14,'semibold',self.p.ink),spacing=12)
                          for k in BONUSES),alignment="leading",spacing=8)
        return HStack(label("Bonuses",13,"semibold",self.p.dim).frame(width=136,alignment="leading"),
                      *(chip(k) for k in BONUSES),spacing=7).frame(width=296)

    def controls(self):
        p,g=self.p,self.game
        message,valid=self.status()
        ink=p.accent if valid else p.warn if self.error or self.notice or (g.pending and not valid) else p.dim
        text=label(message,14 if valid else 13,"bold" if valid else "medium",ink).multilineTextAlignment("center").frame(width=300,height=29)
        if self.swapping:
            row=HStack(self.action("Cancel",self.swap,105),
                       self.action(f"Exchange {len(self.exchange)}",self.pass_turn,185,
                                   0<len(self.exchange)<=len(g.bag),True),spacing=10)
            return VStack(text,row,spacing=12)
        if g.over:
            return VStack(label("Final score",17,"bold",p.ink),text,
                          self.action("Play again",lambda:self.show('new'),primary=True),spacing=10)
        def tool(name,fn,enabled=True):
            content=VStack(icon(name.lower(),20,p.accent),label(name,12,"semibold",p.ink),spacing=6)
            return button(name,fn,content,69,60,p.card,p.line,enabled and self.interactive)
        tools=HStack(tool("Shuffle",self.shuffle),tool("Recall",self.recall,bool(g.pending)),
                     tool("Swap",self.swap,bool(g.bag)),tool("Pass",lambda:self.show("pass")),spacing=8)
        if g.turn and not self.work:
            play=self.action("Retry",self.computer,primary=True)
        else:
            play=self.action("Play word",self.play,enabled=self.interactive and bool(g.pending),primary=True,height=46)
        return VStack(text,tools,play,spacing=8)

    def normal(self):
        bottom=HStack(self.tiny("New game",lambda:self.show('new'),'add'),
                      self.tiny("How to play",lambda:self.show('help'),'book'),spacing=86).frame(width=284,height=25)
        return VStack(self.turn_header(),self.score(),self.difficulty(),Spacer(),self.recent(),self.bonuses(),
                      Spacer(),self.controls(),bottom,spacing=6).frame(width=300,maxHeight=infinity)

    def opponents(self):
        p=self.p
        new=self.page=='new'
        def choose(i):
            self.choice=i
            self.version+=1

        def group(offset,title,photo):
            def option(i):
                active=i==self.choice
                name=("Low","Medium","High")[i%3]
                return button(title+" "+name,lambda:choose(i),
                             label(name,13,"bold",p.white if active else p.ink),82,36,
                             p.primary if active else p.bg,None if active else p.line)
            return (VStack(HStack(Image(photo).resizable().scaledToFit().frame(78,78),
                                  VStack(label(title,18,"bold",p.ink,True),
                                         label(NAMES[offset//3]+"  ·  AI",13,"semibold",p.dim),
                                         alignment="leading",spacing=5),spacing=17),
                           HStack(*(option(i) for i in range(offset,offset+3)),spacing=8),spacing=11)
                    .padding(14).frame(width=300).background(Color(p.card)).cornerRadius(16).border(Color(p.line)))
        info="Starting a new game replaces this match." if new else "Changing levels keeps the current board."
        return VStack(label("New game" if new else "Choose an opponent",23,"bold",p.ink,True),
                      label(info,13,"medium",p.dim).frame(width=294).multilineTextAlignment("center"),
                      Spacer(),group(0,"High School","Finch"),group(3,"College","Professor"),Spacer(),
                      self.action("Start game" if new else "Apply level",self.apply,primary=True),
                      self.action("Cancel",self.show),spacing=13).frame(width=300,maxHeight=infinity)

    def history(self):
        p=self.p
        n=self.history_page
        def jump(by):
            self.history_page+=by
            self.version+=1
        count=(len(self.game.history)//10)+1
        return VStack(label("Move history",23,"bold",p.ink,True),*self.log_rows(n*10,10),Spacer(),
                      HStack(self.action("Newer",lambda:jump(-1),89,n>0),
                             label(f"{n+1} of {count}",13,"bold",p.dim),
                             self.action("Older",lambda:jump(1),89,n+1<count),spacing=18),
                      self.action("Done",self.show,primary=True),spacing=14).frame(width=300,maxHeight=infinity)

    def help_page(self):
        p=self.p
        def note(s):
            return label(textwrap.fill(s,width=39),13,"medium",p.ink).frame(width=286,alignment="leading")
        return VStack(label("How to play",24,"bold",p.ink,True),
                      note("Build in one row or column. Connect to a tile and use words in the ENABLE list."),
                      note("Drag tiles or click a square and type. Space turns the arrow. Click a new tile to return it."),
                      self.bonuses(True),
                      note("Bonuses count only on newly placed tiles. Score every word you form. Use all seven tiles for 35 extra points."),
                      note("Swap or pass to skip a turn. End after four scoreless turns or when both the bag and one rack are empty."),
                      note("Unused letters reduce each score. Going out earns the points left on the other rack."),
                      note("This match saves automatically here."),
                      Spacer(),self.action("Done",self.show,primary=True),spacing=8).frame(width=300,maxHeight=infinity)

    def panel(self):
        p=self.p
        if self.page in ("rank","new"):
            return self.opponents()
        if self.page=='history':
            return self.history()
        if self.page=='help':
            return self.help_page()
        if self.page=='pass':
            return VStack(Spacer(),icon("pass",42,p.accent),label("Pass this turn?",24,"bold",p.ink,True),
                          label("Unplayed tiles will return to your rack.",14,"medium",p.dim),
                          self.action("Pass turn",self.pass_turn,primary=True),self.action("Cancel",self.show),
                          Spacer(),spacing=16).frame(width=300,maxHeight=infinity)
        return self.normal()

    def body(self):
        self.p=Palette()
        board=WidgetView(lambda:Table(self),lambda table:table.update()).frame(
            minWidth=410,minHeight=478,maxWidth=infinity,maxHeight=infinity)
        return (HStack(board,self.panel().id(self.page or "game"),spacing=24)
                .padding("horizontal",23).padding("vertical",18).background(Color(self.p.bg))
                .frame(maxWidth=infinity,maxHeight=infinity).onAppear(self.attach))


class MatchWindow(WindowGroup):
    """Keep a single writer for the active match when File > New Window is used."""
    def open(self,app,path=None):
        window=app.get_active_window()
        if window is None:
            return super().open(app,path)
        window.present()
        return window


class Letterpress(App):
    about="An offline word duel with six computer levels."

    def body(self):
        return MatchWindow(Play).defaultSize(890,675)


Letterpress.main()
