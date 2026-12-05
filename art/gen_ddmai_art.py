#!/usr/bin/env python3
"""Batch art generator for 拾页书店 via 叮当猫 HTTP API (video.ddmai.cc / gpt-image-2.6).

Uses Windows native curl.exe (Schannel TLS) to avoid Python OpenSSL TLS EOF issues
against video.ddmai.cc, while strictly reading prompts from art/assets.json +
art/gen_prompts.py and keys via ddmai_gen.get_api_key(). Never calls Maker MCP.
"""
import argparse
import base64
from concurrent.futures import ThreadPoolExecutor, as_completed
import json
from pathlib import Path
import subprocess
import sys
import tempfile
import time

ROOT = Path(__file__).resolve().parent.parent
ART_DIR = ROOT / "art"
DDMAI_SCRIPTS = Path(r"C:\Users\Administrator\.gemini\config\skills\ddmai-image-gen\scripts")

sys.path.insert(0, str(ART_DIR))
sys.path.insert(0, str(DDMAI_SCRIPTS))

import ddmai_gen  # noqa: E402
from gen_prompts import ANCHOR, EXTRA, GENRE_ACCENT, anti  # noqa: E402

BASE_URL = "https://video.ddmai.cc"
DEFAULT_MODEL = "gpt-image-2.6"

RATIO_SIZE = {
    "2:3": "1024x1536",
    "3:2": "1536x1024",
    "1:1": "1024x1024",
}

BATCHES = {
    "P1": ["B", "K", "D", "C1", "C2", "C3", "C4", "C5"],
    "P2": ["BG", "BR", "S1", "S2"],
    "P3": ["U1", "U2", "I1", "I2", "I3"],
    "V2": ["T1", "T2", "T3", "T4", "T5", "S3", "U4", "U5", "I5", "I6", "K2"],
}
BATCHES["all"] = BATCHES["P1"] + BATCHES["P2"] + BATCHES["P3"]

SINGLE_ID_MAP = {
    "scene_bg": "BG",
    "scene_brick": "BR",
    "tile_floor_wood": "T1",
    "tile_floor_cafe": "T2",
    "tile_wall_plaster": "T3",
    "tile_wall_wainscot": "T4",
    "tile_street": "T5",
}

SINGLE_EXTRA_EN = {
    "BG": (
        "Portrait composition (2:3), top-down with a slight perspective, a thin dark brick-brown border around the "
        "image, even level of detail, no people, no furniture, no windows, no clock, no string lights, no text. "
        "Preserve exact vertical wall line, wainscot height, rug bounding box, floor area, and bottom doorway opening "
        "from the attached reference guide image."
    ),
    "BR": (
        "Seamless tileable texture in both horizontal and vertical directions, flat orthographic front view, dark ink "
        "mortar lines, deep walnut-brown bricks, low contrast, no cast shadow, no borders, no text."
    ),
    "T1": "Seamless tileable in both horizontal and vertical directions, opaque full-bleed texture, bright warm honey oak wood planks, low contrast, no grid lines, no borders, no cast shadow, no text.",
    "T2": "Seamless tileable in both horizontal and vertical directions, opaque full-bleed texture, bright cream and light mint checkerboard tiles, low contrast, no borders, no cast shadow, no text.",
    "T3": "Seamless tileable in both horizontal and vertical directions, opaque full-bleed texture, flat front view, warm cream plaster with faint vertical wallpaper stripes, low contrast, no borders, no text.",
    "T4": "Seamless tileable in both horizontal and vertical directions, opaque full-bleed texture, flat front view, bright honey walnut wood wainscoting panels, low contrast, no borders, no text.",
    "T5": "Seamless tileable in both horizontal and vertical directions, opaque full-bleed texture, top-down sunny stone sidewalk pavement tiles, low contrast, no borders, no cast shadow, no text.",
}

V2_TRANSPARENT_SHEETS = {"S3", "U4", "U5", "I5", "I6", "K2"}

GUIDE_PREFIX = (
    "Use the attached reference image strictly as an exact spatial layout, grid alignment, silhouette position, and "
    "proportion guide; redraw every item in place inside its exact cell bounds and aspect ratio in crisp high-craft "
    "style. "
)


