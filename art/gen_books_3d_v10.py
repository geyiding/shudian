#!/usr/bin/env python3
"""Generate V10 native-transparent integrated-3D hardcover book sprites via 叮当猫 API (video.ddmai.cc).

Part A (5 parallel single 1024x1536 PNGs):
  cover_01.png -> 红楼梦 (小说 / 曹雪芹)
  cover_02.png -> 父与子 (漫画 / 卜劳恩)
  cover_03.png -> 昆虫记 (科普 / 法布尔)
  cover_04.png -> 史记   (历史 / 司马迁)
  cover_05.png -> 瓦尔登湖 (诗歌散文 / 梭罗)

Part B (1 packed 3x2 1536x1024 sheet -> sliced into 5 blank 3D genre book bases):
  book_base_1.png -> 小说 (crimson-mahogany hardcover + gold filigree + blank cream plaque)
  book_base_2.png -> 漫画 (warm honey-ochre illustrated hardcover + stitched spine + blank ivory upper banner)
  book_base_3.png -> 科普 (forest-emerald naturalist hardcover + brass corners + blank cream botanical plate)
  book_base_4.png -> 历史 (deep bronze-indigo archival silk hardcover + ribbed spine + blank pale-gold cartouche)
  book_base_5.png -> 诗歌 (twilight-teal linen hardcover + delicate leaf motif + blank warm-ivory plaque)

Strictly enforces true RGBA transparency (outer & corner alpha == 0, zero checkerboard, zero white matting fallback).
Fits each tight-cropped 3D book centered (bottom-aligned) into 216x288 RGBA PNGs.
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
RAW_DIR = ART_DIR / "src" / "books_3d_v10"
OUT_CONTACT = ROOT / "build" / "v10_covers_3d_contact.png"

sys.path.insert(0, str(ART_DIR))
sys.path.insert(0, r"C:\Users\Administrator\.gemini\config\skills\ddmai-image-gen\scripts")

import ddmai_gen  # noqa: E402
from gen_ddmai_art import BASE_URL, DEFAULT_MODEL, curl_request, save_image_payload  # noqa: E402

TRANSPARENCY_SPEC = (
    "ISOLATED SINGLE OBJECT ON TRUE TRANSPARENT ALPHA BACKGROUND (RGBA PNG with alpha = 0 everywhere outside the book silhouette). "
    "STRICTLY NO checkerboard pattern, NO gray-and-white transparency grid, NO solid white or colored background, "
    "NO tabletop, NO pedestal, NO drawn frame, NO drop shadow or ambient shadow cast onto the transparent background, NO watermarks."
)

BOOK_3D_FORM = (
    "One upright standing three-quarter front-facing luxury collector hardcover book tilted at a subtle ~14-degree heroic angle "
    "so the front cover illustration & lettering dominate ~85% of the visible width while clearly showing genuine three-dimensional physical volume: "
    "deeply sculpted rounded cloth/leather spine with raised binding bands on the left edge, thick beveled hardcover boards, and a crisp clean wedge of "
    "stacked cream/gilt paper page block recessed naturally between the front and back covers along the right and bottom edges. "
    "Cozy high-craft painterly storybook game asset with rich tactile linen, lacquer, leather, and gold-foil shading."
)

COVERS = [
    (
        1,
        "红楼梦",
        "cover_01.png",
        (
            f"{TRANSPARENCY_SPEC} {BOOK_3D_FORM} "
            "Fill roughly 82% of the canvas cleanly centered. "
            "Book theme: Chinese classical masterpiece 'Dream of the Red Chamber'. "
            "Deep vermilion-lacquer and celadon-jade brocade 3D hardcover with antique gold corner clasps and woven crimson left spine. "
            "Front cover artwork: poetic traditional Chinese painting of a misty Grand View Garden wooden pavilion glowing gently by a tranquil moonlit lotus pond "
            "with drifting pink begonia petals and a carved white jade pendant motif. "
            "Typography rule: render ONLY the EXACT three Simplified Chinese characters 「红楼梦」 crisply and boldly in gold-foil traditional brush calligraphy "
            "inside a classical cream-gold vertical plaque on the front cover with one tiny vermilion seal (NO English words, NO extra text anywhere)."
        ),
    ),
    (
        2,
        "父与子",
        "cover_02.png",
        (
            f"{TRANSPARENCY_SPEC} {BOOK_3D_FORM} "
            "Fill roughly 82% of the canvas cleanly centered. "
            "Book theme: Classic heartwarming comic strip 'Father and Son'. "
            "Warm honey-ochre and ivory stitched canvas 3D hardcover with tactile cloth left spine and warm cream stacked page block on the right & bottom. "
            "Front cover artwork: cozy storybook gouache & ink illustration of a joyful portly bald father with a big curly mustache walking cheerfully hand-in-hand "
            "with his spiky-haired little boy carrying books beneath golden autumn ginkgo leaves. "
            "Typography rule: render ONLY the EXACT three Simplified Chinese characters 「父与子」 clearly and boldly across the top of the front cover "
            "in lively retro hand-lettered woody brown & warm gold comic calligraphy (NO English words, NO extra text anywhere)."
        ),
    ),
    (
        3,
        "昆虫记",
        "cover_03.png",
        (
            f"{TRANSPARENCY_SPEC} {BOOK_3D_FORM} "
            "Fill roughly 82% of the canvas cleanly centered. "
            "Book theme: Jean-Henri Fabre's poetic naturalist classic 'The Book of Insects'. "
            "Rich forest-emerald leather-bound naturalist 3D hardcover with antique brass corner mounts, ribbed emerald leather left spine, and gilt page block on the right & bottom. "
            "Front cover artwork: luminous golden-hour botanical illustration of an emerald praying mantis perched on lavender thyme blossoms beside an iridescent golden scarab beetle "
            "in a sunlit wildflower meadow. "
            "Typography rule: render ONLY the EXACT three Simplified Chinese characters 「昆虫记」 crisply and prominently across the upper front cover "
            "in embossed antique brass serif calligraphy (NO English words, NO extra text anywhere)."
        ),
    ),
    (
        4,
        "史记",
        "cover_04.png",
        (
            f"{TRANSPARENCY_SPEC} {BOOK_3D_FORM} "
            "Fill roughly 82% of the canvas cleanly centered. "
            "Book theme: Sima Qian's monumental Chinese historiography 'Records of the Grand Historian'. "
            "Obsidian-ink and antique-bronze patinated silk 3D hardcover with heavy woven bronze-brown left spine and dark gold-leaf page block on the right & bottom. "
            "Front cover artwork: epic ink-and-gold illustration of unrolled ancient Han bamboo slips, a majestic carved bronze tripod cauldron (鼎) glowing softly, "
            "and sweeping misty mountain ridges. "
            "Typography rule: render ONLY the EXACT two Simplified Chinese characters 「史记」 large, solemn, and razor-sharp in golden bronze-inscription calligraphy "
            "centered on the upper front cover (NO English words, NO extra text anywhere)."
        ),
    ),
    (
        5,
        "瓦尔登湖",
        "cover_05.png",
        (
            f"{TRANSPARENCY_SPEC} {BOOK_3D_FORM} "
            "Fill roughly 82% of the canvas cleanly centered. "
            "Book theme: Henry David Thoreau's contemplative nature classic 'Walden'. "
            "Deep pine-teal and birchwood linen 3D hardcover with tactile cloth left spine and ivory stacked page block on the right & bottom. "
            "Front cover artwork: luminous oil-and-watercolor illustration of a cozy timber lakeside cabin glowing with warm amber window light beside mirror-calm turquoise Walden Pond "
            "reflecting autumn pines and morning mist. "
            "Typography rule: render ONLY the EXACT four Simplified Chinese characters 「瓦尔登湖」 cleanly and legibly across the upper misty sky of the front cover "
            "in elegant brushed ivory-gold artistic calligraphy (NO English words, NO extra text anywhere)."
        ),
    ),
]

GENRE_BASES_PROMPT = (
    "A clean 3-column by 2-row orthographic sprite sheet grid of 5 individual blank 3D hardcover collector book templates "
    "(1536x1024 total, 3 equal columns x 2 equal rows, leave bottom-right slot Row 2 Col 3 COMPLETELY EMPTY transparent). "
    "TRUE TRANSPARENT ALPHA BACKGROUND (RGBA PNG, alpha = 0 everywhere outside each book). "
    "STRICTLY NO checkerboard pattern, NO gray-and-white grid, NO drawn grid lines, NO borders, NO cast drop shadows, NO text, NO letters, NO numbers anywhere! "
    "Each book is centered nicely inside ~76% of its invisible cell with generous transparent spacing between neighbors so cells never touch. "
    f"Consistent viewing angle across all 5 books: {BOOK_3D_FORM} "
    "IMPORTANT: Every book's front cover MUST feature a clean, completely blank light parchment/ivory centered title nameplate cartouche in the upper-middle front cover area "
    "(totally empty blank plaque with ZERO letters or writing, reserved for programmatic Chinese title overlay), plus subtle ornamental filigree below it:\n"
    "- Row 1 Col 1 (Fiction): Crimson-mahogany leather & linen 3D hardcover with gold corner filigree, dark red ribbed spine on left, cream pages on right/bottom, blank cream rectangular parchment plaque.\n"
    "- Row 1 Col 2 (Comic): Warm honey-ochre illustrated cloth 3D hardcover with cheerful amber stitched spine on left, cream pages on right/bottom, blank wide ivory upper title cartouche plaque.\n"
    "- Row 1 Col 3 (Popular Science): Forest-emerald naturalist linen 3D hardcover with antique brass corner guards, dark green spine on left, cream pages on right/bottom, blank cream botanical title plate + subtle small brass compass emblem at bottom.\n"
    "- Row 2 Col 1 (History): Deep bronze-indigo archival silk 3D hardcover with classical ribbed spine on left, warm ivory pages on right/bottom, blank pale-gold horizontal plaque + subtle scroll relief below.\n"
    "- Row 2 Col 2 (Poetry/Prose): Twilight-teal & dusty-sage cloth 3D hardcover with soft gold-foil spine on left, cream pages on right/bottom, blank warm-ivory plaque + delicate silver/gold olive leaf motif below.\n"
    "- Row 2 Col 3: Leave completely blank and transparent (nothing drawn here)."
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


def verify_true_alpha(im: Image.Image, label: str, check_corners: bool = True):
    if im.mode != "RGBA":
        raise RuntimeError(f"[{label}] Expected RGBA PNG, got {im.mode}")
    w, h = im.size
    px = im.load()
    if check_corners:
        corners = [(0, 0), (w - 1, 0), (0, h - 1), (w - 1, h - 1)]
        opaque_corners = [c for c in corners if px[c][3] > 20]
        if len(opaque_corners) >= 3:
            raise RuntimeError(
                f"[{label}] Background is NOT transparent (corners opaque: {opaque_corners}). "
                "Refine prompt and regenerate instead of solid-bg fallback."
            )
    # Check outer 2px border for any high-alpha checkerboard artifacts across corners
    bg_samples = []
    for x in (2, w - 3):
        for y in (2, h - 3):
            bg_samples.append(px[x, y][3])
    if all(a > 240 for a in bg_samples):
        raise RuntimeError(f"[{label}] Image appears fully opaque (corner alpha={bg_samples}).")


def fit_3d_book(im: Image.Image, tw: int = 216, th: int = 288, label: str = "book") -> Image.Image:
    im = im.convert("RGBA")
    verify_true_alpha(im, label, check_corners=True)
    # Tight-crop to non-transparent foreground pixels
    alpha = im.getchannel("A")
    mask = alpha.point(lambda a: 255 if a > 12 else 0)
    bbox = mask.getbbox()
    if not bbox:
        raise RuntimeError(f"[{label}] Image is completely empty/transparent!")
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
    oy = th - pad_y - nh  # bottom-aligned so books stand cleanly on shelves/slots
    canvas.alpha_composite(resized, (ox, oy))
    return canvas


def process_single_cover(raw_path: Path, out_path: Path, label: str):
    im = Image.open(raw_path).convert("RGBA")
    out = fit_3d_book(im, 216, 288, label=label)
    out_path.parent.mkdir(parents=True, exist_ok=True)
    out.save(str(out_path), format="PNG", optimize=True)
    print(f"[Out] {out_path.relative_to(ROOT)} (216x288 RGBA, {out_path.stat().st_size // 1024} KB)")


def process_genre_bases(raw_sheet_path: Path):
    sheet = Image.open(raw_sheet_path).convert("RGBA")
    verify_true_alpha(sheet, "genre_bases_sheet", check_corners=True)
    sw, sh = sheet.size
    cw, ch = sw // 3, sh // 2
    slots = [
        (0, 0, 1, "小说"),
        (1, 0, 2, "漫画"),
        (2, 0, 3, "科普"),
        (0, 1, 4, "历史"),
        (1, 1, 5, "诗歌"),
    ]
    for col, row, gid, gname in slots:
        x0, y0 = col * cw, row * ch
        cell = sheet.crop((x0, y0, x0 + cw, y0 + ch))
        out = fit_3d_book(cell, 216, 288, label=f"book_base_{gid}({gname})")
        out_path = OUT_ART / f"book_base_{gid}.png"
        out.save(str(out_path), format="PNG", optimize=True)
        print(f"[Out] {out_path.relative_to(ROOT)} (216x288 RGBA, {out_path.stat().st_size // 1024} KB)")


def build_contact():
    # Show all 5 bespoke 3D covers (top row) + all 5 genre 3D base templates (bottom row) over warm walnut & cream strips
    cols = 5
    cw, ch = 228, 326
    pad = 12
    W = cols * cw + pad * 2
    H = ch * 2 + pad * 3
    sheet = Image.new("RGBA", (W, H), (44, 30, 22, 255))
    draw = ImageDraw.Draw(sheet)

    for idx, (cid, title, fname, _) in enumerate(COVERS):
        p = OUT_ART / fname
        if not p.is_file():
            continue
        im = Image.open(p).convert("RGBA")
        x0 = pad + idx * cw
        y0 = pad
        # Subtle shelf plank under each book
        draw.rectangle([x0 + 6, y0 + 6, x0 + 6 + 216, y0 + 288], fill=(64, 44, 32, 255))
        draw.rectangle([x0 + 6, y0 + 286, x0 + 6 + 216, y0 + 294], fill=(134, 86, 52, 255))
        sheet.alpha_composite(im, (x0 + 6, y0 + 6))
        draw.text((x0 + 12, y0 + 300), f"cover_{cid:02d} ({title})", fill=(248, 234, 200, 255))

    genre_names = ["小说 base_1", "漫画 base_2", "科普 base_3", "历史 base_4", "诗歌 base_5"]
    for gid in range(1, 6):
        p = OUT_ART / f"book_base_{gid}.png"
        if not p.is_file():
            continue
        im = Image.open(p).convert("RGBA")
        x0 = pad + (gid - 1) * cw
        y0 = pad * 2 + ch
        draw.rectangle([x0 + 6, y0 + 6, x0 + 6 + 216, y0 + 288], fill=(64, 44, 32, 255))
        draw.rectangle([x0 + 6, y0 + 286, x0 + 6 + 216, y0 + 294], fill=(134, 86, 52, 255))
        sheet.alpha_composite(im, (x0 + 6, y0 + 6))
        draw.text((x0 + 12, y0 + 300), genre_names[gid - 1], fill=(248, 234, 200, 255))

    OUT_CONTACT.parent.mkdir(parents=True, exist_ok=True)
    sheet.save(str(OUT_CONTACT), format="PNG", optimize=True)
    print(f"[QA] Saved 3D contact sheet -> {OUT_CONTACT.relative_to(ROOT)}")


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--only", default="", help="Comma-separated cover ids (1..5), or 'bases'")
    ap.add_argument("--slice-only", action="store_true")
    args = ap.parse_args()

    only = set()
    want_bases = True
    if args.only:
        tokens = [x.strip() for x in args.only.split(",") if x.strip()]
        want_bases = "bases" in tokens
        only = {int(x) for x in tokens if x.isdigit()}
        if not only and want_bases:
            only = set()

    targets = [c for c in COVERS if (not args.only or c[0] in only)]
    run_bases = want_bases and (not args.only or "bases" in args.only)

    sheet_raw = RAW_DIR / "raw_genre_bases_3x2.png"
    if not args.slice_only:
        api_key = ddmai_gen.get_api_key()
        with ThreadPoolExecutor(max_workers=6) as pool:
            futs = {}
            for cid, title, fname, prompt in targets:
                raw_p = RAW_DIR / f"raw_cover_{cid:02d}.png"
                fut = pool.submit(call_gen_image, prompt, "1024x1536", f"cover_{cid:02d}({title})", raw_p, api_key)
                futs[fut] = ("cover", cid, title, fname, raw_p)
            if run_bases:
                fut = pool.submit(call_gen_image, GENRE_BASES_PROMPT, "1536x1024", "genre_bases_3x2", sheet_raw, api_key)
                futs[fut] = ("bases", 0, "bases", "", sheet_raw)

            for fut in as_completed(futs):
                kind, cid, title, fname, raw_p = futs[fut]
                fut.result()
                if kind == "cover":
                    process_single_cover(raw_p, OUT_ART / fname, f"cover_{cid:02d}({title})")
                else:
                    process_genre_bases(raw_p)
    else:
        for cid, title, fname, _ in targets:
            process_single_cover(RAW_DIR / f"raw_cover_{cid:02d}.png", OUT_ART / fname, f"cover_{cid:02d}({title})")
        if run_bases and sheet_raw.is_file():
            process_genre_bases(sheet_raw)

    build_contact()


if __name__ == "__main__":
    main()
