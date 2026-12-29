#!/usr/bin/env python3
"""Build the Swift SDK: libpacific, the compatibility modules, SwiftUI, and apps against them.

    build.py                     the SDK, into build/
    build.py app FOLDER OUT      one app: every .swift file in FOLDER becomes the program OUT

PACIFIC_SWIFT names the folder that holds bin/swiftc. The app's own files are never changed: what Linux can't compile,
which is @objc and #selector, is rewritten in a copy, and the changed lines are counted.
"""
import concurrent.futures
import hashlib
import os
from pathlib import Path
import re
import shutil
import subprocess
import sys

HERE = Path(__file__).resolve().parent
OUT = Path(os.environ.get("PACIFIC_SDK_BUILD") or HERE/"build")
# The compiler: the one that was unpacked in the person's own folder, or the one of the package pacific-swift, which is
# made from the first and leaves out what only building the package needs.
PLACES = (Path.home()/".local/share/pacific-swift/toolchain/usr",Path.home()/".cache/pacific-swift/toolchain/usr",Path("/usr/lib/pacific-swift/usr"))
SWIFT = Path(os.environ.get("PACIFIC_SWIFT") or next((p for p in PLACES if (p/"bin/swiftc").exists()),PLACES[0]))
ENV = {**os.environ,"LD_LIBRARY_PATH":str(SWIFT.parent.parent/"compat")}
LIB, MODULES, MACROS = OUT/"lib", OUT/"modules", OUT/"macros"
FAST = ("-Onone",) if os.environ.get("PACIFIC_SDK_QUICK") else ("-O",) # quick to build, slower to run: for working on the SDK
# name, sources, what it links
PARTS = (("Darwin",["Compat/Darwin"],()),("ObjectiveC",["Compat/ObjectiveC"],()),("CoreGraphics",["Compat/CoreGraphics"],()),("DeveloperToolsSupport",["Compat/DeveloperToolsSupport"],()),
         ("UniformTypeIdentifiers",["Compat/UniformTypeIdentifiers"],()),("Combine",["upstream/Combine"],("Darwin","ObjectiveC")),("QuartzCore",["Compat/QuartzCore"],("CoreGraphics",)),
         ("PacificTelemetry",["Compat/PacificTelemetry"],()),("PacificCompat",["Compat/PacificCompat"],("Combine","Darwin")),("Security",["Compat/Security"],("PacificCompat",)),("os",["Compat/os"],()),("WebKit",["Compat/WebKit"],("AppKit","CoreGraphics")),("OSLog",["Compat/OSLog"],("os",)),
         ("AppKit",["Compat/AppKit"],("QuartzCore","CoreGraphics","DeveloperToolsSupport","UniformTypeIdentifiers")),("Cocoa",["Compat/Cocoa"],("AppKit",)),
         ("_PDSwiftUIShims",["Compat/_PDSwiftUIShims"],("AppKit","CoreGraphics")),("SwiftUI",["upstream/SwiftUI","Compat/SwiftUI"],("Combine","AppKit","CoreGraphics","QuartzCore","UniformTypeIdentifiers","DeveloperToolsSupport","_PDSwiftUIShims","PacificCompat")),
         ("Charts",["Compat/Charts"],("SwiftUI","Combine","CoreGraphics")),("Vision",["Compat/Vision"],("AppKit","CoreGraphics")))
# Web pages with Chromium's engine. Built if the package cef is there, or the folder in CEF, where it was unpacked.
WEB, CEF = HERE.parent/"web", Path(os.environ.get("CEF") or "/usr")
if (CEF/"include/cef").is_dir() and (WEB/"engine/build.sh").exists():
    PARTS += (("PacificWeb",["../web/Sources/PacificWeb"],("AppKit","UniformTypeIdentifiers","pacificweb")),)


def compiler(*arguments):
    """The libraries find each other and Swift's own from where they lie, so that the folder can be moved. A program outside of it needs the way there."""
    own = () if "-emit-library" in arguments else ("-Xlinker","-rpath","-Xlinker",str(LIB),"-Xlinker","-rpath","-Xlinker",str(SWIFT/"lib/swift/linux"))
    return subprocess.run([str(SWIFT/"bin/swiftc"),"-swift-version","5",*FAST,"-suppress-warnings","-Xfrontend","-disable-availability-checking","-module-cache-path",str(OUT/"cache"),
                           "-load-plugin-library",str(MACROS/"libPacificMacros.so"),"-I",str(MODULES),"-I",str(HERE/"C"),"-I",str(WEB/"engine"),"-L",str(LIB),"-no-toolchain-stdlib-rpath","-Xlinker","-rpath","-Xlinker","$ORIGIN","-Xlinker","-rpath","-Xlinker","$ORIGIN/../usr/lib/swift/linux",*own,*map(str,arguments)],env=ENV,capture_output=True,text=True)


