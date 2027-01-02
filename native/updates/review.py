#!/usr/bin/python3 -I
"""Scheduled patch review. No installation, privilege escalation or consent channel."""
from contextlib import closing
from datetime import datetime, timedelta
from zoneinfo import ZoneInfo
import fcntl
import hashlib
import json
import os
from pathlib import Path
import plistlib
import re
import signal
import sqlite3
import stat
import subprocess
import sys
import tempfile
import time

HERE = Path(__file__).resolve().parent
sys.path.insert(0, str(HERE if (HERE/"host").is_dir() else HERE.parent))
import naut
from host.core.safety import bounded_file, no_dumps, output, review_directory

ERRORS = (ValueError, OSError, subprocess.SubprocessError, UnicodeError, plistlib.InvalidFileException)
PACKAGE = r"[a-zA-Z0-9@_+][a-zA-Z0-9@+_.-]{0,127}"
VERSION = r"[A-Za-z0-9+_.:~@-]{1,96}"
BUILD = r"[0-9]{1,10}(?:\.[0-9]{1,10}){2}-[0-9]{1,10}(?:\.[0-9]{1,10})?"
NATIVE = re.compile(r"pacific-native-("+BUILD+r")-x86_64\.pkg\.tar\.zst")
EVENTS = ("renderer_failed","session_failed","display_revert_failed","preferences_failed",
          "guest_failed","service_failed","service_timeout")
LIMIT = 65536


def compare(a, b):
    return int(output(["/usr/bin/vercmp",a,b],timeout=2,limit=32))


def packages(directory):
    # checkupdates refreshes a separate database, leaving the system's sync state alone.
    with tempfile.TemporaryDirectory(dir=directory) as db:
        try:
            text = output(["/usr/bin/checkupdates","--nocolor"],timeout=125,
                          env=dict(os.environ, CHECKUPDATES_DB=db,LC_ALL="C")).decode()
        except subprocess.CalledProcessError as e:
            if e.returncode == 2 and not (e.stdout or b"").strip():
                return {}
            raise
    if not text.strip():
        raise ValueError
    result = {}
    for line in text.splitlines():
        match = re.fullmatch(f"({PACKAGE}) ({VERSION}) -> ({VERSION})",line)
        if not match:
            raise ValueError
        name, old, new = match.groups()
        result[name] = [old,new]
    if not result:
        raise ValueError
    return result


def advisories(updates):
    text = output(["/usr/bin/arch-audit","--color","never","--upgradable",
                   "--format","%n|%v|%s"], timeout=75).decode()
    ranks = {}
    for line in text.splitlines():
        name, fixed, severity = line.split("|")
        level = severity.lower().removesuffix(" risk")
        if not re.fullmatch(VERSION,fixed) or level not in ("critical","high","medium","low","unknown"):
            raise ValueError
        if name in updates and compare(updates[name][1],fixed)>=0:
            ranks[name] = "critical" if level=="critical" or ranks.get(name)=="critical" else "security"
    return ranks


def native_version(home, *, with_digest=False):
    # Only advertise a new local build. Its origin must still be checked before installation.
    exe = home/".local/bin/pacific-native"
    if not exe.is_symlink() or not exe.is_file():
        exe = Path("/usr/bin/pacific-native")
    meta = exe.resolve().parent/"Info.plist"
    info = plistlib.loads(bounded_file(meta,32768))
    installed = str(info.get("CFBundleShortVersionString"))+"-"+str(info.get("CFBundleVersion"))
    if not re.fullmatch(BUILD,installed) or info.get("CFBundleIdentifier")!="org.pacific.desktop":
        raise ValueError
    best = installed
    folder = home/"Projects/NauticaOS/Packages"
    if not folder.exists():
        return (installed,"","") if with_digest else (installed,"")
    for path in folder.iterdir():
        match = NATIVE.fullmatch(path.name)
        if match and not path.is_symlink() and path.is_file() and compare(match[1],best)>0:
            best = match[1]
    if best==installed:
        return (installed,"","") if with_digest else (installed,"")
    candidate = folder/f"pacific-native-{best}-x86_64.pkg.tar.zst"
    manifest = bounded_file(folder/"SHA256SUMS",2<<20).decode().splitlines()
    hashes = [row[:64] for row in manifest if row[64:]=="  "+candidate.name]
    if len(hashes)!=1 or not re.fullmatch("[0-9a-f]{64}",hashes[0]):
        raise ValueError
    # The shared checksum detects corruption. It cannot authorize installation.
    if hashlib.sha256(bounded_file(candidate,64*1024*1024)).hexdigest()!=hashes[0]:
        raise ValueError
    return (installed,best,hashes[0]) if with_digest else (installed,best)


