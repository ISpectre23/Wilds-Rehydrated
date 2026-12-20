"""Build a source preview or a production ZIP with Lua 5.4 bytecode."""
import argparse
import getpass
import hashlib
import os
from pathlib import Path
import re
import shutil
import struct
import subprocess
from tempfile import TemporaryDirectory
from zipfile import ZIP_DEFLATED, ZipFile


ROOT = Path(__file__).resolve().parents[1]
AUTORUN = Path("reframework/autorun")
LICENSE_ENTRY = AUTORUN / "WildsRehydrated/LICENSE.txt"
LUA_HEADER = b"\x1bLua\x54\x00\x19\x93\r\n\x1a\n\x04\x08\x08" + struct.pack("<qd", 0x5678, 370.5)
PATH_MARKERS = re.compile(r"(?<![a-z])[a-z]:/|/users/|/home/")


def compiler(command):
    local = ROOT / ".local/lua54" / ("luac.exe" if os.name == "nt" else "luac")
    requested = command or os.environ.get("LUAC") or (str(local) if local.is_file() else "luac")
    executable = shutil.which(requested)
    if executable is None:
        raise ValueError("Lua 5.4 luac is required. Set LUAC, use --luac, or put luac on PATH.")
    executable = str(Path(executable).resolve())
    version = run_luac(executable, ["-v"], ROOT).strip()
    if not re.match(r"Lua 5\.4(?=\.|\s|$)", version):
        raise ValueError("luac -v must report Lua 5.4.x.")
    return executable, version


def run_luac(executable, args, cwd):
    result = subprocess.run([executable, *args], cwd=cwd, capture_output=True,
                            encoding="utf-8", errors="replace")
    if result.returncode:
        raise ValueError(f"luac {' '.join(args)} failed: {(result.stderr or result.stdout).strip()}")
    return result.stdout or result.stderr


def normalize_path(value):
    return value.replace("\\", "/").casefold()


def check_path_leaks(data, relative, private_values):
    # Decode valid UTF-8 for case folding while retaining the other byte values.
    contents = normalize_path(data.decode("utf-8", errors="surrogateescape"))
    if PATH_MARKERS.search(contents):
        raise ValueError(f"{relative}: compiled Lua contains an absolute path.")
    for label, value in private_values.items():
        if value and value in contents:
            raise ValueError(f"{relative}: compiled Lua contains the build {label}.")


def chunk_source(data):
    # Lua 5.4 stores the source string length plus one in big-endian groups of seven bits.
    start = len(LUA_HEADER) + 1  # Skip the main function's upvalue count.
    size = 0
    for end in range(start, min(start + 10, len(data))):
        byte = data[end]
        size = (size << 7) | (byte & 0x7f)
        if byte & 0x80:
            return data[end + 1:end + size] if size else b""
    return b""


def compile_scripts(stage, names, executable):
    private_values = {label: normalize_path(value) for label, value in {
        "home directory": str(Path.home()), "username": getpass.getuser(),
        "repository path": str(ROOT),
    }.items()}
    autorun = stage / AUTORUN
    for name in names:
        if name.suffix != ".lua":
            continue
        relative = name.relative_to(AUTORUN).as_posix()
        run_luac(executable, ["-o", relative, relative], autorun)
        data = (stage / name).read_bytes()
        if not data.startswith(LUA_HEADER):
            raise ValueError(f"{relative}: expected Lua 5.4 bytecode with 4-byte instructions, "
                             "64-bit integers, and little-endian doubles.")
        check_path_leaks(data, relative, private_values)
        if chunk_source(data) != ("@" + relative).encode("utf-8"):
            raise ValueError(f"{relative}: compiled Lua must retain its relative source name.")
        run_luac(executable, ["-p", relative], autorun)


def build_archive(root, names, target, preview_metadata, executable):
    target.parent.mkdir(parents=True, exist_ok=True)
    with TemporaryDirectory(prefix=".package-", dir=target.parent) as temp:
        stage = Path(temp)
        for name in names:
            staged = stage / name
            staged.parent.mkdir(parents=True, exist_ok=True)
            if preview_metadata is not None and name == Path("modinfo.ini"):
                staged.write_bytes(preview_metadata.encode("utf-8"))
            else:
                source = root / ("LICENSE" if name == LICENSE_ENTRY else name)
                shutil.copy2(source, staged)
        if executable:
            compile_scripts(stage, names, executable)

        pending = stage / target.name
        with ZipFile(pending, "w", ZIP_DEFLATED) as archive:
            for name in names:
                archive.write(stage / name, name.as_posix())
        with ZipFile(pending) as archive:
            if archive.testzip() is not None or archive.namelist() != [name.as_posix() for name in names]:
                raise ValueError("ZIP file list or CRC verification failed.")
            for name in names:
                if archive.read(name.as_posix()) != (stage / name).read_bytes():
                    raise ValueError(f"{name.as_posix()}: ZIP contents differ from the staged file.")
        pending.replace(target)


