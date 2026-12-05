#!/usr/bin/env python3
"""Generate & normalize 4-direction animated walk sprite sheets (4 cols x 3 rows) for all 6 characters.

Outputs:
  - High-res cropped references: art/src/hd/chars/ref_<name>.png
  - Raw AI 4x3 walk sheets:    art/src/hd/chars/raw_<name>_walk.png
  - Game sprite sheets (192x192 RGBA, 48x64 cells, density=4): assets/Textures/shudian/scene/<name>.png
  - Visual QA sheet:             build/char_walks_contact.png

Uses ddmai HTTP API (/v1/images/edits, model=gpt-image-2.6) strictly via curl.exe Schannel TLS.
"""
import argparse
from concurrent.futures import ThreadPoolExecutor, as_completed
from pathlib import Path
import sys
import tempfile
import numpy as np
from PIL import Image, ImageDraw

ROOT = Path(__file__).resolve().parent.parent
ART_DIR = ROOT / "art"
CHARS_DIR = ART_DIR / "src" / "hd" / "chars"
RAW_SHEET = ART_DIR / "src" / "hd" / "sheet_chars.png"
OUT_SCENE = ROOT / "assets" / "Textures" / "shudian" / "scene"
OUT_CONTACT = ROOT / "build" / "char_walks_contact.png"

sys.path.insert(0, str(ART_DIR))
sys.path.insert(0, r"C:\Users\Administrator\.gemini\config\skills\ddmai-image-gen\scripts")

import ddmai_gen  # noqa: E402
from gen_ddmai_art import BASE_URL, DEFAULT_MODEL, curl_request, save_image_payload  # noqa: E402
from gen_hd_scene import STYLE_HD, check_sheet_alpha  # noqa: E402
from slice_sheet import compute_adaptive_grid, resize_premultiplied, save_png, trim_alpha  # noqa: E402

CELL_W, CELL_H = 48, 64
COLS, ROWS = 4, 3
MARGIN_X, MARGIN_TOP, MARGIN_BOT = 3, 4, 2

CHAR_SPECS = [
    {
        "name": "char_manager",
        "grid_pos": (1, 1),
        "desc": "cute cozy male bookstore owner with fluffy chestnut hair, cream long-sleeve shirt, caramel-brown knit vest, olive-brown trousers, dark brown shoes, holding a dark green hardcover book neatly tucked at his side",
    },
    {
        "name": "char_cashier",
        "grid_pos": (1, 2),
        "desc": "polite young female bookstore clerk with wavy shoulder-length chestnut brown hair, crisp cream collared shirt, brown bowtie, long dark espresso-brown pocket apron, brown trousers and shoes",
    },
    {
        "name": "char_barista",
        "grid_pos": (1, 3),
        "desc": "cheerful cafe barista girl with top hair bun and side wisps, cream-and-beige plaid shirt, warm olive-green barista apron, brown rolled pants, holding a takeaway paper coffee cup",
    },
    {
        "name": "char_student",
        "grid_pos": (2, 1),
        "desc": "energetic young female student reader with brown bob hair and golden hairclip, warm amber-yellow knit cardigan over collared shirt, brown plaid pleated skirt, white knee socks, brown Mary Jane shoes, carrying a brown book",
    },
    {
        "name": "char_worker",
        "grid_pos": (2, 2),
        "desc": "bespectacled young office reader with messy dark-brown hair, round glasses, warm sage-teal jacket coat over tan vest, beige trousers, dark shoes, and a brown leather crossbody satchel bag",
    },
    {
        "name": "char_collector",
        "grid_pos": (2, 3),
        "desc": "distinguished rare-book collector with brown beret hat, round glasses, warm red-gold plaid scarf, brown tweed trench coat, dark trousers, carrying a vintage embossed brown leather tome",
    },
]


