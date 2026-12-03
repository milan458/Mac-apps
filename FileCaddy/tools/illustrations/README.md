# Tool illustrations

The pictures on the Tools screen are drawn in code so they stay consistent.

- `illustrations.py`: the drawing language (photos, videos, documents, chips, arrows) and one function per tool.
- `render.py`: writes `assets.html` with a light and a dark version of each picture.
- `shoot.js`: screenshots each one at 2x with Playwright.

To add or change one: edit `illustrations.py`, then from this folder run

    python3 render.py && node shoot.js "$PWD/assets.html" "$PWD/asset_ids.json" "$PWD/png"

and copy `png/<id>.png` and `png/<id>-dark.png` into
`Sources/FitApp/Resources/Illustrations.xcassets/tool-<id>.imageset/` (see an existing Contents.json).

## Real photos

Every tool picture uses real photos from Unsplash (photos, video stills, album art, photos on PDF pages, ID photos, thumbnails) (free for commercial use, no
attribution required: https://unsplash.com/license). They live in `photos/` named by their Unsplash id
(`https://images.unsplash.com/photo-<id>`), and `photos.json` says which tool uses which, in drawing
order. Tools in `docPhotos` also get a photo at the top of each PDF page. A tool not listed keeps the drawn
landscape.

- Change a tool's photo: download it into `photos/` (`?w=640&q=78&fm=jpg`), list its id in `photos.json`.
- Remove Background also needs a cut-out of its photo: `python3 make_cutout.py <id>` (works for a subject
  on a flat, single-colour backdrop) writes `photos/<id>-cutout.png`.
- The website uses WebP copies: save `png/<id>.png` and `png/<id>-dark.png` as
  `site/src/assets/tools/<id>.webp` / `<id>-dark.webp` (Pillow, quality 80).
