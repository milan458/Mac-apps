"""Tool illustrations for FileCaddy: one consistent SVG language, 260x140 per tool."""

CAT = {
    "video": dict(c="#E8532A", soft="#FFF1EB", deep="#C2410C", g=("#FF8A5B", "#E8532A")),
    "audio": dict(c="#EE8B00", soft="#FFF6E5", deep="#B45309", g=("#FFC24D", "#EE8B00")),
    "images": dict(c="#1F7FE0", soft="#EBF5FE", deep="#1D6FD1", g=("#5AB8FF", "#1F7FE0")),
    "pdf": dict(c="#7C3AED", soft="#F4EFFE", deep="#6D28D9", g=("#B18CFF", "#7C3AED")),
    "files": dict(c="#0F9488", soft="#E7F8F5", deep="#0F766E", g=("#34D3BE", "#0F9488")),
}
LINE = "#DDE2E6"
INK = "#2A2F35"
_n = [0]


def uid(p):
    _n[0] += 1
    return f"{p}{_n[0]}"


def defs():
    g = "".join(
        f'<linearGradient id="g_{k}" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="{v["g"][0]}"></stop><stop offset="1" stop-color="{v["g"][1]}"></stop></linearGradient>'
        for k, v in CAT.items())
    return ('<svg width="0" height="0" style="position: absolute" aria-hidden="true"><defs>'
            + g +
            '<linearGradient id="g_green" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#34C46A"></stop><stop offset="1" stop-color="#15803D"></stop></linearGradient>'
            '<linearGradient id="g_sky" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#BFE1FB"></stop><stop offset="1" stop-color="#EAF5FE"></stop></linearGradient>'
            '<linearGradient id="g_dusk" x1="0" y1="0" x2="0" y2="1"><stop offset="0" stop-color="#3D5A78"></stop><stop offset="1" stop-color="#E9A27C"></stop></linearGradient>'
            '<pattern id="p_dots" width="12" height="12" patternUnits="userSpaceOnUse"><circle cx="2" cy="2" r="1" fill="#000" fill-opacity=".06"></circle></pattern>'
            '<pattern id="p_dots_d" width="12" height="12" patternUnits="userSpaceOnUse"><circle cx="2" cy="2" r="1" fill="#fff" fill-opacity=".07"></circle></pattern>'
            '<pattern id="p_check" width="10" height="10" patternUnits="userSpaceOnUse"><rect width="10" height="10" fill="#fff"></rect><rect width="5" height="5" fill="#E4E7EA"></rect><rect x="5" y="5" width="5" height="5" fill="#E4E7EA"></rect></pattern>'
            '<filter id="f_sh" x="-20%" y="-20%" width="140%" height="150%"><feDropShadow dx="0" dy="1.5" stdDeviation="2.2" flood-color="#0B1A12" flood-opacity=".16"></feDropShadow></filter>'
            '<filter id="f_sh2" x="-30%" y="-30%" width="160%" height="170%"><feDropShadow dx="0" dy="4" stdDeviation="5" flood-color="#0B1A12" flood-opacity=".18"></feDropShadow></filter>'
            '</defs></svg>')


# Real photos (photos/<unsplash id>.jpg, chosen per tool in photos.json). render.py calls use_photos()
# before drawing each tool; every scene then shows the next photo in that tool's list (cycled).
# With no list, scenes fall back to the drawn landscape.
PHOTO = {"plan": [], "i": 0, "uri": {}, "doc": False}


def photo_uri(pid):
    if pid not in PHOTO["uri"]:
        import base64, os
        here = os.path.dirname(os.path.abspath(__file__))
        f = os.path.join(here, "photos", pid)
        kind = "png" if pid.endswith(".png") else "jpeg"
        PHOTO["uri"][pid] = f"data:image/{kind};base64," + base64.b64encode(open(f if "." in pid else f + ".jpg", "rb").read()).decode()
    return PHOTO["uri"][pid]


def use_photos(ids, doc=False):
    """doc=True also puts a photo at the top of each PDF page (doc() with a header)."""
    PHOTO["plan"], PHOTO["i"], PHOTO["doc"] = list(ids), 0, doc


def next_photo():
    if not PHOTO["plan"]:
        return None
    pid = PHOTO["plan"][PHOTO["i"] % len(PHOTO["plan"])]
    PHOTO["i"] += 1
    return pid


def pic(x, y, w, h, pid, rx=3):
    """A real photo clipped to a rounded rectangle."""
    cid = uid("pc")
    return (f'<clipPath id="{cid}"><rect x="{x:.1f}" y="{y:.1f}" width="{w:.1f}" height="{h:.1f}" rx="{rx}"></rect></clipPath>'
            f'<g clip-path="url(#{cid})">{real(round(x, 1), round(y, 1), round(w, 1), round(h, 1), pid)}</g>')


def real(x, y, w, h, pid):
    return f'<image href="{photo_uri(pid)}" x="{x}" y="{y}" width="{w}" height="{h}" preserveAspectRatio="xMidYMid slice"></image>'


def scene(x, y, w, h, dusk=False, person=None):
    """Landscape: sky, sun, two ridges. Optional person (cx, scale). A real photo when one is planned."""
    if PHOTO["plan"]:
        return real(x, y, w, h, next_photo())
    sky = "url(#g_dusk)" if dusk else "url(#g_sky)"
    back = "#7E9F8E" if dusk else "#93CFA9"
    front = "#3E6553" if dusk else "#4C9A6E"
    sun = "#FFC879" if dusk else "#FFD36B"
    s = (f'<rect x="{x}" y="{y}" width="{w}" height="{h}" fill="{sky}"></rect>'
         f'<circle cx="{x + w * .74:.1f}" cy="{y + h * .3:.1f}" r="{max(3, h * .11):.1f}" fill="{sun}"></circle>'
         f'<path d="M{x} {y + h * .78:.1f} L{x + w * .3:.1f} {y + h * .42:.1f} L{x + w * .52:.1f} {y + h * .66:.1f} L{x + w * .72:.1f} {y + h * .46:.1f} L{x + w} {y + h * .7:.1f} L{x + w} {y + h} L{x} {y + h} Z" fill="{back}"></path>'
         f'<path d="M{x} {y + h * .9:.1f} Q{x + w * .3:.1f} {y + h * .62:.1f} {x + w * .58:.1f} {y + h * .86:.1f} T{x + w} {y + h * .8:.1f} L{x + w} {y + h} L{x} {y + h} Z" fill="{front}"></path>')
    if person:
        px, sc = person
        s += person_svg(px, y + h, sc, "#F3C7A4", "#2F6FB5")
    return s


def person_svg(cx, base, sc, skin, shirt):
    r = 7 * sc
    return (f'<circle cx="{cx}" cy="{base - 26 * sc:.1f}" r="{r:.1f}" fill="{skin}"></circle>'
            f'<path d="M{cx - 15 * sc:.1f} {base} C{cx - 15 * sc:.1f} {base - 14 * sc:.1f} {cx - 8 * sc:.1f} {base - 17 * sc:.1f} {cx} {base - 17 * sc:.1f} C{cx + 8 * sc:.1f} {base - 17 * sc:.1f} {cx + 15 * sc:.1f} {base - 14 * sc:.1f} {cx + 15 * sc:.1f} {base} Z" fill="{shirt}"></path>')


def photo(x, y, w, h, dusk=False, person=None, ring=False, rot=0):
    cid = uid("c")
    b = 3
    t = f' transform="rotate({rot} {x + w / 2} {y + h / 2})"' if rot else ""
    ringe = f'<rect x="{x - 2.5}" y="{y - 2.5}" width="{w + 5}" height="{h + 5}" rx="8" fill="none" stroke="url(#g_green)" stroke-width="2"></rect>' if ring else ""
    return (f'<g{t}>{ringe}<rect x="{x}" y="{y}" width="{w}" height="{h}" rx="6" fill="#fff" filter="url(#f_sh)"></rect>'
            f'<clipPath id="{cid}"><rect x="{x + b}" y="{y + b}" width="{w - 2 * b}" height="{h - 2 * b}" rx="4"></rect></clipPath>'
            f'<g clip-path="url(#{cid})">{scene(x + b, y + b, w - 2 * b, h - 2 * b, dusk, person)}</g></g>')


def video(x, y, w, h, cat="video", prog=.38, ring=False, dusk=True, label=None):
    cid = uid("v")
    c = CAT[cat]["c"]
    ringe = f'<rect x="{x - 2.5}" y="{y - 2.5}" width="{w + 5}" height="{h + 5}" rx="9.5" fill="none" stroke="url(#g_green)" stroke-width="2"></rect>' if ring else ""
    sh = h - 12
    s = (f'{ringe}<rect x="{x}" y="{y}" width="{w}" height="{h}" rx="7" fill="#1F2328" filter="url(#f_sh)"></rect>'
         f'<clipPath id="{cid}"><rect x="{x + 3}" y="{y + 3}" width="{w - 6}" height="{sh - 3}" rx="4.5"></rect></clipPath>'
         f'<g clip-path="url(#{cid})">{scene(x + 3, y + 3, w - 6, sh - 3, dusk)}</g>'
         f'<line x1="{x + 7}" y1="{y + h - 5.5}" x2="{x + w - 7}" y2="{y + h - 5.5}" stroke="#fff" stroke-opacity=".25" stroke-width="2" stroke-linecap="round"></line>'
         f'<line x1="{x + 7}" y1="{y + h - 5.5}" x2="{x + 7 + (w - 14) * prog:.1f}" y2="{y + h - 5.5}" stroke="{c}" stroke-width="2" stroke-linecap="round"></line>')
    if w > 50:
        r = min(9, sh * .2)
        cx, cy = x + w / 2, y + 3 + (sh - 3) / 2
        s += (f'<circle cx="{cx}" cy="{cy:.1f}" r="{r:.1f}" fill="#fff" fill-opacity=".85"></circle>'
              f'<path d="M{cx - r * .3:.1f} {cy - r * .45:.1f} L{cx + r * .5:.1f} {cy:.1f} L{cx - r * .3:.1f} {cy + r * .45:.1f} Z" fill="{INK}"></path>')
    if label:
        s += badge(x + 6, y + 6, label, cat)
    return s


def doc(x, y, w, h, cat="pdf", lines=5, ext=None, ring=False, scan=False, rot=0, header=True):
    c = CAT[cat]["c"]
    f = min(10, w * .24)
    t = f' transform="rotate({rot} {x + w / 2} {y + h / 2})"' if rot else ""
    fill = "#F7F5EF" if scan else "#fff"
    ringe = f'<path d="M{x - 2.5} {y - 2.5} H{x + w - f + 1} L{x + w + 2.5} {y + f - 1} V{y + h + 2.5} H{x - 2.5} Z" fill="none" stroke="url(#g_green)" stroke-width="2" stroke-linejoin="round"></path>' if ring else ""
    s = (f'<g{t}>{ringe}<path d="M{x} {y} H{x + w - f} L{x + w} {y + f} V{y + h} H{x} Z" fill="{fill}" filter="url(#f_sh)"></path>'
         f'<path d="M{x + w - f} {y} V{y + f} H{x + w} Z" fill="#E6E9EC"></path>')
    px, top = x + w * .16, y + h * .16
    lw = w * .68
    if header:
        s += f'<rect x="{px:.1f}" y="{top:.1f}" width="{lw * .55:.1f}" height="{max(2.5, h * .05):.1f}" rx="1.2" fill="{c}"></rect>'
    first, span = top + h * .1, h * .62
    if PHOTO["doc"] and PHOTO["plan"] and header and lines >= 3:
        ph = h * .3
        s += pic(px, first, lw, ph, next_photo(), rx=2)
        first, span, lines = first + ph + h * .06, span - ph - h * .06, max(2, lines - 3)
    gap = span / max(lines, 1)
    widths = [1, .86, .94, .7, .9, .8, .95, .6]
    for i in range(lines):
        yy = first + i * gap
        s += f'<rect x="{px:.1f}" y="{yy:.1f}" width="{lw * widths[i % len(widths)]:.1f}" height="{max(1.6, h * .03):.1f}" rx="1" fill="{"#CFC9BB" if scan else LINE}"></rect>'
    if ext:
        s += badge(x + w * .14, y + h - 15, ext, cat, small=True)
    return s + "</g>"


def badge(x, y, text, cat, small=False, green=False):
    w = len(text) * (5.6 if small else 6.2) + (8 if small else 10)
    h = 10 if small else 13
    fill = "url(#g_green)" if green else f"url(#g_{cat})"
    fs = 6.6 if small else 7.6
    return (f'<rect x="{x:.1f}" y="{y:.1f}" width="{w:.1f}" height="{h}" rx="{2.5 if small else 3.5}" fill="{fill}"></rect>'
            f'<text x="{x + w / 2:.1f}" y="{y + h * .72:.1f}" text-anchor="middle" font-size="{fs}" font-weight="800" fill="#fff" letter-spacing=".4">{text}</text>')


def chip(cx, y, text, kind="plain"):
    w = len(text) * 5.7 + 14
    x = cx - w / 2
    if kind == "green":
        return (f'<rect x="{x:.1f}" y="{y}" width="{w:.1f}" height="16" rx="8" fill="url(#g_green)" filter="url(#f_sh)"></rect>'
                f'<text x="{cx}" y="{y + 11.2}" text-anchor="middle" font-size="9.5" font-weight="800" fill="#fff">{text}</text>')
    return (f'<rect x="{x:.1f}" y="{y}" width="{w:.1f}" height="16" rx="8" fill="#fff" stroke="#E2E5E8"></rect>'
            f'<text x="{cx}" y="{y + 11.2}" text-anchor="middle" font-size="9.5" font-weight="700" fill="#5B6167">{text}</text>')


def arrow(x1, y1, x2, y2, lift=14):
    dx = x2 - x1
    return (f'<path d="M{x1} {y1} C{x1 + dx * .5:.1f} {y1 - lift} {x2 - dx * .5:.1f} {y2} {x2} {y2}" fill="none" stroke="#9AA2AA" stroke-width="1.6" stroke-dasharray="3 3" stroke-linecap="round"></path>'
            f'<path d="M{x2 - 5} {y2 - 4} L{x2} {y2} L{x2 - 5} {y2 + 4}" fill="none" stroke="#9AA2AA" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round"></path>')


def sparkle(x, y, s, color):
    return f'<path d="M{x} {y - s} Q{x} {y} {x + s} {y} Q{x} {y} {x} {y + s} Q{x} {y} {x - s} {y} Q{x} {y} {x} {y - s} Z" fill="{color}"></path>'


def wave(x, y, w, h, color, n=14, seed=0):
    hs = [.35, .6, .9, .5, 1, .7, .4, .85, .55, .95, .45, .75, .3, .6, .8, .5]
    bw = w / n * .55
    out = ""
    for i in range(n):
        hh = h * hs[(i + seed) % len(hs)]
        xx = x + i * (w / n)
        out += f'<rect x="{xx:.1f}" y="{y + (h - hh) / 2:.1f}" width="{bw:.1f}" height="{hh:.1f}" rx="{bw / 2:.1f}" fill="{color}"></rect>'
    return out


def audio_card(x, y, w, h, cat="audio", ext=None, ring=False):
    c = CAT[cat]["c"]
    ringe = f'<rect x="{x - 2.5}" y="{y - 2.5}" width="{w + 5}" height="{h + 5}" rx="10.5" fill="none" stroke="url(#g_green)" stroke-width="2"></rect>' if ring else ""
    s = f'{ringe}<rect x="{x}" y="{y}" width="{w}" height="{h}" rx="8" fill="#fff" filter="url(#f_sh)"></rect>'
    pid = next_photo()
    if pid:  # album art
        s += pic(x + 7, y + 7, h * .36, h * .36, pid, rx=round(h * .07, 1))
    else:
        s += (f'<rect x="{x + 7}" y="{y + 7}" width="{h * .36:.1f}" height="{h * .36:.1f}" rx="{h * .1:.1f}" fill="url(#g_{cat})"></rect>'
              f'<path d="M{x + 7 + h * .13:.1f} {y + 7 + h * .27:.1f} V{y + 7 + h * .1:.1f} L{x + 7 + h * .27:.1f} {y + 7 + h * .07:.1f}" fill="none" stroke="#fff" stroke-width="1.5" stroke-linecap="round"></path>')
    s += wave(x + 8, y + h * .55, w - 16, h * .32, c, n=16)
    if ext:
        s += badge(x + w - len(ext) * 5.6 - 16, y + 8, ext, cat, small=True)
    return s


def lock(cx, cy, s=1.0):
    return (f'<rect x="{cx - 13 * s:.1f}" y="{cy - 11 * s:.1f}" width="{26 * s:.1f}" height="{26 * s:.1f}" rx="{7 * s:.1f}" fill="url(#g_pdf)" filter="url(#f_sh)"></rect>'
            f'<rect x="{cx - 6 * s:.1f}" y="{cy - 1 * s:.1f}" width="{12 * s:.1f}" height="{9 * s:.1f}" rx="{2 * s:.1f}" fill="#fff"></rect>'
            f'<path d="M{cx - 3.6 * s:.1f} {cy - 1 * s:.1f} V{cy - 4 * s:.1f} A{3.6 * s:.1f} {3.6 * s:.1f} 0 0 1 {cx + 3.6 * s:.1f} {cy - 4 * s:.1f} V{cy - 1 * s:.1f}" fill="none" stroke="#fff" stroke-width="{1.8 * s:.1f}"></path>')


DARK = {"video": "#2B1C16", "audio": "#2A2213", "images": "#14212F", "pdf": "#211A33", "files": "#112622"}


def frame(inner, cat, dark=False, w="100%", h="140"):
    soft = DARK[cat] if dark else CAT[cat]["soft"]
    dots = '<rect width="260" height="140" fill="url(#p_dots_d)"></rect>' if dark else '<rect width="260" height="140" fill="url(#p_dots)"></rect>'
    glow = '<ellipse cx="130" cy="74" rx="110" ry="54" fill="#fff" fill-opacity=".05"></ellipse>' if dark else '<ellipse cx="130" cy="74" rx="110" ry="54" fill="#fff" fill-opacity=".55"></ellipse>'
    return (f'<svg viewBox="0 0 260 140" width="{w}" height="{h}" role="img" style="display: block">'
            f'<rect width="260" height="140" fill="{soft}"></rect>{dots}{glow}{inner}</svg>')


# ---------- the 25 compositions ----------
def compress_video():
    return (video(22, 28, 110, 70, prog=.62) + chip(77, 106, "412 MB")
            + arrow(140, 62, 170, 68)
            + video(178, 50, 56, 36, prog=.62, ring=True) + chip(206, 96, "9.6 MB", "green")
            + '<line x1="246" y1="22" x2="246" y2="118" stroke="#15803D" stroke-width="1.4" stroke-dasharray="3 3"></line>'
            + '<text x="243" y="18" text-anchor="end" font-size="8.5" font-weight="700" fill="#15803D">Discord limit</text>')


def convert_video():
    return (video(26, 34, 88, 58, label="MOV") + arrow(122, 63, 142, 63)
            + video(150, 34, 88, 58, label="MP4", ring=True)
            + sparkle(240, 30, 5, CAT["video"]["c"]) + sparkle(20, 108, 3.5, CAT["video"]["c"]))


def trim():
    cid = uid("t")
    s = '<rect x="20" y="46" width="220" height="44" rx="7" fill="#1F2328" filter="url(#f_sh)"></rect>'
    s += f'<clipPath id="{cid}"><rect x="24" y="50" width="212" height="36" rx="4"></rect></clipPath><g clip-path="url(#{cid})">'
    for i in range(6):
        s += f'<g>{scene(24 + i * 35.6, 50, 34.6, 36, dusk=i % 2 == 0)}</g>'
    s += '</g>'
    s += '<rect x="20" y="46" width="78" height="44" fill="#000" fill-opacity=".45"></rect><rect x="176" y="46" width="64" height="44" fill="#000" fill-opacity=".45"></rect>'
    c = CAT["video"]["c"]
    s += (f'<rect x="98" y="43" width="78" height="50" rx="5" fill="none" stroke="{c}" stroke-width="3"></rect>'
          f'<rect x="94" y="43" width="8" height="50" rx="3" fill="{c}"></rect><rect x="172" y="43" width="8" height="50" rx="3" fill="{c}"></rect>'
          '<line x1="130" y1="36" x2="130" y2="98" stroke="#fff" stroke-width="2"></line><circle cx="130" cy="36" r="3.5" fill="#fff" stroke="#1F2328"></circle>')
    s += chip(98, 104, "0:42") + chip(176, 104, "1:40") + chip(220, 22, "0:58 kept", "green")
    return s


def crop():
    cid = uid("k")
    c = CAT["video"]["c"]
    s = ('<rect x="40" y="26" width="140" height="88" rx="7" fill="#1F2328" filter="url(#f_sh)"></rect>'
         f'<clipPath id="{cid}"><rect x="43" y="29" width="134" height="82" rx="4.5"></rect></clipPath><g clip-path="url(#{cid})">{scene(43, 29, 134, 82, dusk=True, person=(110, 1.4))}</g>'
         '<rect x="43" y="29" width="44" height="82" fill="#000" fill-opacity=".5"></rect><rect x="133" y="29" width="44" height="82" fill="#000" fill-opacity=".5"></rect>'
         f'<rect x="87" y="29" width="46" height="82" fill="none" stroke="{c}" stroke-width="2.5"></rect>')
    for (x, y, dx, dy) in [(87, 29, 1, 1), (133, 29, -1, 1), (87, 111, 1, -1), (133, 111, -1, -1)]:
        s += f'<path d="M{x} {y + dy * 10} V{y} H{x + dx * 10}" fill="none" stroke="#fff" stroke-width="3" stroke-linecap="round"></path>'
    s += chip(212, 44, "16:9") + arrow(212, 66, 212, 66, 0)[0:0] + '<path d="M212 64 V84 M207 79 L212 84 L217 79" fill="none" stroke="#9AA2AA" stroke-width="1.7" stroke-linecap="round" stroke-linejoin="round"></path>' + chip(212, 90, "9:16", "green")
    return s


def gif():
    s = (video(22, 50, 70, 46, prog=.2) + video(36, 40, 70, 46, prog=.5) + video(50, 30, 70, 46, prog=.8)
         + arrow(128, 60, 152, 62))
    s += ('<rect x="160" y="34" width="74" height="58" rx="12" fill="url(#g_video)" filter="url(#f_sh)"></rect>'
          '<text x="197" y="69" text-anchor="middle" font-size="18" font-weight="800" fill="#fff" letter-spacing="1">GIF</text>'
          '<path d="M178 82 A14 6 0 1 0 216 82" fill="none" stroke="#fff" stroke-opacity=".75" stroke-width="1.6"></path>'
          '<path d="M213 79 L216 82 L212 84" fill="none" stroke="#fff" stroke-opacity=".75" stroke-width="1.6" stroke-linecap="round"></path>')
    return s + sparkle(240, 28, 4.5, CAT["video"]["c"])


def extract_audio():
    return (video(20, 36, 96, 62, prog=.5) + arrow(122, 66, 144, 66)
            + audio_card(150, 40, 90, 54, ext="M4A", ring=True))


def convert_audio():
    return (audio_card(20, 42, 92, 56, ext="WAV") + arrow(118, 70, 142, 70) + audio_card(148, 42, 92, 56, ext="M4A", ring=True))


def transcribe():
    s = audio_card(22, 44, 88, 54) + arrow(116, 70, 138, 70)
    s += doc(148, 22, 70, 92, "audio", lines=6, header=False)
    s += ('<path d="M196 16 h40 a8 8 0 0 1 8 8 v14 a8 8 0 0 1 -8 8 h-26 l-8 7 v-7 h-6 a8 8 0 0 1 -8 -8 v-14 a8 8 0 0 1 8 -8 z" fill="url(#g_audio)" filter="url(#f_sh)"></path>'
          '<text x="216" y="34" text-anchor="middle" font-size="10" font-weight="800" fill="#fff">Aa</text>')
    return s


def compress_images():
    return (photo(22, 26, 112, 78) + chip(78, 112, "6.2 MB") + arrow(142, 64, 168, 70)
            + photo(176, 50, 58, 40, ring=True) + chip(205, 100, "1.1 MB", "green"))


def convert_images():
    s = photo(24, 30, 96, 70) + badge(30, 36, "PNG", "images") + arrow(128, 64, 150, 64)
    s += photo(160, 24, 74, 54, rot=-6) + photo(166, 40, 74, 54, ring=True)
    s += badge(172, 46, "WEBP", "images", green=True)
    return s


def heic_jpg():
    cid = uid("ph")
    s = ('<rect x="30" y="18" width="62" height="108" rx="13" fill="#1F2328" filter="url(#f_sh)"></rect>'
         f'<clipPath id="{cid}"><rect x="34" y="22" width="54" height="100" rx="10"></rect></clipPath><g clip-path="url(#{cid})">{scene(34, 22, 54, 100)}</g>'
         '<rect x="52" y="25" width="18" height="5" rx="2.5" fill="#1F2328"></rect>')
    s += badge(39, 106, "HEIC", "images", small=True)
    s += arrow(102, 70, 132, 70) + photo(140, 34, 96, 70, ring=True) + badge(146, 40, "JPG", "images", green=True)
    return s + sparkle(236, 24, 4.5, CAT["images"]["c"])


