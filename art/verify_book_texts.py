#!/usr/bin/env python3
"""Verify V9 sample book reading modules b001.lua..b005.lua:
  - Total visible text length ~10,000+ chars (target >= 9,800 visible chars, >= 8,800 Hanzi)
  - 5 balanced chapters per book
  - Zero duplicate paragraphs
"""
from pathlib import Path
import re
import sys

ROOT = Path(__file__).resolve().parent.parent
TEXT_DIR = ROOT / "scripts" / "data" / "book_texts"

RE_CHAPTER = re.compile(
    r'\{\s*tab\s*=\s*"([^"]+)"\s*,\s*heading\s*=\s*"([^"]+)"\s*,\s*body\s*=\s*\[\[(.*?)\]\]\s*,?\s*\}',
    re.DOTALL,
)
RE_HANZI = re.compile(r'[\u4e00-\u9fff]')


def main():
    failed = False
    for bid in range(1, 6):
        p = TEXT_DIR / f"b{bid:03d}.lua"
        if not p.is_file():
            print(f"[FAIL] Missing {p}")
            failed = True
            continue
        raw = p.read_text(encoding="utf-8")
        chaps = RE_CHAPTER.findall(raw)
        if len(chaps) != 5:
            print(f"[FAIL] {p.name}: expected 5 chapters, found {len(chaps)}")
            failed = True
            continue
        tot_vis = 0
        tot_hanzi = 0
        seen_paras = set()
        dup_paras = 0
        chap_summary = []
        for tab, heading, body in chaps:
            vis_text = re.sub(r'\s+', '', heading + body)
            hanzi = len(RE_HANZI.findall(vis_text))
            tot_vis += len(vis_text)
            tot_hanzi += hanzi
            for para in body.split("\n\n"):
                pk = re.sub(r'\s+', '', para)
                if pk:
                    if pk in seen_paras:
                        dup_paras += 1
                    seen_paras.add(pk)
            chap_summary.append(f"{tab}:{len(vis_text)}")
        status = "OK"
        if tot_vis < 9800 or tot_hanzi < 8800 or dup_paras > 0:
            status = "NEEDS_EXPANSION"
            failed = True
        print(
            f"[{status}] {p.name}: visible={tot_vis} chars, hanzi={tot_hanzi}, "
            f"dups={dup_paras} ({', '.join(chap_summary)})"
        )
    sys.exit(1 if failed else 0)


if __name__ == "__main__":
    main()
