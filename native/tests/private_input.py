"""Give the nested Wayland backend a seat before it requests input devices."""
import array
import os
import re
import socket
import struct
import subprocess as sp
import time


def connect(stack,d,server):
    sock = stack.enter_context(socket.socket(socket.AF_UNIX))
    sock.connect(d+"/wayland-0")
    peer = sock.getsockopt(socket.SOL_SOCKET, socket.SO_PEERCRED, 12)
    if server.poll() is not None or struct.unpack("3i",peer)[:2] != (server.pid,os.getuid()):
        raise RuntimeError("Refusing input outside the private test server")
    os.environ["WAYLAND_DISPLAY"] = "wayland-0"
    info = sp.check_output(["wayland-info"], text=True, timeout=5)
    manager = int(re.search(r"interface: 'zwlr_virtual_pointer_manager_v1'.*name:\s*(\d+)",info)[1])

    def send(obj,op,*fields):
        raw = b"".join(f if isinstance(f,bytes) else struct.pack("=I",f) for f in fields)
        sock.sendall(struct.pack("=II",obj,(len(raw)+8)<<16 | op)+raw)

    name = b"zwlr_virtual_pointer_manager_v1\0"
    send(1,1,2)
    send(2,0,manager,len(name),name.ljust((len(name)+3)//4*4,b"\0"),1,3)
    send(3,0,0,4)

    return send,keyboard(info,sock,send)


def keyboard(info,sock,send):
    def bind(obj,iface):
        index=int(re.search("interface: '"+iface+r"'.*name:\s*(\d+)",info)[1])
        name=iface.encode()+b"\0"
        send(2,0,index,len(name),name.ljust((len(name)+3)//4*4,b"\0"),1,obj)
    bind(5,"zwp_virtual_keyboard_manager_v1")
    bind(6,"wl_seat")
    send(5,0,6,7)
    layout=b'''xkb_keymap {
        xkb_keycodes { include "evdev+aliases(qwerty)" };
        xkb_types { include "complete" };
        xkb_compat { include "complete" };
        xkb_symbols { include "pc+us+inet(evdev)" };
    };\0'''
    with os.fdopen(os.memfd_create("layout"),"wb") as fd:
        fd.write(layout)
        fd.seek(0)
        sock.sendmsg([struct.pack("=IIII",7,16<<16,1,len(layout))],
                     [(socket.SOL_SOCKET,socket.SCM_RIGHTS,array.array("i",[fd.fileno()]))])
    send(7,2,0,0,0,0)
    time.sleep(.25)

    def key(code):
        for state in (1,0):
            send(7,1,int(time.monotonic()*1000)&0xffffffff,code,state)
            time.sleep(.045)
        time.sleep(.24)
    return key