def crop_char_references():
    """Slice art/src/hd/sheet_chars.png (3 cols x 2 rows) into individual ref_<name>.png files."""
    if not RAW_SHEET.is_file():
        raise FileNotFoundError(f"Missing character reference sheet: {RAW_SHEET}")
    CHARS_DIR.mkdir(parents=True, exist_ok=True)
    im = Image.open(RAW_SHEET).convert("RGBA")
    arr = np.asarray(im)
    boxes = compute_adaptive_grid(arr, rows=2, cols=3)
    refs = {}
    for spec in CHAR_SPECS:
        r, c = spec["grid_pos"]
        x0, y0, x1, y1 = boxes[(r, c)]
        cell = arr[y0:y1, x0:x1]
        trimmed, _ = trim_alpha(cell, "auto", (x1 - x0, y1 - y0))
        th, tw, _ = trimmed.shape
        side = max(tw, th) + 48
        canvas = np.zeros((side, side, 4), dtype=np.uint8)
        ox = (side - tw) // 2
        oy = (side - th) // 2
        canvas[oy:oy + th, ox:ox + tw] = trimmed
        ref_path = CHARS_DIR / f"ref_{spec['name']}.png"
        save_png(canvas, str(ref_path), is_pixel=True, has_pngquant=False, has_oxipng=False)
        refs[spec["name"]] = ref_path
    return refs


def build_walk_prompt(spec):
    return (
        f"Using the attached character reference image for exact character identity, face, hair, clothing, colors, "
        f"and cute 2-head-tall chibi proportions, generate a clean 4 columns x 3 rows 2D RPG walk-cycle sprite sheet "
        f"of ONLY this single character ({spec['desc']}). "
        f"{STYLE_HD}. "
        f"Strict layout on 1024x1024 canvas: invisible regular grid of 4 equal columns wide by 3 equal rows tall. "
        f"Each of the 12 sprites must be the SAME consistent chibi scale, cleanly centered horizontally in its cell, "
        f"standing on an aligned invisible horizontal baseline per row, occupying roughly 72% of its cell with wide empty "
        f"transparent margins so neighboring poses NEVER touch or overlap. "
        f"Row 1 (top, 4 frames): Walking DOWN (front view facing camera) — "
        f"Col 1 neutral standing idle facing camera; "
        f"Col 2 walking stride A (left foot stepping forward toward viewer, right arm swinging forward); "
        f"Col 3 neutral mid-stride passing pose facing camera; "
        f"Col 4 walking stride B (right foot stepping forward, left arm swinging forward). "
        f"Row 2 (middle, 4 frames): Walking UP (strictly REAR / BACK VIEW facing completely away from camera — "
        f"only back of hair, shoulders, back of coat/apron ties visible, ZERO face or eyes visible!) — "
        f"Col 1 neutral rear standing; Col 2 rear stride left leg forward; Col 3 rear neutral passing; Col 4 rear stride right leg forward. "
        f"Row 3 (bottom, 4 frames): Walking RIGHT (clean side profile facing strictly toward the RIGHT edge -> in ALL 4 frames, "
        f"nose, eyes, torso and shoe toes pointing RIGHT!) — "
        f"Col 1 standing neutral side profile facing right; "
        f"Col 2 side walk stride A (front leg forward to the right, back leg behind, clear swinging arms); "
        f"Col 3 side walk passing pose facing right; "
        f"Col 4 side walk stride B (opposite leg stepping right, arms swinging opposite). "
        f"True transparent alpha background (RGBA PNG, alpha = 0 for every background pixel outside the 12 character silhouettes). "
        f"Do NOT paint any background fill, white backdrop, grey backdrop, checkerboard squares, grid lines, cell boxes, ground shadows, text, numbers, or arrows."
    )


