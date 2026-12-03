"""Cut a subject out of a photo shot on a flat, single-colour backdrop (for the Remove Background picture).
Writes photos/<id>-cutout.png with the backdrop made transparent. Usage: python3 make_cutout.py <id>"""
import sys
from PIL import Image, ImageFilter

pid = sys.argv[1]
im = Image.open(f"photos/{pid}.jpg").convert("RGB")
w, h = im.size
px = im.load()

# Backdrop colour: the median of the border pixels.
border = [px[x, y] for x in range(w) for y in (0, 1, h - 2, h - 1)] + [px[x, y] for y in range(h) for x in (0, 1, w - 2, w - 1)]
bg = tuple(sorted(c[i] for c in border)[len(border) // 2] for i in range(3))

lo, hi = 38, 90  # colour distance: below lo is backdrop, above hi is subject, ramp between
alpha = Image.new("L", (w, h))
a = alpha.load()
for y in range(h):
    for x in range(w):
        r, g, b = px[x, y]
        d = ((r - bg[0]) ** 2 + (g - bg[1]) ** 2 + (b - bg[2]) ** 2) ** .5
        a[x, y] = 0 if d <= lo else 255 if d >= hi else int(255 * (d - lo) / (hi - lo))

# Smooth, soften the edge a touch, then keep only the largest solid shape (drops specks).
alpha = alpha.filter(ImageFilter.MedianFilter(5)).filter(ImageFilter.GaussianBlur(.6))
a = alpha.load()
seen, comps = bytearray(w * h), []
for y0 in range(h):
    for x0 in range(w):
        if a[x0, y0] > 40 and not seen[y0 * w + x0]:
            seen[y0 * w + x0], todo, pts = 1, [(x0, y0)], []
            while todo:
                cx, cy = todo.pop()
                pts.append((cx, cy))
                for nx, ny in ((cx + 1, cy), (cx - 1, cy), (cx, cy + 1), (cx, cy - 1)):
                    if 0 <= nx < w and 0 <= ny < h and not seen[ny * w + nx] and a[nx, ny] > 40:
                        seen[ny * w + nx] = 1
                        todo.append((nx, ny))
            comps.append(pts)
for pts in sorted(comps, key=len, reverse=True)[1:]:
    for x, y in pts:
        a[x, y] = 0
out = im.copy()
out.putalpha(alpha)
out.save(f"photos/{pid}-cutout.png", optimize=True)
print("cutout", pid, "backdrop", bg)
