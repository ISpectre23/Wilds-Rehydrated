"""Check packager contents and rejection of invalid ZIPs."""
from hashlib import sha256
from pathlib import Path
import runpy
import subprocess
import sys
import tempfile
from unittest.mock import patch
from zipfile import ZipFile

ROOT = Path(__file__).resolve().parents[1]
SOURCE = (ROOT / "tools/package_mod.py").read_text(encoding="utf-8")
MODULE = "reframework/autorun/WildsRehydrated/preset_files.lua"


def rejected(source, modules, mode, missing):
    with tempfile.TemporaryDirectory(prefix="wilds-package-test-") as directory:
        root = Path(directory)
        (root / "tools").mkdir()
        (root / "tools/package_mod.py").write_text(source, encoding="utf-8")
        version = "6.0.0-preview.6" if mode == "--preview" else "6.0.0"
        (root / "reframework/autorun/WildsRehydrated").mkdir(parents=True)
        (root / "reframework/autorun/WildsRehydrated.lua").write_text(
            f'local VERSION = "{version}"\n', encoding="utf-8")
        (root / "modinfo.ini").write_text(
            f"Name=Wilds Rehydrated\nVersion={version}\nScreenshot=thumbnail.png\n", encoding="utf-8")
        for name in modules:
            (root / name).write_text("return {}\n", encoding="utf-8")
        folder = "previews/6.0.0" if mode == "--preview" else ""
        archive = root / "dist" / folder / f"WildsRehydrated-v{version}.zip"
        archive.parent.mkdir(parents=True)
        original = b"existing archive must survive a failed contents check"
        archive.write_bytes(original)
        result = subprocess.run([sys.executable, str(root / "tools/package_mod.py"),
            *([mode] if mode else [])], capture_output=True, text=True, encoding="utf-8")
        assert result.returncode == 2, result.stderr
        assert "Lua modules missing from package list:" in result.stderr, result.stderr
        for name in missing:
            assert name in result.stderr, (name, result.stderr)
        assert archive.read_bytes() == original, "A missing module must not overwrite the existing ZIP"
        assert list((root / "dist").rglob("*.zip")) == [archive], "No other ZIP should be created"


def check_failed_verification():
    build = runpy.run_path(str(ROOT / "tools/package_mod.py"))["build_archive"]
    name = Path(MODULE)
    checks = (
        (dict(testzip=lambda _: name.as_posix()), "CRC verification failed"),
        (dict(namelist=lambda _: []), "CRC verification failed"),
        (dict(read=lambda *_: b"changed"), "ZIP contents differ"),
    )
    with tempfile.TemporaryDirectory(prefix="wilds-verification-test-") as directory:
        root = Path(directory)
        (root / name).parent.mkdir(parents=True)
        (root / name).write_bytes(b"return {}\n")
        target = root / "dist/release.zip"
        target.parent.mkdir()
        target.write_bytes(b"existing")
        for methods, message in checks:
            with patch.multiple(ZipFile, **methods):
                try:
                    build(root, [name], target, None)
                except ValueError as error:
                    assert message in str(error), error
                else:
                    raise AssertionError(f"An invalid ZIP passed verification: {message}")
            assert target.read_bytes() == b"existing"
            assert list(target.parent.iterdir()) == [target]
    print("PASS package contents: failed ZIP verification preserves the previous ZIP")