def main():
    root = ROOT
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--preview", action="store_true", help="Package Lua source under dist/previews/<base version> with preview metadata.")
    parser.add_argument("--luac", help="Path to a Lua 5.4 compiler for production ZIPs.")
    args = parser.parse_args()

    entrypoint = root / AUTORUN / "WildsRehydrated.lua"
    version = re.search(r'local VERSION = "([\w.-]+)"', entrypoint.read_text(encoding="utf-8")).group(1)
    modinfo = root / "modinfo.ini"
    metadata_text = modinfo.read_bytes().decode("utf-8")
    metadata = dict(line.split("=", 1) for line in metadata_text.splitlines() if "=" in line)
    # Keep preview metadata changes inside the ZIP; leave the source metadata untouched.
    if args.preview:
        assert "-preview." in version, "Preview package requires a preview script version"
        metadata_text = re.sub(r"(?m)^Version=[^\r\n]+(?=\r?$)", "Version=" + version, metadata_text, count=1)
        metadata_text = re.sub(r"(?m)^Name=Wilds Rehydrated(?=\r?$)", "Name=Wilds Rehydrated - Preview", metadata_text, count=1)
    else:
        assert metadata.get("Version") == version, "modinfo.ini version must match the script"
    assert metadata.get("Name") == "Wilds Rehydrated"
    assert metadata.get("Screenshot") == "thumbnail.png", "modinfo.ini must set Screenshot=thumbnail.png"

    # Files shared by release and preview packages.
    files = [modinfo, root / LICENSE_ENTRY, root / "thumbnail.png", entrypoint,
             root / "reframework/autorun/WildsRehydrated/custom_luts.lua",
             root / "reframework/autorun/WildsRehydrated/hooks.lua",
             root / "reframework/autorun/WildsRehydrated/interval.lua",
             root / "reframework/autorun/WildsRehydrated/lut.lua",
             root / "reframework/autorun/WildsRehydrated/lut_catalog.lua",
             root / "reframework/autorun/WildsRehydrated/managed.lua",
             root / "reframework/autorun/WildsRehydrated/exposure.lua",
             root / "reframework/autorun/WildsRehydrated/display.lua",
             root / "reframework/autorun/WildsRehydrated/shadows.lua",
             root / "reframework/autorun/WildsRehydrated/render_properties.lua",
             root / "reframework/autorun/WildsRehydrated/visibility.lua",
             root / "reframework/autorun/WildsRehydrated/materials.lua",
             root / "reframework/autorun/WildsRehydrated/menu.lua",
             root / "reframework/autorun/WildsRehydrated/persistence.lua",
             root / "reframework/autorun/WildsRehydrated/preset_files.lua",
             root / "reframework/autorun/WildsRehydrated/scene_protection.lua",
             root / "reframework/autorun/WildsRehydrated/settings.lua",
             root / "natives/STM/wilds_rehydrated/custom_lut/README.txt",
             root / "reframework/fonts/WildsRehydrated/WildsRehydratedTitle.ttf",
             root / "reframework/fonts/WildsRehydrated/OFL.txt"]

    missing_modules = sorted(path.relative_to(root).as_posix()
        for path in (root / "reframework/autorun/WildsRehydrated").glob("*.lua")
        if path.is_file() and path not in files)
    if missing_modules:
        parser.error("Lua modules missing from package list: " + ", ".join(missing_modules))

    # Archive creation and verification ------------------------------------------
    target = root / "dist"
    if args.preview:
        target = target / "previews" / version.split("-preview", 1)[0]
    target /= f"WildsRehydrated-v{version}.zip"
    try:
        executable = None
        if not args.preview:
            executable, version_info = compiler(args.luac)
            print(version_info)
        build_archive(root, [path.relative_to(root) for path in files], target,
                      metadata_text if args.preview else None, executable)
    except (OSError, ValueError) as err:
        parser.error(str(err))
    print(target)
    if args.preview:
        print("PASS: preview keeps Lua source; metadata only changes Name/Version")
    else:
        print("PASS: Lua 5.4 bytecode loads and all ZIP entries match the verified staging tree")
    print("SHA256: " + hashlib.sha256(target.read_bytes()).hexdigest())


if __name__ == "__main__":
    main()
