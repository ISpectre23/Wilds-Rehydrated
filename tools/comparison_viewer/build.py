"""Build a portable, offline image comparison page from a JSON catalog."""

import argparse
import json
from pathlib import Path
import re


HERE = Path(__file__).resolve().parent


def require(condition, where, reason):
    if not condition:
        raise ValueError(f"{where} {reason}")


def field(obj, name, kind, where):
    key = f"{where}.{name}"
    require(type(obj) is dict, where, "must be an object")
    require(name in obj, key, "is required")
    value = obj[name]
    require(type(value) is kind and value, key, f"must be a nonempty {kind.__name__}")
    return value


def options(obj, where, strings=(), flags=()):
    for name in strings:
        if name in obj:
            require(type(obj[name]) is str, f"{where}.{name}", "must be a string")
    for name in flags:
        if name in obj:
            require(type(obj[name]) is bool, f"{where}.{name}", "must be a boolean")


def validate(doc, directory):
    base = directory.resolve()
    checked = set()

    def asset(name, where):
        require(isinstance(name, str) and not re.search(r'[:?#\\%<>\x00-\x1f]', name)
                and all(part not in ("", ".", "..") for part in name.split("/")),
                where, "must be a local path relative to the output directory")
        if name not in checked:
            path = base / name
            require(path.resolve().is_relative_to(base), where, "points outside the output directory")
            require(path.is_file(), where, f"references missing file {name}")
            checked.add(name)

    require(field(doc, "version", int, "catalog") == 1, "catalog.version", "must be 1")
    size = field(doc, "size", list, "catalog")
    require(len(size) == 2 and all(type(n) is int and n > 0 for n in size),
            "catalog.size", "must contain two positive integers")
    options(doc, "catalog", ("title", "qualityLabel", "overlayLabel"))
    categories = field(doc, "categories", dict, "catalog")
    require(all(k and isinstance(v, str) and v for k, v in categories.items()),
            "catalog.categories", "must map category codes to names")

    def source(src, where, clip):
        prefix = field(src, "prefix", str, where)
        count = field(src, "frames", int, where)
        require(count > 0, where + ".frames", "must be positive")
        rect = field(src, "rect", list, where)
        require(len(rect) == 4 and all(type(n) is int for n in rect)
                and all(0 <= rect[i] < rect[i] + rect[i+2] <= size[i] for i in (0, 1)),
                where + ".rect", "must fit inside the full frame")
        options(src, where, flags=("mean",))
        if src.get("mean"):
            require(not clip, where, "cannot request a mean for a clip")
            asset(prefix + "avg.png", where)
        for i in range(count):
            asset(f"{prefix}{i:03}.png", where)
        if "overlay" in src:
            overlay = field(src, "overlay", dict, where)
            options(overlay, where + ".overlay", ("badge", "summary", "detail"), ("warning",))
            if "path" in overlay:
                asset(overlay["path"], where + ".overlay.path")

    ids = set()
    groups = {}
    for i, scene in enumerate(field(doc, "scenes", list, "catalog")):
        where = f"scenes[{i}]"
        cat, name, quality = (field(scene, k, str, where) for k in ("cat", "id", "quality"))
        field(scene, "name", str, where)
        require(cat in categories, where + ".cat", "has an unknown category")
        require(groups.setdefault(name, cat) == cat and (name, quality) not in ids,
                where + ".id", "must be unique per quality and belong to one category")
        ids.add((name, quality))
        options(scene, where, ("group", "note", "question", "default", "clipDefault"))
        if "context" in scene:
            asset(scene["context"], where + ".context")
        if "focus" in scene:
            xy = field(scene, "focus", list, where)
            require(len(xy) == 2 and all(type(n) in (float, int) and 0 <= n < limit
                                         for n, limit in zip(xy, size)),
                    where + ".focus", "must be a point inside the frame")
        variants = {}
        for j, variant in enumerate(field(scene, "variants", list, where)):
            loc = f"{where}.variants[{j}]"
            num = field(variant, "num", str, loc)
            require(num not in variants, loc + ".num", "duplicates another variant")
            field(variant, "label", str, loc)
            options(variant, loc, ("desc", "group", "warning", "reference"))
            variants[num] = variant
            source(field(variant, "photo", dict, loc), loc + ".photo", False)
            if "clip" in variant:
                source(variant["clip"], loc + ".clip", True)
        for variant in variants.values():
            if "reference" in variant:
                require(variant["reference"] in variants, where, "contains an unknown reference")
        for key in ("default", "clipDefault"):
            if key in scene:
                target = variants.get(scene[key])
                require(target and (key == "default" or "clip" in target),
                        where + "." + key, "is unavailable")
        guides = scene.get("comparisons", [])
        require(type(guides) is list, where + ".comparisons", "must be an array")
        seen = {"all"}
        for j, guide in enumerate(guides):
            loc = f"{where}.comparisons[{j}]"
            key = field(guide, "id", str, loc)
            require(key not in seen, loc + ".id", "duplicates a guide or uses the reserved id 'all'")
            seen.add(key)
            field(guide, "label", str, loc)
            options(guide, loc, ("hint", "anchor"), ("details",))
            items = field(guide, "items", list, loc)
            require(all(isinstance(x, str) and x in variants for x in items)
                    and len(items) == len(set(items)), loc + ".items", "must list unique variant IDs")
            require(field(guide, "start", str, loc) in items, loc + ".start", "must occur in items")
            if "anchor" in guide:
                require(guide["anchor"] in variants, loc + ".anchor", "is unavailable")
    return checked


def build(catalog, output):
    doc = json.loads(catalog.read_text(encoding="utf-8-sig"))
    assets = validate(doc, output.parent)
    require(output.resolve() != catalog.resolve() and
            output.name not in assets, "Output", "must not overwrite an input")
    html = (HERE / "template.html").read_text(encoding="utf-8")
    code = (HERE / "viewer.js").read_text(encoding="utf-8")
    # JSON lives in a script element. A literal closing tag ends it even inside a string.
    data = json.dumps(doc, ensure_ascii=False, allow_nan=False, separators=(",", ":")).replace("<", r"\u003c")
    html = html.replace("__CODE__", code).replace("__CATALOG__", data)
    output.write_text(html, encoding="utf-8", newline="\n")
    return len(doc["scenes"]), len(assets)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("catalog", type=Path)
    parser.add_argument("output", type=Path)
    args = parser.parse_args()
    try:
        scenes, assets = build(args.catalog, args.output)
    except (OSError, ValueError) as error:
        parser.error(str(error))
    print(f"Built {args.output} with {scenes} scenes and {assets} image files.")


if __name__ == "__main__":
    main()
