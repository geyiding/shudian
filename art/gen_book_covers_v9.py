#!/usr/bin/env python3
"""Generate 5 bespoke 3D hardcover artistic-typography book covers for V9 sample classics:
  cover_01.png -> 红楼梦 (小说 / 曹雪芹)
  cover_02.png -> 父与子 (漫画 / 卜劳恩)
  cover_03.png -> 昆虫记 (科普 / 法布尔)
  cover_04.png -> 史记   (历史 / 司马迁)
  cover_05.png -> 瓦尔登湖 (诗歌散文 / 梭罗)

Uses 叮当猫 HTTP API (video.ddmai.cc / gpt-image-2.6) strictly via curl.exe Schannel TLS.
Overwrites assets/Textures/shudian/art/cover_01.png..cover_05.png at 216x288 (preserving .meta UUIDs).
"""
import argparse
from concurrent.futures import ThreadPoolExecutor, as_completed
import json
from pathlib import Path
import sys
import tempfile
from PIL import Image, ImageDraw

ROOT = Path(__file__).resolve().parent.parent
ART_DIR = ROOT / "art"
OUT_ART = ROOT / "assets" / "Textures" / "shudian" / "art"
RAW_DIR = ART_DIR / "src" / "covers_v9"
OUT_CONTACT = ROOT / "build" / "v9_covers_contact.png"

sys.path.insert(0, str(ART_DIR))
sys.path.insert(0, r"C:\Users\Administrator\.gemini\config\skills\ddmai-image-gen\scripts")

import ddmai_gen  # noqa: E402
from gen_ddmai_art import BASE_URL, DEFAULT_MODEL, curl_request, save_image_payload  # noqa: E402

VOLUME_STYLE = (
    "Full-bleed 3D hardcover classic collector edition book cover filling the ENTIRE frame tightly edge-to-edge "
    "(zero empty outer margins, zero studio desk background around the book!). "
    "Rich physical three-dimensional relief: deeply sculpted tactile book spine hinge along the far left edge with "
    "raised binding ribs and warm shadow crease, thick beveled cover board edge catching golden rim light, and a "
    "crisp thin sliver of cream/gilded stacked paper page edges peeking cleanly along the far right and bottom lip "
    "to give unmistakable 3D book thickness and depth. Painted in luminous cozy storybook illustration craft with "
    "fine linen, lacquer, and gold-foil materiality. "
    "TYPOGRAPHY RULE: Include ONLY the exact Simplified Chinese title calligraphy integrated as bespoke artistic "
    "embossed lettering inside the cover design; strictly NO English words, NO extra small captions, NO watermarks."
)

COVERS = [
    (
        1,
        "红楼梦",
        "cover_01.png",
        (
            f"{VOLUME_STYLE} "
            "Book theme: Chinese classical masterpiece 'Dream of the Red Chamber'. "
            "Deep vermilion-lacquer and celadon-jade brocade embossed hardcover with raised gilt corner ornaments and "
            "bound left cloth spine. Central vignette: poetic traditional Chinese painting of a misty Grand View Garden "
            "wooden pavilion glowing softly by a tranquil moonlit lotus pond under drifting pink begonia petals and a "
            "carved jade pendant motif. "
            "Baked artistic title: render the EXACT three Simplified Chinese characters 「红楼梦」 boldly and crisply "
            "in expressive gold-foil traditional brush calligraphy centered inside a classical cream-gold vertical cartouche "
            "plaque with one tiny vermilion chop seal beside it (NO other text anywhere)."
        ),
    ),
    (
        2,
        "父与子",
        "cover_02.png",
        (
            f"{VOLUME_STYLE} "
            "Book theme: Classic heartwarming German comic strip 'Father and Son'. "
            "Warm honey-ochre and ivory canvas hardcover with playful stitched cloth spine on the left and warm cream "
            "page edges along the right. Central storybook gouache & ink illustration: a joyful portly bald father with "
            "a big curly mustache laughing as he carries or walks hand-in-hand with his spiky-haired little boy carrying "
            "books beneath glowing autumn ginkgo leaves. "
            "Baked artistic title: render the EXACT three Simplified Chinese characters 「父与子」 clearly and boldly "
            "at the top in lively retro hand-lettered woody brown & warm gold comic calligraphy (NO other text anywhere)."
        ),
    ),
    (
        3,
        "昆虫记",
        "cover_03.png",
        (
            f"{VOLUME_STYLE} "
            "Book theme: Jean-Henri Fabre's poetic naturalist classic 'The Book of Insects'. "
            "Rich forest-emerald leather-bound naturalist volume with antique brass filigree corners, ribbed leather left "
            "spine, and warm gilt page edges peeking along the right. Central golden-hour botanical illustration: an "
            "emerald praying mantis perched on lavender thyme blossoms beside an iridescent golden scarab beetle and "
            "dew-kissed wildflower meadow. "
            "Baked artistic title: render the EXACT three Simplified Chinese characters 「昆虫记」 crisply and prominently "
            "in embossed antique brass serif calligraphy centered in the upper sky area (NO other text anywhere)."
        ),
    ),
    (
        4,
        "史记",
        "cover_04.png",
        (
            f"{VOLUME_STYLE} "
            "Book theme: Sima Qian's monumental Chinese historiography 'Records of the Grand Historian'. "
            "Obsidian-ink and antique-bronze patinated silk hardcover with heavy woven brocade spine on the left and "
            "dark gold-leaf page edges along the right. Central epic ink-and-gold illustration: unrolled ancient Han "
            "bamboo slips, a majestic carved bronze three-legged cauldron (鼎) glowing with amber candlelight, and "
            "sweeping misty mountain ridges. "
            "Baked artistic title: render the EXACT two Simplified Chinese characters 「史记」 large, solemn, and razor-sharp "
            "in golden bronze-inscription stone-rubbing calligraphy down the upper center (NO other text anywhere)."
        ),
    ),
    (
        5,
        "瓦尔登湖",
        "cover_05.png",
        (
            f"{VOLUME_STYLE} "
            "Book theme: Henry David Thoreau's contemplative nature classic 'Walden'. "
            "Deep pine-teal and birchwood linen hardcover with tactile stitched cloth spine on the left and ivory page "
            "block peeking along the right. Central luminous oil-and-watercolor illustration: a cozy timber lakeside cabin "
            "emitting warm amber window light beside mirror-calm turquoise Walden Pond reflecting golden autumn pines and "
            "morning mist. "
            "Baked artistic title: render the EXACT four Simplified Chinese characters 「瓦尔登湖」 cleanly and legibly "
            "in elegant brushed ivory-gold artistic calligraphy across the upper misty sky (NO other text anywhere)."
        ),
    ),
]


