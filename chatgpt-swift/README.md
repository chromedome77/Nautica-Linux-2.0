# ChatGPT Swift on WebKit

This updates local.nautica.ChatGPT, preserving the bundle name ChatGPT Swift.app and the custom icon. It appears as ChatGPT in search. This is an independent Swift client for chatgpt.com. Its website data is separate from the old Chromium engine and from OpenAI’s ChatGPT (Codex) desktop application. The app never imports credentials.

Use the installed Pacific Swift SDK and WebKitGTK 4.1. The offline source kit includes Engine from Tern-WebKit commit 6d803f1084e8afee56841e900a8fcb283075f53c and the signed Arch WebKitGTK package. The SDK and pacific-shell are retained in the Nautica release set. Build in a fresh directory with `./build.py Engine out`. From this repository use `./build.py ~/Projects/Tern-WebKit out`. The source hashes are checked before compiling. Only this conversion uses the strict WebKit adapter. The build also checks the runtime loader and refuses a Chromium dependency.

The original Swift UI and icon are adapted from Desktop 45a4f47. Existing HTTPS navigation, certificate checks, private storage and the single window remain. The strict web client blocks file transfers and device requests. Popups and sign-in challenges depend on WebKit and the site. The app requires Page sandbox and Internet only in Nautica app permissions. Recheck these for an updated bundle. No installer grants access.

Check the first result for ChatGPT in Spotlight. It should load the chat composer. Try Reload and New chat without sending a message. In a disposable profile with Page sandbox off, the permission guidance should appear. Keep the previous app separately until the new version is verified.
