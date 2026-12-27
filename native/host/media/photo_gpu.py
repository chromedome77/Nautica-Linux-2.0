"""Preview's graphics card helper, and the door between it and the photo.

    photo_gpu.py                starts the helper, gives up the card's devices, and becomes photo_engine.py
    photo_gpu.py serve FD       is the helper: it gets pixels and tables of numbers over a socket, and never sees a file

Both run in the sealed namespace that photo_service.py makes. Landlock keeps the devices away from everything that decodes a photo.
"""
import ctypes as c
import json
import mmap
import os
from pathlib import Path
import select
import socket
import subprocess
import sys

HERE = Path(__file__).resolve().parent
LIBRARY = "libpacific-photo.so"
MOST = 400_000_000*6
INTS = ("width","height","deep_in","deep_out","tones","map","mapWidth","mapHeight","points","look")
FLOATS = ("noiseTone","noiseColour","clarity","regions","saturation","vibrance","sharpness","vignette",
          "m0","m1","m2","m3","m4","m5","det","frameWidth","frameHeight","x0","y0","x1","y1")


class Recipe(c.Structure):
    _fields_ = [(n,c.c_int) for n in INTS]+[(n,c.c_float) for n in FLOATS]


# ---------------------------------------------------------------- the helper
def library(path=None):
    lib = c.CDLL(str(path or HERE/LIBRARY))
    lib.photo_error.restype = c.c_char_p
    lib.photo_recipe.restype = c.c_size_t
    lib.photo_load.argtypes = [c.c_int,c.c_void_p,c.c_size_t,c.c_int,c.c_int,c.c_int]
    lib.photo_pin.argtypes, lib.photo_unpin.argtypes = [c.c_void_p,c.c_size_t], [c.c_void_p]
    lib.photo_screen.argtypes = [c.c_void_p,c.c_size_t]
    lib.photo_run.argtypes = [c.c_int,c.c_void_p,c.c_void_p,c.c_size_t,c.c_void_p,c.c_size_t,c.c_void_p,c.c_size_t,c.c_int,c.c_void_p]
    if lib.photo_recipe() != c.sizeof(Recipe):
        raise OSError("Another version of the library")
    return lib


class Shared:
    """Memory that came with a message."""
    def __init__(self, fd):
        size = os.fstat(fd).st_size
        if not 0 < size <= MOST:
            raise ValueError("size")
        self.size = size
        self.map = mmap.mmap(fd,size)
        self.view = c.c_char.from_buffer(self.map)
        self.at = c.addressof(self.view)

    def close(self):
        del self.view
        self.map.close()


class Places:
    """The files with pictures for the screen. The engine uses a few of them in turns, so they stay in reach of the card."""
    def __init__(self, lib):
        self.lib, self.known = lib, {}

    def at(self, fd):
        about = os.fstat(fd)
        key = about.st_dev, about.st_ino, about.st_size
        place, pinned = self.known.pop(key,None) or (Shared(fd),False)
        if key[2] > LONG:               # a whole photo comes once
            return place, True
        self.known[key] = place, pinned
        while len(self.known) > 4:
            self.drop(next(iter(self.known)))
        return place, False

    def again(self, fd):
        """Pin a place that has been used, because it will probably be used again."""
        about = os.fstat(fd)
        key = about.st_dev, about.st_ino, about.st_size
        if key in self.known and not self.known[key][1]:
            place = self.known[key][0]
            self.known[key] = place, self.lib.photo_pin(place.at,place.size) == 0

    def drop(self, key):
        place, pinned = self.known.pop(key)
        if pinned:
            self.lib.photo_unpin(place.at)
        place.close()


LONG = 64 << 20          # bytes of the largest picture that stays in reach


