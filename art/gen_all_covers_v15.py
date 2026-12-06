#!/usr/bin/env python3
"""Generate V15 bespoke straight 3D covers (id=6..116) via 叮当猫 API (video.ddmai.cc).

Packs 111 books into 28 2x2 portrait sheets (1024x1536 -> 512x768 cells -> sliced 216x288 RGBA PNGs).
Supports:
  --sheets 1            (Pilot Sheet 1: covers 6..9)
  --sheets 2-28         (Full batch, resumable with --skip-existing)
  --single 6,15,58      (Re-roll individual cover(s) at full 1024x1536)
  --slice-only          (Re-slice existing raw sheets)
  --contact             (Build build/v15_covers_contact_1..5.png for visual QA)
"""
import argparse
from concurrent.futures import ThreadPoolExecutor, as_completed
import json
import math
from pathlib import Path
import sys
import tempfile
from PIL import Image, ImageDraw

ROOT = Path(__file__).resolve().parent.parent
ART_DIR = ROOT / "art"
OUT_ART = ROOT / "assets" / "Textures" / "shudian" / "art"
RAW_DIR = ART_DIR / "src" / "covers_v15"
CATALOG_JSON = ART_DIR / "books_catalog.json"
BUILD_DIR = ROOT / "build"

sys.path.insert(0, str(ART_DIR))
sys.path.insert(0, r"C:\Users\Administrator\.gemini\config\skills\ddmai-image-gen\scripts")

import ddmai_gen  # noqa: E402
from gen_ddmai_art import BASE_URL, DEFAULT_MODEL, curl_request, save_image_payload  # noqa: E402
from cover_art_briefs import BOOK_BRIEFS  # noqa: E402

TRANSPARENCY_SPEC = (
    "TRUE TRANSPARENT ALPHA BACKGROUND (RGBA PNG with alpha = 0 everywhere outside each book silhouette). "
    "STRICTLY NO checkerboard pattern, NO gray-and-white transparency grid, NO solid white or colored background, "
    "NO drawn grid lines, NO borders, NO tabletop, NO cast drop shadow onto the transparent background, NO watermarks."
)

BOOK_3D_FORM = (
    "upright, STRICTLY STRAIGHT-ON FRONT-FACING orthographic collector hardcover book (camera perpendicular at 0 degrees, "
    "with dead-horizontal top and bottom edges and dead-vertical left and right edges — STRICTLY NO diagonal tilt, NO trapezoid slant). "
    "Subtle cohesive 3D volume: gently sculpted rounded cloth/leather binding spine along the left edge (~9% width) with soft highlight & ribs, "
    "beveled hardcover edges, and a thin clean wedge of stacked cream/gilt paper pages peeking neatly along ONLY the straight right edge (~5%) "
    "and straight bottom edge (~4%) between front and back boards. Warm high-craft storybook painterly texture."
)


def build_sheets():
    ids = list(range(6, 117))
    sheets = []
    for idx in range(0, len(ids), 4):
        sheets.append((len(sheets) + 1, ids[idx:idx + 4]))
    return sheets


def sheet_prompt(sheet_items) -> str:
    pos_names = ["Top-Left (Row 1 Col 1)", "Top-Right (Row 1 Col 2)", "Bottom-Left (Row 2 Col 1)", "Bottom-Right (Row 2 Col 2)"]
    lines = [
        "A crisp 2-column by 2-row orthographic sprite sheet grid of upright straight collector hardcover books "
        "(1024x1536 total, 2 equal columns x 2 equal rows; each book centered inside ~78% of its invisible cell with generous transparent gap between cells so neighbors NEVER touch).",
        TRANSPARENCY_SPEC,
        f"Consistent book geometry for every populated slot: {BOOK_3D_FORM}",
        "CRITICAL TYPOGRAPHY RULE: On each book's front cover, render ONLY the EXACT specified Simplified Chinese characters cleanly and prominently horizontally (NO English words, NO author names, NO subtitles, NO extra text anywhere!):",
    ]
    for idx in range(4):
        if idx < len(sheet_items):
            bid = sheet_items[idx]
            title_lines, mat, scene, callig = BOOK_BRIEFS[bid]
            char_disp = title_lines.replace("\n", " / ")
            lines.append(
                f"- {pos_names[idx]}: {mat}. Front cover illustration: {scene}. "
                f"Text: render ONLY the EXACT Simplified Chinese title 「{char_disp}」 in {callig}."
            )
        else:
            lines.append(f"- {pos_names[idx]}: Leave COMPLETELY BLANK and 100% transparent (nothing drawn in this slot).")
    return "\n".join(lines)


