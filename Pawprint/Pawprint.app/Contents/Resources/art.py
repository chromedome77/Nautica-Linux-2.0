"""Resolution-independent game pieces and board graphics for Pawprint."""
from math import pi
from functools import lru_cache
import cairo

INK = "#412a36"
@lru_cache(None)
def rgb(color):
    return tuple(int(color[i:i+2],16)/255 for i in (1,3,5))


def paint(cr, color, alpha=1):
    cr.set_source_rgba(*rgb(color), alpha)


def round_rect(cr, x,y,w,h,r):
    cr.new_sub_path()
    for dx,dy,a in ((w-r,r,-.5), (w-r,h-r,0), (r,h-r,.5), (r,r,1)):
        cr.arc(x+dx,y+dy,r,a*pi,(a+.5)*pi)
    cr.close_path()


def dot(cr, x, y, rx, ry=None, tilt=0):
    cr.save()
    cr.translate(x,y)
    cr.rotate(tilt)
    cr.scale(rx, ry or rx)
    cr.new_sub_path()
    cr.arc(0,0,1,0,pi*2)
    cr.fill()
    cr.restore()


def line(cr, *pts):
    cr.move_to(*pts[0])
    for pt in pts[1:]:
        cr.line_to(*pt)
    cr.stroke()


def draw_path(cr, *points):
    cr.move_to(*points[0])
    for p in points[1:]:
        if len(p)==2:
            cr.line_to(*p)
        else:
            cr.curve_to(*p)


def burst(cr, x, y, radius, width, count):
    cr.save()
    cr.translate(x,y)
    for _ in range(count):
        dot(cr,0,-radius*.48,width,radius*.52)
        cr.rotate(2*pi/count)
    cr.restore()


def stamp(cr, x, y, size, symbol, color):
    cr.save()
    cr.translate(x-size/2, y-size/2)
    cr.scale(size/24,size/24)
    cr.set_line_cap(cairo.LINE_CAP_ROUND)
    cr.set_line_join(cairo.LINE_JOIN_ROUND)
    cr.set_line_width(2)
    paint(cr, color)
    if symbol == "heart":
        draw_path(cr, (12,21.7),(9,19.4,1.2,13.6,1.2,8.2),(1.2,1.1,9,0,12,5.9),
                  (15,0,22.8,1.1,22.8,8.2),(22.8,13.6,15,19.4,12,21.7))
        cr.fill()
    elif symbol == "palette":
        draw_path(cr,(11,2),(5,2,2,7,2,12),(2,18,7,22,12,22),
                  (19,22,11,15,17,15),(25,15,23,2,11,2))
        cr.close_path()
        cr.stroke()
        for a,b,c in [(6.5,12,"#F7646A"),(10,7,"#FFAB24"),(16,8,"#29B995")]:
            paint(cr,c)
            dot(cr,a,b,2.1)
    elif symbol == "visitor":
        for side in (-1,1):
            line(cr,(12+side*4,9),(12+side*6,4))
            dot(cr,12+side*6,4,2)
        cr.new_sub_path()
        cr.arc(12,13.5,9,0,pi*2)
        for x0 in (8.5,15.5):
            cr.new_sub_path()
            cr.arc(x0,13,1.7,0,pi*2)
        cr.set_fill_rule(cairo.FILL_RULE_EVEN_ODD)
        cr.fill()
    elif symbol == "burst":
        burst(cr,12,12,11,2.05,10)
    elif symbol == "gem":
        round_rect(cr,4,4,16,16,4)
        cr.fill()
    elif symbol == "paw":
        for a,b,rot in [(4.1,10,-.45),(9,5.5,-.18),(15.5,5.5,.2),(20.2,10,.46)]:
            dot(cr,a,b,2.5,3.45,rot)
        draw_path(cr,(4.9,19.2),(4.7,16,9,10.1,12,10.1),(15,10.1,19.5,16,19.1,19.2),
                  (18.5,23.4,14,21.4,12,21.4),(10,21.4,5.3,23.4,4.9,19.2))
        cr.fill()
    elif symbol == "pause":
        for a in (5.5,14):
            round_rect(cr,a,4,4.5,16,1.8)
            cr.fill()
    elif symbol == 'time':
        cr.arc(12,12,9.3,0,2*pi)
        cr.stroke()
        line(cr,(12,6.5),(12,12),(16,14.6))
    elif symbol == 'calendar':
        round_rect(cr,3,4.7,18,16.6,3)
        cr.stroke()
        line(cr,(3,10),(21,10))
        for a in (8,16):
            line(cr,(a,2.5),(a,7))
        for a in (8,12,16):
            dot(cr,a,15.5,1.2)
    elif symbol == 'levels':
        for a in (3,13.8):
            for b in (3,13.8):
                round_rect(cr,a,b,7.2,7.2,2)
                cr.stroke()
    elif symbol == 'undo':
        draw_path(cr,(3,9),(13,9),(23,9,24,20,14,20),(10,20))
        cr.stroke()
        line(cr,(8.5,3.5),(3,9),(8.5,14.5))
    elif symbol == 'restart':
        cr.arc(12,13,8.6,-pi*.46,pi*1.02)
        cr.stroke()
        line(cr,(16.3,1.7),(11,4.5),(15.3,8.8))
    elif symbol == 'hint':
        draw_path(cr,(9.2,16.6),(9.2,13.2,5.5,13,5.5,8.5),(5.5,.3,18.5,.3,18.5,8.5),
                  (18.5,13,14.8,13.2,14.8,16.6),(9.2,16.6))
        cr.close_path()
        cr.stroke()
        line(cr,(10,20),(14,20))
        line(cr,(11.3,22.4),(12.7,22.4))
        for a,b in [(1.6,8),(22.4,8),(3.1,2),(20.9,2)]:
            dot(cr,a,b,1.1)
    elif symbol in ('click','double'):
        round_rect(cr,5,1.8,14,20.4,6.9)
        cr.stroke()
        line(cr,(5,10.3),(19,10.3))
        line(cr,(12,2),(12,10.2))
        draw_path(cr,(5.6,10),(5.6,5,7,2,12,2),(12,10))
        cr.fill()
        if symbol=='double':
            line(cr,(1,3),(2.5,4.7))
            line(cr,(19,1),(17.8,2.2))
    elif symbol == 'gear':
        for i in range(8):
            cr.save()
            cr.translate(12,12)
            cr.rotate(i*pi/4)
            round_rect(cr,-2.15,-11,4.3,4,1.2)
            cr.fill()
            cr.restore()
        cr.arc(12,12,8.15,0,pi*2)
        cr.stroke()
        cr.arc(12,12,3.1,0,pi*2)
        cr.stroke()
    elif symbol == 'check':
        line(cr,(4,13),(9,18),(20,6))
    elif symbol == 'cross':
        line(cr,(5,5),(19,19))
        line(cr,(19,5),(5,19))
    elif symbol == 'rows':
        for a in (3,10,17):
            for b in (3,10,17):
                paint(cr,color,1 if a==10 or b==10 else .26)
                round_rect(cr,a,b,5,5,1.2)
                cr.fill()
    elif symbol == 'colors':
        for a,b,tint in [(2,2,"#FFAE6B"),(12.8,2,"#AA8CE6"),(2,12.8,"#68C5AD"),(12.8,12.8,"#F2829B")]:
            paint(cr,tint)
            round_rect(cr,a,b,9.2,9.2,2.6)
            cr.fill()
    elif symbol == 'apart':
        for a,b in [(2.1,2.1),(13.6,13.6)]:
            round_rect(cr,a,b,8.4,8.4,2.4)
            cr.stroke()
        line(cr,(3,21),(21,3))
    cr.restore()