def generate_walk_sheet(spec, ref_path: Path, api_key: str, force: bool = False):
    name = spec["name"]
    raw_path = CHARS_DIR / f"raw_{name}_walk.png"
    if raw_path.is_file() and not force:
        ok, empty_pct, corners = check_sheet_alpha(raw_path)
        if (ok or max(corners) <= 12) and empty_pct > 25:
            return f"SKIP {name} ({raw_path.name}, corners={corners}, empty={empty_pct:.1f}%)"
    prompt = build_walk_prompt(spec)
    with tempfile.TemporaryDirectory(dir=str(ROOT / ".tmp")) as td:
        pfile = Path(td) / "prompt.txt"
        pfile.write_text(prompt, encoding="utf-8")
        curl_args = [
            "-X", "POST",
            "-F", f"model={DEFAULT_MODEL}",
            "-F", f"prompt=<{pfile}",
            "-F", "n=1",
            "-F", "background=transparent",
            "-F", "output_format=png",
            "-F", "response_format=b64_json",
            "-F", "size=1024x1024",
            "-F", f"image[]=@{ref_path};type=image/png",
        ]
        try:
            payload = curl_request(f"{BASE_URL}/v1/images/edits", curl_args, name, api_key)
        except RuntimeError as exc:
            if "HTTP 400" in str(exc) and "background" in str(exc).lower():
                curl_args = [a for a in curl_args if a != "background=transparent"]
                # Remove orphaned "-F" immediately preceding removed arg cleanly:
                clean_args, skip = [], False
                for i, a in enumerate(curl_args):
                    if skip:
                        skip = False
                        continue
                    if a == "-F" and i + 1 < len(curl_args) and curl_args[i + 1] == "background=transparent":
                        skip = True
                        continue
                    clean_args.append(a)
                payload = curl_request(f"{BASE_URL}/v1/images/edits", clean_args, name, api_key)
            else:
                raise
    nbytes = save_image_payload(payload, raw_path, api_key)
    ok, empty_pct, corners = check_sheet_alpha(raw_path)
    if (not ok and max(corners) > 12) or empty_pct < 35:
        raise RuntimeError(f"Alpha check failed for {name}: corners={corners}, empty={empty_pct:.1f}%")
    return f"OK {name} -> {raw_path.name} ({nbytes // 1024} KB, corners={corners}, empty={empty_pct:.1f}%)"


def slice_and_normalize_walk(name: str, flip_row3: bool = False):
    raw_path = CHARS_DIR / f"raw_{name}_walk.png"
    arr = np.asarray(Image.open(raw_path).convert("RGBA"))
    boxes = compute_adaptive_grid(arr, rows=ROWS, cols=COLS)

    trimmed_cells = []
    max_w, max_h = 1, 1
    warns_all = []
    for r in range(1, ROWS + 1):
        for c in range(1, COLS + 1):
            x0, y0, x1, y1 = boxes[(r, c)]
            cell = arr[y0:y1, x0:x1]
            tr, warns = trim_alpha(cell, "auto", (x1 - x0, y1 - y0))
            if r == 3 and flip_row3:
                tr = tr[:, ::-1, :]
            if warns:
                warns_all.append(f"r{r}c{c}:{','.join(warns)}")
            trimmed_cells.append((r, c, tr))
            h_tr, w_tr, _ = tr.shape
            if w_tr > max_w:
                max_w = w_tr
            if h_tr > max_h:
                max_h = h_tr

    if warns_all:
        print(f"  [WARN] {name} trim warnings: {' | '.join(warns_all)}")

    # Unified aspect-preserving scale across all 12 frames so character size never jumps frame-to-frame
    avail_w = CELL_W - MARGIN_X * 2
    avail_h = CELL_H - MARGIN_TOP - MARGIN_BOT
    scale = min(avail_w / max(1, max_w), avail_h / max(1, max_h))

    sheet = np.zeros((ROWS * CELL_H, COLS * CELL_W, 4), dtype=np.uint8)
    for r, c, tr in trimmed_cells:
        h_tr, w_tr, _ = tr.shape
        nw = max(1, min(avail_w, int(round(w_tr * scale))))
        nh = max(1, min(avail_h, int(round(h_tr * scale))))
        scaled = resize_premultiplied(tr, nw, nh, is_pixel=False)

        # Align horizontally by alpha center-of-mass -> center of cell (clamped with safe edge margin)
        alpha_f = scaled[..., 3].astype(np.float64)
        total_a = alpha_f.sum()
        if total_a > 1e-3:
            xs = np.arange(nw, dtype=np.float64)
            cx = float((alpha_f.sum(axis=0) * xs).sum() / total_a)
        else:
            cx = nw * 0.5
        ox = int(round(CELL_W * 0.5 - cx))
        ox = max(MARGIN_X, min(CELL_W - MARGIN_X - nw, ox))
        oy = CELL_H - MARGIN_BOT - nh

        px0 = (c - 1) * CELL_W + ox
        py0 = (r - 1) * CELL_H + oy
        sheet[py0:py0 + nh, px0:px0 + nw] = scaled

    out_path = OUT_SCENE / f"{name}.png"
    # Use is_pixel=True so save_png writes lossless 32-bit RGBA PNG (no palette quantization artifacts)
    save_png(sheet, str(out_path), is_pixel=True, has_pngquant=False, has_oxipng=False)
    return out_path


