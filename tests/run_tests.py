"""Run the Wilds Rehydrated Lua host tests with an existing Lupa installation."""
import argparse
import runpy
from pathlib import Path
import sys


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--deps", type=Path)
    parser.add_argument("--fixture", type=Path, action="append", required=True, help="Wilds TEX export (repeatable)")
    args = parser.parse_args()
    if args.deps:
        sys.path.insert(0, str(args.deps))
    from lupa.lua54 import LuaRuntime

    root = Path(__file__).resolve().parents[1]
    runpy.run_path(str(root / "tests/test_package_mod.py"), run_name="__main__")
    runpy.run_path(str(root / "tests/test_comparison_viewer.py"), run_name="__main__")
    lua = LuaRuntime(encoding=None)
    location = (root / "reframework" / "autorun").as_posix().encode()
    lua.globals().package.path = location + b"/?.lua;" + lua.globals().package.path
    lua.globals()[b"AUTORUN"] = (root / "reframework" / "autorun" / "WildsRehydrated.lua").read_bytes()
    with args.fixture[0].open("rb") as stream:
        lua.globals()[b"TEX_HEADER"] = stream.read(108)
        lua.globals()[b"TEX_LENGTH"] = stream.seek(0, 2)
    validate_file = lua.eval(b"""function(path)
        local open = io.open
        io.open = function(_, mode) return open(path, mode) end
        local ok, valid, err = pcall(require("WildsRehydrated/custom_luts").check, {path = "fixture.tex"})
        io.open = open
        assert(ok and valid, err or valid)
    end""")
    for fixture in args.fixture:
        validate_file(str(fixture.resolve()).encode())
        print(f"PASS custom.check: {fixture.name}", flush=True)
    for source in (root / "reframework").rglob("*.lua"):
        lua.compile(source.read_text(encoding="utf-8-sig").encode())
    for source in sorted((root / "tests").glob("test_*.lua")):
        # Each suite owns its simulated bindings and advances time explicitly.
        host = LuaRuntime(encoding=None)
        for key in (b"AUTORUN", b"TEX_HEADER", b"TEX_LENGTH"):
            host.globals()[key] = lua.globals()[key]
        host.globals().package.path = lua.globals().package.path
        host.execute(b"os.clock = function() return 1 end")
        host.execute(source.read_bytes(), name=source.name.encode())


if __name__ == "__main__":
    main()
