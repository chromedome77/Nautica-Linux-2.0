"""Cairo pieces, shared by the board and the theme selector."""
import cairo
from math import sin, pi
from art import paint, rgb, dot, draw_path, line, kitten, round_rect, burst


def shaded(cr, gradient, stops):
    for offset, color in stops:
        gradient.add_color_stop_rgb(offset,*rgb(color))
    cr.set_source(gradient)


def visitor(cr,kind):
    """A little pilot, with different antennae and expressions."""
    outline = "#121E45"
    skin, shade = (("#BEFA48","#77CD32"),("#6DF4EA","#19BBCA"),
                   ("#FFA5ED","#D65AC3"),("#C4A6FF","#8067F4"))[kind%4]
    for side in (-1,1):
        tip = 50+side*(21 if kind%2==0 else 32)
        for col, weight in ((outline,10),(skin,4)):
            paint(cr,col)
            cr.set_line_width(weight)
            line(cr,(50+side*16,34),(tip,14))
        paint(cr,outline)
        dot(cr,tip,13,9.5)
        paint(cr,skin)
        dot(cr,tip,13,6)
        paint(cr,"#FFFFFF")
        dot(cr,tip-2,11,2.2)
    draw_path(cr,(6,63),(5,44,19,24,50,24),(81,24,95,44,94,63),
              (93,84,75,94,50,94),(25,94,7,84,6,63))
    cr.close_path()
    shaded(cr,cairo.LinearGradient(0,24,0,94),[(0,"#FFFFC9"),(.15,skin),(.72,skin),(1,shade)])
    cr.fill_preserve()
    paint(cr,outline)
    cr.set_line_width(5)
    cr.stroke()
    for side in (-1,1):
        x = 50+side*20
        paint(cr,"#FF806E",.86)
        dot(cr,x+6*side,72,8.8,4.6)
        paint(cr,outline)
        if kind==2:
            cr.set_line_width(4.8)
            draw_path(cr,(x-7,59),(x-5,51,x+5,51,x+7,59))
            cr.stroke()
        else:
            dot(cr,x,56,9.5,12.4,side*.17)
            paint(cr,"#FFFFFF")
            dot(cr,x-2.4,51,3.5)
            dot(cr,x+3,60,1.5)
    paint(cr,outline)
    if kind%2:
        cr.set_line_width(4)
        draw_path(cr,(43,69),(46,76,54,76,57,69))
        cr.stroke()
    else:
        draw_path(cr,(39,68),(40,86,60,86,61,68),(56,69,44,69,39,68))
        cr.fill()
        paint(cr,"#FF8196")
        dot(cr,50,77,5.5,2.5)


def star(cr,kind):
    """Two layers of printed petals and a contrasting disk."""
    ink = ("#103F43","#BE3618","#242033","#034B57")[kind]
    cr.translate(50,50)
    cr.rotate(kind*.31)
    paint(cr,"#FFF5D9")
    burst(cr,0,0,46,11,12)
    paint(cr,ink)
    burst(cr,0,0,42,8,12)
    paint(cr,"#FFF5D9")
    dot(cr,0,0,14)
    paint(cr,"#DE4B22" if kind!=1 else "#272536")
    dot(cr,0,0,8.8)


def solid(cr,kind):
    """Glossy solids with contact shadows and a highlight from the upper left."""
    paint(cr,"#25234D",.12)
    dot(cr,53,90,34,6)
    if kind==0:
        cr.translate(50,50)
        cr.rotate(.20)
        draw_path(cr,(-38,-23),(-17,-41),(37,-33),(17,-17))
        paint(cr,"#7198FF")
        cr.fill()
        draw_path(cr,(18,-18),(37,-33),(37,24),(17,39))
        paint(cr,"#1230B8")
        cr.fill()
        round_rect(cr,-39,-24,59,63,9)
        shaded(cr,cairo.LinearGradient(-36,-25,18,36),
               [(0,"#A6C6FF"),(.18,"#406BFF"),(.63,"#154CFF"),(1,"#1B29AA")])
        cr.fill()
        paint(cr,"#DAE4FF",.75)
        cr.set_line_width(2)
        line(cr,(-31,-22),(11,-22))
    elif kind==1:
        shaded(cr,cairo.RadialGradient(32,24,2,48,45,50),
               [(0,"#FFCAC3"),(.24,"#FF7277"),(.68,"#EB3247"),(.94,"#B01738"),(1,"#EC4461")])
        dot(cr,50,49,42)
        paint(cr,"#FFFFFF",.59)
        dot(cr,31,26,8,3.6,-.68)
    elif kind==2:
        draw_path(cr,(7,77),(45,11),(48,6,52,6,55,11),(93,77),(100,98,0,98,7,77))
        shaded(cr,cairo.LinearGradient(7,76,91,77),
               [(0,"#04A0A3"),(.32,"#88FFF2"),(.53,"#16DEBC"),(1,"#006779")])
        cr.fill()
        paint(cr,"#17423F",.3)
        dot(cr,50,82,35,6)
    else:
        cr.translate(50,50)
        cr.rotate(.42)
        cr.scale(.86,1)
        for offset,width,first,last in ((1,29,"#E89C00","#AE5908"),(-1,26,"#FFF99A","#ED8A00"),
                                         (-2,20,"#FFFDA9","#FFB200"),(-2,12,"#FFFFBD","#FFCB00")):
            cr.arc(offset,offset,31,0,pi*2)
            cr.set_line_width(width)
            shaded(cr,cairo.LinearGradient(-24,-35,17,41),[(0,first),(.48,"#FFD626"),(1,last)])
            cr.stroke()


