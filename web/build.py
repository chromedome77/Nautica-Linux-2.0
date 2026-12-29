#!/usr/bin/env python3
"""Build PacificWeb: the engine's library, its helper, and the Swift module that apps use.

    build.py FOLDER             libpacificweb.so, pacificweb-helper and libpacific.so, into FOLDER
    build.py FOLDER --tests     and the programs for the tests

A program that uses it is made with program(), as browser/build.py does. Swift and all modules are linked into it, so it
needs no Swift installation. What was built stays in web/build (or PACIFICWEB_BUILD), and only what changed is built again.
CEF names the folder of the package cef, if it isn't installed.
"""
import concurrent.futures
import hashlib
import importlib.util
import os
from pathlib import Path
import shutil
import subprocess
import sys

HERE = Path(__file__).resolve().parent
sys.dont_write_bytecode = True


def other(path): # several of these scripts are called build.py
    made = importlib.util.spec_from_file_location(f"{path.parent.name}_build",path)
    found = importlib.util.module_from_spec(made)
    made.loader.exec_module(found)
    return found


sdk = other(HERE.parent/"sdk/build.py")

WORK = Path(os.environ.get("PACIFICWEB_BUILD") or HERE/"build/engine").resolve()
CEF, RUN = Path(os.environ.get("CEF","/usr")).resolve(), os.environ.get("CEF_RUN","/usr/lib/cef")
C_PARTS = ("pacific","desktop","symbols") # of libpacific
PARTS = {name:([sdk.HERE/f for f in folders],needs) for name,folders,needs in sdk.PARTS}
PARTS["PacificWeb"] = ([HERE/"Sources/PacificWeb"],("AppKit","UniformTypeIdentifiers"))


def toolchain():
    """Programs that carry Swift themselves need a compiler with lib/swift_static, which the package pacific-swift leaves out."""
    if not (sdk.SWIFT/"lib/swift_static").exists() and "PACIFIC_SWIFT" not in os.environ:
        whole = next((p for p in sdk.PLACES if (p/"bin/swiftc").exists() and (p/"lib/swift_static").exists()),None)
        if whole is None:
            sys.exit(f"This needs a Swift compiler with lib/swift_static, and {sdk.SWIFT} has none. Unpack one and name its usr folder in PACIFIC_SWIFT.")
        sdk.SWIFT, sdk.ENV = whole, {**sdk.ENV,"LD_LIBRARY_PATH":str(whole.parent.parent/"compat")}


def wanted(names):
    """These modules and what they need, in the order in which they have to be built."""
    order = []
    def add(name):
        if name not in order:
            for other in PARTS[name][1]:
                add(other)
            order.append(name)
    for name in names:
        add(name)
    return order


def swiftc(*words):
    done = subprocess.run([str(sdk.SWIFT/"bin/swiftc"),"-swift-version","5","-O","-wmo","-num-threads","4","-suppress-warnings","-static-stdlib","-Xfrontend","-disable-availability-checking",
                           "-module-cache-path",str(WORK/"cache"),"-I",str(WORK/"modules"),"-I",str(sdk.HERE/"C"),"-I",str(HERE/"engine"),*map(str,words)],env=sdk.ENV,capture_output=True,text=True)
    if done.returncode:
        raise SystemExit("\n".join(line for line in done.stderr.splitlines() if "error:" in line) or done.stderr[-3000:])


def changed(mark, paths, *words):
    """Whether something in these files is new since mark was written. Returns what to write into it, or None."""
    seen = hashlib.sha256(" ".join(map(str,words)).encode())
    for p in sorted(paths):
        seen.update(p.read_bytes())
    return None if mark.exists() and mark.read_text() == seen.hexdigest() else seen.hexdigest()


def module(name):
    folders, needs = PARTS[name]
    files = sdk.sources([str(f.relative_to(sdk.HERE)) for f in folders]) if folders[0].is_relative_to(sdk.HERE) else [p for f in folders for p in sorted(f.glob("*.swift"))]
    mark = WORK/"stamps"/name
    stamp = changed(mark,[*files,*sdk.HERE.glob("C/*.h"),*HERE.glob("engine/*.h"),*(WORK/"stamps"/n for n in needs)],str(sdk.SWIFT))
    if stamp:
        swiftc("-parse-as-library","-emit-library","-static","-emit-module","-module-name",name,"-emit-module-path",WORK/"modules"/f"{name}.swiftmodule",*files,"-o",WORK/f"lib{name}.a")
        mark.write_text(stamp)