def resize_images():
    c = CAT["images"]["c"]
    s = photo(24, 24, 120, 84)
    s += f'<rect x="24" y="24" width="120" height="84" rx="6" fill="none" stroke="{c}" stroke-width="1.4" stroke-dasharray="4 3"></rect>'
    s += chip(84, 114, "4032 px")
    s += photo(172, 50, 64, 45, ring=True) + chip(204, 104, "1600 px", "green")
    s += f'<path d="M150 104 L168 92 M168 92 h-7 M168 92 v7" fill="none" stroke="#9AA2AA" stroke-width="1.7" stroke-linecap="round"></path>'
    return s


def remove_bg():
    cid1, cid2 = uid("rb"), uid("rb")
    if PHOTO["plan"]:  # the photo on the left, the same photo cut out on a transparent checkerboard on the right
        pid = PHOTO["plan"][0]
        s = ('<rect x="40" y="18" width="180" height="106" rx="8" fill="#fff" filter="url(#f_sh2)"></rect>'
             f'<clipPath id="{cid1}"><path d="M44 22 H136 L120 120 H44 Z"></path></clipPath>'
             f'<clipPath id="{cid2}"><path d="M136 22 H216 V120 H120 Z"></path></clipPath>'
             f'<g clip-path="url(#{cid1})">{real(44, 22, 172, 98, pid)}</g>'
             f'<g clip-path="url(#{cid2})"><rect x="44" y="22" width="172" height="98" fill="url(#p_check)"></rect>{real(44, 22, 172, 98, pid + "-cutout.png")}</g>'
             '<line x1="136" y1="22" x2="120" y2="120" stroke="#fff" stroke-width="3"></line>')
        return s + sparkle(212, 30, 6, CAT["images"]["c"]) + sparkle(200, 46, 3.5, CAT["images"]["c"])
    s = ('<rect x="40" y="18" width="180" height="106" rx="8" fill="#fff" filter="url(#f_sh2)"></rect>'
         f'<clipPath id="{cid1}"><path d="M44 22 H136 L120 120 H44 Z"></path></clipPath>'
         f'<clipPath id="{cid2}"><path d="M136 22 H216 V120 H120 Z"></path></clipPath>'
         f'<g clip-path="url(#{cid1})">{scene(44, 22, 172, 98)}</g>'
         f'<g clip-path="url(#{cid2})"><rect x="44" y="22" width="172" height="98" fill="url(#p_check)"></rect></g>'
         + person_svg(130, 120, 2.6, "#F3C7A4", "url(#g_images)") +
         '<line x1="136" y1="22" x2="120" y2="120" stroke="#fff" stroke-width="3"></line>')
    return s + sparkle(212, 30, 6, CAT["images"]["c"]) + sparkle(200, 46, 3.5, CAT["images"]["c"])


def ocr():
    c = CAT["images"]["c"]
    pid = next_photo()
    if pid:  # Live Text on a real photo: the text box is found and copied
        s = '<rect x="26" y="20" width="150" height="100" rx="8" fill="#fff" filter="url(#f_sh)"></rect>'
        s += '<rect x="26" y="20" width="150" height="16" rx="8" fill="#F1F3F5"></rect><rect x="26" y="30" width="150" height="6" fill="#F1F3F5"></rect>'
        s += ''.join(f'<circle cx="{36 + i * 8}" cy="28" r="2.4" fill="{col}"></circle>' for i, col in enumerate(["#FF5F57", "#FEBC2E", "#28C840"]))
        s += pic(30, 38, 142, 78, pid, rx=4)
        s += (f'<rect x="52" y="58" width="98" height="30" rx="4" fill="#fff" fill-opacity=".92"></rect>'
              f'<text x="101" y="71" text-anchor="middle" font-size="8.5" font-weight="800" fill="{INK}">OPEN DAILY</text>'
              f'<text x="101" y="82" text-anchor="middle" font-size="7" font-weight="600" fill="{INK}">8 am – 10 pm</text>'
              f'<rect x="49" y="55" width="104" height="36" rx="5" fill="none" stroke="{c}" stroke-width="2"></rect>')
        s += ''.join(f'<circle cx="{cx}" cy="{cy}" r="2.6" fill="#fff" stroke="{c}" stroke-width="1.5"></circle>' for cx, cy in [(49, 55), (153, 55), (49, 91), (153, 91)])
        s += ('<rect x="186" y="50" width="54" height="40" rx="10" fill="url(#g_images)" filter="url(#f_sh)"></rect>'
              '<text x="213" y="75" text-anchor="middle" font-size="16" font-weight="800" fill="#fff">Aa</text>')
        return s + chip(213, 100, "Copied", "green")
    s = '<rect x="26" y="20" width="150" height="100" rx="8" fill="#fff" filter="url(#f_sh)"></rect>'
    s += '<rect x="26" y="20" width="150" height="16" rx="8" fill="#F1F3F5"></rect><rect x="26" y="30" width="150" height="6" fill="#F1F3F5"></rect>'
    s += ''.join(f'<circle cx="{36 + i * 8}" cy="28" r="2.4" fill="{col}"></circle>' for i, col in enumerate(["#FF5F57", "#FEBC2E", "#28C840"]))
    s += f'<rect x="38" y="46" width="70" height="5" rx="2" fill="{INK}"></rect>'
    s += f'<rect x="36" y="58" width="128" height="14" rx="3" fill="{c}" fill-opacity=".18"></rect>'
    s += f'<rect x="40" y="63" width="118" height="3.5" rx="1.5" fill="{INK}" fill-opacity=".75"></rect>'
    s += f'<rect x="38" y="80" width="112" height="3" rx="1.5" fill="{LINE}"></rect><rect x="38" y="90" width="96" height="3" rx="1.5" fill="{LINE}"></rect><rect x="38" y="100" width="120" height="3" rx="1.5" fill="{LINE}"></rect>'
    s += f'<path d="M164 54 v22 M160 54 h8 M160 76 h8" stroke="{INK}" stroke-width="1.6" stroke-linecap="round"></path>'
    s += ('<rect x="186" y="50" width="54" height="40" rx="10" fill="url(#g_images)" filter="url(#f_sh)"></rect>'
          '<text x="213" y="75" text-anchor="middle" font-size="16" font-weight="800" fill="#fff">Aa</text>')
    s += chip(213, 100, "Copied", "green")
    return s


def metadata():
    s = photo(22, 24, 104, 86)
    s += '<rect x="138" y="22" width="100" height="92" rx="9" fill="#fff" filter="url(#f_sh)"></rect>'
    rows = [("Location", 34), ("Camera", 58), ("Date taken", 82)]
    for label, y in rows:
        s += (f'<text x="148" y="{y + 10}" font-size="8.5" font-weight="600" fill="{INK}">{label}</text>'
              f'<rect x="148" y="{y + 14}" width="60" height="3" rx="1.5" fill="{LINE}"></rect>'
              f'<line x1="146" y1="{y + 7}" x2="212" y2="{y + 7}" stroke="#E5484D" stroke-width="1.4"></line>'
              f'<circle cx="226" cy="{y + 9}" r="6" fill="#FDECEC"></circle><path d="M223.5 {y + 6.5} l5 5 M228.5 {y + 6.5} l-5 5" stroke="#E5484D" stroke-width="1.5" stroke-linecap="round"></path>')
    s += ('<path d="M74 40 c-8 0 -13 6 -13 12 c0 9 13 21 13 21 s13 -12 13 -21 c0 -6 -5 -12 -13 -12 z" fill="url(#g_images)" filter="url(#f_sh)"></path>'
          '<circle cx="74" cy="52" r="4.5" fill="#fff"></circle><line x1="58" y1="38" x2="90" y2="76" stroke="#E5484D" stroke-width="3" stroke-linecap="round"></line>')
    return s


def compress_pdf():
    s = doc(38, 30, 66, 84) + doc(32, 26, 66, 84) + doc(26, 22, 66, 84, ext="PDF")
    s += chip(64, 116, "48.3 MB") + arrow(110, 66, 146, 70)
    s += doc(160, 46, 44, 58, ring=True) + chip(182, 112, "7.9 MB", "green")
    return s + sparkle(228, 40, 5, CAT["pdf"]["c"])


def merge_pdfs():
    s = doc(20, 14, 46, 60, rot=-8) + doc(24, 74, 46, 60, rot=6)
    s += doc(78, 40, 46, 60)
    s += ('<path d="M70 44 C110 44 120 66 150 68" fill="none" stroke="#9AA2AA" stroke-width="1.6" stroke-dasharray="3 3"></path>'
          '<path d="M74 104 C110 104 120 74 150 72" fill="none" stroke="#9AA2AA" stroke-width="1.6" stroke-dasharray="3 3"></path>'
          '<path d="M128 70 H150" fill="none" stroke="#9AA2AA" stroke-width="1.6" stroke-dasharray="3 3"></path>'
          '<path d="M146 66 L151 70 L146 74" fill="none" stroke="#9AA2AA" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round"></path>')
    s += doc(170, 34, 64, 82, ext="PDF", ring=True, lines=7)
    s += ('<circle cx="236" cy="34" r="10" fill="url(#g_pdf)" filter="url(#f_sh)"></circle>'
          '<text x="236" y="38" text-anchor="middle" font-size="10" font-weight="800" fill="#fff">3</text>')
    return s


def split_pdf():
    s = doc(22, 26, 66, 88, ext="PDF", lines=7) + arrow(96, 70, 120, 70)
    s += doc(130, 40, 40, 54, rot=-10) + doc(160, 30, 40, 54, ring=True) + doc(192, 40, 40, 54, rot=10)
    s += chip(180, 104, "p. 3–7", "green")
    return s


def organize():
    s = ""
    pos = [(40, 22), (82, 22), (124, 22), (40, 80), (82, 80), (166, 80)]
    for i, (x, y) in enumerate(pos):
        s += doc(x, y, 34, 44, lines=4, header=i % 2 == 0)
        s += f'<text x="{x + 17}" y="{y + 54}" text-anchor="middle" font-size="7.5" font-weight="700" fill="#8B9096">{i + 1 if i < 5 else 6}</text>'
    s += f'<rect x="166" y="22" width="34" height="44" rx="3" fill="none" stroke="{CAT["pdf"]["c"]}" stroke-width="1.5" stroke-dasharray="3 3"></rect>'
    s += doc(170, 58, 38, 50, rot=-12, ring=True, lines=4)
    s += f'<path d="M206 98 l0 16 l4 -4 l3 7 l3 -1.4 l-3 -7 l6 0 z" fill="#fff" stroke="{INK}" stroke-width="1.3" stroke-linejoin="round"></path>'
    return s


def images_to_pdf():
    s = photo(20, 34, 70, 52, rot=-8) + photo(36, 52, 70, 52, rot=5)
    s += arrow(114, 72, 142, 72)
    s += doc(152, 18, 78, 104, ext="PDF", ring=True, lines=0, header=False)
    s += photo(162, 30, 58, 40) + photo(162, 74, 58, 30)
    return s


def pdf_to_images():
    s = doc(22, 20, 74, 100, ext="PDF", lines=0, header=False) + photo(31, 32, 56, 40)
    s += f'<rect x="31" y="80" width="50" height="3" rx="1.5" fill="{LINE}"></rect><rect x="31" y="88" width="40" height="3" rx="1.5" fill="{LINE}"></rect>'
    s += arrow(104, 70, 130, 70)
    s += photo(140, 24, 72, 52, rot=-6) + photo(160, 62, 72, 52, ring=True)
    s += badge(166, 68, "JPG", "images", green=True)
    return s


def sign_pdf():
    c = CAT["pdf"]["c"]
    s = doc(60, 12, 104, 120, lines=5, ext="PDF")
    s += f'<line x1="76" y1="104" x2="146" y2="104" stroke="#B9BEC3" stroke-width="1.2"></line>'
    s += f'<text x="76" y="114" font-size="6.5" fill="#8B9096">Sign here</text>'
    s += f'<path d="M78 98 c6 -2 9 -18 15 -18 s1 18 7 18 s6 -11 10 -11 s2 8 7 8 s7 -5 12 -5 s6 3 12 3" fill="none" stroke="{c}" stroke-width="2.4" stroke-linecap="round"></path>'
    s += (f'<g transform="rotate(38 186 66)"><rect x="180" y="30" width="13" height="56" rx="3" fill="url(#g_pdf)" filter="url(#f_sh)"></rect>'
          f'<path d="M180 86 h13 l-6.5 14 z" fill="#F3E6C4"></path><path d="M184.5 95 h4 l-2 5 z" fill="{INK}"></path></g>')
    s += sparkle(214, 34, 5, c) + chip(212, 112, "Signed", "green")
    return s


def password():
    s = doc(40, 16, 84, 110, lines=6, ext="PDF")
    s += lock(118, 88, 1.25)
    s += ('<rect x="150" y="46" width="92" height="26" rx="8" fill="#fff" stroke="#DDE1E5" filter="url(#f_sh)"></rect>'
          + ''.join(f'<circle cx="{164 + i * 11}" cy="59" r="3.2" fill="{INK}"></circle>' for i in range(6)))
    s += chip(196, 86, "Locked", "green")
    return s


def searchable():
    c = CAT["pdf"]["c"]
    s = doc(36, 16, 92, 112, lines=7, scan=True, rot=-3)
    hy = 83 if PHOTO["doc"] and PHOTO["plan"] else 60  # the found word sits on a text line, below the page's photo
    s += f'<rect x="50" y="{hy}" width="56" height="9" rx="2" fill="{c}" fill-opacity=".22" transform="rotate(-3 82 72)"></rect>'
    s += (f'<circle cx="150" cy="78" r="26" fill="#fff" fill-opacity=".7" stroke="url(#g_pdf)" stroke-width="6" filter="url(#f_sh)"></circle>'
          f'<line x1="169" y1="97" x2="190" y2="118" stroke="url(#g_pdf)" stroke-width="8" stroke-linecap="round"></line>'
          f'<text x="150" y="82" text-anchor="middle" font-size="10.5" font-weight="800" fill="{c}">invoice</text>')
    s += chip(214, 28, "12 found", "green")
    return s


def batch_rename():
    c = CAT["files"]["c"]
    s = '<rect x="20" y="18" width="220" height="104" rx="10" fill="#fff" filter="url(#f_sh)"></rect>'
    olds = ["IMG_0412.JPG", "IMG_0413.JPG", "IMG_0414.JPG", "IMG_0415.JPG"]
    news = ["kitchen-01.jpg", "kitchen-02.jpg", "kitchen-03.jpg", "kitchen-04.jpg"]
    tx = 34
    if PHOTO["plan"]:  # a thumbnail in front of each photo
        news = ["holiday-01.jpg", "holiday-02.jpg", "holiday-03.jpg", "holiday-04.jpg"]
        tx = 48
    for i in range(4):
        y = 34 + i * 21
        if PHOTO["plan"]:
            s += pic(28, y - 7, 16, 16, next_photo(), rx=3)
        s += (f'<text x="{tx}" y="{y + 4}" font-size="8.5" font-family="ui-monospace, Menlo, monospace" fill="#8B9096">{olds[i]}</text>'
              f'<line x1="{tx - 2}" y1="{y + 1}" x2="{tx + 70}" y2="{y + 1}" stroke="#B9BEC3" stroke-width="1"></line>'
              f'<path d="M{tx + 78} {y + 1} h12 M{tx + 86} {y - 2} l4 3 l-4 3" fill="none" stroke="#9AA2AA" stroke-width="1.4" stroke-linecap="round"></path>'
              f'<rect x="{tx + 96}" y="{y - 7}" width="{226 - tx - 96 + (0 if tx == 34 else 6)}" height="14" rx="4" fill="{c}" fill-opacity=".12"></rect>'
              f'<text x="{tx + 101}" y="{y + 3.5}" font-size="8.5" font-weight="700" font-family="ui-monospace, Menlo, monospace" fill="{CAT["files"]["deep"]}">{news[i]}</text>')
    return s + sparkle(236, 18, 5, c)


TOOLS = [
    ("video", "Compress Video", "Fit any video under 10, 25 or 50 MB without guessing.", compress_video, "18× used", True),
    ("video", "Convert Video", "MOV, MP4, M4V and HEVC that play anywhere.", convert_video, "6× used", False),
    ("video", "Trim Video & Audio", "Cut the start and end without re-encoding.", trim, "3× used", False),
    ("video", "Resize & Crop Video", "Vertical, square or smaller, for any app.", crop, "", False),
    ("video", "Video to GIF", "Short, small GIFs for docs and chat.", gif, "2× used", False),
    ("audio", "Extract Audio", "Pull the sound out of any video.", extract_audio, "4× used", False),
    ("audio", "Convert Audio", "WAV, AIFF, M4A and more, in batches.", convert_audio, "", False),
    ("audio", "Transcribe", "Turn speech into text, on your Mac.", transcribe, "Soon", False),
    ("images", "Compress Images", "Smaller photos with no visible loss.", compress_images, "−79% avg", False),
    ("images", "Convert Images", "JPEG, PNG, HEIC, TIFF and WebP.", convert_images, "", False),
    ("images", "HEIC to JPG", "iPhone photos that open everywhere.", heic_jpg, "14× used", False),
    ("images", "Resize Images", "Longest side, percentage or exact size.", resize_images, "", False),
    ("images", "Remove Background", "Lift the subject out, save as PNG.", remove_bg, "2× used", False),
    ("images", "Extract Text (OCR)", "Copy text out of screenshots and scans.", ocr, "", False),
    ("images", "Remove Metadata", "Strip location, camera and date before sharing.", metadata, "", False),
    ("pdf", "Compress PDF", "Email-size PDFs, text stays sharp.", compress_pdf, "9× used", False),
    ("pdf", "Merge PDFs", "Combine files in the order you drop them.", merge_pdfs, "7× used", False),
    ("pdf", "Split / Extract Pages", "Pull out pages or split into parts.", split_pdf, "", False),
    ("pdf", "Organize Pages", "Reorder, rotate and delete pages.", organize, "", False),
    ("pdf", "Images to PDF", "Photos and scans into one PDF.", images_to_pdf, "", False),
    ("pdf", "PDF to Images", "Every page as a JPG or PNG.", pdf_to_images, "", False),
    ("pdf", "Sign PDF", "Sign and date without printing.", sign_pdf, "1× used", False),
    ("pdf", "Add / Remove Password", "Lock a PDF, or unlock one you own.", password, "", False),
    ("pdf", "Make PDF Searchable", "Scans you can search and copy from.", searchable, "", False),
    ("files", "Batch Rename", "Rename hundreds of files in one go.", batch_rename, "", False),
]
FREE = {"Convert Audio", "Compress Images", "Convert Images", "HEIC to JPG", "Resize Images", "Merge PDFs"}


# ---------- launch batch: 26 more ----------
def window(x, y, w, h, title_bar=True, url=None):
    s = f'<rect x="{x}" y="{y}" width="{w}" height="{h}" rx="7" fill="#fff" filter="url(#f_sh)"></rect>'
    if title_bar:
        s += f'<path d="M{x} {y + 7} a7 7 0 0 1 7 -7 h{w - 14} a7 7 0 0 1 7 7 v7 h-{w} z" fill="#EEF0F2"></path>'
        s += ''.join(f'<circle cx="{x + 8 + i * 6.5}" cy="{y + 7}" r="2" fill="{c}"></circle>' for i, c in enumerate(["#FF5F57", "#FEBC2E", "#28C840"]))
        if url:
            s += f'<rect x="{x + 30}" y="{y + 3.5}" width="{w - 40}" height="7" rx="3.5" fill="#fff"></rect><text x="{x + 34}" y="{y + 9}" font-size="5.5" fill="#8B9096">{url}</text>'
    return s


def table(x, y, w, h, rows, cols, color, header=True):
    s = f'<rect x="{x}" y="{y}" width="{w}" height="{h}" rx="6" fill="#fff" filter="url(#f_sh)"></rect>'
    rh = h / rows
    if header:
        s += f'<path d="M{x} {y + 6} a6 6 0 0 1 6 -6 h{w - 12} a6 6 0 0 1 6 6 v{rh - 6} h-{w} z" fill="{color}" fill-opacity=".18"></path>'
    for r in range(1, rows):
        s += f'<line x1="{x}" x2="{x + w}" y1="{y + r * rh:.1f}" y2="{y + r * rh:.1f}" stroke="#E6E9EC"></line>'
    for c in range(1, cols):
        s += f'<line x1="{x + c * w / cols:.1f}" x2="{x + c * w / cols:.1f}" y1="{y}" y2="{y + h}" stroke="#E6E9EC"></line>'
    for r in range(rows):
        for c in range(cols):
            cw = w / cols
            s += f'<rect x="{x + c * cw + 4:.1f}" y="{y + r * rh + rh / 2 - 1.3:.1f}" width="{cw * (.45 + .3 * ((r + c) % 2)):.1f}" height="2.6" rx="1.3" fill="{color if (header and r == 0) else "#C9CED3"}"></rect>'
    return s


def folder(x, y, w, h, cat, label):
    return (f'<path d="M{x} {y + 6} a5 5 0 0 1 5 -5 h{w * .3:.1f} l5 5 h{w * .7 - 15:.1f} a5 5 0 0 1 5 5 v{h - 11} a5 5 0 0 1 -5 5 h-{w - 10} a5 5 0 0 1 -5 -5 z" fill="url(#g_{cat})" filter="url(#f_sh)"></path>'
            f'<text x="{x + w / 2}" y="{y + h - 7}" text-anchor="middle" font-size="7.5" font-weight="800" fill="#fff">{label}</text>')


def file_icon(x, y, w, h, color, ext, photo=False):
    f = w * .28
    inside = pic(x + 3, y + f + 1, w - 6, h - f - 16, next_photo(), rx=1.5) if photo and PHOTO["plan"] else ""
    return (f'<path d="M{x} {y} H{x + w - f} L{x + w} {y + f} V{y + h} H{x} Z" fill="#fff" filter="url(#f_sh)"></path>'
            f'<path d="M{x + w - f} {y} V{y + f} H{x + w} Z" fill="#E6E9EC"></path>{inside}'
            f'<rect x="{x + 3}" y="{y + h - 12}" width="{w - 6}" height="8" rx="2" fill="{color}"></rect>'
            f'<text x="{x + w / 2}" y="{y + h - 6}" text-anchor="middle" font-size="5.6" font-weight="800" fill="#fff">{ext}</text>')


def screen_recording():
    s = window(20, 22, 120, 84)
    s += f'<rect x="28" y="40" width="50" height="5" rx="2" fill="{INK}"></rect>' + ''.join(f'<rect x="28" y="{52 + i * 9}" width="{[96, 80, 88, 60][i]}" height="3" rx="1.5" fill="{LINE}"></rect>' for i in range(4))
    s += '<path d="M118 78 l0 15 l4 -4 l3 6.5 l2.6 -1.2 l-3 -6.5 l5.5 0 z" fill="#fff" stroke="#2A2F35" stroke-width="1.2" stroke-linejoin="round"></path>'
    s += '<circle cx="132" cy="32" r="6" fill="#E5484D"></circle><circle cx="132" cy="32" r="9" fill="none" stroke="#E5484D" stroke-opacity=".35" stroke-width="2"></circle>'
    s += chip(80, 112, "1.2 GB MOV") + arrow(146, 64, 168, 66)
    s += video(176, 46, 62, 40, ring=True, label="MP4") + chip(207, 96, "38 MB", "green")
    return s


def split_video():
    s = video(20, 20, 220, 44, prog=.0, dusk=True)
    s += ''.join(f'<line x1="{20 + 220 * k / 3:.1f}" y1="16" x2="{20 + 220 * k / 3:.1f}" y2="68" stroke="{CAT["video"]["c"]}" stroke-width="2" stroke-dasharray="3 3"></line>' for k in (1, 2))
    for i in range(3):
        x = 22 + i * 76
        s += video(x, 82, 64, 36, prog=1, ring=i == 1) + chip(x + 32, 124, f"Part {i + 1}", "green" if i == 1 else "plain")
    return s


def rotate_video():
    s = f'<g transform="rotate(-90 68 70)">{video(34, 48, 68, 44, prog=.4)}</g>'
    s += '<path d="M112 46 a26 26 0 0 1 30 4" fill="none" stroke="#9AA2AA" stroke-width="1.8" stroke-dasharray="3 3"></path><path d="M138 44 l5 6 l-7 1" fill="none" stroke="#9AA2AA" stroke-width="1.8" stroke-linecap="round"></path>'
    s += video(150, 40, 92, 60, prog=.4, ring=True)
    return s + chip(196, 110, "Fixed", "green")


def extract_frames():
    s = video(18, 36, 90, 58, prog=.55) + arrow(114, 64, 134, 64)
    s += photo(142, 18, 60, 42, dusk=True, rot=-6) + photo(176, 44, 60, 42, dusk=True, rot=4) + photo(146, 78, 60, 42, dusk=True, ring=True)
    s += chip(222, 26, "0:12") + chip(236, 120, "1:03", "green")
    return s


def media_info():
    s = video(20, 36, 92, 60, prog=.7)
    s += '<rect x="126" y="18" width="114" height="104" rx="9" fill="#fff" filter="url(#f_sh)"></rect>'
    rows = [("Video", "H.264 · 1920×1080"), ("Frame rate", "30 fps"), ("Bitrate", "8.4 Mb/s"), ("Audio", "AAC · stereo"), ("Size", "412 MB")]
    for i, (k, v) in enumerate(rows):
        y = 34 + i * 18
        s += f'<text x="136" y="{y}" font-size="7" fill="#8B9096">{k}</text><text x="232" y="{y}" text-anchor="end" font-size="7.6" font-weight="700" fill="{INK}">{v}</text>'
        if i < 4:
            s += f'<line x1="136" x2="232" y1="{y + 6}" y2="{y + 6}" stroke="#EEF0F2"></line>'
    return s + '<circle cx="236" cy="18" r="8" fill="url(#g_video)"></circle><text x="236" y="21.5" text-anchor="middle" font-size="10" font-weight="800" fill="#fff">i</text>'


