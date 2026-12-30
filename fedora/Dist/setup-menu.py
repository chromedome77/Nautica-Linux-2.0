"""Local keyboard menu and command shell. No shell evaluation or command history file."""
import curses
import subprocess
import sys

OPTIONS = [
    ("Check this computer", "check", "Check packages and stage the desktop in temporary storage."),
    ("Install system desktop now", "now", "Use your existing account. Show progress here without restarting."),
    ("Verify system desktop", "verify-system", "Check the system session and login menu without sudo."),
    ("Guided install on reboot", "reboot interactive", "Press I at boot to install for your existing accounts."),
    ("Automatic install on reboot", "reboot auto", "Save the owner code. Choose a new password during onboarding."),
    ("Installation status", "status", "Inspect the queue without changing it."),
    ("Resume onboarding", "finish", "Authenticate with sudo and set the admin password."),
    ("Update GRUB entries", "refresh", "Rebuild Nautica and SOS from the saved Fedora kernel."),
    ("Cancel scheduled setup", "cancel", "Remove pending setup and restore the normal boot choice."),
    ("Windowed install", "install", "Install only for the current user."),
    ("Verify windowed install", "verify", "Check this account's launcher and desktop."),
    ("Test windowed install", "test", "Render one frame on a private display."),
    ("App access status", "access-status", "Check both runtimes and this user's defaults."),
    ("Enable account access", "access", "Use your files and network in verified Linux apps and Terminal."),
    ("Disable account defaults", "access-off", "Keep saved choices and return to Nautica's private home."),
]


def execute(cmd):
    if cmd == "help" or cmd in {row[1] for row in OPTIONS}:
        return subprocess.call(["./Install.sh", *cmd.split()])
    print("Unknown command. Type help to list commands.")


def prompt():
    print("\n  NAUTICA  /  Command shell\n  Try access-status, check or help. Type menu to switch or quit to leave.")
    while True:
        cmd = " ".join(input("\033[1;36mnautica › \033[0m").lower().split())
        if cmd in ("q","quit","exit"):
            return "quit"
        if cmd == "menu":
            return "menu"
        if cmd:
            execute(cmd)


def choose(screen, current):
    try:
        curses.curs_set(0)
    except curses.error:
        pass
    accent, selected = curses.A_BOLD, curses.A_REVERSE
    if curses.has_colors():
        curses.use_default_colors()
        curses.init_pair(1, curses.COLOR_CYAN, -1)
        curses.init_pair(2, curses.COLOR_BLACK, curses.COLOR_CYAN)
        accent |= curses.color_pair(1)
        selected = curses.color_pair(2) | curses.A_BOLD
    while True:
        h,w = screen.getmaxyx()
        screen.erase()
        height = len(OPTIONS) + 9
        if w < 56 or h < height:
            return "repl",current
        x,y = max(1,(w-74)//2),max(0,(h-height)//2)
        width = min(w-2*x,74)
        def line(i,text,style=0):
            screen.addnstr(y+i,x,text.ljust(width),width,style)
        line(0,"  N A U T I C A    /    Linux 2.0",accent)
        line(1,"  Fedora 45     •     No automatic restart",curses.A_DIM)
        for i,(title,cmd,_) in enumerate(OPTIONS):
            line(3+i,("  › " if i == current else "    ")+title.ljust(30)+cmd,
                 selected if i == current else 0)
        line(height-5,"  "+OPTIONS[current][2],accent)
        line(height-4,"  SOS in GRUB opens a Fedora text login.")
        line(height-3,"  ↑ ↓  Move    Enter  Select    R  REPL    Q  Quit",accent)
        key = screen.getch()
        if key in (ord("j"),curses.KEY_DOWN,9):
            current = (current+1)%len(OPTIONS)
        elif key in (ord("k"),curses.KEY_UP):
            current = (current-1)%len(OPTIONS)
        elif key in (10,13,curses.KEY_ENTER):
            return OPTIONS[current][1],current
        elif key in (ord("r"),ord("R")):
            return "repl",current
        elif key in (27,ord("q"),ord("Q")):
            return "quit",current


if not sys.stdin.isatty() or not sys.stdout.isatty():
    sys.exit("Use a terminal or ./Install.sh help.")
mode, index = sys.argv[1], 0
try:
    while mode != "quit":
        if mode == "repl":
            mode = prompt()
            continue
        cmd,index = curses.wrapper(choose,index)
        if cmd in ("repl","quit"):
            mode = cmd
        else:
            execute(cmd)
            input("\nPress Enter to return to the menu. ")
except (KeyboardInterrupt,EOFError):
    print()
