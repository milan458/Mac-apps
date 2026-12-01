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


def scene(x, y, w, h, dusk=False, person=None):
    """Landscape: sky, sun, two ridges. Optional person (cx, scale)."""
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
    gap = (h * .62) / max(lines, 1)
    widths = [1, .86, .94, .7, .9, .8, .95, .6]
    for i in range(lines):
        yy = top + h * .1 + i * gap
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
    s = (f'{ringe}<rect x="{x}" y="{y}" width="{w}" height="{h}" rx="8" fill="#fff" filter="url(#f_sh)"></rect>'
         f'<rect x="{x + 7}" y="{y + 7}" width="{h * .36:.1f}" height="{h * .36:.1f}" rx="{h * .1:.1f}" fill="url(#g_{cat})"></rect>'
         f'<path d="M{x + 7 + h * .13:.1f} {y + 7 + h * .27:.1f} V{y + 7 + h * .1:.1f} L{x + 7 + h * .27:.1f} {y + 7 + h * .07:.1f}" fill="none" stroke="#fff" stroke-width="1.5" stroke-linecap="round"></path>'
         f'{wave(x + 8, y + h * .55, w - 16, h * .32, c, n=16)}')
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
    s += f'<rect x="50" y="60" width="56" height="9" rx="2" fill="{c}" fill-opacity=".22" transform="rotate(-3 82 72)"></rect>'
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
    for i in range(4):
        y = 34 + i * 21
        s += (f'<text x="34" y="{y + 4}" font-size="8.5" font-family="ui-monospace, Menlo, monospace" fill="#8B9096">{olds[i]}</text>'
              f'<line x1="32" y1="{y + 1}" x2="104" y2="{y + 1}" stroke="#B9BEC3" stroke-width="1"></line>'
              f'<path d="M114 {y + 1} h14 M124 {y - 2} l4 3 l-4 3" fill="none" stroke="#9AA2AA" stroke-width="1.4" stroke-linecap="round"></path>'
              f'<rect x="136" y="{y - 7}" width="90" height="14" rx="4" fill="{c}" fill-opacity=".12"></rect>'
              f'<text x="142" y="{y + 3.5}" font-size="8.5" font-weight="700" font-family="ui-monospace, Menlo, monospace" fill="{CAT["files"]["deep"]}">{news[i]}</text>')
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
