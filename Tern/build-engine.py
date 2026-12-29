"""Compile only Tern's private PacificWeb client. System Chromium, its sandbox and helper stay stock."""
from pathlib import Path
import shlex
import shutil
import subprocess
from concurrent.futures import ThreadPoolExecutor

desktop = Path(__file__).resolve().parents[1]
build = Path(".build")
engine = build / "web/engine"
if (desktop/"web/engine/pacificweb.h").read_bytes() != Path("/usr/lib/pacific-swift/include/web/pacificweb.h").read_bytes():
    raise SystemExit("Installed PacificWeb and source headers differ")
shutil.copytree(desktop/"web/engine", engine, dirs_exist_ok=True)
# Desktop 3.0-6.1 only accepts GPU frames. Use the local Nautica software paint
# backport until Desktop ships the same callback.
if "void Page::painted(" not in (engine/"page.cc").read_text():
    subprocess.run(["patch","-s","--fuzz=0","-p1","-i",Path("software-frames.patch").resolve()],cwd=engine,check=True)
(build/"sdk/C").mkdir(parents=True, exist_ok=True)
shutil.copyfile(desktop/"sdk/C/userfiles.h", build/"sdk/C/userfiles.h")

# Swift's didStart delegate runs after the request. Reject unsafe navigations where
# Chromium asks for approval, including server redirects and navigation within frames.
def body(src, method, new):
    if src.count(method) != 1:
        raise SystemExit("PacificWeb signature changed: " + method)
    start = src.index("{", src.index(method))
    end = src.index("\n}", start)
    return src[:start+1] + "\n" + new + src[end:]

shutil.copyfile("bindings.cc",engine/"bindings.cc")
page = (engine/"page.cc").read_text()
page = body(page, 'bool pw_can_navigate(const char *address)', '''
    if (!address || g_ascii_strncasecmp(address,"https://",8) || strpbrk(address,"\\\\\\r\\n\\t"))
        return false;
    CefURLParts parts;
    return CefParseURL(address, parts) && parts.host.length && !parts.username.length && !parts.password.length;
''')
page = page.replace('if (!pw_can_navigate(to.c_str()))\n\t\treturn true;\n\tif (!known(scheme_of(to)))', '''
    if (!pw_can_navigate(to.c_str())) {
        if (frame->IsMain() && to != "about:blank")
            tell([](Page *me) { if (me->on.failed) me->on.failed(me->owner,"",-20,"HTTPS only"); });
        return to != "about:blank";
    }
    if (!known(scheme_of(to)))''',1)
assert 'me->on.failed(me->owner,"",-20' in page
page = body(page, "bool Page::OnBeforePopup(", '''
    std::string target = utf8(url);
    if (gesture && pw_can_navigate(target.c_str())) {
        auto where = how == CEF_WOD_NEW_BACKGROUND_TAB ? PW_TAB_BEHIND : PW_TAB;
        tell([target,where](Page *me) { if (me->on.open) me->on.open(me->owner,target.c_str(),where); });
    } else
        tell([](Page *me) { if (me->on.popup) me->on.popup(me->owner,""); });
    return true;
''')
for method,what,cancel in [("OnFileDialog","File uploads","callback->Cancel();"),("OnBeforeDownload","Downloads","")]:
    page = body(page, "bool Page::"+method+"(", f'''
    {cancel}
    tell([](Page *me) {{ if (me->on.failed) me->on.failed(me->owner,"",-20,"{what} are disabled in Tern."); }});
    return true;
''')
page += '\nextern "C" __attribute__((visibility("default"))) int tern_restricted_v1() { return 1; }\n'
(engine/"page.cc").write_text(page)
view = (engine/"view.cc").read_text()
view = body(view, "bool Page::StartDragging(", '    return false;')
start = view.index('gtk_drag_dest_set(widget')
end = view.index('gtk_widget_show(widget)',start)
(engine/"view.cc").write_text(view[:start]+view[end:])

def flags(option,*names):
    return shlex.split(subprocess.check_output(["pkg-config",option,*names],text=True))

subprocess.run(["bash","build-wrapper.sh"],check=True)
base = ["g++","-std=c++20","-O2","-fPIC","-fvisibility=hidden","-fvisibility-inlines-hidden","-fno-rtti",
    "-fstack-protector-strong","-DUSING_CEF_SHARED","-DNDEBUG","-DCEF_API_VERSION=15800","-I/usr/include/cef",
    "-Wno-deprecated-declarations",*flags("--cflags","gtk+-3.0","gdk-wayland-3.0")]
def compile(part):
    target = build / (part + ".o")
    subprocess.run([*base,"-c",engine/(part+".cc"),"-o",target],check=True)
    return target

with ThreadPoolExecutor(4) as pool:
    objects = list(pool.map(compile, ["draw","view","page","engine","bindings"]))
subprocess.run(["g++","-shared","-Wl,-z,relro,-z,now,-z,defs,-soname,libpacificweb.so",*objects,
    build/"wrapper.a","-L/usr/lib/cef","-lcef","-Wl,-rpath,/usr/lib/cef",
    *flags("--libs","gtk+-3.0","gdk-wayland-3.0","wayland-client","wayland-egl","egl","glesv2"),
    "-o",build/"libpacificweb.so"],check=True)
