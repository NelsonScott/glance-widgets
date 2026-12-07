#!/usr/bin/env python3
"""Review sheets from the gallery's pictures (ios/scripts/ios-sim.sh gallery). Needs Pillow.

  sheets.py compare [--out DIR]   per widget: the design board | the build at the board's size | at the zoomed size
  sheets.py states  [--out DIR]   per widget and size: every state, labelled, on the board's wallpaper
  sheets.py tile WIDGET CASE [his|ref] [--scale N]
                                  one picture on the wallpaper, for a close look

Pictures come from ios/qa/out/gallery (3 px per point). Sheets go to ios/qa/out/sheets.
"""

from __future__ import annotations

import argparse
import hashlib
import json
import sys
from pathlib import Path

from PIL import Image, ImageDraw, ImageFont

HERE = Path(__file__).resolve().parent
GALLERY = HERE / "out" / "gallery"
BOARD = HERE.parent.parent / "design" / "round3" / "vivid"
# Where each widget sits on the board's 390 px canvas (design/round3/vivid/build.py).
BOARD_BOX = {"today": (26, 64, 338, 354), "reading": (206, 440, 158, 158),
             "scenes": (26, 620, 338, 158), "tv": (26, 800, 338, 158)}
WALL = [(0.0, (0x7D, 0x95, 0xA1)), (0.28, (0xDC, 0xC6, 0xB0)), (0.48, (0xE3, 0x20, 0x2F)),
        (0.73, (0x0D, 0x20, 0x46)), (1.0, (0x0A, 0x1A, 0x3A))]


def font(size: int, bold: bool = False):
    for name in (["DejaVuSans-Bold.ttf"] if bold else []) + ["DejaVuSans.ttf"]:
        try:
            return ImageFont.truetype(name, size)
        except OSError:
            continue
    return ImageFont.load_default()


def wallpaper(w: int, h: int, top: float = 0.0, bottom: float = 1.0) -> Image.Image:
    """The board's wallpaper gradient, or a slice of it."""
    col = Image.new("RGB", (1, h))
    for y in range(h):
        t = top + (bottom - top) * (y / max(1, h - 1))
        for (a, ca), (b, cb) in zip(WALL, WALL[1:]):
            if a <= t <= b:
                k = (t - a) / (b - a)
                col.putpixel((0, y), tuple(round(x + (z - x) * k) for x, z in zip(ca, cb)))
                break
    return col.resize((w, h))


def board_canvas() -> Image.Image:
    """The whole board at 2 px per board px, from its two renders (they overlap)."""
    top, bottom = Image.open(BOARD / "v-top.png").convert("RGB"), Image.open(BOARD / "v-bottom.png").convert("RGB")
    # v-bottom starts 478 board px down (the Home widget, y=620, is 284 px into it).
    offset = 620 * 2 - 284
    canvas = Image.new("RGB", (780, offset + bottom.height))
    canvas.paste(top, (0, 0))
    canvas.paste(bottom, (0, offset))
    return canvas


def board_crop(widget: str, pad: int = 0) -> Image.Image:
    x, y, w, h = BOARD_BOX[widget]
    return board_canvas().crop(((x - pad) * 2, (y - pad) * 2, (x + w + pad) * 2, (y + h + pad) * 2))


def index() -> list[dict]:
    return json.loads((GALLERY / "index.json").read_text())


def picture(widget: str, case: str, size: str) -> Image.Image:
    return Image.open(GALLERY / f"{widget}__{case}__{size}.png").convert("RGBA")


def on_wall(im: Image.Image, pad: int, band: tuple[float, float] = (0.3, 0.75)) -> Image.Image:
    bg = wallpaper(im.width + 2 * pad, im.height + 2 * pad, *band).convert("RGBA")
    bg.alpha_composite(im, (pad, pad))
    return bg.convert("RGB")


