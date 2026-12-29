"""Per-request GPU budget. No resident model, network listener or global Ollama settings."""
from http.client import HTTPConnection, HTTPException
import json
import socket
import subprocess
import threading
import time
import gpu
import weights

LARGE="gemma4:26b-a4b-it-qat"
SMALL="gemma4:12b"
NEED_LARGE=13824
NEED_SMALL=11264
RESERVE=2048
LAYERS=20
HOST=("127.0.0.1",11434)

def decide(reading,small_only=False):
    if not reading["known"]:return "","VRAM unavailable. Local models are waiting.",True
    free=reading["free"]
    if free<NEED_SMALL:return "","Low VRAM. Both models are waiting.",True
    if reading["steam"]:return SMALL,"Steam is active. The 26B model is off.",False
    if reading["busy"] or reading["util"]>=45:return SMALL,"Graphics in use. The 26B model is off.",False
    if free<NEED_LARGE:return SMALL,"Low VRAM for 26B. Using 12B.",True
    if small_only:return SMALL,"Using 12B for this request.",False
    return LARGE,"GPU available for 26B with system RAM.",False

def meter(s,small_only=False):
    if not s["local"]:
        s["compute"]=dict(model="",free=0,total=0,low=False,reason="Gemma is off.")
        return ""
    reading=gpu.sample()
    model,reason,low=decide(reading,small_only)
    s["compute"]=dict(model=model,reason=reason,low=low,free=reading["free"],total=reading["total"])
    return model

def warn(s,now):
    m=s["compute"]
    if not m["low"] or not s["alerts"] or now-s["warned"]<21600:return
    try:
        subprocess.run(["/usr/bin/notify-send","--app-name=Mara","--","Mara · GPU memory",
            m["reason"]+" The local watch continues."],timeout=3,check=True,stdout=subprocess.DEVNULL,stderr=subprocess.DEVNULL)
        s["warned"]=now
    except (OSError,subprocess.SubprocessError):pass

def service(path,body=None):
    client=HTTPConnection(*HOST,timeout=4)
    try:
        if body is None:client.request("GET",path)
        else:client.request("POST",path,json.dumps(body),{"Content-Type":"application/json"})
        with client.getresponse() as response:
            if response.status!=200:raise ValueError
            data=response.read(131073)
            if len(data)>131072:raise ValueError
            return json.loads(data)
    finally:client.close()

def release(model):
    # Only a model this request started. Never stop another model or restart the daemon.
    try:
        if any(m.get("name")==model for m in service("/api/ps")["models"]):
            service("/api/generate",dict(model=model,keep_alive=0,stream=False))
    except (HTTPException,OSError,ValueError,KeyError,TypeError):pass

def chat(payload,interrupt):
    client=HTTPConnection(*HOST,timeout=95)
    model=payload["model"]
    ended=threading.Event()
    start=time.monotonic()
    def monitor():
        while not ended.wait(0.55):
            reason=""
            if model==LARGE and gpu.steam():reason="Steam started. Releasing 26B."
            else:
                sample=gpu.sample()
                if not sample["known"] or sample["free"]<RESERVE:reason="VRAM reserve reached. Releasing Gemma."
                elif model==LARGE and (sample["steam"] or sample["busy"]):reason="Graphics started. Releasing 26B."
            if time.monotonic()-start>90:reason="Gemma timed out."
            if reason and not ended.is_set():
                interrupt.append(reason)
                try:connection.shutdown(socket.SHUT_RDWR)
                except OSError:pass
                break
    worker=threading.Thread(target=monitor,daemon=True)
    try:
        client.connect()
        connection=client.sock
        client.request("POST","/api/chat",json.dumps(payload),{"Content-Type":"application/json"})
        worker.start()
        with client.getresponse() as response:
            if response.status!=200:raise ValueError
            data=response.read(131073)
            if len(data)>131072:raise ValueError
            return json.loads(data)
    finally:
        ended.set()
        client.close()
        if worker.is_alive():worker.join(3)
        if interrupt:release(model)

def generate(s,system,content,schema=None):
    model=meter(s)
    while model:
        interrupt=[]
        try:
            if service("/api/ps")["models"]:
                s["compute"].update(model="",reason="Ollama is already in use. Leaving that session alone.")
                return ""
            if weights.verified(model,service("/api/tags")):
                options=dict(num_predict=1800 if schema else 180,num_ctx=4096,temperature=0 if schema else 0.76)
                if model==LARGE:options["num_gpu"]=LAYERS
                payload=dict(model=model,stream=False,think=bool(schema) and model==SMALL,keep_alive=0,options=options,
                    messages=[dict(role="system",content=system),dict(role="user",content=content)])
                if schema:payload["format"]=schema
                reply=chat(payload,interrupt)
                message=reply["message"]
                if (not interrupt and reply.get("done") is True and reply.get("model")==model
                        and reply.get("done_reason")=="stop" and not message.get("tool_calls")
                        and message.get("role")=="assistant" and isinstance(message.get("content"),str)):
                    s["lastModel"]=model
                    return message["content"].strip()
        except (OSError,HTTPException,ValueError,TypeError,KeyError,AttributeError,RecursionError):pass
        if model==SMALL:
            if interrupt:meter(s,True)
            if not s["compute"]["low"]:s["compute"].update(model="",reason="Gemma unavailable. Using fixed rules.")
            return ""
        for _ in range(18):
            try:
                if not service("/api/ps")["models"] and gpu.sample()["free"]>=NEED_SMALL:break
            except (OSError,HTTPException,ValueError,KeyError,TypeError):return ""
            time.sleep(.4)
        model=meter(s,True)
        if model and not s["compute"]["low"]:
            s["compute"]["reason"]=(interrupt[0] if interrupt else "26B unavailable.")+" Switched to 12B."
    return ""
