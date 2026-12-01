"""Process seat/mic toolbar icons: clear near-black bg, resize to 128, save webp.

Seat source encodes the armchair in the alpha channel (low-alpha disc + higher-alpha
chair). Mic sources already have proper RGBA silhouettes — resize only.
"""
from __future__ import annotations

import os

from PIL import Image

OUT_DIR = r"C:\Users\kfuei\Downloads\livo-sklive\livo-sklive\apps\mobile\assets\room\toolbar"

SRC = {
    "seat": r"C:\Users\kfuei\.cursor\projects\c-projects-tiktok-global-platform\assets\tv-3539bdee-85ea-41fc-97d3-e0dc7c62506a.webp",
    "mic_on": r"C:\Users\kfuei\.cursor\projects\c-projects-tiktok-global-platform\assets\lr-a169a93e-cd7b-4b67-8195-f03b48aa0d14.webp",
    "mic_off": r"C:\Users\kfuei\.cursor\projects\c-projects-tiktok-global-platform\assets\lp-5a40bcb5-9159-4b56-8f96-4b31cbdd785a.png",
}


def process_seat(path: str, out_path: str, size: int = 128) -> None:
    """Chair is higher-alpha white on a low-alpha circular plate — keep chair only."""
    im = Image.open(path).convert("RGBA")
    src = im.load()
    w, h = im.size
    out = Image.new("RGBA", im.size, (0, 0, 0, 0))
    dst = out.load()

    # Soft plate ~alpha 28; chair body ~66–74. Drop the plate, keep the chair.
    lo, hi = 36.0, 70.0
    for y in range(h):
        for x in range(w):
            r, g, b, a = src[x, y]
            t = max(0.0, min(1.0, (a - lo) / (hi - lo)))
            na = int(round(t * 255))
            if na < 1:
                dst[x, y] = (0, 0, 0, 0)
            else:
                # Bright white silhouette for dark room UI.
                dst[x, y] = (255, 255, 255, na)

    result = out.resize((size, size), Image.Resampling.LANCZOS)
    result.save(out_path, "WEBP", quality=95, method=6)
    print("wrote", out_path, result.size)


def process_mic(path: str, out_path: str, size: int = 128) -> None:
    """Keep existing alpha; clear near-black RGB fringe; resize."""
    im = Image.open(path).convert("RGBA")
    src = im.load()
    w, h = im.size
    out = Image.new("RGBA", im.size, (0, 0, 0, 0))
    dst = out.load()
    for y in range(h):
        for x in range(w):
            r, g, b, a = src[x, y]
            if a < 8:
                dst[x, y] = (0, 0, 0, 0)
                continue
            lum = (r + g + b) / 3.0
            # Near-black with residual alpha → transparent
            if lum < 18 and a < 40:
                dst[x, y] = (0, 0, 0, 0)
                continue
            dst[x, y] = (255, 255, 255, a)
    result = out.resize((size, size), Image.Resampling.LANCZOS)
    result.save(out_path, "WEBP", quality=95, method=6)
    print("wrote", out_path, result.size)


def verify(path: str) -> None:
    im = Image.open(path).convert("RGBA")
    transparent = opaque = mid = 0
    for p in im.getdata():
        if p[3] == 0:
            transparent += 1
        elif p[3] > 200:
            opaque += 1
        else:
            mid += 1
    print(
        os.path.basename(path),
        "transparent",
        transparent,
        "mid",
        mid,
        "opaque",
        opaque,
        "size",
        im.size,
    )


def main() -> None:
    os.makedirs(OUT_DIR, exist_ok=True)
    process_seat(SRC["seat"], os.path.join(OUT_DIR, "nav_seat.webp"))
    process_mic(SRC["mic_on"], os.path.join(OUT_DIR, "nav_mic_on.webp"))
    process_mic(SRC["mic_off"], os.path.join(OUT_DIR, "nav_mic_off.webp"))
    for name in ("nav_seat.webp", "nav_mic_on.webp", "nav_mic_off.webp"):
        verify(os.path.join(OUT_DIR, name))


if __name__ == "__main__":
    main()