def piece(cr, x, y, size, theme, kind=0):
    if theme.symbol=="paw":
        kitten(cr,x,y,size,kind)
        return
    cr.save()
    cr.translate(x-size/2,y-size/2)
    cr.scale(size/100,size/100)
    cr.set_line_cap(cairo.LINE_CAP_ROUND)
    cr.set_line_join(cairo.LINE_JOIN_ROUND)
    {"visitor":visitor, "burst":star, "gem":solid}[theme.symbol](cr,kind)
    cr.restore()


def sky(cr, i, x, y, step):
    """Sparse glints, kept away from the center where marks and pieces sit."""
    if i%4 in (0,1):
        return
    cr.save()
    cr.translate(x+step*(.77 if i%3 else .21),y+step*(.23 if i%5 else .77))
    cr.scale(step,step)
    paint(cr,"#FFFFFF",.52)
    if i%4 == 2:
        draw_path(cr,(0,-.072),(.01,-.01,.01,-.01,.056,0),(.01,.01,.01,.01,0,.072),
                  (-.01,.01,-.01,.01,-.056,0),(-.01,-.01,-.01,-.01,0,-.072))
        cr.fill()
    else:
        dot(cr,0,0,.021)
        dot(cr,-.094,-.068,.012)
    cr.restore()


def draw_board(cr, game, size, theme, palette, auto, labels, hover, focused, flash, progress, preview):
    n = game.n
    width = size - 6
    step = width/n
    cr.save()
    cr.translate(3,2)
    cr.set_line_cap(cairo.LINE_CAP_ROUND)
    cr.set_line_join(cairo.LINE_JOIN_ROUND)
    stroke = palette.stroke
    abstract, shapes = theme.symbol=="burst", theme.symbol=="gem"
    edge = palette.bg if shapes else "#FFF5D9" if abstract else stroke
    radius = theme.corner
    round_rect(cr,0,3,width,width,radius)
    paint(cr,stroke,.24)
    cr.fill()
    round_rect(cr,0,0,width,width,radius)
    cr.save()
    cr.clip()
    paint(cr,stroke)
    cr.paint()
    colors = palette.regions
    for i, (r,c,t) in enumerate(game.groups):
        x,y = c*step, r*step
        paint(cr, colors[t])
        cr.rectangle(x-.4,y-.4,step+1,step+1)
        cr.fill()
        if theme.symbol=="visitor" and not labels:
            sky(cr,i,x,y,step)
        if i == hover:
            paint(cr,"#ffffff",.27)
            cr.rectangle(x,y,step,step)
            cr.fill()
    for border in (False,True):
        for i, (r,c,t) in enumerate(game.groups):
            x,y = c*step,r*step
            if r and (t != game.tiles[i-n]) == border:
                cr.move_to(x,y)
                cr.line_to(x+step,y)
            if c and (t != game.tiles[i-1]) == border:
                cr.move_to(x,y)
                cr.line_to(x,y+step)
        cr.set_line_width((4.5 if shapes else 3.1) if border else 1.3)
        paint(cr,edge if border else stroke,1 if border else .25 if shapes or abstract else .42)
        cr.stroke()
    blocked = game.blocked() if auto else set()
    for i, (r,c,t) in enumerate(game.groups):
        x,y = (c+.5)*step,(r+.5)*step
        if i in game.cats:
            pop = 1 + .17*sin(pi*progress) if i == flash else 1
            piece(cr,x,y,step*.78*pop,theme,(r+3)%4)
        elif i in game.errors or i in preview or i in blocked:
            error = i in game.errors
            faded = i not in preview and not error
            a = step*(.105 if faded else .144)
            if error:
                paint(cr, "#fff8f4",.7)
                dot(cr,x,y,step*.245)
            paint(cr,"#b1294f" if error else stroke,.32 if faded else .85)
            cr.set_line_width(step*(.052 if faded else .066))
            line(cr,(x-a,y-a),(x+a,y+a))
            line(cr,(x+a,y-a),(x-a,y+a))
        if labels and i not in game.cats:
            paint(cr,stroke,.88)
            cr.select_font_face("Inter",cairo.FONT_SLANT_NORMAL,cairo.FONT_WEIGHT_BOLD)
            cr.set_font_size(max(10,step*.21))
            cr.move_to(x-step*.39,y-step*.21)
            cr.show_text(chr(65+t))
        if i == focused:
            round_rect(cr,x-step/2+4,y-step/2+4,step-8,step-8,8)
            paint(cr,stroke)
            cr.set_line_width(2.5)
            cr.stroke()
    cr.restore()
    round_rect(cr,0,0,width,width,radius)
    cr.set_line_width(2 if shapes or abstract else 3.7)
    paint(cr,stroke,.26 if shapes or abstract else 1)
    cr.stroke()
    cr.restore()
