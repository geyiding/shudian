#!/usr/bin/env python3
"""Generate & slice 32-bit HD-2D cozy bookstore pixel art matching the concept reference.

Uses ddmai HTTP API (video.ddmai.cc / gpt-image-2.6) strictly via curl.exe Schannel TLS.
Outputs:
  - Raw sheets/tiles under art/src/hd/
  - Sliced HD PNGs (density=4) under assets/Textures/shudian/scene/
  - Contact inspection sheet at build/hd_scene_contact.png
"""
import argparse
from concurrent.futures import ThreadPoolExecutor, as_completed
import json
from pathlib import Path
import sys
import numpy as np
from PIL import Image, ImageDraw, ImageFont

ROOT = Path(__file__).resolve().parent.parent
ART_DIR = ROOT / "art"
OUT_SCENE = ROOT / "assets" / "Textures" / "shudian" / "scene"
RAW_DIR = ART_DIR / "src" / "hd"

sys.path.insert(0, str(ART_DIR))
sys.path.insert(0, r"C:\Users\Administrator\.gemini\config\skills\ddmai-image-gen\scripts")

import ddmai_gen  # noqa: E402
from gen_ddmai_art import DEFAULT_MODEL, BASE_URL, curl_request, save_image_payload  # noqa: E402
from slice_sheet import compute_adaptive_grid, resize_premultiplied, save_png, trim_alpha  # noqa: E402

STYLE_HD = (
    "32-bit modern indie pixel art (Stardew Valley and Eastward HD-2D aesthetic), "
    "top-down 3/4 oblique game view, warm amber and honey-oak palette, "
    "crisp dark-brown colored pixel outlines (#2C1B14, NO harsh pure black ink outlines), "
    "rich hand-crafted shading, warm cozy vintage library & bookstore aesthetic"
)

TRANSPARENT_RULE = (
    "True transparent alpha background (RGBA PNG, alpha = 0 completely surrounding every isolated sprite), "
    "NO checkerboard pattern, NO gray-and-white transparency grid, NO white or colored background, "
    "NO drawn grid lines, NO cell borders, NO cast drop shadows on the ground, NO text or letters anywhere. "
    "Arrange cleanly spaced items into exact invisible grid rows and columns so each item stays well inside its own cell "
    "(occupying roughly 74% of its cell with generous transparent gutter between items)."
)

TILE_SPECS = [
    {
        "id": "HD_FLOOR_WOOD",
        "out_raw": RAW_DIR / "tile_floor_wood.png",
        "out_game": OUT_SCENE / "floor_wood.png",
        "size": "1024x1024",
        "target": (128, 128),
        "prompt": (
            f"Seamless tileable texture in both horizontal and vertical directions, full-bleed opaque image edge-to-edge. "
            f"{STYLE_HD}. Straight horizontal warm honey-oak wooden floorboards, soft muted caramel-beige wood tones, "
            f"low contrast calm background so furniture stands out clearly, fine delicate plank seams and subtle pixel grain, "
            f"even lighting, NO borders, NO cast shadows, NO perspective distortion, NO text."
        ),
    },
    {
        "id": "HD_WALL_PLASTER",
        "out_raw": RAW_DIR / "tile_wall_plaster.png",
        "out_game": OUT_SCENE / "wall_plaster.png",
        "size": "1024x1024",
        "target": (128, 128),
        "prompt": (
            "Seamless tileable surface texture only, 100% empty blank matte cream-ivory Venetian plaster wall paint surface "
            "filling the entire square frame edge to edge. Warm soft beige-cream monochrome tones (#F1E4C8 to #E6D4B2) "
            "with ultra-subtle brush plaster grain, completely flat empty surface, strictly NO rooms, NO interior, "
            "NO furniture, NO bookshelves, NO books, NO lamps, NO windows, NO frames, NO borders, NO text."
        ),
    },
    {
        "id": "HD_WALL_WAINSCOT",
        "out_raw": RAW_DIR / "tile_wall_wainscot.png",
        "out_game": OUT_SCENE / "wall_wainscot.png",
        "size": "1024x1024",
        "target": (128, 128),
        "prompt": (
            f"Seamless tileable horizontally and vertically, full-bleed opaque image edge-to-edge. "
            f"{STYLE_HD}. Flat orthographic front view of classic vintage honey-walnut wooden wainscoting wall paneling "
            f"with neat vertical recessed mouldings, rich warm carved wood grain, even soft lighting, NO borders, NO text."
        ),
    },
    {
        "id": "HD_STREET",
        "out_raw": RAW_DIR / "tile_street.png",
        "out_game": OUT_SCENE / "street.png",
        "size": "1024x1024",
        "target": (128, 128),
        "prompt": (
            f"Seamless tileable texture in both horizontal and vertical directions, full-bleed opaque image edge-to-edge. "
            f"{STYLE_HD}. Flat top-down view of warm sunlit cobblestone street pavement tiles in soft taupe sandstone "
            f"and pale beige-grey stone tones, neat thin warm brown mortar lines, low contrast even lighting, NO shadows, NO text."
        ),
    },
]

