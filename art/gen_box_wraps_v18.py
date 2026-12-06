#!/usr/bin/env python3
"""Generate 6 blind-box outer packaging candidates (A-F) via ddmai gpt-image-2.6 (V18).

Outputs:
  - build/v18_box_wrap_candidates_raw.png (raw 3x2 sheet from ddmai)
  - build/v18_box_wrap_candidates.png (cleanly labeled A-F showcase for user choice)
Strictly uses https://video.ddmai.cc + ddmai_gen.get_api_key() + curl.exe.
"""
import base64
import json
from pathlib import Path
import subprocess
import sys
import tempfile

from PIL import Image, ImageDraw, ImageFont

ROOT = Path(__file__).resolve().parent.parent
OUT_RAW = ROOT / "build" / "v18_box_wrap_candidates_raw.png"
OUT_FINAL = ROOT / "build" / "v18_box_wrap_candidates.png"
OUT_RAW.parent.mkdir(parents=True, exist_ok=True)

DDMAI_SCRIPTS = Path(r"C:\Users\Administrator\.gemini\config\skills\ddmai-image-gen\scripts")
sys.path.insert(0, str(DDMAI_SCRIPTS))
import ddmai_gen  # noqa: E402

BASE_URL = "https://video.ddmai.cc"

PROMPT = (
    "Clean 2D mobile casual game UI concept showcase sheet displaying 6 distinct upright portrait (3:4 vertical book-shaped) "
    "unopened blind-box book packaging designs arranged neatly in a 3 columns x 2 rows grid on a soft warm ivory parchment backdrop. "
    "Sunlit European storybook illustrated game art style with crisp hand-painted shading, warm wood-and-paper textures, subtle soft drop shadows. "
    "STRICTLY ZERO TEXT, ZERO LETTERS, ZERO NUMBERS, ZERO GRID LINES, AND STRICTLY NO CROSS-TWINE BOW-TIE KNOT ON ANY ITEM:\n"
    "- Top-Left (A): Vintage folded kraft postal envelope book pouch sealed with a glossy ruby wax stamp and tiny scalloped postage border.\n"
    "- Top-Center (B): Deep emerald velvet collector book slipcase box with ornate antique brass corner protectors and subtle gold-foil border frame.\n"
    "- Top-Right (C): Warm caramel stitched-leather & waxed-canvas traveler book satchel wrap fastened horizontally by a slim brass-buckle leather strap.\n"
    "- Bottom-Left (D): Cream botanical illustrated gift wrapping sleeve with olive leaves and subtle golden berries, crossed by one diagonal crimson velvet sash.\n"
    "- Bottom-Center (E): Carved dark walnut miniature treasure book coffer box with antique brass latch clasp and subtle leaf relief trim.\n"
    "- Bottom-Right (F): Vintage ivory European newsprint book bundle wrapped neatly with straight waxed cord and a blank kraft luggage tag (no writing)."
)

LABELS = [
    ("A", "款式 A · 火漆信封包"),
    ("B", "款式 B · 祖母绿烫金盒"),
    ("C", "款式 C · 皮扣行囊袋"),
    ("D", "款式 D · 植物彩绘缎带"),
    ("E", "款式 E · 雕花胡桃木匣"),
    ("F", "款式 F · 复古报纸吊牌"),
]


def generate_raw(api_key: str) -> Image.Image:
    payload = {
        "model": "gpt-image-2.6",
        "prompt": PROMPT,
        "size": "1536x1024",
        "n": 1,
    }
    with tempfile.TemporaryDirectory(dir=str(ROOT / ".tmp")) as td:
        td_p = Path(td)
        req_p = td_p / "req_wraps.json"
        resp_p = td_p / "resp_wraps.json"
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
    return Image.open(OUT_RAW).convert("RGB")


def annotate(img: Image.Image) -> Image.Image:
    out = img.copy()
    draw = ImageDraw.Draw(out, "RGBA")
    w, h = out.size
    cw, ch = w // 3, h // 2
    font_path = r"C:\Windows\Fonts\msyhbd.ttc"
    if not Path(font_path).exists():
        font_path = str(ROOT / "assets" / "Fonts" / "FusionPixel12.ttf")
    f = ImageFont.truetype(font_path, 28)

    for idx, (_code, title) in enumerate(LABELS):
        col = idx % 3
        row = idx // 3
        cx = col * cw + cw // 2
        cy = (row + 1) * ch - 34
        bbox = draw.textbbox((0, 0), title, font=f)
        tw = bbox[2] - bbox[0]
        th = bbox[3] - bbox[1]
        pw, ph = tw + 36, th + 20
        x0, y0 = cx - pw // 2, cy - ph // 2
        draw.rounded_rectangle([x0, y0, x0 + pw, y0 + ph], radius=ph // 2, fill=(74, 46, 30, 232))
        draw.rounded_rectangle([x0 + 2, y0 + 2, x0 + pw - 2, y0 + ph - 2], radius=(ph - 4) // 2, outline=(255, 210, 110, 180), width=2)
        draw.text((cx, cy - 2), title, font=f, fill=(255, 246, 228, 255), anchor="mm")
    return out


def main():
    api_key = ddmai_gen.get_api_key()
    print("[ddmai] Generating 6 blind-box outer packaging candidates (A-F)...")
    raw = generate_raw(api_key)
    labeled = annotate(raw)
    labeled.save(OUT_FINAL, "PNG")
    print(f"[OK] Saved raw={OUT_RAW}, labeled={OUT_FINAL}")


if __name__ == "__main__":
    main()
