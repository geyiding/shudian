#!/usr/bin/env python3
"""Regenerate the 5 tilted furniture sprites into strict straight orthographic 3/4 top-down front view.

Items overwritten in assets/Textures/shudian/scene/ (preserving .meta UUIDs):
  - book_table.png (64x56)
  - sofa.png       (72x52)
  - table.png      (64x56)
  - chair.png      (36x44)
  - shelf_v.png    (40x96)

Uses ddmai HTTP API (video.ddmai.cc / gpt-image-2.6) strictly via curl.exe Schannel TLS.
"""
import argparse
from pathlib import Path
import sys
import tempfile
import numpy as np
from PIL import Image, ImageDraw

ROOT = Path(__file__).resolve().parent.parent
ART_DIR = ROOT / "art"
OUT_SCENE = ROOT / "assets" / "Textures" / "shudian" / "scene"
RAW_DIR = ART_DIR / "src" / "hd"
RAW_SHEET = RAW_DIR / "sheet_furn_straight.png"
OUT_CONTACT = ROOT / "build" / "furn_straight_contact.png"

sys.path.insert(0, str(ART_DIR))
sys.path.insert(0, r"C:\Users\Administrator\.gemini\config\skills\ddmai-image-gen\scripts")

import ddmai_gen  # noqa: E402
from gen_ddmai_art import BASE_URL, DEFAULT_MODEL, curl_request, save_image_payload  # noqa: E402
from gen_hd_scene import STYLE_HD, check_sheet_alpha  # noqa: E402
from slice_sheet import compute_adaptive_grid, resize_premultiplied, save_png, trim_alpha  # noqa: E402

ORTHO_RULE = (
    "STRICT ORTHOGRAPHIC 2D RPG TOP-DOWN FRONT VIEW matching the exact straight camera angle of the two attached "
    "reference sprites (counter desk and front bookshelf). "
    "ZERO isometric angle, ZERO diagonal perspective skew, ZERO rotated 3/4 yaw! "
    "EVERY front edge, back edge, backrest, seat edge, and tabletop edge MUST be strictly HORIZONTAL (0 degrees, "
    "perfectly parallel to the top and bottom borders of the image). "
    "EVERY vertical leg, armrest front, and side panel MUST be strictly VERTICAL (90 degrees, perpendicular to bottom border). "
    "Perfectly symmetrical left-to-right front-facing game tile furniture."
)

ALPHA_RULE = (
    "True transparent alpha background (RGBA PNG, alpha = 0 for every pixel outside the furniture sprites). "
    "NO checkerboard, NO white/cream/grey backdrop, NO drawn grid lines, NO ground drop shadow, NO text."
)

ITEMS = [
    ("book_table", (1, 1), (64, 56), "containBottom",
     "straight front-facing symmetrical warm honey-oak rectangular flat book-display table (same straight horizontal view as the reference counter): horizontal tabletop edges parallel to frame, 4 vertical carved oak legs, neatly arranged colorful hardcover books lying flat in two tidy horizontal rows on top"),
    ("sofa", (1, 2), (72, 52), "containBottom",
     "straight front-facing symmetrical vintage crimson-burgundy tufted leather two-seater reading sofa facing directly forward at the viewer (NO diagonal turn!): strictly horizontal tufted backrest crest and horizontal seat cushion edge, matching left and right rolled armrests, 4 vertical oak legs"),
    ("table", (1, 3), (64, 56), "containBottom",
     "straight front-facing warm honey-oak rectangular library reading desk facing directly forward: strictly horizontal tabletop and apron parallel to frame, 4 straight vertical legs, warm glowing brass desk lamp on the left side, an open cream book neatly flat in the center, and a small neat book stack on the right"),
    ("chair", (2, 1), (36, 44), "containBottom",
     "straight front-facing symmetrical plush forest-green tufted upholstered oak reading armchair facing directly forward at the viewer (ZERO turn or diagonal angle): horizontal backrest crest, horizontal seat front edge, matching left and right carved oak armrests, straight vertical legs"),
    ("shelf_v", (2, 2), (40, 96), "contain",
     "narrow vertical-axis orthographic top-down oak aisle bookcase oriented strictly vertically north-to-south (like a rotated 90-degree front bookshelf in Stardew Valley): top cornice edge and bottom base edge strictly HORIZONTAL, left and right vertical oak side frames strictly VERTICAL (ZERO diagonal slant!), showing layered horizontal wooden shelves packed with tiny upright colorful books and 3 books resting straight on the flat top plank"),
]


