# Connect Nautica AI

## Dictate a Codex prompt

In Nautica AI, select Codex and focus the draft. In Terminal, open a Codex chat first. In either window, choose **Edit → Dictate Prompt…** or press **⇧⌘D**. Choose **Start**, speak in English and press Return to finish. Esc cancels. Dictation ends after 30 seconds. Selecting another window during capture discards the recording.

Review the transcript and choose **Insert**. You can edit the prompt again before sending it yourself. Terminal checks the original tab and foreground program. It will offer to open Codex if the current tab is a shell. Dictation never submits a command, switches your AI provider or uses your clipboard.

The first download, if needed, is about 152 MB. It includes the [English base model](https://huggingface.co/ggerganov/whisper.cpp/blob/main/ggml-base.en.bin) and the Arch Linux whisper-cpp and ggml CPU packages. [The engine](host/media/voice_engine.nmedia) pins all three SHA-256 hashes, uses the CPU backend and keeps the files in the Dictation-1.9.5-2 folder under NauticaOS/Sources for offline use. Setup tests the model without opening an input. Microphone permission applies only to the requested utterance. The selected microphone is checked separately from system audio. The recording stays in memory, and local transcription works independently of Codex conversation mode. Normal AI sharing settings apply when you send the text.


## Connect a provider

In Native, open Settings → Nautica AI → Set Up AI. Choose where your requests go. Follow the three steps for that service. **Test Connection** sends a fixed “Ready” request. **Use This AI** applies the choice. Cancel keeps your previous choice. You can leave AI disconnected.

* **Claude** and **Codex** use the account already signed in through the respective terminal app. To sign in, open Terminal on the host and run `claude` or `codex`. Online requests may count toward usage limits. In Nautica AI chat, if the chosen service fails, the other signed-in service can receive the conversation before a local fallback.
* **Ollama** runs a verified model on this machine. The wizard can copy a download command. Run it on the host with Ollama running. Large models require substantial memory and disk space. The picker distinguishes Gemma 4 12B from Gemma 4 26B QAT (`gemma4:26b-a4b-it-qat`) by their exact installed tags.
* **LM Studio** needs a loaded chat model. Start the Developer server on port 1234. Pacific uses the first available non-embedding model on the local server.
* **Other workflow** uses a compatible chat completions server. For an existing tool with a different interface, run an adapter that accepts the same JSON. In your host account create `~/.config/pacific/ai.json`, for example

```json
{"base_url":"http://127.0.0.1:8080/v1","model":"my-local-model"}
```

Use HTTPS for remote servers. HTTP works only on loopback IPs. A workflow can read an optional bearer token from the host service environment variable `PACIFIC_AI_TOKEN`. Keep credentials out of URLs, documents and prompts. Consider who controls the server and where it forwards requests. Pacific treats a custom workflow as online.

## What an app shares

Finder drafts a request containing the file type. Review it before sending. Calculator handles numeric expressions, graphs and study examples locally. Asking for tutoring can send the current question, previous math exchange and the selected tape line, study example or graph formulas to the chosen provider. Use a local provider for private data. Calculator asks for missing information and gives two reminders for unrelated requests. On the third unrelated request replies pause until a math question arrives. Chat can include computer facts, relevant memories and previous turns. Review those switches in Settings. Nautica AI formats Markdown headings, bullets, emphasis and code in replies. **Copy** keeps the original message. Pacific does not install or execute generated code.

## Inspect and test an app

Six color themes (System Settings › Nautica AI › Color theme) tint the page, bubbles, buttons, history and approval cards in light and dark. Graphite is the desktop's own gray. **You** and **Nautica Assistant** identify the speakers. The model picker and sharing line identify the selected provider.

### Check a build locally

Choose **AI Tools → Inspect App Build** or type `/inspect Tern`. Enter the name of an app in Applications. The inspector reads bundle metadata, imported symbols and linked libraries without starting the app. If an executable staged under the matching Projects folder is identical, the inspector checks a short list of build and UI files for known identifiers and gives line numbers. A staged match cannot prove that source files have stayed unchanged. The command runs locally without a provider and stays out of saved chat history.

With Computer facts enabled, a normal chat question about a named app’s technology or a problem can include these findings. A follow-up about “it” can use the previous question to identify the app. Questions about disk space can include measured totals for selected home folders. These checks share summaries without source text, document names or absolute paths. Turn off Computer facts to exclude automatic checks. Private mode and public research exclude them too.

### Test a visible window with Codex

1. Open the app in a regular window. Keep it fully visible. Hide private information, including anything that might appear during the test.
2. Choose **Codex** in Nautica AI. Describe the test in the message field, then choose **AI Tools → Test an App**. You can also type `/testapp Test the 7 key and check the display` and press Send. If desktop access is off, the prompt opens Software Update where you can review **Let AI use this desktop**.
3. Choose the open window and review the sharing prompt. **Allow Test** sends your question and successive pictures of the window area to Codex. The pictures can include anything covering that area. No other provider is used. This can use your online allowance. The window test excludes ordinary history, computer facts and attachments and is not saved in chat history.
4. Watch the top bar. The assistant can move the pointer, scroll or wait. **Click Once** authorizes one marked click. Check the actual target before approving it. A click can change the app. **Stop** ends the test without undoing previous steps or withdrawing data already sent. Changing focus, moving the window or revoking permission can also stop it.
5. The assistant checks a fresh picture after each step. The result shows the observed evidence, actions and picture count. A test allows up to five steps in three minutes. Keyboard input, commands and unattended clicks are unavailable. Some apps, full-screen windows and sessions without a compatible window server cannot be tested.

The installed Assistant directory holds SOUL.md and the app-inspection, troubleshooting and app-test skills. The host selects these packaged instructions. A model response, downloaded file or project note cannot install a skill or grant desktop access.

## Write and design in Editor

**Code Tools** sends the language, a flag that distinguishes a whole document from a selection, the displayed source and your request. **Ask About Code** can only show an answer. **Edit Code with AI** requires exact, unique, non-overlapping replacements. A free-form answer stays in the review. Editor checks Python syntax and parses whole JSON documents. It never runs generated code. Review other languages and the behavior of all proposed changes yourself.

**Commit Changes** stores a private copy before applying an edit. A backup failure leaves the document unchanged. Editor retains one pre-commit copy for each of up to 64 recent documents in the account’s Editor Backups directory. Use **Edit → Restore Previous Version** to recover it. Save separately to write a file.

Use **Writing Tools → Edit with AI** to describe a change. On a blank page choose **Write with AI**. Select a passage to share just that passage. Without a selection the review shows the entire document. **Write at Cursor** sends only the request. The request and source together can use up to 3,500 UTF-8 bytes. For a longer file, select a smaller part. The four preset rewrites work on selected text.

Choose **Design HTML** to turn text into a new unsaved HTML document or design a page from scratch. In HTML mode use **AI Design** to revise the page, replace selected markup or insert a component at the cursor. **Preview** renders the proposed page offline with scripts disabled. **Back to Review** returns to the source comparison. Review generated code before using it elsewhere.

Check the provider and source before choosing **Generate** or **Send Online**. Writing requests use only the chosen provider without chat history, attachments or computer facts. **Edit Request** lets you change the prompt before trying again. Cancel leaves the document alone. Inserting or replacing is one Undo step. Save separately when ready.

## Connect another app

Run `python3 -I /usr/lib/pacific-native/ai_bridge.py list` to list model IDs. Ask the person to select one, show the content and destination, and get their approval. Send one JSON object to standard input per invocation.

```sh
printf '%s' '{"model":"lmstudio","task":"test","text":"Ready"}' | python3 -I /usr/lib/pacific-native/ai_bridge.py
```

Use `test` to check connectivity, `chat` for one question, `graph` for a graph request, `study` for an editable worksheet or graph, or `tutor` for a math explanation. For editing use `proof`, `phrase`, `short` or `formal`. Remote writing requires explicit consent and the matching `review-` prefix. Limit text to 3,500 UTF-8 bytes. Check the returned `error` before showing `text`. The bridge does not include account history or computer facts. It accepts no file names as instructions, URLs to contact or tools to run. A client must treat all returned text as untrusted.

## Pending Work

Open **File → Pending Work** in Nautica AI, click **Pending Work** beside the model picker, or enter `/pending`. No provider is required. This local list is shared by the account’s Codex and Claude sessions and the desktop assistant. **Software Update** opens the separate patch review. Recording a patch never installs or approves it.

- **Add** an audit finding, fix, patch, handoff or check. Pick a row for its details. Use **Update** for the next step and **Blocked** for an obstacle. Keep the project, branch or worktree reference and the next check together. Avoid secrets and private conversations.
- **Complete** asks for verification evidence. **Completed** keeps prior results available to reopen. If another session updates the item first, refresh and read the latest note before trying again.
- **Discuss** prepares a draft from that one item. Review the draft and provider before pressing Send. Normal chat history, facts, sharing and fallback settings then apply. The list itself stays outside chat history and model prompts. Chat providers including Ollama get guidance about this workflow. They cannot change the list or run patches. Review their suggestions and record the next step yourself.

On the host, `pacific-native work` lists open and blocked items, `pacific-native work list --completed` shows closed items and `pacific-native work history 7` shows every revision of item 7. Use `pacific-native work --help` for commands and `pacific-native work --json list` for structured output. Updates require the displayed revision. The store is private to this account at `~/.local/state/pacific-native/work.sqlite3` and independent of chat retention. It does not sync across computers or scan chat transcripts.

## AI Tools and reports

For a public troubleshooting question, choose Codex web research and start with **Doctor**. Use a public component name, version and symptom. Keep private material out of the question. Common hardware and software terms also trigger this mode. It requests the official domain filter from the Codex search client, requires direct HTTPS citations to approved hosts and blocks unexpected links. The general public search remains available for other subjects.

Search results are untrusted. Suspected attempts to instruct the assistant produce a warning in chat. The blocked reply is withheld from reports and history without retrying another provider. Try a different official source and verify the finding independently. The provider has already received the question. Nautica checks returned text and citations and relies on the provider to recognize instructions inside retrieved pages. It cannot independently inspect every search result or redirect. A valid citation alone does not establish accuracy.

### Illustrated answers

Choose **Codex**, then **AI Tools → Illustrated answer**. Pick a style and type your question. To illustrate an earlier answer, choose **Illustrate** beside it. Review the editable draft before sending. Select part of the answer first to use just that passage.

| Style | Try a question |
| --- | --- |
| Illustration | `/image What would a coral reef look like at night?` |
| Cartoon | `/cartoon Why do socks stick together after drying?` |
| Diagram | `/diagram How does a bicycle pump move air into a tire?` |
| Academic graph | `/plot Plot displacement in cm against time in seconds for (0, 4), (1, 0), (4, -4).` |

Choose **Send**. Check **Include a written explanation** for a short answer alongside the figure, or leave it off for the visual alone. Choose **Create** to send only the draft text to Codex. A copied question or answer is part of that draft. Computer facts, other turns and attachments stay out of the request. Private mode blocks it. Illustrated requests stay out of saved chat history. Codex may retain generated files and charge against your image allowance for artwork.

The figure opens in a separate window while you’re in chat. Click the thumbnail or **Pop Out** to reopen it. Press Space to hide or show the explanation, use the arrow keys to scroll and Escape to close. **Save to Pictures** keeps the full PNG without the optional explanation. New Chat dismisses the figure. A temporary cache holds up to six pictures until you clear chat history or sign out.

Academic graphs use numeric coordinates from Codex. Nautica draws the axes, labels and up to four line or scatter series locally. Include the data or equation, range and units in the draft. The source line identifies the basis reported by the model. Use **Copy Data** to paste the plotted values into a spreadsheet and check them against the original before relying on them.

### Charts and reports

Ask for a report and name a destination in your message. For example, “Provide an HTML report to my Desktop showing the related processes” saves **Desktop/Nautica Report.html**. “Save this to Downloads/Results.pdf” exports the previous answer in the same chat. Use quotes around paths with spaces, such as “Documents/Team Reports/Today.html”. The folder must already exist in Nautica. If a name is taken, Nautica adds a number. If you need to choose a destination, use **Save As…**. Cancel leaves the preview available.

Chat shows the saved path after the write succeeds. **Show in Finder** selects the file. **Preview** opens the report inside Nautica AI. The local exporter creates a self-contained HTML page with readable tables, lists and headings. Provider text cannot run scripts or choose a destination. Supported formats are HTML, PDF, Markdown and plain text. An export without a format defaults to PDF.

Use `/chart ` followed by a question with comparable values. Switch between **Bars**, **Line** and **Table** directly in the reply. Hover over a point for the label and amount. For the daily records in **AI Tools → Extensions → Computer facts** (or `/facts`), choose a measurement above the chart. A dash indicates a missing reading. The chart uses the figures supplied by the service. Check model-generated figures against the source.

In Nautica AI, choose **AI Tools** beside the message field. Use **Prepare report** or **Include a chart** for the next question. The shortcuts are `/report ` and `/chart ` followed by a question. The provider must supply comparable numeric values for a chart. Preview opens the native reader. Scroll or use the arrow and page keys. Choose HTML, PDF, MD or TXT, then Save. Reports saved from the preview go to the Native Documents folder under a new name. Save As lets you choose a different folder. A missing Documents folder opens the same chooser. PDF is also suitable for printing in a PDF viewer.

**Settings → Nautica AI → Intelligence** chooses the depth and chart preference. Automatic requests deeper reasoning on security, investigation and report questions. Codex supports reasoning effort and opt-in web research. The public search starts without previous turns, attachments, memories or computer facts. Only enter information suitable for a public search. Ollama streams locally when supported. Stop discards a late reply. Some providers may finish requests already sent.

Choose **Attach…**, paste a screenshot with **⌘V** or **Ctrl+V**, or drag up to five files onto the chat. The Downloads grid in the Dock has an **Images** filter. You can drag a photo straight from there into Nautica AI. Images in shared folders are available while sharing is enabled.

Check the image and text, then choose **Use in chat** or press Return to attach the image once. For multiple images, click a thumbnail or use the left and right arrows. Select **Codex** in chat to share the images. Check the attachment line, type your question, choose **Send**, then confirm with **Send Online**. Codex receives the resized pictures shown in the preview even when local text recognition is unavailable. Other providers receive only the file descriptions and extracted text. Look for relevance warnings based on shared words. An unrelated file may still be relevant, or vice versa. Check it yourself. Click the attachment line to detach it. Review any sensitive data first. Replies may include excerpts. Remembered answers are searchable and can be sent on a later chat turn. Private mode requires a local provider and excludes chat retention and automatic computer facts.

Supported files include plain UTF-8 documents, CSV, logs, PDF text from the first 25 pages, DOCX, the first XLSX sheet, PNG, JPEG, WebP and AVIF. The file limit is 16 MB each and images can contain up to 16 million pixels. Previews use excerpts. Local readers run in a separate namespace without network or home access. Poppler reads PDF, python-defusedxml reads Office files, Pillow prepares pictures and Tesseract with language data enables OCR. TShark from wireshark-cli summarizes up to 15,000 frames of an existing PCAP or PCAPNG locally, including protocol counts, observed destination ports and possible retransmissions. With only libpcap installed, the basic reader groups frames by transport and counts observed ports. No packet payload goes to chat.

## Router Kit v1

Choose **Settings → Nautica AI → Extensions → UniFi Network · UDR7 → API key…**. Enter the private IP of the console and a local Network integration key with the least access available. Test Connection only checks reads. Save repeats the check before storing the key with Secret Service through libsecret. For a self-signed certificate, read its SHA-256 fingerprint and compare it through a trusted console connection before clicking Matches console. Remove disconnects the extension and deletes its keyring entry. A changed address or certificate requires a new connection. Site Manager is optional, has its own key, uses only api.ui.com and requires a trusted certificate. Use keys scoped to a single site. Never put a key in a chat or document.

**AI Tools → Extensions** offers local snapshots. Review available fields before choosing Use in chat. Counts cover the site. The client-type and disabled-policy breakdowns cover at most 100 records each. The ISP view shows recent five-minute samples. Unsupported or inaccessible capabilities can be missing. The adapter does not change the router, authorize clients or receive live UniFi threat logs.

The installed `router_kit.py` contains the versioned Python adapter contract and the two working adapters. Register a reviewed adapter in ADAPTERS with a stable ID, name, fixed prefix, full-match read path pattern and an inspect(read) function. It returns a text summary and up to ten pairs of label and nonnegative value. The host owns transport, time and byte limits, key storage, and certificate checks. Keep extracts free of secrets, payloads and device identifiers. Add its settings and read actions to AIExtensions.swift and Assistant.swift. This is a source SDK. The service does not import code from user-writable extension folders.

A provider can be tested without a key or network.

```python
from router_kit import network, Problem
def sample(path):
    if path == "/sites": return {"data":[{"id":"sample"}]}
    if path.endswith("/clients?limit=100"): return {"data":[{"type":"WIRED"}]}
    raise Problem("Unavailable")
assert network(sample)[1] == [("Wired", 1)]
```

## Activity and protection

Open **AI Tools → Activity and alerts** to filter and search the local database. Chat History can reopen a conversation. The report library includes bookmarks and generated reports when Remember conversations is on. The daily report is opt-in and runs on the first facts collection after 8 AM while signed in. Forget conversations removes chats, report copies, bookmarks, interaction metadata and saved network summaries. Forget Everything also clears collected evidence. Neither deletes exported files, saved keyring credentials or the separate Pending Work database. Talk records, interaction metadata, reports and bookmarks expire after 400 days. System events expire after 800 days. Security watch also caps its evidence at the latest 5,000 groups. Pausing chat history leaves security monitoring independent.

The security alerts switch controls a local check about every 12 seconds while Native is running. It uses journal records visible to this account, including recognized SSH successes and failures, remote PAM failures and UFW blocks. Forty logged non-announcement blocks in a minute, or at least twenty new TCP listen overflows or SYN cookies between samples, flag possible pressure. These are heuristics. A busy service can trigger them, and restricted or rate-limited logs may miss incidents. Repeated warnings share a ten-minute cooldown. Accepted remote logins have their own cooldown. Click a notice to open Critical locally. The monitor sends nothing to a model.

**LAN honeypot** is opt-in for one hour on a trusted private IPv4 LAN. It listens on TCP 49273 without changing the firewall or reading data. Three completed connections from the same eligible peer in one minute trigger immediate resets for that peer on the decoy for 15 minutes. This does not identify a person. Review the source before extending a block to other services. Block 15 min requires Pacific Admin and nftables, drops new incoming TCP from that peer to the selected local address, and exempts ports 22, 3389 and 5900 and existing connections. It cannot block the gateway or local address. The timed set entries expire automatically. A blocked firewall port can prevent contacts. Stop the decoy before changing networks. The reader never requests passwords or sends traffic back to test a peer.

## Review firewall and sign-in activity

Ask “Do these blocked connections line up with failed sign-ins?” with **Use facts about this computer** on. The Assistant compares the latest 24 hourly buckets with the previous six periods. The current hour is partial. Missing logs, retries and duplicate authentication records affect the counts. A port number suggests a service but cannot identify it. A remembered device name might refer to an old address.

**Show Facts** and **System health** show the local evidence. The daily briefing also includes recent links between events. A source trying ten or more targets in one hour, or three or more addresses trying the same target, gets a closer look. These are review thresholds. They cannot establish intent. The Assistant looks for matching source addresses, likely services, new listeners, failures across accounts, lockouts, and remote acceptance within ten minutes of a failure. It labels weaker links like administrator activity within five minutes of a remote sign-in or a crash soon after a package change. Watch records are samples. Only the latest 4,096 relevant events enter this comparison.

Sign-in details distinguish console, loopback, remote source, administrator check and unknown origin. A local program can run inside a remote session. Only a recorded address identifies a network peer. Unknown usernames are withheld because people sometimes enter a password in that field. The Assistant neither captures nor recovers password values.

### Check public sources

Network reviews include dated offline references. With Codex, choose **Check online…** on the latest review to refresh the evidence. To make future checks automatic, use the checkbox or **System Settings → Nautica AI → Responses → Check firewall questions online with Codex**. Live research starts off. An eligible chat may use one extra Codex request on a cache miss. Only a fixed, general subject goes to web research. The separate answer uses the usual masked chat context with web search disabled. Private mode, other providers, attachments and questions without computer facts never trigger this extra search. No network probes or firewall changes are performed.

With **Remember conversations** on, **Library** records the public findings with their source and date when the chat is saved. Later reviews can reuse the same topic for seven days. Check online forces a fresh look. Deleting the originating chat also deletes its research report. Turning off history prevents new saves and reuse of those reports. A failed lookup can fall back to offline references. Unsafe results or unapproved citations block the response.

## Security reports

Choose **Security audit** in Nautica AI or type `/audit`. Settings → Nautica AI → Security reports has **Run Audit** and the weekly switch. With weekly reporting on, Native checks after login, then checks the due time hourly. One missed report is caught up. Saved weekly reports and a single desktop notice are independent of chat memory and daily briefings. The next weekly report is due seven days after the last successful weekly run. Pausing weekly reports keeps your library intact.

Checks use local package metadata, kernel and firmware state, service status, file modes, app grants and recorded alerts. No live vulnerability feed, probing, repairs or model calls run on a timer. Only statuses, counts and recommendations are saved. Unknown means evidence was unavailable. A difference can be an intentional configuration change. Compare with the last saved report. On-demand previews follow the chat memory and private-mode switches. Use **Save** to export or **Explain…** to draft a question for the selected model. Review the draft and destination before sending.

## Changes that wait for approval

Ask for a setting or an app permission in your own words. The answer ends in a card that shows the present and the new value. **Approve** applies it, **Decline** leaves everything alone, and **Undo** appears when the change can be put back. Wider app access (Downloads, personal files, the whole account) opens Pacific Admin's password window. Nautica AI never sees the password.

The model only proposes. [change_requests](host/ai/change_requests.nai) accepts one line per answer, checks it against the settings and permissions that exist, and requires that your own message asked for a change and named the app. Attachments, web research, reports and system facts can't start a request. [ChangeRequest.swift](Swift/Apps/Assistant/ChangeRequest.swift) writes the card in the desktop's words, and the owner of the setting or permission applies it and reads it back. An app that changed while the card was open keeps its earlier access.

No list is written down twice. Permissions and their values come from the app service, settings from the catalogue, and what the desktop holds itself (accent, Dock, brightness) travels with the question, with its present value. Addresses and account names still leave the computer only as stand-ins. The model is told that they are real values, and the answer shows the real ones.

Volume, Wi-Fi, Bluetooth, displays, accounts and the firewall open their Settings page instead. Test the cards with `python3 -IB tests/change_requests_window.py /path/to/Desktop /path/to/Native evidence '[["Turn on dark mode","dark"]]'`.