SHEET_SPECS = [
    {
        "id": "HD_ARCH",
        "out_raw": RAW_DIR / "sheet_arch.png",
        "size": "1536x1024",
        "grid": (3, 2),
        "fit": "contain",
        "items": [
            ("window_big", (96, 72)),
            ("arch_door", (64, 88)),
            ("street_lamp", (32, 120)),
            ("tree_pot", (64, 88)),
            ("wall_frame", (48, 48)),
            ("rope_barrier", (96, 64)),
        ],
        "prompt": (
            f"{STYLE_HD}. Crisp sprite sheet of 6 isolated vintage bookstore architectural props in a clean 3 columns x 2 rows grid. "
            f"{TRANSPARENT_RULE} "
            f"Row 1 Col 1 (top-left): tall sunlit arched wooden window with golden glowing frosted glass panes and neat wood mullions. "
            f"Row 1 Col 2 (top-center): grand arched oak double entrance doorway with glowing arched transom window and warm stone trim. "
            f"Row 1 Col 3 (top-right): tall vintage dark-bronze cobblestone streetlamp with warm amber glowing lantern head. "
            f"Row 2 Col 1 (bottom-left): lush leafy round green ornamental tree in a warm terracotta planter pot. "
            f"Row 2 Col 2 (bottom-center): small vintage ornate gold-framed pastoral landscape oil painting for wall. "
            f"Row 2 Col 3 (bottom-right): neat pair of gleaming brass museum stanchions linked by a sagging burgundy velvet rope divider."
        ),
    },
    {
        "id": "HD_FURN1",
        "out_raw": RAW_DIR / "sheet_furn1.png",
        "size": "1024x1024",
        "grid": (3, 3),
        "fit": "containBottom",
        "items": [
            ("shelf", (64, 72)),
            ("shelf_v", (40, 96)),
            ("counter", (96, 64)),
            ("bar", (96, 64)),
            ("display_cabinet", (64, 84)),
            ("book_table", (64, 56)),
            ("table", (64, 56)),
            ("chair", (36, 44)),
            ("sofa", (72, 52)),
        ],
        "prompt": (
            f"{STYLE_HD}. Crisp sprite sheet of 9 isolated vintage wooden bookstore furniture pieces in a clean 3 columns x 3 rows grid. "
            f"{TRANSPARENT_RULE} "
            f"Row 1 Col 1: classic warm oak 2-tier empty open bookshelf facing forward with clean empty shelves ready to hold books. "
            f"Row 1 Col 2: narrow vertical aisle oak double bookshelf seen from 3/4 side-top angle packed with colorful upright book spines and books on top. "
            f"Row 1 Col 3: carved vintage mahogany reception checkout counter desk with a small warm glowing brass desk lamp, antique cash register, and neat book stack. "
            f"Row 2 Col 1: cozy wooden espresso and coffee bar counter topped with a vintage copper-brass espresso machine, glass pastry dome, and porcelain mugs. "
            f"Row 2 Col 2: ornate warm wood and crystal glass rare-book showcase cabinet with velvet-lined display shelves. "
            f"Row 2 Col 3: warm oak flat book-display table neatly arranged with featured illustrated books on top. "
            f"Row 3 Col 1: cozy wooden reading table topped with a small glowing brass table lamp and an open book. "
            f"Row 3 Col 2: plush forest-green upholstered wooden library reading armchair seen from 3/4 front-top view. "
            f"Row 3 Col 3: vintage burgundy-crimson tufted leather two-seater reading sofa with oak legs."
        ),
    },
    {
        "id": "HD_DECOR",
        "out_raw": RAW_DIR / "sheet_decor.png",
        "size": "1024x1024",
        "grid": (3, 3),
        "fit": "contain",
        "items": [
            ("rug_red", (128, 96)),
            ("rug_green", (128, 96)),
            ("rug_blue", (96, 64)),
            ("rug_door", (64, 36)),
            ("floor_lamp", (32, 88)),
            ("plant_tall", (48, 72)),
            ("plant_small", (40, 52)),
            ("clock", (40, 40)),
            ("globe_stand", (48, 68)),
        ],
        "prompt": (
            f"{STYLE_HD}. Crisp sprite sheet of 9 isolated vintage library carpets and decorative props in a clean 3 columns x 3 rows grid. "
            f"{TRANSPARENT_RULE} "
            f"Row 1 Col 1: flat top-down view ornate vintage Persian crimson red and gold patterned rectangular rug with subtle fringe. "
            f"Row 1 Col 2: flat top-down view vintage botanical forest-green and gold filigree patterned rectangular library rug. "
            f"Row 1 Col 3: flat top-down view vintage indigo-blue and warm gold patterned rectangular cafe rug. "
            f"Row 2 Col 1: flat top-down view small crimson and gold embroidered welcome entrance doormat. "
            f"Row 2 Col 2: tall slender antique brass standing floor lamp with glowing warm cream pleated shade. "
            f"Row 2 Col 3: tall lush indoor fiddle-leaf potted plant in a glazed blue-and-cream ceramic planter. "
            f"Row 3 Col 1: compact bushy green tabletop/floor potted fern in a warm terracotta clay pot. "
            f"Row 3 Col 2: round antique brass and cream face wall clock with delicate dark hands. "
            f"Row 3 Col 3: vintage brass armillary/terrestrial globe stand on an octagonal carved oak pedestal."
        ),
    },
    {
        "id": "HD_CHARS",
        "out_raw": RAW_DIR / "sheet_chars.png",
        "size": "1536x1024",
        "grid": (3, 2),
        "fit": "containBottom",
        "items": [
            ("char_manager", (48, 64)),
            ("char_cashier", (48, 64)),
            ("char_barista", (48, 64)),
            ("char_student", (48, 64)),
            ("char_worker", (48, 64)),
            ("char_collector", (48, 64)),
        ],
        "prompt": (
            f"{STYLE_HD}. Crisp sprite sheet of 6 adorable chibi 3/4 top-down pixel-art bookstore characters standing forward facing down in a clean 3 columns x 2 rows grid. "
            f"{TRANSPARENT_RULE} "
            f"Cute chunky 2-head-tall chibi proportions, expressive warm eyes, tidy hair, distinct outfits, zero floor shadows: "
            f"Row 1 Col 1: warm bookstore owner wearing a cream shirt and caramel-brown knit vest holding a green book. "
            f"Row 1 Col 2: polite bookstore clerk wearing a crisp white collared shirt, bowtie, and dark espresso apron. "
            f"Row 1 Col 3: cafe barista with neat hair bun, striped shirt, and olive-brown barista apron holding a coffee cup. "
            f"Row 2 Col 1: cozy young student reader wearing an amber-yellow cardigan and skirt holding a hardcover book. "
            f"Row 2 Col 2: office reader wearing a warm sage-teal jacket/coat with a brown leather satchel bag. "
            f"Row 2 Col 3: vintage rare-book collector wearing a beret hat, round glasses, warm scarf, and tweed coat."
        ),
    },
]


