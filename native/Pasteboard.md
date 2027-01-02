# Pacific Native pasteboard

Copy once in TextEdit. Paste into a sticky note to keep emphasis or into a plain document to keep only the words. **Paste and Match Style** (⇧⌘V) uses the destination formatting. If an outside program offers text and a PNG, a text field uses the words and Finder can save the picture. Copying a file in Finder gives a text field its name and a file manager a file list.

## Audit and design

| Area | Original 0.4.0-27 | This build |
| --- | --- | --- |
| Ownership | TextEdit held a string and Finder held a separate list. The renderer compared values every frame. | Built-in views share the kit’s general pasteboard. The session service owns the Wayland connection and deposited representations. |
| Discovery | A watcher consumed data, then separate reads queried the current selection. A selection change could mix two copies. | One data-control connection tracks the exact offer and its types. Reads and replies belong to a version. |
| Export | A single wl-copy invocation chose text, a URI list or a PNG. | One source advertises simultaneous MIME types. The receiving program requests the one it wants. |
| Lifetime | One cached value could return after the source quit. | The service can re-offer the fallback and requested bytes it still holds. Unfulfilled promises expire with their source. |
| Changes | Two copies of identical content compared equal. Character Viewer temporarily replaced the clipboard. | Every local replacement advances the count. Character Viewer uses a scoped input value. |

The earlier clipboard-forms work added the HTML style parser, file sharing and a multi-format Wayland source. This implementation builds on that work and replaces the separate watcher and per-copy connections with one session connection. The desktop and its built-in apps share one Swift process. Independent programs participate through their regular Wayland clipboard APIs, including GTK and Pacific’s AppKit compatibility layer.

## Swift API

Use the desktop thread. Capture an immutable selection in a provider so closing a document or editing the selection cannot change a later paste.

```swift
import PacificNativeKit

let board = Pasteboard.general
let cells = PasteboardType("org.example.sheet.cells")
var item = PasteboardItem()
item.setString("A\t42")
item.setData([0x41, 0x00, 0x2a], forType: cells)
item.setDataProvider(forType: .html) {
    Array("<table><tr><td>A</td><td>42</td></tr></table>".utf8)
}
let version = board.writeObjects([item])

if let type = board.availableType(from: [cells, .html, .string]) {
    board.loadData(forType: type) { bytes in
        guard board.changeCount == version, let bytes else { return }
        print(type.rawValue, bytes.count)
    }
}
```

* Use `setString` on the board for a single representation. Build an item first to publish several representations atomically. Use `clearContents()` to discard the current selection.
* `items` preserves item order. `types` and `availableType(from:)` inspect metadata without invoking providers. `depositedData(forType:)` inspects cached bytes. `data(forType:)` and `string(forType:)` resolve local providers synchronously. `loadData` also supports another process and completes with nil on failure or replacement. Concurrent reads of one promise share its result. Keep synchronous providers short. Use `setDeferredRead` for longer work and deliver its reply on the desktop thread.
* `PasteboardItem(text:styles:)` accepts a mask per Swift character. The four bits represent bold, italic, underline and strikeout. Text consumers use the plain representation. A rich consumer calls `loadStyles(for:)`. Its target must still have the same document, selection and revision when the reply arrives.
* `PasteboardItem(filePath:)` takes a Native-relative name such as `Documents/Notes.txt` or `Pacific-Hybrid/Documents/Notes.txt`. The service validates every component and checks Sharing before converting paths to file URIs. A transfer across variants always copies.
* Use `changeCount` as an invalidation token. It advances on a replacement, including an identical copy, and on a clear. A slow outside source can temporarily clear an old selection. Reading or resolving a representation does not change it.
* Only the Native desktop connects `Pasteboard.general` to its private session service. A separate `Pasteboard()` stays local, useful for a private transfer. Merely linking the kit in a standalone process does not grant access to that service.

## Interoperation

**System Settings → App Permissions → Share clipboard between apps** starts on. Copy text in a Linux browser and paste it in Editor or a standalone Swift or Rust app such as Tern. Quit and reopen affected apps after changing the switch. Turning it off keeps isolated apps’ clipboards private on their next launch and preserves individual choices. Built-in views still share the desktop clipboard. Broader access levels such as Account keep their own access.

Select an app and open **Clipboard** to choose **Off**, **Copy out only** or **Copy and paste**. Installed standalone Swift and Rust apps default to both directions. Other Linux apps in Isolated or Network mode default to copying out only. An app with both directions can read and replace text, HTML and PNG images while focused, even before you paste. It may keep a copy. Marked passwords, file grants, custom data and primary selections from other apps stay separate. Ordinary text can still contain secrets.

