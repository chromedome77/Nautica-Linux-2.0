# UI Fix

Open **Applications → Dev Utils → UI Fix** or search for UI Fix. Choose **Select Area** and drag across a control or screen. Escape returns without taking a picture. **Open Image** works with existing screenshots too.

Use **Micro** for an individual detail and **Macro** for a wider change. Describe the result you want. The initial range is a rough guide for that scope. **Ask Codex** asks for confirmation before sending the selection, request and recent conversation. A reply estimates implementation and focused testing for one developer, with assumptions. Ask a follow-up to refine it.

An **AI sketch** is an approximate drawing made of native shapes and text. No code runs from the answer. Use **Capture After** once the UI changes, or open a saved result in the Add menu. Match the framing of the first selection. Drag the divider in **Compare**, or press the arrow keys with an empty draft. Choose **Zoom** for twice the detail, drag the image to pan and choose **Fit** to reset. Before and After show each capture on its own. Use **Copy Brief** for the review text and local paths.

## Privacy and limits

Captures remain in Screenshots. The review and up to 30 turns last for this desktop session. Copy a brief to keep it beyond logout. The assistant holds a small cache of resized, metadata-free previews. Reopen the originals if a preview expires. Private mode prevents online review. Codex needs a signed-in CLI in the account running the desktop. There is no fallback to another provider. Confirming shares both images if an After is present. The app does not modify source or install proposals.

## Source map

- [UIFix.swift](UIFix.swift) owns the session, menus, commands and confirmation. [Workspace.swift](Workspace.swift) draws the comparison and discussion with PacificNativeKit and the desktop editor.
- [Proposal.swift](Proposal.swift) bounds the request and validates the layout and estimate. [Capture.swift](../Capture.swift) supplies the desktop selection. The [assistant service](../../../host/ai/assistant_service.nai) reuses the reviewed images in memory.
- [uifix.svg](../../../icons/uifix.svg) supplies the U icon. The [desktop manifest](../../../Info.plist) lists the view and release details.

Build with the [Native desktop](../../../../docs/Native-install.md#source-installation). From the native directory, run the following checks. The last command uses a disposable Test Desktop and a synthetic Codex reply.

```sh
swiftc Swift/Apps/UIFix/Proposal.swift tests/UIFix.swift -o /tmp/ui-proposal && /tmp/ui-proposal
python3 -IB -m unittest discover -s tests -p test_ui_fix.py
PACIFIC_PILOT_VIEW=0 python3 -IB tests/ui_fix.py "$desktop" "$built" "$shots" 1 2
```