def run_job(job, api_key):
    url = f"{BASE_URL}/v1/images/generations"
    body = {
        "model": DEFAULT_MODEL,
        "prompt": job["prompt"],
        "size": job["size"],
        "quality": "auto",
        "output_format": "png",
        "response_format": "b64_json",
    }
    payload = curl_request(
        url,
        ["-X", "POST", "-H", "Content-Type: application/json", "--data-raw", json.dumps(body, ensure_ascii=False)],
        job["id"],
        api_key,
    )
    nbytes = save_image_payload(payload, job["out_raw"], api_key)
    return job["id"], job["out_raw"], nbytes


def check_sheet_alpha(path: Path):
    im = Image.open(path).convert("RGBA")
    arr = np.asarray(im)
    h, w, _ = arr.shape
    corners = [int(arr[0, 0, 3]), int(arr[0, w - 1, 3]), int(arr[h - 1, 0, 3]), int(arr[h - 1, w - 1, 3])]
    empty_pct = float((arr[..., 3] <= 20).mean() * 100.0)
    return max(corners) == 0, empty_pct, corners


def slice_tile(spec):
    im = Image.open(spec["out_raw"]).convert("RGBA")
    tw, th = spec["target"]
    arr = resize_premultiplied(np.asarray(im), tw, th, is_pixel=False)
    # Force full alpha opacity for floor/wall tiles
    arr[..., 3] = 255
    save_png(arr, str(spec["out_game"]), is_pixel=False, has_pngquant=False, has_oxipng=False)
    return spec["out_game"]