def call_gen_cover(cid: int, title: str, prompt: str, api_key: str) -> Path:
    RAW_DIR.mkdir(parents=True, exist_ok=True)
    raw_path = RAW_DIR / f"raw_cover_{cid:02d}.png"
    body = json.dumps({
        "model": DEFAULT_MODEL,
        "prompt": prompt,
        "n": 1,
        "size": "1024x1536",
        "output_format": "png",
        "response_format": "b64_json",
    }, ensure_ascii=False)
    with tempfile.TemporaryDirectory(dir=str(ROOT / ".tmp")) as td:
        req_file = Path(td) / "req.json"
        req_file.write_text(body, encoding="utf-8")
        payload = curl_request(
            f"{BASE_URL}/v1/images/generations",
            ["-X", "POST", "-H", "Content-Type: application/json", "--data-binary", f"@{req_file}"],
            f"cover_{cid:02d}({title})",
            api_key,
            timeout=600,
        )
    nbytes = save_image_payload(payload, raw_path, api_key)
    print(f"[Gen] cover_{cid:02d} 《{title}》 -> {raw_path.relative_to(ROOT)} ({nbytes // 1024} KB)")
    return raw_path


def process_cover(raw_path: Path, out_path: Path, tw: int = 216, th: int = 288):
    im = Image.open(raw_path).convert("RGBA")
    sw, sh = im.size
    target_ratio = tw / th  # 0.75 (3:4)
    src_ratio = sw / sh
    if src_ratio > target_ratio:
        crop_h = sh
        crop_w = int(round(sh * target_ratio))
    else:
        crop_w = sw
        crop_h = int(round(sw / target_ratio))
    x0 = (sw - crop_w) // 2
    y0 = (sh - crop_h) // 2
    cropped = im.crop((x0, y0, x0 + crop_w, y0 + crop_h))
    resized = cropped.resize((tw, th), Image.Resampling.LANCZOS)
    out_path.parent.mkdir(parents=True, exist_ok=True)
    resized.save(str(out_path), format="PNG", optimize=True)
    print(f"[Out] {out_path.relative_to(ROOT)} ({tw}x{th}, {out_path.stat().st_size // 1024} KB)")


def build_contact():
    cols = 5
    cw, ch = 228, 326
    sheet = Image.new("RGBA", (cols * cw + 16, ch + 16), (36, 25, 19, 255))
    draw = ImageDraw.Draw(sheet)
    for idx, (cid, title, fname, _) in enumerate(COVERS):
        p = OUT_ART / fname
        if not p.is_file():
            continue
        im = Image.open(p).convert("RGBA")
        x0 = 8 + idx * cw
        sheet.alpha_composite(im, (x0 + 6, 8))
        draw.rectangle([x0 + 5, 7, x0 + 6 + 216, 8 + 288], outline=(232, 188, 98, 255), width=2)
        draw.text((x0 + 12, 304), f"cover_{cid:02d} ({216}x{288})", fill=(246, 232, 198, 255))
    OUT_CONTACT.parent.mkdir(parents=True, exist_ok=True)
    sheet.save(str(OUT_CONTACT), format="PNG", optimize=True)
    print(f"[QA] Saved contact sheet -> {OUT_CONTACT.relative_to(ROOT)}")


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--only", default="", help="Comma-separated cover ids e.g. 1,3")
    ap.add_argument("--slice-only", action="store_true")
    args = ap.parse_args()

    only = set()
    if args.only:
        only = {int(x.strip()) for x in args.only.split(",") if x.strip()}

    targets = [c for c in COVERS if (not only or c[0] in only)]
    if not args.slice_only:
        api_key = ddmai_gen.get_api_key()
        with ThreadPoolExecutor(max_workers=5) as pool:
            futs = {pool.submit(call_gen_cover, cid, title, prompt, api_key): (cid, title, fname)
                    for cid, title, fname, prompt in targets}
            for fut in as_completed(futs):
                cid, title, fname = futs[fut]
                raw_path = fut.result()
                process_cover(raw_path, OUT_ART / fname)
    else:
        for cid, title, fname, _ in targets:
            raw_path = RAW_DIR / f"raw_cover_{cid:02d}.png"
            process_cover(raw_path, OUT_ART / fname)

    build_contact()


if __name__ == "__main__":
    main()
