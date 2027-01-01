# Tern extension developer FAQ

## What can I build?

A Tern extension is a folder ending in `.ternextension`. It can style a page, run JavaScript on selected sites, or block third-party requests. Tern reads these files directly. Chrome Web Store packages, background workers and browser extension APIs are unsupported.

## How do I try a change?

1. Copy **Still Pages** from this folder. Rename the copy `Reading.ternextension`.
2. Replace its `Extension.plist` with the example below. Save the CSS below as `Style.css` beside it.
3. In Tern, open **Settings → Extensions → Add from Folder**. Open the new folder and select it. Turn on **Reading**.
4. Visit [example.org](https://example.org) in a regular tab. The body should have more space between lines. Switch Reading off and reload the page to compare.

```xml
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0">
<dict>
  <key>Identifier</key><string>example.reading</string>
  <key>Name</key><string>Reading</string>
  <key>Developer</key><string>Local example</string>
  <key>Version</key><string>1.0</string>
  <key>Summary</key><string>Give lines of text more space.</string>
  <key>Sites</key><array><string>example.org</string></array>
  <key>Style</key><string>Style.css</string>
</dict>
</plist>
```

```css
body { line-height: 1.8 !important; }
```

## What does each field mean?

| Key | Value |
| --- | --- |
| Identifier | Unique string of 1–79 ASCII letters, digits, dots or dashes. Use a new ID for a fork. |
| Name | Required display name. |
| Version, Developer, Summary | Optional strings shown in Extensions. |
| Sites | Array of lowercase host names, including their subdomains. Use `example.org` without a scheme, path or port. The single entry `*` covers every HTTPS site. Required for scripts and styles. |
| Script, Style | File names in this folder, such as `Script.js` or `Style.css`. Supply at least one of these or a Block list. |
| RunAt | `start` runs JavaScript before page scripts. The default `end` runs it after document parsing. Styles apply as the page renders. |
| Block | Array of lowercase hosts to block as third parties across regular pages, independent of Sites. Includes subdomains. The site's blocking exception takes precedence. |

## How do I add JavaScript?

Add `<key>Script</key><string>Script.js</string>` inside the dictionary. In `Script.js` try `document.documentElement.dataset.reading = 'on';`. Use the default end timing for code that needs the page body. See **Dark Pages** for a working JavaScript and CSS pair.

Each script runs in its own WebKit world in the top frame. Page variables are separate, but the document is shared. A script can read or change sensitive text and send data over the network. Inspect code before enabling it. Use the smallest Sites list that works. Private tabs skip extensions, including Block rules.

## Where do edits go?

**Save Folder** writes a snapshot of all valid built-in and installed extensions plus this FAQ. It chooses a new numbered folder if needed and leaves earlier copies alone. It includes code and site lists, never your browser history, cookies or enabled switches. Check code for anything personal before sharing.

**Add from Folder** copies the manifest and declared files into Tern. Editing the exported copy does not change the installed one. To update a custom extension from a copy, remove the installed one, import the edited folder, enable it and reload the page. Removed folders are kept in **Removed Extensions** inside Tern's home. Built-ins stay in the app. Change the identifier to install an edited copy alongside the original.

**New Extension** creates a starter in `~/.local/share/local.app.TernWebKit/Extensions` inside Tern's home. After editing the installed files, press **Reload** in Extensions, then reload the page. Inside the Nautica sandbox, use **App Permissions → Tern → Files → Own folder in Downloads** to exchange copies through Finder. Keep a backup before removing a working copy.

## Why is an extension missing or inactive?

Check the exact `.ternextension` ending, unique identifier, XML spelling and case, and that each file is ordinary UTF-8 text no larger than 1 MiB. Use direct file names without paths, hidden files or symbolic links. Check that the site matches, JavaScript is enabled for scripts, the switch is on and the tab is regular. Reload after every change. See **Quiet Pages** for a CSS-only example.
