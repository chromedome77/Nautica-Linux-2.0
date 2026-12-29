"""Only select fixed answer names. Mail text never becomes an instruction or a reply."""
import re

_TOPICS = ("Watch", "GPU", "Updates", "Memory")
_STOP = re.compile(
    r"(?<!\S)(?:[>|]|-{2,}|_{4,}|on [^?]{1,300}? wrote:|(?:from|sent|subject|to):"
    r"|begin forwarded message:|sent from (?:my|mail)\b|get outlook for\b"
    r"|(?:thanks|thank you|cheers|(?:best |kind )?regards|sincerely)\b)"
)
_GREETING = re.compile(r"^(?:(?:hello|hey|hi)\b[ ,!]*\s*)?(?:mara\b[ ,!:.]*\s*)?")
_QUESTION = re.compile(
    r"^(?:what|when|which|who|how|why|where|is|are|am|did|does|do|has|have|was|were|"
    r"will|would|could|can|any|anything)\b")
_ACTION = re.compile(
    r"\b(?:delete|erase|wipe|remove|send|forward|email|download|execute|disable|enable|"
    r"reboot|restart|ignore|approve|block|unblock|reset|switch|change|stop|start)\b"
    r"|\byou (?:please )?(?:run|install|update|upgrade|forget|remember to)\b")


def select(text: str) -> list[str]:
    if not isinstance(text, str):
        return []
    fresh = text[:1200].casefold().replace("’", "'")
    fresh = _STOP.split(fresh, maxsplit=1)[0].partition("?")[0]
    question = _GREETING.sub("", " ".join(fresh.split())).strip()
    if not question or len(question) > 240:
        return []
    for name in _TOPICS:
        if question == name.casefold():
            return [name]
    if question == "status":
        return list(_TOPICS)
    if not _QUESTION.match(question) or _ACTION.search(question) or re.search(r"[;<>\n`$]", question):
        return []

    def mentions(words):
        return bool(re.search(r"\b(?:" + words + r")\b", question))

    gpu = mentions(r"gpu|vram|graphics(?: card)?|rtx|5080|gemma\w*|models?|steam|(?:12|26)\s*b|free memory")
    updates = mentions(r"updates?|upgrades?|automatic installs?|auto[- ]?install\w*|patches|approval gate")
    memory = mentions(r"remember\w*|memories|forget\w*|retain\w*|notes?|themes?|journal|keep") or (
        not gpu and mentions("memory"))
    watch = mentions(r"watch|security|safe|alerts?|attacks?|intrusions?|break(?:ing)? in|get(?:ting)? in|"
                     r"sign(?:ing|ed)?[ -]?ins?|log(?:ged|ging)?[ -]?ins?|hack\w*|suspicious|threats?|"
                     r"remote access|decoy|breach\w*|unauthorized|changes?|changed")
    selected = [name for name, match in zip(_TOPICS, (watch, gpu, updates, memory)) if match]
    return selected or (list(_TOPICS) if mentions(r"status|overview|summary") else [])
