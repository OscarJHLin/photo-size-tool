"""Exercise the Android app's file picker and save dialog on a clean emulator."""

import re
import struct
import subprocess
import tempfile
import time
import xml.etree.ElementTree as ET
import zlib
from pathlib import Path


PACKAGE = "io.github.oscarjhlin.photosizetool"
FIXTURE = "PhotoSizeFixture.png"


def adb(*args):
    return subprocess.check_output(["adb", *args], stderr=subprocess.STDOUT, timeout=30)


def png_chunk(kind, content):
    return (
        struct.pack(">I", len(content)) + kind + content
        + struct.pack(">I", zlib.crc32(kind + content))
    )


def image_fixture():
    width, height = 120, 90
    grid = bytearray()
    for y in range(height):
        grid.append(0)
        for x in range(width):
            grid.extend(((x * 13 + y) % 256, (y * 7) % 256, (x + y * 9) % 256))
    return (
        b"\x89PNG\r\n\x1a\n"
        + png_chunk(b"IHDR", struct.pack(">IIBBBBB", width, height, 8, 2, 0, 0, 0))
        + png_chunk(b"IDAT", zlib.compress(grid))
        + png_chunk(b"IEND", b"")
    )


def nodes():
    snapshot = adb("shell", "uiautomator", "dump", "/sdcard/photo-smoke.xml")
    if b"dumped to:" not in snapshot:
        return []
    return list(ET.fromstring(adb("exec-out", "cat", "/sdcard/photo-smoke.xml")).iter("node"))


def tap_label(*labels, tries=5, scroll=False, with_metadata=False):
    expected = {label.casefold() for label in labels}
    found = []
    for _ in range(tries):
        screen = nodes()
        for node in screen:
            captions = [node.get("text", ""), node.get("content-desc", "")]
            found.extend(caption for caption in captions if caption)
            names = [caption.partition(", ")[0] if with_metadata else caption
                     for caption in captions]
            if not any(name.casefold() in expected for name in names):
                continue
            x1, y1, x2, y2 = map(int, re.findall(r"\d+", node.attrib["bounds"]))
            if node.get("enabled") != "true" or x2 <= x1 or y2 - y1 < 16:
                continue
            point = ((x1 + x2) // 2, (y1 + y2) // 2)
            if not 40 <= point[1] <= 1220:
                continue
            print(f"Tap {labels[0]} at {point}", flush=True)
            adb("shell", "input", "tap", *map(str, point))
            return screen
        if scroll:
            adb("shell", "input", "swipe", "350", "1130", "350", "340", "300")
        time.sleep(1)
    raise AssertionError(f"Missing UI label {labels}; observed {sorted(set(found))}")


with tempfile.TemporaryDirectory() as directory:
    fixture = Path(directory) / FIXTURE
    fixture.write_bytes(image_fixture())
    adb("shell", "wm", "size", "720x1280")
    adb("shell", "wm", "density", "240")
    adb("push", str(fixture), f"/sdcard/Download/{FIXTURE}")
    adb("shell", "am", "broadcast", "-a", "android.intent.action.MEDIA_SCANNER_SCAN_FILE",
        "-d", f"file:///sdcard/Download/{FIXTURE}")
    adb("shell", "am", "start", "-W", "-n", f"{PACKAGE}/.MainActivity")
    home = tap_label("选择照片", tries=8)
    assert any("照片压缩" in (node.get("text"), node.get("content-desc")) for node in home), (
        "App must display 照片压缩"
    )
    installed = adb("shell", "dumpsys", "package", PACKAGE).decode()
    assert re.search(r"\bversionCode=2\b", installed) and "versionName=1.0.1" in installed, (
        "Installed Android app must be version 1.0.1 (2)"
    )
    tap_label("Show roots", "Show root list", "Open navigation drawer")
    tap_label("Downloads")
    tap_label(FIXTURE, with_metadata=True)
    # The preview pushes the form down. Move its submit button clear of the system bar.
    time.sleep(1)
    adb("shell", "input", "swipe", "350", "1100", "350", "315", "400")
    tap_label("压缩照片", scroll=True)
    time.sleep(1)
    tap_label("保存 JPG", scroll=True)
    tap_label("Show roots", "Show root list", "Open navigation drawer")
    tap_label("Downloads")
    tap_label("Save")
    output = b""
    for _ in range(15):
        files = adb("shell", "ls", "-1", "/sdcard/Download").decode().splitlines()
        saved = [name for name in files if name.startswith("PhotoSizeFixture-")
                 and name.lower().endswith((".jpg", ".jpeg"))]
        if saved:
            target = Path(directory) / "verified-output.jpg"
            adb("pull", f"/sdcard/Download/{saved[0]}", str(target))
            output = target.read_bytes()
            if output.startswith(b"\xff\xd8\xff") and b"\xff\xd9" in output[-8:]:
                break
        time.sleep(1)
    else:
        print(adb("logcat", "-d", "-s", "PhotoSizeTool", "AndroidRuntime").decode())
        raise AssertionError(f"No complete JPEG in Downloads: {files}")
    assert 4 <= len(output) <= 100_000, f"Saved JPEG is {len(output)} bytes"
    print(f"Android selected a PNG and saved a {len(output)}-byte JPEG")
