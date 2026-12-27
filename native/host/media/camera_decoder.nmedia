"""Decode one picture after another, sealed off: no files, no network, no desktop.

Bytes come in on standard input and a small JPEG goes out. Runs with /usr read-only and nothing else."""
import io
import os
import struct
import subprocess
import sys

ADOBE = "/usr/share/color/icc/colord/AdobeRGB1998.icc"
HEADER = struct.Struct("<IHBBB")  # bytes, longest edge, orientation, Adobe RGB, camera RAW
LIMIT = 160*1024*1024


def shrink(data, edge, turn, adobe, raw):
    from PIL import Image, ImageCms, ImageOps
    Image.MAX_IMAGE_PIXELS = 120_000_000
    if raw:
        # The last resort for a RAW without a preview. LibRaw only reads files, so it gets one in memory.
        with open("/tmp/photo", "wb") as out:
            out.write(data)
        data = subprocess.run(["/usr/bin/dcraw_emu", "-w", "-h", "-Z", "-", "/tmp/photo"], stdin=subprocess.DEVNULL,
                              stdout=subprocess.PIPE, stderr=subprocess.DEVNULL, timeout=35, check=True).stdout
        turn = 1
    with Image.open(io.BytesIO(data), formats=("JPEG", "PNG", "WEBP", "TIFF", "PPM", "AVIF")) as image:
        if image.format == "JPEG":
            image.draft("RGB", (edge, edge))
        if turn != 1:
            image.getexif()[274] = turn
        profile = image.info.get("icc_profile")
        if image.width == 160 and image.height == 120:
            # Sony adds black bars to its smallest picture to reach 4:3.
            image = image.convert("RGB")
            if max(high for _, high in image.crop((0, 0, 160, 5)).getextrema()) < 24:
                image = image.crop((0, 7, 160, 113))
            if turn != 1:
                image.getexif()[274] = turn
        image.thumbnail((edge, edge))
        image = ImageOps.exif_transpose(image)
        if image.mode not in ("RGB", "CMYK"):
            image, profile = image.convert("RGB"), None if image.mode == "L" else profile
        source = io.BytesIO(profile) if profile and len(profile) < 4*1024*1024 else ADOBE if adobe and os.path.exists(ADOBE) else None
        if source:
            try:
                image = ImageCms.profileToProfile(image, source, ImageCms.createProfile("sRGB"), outputMode="RGB")
            except (ImageCms.PyCMSError, OSError, ValueError):
                pass
        # Pixels only. Comments, places and other notes in the photo stay out of the preview.
        clean = Image.frombytes("RGB", image.size, image.convert("RGB").tobytes())
        out = io.BytesIO()
        clean.save(out, "JPEG", quality=90)
        return out.getvalue()


def main():
    source, sink = sys.stdin.buffer, sys.stdout.buffer
    while len(head := source.read(HEADER.size)) == HEADER.size:
        size, edge, turn, adobe, raw = HEADER.unpack(head)
        if not 0 < size <= LIMIT or not 16 <= edge <= 4096 or turn not in range(1, 9):
            return 1
        data = source.read(size)
        if len(data) != size:
            return 1
        try:
            picture = shrink(data, edge, turn, adobe, raw)
        except Exception:  # A damaged photo is a photo without a preview.
            picture = b""
        sink.write(struct.pack("<I", len(picture))+picture)
        sink.flush()
    return 0


if __name__ == "__main__":
    sys.exit(main())
