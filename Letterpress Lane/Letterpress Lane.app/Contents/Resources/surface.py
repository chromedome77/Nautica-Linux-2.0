"""A scalable game board and rack sharing one mouse and drag coordinate space."""
from math import pi, cos, sin
import cairo
from pacifickit import Gtk, Gdk, dark
from game import SCORES, SPECIAL, SIZE, CELLS, step

BONUSES = {
    '2L':('#A6D7F2','#1A5377'), '3L':('#3477A5','#FFFFFF'),
    '2W':('#F9B599','#87372E'), '3W':('#BC4D4F','#FFFFFF')
}


def rgb(c):
    return tuple(int(c[i:i+2],16)/255 for i in (1,3,5))


def color(cr,c,alpha=1):
    cr.set_source_rgba(*rgb(c),alpha)


def rectangle(cr,x,y,w,h,r):
    cr.new_sub_path()
    for dx,dy,a in ((w-r,r,-.5),(w-r,h-r,0),(r,h-r,.5),(r,r,1)):
        cr.arc(x+dx,y+dy,r,a*pi,(a+.5)*pi)
    cr.close_path()


def box(cr,x,y,w,h,r,fill,alpha=1):
    rectangle(cr,x,y,w,h,r)
    color(cr,fill,alpha)
    cr.fill()


def text(cr,label,x,y,size,fill,family="Inter"):
    cr.select_font_face(family,cairo.FONT_SLANT_NORMAL,cairo.FONT_WEIGHT_BOLD)
    cr.set_font_size(size)
    left,top,w,h,*_=cr.text_extents(str(label))
    cr.move_to(x-w/2-left,y-h/2-top)
    color(cr,fill)
    cr.show_text(str(label))


def tile(cr,x,y,s,letter,style):
    cr.save()
    cr.translate(x,y)
    cr.scale(s/60,s/60)
    top,base,edge,ink={
        "draft":("#FDE68A","#FFD050","#DDA529","#44311C"),
        "rival":("#E1F5FF","#AADBF9","#77A7C7","#143853"),
        "mine":("#BEF9E6","#86DBC5","#56B29A","#133D35"),
        "normal":("#FFF8E3","#F6D99C","#C59A60","#362E25"),
        "active":("#FFEF99","#FFD455","#D89B30","#403329")
    }[style]
    box(cr,1,3,59,58,8,"#112F28",.26)
    box(cr,0,0,60,59,8,edge)
    gradient=cairo.LinearGradient(0,0,0,54)
    gradient.add_color_stop_rgb(0,*rgb(top))
    gradient.add_color_stop_rgb(1,*rgb(base))
    rectangle(cr,.3,.3,59.4,55.6,8)
    cr.set_source(gradient)
    cr.fill()
    rectangle(cr,1.4,1.4,57.2,53,7)
    color(cr,"#FFFFFF",.56)
    cr.set_line_width(1.8)
    cr.stroke()
    text(cr,letter,27,26,33 if letter!='W' else 30,ink,"Inter Display")
    text(cr,SCORES[letter],50,45,12,ink)
    cr.restore()


def symbol(cr,w,h,kind,ink):
    cr.save()
    cr.scale(w/24,h/24)
    color(cr,ink)
    cr.set_line_width(2)
    cr.set_line_cap(cairo.LINE_CAP_ROUND)
    cr.set_line_join(cairo.LINE_JOIN_ROUND)
    def path(*points):
        cr.move_to(*points[0])
        for point in points[1:]:
            if len(point)==2:
                cr.line_to(*point)
            else:
                cr.curve_to(*point)
        cr.stroke()
    if kind=='shuffle':
        path((3,6),(10,6,13,18,18,18),(21,18))
        path((3,18),(6,18,8,15,9,14))
        path((14,9),(16,6),(21,6))
        for y in [6,18]:
            path((18,y-3),(21,y),(18,y+3))
    elif kind=='recall':
        path((3,9),(15,9),(23,9,23,20,15,20),(10,20))
        path((8,4),(3,9),(8,14))
    elif kind=='swap':
        path((3,8),(20,8),(16,4))
        path((21,16),(4,16),(8,20))
    elif kind=='pass':
        path((5,5),(14,12),(5,19),(5,5))
        path((18,5),(18,19))
    elif kind=='chevron':
        path((6,9),(12,15),(18,9))
    elif kind=='right':
        path((9,6),(15,12),(9,18))
    elif kind=='book':
        path((12,6),(8,3,5,4,2,5),(2,19),(6,18,9,18,12,20),
             (16,18,18,18,22,19),(22,5),(18,4,16,3,12,6),(12,20))
    elif kind=='bag':
        path((9,8),(6,2),(18,2),(15,8),(24,17,22,22,12,22),(2,22,0,17,9,8))
        path((7,8),(17,8))
    elif kind=='add':
        path((4,12),(20,12))
        path((12,4),(12,20))
    elif kind=='check':
        path((4,12),(10,18),(21,6))
    elif kind=='level':
        path((1,9),(12,4),(23,9),(12,14),(1,9))
        path((6,12),(6,17),(12,20),(18,17),(18,12))
        path((22,10),(22,16))
    elif kind=='dot':
        cr.arc(12,12,7,0,2*pi)
        cr.fill()
    cr.restore()


