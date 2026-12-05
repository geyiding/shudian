#!/usr/bin/env python3
"""Run Lua 5.4 scripts via lupa with a lua-cjson compatible package.preload['cjson']."""
import json
import os
import sys
import lupa.lua54 as lupa

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))


def lua_to_py(val):
    if val is None or isinstance(val, (bool, int, float, str)):
        return val
    if lupa.lua_type(val) == "table":
        keys = list(val.keys())
        if not keys:
            return {}
        n = len(keys)
        if all(isinstance(k, int) and 1 <= k <= n for k in keys) and set(keys) == set(range(1, n + 1)):
            return [lua_to_py(val[i]) for i in range(1, n + 1)]
        return {str(k): lua_to_py(v) for k, v in val.items()}
    return str(val)


def py_to_lua(val, rt):
    if val is None:
        return None
    if isinstance(val, bool):
        return val
    if isinstance(val, int):
        return val
    if isinstance(val, float):
        if val.is_integer() and -2**62 < val < 2**62:
            return int(val)
        return val
    if isinstance(val, str):
        return val
    if isinstance(val, list):
        return rt.table_from([py_to_lua(x, rt) for x in val])
    if isinstance(val, dict):
        return rt.table_from({k: py_to_lua(v, rt) for k, v in val.items()})
    return str(val)


def main():
    if len(sys.argv) < 2:
        print("Usage: run_lua.py <script.lua> [args...]", file=sys.stderr)
        sys.exit(2)
    os.chdir(ROOT)
    script = sys.argv[1]
    rt = lupa.LuaRuntime(unpack_returned_tuples=True)

    def cjson_encode(tbl):
        return json.dumps(lua_to_py(tbl), ensure_ascii=False, separators=(",", ":"))

    def cjson_decode(s):
        if not isinstance(s, str):
            raise ValueError("cjson.decode expects string")
        obj = json.loads(s)
        return py_to_lua(obj, rt)

    g = rt.globals()
    g.__py_cjson_encode = cjson_encode
    g.__py_cjson_decode = cjson_decode
    rt.execute("""
        local enc = __py_cjson_encode
        local dec = __py_cjson_decode
        __py_cjson_encode = nil
        __py_cjson_decode = nil
        package.preload["cjson"] = function()
            return {
                encode = function(v) return enc(v) end,
                decode = function(s) return dec(s) end,
            }
        end
    """)

    if len(sys.argv) > 2:
        arg_tbl = rt.table_from(sys.argv[2:])
        arg_tbl[0] = script
        g.arg = arg_tbl
    else:
        g.arg = rt.table_from({0: script})

    g.dofile(script)


if __name__ == "__main__":
    main()
