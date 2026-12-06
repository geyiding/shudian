#!/usr/bin/env python3
"""Generate and slice Scheme B (暖阳欧式绘本手账风) HUD & NavBar assets via ddmai (V17).

Uses connected-component segmentation on the transparent raw sheet so items that
slightly cross 1/3 column boundaries are extracted cleanly without clipping!
"""
import argparse
import base64
from collections import deque
import json
from pathlib import Path
import subprocess
import sys
import tempfile

import numpy as np
from PIL import Image

ROOT = Path(__file__).resolve().parent.parent
OUT_RAW = ROOT / "build" / "v17_schemeB_ui_sheet_raw.png"
UIART_DIR = ROOT / "assets" / "Textures" / "shudian" / "uiart"
OUT_RAW.parent.mkdir(parents=True, exist_ok=True)

DDMAI_SCRIPTS = Path(r"C:\Users\Administrator\.gemini\config\skills\ddmai-image-gen\scripts")
sys.path.insert(0, str(DDMAI_SCRIPTS))
import ddmai_gen  # noqa: E402

BASE_URL = "https://video.ddmai.cc"

PROMPT = (
    "Clean 2D mobile casual game UI component sheet laid out strictly in a 3 columns x 2 rows grid "
    "on a 100% pure transparent background (alpha = 0 outside the 6 isolated UI widgets), NO grid lines, "
    "NO dividing boxes, NO drop canvas, NO characters, NO room interior, STRICTLY ZERO TEXT, ZERO NUMBERS, "
    "ZERO LETTERS, ZERO ICONS inside the panels or shields.\n"
    "Art Style — Sunlit European Storybook & Stitched Honey-Oak Craft (casual illustrated mobile sim game UI):\n"
    "warm sunlit honey-oak timber grain, warm ivory cream parchment, soft cinnamon-leather stitching, "
    "burnished antique gold trim, glossy crimson heraldic enamel, rich soft cartoon shading without harsh thin black wireframes.\n"
    "Strict 3x2 Layout (each widget generously padded from neighbors inside its own 1/3 x 1/2 cell):\n"
    "- Top-Left cell (hud_bar): horizontal rounded rectangular honey-oak wooden header plank with subtle stitched "
    "cinnamon-amber upper rim, brass corner studs, flat uniform middle section for horizontal 9-slice stretching, aspect ~5:3.\n"
    "- Top-Center cell (hud_chip): horizontal rounded-stadium warm cream-ivory parchment status pill counter frame "
    "with delicate warm amber-oak stitched inner border and soft warm drop shadow, clean bright light-cream interior center, aspect ~2:1.\n"
    "- Top-Right cell (hud_badge): ornate empty circular crimson-and-gold heraldic crest medallion topped with a small golden finial "
    "and delicate warm laurel leaf sprigs on left and right sides, glowing ruby-crimson glossy enamel center (completely blank inside, NO number, NO star), aspect 1:1.\n"
    "- Bottom-Left cell (nav_bar): warm honey-oak sculpted bottom dock panel with rounded sunlit golden-oak upper bevel lip "
    "and subtle warm brass-leaf corner flourishes on left and right ends, flat uniform middle wood fill for horizontal 9-slice stretching, aspect ~1:1.\n"
    "- Bottom-Center cell (nav_tab_on): warm sunlit honey-gold glowing rounded-square active tab cushion pad "
    "with creamy golden top highlight and soft cinnamon outer edge, blank interior, aspect ~8:9.\n"
    "- Bottom-Right cell (nav_center): gleaming circular golden-oak and green-gold laurel-wreath centerpiece medallion "
    "framing a warm radiant amber-gold circular gem interior (completely blank inside, NO gift box, NO icon, NO text), aspect 1:1."
)

TARGET_SPECS = {
    (0, 0): ("hud_bar.png",    160,  96, 0, "stretch"),
    (1, 0): ("hud_chip.png",   128,  64, 2, "stretch"),
    (2, 0): ("hud_badge.png",  112, 112, 2, "fit"),
    (0, 1): ("nav_bar.png",    160, 176, 0, "stretch"),
    (1, 1): ("nav_tab_on.png", 128, 144, 2, "stretch"),
    (2, 1): ("nav_center.png", 176, 176, 2, "fit"),
}


def generate_sheet(api_key: str) -> Image.Image:
    payload = {
        "model": "gpt-image-2.6",
        "prompt": PROMPT,
        "size": "1536x1024",
        "background": "transparent",
        "n": 1,
    }
    with tempfile.TemporaryDirectory(dir=str(ROOT / ".tmp")) as td:
        td_p = Path(td)
        req_p = td_p / "req_v17.json"
        resp_p = td_p / "resp_v17.json"
        req_p.write_text(json.dumps(payload, ensure_ascii=False), encoding="utf-8")
        cmd = [
            "curl.exe", "-sS", "-f", "--max-time", "300",
            "-X", "POST", f"{BASE_URL}/v1/images/generations",
            "-H", f"Authorization: Bearer {api_key}",
            "-H", "Content-Type: application/json",
            "--data-binary", f"@{req_p}",
            "-o", str(resp_p),
        ]
        res = subprocess.run(cmd, capture_output=True, text=True, encoding="utf-8")
        if res.returncode != 0:
            raise RuntimeError(f"ddmai curl failed ({res.returncode}): {res.stderr}")
        data = json.loads(resp_p.read_text(encoding="utf-8"))
    item = data["data"][0]
    if item.get("b64_json"):
        raw = base64.b64decode(item["b64_json"])
    elif item.get("url"):
        dl = subprocess.run(["curl.exe", "-sS", "-f", "-L", item["url"]], capture_output=True)
        if dl.returncode != 0:
            raise RuntimeError("Download failed")
        raw = dl.stdout
    else:
        raise RuntimeError(f"Unexpected response: {data}")
    OUT_RAW.write_bytes(raw)
    return Image.open(OUT_RAW).convert("RGBA")