def images_to_gif():
    s = photo(18, 48, 64, 46, rot=-8) + photo(34, 36, 64, 46, rot=2) + photo(50, 24, 64, 46, rot=10)
    s += arrow(124, 62, 148, 64)
    s += ('<rect x="158" y="34" width="76" height="58" rx="12" fill="url(#g_images)" filter="url(#f_sh)"></rect>'
          '<text x="196" y="69" text-anchor="middle" font-size="18" font-weight="800" fill="#fff" letter-spacing="1">GIF</text>'
          '<path d="M176 82 A15 6 0 1 0 216 82" fill="none" stroke="#fff" stroke-opacity=".75" stroke-width="1.6"></path>')
    return s + sparkle(238, 28, 4.5, CAT["images"]["c"])


def compress_audio():
    return (audio_card(18, 30, 112, 66) + chip(74, 104, "64 MB") + arrow(136, 62, 160, 66)
            + audio_card(168, 46, 70, 44, ext="M4A", ring=True) + chip(203, 100, "9 MB", "green"))


def merge_audio():
    s = audio_card(18, 18, 70, 34) + audio_card(18, 56, 70, 34) + audio_card(18, 94, 70, 34)
    s += ('<path d="M94 35 C120 35 124 68 146 70" fill="none" stroke="#9AA2AA" stroke-width="1.6" stroke-dasharray="3 3"></path>'
          '<path d="M94 111 C120 111 124 72 146 70" fill="none" stroke="#9AA2AA" stroke-width="1.6" stroke-dasharray="3 3"></path>'
          '<path d="M94 73 H146" fill="none" stroke="#9AA2AA" stroke-width="1.6" stroke-dasharray="3 3"></path><path d="M142 66 L147 70 L142 74" fill="none" stroke="#9AA2AA" stroke-width="1.8" stroke-linecap="round"></path>')
    return s + audio_card(154, 44, 88, 54, ext="M4A", ring=True)


def sub_card(x, y, w, h, ext, ring=False, mono=True):
    s = doc(x, y, w, h, "video", lines=0, header=False, ring=ring)
    rows, y0 = range(3), y + 14
    pid = next_photo()
    if pid:
        s += pic(x + 6, y + 6, w - 18, 34, pid, rx=3)
        s += f'<rect x="{x + 14}" y="{y + 31}" width="{w - 34}" height="6" rx="2" fill="#000" fill-opacity=".6"></rect><rect x="{x + 18}" y="{y + 33}" width="{w - 42}" height="2" rx="1" fill="#fff"></rect>'
        rows, y0 = range(1), y + 54
    for i in rows:
        yy = y0 + i * 22
        s += f'<text x="{x + 7}" y="{yy}" font-size="5.6" font-family="ui-monospace, Menlo, monospace" fill="{CAT["video"]["c"]}">00:0{i}:1{i},000 →</text>'
        s += f'<rect x="{x + 7}" y="{yy + 4}" width="{w * .7:.1f}" height="2.6" rx="1.3" fill="#C9CED3"></rect><rect x="{x + 7}" y="{yy + 9}" width="{w * .5:.1f}" height="2.6" rx="1.3" fill="#C9CED3"></rect>'
    return s + badge(x + w - len(ext) * 6.2 - 14, y + h - 17, ext, "video", green=ring)


def convert_subtitles():
    return sub_card(34, 26, 74, 92, "SRT") + arrow(116, 70, 142, 70) + sub_card(152, 26, 74, 92, "VTT", ring=True)


def shift_subtitles():
    c = CAT["video"]["c"]
    pid = next_photo()
    if pid:
        s = video(16, 36, 86, 62, prog=.45)
        s += '<rect x="28" y="74" width="62" height="10" rx="2.5" fill="#000" fill-opacity=".62"></rect><text x="59" y="81.5" text-anchor="middle" font-size="6.5" font-weight="700" fill="#fff">See you there!</text>'
        s += '<rect x="112" y="34" width="130" height="20" rx="5" fill="#fff" filter="url(#f_sh)"></rect><rect x="112" y="84" width="130" height="20" rx="5" fill="#fff" filter="url(#f_sh)"></rect>'
        for i, x in enumerate([118, 150, 186, 214]):
            w = [24, 26, 20, 16][i]
            s += f'<rect x="{x}" y="38" width="{w}" height="12" rx="3" fill="#D3D8DD"></rect>'
            s += f'<rect x="{x + 8}" y="88" width="{w}" height="12" rx="3" fill="{c}"></rect>'
            s += f'<path d="M{x + 10} 56 L{x + 18} 82" stroke="#9AA2AA" stroke-width="1.2" stroke-dasharray="2 2"></path>'
        return s + chip(177, 116, "+1.5 s", "green") + '<text x="112" y="27" font-size="8" font-weight="700" fill="#8B9096">Before</text><text x="112" y="77" font-size="8" font-weight="700" fill="#15803D">After</text>'
    s = '<rect x="18" y="34" width="224" height="20" rx="5" fill="#fff" filter="url(#f_sh)"></rect><rect x="18" y="84" width="224" height="20" rx="5" fill="#fff" filter="url(#f_sh)"></rect>'
    for i, x in enumerate([28, 86, 150, 200]):
        s += f'<rect x="{x}" y="38" width="{[40, 50, 36, 30][i]}" height="12" rx="3" fill="#D3D8DD"></rect>'
        s += f'<rect x="{x + 16}" y="88" width="{[40, 50, 36, 30][i]}" height="12" rx="3" fill="{c}"></rect>'
        s += f'<path d="M{x + 18} 56 L{x + 30} 82" stroke="#9AA2AA" stroke-width="1.2" stroke-dasharray="2 2"></path>'
    s += chip(130, 114, "+1.5 s", "green") + '<text x="18" y="27" font-size="8" font-weight="700" fill="#8B9096">Before</text><text x="18" y="77" font-size="8" font-weight="700" fill="#15803D">After</text>'
    return s


def watermark():
    cid = uid("wm")
    s = photo(40, 16, 180, 110)
    s += f'<clipPath id="{cid}"><rect x="43" y="19" width="174" height="104" rx="4"></rect></clipPath><g clip-path="url(#{cid})">'
    for r in range(4):
        for k in range(4):
            s += f'<text x="{30 + k * 56 + (r % 2) * 28}" y="{36 + r * 28}" transform="rotate(-24 {30 + k * 56} {36 + r * 28})" font-size="10" font-weight="800" fill="#fff" fill-opacity=".55">© Studio</text>'
    s += '</g>'
    return s + chip(190, 116, "Watermarked", "green")


def crop_images():
    c = CAT["images"]["c"]
    s = photo(30, 18, 150, 104)
    s += '<rect x="33" y="21" width="40" height="98" fill="#000" fill-opacity=".38"></rect><rect x="137" y="21" width="40" height="98" fill="#000" fill-opacity=".38"></rect>'
    s += f'<rect x="73" y="21" width="64" height="98" fill="none" stroke="#fff" stroke-width="2"></rect>'
    for (x, y, dx, dy) in [(73, 21, 1, 1), (137, 21, -1, 1), (73, 119, 1, -1), (137, 119, -1, -1)]:
        s += f'<path d="M{x} {y + dy * 10} V{y} H{x + dx * 10}" fill="none" stroke="{c}" stroke-width="3.5" stroke-linecap="round"></path>'
    return s + chip(212, 48, "4:5") + chip(212, 78, "1080 × 1350", "green")


def rotate_images():
    s = photo(28, 30, 62, 84, rot=-90)
    s += '<path d="M104 46 a26 26 0 0 1 30 4" fill="none" stroke="#9AA2AA" stroke-width="1.8" stroke-dasharray="3 3"></path><path d="M130 44 l5 6 l-7 1" fill="none" stroke="#9AA2AA" stroke-width="1.8" stroke-linecap="round"></path>'
    s += photo(146, 22, 92, 66, ring=True)
    return s + chip(192, 100, "Lossless", "green")


def combine_images():
    s = photo(20, 22, 58, 44, rot=-6) + photo(26, 76, 58, 44, rot=5)
    s += arrow(96, 70, 120, 70)
    s += '<rect x="128" y="30" width="112" height="80" rx="8" fill="#fff" filter="url(#f_sh)"></rect>'
    s += photo(133, 35, 50, 70) + photo(185, 35, 50, 70, dusk=True)
    s += '<rect x="125.5" y="27.5" width="117" height="85" rx="10" fill="none" stroke="url(#g_green)" stroke-width="2"></rect>'
    return s + chip(184, 120, "Side by side", "green")


def redact_pdf():
    s = doc(40, 14, 96, 116, lines=0, header=False)
    pid = next_photo()
    if pid:
        s += pic(98, 24, 28, 34, pid, rx=2)
    for i in range(8):
        y = 30 + i * 11
        w = [62, 50, 66, 40, 58, 64, 44, 56][i]
        if pid and i < 3:
            w = min(w, 40)
        if i in (2, 5):
            s += f'<rect x="52" y="{y - 3}" width="{w}" height="8" rx="1.5" fill="#15181B"></rect>'
        else:
            s += f'<rect x="52" y="{y}" width="{w}" height="2.6" rx="1.3" fill="{LINE}"></rect>'
    s += (f'<circle cx="182" cy="56" r="22" fill="#fff" fill-opacity=".8" stroke="url(#g_pdf)" stroke-width="5" filter="url(#f_sh)"></circle>'
          f'<line x1="198" y1="72" x2="214" y2="88" stroke="url(#g_pdf)" stroke-width="7" stroke-linecap="round"></line>'
          f'<text x="182" y="60" text-anchor="middle" font-size="9" font-weight="800" fill="{CAT["pdf"]["c"]}">0 found</text>')
    return s + chip(196, 112, "Text removed", "green")


def fill_forms():
    c = CAT["pdf"]["c"]
    s = doc(28, 14, 92, 116, lines=0, header=False)
    pid = next_photo()
    fw = 44 if pid else 66
    if pid:
        s += pic(88, 28, 24, 30, pid, rx=2)
    for i, (lab, val) in enumerate([("Name", "Ada Park"), ("Date", "12/05/2026"), ("Amount", "$1,240")]):
        y = 38 + i * 26
        s += f'<text x="40" y="{y}" font-size="6.5" fill="#8B9096">{lab}</text><rect x="40" y="{y + 3}" width="{fw}" height="13" rx="2" fill="{c}" fill-opacity=".08" stroke="{c}" stroke-opacity=".5"></rect><text x="44" y="{y + 12}" font-size="7" font-weight="700" fill="{INK}">{val}</text>'
    s += arrow(128, 72, 148, 72)
    s += doc(156, 22, 82, 100, lines=0, ring=True, header=False)
    if pid:
        s += pic(206, 30, 22, 28, pid, rx=2)
    for i, val in enumerate(["Ada Park", "12/05/2026", "$1,240"]):
        y = 46 + i * 22
        s += f'<text x="166" y="{y}" font-size="7" font-weight="700" fill="{INK}">{val}</text><line x1="166" x2="{200 if pid else 222}" y1="{y + 3}" y2="{y + 3}" stroke="#C9CED3"></line>'
    return s + chip(197, 126, "Flattened", "green")


def page_numbers():
    c = CAT["pdf"]["c"]
    s = ""
    for i, x in enumerate([34, 102, 170]):
        s += doc(x, 22, 58, 78, lines=5, ring=i == 2)
        s += f'<text x="{x + 29}" y="94" text-anchor="middle" font-size="8.5" font-weight="800" fill="{c}">{i + 1}</text>'
    return s + chip(130, 112, "Page 1 of 3", "green")


def crop_pdf():
    c = CAT["pdf"]["c"]
    s = doc(56, 12, 100, 120, lines=7)
    s += f'<rect x="70" y="26" width="72" height="92" fill="none" stroke="{c}" stroke-width="1.8" stroke-dasharray="4 3"></rect>'
    for (x, y, dx, dy) in [(70, 26, 1, 1), (142, 26, -1, 1), (70, 118, 1, -1), (142, 118, -1, -1)]:
        s += f'<path d="M{x} {y + dy * 9} V{y} H{x + dx * 9}" fill="none" stroke="{c}" stroke-width="3.2" stroke-linecap="round"></path>'
    return s + chip(206, 56, "Margins") + chip(206, 82, "Trimmed", "green")


def grayscale_pdf():
    cid1, cid2 = uid("gp"), uid("gp")
    s = '<rect x="52" y="14" width="110" height="116" rx="4" fill="#fff" filter="url(#f_sh)"></rect>'
    inner = photo(62, 26, 90, 54) + ''.join(f'<rect x="62" y="{90 + i * 9}" width="{[86, 70, 80][i]}" height="3" rx="1.5" fill="{LINE}"></rect>' for i in range(3))
    s += f'<clipPath id="{cid1}"><path d="M52 14 H122 L92 130 H52 Z"></path></clipPath><g clip-path="url(#{cid1})">{inner}</g>'
    s += f'<clipPath id="{cid2}"><path d="M122 14 H162 V130 H92 Z"></path></clipPath><g clip-path="url(#{cid2})" style="filter: grayscale(1)">{inner}</g>'
    s += '<line x1="122" y1="14" x2="92" y2="130" stroke="#fff" stroke-width="3"></line>'
    return s + chip(208, 56, "Colour") + chip(208, 82, "Grayscale", "green")


def web_to_pdf():
    s = window(18, 24, 120, 92, url="example.com/article")
    s += f'<rect x="28" y="44" width="70" height="6" rx="2" fill="{INK}"></rect>' + photo(28, 56, 50, 34) + ''.join(f'<rect x="84" y="{58 + i * 8}" width="44" height="3" rx="1.5" fill="{LINE}"></rect>' for i in range(4))
    s += f'<rect x="28" y="96" width="100" height="3" rx="1.5" fill="{LINE}"></rect><rect x="28" y="104" width="80" height="3" rx="1.5" fill="{LINE}"></rect>'
    s += arrow(144, 70, 166, 70) + doc(174, 20, 66, 90, ext="PDF", ring=True, lines=6)
    return s


def web_clipper():
    # A busy news page (menu, ad column, banner) becomes a clean article saved as PDF or Markdown.
    ad, adline = "#FFE2B8", "#F3C27E"
    s = window(14, 20, 122, 100, url="example.com/story")
    s += '<rect x="20" y="38" width="110" height="7" rx="2" fill="#EEF0F2"></rect>'
    s += ''.join(f'<rect x="{24 + i * 17}" y="40.5" width="11" height="2" rx="1" fill="#B9C0C6"></rect>' for i in range(6))
    s += f'<rect x="20" y="50" width="25" height="64" rx="3" fill="{ad}"></rect>' + badge(23, 53, "AD", "audio", small=True)
    s += ''.join(f'<rect x="23" y="{68 + i * 7}" width="{[18, 14, 17, 12, 15, 10][i]}" height="2.4" rx="1.2" fill="{adline}"></rect>' for i in range(6))
    s += f'<rect x="50" y="50" width="62" height="5" rx="2" fill="{INK}"></rect>' + photo(50, 59, 44, 28)
    s += ''.join(f'<rect x="98" y="{61 + i * 7}" width="{[30, 26, 28, 22][i]}" height="2.4" rx="1.2" fill="{LINE}"></rect>' for i in range(4))
    s += ''.join(f'<rect x="50" y="{92 + i * 6}" width="{[78, 70][i]}" height="2.4" rx="1.2" fill="{LINE}"></rect>' for i in range(2))
    s += f'<rect x="50" y="105" width="80" height="9" rx="2" fill="{ad}"></rect><rect x="54" y="108.3" width="40" height="2.4" rx="1.2" fill="{adline}"></rect>'
    s += arrow(142, 68, 164, 68)
    s += doc(172, 16, 70, 100, ring=True, lines=7)
    return s + badge(177, 101, "PDF", "pdf", small=True) + badge(201, 101, "MD", "files", small=True)


def download_video():
    s = window(16, 22, 128, 96, url="youtube.com/watch?v=…")
    s += video(25, 38, 110, 66, prog=.62)
    s += f'<rect x="25" y="108" width="74" height="3" rx="1.5" fill="{LINE}"></rect>'
    s += arrow(150, 70, 172, 70)
    s += folder(180, 18, 62, 42, "video", "Downloads")
    s += video(182, 70, 58, 38, ring=True, label="MP4") + chip(211, 116, "1080p", "green")
    return s


def extract_pdf_images():
    s = doc(22, 16, 86, 112, ext="PDF", lines=0, header=False) + photo(32, 28, 66, 44)
    s += ''.join(f'<rect x="32" y="{80 + i * 8}" width="{[64, 50, 58][i]}" height="3" rx="1.5" fill="{LINE}"></rect>' for i in range(3))
    s += arrow(114, 50, 138, 52)
    s += photo(148, 20, 72, 52, rot=-5) + photo(166, 66, 72, 52, ring=True)
    return s + badge(172, 72, "JPG", "images", green=True)


def checksums():
    c = CAT["files"]["c"]
    s = file_icon(28, 30, 54, 70, c, "MOV" if PHOTO["plan"] else "DMG", photo=True)
    s += '<rect x="96" y="26" width="146" height="78" rx="9" fill="#fff" filter="url(#f_sh)"></rect>'
    for i, (k, v) in enumerate([("SHA-256", "9f2c 41e8 77ab 03d1"), ("Expected", "9f2c 41e8 77ab 03d1")]):
        y = 44 + i * 26
        s += f'<text x="106" y="{y}" font-size="7" fill="#8B9096">{k}</text><text x="106" y="{y + 12}" font-size="8" font-weight="700" font-family="ui-monospace, Menlo, monospace" fill="{INK}">{v}</text>'
    s += '<circle cx="226" cy="44" r="9" fill="url(#g_green)"></circle><path d="M221.5 44 l3 3 l6 -6" fill="none" stroke="#fff" stroke-width="2" stroke-linecap="round" stroke-linejoin="round"></path>'
    return s + chip(169, 114, "Match", "green")


def split_join():
    c = CAT["files"]["c"]
    s = file_icon(22, 26, 64, 84, c, "ZIP", photo=True) + chip(54, 118, "2.4 GB")
    s += arrow(94, 66, 118, 66)
    for i in range(3):
        s += file_icon(128 + i * 38, 36 + (i % 2) * 8, 32, 46, c, f".00{i + 1}")
    return s + chip(184, 110, "Under 1 GB each", "green")


def fix_dates():
    s = photo(22, 28, 92, 68)
    s += '<rect x="134" y="22" width="92" height="92" rx="12" fill="#fff" filter="url(#f_sh)"></rect>'
    s += '<path d="M134 34 a12 12 0 0 1 12 -12 h68 a12 12 0 0 1 12 12 v10 h-92 z" fill="url(#g_files)"></path>'
    s += '<text x="180" y="40" text-anchor="middle" font-size="9" font-weight="800" fill="#fff">MAY 2024</text>'
    s += f'<text x="180" y="82" text-anchor="middle" font-size="32" font-weight="800" fill="{INK}">12</text>'
    s += '<text x="180" y="104" text-anchor="middle" font-size="7.5" fill="#8B9096" text-decoration="line-through">was 3 Jan 2026</text>'
    return s + chip(68, 106, "From EXIF", "green")


def organize_files():
    s = ""
    pos = [(22, 22, -10, "images"), (44, 50, 8, "video"), (24, 80, -4, "pdf"), (58, 92, 12, "audio"), (66, 20, 6, "images")]
    for x, y, r, cat in pos:
        s += f'<g transform="rotate({r} {x + 13} {y + 17})">{file_icon(x, y, 26, 34, CAT[cat]["c"], {"images": "JPG", "video": "MOV", "pdf": "PDF", "audio": "M4A"}[cat], photo=cat in ("images", "video"))}</g>'
    s += arrow(104, 70, 128, 70)
    for i, (cat, lab) in enumerate([("images", "Images"), ("video", "Videos"), ("pdf", "Docs")]):
        s += folder(140, 16 + i * 38, 96, 32, cat, lab)
    return s


def merge_csv():
    c = CAT["files"]["c"]
    s = table(18, 20, 76, 46, 4, 3, c) + table(18, 76, 76, 46, 4, 3, c)
    s += ('<path d="M100 43 C122 43 124 68 144 70" fill="none" stroke="#9AA2AA" stroke-width="1.6" stroke-dasharray="3 3"></path>'
          '<path d="M100 99 C122 99 124 72 144 70" fill="none" stroke="#9AA2AA" stroke-width="1.6" stroke-dasharray="3 3"></path>'
          '<path d="M140 66 L145 70 L140 74" fill="none" stroke="#9AA2AA" stroke-width="1.8" stroke-linecap="round"></path>')
    s += table(152, 26, 88, 86, 7, 3, c)
    if PHOTO["plan"]:
        rh = 86 / 7
        for r in range(1, 7):
            s += f'<rect x="153" y="{26 + r * rh + .5:.1f}" width="28" height="{rh - 1:.1f}" fill="#fff"></rect>' + pic(160, 26 + r * rh + 1.5, rh - 3, rh - 3, next_photo(), rx=2)
    s += '<rect x="149.5" y="23.5" width="93" height="91" rx="8" fill="none" stroke="url(#g_green)" stroke-width="2"></rect>'
    return s + badge(206, 116, "CSV", "files", green=True)


def make_clips():
    """A wide video with a 9:16 box on the speaker, turned into vertical clips with captions."""
    c = CAT["video"]["c"]
    pid = next_photo()
    # The wide source video: the portrait photo set so the face sits in a landscape frame.
    vid = uid("mv")
    s = ('<rect x="12" y="34" width="120" height="74" rx="7" fill="#1F2328" filter="url(#f_sh)"></rect>'
         f'<clipPath id="{vid}"><rect x="15" y="37" width="114" height="62" rx="4.5"></rect></clipPath><g clip-path="url(#{vid})">')
    if pid:
        s += ('<rect x="15" y="37" width="114" height="62" fill="#5A4A48"></rect>'
              f'<image href="{photo_uri(pid)}" x="15" y="12" width="114" height="171" preserveAspectRatio="xMidYMid slice"></image>')
    else:
        s += scene(15, 37, 114, 62, dusk=True, person=(72, 1.3))
    s += ('</g>'
          '<rect x="15" y="37" width="43" height="62" fill="#000" fill-opacity=".45"></rect>'
          '<rect x="93" y="37" width="36" height="62" fill="#000" fill-opacity=".45"></rect>'
          f'<rect x="58" y="37" width="35" height="62" fill="none" stroke="{c}" stroke-width="2.2"></rect>'
          '<line x1="19" y1="103" x2="125" y2="103" stroke="#fff" stroke-opacity=".25" stroke-width="2" stroke-linecap="round"></line>'
          f'<line x1="40" y1="103" x2="62" y2="103" stroke="{c}" stroke-width="2.6" stroke-linecap="round"></line>'
          f'<line x1="84" y1="103" x2="104" y2="103" stroke="{c}" stroke-width="2.6" stroke-linecap="round"></line>')
    s += chip(72, 114, "16:9 talk")
    s += arrow(137, 70, 153, 70)

    def phone(x, y, w, h, rot, words, hi, ring=False, label=None):
        pc = uid("mp")
        t = f' transform="rotate({rot} {x + w / 2} {y + h / 2})"' if rot else ""
        ringe = f'<rect x="{x - 2.5}" y="{y - 2.5}" width="{w + 5}" height="{h + 5}" rx="10" fill="none" stroke="url(#g_green)" stroke-width="2"></rect>' if ring else ""
        out = (f'<g{t}>{ringe}<rect x="{x}" y="{y}" width="{w}" height="{h}" rx="8" fill="#1F2328" filter="url(#f_sh)"></rect>'
               f'<clipPath id="{pc}"><rect x="{x + 2.5}" y="{y + 2.5}" width="{w - 5}" height="{h - 5}" rx="6"></rect></clipPath><g clip-path="url(#{pc})">')
        if pid:
            out += f'<image href="{photo_uri(pid)}" x="{x - 6}" y="{y - 4}" width="{w + 12}" height="{(w + 12) * 1.5:.1f}" preserveAspectRatio="xMidYMid slice"></image>'
        else:
            out += scene(x + 2.5, y + 2.5, w - 5, h - 5, dusk=True, person=(x + w / 2, 1.2))
        out += '</g>'
        # Caption: bold white words with a dark outline, the spoken one in yellow.
        cy = y + h * .66
        fs = 6.4
        line = ""
        for k, word in enumerate(words):
            fill = "#FFD31A" if k == hi else "#fff"
            line += f'<tspan fill="{fill}">{word}{" " if k < len(words) - 1 else ""}</tspan>'
        out += (f'<text x="{x + w / 2}" y="{cy:.1f}" text-anchor="middle" font-size="{fs}" font-weight="900" '
                f'stroke="#111" stroke-width="1.6" paint-order="stroke" letter-spacing=".2">{line}</text>')
        out += (f'<rect x="{x + w / 2 - 7}" y="{y + 4.5}" width="14" height="3" rx="1.5" fill="#1F2328"></rect>')
        if label:
            out += badge(x + 5, y + h - 15, label, "video", small=True)
        return out + "</g>"

    s += phone(159, 24, 43, 80, -6, ["HEY", "THERE"], 0, label="0:32")
    s += phone(205, 30, 43, 80, 5, ["THIS", "IS", "IT"], 1, ring=True, label="0:41")
    s += chip(204, 120, "2 clips", "green")
    return s + sparkle(246, 20, 4.5, c) + sparkle(152, 30, 3.2, c)

