#!/usr/bin/env python3
"""Generate V22 assets via ddmai-image-gen (gpt-image-2.6):
  1. 3x2 sheet (1536x1024): trophy_case, merch_rack, trophy_gold, trophy_silver, trophy_bronze, trophy_medal
  2. 3x3 sheet (1024x1024): merch_1 .. merch_9
  3. 2x2 sheet (1024x1024): merch_10 .. merch_12 + ic_outing
All raw sheets are stored under .tmp/art_src_v22/ and sliced into assets/Textures/shudian/.
"""
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path
import subprocess
import sys
import numpy as np
from PIL import Image

ROOT = Path(__file__).resolve().parent.parent
RAW_DIR = ROOT / ".tmp" / "art_src_v22"
OUT_SCENE = ROOT / "assets" / "Textures" / "shudian" / "scene"
OUT_ART = ROOT / "assets" / "Textures" / "shudian" / "art"
OUT_ICON = ROOT / "assets" / "Textures" / "shudian" / "uiart" / "icons"
DDMAI_CLI = Path(r"C:\Users\Administrator\.gemini\config\skills\ddmai-image-gen\scripts\ddmai_gen.py")
PYTHON = sys.executable

TRANSPARENCY_SPEC = (
    "TRUE TRANSPARENT ALPHA BACKGROUND (RGBA PNG with alpha = 0 everywhere outside each item silhouette). "
    "STRICTLY NO checkerboard pattern, NO gray-and-white transparency grid, NO solid white or colored background, "
    "NO drawn grid lines, NO borders, NO cast drop shadow onto the background, NO text, NO labels."
)

STYLE_BASE = (
    "Warm hand-painted 2D European storybook cozy bookstore RPG game art, crisp dark warm-brown ink outlines, "
    "rich walnut wood, aged brass, cream parchment and jewel-tone velvet highlights."
)

SHEET1_PROMPT = "\n".join([
    f"A clean 3-column by 2-row orthographic sprite sheet (1536x1024, 3 equal columns x 2 equal rows). {TRANSPARENCY_SPEC}",
    f"{STYLE_BASE} Each item occupies ~74% of its invisible cell, centered, generous transparent spacing so neighbors NEVER touch.",
    "- Row 1 Col 1: Cozy empty walnut wood & arched glass standing TROPHY DISPLAY CABINET furniture (front top-down RPG 3/4 view matching wooden shelves), warm oak trim, 2 empty emerald-green velvet shelves behind clear glass doors, small brass plaque at base.",
    "- Row 1 Col 2: Cozy empty oak-and-brass DOUBLE-TIER MERCHANDISE DISPLAY RACK stand furniture (front top-down RPG 3/4 view), striped cream-and-burgundy mini fabric awning on top, 2 empty tilted wooden display tiers ready for souvenirs.",
    "- Row 1 Col 3: Ornate GOLDEN QUILL CHAMPION TROPHY cup on polished mahogany pedestal, gleaming gold quill feathers & laurel wreath emblem.",
    "- Row 2 Col 1: Elegant SILVER OPEN-SCROLL RUNNER-UP TROPHY on dark walnut base, polished sterling silver filigree ribbon.",
    "- Row 2 Col 2: Vintage BRONZE COMPASS THIRD-PLACE TROPHY on oak pedestal, warm antique copper-bronze sheen.",
    "- Row 2 Col 3: Classic crimson silk ribbon HONOR MEDAL with embossed antique gold star & open-book emblem.",
])

SHEET2_PROMPT = "\n".join([
    f"A clean 3-column by 3-row orthographic game item icon sheet (1024x1024, 3 equal columns x 3 equal rows). {TRANSPARENCY_SPEC}",
    f"{STYLE_BASE} Centered at ~74% of each cell with clean transparent gaps, strictly isolated cozy bookstore stationery & literary souvenirs:",
    "- Row 1 Col 1: Starry midnight-blue & gold crescent-moon ENAMEL METAL BOOKMARK with silk tassel.",
    "- Row 1 Col 2: Crimson brocade cloth-bound GOLD-FOILED JOURNAL NOTEBOOK with ribbon tie.",
    "- Row 1 Col 3: Vintage detective POLISHED BRASS FOUNTAIN PEN with magnifying emblem clip.",
    "- Row 2 Col 1: Rolled & slightly unfurled vintage VOYAGE ART POSTER SCROLL featuring deep-sea compass & ocean waves.",
    "- Row 2 Col 2: Turned rosewood handle WAX SEAL STAMP SET with brass die and crimson wax seal.",
    "- Row 2 Col 3: Kraft & forest-green pine-embossed FIELD SKETCHBOOK tied with hemp cord.",
    "- Row 3 Col 1: Whimsical antique gold POCKET-WATCH ENAMEL BROOCH PIN with clock hands.",
    "- Row 3 Col 2: Translucent honey AMBER PAPERWEIGHT DOMED GEM with tiny golden leaf inside.",
    "- Row 3 Col 3: Gilded cream embossed EX-LIBRIS BOOKPLATE STAMP PAD with rose scrollwork.",
])

