#!/usr/bin/python3
"""Deterministic protocol peer. It never executes a command or contacts a service."""
import sys, time, json, os
from pathlib import Path

home = os.environ["HOME"]
def count(key):
    path = Path(home)/key
    path.write_text(str((int(path.read_text()) if path.exists() else 0) + 1))

count("launches")
cwd = home + "/Documents"
loaded = None  # As in the real server, a loaded thread keeps its sandbox until it is unsubscribed.
chat = dict(id="local", name="Review the project", cwd=cwd, preview="Project review")
turn = dict(id="t1", status="inProgress")
msg = dict(id="a1", type="agentMessage", text="The docs describe the command line tools.")
user = dict(id="u1", type="userMessage", content=[dict(type="text", text="What is documented?")])

def send(**obj):
    print(json.dumps(obj, ensure_ascii=False), flush=True)

def event(name, **kwargs):
    send(method=name, params=dict(threadId="local", **kwargs))

def complete():
    event("turn/completed", turn=dict(id="t1", status="completed"))

assert sys.argv[1:] == ["app-server", "--stdio"]
for line in sys.stdin:
    obj = json.loads(line)
    method = obj.get("method")
    params = obj.get("params", {})
    rid = obj.get("id")
    response = {}
    if method == "initialize":
        if (Path(home)/"fail-init").exists():
            sys.exit(0)
        assert params["clientInfo"]["name"] == "pacific_codex"
        response = dict(userAgent="codex-test")
    elif method == "initialized":
        continue
    elif method == "account/read":
        response = dict(account={"type": "chatgpt"}, requiresOpenaiAuth=True)
    elif method == "thread/list":
        assert params["currentAccountOnly"]
        response = dict(data=[chat], nextCursor=None)
    elif method == "thread/read":
        assert params["threadId"] == "local"
        tools = [dict(id=f"cmd{i}", type="commandExecution", status="completed",
                      command=f"swift test --filter Case{i}", aggregatedOutput="All assertions passed.\n"*70)
                 for i in range(int(os.environ.get("TEST_COMMANDS", "0")))]
        response = dict(thread=dict(**chat, turns=[dict(items=[user, *tools, msg])]))
    elif method in ("thread/resume", "thread/start"):
        assert params["sandbox"] in ("read-only", "workspace-write")
        assert params["approvalPolicy"] == "on-request"
        assert params["approvalsReviewer"] == "user"
        mode = "readOnly" if params["sandbox"] == "read-only" else "workspaceWrite"
        if method == "thread/resume" and loaded:
            mode = loaded
        loaded = mode
        response = dict(thread=chat, sandbox={"type": mode}, approvalPolicy="on-request", approvalsReviewer="user")
    elif method == "thread/unsubscribe":
        assert params["threadId"] == "local"
        response = dict(status="unsubscribed" if loaded else "notLoaded")
        loaded = None
    elif method == "turn/start":
        content = params["input"]
        text = content[0].get("text", "")
        if text.startswith("Compare ✓"):
            assert len(content) == 3
            assert json.loads(text.split("Attached local files: ")[1]) == [cwd + "/Report 01.pdf"]
            span = content[0]["text_elements"][0]["byteRange"]
            assert text.encode()[:span["start"]].decode() == "Compare ✓"
            assert span["end"] == len(text.encode())
            assert content[1] == dict(type="localImage", path=cwd + "/Screenshot 1.png")
            assert content[2] == dict(type="image", url="data:image/png;base64,AQID")
        count("sends")
        if text == "disconnect":
            sys.exit(0)
        if text == "delayed":
            time.sleep(.15)
        send(id=rid, result=dict(turn=turn))
        event("turn/started", turn=turn)
        event("item/started", turnId="t1", item=dict(id="u-"+str(rid), type="userMessage", content=params["input"]))
        if text in ("stop", "delayed", "stuck"):
            continue
        if text == "approve":
            send(id="approval", method="item/commandExecution/requestApproval",
                 params=dict(command="git status --short", cwd=cwd, threadId="local", turnId="t1"))
            continue
        if text == "edit":
            event("item/started", turnId="t1", item=dict(id="change", type="fileChange",
                  changes=[dict(path="hello.swift", diff="+print(42)")]))
            send(id="edit", method="item/fileChange/requestApproval",
                 params=dict(itemId="change", threadId="local", turnId="t1"))
            continue
        sentence = "A native reply ✓. This was streamed from the offline test server."
        reply = "a-" + str(rid)
        event("item/started", item=dict(id=reply, type="agentMessage", text=""), turnId="t1")
        for word in sentence.split(" "):
            event("item/agentMessage/delta", itemId=reply, turnId="t1", delta=word + " ")
            time.sleep(.22 if text == "slow" else .015)
        event("item/completed", item=dict(id=reply, type="agentMessage", text=sentence), turnId="t1")
        complete()
        continue
    elif method == "turn/interrupt":
        count("interrupts")
        if text == "stuck":
            continue
        assert params["turnId"] == "t1"
        send(id=rid, result={})
        event("turn/completed", turn=dict(id="t1", status="interrupted"))
        continue
    elif method is None and rid in ("approval", "edit"):
        answer = obj["result"]["decision"]
        assert answer in ("accept", "decline")
        event("item/completed", turnId="t1", item=dict(id="response-"+str(rid), type="agentMessage", text="Decision received · " + answer))
        complete()
        continue
    else:
        send(id=rid, error=dict(code=-32601, message="unexpected client method"))
        continue
    send(id=rid, result=response)
