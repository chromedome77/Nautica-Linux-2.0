# Extensions for Pacific-Native

An extension is a small helper that adds something to the menu bar, for example the temperature of the processor. It comes as one item with the ending `.pax`. This guide has two parts: using extensions, and making your own.

## Using extensions

### Try the example

1. Open **System Settings → General → Extensions**.
2. Under **Ready to Install**, choose **Install…** beside **Temperature**. It comes with Pacific.
3. Read what it would like to do, and choose **Install**.

The temperature is now in the menu bar. Click it to see more.

### Install another one

Put the `.pax` into Downloads, Desktop or Documents and open the Extensions page. If it isn't in the list, choose **Look Again**. You can also double-click it in Pacific-Native's Finder.

Before anything is installed, Pacific shows what the extension would like to do and the reason that its maker gives. Nothing of it runs before you agree. If the list is long, you have to scroll to its end first.

### What you can do with it

Click an extension in the list to see its page:

| | |
| --- | --- |
| **Use this extension** | Turns it off and on. |
| **Settings** | Changes count at once. |
| **Folders It May Open** | At first none. **Add Folder…** shares one, **Don't Share** takes it back. |
| **What It May Do** | What you agreed to. |
| **Restore Previous Version…** | After an update, the version before is kept. |
| **Remove…** | Deletes the extension and its settings, not the file that it came from. |

### Updates

Install the newer `.pax` in the same way. The question shows both versions, and marks everything that the new one wants in addition as **New**. If a new version fails in its first minute, Pacific goes back to the one before by itself and tells you.

An extension that crashes three times in ten minutes is turned off. Its page says why.

### What protects you, and what doesn't

Every extension runs in a closed area of its own. No file in a `.pax` can switch that off. In there it has no access to your files, the network, your passwords, your screen, your keyboard or other programs. It can only ask Pacific for the things that you agreed to, and Pacific checks each time. It gets at most 128 MB of memory and a quarter of one processor core.

Some things remain, and it is better to know them:

* **Pacific can't check who made an extension.** The name, the author and the reasons are the maker's own words. Only the lines in bold are Pacific's.
* **What it may read, it can pass on, if it may also load pages.** An extension with a shared folder and the permission “Load pages from …” can send the contents of that folder to those addresses.
* **What it may change, it can also damage.** This is about folders that you share with “Read and change”. Share a folder of its own rather than all your documents. Files that it writes could also be harmful when you open them later.
* **It can show wrong things.** Its menu always has its name at the top, and so do its notifications.
* **Settings aren't a safe.** They are stored as ordinary text for your account. Don't type a password into them.
* **No wall is perfect.** A fault in Linux itself could open a way out. Install system updates, and install only extensions whose maker you trust.

## Making your own

You need a text editor and a terminal, and a little Python helps.

### Five minutes to the first one

```
pacific-native extension new Hello
pacific-native extension test Hello.pax
```

The first line makes a folder `Hello.pax` that already works: it counts the seconds in the menu bar. The second line runs it in the same closed area as later and prints here what the menu bar would show. Type `1` and Return to press its first button. Control-C ends it. Nothing is installed by a test.

Change something in `Hello.pax/Main.py`, and test it again. When you like it:

```
pacific-native extension check Hello.pax
pacific-native extension pack Hello.pax
```

`check` says in plain words what is wrong, if anything is. `pack` makes the file `Hello-1.0.pax`, which you can install or pass on.

### What is in it

| File | |
| --- | --- |
| `Info.plist` | Who it is. |
| `Permissions.plist` | What it wants to do, and why. |
| `Settings.plist` | What the user can adjust. Leave it out if there is nothing. |
| `Main.py` | What it does. |
| `Resources/` | Other files, such as lists. |

More `.py`, `.md` and `.txt` files may lie beside `Main.py`. All together may have 200 files and 8 MB.

### Info.plist

| Key | |
| --- | --- |
| `Name` | Up to 40 characters. |
| `Identifier` | A name that nobody else uses, such as `org.example.hello`. Updates are recognized by it, so never change it. |
| `Version` | Such as `1.0`. |
| `EntryPoint` | The file to start: `Main.py`. |
| `NeedsPacific` | The oldest Pacific-Native that it works with: `0.4`. |
| `RunsAtLogin` | `<true/>` if it starts when the user logs in. |
| `Description`, `Author` | One line each. They may be left out. |
| `Symbol` | The sign on the icon. It may be left out. |
| `Color` | The colour of the icon. It may be left out. |

