import sys, json, os
sys.path.insert(0, '.')
import illustrations as I
IDS = {"Compress Video": "compress-video", "Convert Video": "convert-video", "Trim Video & Audio": "trim", "Resize & Crop Video": "resize-crop-video",
       "Video to GIF": "video-to-gif", "Extract Audio": "extract-audio", "Convert Audio": "convert-audio", "Transcribe": "transcribe",
       "Compress Images": "compress-images", "Convert Images": "convert-images", "HEIC to JPG": "heic-to-jpg", "Resize Images": "resize-images",
       "Remove Background": "remove-background", "Extract Text (OCR)": "extract-text", "Remove Metadata": "remove-metadata",
       "Compress PDF": "compress-pdf", "Merge PDFs": "merge-pdfs", "Split / Extract Pages": "split-pdf", "Organize Pages": "organize-pages",
       "Images to PDF": "images-to-pdf", "PDF to Images": "pdf-to-images", "Sign PDF": "sign-pdf", "Add / Remove Password": "pdf-password",
       "Make PDF Searchable": "make-searchable", "Batch Rename": "batch-rename"}
PJ = json.load(open("photos.json"))
PLAN, DOCS = PJ["tools"], set(PJ.get("docPhotos", []))
items = []
for cat, name, desc, f, badge, on in I.TOOLS:
    I.use_photos(PLAN.get(IDS[name], []), IDS[name] in DOCS)
    inner = f()
    for dark in (False, True):
        items.append((IDS[name] + ("-dark" if dark else ""), I.frame(inner, cat, dark, w="260", h="140")))
html = '<!doctype html><meta charset="utf-8"><style>body{margin:0;font-family:-apple-system,Inter,"Helvetica Neue",Arial,sans-serif}div{width:260px;height:140px}</style>' + I.defs()
html += ''.join(f'<div id="{k}">{svg}</div>' for k, svg in items)
open('assets.html', 'w').write(html)
for cat, tid, f in I.LAUNCH:
    I.use_photos(PLAN.get(tid, []), tid in DOCS)
    inner = f()
    for dark in (False, True):
        items.append((tid + ("-dark" if dark else ""), I.frame(inner, cat, dark, w="260", h="140")))
html = '<!doctype html><meta charset="utf-8"><style>body{margin:0;font-family:-apple-system,Inter,"Helvetica Neue",Arial,sans-serif}div{width:260px;height:140px}</style>' + I.defs()
html += ''.join(f'<div id="{k}">{svg}</div>' for k, svg in items)
open('assets.html', 'w').write(html)
json.dump([k for k, _ in items], open('asset_ids.json', 'w'))
