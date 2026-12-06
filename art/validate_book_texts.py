#!/usr/bin/env python3
"""Extract 116-book catalog from scripts/data/Books.lua & validate scripts/data/book_texts/b{id:03d}.lua.

Usage:
  .\.tmp\pyvenv\Scripts\python.exe art\validate_book_texts.py --export-catalog --start 1 --end 5
  .\.tmp\pyvenv\Scripts\python.exe art\validate_book_texts.py --start 1 --end 116
"""
import argparse
import json
from pathlib import Path
import re
import sys

ROOT = Path(__file__).resolve().parent.parent
BOOKS_LUA = ROOT / "scripts" / "data" / "Books.lua"
TEXTS_DIR = ROOT / "scripts" / "data" / "book_texts"
CATALOG_JSON = ROOT / "art" / "books_catalog.json"

EXPECTED_TABS = ["作者", "缘起", "精讲", "内核", "回响"]
FORBIDDEN_TOKENS = ("正在编撰中", "待补充", "TODO", "占位", "Lorem", "待写作")
EMOJI_RE = re.compile(r"[\U0001F300-\U0001FAFF\u2600-\u27BF]")


def display_len(text: str) -> int:
    return sum(1 for c in (text or "") if ord(c) > 32)


def lua_to_py(val, lupa_mod):
    if val is None or isinstance(val, (bool, int, float, str)):
        return val
    if lupa_mod.lua_type(val) == "table":
        keys = list(val.keys())
        if not keys:
            return {}
        n = len(keys)
        if all(isinstance(k, int) and 1 <= k <= n for k in keys) and set(keys) == set(range(1, n + 1)):
            return [lua_to_py(val[i], lupa_mod) for i in range(1, n + 1)]
        return {str(k): lua_to_py(v, lupa_mod) for k, v in val.items()}
    return str(val)


def export_catalog() -> dict:
    import lupa.lua54 as lupa  # noqa: E402
    rt = lupa.LuaRuntime(unpack_returned_tuples=True)
    src = BOOKS_LUA.read_text(encoding="utf-8")
    mod = lua_to_py(rt.execute(src), lupa)
    out = {
        "tiers": mod.get("TIERS", []),
        "titles": mod.get("TITLES", []),
    }
    CATALOG_JSON.write_text(json.dumps(out, ensure_ascii=False, indent=2), encoding="utf-8")
    print(f"[Catalog] Exported {len(out['titles'])} titles -> {CATALOG_JSON.relative_to(ROOT)}")
    return out


def load_catalog() -> dict:
    if CATALOG_JSON.is_file():
        return json.loads(CATALOG_JSON.read_text(encoding="utf-8"))
    return export_catalog()