def edit_audio_tags():
    """A song with messy tags becomes one with title, artist, album and cover art filled in."""
    c = CAT["audio"]["c"]
    s = audio_card(16, 44, 86, 52, ext="MP3") + arrow(108, 70, 128, 70)
    s += '<rect x="136" y="18" width="108" height="104" rx="9" fill="#fff" filter="url(#f_sh)"></rect>'
    s += '<rect x="133.5" y="15.5" width="113" height="109" rx="11" fill="none" stroke="url(#g_green)" stroke-width="2"></rect>'
    pid = next_photo()
    s += pic(145, 27, 34, 34, pid, rx=4) if pid else f'<rect x="145" y="27" width="34" height="34" rx="4" fill="url(#g_audio)"></rect>'
    s += f'<rect x="186" y="31" width="48" height="5" rx="2" fill="{INK}"></rect><rect x="186" y="42" width="36" height="3.5" rx="1.7" fill="{c}"></rect>'
    s += f'<rect x="186" y="51" width="42" height="3" rx="1.5" fill="{LINE}"></rect>'
    for i, (label, w) in enumerate([("TITLE", 52), ("ARTIST", 40), ("ALBUM", 46), ("TRACK", 14)]):
        y = 72 + i * 11
        s += f'<text x="145" y="{y + 3.5}" font-size="5.4" font-weight="800" fill="#9AA2AA" letter-spacing=".3">{label}</text>'
        s += f'<rect x="176" y="{y - 1}" width="60" height="7" rx="2" fill="#F3F4F6"></rect><rect x="179" y="{y + 1.4}" width="{w}" height="2.4" rx="1.2" fill="#8B9096"></rect>'
    return s + sparkle(240, 12, 4, c)


def ringtone_maker():
    """The liveliest 30 seconds of a song, faded in and out, become an iPhone ringtone."""
    c = CAT["audio"]["c"]
    s = '<rect x="14" y="40" width="130" height="60" rx="8" fill="#fff" filter="url(#f_sh)"></rect>'
    s += wave(22, 52, 114, 36, "#D5D9DD", n=22, seed=3)
    s += f'<rect x="62" y="46" width="44" height="48" rx="4" fill="{c}" fill-opacity=".14" stroke="{c}" stroke-width="1.6"></rect>'
    s += wave(64, 52, 40, 36, c, n=8, seed=5)
    s += chip(84, 106, "0:30") + arrow(150, 70, 170, 70)
    s += ('<rect x="176" y="14" width="58" height="112" rx="11" fill="#1F2328" filter="url(#f_sh)"></rect>'
          '<rect x="173.5" y="11.5" width="63" height="117" rx="13" fill="none" stroke="url(#g_green)" stroke-width="2"></rect>'
          '<rect x="180" y="18" width="50" height="104" rx="8" fill="#FFF6E5"></rect>'
          '<rect x="198" y="21" width="14" height="3" rx="1.5" fill="#1F2328"></rect>')
    s += (f'<circle cx="205" cy="58" r="17" fill="url(#g_audio)"></circle>'
          '<path d="M198 64 v-8 a7 7 0 0 1 14 0 v8 l2 2 h-18 z M203 69 h4" fill="none" stroke="#fff" stroke-width="1.8" stroke-linejoin="round" stroke-linecap="round"></path>')
    s += f'<rect x="188" y="84" width="34" height="4" rx="2" fill="{INK}"></rect><rect x="192" y="93" width="26" height="3" rx="1.5" fill="{LINE}"></rect>'
    return s + badge(190, 104, "M4R", "audio", small=True) + sparkle(244, 24, 4, c)


def text_to_speech():
    """A document read aloud by the Mac's voice into an M4A."""
    c = CAT["audio"]["c"]
    s = doc(18, 20, 74, 100, "audio", lines=7, ext="DOCX")
    s += arrow(98, 70, 118, 70)
    s += (f'<circle cx="142" cy="70" r="20" fill="url(#g_audio)" filter="url(#f_sh)"></circle>'
          '<path d="M131 66 v8 h5 l6 5 v-18 l-6 5 z" fill="#fff"></path>'
          '<path d="M146 65 a6 6 0 0 1 0 10 M149.5 61.5 a11 11 0 0 1 0 17" fill="none" stroke="#fff" stroke-width="1.8" stroke-linecap="round"></path>')
    s += arrow(166, 70, 180, 70, lift=8)
    s += audio_card(186, 44, 58, 52, ext="M4A", ring=True)
    return s + sparkle(160, 38, 4, c) + sparkle(122, 104, 3, c)


def make_audiobook():
    """Chapters from a document and recordings, joined into one M4B audiobook."""
    c = CAT["audio"]["c"]
    s = doc(14, 14, 50, 66, "audio", lines=4, ext="EPUB", rot=-4)
    s += audio_card(16, 86, 62, 36, ext="MP3")
    s += ('<path d="M70 48 C96 48 100 68 122 70" fill="none" stroke="#9AA2AA" stroke-width="1.6" stroke-dasharray="3 3"></path>'
          '<path d="M84 104 C104 104 104 72 122 70" fill="none" stroke="#9AA2AA" stroke-width="1.6" stroke-dasharray="3 3"></path>'
          '<path d="M118 66 L123 70 L118 74" fill="none" stroke="#9AA2AA" stroke-width="1.8" stroke-linecap="round"></path>')
    s += '<rect x="130" y="16" width="112" height="108" rx="9" fill="#fff" filter="url(#f_sh)"></rect>'
    s += '<rect x="127.5" y="13.5" width="117" height="113" rx="11" fill="none" stroke="url(#g_green)" stroke-width="2"></rect>'
    pid = next_photo()
    s += pic(138, 24, 40, 40, pid, rx=4) if pid else '<rect x="138" y="24" width="40" height="40" rx="4" fill="url(#g_audio)"></rect>'
    s += f'<rect x="185" y="30" width="48" height="5" rx="2" fill="{INK}"></rect><rect x="185" y="41" width="32" height="3.5" rx="1.7" fill="{c}"></rect>'
    s += badge(185, 50, "M4B", "audio", small=True)
    for i, w in enumerate([58, 46, 52, 40]):
        y = 74 + i * 11
        s += f'<circle cx="142" cy="{y + 1.5}" r="2.4" fill="{c if i == 1 else "#C9CED3"}"></circle>'
        s += f'<rect x="149" y="{y}" width="{w}" height="3" rx="1.5" fill="{INK if i == 1 else "#C9CED3"}"></rect>'
        s += f'<rect x="216" y="{y}" width="16" height="3" rx="1.5" fill="{LINE}"></rect>'
    return s + sparkle(248, 12, 4, c)


def snip_screen():
    c = CAT["images"]["c"]
    red = "#FF3B30"
    pid = next_photo()
    # The screen: a window with a region being dragged out, the rest dimmed.
    s = window(16, 18, 130, 98)
    s += pic(19, 33, 124, 80, pid, rx=4) if pid else scene(19, 33, 124, 80)
    sx, sy, sw, sh = 54, 48, 66, 44
    s += (f'<path d="M19 33 h124 v80 h-124 z M{sx} {sy} v{sh} h{sw} v-{sh} z" fill="#000" fill-opacity=".38" fill-rule="evenodd"></path>'
          f'<rect x="{sx}" y="{sy}" width="{sw}" height="{sh}" fill="none" stroke="#fff" stroke-width="1.4" stroke-dasharray="4 3"></rect>')
    for (x, y, dx, dy) in [(sx, sy, 1, 1), (sx + sw, sy, -1, 1), (sx, sy + sh, 1, -1), (sx + sw, sy + sh, -1, -1)]:
        s += f'<path d="M{x} {y + dy * 8} V{y} H{x + dx * 8}" fill="none" stroke="{c}" stroke-width="3" stroke-linecap="round"></path>'
    cx, cy = sx + sw + 6, sy + sh + 6
    s += (f'<path d="M{cx - 6} {cy} h12 M{cx} {cy - 6} v12" stroke="#fff" stroke-width="3.2" stroke-linecap="round"></path>'
          f'<path d="M{cx - 6} {cy} h12 M{cx} {cy - 6} v12" stroke="{INK}" stroke-width="1.4" stroke-linecap="round"></path>')
    s += chip(81, 121, "Region")
    s += arrow(150, 64, 166, 66)
    # The snip, marked up: a box, an arrow, and pinned on top.
    s += '<rect x="172" y="34" width="72" height="54" rx="6" fill="#fff" filter="url(#f_sh)"></rect>'
    s += pic(175, 37, 66, 48, pid, rx=4) if pid else scene(175, 37, 66, 48)
    s += f'<rect x="204" y="44" width="30" height="20" rx="2" fill="none" stroke="{red}" stroke-width="2"></rect>'
    s += (f'<path d="M184 78 L199 63" stroke="{red}" stroke-width="2.2" stroke-linecap="round"></path>'
          f'<path d="M202 60 L193.5 62.5 L199.5 68.5 Z" fill="{red}"></path>')
    s += '<rect x="169.5" y="31.5" width="77" height="59" rx="8" fill="none" stroke="url(#g_green)" stroke-width="2"></rect>'
    s += (f'<circle cx="244" cy="32" r="8" fill="url(#g_images)" filter="url(#f_sh)"></circle>'
          f'<path d="M241 29 l6 0 l-1 3 l2 2 l-8 0 l2 -2 z M244 34 v4" fill="#fff" stroke="#fff" stroke-width="1" stroke-linejoin="round" stroke-linecap="round"></path>')
    return s + chip(208, 100, "Copied", "green")



def caption_text(cx, y, text, fs=6.4):
    """Burned-in subtitle: white letters with a dark outline."""
    return (f'<text x="{cx}" y="{y}" text-anchor="middle" font-size="{fs}" font-weight="800" fill="#fff" '
            f'stroke="#111" stroke-width="1.5" paint-order="stroke">{text}</text>')


def burn_subtitles():
    """An SRT file going into a video, coming out with the words drawn on the picture."""
    s = sub_card(16, 24, 70, 92, "SRT")
    s += arrow(94, 70, 118, 70)
    s += video(126, 26, 118, 76, ring=True, label="MP4", prog=.55)
    s += caption_text(185, 84, "See you all there!")
    return s + chip(185, 112, "Burned in", "green") + sparkle(246, 18, 4.2, CAT["video"]["c"])


def merge_videos():
    """Three clips of different shapes joined into one video, the tall one with bars."""
    c = CAT["video"]["c"]
    a, b, d = next_photo(), next_photo(), next_photo()
    if a:
        PHOTO["i"] -= 3
    s = video(14, 18, 64, 40, prog=1)
    s += f'<text x="88" y="42" text-anchor="middle" font-size="13" font-weight="800" fill="#9AA2AA">+</text>'
    s += video(98, 10, 32, 54, prog=1)
    s += f'<text x="140" y="42" text-anchor="middle" font-size="13" font-weight="800" fill="#9AA2AA">+</text>'
    s += video(150, 18, 64, 40, prog=1)
    s += arrow(222, 40, 226, 76, lift=-10)
    # The merged video: three parts in one frame, the tall clip with black bars.
    x, y, w, h = 18, 78, 186, 46
    seg = (w - 6) / 3
    s += f'<rect x="{x - 2.5}" y="{y - 2.5}" width="{w + 5}" height="{h + 5}" rx="9.5" fill="none" stroke="url(#g_green)" stroke-width="2"></rect>'
    s += f'<rect x="{x}" y="{y}" width="{w}" height="{h}" rx="7" fill="#1F2328" filter="url(#f_sh)"></rect>'
    for k, pid in enumerate((a, b, d)):
        sx = x + 3 + k * seg
        if k == 1:
            inner = 18
            if pid:
                s += pic(sx + (seg - inner) / 2, y + 3, inner, h - 15, pid, rx=1)
            else:
                s += f'<rect x="{sx + (seg - inner) / 2:.1f}" y="{y + 3}" width="{inner}" height="{h - 15}" fill="url(#g_dusk)"></rect>'
        elif pid:
            s += pic(sx + .5, y + 3, seg - 1, h - 15, pid, rx=2)
        else:
            s += f'<rect x="{sx + .5:.1f}" y="{y + 3}" width="{seg - 1:.1f}" height="{h - 15}" rx="2" fill="url(#g_dusk)"></rect>'
    for k in (1, 2):
        lx = x + 3 + k * seg
        s += f'<line x1="{lx:.1f}" y1="{y + 1}" x2="{lx:.1f}" y2="{y + h - 11}" stroke="{c}" stroke-width="1.6"></line>'
    s += (f'<line x1="{x + 7}" y1="{y + h - 5.5}" x2="{x + w - 7}" y2="{y + h - 5.5}" stroke="#fff" stroke-opacity=".25" stroke-width="2" stroke-linecap="round"></line>'
          f'<line x1="{x + 7}" y1="{y + h - 5.5}" x2="{x + 7 + (w - 14) * .4:.1f}" y2="{y + h - 5.5}" stroke="{c}" stroke-width="2" stroke-linecap="round"></line>')
    return s + chip(232, 112, "1 video", "green")


def change_speed():
    """The same ride, played twice as fast: shorter, with motion lines and a 2x badge."""
    c = CAT["video"]["c"]
    s = video(14, 32, 100, 64, prog=.3) + chip(64, 104, "1:00")
    s += arrow(120, 64, 140, 64)
    s += ''.join(f'<line x1="{150 + k * 3}" y1="{48 + k * 12}" x2="{160 + k * 3}" y2="{48 + k * 12}" stroke="{c}" stroke-width="2" stroke-linecap="round" stroke-opacity="{.9 - k * .25:.2f}"></line>' for k in range(3))
    s += video(168, 36, 76, 52, ring=True, prog=.6)
    s += ('<rect x="214" y="22" width="34" height="20" rx="10" fill="url(#g_video)" filter="url(#f_sh)"></rect>'
          '<text x="231" y="36" text-anchor="middle" font-size="11" font-weight="800" fill="#fff">2×</text>')
    return s + chip(206, 98, "0:30", "green") + sparkle(20, 24, 3.6, c)


def replace_audio():
    """A video and a song going in; the video comes out with the new sound under it."""
    a = CAT["audio"]["c"]
    s = video(14, 16, 92, 56, prog=.4)
    s += ('<circle cx="98" cy="22" r="8" fill="#fff" filter="url(#f_sh)"></circle>'
          f'<path d="M93 20 v4 h2.5 l3 2.5 v-9 l-3 2.5 z M100.5 19.5 l4 5 M104.5 19.5 l-4 5" fill="none" stroke="{INK}" stroke-width="1.2" stroke-linejoin="round" stroke-linecap="round"></path>')
    s += audio_card(14, 82, 92, 42)
    s += arrow(112, 70, 136, 66)
    s += video(144, 28, 98, 60, ring=True, label="MP4", prog=.55)
    s += wave(150, 94, 86, 16, a, n=18, seed=3)
    s += ('<circle cx="236" cy="30" r="9" fill="url(#g_audio)" filter="url(#f_sh)"></circle>'
          '<path d="M233.5 34 v-7.5 l6 -1.5 v7.5" fill="none" stroke="#fff" stroke-width="1.4" stroke-linecap="round" stroke-linejoin="round"></path>'
          '<circle cx="232" cy="34" r="1.8" fill="#fff"></circle><circle cx="238" cy="32.5" r="1.8" fill="#fff"></circle>')
    return s + chip(193, 118, "New sound", "green")


def gif_to_video():
    s = ('<rect x="22" y="32" width="80" height="62" rx="12" fill="url(#g_video)" filter="url(#f_sh)"></rect>'
         '<text x="62" y="68" text-anchor="middle" font-size="19" font-weight="800" fill="#fff" letter-spacing="1">GIF</text>'
         '<path d="M42 80 A16 6 0 1 0 82 80" fill="none" stroke="#fff" stroke-opacity=".75" stroke-width="1.6"></path>'
         '<path d="M79 77 L82 80 L78 82" fill="none" stroke="#fff" stroke-opacity=".75" stroke-width="1.6" stroke-linecap="round"></path>')
    s += chip(62, 104, "8.4 MB") + arrow(110, 62, 136, 64)
    s += video(146, 34, 92, 60, prog=.55, ring=True, label="MP4") + chip(192, 104, "640 KB", "green")
    return s + sparkle(242, 26, 4.5, CAT["video"]["c"])


def fix_audio_sync():
    a = CAT["audio"]["c"]
    s = video(12, 38, 86, 58, prog=.45)
    cid = uid("fa")
    s += ('<rect x="108" y="20" width="134" height="26" rx="5" fill="#1F2328" filter="url(#f_sh)"></rect>'
          f'<clipPath id="{cid}"><rect x="111" y="23" width="128" height="20" rx="3"></rect></clipPath><g clip-path="url(#{cid})">')
    for i in range(4):
        s += f'<g>{scene(111 + i * 32, 23, 31, 20, dusk=i % 2 == 0)}</g>'
    s += '</g>'
    s += '<rect x="108" y="56" width="134" height="22" rx="5" fill="#fff" filter="url(#f_sh)"></rect>' + wave(134, 60, 104, 14, "#C9CED3", n=13)
    s += ('<rect x="108" y="88" width="134" height="22" rx="5" fill="#fff" filter="url(#f_sh)"></rect>'
          '<rect x="105.5" y="85.5" width="139" height="27" rx="7.5" fill="none" stroke="url(#g_green)" stroke-width="2"></rect>' + wave(116, 92, 104, 14, a, n=13))
    s += '<line x1="116" y1="16" x2="116" y2="114" stroke="#15803D" stroke-width="1.3" stroke-dasharray="3 3"></line>'
    s += '<path d="M134 81 L120 85 M124 81.5 L120 85 L124 88" fill="none" stroke="#9AA2AA" stroke-width="1.5" stroke-linecap="round" stroke-linejoin="round"></path>'
    return s + chip(175, 120, "Sound 0.2 s earlier", "green")


def loop_video():
    s = video(14, 42, 72, 46, prog=1) + chip(50, 98, "0:10") + arrow(92, 64, 110, 64)
    for i in range(3):
        s += video(118 + i * 42, 46, 38, 36, prog=1)
    s += '<rect x="114.5" y="42.5" width="129" height="43" rx="9" fill="none" stroke="url(#g_green)" stroke-width="2"></rect>'
    s += ('<path d="M138 38 C150 18 210 18 222 38" fill="none" stroke="#9AA2AA" stroke-width="1.6" stroke-dasharray="3 3" stroke-linecap="round"></path>'
          '<path d="M216 35 L222 38 L224 31.5" fill="none" stroke="#9AA2AA" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round"></path>')
    return s + chip(179, 98, "0:30 · 3 times", "green") + sparkle(28, 28, 3.5, CAT["video"]["c"])


def extract_subtitles():
    s = video(14, 32, 106, 70, prog=.4, label="CC")
    s += ('<rect x="32" y="78" width="70" height="10" rx="2.5" fill="#000" fill-opacity=".62"></rect>'
          '<text x="67" y="85.5" text-anchor="middle" font-size="6.5" font-weight="700" fill="#fff">Where are we?</text>')
    s += arrow(126, 66, 148, 66)
    s += sub_card(156, 20, 76, 96, "SRT", ring=True)
    return s + chip(194, 122, "English", "green")


def translate_subtitles():
    c = CAT["video"]["c"]

    def card(x, y, lang, cues, ring=False):
        out = doc(x, y, 86, 100, "video", lines=0, header=False, ring=ring)
        for i, (t, words) in enumerate(cues):
            yy = y + 20 + i * 36
            out += (f'<text x="{x + 8}" y="{yy}" font-size="5.6" font-family="ui-monospace, Menlo, monospace" fill="{c}">{t} →</text>'
                    f'<text x="{x + 8}" y="{yy + 13}" font-size="8.4" font-weight="700" fill="{INK}">{words}</text>')
        return out + badge(x + 86 - len(lang) * 6.2 - 14, y + 100 - 17, lang, "video", green=ring)

    s = card(16, 18, "EN", [("00:01:12,400", "Good morning!"), ("00:01:15,050", "Coffee?")])
    s += card(158, 18, "FR", [("00:01:12,400", "Bonjour !"), ("00:01:15,050", "Un café ?")], ring=True)
    s += ('<path d="M114 44 h32 a8 8 0 0 1 8 8 v12 a8 8 0 0 1 -8 8 h-20 l-8 7 v-7 h-4 a8 8 0 0 1 -8 -8 v-12 a8 8 0 0 1 8 -8 z" fill="url(#g_video)" filter="url(#f_sh)"></path>'
          '<text x="130" y="61.5" text-anchor="middle" font-size="10" font-weight="800" fill="#fff">A→Á</text>')
    s += arrow(108, 94, 152, 94, lift=8)
    return s + chip(130, 122, "On this Mac", "green")
def scan_document():
    # A photo of a sheet lying crooked on a desk, found and squared up into a clean PDF page.
    c = CAT["pdf"]["c"]
    s = '<rect x="16" y="16" width="118" height="108" rx="8" fill="#5A4636" filter="url(#f_sh)"></rect>'
    s += '<rect x="16" y="16" width="118" height="108" rx="8" fill="#000" fill-opacity=".12"></rect>'
    pts = [(38, 34), (112, 26), (118, 108), (30, 112)]
    s += f'<path d="M{pts[0][0]} {pts[0][1]} L{pts[1][0]} {pts[1][1]} L{pts[2][0]} {pts[2][1]} L{pts[3][0]} {pts[3][1]} Z" fill="#F4F1EA"></path>'
    for i in range(6):
        y0 = 46 + i * 9
        s += f'<path d="M{44 - i * .6:.1f} {y0 - 1 - i * .1:.1f} L{100 - i * .6 - (12 if i == 5 else 0):.1f} {y0 - 6 - i * .1:.1f}" stroke="#C6BFAF" stroke-width="2.4" stroke-linecap="round"></path>'
    s += f'<path d="M{pts[0][0]} {pts[0][1]} L{pts[1][0]} {pts[1][1]} L{pts[2][0]} {pts[2][1]} L{pts[3][0]} {pts[3][1]} Z" fill="none" stroke="{c}" stroke-width="1.6" stroke-dasharray="4 3"></path>'
    s += ''.join(f'<circle cx="{x}" cy="{y}" r="3.6" fill="#fff" stroke="{c}" stroke-width="2"></circle>' for x, y in pts)
    s += arrow(140, 66, 162, 68)
    s += doc(170, 18, 72, 98, lines=7, ring=True, ext="PDF")
    return s + chip(206, 122, "Squared up", "green")


def clean_up_scans():
    # A grey, tilted, speckled scan becomes a straight page on white paper.
    s = '<g transform="rotate(-5 76 72)">'
    s += '<rect x="34" y="16" width="84" height="112" fill="#DCD8CF" filter="url(#f_sh)"></rect>'
    s += '<rect x="34" y="16" width="26" height="112" fill="#000" fill-opacity=".1"></rect>'
    s += f'<rect x="46" y="30" width="40" height="5" rx="1.2" fill="{CAT["pdf"]["c"]}" fill-opacity=".7"></rect>'
    s += ''.join(f'<rect x="46" y="{44 + i * 10}" width="{[60, 52, 58, 44, 56, 38, 50, 30][i]}" height="2.6" rx="1" fill="#8F8A80"></rect>' for i in range(8))
    s += ''.join(f'<circle cx="{x}" cy="{y}" r="{r}" fill="#5F5B54"></circle>' for x, y, r in
                 [(52, 38, .9), (100, 26, 1.2), (108, 92, .8), (40, 70, 1), (96, 118, 1.1), (70, 120, .7), (112, 58, .9)])
    s += '</g>'
    s += arrow(134, 66, 156, 68)
    s += '<rect x="164" y="18" width="76" height="102" fill="#fff" filter="url(#f_sh)"></rect>'
    s += f'<rect x="174" y="30" width="36" height="5" rx="1.2" fill="{CAT["pdf"]["c"]}"></rect>'
    s += ''.join(f'<rect x="174" y="{42 + i * 9}" width="{[54, 47, 52, 40, 50, 34, 45, 27][i]}" height="2.4" rx="1" fill="#3D4248"></rect>' for i in range(8))
    s += '<rect x="161.5" y="15.5" width="81" height="107" rx="2" fill="none" stroke="url(#g_green)" stroke-width="2"></rect>'
    return s + sparkle(244, 22, 5, CAT["pdf"]["c"]) + chip(202, 124, "Straight and white", "green")


def combine_odd_even():
    # Fronts and backs, scanned in two passes, merged back into page order.
    c = CAT["pdf"]["c"]
    s = ""
    for i in range(3):
        s += doc(14 + i * 4, 10 + i * 4, 40, 50, lines=3, header=False)
    s += f'<text x="38" y="54" text-anchor="middle" font-size="8" font-weight="800" fill="{c}">1 3 5</text>'
    for i in range(3):
        s += doc(14 + i * 4, 74 + i * 4, 40, 50, lines=3, header=False, scan=True)
    s += '<text x="38" y="118" text-anchor="middle" font-size="8" font-weight="800" fill="#8F8A80">6 4 2</text>'
    s += arrow(68, 70, 94, 70)
    for i in range(6):
        x = 102 + i * 23
        s += doc(x, 34 + (i % 2) * 4, 32, 44, lines=3, header=False, scan=i % 2 == 1, ring=i == 5)
        s += f'<text x="{x + 16}" y="{70 + (i % 2) * 4}" text-anchor="middle" font-size="8" font-weight="800" fill="{c if i % 2 == 0 else "#8F8A80"}">{i + 1}</text>'
    return s + chip(172, 98, "Fronts and backs in order", "green")


