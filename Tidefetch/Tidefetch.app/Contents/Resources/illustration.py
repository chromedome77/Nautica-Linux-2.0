"""Artwork for the Pacific window, drawn at the display's native resolution."""
import math
import random

import cairo

from identity import ARCH, SWATCHES, blend, rgb


def ink(cr, color, opacity=1):
    cr.set_source_rgba(*(c / 255 for c in rgb(color)), opacity)


def round_rect(cr, x, y, w, h, radius):
    r = radius
    cr.new_sub_path()
    for i, (a, b) in enumerate(((x+w-r, y+r), (x+w-r, y+h-r), (x+r, y+h-r), (x+r, y+r))):
        cr.arc(a, b, r, (i-1)*math.pi/2, i*math.pi/2)
    cr.close_path()


def sparkle(cr, x, y, size):
    for dx, dy in ((0, -1.2), (.23, -.22), (1, 0), (.23, .22), (0, 1.2),
                   (-.23, .22), (-1, 0), (-.23, -.22)):
        cr.line_to(x+dx*size, y+dy*size)
    cr.close_path()
    cr.fill()


def sky(cr, top, base):
    glow = cairo.RadialGradient(170, 171, 4, 170, 171, 171)
    glow.add_color_stop_rgba(0, *[c/255 for c in rgb(top)], .08)
    glow.add_color_stop_rgba(1, *[c/255 for c in rgb(base)], 0)
    cr.set_source(glow)
    cr.paint()

    # A cut-out crescent and a sparse field of stars framing the peak.
    ink(cr, top, .94)
    cr.move_to(266, 35)
    cr.curve_to(243, 36, 244, 70, 267, 68)
    cr.curve_to(274, 67, 279, 63, 281, 56)
    cr.curve_to(265, 64, 254, 46, 266, 35)
    cr.fill()
    for x, y, radius in ((61, 64, 6), (104, 35, 3), (212, 75, 3.5),
                         (295, 142, 6), (45, 186, 3), (79, 132, 3.8), (302, 91, 2)):
        ink(cr, top if y < 100 else blend(top, base, .34), .95)
        sparkle(cr, x, y, radius)
    rng = random.Random(23)
    for _ in range(72):
        x, y = rng.randrange(17, 323), rng.randrange(13, 227)
        if abs(x-170) < y*.65 + 6 or (x-262)**2+(y-52)**2 < 620:
            continue
        ink(cr, top if rng.random() < .5 else base, rng.uniform(.28, .86))
        cr.arc(x, y, rng.uniform(.55, 1.4), 0, math.tau)
        cr.fill()


def water(cr, top, base):
    """Broken reflections. The longest strokes sit near the horizon."""
    rng = random.Random(7)
    for i in range(18):
        t = i/18
        extent = (1-t*.85)*160
        y = 279 + i*3.5
        for _ in range(13):
            x = rng.uniform(-extent, extent)
            length = rng.uniform(2, 33)*(1-.55*t)
            color = blend(base, top, rng.random()*.48+t*.45)
            ink(cr, color, (.9-abs(x)/extent*.55) * (1-t)**.8 * rng.uniform(.4, .98))
            cr.rectangle(170 + x - length/2, y, length, rng.choice([1., 1.5, 2.]))
            cr.fill()
    for x, y, r in ((119, 288, 3), (180, 308, 4), (233, 281, 2)):
        ink(cr, top, .92)
        sparkle(cr, x, y, r)