def slice_transparent_sheet(spec):
    im = Image.open(spec["out_raw"]).convert("RGBA")
    arr = np.asarray(im)
    cols, rows = spec["grid"]
    boxes = compute_adaptive_grid(arr, rows, cols)
    saved = []
    for idx, (name, (tw, th)) in enumerate(spec["items"]):
        r = idx // cols + 1
        c = idx % cols + 1
        x0, y0, x1, y1 = boxes[(r, c)]
        cell = arr[y0:y1, x0:x1]
        trimmed, warns = trim_alpha(cell, "auto", (x1 - x0, y1 - y0))
        if warns:
            print(f"  [WARN] {name}: {warns}")
        th_src, tw_src, _ = trimmed.shape
        k = min(tw / max(1, tw_src), th / max(1, th_src))
        nw = max(1, int(round(tw_src * k)))
        nh = max(1, int(round(th_src * k)))
        scaled = resize_premultiplied(trimmed, nw, nh, is_pixel=False)
        canvas = np.zeros((th, tw, 4), dtype=np.uint8)
        ox = (tw - nw) // 2
        oy = (th - nh) if spec["fit"] == "containBottom" else (th - nh) // 2
        canvas[oy:oy + nh, ox:ox + nw] = scaled
        out_p = OUT_SCENE / f"{name}.png"
        save_png(canvas, str(out_p), is_pixel=False, has_pngquant=False, has_oxipng=False)
        saved.append((name, out_p, canvas.shape[1], canvas.shape[0]))
    return saved


