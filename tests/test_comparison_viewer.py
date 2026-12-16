"""Exercise the standalone builder with a catalog stored outside the image directory."""

import json
from pathlib import Path
import subprocess
import sys
import tempfile


def test_catalog():
    builder = Path(__file__).resolve().parents[1] / "tools/comparison_viewer/build.py"
    with tempfile.TemporaryDirectory() as work:
        root = Path(work)
        path = root / "input.json"
        out = root / "album" / "compare.html"
        images = out.parent / "frames"
        images.mkdir(parents=True)
        for file in ("a_000", "a_avg", "a_001", "marked", "full"):
            (images / f"{file}.png").touch()
        src = dict(prefix="frames/a_", frames=1, rect=[0, 0, 2, 1])
        variant = dict(num="1", label="One", photo=dict(src, mean=True, overlay=dict(path="frames/marked.png")),
                       clip=dict(src, frames=2))
        scene = dict(id="sample", name="Sample", quality="Full", cat="X", context="frames/full.png",
                     variants=[variant])
        doc = dict(version=1, title="</script><em> & é", size=[2, 2], categories={"X": "Test"}, scenes=[scene])

        def run(reason=None):
            path.write_text(json.dumps(doc), encoding="utf-8")
            result = subprocess.run([sys.executable, str(builder), str(path), str(out)],
                                    text=True, capture_output=True, cwd=root)
            if reason:
                assert result.returncode and reason in result.stderr, result.stderr
                assert out.read_bytes() == original
            else:
                assert result.returncode == 0, result.stderr

        run()
        original = out.read_bytes()
        html = original.decode()
        data = html.split('<script id="data" type="application/json">')[1].split("</script>")[0]
        assert "<" not in data and r"\u003c" in data and json.loads(data) == doc
        assert "__CODE__" not in html and "function openList(" in html
        for missing in ("a_001", "a_000", "a_avg", "marked", "full"):
            file = images / f"{missing}.png"
            file.unlink()
            run(f"missing file frames/{missing}.png")
            file.touch()
        variant["photo"]["prefix"] = "../a_"
        run("local path")
        del variant["photo"]["prefix"]
        run("scenes[0].variants[0].photo.prefix is required")
        del scene["variants"]
        run("scenes[0].variants is required")


if __name__ == "__main__":
    test_catalog()
    print("PASS comparison viewer embeds a safe catalog and checks the files and fields before writing")