def macros():
    """The library that the compiler loads for SwiftUI's macros. It is built with the compiler's own copy of SwiftSyntax."""
    source, host, made = HERE/"Macros/Macros.swift", SWIFT/"lib/swift/host", MACROS/"libPacificMacros.so"
    stamp, mark = hashlib.sha256(source.read_bytes()+str((SWIFT/"bin/swift-frontend").stat().st_size).encode()).hexdigest(), OUT/"stamps/macros"
    if mark.exists() and mark.read_text() == stamp and made.exists():
        return ""
    MACROS.mkdir(parents=True,exist_ok=True)
    done = subprocess.run([str(SWIFT/"bin/swiftc"),"-swift-version","5","-O","-parse-as-library","-emit-library","-module-name","PacificMacros","-module-cache-path",str(OUT/"cache"),"-I",str(host),"-L",str(host),
                           *(f"-l{n}" for n in ("SwiftSyntax","SwiftSyntaxMacros","SwiftSyntaxBuilder","SwiftDiagnostics")),"-Xlinker","-rpath","-Xlinker","$ORIGIN/../usr/lib/swift/host",str(source),"-o",str(made)],env=ENV,capture_output=True,text=True)
    if done.returncode:
        return "Macros:\n"+("\n".join(line for line in done.stderr.splitlines() if " error: " in line) or done.stderr[:2000])
    mark.parent.mkdir(parents=True,exist_ok=True)
    mark.write_text(stamp)
    return ""


def sources(folders):
    """The files of a module. One in Compat stands in for upstream's of the same name. Patches apply to a copy, so that upstream stays as it came."""
    own = {p.name for folder in folders if folder.startswith("Compat") for p in (HERE/folder).glob("*.swift")}
    found = [p for folder in folders for p in sorted((HERE/folder).glob("*.swift")) if folder.startswith("Compat") or p.name not in own]
    cuts = {}
    for line in (HERE/"patches/cuts.txt").read_text().splitlines():
        if line and not line.startswith("#"):
            name, _, what = line.partition(": ")
            cuts.setdefault(name,[]).append(what)
    found = [p for p in found if not ("upstream" in p.parts and "everything" in cuts.get(p.name,()))]
    patches = {p.name.removesuffix(".patch"):p for p in (HERE/"patches").glob("*.patch")}
    for n, path in enumerate(found):
        if "upstream" in path.parts and path.name in patches:
            copy = OUT/"patched"/path.parent.name/path.name
            copy.parent.mkdir(parents=True,exist_ok=True)
            shutil.copy(path,copy)
            done = subprocess.run(["patch","-s",str(copy),str(patches[path.name])],capture_output=True,text=True)
            if done.returncode:
                sys.exit(f"{patches[path.name].name} doesn't fit: {done.stdout}{done.stderr}")
            found[n] = copy
        if "upstream" in path.parts and path.name in cuts:
            text = found[n].read_text()
            for what in cuts[path.name]:
                text = cut(text,what,path.name)
            copy = OUT/"patched"/path.parent.name/path.name
            copy.parent.mkdir(parents=True,exist_ok=True)
            copy.write_text(text)
            found[n] = copy
    return found


def cut(text, what, name):
    """Takes every declaration away that starts with these words, up to its last bracket. "A >> B" is B inside of A."""
    inside, _, what = what.rpartition(" >> ")
    lines, out, depth, skip, room, hit = text.split("\n"), [], 0, False, not inside, 0
    level = 0 # how deep inside the outer declaration
    for line in lines:
        change = line.count("{")-line.count("}")
        if not room and line.strip().startswith(inside):
            room, level = True, 0
        if skip:
            depth += change
            skip = depth > 0
            continue
        if room and line.strip().startswith(what):
            hit, depth = hit+1, change
            skip = depth > 0
            while out and out[-1].strip().startswith(("@_disfavoredOverload","//","@frozen")) and "{" not in out[-1]:
                out.pop()
            if inside:
                level += 0
            continue
        out.append(line)
        if inside and room:
            level += change
            if level <= 0:
                room = False
    if not hit:
        sys.exit(f"patches/cuts.txt: {name} has no “{what}”")
    return "\n".join(out)