def change_page_size():
    # A Letter page redrawn on A4, content scaled to fit.
    c = CAT["pdf"]["c"]
    s = doc(22, 26, 84, 98, lines=6)
    s += chip(64, 8, "Letter")
    s += arrow(114, 72, 138, 72)
    s += doc(146, 14, 82, 116, lines=0, ring=True, header=False)
    s += f'<rect x="150" y="24" width="70" height="82" fill="none" stroke="{c}" stroke-opacity=".35" stroke-dasharray="3 2"></rect>'
    s += doc(151, 25, 68, 80, lines=6)
    return s + chip(234, 66, "A4", "green")


def pdf_booklet():
    # Pages laid out two to a sheet in booklet order, and four to a sheet.
    c = CAT["pdf"]["c"]
    s = '<rect x="16" y="26" width="128" height="88" rx="4" fill="#fff" filter="url(#f_sh)"></rect>'
    s += doc(22, 32, 56, 76, lines=5) + doc(82, 32, 56, 76, lines=5)
    s += '<line x1="80" y1="28" x2="80" y2="112" stroke="#9AA2AA" stroke-width="1.2" stroke-dasharray="3 2"></line>'
    s += f'<text x="50" y="104" text-anchor="middle" font-size="8" font-weight="800" fill="{c}">8</text>'
    s += f'<text x="110" y="104" text-anchor="middle" font-size="8" font-weight="800" fill="{c}">1</text>'
    s += chip(80, 120, "Booklet", "green")
    s += '<rect x="160" y="22" width="80" height="96" rx="4" fill="#fff" filter="url(#f_sh)"></rect>'
    for i in range(4):
        s += doc(166 + (i % 2) * 36, 28 + (i // 2) * 44, 32, 40, lines=3, header=i % 2 == 0)
    s += '<rect x="157.5" y="19.5" width="85" height="101" rx="6" fill="none" stroke="url(#g_green)" stroke-width="2"></rect>'
    return s + chip(200, 124, "4 per sheet")


def batch_print():
    # Several kinds of file, one dialog, everything out of the printer.
    c = CAT["pdf"]["c"]
    s = file_icon(10, 46, 34, 46, c, "PDF", photo=True)
    s += file_icon(48, 40, 34, 46, CAT["images"]["c"], "JPG", photo=True)
    s += file_icon(86, 46, 34, 46, "#2B6CB0", "DOCX")
    s += arrow(124, 70, 142, 70)
    s += '<rect x="158" y="24" width="76" height="28" rx="3" fill="#fff" filter="url(#f_sh)"></rect>'
    s += '<rect x="148" y="48" width="96" height="44" rx="10" fill="#3A3F45" filter="url(#f_sh)"></rect>'
    s += '<rect x="158" y="78" width="76" height="6" rx="3" fill="#1F2328"></rect>'
    s += '<circle cx="232" cy="60" r="3" fill="#34C46A"></circle>'
    s += '<rect x="162" y="82" width="68" height="40" fill="#fff" filter="url(#f_sh)"></rect>'
    s += ''.join(f'<rect x="170" y="{92 + i * 7}" width="{[46, 38, 50, 30][i]}" height="2.4" rx="1" fill="{LINE}"></rect>' for i in range(4))
    s += f'<rect x="170" y="86" width="26" height="3" rx="1" fill="{c}"></rect>'
    return s + chip(65, 22, "One print dialog") + chip(196, 124, "3 files printed", "green")
# ---------- images batch ----------
def portrait(x, y, w, h, pid, face, blur=0):
    """A portrait photo, drawn at its own aspect and centred in the box, whose face (cx, cy, rx, ry
    as fractions of the photo) can be blurred."""
    import os
    from PIL import Image
    here = os.path.dirname(os.path.abspath(__file__))
    iw, ih = Image.open(os.path.join(here, "photos", pid + ".jpg")).size
    dw, dh = w, w * ih / iw
    dx, dy = x, y + (h - dh) / 2
    cid, fid, eid = uid("pt"), uid("pf"), uid("pe")
    img = f'<image href="{photo_uri(pid)}" x="{dx:.1f}" y="{dy:.1f}" width="{dw:.1f}" height="{dh:.1f}"></image>'
    s = (f'<rect x="{x - 3}" y="{y - 3}" width="{w + 6}" height="{h + 6}" rx="6" fill="#fff" filter="url(#f_sh)"></rect>'
         f'<clipPath id="{cid}"><rect x="{x}" y="{y}" width="{w}" height="{h}" rx="4"></rect></clipPath>'
         f'<g clip-path="url(#{cid})">{img}')
    if blur:
        fx, fy, rx, ry = dx + face[0] * dw, dy + face[1] * dh, face[2] * dw, face[3] * dh
        s += (f'<clipPath id="{eid}"><ellipse cx="{fx:.1f}" cy="{fy:.1f}" rx="{rx:.1f}" ry="{ry:.1f}"></ellipse></clipPath>'
              f'<filter id="{fid}" x="-20%" y="-20%" width="140%" height="140%"><feGaussianBlur stdDeviation="{blur}"></feGaussianBlur></filter>'
              f'<g clip-path="url(#{eid})"><g filter="url(#{fid})">{img}</g></g>')
    return s + '</g>'


def blur_faces():
    pid, face = "1507003211169-0a1dd7228f2d", (.455, .33, .27, .2)
    s = portrait(24, 24, 72, 92, pid, face)
    s += arrow(104, 66, 128, 68)
    s += portrait(140, 18, 82, 104, pid, face, blur=4.5)
    s += '<rect x="134.5" y="12.5" width="94" height="116" rx="9" fill="none" stroke="url(#g_green)" stroke-width="2"></rect>'
    return s + chip(208, 118, "Faces blurred", "green")


def redact_image():
    # A chat screenshot: the email and phone number are blacked out.
    s = window(28, 14, 126, 112)
    bubbles = [(36, 30, 92, "Sure, here are my details", False), (62, 50, 84, "Email", True),
               (62, 70, 84, "Phone", True), (36, 92, 46, "Thanks!", False)]
    for bx, by, bw, text, mine in bubbles:
        if mine:
            s += (f'<rect x="{bx}" y="{by}" width="{bw}" height="15" rx="7.5" fill="url(#g_images)"></rect>'
                  f'<text x="{bx + 7}" y="{by + 10}" font-size="6.2" font-weight="600" fill="#fff">{text}</text>'
                  f'<rect x="{bx + 28}" y="{by + 4}" width="{bw - 35}" height="7" rx="1" fill="#15181B"></rect>')
        else:
            s += (f'<rect x="{bx}" y="{by}" width="{bw}" height="15" rx="7.5" fill="#EEF0F2"></rect>'
                  f'<text x="{bx + 7}" y="{by + 10}" font-size="6.2" fill="{INK}">{text}</text>')
    s += (f'<circle cx="198" cy="52" r="20" fill="#fff" fill-opacity=".85" stroke="url(#g_images)" stroke-width="5" filter="url(#f_sh)"></circle>'
          f'<line x1="212" y1="66" x2="226" y2="80" stroke="url(#g_images)" stroke-width="7" stroke-linecap="round"></line>'
          f'<text x="198" y="56" text-anchor="middle" font-size="11" font-weight="800" fill="{CAT["images"]["c"]}">@</text>')
    return s + chip(204, 106, "2 hidden", "green")


def upscale_image():
    pid = next_photo()
    small = pic(24.5, 54.5, 41, 31, pid, rx=2) if pid else scene(24.5, 54.5, 41, 31)
    big = pic(113, 19, 122, 88, pid, rx=4) if pid else scene(113, 19, 122, 88)
    s = '<rect x="22" y="52" width="46" height="36" rx="4" fill="#fff" filter="url(#f_sh)"></rect>' + small
    s += chip(45, 96, "320 px")
    s += arrow(76, 68, 102, 66)
    s += '<rect x="110" y="16" width="128" height="94" rx="6" fill="#fff" filter="url(#f_sh)"></rect>' + big
    s += '<rect x="107.5" y="13.5" width="133" height="99" rx="8.5" fill="none" stroke="url(#g_green)" stroke-width="2"></rect>'
    return s + chip(174, 120, "4× larger", "green")


def compress_gif():
    s = ""
    for x, y, r in [(22, 34, -8), (30, 28, -2), (38, 22, 5)]:
        s += photo(x, y, 72, 54, rot=r)
    s += badge(46, 28, "GIF", "images")
    s += chip(72, 104, "8.4 MB")
    s += arrow(122, 62, 148, 64)
    s += photo(160, 32, 64, 48, ring=True) + badge(165, 37, "GIF", "images", small=True)
    return s + chip(192, 92, "240 KB", "green") + chip(192, 114, "Emoji size")


def qr_modules(n=25, seed=7):
    """A believable QR pattern: finder squares, timing lines and pseudo-random data."""
    import random
    rnd = random.Random(seed)
    m = [[rnd.random() < .5 for _ in range(n)] for _ in range(n)]

    def finder(ox, oy):
        for j in range(-1, 8):
            for i in range(-1, 8):
                x, y = ox + i, oy + j
                if 0 <= x < n and 0 <= y < n:
                    ring = max(abs(i - 3), abs(j - 3))
                    m[y][x] = ring in (0, 1, 3)
    finder(0, 0)
    finder(n - 7, 0)
    finder(0, n - 7)
    for k in range(8, n - 8):
        m[6][k] = m[k][6] = k % 2 == 0
    for j in range(-2, 3):
        for i in range(-2, 3):
            m[n - 7 + j][n - 7 + i] = max(abs(i), abs(j)) != 1
    return m


def qr(x, y, size, color=INK, seed=7):
    m = qr_modules(seed=seed)
    n = len(m)
    q = size / n
    d = "".join(f"M{x + i * q:.2f} {y + j * q:.2f}h{q:.2f}v{q:.2f}h-{q:.2f}z" for j in range(n) for i in range(n) if m[j][i])
    return f'<path d="{d}" fill="{color}" shape-rendering="crispEdges"></path>'


def qr_code_maker():
    c = CAT["images"]["c"]
    s = ""
    rows = [("link", "example.com/menu"), ("wifi", "Café guest Wi-Fi"), ("card", "Ada Park")]
    for i, (kind, text) in enumerate(rows):
        y = 26 + i * 32
        s += f'<rect x="16" y="{y}" width="100" height="22" rx="7" fill="#fff" filter="url(#f_sh)"></rect>'
        s += f'<circle cx="28" cy="{y + 11}" r="6.5" fill="{c}" fill-opacity=".14"></circle>'
        if kind == "link":
            s += f'<path d="M25.5 {y + 13.5} l5 -5 M24.6 {y + 11.4} l-1 1 a2.2 2.2 0 0 0 3 3 l1 -1 M31.4 {y + 10.6} l1 -1 a2.2 2.2 0 0 0 -3 -3 l-1 1" fill="none" stroke="{c}" stroke-width="1.2" stroke-linecap="round"></path>'
        elif kind == "wifi":
            s += f'<path d="M24.5 {y + 10} a5 5 0 0 1 7 0 M26 {y + 11.8} a2.6 2.6 0 0 1 4 0" fill="none" stroke="{c}" stroke-width="1.2" stroke-linecap="round"></path><circle cx="28" cy="{y + 14}" r=".9" fill="{c}"></circle>'
        else:
            s += f'<circle cx="28" cy="{y + 9.3}" r="1.8" fill="{c}"></circle><path d="M24.6 {y + 15} a3.4 3 0 0 1 6.8 0z" fill="{c}"></path>'
        s += f'<text x="39" y="{y + 14}" font-size="7" font-weight="600" fill="{INK}">{text}</text>'
    s += arrow(122, 70, 144, 70)
    s += '<rect x="152" y="18" width="88" height="88" rx="8" fill="#fff" filter="url(#f_sh)"></rect>'
    s += qr(162, 28, 68)
    s += '<rect x="149.5" y="15.5" width="93" height="93" rx="10.5" fill="none" stroke="url(#g_green)" stroke-width="2"></rect>'
    return s + badge(170, 116, "PNG", "images", small=True) + badge(200, 116, "SVG", "images", green=True, small=True)


def scan_codes():
    c = CAT["images"]["c"]
    # A label with a QR code and a barcode, each found, then listed.
    s = '<rect x="18" y="18" width="104" height="104" rx="7" fill="#fff" filter="url(#f_sh)"></rect>'
    pid = next_photo()
    s += pic(22, 22, 96, 44, pid, rx=4) if pid else scene(22, 22, 96, 44)
    s += qr(29, 77, 32, seed=3)
    bars = [2, 1, 1, 3, 1, 2, 1, 1, 2, 3, 1, 1, 2, 1, 3, 1, 2, 1, 1, 2, 2]
    bx = 74
    for k, w in enumerate(bars):
        if k % 2 == 0:
            s += f'<rect x="{bx:.1f}" y="79" width="{w * .8:.1f}" height="22" fill="{INK}"></rect>'
        bx += w * .8 + .3
    s += '<text x="93" y="108.5" text-anchor="middle" font-size="4.4" fill="#5B6167">5012345678900</text>'
    for (x, y, w, h) in [(25, 73, 40, 40), (70, 75, 46, 38)]:
        for (px, py, dx, dy) in [(x, y, 1, 1), (x + w, y, -1, 1), (x, y + h, 1, -1), (x + w, y + h, -1, -1)]:
            s += f'<path d="M{px} {py + dy * 6} V{py} H{px + dx * 6}" fill="none" stroke="{c}" stroke-width="2.2" stroke-linecap="round"></path>'
    s += arrow(128, 70, 150, 70)
    s += table(158, 30, 82, 72, 4, 2, c)
    s += '<rect x="155.5" y="27.5" width="87" height="77" rx="8" fill="none" stroke="url(#g_green)" stroke-width="2"></rect>'
    return s + badge(166, 110, "CSV", "images", green=True)
# ---------- documents (week 6) ----------
def text_card(x, y, w, h, lines, ring=False):
    """A plain text file shown as monospaced lines (Markdown source)."""
    ringe = f'<rect x="{x - 2.5}" y="{y - 2.5}" width="{w + 5}" height="{h + 5}" rx="9.5" fill="none" stroke="url(#g_green)" stroke-width="2"></rect>' if ring else ""
    s = f'{ringe}<rect x="{x}" y="{y}" width="{w}" height="{h}" rx="7" fill="#fff" filter="url(#f_sh)"></rect>'
    for i, (text, color, weight) in enumerate(lines):
        s += (f'<text x="{x + 8}" y="{y + 15 + i * 11}" font-size="7.4" font-weight="{weight}" fill="{color}" '
              f'font-family="SF Mono, Menlo, monospace">{text}</text>')
    return s


def convert_documents():
    s = doc(20, 22, 70, 96, cat="files", ext="DOCX", lines=6)
    s += arrow(98, 68, 126, 68)
    s += doc(134, 16, 66, 92, cat="pdf", ext="PDF", ring=True, lines=6)
    return s + chip(226, 30, "RTF") + chip(226, 52, "ODT") + chip(226, 74, "TXT") + chip(226, 96, "MD")


def markdown_to_pdf():
    ink, mark, mute = INK, CAT["pdf"]["c"], "#8B9096"
    s = text_card(16, 22, 104, 96, [
        ("# Trip notes", ink, 800), ("", ink, 400), ("Pack **light**", ink, 600), ("- passport", mute, 500),
        ("- charger", mute, 500), ("| day | km |", mark, 600), ("|  1  | 12 |", mute, 500),
    ])
    s += arrow(128, 68, 156, 68)
    return s + doc(166, 16, 74, 102, cat="pdf", ext="PDF", ring=True, lines=7)


def convert_to_markdown():
    ink, mark, mute = INK, CAT["files"]["c"], "#8B9096"
    s = doc(14, 30, 54, 74, cat="pdf", ext="PDF", lines=5, rot=-6)
    s += doc(52, 22, 58, 80, cat="files", ext="DOCX", lines=5)
    s += arrow(118, 64, 142, 64)
    s += text_card(150, 18, 94, 98, [
        ("# Report", ink, 800), ("", ink, 400), ("Sales were", ink, 500), ("**strong**.", ink, 700),
        ("", ink, 400), ("- North", mute, 500), ("- South", mute, 500),
    ], ring=True)
    return s + badge(214, 100, "MD", "files", green=True)


def slide(x, y, w, h, ring=False):
    """A presentation slide: title bar, a photo and two lines."""
    ringe = f'<rect x="{x - 2.5}" y="{y - 2.5}" width="{w + 5}" height="{h + 5}" rx="7.5" fill="none" stroke="url(#g_green)" stroke-width="2"></rect>' if ring else ""
    s = f'{ringe}<rect x="{x}" y="{y}" width="{w}" height="{h}" rx="5" fill="#fff" filter="url(#f_sh)"></rect>'
    s += f'<rect x="{x + w * .08:.1f}" y="{y + h * .12:.1f}" width="{w * .5:.1f}" height="{max(2.5, h * .07):.1f}" rx="1.2" fill="{INK}"></rect>'
    pid = next_photo()
    px, py, pw, ph = x + w * .08, y + h * .3, w * .48, h * .58
    s += pic(px, py, pw, ph, pid, rx=2) if pid else scene(px, py, pw, ph)
    for i in range(3):
        s += f'<rect x="{x + w * .62:.1f}" y="{y + h * (.36 + i * .14):.1f}" width="{w * (.3 - i * .05):.1f}" height="{max(1.6, h * .045):.1f}" rx="1" fill="{LINE}"></rect>'
    return s


def compress_office():
    s = slide(26, 30, 108, 66) + slide(18, 38, 108, 66)
    s += chip(72, 112, "84 MB")
    s += arrow(140, 64, 166, 68)
    s += slide(176, 48, 62, 38, ring=True)
    s += chip(207, 96, "7.9 MB", "green")
    return s + badge(186, 26, "PPTX", "files", small=True)


def convert_iwork():
    s = ""
    pairs = [("PAGES", "#F29B38", "DOCX", "#2B6CB0"), ("NUMBERS", "#3DAA4D", "XLSX", "#2F855A"), ("KEY", "#3B82F6", "PPTX", "#DD6B20")]
    for i, (src, sc, dst, dc) in enumerate(pairs):
        y = 16 + i * 39
        s += file_icon(52, y, 40, 35, sc, src)
        s += arrow(104, y + 18, 154, y + 18, lift=6)
        s += file_icon(166, y, 40, 35, dc, dst)
    s += '<rect x="161.5" y="11.5" width="50" height="120" rx="7" fill="none" stroke="url(#g_green)" stroke-width="2"></rect>'
    return s


def epub_to_pdf():
    c = CAT["pdf"]["c"]
    # An open book with a photo on the left page and lines on the right.
    s = ('<path d="M14 34 Q46 26 72 36 Q98 26 130 34 V110 Q98 102 72 112 Q46 102 14 110 Z" fill="#fff" filter="url(#f_sh)"></path>'
         '<path d="M72 36 V112" stroke="#E2E5E8" stroke-width="1.2"></path>')
    pid = next_photo()
    s += pic(22, 42, 42, 32, pid, rx=2) if pid else scene(22, 42, 42, 32)
    s += ''.join(f'<rect x="22" y="{80 + i * 6}" width="{[42, 36, 40][i]}" height="2.2" rx="1.1" fill="{LINE}"></rect>' for i in range(3))
    s += ''.join(f'<rect x="80" y="{42 + i * 7}" width="{[42, 38, 42, 30, 40, 36, 42, 26, 34][i]}" height="2.2" rx="1.1" fill="{LINE}"></rect>' for i in range(9))
    s += badge(20, 18, "EPUB", "files", small=True)
    s += arrow(138, 70, 160, 70)
    s += doc(184, 25, 54, 74, cat="pdf", lines=6, header=False)
    s += doc(174, 19, 54, 74, cat="pdf", lines=6, ring=True)
    return s + f'<text x="201" y="89" text-anchor="middle" font-size="6" font-weight="700" fill="{c}">12</text>' + badge(186, 104, "PDF", "pdf", small=True)
def plain_card(x, y, w, h, ring=False):
    ringe = f'<rect x="{x - 2.5}" y="{y - 2.5}" width="{w + 5}" height="{h + 5}" rx="10.5" fill="none" stroke="url(#g_green)" stroke-width="2"></rect>' if ring else ""
    return f'{ringe}<rect x="{x}" y="{y}" width="{w}" height="{h}" rx="8" fill="#fff" filter="url(#f_sh)"></rect>'


def clean_up_audio():
    s = audio_card(18, 30, 112, 66)
    hs = [.5, .9, .3, .7, 1, .4, .8, .6, .2, .95, .55, .35, .75, .45, .85, .25]
    for i in range(38):  # hiss over the sound
        hh = 4 + 9 * hs[i % len(hs)]
        s += f'<rect x="{25 + i * 2.65:.1f}" y="{77.5 - hh / 2:.1f}" width="1.2" height="{hh:.1f}" rx=".6" fill="#8A929A" fill-opacity=".55"></rect>'
    s += chip(74, 104, "Hiss and hum") + arrow(136, 62, 160, 66)
    s += audio_card(168, 46, 70, 44, ext="M4A", ring=True) + chip(203, 100, "Clear voice", "green")
    return s + sparkle(236, 36, 5, CAT["audio"]["c"]) + sparkle(160, 40, 3.5, CAT["audio"]["c"])


def normalise_loudness():
    c = CAT["audio"]["c"]
    s = ""
    for i, amp in enumerate((.35, 1, .6)):
        y = 18 + i * 38
        s += plain_card(18, y, 84, 30) + wave(26, y + 15 - 11 * amp, 68, 22 * amp, c, n=12, seed=i * 3)
    s += arrow(110, 70, 136, 70)
    s += plain_card(144, 22, 98, 96, ring=True)
    for i in range(3):
        y = 32 + i * 26
        s += wave(152, y, 82, 16, c, n=14, seed=i * 5)
    s += f'<line x1="148" y1="31" x2="238" y2="31" stroke="{CAT["audio"]["deep"]}" stroke-width="1.2" stroke-dasharray="3 2"></line>'
    return s + chip(193, 122, "−16 LUFS", "green")


def split_audio():
    s = plain_card(20, 16, 220, 48) + wave(28, 24, 204, 32, CAT["audio"]["c"], n=40, seed=1)
    s += ''.join(f'<line x1="{20 + 220 * k / 3:.1f}" y1="12" x2="{20 + 220 * k / 3:.1f}" y2="68" stroke="{CAT["audio"]["c"]}" stroke-width="2" stroke-dasharray="3 3"></line>' for k in (1, 2))
    for i in range(3):
        x = 22 + i * 76
        s += audio_card(x, 80, 64, 34, ring=i == 1) + chip(x + 32, 120, f"Part {i + 1}", "green" if i == 1 else "plain")
    return s


def remove_silences():
    c = CAT["audio"]["c"]
    s = plain_card(18, 18, 224, 42)
    talk = [(26, 64), (104, 160), (200, 234)]
    for a, b in talk:
        s += wave(a, 25, b - a, 28, c, n=max(4, round((b - a) / 5)), seed=a % 7)
    for a, b in ((64, 104), (160, 200)):
        s += (f'<rect x="{a + 2}" y="23" width="{b - a - 4}" height="32" rx="4" fill="#FF3B30" fill-opacity=".09"></rect>'
              f'<line x1="{a + 4}" y1="39" x2="{b - 4}" y2="39" stroke="#B9C0C6" stroke-width="1.4"></line>'
              f'<line x1="{(a + b) / 2}" y1="20" x2="{(a + b) / 2}" y2="58" stroke="#FF3B30" stroke-opacity=".7" stroke-width="1.4" stroke-dasharray="3 2"></line>')
    s += plain_card(48, 76, 164, 36, ring=True) + wave(56, 82, 148, 24, c, n=26, seed=2)
    return s + chip(70, 121, "12:40") + chip(190, 121, "9:05", "green") + arrow(96, 128, 166, 128, lift=0)
def zip_unzip():
    """Files and a folder go into a locked ZIP; 7z and RAR open too."""
    c = CAT["files"]["c"]
    s = f'<g transform="rotate(-8 44 54)">{file_icon(26, 24, 36, 48, CAT["images"]["c"], "JPG", photo=True)}</g>'
    s += f'<g transform="rotate(6 66 56)">{file_icon(50, 30, 36, 48, CAT["pdf"]["c"], "PDF")}</g>'
    s += folder(22, 84, 64, 30, "files", "Project")
    s += arrow(94, 70, 116, 70)
    # The archive: a box with a zip running down it and a lock.
    s += ('<rect x="124" y="24" width="68" height="88" rx="9" fill="url(#g_files)" filter="url(#f_sh)"></rect>'
          '<rect x="153" y="24" width="10" height="56" fill="#fff" fill-opacity=".25"></rect>')
    s += ''.join(f'<rect x="{154 + (i % 2) * 4}" y="{27 + i * 6}" width="4" height="4" rx="1" fill="#fff"></rect>' for i in range(8))
    s += '<rect x="149" y="76" width="18" height="12" rx="3" fill="#fff"></rect><rect x="155" y="80" width="6" height="6" rx="1.5" fill="url(#g_files)"></rect>'
    s += '<text x="158" y="104" text-anchor="middle" font-size="8.5" font-weight="800" fill="#fff">ZIP</text>'
    s += lock(196, 30, .62)
    s += chip(158, 118, "AES-256", "green")
    s += badge(206, 60, "7Z", "files") + badge(206, 78, "RAR", "files")
    return s + sparkle(238, 22, 4, c)


def find_duplicates():
    """Three identical photos: one kept, two extras on their way to the Trash."""
    pid = next_photo()
    s = ""
    for x, y, r in [(22, 26, -4), (48, 36, 3), (74, 46, -2)]:
        s += f'<g transform="rotate({r} {x + 28} {y + 21})"><rect x="{x}" y="{y}" width="56" height="42" rx="5" fill="#fff" filter="url(#f_sh)"></rect>'
        s += (pic(x + 2.5, y + 2.5, 51, 37, pid, rx=3) if pid else scene(x + 2.5, y + 2.5, 51, 37)) + '</g>'
    s += chip(76, 112, "3 copies")
    s += arrow(140, 66, 160, 66)
    # The kept copy with a tick, and the Trash for the extras.
    s += '<rect x="168" y="18" width="48" height="36" rx="5" fill="#fff" filter="url(#f_sh)"></rect>'
    s += pic(170.5, 20.5, 43, 31, pid, rx=3) if pid else scene(170.5, 20.5, 43, 31)
    s += '<rect x="165.5" y="15.5" width="53" height="41" rx="7" fill="none" stroke="url(#g_green)" stroke-width="2"></rect>'
    s += ('<circle cx="218" cy="18" r="7" fill="url(#g_green)"></circle>'
          '<path d="M214.5 18 l2.4 2.4 l4.6 -4.6" fill="none" stroke="#fff" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round"></path>')
    s += ('<path d="M176 76 h40 l-4 40 a4 4 0 0 1 -4 4 h-24 a4 4 0 0 1 -4 -4 z" fill="#fff" stroke="#AEB5BC" stroke-width="1.6" filter="url(#f_sh)"></path>'
          '<rect x="172" y="70" width="48" height="6" rx="3" fill="#AEB5BC"></rect><rect x="189" y="66" width="14" height="5" rx="2" fill="#AEB5BC"></rect>'
          + ''.join(f'<line x1="{186 + k * 10}" y1="84" x2="{186 + k * 10}" y2="112" stroke="#D3D8DD" stroke-width="2" stroke-linecap="round"></line>' for k in range(3)))
    return s + chip(238, 92, "2 extras", "green")


def watched_folders():
    """Files dropped into a watched folder come out already done."""
    c = CAT["files"]["c"]
    s = ""
    for x, y, r, cat, ext in [(30, 10, -10, "images", "PNG"), (62, 14, 8, "video", "MOV")]:
        s += f'<g transform="rotate({r} {x + 12} {y + 16})">{file_icon(x, y, 24, 32, CAT[cat]["c"], ext, photo=cat == "images")}</g>'
    s += '<path d="M60 48 v8 M56 53 l4 4 4 -4" fill="none" stroke="#9AA2AA" stroke-width="1.6" stroke-linecap="round" stroke-linejoin="round"></path>'
    s += folder(18, 62, 84, 54, "files", "Drop here")
    # An eye on the folder.
    s += ('<path d="M46 84 C52 76 68 76 74 84 C68 92 52 92 46 84 Z" fill="#fff"></path>'
          '<circle cx="60" cy="84" r="4.2" fill="url(#g_files)"></circle><circle cx="60" cy="84" r="1.6" fill="#fff"></circle>')
    s += arrow(110, 80, 134, 78)
    s += '<rect x="142" y="26" width="96" height="78" rx="10" fill="#fff" filter="url(#f_sh)"></rect>'
    s += f'<text x="152" y="42" font-size="7.5" font-weight="800" fill="{INK}">Compress Images</text>'
    for i, (name, size) in enumerate([("IMG_2041.png", "610 KB"), ("Receipt.png", "88 KB")]):
        y = 54 + i * 22
        s += (f'<circle cx="156" cy="{y + 4}" r="5" fill="url(#g_green)"></circle>'
              f'<path d="M153.6 {y + 4} l1.7 1.7 l3.2 -3.2" fill="none" stroke="#fff" stroke-width="1.4" stroke-linecap="round" stroke-linejoin="round"></path>'
              f'<text x="166" y="{y + 3}" font-size="6.8" font-weight="700" fill="{INK}">{name}</text>'
              f'<text x="166" y="{y + 11}" font-size="6" fill="#8B9096">{size}</text>')
    return s + chip(190, 114, "Automatic", "green") + sparkle(242, 20, 4, c)


def optimise_copied_images():
    """A picture on the clipboard is swapped for a much smaller copy."""
    c = CAT["images"]["c"]
    pid = next_photo()
    # The clipboard with a screenshot on it.
    s = ('<rect x="22" y="22" width="88" height="96" rx="9" fill="#fff" filter="url(#f_sh)"></rect>'
         '<rect x="48" y="16" width="36" height="12" rx="4" fill="url(#g_images)"></rect>')
    s += pic(30, 36, 72, 54, pid, rx=4) if pid else scene(30, 36, 72, 54)
    s += '<text x="66" y="107" text-anchor="middle" font-size="8" font-weight="700" fill="#8B9096" text-decoration="line-through">4.8 MB</text>'
    s += arrow(118, 70, 142, 70)
    s += '<rect x="150" y="30" width="88" height="70" rx="8" fill="#fff" filter="url(#f_sh)"></rect>'
    s += pic(154, 34, 80, 62, pid, rx=5) if pid else scene(154, 34, 80, 62)
    s += '<rect x="147.5" y="27.5" width="93" height="75" rx="10" fill="none" stroke="url(#g_green)" stroke-width="2"></rect>'
    s += badge(158, 82, "PNG", "images", small=True)
    s += chip(194, 112, "720 KB", "green")
    return s + sparkle(244, 22, 4.5, c) + sparkle(140, 34, 3, c)


LAUNCH = [
    ("video", "burn-subtitles", burn_subtitles), ("video", "merge-videos", merge_videos), ("video", "change-speed", change_speed),
    ("video", "replace-audio", replace_audio),
    ("video", "gif-to-video", gif_to_video), ("video", "fix-audio-sync", fix_audio_sync), ("video", "loop-video", loop_video),
    ("video", "extract-subtitles", extract_subtitles), ("video", "translate-subtitles", translate_subtitles),
    ("video", "make-clips", make_clips),
    ("video", "screen-recording-to-mp4", screen_recording), ("video", "split-video", split_video), ("video", "rotate-flip-video", rotate_video),
    ("video", "extract-frames", extract_frames), ("video", "media-info", media_info), ("images", "images-to-gif", images_to_gif),
    ("audio", "compress-audio", compress_audio), ("audio", "merge-audio", merge_audio),
    ("audio", "edit-audio-tags", edit_audio_tags), ("audio", "ringtone-maker", ringtone_maker),
    ("audio", "text-to-speech", text_to_speech), ("audio", "make-audiobook", make_audiobook),
    ("audio", "clean-up-audio", clean_up_audio), ("audio", "normalise-loudness", normalise_loudness),
    ("audio", "split-audio", split_audio), ("audio", "remove-silences", remove_silences),
    ("video", "convert-subtitles", convert_subtitles), ("video", "shift-subtitles", shift_subtitles), ("video", "download-video", download_video),
    ("images", "watermark", watermark), ("images", "snip-screen", snip_screen), ("images", "crop-images", crop_images), ("images", "rotate-flip-images", rotate_images), ("images", "combine-images", combine_images),
    ("pdf", "redact-pdf", redact_pdf), ("pdf", "fill-flatten-forms", fill_forms), ("pdf", "add-page-numbers", page_numbers), ("pdf", "crop-pdf", crop_pdf),
    ("pdf", "grayscale-pdf", grayscale_pdf), ("pdf", "web-to-pdf", web_to_pdf), ("pdf", "web-clipper", web_clipper), ("pdf", "extract-pdf-images", extract_pdf_images),
    ("pdf", "scan-document", scan_document), ("pdf", "clean-up-scans", clean_up_scans), ("pdf", "combine-odd-even", combine_odd_even),
    ("pdf", "change-page-size", change_page_size), ("pdf", "pdf-booklet", pdf_booklet), ("pdf", "batch-print", batch_print),
    ("files", "file-checksums", checksums), ("files", "split-join-files", split_join), ("files", "fix-file-dates", fix_dates),
    ("files", "organize-files", organize_files), ("files", "merge-csv", merge_csv),
    ("images", "blur-faces", blur_faces), ("images", "redact-image", redact_image), ("images", "upscale-image", upscale_image),
    ("images", "compress-gif", compress_gif), ("images", "qr-code-maker", qr_code_maker), ("images", "scan-codes", scan_codes),
    ("files", "convert-documents", convert_documents), ("pdf", "markdown-to-pdf", markdown_to_pdf),
    ("files", "convert-to-markdown", convert_to_markdown), ("files", "compress-office", compress_office),
    ("files", "convert-iwork", convert_iwork), ("pdf", "epub-to-pdf", epub_to_pdf),
]


# ---------- batch: data ----------
MONO = 'font-family="ui-monospace, Menlo, monospace"'


def code_card(x, y, w, h, lines, ext, cat="files", ring=False):
    """A white card of monospace text. Each line is a list of (text, colour) runs."""
    s = f'<rect x="{x}" y="{y}" width="{w}" height="{h}" rx="8" fill="#fff" filter="url(#f_sh)"></rect>'
    if ring:
        s += f'<rect x="{x - 2.5}" y="{y - 2.5}" width="{w + 5}" height="{h + 5}" rx="10.5" fill="none" stroke="url(#g_green)" stroke-width="2"></rect>'
    for i, runs in enumerate(lines):
        tsp = "".join(f'<tspan fill="{c}">{t}</tspan>' for t, c in runs)
        s += f'<text x="{x + 8}" y="{y + 16 + i * 10.5:.1f}" font-size="7.2" {MONO} xml:space="preserve">{tsp}</text>'
    return s + badge(x + w - len(ext) * 5.6 - 14, y + h - 16, ext, cat, small=True)


KEY, STR, NUM, PUN = "#0F766E", "#B45309", "#7C3AED", "#8B9096"


def convert_spreadsheets():
    c = CAT["files"]["c"]
    s = code_card(16, 30, 84, 74, [[("Name;Price", PUN)], [("CafÃ©;12,5", "#E5484D")], [("TÃ¨;3", "#E5484D")], [("CrÃªpe;4", "#E5484D")]], "CSV")
    s += arrow(106, 66, 130, 66)
    s += table(140, 24, 102, 84, 5, 3, c)
    for r, word in enumerate(["Café", "Tè", "Crêpe"]):
        s += f'<rect x="143" y="{24 + (r + 1) * 16.8 + 2:.1f}" width="30" height="12" fill="#fff"></rect>'
        s += f'<text x="145" y="{24 + (r + 1) * 16.8 + 11:.1f}" font-size="7.5" font-weight="700" fill="{INK}">{word}</text>'
    s += '<rect x="137.5" y="21.5" width="107" height="89" rx="8" fill="none" stroke="url(#g_green)" stroke-width="2"></rect>'
    return s + badge(212, 114, "XLSX", "files", green=True)


def split_csv():
    c = CAT["files"]["c"]
    s = table(18, 14, 70, 108, 9, 3, c)
    s += chip(53, 118, "80,000 rows")
    s += arrow(96, 68, 120, 68)
    for i in range(3):
        x, y = 126 + i * 30, 20 + i * 15
        s += table(x, y, 60, 52, 4, 3, c)
    return s + chip(186, 112, "Header in each", "green")


def clean_up_csv():
    c = CAT["files"]["c"]
    red = "#E5484D"
    s = table(16, 22, 92, 92, 6, 3, c)
    rh = 92 / 6
    for r in (2, 4):
        s += f'<rect x="17" y="{22 + r * rh + .5:.1f}" width="90" height="{rh - 1:.1f}" fill="{red}" fill-opacity=".12"></rect>'
        s += f'<line x1="20" x2="104" y1="{22 + r * rh + rh / 2:.1f}" y2="{22 + r * rh + rh / 2:.1f}" stroke="{red}" stroke-width="1.4"></line>'
    s += arrow(116, 68, 140, 68)
    s += table(150, 30, 92, 62, 4, 3, c)
    s += '<rect x="147.5" y="27.5" width="97" height="67" rx="8" fill="none" stroke="url(#g_green)" stroke-width="2"></rect>'
    s += sparkle(240, 26, 7, "#F5B700") + sparkle(228, 18, 4, "#F5B700")
    return s + chip(196, 110, "2 repeats removed", "green")


def convert_data_formats():
    json_lines = [[("{", PUN)], [('  "name": ', KEY), ('"App"', STR), (",", PUN)], [('  "port": ', KEY), ("8080", NUM), (",", PUN)],
                  [('  "hosts": ', KEY), ('["a"]', STR)], [("}", PUN)]]
    yaml_lines = [[("name: ", KEY), ("App", STR)], [("port: ", KEY), ("8080", NUM)], [("hosts:", KEY)], [("  - ", PUN), ("a", STR)]]
    s = code_card(14, 22, 104, 92, json_lines, "JSON")
    s += arrow(122, 68, 144, 68)
    s += code_card(150, 28, 96, 80, yaml_lines, "YAML", ring=True)
    return s + chip(186, 118, "XML · plist · CSV too")


def open_large_csv():
    c = CAT["files"]["c"]
    s = window(16, 12, 228, 112)
    # Search field.
    s += '<rect x="60" y="15.5" width="110" height="7" rx="3.5" fill="#fff"></rect>'
    s += '<circle cx="65" cy="19" r="2" fill="none" stroke="#8B9096" stroke-width="1"></circle><path d="M66.5 20.5 L68 22" stroke="#8B9096" stroke-width="1"></path>'
    s += '<text x="71" y="21" font-size="5.5" fill="#5B6167">Leeds</text>'
    rows = 7
    rh = 98 / rows
    for r in range(rows):
        y = 26 + r * rh
        if r == 0:
            s += f'<rect x="16" y="{y:.1f}" width="228" height="{rh:.1f}" fill="{c}" fill-opacity=".14"></rect>'
        if r == 4:
            s += f'<rect x="16" y="{y:.1f}" width="228" height="{rh:.1f}" fill="{c}" fill-opacity=".28"></rect>'
        if r < rows - 1:
            s += f'<line x1="16" x2="244" y1="{y + rh:.1f}" y2="{y + rh:.1f}" stroke="#EEF0F2"></line>'
        num = "#" if r == 0 else f"{1_204_317 + r:,}"
        s += f'<text x="54" y="{y + rh * .68:.1f}" text-anchor="end" font-size="5.6" {MONO} fill="#8B9096">{num}</text>'
        for k in range(4):
            w = 20 + ((r * 3 + k * 5) % 4) * 5
            s += f'<rect x="{64 + k * 44}" y="{y + rh / 2 - 1.3:.1f}" width="{w}" height="2.6" rx="1.3" fill="{c if r == 0 else "#C9CED3"}"></rect>'
    s += '<line x1="58" x2="58" y1="26" y2="124" stroke="#EEF0F2"></line>'
    return s + chip(186, 116, "3.2 million rows", "green")


def contact_card(x, y, w, h, name, phone, ring=False):
    s = f'<rect x="{x}" y="{y}" width="{w}" height="{h}" rx="9" fill="#fff" filter="url(#f_sh)"></rect>'
    if ring:
        s += f'<rect x="{x - 2.5}" y="{y - 2.5}" width="{w + 5}" height="{h + 5}" rx="11.5" fill="none" stroke="url(#g_green)" stroke-width="2"></rect>'
    pid = next_photo()
    r = 11
    cx, cy = x + 8 + r, y + h / 2
    if pid:
        clip = uid("cc")
        s += f'<clipPath id="{clip}"><circle cx="{cx}" cy="{cy}" r="{r}"></circle></clipPath>'
        s += f'<image href="{photo_uri(pid)}" x="{cx - r}" y="{cy - r}" width="{2 * r}" height="{2 * r}" preserveAspectRatio="xMidYMid slice" clip-path="url(#{clip})"></image>'
    else:
        s += f'<circle cx="{cx}" cy="{cy}" r="{r}" fill="url(#g_files)"></circle>'
    s += f'<text x="{cx + r + 7}" y="{cy - 2}" font-size="8" font-weight="800" fill="{INK}">{name}</text>'
    s += f'<text x="{cx + r + 7}" y="{cy + 8}" font-size="6.5" fill="#8B9096">{phone}</text>'
    return s


def convert_contacts():
    c = CAT["files"]["c"]
    s = contact_card(14, 16, 100, 34, "Ann Smith", "07700 900123")
    s += contact_card(20, 54, 100, 34, "Bo Jones", "0113 496 0000")
    s += contact_card(26, 92, 100, 34, "Cara Lee", "07700 900456")
    s += badge(98, 20, "VCF", "files", small=True)
    s += arrow(132, 70, 152, 70)
    s += table(160, 30, 84, 76, 4, 3, c)
    s += '<rect x="157.5" y="27.5" width="89" height="81" rx="8" fill="none" stroke="url(#g_green)" stroke-width="2"></rect>'
    return s + chip(202, 116, "Google · Outlook", "green")


def json_formatter():
    s = '<rect x="14" y="30" width="96" height="56" rx="8" fill="#fff" filter="url(#f_sh)"></rect>'
    blob = ['{"name":"App","port":', '8080,"hosts":["a","b"],', '"debug":false,"tags":', '{"x":1}}']
    for i, t in enumerate(blob):
        s += f'<text x="20" y="{44 + i * 10}" font-size="6.4" {MONO} fill="#8B9096">{t}</text>'
    s += arrow(116, 58, 138, 58)
    lines = [[("{", PUN)], [('  "name": ', KEY), ('"App"', STR), (",", PUN)], [('  "port": ', KEY), ("8080", NUM), (",", PUN)],
             [('  "hosts": [', KEY)], [('    "a", "b"', STR)], [("  ]", KEY)], [("}", PUN)]]
    s += code_card(144, 16, 102, 98, lines, "JSON", ring=True)
    s += '<circle cx="243" cy="19" r="8" fill="url(#g_green)" filter="url(#f_sh)"></circle><path d="M239 19 l3 3 l5 -5.5" fill="none" stroke="#fff" stroke-width="1.8" stroke-linecap="round" stroke-linejoin="round"></path>'
    return s + chip(62, 100, "Valid", "green")


LAUNCH += [
    ("files", "convert-spreadsheets", convert_spreadsheets), ("files", "split-csv", split_csv), ("files", "clean-up-csv", clean_up_csv),
    ("files", "convert-data-formats", convert_data_formats), ("files", "open-large-csv", open_large_csv),
    ("files", "convert-contacts", convert_contacts), ("files", "json-formatter", json_formatter),
    ("files", "zip-unzip", zip_unzip), ("files", "find-duplicate-files", find_duplicates),
    ("files", "watched-folders", watched_folders), ("images", "optimise-copied-images", optimise_copied_images),
]


# ---------- Next 50: week 2 ----------
def edit_pdf():
    """A page with a typo whited out and the right word typed on top, a logo added."""
    c = CAT["pdf"]["c"]
    s = doc(52, 12, 112, 120, lines=6, ext="PDF", ring=True)
    s += '<rect x="68" y="74" width="62" height="11" rx="1.5" fill="#fff" stroke="#E2E5E8" stroke-dasharray="2 2"></rect>'
    s += f'<text x="71" y="82.5" font-size="8" font-weight="700" fill="{INK}">Approved</text>'
    s += f'<rect x="124" y="93" width="26" height="18" rx="4" fill="url(#g_pdf)"></rect><circle cx="137" cy="102" r="4.5" fill="#fff" fill-opacity=".9"></circle>'
    s += (f'<g transform="rotate(38 196 60)"><rect x="190" y="26" width="13" height="56" rx="3" fill="url(#g_pdf)" filter="url(#f_sh)"></rect>'
          f'<path d="M190 82 h13 l-6.5 14 z" fill="#F3E6C4"></path><path d="M194.5 91 h4 l-2 5 z" fill="{INK}"></path></g>')
    return s + chip(208, 116, "Text added", "green") + sparkle(228, 26, 5, c)


def vocal_remover():
    """A song splits into a music track and a vocals track."""
    c = CAT["audio"]["c"]
    s = audio_card(14, 42, 92, 56, ext="MP3") + arrow(112, 60, 134, 40) + arrow(112, 80, 134, 100, lift=-14)
    s += plain_card(142, 16, 100, 44, ring=True) + wave(150, 26, 84, 24, c, n=14, seed=2)
    s += f'<text x="150" y="56" font-size="6.2" font-weight="800" fill="#9AA2AA" letter-spacing=".3">MUSIC</text>'
    s += plain_card(142, 78, 100, 44) + wave(150, 88, 84, 24, "#C9CED3", n=14, seed=5)
    s += f'<text x="150" y="118" font-size="6.2" font-weight="800" fill="#9AA2AA" letter-spacing=".3">VOCALS</text>'
    s += f'<rect x="210" y="86" width="22" height="12" rx="6" fill="{c}" fill-opacity=".14"></rect><path d="M218 92 h6" stroke="{c}" stroke-width="1.6" stroke-linecap="round"></path>'
    return s + sparkle(240, 12, 4, c)


def bpm_key_finder():
    """A song read for its tempo and key."""
    c = CAT["audio"]["c"]
    s = audio_card(16, 40, 96, 60, ext="MP3") + arrow(118, 70, 140, 70)
    s += plain_card(148, 22, 94, 96, ring=True)
    s += f'<text x="195" y="56" text-anchor="middle" font-size="24" font-weight="800" fill="{INK}">128</text>'
    s += f'<text x="195" y="68" text-anchor="middle" font-size="6.5" font-weight="800" fill="#9AA2AA" letter-spacing=".5">BPM</text>'
    s += f'<line x1="160" x2="230" y1="77" y2="77" stroke="#EEF0F2"></line>'
    s += f'<text x="195" y="94" text-anchor="middle" font-size="11" font-weight="800" fill="{c}">A minor</text>'
    s += chip(195, 100, "8A")
    return s + sparkle(240, 16, 4.5, c)


def signature_maker():
    """A photo of a signature on paper becomes clean ink on a see-through background."""
    c = CAT["images"]["c"]
    s = '<g transform="rotate(-4 64 70)"><rect x="18" y="32" width="92" height="70" rx="4" fill="#ECE6D8" filter="url(#f_sh)"></rect>'
    s += '<rect x="18" y="32" width="46" height="70" fill="#000" fill-opacity=".06"></rect>'
    s += f'<path d="M28 76 c6 -2 9 -18 15 -18 s1 18 7 18 s6 -11 10 -11 s2 8 7 8 s7 -5 12 -5 s6 3 12 3" fill="none" stroke="#2B3550" stroke-width="2.2" stroke-linecap="round"></path></g>'
    s += arrow(118, 68, 140, 68)
    s += '<rect x="148" y="34" width="94" height="62" rx="6" fill="url(#p_check)" filter="url(#f_sh)"></rect>'
    s += '<rect x="145.5" y="31.5" width="99" height="67" rx="8.5" fill="none" stroke="url(#g_green)" stroke-width="2"></rect>'
    s += f'<path d="M156 74 c6 -2 9 -18 15 -18 s1 18 7 18 s6 -11 10 -11 s2 8 7 8 s7 -5 12 -5 s6 3 12 3" fill="none" stroke="{INK}" stroke-width="2.4" stroke-linecap="round"></path>'
    return s + badge(150, 104, "PNG", "images", green=True, small=True) + chip(214, 110, "140×60") + sparkle(238, 22, 4.5, c)


def colour_picker():
    """A photo's main colours, picked out as swatches with their hex codes."""
    c = CAT["images"]["c"]
    s = photo(16, 30, 96, 76)
    s += f'<circle cx="84" cy="52" r="10" fill="#fff" filter="url(#f_sh)"></circle><circle cx="84" cy="52" r="7" fill="#E8A13A"></circle>'
    s += arrow(118, 68, 138, 68)
    swatches = [("#E8A13A", "#E8A13A"), ("#3D6FA8", "#3D6FA8"), ("#4C9A6E", "#4C9A6E"), ("#F2EDE4", "#F2EDE4")]
    for i, (fill, label) in enumerate(swatches):
        y = 20 + i * 26
        s += plain_card(146, y, 96, 20, ring=(i == 0))
        s += f'<rect x="150" y="{y + 4}" width="12" height="12" rx="3" fill="{fill}" stroke="#E2E5E8"></rect>'
        s += f'<text x="168" y="{y + 13}" font-size="7.4" font-weight="700" {MONO} fill="{INK}">{label}</text>'
    return s + sparkle(240, 12, 4, c)


def placeholder_maker():
    """Lorem ipsum text and a grey image with its size on it."""
    c = CAT["files"]["c"]
    s = plain_card(16, 22, 104, 96)
    s += f'<text x="24" y="38" font-size="7.6" font-weight="800" fill="{INK}">Lorem ipsum</text>'
    for i, w in enumerate([84, 76, 88, 60, 80, 70, 86, 52]):
        s += f'<rect x="24" y="{46 + i * 8.5}" width="{w}" height="2.6" rx="1.3" fill="{LINE if i % 4 else "#C9CED3"}"></rect>'
    s += badge(24, 104, "DOCX", "files", small=True)
    s += '<rect x="134" y="30" width="108" height="72" rx="6" fill="#D5D9DE" filter="url(#f_sh)"></rect>'
    s += '<path d="M134 30 L242 102 M242 30 L134 102" stroke="#C3C8CE" stroke-width="1"></path>'
    s += '<rect x="158" y="58" width="60" height="16" rx="4" fill="#D5D9DE"></rect>'
    s += f'<text x="188" y="69.5" text-anchor="middle" font-size="8.5" font-weight="800" fill="#6B7280">1200 × 630</text>'
    return s + chip(188, 112, "Placeholders", "green") + sparkle(240, 20, 4, c)


def timestamp_converter():
    """A Unix timestamp turned into a date you can read."""
    c = CAT["files"]["c"]
    s = plain_card(14, 46, 98, 40)
    s += f'<text x="63" y="70" text-anchor="middle" font-size="10" font-weight="700" {MONO} fill="{INK}">1767225600</text>'
    s += chip(63, 94, "Unix time")
    s += arrow(118, 66, 138, 66)
    s += plain_card(146, 26, 96, 82, ring=True)
    s += f'<circle cx="164" cy="44" r="8" fill="{c}" fill-opacity=".14"></circle><path d="M164 39.5 V44 l3 2" fill="none" stroke="{c}" stroke-width="1.5" stroke-linecap="round"></path>'
    s += f'<text x="178" y="47" font-size="7.6" font-weight="800" fill="{INK}">1 Jan 2026</text>'
    s += f'<text x="154" y="68" font-size="6.2" {MONO} fill="#5B6167">2026-01-01</text>'
    s += f'<text x="154" y="78" font-size="6.2" {MONO} fill="#5B6167">T00:00:00Z</text>'
    s += f'<rect x="154" y="88" width="62" height="2.6" rx="1.3" fill="{LINE}"></rect><rect x="154" y="96" width="46" height="2.6" rx="1.3" fill="{LINE}"></rect>'
    return s + sparkle(240, 18, 4, c)


LAUNCH += [
    ("pdf", "edit-pdf", edit_pdf), ("audio", "vocal-remover", vocal_remover), ("audio", "bpm-key-finder", bpm_key_finder),
    ("images", "signature-maker", signature_maker), ("images", "colour-picker", colour_picker),
    ("files", "placeholder-maker", placeholder_maker), ("files", "timestamp-converter", timestamp_converter),
]


# ---------- Next 50: week 3 ----------
def remove_video_background():
    # A video: the original scene on the left, the same person on a green screen on the right.
    cid, c1, c2 = uid("rv"), uid("rv"), uid("rv")
    s = ('<rect x="34" y="16" width="192" height="104" rx="8" fill="#1F2328" filter="url(#f_sh2)"></rect>'
         f'<clipPath id="{cid}"><rect x="38" y="20" width="184" height="88" rx="5"></rect></clipPath><g clip-path="url(#{cid})">'
         f'<clipPath id="{c1}"><path d="M38 20 H140 L120 108 H38 Z"></path></clipPath>'
         f'<clipPath id="{c2}"><path d="M140 20 H222 V108 H120 Z"></path></clipPath>'
         f'<g clip-path="url(#{c1})">{scene(38, 20, 184, 88, dusk=True)}</g>'
         f'<g clip-path="url(#{c2})"><rect x="38" y="20" width="184" height="88" fill="#00B140"></rect></g>'
         + person_svg(130, 108, 2.5, "#F3C7A4", "url(#g_video)") +
         '<line x1="140" y1="20" x2="120" y2="108" stroke="#fff" stroke-width="3"></line></g>'
         '<line x1="42" y1="114.5" x2="218" y2="114.5" stroke="#fff" stroke-opacity=".25" stroke-width="2" stroke-linecap="round"></line>'
         f'<line x1="42" y1="114.5" x2="108" y2="114.5" stroke="{CAT["video"]["c"]}" stroke-width="2" stroke-linecap="round"></line>')
    return s + chip(196, 124, "Green screen", "green") + sparkle(234, 22, 5, CAT["video"]["c"])


def record_screen():
    red = "#E5484D"
    pid = next_photo()
    s = window(16, 20, 132, 92)
    s += pic(19, 35, 126, 74, pid, rx=4) if pid else scene(19, 35, 126, 74)
    s += ('<rect x="40" y="46" width="84" height="54" fill="none" stroke="#fff" stroke-width="1.4" stroke-dasharray="4 3"></rect>'
          f'<circle cx="44" cy="50" r="4" fill="{red}"></circle>')
    # The menu bar's stop button with the time.
    s += (f'<rect x="92" y="6" width="54" height="15" rx="7.5" fill="#1F2328" filter="url(#f_sh)"></rect>'
          f'<rect x="99" y="10.5" width="6" height="6" rx="1.2" fill="{red}"></rect>'
          f'<text x="111" y="16.5" font-size="7.5" font-weight="800" fill="#fff" {MONO}>0:42</text>')
    s += arrow(154, 66, 172, 68)
    s += video(178, 46, 62, 40, ring=True, label="MP4") + chip(209, 96, "Email 25 MB", "green")
    return s


def image_to_svg():
    c = CAT["images"]["c"]
    # A small pixel logo: a circle and a triangle made of squares.
    s = '<rect x="18" y="30" width="78" height="78" rx="7" fill="#fff" filter="url(#f_sh)"></rect>'
    for gy in range(11):
        for gx in range(11):
            cx, cy = gx - 5, gy - 5
            inside_circle = cx * cx + cy * cy <= 27
            inside_tri = 3 <= gy <= 8 and abs(gx - 5) <= (gy - 3) * .6
            if inside_tri:
                s += f'<rect x="{24 + gx * 6}" y="{36 + gy * 6}" width="6" height="6" fill="#F59E0B"></rect>'
            elif inside_circle:
                s += f'<rect x="{24 + gx * 6}" y="{36 + gy * 6}" width="6" height="6" fill="{c}"></rect>'
    s += badge(24, 94, "PNG", "images", small=True)
    s += arrow(104, 68, 128, 68)
    # The same logo as smooth shapes, with Bézier handles.
    s += '<rect x="136" y="18" width="104" height="100" rx="8" fill="#fff" filter="url(#f_sh)"></rect>'
    s += '<rect x="133.5" y="15.5" width="109" height="105" rx="10.5" fill="none" stroke="url(#g_green)" stroke-width="2"></rect>'
    s += f'<circle cx="188" cy="66" r="31" fill="{c}"></circle>'
    s += '<path d="M188 52 L208 88 H168 Z" fill="#F59E0B" stroke="#F59E0B" stroke-width="3" stroke-linejoin="round"></path>'
    s += ('<path d="M157 66 V49 M157 66 V83 M188 35 H171 M188 35 H205" stroke="#2A2F35" stroke-width="1" stroke-dasharray="2 2"></path>'
          '<rect x="154.5" y="63.5" width="5" height="5" fill="#fff" stroke="#2A2F35"></rect>'
          '<rect x="185.5" y="32.5" width="5" height="5" fill="#fff" stroke="#2A2F35"></rect>'
          '<circle cx="157" cy="49" r="2" fill="#2A2F35"></circle><circle cx="157" cy="83" r="2" fill="#2A2F35"></circle>'
          '<circle cx="171" cy="35" r="2" fill="#2A2F35"></circle><circle cx="205" cy="35" r="2" fill="#2A2F35"></circle>')
    s += badge(142, 102, "SVG", "images", small=True, green=True)
    return s + sparkle(236, 128, 4.5, c)


def edit_gif():
    c = CAT["images"]["c"]
    s = ""
    for x, y, r in [(18, 40, -7), (26, 34, -2), (34, 28, 4)]:
        s += photo(x, y, 70, 52, rot=r)
    s += badge(42, 34, "GIF", "images")
    s += arrow(114, 62, 138, 64)
    s += photo(148, 30, 70, 56, ring=True)
    for (x, y, dx, dy) in [(160, 36, 1, 1), (206, 36, -1, 1), (160, 80, 1, -1), (206, 80, -1, -1)]:
        s += f'<path d="M{x} {y + dy * 8} V{y} H{x + dx * 8}" fill="none" stroke="#fff" stroke-width="2.6" stroke-linecap="round"></path>'
    s += (f'<circle cx="230" cy="32" r="10" fill="url(#g_images)" filter="url(#f_sh)"></circle>'
          f'<text x="230" y="35.5" text-anchor="middle" font-size="9" font-weight="800" fill="#fff">2×</text>')
    s += chip(70, 108, "Reverse") + chip(184, 102, "Cropped", "green")
    return s + f'<path d="M226 50 a7 7 0 1 1 -6 10 M220 60 l-1 -5 M220 60 l5 -1" fill="none" stroke="{c}" stroke-width="1.8" stroke-linecap="round"></path>'


def icon_maker():
    c = CAT["images"]["c"]
    pid = next_photo()
    s = '<rect x="18" y="32" width="72" height="72" rx="8" fill="#fff" filter="url(#f_sh)"></rect>'
    s += pic(22, 36, 64, 64, pid, rx=5) if pid else scene(22, 36, 64, 64)
    s += badge(24, 90, "PNG", "images", small=True)
    s += arrow(98, 68, 120, 68)
    # App icons at a few sizes, and a browser tab with the favicon.
    for x, y, size in [(128, 46, 46), (182, 54, 32), (222, 62, 20), (248, 66, 12)]:
        cid = uid("ic")
        r = size * .23
        s += f'<rect x="{x}" y="{y}" width="{size}" height="{size}" rx="{r:.1f}" fill="#fff" filter="url(#f_sh)"></rect>'
        if pid:
            s += f'<clipPath id="{cid}"><rect x="{x}" y="{y}" width="{size}" height="{size}" rx="{r:.1f}"></rect></clipPath><g clip-path="url(#{cid})">{real(x, y, size, size, pid)}</g>'
    s += ('<path d="M132 16 h76 a6 6 0 0 1 6 6 v12 h-88 v-12 a6 6 0 0 1 6 -6 z" fill="#fff" filter="url(#f_sh)"></path>'
          f'<rect x="134" y="21" width="9" height="9" rx="2" fill="{c}"></rect>'
          '<rect x="148" y="24" width="50" height="3" rx="1.5" fill="#C9CED3"></rect>')
    return s + chip(140, 112, "ICO") + chip(178, 112, "ICNS") + chip(230, 112, "Favicon", "green")


def compare_documents():
    red, green = "#FDD3D0", "#C9F0CD"
    s = doc(22, 18, 82, 104, cat="files", lines=0, header=True)
    s += doc(150, 18, 82, 104, cat="files", lines=0, header=True, ring=True)
    widths = [.9, .7, .95, .6, .85, .75]
    for side, x in enumerate((35, 163)):
        for i, w in enumerate(widths):
            y = 42 + i * 11
            fill = LINE
            if i == 2:
                fill = red if side == 0 else green
            if i == 4 and side == 1:
                fill = green
            h = 6 if fill != LINE else 2.6
            s += f'<rect x="{x}" y="{y - (h - 2.6) / 2:.1f}" width="{56 * w:.1f}" height="{h}" rx="1.5" fill="{fill}"></rect>'
    s += ('<rect x="38" y="60" width="38" height="2" fill="#C0392B"></rect>')
    s += arrow(112, 70, 142, 70)
    return s + chip(78, 126, "Before") + chip(206, 126, "2 changes", "green")


def clean_up_text():
    sp = "&#160;"
    s = text_card(16, 34, 102, 56, [(f"tHE{sp * 2}QUICK{sp * 3}brown", INK, 500), (f"fox{sp * 3}jumps", INK, 500),
                                     ("over the", INK, 500), (f"lazy{sp * 2}dog", INK, 500)])
    s += arrow(124, 62, 146, 62)
    s += text_card(154, 34, 92, 50, [("The Quick Brown", INK, 700), ("Fox Jumps Over", INK, 700), ("the Lazy Dog", INK, 700)], ring=True)
    return s + chip(200, 100, "Title Case", "green") + chip(66, 100, "Extra spaces")


LAUNCH += [
    ("video", "remove-video-background", remove_video_background), ("video", "record-screen", record_screen),
    ("images", "image-to-svg", image_to_svg), ("images", "edit-gif", edit_gif), ("images", "icon-maker", icon_maker),
    ("files", "compare-documents", compare_documents), ("files", "clean-up-text", clean_up_text),
]


# Next 50: week 4

def pdf_to_excel():
    c = CAT["pdf"]["c"]
    s = doc(18, 16, 86, 108, cat="pdf", lines=2)
    s += table(28, 56, 66, 46, 4, 3, c)
    s += badge(24, 108, "PDF", "pdf", small=True)
    s += arrow(112, 70, 136, 70)
    green = "#1D7A45"
    s += table(146, 24, 94, 82, 5, 3, green)
    s += '<rect x="143.5" y="21.5" width="99" height="87" rx="8" fill="none" stroke="url(#g_green)" stroke-width="2"></rect>'
    return s + badge(150, 114, "XLSX", "files", green=True, small=True) + badge(180, 114, "CSV", "files", small=True)


def passport_photo():
    pid, face = "1507003211169-0a1dd7228f2d", (.455, .33, .27, .2)
    s = portrait(18, 22, 70, 92, pid, face)
    s += arrow(96, 68, 118, 68)
    # A 4 × 6 print sheet: six photos on white, the head big and centred in each.
    s += '<rect x="128" y="14" width="112" height="76" rx="5" fill="#fff" filter="url(#f_sh)"></rect>'
    for r in range(2):
        for k in range(3):
            x, y = 133 + k * 35, 19 + r * 34
            cid = uid("pp")
            s += (f'<clipPath id="{cid}"><rect x="{x}" y="{y}" width="32" height="32"></rect></clipPath>'
                  f'<rect x="{x}" y="{y}" width="32" height="32" fill="#F4F6F8"></rect>'
                  f'<g clip-path="url(#{cid})"><image href="{photo_uri(pid)}" x="{x - 1.5}" y="{y + 1}" width="35" height="45" preserveAspectRatio="xMidYMid slice"></image></g>'
                  f'<rect x="{x}" y="{y}" width="32" height="32" fill="none" stroke="#D5DADF" stroke-width=".6"></rect>')
    s += '<rect x="125.5" y="11.5" width="117" height="81" rx="7.5" fill="none" stroke="url(#g_green)" stroke-width="2"></rect>'
    return s + chip(184, 100, "2 × 2 in", "green") + chip(184, 120, "US · UK · EU · India")


def enhance_photos():
    pid = next_photo()
    fid, gid = uid("ed"), uid("eg")
    s = (f'<filter id="{fid}"><feColorMatrix type="saturate" values=".35"></feColorMatrix>'
         f'<feComponentTransfer><feFuncR type="linear" slope=".7" intercept=".12"></feFuncR><feFuncG type="linear" slope=".7" intercept=".12"></feFuncG>'
         f'<feFuncB type="linear" slope=".7" intercept=".12"></feFuncB></feComponentTransfer></filter>'
         f'<filter id="{gid}"><feColorMatrix type="saturate" values="0"></feColorMatrix></filter>')
    s += '<rect x="16" y="30" width="80" height="62" rx="6" fill="#fff" filter="url(#f_sh)"></rect>'
    s += f'<g filter="url(#{fid})">{pic(19, 33, 74, 56, pid, rx=4) if pid else scene(19, 33, 74, 56)}</g>'
    s += chip(56, 100, "Dull")
    s += arrow(104, 62, 126, 60)
    s += '<rect x="136" y="14" width="104" height="78" rx="6" fill="#fff" filter="url(#f_sh)"></rect>'
    s += pic(139, 17, 98, 72, pid, rx=4) if pid else scene(139, 17, 98, 72)
    s += '<rect x="133.5" y="11.5" width="109" height="83" rx="8.5" fill="none" stroke="url(#g_green)" stroke-width="2"></rect>'
    s += sparkle(232, 20, 7, "#FFFFFF")
    s += '<rect x="136" y="100" width="40" height="30" rx="4" fill="#fff" filter="url(#f_sh)"></rect>'
    s += f'<g filter="url(#{gid})">{pic(138, 102, 36, 26, pid, rx=3) if pid else scene(138, 102, 36, 26)}</g>'
    return s + chip(210, 108, "Auto", "green")


def pdf_to_powerpoint():
    s = doc(22, 16, 80, 104, cat="pdf", lines=6)
    s += badge(28, 104, "PDF", "pdf", small=True)
    s += arrow(110, 68, 132, 68)
    s += slide(150, 30, 92, 58) + slide(142, 38, 92, 58, ring=True)
    # A text cursor in the slide's title: the text can be edited.
    s += '<rect x="189" y="44.5" width="1.4" height="7" fill="#1F7FE0"></rect>'
    return s + badge(150, 108, "PPTX", "files", small=True) + chip(208, 108, "Editable", "green")


def pdf_to_epub():
    s = doc(16, 16, 80, 104, cat="pdf", lines=7)
    s += badge(22, 104, "PDF", "pdf", small=True)
    s += arrow(104, 68, 126, 68)
    # An e-reader: text that reflows at a bigger size.
    s += '<rect x="150" y="10" width="76" height="118" rx="10" fill="#2A2F35" filter="url(#f_sh)"></rect>'
    s += '<rect x="156" y="17" width="64" height="98" rx="3" fill="#FAF8F3"></rect>'
    s += f'<rect x="162" y="24" width="34" height="4" rx="1.5" fill="{INK}"></rect>'
    pid = next_photo()
    s += pic(162, 33, 52, 26, pid, rx=2) if pid else scene(162, 33, 52, 26)
    s += ''.join(f'<rect x="162" y="{65 + i * 7}" width="{[52, 46, 50, 38, 48, 30][i]}" height="3" rx="1.5" fill="#BFC5CB"></rect>' for i in range(6))
    s += '<rect x="147.5" y="7.5" width="81" height="123" rx="12.5" fill="none" stroke="url(#g_green)" stroke-width="2"></rect>'
    return s + badge(196, 118, "EPUB", "files", green=True, small=True)


def split_image():
    pid = next_photo()
    s = '<rect x="14" y="34" width="84" height="62" rx="5" fill="#fff" filter="url(#f_sh)"></rect>'
    s += pic(17, 37, 78, 56, pid, rx=3) if pid else scene(17, 37, 78, 56)
    s += arrow(104, 66, 126, 66)
    # The same picture as nine square tiles with gaps, as on an Instagram profile.
    x0, y0, t, g = 138, 14, 31, 3
    full = 3 * t + 2 * g
    for r in range(3):
        for k in range(3):
            x, y = x0 + k * (t + g), y0 + r * (t + g)
            cid = uid("st")
            s += (f'<rect x="{x}" y="{y}" width="{t}" height="{t}" fill="#fff" filter="url(#f_sh)"></rect>'
                  f'<clipPath id="{cid}"><rect x="{x}" y="{y}" width="{t}" height="{t}"></rect></clipPath>'
                  f'<g clip-path="url(#{cid})">' + (real(x0, y0, full, full, pid) if pid else scene(x0, y0, full, full)) + '</g>')
    s += f'<rect x="{x0 - 2.5}" y="{y0 - 2.5}" width="{full + 5}" height="{full + 5}" rx="4" fill="none" stroke="url(#g_green)" stroke-width="2"></rect>'
    return s + chip(56, 108, "1 photo") + chip(185, 118, "3 × 3 grid", "green")


def jwt_decoder():
    lines = [[("eyJhbGciOiJIUzI1", PUN)], [("NiJ9.eyJzdWIiOi", PUN)], [("JhZG1pbiIsImV4", PUN)], [("cCI6MTcw…", PUN)]]
    s = code_card(12, 30, 100, 62, lines, "JWT")
    s += arrow(118, 60, 138, 60)
    decoded = [[("{", PUN)], [('  "sub": ', KEY), ('"user_8f2c"', STR)], [('  "role": ', KEY), ('"admin"', STR)],
               [('  "exp": ', KEY), ("in 55 min", NUM)], [("}", PUN)]]
    s += code_card(146, 14, 100, 76, decoded, "JSON", ring=True)
    return s + chip(196, 102, "Signature OK", "green") + chip(62, 104, "Paste a token")


LAUNCH += [
    ("pdf", "pdf-to-excel", pdf_to_excel), ("images", "passport-photo", passport_photo), ("images", "enhance-photos", enhance_photos),
    ("pdf", "pdf-to-powerpoint", pdf_to_powerpoint), ("pdf", "pdf-to-epub", pdf_to_epub), ("images", "split-image", split_image),
    ("files", "jwt-decoder", jwt_decoder),
]


# ---------- Next 50: weeks 1, 5, 6 and 7 ----------
WORD = "#2B6CB0"


def cursor(x, y, h=8, color="#1F7FE0"):
    return f'<rect x="{x}" y="{y}" width="1.4" height="{h}" fill="{color}"></rect>'


def pdf_to_word():
    s = doc(18, 16, 80, 104, cat="pdf", lines=7)
    s += badge(24, 104, "PDF", "pdf", small=True)
    s += arrow(106, 68, 130, 68)
    s += doc(146, 14, 82, 104, cat="files", lines=7, ring=True)
    s += f'<rect x="146" y="14" width="72" height="9" fill="{WORD}" fill-opacity=".9"></rect>'
    s += cursor(190, 47)
    return s + badge(152, 102, "DOCX", "files", green=True, small=True) + chip(214, 120, "Editable", "green")


def word_to_pdf():
    s = doc(22, 18, 78, 102, cat="files", lines=7)
    s += f'<rect x="22" y="18" width="68" height="9" fill="{WORD}" fill-opacity=".9"></rect>'
    s += badge(28, 104, "DOCX", "files", small=True)
    s += arrow(108, 68, 132, 68)
    s += doc(146, 16, 80, 104, cat="pdf", lines=7, ring=True)
    return s + badge(152, 104, "PDF", "pdf", green=True, small=True) + chip(204, 128 - 8, ".doc too")


def bars(x, y, w, h, seed=3):
    """A 1D barcode: black bars of varied widths."""
    widths = [1, 2, 1, 3, 1, 1, 2, 1, 3, 2, 1, 1, 2, 3, 1, 2, 1, 1, 3, 1, 2, 2, 1, 3, 1, 1, 2, 1]
    s, xx, i, black = "", x, seed, True
    unit = w / 62
    while xx < x + w - unit:
        bw = widths[i % len(widths)] * unit
        if black:
            s += f'<rect x="{xx:.1f}" y="{y}" width="{bw:.1f}" height="{h}" fill="{INK}"></rect>'
        xx += bw
        i, black = i + 1, not black
    return s


def barcode_maker():
    c = CAT["images"]["c"]
    s = code_card(14, 40, 88, 52, [[("4006381333931", INK)], [("EAN-13", PUN)]], "TXT")
    s += arrow(108, 66, 130, 66)
    s += plain_card(138, 18, 104, 82, ring=True)
    s += bars(150, 28, 80, 50)
    s += f'<text x="190" y="90" text-anchor="middle" font-size="8.5" font-weight="700" {MONO} fill="{INK}" letter-spacing="1.4">4006381333931</text>'
    return s + chip(170, 112, "PNG · SVG", "green") + chip(62, 104, "Code 128 · UPC") + sparkle(240, 14, 4.5, c)


def word_counter():
    c = CAT["files"]["c"]
    s = doc(18, 18, 80, 104, cat="files", lines=8)
    s += arrow(106, 66, 128, 66)
    s += plain_card(138, 20, 104, 92, ring=True)
    s += f'<text x="190" y="50" text-anchor="middle" font-size="22" font-weight="800" fill="{INK}">1,284</text>'
    s += f'<text x="190" y="61" text-anchor="middle" font-size="6.5" font-weight="800" fill="#9AA2AA" letter-spacing=".5">WORDS</text>'
    s += '<line x1="150" x2="230" y1="70" y2="70" stroke="#EEF0F2"></line>'
    for i, (k, v) in enumerate([("Characters", "7,912"), ("Sentences", "68"), ("Reading", "5 min")]):
        y = 82 + i * 10
        s += f'<text x="150" y="{y}" font-size="6.4" fill="#8B9096">{k}</text><text x="230" y="{y}" text-anchor="end" font-size="6.6" font-weight="700" fill="{c}">{v}</text>'
    return s + badge(24, 104, "DOCX", "files", small=True)


def base64_tool():
    s = file_icon(26, 30, 56, 70, CAT["images"]["c"], "PNG", photo=True)
    s += arrow(90, 64, 114, 64)
    lines = [[("data:image/png;", KEY)], [("base64,iVBORw0K", PUN)], [("GgoAAAANSUhEUg", PUN)], [("AAAAEAAAABCAYA", PUN)], [("AAAfFcSJAAAAD…", PUN)]]
    s += code_card(122, 18, 122, 84, lines, "B64", ring=True)
    return s + chip(54, 110, "Any file") + chip(183, 112, "Encode · decode", "green")


def powerpoint_to_pdf():
    s = slide(26, 22, 96, 60) + slide(18, 30, 96, 60)
    s += badge(24, 98, "PPTX", "files", small=True)
    s += arrow(122, 66, 144, 66)
    s += doc(156, 16, 78, 104, cat="pdf", lines=3, ring=True)
    s += slide(166, 42, 58, 34)
    return s + badge(162, 104, "PDF", "pdf", green=True, small=True) + chip(66, 118, "Uses Keynote")


def excel_to_pdf():
    green = "#1D7A45"
    s = table(14, 26, 104, 76, 5, 4, green)
    s += badge(20, 108, "XLSX", "files", small=True) + badge(56, 108, "CSV", "files", small=True)
    s += arrow(124, 64, 146, 64)
    s += doc(156, 14, 78, 106, cat="pdf", lines=0, ring=True)
    s += table(164, 30, 62, 50, 5, 3, CAT["pdf"]["c"])
    return s + badge(162, 104, "PDF", "pdf", green=True, small=True) + chip(205, 128 - 8, "Fits the page")


def uuid_generator():
    rows = ["3f2b8c1e-9d4a-4b7e", "a71c04d2-55e9-4f13", "0e9d6b7a-c2f8-4a61", "c4485e10-7b3d-4e2a", "91fa2c37-0d6e-48b9"]
    lines = [[(r, NUM if i % 2 == 0 else KEY), ("…", PUN)] for i, r in enumerate(rows)]
    s = code_card(16, 16, 128, 82, lines, "TXT", ring=True)
    s += chip(204, 36, "v4 random") + chip(204, 58, "v7 sortable", "green") + chip(204, 80, "× 100")
    return s + chip(80, 112, "One per line or CSV")


def reverse_media():
    s = video(18, 28, 96, 64)
    s += chip(66, 102, "▶ 0:00 → 0:12")
    s += arrow(120, 60, 142, 60)
    s += video(150, 24, 92, 62, ring=True)
    # Rewind mark over the reversed clip.
    s += (f'<rect x="178" y="40" width="36" height="22" rx="11" fill="#fff" fill-opacity=".9"></rect>'
          f'<path d="M195 44 L185 51 L195 58 Z M206 44 L196 51 L206 58 Z" fill="{CAT["video"]["c"]}"></path>')
    return s + chip(196, 96, "Reversed", "green") + chip(196, 116, "Boomerang")


def eq_sliders(x, y, h, levels, color):
    s = ""
    for i, lv in enumerate(levels):
        xx = x + i * 12.5
        s += f'<line x1="{xx}" x2="{xx}" y1="{y}" y2="{y + h}" stroke="#E2E5E8" stroke-width="3" stroke-linecap="round"></line>'
        ky = y + h * (1 - lv)
        s += f'<line x1="{xx}" x2="{xx}" y1="{ky:.1f}" y2="{y + h}" stroke="{color}" stroke-width="3" stroke-linecap="round"></line>'
        s += f'<circle cx="{xx}" cy="{ky:.1f}" r="4" fill="#fff" stroke="{color}" stroke-width="1.6"></circle>'
    return s


def audio_eq():
    c = CAT["audio"]["c"]
    s = audio_card(14, 40, 92, 56, ext="MP3")
    s += arrow(112, 68, 134, 68)
    s += plain_card(142, 16, 100, 92, ring=True)
    s += eq_sliders(155, 28, 56, [.9, .75, .5, .45, .5, .55, .6], c)
    labels = [("BASS", 156), ("TREBLE", 226)]
    s += ''.join(f'<text x="{x}" y="98" text-anchor="middle" font-size="5.6" font-weight="800" fill="#9AA2AA" letter-spacing=".3">{t}</text>' for t, x in labels)
    return s + chip(192, 118, "Bass boost", "green")


def url_encode():
    s = code_card(10, 22, 120, 52, [[("search?q=caf", PUN), ("%C3%A9", "#E5484D")], [("%20", "#E5484D"), ("near", PUN), ("%26", "#E5484D"), ("me", PUN)]], "URL")
    s += arrow(70, 82, 110, 98, lift=-10)
    decoded = [[("search", KEY), ("?", PUN)], [("q = ", PUN), ("café near&me", STR)]]
    s += code_card(118, 74, 128, 50, decoded, "TEXT", ring=True)
    return s + chip(196, 34, "%20 → space", "green") + chip(196, 56, "HTML entities")


def regex_tester():
    c = CAT["files"]["c"]
    s = code_card(14, 14, 232, 26, [[("/", PUN), ("[\\w.]+@[\\w.]+", NUM), ("/g", PUN)]], "REGEX")
    s += plain_card(14, 50, 232, 62, ring=True)
    lines = [("Write to ", "anna@mail.com", " or"), ("", "team@filecaddy.app", " for help."), ("Phone 555 0199 isn't a match.", "", "")]
    for i, (a, m, b) in enumerate(lines):
        y = 66 + i * 14
        tx = 22
        s += f'<text x="{tx}" y="{y}" font-size="7.4" {MONO} xml:space="preserve"><tspan fill="{INK}">{a}</tspan>'
        if m:
            s += f'<tspan fill="{c}" font-weight="800" text-decoration="underline">{m}</tspan>'
        s += f'<tspan fill="{INK}">{b}</tspan></text>'
    return s + chip(200, 120, "2 matches", "green") + chip(70, 120, "Groups · replace")


def change_pitch():
    c = CAT["audio"]["c"]
    s = audio_card(14, 40, 92, 56, ext="M4A")
    s += arrow(112, 68, 134, 68)
    s += plain_card(142, 22, 100, 78, ring=True)
    s += wave(152, 30, 80, 26, c, n=12, seed=4)
    s += f'<text x="192" y="78" text-anchor="middle" font-size="16" font-weight="800" fill="{INK}">+2</text>'
    s += f'<text x="192" y="90" text-anchor="middle" font-size="6.2" font-weight="800" fill="#9AA2AA" letter-spacing=".4">SEMITONES</text>'
    return s + chip(192, 112, "Same length", "green") + chip(60, 108, "Key change")


def audiogram():
    c = CAT["audio"]["c"]
    s = audio_card(12, 42, 88, 54, ext="MP3")
    s += arrow(106, 68, 128, 66)
    # A 9:16 social video: photo, title, live waveform and a caption.
    s += '<rect x="150" y="8" width="70" height="124" rx="9" fill="#1F2328" filter="url(#f_sh)"></rect>'
    pid = next_photo()
    s += pic(156, 16, 58, 44, pid, rx=4) if pid else scene(156, 16, 58, 44)
    s += f'<text x="185" y="72" text-anchor="middle" font-size="6.6" font-weight="800" fill="#fff">Episode 12</text>'
    s += wave(158, 78, 54, 22, c, n=12, seed=2)
    s += '<rect x="158" y="108" width="54" height="10" rx="3" fill="#fff" fill-opacity=".14"></rect><rect x="162" y="112" width="46" height="2.4" rx="1.2" fill="#fff"></rect>'
    s += '<rect x="147.5" y="5.5" width="75" height="129" rx="11.5" fill="none" stroke="url(#g_green)" stroke-width="2"></rect>'
    return s + chip(56, 110, "9:16 · 1:1 · 16:9")


def photos_to_video():
    s = ""
    for i in range(3):
        s += photo(14 + i * 12, 22 + i * 12, 64, 48, rot=(-8 + i * 6))
    s += arrow(108, 64, 130, 64)
    s += video(140, 26, 104, 66, ring=True)
    # Cross-fade marks on the timeline.
    s += ''.join(f'<rect x="{150 + i * 20}" y="100" width="16" height="10" rx="2" fill="#fff" stroke="#E2E5E8"></rect>' for i in range(4))
    return s + chip(192, 120, "Slideshow + music", "green") + chip(52, 116, "Photos")


def make_pdf_fillable():
    c = CAT["pdf"]["c"]
    s = doc(16, 16, 80, 106, cat="pdf", lines=0)
    for i in range(3):
        y = 44 + i * 18
        s += f'<rect x="26" y="{y}" width="22" height="2.5" rx="1.2" fill="#C9CED3"></rect><line x1="52" x2="86" y1="{y + 3}" y2="{y + 3}" stroke="{INK}" stroke-width=".8"></line>'
    s += '<rect x="26" y="98" width="7" height="7" fill="none" stroke="#5B6167" stroke-width=".8"></rect><rect x="37" y="100" width="26" height="2.5" rx="1.2" fill="#C9CED3"></rect>'
    s += arrow(104, 68, 128, 68)
    s += doc(140, 14, 86, 110, cat="pdf", lines=0, ring=True)
    for i, txt in enumerate(["Anna Lind", "12 May 1990", ""]):
        y = 42 + i * 18
        s += f'<rect x="150" y="{y + 2}" width="20" height="2.5" rx="1.2" fill="#C9CED3"></rect>'
        s += f'<rect x="174" y="{y - 4}" width="44" height="11" rx="2" fill="{c}" fill-opacity=".1" stroke="{c}" stroke-width=".8"></rect>'
        s += f'<text x="177" y="{y + 4}" font-size="6.2" font-weight="600" fill="{INK}">{txt}</text>'
        if not txt:
            s += cursor(177, y - 2, 7, c)
    s += f'<rect x="150" y="96" width="9" height="9" rx="1.5" fill="{c}" fill-opacity=".1" stroke="{c}" stroke-width=".8"></rect><path d="M152 100.5 l2 2 l3.5 -4" fill="none" stroke="{c}" stroke-width="1.3"></path>'
    return s + chip(184, 126 - 6, "Fillable", "green")


def blur_background():
    pid = "1517849845537-4d257902454a"
    bg = "1469474968028-56623f02e42e"
    fid = uid("bb")
    cut = real
    s = '<rect x="12" y="30" width="96" height="74" rx="6" fill="#fff" filter="url(#f_sh)"></rect>'
    s += pic(15, 33, 90, 68, bg, rx=4)
    s += f'<g>{cut(26, 40, 68, 61, pid + "-cutout.png")}</g>'
    s += arrow(114, 66, 136, 66)
    s += f'<filter id="{fid}" x="-10%" y="-10%" width="120%" height="120%"><feGaussianBlur stdDeviation="3.2"></feGaussianBlur></filter>'
    s += '<rect x="144" y="16" width="100" height="96" rx="6" fill="#fff" filter="url(#f_sh)"></rect>'
    cid = uid("bc")
    s += f'<clipPath id="{cid}"><rect x="147" y="19" width="94" height="90" rx="4"></rect></clipPath>'
    s += f'<g clip-path="url(#{cid})"><g filter="url(#{fid})">{real(140, 15, 110, 98, bg)}</g></g>'
    s += real(152, 27, 84, 82, pid + "-cutout.png")
    s += '<rect x="141.5" y="13.5" width="105" height="101" rx="8.5" fill="none" stroke="url(#g_green)" stroke-width="2"></rect>'
    return s + chip(194, 122, "Portrait look", "green")


def translate_documents():
    c = CAT["files"]["c"]
    s = text_card(14, 24, 96, 84, [("Welcome!", INK, 800), ("", INK, 400), ("Thank you for", INK, 500), ("your order.", INK, 500), ("", INK, 400), ("See you soon.", "#8B9096", 500)])
    s += badge(87, 30, "EN", "files", small=True)
    s += arrow(116, 64, 138, 64)
    s += text_card(146, 18, 98, 90, [("¡Bienvenido!", INK, 800), ("", INK, 400), ("Gracias por", INK, 500), ("su pedido.", INK, 500), ("", INK, 400), ("Hasta pronto.", "#8B9096", 500)], ring=True)
    s += badge(221, 24, "ES", "files", green=True, small=True)
    return s + chip(195, 122, "On this Mac", "green") + sparkle(242, 12, 4.5, c)


def merge_word_documents():
    s = ""
    for i in range(3):
        x, y = 14 + i * 16, 18 + i * 10
        s += doc(x, y, 58, 78, cat="files", lines=5)
        s += f'<rect x="{x}" y="{y}" width="48" height="7" fill="{WORD}" fill-opacity=".9"></rect>'
    s += badge(50, 110, "DOCX ×3", "files", small=True)
    s += arrow(112, 64, 136, 64)
    s += doc(150, 14, 80, 108, cat="files", lines=8, ring=True)
    s += f'<rect x="150" y="14" width="70" height="9" fill="{WORD}" fill-opacity=".9"></rect>'
    return s + badge(156, 106, "DOCX", "files", green=True, small=True) + chip(204, 128 - 8, "One file")


def mail_window(x, y, w, h, ring=False):
    s = window(x, y, w, h)
    rows = [("From", "Maria Ortiz"), ("To", "you"), ("Subject", "Contract v2")]
    for i, (k, v) in enumerate(rows):
        yy = y + 24 + i * 10
        s += f'<text x="{x + 8}" y="{yy}" font-size="6" fill="#8B9096">{k}</text><text x="{x + 34}" y="{yy}" font-size="6.2" font-weight="700" fill="{INK}">{v}</text>'
    s += f'<line x1="{x + 8}" x2="{x + w - 8}" y1="{y + 50}" y2="{y + 50}" stroke="#EEF0F2"></line>'
    s += ''.join(f'<rect x="{x + 8}" y="{y + 56 + i * 7}" width="{(w - 16) * [1, .9, .7][i]:.1f}" height="2.4" rx="1.2" fill="{LINE}"></rect>' for i in range(3))
    if ring:
        s += f'<rect x="{x - 2.5}" y="{y - 2.5}" width="{w + 5}" height="{h + 5}" rx="9.5" fill="none" stroke="url(#g_green)" stroke-width="2"></rect>'
    return s


def email_to_pdf():
    s = mail_window(12, 20, 108, 84)
    s += badge(18, 110, "EML", "files", small=True) + badge(44, 110, "MSG", "files", small=True)
    s += arrow(126, 62, 148, 62)
    s += doc(156, 14, 78, 106, cat="pdf", lines=6, ring=True)
    s += f'<rect x="166" y="38" width="50" height="16" rx="2" fill="{CAT["pdf"]["c"]}" fill-opacity=".08"></rect>'
    return s + badge(162, 104, "PDF", "pdf", green=True, small=True)


def paperclip(cx, cy, s=1.0, color="#5B6167"):
    return (f'<path d="M{cx + 4 * s:.1f} {cy - 8 * s:.1f} V{cy + 6 * s:.1f} a{4 * s:.1f} {4 * s:.1f} 0 0 1 -{8 * s:.1f} 0 V{cy - 10 * s:.1f} '
            f'a{2.6 * s:.1f} {2.6 * s:.1f} 0 0 1 {5.2 * s:.1f} 0 V{cy + 4 * s:.1f}" fill="none" stroke="{color}" stroke-width="{1.6 * s:.1f}" stroke-linecap="round"></path>')


def open_winmail_dat():
    s = file_icon(24, 28, 62, 78, "#5B6167", "winmail.dat")
    s += f'<text x="55" y="66" text-anchor="middle" font-size="16" fill="#C9CED3">?</text>'
    s += arrow(94, 66, 118, 66)
    s += folder(126, 18, 118, 96, "files", "")
    s += file_icon(138, 34, 30, 40, CAT["pdf"]["c"], "PDF")
    s += file_icon(174, 34, 30, 40, WORD, "DOCX")
    s += file_icon(210, 34, 30, 40, CAT["images"]["c"], "JPG", photo=True)
    s += paperclip(232, 20, .8, "#fff")
    s += '<rect x="123.5" y="16.5" width="123" height="100" rx="8" fill="none" stroke="url(#g_green)" stroke-width="2"></rect>'
    return s + chip(184, 124, "3 attachments", "green")


def cylinder(cx, y, w, h, color):
    rx, ry = w / 2, w * .16
    return (f'<path d="M{cx - rx} {y} V{y + h} A{rx} {ry} 0 0 0 {cx + rx} {y + h} V{y}" fill="url(#g_files)" filter="url(#f_sh)"></path>'
            f'<ellipse cx="{cx}" cy="{y}" rx="{rx}" ry="{ry}" fill="#5FE0CC"></ellipse>'
            + ''.join(f'<path d="M{cx - rx} {y + h * k / 3:.1f} A{rx} {ry} 0 0 0 {cx + rx} {y + h * k / 3:.1f}" fill="none" stroke="#fff" stroke-opacity=".45" stroke-width="1.2"></path>' for k in (1, 2)))


def open_sqlite():
    s = cylinder(58, 34, 64, 62, CAT["files"]["c"])
    s += badge(38, 112, "SQLITE", "files", small=True)
    s += arrow(98, 64, 122, 64)
    s += table(132, 20, 110, 80, 5, 3, "#1D7A45")
    s += '<rect x="129.5" y="17.5" width="115" height="85" rx="8" fill="none" stroke="url(#g_green)" stroke-width="2"></rect>'
    return s + badge(138, 110, "XLSX", "files", green=True, small=True) + chip(204, 116, "CSV · JSON")


def remove_object():
    beach, dog = "1507525428034-b723cf961d3e", "1517849845537-4d257902454a-cutout.png"
    s = '<rect x="10" y="26" width="112" height="78" rx="6" fill="#fff" filter="url(#f_sh)"></rect>'
    s += pic(13, 29, 106, 72, beach, rx=4)
    cid = uid("ro")
    s += f'<clipPath id="{cid}"><rect x="13" y="29" width="106" height="72" rx="4"></rect></clipPath><g clip-path="url(#{cid})">{real(70, 58, 44, 44, dog)}</g>'
    # The marked area: a dashed box over the dog that wandered into the shot.
    s += '<rect x="72" y="58" width="40" height="41" rx="3" fill="#1F7FE0" fill-opacity=".12" stroke="#1F7FE0" stroke-width="1.4" stroke-dasharray="3 2"></rect>'
    s += arrow(126, 64, 146, 64)
    s += '<rect x="148" y="20" width="102" height="72" rx="6" fill="#fff" filter="url(#f_sh)"></rect>'
    s += pic(151, 23, 96, 66, beach, rx=4)
    s += '<rect x="145.5" y="17.5" width="107" height="77" rx="8.5" fill="none" stroke="url(#g_green)" stroke-width="2"></rect>'
    return s + sparkle(236, 34, 5, "#FFFFFF") + chip(66, 114, "Mark it") + chip(199, 104, "Gone", "green")


def convert_fonts():
    c = CAT["files"]["c"]
    s = plain_card(16, 26, 84, 80)
    s += f'<text x="58" y="78" text-anchor="middle" font-size="40" font-weight="700" fill="{INK}" font-family="Georgia, serif">Aa</text>'
    s += badge(24, 88, "WOFF2", "files", small=True)
    s += arrow(106, 64, 128, 64)
    for i, ext in enumerate(["TTF", "OTF", "WOFF"]):
        y = 16 + i * 38
        s += plain_card(138, y, 104, 30, ring=(i == 0))
        s += f'<text x="150" y="{y + 21}" font-size="15" font-weight="700" fill="{INK}" font-family="Georgia, serif">Aa</text>'
        s += f'<rect x="176" y="{y + 10}" width="26" height="2.6" rx="1.3" fill="{LINE}"></rect><rect x="176" y="{y + 16}" width="18" height="2.6" rx="1.3" fill="{LINE}"></rect>'
        s += badge(212, y + 10, ext, "files", small=True, green=(i == 0))
    return s + sparkle(242, 12, 4, c)


def add_subtitle_track():
    s = video(14, 18, 132, 84)
    # The player's subtitles menu: tracks to switch on and off.
    s += plain_card(152, 20, 92, 86, ring=True)
    s += f'<text x="160" y="34" font-size="6.4" font-weight="800" fill="#9AA2AA" letter-spacing=".4">SUBTITLES</text>'
    for i, (lang, on) in enumerate([("Off", False), ("English", True), ("Français", False), ("Español", False)]):
        y = 46 + i * 14
        if on:
            s += f'<path d="M160 {y - 3} l2.5 2.5 l4.5 -5" fill="none" stroke="{CAT["video"]["c"]}" stroke-width="1.5" stroke-linecap="round"></path>'
        s += f'<text x="172" y="{y}" font-size="7.2" font-weight="{700 if on else 500}" fill="{INK}">{lang}</text>'
    s += '<rect x="124" y="84" width="18" height="12" rx="2.5" fill="#fff" fill-opacity=".9"></rect><text x="133" y="92.5" text-anchor="middle" font-size="6.4" font-weight="800" fill="#1F2328">CC</text>'
    return s + chip(80, 114, "No re-encode") + chip(198, 122 - 4, "SRT · VTT", "green")


def watermark_video():
    s = video(20, 16, 150, 96, ring=True)
    s += f'<text x="158" y="88" text-anchor="end" font-size="9" font-weight="800" fill="#fff" fill-opacity=".85">@yourname</text>'
    s += f'<rect x="30" y="24" width="18" height="18" rx="4" fill="#fff" fill-opacity=".8"></rect>{sparkle(39, 33, 5, CAT["video"]["c"])}'
    return s + chip(212, 40, "Logo") + chip(212, 62, "Text") + chip(212, 84, "Tiled", "green")


def beautify_images():
    pid = "1498050108023-c5249f4df085"
    s = '<rect x="14" y="40" width="82" height="54" rx="1" fill="#fff" filter="url(#f_sh)"></rect>' + pic(14, 40, 82, 54, pid, rx=0)
    s += arrow(102, 66, 124, 66)
    gid = uid("bg")
    s += (f'<linearGradient id="{gid}" x1="0" y1="0" x2="1" y2="1"><stop offset="0" stop-color="#7C3AED"></stop><stop offset="1" stop-color="#1F7FE0"></stop></linearGradient>'
          f'<rect x="132" y="14" width="112" height="100" rx="8" fill="url(#{gid})" filter="url(#f_sh)"></rect>')
    s += '<rect x="146" y="32" width="84" height="62" rx="7" fill="#fff" filter="url(#f_sh2)"></rect>' + pic(146, 32, 84, 62, pid, rx=7)
    s += '<rect x="129.5" y="11.5" width="117" height="105" rx="10.5" fill="none" stroke="url(#g_green)" stroke-width="2"></rect>'
    return s + chip(55, 104, "Screenshot") + chip(188, 124 - 2, "Rounded + shadow", "green")


def side_by_side_video():
    s = video(12, 34, 56, 38, prog=.3) + video(20, 80, 56, 38, prog=.6)
    s += arrow(84, 72, 106, 70)
    # One frame holding both clips side by side.
    s += '<rect x="114" y="24" width="130" height="82" rx="7" fill="#1F2328" filter="url(#f_sh)"></rect>'
    s += pic(117, 27, 61, 64, next_photo() or "1502680390469-be75c86b636f", rx=4)
    s += pic(180, 27, 61, 64, next_photo() or "1558981806-ec527fa84c39", rx=4)
    s += f'<line x1="121" y1="100.5" x2="237" y2="100.5" stroke="{CAT["video"]["c"]}" stroke-width="2" stroke-linecap="round"></line>'
    s += '<rect x="111.5" y="21.5" width="135" height="87" rx="9.5" fill="none" stroke="url(#g_green)" stroke-width="2"></rect>'
    return s + chip(179, 120, "Side by side · grid · PiP", "green")


def live_photo_to_video():
    pid = "1543466835-00a7907e9de1"
    s = '<rect x="16" y="22" width="80" height="92" rx="6" fill="#fff" filter="url(#f_sh)"></rect>' + pic(19, 25, 74, 86, pid, rx=4)
    # The Live Photo mark: rings round a dot.
    s += ('<g transform="translate(30 36)"><circle r="7" fill="none" stroke="#fff" stroke-width="1" stroke-dasharray="1.2 1.4"></circle>'
          '<circle r="4.2" fill="none" stroke="#fff" stroke-width="1.1"></circle><circle r="1.6" fill="#fff"></circle></g>'
          '<text x="41" y="39" font-size="6.8" font-weight="800" fill="#fff">LIVE</text>')
    s += badge(22, 120 - 2, "HEIC + MOV", "images", small=True)
    s += arrow(104, 66, 126, 66)
    s += '<rect x="136" y="18" width="78" height="96" rx="7" fill="#1F2328" filter="url(#f_sh)"></rect>' + pic(139, 21, 72, 82, pid, rx=4)
    s += f'<line x1="142" y1="108.5" x2="208" y2="108.5" stroke="#fff" stroke-opacity=".25" stroke-width="2" stroke-linecap="round"></line><line x1="142" y1="108.5" x2="170" y2="108.5" stroke="{CAT["video"]["c"]}" stroke-width="2" stroke-linecap="round"></line>'
    s += '<rect x="133.5" y="15.5" width="83" height="101" rx="9.5" fill="none" stroke="url(#g_green)" stroke-width="2"></rect>'
    return s + badge(222, 34, "MP4", "video", green=True, small=True) + badge(222, 50, "GIF", "video", small=True)


def find_large_files():
    c = CAT["files"]["c"]
    s = folder(16, 36, 80, 64, "files", "Home")
    s += arrow(102, 66, 124, 66)
    s += plain_card(132, 14, 112, 104, ring=True)
    rows = [("iPhone backup", "48 GB", 1), ("Movies", "31 GB", .66), ("Installers", "12 GB", .3), ("DerivedData", "9 GB", .22), ("Downloads", "6 GB", .15)]
    for i, (name, size, f) in enumerate(rows):
        y = 28 + i * 18
        s += f'<text x="140" y="{y}" font-size="6.6" font-weight="700" fill="{INK}">{name}</text><text x="236" y="{y}" text-anchor="end" font-size="6.4" font-weight="700" fill="{c}">{size}</text>'
        s += f'<rect x="140" y="{y + 4}" width="96" height="3.4" rx="1.7" fill="#EEF0F2"></rect><rect x="140" y="{y + 4}" width="{96 * f:.1f}" height="3.4" rx="1.7" fill="url(#g_files)"></rect>'
    return s + chip(56, 112, "Read-only report")


LAUNCH += [
    ("pdf", "pdf-to-word", pdf_to_word), ("files", "word-to-pdf", word_to_pdf), ("images", "barcode-maker", barcode_maker),
    ("files", "word-counter", word_counter), ("files", "base64", base64_tool), ("pdf", "powerpoint-to-pdf", powerpoint_to_pdf),
    ("pdf", "excel-to-pdf", excel_to_pdf), ("files", "uuid-generator", uuid_generator),
    ("video", "reverse-media", reverse_media), ("audio", "audio-eq", audio_eq), ("files", "url-encode", url_encode),
    ("files", "regex-tester", regex_tester), ("audio", "change-pitch", change_pitch), ("video", "audiogram", audiogram),
    ("video", "photos-to-video", photos_to_video),
    ("pdf", "make-pdf-fillable", make_pdf_fillable), ("images", "blur-background", blur_background),
    ("files", "translate-documents", translate_documents), ("files", "merge-word-documents", merge_word_documents),
    ("pdf", "email-to-pdf", email_to_pdf), ("files", "open-winmail-dat", open_winmail_dat), ("files", "open-sqlite", open_sqlite),
    ("images", "remove-object", remove_object), ("files", "convert-fonts", convert_fonts), ("video", "add-subtitle-track", add_subtitle_track),
    ("video", "watermark-video", watermark_video), ("images", "beautify-images", beautify_images),
    ("video", "side-by-side-video", side_by_side_video), ("video", "live-photo-to-video", live_photo_to_video),
    ("files", "find-large-files", find_large_files),
]
