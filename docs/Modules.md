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

From the lowest to the highest. A module loads only from its own layer or a lower one (checked). An import inside a function may point upwards, when two services need each other.

1. **core**: safety, isolation, the list of programs, text and settings
2. **files**: other folders, documents, transfers, the file panel
3. **network**: Wi-Fi, firewall, DNS, traffic, mail, GitHub, weather
4. **media**: sound, camera, photos, recordings
5. **system**: hardware, displays, processes, accounts, updates
6. **ai**: assistant, knowledge, reports, security review
7. **desktop**: session, windows, lock, clipboard
8. **apps**: own, shared, Windows and isolated apps, Terminal
9. **extensions**: `.pax`

`start.py` and `broker.py` stay outside, they are what gets started. `native/generators` makes pictures and sounds during the build.

## Fixed places

* `pacific-access`, `user_accounts.py`, `app_management.py`, `dns_shield.py` and `ufw_model.py` are also installed next to `start.py`. Administrator rights are bound to these paths, so they load nothing else of Pacific at the top (checked).
* The sealed photo engine sees its files side by side, without the folders.
* The package links the old flat module names to the new places. A session from before 0.4.0-75 needs them until the next sign-in. The loop in PKGBUILD can go once nobody updates from an older release.