def serve(fd):
    line = socket.socket(fileno=fd)
    try:
        lib = library()
        code = lib.photo_start()
    except OSError:
        code = -1
    line.send(json.dumps({"ready":code == 0}).encode())
    bars = (c.c_uint32*384)()
    places = Places(lib) if code == 0 else None
    while code == 0:
        data, fds, _, _ = socket.recv_fds(line,8192,3)
        if not data:
            return
        parts = []
        try:
            wish = json.loads(data)
            straight = wish["do"] == "run" and int(wish["recipe"]["deep_out"]) == 3
            parts = [Shared(f) for f in (fds[:1] if straight else fds)]
            if straight:
                place, once = places.at(fds[1])
                if once:
                    parts.append(place)
            if wish["do"] == "load":
                pixels, = parts
                done = lib.photo_load(int(wish["slot"]),pixels.at,pixels.size,int(wish["w"]),int(wish["h"]),int(wish["deep"]))
            elif wish["do"] == "screen":
                table, = parts
                done = lib.photo_screen(table.at,table.size)
            else:
                recipe = Recipe(**{n:int(wish["recipe"][n]) for n in INTS},**{n:float(wish["recipe"][n]) for n in FLOATS})
                numbers, out = (parts[0],place) if straight else parts
                split = int(wish["steps"])*8            # doubles first, then floats
                if not 0 < split < numbers.size:
                    raise ValueError("size")
                skip = 16 if recipe.deep_out == 3 else 0        # a picture for the screen begins with its size
                done = lib.photo_run(int(wish["slot"]),c.addressof(recipe),numbers.at+split,(numbers.size-split)//4,numbers.at,split//8,
                                     out.at+skip,max(0,out.size-skip),int(bool(wish.get("shown"))),c.addressof(bars))
            answer = {"ok":done == 0,"why":"" if done == 0 else lib.photo_error(done).decode()}
            if done == 0 and wish["do"] == "run" and recipe.deep_out == 3:
                answer["bars"] = list(bars)
                if not once:
                    places.again(fds[1])
        except (ValueError,TypeError,KeyError,IndexError,OSError) as problem:
            answer = {"ok":False,"why":type(problem).__name__}
        finally:
            for part in parts:
                part.close()
            for f in fds:
                os.close(f)
        line.send(json.dumps(answer).encode())


# ---------------------------------------------------------------- the door
class Beneath(c.Structure):
    _layout_ = "ms"
    _pack_ = 1
    _fields_ = [("allowed",c.c_uint64),("parent",c.c_int32)]


def landlock():
    """Whether this kernel can keep the devices away. Without it the card isn't used."""
    return os.uname().machine == "x86_64" and c.CDLL(None,use_errno=True).syscall(444,None,c.c_size_t(0),1) > 0


READ, WRITE, ALL = 1 | 4 | 8, 1 | 2 | 4, (1 << 13)-1        # execute, read, list; execute, write, read a file; all of version 1


def give_up_devices(places=(("/usr",READ),("/engine",READ),("/photo",READ),("/proc",READ),("/out",ALL),("/tmp",ALL),("/dev/shm",ALL),
                            ("/dev/null",WRITE),("/dev/zero",WRITE),("/dev/random",WRITE),("/dev/urandom",WRITE))):
    """From here on this process, and all that it starts, can open nothing but these. Any failure ends it."""
    lib = c.CDLL(None,use_errno=True)
    lib.syscall.restype = c.c_long
    def sure(result):
        if result < 0:
            raise OSError(c.get_errno(),"Landlock")
        return result
    handled = c.c_uint64(ALL)
    rules = sure(lib.syscall(444,c.byref(handled),c.c_size_t(8),0))
    for place, allowed in places:
        fd = os.open(place,os.O_PATH | os.O_CLOEXEC)
        sure(lib.syscall(445,rules,1,c.byref(Beneath(allowed,fd)),0))
        os.close(fd)
    sure(lib.prctl(38,1,0,0,0))
    sure(lib.syscall(446,rules,0))
    os.close(rules)


def main():
    if sys.argv[1:2] == ["serve"]:
        return serve(int(sys.argv[2]))
    ours, theirs = socket.socketpair(socket.AF_UNIX,socket.SOCK_SEQPACKET)
    subprocess.Popen(["/usr/bin/python3","-I","-B",__file__,"serve",str(theirs.fileno())],pass_fds=[theirs.fileno()],
                     stdin=subprocess.DEVNULL,stdout=subprocess.DEVNULL,stderr=subprocess.DEVNULL,env={"PATH":"/usr/bin","CUDA_CACHE_DISABLE":"1"})
    theirs.close()
    give_up_devices()
    os.set_inheritable(ours.fileno(),True)
    os.execv("/usr/bin/python3",["/usr/bin/python3","-I","-B",str(HERE/"photo_engine.py"),"--card",str(ours.fileno())])