def landscape(cr, width, height, colors, dark):
    cr.save()
    cr.translate((width-340)/2, (height-410)/2)
    top, base = colors[3:5]
    sky(cr, top, base)
    cr.select_font_face("JetBrains Mono", cairo.FONT_SLANT_NORMAL, cairo.FONT_WEIGHT_BOLD)
    cr.set_font_size(14)
    step = cr.text_extents("s").x_advance
    for i, line in enumerate(ARCH):
        fraction = i/(len(ARCH)-1)
        color = blend(top, base, fraction ** 1.25)
        ink(cr, color)
        cr.move_to(170 - 19*step, 33 + 13.2*i)
        cr.show_text(line)
    water(cr, top, base)
    for i, color in enumerate(SWATCHES):
        ink(cr, color)
        round_rect(cr, 44 + (i % 8)*32, 367 + (i // 8)*21, 28, 17, 3)
        cr.fill_preserve()
        ink(cr, "#ffffff" if dark else "#152846", .11)
        cr.set_line_width(1)
        cr.stroke()
    cr.restore()


def meter(cr, width, height, fraction, color, dark):
    step = width / 20
    for i in range(20):
        round_rect(cr, i*step, (height-12)/2, step-2, 12, 1.25)
    ink(cr, "#344052" if dark else "#d8e0eb")
    cr.fill_preserve()
    cr.clip()
    ink(cr, color)
    cr.rectangle(0, 0, width * fraction, height)
    cr.fill()


def glyph(cr, width, height, name, color):
    """Small 18-point outline symbols for hardware and software."""
    cr.translate((width-18)/2, (height-18)/2)
    cr.set_line_cap(cairo.LINE_CAP_ROUND)
    cr.set_line_join(cairo.LINE_JOIN_ROUND)
    cr.set_line_width(1.45)
    ink(cr, color)

    def line(*points):
        cr.new_sub_path()
        for x, y in zip(points[::2], points[1::2]):
            cr.line_to(x, y)
        cr.stroke()

    def box(x, y, w, h, r=1.5):
        round_rect(cr, x, y, w, h, r)
        cr.stroke()

    def circle(x, y, r):
        cr.arc(x, y, r, 0, math.tau)
        cr.stroke()

    key = name.split()[0]
    if key == "OS":
        line(1.5, 16, 9, 1.5, 16.5, 16, 11, 13.5)
        line(1.5, 16, 7, 13.5)
        cr.arc(9, 13.5, 2, math.pi, math.tau)
        cr.stroke()
    elif key == "Kernel":
        line(1.5, 5, 9, 1.5, 16.5, 5, 9, 8.5, 1.5, 5)
        for y in (8.6, 12.2):
            line(1.5, y, 9, y+3.5, 16.5, y)
    elif key == "Uptime":
        circle(9, 9, 7)
        line(9, 5, 9, 9, 12, 11)
    elif key == "Packages":
        line(2.5, 5.5, 9, 1.75, 15.5, 5.5, 15.5, 12.5, 9, 16.25, 2.5, 12.5, 2.5, 5.5, 9, 9, 15.5, 5.5)
        line(9, 9, 9, 16)
        line(6, 3.75, 12.5, 7.25)
    elif key == "Shell":
        box(1.5, 3, 15, 12)
        line(4.5, 6.5, 7, 9, 4.5, 11.5)
        line(9, 11.5, 12.5, 11.5)
    elif key == "Desktop":
        box(1.5, 2.5, 15, 13)
        line(1.5, 6, 16.5, 6)
        line(6.5, 6, 6.5, 15)
    elif key == "Display":
        box(1.5, 2.5, 15, 10)
        line(6, 15.5, 12, 15.5)
        line(9, 12.5, 9, 15.5)
    elif key == "Board":
        box(2, 2, 14, 14)
        box(5, 5, 4.5, 4.5, .5)
        line(12.5, 5, 12.5, 9.5)
        line(5, 12.5, 13, 12.5)
    elif key == "CPU":
        box(4, 4, 10, 10)
        box(7, 7, 4, 4, .5)
        for p in (6, 9, 12):
            for a, b in ((1.5, 4), (14, 16.5)):
                line(p, a, p, b)
                line(a, p, b, p)
    elif key == "GPU":
        box(2, 4, 14.5, 9)
        line(5, 13, 5, 15.5, 11, 15.5, 11, 13)
        circle(11.5, 8.5, 2.3)
        line(5, 7, 5, 10)
    elif key == "Memory":
        box(1.5, 4.5, 15, 8)
        for x in (5, 9, 13):
            line(x, 7.5, x, 9.5)
        for x in (4.5, 7.5, 10.5, 13.5):
            line(x, 12.5, x, 14.5)
    elif key == "Disk":
        box(1.5, 9, 15, 6)
        line(1.5, 10, 4, 3.5, 14, 3.5, 16.5, 10)
        line(12, 12, 13.5, 12)