def extract_6_components(sheet: Image.Image):
    """Find the 6 largest connected opaque islands and map to (col, row)."""
    arr = np.array(sheet)
    alpha = arr[:, :, 3]
    h, w = alpha.shape
    mask = alpha > 16
    labels = np.zeros((h, w), dtype=np.int32)
    comps = []
    cur = 0
    for y in range(h):
        for x in range(w):
            if mask[y, x] and labels[y, x] == 0:
                cur += 1
                q = deque([(y, x)])
                labels[y, x] = cur
                minx = maxx = x
                miny = maxy = y
                area = 0
                while q:
                    cy, cx = q.popleft()
                    area += 1
                    if cx < minx: minx = cx
                    if cx > maxx: maxx = cx
                    if cy < miny: miny = cy
                    if cy > maxy: maxy = cy
                    for dy, dx in ((-1, 0), (1, 0), (0, -1), (0, 1)):
                        ny, nx = cy + dy, cx + dx
                        if 0 <= ny < h and 0 <= nx < w and mask[ny, nx] and labels[ny, nx] == 0:
                            labels[ny, nx] = cur
                            q.append((ny, nx))
                comps.append((area, cur, minx, miny, maxx + 1, maxy + 1))

    # Keep top 6 components by area
    comps.sort(reverse=True, key=lambda c: c[0])
    top6 = comps[:6]
    if len(top6) < 6:
        raise RuntimeError(f"Expected 6 components, got {len(top6)}")

    # Split into top row (y_center < h/2) and bottom row, sort left-to-right by x_center
    mid_y = h * 0.5
    top_row = sorted([c for c in top6 if (c[3] + c[5]) * 0.5 < mid_y], key=lambda c: (c[2] + c[4]) * 0.5)
    bot_row = sorted([c for c in top6 if (c[3] + c[5]) * 0.5 >= mid_y], key=lambda c: (c[2] + c[4]) * 0.5)
    if len(top_row) != 3 or len(bot_row) != 3:
        raise RuntimeError(f"Unexpected row split: top={len(top_row)}, bot={len(bot_row)}")

    mapped = {}
    for row_idx, row_comps in ((0, top_row), (1, bot_row)):
        for col_idx, (_, cid, x0, y0, x1, y1) in enumerate(row_comps):
            # Isolate ONLY pixels belonging to cid (plus 2px antialias halo around cid)
            sub_arr = arr[y0:y1, x0:x1].copy()
            sub_lbl = labels[y0:y1, x0:x1]
            # Keep pixels in component OR semi-transparent pixels directly adjacent
            keep = (sub_lbl == cid)
            pad_keep = keep.copy()
            pad_keep[:-1, :] |= keep[1:, :]
            pad_keep[1:, :] |= keep[:-1, :]
            pad_keep[:, :-1] |= keep[:, 1:]
            pad_keep[:, 1:] |= keep[:, :-1]
            sub_arr[~pad_keep, 3] = 0
            mapped[(col_idx, row_idx)] = (Image.fromarray(sub_arr, "RGBA"), (x0, y0, x1, y1))
    return mapped


def resize_clean(crop: Image.Image, tw: int, th: int, pad_px: int, mode: str) -> Image.Image:
    out = Image.new("RGBA", (tw, th), (0, 0, 0, 0))
    iw, ih = tw - pad_px * 2, th - pad_px * 2
    if mode == "stretch":
        resized = crop.resize((iw, ih), Image.Resampling.LANCZOS)
        out.paste(resized, (pad_px, pad_px), resized)
    else:
        cw, ch = crop.size
        scale = min(iw / cw, ih / ch)
        nw = max(1, int(round(cw * scale)))
        nh = max(1, int(round(ch * scale)))
        resized = crop.resize((nw, nh), Image.Resampling.LANCZOS)
        ox = (tw - nw) // 2
        oy = (th - nh) // 2
        out.paste(resized, (ox, oy), resized)
    return out


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--reslice", action="store_true", help="Reslice existing raw sheet without API call")
    args = ap.parse_args()

    if args.reslice and OUT_RAW.exists():
        sheet = Image.open(OUT_RAW).convert("RGBA")
        print(f"[reslice] Loaded {OUT_RAW} ({sheet.size[0]}x{sheet.size[1]})")
    else:
        api_key = ddmai_gen.get_api_key()
        print("[ddmai] Generating Scheme B 3x2 transparent UI sheet...")
        sheet = generate_sheet(api_key)
        print(f"[OK] Raw sheet saved: {OUT_RAW} ({sheet.size[0]}x{sheet.size[1]})")

    comps = extract_6_components(sheet)
    for (col, row), (name, tw, th, pad_px, mode) in TARGET_SPECS.items():
        crop, bbox = comps[(col, row)]
        final_img = resize_clean(crop, tw, th, pad_px, mode)
        out_path = UIART_DIR / name
        final_img.save(out_path, "PNG")
        print(f"[slice] ({col},{row}) {name}: bbox={bbox} -> {tw}x{th}")


if __name__ == "__main__":
    main()
