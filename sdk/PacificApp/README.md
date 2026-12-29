# PacificApp

Build independent Swift apps on Nautica OS with one shared implementation of window lifetime, commands, bindings and cancellable work. Each client is a separate executable. The framework uses Pacific’s AppKit for windows and menus. Content can be a SwiftUI view or an existing AppKit view. Apps can call Rust or C++ services from their model.

[Roller and Pacific Installer](../../desktop-apps/README.md) use the framework in separate executables. Their [shared Swift source](../../desktop-apps/Shared/Tools.swift) connects file opening, worker status and commands to a window. The [recovery tests](../../desktop-apps/README.md#application-runtime-and-failure-tests) cover loss of a worker and exit of a second app. For an existing Swift project, start with the port checker in the full desktop sources.

## Try it

Use the installed Pacific Swift toolchain. From this directory run `swift run --package-path Examples/Counter Counter` or `swift run --package-path Examples/Checklist Checklist`. The examples have separate package manifests and no dependencies from the network. They keep their data in memory.

[Counter](Examples/Counter/Sources/Counter/Counter.swift) shows command validation and independent windows. Open a second window with Command-N. Add an item in one window and watch Reset stay disabled in the other. [Checklist](Examples/Checklist/Sources/Checklist/Checklist.swift) shows a text binding and a command that becomes available as the user types.

## Use it in another project

Add this product to a Swift package. Replace the path with the location of this directory relative to the client. Keep `import SwiftUI` in the view source so the Pacific compiler wrapper selects the installed SDK.

```swift
// swift-tools-version: 5.10
import PackageDescription

let package = Package(
    name: "MyApp",
    dependencies: [.package(name: "PacificApp", path: "../Desktop/sdk/PacificApp")],
    targets: [.executableTarget(name: "MyApp", dependencies: [
        .product(name: "PacificApp", package: "PacificApp")
    ])]
)
```

Start with the [Counter source](Examples/Counter/Sources/Counter/Counter.swift) in `Sources/MyApp/MyApp.swift`. Change the identity and supply your model and view. Run `swift build` in the client. The library is a source dependency. It requires no modification to the shell, app registry or system compiler.

## Ownership

- **[WindowModel](Sources/PacificAppCore/WindowSession.swift)** describes UI state, typed command IDs, titles, availability and shortcuts. Give every action one ID. The same command drives its button, menu item and keyboard equivalent. Duplicate IDs are omitted. Duplicate shortcuts and shortcuts reserved for File, Edit or Quit are stripped. Only the first primary command gets the blue accent.
- **WindowSession** owns one model on the main actor. Use `window.button(.save)` to present a command and `window.binding(\.draft)` to edit a property. For a separate surface use `window.send(.save, at: revision)` with the revision captured when the control appeared. The session rejects closed, disabled, stale and unknown actions.
- **[PacificApplication](Sources/PacificApp/Application.swift)** creates a session for each new window. Implement `opened`, `canClose` or `closing` when needed. A close veto also applies to Quit. Use `closing` for cleanup. The host cancels outstanding requests on close. AppKit provides the application, File and Edit menus. The Actions menu follows the key window.
- **Asynchronous reads** use `window.load("preview", work: { await service.preview(id) }) { model, result in model.preview = result }`. A newer request with that key supersedes the old one. Cancel explicitly when the selection disappears. Use a separate key for independent work. The worker returns a Sendable value, which can include an error as a Result. Cancellation cannot reverse external writes. Keep persistence and permission checks in the service that performs the operation.

## Build an application bundle

For a trusted client run `./bundle Examples/Counter --out /tmp/PacificExamples`. The tool stages the app with the checkout’s converter (or the installed `pacific convert` when distributed separately) and **runs the newly compiled executable** with `--pacific-app-info` to read the same identity used by About. It writes and verifies the developer, release, build and identifier before moving the app to the output folder. It refuses existing destinations. Use an empty output directory for repeated tests. It never installs the examples or changes defaults.

## Verify

Run `swift test` for [headless tests](Tests/PacificAppTests/SessionTests.swift) of validation, independent state, stale events, superseded work and closure. Run [Tests/check](Tests/check) on a Pacific development desktop to also build the two clients independently, package them, compare metadata and exercise the release binaries and bundles in private dark and light desktops. [The desktop tests](Tests/desktop.py) use accessible control names, command keys and menus.

The app host covers ordinary windows of one model type per executable. It leaves document storage, autosave and conflict handling to the client. Native shell dialogs have a separate focus model in PacificNativeKit. The app framework runs outside the compositor.

## Production use

[Roller](../../desktop-apps/Roller/Roller.swift) and [Pacific Installer](../../desktop-apps/Installer/Installer.swift) share this package. The host calls `opened` for each window and `launched` once, for the first window. Opening a new window never replays a file argument. Set `minimumSize`, `quitsOnLastClose` and `credits` when an application needs those policies.

For AppKit, implement `PacificWindowApplication`. Return the root view from `makeContentView` and reconnect each control with `window.connect(button, to: action)` in `refresh(_:in:)`. The connection checks command availability and window revision on activation. The [standalone GitHub Manager](../../github-manager/Manager.swift) keeps one persistent board and sets `allowsNewWindows` to false. Its sidebar, shortcuts and Actions menu share command IDs and the busy state. SwiftUI clients implement `PacificApplication`, which supplies the view hosting and refresh methods.

Use `WindowModel` for direct mutations. An app that opens a panel or starts work can implement `WindowCommands.dispatch(_:in:)` instead. Both routes go through the same checks on window lifetime, revision and command availability. The [worker integration](../../desktop-apps/Shared/Tools.swift) keeps the C++ programs separate, rejects concurrent work and prevents normal closure during a write. Killing a process can interrupt an external write.

[PacificBench](../../benchmark/PacificBench/App.swift) keeps its observable model. After a worker changes command availability, call `window.invalidate()` on the main actor. This refreshes the view and menu together and rejects actions that still carry the previous revision. Use `window.button(.save) { Label("Save", systemImage: "doc") }` for a custom label. The command title supplies the accessible name. Set `shortcut: "s", shifted: true` for Command-Shift-S or use `shortcut: "."` for Command-Period.

Use [window.results](Sources/PacificApp/Results.swift) with a writable `ResultPage` property for a search field and bounded pages. Filtering starts on the first page. Use `window.choice` to bind a named action to membership in a set. Filtered-out items stay selected until explicitly cleared. The [recovery test](../../desktop-apps/Tests/recovery.py) exercises those controls by accessible name while another app exits abruptly.

## Accessible status and control tests

Use [PacificStatus](Sources/PacificApp/Status.swift) for a short, public operation status, for example `PacificStatus(model.status, lines: 3)`. The same value drives the SwiftUI label and the accessible status bar. Keep credentials, document text and private diagnostics out of the message. Line limits only affect drawing. The accessible name contains the full string. The platform adapter uses the ATK symbols already loaded by AppKit and leaves the visible label in place if these are missing.

[Controls](Testing/controls.py) reads AT-SPI from a Pacific Pilot test desktop. Use a fresh process per sandbox because libatspi caches the connection. Pass the application name as it appears on that bus. Match a role, exact name and any required state. Check the effect of each action.

```python
ui = Controls(desk, "local.nautica.Roller")
ui.press(ui.find("Test", enabled=True, stable=True))
ui.find("All entries could be read.", "status bar", actionable=False)
```

Use `stable=True` to wait for a control to retain its identity, state and bounds over two reads during a layout change. A press checks the identity and state again. Ambiguous names, stale references, unavailable actions and incomplete trees stop the test. The [cross-runtime test](../../tests/semantic_controls.py) uses the same client for Native and the independent Swift apps. Run `python3 -IB tests/semantic_controls.py ../Native desktop-apps/.build` from Desktop with built copies of both projects. For the installed apps replace the last argument with `"$HOME/Applications"`. The test enables actions only in its private Native sessions. It checks Finder item selection and keyboard navigation, Calculator results, TextEdit Find, Roller recovery and Installer status. The Native and PacificApp renderers remain separate.

## Application Library

PacificApp prepares the app's Library at startup in its effective home, including inside a private app container. The identity's bundle identifier names the entries in Application Support, Caches, Logs and Saved Application State, and the preferences plist in Preferences. Existing preferences survive upgrades. The metadata query does not create state. Applications can obtain these locations with ApplicationLibrary. Folder creation alone does not save a window or restore a document. Those operations belong to the app.

About uses the original CFBundleIconFile in Contents/Resources when available. Supply a filename including the extension. Rebuild statically linked applications to pick up changes to PacificApp.