def single_prompt(bid: int) -> str:
    title_lines, mat, scene, callig = BOOK_BRIEFS[bid]
    char_disp = title_lines.replace("\n", " / ")
    return (
        f"ISOLATED SINGLE OBJECT ON {TRANSPARENCY_SPEC} "
        f"One {BOOK_3D_FORM} Fill roughly 82% of the canvas cleanly centered. "
        f"Material: {mat}. Front cover illustration: {scene}. "
        f"CRITICAL TYPOGRAPHY RULE: Render ONLY the EXACT Simplified Chinese title 「{char_disp}」 in {callig} "
        f"(NO English words, NO author names, NO subtitles, NO extra text anywhere!)."
    )


def call_gen_image(prompt: str, size: str, tag: str, out_raw: Path, api_key: str) -> Path:
    RAW_DIR.mkdir(parents=True, exist_ok=True)
    body = json.dumps({
        "model": DEFAULT_MODEL,
        "prompt": prompt,
        "n": 1,
        "size": size,
        "output_format": "png",
        "response_format": "b64_json",
    }, ensure_ascii=False)
    with tempfile.TemporaryDirectory(dir=str(ROOT / ".tmp")) as td:
        req_file = Path(td) / "req.json"
        req_file.write_text(body, encoding="utf-8")
        payload = curl_request(
            f"{BASE_URL}/v1/images/generations",
            ["-X", "POST", "-H", "Content-Type: application/json", "--data-binary", f"@{req_file}"],
            tag,
            api_key,
            timeout=600,
        )
    nbytes = save_image_payload(payload, out_raw, api_key)
    print(f"[Gen] {tag} -> {out_raw.relative_to(ROOT)} ({nbytes // 1024} KB)")
    return out_raw


def verify_true_alpha(im: Image.Image, label: str):
    if im.mode != "RGBA":
        raise RuntimeError(f"[{label}] Expected RGBA PNG, got {im.mode}")
    w, h = im.size
    px = im.load()
    corners = [(0, 0), (w - 1, 0), (0, h - 1), (w - 1, h - 1)]
    opaque = [c for c in corners if px[c][3] > 24]
    if len(opaque) >= 3:
        raise RuntimeError(f"[{label}] Background NOT transparent (corners opaque: {opaque})")
    samples = [px[x, y][3] for x in (2, w - 3) for y in (2, h - 3)]
    if all(a > 240 for a in samples):
        raise RuntimeError(f"[{label}] Image appears fully opaque (alpha={samples})")


def check_straightness(im: Image.Image, label: str):
    alpha = im.getchannel("A")
    mask = alpha.point(lambda a: 255 if a > 24 else 0)
    bbox = mask.getbbox()
    if not bbox:
        return 0.0, 0.0
    x0, y0, x1, y1 = bbox
    fw = max(1, x1 - x0)
    xl, xr = x0 + int(fw * 0.25), x0 + int(fw * 0.75)
    dx = max(1, xr - xl)
    px = alpha.load()

    def col_bounds(cx):
        ty, by = y1, y0
        for yy in range(y0, y1):
            if px[cx, yy] > 24:
                if yy < ty:
                    ty = yy
                if yy > by:
                    by = yy
        return ty, by

    tl, bl = col_bounds(xl)
    tr, br = col_bounds(xr)
    top_deg = math.degrees(math.atan2(tr - tl, dx))
    bot_deg = math.degrees(math.atan2(br - bl, dx))
    if abs(top_deg) > 4.5 or abs(bot_deg) > 4.5:
        print(f"[WARN:TILTED] {label}: top={top_deg:+.1f} deg bot={bot_deg:+.1f} deg")
    return top_deg, bot_deg