SHEET3_PROMPT = "\n".join([
    f"A clean 2-column by 2-row orthographic game icon sheet (1024x1024, 2 equal columns x 2 equal rows). {TRANSPARENCY_SPEC}",
    f"{STYLE_BASE} Centered at ~74% of each cell with generous transparent spacing:",
    "- Row 1 Col 1: Moonlit indigo & silver embroidered SILK BOOK SLEEVE POUCH with brass button clasp.",
    "- Row 1 Col 2: Pair of carved antique bronze & walnut WOODEN HORSE BOOKENDS shaped like classical busts.",
    "- Row 2 Col 1: Emerald canvas & tan leather strap LITERARY TOTE BAG printed with small gold stars and open book.",
    "- Row 2 Col 2: Festive cream parchment WAX-SEALED INVITATION ENVELOPE WITH GOLDEN QUILL PEN (UI event button icon, chunky readable silhouette).",
])


def gen_sheet(name: str, size: str, prompt: str) -> Path:
    out_path = RAW_DIR / f"{name}.png"
    if out_path.exists() and out_path.stat().st_size > 20000:
        print(f"[skip] {out_path.name} already exists")
        return out_path
    out_path.parent.mkdir(parents=True, exist_ok=True)
    cmd = [
        PYTHON, str(DDMAI_CLI),
        "--model", "gpt-image-2.6",
        "--size", size,
        "--output-format", "png",
        "--prompt", prompt,
        "--out", str(out_path),
    ]
    print(f"[ddmai] generating {out_path.name} ({size})...")
    subprocess.run(cmd, check=True)
    return out_path


def verify_alpha(img: Image.Image, label: str) -> Image.Image:
    if img.mode != "RGBA":
        img = img.convert("RGBA")
    arr = np.array(img)
    corners = [int(arr[0, 0, 3]), int(arr[0, -1, 3]), int(arr[-1, 0, 3]), int(arr[-1, -1, 3])]
    print(f"[verify] {label}: mode={img.mode} size={img.size} corner_alpha={corners}")
    if any(c > 0 for c in corners):
        print(f"[WARN] {label}: corner alpha non-zero {corners}")
    return img


def fit_rgba(cell: Image.Image, out_w: int, out_h: int, pad: int = 4) -> Image.Image:
    cell = cell.convert("RGBA")
    bbox = cell.getbbox()
    if not bbox:
        raise RuntimeError("Empty alpha bbox in generated cell")
    trimmed = cell.crop(bbox)
    tw, th = trimmed.size
    scale = min((out_w - pad * 2) / tw, (out_h - pad * 2) / th)
    nw = max(1, int(round(tw * scale)))
    nh = max(1, int(round(th * scale)))
    resized = trimmed.resize((nw, nh), Image.Resampling.LANCZOS)
    canvas = Image.new("RGBA", (out_w, out_h), (0, 0, 0, 0))
    canvas.paste(resized, ((out_w - nw) // 2, (out_h - nh) // 2), resized)
    return canvas


def slice_grid(raw_path: Path, cols: int, rows: int, specs):
    sheet = verify_alpha(Image.open(raw_path), raw_path.name)
    sw, sh = sheet.size
    cw, ch = sw // cols, sh // rows
    for idx, (out_path, out_w, out_h, pad) in enumerate(specs):
        col, row = idx % cols, idx // cols
        cell = sheet.crop((col * cw + 6, row * ch + 6, (col + 1) * cw - 6, (row + 1) * ch - 6))
        out = fit_rgba(cell, out_w, out_h, pad=pad)
        out_path.parent.mkdir(parents=True, exist_ok=True)
        out.save(out_path, format="PNG")
        verify_alpha(out, out_path.name)


def main():
    RAW_DIR.mkdir(parents=True, exist_ok=True)
    jobs = [
        ("v22_sheet1_furn_trophy", "1536x1024", SHEET1_PROMPT),
        ("v22_sheet2_merch_1_9", "1024x1024", SHEET2_PROMPT),
        ("v22_sheet3_merch_icon", "1024x1024", SHEET3_PROMPT),
    ]
    with ThreadPoolExecutor(max_workers=3) as pool:
        futs = [pool.submit(gen_sheet, n, sz, pr) for n, sz, pr in jobs]
        paths = [f.result() for f in futs]

    slice_grid(paths[0], 3, 2, [
        (OUT_SCENE / "trophy_case.png", 96, 126, 3),
        (OUT_SCENE / "merch_rack.png", 96, 126, 3),
        (OUT_ART / "trophy_gold.png", 96, 96, 4),
        (OUT_ART / "trophy_silver.png", 96, 96, 4),
        (OUT_ART / "trophy_bronze.png", 96, 96, 4),
        (OUT_ART / "trophy_medal.png", 96, 96, 4),
    ])
    slice_grid(paths[1], 3, 3, [
        (OUT_ART / f"merch_{i}.png", 96, 96, 5) for i in range(1, 10)
    ])
    slice_grid(paths[2], 2, 2, [
        (OUT_ART / "merch_10.png", 96, 96, 5),
        (OUT_ART / "merch_11.png", 96, 96, 5),
        (OUT_ART / "merch_12.png", 96, 96, 5),
        (OUT_ICON / "ic_outing.png", 96, 96, 6),
    ])
    print("[v22] All 19 sprites sliced successfully.")


if __name__ == "__main__":
    main()
