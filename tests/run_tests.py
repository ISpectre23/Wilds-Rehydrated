"""Run the Wilds Rehydrated Lua host tests with an existing Lupa installation."""
import argparse
from hashlib import sha256
import subprocess
import tempfile
from zipfile import ZipFile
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
    with tempfile.TemporaryDirectory() as folder:
        package = Path(folder) / "preview.zip"
        subprocess.run([sys.executable, str(root / "tools/package_mod.py"), str(package)], check=True)
        with ZipFile(package) as archive:
            expected = {
                "WildsRehydratedTitle.ttf": "979c11c2c0a3f55093049d6c1929fa16731b93fa8d3549e14fa95531b12d80ec",
                "OFL.txt": "c1408138e7680ce7c22503752f31c3690d3b021694b0d1304b457b0cfec06643",
            }
            for name in expected:
                path = "reframework/fonts/WildsRehydrated/" + name
                assert archive.read(path) == (root / path).read_bytes()
                assert sha256(archive.read(path)).hexdigest() == expected[name]
            assert "reframework/autorun/WildsRehydrated/preset_files.lua" in archive.namelist()
            assert archive.read("reframework/autorun/WildsRehydrated/LICENSE.txt") == (root / "LICENSE").read_bytes()
            assert not any(name.count("/") == 0 and "license" in name.lower() for name in archive.namelist())
        print("PASS title font, licenses and preset module packaged")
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
        lua.execute(source.read_bytes(), name=source.name.encode())


if __name__ == "__main__":
    main()