def build_contact_sheet(names):
    zoom = 2
    sw, sh = COLS * CELL_W * zoom, ROWS * CELL_H * zoom
    block_w, block_h = sw + 56, sh + 42
    cols_blk = 2
    rows_blk = (len(names) + cols_blk - 1) // cols_blk
    out_w = cols_blk * block_w + 24
    out_h = rows_blk * block_h + 24
    canvas = Image.new("RGBA", (out_w, out_h), (218, 178, 128, 255))
    draw = ImageDraw.Draw(canvas)
    row_labels = ["DOWN", "UP", "RIGHT"]

    for idx, name in enumerate(names):
        bx = 12 + (idx % cols_blk) * block_w
        by = 12 + (idx // cols_blk) * block_h
        draw.text((bx + 44, by + 4), f"{name} ({COLS * CELL_W}x{ROWS * CELL_H})", fill=(44, 27, 20, 255))

        sx, sy = bx + 44, by + 24
        # Warm oak checkerboard floor backing + cell borders to verify alignment and foot baseline
        for rr in range(ROWS):
            draw.text((bx + 2, sy + rr * CELL_H * zoom + CELL_H - 6), row_labels[rr], fill=(70, 42, 24, 255))
            for cc in range(COLS):
                x0 = sx + cc * CELL_W * zoom
                y0 = sy + rr * CELL_H * zoom
                bg = (212, 168, 114, 255) if (rr + cc) % 2 == 0 else (202, 158, 106, 255)
                draw.rectangle([x0, y0, x0 + CELL_W * zoom - 1, y0 + CELL_H * zoom - 1], fill=bg, outline=(140, 96, 58, 160))
                base_y = y0 + (CELL_H - MARGIN_BOT) * zoom
                draw.line([(x0, base_y), (x0 + CELL_W * zoom - 1, base_y)], fill=(190, 64, 52, 160), width=1)

        im = Image.open(OUT_SCENE / f"{name}.png").convert("RGBA")
        sim = im.resize((sw, sh), Image.Resampling.NEAREST)
        canvas.alpha_composite(sim, (sx, sy))

    OUT_CONTACT.parent.mkdir(parents=True, exist_ok=True)
    canvas.save(str(OUT_CONTACT), format="PNG", optimize=True)
    print(f"[QA] Saved contact sheet -> {OUT_CONTACT.relative_to(ROOT)}")


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--only", default="", help="Comma-separated character names to process")
    ap.add_argument("--force", action="store_true", help="Regenerate even if raw walk sheet exists")
    ap.add_argument("--slice-only", action="store_true", help="Skip API calls, only re-slice raw sheets")
    ap.add_argument("--flip-row3", default="", help="Comma-separated character names whose Row 3 faces left and needs horizontal flip")
    args = ap.parse_args()

    only_set = {x.strip() for x in args.only.split(",") if x.strip()}
    flip_set = {x.strip() for x in args.flip_row3.split(",") if x.strip()}

    refs = crop_char_references()
    targets = [s for s in CHAR_SPECS if not only_set or s["name"] in only_set]
    if not targets:
        raise SystemExit(f"No matching characters in --only={args.only}")

    if not args.slice_only:
        api_key = ddmai_gen.get_api_key()
        print(f"[Gen] Generating {len(targets)} 4-dir walk sheets via {DEFAULT_MODEL}...")
        with ThreadPoolExecutor(max_workers=3) as ex:
            futs = {ex.submit(generate_walk_sheet, spec, refs[spec["name"]], api_key, args.force): spec["name"] for spec in targets}
            for fut in as_completed(futs):
                print(" ", fut.result())

    for spec in CHAR_SPECS:
        name = spec["name"]
        raw_p = CHARS_DIR / f"raw_{name}_walk.png"
        if raw_p.is_file() and (not only_set or name in only_set):
            out_p = slice_and_normalize_walk(name, flip_row3=(name in flip_set))
            print(f"[Slice] {name} -> {out_p.relative_to(ROOT)} (192x192)")

    ready = [s["name"] for s in CHAR_SPECS if (CHARS_DIR / f"raw_{s['name']}_walk.png").is_file()]
    if ready:
        build_contact_sheet(ready)


if __name__ == "__main__":
    main()
