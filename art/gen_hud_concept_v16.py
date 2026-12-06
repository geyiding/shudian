#!/usr/bin/env python3
"""Generate 2 pure text-to-image HUD + NavBar concept designs for 拾页书店 (V16).

Strictly uses 叮当猫 HTTP API (video.ddmai.cc / gpt-image-2.6) via Windows native
curl.exe and ddmai_gen.get_api_key(). Never feeds screenshots into /v1/images/edits
and never calls Maker MCP tools.
"""
import base64
from concurrent.futures import ThreadPoolExecutor, as_completed
import json
from pathlib import Path
import subprocess
import sys
import tempfile

ROOT = Path(__file__).resolve().parent.parent
OUT_DIR = ROOT / "build"
OUT_DIR.mkdir(parents=True, exist_ok=True)

DDMAI_SCRIPTS = Path(r"C:\Users\Administrator\.gemini\config\skills\ddmai-image-gen\scripts")
sys.path.insert(0, str(DDMAI_SCRIPTS))
import ddmai_gen  # noqa: E402

BASE_URL = "https://video.ddmai.cc"

CONCEPTS = {
    "A": {
        "out": OUT_DIR / "v16_hud_concept_A.png",
        "prompt": (
            "Vertical 2:3 mobile game UI concept sheet for a cozy European antique bookstore simulation game '拾页书店'. "
            "Focus on sculpting a cohesive, tactile, commercial-grade TOP STATUS BAR and BOTTOM 5-SLOT NAVIGATION DOCK "
            "framing a soft warm oak bookstore interior vista in the middle. "
            "Style A — Sculpted Walnut & Antique Brass Filigree: rich beveled dark walnut timber bars with hand-painted gold leaf "
            "cornices and warm cream parchment plaques, subtle striped burgundy-and-ivory awning scallops tucked softly behind the top beam. "
            "TOP BAR (compact left-to-center cluster leaving top-right 30% clean for mini-program capsule): circular brass-rimmed "
            "level seal '1', sculpted cream-parchment coin counter showing golden book-coin icon + bold '260' + emerald '+' button, "
            "warm crimson heart reputation counter '20', and miniature arched sky-sun dial '第1天' cleanly integrated into the beam. "
            "BOTTOM NAVIGATION DOCK (5 compact, tactile slots anchored tightly): '书库' (stacked leather books icon), "
            "'升级' (brass mallet icon), raised circular golden emblem in center '开盲盒' with rich red velvet ribbon '¥40起', "
            "'委托' (wax-sealed scroll icon), '更多' (warm bronze gear icon). "
            "Crucially: every bottom navigation icon sits CLOSELY above its crisp Simplified Chinese label with tight vertical lockup "
            "and compact comfortable legibility, zero awkward empty gaps, zero thin wireframe geometric outlines, soft depth shadows, "
            "clean vector-like hand-painted casual game art polish."
        ),
    },
    "B": {
        "out": OUT_DIR / "v16_hud_concept_B.png",
        "prompt": (
            "Vertical 2:3 mobile game UI concept sheet for a cozy illustrated European bookstore management game '拾页书店'. "
            "Focus on designing a charming TOP STATUS BAR and BOTTOM 5-SLOT NAVIGATION DOCK around a cozy warm wooden bookstore room. "
            "Style B — Sunlit European Storybook & Stitched Leather Ribbon: warm honey-oak and cream-parchment storybook UI ribbons, "
            "soft stitched cinnamon leather trim, rounded botanical brass corners, bright cheerful casual mobile game clarity. "
            "TOP BAR (arranged left-to-center leaving top-right corner open for platform capsule): sculpted ribbon crest '1', "
            "rounded ivory parchment coin pill with gleaming coin emblem + '260' + green '+', ruby heart badge '20', "
            "and cozy arched sky-horizon widget '第1天' seamlessly nestled inline. "
            "BOTTOM NAVIGATION DOCK (sculpted shallow oak tray with gentle central crest curve, 5 crisp buttons): "
            "'书库' (books stack), '升级' (upgrade hammer), prominent protruding circular golden medallic centerpiece '开盲盒' with "
            "crimson price tag '¥40起', '委托' (tied parchment scroll), '更多' (warm brass cog). "
            "Strict typography & spacing polish: each icon and its Simplified Chinese label are tightly grouped as a unified icon-label unit "
            "with minimal gap between art icon and text, crisp bold Simplified Chinese lettering, zero thin geometric wireframe boxes, "
            "zero harsh glowing neon rings, warm cohesive hand-painted casual simulation UI."
        ),
    },
}


def generate_one(key: str, spec: dict, api_key: str) -> str:
    payload = {
        "model": "gpt-image-2.6",
        "prompt": spec["prompt"],
        "size": "1024x1536",
        "n": 1,
    }
    with tempfile.TemporaryDirectory() as td:
        td_p = Path(td)
        req_p = td_p / f"req_{key}.json"
        resp_p = td_p / f"resp_{key}.json"
        req_p.write_text(json.dumps(payload, ensure_ascii=False), encoding="utf-8")
        cmd = [
            "curl.exe", "-sS", "-f", "--max-time", "240",
            "-X", "POST", f"{BASE_URL}/v1/images/generations",
            "-H", f"Authorization: Bearer {api_key}",
            "-H", "Content-Type: application/json",
            "--data-binary", f"@{req_p}",
            "-o", str(resp_p),
        ]
        res = subprocess.run(cmd, capture_output=True, text=True, encoding="utf-8")
        if res.returncode != 0:
            raise RuntimeError(f"Concept {key} curl failed ({res.returncode}): {res.stderr}")
        data = json.loads(resp_p.read_text(encoding="utf-8"))
    item = data["data"][0]
    if "b64_json" in item and item["b64_json"]:
        raw = base64.b64decode(item["b64_json"])
    elif "url" in item and item["url"]:
        dl = subprocess.run(["curl.exe", "-sS", "-f", "-L", item["url"]], capture_output=True)
        if dl.returncode != 0:
            raise RuntimeError(f"Download failed for concept {key}")
        raw = dl.stdout
    else:
        raise RuntimeError(f"Unexpected response payload for {key}: {data}")
    spec["out"].write_bytes(raw)
    return f"{key} -> {spec['out']} ({len(raw)} bytes)"


def main():
    api_key = ddmai_gen.get_api_key()
    with ThreadPoolExecutor(max_workers=2) as pool:
        futs = {pool.submit(generate_one, k, v, api_key): k for k, v in CONCEPTS.items()}
        for f in as_completed(futs):
            print("[OK]", f.result())


if __name__ == "__main__":
    main()
