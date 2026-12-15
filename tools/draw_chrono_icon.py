"""Render the original CHRONO desktop/tray icon locally. Requires Pillow."""
from argparse import ArgumentParser
from hashlib import sha256
from io import BytesIO
from pathlib import Path
from math import hypot
from struct import pack
from PIL import Image, ImageDraw

ROOT = Path(__file__).resolve().parents[1]
SIZES = (16, 20, 24, 32, 40, 48, 64, 128, 256)
SCALE = 3
DIM = 256 * SCALE


def render():
    source = Image.new("RGBA", (DIM, DIM))
    pixels = source.load()
    for y in range(DIM):
        for x in range(DIM):
            u, v = x / DIM, y / DIM
            glow = max(0.0, 1.0 - hypot(u - .72, v - .20) / .85) ** 1.4
            rim = max(0.0, 1.0 - hypot(u - .16, v - .76) / .71)
            pixels[x, y] = (int(17 + glow * 33 + rim * 4),
                            int(43 + glow * 74 + rim * 13),
                            int(72 + glow * 84 + rim * 21), 255)

    mask = Image.new("L", source.size)
    m = ImageDraw.Draw(mask)
    m.rounded_rectangle((10*SCALE, 10*SCALE, 246*SCALE, 246*SCALE),
                        radius=58*SCALE, fill=255)
    source.putalpha(mask)
    d = ImageDraw.Draw(source)

    def p(seq):
        return tuple(int(v * SCALE) for v in seq)

    def oval(box, color, outline=None, width=1):
        d.ellipse(p(box), fill=color, outline=outline, width=width*SCALE)

    def rounded_line(start, end, weight, color):
        radius = weight/2
        d.line((p(start), p(end)), fill=color, width=weight*SCALE)
        for x, y in (start, end):
            oval((x-radius, y-radius, x+radius, y+radius), color)

    d.rounded_rectangle(p((13, 13, 243, 243)), radius=55*SCALE,
                        outline=(124, 192, 224, 255), width=2*SCALE)
    oval((44, 44, 212, 212), (21, 51, 79, 255), (172, 221, 244, 255), 9)
    d.arc(p((44, 44, 212, 212)), start=222, end=324,
          fill=(241, 176, 117, 255), width=9*SCALE)
    for start, end in (((196, 128), (181, 128)), ((59, 128), (74, 128)),
                       ((128, 196), (128, 181))):
        rounded_line(start, end, 6, (137, 198, 230, 255))
    oval((119, 49, 137, 67), (252, 202, 130, 255))
    rounded_line((128, 128), (128, 83), 13, (245, 251, 255, 255))
    rounded_line((128, 128), (166, 149), 11, (245, 251, 255, 255))
    oval((121, 121, 135, 135), (251, 205, 139, 255))
    return source.resize((256, 256), Image.Resampling.LANCZOS)


if __name__ == "__main__":
    parser = ArgumentParser(description=__doc__)
    parser.add_argument("--apply", action="store_true",
                        help="Replace the Windows and tray icon assets with the validated artwork.")
    args = parser.parse_args()
    artwork = render()
    build = ROOT / "build"
    build.mkdir(exist_ok=True)
    ico = build / "chrono-icon-preview.ico"
    frames = []
    for n in SIZES:
        frame = artwork.resize((n, n), Image.Resampling.LANCZOS)
        frame.putalpha(frame.getchannel("A").point(lambda a: a if a > 1 else 0))
        with BytesIO() as encoded:
            frame.save(encoded, format="PNG", optimize=True)
            frames.append(encoded.getvalue())
    offset = 6 + 16 * len(SIZES)
    headers = []
    for n, raw in zip(SIZES, frames):
        dim = n % 256
        headers.append(pack("<BBBBHHII", dim, dim, 0, 0, 1, 32, len(raw), offset))
        offset += len(raw)
    ico.write_bytes(pack("<HHH", 0, 1, len(SIZES)) + b"".join(headers + frames))
    strip = Image.new("RGB", (560, 288), (218, 231, 242))
    strip.paste(artwork, (16, 16), artwork)
    for index, n in enumerate((16, 20, 24, 32, 40, 48)):
        im = artwork.resize((n, n), Image.Resampling.LANCZOS)
        strip.paste(im, (306 + index%3*84, 102 + index//3*76), im)
    strip.save(build / "chrono-icon-preview.png")
    with Image.open(ico) as test:
        assert test.ico.sizes() == {(n, n) for n in SIZES}
        for n in SIZES:
            img = test.ico.getimage((n, n))
            assert img.mode == "RGBA" and img.getpixel((0, 0))[3] == 0
            assert img.getpixel((n//2, n//2))[3] == 255
    data = ico.read_bytes()
    if args.apply:
        for rel in ("assets/tray/app_icon.ico", "windows/runner/resources/app_icon.ico"):
            dest = ROOT / rel
            if not dest.is_file() or not dest.resolve().is_relative_to(ROOT):
                raise ValueError(f"Unexpected icon path: {dest}")
            dest.write_bytes(data)
    print(f"CHRONO_ICON_SHA256={sha256(data).hexdigest().upper()}")
