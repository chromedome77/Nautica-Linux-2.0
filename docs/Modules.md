# Where the code lives

Each folder is one layer, and each file in it one responsibility. New code goes into the lowest layer that has everything it needs. What a second caller needs moves down. [test_layers.py](../native/tests/test_layers.py) checks the parts marked “checked”.

## The desktop, `native/Swift`

One module, so the folders are for order, not for access. `main.swift` only starts the desktop (checked).

| Folder | Holds | Inside |
| --- | --- | --- |
| Core | State, setting values, preferences, the connection to the services | |
| Drawing | Renderer, glass, pictures, the small controls | |
| Input | Pointer, keyboard, events, dragging between apps | |
| Windows | Frames, focus, desktops, full screen, questions | TitleBar |
| Shell | The desktop itself, notifications, Spotlight | Menus, Dock, Widgets, Clipboard |
| Files | File work, dragging, Quick Look, folders of the host | Finder |
| Settings | Pages and the rows they are made of | Network, System |
| Apps | One file for an app, or a folder when it has several | Assistant, Calculator, Preview, Terminal, TextEdit |
| Bridge | C: Wayland, the keyboard, the terminal | |

## Rules without a screen, `native/Kit`

PacificNativeKit draws nothing and knows no services, so tests run it directly. Geometry, Style, Controls, Text, Mathematics, Files, Settings and Apps.

## The host services, `native/host`

From the lowest to the highest. A module imports only from its own layer or a lower one. The check includes conditional, relative and function-local imports and rejects cycles even within one layer.

When a lower layer needs a capability from a higher one, `start.py` connects them. For example, Finder receives a function to resolve selected application IDs to copy sources. File handling still checks the paths and permissions. The security review receives grant counts without access to the live permission controls. Shared data formats belong below both consumers, as with the Windows app catalog used by the window list and launcher.

1. **core** `.ncore`: safety, isolation, the list of programs, text and settings
2. **files** `.nfiles`: other folders, documents, transfers, the file panel
3. **network** `.nnet`: Wi-Fi, firewall, DNS, traffic, mail, GitHub, weather
4. **media** `.nmedia`: sound, camera, photos, recordings
5. **system** `.nsys`: hardware, displays, processes, accounts, updates
6. **ai** `.nai`: assistant, knowledge, reports, security review
7. **desktop** `.ndesk`: session, windows, lock, clipboard
8. **apps** `.napp`: own, shared, Windows and isolated apps, Terminal
9. **extensions** `.npax`: `.pax`

`start.py` and `broker.py` stay outside, they are what gets started. `native/generators` makes pictures and sounds during the build.

## Endings and interpreter

The name of a module says its layer. The language is Python in all of them. [naut.py](../native/naut.py) is their interpreter: `import naut` lets a program load them, `naut.py FILE` starts one. An ending counts only in its own folder (checked), so `find -name '*.nnet'` lists all of the network and nothing else. A new layer needs one entry in `ENDINGS`, at its place in the order.

* `start.py`, `broker.py` and `naut.py` are what Python itself starts, so they keep `.py`. So do the tests and the build tools.
* Modules that a sealed box gets as a single file (decoders, `restrict`, the photo engine) use nothing of ours, and plain Python runs them there.
* For compiled modules, put their loader first in `finder` in `naut.py`, and build next to the source. Before that, the starts of single files in sealed boxes need a compiled form too, as those boxes don't have the interpreter.

## Fixed places

* `pacific-access`, `user_accounts.py`, `app_management.py`, `dns_shield.py` and `ufw_model.py` are also installed next to `start.py`. Administrator rights are bound to these paths, so they stay `.py` and load nothing else of Pacific at the top (checked).
* The sealed photo engine sees its files side by side, without the folders.
* The package links the old flat module names to `naut.py`, which finds the module by its name. AI clients use `ai_bridge.py`. The other names are for a session from before 0.4.0-78, until the next sign-in. If that session's inner desktop has to start again before then, it can't, because its sandbox leaves out the new folders.
