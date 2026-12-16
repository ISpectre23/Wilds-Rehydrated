# Comparison viewer

Build an offline page for inspecting still images, means, clips and optional overlays. The builder needs Python 3.10 or later and the standard library. The page runs in a current desktop browser. It requires neither a server nor a network connection.

## Build and open

```sh
python tools/comparison_viewer/build.py album/catalog.json album/compare.html
```

Open the resulting HTML. Keep the image tree beside it. The catalog is embedded, so the JSON file is optional after building. Open JSON or drag a different catalog onto the page to try a new list. All paths, including those from a dropped catalog, resolve relative to the **HTML directory**. Use forward slashes and descendant paths. The builder checks that each file exists before writing. It leaves an existing page intact on validation failure. The browser checks image dimensions on display.

Start with these files in the HTML directory.

```text
frames/base_000.png
frames/detail_000.png
frames/detail_001.png
frames/detail_avg.png
frames/mark.png
```

```json
{
  "version": 1,
  "title": "Light study",
  "size": [1200, 800],
  "qualityLabel": "Resolution",
  "overlayLabel": "Highlights",
  "categories": {"A": "Lighting"},
  "scenes": [{
    "cat": "A", "id": "window", "name": "Window", "quality": "High",
    "question": "Which edges keep texture?",
    "focus": [600, 400], "default": "02", "context": "frames/base_000.png",
    "variants": [
      {"num": "01", "label": "Reference",
       "photo": {"prefix": "frames/base_", "frames": 1, "rect": [0, 0, 1200, 800]}},
      {"num": "02", "label": "Soft", "reference": "01",
       "photo": {"prefix": "frames/detail_", "frames": 2, "rect": [300, 200, 600, 400],
                 "mean": true, "overlay": {"path": "frames/mark.png", "summary": "Bright edges"}},
       "clip": {"prefix": "frames/detail_", "frames": 2, "rect": [300, 200, 600, 400]}}
    ],
    "comparisons": [{
      "id": "edge", "label": "Window edge", "anchor": "01",
      "items": ["02"], "start": "02", "hint": "Look along the window frame."
    }]
  }]
}
```

## Catalog

Required keys are **bold**. Strings used for names and IDs must be nonempty.

- **version** is the integer 1. **size** is the full image width and height in pixels, shared by every scene.
- **categories** maps short string codes to display names. **scenes** is an ordered, nonempty array. Optional strings `title`, `qualityLabel` and `overlayLabel` set the heading and captions.
- A scene has **cat** (a category code), **id** (a string), **name**, **quality** (a string) and **variants** (an ordered, nonempty array). Use the same ID for different quality levels within the same category. Each ID and quality pair must be unique. A URL fragment with a scene ID opens that scene.
- Optional scene strings include `group` for the scene selector, `note` for additional information, `question` above the guide buttons, `default` for the preferred still ID and `clipDefault` for the preferred clip ID. `focus` is a point [x, y] in full image coordinates. `context` is the path to a full reference image used to locate a crop. `comparisons` is an optional ordered array of guides.
- A variant has **num** (a unique string within the scene), **label** and **photo** (a source). Optional keys are `clip` (another source), `desc`, `group`, `warning` and `reference` (the ID for A, defaulting to the first available variant).
- A source has **prefix** (a relative filename prefix), **frames** (a positive integer) and **rect** [left, top, width, height] in full image pixels. Origin is top left. Files use zero-based, three-digit minimum numbering, for example `base_000.png`. Still mode shows frame zero. Set `mean` to true on a photo to provide a precomputed `base_avg.png` made from those frames. For playback, supply a clip source, which can reuse the same frames. Each image matches the crop dimensions.
- A source can carry one `overlay` object. All keys are optional. Supply at least one of `path` (a transparent image aligned to the source), `badge` (list text), `summary` (status), `detail` (hover text) or `warning` (boolean emphasis). The same overlay covers all frames of that source. Analysis and averaging happen upstream.
- A guide requires **id**, **label**, **items** (an ordered list of unique B IDs) and **start** (an ID in items). Reserve `all` for the complete list. Optional `hint` explains where to look, `anchor` fixes A for this guide, and `details` (boolean) shows variant descriptions in the list. Without an anchor the reference follows each B. Only candidates available in the active format appear. A guide disappears if its anchor is missing from that format.
- Provide both sides in each format you want to compare. Means take priority when available. Choose Still for the first individual frame. A manual reference lasts until Reset or a change of scene or guide.

## Inspect

Use the arrows for B and Space to switch between A and B. Hold the mouse button for a temporary comparison. Drag to pan and scroll to zoom. Use 0 for Fit, 1, 2 or 4 for pixel zoom, and D to center the detail. H toggles the overlay. K plays or pauses a clip. Comma and period step by frame. The shorter clip limits playback. Matching frame numbers do not guarantee simultaneous capture. See the help button for the full shortcut list.

The page includes the styles and markup from `template.html`, the interaction code from `viewer.js` and the embedded catalog. Copy this directory together to reuse it.
