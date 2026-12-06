#!/usr/bin/env python3
"""Generate V12 straight, gently-3D transparent hardcover book sprites via 叮当猫 API (video.ddmai.cc).

Fixes V10 crooked 14-degree three-quarter tilt:
- Strictly upright, straight-on orthographic front view (0 deg): horizontal top & bottom edges,
  vertical left & right edges, NO diagonal/trapezoid tilt or perspective slant.
- Subtle cohesive integrated 3D relief: slightly rounded embossed left spine (~9% width) and a
  thin clean stacked cream/gilt paper page edge peeking slightly along the right (~5%) & bottom (~4%)
  between the straight front cover board and back cover lip.

Part A (5 parallel 1024x1536 PNGs -> 216x288 RGBA):
  cover_01.png -> 红楼梦 (小说 / 曹雪芹)
  cover_02.png -> 父与子 (漫画 / 卜劳恩)
  cover_03.png -> 昆虫记 (科普 / 法布尔)
  cover_04.png -> 史记   (历史 / 司马迁)
  cover_05.png -> 瓦尔登湖 (诗歌散文 / 梭罗)

Part B (1 packed 3x2 1536x1024 sheet -> sliced into 5 blank straight 3D genre bases):
  book_base_1.png .. book_base_5.png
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
RAW_DIR = ART_DIR / "src" / "books_3d_v12"
OUT_CONTACT = ROOT / "build" / "v12_books_straight_contact.png"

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
    "One upright, STRICTLY STRAIGHT-ON FRONT-FACING orthographic collector hardcover book (camera perpendicular at 0 degrees, "
    "with dead-horizontal top and bottom edges parallel to the image frame and dead-vertical left and right edges — "
    "STRICTLY NO diagonal tilt, NO trapezoidal slant, NO three-quarter angled perspective distortion). "
    "Subtle, cohesive 3D physical thickness viewed slightly from upper-front-left: "
    "a gently rounded sculpted cloth/leather binding spine along the straight left edge (~9% width) with soft curved highlight & subtle raised ribs, "
    "crisp beveled hardcover boards, and a clean, thin recessed slice of stacked cream/gilt paper pages peeking subtly along ONLY the straight right edge (~5% width) "
    "and straight bottom edge (~4% height) tucked neatly between front and back boards. "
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
            "Deep vermilion-lacquer and celadon-jade brocade straight hardcover with antique gold corner clasps and woven crimson left spine. "
            "Front cover artwork: poetic traditional Chinese painting of a misty Grand View Garden wooden pavilion glowing gently by a tranquil moonlit lotus pond "
            "with drifting pink begonia petals and a carved white jade pendant motif. "
            "Typography rule: render ONLY the EXACT three Simplified Chinese characters 「红楼梦」 crisply and boldly horizontally in gold-foil traditional brush calligraphy "
            "inside a classical straight cream-gold horizontal plaque on the upper front cover with one tiny vermilion seal (NO English words, NO extra text anywhere)."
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
            "Warm honey-ochre and ivory stitched canvas straight hardcover with tactile cloth left spine and thin warm cream stacked page edge on the right & bottom. "
            "Front cover artwork: cozy storybook gouache & ink illustration of a joyful portly bald father with a big curly mustache walking cheerfully hand-in-hand "
            "with his spiky-haired little boy carrying books beneath golden autumn ginkgo leaves. "
            "Typography rule: render ONLY the EXACT three Simplified Chinese characters 「父与子」 clearly, horizontally, and boldly across the top of the front cover "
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
            "Rich forest-emerald leather-bound naturalist straight hardcover with antique brass corner mounts, ribbed emerald leather left spine, and thin gilt page edge on the right & bottom. "
            "Front cover artwork: luminous golden-hour botanical illustration of an emerald praying mantis perched on lavender thyme blossoms beside an iridescent golden scarab beetle "
            "in a sunlit wildflower meadow. "
            "Typography rule: render ONLY the EXACT three Simplified Chinese characters 「昆虫记」 crisply, horizontally, and prominently across the upper front cover "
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
            "Obsidian-ink and antique-bronze patinated silk straight hardcover with heavy woven bronze-brown left spine and thin dark gold-leaf page edge on the right & bottom. "
            "Front cover artwork: epic ink-and-gold illustration of unrolled ancient Han bamboo slips, a majestic carved bronze tripod cauldron (鼎) glowing softly, "
            "and sweeping misty mountain ridges. "
            "Typography rule: render ONLY the EXACT two Simplified Chinese characters 「史记」 large, solemn, horizontal, and razor-sharp in golden bronze-inscription calligraphy "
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
            "Deep pine-teal and birchwood linen straight hardcover with tactile cloth left spine and thin ivory stacked page edge on the right & bottom. "
            "Front cover artwork: luminous oil-and-watercolor illustration of a cozy timber lakeside cabin glowing with warm amber window light beside mirror-calm turquoise Walden Pond "
            "reflecting autumn pines and morning mist. "
            "Typography rule: render ONLY the EXACT four Simplified Chinese characters 「瓦尔登湖」 cleanly, horizontally, and legibly across the upper misty sky of the front cover "
            "in elegant brushed ivory-gold artistic calligraphy (NO English words, NO extra text anywhere)."
        ),
    ),
]

GENRE_BASES_PROMPT = (
    "A clean 3-column by 2-row orthographic sprite sheet grid of 5 individual straight, blank subtle-3D hardcover collector book templates "
    "(1536x1024 total, 3 equal columns x 2 equal rows, leave bottom-right slot Row 2 Col 3 COMPLETELY EMPTY transparent). "
    "TRUE TRANSPARENT ALPHA BACKGROUND (RGBA PNG, alpha = 0 everywhere outside each book). "
    "STRICTLY NO checkerboard pattern, NO gray-and-white grid, NO drawn grid lines, NO borders, NO cast drop shadows, NO text, NO letters, NO numbers anywhere! "
    "Each book is centered nicely inside ~76% of its invisible cell with generous transparent spacing between neighbors so cells never touch. "
    f"Consistent strictly straight upright viewing angle across all 5 books: {BOOK_3D_FORM} "
    "IMPORTANT: Every book's front cover MUST be a flat vertical rectangle facing straight forward with horizontal top/bottom edges, "
    "and MUST feature a clean, horizontal, completely blank light parchment/ivory centered title nameplate cartouche in the upper-middle front cover area "
    "(totally empty blank plaque with ZERO letters or writing, reserved for programmatic Chinese title overlay), plus subtle ornamental filigree below it:\n"
    "- Row 1 Col 1 (Fiction): Crimson-mahogany leather & linen straight 3D hardcover with gold corner filigree, dark red ribbed spine on left, thin cream pages on right/bottom, blank horizontal cream parchment plaque.\n"
    "- Row 1 Col 2 (Comic): Warm honey-ochre illustrated cloth straight 3D hardcover with cheerful amber stitched spine on left, thin cream pages on right/bottom, blank wide horizontal ivory upper title cartouche plaque.\n"
    "- Row 1 Col 3 (Popular Science): Forest-emerald naturalist linen straight 3D hardcover with antique brass corner guards, dark green spine on left, thin cream pages on right/bottom, blank horizontal cream botanical title plate + subtle small brass compass emblem at bottom.\n"
    "- Row 2 Col 1 (History): Deep bronze-indigo archival silk straight 3D hardcover with classical ribbed spine on left, thin warm ivory pages on right/bottom, blank pale-gold horizontal plaque + subtle scroll relief below.\n"
    "- Row 2 Col 2 (Poetry/Prose): Twilight-teal & dusty-sage cloth straight 3D hardcover with soft gold-foil spine on left, thin cream pages on right/bottom, blank horizontal warm-ivory plaque + delicate silver/gold olive leaf motif below.\n"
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
    bg_samples = []
    for x in (2, w - 3):
        for y in (2, h - 3):
            bg_samples.append(px[x, y][3])
    if all(a > 240 for a in bg_samples):
        raise RuntimeError(f"[{label}] Image appears fully opaque (corner alpha={bg_samples}).")


def check_straightness(im: Image.Image, label: str):
    """Measure top & bottom edge y-coordinates across x=25%..75% of the foreground width."""
    alpha = im.getchannel("A")
    mask = alpha.point(lambda a: 255 if a > 24 else 0)
    bbox = mask.getbbox()
    if not bbox:
        return
    x0, y0, x1, y1 = bbox
    fw = max(1, x1 - x0)
    xl = x0 + int(fw * 0.25)
    xr = x0 + int(fw * 0.75)
    dx = max(1, xr - xl)
    px = alpha.load()

    def col_bounds(cx):
        top_y, bot_y = y1, y0
        for yy in range(y0, y1):
            if px[cx, yy] > 24:
                if yy < top_y:
                    top_y = yy
                if yy > bot_y:
                    bot_y = yy
        return top_y, bot_y

    tl, bl = col_bounds(xl)
    tr, br = col_bounds(xr)
    top_deg = math.degrees(math.atan2(tr - tl, dx))
    bot_deg = math.degrees(math.atan2(br - bl, dx))
    flag = " [WARN:TILTED]" if (abs(top_deg) > 4.5 or abs(bot_deg) > 4.5) else " [OK]"
    print(f"[Geom] {label}: top_dy={tr - tl:+d}px ({top_deg:+.1f} deg), bot_dy={br - bl:+d}px ({bot_deg:+.1f} deg){flag}")


def fit_3d_book(im: Image.Image, tw: int = 216, th: int = 288, label: str = "book") -> Image.Image:
    im = im.convert("RGBA")
    verify_true_alpha(im, label, check_corners=True)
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
    oy = th - pad_y - nh
    canvas.alpha_composite(resized, (ox, oy))
    check_straightness(canvas, label)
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
    cols = 5
    cw, ch = 228, 326
    pad = 12
    W = cols * cw + pad * 2
    H = ch * 2 + pad * 3
    sheet = Image.new("RGBA", (W, H), (44, 30, 22, 255))
    draw = ImageDraw.Draw(sheet)

    def draw_swatch(x0, y0, cream=False):
        # Cream top + dark walnut bottom + alignment crosshair guide
        fill = (242, 228, 200, 255) if cream else (68, 48, 36, 255)
        draw.rectangle([x0 + 6, y0 + 6, x0 + 6 + 216, y0 + 288], fill=fill)
        draw.rectangle([x0 + 6, y0 + 286, x0 + 6 + 216, y0 + 294], fill=(134, 86, 52, 255))
        draw.line([(x0 + 6, y0 + 14), (x0 + 222, y0 + 14)], fill=(180, 140, 100, 120), width=1)

    for idx, (cid, title, fname, _) in enumerate(COVERS):
        p = OUT_ART / fname
        if not p.is_file():
            continue
        im = Image.open(p).convert("RGBA")
        x0 = pad + idx * cw
        y0 = pad
        draw_swatch(x0, y0, cream=(idx % 2 == 1))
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
        draw_swatch(x0, y0, cream=(gid % 2 == 0))
        sheet.alpha_composite(im, (x0 + 6, y0 + 6))
        draw.text((x0 + 12, y0 + 300), genre_names[gid - 1], fill=(248, 234, 200, 255))

    OUT_CONTACT.parent.mkdir(parents=True, exist_ok=True)
    sheet.save(str(OUT_CONTACT), format="PNG", optimize=True)
    print(f"[QA] Saved V12 straight 3D contact sheet -> {OUT_CONTACT.relative_to(ROOT)}")


def parse_only(raw_arg: str):
    if not raw_arg.strip():
        return set(), True
    only_ids = set()
    want_bases = False
    for tok in raw_arg.split(","):
        tok = tok.strip().lower()
        if not tok:
            continue
        if tok == "bases":
            want_bases = True
        elif tok.startswith("cover_"):
            num = tok.replace("cover_", "")
            if num.isdigit():
                only_ids.add(int(num))
        elif tok.isdigit():
            only_ids.add(int(tok))
    return only_ids, want_bases


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--only", default="", help="Comma-separated cover_01..cover_05 or 1..5 or 'bases'")
    ap.add_argument("--slice-only", action="store_true")
    args = ap.parse_args()

    only_ids, want_bases = parse_only(args.only)
    targets = [c for c in COVERS if (not args.only or c[0] in only_ids)]
    run_bases = want_bases if args.only else True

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