def compare(out: Path) -> None:
    out.mkdir(parents=True, exist_ok=True)
    cases = {"today": "default", "reading": "default", "scenes": "default", "tv": "default"}
    for widget, case in cases.items():
        b = board_crop(widget, pad=12)                       # 2x
        ref = picture(widget, case, "ref")
        ref2 = ref.resize((ref.width * 2 // 3, ref.height * 2 // 3), Image.LANCZOS)   # 3x -> 2x, as the board
        his = picture(widget, case, "his")                   # 3x: bigger than life, for the small type
        pad = 24
        tiles = [("board (2x)", b), ("build, board size (2x)", on_wall(ref2, pad)), ("build, his size (3x)", on_wall(his, pad))]
        w = sum(t.width for _, t in tiles) + 20 * (len(tiles) + 1)
        h = max(t.height for _, t in tiles) + 70
        sheet = Image.new("RGB", (w, h), (24, 26, 32))
        d = ImageDraw.Draw(sheet)
        x = 20
        for label, t in tiles:
            d.text((x, 14), f"{widget}: {label}", fill=(235, 235, 240), font=font(20, True))
            sheet.paste(t, (x, 50))
            x += t.width + 20
        sheet.save(out / f"compare-{widget}.png")
        print(out / f"compare-{widget}.png", sheet.size)


def states(out: Path, only: str | None = None, scale: float = 1.0, cols: int | None = None, per_page: int | None = None,
           sizes: tuple = ("his", "ref"), match: str | None = None, distinct: bool = False) -> None:
    """One sheet (or pages) per widget and size. `distinct` keeps one picture of each: a state whose picture is the
    same as an earlier one is counted on that one's label ("default +16")."""
    out.mkdir(parents=True, exist_ok=True)
    idx = index()
    for widget in ("today", "scenes", "tv", "reading", "out", "daisy", "expiring"):
        if only and widget != only:
            continue
        for size in sizes:
            rows = [r for r in idx if r["widget"] == widget and r["size"] == size and (not match or match in r["case"])]
            rows.sort(key=lambda r: r["case"])
            if not rows:
                continue
            total = len(rows)
            if distinct:
                first: dict[bytes, dict] = {}
                for r in rows:
                    key = hashlib.sha1((GALLERY / r["file"]).read_bytes()).digest()
                    if key in first:
                        first[key]["same"] = first[key].get("same", 0) + 1
                    else:
                        first[key] = r
                rows = list(first.values())
            ncols = cols or {"today": 5, "scenes": 3, "tv": 3, "reading": 6, "out": 3, "daisy": 6, "expiring": 6}[widget]
            pages = [rows[i:i + per_page] for i in range(0, len(rows), per_page)] if per_page else [rows]
            for pi, page in enumerate(pages):
                ims = []
                for r in page:
                    im = Image.open(GALLERY / r["file"]).convert("RGBA")
                    if scale != 1.0:
                        im = im.resize((round(im.width * scale), round(im.height * scale)), Image.LANCZOS)
                    ims.append(im)
                tw, th = ims[0].size
                pad, label_h = 24, 34
                n = len(ims)
                grid_rows = (n + ncols - 1) // ncols
                W, H = ncols * (tw + pad) + pad, grid_rows * (th + pad + label_h) + pad + 40
                sheet = wallpaper(W, H).convert("RGBA")
                d = ImageDraw.Draw(sheet)
                d.rectangle([0, 0, W, 40], fill=(16, 18, 24, 255))
                pt = f"{page[0]['w']:.1f} x {page[0]['h']:.1f} pt"
                where = "iPhone with Display Zoom" if size == "his" else "standard iPhone 16"
                count = f"{len(rows)} distinct of {total} states" if distinct else f"{total} states"
                d.text((pad, 9), f"{widget}, {where}: {pt}, {count}" + (f", page {pi + 1}/{len(pages)}" if per_page else ""),
                       fill=(235, 235, 240), font=font(20, True))
                for i, (r, im) in enumerate(zip(page, ims)):
                    x = pad + (i % ncols) * (tw + pad)
                    y = 40 + pad + (i // ncols) * (th + pad + label_h)
                    label = r["case"] + (f"  +{r['same']}" if r.get("same") else "")
                    tw_label = d.textlength(label, font=font(17, True))
                    d.rounded_rectangle([x, y, x + tw_label + 16, y + 26], radius=13, fill=(0, 0, 0, 150))
                    d.text((x + 8, y + 3), label, fill=(255, 255, 255), font=font(17, True))
                    sheet.alpha_composite(im, (x, y + label_h))
                name = out / (f"{widget}-{size}" + (f"-p{pi + 1:02d}" if per_page else "") + ".png")
                sheet.convert("RGB").save(name)
                print(name, sheet.size)


def tile(widget: str, case: str, size: str, scale: float, out: Path) -> None:
    out.mkdir(parents=True, exist_ok=True)
    im = picture(widget, case, size)
    if scale != 1.0:
        im = im.resize((round(im.width * scale), round(im.height * scale)), Image.LANCZOS)
    name = out / f"tile-{widget}-{case}-{size}.png"
    on_wall(im, 30).save(name)
    print(name)


def main() -> int:
    ap = argparse.ArgumentParser()
    ap.add_argument("cmd", choices=["compare", "states", "tile"])
    ap.add_argument("args", nargs="*")
    ap.add_argument("--out", type=Path, default=HERE / "out" / "sheets")
    ap.add_argument("--scale", type=float, default=1.0)
    ap.add_argument("--only", help="one widget")
    ap.add_argument("--cols", type=int)
    ap.add_argument("--per-page", type=int)
    ap.add_argument("--size", choices=["his", "ref"])
    ap.add_argument("--match", help="only cases whose name contains this")
    ap.add_argument("--distinct", action="store_true", help="states: one picture of each, the same ones counted")
    a = ap.parse_args()
    if a.cmd == "compare":
        compare(a.out)
    elif a.cmd == "states":
        states(a.out, a.only, a.scale, a.cols, a.per_page, (a.size,) if a.size else ("his", "ref"), a.match, a.distinct)
    else:
        tile(a.args[0], a.args[1], a.args[2] if len(a.args) > 2 else "his", a.scale, a.out)
    return 0


if __name__ == "__main__":
    sys.exit(main())