def kitten(cr, x, y, size, kind):
    """Draw a tabby in one of four coats."""
    coat, stripe = (("#FFB454","#EB762E"),("#535269","#35334B"),
                    ("#FFFBF1","#DDAB88"),("#A9B3C6","#667695"))[kind%4]
    white = "#FFF9E9"
    cr.save()
    cr.translate(x-size/2,y-size/2)
    cr.scale(size/100,size/100)
    cr.set_line_join(cairo.LINE_JOIN_ROUND)
    cr.set_line_cap(cairo.LINE_CAP_ROUND)
    draw_path(cr,(10,45),(8,30,9,11,14,9),(18,7,29,14,37,22),(45,20,55,20,63,22),
              (71,14,82,7,86,9),(91,11,92,30,90,45),(96,54,97,65,92,74),
              (85,87,70,91,50,91),(30,91,15,87,8,74),(3,65,4,54,10,45))
    cr.close_path()
    shape = cr.copy_path()
    cr.save()
    cr.translate(0,3.6)
    cr.new_path()
    cr.append_path(shape)
    paint(cr,INK,.16)
    cr.set_line_width(9)
    cr.stroke()
    cr.restore()
    cr.append_path(shape)
    paint(cr,"#FFFDFB")
    cr.set_line_width(9)
    cr.stroke_preserve()
    paint(cr,coat)
    cr.fill_preserve()
    cr.save()
    cr.clip()
    paint(cr,stripe)
    if kind%4 == 2:
        dot(cr,18,25,21,26)
        paint(cr,"#615163")
        dot(cr,82,25,23,25)
    else:
        for p,h in [(39,32),(50,36),(61,32)]:
            draw_path(cr,(p-4,20),(p-4,h+5,p+4,h+5,p+4,20))
            cr.fill()
        for p,sgn in ((7,1),(93,-1)):
            for yy in (53,65):
                dot(cr,p,yy,9,3,.14*sgn)
    paint(cr,white)
    draw_path(cr,(9,79),(25,74,35,66,42,54),(46,45,54,45,58,54),(65,66,75,74,91,79),
              (83,100),(14,100))
    cr.fill()
    cr.restore()
    for side in (0,1):
        cr.save()
        if side:
            cr.translate(100,0)
            cr.scale(-1,1)
        paint(cr,"#FF9497")
        draw_path(cr,(16,37),(15,29,16,20,18,18),(21,18,26,22,30,26),(25,28,21,32,16,37))
        cr.fill()
        paint(cr,"#FF8795",.9)
        dot(cr,24,64,7.3,3.9,-.02)
        paint(cr,INK)
        if kind%4 == 2:
            cr.set_line_width(4.3)
            draw_path(cr,(24,54),(26,48,34,48,36,54))
            cr.stroke()
        else:
            dot(cr,30,53,4.9,6.1)
            paint(cr,"#FFFFFF")
            dot(cr,28.5,51,1.6)
        cr.restore()
    paint(cr,INK)
    cr.append_path(shape)
    cr.set_line_width(4.3)
    cr.stroke()
    cr.set_line_width(3.2)
    draw_path(cr,(40,64),(42,69,49,68,50,62),(51,68,58,69,60,64))
    cr.stroke()
    draw_path(cr,(45.5,58.5),(45.5,56,54.5,56,54.5,58.5),(54.5,60,52,63,50,63),(48,63,45.5,60,45.5,58.5))
    cr.fill()
    cr.restore()
