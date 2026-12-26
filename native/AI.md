# Connect Nautica AI

In Native, open Settings → Nautica AI → Set Up AI. Choose where your requests go. Follow the three steps for that service. **Test Connection** sends a fixed “Ready” request. **Use This AI** applies the choice. Cancel keeps your previous choice. You can leave AI disconnected.

* **Claude** and **Codex** use the account already signed in through the respective terminal app. To sign in, open Terminal on the host and run `claude` or `codex`. Online requests may count toward usage limits. In Nautica AI chat, if the chosen service fails, the other signed-in service can receive the conversation before a local fallback.
* **Ollama** runs a verified model on this machine. The wizard can copy a download command. Run it on the host with Ollama running. Large models require substantial memory and disk space.
* **LM Studio** needs a loaded chat model. Start the Developer server on port 1234. Pacific uses the first available non-embedding model on the local server.
* **Other workflow** uses a compatible chat completions server. For an existing tool with a different interface, run an adapter that accepts the same JSON. In your host account create `~/.config/pacific/ai.json`, for example

```json
{"base_url":"http://127.0.0.1:8080/v1","model":"my-local-model"}
```

Use HTTPS for remote servers. HTTP works only on loopback IPs. A workflow can read an optional bearer token from the host service environment variable `PACIFIC_AI_TOKEN`. Keep credentials out of URLs, documents and prompts. Consider who controls the server and where it forwards requests. Pacific treats a custom workflow as online.

## What an app shares

Finder drafts a request containing the file type. Review it before sending. In TextEdit, select a short passage and use Writing Tools. For remote models choose **Send Online**. Check the result before replacing. Calculator sends graph instructions. Chat can include computer facts, relevant memories and previous turns. Review those switches in Settings. A generated reply is text. Pacific does not install or execute generated code.

## Connect another app

Run `python3 -I /usr/lib/pacific-native/ai_bridge.py list` to list model IDs. Ask the person to select one, show the content and destination, and get their approval. Send one JSON object to standard input per invocation.

```sh
printf '%s' '{"model":"lmstudio","task":"test","text":"Ready"}' | python3 -I /usr/lib/pacific-native/ai_bridge.py
```

Use `test` to check connectivity, `chat` for one question or `graph` for a graph request. For editing use `proof`, `phrase`, `short` or `formal`. Remote writing requires explicit consent and the matching `review-` prefix. Limit text to 3,500 UTF-8 bytes. Check the returned `error` before showing `text`. The bridge does not include account history or computer facts. It accepts no file names as instructions, URLs to contact or tools to run. A client must treat all returned text as untrusted.

## Pending Work

Open **File → Pending Work** in Nautica AI, click **Pending Work** beside the model picker, or enter `/pending`. No provider is required. This local list is shared by the account’s Codex and Claude sessions and the desktop assistant. **Software Update** opens the separate patch review. Recording a patch never installs or approves it.

- **Add** an audit finding, fix, patch, handoff or check. Pick a row for its details. Use **Update** for the next step and **Blocked** for an obstacle. Keep the project, branch or worktree reference and the next check together. Avoid secrets and private conversations.
- **Complete** asks for verification evidence. **Completed** keeps prior results available to reopen. If another session updates the item first, refresh and read the latest note before trying again.
- **Discuss** prepares a draft from that one item. Review the draft and provider before pressing Send. Normal chat history, facts, sharing and fallback settings then apply. The list itself stays outside chat history and model prompts. Chat providers including Ollama get guidance about this workflow. They cannot change the list or run patches. Review their suggestions and record the next step yourself.

On the host, `pacific-native work` lists open and blocked items, `pacific-native work list --completed` shows closed items and `pacific-native work history 7` shows every revision of item 7. Use `pacific-native work --help` for commands and `pacific-native work --json list` for structured output. Updates require the displayed revision. The store is private to this account at `~/.local/state/pacific-native/work.sqlite3` and independent of chat retention. It does not sync across computers or scan chat transcripts.