class Table(Gtk.DrawingArea):
    def __init__(self,view):
        super().__init__()
        self.view=view
        self.hover=self.start=self.held=self.mouse=None
        self.set_can_focus(True)
        self.add_events(Gdk.EventMask.BUTTON_PRESS_MASK|Gdk.EventMask.BUTTON_RELEASE_MASK|
                        Gdk.EventMask.POINTER_MOTION_MASK|Gdk.EventMask.LEAVE_NOTIFY_MASK)
        self.connect("draw",self.render)
        self.connect("motion-notify-event",self.motion)
        self.connect("button-press-event",self.press)
        self.connect("button-release-event",self.release)
        self.connect("leave-notify-event",self.leave)
        self.connect("realize",self.pointer)

    def pointer(self,*_):
        self.get_window().set_cursor(Gdk.Cursor.new_from_name(self.get_display(),"pointer"))

    def update(self):
        view=self.view
        game=view.game
        name="Word board and rack"
        if view.cursor is not None:
            r,c=divmod(view.cursor,SIZE)
            name+=f", row {r+1}, column {c+1}, "+("across" if view.direction==1 else "down")
        name+=", rack "+" ".join(letter for slot,letter in enumerate(game.racks[0])
                                   if slot not in game.pending.values())
        self.get_accessible().set_name(name)
        self.queue_draw()

    def geometry(self):
        w,h=self.get_allocated_width(),self.get_allocated_height()
        s=min(w,h/1.164)
        return (w-s)/2,(h-s*1.164)/2,s

    def identify(self,e):
        x,y,s=self.geometry()
        a,b=(e.x-x)/s,(e.y-y)/s
        if .016<=a<.984 and .016<=b<.984:
            return 'board',int((b-.016)*SIZE/.968)*SIZE+int((a-.016)*SIZE/.968)
        if 1.015<=b<=1.164 and .037<=a<.963:
            index=int((a-.037)*7/.926)
            if index<len(self.view.game.racks[0]):
                return 'rack',index
        return None

    def press(self,_,e):
        if e.type!=Gdk.EventType.BUTTON_PRESS or not self.view.interactive:
            return True
        self.grab_focus()
        target=self.identify(e)
        if e.button==3:
            self.view.remove(target[1] if target and target[0]=='board' else None)
        elif e.button==1:
            self.held=target
            self.start=(e.x,e.y)
        return True

    def motion(self,_,e):
        target=self.identify(e)
        if self.held and (self.mouse or abs(self.start[0]-e.x)+abs(self.start[1]-e.y)>6):
            self.mouse=(e.x,e.y)
            self.queue_draw()
        if target!=self.hover:
            self.hover=target
            self.queue_draw()
        return True

    def leave(self,*_):
        self.hover=None
        self.queue_draw()
        return False

    def release(self,_,e):
        held=self.held
        self.held=self.mouse=None
        if held and e.button==1 and self.view.interactive:
            target=self.identify(e)
            if target==held:
                self.view.pick(*target)
            elif target:
                self.view.drop(held,target)
        self.queue_draw()
        return True

    def render(self,_,cr):
        view=self.view
        g=view.game
        x0,y0,s=self.geometry()
        if s<40:
            return False
        cr.translate(x0,y0)
        cr.scale(s/520,s/520)
        x0b=.016*520
        dx=520*.968/SIZE
        shadow="#0E3935"
        box(cr,0,1,520,519,16,shadow)
        box(cr,1,0,518,517,15,"#40756C" if not dark() else "#326056")
        box(cr,4,4,512,512,13,"#244F49" if dark() else "#8FACA2")
        for i,letter in enumerate(g.board):
            r,c=divmod(i,SIZE)
            x,y=x0b+dx*c,x0b+dx*r
            b=SPECIAL[i]
            if b:
                base,ink=BONUSES[b]
            else:
                base="#426961" if dark() else "#DCE9DE"
            box(cr,x+.7,y+.7,dx-1.4,dx-1.4,4.3,base)
            if letter or i in g.pending:
                style="draft" if not letter else ("rival" if g.last_side else "mine") if i in g.last else "normal"
                tile(cr,x+.6,y+.75,dx-1.2,letter or g.racks[0][g.pending[i]],style)
            else:
                if b:
                    text(cr,b,x+dx/2,y+dx/2,12,ink)
                if view.cursor==i and view.interactive and not view.swapping:
                    box(cr,x+1,y+1,dx-2,dx-2,5,"#106A5B")
                    cr.save()
                    cr.translate(x+dx/2,y+dx/2)
                    if view.direction==SIZE:
                        cr.rotate(pi/2)
                    cr.translate(-10,-10)
                    symbol(cr,20,20,"right","#FFFFFF")
                    cr.restore()
                elif self.hover==('board',i) and view.interactive:
                    box(cr,x+1,y+1,dx-2,dx-2,5,"#FFFFFF",.37)
        # A ledge under the rack, separate from the grid.
        box(cr,0,535,520,70,13,"#0D3935")
        box(cr,0,532,520,69,13,"#22594F")
        box(cr,6,537,508,58,9,"#153F39")
        for slot,letter in enumerate(g.racks[0]):
            x=.037*520+(slot+.5)*.926*520/7-30
            picked=slot in view.exchange or view.selected==slot
            y=529 if picked else 535
            if slot in g.pending.values():
                text(cr,letter,x+30,565,24,"#567870")
            else:
                if self.hover==("rack",slot) and view.interactive:
                    y-=2
                tile(cr,x,y,60,letter,"active" if picked else "normal")
        if self.mouse and self.held:
            kind,j=self.held
            slot=j if kind=="rack" else g.pending.get(j)
            if slot is not None and slot<len(g.racks[0]) and not view.swapping:
                tile(cr,(self.mouse[0]-x0)*520/s-28,(self.mouse[1]-y0)*520/s-32,
                     56,g.racks[0][slot],"active")
        return False