| Kit type | Wayland |
| --- | --- |
| `.string` | text/plain;charset=utf-8, text/plain, UTF8_STRING |
| `.html`, `.rtf` | text/html, text/rtf |
| `.png`, `.jpeg`, `.svg`, `.pdf` | image/png, image/jpeg, image/svg+xml, application/pdf |
| `.filePath` | text/uri-list, x-special/gnome-copied-files, names as plain text and application/vnd.portal.filetransfer for eligible selections |
| `.wav`, `.ogg`, `.mp3`, `.flac` | audio/wav, audio/ogg, audio/mpeg, audio/flac |
| `.audioClip` | Pacific private stereo S16LE with a version header at 48 kHz |
| Vendor identifier | application/vnd.pacific.uti;id= followed by the identifier |

Each paste rechecks the sharing policy and file identity. The host creates a single-use read-only transfer key on request for up to 500 personal or shared items. Keys expire after 60 seconds and stay out of clipboard history.

There is one offer per seat. Native preserves multiple items locally. It joins plain strings with newlines, combines files into a URI list and uses the first item offering each other type. Use a vendor representation for a multi-item document that needs exact reconstruction. Identifiers start with an ASCII letter or digit and contain up to 128 ASCII letters, digits, dots or hyphens. Private path and formatting controls cannot be supplied through vendor MIME types.

The service reads a fallback on owner change so that ordinary text, validated file lists or a sole PNG can survive the owner exiting. Other representations are requested on demand. TextEdit generates HTML only when a receiver requests it. Incoming HTML may supply styling only if its visible words match the sanitized plain text. RTF, PDF and custom bytes are opaque to the service. A Finder paste stages an incoming PNG in the private Clipboard folder and uses the normal copy, conflict and undo machinery.

Password-manager hints restrict the incoming offer to plain text for the lifetime of the source. The service removes the private status on replacement and never re-offers marked data. Finder and TextEdit show up to 30 copies under Edit → Show Clipboard. History holds up to 96 MiB of materialized formats in memory, including the style runs for Native rich text. A format that an external owner never supplied cannot be recovered from history. Clear History keeps only the current item. Marked passwords are excluded. Unmarked text can contain sensitive data. There is no disk archive of text, cross-device synchronization or per-program permission UI. Data stays within the current session and its existing sharing policy. Wayland reports both an owner exiting and some external clears as a null selection. For an outside owner the service restores retained, unmarked data on that event. A Native clear explicitly drops the retained data.

## Service contract

The session launcher binds an owner-only directory from shared memory read-only at `/run/clipboard`. The renderer writes frames to the existing `text` FIFO. Each frame has a leading newline, a verb, a space, the byte length, another newline and exactly that many bytes. Lengths are decimal. A representation record contains an identifier, a space, a byte length and a newline, followed by the bytes. A length of −1 advertises a promise. A zero length is a real empty value.

| Direction | Message | Fields |
| --- | --- | --- |
| Native → service | board | Local change count and newline, then records. An empty list clears. |
| Service → Native | status | Offer or failure, version and last processed Native write, then newline and records. |
| Service → Native | provide | Local change count, request number and identifier. |
| Native → service | supply | Local change count, request number and success bit, then newline and bytes. |
| Native → service | read | Service version, request number and identifier. |
| Native → service | pick or wipe | Entry number to restore or 1 to clear prior entries. |
| Service → Native | history | Current number, secret flag or empty line, followed by bounded previews. |
| Service → Native | answer | Service version, request number and success bit, then newline and bytes. |

Replies replace files atomically and wake the desktop through inotify. Native serializes reads and the service serializes provider requests. Timeouts, ownership changes and mismatched versions prevent stale data from being inserted. The bridge limits an offer to 32 representations and 4 MiB for a Native packet, plain text or file lists to 1 MiB, and file-backed or incoming PNGs to 64 MiB. The retained external data budget is 72 MiB. A missing data-control protocol leaves Native’s in-process pasteboard usable.

## Verification

Run `native/build.sh "$PWD/Packages/native-build"` from the checkout for Swift behavior tests. Run `python3 -IB -m unittest discover -s native/tests -p test_clipboard_service.py` for the service, including malformed frames, owner loss, sensitive selections and delayed replies. In a private Pacific Pilot desktop, use a separate Wayland client to inspect the offered types and request plain text and HTML from the same rich copy. In the other direction, offer a plain string, styled HTML and a PNG and inspect the source’s request log while pasting into TextEdit and Finder.


## Audio clips

Voice Recorder copies a selection as WAV. The service offers Ogg Opus and a private PCM form on demand. Clipboard history retains the WAV until cleared or evicted. Pasting in a writable Finder folder creates a WAV. Pasting an audio file still follows file-transfer rules. The decoder uses the Player sandbox and handles clips up to five minutes. Audio file bytes are limited to 64 MiB. Marked password offers never supply audio.