def curl_request(url, curl_args, tag, api_key, timeout=900):
    last_err = None
    for attempt in range(4):
        with tempfile.TemporaryDirectory(dir=str(ROOT / ".tmp")) as td:
            td_path = Path(td)
            cfg = td_path / "hdr.cfg"
            out_json = td_path / "resp.json"
            cfg.write_text(f'header = "Authorization: Bearer {api_key}"\n', encoding="utf-8")
            cmd = [
                "curl.exe",
                "-sS",
                "--max-time",
                str(timeout),
                "-A",
                "curl/8.5.0",
                "-H",
                "Accept: application/json",
                "-K",
                str(cfg),
                "-o",
                str(out_json),
                "-w",
                "%{http_code}",
                *curl_args,
                url,
            ]
            proc = subprocess.run(cmd, capture_output=True, text=True)
            code_str = (proc.stdout or "").strip()
            http_code = int(code_str) if code_str.isdigit() else 0
            body_bytes = out_json.read_bytes() if out_json.is_file() else b""
            if proc.returncode == 0 and 200 <= http_code < 300 and body_bytes:
                return json.loads(body_bytes.decode("utf-8"))
            err_preview = body_bytes.decode("utf-8", errors="replace")[:400] or proc.stderr.strip()[:400]
            last_err = f"HTTP {http_code} (rc={proc.returncode}) for {tag}: {err_preview}"
            if http_code in (400, 401, 403, 413):
                raise RuntimeError(last_err)
            if proc.returncode == 35 and attempt < 3:
                time.sleep(2 * (attempt + 1))
                continue
            if attempt == 0:
                time.sleep(3)
                continue
            break
    raise RuntimeError(last_err)


def check_models(api_key):
    payload = curl_request(f"{BASE_URL}/v1/models", ["-X", "GET"], "models", api_key, timeout=30)
    ids = [m.get("id") for m in payload.get("data", [])]
    print("Available models:", ", ".join(str(x) for x in ids))
    if DEFAULT_MODEL not in ids:
        raise RuntimeError(f"Expected model {DEFAULT_MODEL} not found in {ids}")
    return ids


def save_image_payload(payload, out_path, api_key):
    items = payload.get("data", [])
    if not items:
        raise RuntimeError(f"Empty data for {out_path.name}: {str(payload)[:300]}")
    first = items[0]
    if first.get("b64_json"):
        img_bytes = base64.b64decode(first["b64_json"], validate=True)
    elif first.get("url"):
        with tempfile.TemporaryDirectory(dir=str(ROOT / ".tmp")) as td:
            dl_out = Path(td) / "dl.png"
            proc = subprocess.run(
                ["curl.exe", "-sS", "-L", "--max-time", "180", "-A", "curl/8.5.0", "-o", str(dl_out), first["url"]],
                capture_output=True,
                text=True,
            )
            if proc.returncode != 0 or not dl_out.is_file():
                raise RuntimeError(f"Failed downloading url for {out_path.name}: {proc.stderr}")
            img_bytes = dl_out.read_bytes()
    else:
        raise RuntimeError(f"No b64_json/url for {out_path.name}")
    out_path.parent.mkdir(parents=True, exist_ok=True)
    out_path.write_bytes(img_bytes)
    return len(img_bytes)


def build_tasks(assets):
    src_dir = ROOT / assets["srcDir"]
    tasks = {}

    for single in assets["singles"]:
        sid = SINGLE_ID_MAP.get(single["name"])
        if not sid:
            continue
        anchor_en = ANCHOR[single["class"]][1]
        prompt = f"{anchor_en}. {single['prompt_en']}. {SINGLE_EXTRA_EN.get(sid, '')}"
        guide = (ROOT / single["guide"]) if single.get("guide") else None
        if guide:
            prompt = GUIDE_PREFIX + prompt
        tasks[sid] = {
            "id": sid,
            "title": single["name"],
            "out": src_dir / single["src"],
            "size": RATIO_SIZE[single["ratio"]],
            "guide": guide,
            "prompt": prompt,
        }

    for sh in assets["sheets"]:
        sid = sh["id"]
        cols, rows = sh["grid"]
        cls = "scene" if sh["class"] == "scene" else sh["class"]
        anchor_en = ANCHOR[cls][1]
        extra_key = "C" if sid.startswith("C") else sid
        extra_en = EXTRA[extra_key][1]
        if extra_key == "C":
            _, _, acc_en = GENRE_ACCENT[sid]
            extra_en += f"; accent color of this set: {acc_en}"
        if sid == "K":
            extra_en += (
                "; every card's center window MUST be filled completely with flat solid neutral grey (#808080) with "
                "sharp rectangular inner border and no artwork or text inside the window"
            )
        if sid == "K2":
            extra_en += (
                "; row 1 column 2 (foil_q5) and row 1 column 3 (leather_q6) are rectangular book frames whose large center "
                "windows MUST be filled with opaque flat mid grey (#808080) with a clean rectangular inner border and no artwork inside"
            )
        is_trans = sid in V2_TRANSPARENT_SHEETS
        _, anti_en = anti(rows, cols)
        if is_trans:
            anti_en = (
                f"Strictly arranged in a {rows} rows x {cols} columns uniform invisible grid at the exact cell positions "
                f"specified above; each item centered inside its cell occupying 72-78% of the cell, generous empty margin "
                f"between items, not touching edges; TRUE transparent alpha background (RGBA PNG, alpha = 0 everywhere outside items), "
                f"NO checkerboard pattern, NO gray-and-white transparency grid, NO solid white or colored background, "
                f"NO drawn grid lines, NO borders, NO dividing boxes, NO drop shadows, NO cast shadows, NO text, NO numbers"
            )
        cell_lines = []
        for c in sh["cells"]:
            r, col = c["cell"]
            if c.get("empty"):
                cell_lines.append(
                    f"row {r} column {col}: empty (completely transparent alpha = 0)"
                    if is_trans
                    else f"row {r} column {col}: empty (pure flat white #FFFFFF)"
                )
            else:
                cell_lines.append(f"row {r} column {col}: {c['prompt_en']}")
        prompt = (
            f"{anchor_en}. A {rows}x{cols} asset sheet: "
            + "; ".join(cell_lines)
            + f". {extra_en}. {anti_en}."
        )
        guide = (ROOT / sh["guide"]) if sh.get("guide") else None
        if guide:
            prompt = GUIDE_PREFIX + prompt
        tasks[sid] = {
            "id": sid,
            "title": sh["title"],
            "out": src_dir / sh["src"],
            "size": RATIO_SIZE[sh["ratio"]],
            "guide": guide,
            "prompt": prompt,
        }

    return tasks


