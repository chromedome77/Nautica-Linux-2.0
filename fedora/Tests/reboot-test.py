"""Drive a real GRUB menu, Fedora kernel and systemd over QEMU serial."""
import os, pathlib, re, secrets, select, subprocess, sys, time

cases = ("now","auto","interactive","sos","skip","broken","cancel","defer","console")
assert os.getuid() and pathlib.Path("root/nautica-test-disk").is_file()
qemu = ["qemu-system-x86_64","-no-user-config","-nodefaults","-machine","q35,accel=kvm",
        "-cpu","host","-m","4096","-smp","4","-nic","none","-display","none",
        "-serial","stdio","-monitor","none","-no-reboot"]
for name in ("boot","root"):
    qemu.extend(["-drive",f"file=case-{name}.raw,format=raw,if=virtio"])


def boot(args, expect, mode, code=b""):
    password = secrets.token_urlsafe(24).encode()
    inputs = [(b"Choose I or Enter within 90 seconds  ", b"" if mode=="skip" else b"i"),
              (b"Welcome name  ", b"" if mode=="defer" else b"admin"),
              (b"Welcome password  ",b"admin"),(b"Owner code  ",code),
              (b"New password  ",password),(b"Repeat new password  ",password)]
    buf = b""
    end = time.monotonic()+65
    with subprocess.Popen(qemu+args, stdin=subprocess.PIPE,stdout=subprocess.PIPE,stderr=subprocess.STDOUT) as p:
        try:
            while time.monotonic() < end:
                if not select.select([p.stdout],[],[],.25)[0]:
                    continue
                data = os.read(p.stdout.fileno(),8192)
                if not data:
                    break
                buf += data
                if b"Freezing execution" in buf: break
                for i,(prompt,answer) in enumerate(inputs):
                    if prompt in buf:
                        p.stdin.write(answer+b"\r")
                        p.stdin.flush()
                        inputs.pop(i)
                        break
        finally:
            if p.poll() is None:
                p.kill()
            p.wait()
    match = re.search(rb"Owner code   ([0-9A-F]{12})",buf)
    safe = re.sub(rb"\x1b\[[0-9;?]*[a-zA-Z]",b"",buf)
    safe = re.sub(rb"Owner code   [0-9A-F]{12}",b"Owner code   [hidden]",safe)
    safe = safe.replace(password,b"[hidden]")
    if code:
        safe = safe.replace(code,b"[hidden]")
    if expect not in buf or password in buf:
        print(safe[-3400:].decode(errors="replace"))
        raise SystemExit("QEMU failure for "+mode)
    if code:
        assert code not in buf
    if mode in ("auto","now") and b"REBOOT PASSED" in expect:
        assert b"Login rendered" in buf
    if mode != "now" and b"REBOOT PASSED" in expect:
        assert b"GRUB selecting 0-nautica-linux-2" in buf and b"QEMU starting systemd" in buf
    return match[1] if match else b""


for mode in sys.argv[1:] or cases:
    assert mode in cases
    for disk in ("root","boot"):
        subprocess.run(["cp","--reflink=auto",disk+".raw","case-"+disk+".raw"],check=True)
    print("Testing",mode,flush=True)
    code = boot(["-kernel",os.environ["VM_KERNEL"],"-append",
                 "console=ttyS0 root=/dev/vdb rw quiet loglevel=3 panic=1 nautica.test="+mode],
                b"QEMU REBOOT PASSED now" if mode=="now" else b"VM PREPARED",mode)
    if mode=="now":
        print("PASS",mode,flush=True)
        continue
    firmware = []
    if os.getenv("NAUTICA_TEST_EFI")=="1":
        subprocess.run(["cp","/usr/share/edk2/ovmf/OVMF_VARS.fd","vars.fd"],check=True)
        firmware = ["-drive","if=pflash,unit=0,format=raw,readonly=on,file=/usr/share/edk2/ovmf/OVMF_CODE.fd",
                    "-drive","if=pflash,unit=1,format=raw,file=vars.fd"]
    boot([*firmware,"-cdrom","grub.iso","-boot","d"],b"QEMU REBOOT PASSED "+mode.encode(),mode,code)
    print("PASS",mode,flush=True)