def call_edits(prompt: str, refs, size: str, tag: str, api_key: str, out_raw: Path):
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
            "-F", f"size={size}",
        ]
        for r in refs:
            curl_args.extend(["-F", f"image[]=@{r};type=image/png"])
        try:
            payload = curl_request(f"{BASE_URL}/v1/images/edits", curl_args, tag, api_key)
        except RuntimeError as exc:
            if "HTTP 400" in str(exc) and "background" in str(exc).lower():
                clean_args, skip = [], False
                for i, a in enumerate(curl_args):
                    if skip:
                        skip = False
                        continue
                    if a == "-F" and i + 1 < len(curl_args) and curl_args[i + 1] == "background=transparent":
                        skip = True
                        continue
                    clean_args.append(a)
                payload = curl_request(f"{BASE_URL}/v1/images/edits", clean_args, tag, api_key)
            else:
                raise
    out_raw.parent.mkdir(parents=True, exist_ok=True)
    nbytes = save_image_payload(payload, out_raw, api_key)
    ok, empty_pct, corners = check_sheet_alpha(out_raw)
    if (not ok and max(corners) > 12) or empty_pct < 25:
        raise RuntimeError(f"Alpha check failed for {tag}: corners={corners}, empty={empty_pct:.1f}%")
    return nbytes, corners, empty_pct


def generate_sheet(api_key: str):
    refs = [OUT_SCENE / "counter.png", OUT_SCENE / "shelf.png"]
    prompt = (
        f"{STYLE_HD}. {ORTHO_RULE} {ALPHA_RULE} "
        f"Generate a 3 columns x 2 rows sprite sheet on a 1536x1024 transparent canvas with 6 evenly spaced items "
        f"(roughly 70% of each cell with generous transparent margin between items so nothing overlaps): "
        f"Row 1 Col 1 (top-left): {ITEMS[0][4]}. "
        f"Row 1 Col 2 (top-center): {ITEMS[1][4]}. "
        f"Row 1 Col 3 (top-right): {ITEMS[2][4]}. "
        f"Row 2 Col 1 (bottom-left): {ITEMS[3][4]}. "
        f"Row 2 Col 2 (bottom-center): {ITEMS[4][4]}. "
        f"Row 2 Col 3 (bottom-right): small simple straight front-facing warm oak footstool spacer."
    )
    nbytes, corners, empty_pct = call_edits(prompt, refs, "1536x1024", "FURN_STRAIGHT", api_key, RAW_SHEET)
    print(f"[Gen] sheet_furn_straight.png ({nbytes // 1024} KB, corners={corners}, empty={empty_pct:.1f}%)")


def generate_single(name: str, api_key: str):
    spec = next((it for it in ITEMS if it[0] == name), None)
    if not spec:
        raise SystemExit(f"Unknown item {name}")
    refs = [OUT_SCENE / "counter.png", OUT_SCENE / "shelf.png"]
    out_single = RAW_DIR / f"single_{name}.png"
    prompt = (
        f"{STYLE_HD}. {ORTHO_RULE} {ALPHA_RULE} "
        f"Generate ONE single centered furniture sprite occupying ~75% of the square canvas: {spec[4]}."
    )
    nbytes, corners, empty_pct = call_edits(prompt, refs, "1024x1024", name, api_key, out_single)
    print(f"[Gen] single_{name}.png ({nbytes // 1024} KB, corners={corners}, empty={empty_pct:.1f}%)")
    return out_single


def slice_one(cell_rgba: np.ndarray, name: str, tw: int, th: int, fit: str):
    trimmed, warns = trim_alpha(cell_rgba, "auto", (cell_rgba.shape[1], cell_rgba.shape[0]))
    if warns:
        print(f"  [WARN] {name}: {warns}")
    src_h, src_w, _ = trimmed.shape
    k = min((tw - 2) / max(1, src_w), (th - 2) / max(1, src_h))
    nw = max(1, int(round(src_w * k)))
    nh = max(1, int(round(src_h * k)))
    scaled = resize_premultiplied(trimmed, nw, nh, is_pixel=False)
    canvas = np.zeros((th, tw, 4), dtype=np.uint8)
    ox = (tw - nw) // 2
    oy = (th - nh) if fit == "containBottom" else (th - nh) // 2
    canvas[oy:oy + nh, ox:ox + nw] = scaled
    out_p = OUT_SCENE / f"{name}.png"
    save_png(canvas, str(out_p), is_pixel=False, has_pngquant=False, has_oxipng=False)
    return out_p


