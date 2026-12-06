#!/usr/bin/env python3
"""Generate V20 assets via ddmai-image-gen (gpt-image-2.6):
  1. 3x2 sheet of 6 straight 3D covers (id=117..122) -> sliced to 216x288 RGBA
  2. Sidewalk A-frame wooden promo standee (blank slate chalkboard) -> 96x120 RGBA
"""
from pathlib import Path
import subprocess
import sys
import numpy as np
from PIL import Image

ROOT = Path(__file__).resolve().parent.parent
RAW_DIR = ROOT / "art" / "src" / "v20"
OUT_ART = ROOT / "assets" / "Textures" / "shudian" / "art"
OUT_SCENE = ROOT / "assets" / "Textures" / "shudian" / "scene"
DDMAI_CLI = Path(r"C:\Users\Administrator\.gemini\config\skills\ddmai-image-gen\scripts\ddmai_gen.py")
PYTHON = sys.executable

COVERS_RAW = RAW_DIR / "covers_117_122_raw.png"
STANDEE_RAW = RAW_DIR / "promo_stand_raw.png"

TRANSPARENCY_SPEC = (
    "TRUE TRANSPARENT ALPHA BACKGROUND (RGBA PNG with alpha = 0 everywhere outside each silhouette). "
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

COVERS_PROMPT = "\n".join([
    "A crisp 3-column by 2-row orthographic sprite sheet grid of 6 upright straight collector hardcover books "
    "(1536x1024 total, 3 equal columns x 2 equal rows; each book centered inside ~76% of its invisible cell with generous transparent gap so neighbors NEVER touch).",
    TRANSPARENCY_SPEC,
    f"Consistent book geometry for all 6 slots: {BOOK_3D_FORM}",
    "CRITICAL TYPOGRAPHY RULE: On each book's front cover, render ONLY the EXACT specified Simplified Chinese characters cleanly and prominently horizontally (NO English words, NO author names, NO subtitles, NO extra text anywhere!):",
    "- Row 1 Col 1: Deep navy sailcloth & tarnished brass compass-rose frame. Front cover illustration: Victorian steam yacht Duncan sailing across cobalt southern ocean swells toward a misty archipelago. Text: render ONLY 「格兰特船长的儿女」 in crisp gold serif.",
    "- Row 1 Col 2: Muted slate-burgundy linen & silver fillet border. Front cover illustration: Snowy Siberian birch-and-pine road stretching toward pale dawn horizon. Text: render ONLY 「复活」 in luminous pale-gold calligraphy.",
    "- Row 1 Col 3: Dark charcoal-emerald velvet & antique gold crown filigree. Front cover illustration: Misty Scottish highland stone castle silhouette with three black ravens in twilight. Text: render ONLY 「麦克白」 in bold burnished gold serif.",
    "- Row 2 Col 1: Venetian crimson leather & gilded Moorish arch border. Front cover illustration: Moonlit Venetian canal stone archway and an embroidered white handkerchief drifting over water. Text: render ONLY 「奥赛罗」 in gleaming gold serif.",
    "- Row 2 Col 2: Stormy bronze-brown leather & weathered gold trim. Front cover illustration: Ancient gnarled crowned oak tree on a stormy sea cliff lit by golden lightning. Text: render ONLY 「李尔王」 in chiseled antique gold serif.",
    "- Row 2 Col 3: Ink-jade Song dynasty silk brocade with vermilion corner seal. Front cover illustration: Moonlit pavilion balcony with a cold steel sword beside autumn reeds and flowing river. Text: render ONLY 「辛弃疾词选」 in classical ink-gold brush script.",
])

STANDEE_PROMPT = (
    f"ISOLATED SINGLE OBJECT ON {TRANSPARENCY_SPEC} "
    "2D warm hand-painted storybook RPG shop exterior prop, front-three-quarter straight view matching cozy European wooden bookstore art: "
    "a charming honey-oak A-frame sidewalk sandwich board chalkboard standee (~78% of canvas height, crisp wood grain, small antique brass corner brackets and hinge, "
    "a tiny terracotta flower pot tucked neatly beside the bottom wooden leg). "
    "CRITICAL RULE: The large dark slate chalkboard surface inside the oak frame MUST BE COMPLETELY BLANK dark charcoal slate — STRICTLY NO chalk drawings, NO letters, NO numbers, NO icons, NO lines written on the board! "
    "Crisp dark warm-brown outlines, clean silhouette, transparent background everywhere outside the standee."
)


def run_ddmai(size: str, prompt: str, out_path: Path):
    if out_path.exists() and out_path.stat().st_size > 10000:
        print(f"[skip] {out_path} already exists")
        return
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


def verify_alpha(img: Image.Image, label: str):
    if img.mode != "RGBA":
        img = img.convert("RGBA")
    arr = np.array(img)
    corners = [int(arr[0, 0, 3]), int(arr[0, -1, 3]), int(arr[-1, 0, 3]), int(arr[-1, -1, 3])]
    print(f"[verify] {label}: mode={img.mode} size={img.size} corner_alpha={corners}")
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


def main():
    RAW_DIR.mkdir(parents=True, exist_ok=True)
    OUT_ART.mkdir(parents=True, exist_ok=True)
    OUT_SCENE.mkdir(parents=True, exist_ok=True)

    run_ddmai("1536x1024", COVERS_PROMPT, COVERS_RAW)
    run_ddmai("1024x1024", STANDEE_PROMPT, STANDEE_RAW)

    sheet = verify_alpha(Image.open(COVERS_RAW), "covers_raw")
    sw, sh = sheet.size
    cw, ch = sw // 3, sh // 2
    ids = [117, 118, 119, 120, 121, 122]
    for idx, bid in enumerate(ids):
        col, row = idx % 3, idx // 3
        cell = sheet.crop((col * cw + 6, row * ch + 6, (col + 1) * cw - 6, (row + 1) * ch - 6))
        out = fit_rgba(cell, 216, 288, pad=4)
        out_path = OUT_ART / f"cover_{bid}.png"
        out.save(out_path, format="PNG")
        verify_alpha(out, out_path.name)

    standee = verify_alpha(Image.open(STANDEE_RAW), "standee_raw")
    stand_out = fit_rgba(standee, 96, 120, pad=2)
    stand_path = OUT_SCENE / "promo_stand.png"
    stand_out.save(stand_path, format="PNG")
    verify_alpha(stand_out, stand_path.name)


if __name__ == "__main__":
    main()
