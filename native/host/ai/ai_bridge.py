"""Text-only interface for Pacific AI and desktop clients. Configuration belongs to the account, never a document."""
from http.client import HTTPConnection, HTTPSConnection, HTTPException
from pathlib import Path
from urllib.parse import urlsplit
import json
import os
import sys

CONFIG = Path.home()/".config/pacific/ai.json"


def settings(provider):
    if provider=="lmstudio":
        return "http://127.0.0.1:1234/v1", None
    from host.core.safety import bounded_file
    try:
        data=json.loads(bounded_file(CONFIG,8192))
        url, model=data["base_url"],data["model"]
        parts=urlsplit(url)
        if not isinstance(url,str) or not parts.hostname or parts.username is not None or parts.query or parts.fragment:
            raise ValueError
        if parts.scheme!="https" and not (parts.scheme=="http" and parts.hostname in ("127.0.0.1","::1")):
            raise ValueError
        if not isinstance(model,str) or not model.strip() or len(model)>200 or not model.isprintable():
            raise ValueError
        return url.rstrip("/"),model
    except (KeyError,OSError,ValueError,TypeError,AttributeError,RecursionError):
        raise ValueError("Configure base_url and model in ~/.config/pacific/ai.json") from None


def complete(provider, messages, *, max_tokens=1536):
    base,model=settings(provider)
    url=urlsplit(base)
    headers={"Content-Type":"application/json"}
    if provider=="workflow" and os.environ.get("PACIFIC_AI_TOKEN"):
        headers["Authorization"]="Bearer "+os.environ["PACIFIC_AI_TOKEN"]
    def call(route, body=None):
        channel=HTTPSConnection if url.scheme=="https" else HTTPConnection
        conn=channel(url.hostname,url.port,timeout=60 if body else 3)
        try:
            conn.request("POST" if body else "GET",url.path+route,json.dumps(body).encode() if body else None,headers)
            reply=conn.getresponse()
            if reply.status!=200:
                raise ValueError
            raw=reply.read(131073)
            if len(raw)>131072:
                raise ValueError
            return json.loads(raw)
        finally:
            conn.close()
    if model is None:
        # LM Studio exposes local models at /v1/models. Never pick a vector model for text.
        model=next((row["id"] for row in call("/models")["data"] if isinstance(row.get("id"),str)
                    and row["id"] and "embed" not in row["id"].casefold()),None)
        if not model:
            raise ValueError
    response=call("/chat/completions",dict(model=model,messages=messages,stream=False,max_tokens=max_tokens))
    choice=response["choices"][0]
    message=choice["message"]
    if choice.get("finish_reason")!="stop" or message.get("role")!="assistant" or message.get("tool_calls") or message.get("function_call"):
        raise ValueError
    return message["content"]


def main():
    sys.path.insert(0,str(Path(__file__).resolve().parents[2]))
    from host.ai import assistant_service as service
    if sys.argv[1:]==["list"]:
        print(json.dumps(list(service.answerers())))
        return
    if sys.argv[1:]:
        sys.exit("Use ai_bridge.py list or provide one JSON request on stdin.")
    try:
        raw=sys.stdin.buffer.read(16385)
        if len(raw)>16384:
            raise ValueError
        data=json.loads(raw)
        if not isinstance(data,dict) or set(data)!={"model","task","text"} or data["task"]=="facts":
            raise ValueError
        packet=dict(data,id=1,session=1,facts=False,keep=False)
        print(service.Controller().handle(json.dumps(packet),lambda:False))
    except (ValueError,TypeError,KeyError,RecursionError):
        print(json.dumps({"error":"Use model, task and text only. Choose a provider with list."}))
        sys.exit(2)


if __name__=="__main__":
    main()