def build_contact():
    pairs = [
        ("shelf (ref)", OUT_SCENE / "shelf.png", 64, 72),
        ("counter (ref)", OUT_SCENE / "counter.png", 96, 64),
        ("display_cabinet (ref)", OUT_SCENE / "display_cabinet.png", 64, 84),
        ("book_table (new)", OUT_SCENE / "book_table.png", 64, 56),
        ("sofa (new)", OUT_SCENE / "sofa.png", 72, 52),
        ("table (new)", OUT_SCENE / "table.png", 64, 56),
        ("chair (new)", OUT_SCENE / "chair.png", 36, 44),
        ("shelf_v (new)", OUT_SCENE / "shelf_v.png", 40, 96),
    ]
    cols = 4
    cw, ch = 176, 176
    rows = (len(pairs) + cols - 1) // cols
    sheet = Image.new("RGBA", (cols * cw + 16, rows * ch + 16), (236, 224, 200, 255))
    draw = ImageDraw.Draw(sheet)
    for idx, (label, path, w, h) in enumerate(pairs):
        r, c = idx // cols, idx % cols
        x0, y0 = 8 + c * cw, 8 + r * ch
        for yy in range(0, ch - 30, 12):
            for xx in range(0, cw - 8, 12):
                bg = (218, 174, 120, 255) if ((xx // 12 + yy // 12) % 2 == 0) else (206, 162, 110, 255)
                draw.rectangle([x0 + 4 + xx, y0 + 4 + yy, x0 + 4 + xx + 11, y0 + 4 + yy + 11], fill=bg)
        im = Image.open(path).convert("RGBA")
        scale = min((cw - 24) / w, (ch - 48) / h)
        sw, sh = max(1, int(round(w * scale))), max(1, int(round(h * scale)))
        sim = im.resize((sw, sh), Image.Resampling.NEAREST if scale >= 2 else Image.Resampling.LANCZOS)
        dx = x0 + (cw - sw) // 2
        dy = y0 + (ch - 34 - sh) // 2 + 4
        sheet.alpha_composite(sim, (dx, dy))
        draw.text((x0 + 8, y0 + ch - 22), f"{label} ({w}x{h})", fill=(44, 27, 20, 255))
    OUT_CONTACT.parent.mkdir(parents=True, exist_ok=True)
    sheet.save(str(OUT_CONTACT), format="PNG", optimize=True)
    print(f"[QA] Saved contact sheet -> {OUT_CONTACT.relative_to(ROOT)}")


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--only", default="", help="Regenerate single furniture item by name")
    ap.add_argument("--slice-only", action="store_true")
    args = ap.parse_args()

    api_key = None if args.slice_only else ddmai_gen.get_api_key()
    if args.only:
        names = [x.strip() for x in args.only.split(",") if x.strip()]
        for name in names:
            spec = next((it for it in ITEMS if it[0] == name), None)
            if not spec:
                raise SystemExit(f"Unknown item {name}")
            out_single = RAW_DIR / f"single_{name}.png"
            if not args.slice_only:
                out_single = generate_single(name, api_key)
            arr = np.asarray(Image.open(out_single).convert("RGBA"))
            out_p = slice_one(arr, name, spec[2][0], spec[2][1], spec[3])
            print(f"[Slice] {name} -> {out_p.relative_to(ROOT)} ({spec[2][0]}x{spec[2][1]})")
    else:
        if not args.slice_only:
            generate_sheet(api_key)
        arr = np.asarray(Image.open(RAW_SHEET).convert("RGBA"))
        boxes = compute_adaptive_grid(arr, rows=2, cols=3)
        for name, (r, c), (tw, th), fit, _ in ITEMS:
            x0, y0, x1, y1 = boxes[(r, c)]
            out_p = slice_one(arr[y0:y1, x0:x1], name, tw, th, fit)
            print(f"[Slice] {name} -> {out_p.relative_to(ROOT)} ({tw}x{th})")

    build_contact()


if __name__ == "__main__":
    main()