def modules(names):
    """Several at a time, each as soon as what it needs is there."""
    order, jobs = wanted(names), {}
    for folder in ("modules","stamps"):
        (WORK/folder).mkdir(parents=True,exist_ok=True)
    with concurrent.futures.ThreadPoolExecutor(6) as pool:
        def after(name):
            for other in PARTS[name][1]:
                jobs[other].result() # always earlier in the list
            module(name)
        for name in order:
            jobs[name] = pool.submit(after,name)
        for job in jobs.values():
            job.result()
    return order


def libraries(out):
    """What lies beside a program: the engine's library, its helper, and libpacific with its style sheets."""
    out.mkdir(parents=True,exist_ok=True)
    stamps = WORK/"stamps"
    stamps.mkdir(parents=True,exist_ok=True)
    jobs = (("engine",[*(HERE/"engine").glob("*.*"),sdk.HERE/"C/userfiles.h"],[HERE/"engine/build.sh",WORK/"ready"],("libpacificweb.so","pacificweb-helper"),{"PACIFICWEB_BUILD":str(WORK),"CEF":str(CEF),"CEF_RUN":RUN}),
            ("pacific",[p for p in (sdk.HERE/"C").glob("*.*") if p.is_file()]+[sdk.HERE.parent/"glass/client.c",Path(os.environ.get("PACIFIC_KIT","/usr/lib/pacific-shell"))/"pacifickit/style.css",Path(os.environ.get("PACIFIC_KIT","/usr/lib/pacific-shell"))/"pacifickit/__init__.py"],[sdk.HERE/"C/build.sh",WORK/"ready"],("libpacific.so","style"),{"PACIFIC_PARTS":" ".join(C_PARTS)}))
    def make(name, files, command, results, env):
        stamp = changed(stamps/name,files,CEF,RUN)
        if stamp or not all((WORK/"ready"/r).exists() for r in results):
            done = subprocess.run(list(map(str,command)),env={**os.environ,**env},capture_output=True,text=True)
            if done.returncode:
                raise SystemExit(f"{name}:\n{done.stderr[-4000:]}")
            (stamps/name).write_text(stamp or (stamps/name).read_text())
        for r in results:
            if (WORK/"ready"/r).is_dir():
                shutil.copytree(WORK/"ready"/r,out/r,dirs_exist_ok=True)
            else:
                (out/r).unlink(missing_ok=True) # a running program keeps the old one
                shutil.copy2(WORK/"ready"/r,out/r)
    with concurrent.futures.ThreadPoolExecutor(2) as pool:
        for job in [pool.submit(make,*j) for j in jobs]:
            job.result()


def program(out, name, files, parts, *more, strip=True):
    copies = WORK/"programs"/name
    shutil.rmtree(copies,ignore_errors=True)
    copies.mkdir(parents=True)
    for path in files:
        (copies/path.name).write_text(sdk.for_linux(path.read_text())[0])
    # libcef takes over malloc and close. It only works when the program names it itself, before the C library.
    swiftc("-parse-as-library","-module-name",name,*sorted(copies.glob("*.swift")),"-o",out/f"{name}.new",*(WORK/f"lib{p}.a" for p in reversed(parts)),"-Xlinker","--no-as-needed","-L",CEF/"lib/cef","-lcef","-Xlinker","--as-needed",
           "-L",out,"-lpacificweb","-lpacific",*more,"-Xlinker","-rpath","-Xlinker","$ORIGIN","-Xlinker","-rpath","-Xlinker",RUN,
           "-Xlinker","--gc-sections","-Xlinker","-z","-Xlinker","relro","-Xlinker","-z","-Xlinker","now")
    if strip and "PACIFICWEB_SYMBOLS" not in os.environ:
        subprocess.run(["strip","--strip-unneeded",str(out/f"{name}.new")],check=True)
    (out/f"{name}.new").replace(out/name)


def build(out, tests=False):
    out = Path(out).resolve()
    toolchain()
    with concurrent.futures.ThreadPoolExecutor(2) as pool:
        library = pool.submit(libraries,out)
        parts = modules(["PacificWeb"])
        library.result()
    if tests:
        for p in sorted((HERE/"Tests").glob("*.swift")):
            program(out,p.stem,[p],parts,strip=False)


if __name__ == "__main__":
    if len(sys.argv) < 2:
        raise SystemExit(__doc__)
    build(sys.argv[1],"--tests" in sys.argv[2:])