def run_task(task, api_key, force=False):
    out_path = task["out"]
    if out_path.is_file() and not force:
        return f"SKIP {task['id']} ({out_path.name})"
    if task["guide"]:
        guide_path = str(task["guide"])
        with tempfile.TemporaryDirectory(dir=str(ROOT / ".tmp")) as td:
            pfile = Path(td) / "prompt.txt"
            pfile.write_text(task["prompt"], encoding="utf-8")
            # curl reads multipart text field from file with `<` in form option or pass directly?
            # Passing via form-string / direct arg can hit cmdline limits if huge, `-F prompt=<file` sends as file!
            # Wait: `-F "prompt=<path"` reads text content as plain field (NOT file upload)! Let's verify.
            curl_args = [
                "-X",
                "POST",
                "-F",
                f"model={DEFAULT_MODEL}",
                "-F",
                f"prompt=<{pfile}",
                "-F",
                "n=1",
                "-F",
                "output_format=png",
                "-F",
                "response_format=b64_json",
                "-F",
                f"size={task['size']}",
                "-F",
                f"image[]=@{guide_path};type=image/png",
            ]
            payload = curl_request(f"{BASE_URL}/v1/images/edits", curl_args, task["id"], api_key)
    else:
        body = {
            "model": DEFAULT_MODEL,
            "prompt": task["prompt"],
            "n": 1,
            "size": task["size"],
            "quality": "auto",
            "output_format": "png",
            "response_format": "b64_json",
        }
        with tempfile.TemporaryDirectory(dir=str(ROOT / ".tmp")) as td:
            bfile = Path(td) / "body.json"
            bfile.write_text(json.dumps(body, ensure_ascii=False), encoding="utf-8")
            curl_args = [
                "-X",
                "POST",
                "-H",
                "Content-Type: application/json",
                "--data-binary",
                f"@{bfile}",
            ]
            payload = curl_request(f"{BASE_URL}/v1/images/generations", curl_args, task["id"], api_key)
    nbytes = save_image_payload(payload, out_path, api_key)
    return f"OK {task['id']} -> {out_path.relative_to(ROOT)} ({nbytes // 1024} KB)"


def main():
    parser = argparse.ArgumentParser(description="Generate source sheets via video.ddmai.cc gpt-image-2.6")
    parser.add_argument("--batch", choices=["P1", "P2", "P3", "V2", "all"], default="P1")
    parser.add_argument("--only", help="Comma-separated IDs, e.g. B,K,C1")
    parser.add_argument("--workers", type=int, default=4)
    parser.add_argument("--force", action="store_true", help="Overwrite existing files in art/src/")
    parser.add_argument("--list", action="store_true", help="Print resolved tasks without calling API")
    parser.add_argument("--check-models", action="store_true", help="Preflight GET /v1/models")
    args = parser.parse_args()

    assets = json.loads((ART_DIR / "assets.json").read_text(encoding="utf-8"))
    tasks = build_tasks(assets)
    ids = [x.strip() for x in args.only.split(",") if x.strip()] if args.only else BATCHES[args.batch]
    selected = [tasks[i] for i in ids]

    if args.list:
        for t in selected:
            mode = f"edit({t['guide'].name})" if t["guide"] else "txt2img"
            print(f"{t['id']:3s} | {t['size']:9s} | {mode:22s} | {t['out'].relative_to(ROOT)}")
        return

    (ROOT / ".tmp").mkdir(exist_ok=True)
    api_key = ddmai_gen.get_api_key()
    if args.check_models:
        check_models(api_key)
    print(f"[gen_ddmai] Starting {len(selected)} jobs with workers={args.workers} force={args.force}")
    with ThreadPoolExecutor(max_workers=max(1, args.workers)) as pool:
        futs = {pool.submit(run_task, t, api_key, args.force): t["id"] for t in selected}
        for fut in as_completed(futs):
            print(fut.result(), flush=True)


if __name__ == "__main__":
    main()