# ---------------------------------------------------------------- the engine's end of the line
class Card:
    """Asks the helper. Any answer but the right one ends the use of the card, and the processor goes on."""
    def __init__(self, fd):
        self.line = socket.socket(fileno=fd)
        self.line.settimeout(20)
        self.ready = None
        self.slots = [None,None]
        self.drew = False       # whether it calculated the last picture
        self.table = None       # whose colours for the screen the card has

    def ask(self, wish, fds=()):
        socket.send_fds(self.line,[json.dumps(wish).encode()],fds)
        return json.loads(self.line.recv(16384) or b"{}")

    def works(self, wait=False):
        """Whether the card is ready. While it starts, the processor draws, so that the first picture doesn't wait."""
        if self.ready is None:
            if not wait and not select.select([self.line],[],[],0)[0]:
                return False
            try:
                self.ready = json.loads(self.line.recv(8192) or b"{}").get("ready") is True
            except (OSError,ValueError):
                self.ready = False
        return self.ready

    @staticmethod
    def memory(size):
        fd = os.memfd_create("pacific-photo",os.MFD_CLOEXEC)
        os.ftruncate(fd,size)
        return fd, mmap.mmap(fd,size)

    def screen(self, key, table):
        """Give the card the screen's own colour for each of the 16.7 million colours. key says whose they are."""
        if self.table is not key:
            self.table = None
            fd, room = self.memory(table.nbytes)
            try:
                room[:] = memoryview(table).cast("B")
                if not self.works() or not self.ask({"do":"screen"},[fd]).get("ok"):
                    return False
            except (OSError,ValueError):
                self.ready = False
                return False
            finally:
                os.close(fd)
            self.table = key
        return True

    def colours(self, source, recipe, first, neutral, tones, regions, maps, steps, shape, deep_out, into=None, shown=False):
        """The finished pixels as an array, or None when the processor has to do it. With into, an open file with room for 16 bytes and
        the picture as RGBA, they go straight there and the answer is the histogram. shown: in the colours of screen()."""
        import numpy as np
        if not self.works():
            return None
        h, w = source.pixels.shape[:2]
        deep = source.pixels.dtype != np.uint8
        fds = []
        try:
            slot = int(max(w,h) > 4096)                 # one place for the screen's copy, one for a whole photo
            if self.slots[slot] is not source:
                self.slots[slot] = None
                fd, room = self.memory(source.pixels.nbytes)
                fds.append(fd)
                np.frombuffer(room,source.pixels.dtype)[:] = source.pixels.reshape(-1)
                if not self.ask({"do":"load","slot":slot,"w":w,"h":h,"deep":int(deep)},[fd]).get("ok"):
                    return None
                self.slots[slot] = source
            a, b, (mw, mh) = maps
            doubles = np.concatenate(steps).astype(np.float64)
            floats = [np.asarray(p,np.float32).reshape(-1) for p in (*first,*neutral,tones,regions,a,b)]
            fd, room = self.memory(doubles.nbytes+sum(p.nbytes for p in floats))
            fds.append(fd)
            np.frombuffer(room,np.float64,len(doubles))[:] = doubles
            np.concatenate(floats,out=np.frombuffer(room,np.float32,offset=doubles.nbytes))
            kind = np.uint16 if deep_out else np.uint8
            if into is None:
                fd, room = self.memory(w*h*3*kind().nbytes)
                fds.append(fd)
            numbers = {**recipe,**shape,"width":w,"height":h,"deep_in":int(deep),"deep_out":3 if into is not None else int(deep_out),
                       "mapWidth":mw,"mapHeight":mh,"points":len(steps[0])}
            got = self.ask({"do":"run","slot":slot,"steps":len(doubles),"recipe":numbers,"shown":int(shown)},fds[-2:] if into is None else [fds[-1],into])
            if not got.get("ok"):
                return None
            self.drew = True
            if into is not None:
                return np.array(got["bars"],float).reshape(3,128)
            return np.frombuffer(room,kind).reshape(h,w,3)
        except (OSError,ValueError):
            self.ready = False
            return None
        finally:
            for fd in fds:
                os.close(fd)


if __name__ == "__main__":
    main()
