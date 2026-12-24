"""The inner side of a Windows app's sandbox. windows_service.py shows this file to the sandbox, which has no other code of Pacific.

    windows_inside.py run BLOCKED FILE [ARGUMENT…]    a Windows program, and everything that it starts
    windows_inside.py prepare BLOCKED                 a new Windows folder
    windows_inside.py icon FILE                       the program's own icon as a PNG, to standard output
"""
import ctypes as c
import io
import os
import struct
import subprocess
import sys

WINE, SERVER = "/usr/bin/wine", "/usr/bin/wineserver"


def wall(blocked):
    """Landlock: no way to the desktop's abstract sockets, which come along with the internet, and none to local services.
    Returns whether it stands. Numbers: Linux UAPI, landlock.h."""
    lib = c.CDLL(None, use_errno=True)
    lib.syscall.restype = c.c_long
    if lib.syscall(444, None, c.c_size_t(0), c.c_uint32(1)) < 6:        # scopes came with ABI 6
        return False
    connect = 2
    rules = lib.syscall(444, struct.pack("QQQ", 0, connect if blocked else 0, 3), c.c_size_t(24), c.c_uint32(0))
    if rules < 0:
        return False
    try:
        for port in range(65536) if blocked else ():
            if port not in blocked and lib.syscall(445, rules, 2, struct.pack("QQ", connect, port), 0) < 0:
                return False
        return lib.prctl(38, 1, 0, 0, 0) == 0 and lib.syscall(446, rules, 0) == 0
    finally:
        os.close(rules)


def run(path, *arguments):
    if path.lower().endswith(".msi"):
        program = [WINE, "msiexec", "/i", path, *arguments]
    elif path.lower().endswith((".bat", ".cmd")):
        program = [WINE, "cmd", "/c", path, *arguments]
    else:
        program = [WINE, path, *arguments]
    folder = path.rpartition("\\")[0].replace("C:", os.environ["WINEPREFIX"]+"/drive_c", 1).replace("\\", "/")
    code = subprocess.run(program, cwd=folder if os.path.isdir(folder) else "/").returncode
    # A setup or a launcher may end before the program that it started.
    subprocess.run([SERVER, "-w"])
    return code


def prepare():
    code = subprocess.run([WINE, "wineboot", "-i"]).returncode
    subprocess.run([SERVER, "-w"])
    return code


def pictures(data):
    """The icon of a Windows program as an .ico file: its first group with all sizes. Every position is checked by the slices."""
    def u16(at): return struct.unpack_from("<H", data, at)[0]
    def u32(at): return struct.unpack_from("<I", data, at)[0]
    pe = u32(60)
    if data[:2] != b"MZ" or data[pe:pe+4] != b"PE\0\0":
        raise ValueError
    sections, optional = u16(pe+6), u16(pe+20)
    wide = u16(pe+24) == 0x20b
    resource = u32(pe+24+(112 if wide else 96)+16)
    table = [struct.unpack_from("<IIII", data, pe+24+optional+40*i+8) for i in range(min(sections, 96))]
    def place(address):
        for size, start, raw, offset in table:
            if start <= address < start+max(size, raw):
                return offset+address-start
        raise ValueError
    root = place(resource)
    def entries(at):
        count = u16(at+12)+u16(at+14)
        return [(u32(at+16+8*i), u32(at+20+8*i)) for i in range(min(count, 4096))]
    def leaf(value):
        for _ in range(3):
            if not value & 0x80000000:
                break
            value = entries(root+(value & 0x7fffffff))[0][1]
        address, size = u32(root+value), u32(root+value+4)
        at = place(address)
        if size > 4*1024*1024:
            raise ValueError
        return data[at:at+size]
    kinds = dict(entries(root))
    group = leaf(entries(root+(kinds[14] & 0x7fffffff))[0][1])
    images = dict(entries(root+(kinds[3] & 0x7fffffff)))
    head, body, found = b"", b"", []
    for i in range(min(struct.unpack_from("<H", group, 4)[0], 32)):
        entry = group[6+14*i:20+14*i]
        found.append((entry[:8], leaf(images[struct.unpack_from("<H", entry, 12)[0]])))
    for entry, image in found:
        head += entry+struct.pack("<II", len(image), 6+16*len(found)+len(body))
        body += image
    return struct.pack("<HHH", 0, 1, len(found))+head+body


def icon(path):
    from PIL import Image
    with open(path, "rb") as stream:
        file = Image.open(io.BytesIO(pictures(stream.read(256*1024*1024))), formats=["ICO"])
    size = max(file.info["sizes"])
    if max(size) > 512:
        raise ValueError
    file.size = size
    picture = file.convert("RGBA").resize((96, 96), Image.Resampling.LANCZOS)
    picture.save(sys.stdout.buffer, "PNG")
    return 0


def main(verb, *rest):
    if verb == "icon":
        return icon(*rest)
    if not wall({int(n) for n in rest[0].split(",") if n}):
        print("The sandbox is not complete, so nothing was started.", file=sys.stderr)
        return 70
    return prepare() if verb == "prepare" else run(*rest[1:])


if __name__ == "__main__":
    sys.exit(main(*sys.argv[1:]))
