"""Confirm the selected Gemma runner and its assets in the local Ollama store."""
from contextlib import ExitStack
import hashlib
import json
import os
from pathlib import Path
import re
import stat

PINS = {
    "gemma4:12b": "6114515d63c17436a7c0417d82820ac65ad643e2806c5a3c89cb62846436ed0b",
    "gemma4:26b-a4b-it-qat": "2dd70431afed94dd3688d790443768c1487ed086b57147ff083851116ae4c4e4",
}
MODEL = "application/vnd.ollama.image.model"
FLAGS = os.O_RDONLY | os.O_NOFOLLOW | os.O_NONBLOCK | os.O_CLOEXEC
LIMIT = 65536


def _directory(stack, parent, *parts):
    for part in parts:
        parent = os.open(part, FLAGS | os.O_DIRECTORY, dir_fd=parent)
        stack.callback(os.close, parent)
        if os.fstat(parent).st_mode & 0o022:
            raise ValueError
    return parent


def _local(obj):
    return isinstance(obj, dict) and not obj.get("remote_host") and not obj.get("remote_model")


def _read(folder, name, digest, size=None, metadata=True, model=False):
    with os.fdopen(os.open(name, FLAGS, dir_fd=folder), "rb") as stream:
        info = os.fstat(stream.fileno())
        if (not stat.S_ISREG(info.st_mode) or info.st_mode & 0o022 or info.st_size <= 0
                or size is not None and (type(size) is not int or size != info.st_size)):
            raise ValueError
        if model and stream.peek(4)[:4] != b"GGUF":
            raise ValueError
        # A scheduled check must not rehash multiple gigabytes for every generation.
        if info.st_size > LIMIT:
            if metadata:
                raise ValueError
            return
        raw = stream.read(LIMIT + 1)
        if len(raw) != info.st_size or hashlib.sha256(raw).hexdigest() != digest:
            raise ValueError
    if metadata:
        obj = json.loads(raw)
        if not _local(obj):
            raise ValueError
        return obj


def _layer(blobs, entry, metadata=False):
    digest = entry["digest"]
    if (not _local(entry) or not re.fullmatch(r"sha256:[a-f0-9]{64}", digest)
            or type(entry["size"]) is not int or entry.get("urls")):
        raise ValueError
    return _read(blobs, digest.replace(":", "-"), digest[7:], entry["size"], metadata, entry["mediaType"] == MODEL)


def _runner(stack, root, blobs, tag, digest):
    try:
        folder = _directory(stack, root, "manifests-v2", "ollama.com", "library", "gemma4")
        target = os.readlink(tag, dir_fd=folder)
    except FileNotFoundError:
        folder = _directory(stack, root, "manifests", "registry.ollama.ai", "library", "gemma4")
        return _read(folder, tag, digest)
    match = re.fullmatch(r"(?:\.\./){4}blobs/sha256-([a-f0-9]{64})", target)
    if not match:
        raise ValueError
    key = match[1]
    index = _read(blobs, "sha256-" + key, key)
    if key == digest:
        return index
    variants = index["manifests"]
    if not isinstance(variants, list) or not 1 <= len(variants) <= 8:
        raise ValueError
    runner, = [v for v in variants if v["digest"] == "sha256:" + digest]
    if not _local(runner) or runner.get("urls"):
        raise ValueError
    return _read(blobs, "sha256-" + digest, digest)


def verified(model, tags, store=Path("/var/lib/ollama")):
    try:
        pin = PINS[model]
        entry, = [x for x in tags["models"] if model in (x.get("name"), x.get("model"))]
        if not _local(entry) or entry["name"] != model or entry.get("model", model) != model:
            return False
        digest = entry["digest"].removeprefix("sha256:")
        if not re.fullmatch(r"[a-f0-9]{64}", digest) or not digest.startswith(pin):
            return False
        with ExitStack() as stack:
            root = _directory(stack, None, store)
            blobs = _directory(stack, root, "blobs")
            manifest = _runner(stack, root, blobs, model.split(":")[1], digest)
            config = _layer(blobs, manifest["config"], metadata=True)
            if config.get("model_family") != "gemma4" or config.get("model_format") != "gguf":
                return False
            layers = manifest["layers"]
            if not isinstance(layers, list) or not 1 <= len(layers) <= 32:
                return False
            for layer in layers:
                _layer(blobs, layer)
            return sum(layer["mediaType"] == MODEL for layer in layers) == 1
    except (OSError, KeyError, ValueError, TypeError, AttributeError, RecursionError):
        return False
