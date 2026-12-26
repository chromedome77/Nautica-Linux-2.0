# Pacific-Native's window server

labwc 0.20.3 (GPL-2.0-only) with `panes.patch`. All of Native is one full-screen surface. The patch shows that surface again, clipped to each window, among the windows of other programs. So all windows share one order: the wallpaper stays below, the Dock, menu bar and menus above.

- `build.sh [TARBALL]` checks the source's sum, applies the patch and writes `labwc` here.
- `Swift/Panes.swift` says where the windows are, `front_service.py` checks it and writes it into the pipe `$PACIFIC_PANES`, `src/panes.c` arranges them. `include/panes.h` describes the lines.
- The line `list` in the same pipe asks where all windows are, front first. The answer is the file `$PACIFIC_PANES-list`; screenshots use it to find the window under the pointer.
- `session.py` uses this copy when it runs, and the computer's own labwc when it does not or has crashed.
- wlroots marks a surface as hidden as soon as one of the nodes that show it is. `panes_keep_drawing` corrects that; without it Native freezes after a window was minimized.