def check_archive_contents(source=SOURCE):
    autorun = Path("reframework/autorun")
    entrypoint = autorun / "WildsRehydrated.lua"
    luts = Path("natives/STM/wilds_rehydrated")
    fonts = Path("reframework/fonts/WildsRehydrated")
    license_entry = autorun / "WildsRehydrated/LICENSE.txt"
    license_bytes = (ROOT / "LICENSE").read_bytes()
    thumbnail = (ROOT / "thumbnail.png").read_bytes()
    assert b"Screenshot=thumbnail.png" in (ROOT / "modinfo.ini").read_bytes().splitlines()
    font_hashes = {
        "WildsRehydratedTitle.ttf": "979c11c2c0a3f55093049d6c1929fa16731b93fa8d3549e14fa95531b12d80ec",
        "OFL.txt": "c1408138e7680ce7c22503752f31c3690d3b021694b0d1304b457b0cfec06643",
    }
    for name, digest in font_hashes.items():
        assert sha256((ROOT / fonts / name).read_bytes()).hexdigest() == digest
    expected = {
        Path("modinfo.ini"), license_entry, Path("thumbnail.png"), entrypoint,
        autorun / "WildsRehydrated/exposure.lua", autorun / "WildsRehydrated/display.lua",
        autorun / "WildsRehydrated/render_properties.lua", autorun / "WildsRehydrated/shadows.lua",
        autorun / "WildsRehydrated/visibility.lua", autorun / "WildsRehydrated/materials.lua",
        fonts / "WildsRehydratedTitle.ttf", fonts / "OFL.txt", luts / "custom_lut/README.txt",
        *(path.relative_to(ROOT) for path in (ROOT / autorun / "WildsRehydrated").glob("*.lua")),
    }
    for old in ("image.lua", "atmosphere.lua"):
        assert autorun / "WildsRehydrated" / old not in expected
    excluded = {Path("README.md"), Path("CHANGELOG.md"), Path("tools/comparison_viewer/viewer.js"),
                *(path.relative_to(ROOT) for path in (ROOT / "docs").rglob("*") if path.is_file())}

    with tempfile.TemporaryDirectory(prefix="wilds-distribution-test-") as directory:
        root = Path(directory)
        tool = root / "tools/package_mod.py"
        tool.parent.mkdir()
        tool.write_text(source, encoding="utf-8")
        for name in (expected - {license_entry}) | excluded:
            path = root / name
            path.parent.mkdir(parents=True, exist_ok=True)
            path.write_bytes(b"return {}" if name.suffix == ".lua" else b"fixture")
        (root / "LICENSE").write_bytes(license_bytes)
        (root / "thumbnail.png").write_bytes(thumbnail)
        package = runpy.run_path(str(tool))["main"]
        metadata = b"Name=Wilds Rehydrated\r\nVersion=6.0.0\r\nDescription=Keep this.\r\nScreenshot=thumbnail.png\r\n"
        (root / "modinfo.ini").write_bytes(metadata)
        for preview in (False, True):
            version = "6.0.0-preview.6" if preview else "6.0.0"
            lua_source = f'local VERSION = "{version}"\n'.encode("utf-8")
            (root / entrypoint).write_bytes(lua_source)
            argv = [str(tool), "--preview"] if preview else [str(tool)]
            with patch.object(sys, "argv", argv):
                config = root / "modinfo.ini"
                config.write_bytes(metadata.replace(b"thumbnail.png", b"missing.png"))
                try:
                    package()
                except AssertionError as error:
                    assert str(error) == "modinfo.ini must set Screenshot=thumbnail.png"
                else:
                    raise AssertionError("Invalid Fluffy screenshot reference was accepted")
                config.write_bytes(metadata)
                if not preview:
                    config.write_bytes(metadata.replace(b"6.0.0", b"6.0.1"))
                    try:
                        package()
                    except AssertionError as error:
                        assert str(error) == "modinfo.ini version must match the script"
                    else:
                        raise AssertionError("Mismatched release versions were accepted")
                    assert not list(root.rglob("*.zip"))
                    config.write_bytes(metadata)
                    print("PASS package release: mismatched versions are rejected")
                package()
            folder = root / "dist"
            if preview:
                folder = folder / "previews" / "6.0.0"
            with ZipFile(folder / f"WildsRehydrated-v{version}.zip") as archive:
                names = archive.namelist()
                assert not any("tools" in name.lower().split("/") for name in names), names
                assert len(names) == len(expected) and set(names) == {n.as_posix() for n in expected}, (
                    "Unexpected ZIP entries or missing required files", names)
                for name in expected:
                    payload = archive.read(name.as_posix())
                    if name == license_entry:
                        assert payload == license_bytes, "Packaged license must match the repository LICENSE byte for byte"
                    elif name == Path("modinfo.ini") and preview:
                        assert payload == metadata.replace(b"Name=Wilds Rehydrated", b"Name=Wilds Rehydrated - Preview").replace(
                            b"Version=6.0.0", b"Version=6.0.0-preview.6")
                    else:
                        assert payload == (root / name).read_bytes()
            assert (root / entrypoint).read_bytes() == lua_source
            assert (root / "modinfo.ini").read_bytes() == metadata
    print("PASS package contents: release and preview contain the same exact distribution files")


def check_removed_nexus_option(source=SOURCE):
    with tempfile.TemporaryDirectory(prefix="wilds-removed-option-test-") as directory:
        root = Path(directory)
        (root / "tools").mkdir()
        tool = root / "tools/package_mod.py"
        tool.write_text(source, encoding="utf-8")
        result = subprocess.run([sys.executable, str(tool), "--nexus"],
                                capture_output=True, text=True, encoding="utf-8")
        assert result.returncode == 2, result.stderr
        assert "unrecognized arguments: --nexus" in result.stderr, result.stderr
        assert not list(root.rglob("*.zip"))
    print("PASS package arguments: --nexus is rejected before creating a ZIP")


def main():
    entry = next(line for line in SOURCE.splitlines(keepends=True) if f'root / "{MODULE}"' in line)
    assert SOURCE.count(entry) == 1
    mutated = SOURCE.replace(entry, "")
    for mode in ("", "--preview"):
        rejected(mutated, [MODULE], mode, [MODULE])
    print("PASS package contents: omitted listed module is named before writing release or preview ZIPs")
    additions = ["reframework/autorun/WildsRehydrated/unlisted_one.lua",
        "reframework/autorun/WildsRehydrated/unlisted_two.lua"]
    rejected(SOURCE, additions, "--preview", additions)
    print("PASS package contents: newly added Lua modules must be included and all missing paths are reported")
    check_failed_verification()
    check_archive_contents()
    check_removed_nexus_option()
    print("6 package tests passed")


if __name__ == "__main__":
    main()