def fit_3d_book(im: Image.Image, tw: int = 216, th: int = 288, label: str = "book") -> Image.Image:
    im = im.convert("RGBA")
    verify_true_alpha(im, label)
    alpha = im.getchannel("A")
    mask = alpha.point(lambda a: 255 if a > 14 else 0)
    bbox = mask.getbbox()
    if not bbox:
        raise RuntimeError(f"[{label}] Empty transparent cell!")
    fg = im.crop(bbox)
    fw, fh = fg.size

    pad_x = max(4, int(round(tw * 0.03)))
    pad_y = max(4, int(round(th * 0.03)))
    avail_w = tw - pad_x * 2
    avail_h = th - pad_y * 2
    scale = min(avail_w / fw, avail_h / fh)
    nw = max(1, int(round(fw * scale)))
    nh = max(1, int(round(fh * scale)))
    resized = fg.resize((nw, nh), Image.Resampling.LANCZOS)

    canvas = Image.new("RGBA", (tw, th), (0, 0, 0, 0))
    ox = (tw - nw) // 2
    oy = th - pad_y - nh
    canvas.alpha_composite(resized, (ox, oy))
    check_straightness(canvas, label)
    return canvas


def slice_sheet(raw_path: Path, item_ids):
    sheet = Image.open(raw_path).convert("RGBA")
    verify_true_alpha(sheet, raw_path.name)
    sw, sh = sheet.size
    cw, ch = sw // 2, sh // 2
    coords = [(0, 0), (1, 0), (0, 1), (1, 1)]
    for idx, bid in enumerate(item_ids):
        col, row = coords[idx]
        x0, y0 = col * cw, row * ch
        cell = sheet.crop((x0, y0, x0 + cw, y0 + ch))
        out = fit_3d_book(cell, 216, 288, label=f"cover_{bid:02d}")
        out_path = OUT_ART / f"cover_{bid:02d}.png"
        out.save(str(out_path), format="PNG", optimize=True)


def process_single(raw_path: Path, bid: int):
    im = Image.open(raw_path).convert("RGBA")
    out = fit_3d_book(im, 216, 288, label=f"cover_{bid:02d}")
    out_path = OUT_ART / f"cover_{bid:02d}.png"
    out.save(str(out_path), format="PNG", optimize=True)
    print(f"[Single] Saved {out_path.relative_to(ROOT)} (216x288 RGBA)")


def build_contact_sheets():
    BUILD_DIR.mkdir(parents=True, exist_ok=True)
    ids = [i for i in range(6, 117) if (OUT_ART / f"cover_{i:02d}.png").is_file()]
    if not ids:
        print("[Contact] No generated covers cover_06..cover_116 found yet.")
        return []
    per_sheet = 24  # 6 cols x 4 rows
    cols = 6
    cw, ch = 228, 320
    pad = 12
    made = []
    for sidx in range(0, len(ids), per_sheet):
        chunk = ids[sidx:sidx + per_sheet]
        rows = (len(chunk) + cols - 1) // cols
        W = cols * cw + pad * 2
        H = rows * ch + pad * 2
        canvas = Image.new("RGBA", (W, H), (44, 30, 22, 255))
        draw = ImageDraw.Draw(canvas)
        for k, bid in enumerate(chunk):
            c, r = k % cols, k // cols
            x0 = pad + c * cw
            y0 = pad + r * ch
            cream = ((c + r) % 2 == 1)
            fill = (242, 228, 200, 255) if cream else (68, 48, 36, 255)
            draw.rectangle([x0 + 6, y0 + 6, x0 + 6 + 216, y0 + 288], fill=fill)
            draw.rectangle([x0 + 6, y0 + 286, x0 + 6 + 216, y0 + 294], fill=(134, 86, 52, 255))
            draw.line([(x0 + 6, y0 + 14), (x0 + 222, y0 + 14)], fill=(180, 140, 100, 120), width=1)
            im = Image.open(OUT_ART / f"cover_{bid:02d}.png").convert("RGBA")
            canvas.alpha_composite(im, (x0 + 6, y0 + 6))
            short_t = BOOK_BRIEFS[bid][0].replace("\n", "")
            draw.text((x0 + 10, y0 + 298), f"#{bid:03d} ({len(short_t)}c)", fill=(248, 234, 200, 255))
        out_p = BUILD_DIR / f"v15_covers_contact_{(sidx // per_sheet) + 1}.png"
        canvas.save(str(out_p), format="PNG", optimize=True)
        made.append(out_p)
        print(f"[Contact] {out_p.relative_to(ROOT)} ({len(chunk)} covers)")
    return made


