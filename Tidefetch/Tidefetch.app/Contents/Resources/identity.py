"""The same character art and colors are used on screen and in the terminal."""

ARCH = (
    "                  /\\",
    "                 /++\\",
    "                /++++\\",
    "               /++oo++\\",
    "              /+oooooo+\\",
    "             /o+ossssoo+\\",
    "            /-:+osssssso+\\",
    "           /+++ooossssssso\\",
    "          /ossssssyyyyyyyso\\",
    "         /ssyyyyyyyyyyyyyyso\\",
    "        /syyyyyyhhhhhhhhhhys+\\",
    "       /syhhhhhhy+::+yhhhhhhy+\\",
    "      /ohhhhhhhs      shhhhhhho\\",
    "     /shhhddddy        ydddhhyo:\\",
    "    /ohddddddds        sddddho:.  ",
    "   /yhdddddddy+        +ydddddhyo:\\",
    "  /sddddhyo+:.          .:+oyhdddds\\",
    " /hhy+:-                      -:+yhh\\",
    "/+:                                :+\\",
)

SMALL = (
    "       /\\",
    "      /++\\",
    "     /oooo\\",
    "    /-:osss\\",
    "   /syyyyhhs\\",
    "  /hhh/  \\hh-\\",
    " /dddo    oddd\\",
    "/+-          -+\\",
)

# In order: system, hardware, storage, logo highlight, logo base and night sky.
THEMES = {
    "Ocean": (
        ("#0870a5", "#6550bc", "#09735e", "#0ba2bc", "#5236bd", "#f4f8fd"),
        ("#66d8ff", "#b4a0ff", "#57dfbc", "#93f6f5", "#956bff", "#101622"),
    ),
    "Sunset": (
        ("#b74223", "#a1256a", "#7250b0", "#f59427", "#863ca8", "#fff7f2"),
        ("#ffb167", "#ff91b8", "#c7a1ff", "#ffe18a", "#c368ec", "#201421"),
    ),
    "Forest": (
        ("#126d50", "#7a5821", "#24618a", "#6ab341", "#187d92", "#f4f9f4"),
        ("#88e5ad", "#edc278", "#80d7f9", "#dafa8c", "#34bdb7", "#101e1c"),
    ),
}

SWATCHES = (
    "#3e4c66", "#db5475", "#55bc93", "#e8ab57", "#4c91e4", "#9a78dc", "#49bcd0", "#b0bace",
    "#61718f", "#ff83a0", "#83e5ab", "#ffd886", "#78baff", "#bf9aff", "#7ee8ef", "#e1e8fa",
)


def rgb(color):
    return tuple(bytes.fromhex(color[1:]))


def blend(start, end, t):
    return "#" + bytes(round(a+(b-a)*t) for a, b in zip(rgb(start), rgb(end))).hex()
