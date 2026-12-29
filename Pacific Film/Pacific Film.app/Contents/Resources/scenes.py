"""The instructions of every scene, cached: places, keys, pauses, captions. Places are for 1920×1080 and a fresh desktop.

A click with a label is one the viewer can do themselves in the player.
"""
FINDER, APPS, TERMINAL, PICTURES, CALCULATOR, DOWNLOADS, TRASH = ((x,1032) for x in (771,831,891,951,1011,1089,1149))
ORDER = ["dock","finder","spotlight","settings","corners","launcher","icons","writing","terminal","browser"]


def scene(title, **settings):
    def add(f): f.title, f.settings = title, settings; return f
    return add


@scene("The Dock")
def dock(a):
    """Icons grow under the pointer, windows fold into it, and Downloads opens in place."""
    a.say("Icons swell under the pointer and settle back")
    a.move(*FINDER); a.move(*TRASH,1.1); a.move(*FINDER,1.0)
    a.click(*CALCULATOR,"Open Calculator",.8)
    a.say("It works from the keyboard, too"); a.move(1250,760)
    a.type("12*",.15); a.type("144",.2); a.key("Return",.7)
    a.say("Minimize a window, and it waits in the Dock")
    a.click(826,338,"Minimize the window",.9,40)
    a.click(*CALCULATOR,"Bring it back",.9)
    a.key("ctrl+w",.4)
    a.say("Downloads opens right where it is")
    a.click(*DOWNLOADS,"Open Downloads",1.3)
    a.key("Escape",.3)


@scene("Finder")
def finder(a):
    """Four views of the same folder, and Quick Look with the space bar."""
    a.click(*FINDER,"Open Finder",.8)
    a.say("Double-click a folder to go in")
    a.click(1191,327,"Open Pictures",.9,90,count=2)
    a.say("The same files as icons, list, columns and gallery")
    a.click(963,250,"List",.8,40); a.click(1003,250,"Columns",.8,40); a.click(1044,250,"Gallery",1.0,40); a.click(922,250,"Icons",.6,40)
    a.say("Space opens Quick Look")
    a.click(715,327,"Choose a picture",.4,90); a.key("space",1.3); a.key("Right",.9); a.key("Right",.9); a.key("space",.4)
    a.key("ctrl+w",.4)


@scene("Spotlight")
def spotlight(a):
    """One field finds documents, apps and single settings pages."""
    a.say("Search opens from anywhere with ⌘Space")
    a.click(1719,15,"Open Spotlight",.5,44)
    a.type("coast walk",.7); a.key("Return",1.0)
    a.say("It found a document. Next, one page of System Settings")
    a.key("ctrl+space",.4); a.type("wallpaper",.7); a.key("Return",.9)
    a.say("A new wallpaper is one click")
    a.click(1072,656,"Choose the nebula",1.3,120); a.click(1270,517,"Back to the coast",.8,120)
    for _ in range(2): a.key("ctrl+w",.25)


@scene("System Settings")
def settings(a):
    """Light or dark, accent color, Dock size. Everything changes at once."""
    a.key("ctrl+space",.35); a.type("appearance",.35); a.key("Return",.8)
    a.say("Light and dark switch the whole desktop")
    a.click(1083,302,"Light",1.1,120); a.click(1260,302,"Dark",.7,120)
    a.say("Accent colors reach every control")
    for x in (1157,1214,1243,1300): a.click(x,425,rest=.35)
    a.click(1128,425,"Back to blue",.4,36)
    a.say("The Dock follows its slider live")
    a.click(619,639,"Desktop & Dock",.6,60)
    a.slide(298,1189,1325,1135,1189)
    a.key("ctrl+w",.4)


@scene("Hot Corners",corner_top_right="notifications",corner_top_left="launcher")
def corners(a):
    """Push the pointer into a corner of the screen."""
    a.say("A few windows are open")
    a.corner(0,1079,"Lower left: all windows")
    a.say("Every window, side by side. Click one to go there")
    a.move(560,420); a.rest(.4); a.move(1350,420); a.rest(.4)
    a.click(560,420,"Choose a window",.9,130)
    a.corner(1919,1079,"Lower right: the desktop")
    a.say("Everything steps aside, and comes back")
    a.move(1500,800); a.corner(1919,1079,"Once more: windows back",.9)
    a.corner(1919,0,"Upper right: Notification Center",1.2)
    a.move(1500,300); a.key("Escape",.4)
    a.say("Each corner is set in System Settings")
    a.corner(0,0,"Upper left: Applications",1.2)
    a.key("Escape",.4)
def _corners(a):
    a.spotlight("Coast Walk"); a.spotlight("Calculator"); a.spotlight("Finder"); a.spotlight("Stickies"); a.type("Hot corners!",.2)
corners.before = _corners


@scene("Applications")
def launcher(a):
    """All apps on one page, and notes that stay on the desktop."""
    a.click(*APPS,"Open Applications",1.1)
    a.move(700,240); a.move(1100,400,.8)
    a.click(1279,323,"Open Stickies",.8,110)
    a.say("Notes save themselves"); a.type("Lighthouse at 7",.3)
    a.say("Six colors, one key each")
    for n in "3452": a.key("ctrl+"+n,.4)
    a.key("ctrl+n",.5); a.type("Two mugs, one map",.3)
    a.drag(210,99,520,320,.8)


@scene("Icon Studio")
def icons(a):
    """Icon sets, shapes and tints for every app, tried on the real Dock first."""
    a.spotlight("Icon Studio")
    a.say("Give all apps one style")
    a.click(535,413,"Round",.8,60); a.click(535,443,"Tinted",.8,60); a.click(535,475,"Graphite",.8,60)
    a.say("Try it on the real desktop before keeping it")
    a.click(753,877,"Preview on Desktop",1.4,110)
    a.click(1307,877,"Revert",.8,60)
    a.key("ctrl+w",.4)


@scene("TextEdit")
def writing(a):
    """Rich text, plain text and HTML in one small editor."""
    a.spotlight("TextEdit")
    a.click(734,325,"Rich text",.4,50); a.click(960,520,rest=.2)
    a.say("Bold and italic as you type")
    a.type("The fog lifts at "); a.key("ctrl+b",.1); a.type("seven",.1); a.key("ctrl+b",.1); a.type(", and the "); a.key("ctrl+i",.1); a.type("whole coast",.1); a.key("ctrl+i",.1); a.type(" turns gold.",.6)
    a.say("The same text as HTML, with colored syntax")
    a.click(787,325,"HTML",1.2,50); a.click(734,325,"Back to rich text",.6,50)


@scene("Terminal")
def terminal(a):
    """A real shell in full color, with up to sixteen windows."""
    a.click(*TERMINAL,"Open Terminal",1.2)
    a.say("A real shell")
    a.type("ls Pictures\n",.5); a.type("cal\n",.6)
    a.say("With all its colors")
    a.type('for i in {16..231}; do printf "\\e[48;5;${i}m  "; done; echo\n',.9)
    a.say("⌘N opens another")
    a.key("super+n",1.0); a.type("uname -s\n",.8)


@scene("Pacific Browser")
def browser(a):
    """The web, in a native window beside the desktop's own apps."""
    a.say("Pacific Browser, on Chromium's engine")
    a.d("launch",command=["/usr/bin/pacific-browser","https://en.wikipedia.org/wiki/Big_Sur"]); a.rest(4)
    a.move(960,640); a.say("Smooth scrolling"); a.scroll(10); a.scroll(10); a.scroll(-20)
    a.say("A second tab"); a.key("ctrl+t",.8); a.type("archlinux.org\n",3)