def build_contact_sheet(entries):
    cols = 6
    cell_w, cell_h = 156, 152
    rows = (len(entries) + cols - 1) // cols
    sheet = Image.new("RGBA", (cols * cell_w + 16, rows * cell_h + 16), (242, 232, 212, 255))
    draw = ImageDraw.Draw(sheet)
    for idx, (name, path, w, h) in enumerate(entries):
        c, r = idx % cols, idx // cols
        x0, y0 = 8 + c * cell_w, 8 + r * cell_h
        # Checkerboard backing inside preview tile only (to prove sprite transparency!)
        for yy in range(0, cell_h - 32, 12):
            for xx in range(0, cell_w - 8, 12):
                col = (224, 214, 198, 255) if ((xx // 12 + yy // 12) % 2 == 0) else (206, 194, 176, 255)
                draw.rectangle([x0 + 4 + xx, y0 + 4 + yy, x0 + 4 + xx + 11, y0 + 4 + yy + 11], fill=col)
        im = Image.open(path).convert("RGBA")
        scale = min((cell_w - 20) / max(1, w), (cell_h - 44) / max(1, h))
        sw, sh = max(1, int(round(w * scale))), max(1, int(round(h * scale)))
        sim = im.resize((sw, sh), Image.Resampling.NEAREST if scale >= 2 else Image.Resampling.LANCZOS)
        dx = x0 + (cell_w - sw) // 2
        dy = y0 + (cell_h - 32 - sh) // 2 + 2
        sheet.alpha_composite(sim, (dx, dy))
        draw.text((x0 + 6, y0 + cell_h - 24), f"{name} ({w}x{h})", fill=(50, 32, 20, 255))
    out_contact = ROOT / "build" / "hd_scene_contact.png"
    out_contact.parent.mkdir(parents=True, exist_ok=True)
    sheet.save(out_contact)
    return out_contact


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--only", nargs="*", help="Only run specific job IDs")
    parser.add_argument("--slice-only", action="store_true")
    parser.add_argument("--skip-existing", action="store_true")
    args = parser.parse_args()

    RAW_DIR.mkdir(parents=True, exist_ok=True)
    OUT_SCENE.mkdir(parents=True, exist_ok=True)

    all_jobs = TILE_SPECS + SHEET_SPECS
    if args.only:
        sel = set(args.only)
        jobs_to_run = [j for j in all_jobs if j["id"] in sel]
    else:
        jobs_to_run = list(all_jobs)

    if not args.slice_only:
        api_key = ddmai_gen.get_api_key()
        pending = [j for j in jobs_to_run if not (args.skip_existing and j["out_raw"].is_file())]
        if pending:
            print(f"Generating {len(pending)} HD scene assets via {DEFAULT_MODEL}...")
            with ThreadPoolExecutor(max_workers=4) as pool:
                futs = {pool.submit(run_job, j, api_key): j["id"] for j in pending}
                for fut in as_completed(futs):
                    jid, out_raw, nbytes = fut.result()
                    print(f"  OK {jid:16s} -> {out_raw.name} ({nbytes / 1024:.1f} KB)")

    print("Verifying alpha & slicing HD scene assets...")
    contact_entries = []
    total_bytes = 0
    for spec in TILE_SPECS:
        if spec["out_raw"].is_file():
            out_p = slice_tile(spec)
            sz = out_p.stat().st_size
            total_bytes += sz
            w, h = spec["target"]
            contact_entries.append((out_p.stem, out_p, w, h))
            print(f"  TILE {out_p.name:20s} {w}x{h} ({sz / 1024:.1f} KB)")

    for spec in SHEET_SPECS:
        if spec["out_raw"].is_file():
            ok_corner, empty_pct, corners = check_sheet_alpha(spec["out_raw"])
            print(f"  SHEET {spec['id']:12s} alpha_corners={corners} empty={empty_pct:.1f}% ok={ok_corner}")
            if not ok_corner:
                raise RuntimeError(f"Sheet {spec['id']} is NOT transparent RGBA! corners={corners}")
            for name, out_p, w, h in slice_transparent_sheet(spec):
                sz = out_p.stat().st_size
                total_bytes += sz
                contact_entries.append((name, out_p, w, h))
                print(f"    -> {out_p.name:22s} {w:3d}x{h:3d} ({sz / 1024:.1f} KB)")

    contact = build_contact_sheet(contact_entries)
    print(f"Done! {len(contact_entries)} assets sliced ({total_bytes / 1024:.1f} KB), contact -> {contact}")


if __name__ == "__main__":
    main()
