# Pacific Codex

A Swift client for the Pacific desktop. The blue **Pacific Codex** shortcut and the `pacific-codex` command launch it. The original **Codex** shortcut still opens OpenAI's desktop app. This client is a standalone window on the main Pacific desktop. The isolated Pacific Native renderer has its own application registry.

## Start a chat

1. Choose a folder or open a recent local thread. Opening history reads the conversation. Sending a message resumes it.
2. Type in the bottom editor. Press Return or click **Send**. Shift+Return adds a line. Without a folder, **Send** asks for one first and keeps your text. **Stop** interrupts the current turn. A draft can be typed while another reply streams.
3. New chats start read-only. **Edit workspace** lets Codex write inside the chosen workspace under the workspace sandbox. The server can request extra access, including approval for individual commands. Check the command, folder or patch before choosing **Allow once**. Choose **Decline** to refuse. Additional permission grants are declined. Unsupported interactive tools may require the official client.
4. **Show all** returns to recent threads from all folders. Search filters the loaded titles. **Load more** fetches the next page. **Copy** copies a message to the clipboard.

The client uses the local CLI account and the CLI's configured model. If required, run `codex login` in Terminal and choose **Reconnect**. Local threads can also appear in other clients. Avoid simultaneous edits to a single checkout. Closing the app ends the local app-server connection. Unsaved drafts are kept in memory only.

## Long chats and recovery

The **Commands** button shows successful commands and remembers your choice. Failed commands and file changes stay visible. Use **Show output** for an individual command or **Show earlier messages** to expand the latest 24 entries. The view keeps a rolling history of about 160 entries.

After a lost connection the client retries the local connection after 1, 3 and 10 seconds. A minute of stable connection restores the retry budget. **Reconnect** starts a fresh set of attempts. The app never automatically resends your prompt. If a request was interrupted, check the saved conversation before sending again.

**Stop** works during startup. Once a turn has been requested, the app asks the server to interrupt it as soon as its ID arrives. After 10 seconds without confirmation the client disconnects and warns you. Work already performed may remain.

## Build and test

The Arch environment here has Pacific Swift 6.4.4, the Pacific SwiftUI and AppKit libraries, and Codex CLI 0.179.0. The client prefers the runtime under ~/.local/lib/pacific-native/runtime and falls back to /usr/bin/codex. After upgrading the CLI, use `pacific-native tools` to refresh the private runtime, then restart the client.

- `./build.sh` compiles Build/PacificCodex.
- `./Tests/run.sh` checks history, drafts, streamed replies, interruptions and review decisions with an isolated fake server. It sends no prompts to OpenAI.
- `swiftc Tests/CodexProbe.swift -o Build/CodexProbe && ./Build/CodexProbe` tests a real local handshake with a disposable empty profile. Run after building the project.
- `./install.sh` rebuilds and installs the binary, command, icon and shortcuts in your account.

The [Codex App Server protocol](https://learn.chatgpt.com/docs/app-server) connects Swift to a child process through newline-delimited JSON on standard input and output. The server handles account access, model requests and local tools. Generate matching schemas with `codex app-server generate-json-schema --out Build/schema`. Sources/AppServer.swift owns the pipes. Sources/Session.swift handles protocol events, batches streamed text and checks the requested sandbox before a turn starts. Sources/PacificCodex.swift renders the window.

## Scope

This first version handles local text chats with attached images and local files, and shows commands, short output excerpts and changed paths. It displays the most recent 60 turns, capped at 160 entries when opening history. It does not implement every feature of the official desktop client, including cloud tasks, rich Markdown, a plugin manager or the full diff viewer. Model and network response times remain separate from local UI performance.
