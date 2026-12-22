"""Build a release or preview ZIP."""
import argparse
import hashlib
from pathlib import Path
import re
import shutil
from tempfile import TemporaryDirectory
from zipfile import ZIP_DEFLATED, ZipFile


ROOT = Path(__file__).resolve().parents[1]
AUTORUN = Path("reframework/autorun")
LICENSE_ENTRY = AUTORUN / "WildsRehydrated/LICENSE.txt"


def build_archive(root, names, target, preview_metadata):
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
    parser.add_argument("--preview", action="store_true", help="Write the ZIP under dist/previews/<base version> with preview metadata.")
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
        build_archive(root, [path.relative_to(root) for path in files], target,
                      metadata_text if args.preview else None)
    except (OSError, ValueError) as err:
        parser.error(str(err))
    print(target)
    if args.preview:
        print("PASS: ZIP entries match the source files; preview metadata only changes Name/Version")
    else:
        print("PASS: ZIP entries match the source files")
    print("SHA256: " + hashlib.sha256(target.read_bytes()).hexdigest())


if __name__ == "__main__":
    main()