def parse_range(spec: str):
    out = set()
    for part in spec.split(","):
        part = part.strip()
        if not part:
            continue
        if "-" in part:
            a, b = part.split("-", 1)
            out.update(range(int(a), int(b) + 1))
        else:
            out.add(int(part))
    return sorted(out)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--sheets", default="1-28")
    ap.add_argument("--workers", type=int, default=6)
    ap.add_argument("--skip-existing", action="store_true")
    ap.add_argument("--slice-only", action="store_true")
    ap.add_argument("--single", default="")
    ap.add_argument("--contact", action="store_true")
    args = ap.parse_args()

    missing_briefs = [i for i in range(6, 117) if i not in BOOK_BRIEFS]
    if missing_briefs:
        raise RuntimeError(f"Missing briefs for IDs: {missing_briefs}")

    if args.single:
        sids = parse_range(args.single)
        api_key = ddmai_gen.get_api_key()
        with ThreadPoolExecutor(max_workers=min(args.workers, len(sids))) as pool:
            futs = {}
            for bid in sids:
                raw_p = RAW_DIR / f"raw_single_{bid:03d}.png"
                fut = pool.submit(call_gen_image, single_prompt(bid), "1024x1536", f"single_{bid:03d}", raw_p, api_key)
                futs[fut] = (bid, raw_p)
            for fut in as_completed(futs):
                bid, raw_p = futs[fut]
                fut.result()
                process_single(raw_p, bid)
        build_contact_sheets()
        return

    all_sheets = build_sheets()
    wanted = set(parse_range(args.sheets))
    targets = [(snum, items) for snum, items in all_sheets if snum in wanted]

    if args.slice_only:
        for snum, items in targets:
            raw_p = RAW_DIR / f"raw_sheet_{snum:02d}.png"
            if raw_p.is_file():
                slice_sheet(raw_p, items)
        if args.contact or True:
            build_contact_sheets()
        return

    todo = []
    for snum, items in targets:
        raw_p = RAW_DIR / f"raw_sheet_{snum:02d}.png"
        all_out_ok = all((OUT_ART / f"cover_{bid:02d}.png").is_file() for bid in items)
        if args.skip_existing and all_out_ok:
            continue
        if args.skip_existing and raw_p.is_file():
            try:
                slice_sheet(raw_p, items)
                print(f"[Reslice] sheet_{snum:02d} -> covers {items}")
                continue
            except Exception as exc:
                print(f"[Reslice] sheet_{snum:02d} failed ({exc}), will regenerate")
        todo.append((snum, items, raw_p))

    if todo:
        api_key = ddmai_gen.get_api_key()
        with ThreadPoolExecutor(max_workers=args.workers) as pool:
            futs = {}
            for snum, items, raw_p in todo:
                tag = f"sheet_{snum:02d}({items[0]}..{items[-1]})"
                fut = pool.submit(call_gen_image, sheet_prompt(items), "1024x1536", tag, raw_p, api_key)
                futs[fut] = (snum, items, raw_p)
            for fut in as_completed(futs):
                snum, items, raw_p = futs[fut]
                fut.result()
                slice_sheet(raw_p, items)
                print(f"[Sliced] sheet_{snum:02d} -> covers {items}")

    if args.contact or len(targets) >= 1:
        build_contact_sheets()


if __name__ == "__main__":
    main()
