"""Private request pipe and atomic replies for each Settings service."""
from contextlib import contextmanager
from host.core.safety import audit
import os
from pathlib import Path
import select
import tempfile
import threading


def framed(receive):
    # A FIFO read may contain several complete writes. Preserve their order and the last visible reply.
    def handle(self,packet,stopped):
        reply=None
        for record in packet.split(b"\x1e"):
            if record:
                value=receive(self,record,stopped)
                if value is not None:reply=value
        return reply
    return handle


def serve(directory, fd, stopping, controller):
    try:
        _serve(directory, fd, stopping, controller)
    finally:
        if hasattr(controller,"close"):
            controller.close()


def _serve(directory, fd, stopping, controller):
    while not stopping.is_set():
        timeout = controller.timeout() if hasattr(controller,"timeout") else None
        ready = select.select([fd], [], [], timeout)[0]
        packet = os.read(fd, 4096) if ready else b"timeout"
        if stopping.is_set():
            break
        try:
            if len(packet)>=4096 or b"\0" in packet or b"\n" in packet:
                audit("request_rejected")
                raise ValueError
            text = controller.handle(packet, stopping.is_set)
            if text is None:
                continue
            if len(text.encode("utf-8"))>1024*1024:
                audit("invalid_reply")
                raise ValueError
        except Exception:
            audit("service_failed")
            if hasattr(controller, "close"):
                controller.close()
            else:
                controller = type(controller)()
            text = "error\n"
        finally:
            del packet
        if not stopping.is_set():
            try:
                (directory/"next").write_text(text, encoding="utf-8")
                os.replace(directory/"next", directory/"status")
            except OSError:
                audit("service_failed")
                if hasattr(controller,"close"):
                    controller.close()
        stopping.wait(0.01 if getattr(controller,"realtime",False) else 0.25)


@contextmanager
def channel(command, service, controller):
    """Session-specific, no persisted requests, no guest mount or host bus."""
    temp = "/dev/shm" if service in ("system", "mail", "player", "traffic", "assistant", "insights", "github", "clipboard", "front", "variants", "recorder") else None
    with tempfile.TemporaryDirectory(prefix=f"pacific-{service}-", dir=temp) as name:
        folder = Path(name)
        os.mkfifo(folder/"request", mode=0o600)
        if hasattr(controller,"open"):
            controller.open(folder)
        fd = os.open(folder/"request", os.O_RDWR | os.O_NONBLOCK | os.O_CLOEXEC)
        stopping = threading.Event()
        worker = threading.Thread(target=serve, args=(folder, fd, stopping, controller), daemon=True)
        index = command.index("--")
        command[index:index] = ["--ro-bind", name, "/run/"+service]
        if service=="mail":
            index=command.index("--")
            command[index:index]=["--bind",str(controller.body),"/run/mail/body"]
        worker.start()
        try:
            yield
        finally:
            stopping.set()
            try:
                os.write(fd, b'quit')
            except BlockingIOError:
                pass
            worker.join({'front':6,'recorder':20,'system':12,'camera':9,'preview':9}.get(service,0.25))
            os.close(fd)
            if hasattr(controller,"finish"):
                controller.finish()
