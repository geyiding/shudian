#!/usr/bin/env python3
"""Generate V23 exterior outing venue backgrounds via ddmai-image-gen (gpt-image-2.6):
  1. bg_outing_quiz.png  - Municipal Grand Lecture Hall / Quiz Amphitheater
  2. bg_outing_merch.png - Sunlit Lakeside Arts & Stationery Plaza
  3. bg_outing_fair.png  - Historic Cobblestone Antique Book Alley at Golden Hour
All raw 1024x1536 images stored under .tmp/art_src_v23/ and resized cleanly to 540x960 RGBA PNGs
under assets/Textures/shudian/bg/.
"""
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path
import subprocess
import sys
from PIL import Image

ROOT = Path(__file__).resolve().parent.parent
RAW_DIR = ROOT / ".tmp" / "art_src_v23"
OUT_BG = ROOT / "assets" / "Textures" / "shudian" / "bg"
DDMAI_CLI = Path(r"C:\Users\Administrator\.gemini\config\skills\ddmai-image-gen\scripts\ddmai_gen.py")
PYTHON = sys.executable

STYLE_BG = (
    "Vertical 9:16 portrait background art for a cozy warm hand-painted 2D European storybook RPG mobile game, "
    "matching warm walnut wood, aged brass, cream parchment, soft golden lighting, crisp dark warm-brown outlines, "
    "painterly storybook gouache texture, rich atmospheric depth, slightly calmer central composition suitable as UI modal backdrop. "
    "STRICTLY NO TEXT, NO LETTERS, NO NUMBERS, NO SIGNAGE WORDS, NO CHARACTERS OR PEOPLE, FULL OPAQUE SCENE."
)

BACKGROUNDS = [
    (
        "bg_outing_quiz",
        "assets_bg_quiz",
        f"{STYLE_BG} Grand classical MUNICIPAL LECTURE HALL AND LITERARY QUIZ AUDITORIUM interior: "
        "tall arched oak-framed mullioned windows streaming warm golden sunbeams, draped burgundy velvet stage curtains flanking the sides, "
        "tiered curved walnut balconies, ornate brass chandeliers glowing warmly overhead, polished wooden auditorium stage lectern and bookshelves in the background, "
        "grand warm ceremonial competition ambiance."
    ),
    (
        "bg_outing_merch",
        "assets_bg_merch",
        f"{STYLE_BG} Festive sunlit LAKESIDE ARTS AND STATIONERY FAIR PLAZA outdoors: "
        "colorful striped cream-and-burgundy canvas market awnings along cobblestone promenade, festive fabric triangle bunting flags strung between wrought-iron lampposts, "
        "wooden artisan display stalls with tiny wrapped notebooks and ribbons in soft mid-ground, "
        "shimmering blue-gold park lake, weeping willows and distant European brick gables under a cheerful bright sky."
    ),
    (
        "bg_outing_fair",
        "assets_bg_fair",
        f"{STYLE_BG} Atmospheric historic COBBLESTONE ANTIQUE BOOK FAIR ALLEY at golden sunset: "
        "curving old European stone lane lined with charming timber bookshop facades, green-and-tan canvas awnings sheltering rustic outdoor book bins filled with antique leather-bound folios, "
        "glowing warm wrought-iron wall lanterns, trailing green ivy over brick arches, soft amber dusk haze down the alley."
    ),
]


def gen_bg(name: str, prompt: str) -> Path:
    raw_path = RAW_DIR / f"{name}_raw.png"
    if raw_path.exists() and raw_path.stat().st_size > 50000:
        print(f"[skip] {raw_path.name} already exists")
    else:
        raw_path.parent.mkdir(parents=True, exist_ok=True)
        cmd = [
            PYTHON, str(DDMAI_CLI),
            "--model", "gpt-image-2.6",
            "--size", "1024x1536",
            "--output-format", "png",
            "--prompt", prompt,
            "--out", str(raw_path),
        ]
        print(f"[ddmai] generating {raw_path.name} (1024x1536)...")
        subprocess.run(cmd, check=True)

    OUT_BG.mkdir(parents=True, exist_ok=True)
    im = Image.open(raw_path).convert("RGBA")
    # Center-crop exact 9:16 then resize cleanly to 540x960
    w, h = im.size
    target_ratio = 540.0 / 960.0
    cur_ratio = w / float(h)
    if cur_ratio > target_ratio:
        nw = int(h * target_ratio)
        left = (w - nw) // 2
        im = im.crop((left, 0, left + nw, h))
    elif cur_ratio < target_ratio:
        nh = int(w / target_ratio)
        top = (h - nh) // 2
        im = im.crop((0, top, w, top + nh))
    resized = im.resize((540, 960), Image.Resampling.LANCZOS)
    out_path = OUT_BG / f"{name}.png"
    resized.save(out_path, format="PNG")
    print(f"[saved] {out_path} ({resized.size[0]}x{resized.size[1]})")
    return out_path


def main():
    with ThreadPoolExecutor(max_workers=3) as pool:
        futs = [pool.submit(gen_bg, name, prompt) for name, _, prompt in BACKGROUNDS]
        for f in futs:
            f.result()
    print("[v23] All 3 venue backgrounds ready.")


if __name__ == "__main__":
    main()