def validate_one(book_id: int, rt, lupa_mod, min_total: int = 9000, min_chap: int = 1400):
    p = TEXTS_DIR / f"b{book_id:03d}.lua"
    if not p.is_file():
        return False, "MISSING", 0, f"missing file {p.name}"
    raw = p.read_text(encoding="utf-8")

    # Quick raw check for forbidden placeholders & emojis
    for tok in FORBIDDEN_TOKENS:
        if tok in raw:
            return False, "ERROR", 0, f"contains placeholder token '{tok}'"
    if EMOJI_RE.search(raw):
        return False, "ERROR", 0, "contains forbidden Unicode emoji"

    # Check if plain [[ ... ]] delimiters collide with literal ]]
    if "[[" in raw and "[=[" not in raw:
        # Strip valid [[ ... ]] blocks matched non-greedily; if any leftover ]] remains inside string context, warn
        for m in re.finditer(r"body\s*=\s*\[\[(.*?)\]\]", raw, flags=re.S):
            if "[[" in m.group(1):
                return False, "ERROR", 0, "nested [[ inside [[...]] long string"

    try:
        mod = rt.execute(raw)
    except Exception as exc:
        return False, "ERROR", 0, f"Lua syntax/runtime error: {exc}"

    data = lua_to_py(mod, lupa_mod)
    if not isinstance(data, dict):
        return False, "ERROR", 0, "module did not return a table"
    if data.get("id") != book_id:
        return False, "ERROR", 0, f"mod.id={data.get('id')} expected {book_id}"
    sub = data.get("subtitle", "")
    if not isinstance(sub, str) or display_len(sub) < 4:
        return False, "ERROR", 0, "missing/short subtitle"
    chaps = data.get("chapters")
    if not isinstance(chaps, list) or len(chaps) != 5:
        return False, "ERROR", 0, f"expected 5 chapters, got {len(chaps) if isinstance(chaps, list) else type(chaps)}"

    seen_paras = set()
    total = 0
    chap_lens = []
    for idx, ch in enumerate(chaps):
        if not isinstance(ch, dict):
            return False, "ERROR", 0, f"chapter {idx + 1} is not a table"
        tab = ch.get("tab")
        if tab != EXPECTED_TABS[idx]:
            return False, "ERROR", 0, f"chapter {idx + 1} tab={tab!r} expected {EXPECTED_TABS[idx]!r}"
        head = ch.get("heading", "")
        body = ch.get("body", "")
        if not isinstance(head, str) or display_len(head) < 4:
            return False, "ERROR", 0, f"chapter {idx + 1} missing/short heading"
        if not isinstance(body, str):
            return False, "ERROR", 0, f"chapter {idx + 1} body is not string"
        for tok in FORBIDDEN_TOKENS:
            if tok in body or tok in head or tok in sub:
                return False, "ERROR", 0, f"contains placeholder '{tok}'"
        for para in body.split("\n"):
            np = para.strip()
            if len(np) >= 25:
                if np in seen_paras:
                    return False, "ERROR", 0, f"duplicate paragraph in ch{idx + 1}: {np[:24]}..."
                seen_paras.add(np)
        clen = display_len(head) + display_len(body)
        chap_lens.append(clen)
        total += clen
        if clen < min_chap:
            return False, "SHORT", total, f"chapter {idx + 1} ({tab}) too short: {clen} < {min_chap} chars (lens={chap_lens})"

    if total < min_total:
        return False, "SHORT", total, f"total display chars {total} < {min_total} (lens={chap_lens})"
    return True, "OK", total, f"chars={total} lens={chap_lens}"


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--export-catalog", action="store_true")
    ap.add_argument("--start", type=int, default=1)
    ap.add_argument("--end", type=int, default=116)
    ap.add_argument("--min-total", type=int, default=9000)
    ap.add_argument("--min-chap", type=int, default=1400)
    ap.add_argument("--json", action="store_true")
    args = ap.parse_args()

    cat = export_catalog() if args.export_catalog else load_catalog()
    by_id = {t["id"]: t for t in cat["titles"]}

    import lupa.lua54 as lupa  # noqa: E402
    rt = lupa.LuaRuntime(unpack_returned_tuples=True)

    results = []
    failed = []
    for bid in range(args.start, args.end + 1):
        ok, status, total, msg = validate_one(bid, rt, lupa, min_total=args.min_total, min_chap=args.min_chap)
        name = by_id.get(bid, {}).get("name", f"id={bid}")
        results.append({"id": bid, "name": name, "ok": ok, "status": status, "chars": total, "msg": msg})
        if not ok:
            failed.append(bid)
        if not args.json:
            print(f"[{status:7s}] b{bid:03d} 《{name}》: {msg}")

    if args.json:
        out_str = json.dumps({"total": len(results), "passed": len(results) - len(failed), "failed_ids": failed, "results": results}, ensure_ascii=False)
        sys.stdout.buffer.write(out_str.encode("utf-8") + b"\n")
        sys.stdout.buffer.flush()
    else:
        print(f"Summary: {len(results) - len(failed)}/{len(results)} PASS, failed={failed}")
    sys.exit(0 if not failed else 1)


if __name__ == "__main__":
    main()