def module(name, folders, needs):
    files = sources(folders)
    if not files:
        return f"{name}: no sources"
    stamp, mark = hashlib.sha256("".join(FAST).encode()), OUT/"stamps"/name
    for path in (*files,HERE/"C/pacific.h",HERE/"C/symbols.h",Path(__file__),*(OUT/"stamps"/n for n in needs if (OUT/"stamps"/n).exists())):
        stamp.update(path.read_bytes())
    if mark.exists() and mark.read_text() == stamp.hexdigest() and (LIB/f"lib{name}.so").exists():
        return ""
    done = compiler("-parse-as-library","-wmo","-num-threads","6","-emit-library","-emit-module","-module-name",name,"-module-link-name",name,"-emit-module-path",MODULES/f"{name}.swiftmodule",*files,"-o",LIB/f"lib{name}.so",
                    "-Xlinker","-soname","-Xlinker",f"lib{name}.so",*(f"-l{n}" for n in needs))
    if done.returncode:
        return f"{name}:\n"+("\n".join(line for line in done.stderr.splitlines() if ".swift:" in line and " error: " in line) or done.stderr[:2000])
    mark.parent.mkdir(parents=True,exist_ok=True)
    mark.write_text(stamp.hexdigest())
    return ""


def build():
    """Every module as soon as what it needs is there, up to three at a time."""
    for folder in (LIB,MODULES):
        folder.mkdir(parents=True,exist_ok=True)
    way = OUT/"usr" # the compiler, as in the package
    if not way.exists():
        way.unlink(missing_ok=True)
        way.symlink_to(SWIFT)
    subprocess.run([str(HERE/"C/build.sh"),str(LIB)],check=True)
    problem = macros()
    if problem:
        return problem
    left, done, problems = list(PARTS), set(), []
    with concurrent.futures.ThreadPoolExecutor(3) as pool:
        running = {pool.submit(engine):"pacificweb"} if PARTS[-1][0] == "PacificWeb" else {}
        while (left and not problems) or running:
            for part in [p for p in left if not problems and set(p[2]) <= done]:
                left.remove(part)
                running[pool.submit(module,*part)] = part[0]
            ready, _ = concurrent.futures.wait(running,return_when=concurrent.futures.FIRST_COMPLETED)
            for job in ready:
                name, problem = running.pop(job), job.result()
                done.add(name)
                if problem:
                    problems.append(problem)
    return "\n".join(problems)


def engine():
    """libpacificweb, the part of PacificWeb in C++, and the program that its pages run in."""
    stamp, mark = hashlib.sha256(str(CEF).encode()), OUT/"stamps/pacificweb"
    for path in sorted((WEB/"engine").glob("*.*")):
        stamp.update(path.read_bytes())
    if mark.exists() and mark.read_text() == stamp.hexdigest() and (LIB/"pacificweb-helper").exists():
        return ""
    done = subprocess.run([str(WEB/"engine/build.sh"),str(LIB)],env={**os.environ,"CEF":str(CEF),"PACIFICWEB_BUILD":str(OUT/"web")},capture_output=True,text=True)
    if done.returncode:
        return "pacificweb:\n"+done.stderr[-2000:]
    mark.parent.mkdir(parents=True,exist_ok=True)
    mark.write_text(stamp.hexdigest())
    return ""


def for_linux(text):
    """Objective-C's marks, which Swift on Linux refuses, in words that it knows. Returns the text and how many lines changed."""
    new = re.sub(r"#selector\(","Selector(",text)
    new = re.sub(r"@objc\([\w:]+\)\s?|@objc(Members)?\b ?|@IB(Action|Outlet|Designable|Inspectable)\b ?|@NSManaged ?","",new)
    return new, sum(a != b for a, b in zip(text.split("\n"),new.split("\n")))


def app(folder, out):
    folder, out = Path(folder), Path(out)
    work = OUT/"apps"/out.name
    shutil.rmtree(work,ignore_errors=True)
    work.mkdir(parents=True)
    files, changed, lines = [], 0, 0
    for path in sorted(folder.rglob("*.swift")) if folder.is_dir() else [folder]:
        text, n = for_linux(path.read_text())
        files.append(work/f"{len(files)}-{path.name}")
        files[-1].write_text(text)
        changed, lines = changed+n, lines+len(text.splitlines())
    whole = "\n".join(f.read_text() for f in files)
    style = ["-parse-as-library"] if "@main" in whole else []
    if not style and len(files) == 1:
        files = [files[0].rename(work/"main.swift")]
    out.parent.mkdir(parents=True,exist_ok=True)
    done = compiler(*style,"-module-name",re.sub(r"\W","_",out.name),*files,"-o",out,"-lAppKit","-lCoreGraphics","-lSwiftUI","-lCombine","-lQuartzCore","-lpacific")
    return {"lines":lines,"changed":changed,"errors":[line.split("error: ",1)[1] for line in done.stderr.splitlines() if ": error:" in line],"built":done.returncode == 0,"log":done.stderr}


if __name__ == "__main__":
    if sys.argv[1:2] == ["app"]:
        result = app(*sys.argv[2:4])
        print(result.pop("log") if not result["built"] else "",result)
        sys.exit(not result["built"])
    said = build()
    print(said or f"The SDK is in {OUT}")
    sys.exit(bool(said))