def incidents(db_path,now):
    if not db_path.exists():
        return {}
    # Work against a bounded private snapshot, with no journal writes on the diagnostics DB.
    blob = bounded_file(db_path,262144)
    with closing(sqlite3.connect(":memory:")) as db:
        db.deserialize(blob)
        db.set_progress_handler(lambda: 1,200000)
        db.execute("PRAGMA trusted_schema=OFF")
        db.execute("PRAGMA query_only=ON")
        db.setlimit(sqlite3.SQLITE_LIMIT_LENGTH,262144)
        rows = db.execute("SELECT kind,sum(count) FROM events WHERE minute BETWEEN ? AND ? GROUP BY kind",
                          (now//60-7*1440,now//60))
        return {key:min(9999,count) for key,count in rows if key in EVENTS and type(count) is int
                and count >= (3 if key in ("service_failed","guest_failed","service_timeout") else 1)}


# Never expose file contents, package strings or advisory text to the model.
def summary(items, candidate, failures, critical, security):
    groups = {"kernel":("linux","nvidia","amd-ucode","intel-ucode","mkinitcpio"),
              "graphics":("mesa","vulkan","wayland","labwc"),
              "base":("systemd","pacman","glibc","polkit","sudo"),
              "desktop":("pacific","swift","libinput")}
    affected = {name:sum(item[0].startswith(prefixes) for item in items) for name,prefixes in groups.items()}
    return dict(affected=affected,total=len(items),security=security,critical=critical,
                local_unverified_build=bool(candidate),failure_counts=failures)


REVIEW_MODEL="gpt-6.2-sol"
LOCAL_MODEL="gemma4:26b-a4b-it-qat"


LOCAL_LABELS=("security","native","system","uncertain","unavailable","skipped")


def local_check(facts):
    try:
        from host.ai.assistant_service import patch_priority
    except ImportError:
        return "unavailable"
    def expire(*_):
        raise TimeoutError
    # The CLI is single-threaded. Bound the complete exchange, including reads.
    previous=signal.signal(signal.SIGALRM,expire)
    try:
        signal.alarm(32)
        result=patch_priority(facts, LOCAL_MODEL)
        return result if result in LOCAL_LABELS else "unavailable"
    except TimeoutError:
        return "unavailable"
    finally:
        signal.alarm(0)
        signal.signal(signal.SIGALRM,previous)


def assess(facts,timeout=130):
    # Codex gets only the sanitized metadata below. Its two choices are display hints.
    with tempfile.TemporaryDirectory() as work:
        answer = Path(work)/"decision.json"
        args = ["/usr/bin/codex","exec","--ignore-user-config","--ephemeral","--no-subagents",
                "--model",REVIEW_MODEL,"-c",'model_reasoning_effort="medium"',
                "--skip-git-repo-check","--sandbox","read-only","--disable","shell_tool",
                "--disable","apps","--disable","hooks","-c",'web_search="disabled"',
                "--output-schema",str(HERE/"assessment.json"),"--output-last-message",str(answer),"-"]
        prompt = ("Review Arch/Pacific-Native patch risks. Use only counts. Prioritize security. "
                  "Estimate restart scope conservatively. Local builds need independent verification. "
                  "Independently evaluate the optional local priority hint. Do not call tools, authorize or apply changes. "
                  + json.dumps(facts,separators=(",",":")))
        subprocess.run(args,cwd=work,input=prompt.encode(),timeout=timeout,check=True,
                       stdout=subprocess.DEVNULL,stderr=subprocess.DEVNULL)
        result = json.loads(bounded_file(answer,1024))
        if not isinstance(result,dict) or set(result)!={"first","restart"} or result.get("first") not in ("security","native","system") or \
                result.get("restart") not in ("possible reboot","possible session restart","verify before updating"):
            raise ValueError
        return result["first"],result["restart"]


def review(home, folder, now, previous=None):
    deadline=time.monotonic()+390  # leave 30 seconds for validation, persistence and notification
    missing = []
    def attempt(label, call, fallback):
        try:
            return call()
        except ERRORS + (sqlite3.Error,KeyError,TypeError,AttributeError,OverflowError):
            missing.append(label)
            return fallback
    updates = attempt("Arch packages",lambda:packages(folder.parent),{})
    ranks = attempt("Security advisories",lambda:advisories(updates),{}) if updates else {}
    installed, candidate, digest = attempt("Native builds",lambda:native_version(home,with_digest=True),("","",""))
    failures = attempt("Native diagnostics",lambda:incidents(folder.parent/"events.sqlite3",now),{})
    critical = sum(rank=="critical" for rank in ranks.values())
    def priority(name):
        if name in ranks:
            return (0 if ranks[name]=="critical" else 1, name)
        return (2 if name.startswith(("linux","nvidia","mesa","labwc","pacific","wayland","systemd")) else 3,name)
    names = sorted(updates,key=priority)
    items = [[name,*updates[name],ranks.get(name,"recommended")] for name in names]
    automatic = Path("/etc/systemd/system/timers.target.wants/wslg-auto-update.timer").exists()
    if Path("/var/lib/pacman/db.lck").exists():
        missing.append("Package manager busy")
    # Every run repeats the local checks. Reuse only the two advisory choices.
    identity = [3,REVIEW_MODEL,"medium",LOCAL_MODEL,items,installed,candidate,digest,failures,automatic,missing]
    fingerprint = hashlib.sha256(json.dumps(identity,sort_keys=True).encode()).hexdigest()
    reference = fingerprint[:10].upper()
    first, restart, assessed, local = "", "", 0, "skipped"
    if (items or candidate or failures) and not missing:
        if (previous and previous["fingerprint"]==fingerprint and previous["first"]
                and 0<=now-previous["assessed"]<6*86400):
            local=previous.get("localPriority","skipped")
            first,restart,assessed = (previous[k] for k in ("first","restart","assessed"))
        else:
            facts = summary(items,candidate,failures,critical,len(ranks))
            if deadline-time.monotonic()>=65:
                local=local_check(facts)
            budget=min(130,int(deadline-time.monotonic()))
            if budget>=15:
                first,restart = attempt("Codex",lambda:assess(dict(facts,local_priority=local),budget),("",""))
            else:
                missing.append("Codex")
            if first:
                assessed = now
        if first and ranks:
            first = "security"
        elif first and not updates:
            first = "native"
        elif first and (not (candidate or failures) or first=="security"):
            first = "system"
    return dict(schema=1,checked=now,reference=reference,total=len(items),security=len(ranks),
                critical=critical,installed=installed,candidate=candidate,failures=failures,
                items=items[:128],missing=missing,first=first,restart=restart,
                localPriority=local,automatic=automatic,fingerprint=fingerprint,assessed=assessed,digest=digest)


def valid(report, now):
    """Validate the complete cached schema before displaying or using any field."""
    fields = {"schema","checked","reference","total","security","critical","installed","candidate",
              "failures","items","missing","first","restart","automatic","fingerprint","assessed","digest","notified"}
    if not isinstance(report,dict) or set(report)-{"localPriority"}!=fields or report.get("localPriority","skipped") not in LOCAL_LABELS:
        return False
    d=report
    if any(type(d[key]) is not int for key in ("schema","checked","total","security","critical","assessed","notified")):
        return False
    if not (d["schema"]==1 and type(d["automatic"]) is bool and 0<d["checked"]<=now
            and 0<=d["notified"]<=d["checked"] and 0<=d["assessed"]<=d["checked"]
            and 0<=d["critical"]<=d["security"]<=d["total"]<=100000):
        return False
    if any(type(d[k]) is not str for k in ("reference","fingerprint","installed","candidate","digest","first","restart")):
        return False
    if not re.fullmatch("[0-9a-f]{64}",d["fingerprint"]) or d["reference"]!=d["fingerprint"][:10].upper():
        return False
    if any(v and not re.fullmatch(BUILD,v)
           for v in (d["installed"],d["candidate"])):
        return False
    if (not re.fullmatch("[0-9a-f]{64}",d["digest"]) if d["candidate"] else d["digest"]!=""):
        return False
    if d["first"] not in ("","security","native","system") or d["restart"] not in (
            "","possible reboot","possible session restart","verify before updating"):
        return False
    if len({bool(d[k]) for k in ("first","restart","assessed")})!=1:
        return False
    labels = ("Arch packages","Security advisories","Native builds","Native diagnostics","Package manager busy","Codex")
    if not isinstance(d["missing"],list) or len(d["missing"])>len(labels) or any(m not in labels for m in d["missing"]):
        return False
    if not isinstance(d["failures"],dict) or any(k not in EVENTS or type(v) is not int or not 1<=v<=9999
                                                 for k,v in d["failures"].items()):
        return False
    if not isinstance(d["items"],list) or len(d["items"])!=min(128,d["total"]):
        return False
    for i,row in enumerate(d["items"]):
        rank = "critical" if i<d["critical"] else "security" if i<d["security"] else "recommended"
        if (not isinstance(row,list) or len(row)!=4 or not all(isinstance(x,str) for x in row)
                or not re.fullmatch(PACKAGE,row[0]) or any(not re.fullmatch(VERSION,x) for x in row[1:3])
                or row[3]!=rank):
            return False
    return True


def save(path, data):
    blob = plistlib.dumps(data,fmt=plistlib.FMT_BINARY)
    if len(blob)>LIMIT:
        raise ValueError
    with tempfile.NamedTemporaryFile(dir=path.parent,delete=False) as f:
        try:
            f.write(blob)
            f.flush()
            os.fsync(f.fileno())
            os.replace(f.name,path)
        finally:
            Path(f.name).unlink(missing_ok=True)


def message(report):
    parts = []
    if report["total"]:
        status = "security check incomplete" if "Security advisories" in report["missing"] else \
                 f'{report["security"]} security, {report["critical"]} critical'
        parts.append(f'{report["total"]} system updates ({status})')
    if report["candidate"]:
        parts.append("Pacific-Native "+report["candidate"]+" · source unverified")
    if report["failures"]:
        parts.append("Native issues to investigate")
    if parts:
        return " · ".join(parts)+". Review "+report["reference"]+" before any changes."
    if report["missing"]:
        return "Patch check incomplete. See Software Update for details."
    return ""


def notify(report):
    text = message(report)
    if text:
        text += " Run pacific-patches --review in the host terminal."
        output(["/usr/bin/notify-send","--app-name=Pacific-Native",
                "--urgency="+("critical" if report["critical"] else "normal"),
                "Software Update",text],timeout=8,limit=512)


def due(now, checked):
    """Catch the most recent missed slot, including a first login after installation."""
    local = ZoneInfo("America/New_York")
    start = datetime(2026,12,21,10,tzinfo=local)
    current = datetime.fromtimestamp(now,local)
    if current < start:
        return False
    slot = current.replace(hour=10,minute=0,second=0,microsecond=0)
    if current < slot:
        slot -= timedelta(days=1)
    if slot >= start+timedelta(days=7):
        slot -= timedelta(days=(slot.weekday()+1)%7)
    return type(checked)!=int or checked>now or checked<slot.timestamp()


def interactive_review(home, report):
    # No general assistant with workstation tools in this flow. Refresh facts independently.
    if not sys.stdin.isatty() or os.tcgetpgrp(0)!=os.getpgrp():
        raise SystemExit("Open the review in a foreground host terminal.")
    now=int(time.time())
    if not valid(report,now) or now-report["checked"]>8*86400:
        raise SystemExit("Missing or outdated review. Run pacific-patches --check first.")
    if report["missing"]:
        raise SystemExit("Review incomplete. Resolve unavailable checks and run pacific-patches --check.")
    current=review(home,review_directory(home),now,report)
    if current["missing"] or current["fingerprint"]!=report["fingerprint"]:
        raise SystemExit("The proposed changes or checks have changed. Run pacific-patches --check again.")
    print("Verified current proposal",current["reference"])
    if current["automatic"]:
        print("A separate host update timer is enabled. Review its policy before installing.")
    if current["candidate"]:
        print("Local build",current["candidate"],"requires independent origin verification.")
        print("SHA-256",current["digest"])
    print("Local Ollama priority",current["localPriority"])
    if current["first"]:
        print("Codex priority",current["first"],"·",current["restart"])
    for name,old,new,rank in current["items"]:
        print(rank,name,old,"→",new)
    if current["total"]>len(current["items"]):
        print("Only the first 128 items are displayed. Review the full transaction separately.")
    for event,count in current["failures"].items():
        print("Investigate",event,count)
    print("Review only. Nothing authorized or installed. Discuss this reference and rollback with Codex before approval.")


def main(home):
    os.umask(0o077)
    folder = review_directory(home)
    path = folder/"Review.plist"
    try:
        info=path.lstat()
        if info.st_uid!=os.geteuid() or info.st_mode & 0o077 or not stat.S_ISREG(info.st_mode):
            raise PermissionError
        last = plistlib.loads(bounded_file(path,LIMIT),fmt=plistlib.FMT_BINARY)
        if not valid(last,int(time.time())):
            last = {}
    except ERRORS+(RecursionError,OverflowError,TypeError):
        last = {}
    if sys.argv[1:]==["--review"]:
        return interactive_review(home,last)
    if sys.argv[1:]==[]:
        if not last:
            print("No patch review available yet.")
            return
        print("Last check",datetime.fromtimestamp(last["checked"]).astimezone().isoformat())
        if int(time.time())-last["checked"]>8*86400:
            print("Report outdated. Recheck package versions before proceeding.")
        print(message(last) or "No pending changes found.")
        print(json.dumps(last,ensure_ascii=True,indent=2))
        return
    if sys.argv[1:] not in (["--check"],["--scheduled"]):
        raise SystemExit("Usage: pacific-patches [--check | --review]")
    with open(folder.parent/"patch-review.lock","a",opener=lambda p,flags:os.open(
              p,flags|os.O_NOFOLLOW|os.O_NONBLOCK,0o600)) as lock:
        fcntl.flock(lock,fcntl.LOCK_EX|fcntl.LOCK_NB)
        now = int(time.time())
        if sys.argv[1:]==["--scheduled"] and not due(now,last.get("checked")):
            return
        report = review(home,folder,now,last)
        previous = last.get("notified",0) if report["fingerprint"]==last.get("fingerprint") else 0
        if type(previous)!=int or previous>report["checked"]:
            previous = 0
        report["notified"] = previous
        if not valid(report,now):
            raise ValueError
        save(path,report)
        if message(report) and report["checked"]-previous>=6*86400:
            try:
                notify(report)
            except ERRORS:
                return
            report["notified"] = report["checked"]
            save(path,report)


if __name__=="__main__":
    no_dumps()
    try:
        main(Path.home())
    except Exception:
        sys.exit("Pacific patch review could not complete.")
