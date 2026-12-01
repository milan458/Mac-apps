# Tool illustrations

The pictures on the Tools screen are drawn in code so they stay consistent.

- `illustrations.py`: the drawing language (photos, videos, documents, chips, arrows) and one function per tool.
- `render.py`: writes `assets.html` with a light and a dark version of each picture.
- `shoot.js`: screenshots each one at 2x with Playwright.

To add or change one: edit `illustrations.py`, then from this folder run

    python3 render.py && node shoot.js "$PWD/assets.html" "$PWD/asset_ids.json" "$PWD/png"

and copy `png/<id>.png` and `png/<id>-dark.png` into
`Sources/FitApp/Resources/Illustrations.xcassets/tool-<id>.imageset/` (see an existing Contents.json).
