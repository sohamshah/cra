"""Builds Blas Slip, the lettering of Blas's name as a typeface: `python build.py <folder>`. Needs numpy, scikit-image and fontTools."""
import sys, re, os, unicodedata
from concurrent.futures import ProcessPoolExecutor
import numpy as np
from fontTools.fontBuilder import FontBuilder
from fontTools.pens.ttGlyphPen import TTGlyphPen
from fontTools.pens.cu2quPen import Cu2QuPen
from fontTools.feaLib.builder import addOpenTypeFeaturesFromString
import letters as L

CUTS = {"Display": dict(weight=1.0, gap=62, cap=100, space=210, least=36, css=900), "Text": dict(weight=0.46, gap=78, cap=120, space=236, least=44, css=700)}
ROWS = np.arange(-200, 780, 10)
NAME_SVG = os.path.join(os.path.dirname(os.path.abspath(__file__)), "../blas-wordmark-ink.svg")


def logo_letters(path):
    """b, l, a and s as they stand in the logo, in the font's units: its baseline is at 671 and its b is 497 high."""
    found = re.findall(r'<path[^>]*? d="([^"]+)"', open(path).read())[-4:]
    scale, out = L.A / 497, {}
    for name, d in zip("blas", found):
        tokens = re.findall(r"[MCSLHVQZz]|-?\d+(?:\.\d+)?", d); i, loops, pos, cmd = 0, [], None, None
        num = lambda: float(tokens[i])
        while i < len(tokens):
            if tokens[i].isalpha(): cmd = tokens[i]; i += 1
            if cmd in "Zz":
                if np.hypot(*(pos - start)) > 0.01: loops[-1].append((pos, pos + (start - pos) / 3, start - (start - pos) / 3, start))
                pos = start; continue
            count = {"M": 2, "L": 2, "C": 6}[cmd]; v = np.array([float(t) for t in tokens[i:i + count]]).reshape(-1, 2); i += count
            v = np.column_stack([v[:, 0] * scale, (671 - v[:, 1]) * scale])
            if cmd == "M": pos = start = v[0]; loops.append([]); cmd = "L"
            elif cmd == "L": loops[-1].append((pos, pos + (v[0] - pos) / 3, v[0] - (v[0] - pos) / 3, v[0])); pos = v[0]
            else: loops[-1].append((pos, *v)); pos = v[2]
        size = lambda loop: 0.5 * sum(a[0] * d[1] - d[0] * a[1] for a, _, _, d in loop)
        loops = [l for l in loops if l]
        fixed = []
        for k, loop in enumerate(sorted(loops, key=lambda l: -abs(size(l)))):
            if (size(loop) > 0) == (k == 0): loop = [tuple(reversed(p)) for p in reversed(loop)]
            fixed.append(loop)
        out[name] = fixed
    return out


def flat(loop):
    t = np.linspace(0, 1, 17)[:-1, None]
    return np.vstack([(1 - t) ** 3 * a + 3 * t * (1 - t) ** 2 * b + 3 * t * t * (1 - t) * c + t ** 3 * d for a, b, c, d in loop])


def sides(loops):
    """The left and right edge of a letter at each height."""
    lo, hi = np.full(len(ROWS), np.inf), np.full(len(ROWS), -np.inf)
    for loop in loops:
        p = flat(loop); q = np.roll(p, -1, 0)
        n = np.maximum(1, np.ceil(np.abs(q[:, 1] - p[:, 1]) / 5)).astype(int)
        for a, b, k in zip(p, q, n):
            t = np.linspace(0, 1, k + 1); x, y = a[0] + (b[0] - a[0]) * t, a[1] + (b[1] - a[1]) * t
            i = np.round((y - ROWS[0]) / 10).astype(int); ok = (i >= 0) & (i < len(ROWS))
            np.minimum.at(lo, i[ok], x[ok]); np.maximum.at(hi, i[ok], x[ok])
    return lo, hi


def make(args):
    weight, name = args
    return name, L.draw(L.Cut(weight), name).outlines()


def near(edge, reach=4):
    """An edge as its neighbours see it: a corner keeps others away a little above and below itself too."""
    out = edge.copy()
    for d in range(1, reach + 1):
        out = np.minimum(out, np.minimum(np.concatenate([edge[d:], np.full(d, np.inf)]), np.concatenate([np.full(d, np.inf), edge[:-d]])) + d * 1.2)
    return out


