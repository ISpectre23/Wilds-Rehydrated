"""Build the mod ZIP and verify its contents against the source."""
import argparse
import hashlib
from pathlib import Path
from zipfile import ZIP_DEFLATED, ZipFile


ROOT = Path(__file__).resolve().parents[1]
AUTORUN = ROOT / "reframework" / "autorun"
# Mod managers extract the ZIP root next to the game, so the license stays in the mod's own folder.
LICENSE_ENTRY = "reframework/autorun/WildsRehydrated/LICENSE.txt"


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("target", type=Path)
    args = parser.parse_args()
    files = [ROOT / "modinfo.ini", AUTORUN / "WildsRehydrated.lua"]
    files.extend(sorted((AUTORUN / "WildsRehydrated").glob("*.lua")))
    files.append(ROOT / "natives/STM/wilds_rehydrated/custom_lut/README.txt")
    fonts = ROOT / "reframework/fonts/WildsRehydrated"
    files.extend([fonts / "WildsRehydratedTitle.ttf", fonts / "OFL.txt"])
    contents = {path.relative_to(ROOT).as_posix(): path.read_bytes() for path in files}
    contents[LICENSE_ENTRY] = (ROOT / "LICENSE").read_bytes()
    with ZipFile(args.target, "w", ZIP_DEFLATED) as archive:
        for name, data in contents.items():
            archive.writestr(name, data)
    with ZipFile(args.target) as archive:
        if archive.testzip() or archive.namelist() != list(contents):
            raise RuntimeError("The package entries do not match the source inventory.")
        for name, data in contents.items():
            if archive.read(name) != data:
                raise RuntimeError(f"Unexpected contents for {name}.")
    checksum = hashlib.sha256(args.target.read_bytes()).hexdigest()
    print(f"{args.target} | {len(contents)} entries verified | SHA-256 {checksum}")


if __name__ == "__main__":
    main()