Every extension has a plain box as its icon, with a small triangle on the right edge. You choose its colour and the white sign that stands on it; Pacific has the drawings. The user can change the shape for all extensions in Icon Studio, under Folders & Files.

- **Colours:** Blue, Red, Orange, Yellow, Green, Teal, Purple, Pink, Gray
- **Signs:** None, Thermometer, Clock, Calendar, Cloud, Sun, Moon, Drop, Leaf, Bolt, Battery, Chart, Memory, Globe, Bell, Music, Camera, Folder, Document, List, Check, Star, Heart, Tag, Gamepad

### Permissions.plist

Ask only for what you use. Each permission has one sentence, from 8 to 160 characters, that tells the user why.

| Key | What it allows |
| --- | --- |
| `MenuBar` | One item in the menu bar. |
| `Notifications` | Notifications: three at once, then one every 20 seconds. |
| `Sensors` | The temperatures of the computer. |
| `Memory` | How much memory is in use. |
| `Folders` | Folders that the user chooses, up to four. A list with `Reason`, and `Access`, which is `Read` or `ReadWrite`. |
| `Network` | Pages from one to five addresses. A list with `Reason` and `Hosts`, such as `api.example.org`. |

```xml
<dict>
    <key>MenuBar</key>
    <string>Shows the weather in the menu bar.</string>
    <key>Network</key>
    <dict>
        <key>Reason</key>
        <string>Loads the weather for your town.</string>
        <key>Hosts</key>
        <array><string>api.example.org</string></array>
    </dict>
</dict>
```

### Settings.plist

A list of up to 12 settings. Pacific draws the controls, so you don't have to.

| `Type` | More keys |
| --- | --- |
| `Switch` | `Default` is `<true/>` or `<false/>`. |
| `Number` | `Minimum`, `Maximum`, `Default`, and `Unit` if you like. |
| `Choice` | `Choices` with two to eight texts, and `Default`, which is one of them. |
| `Text` | `Default`, which may be empty. |

Each one also has a `Key`, which your program uses, and a `Title`, which the user sees.

### Main.py

This is ordinary Python with its standard library. `import pacific` is the way to everything outside:

| | |
| --- | --- |
| `pacific.menu(text, lines, buttons)` | The item in the menu bar: up to 24 characters. A click shows up to 8 lines and 6 buttons. An empty text takes it away. |
| `pacific.notify(title, text)` | A notification. |
| `pacific.temperature(kind)` | Degrees Celsius, or `None`. The kinds are `"processor"`, `"graphics"` and `"disk"`. |
| `pacific.temperatures()` | All sensors, each with `name`, `kind` and `celsius`. |
| `pacific.memory()` | `total` and `available` in bytes. |
| `pacific.load(address)` | The contents of an `https` page, up to 4 MB. |
| `pacific.folders` | The folders that the user shared, as paths. |
| `pacific.settings["Key"]` | A setting. It is always the current one. |
| `pacific.wait(seconds)` | Sleeps. It returns early if something happens: `event.name` is `"button"` or `"settings"`, and `event.value` is the title of the button or all settings. |

```python
import pacific

while True:
    free = pacific.memory()["available"] / 1e9
    pacific.menu(f"{free:.0f} GB free", buttons=["Look Again"])
    pacific.wait(10)
```

If something isn't allowed, you get `pacific.NotAllowed`. If it didn't work, for example because there is no network, you get `pacific.Error`. Handle that one, or your extension ends.

**Sleep with `pacific.wait`, not in a busy loop.** Whoever uses more than a quarter of a processor core for a while is paused. More than ten messages in a second have to wait too.

`Interface.swift`, for windows of your own, is planned. For now Pacific leaves this file out.

### Test with settings and folders

```
pacific-native extension test Hello.pax --set Seconds=5
pacific-native extension test Notes.pax --folder ~/Documents/Notes
```

The [Temperature example](extensions/Temperature.pax/Main.py) shows menus, settings, a button and a notification.

## For developers of Pacific

[pax_format.py](host/extensions/pax_format.npax) reads and checks a `.pax`, [pax_store.py](host/extensions/pax_store.npax) keeps the installed copies and what the user agreed to, [pax_box.py](host/extensions/pax_box.npax) builds the sandbox, and [pax_service.py](host/extensions/pax_service.npax) runs the extensions and answers them. [pax_client.py](host/extensions/pax_client.npax) is the module `pacific` inside the sandbox. [Swift/Apps/Extensions.swift](Swift/Apps/Extensions.swift) draws the page, the question and the menu bar item, and has no rights of its own over an extension. The tests, including the attempts to break out, are `tests/test_pax_*.py`.
