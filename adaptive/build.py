#!/usr/bin/env python3
"""Builds Pacific Adaptive Engine into the folder build: the engine and its recovery program, without GTK, and the app.

    build.py            all of it
    build.py engine     only the engine
    build.py --tests    the engine and the program for its tests
"""
import concurrent.futures
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile

HERE = Path(__file__).resolve().parent
sys.path.insert(0,str(HERE.parent/"sdk")); sys.dont_write_bytecode = True
import build as sdk # noqa: E402

if not (sdk.SWIFT/"lib/swift_static").exists():
    sys.exit(f"The engine needs a Swift compiler with lib/swift_static, and {sdk.SWIFT} has none.")
GIO = subprocess.run(["pkg-config","--cflags","--libs","gio-2.0"],capture_output=True,text=True,check=True).stdout.split()
C = ["cc","-std=gnu17","-O2","-Wall","-fstack-protector-strong","-I",str(HERE/"Engine"),*(w for w in GIO if not w.startswith("-l"))]


def reviewer(out):
    subprocess.run([str(sdk.SWIFT/"bin/swiftc"),"-swift-version","5","-O","-static-stdlib",*sorted((HERE/"Review").glob("*.swift")),"-o",out/"pacific-adaptive-review"],env=sdk.ENV,check=True)
    subprocess.run(["strip","--strip-unneeded",out/"pacific-adaptive-review"],check=True)


def engine(out, tests=False):
    with tempfile.TemporaryDirectory(prefix="adaptive-") as folder:
        work = Path(folder)
        (work/"module").mkdir()
        shutil.copy(HERE.parent/"sdk/C/telemetry.h",work/"module"); shutil.copy(HERE/"Engine/engine.h",work/"module")
        # PacificTelemetry asks for CPacific. Here that is only the measurements, without the windows.
        (work/"module/module.modulemap").write_text('module CPacific {\n    header "telemetry.h"\n    header "engine.h"\n    export *\n}\n')
        for path in (HERE.parent/"sdk/C/telemetry.c",HERE/"Engine/engine.c"):
            subprocess.run([*C,"-c",str(path),"-o",str(work/f"{path.stem}.o")],check=True)
        subprocess.run([*C,str(HERE/"Engine/recover.c"),str(HERE/"Engine/engine.c"),"-o",str(out/"pacific-adaptive-recover"),*(w for w in GIO if w.startswith("-l")),"-pthread"],check=True)
        shared = [*sorted((HERE.parent/"sdk/Compat/PacificTelemetry").glob("*.swift")),HERE/"Shared/State.swift",*(p for p in sorted((HERE/"Engine").glob("*.swift")) if p.name != "main.swift")]
        # The watchdog has to work when memory is short: it is small, and needs no other file.
        subprocess.run(["cc","-std=gnu17","-O2","-Wall","-Wextra","-fstack-protector-strong","-static","-s",str(HERE/"Engine/guard.c"),"-o",str(out/"pacific-adaptive-guard")],check=True)
        subprocess.run([*C,"-Wextra","-s",str(HERE/"Engine/tell.c"),"-o",str(out/"pacific-adaptive-tell"),*(w for w in GIO if w.startswith("-l"))],check=True)
        reviewer(out)
        def program(name, main):
            copies = work/name
            copies.mkdir()
            for path in shared:
                (copies/path.name).write_text(sdk.for_linux(path.read_text())[0])
            shutil.copy(main,copies/"main.swift")
            done = subprocess.run([str(sdk.SWIFT/"bin/swiftc"),"-swift-version","5","-O","-wmo","-num-threads","4","-static-stdlib","-module-name","PacificAdaptive","-I",str(work/"module"),*map(str,sorted(copies.glob("*.swift"))),
                                   str(work/"telemetry.o"),str(work/"engine.o"),"-o",str(out/name),*(w for w in GIO if w.startswith("-l")),"-Xlinker","--gc-sections","-Xlinker","-z","-Xlinker","relro","-Xlinker","-z","-Xlinker","now"],env=sdk.ENV,capture_output=True,text=True)
            if done.returncode:
                sys.exit("\n".join(l for l in done.stderr.splitlines() if "error:" in l) or done.stderr[-3000:])
            for l in done.stderr.splitlines():
                if "warning:" in l and "mktemp" not in l and "/PacificTelemetry/" not in l and not any(p.name in l for p in shared[:3]):
                    print(l)
            subprocess.run(["strip","--strip-unneeded",str(out/name)],check=True)
        with concurrent.futures.ThreadPoolExecutor() as pool:
            jobs = [pool.submit(program,"pacific-adaptive",HERE/"Engine/main.swift")]
            if tests:
                jobs.append(pool.submit(program,"checks",HERE/"Tests/checks.swift"))
            for job in jobs:
                job.result()


def app(out):
    name = "Adaptive Engine"
    shutil.rmtree(out/f"{name}.app",ignore_errors=True)
    with tempfile.TemporaryDirectory(prefix="adaptive-app-") as folder:
        source = Path(folder)/name
        shutil.copytree(HERE/"App",source)
        shutil.copy(HERE/"Shared/State.swift",source)
        subprocess.run(["pacific","convert",str(source),"--out",str(out)],check=True,env=dict(os.environ,PACIFIC_APP_DEVELOPER="User 0101 + Codex / Claude"))
    import plistlib
    info = out/f"{name}.app/Contents/Info.plist"
    meta = plistlib.loads(info.read_bytes())
    meta.update(plistlib.loads((HERE/"App/Info.plist").read_bytes()))
    meta["PKConvertedFrom"]=str(HERE/"App")
    info.write_bytes(plistlib.dumps(meta))
    helpers = out/f"{name}.app/Contents/Helpers"
    helpers.mkdir()
    for file in ("pacific-adaptive","pacific-adaptive-recover","pacific-adaptive-guard","pacific-adaptive-tell","pacific-adaptive-review"):
        shutil.copy(out/file,helpers)
    shutil.copytree(HERE/"units",helpers/"units")


if __name__ == "__main__":
    out = HERE/"build"
    out.mkdir(exist_ok=True)
    engine(out,"--tests" in sys.argv)
    if len(sys.argv) < 2:
        app(out)
    print("Built in",os.path.relpath(out))
