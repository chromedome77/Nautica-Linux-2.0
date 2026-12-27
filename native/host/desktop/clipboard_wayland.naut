"""The general selection of one Wayland seat. All proxies live on the clipboard event loop."""
import asyncio
import os
import secrets

from host.core.safety import audit


async def ready(fd, writing=False):
    loop = asyncio.get_running_loop()
    wake = loop.create_future()
    def resume():
        if not wake.done():
            wake.set_result(None)
    (loop.add_writer if writing else loop.add_reader)(fd, resume)
    try:
        await wake
    finally:
        (loop.remove_writer if writing else loop.remove_reader)(fd)


class Offer:
    """Read from this exact offer. A later copy can never supply bytes for it."""
    def __init__(self, device, proxy):
        self.device, self.proxy, self.types = device, proxy, []
        self.sensitive = False
        proxy.dispatcher["offer"] = self.advertise

    def advertise(self, _, name):
        if name == "x-kde-passwordManagerHint":
            self.sensitive = True
        if len(self.types) < 256 and len(name) <= 256:
            self.types.append(name)

    async def get(self, kind, most):
        if self.device.selection is not self or kind not in self.types:
            return None
        fd, write = os.pipe()
        try:
            try:
                self.proxy.receive(kind, write)
                self.device.flush()
            finally:
                os.close(write)
            os.set_blocking(fd, False)
            data = bytearray()
            async with asyncio.timeout(5):
                while len(data) <= most:
                    try:
                        piece = os.read(fd, 65536)
                    except BlockingIOError:
                        await ready(fd)
                        continue
                    if not piece:
                        return bytes(data) if self.device.selection is self else None
                    data.extend(piece)
        except (OSError, RuntimeError):
            pass
        finally:
            os.close(fd)
        return None


class Desktop:
    def open(self, changed):
        from pywayland.client import Display
        from pywayland.protocol.ext_data_control_v1 import ExtDataControlManagerV1
        from pywayland.protocol.wayland import WlSeat
        self.loop = asyncio.get_running_loop()
        self.changed, self.selection, self.offers, self.sources, self.writes = changed, None, {}, {}, set()
        self.display = Display()
        self.display.connect()
        self.fd = self.display.get_fd()
        self.registry = self.display.get_registry()
        have = {}

        def found(registry, number, name, version):
            for kind in (ExtDataControlManagerV1, WlSeat):
                if name == kind.name and name not in have:
                    have[name] = registry.bind(number, kind, 1)
        self.registry.dispatcher["global"] = found
        self.display.roundtrip()
        self.manager, self.seat = have[ExtDataControlManagerV1.name], have[WlSeat.name]
        self.device = self.manager.get_data_device(self.seat)
        self.device.dispatcher["data_offer"] = self.introduce
        self.device.dispatcher["selection"] = self.select
        self.device.dispatcher["primary_selection"] = self.primary
        self.device.dispatcher["finished"] = lambda _: self.lost()
        self.loop.add_reader(self.fd, self.dispatch)
        self.flush()

    def introduce(self, device, proxy):
        self.offers[proxy] = Offer(self, proxy)

    def primary(self, device, proxy):
        if proxy:
            self.offers.pop(proxy).proxy.destroy()

    def select(self, device, proxy):
        if self.selection:
            self.selection.proxy.destroy()
        self.selection = self.offers.pop(proxy) if proxy else None
        if self.selection and any(marker in self.selection.types for marker in self.sources.values()):
            return
        self.changed(self.selection)

    def dispatch(self):
        try:
            self.display.dispatch(block=True)
            if self.device:
                self.flush()
        except (RuntimeError, OSError):
            self.lost()

    def flush(self):
        if self.display.flush() < 0:
            self.loop.add_writer(self.fd, self.flush)
        else:
            self.loop.remove_writer(self.fd)

    def lost(self):
        self.loop.remove_reader(self.fd)
        self.loop.remove_writer(self.fd)
        self.device = None
        self.changed(None, lost=True)

    def put(self, forms):
        if not self.device:
            raise OSError("No seat")
        if not forms:
            self.device.set_selection(None)
        else:
            source = self.manager.create_data_source()
            marker = "application/x-pacific-source-"+secrets.token_hex(12)
            self.sources[source] = marker
            source.dispatcher["send"] = lambda _, kind, fd: self.send(fd, forms.get(kind))
            source.dispatcher["cancelled"] = self.cancelled
            for name in (*forms, marker):
                source.offer(name)
            self.device.set_selection(source)
        self.flush()

    def cancelled(self, source):
        del self.sources[source]
        source.destroy()

    def send(self, fd, value):
        if value is None or len(self.writes) >= 12:
            os.close(fd)
            return
        task = self.loop.create_task(self.deliver(fd, value))
        self.writes.add(task)
        task.add_done_callback(self.writes.discard)

    async def deliver(self, fd, value):
        try:
            os.set_blocking(fd, False)
            async with asyncio.timeout(20):
                data = await value() if callable(value) else value
                view = memoryview(data or b"")
                while view:
                    try:
                        view = view[os.write(fd, view):]
                    except BlockingIOError:
                        await ready(fd, True)
        except OSError:
            pass
        except Exception:
            audit("service_failed")
        finally:
            os.close(fd)

    def finish(self):
        if hasattr(self, "fd"):
            self.loop.remove_reader(self.fd)
            self.loop.remove_writer(self.fd)
        if getattr(self, "display", None):
            self.display.disconnect()