def build(style, folder):
    """One cut, its letters drawn at its weight, spaced and kerned by the white between them, and saved."""
    o = CUTS[style]; s = o["weight"]; m = lambda h, t: t + (h - t) * s
    coded = {**L.LOWER, **L.UPPER, **L.FIGURES, **L.MARKS, **L.SPECIAL}
    with ProcessPoolExecutor(6) as pool: shapes = dict(pool.map(make, [(s, n) for n in [*coded, *L.ACCENTS]]))
    if s == 1: shapes.update(logo_letters(NAME_SVG))
    # Spacing: the white beside a letter, no deeper than `cap`, is the same for all of them.
    edges, glyphs, advance, box = {}, {}, {}, {}
    for n, loops in shapes.items():
        lo, hi = sides(loops); pts = np.vstack([flat(l) for l in loops]); x0, x1 = pts[:, 0].min(), pts[:, 0].max()
        if n in L.ACCENTS: left, right = 0.0, 0.0; shift = 0.0; width = 0
        else:
            top = L.X if n in L.LOWER else L.C
            zone = (ROWS >= 0) & (ROWS <= top)
            if pts[:, 1].max() < 300 or pts[:, 1].min() > 300 or not np.isfinite(lo[zone]).any(): zone = np.isfinite(lo)
            depth = lambda e: float(np.minimum(np.where(np.isfinite(e), e, o["cap"]), o["cap"])[zone].mean())
            half = o["gap"] / 2 + m(11, 12) + (m(9, 8) if n in L.UPPER or n in L.FIGURES else 0)
            left, right = max(half - depth(lo - x0), -m(20, 14)), max(half - depth(x1 - hi), -m(20, 14))
            left, right = max(left, o["least"] / 2 - 4), max(right, o["least"] / 2 - 4)
            shift = left - x0; width = int(round(x1 - x0 + left + right))
        pen = TTGlyphPen(None); q = Cu2QuPen(pen, 0.9, reverse_direction=False)
        for loop in loops:
            r = lambda p: (int(round(p[0] + shift)), int(round(p[1])))
            q.moveTo(r(loop[0][0]))
            for a, b, c, d in loop: q.curveTo(r(b), r(c), r(d))
            q.closePath()
        glyphs[n] = pen.glyph(); advance[n] = width; edges[n] = (lo + shift, width - (hi + shift)); box[n] = (x0 + shift, pts[:, 1].min(), x1 + shift, pts[:, 1].max())
    cmap = {ord(ch): n for n, ch in coded.items()}; cmap.update({ord(ch): n for n, ch in L.ACCENTS.items()})
    cmap[0x2011] = "hyphen"; cmap[0x2219] = "periodcentered"; cmap[0xD0] = "Dcroat"

    # Letters with accents, from their parts.
    mark = {ch: n for n, ch in L.ACCENTS.items()}
    gap = m(24, 40)
    def middle(n, high):
        lo, hi = edges[n][0], advance[n] - edges[n][1]; top, low = box[n][3], box[n][1]
        rows = np.isfinite(lo) & ((ROWS > top - 130) if high else (ROWS < low + 110)); return float((lo[rows].min() + hi[rows].max()) / 2)
    parent = {}
    for code in [*range(0xC0, 0x180), 0x1C4 + 9, 0x1CE, 0x1CF, 0x1D0, 0x1D1, 0x1D2, 0x1D3, 0x1D4, *range(0x1E6, 0x1E8), 0x218, 0x219, 0x21A, 0x21B, 0x1E9E]:
        d = unicodedata.normalize("NFD", chr(code))
        if code in cmap or len(d) != 2 or ord(d[0]) not in cmap or d[1] not in mark: continue
        base, a = cmap[ord(d[0])], mark[d[1]]
        if d[1] == "̧" and d[0] in "GKLNRgklnrTt": a = "commaaccentcomb"
        below = a in ("cedillacomb", "commaaccentcomb", "ogonekcomb")
        if base in "ij" and not below: base = "dotless" + base
        name = "uni%04X" % code; pen = TTGlyphPen(glyphs); pen.addComponent(base, (1, 0, 0, 1, 0, 0))
        if below and d[0] == "g": pen.addComponent(a, (-1, 0, 0, -1, int(middle("g", True)), int(L.X + gap - m(60, 50))))
        elif below:
            x = box[base][2] - m(120, 84) if a == "ogonekcomb" and d[0] not in "iI" else middle(base, False); pen.addComponent(a, (1, 0, 0, 1, int(x), 0))
        elif a == "caroncomb" and d[0] in "dtlL":
            pen.addComponent("quoteright", (1, 0, 0, 1, int((box[base][2] if d[0] != "L" else L.C * .42) + m(6, 20) - box["quoteright"][0]), 0))
        else: pen.addComponent(a, (1, 0, 0, 1, int(middle(base, True)), int(box[base][3] + gap)))
        glyphs[name] = pen.glyph(); advance[name] = advance[base] + (int(m(130, 100)) if a == "caroncomb" and d[0] in "dtl" else 0); cmap[code] = name; parent[name] = base

    # Figures of one width, for columns.
    wide = max(advance[n] for n in L.FIGURES)
    for n in L.FIGURES:
        pen = TTGlyphPen(glyphs); pen.addComponent(n, (1, 0, 0, 1, (wide - advance[n]) // 2, 0)); glyphs[n + ".tnum"] = pen.glyph(); advance[n + ".tnum"] = wide

    # Kerning: each pair is moved until the white between them is what it is between two n's.
    main = [n for n in shapes if n not in L.ACCENTS and n not in ("underscore", "bar", "at", "copyright", "registered")]
    def between(a, b):
        r, l = edges[a][1], edges[b][0]
        r, l = near(r), near(l); both = np.isfinite(r) & np.isfinite(l)
        low = (r + l)[both].min() if both.any() else 200
        zone = (ROWS >= 0) & (ROWS <= (L.X if a in L.LOWER or b in L.LOWER else L.C)); c = o["cap"]
        white = np.minimum(np.where(np.isfinite(r), r, c), c) + np.minimum(np.where(np.isfinite(l), l, c), c)
        return float(np.minimum(white, c * 1.5)[zone].mean()), low
    goal = between("n", "n")[0]; kern = []
    group = {}
    for n, b in parent.items(): group.setdefault(b, [b]).append(n)
    for a in main:
        for b in main:
            white, low = between(a, b)
            if a in L.FIGURES and b in L.FIGURES: continue
            k = goal + sum(m(8, 7) for n in (a, b) if n in L.UPPER) - white; k = k * (0.85 if k < 0 else 0.5)
            k = max(k, o["least"] + (m(24, 30) if "quote" in a + b else 0) - low); k = max(-m(120, 104), min(m(60, 60) if "quote" in a + b else m(20, 16), k)); k = int(round(k / 2) * 2)
            if abs(k) >= 6: kern.append((a, b, k))
    space = o["space"]; empty = TTGlyphPen(None).glyph(); pen = TTGlyphPen(None)
    for corners in (((60, 0), (60, 700), (440, 700), (440, 0)), ((110, 50), (390, 50), (390, 650), (110, 650))):
        pen.moveTo(corners[0]); [pen.lineTo(p) for p in corners[1:]]; pen.closePath()
    glyphs = {".notdef": pen.glyph(), "space": empty, **glyphs}; advance.update({".notdef": 500, "space": space}); cmap.update({0x20: "space", 0xA0: "space"})
    cls = lambda n: "[" + " ".join(group.get(n, [n])) + "]"
    fea = "languagesystem DFLT dflt;\nlanguagesystem latn dflt;\nfeature kern {\n" + "\n".join(f"  enum pos {cls(a)} {cls(b)} {k};" if len(group.get(a, [a])) + len(group.get(b, [b])) > 2 else f"  pos {a} {b} {k};" for a, b, k in kern) + "\n} kern;\nfeature tnum {\n" + "\n".join(f"  sub {n} by {n}.tnum;" for n in L.FIGURES) + "\n} tnum;\n"
    fb = FontBuilder(1000, isTTF=True); fb.setupGlyphOrder(list(glyphs)); fb.setupCharacterMap(cmap); fb.setupGlyf(glyphs)
    glyf = fb.font["glyf"]; fb.setupHorizontalMetrics({n: (advance[n], getattr(glyf[n], "xMin", 0) or 0) for n in glyphs})
    fb.setupHorizontalHeader(ascent=920, descent=-240, lineGap=0)
    fb.setupNameTable(dict(copyright="Drawn for Blas from the lettering of its name.", familyName="Blas Slip", styleName=style, uniqueFontIdentifier=f"Blas Slip {style} 1.0", fullName=f"Blas Slip {style}", psName=f"BlasSlip-{style}", version="Version 1.000"))
    fb.setupOS2(sTypoAscender=920, sTypoDescender=-240, sTypoLineGap=0, usWinAscent=960, usWinDescent=280, sxHeight=L.X, sCapHeight=L.C, usWeightClass=o["css"], fsType=0); fb.setupPost(isFixedPitch=0)
    addOpenTypeFeaturesFromString(fb.font, fea)
    fb.font["head"].created = fb.font["head"].modified = 3881433600   # the same file from the same sources
    fb.font.recalcTimestamp = False
    path = os.path.join(folder, f"BlasSlip-{style}.ttf"); fb.save(path); return f"{path}: {len(cmap)} characters, {len(kern)} pairs, {os.path.getsize(path) // 1024} KB"


if __name__ == "__main__":
    for style in sys.argv[2:] or CUTS: print(build(style, sys.argv[1]))
