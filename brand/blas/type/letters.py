"""Every letter as strokes of clay. `s` is the weight: 1 is the logo's, and less is lighter and more open (build.py's CUTS)."""
from clay import Glyph, arc, lump, smax, smin

X, A, C = 530, 745, 718


class Cut:
    def __init__(c, s):
        c.s = s
        m = c.m
        c.V, c.H = m(110, 60), m(88, 51)          # half a stem, half a level stroke
        c.VC, c.HC = m(117, 65), m(95, 55)        # the same in capitals and figures
        c.D = m(-205, -196)
        c.os = m(13, 9)
        c.foot, c.sole = m(86, 44), m(48, 26)     # how round a stem's foot and a bowl's underside meet the line
        c.join = m(26, 16)                        # how softly strokes meet

    def m(c, heavy, text): return text + (heavy - text) * c.s

    # Parts that letters share.
    def stem(c, g, x, top, r=None, lean=0.0, base=None, head=0.96, waist=0.9, k=0):
        r = c.V if r is None else r
        base = r * 0.5 if base is None else base
        g.roll([(x + lean, top - r * head, r * head), (x + lean * 0.45, base + (top - base) * 0.6, r * (waist + 0.02)), (x, base + (top - base) * 0.3, r * waist), (x, base, r)], k)

    def toe(c, g, x, reach, r=None):
        r = c.V if r is None else r
        t = r * c.m(0.74, 0.8)
        g.roll([(x, r * 1.0, r * 0.86), (x + reach, t * 0.9, t)], c.m(120, 70))

    def bowl(c, g, cx, w, bottom, top, hole, turn=0.0, at=None, k=0, n=2.32, slump=0.03):
        """A lump with a hole pressed through it, `at` a place of its own."""
        cy = (bottom + top) / 2
        hx, hy = (cx, cy) if at is None else at
        g.lay(lump(cx, cy, w, top - bottom, n, 0, slump), k)
        g.holes = getattr(g, "holes", []) + [lump(hx, hy, hole[0], hole[1], c.m(2.0, 2.14), turn)]

    def small(c, g, side, bottom=None, top=None):
        """The bowl of a, d, g, q (side 1) or of b, p (side -1), and where its stem stands."""
        m = c.m; w = m(576, 456); bottom = -c.os if bottom is None else bottom; top = X + c.os if top is None else top
        f = (lambda x: x) if side == 1 else (lambda x: w - x); h = (top - bottom) / (X + 2 * c.os)
        c.bowl(g, f(m(238, 214)), m(476, 428), bottom, top, (m(132, 298), m(190, 424) * h - m(0, 4)), turn=m(-34, -7) if side == 1 else m(-8, 7), at=(f(m(294, 216)), (bottom + top) / 2 - m(6, 0)))
        return f(m(478, 396))

    def arch(c, g, x0, x1, top, v=None, t=None, base=None, rise=None, k=None):
        """From inside the stem at x0 over to a stem at x1."""
        v, t = c.V if v is None else v, c.H if t is None else t
        rise = c.m(168, 172) if rise is None else rise
        cx, y = (x0 + x1) / 2, top - t - rise
        a = arc(cx, y, (x1 - x0) / 2, rise, 168, 0, v * 0.97, t, tilt=8, n=2.06)
        g.roll(a, c.join if k is None else k, raw=True)
        g.roll([(x1, y, v * 0.95), (x1, (y + v * .5) / 2, v * 0.92), (x1, v * 0.5 if base is None else base, v)], 0)


def lower(c, n):
    m, V, H = c.m, c.V, c.H
    if n == "a": g = Glyph(c.foot); x = c.small(g, 1); c.stem(g, x, X + 6, m(98, 60), k=c.join); return g
    if n == "b": g = Glyph(c.foot); x = c.small(g, -1); c.stem(g, x + m(4, 0), A, m(104, 60), lean=m(58, 14), k=c.join); return g
    if n == "c": W = m(486, 420); g = Glyph(c.sole); g.ring(W / 2 + m(14, 8), 265, W / 2 - V, X / 2 + c.os - H, m(42, 46), m(320, 316), V, H, tilt=12, n=2.06, ends=m(82, 53)); return g
    if n == "d": g = Glyph(c.foot); x = c.small(g, 1); c.stem(g, x, A, m(102, 60), lean=m(16, 6), k=c.join); return g
    if n == "e":
        W = m(540, 452); lo, hi = m(212, 214), m(300, 296); inner = lump(W / 2 + m(4, 2), 268, m(196, 330), m(360, 430), 2.1)
        g = Glyph(c.sole); g.lay(lump(W / 2, 265, W, X + 2 * c.os, 2.24, 0, .02))
        eye = lump(W / 2 + m(4, 2), m(318, 294), m(178, 326), m(150, 330), 2.0); g.holes = [lambda x, y: smax(eye(x, y), hi - y, m(20, 24))]
        W2 = W / 2 + m(4, 2); y0 = m(166, 172)
        low = lump(W2, m(222, 236), m(182, 326), m(150, 356), 2.0); slit = Glyph().roll([(W2 + m(20, 40), y0, m(22, 40)), (W2 + m(120, 120), y0 + 2, m(24, 44)), (W + 70, y0 + m(34, 16), m(40, 54))])
        g.holes.append(lambda x, y: smax(smin(low(x, y), slit.at(x, y), m(60, 60)), y - lo, m(16, 24))); g.holes[-1].k = m(30, 30); return g
    if n == "f":
        W, r = m(404, 334), m(98, 58); x = m(142, 106); t = m(78, 49)
        g = Glyph(c.foot); g.bend([(W - t, A - m(96, 72), t, 125), (W - m(150, 118), A - t + 4, t, 180), (x, A - m(236, 200), r * .95, 270), (x, 300, r * .92, 270), (x, r * 0.5, r, 270)])
        g.roll([(m(66, 42), X - m(84, 50), m(66, 43)), (W - m(76, 48), X - m(80, 48), m(64, 42))], c.join); return g
    if n == "g":
        r, t, d = m(98, 60), m(72, 49), c.D; g = Glyph(); x = c.small(g, 1, bottom=m(44, 14), top=X + c.os)
        g.bend([(x, X - r + 6, r, 270), (x, 240, r * 0.93, 270), (x, 40, r * .96, 270), (m(286, 226), d + t, t, 180), (m(98, 74), d + m(96, 74), m(72, 48), 152)], c.join); return g
    if n == "h":
        g = Glyph(c.foot); c.stem(g, V, A, lean=m(26, 8)); c.arch(g, V, m(418, 392), X + c.os, m(102, 60)); return g
    if n in ("i", "dotlessi"):
        x = V; g = Glyph(c.foot); c.stem(g, x, X + 4, lean=0); c.toe(g, x, m(72, 54))
        if n == "i": r = m(106, 72); g.roll([(x + m(14, 2), X + m(30, 52) + r, r)])
        return g
    if n in ("j", "dotlessj"):
        x, d, t = m(250, 190), c.D, m(76, 49); g = Glyph()
        g.bend([(x, X - V + 4, V * .97, 270), (x, 260, V * 0.9, 270), (x, m(20, 0), V * 0.95, 270), (m(84, 60), d + t + m(6, 4), t, 184)])
        if n == "j": r = m(106, 72); g.roll([(x + m(10, 0), X + m(30, 52) + r, r)])
        return g
    if n == "k":
        g = Glyph(c.foot); c.stem(g, V, A, lean=m(22, 8)); r = m(88, 57)
        g.roll([(m(434, 372), X - r + 2, r), (m(210, 150), m(262, 232), r * .86)], c.join); g.roll([(m(248, 186), m(286, 268), r * .84), (m(452, 390), r * .5, r)], c.join); return g
    if n == "l":
        g = Glyph(c.foot); x = m(104, 62)
        g.roll([(x + m(26, 8), A - m(94, 60), m(93, 60)), (x + m(12, 4), 500, m(87, 55)), (x, 330, m(85, 54)), (x, m(56, 32), m(106, 62))]); c.toe(g, x, m(134, 84), m(104, 60)); return g
    if n == "m":
        r = m(94, 58); x1, x2 = m(338, 318), m(584, 576)
        g = Glyph(c.foot); c.stem(g, r, X + 6, r); c.arch(g, r, x1, X + c.os, r, m(84, 51), rise=m(150, 160)); c.arch(g, x1, x2, X + c.os, r, m(84, 51), rise=m(150, 160)); return g
    if n == "n":
        g = Glyph(c.foot); c.stem(g, V, X + 6); c.arch(g, V, m(418, 392), X + c.os, m(102, 60)); return g
    if n == "o": W = m(548, 474); g = Glyph(c.sole); c.bowl(g, W / 2, W, -c.os, X + c.os, (m(128, 344), m(196, 420)), turn=m(-14, -6)); return g
    if n == "p": g = Glyph(); x = c.small(g, -1); r = m(100, 60); g.roll([(x, X - r + 6, r), (x, 300, r * .92), (x, 30, r * .92), (x + m(6, 0), c.D + r * 1.02, r * 1.02)], c.join); return g
    if n == "q": g = Glyph(); x = c.small(g, 1); r = m(98, 60); g.roll([(x, X - r + 6, r), (x, 300, r * .92), (x, 30, r * .92), (x + m(4, 2), c.D + r, r)], c.join); g.roll([(x, c.D + r * .9, r * .8), (x + m(76, 62), c.D + m(78, 58), m(62, 44))], m(80, 50)); return g
    if n == "r":
        g = Glyph(c.foot); c.stem(g, V, X + 6); a = arc(m(268, 236), X - H - m(150, 156), m(158, 172), m(150, 156), 165, m(52, 56), V, H, tilt=0); g.roll(a, c.join, raw=True)
        x, y, _ = a[-1]; g.roll([(x - 4, y, H * .98), (x + m(24, 20), y - m(20, 18), m(86, 56))], m(30, 20)); return g
    if n == "s":
        W, t, v = m(470, 398), m(76, 48), m(96, 57)
        g = Glyph(c.sole); g.bend([(W - m(86, 60), X - m(122, 112), m(74, 49), 115), (W * .53, X - t + c.os, t, 180), (v + 4, X - m(154, 144), v * .94, 270), (W * .5, 266, m(76, 55), 338), (W - v - 2, m(150, 142), v * .94, 270), (W * .46, t - c.os, t, 180), (m(82, 58), m(116, 108), m(74, 49), 115)]); return g
    if n == "t":
        W, x, r = m(400, 330), m(150, 114), m(100, 59)
        g = Glyph(c.foot); g.bend([(x + m(6, 2), m(690, 676) - r, r * .95, 270), (x, 400, r * .92, 270), (x, m(210, 200), r * .93, 270), (W - m(150, 116), m(74, 50), m(76, 50), 0), (W - m(74, 54), m(80, 56), m(74, 49), 14)])
        g.roll([(m(66, 42), X - m(76, 50), m(68, 43)), (W - m(74, 46), X - m(72, 48), m(66, 42))], c.join); return g
    if n == "u":
        r, x1 = m(102, 60), m(418, 392); W = x1 + r; rise = m(150, 160); y = H - c.os + rise
        g = Glyph(c.foot); g.roll([(r, X - r * .97 + 4, r * .97), (r, 380, r * .92), (r, y, r * .93)]); g.roll(arc((r + x1) / 2, y, (x1 - r) / 2, rise, 180, 360, r * .93, H, tilt=4, n=2.06), 0, raw=True)
        c.stem(g, x1, X + 4, r, k=c.join); return g
    if n == "v":
        W, r = m(528, 452), m(98, 59); g = Glyph(c.sole); g.roll([(r, X - r + 4, r), (W * .49, m(76, 50), m(84, 55))], 0); g.roll([(W - r, X - r + 4, r * .96), (W * .51, m(76, 50), m(84, 55))], c.join); return g
    if n == "w":
        W, r = m(790, 704), m(88, 56); b = m(72, 48); g = Glyph(c.sole)
        for p in ([(r, X - r + 4, r), (W * .29, b, m(78, 52))], [(W * .29, b, m(78, 52)), (W * .5, X - m(120, 84), m(74, 51))], [(W * .5, X - m(120, 84), m(74, 51)), (W * .71, b, m(78, 52))], [(W - r, X - r + 4, r), (W * .71, b, m(78, 52))]): g.roll(p, c.join)
        return g
    if n == "x":
        W, r = m(530, 448), m(94, 58); g = Glyph(c.foot); g.roll([(r, X - r + 4, r), (W / 2, 268, r * .86), (W - r, r * .5, r)]); g.roll([(W - r, X - r + 4, r), (W / 2, 268, r * .86), (r, r * .5, r)], c.join); return g
    if n == "y":
        W, r = m(528, 452), m(98, 59); g = Glyph(); g.roll([(r, X - r + 4, r), (W * .5, m(110, 72), m(86, 55))])
        g.roll([(W - r, X - r + 4, r * .97), (W * .57, 130, r * .9), (W * .43, c.D + m(150, 120), r * .88), (m(120, 90), c.D + m(76, 50), m(76, 49))], c.join); return g
    if n == "z":
        W, t = m(486, 408), m(78, 49); g = Glyph(c.foot); g.roll([(t + 4, X - t + 2, t), (W - t - 8, X - t + 2, t)]); g.roll([(W - t - 10, X - t, t), (t + 12, t * .92, t)], m(20, 12)); g.roll([(t + 6, t * .9, t), (W - t, t * .86, t)], m(20, 12)); return g


def upper(c, n):
    m, V, H = c.m, c.VC, c.HC
    if n == "A":
        W, r = m(664, 586), m(100, 63); g = Glyph(c.foot)
        g.roll([(W / 2 - m(6, 3), C - r + 6, r), (r + m(4, 2), r * .5, r)]); g.roll([(W / 2 + m(6, 3), C - r + 6, r), (W - r - m(4, 2), r * .5, r)], c.join); g.roll([(W * .3, m(176, 196), m(58, 44)), (W * .7, m(176, 196), m(58, 44))], c.join); return g
    if n == "B":
        W, t = m(572, 492), m(86, 53); g = Glyph(c.foot); c.stem(g, V, C, V, head=.9); a, b = m(392, 388), m(368, 378); u = W - m(30, 26)
        g.bend([(V, C - t, t, 0), (m(270, 240), C - t, t, 0), (u - V, (C - t + a) / 2, V * .93, 270), (m(270, 240), a, m(64, 47), 180), (V, a, m(62, 47), 180)], c.join)
        g.bend([(V, b, m(62, 47), 0), (m(280, 250), b, m(64, 47), 0), (W - V, (b + t) / 2, V * .97, 270), (m(280, 250), t - 2, t, 180), (V, t - 2, t, 180)], c.join); return g
    if n == "C":
        W = m(600, 548); g = Glyph(c.sole); g.ring(W / 2 + m(12, 8), C / 2, W / 2 - V, C / 2 + c.os - H, m(43, 46), m(319, 315), V, H, tilt=10, ends=m(88, 57)); return g
    if n == "D":
        W = m(632, 566); t = m(90, 54); g = Glyph(c.foot); c.stem(g, V, C, V, head=.9); q = m(270, 220)
        g.bend([(V, C - t, t, 0), (q, C - t, t, 0), (W - V, C / 2, V, 270), (q, t - 2, t, 180), (V, t - 2, t, 180)], c.join); return g
    if n in "EF":
        W, t = m(494, 434) - (14 if n == "F" else 0), m(82, 52); g = Glyph(c.foot); c.stem(g, V, C, V, head=.9)
        g.roll([(V, C - t, t), (W - t, C - t + 2, t)], c.join); g.roll([(V, m(366, 372), m(70, 48)), (W - m(104, 84), m(368, 374), m(72, 48))], c.join)
        if n == "E": g.roll([(V, t * .92, t), (W - t + 6, t * .9, t)], c.join)
        return g
    if n == "G":
        W, r = m(628, 574), m(98, 61); g = Glyph(c.foot); g.ring(W / 2 + m(6, 4), C / 2, W / 2 - V, C / 2 + c.os - H, m(46, 48), m(335, 338), V, H, tilt=10, ends=None)
        g.roll([(W - r - 2, m(270, 290), m(76, 53)), (W - r - 2, m(110, 120), r * .9)], c.join); g.roll([(m(380, 336), m(296, 312), m(66, 47)), (W - m(84, 64), m(298, 314), m(70, 49))], c.join); return g
    if n == "H":
        W = m(626, 556); g = Glyph(c.foot); c.stem(g, V, C, V); c.stem(g, W - V, C, V); g.roll([(V, m(366, 372), m(78, 50)), (W - V, m(366, 372), m(78, 50))], c.join); return g
    if n == "I":
        g = Glyph(c.foot); c.stem(g, V, C, V, lean=0); return g
    if n == "J":
        W = m(456, 394); g = Glyph(c.sole); g.bend([(W - V, C - V, V * .97, 270), (W - V, 450, V * .91, 270), (W - V, m(270, 236), V * .95, 270), (m(196, 172), H - c.os, H * .97, 180), (m(86, 60), m(142, 118), m(82, 54), 128)]); return g
    if n == "K":
        W, r = m(620, 536), m(98, 62); g = Glyph(c.foot); c.stem(g, V, C, V); g.roll([(W - r - 14, C - r, r), (m(214, 164), m(330, 300), r * .86)], c.join); g.roll([(m(286, 222), m(396, 382), r * .84), (W - r, r * .5, r)], c.join); return g
    if n == "L":
        W, t = m(462, 404), m(84, 53); g = Glyph(c.foot); c.stem(g, V, C, V, lean=m(8, 0)); g.roll([(V, t * .92, t), (W - t, t * .9, t)], m(70, 40)); return g
    if n == "M":
        W, r = m(772, 692), m(104, 62); g = Glyph(c.foot); c.stem(g, r, C, r); c.stem(g, W - r, C, r); b = (W / 2, m(268, 220), m(80, 54))
        g.roll([(r + 6, C - r * .95, r * .9), b], c.join); g.roll([(W - r - 6, C - r * .95, r * .9), b], c.join); return g
    if n == "N":
        W, r = m(648, 574), m(108, 64); g = Glyph(c.foot); c.stem(g, r, C, r); c.stem(g, W - r, C, r); g.roll([(r + 4, C - r, r * .92), (W - r - 4, r * .7, r * .9)], c.join); return g
    if n in "OQ":
        W = m(676, 622); g = Glyph(c.sole if n == "O" else None); c.bowl(g, W / 2, W, -c.os, C + c.os, (m(232, 486), m(372, 604)), turn=m(-10, -5))
        if n == "Q": g.roll([(W * .58, m(190, 190), m(62, 45)), (W - m(78, 62), m(18, 8), m(80, 54))], c.join)
        return g
    if n in "PR":
        W, t = m(572, 492), m(86, 53); y = m(290, 302); q = m(280, 246); g = Glyph(c.foot); c.stem(g, V, C, V, head=.9)
        g.bend([(V, C - t, t, 0), (q, C - t, t, 0), (W - V, (C - t + y) / 2, V * .97, 270), (q, y, m(76, 50), 180), (V, y, m(74, 50), 180)], c.join)
        if n == "R": g.roll([(m(300, 270), y - 10, m(80, 56)), (W - m(76, 40), m(52, 32), m(104, 63))], c.join)
        return g
    if n == "S":
        W, t, v = m(556, 478), m(92, 54), m(112, 63)
        g = Glyph(c.sole); g.bend([(W - m(94, 64), C - m(162, 146), m(88, 54), 112), (W * .52, C - t + c.os, t, 180), (v + 6, C - m(206, 192), v * .95, 270), (W * .5, C * .503, m(94, 59), 336), (W - v - 2, m(208, 194), v * .95, 270), (W * .47, t - c.os, t, 180), (m(92, 64), m(156, 144), m(88, 54), 112)]); return g
    if n == "T":
        W, t = m(576, 512), m(84, 53); g = Glyph(c.foot); c.stem(g, W / 2, C - 8, V); g.roll([(t, C - t, t), (W - t, C - t, t)], c.join); return g
    if n == "U":
        W = m(616, 548); rise = m(180, 190); y = H - c.os + rise; g = Glyph(c.sole); g.roll([(V, C - V, V), (V, 480, V * .92), (V, y, V * .97)]); g.roll(arc(W / 2, y, W / 2 - V, rise, 180, 360, V * .97, H), 0, raw=True); g.roll([(W - V, y, V * .97), (W - V, 480, V * .92), (W - V, C - V, V)]); return g
    if n == "V":
        W, r = m(630, 560), m(104, 64); g = Glyph(c.sole); g.roll([(r, C - r, r), (W * .49, m(82, 54), m(90, 59))]); g.roll([(W - r, C - r, r), (W * .51, m(82, 54), m(90, 59))], c.join); return g
    if n == "W":
        W, r = m(908, 816), m(96, 61); b = m(78, 52); g = Glyph(c.sole)
        for p in ([(r, C - r, r), (W * .28, b, m(84, 57))], [(W * .28, b, m(84, 57)), (W * .5, C - m(190, 140), m(78, 55))], [(W * .5, C - m(190, 140), m(78, 55)), (W * .72, b, m(84, 57))], [(W - r, C - r, r), (W * .72, b, m(84, 57))]): g.roll(p, c.join)
        return g
    if n == "X":
        W, r = m(618, 548), m(102, 63); g = Glyph(c.foot); g.roll([(r, C - r, r), (W / 2, 364, r * .86), (W - r, r * .5, r)]); g.roll([(W - r, C - r, r), (W / 2, 364, r * .86), (r, r * .5, r)], c.join); return g
    if n == "Y":
        W, r = m(604, 540), m(102, 63); g = Glyph(c.foot); g.roll([(r, C - r, r), (W / 2, m(316, 310), r * .9)]); g.roll([(W - r, C - r, r), (W / 2, m(316, 310), r * .9)], c.join); g.roll([(W / 2, m(320, 316), r * .9), (W / 2, r * .5, r * 1.04)], c.join); return g
    if n == "Z":
        W, t = m(556, 488), m(86, 54); g = Glyph(c.foot); g.roll([(t + 4, C - t, t), (W - t - 8, C - t, t)]); g.roll([(W - t - 8, C - t, t), (t + 10, t * .92, t)], m(20, 12)); g.roll([(t + 4, t * .9, t), (W - t, t * .88, t)], m(20, 12)); return g


def figure(c, n):
    m, V, H = c.m, c.VC, c.HC
    if n == "0":
        W = m(580, 506); g = Glyph(c.sole); c.bowl(g, W / 2, W, -c.os, C + c.os, (m(148, 376), m(376, 606)), turn=m(-8, -4)); return g
    if n == "1":
        x = m(226, 178); g = Glyph(c.foot); c.stem(g, x, C, m(112, 63)); g.roll([(x, C - m(108, 62), m(84, 54)), (m(80, 52), C - m(208, 160), m(76, 50))], m(40, 22)); return g
    if n == "2":
        W, t = m(532, 468), m(86, 53); g = Glyph(c.foot); g.bend([(m(88, 60), C - m(200, 176), m(82, 53), 72), (W * .5, C - t + c.os, t, 0), (W - m(110, 68), C - m(216, 200), m(106, 62), 270), (W * .5, m(246, 228), m(92, 58), 222), (m(102, 66), t * .98, t, 226)]); g.roll([(m(92, 60), t * .92, t), (W - t, t * .9, t)], m(24, 14)); return g
    if n == "3":
        W, t = m(536, 466), m(84, 53); g = Glyph(c.sole)
        g.bend([(m(88, 60), C - m(158, 134), m(80, 52), 66), (W * .47, C - t + c.os, t, 0), (W - m(134, 90), C - m(196, 190), m(100, 60), 270), (W * .5, m(388, 386), m(64, 47), 180), (m(216, 186), m(388, 386), m(62, 47), 180)])
        g.bend([(m(216, 186), m(376, 378), m(62, 47), 0), (W * .5, m(376, 378), m(64, 47), 0), (W - m(108, 64), m(216, 208), m(106, 62), 270), (W * .47, t - c.os, t, 180), (m(86, 58), m(154, 134), m(82, 52), 114)]); return g
    if n == "4":
        W, r = m(576, 512), m(102, 61); x = m(412, 372); y = m(208, 200); g = Glyph(c.foot); c.stem(g, x, C, r); g.roll([(x - m(16, 4), C - r, r * .9), (m(92, 62), y + 6, m(78, 52))], c.join); g.roll([(m(82, 54), y, m(76, 50)), (W - m(72, 48), y, m(72, 48))], c.join); return g
    if n == "5":
        W, t = m(520, 458), m(82, 53); g = Glyph(c.sole); g.roll([(W - m(96, 72), C - t, t), (m(130, 100), C - t, t)]); g.roll([(m(128, 98), C - t, m(86, 54)), (m(104, 76), m(420, 412), m(80, 52))], m(20, 12))
        g.bend([(m(108, 78), m(388, 386), m(72, 49), 35), (W * .5, m(400, 404), m(80, 51), 0), (W - m(108, 63), m(238, 226), m(106, 63), 270), (W * .47, t - c.os, t, 180), (m(86, 58), m(146, 126), m(82, 52), 118)], m(16, 10)); return g
    if n in "69":
        W = m(560, 490); t = m(84, 53); v = m(108, 62); g = Glyph(c.sole)
        pts = [(W - m(100, 74), C - m(140, 116), m(82, 52), 122), (W * .54, C - t + c.os, t, 180), (v, m(330, 316), v, 270), (v, m(240, 232), v, 270)]
        g.bend(pts if n == "6" else [(W - x, C - y, r, a + 180) for x, y, r, a in pts])
        h = m(456, 440); cy = h / 2 - c.os; a = arc(W / 2, cy if n == "6" else C - cy, W / 2 - v, h / 2 - m(82, 52), 0, 360, v, m(82, 52), tilt=0 if n == "6" else 0); f = (lambda y: y) if n == "6" else (lambda y: C - y); g.lay(lump(W / 2, cy if n == "6" else C - cy, W, h, 2.3), m(16, 10)); g.holes = [lump(W / 2, f(cy), m(140, 366), m(152, 326), 2.05)]
        if c.s > .5: g.holes = [lump(W / 2 + 4, f(cy), m(140, 366), m(152, 326), 2.05)]
        return g
    if n == "7":
        W, t = m(520, 456), m(86, 54); g = Glyph(c.foot); g.roll([(t, C - t, t), (W - t - 6, C - t, t)]); g.roll([(W - t - 6, C - t, t), (W * .56, m(330, 320), m(94, 60)), (m(196, 164), m(56, 32), m(108, 64))], m(16, 10)); return g
    if n == "8":
        W, v = m(560, 488), m(104, 60); g = Glyph(c.sole); h1, h2 = m(372, 366), m(420, 412)
        c.bowl(g, W / 2, W - m(56, 48), C + c.os - h1, C + c.os, (m(130, 316), m(112, 258)), at=(W / 2, C + c.os - h1 / 2 + m(4, 2))); c.bowl(g, W / 2, W, -c.os, h2 - c.os, (m(148, 358), m(130, 302)), at=(W / 2, h2 / 2 - c.os + 2), k=c.join); return g


def mark(c, n):
    m = c.m; r = m(94, 62); q = m(72, 46)
    def dot(g, x, y, r=r): return g.roll([(x, y, r)])
    def comma(g, x, y): dot(g, x, y); return g.roll([(x + m(10, 6), y - m(6, 4), m(76, 50)), (x + m(6, 4), y - m(78, 54), m(56, 36)), (x - m(40, 26), y - m(140, 98), m(40, 25))])
    if n == "period": return dot(Glyph(c.foot), r, r * .9)
    if n == "colon": g = Glyph(c.foot); dot(g, r, r * .9); return dot(g, r, m(400, 392))
    if n == "comma": return comma(Glyph(), r, r * .92)
    if n == "semicolon": g = Glyph(); comma(g, r, r * .92); return dot(g, r, m(400, 392))
    if n == "ellipsis":
        g = Glyph(c.foot)
        for i in range(3): dot(g, r + i * m(218, 178), r * .9)
        return g
    if n == "exclam": g = Glyph(c.foot); g.roll([(m(112, 66), C - m(108, 64), m(108, 65)), (m(112, 66), m(312, 246), m(76, 48))]); return dot(g, m(112, 66), r * .9)
    if n == "question":
        W = m(490, 418); t = m(84, 53); g = Glyph(c.foot); g.bend([(m(86, 58), C - m(178, 152), m(82, 53), 70), (W * .49, C - t + c.os, t, 0), (W - m(104, 64), C - m(204, 186), m(102, 62), 270), (W * .5, m(296, 250), m(76, 50), 262)]); return dot(g, W * .5, r * .9)
    if n == "hyphen": t = m(66, 46); return Glyph().roll([(t, m(262, 258), t), (m(300, 246) - t, m(262, 258), t)])
    if n in ("endash", "emdash"): t = m(62, 42); w = m(520, 470) if n == "endash" else m(860, 830); return Glyph().roll([(t, m(262, 258), t), (w - t, m(262, 258), t)])
    if n == "underscore": t = m(50, 36); return Glyph().roll([(t, -100, t), (500 - t, -100, t)])
    if n == "slash": r = m(66, 45); return Glyph().roll([(r, -60 + r, r), (m(390, 330), C + 40 - r, r)])
    if n == "backslash": r = m(66, 45); return Glyph().roll([(r, C + 40 - r, r), (m(390, 330), -60 + r, r)])
    if n == "bar": r = m(56, 40); return Glyph().roll([(r, -120 + r, r), (r, A + 40 - r, r)])
    if n in ("parenleft", "parenright"):
        f = (lambda x: x) if n == "parenleft" else (lambda x: -x); return Glyph().roll([(f(m(236, 184)), A + 10 - m(74, 50), m(74, 48)), (f(m(108, 72)), 520, m(86, 53)), (f(m(88, 58)), 300, m(90, 55)), (f(m(108, 72)), 80, m(86, 53)), (f(m(236, 184)), -150 + m(74, 50), m(74, 48))])
    if n in ("bracketleft", "bracketright", "braceleft", "braceright"):
        f = (lambda x: x) if n.endswith("left") else (lambda x: -x); r = m(80, 52); t = m(62, 43); hi, lo = A + 10 - t, -140 + t
        if n.startswith("bracket"): g = Glyph(); g.roll([(f(r), hi, r * .85), (f(r), 300, r), (f(r), lo, r * .85)]); g.roll([(f(r), hi, t), (f(m(230, 186)), hi, t)], c.join); return g.roll([(f(r), lo, t), (f(m(230, 186)), lo, t)], c.join)
        g = Glyph(); b = f(m(170, 128)); g.roll([(f(m(270, 214)), hi, t), (b, 620, t * 1.1), (b, 420, t * 1.15), (f(t), 302, t)]); return g.roll([(f(t), 302, t), (b, 184, t * 1.15), (b, -16, t * 1.1), (f(m(270, 214)), lo, t)])
    if n in ("quotesingle", "quotedbl"):
        g = Glyph(); r = m(76, 48)
        for i in range(2 if n == "quotedbl" else 1): x = r + i * m(178, 134); g.roll([(x, A - r, r), (x, A - m(210, 180), m(52, 34))])
        return g
    if n in ("quoteright", "quotedblright", "quoteleft", "quotedblleft", "quotesinglbase", "quotedblbase"):
        g = Glyph(); r = m(78, 50); left = n.endswith("left"); base = n.endswith("base")
        for i in range(2 if "dbl" in n else 1):
            x = r + i * m(188, 142); y = r * .92 if base else A - r
            p = [(x, y, r), (x + m(8, 5), y - m(20, 12), m(68, 43)), (x + m(2, 2), y - m(80, 60), m(50, 32)), (x - m(34, 22), y - m(130, 98), m(36, 22))]
            if left: yy = A - r - m(94, 76); p = [(2 * x - a, 2 * yy - b + (A - r - yy), t) for a, b, t in [(q[0], q[1] - (y - yy), q[2]) for q in p]]
            g.roll(p)
        return g
    if n in ("guilsinglleft", "guilsinglright", "guillemotleft", "guillemotright"):
        g = Glyph(); t = m(56, 40); f = 1 if n.endswith("left") else -1
        for i in range(2 if "mot" in n else 1): x = i * m(200, 164); g.roll([(f * (m(170, 146)) + x, m(420, 414), t), (f * t + x, 262, t)]); g.roll([(f * t + x, 262, t), (f * (m(170, 146)) + x, m(104, 110), t)])
        return g
    if n in ("plus", "minus", "multiply", "divide", "equal", "less", "greater", "plusminus", "asciitilde", "logicalnot"):
        t = m(64, 44); W = m(500, 456); y = m(330, 330); g = Glyph()
        if n in ("plus", "minus", "divide", "plusminus"): g.roll([(t, y, t), (W - t, y, t)])
        if n in ("plus", "plusminus"): g.roll([(W / 2, y - W / 2 + t, t), (W / 2, y + W / 2 - t, t)], c.join)
        if n == "plusminus": g.roll([(t, t - 30, t), (W - t, t - 30, t)])
        if n == "divide": dot(g, W / 2, y + m(190, 160), m(70, 50)); dot(g, W / 2, y - m(190, 160), m(70, 50))
        if n == "multiply": d = W * .34; g.roll([(W / 2 - d, y - d, t), (W / 2 + d, y + d, t)]); g.roll([(W / 2 - d, y + d, t), (W / 2 + d, y - d, t)], c.join)
        if n == "equal": g.roll([(t, y + m(96, 82), t), (W - t, y + m(96, 82), t)]); g.roll([(t, y - m(96, 82), t), (W - t, y - m(96, 82), t)])
        if n in ("less", "greater"): f = (lambda x: x) if n == "less" else (lambda x: W - x); g.roll([(f(W - t), y + m(200, 180), t), (f(t), y, t)]); g.roll([(f(t), y, t), (f(W - t), y - m(200, 180), t)])
        if n == "asciitilde": g.roll([(t, y - m(40, 34), t), (W * .28, y + m(40, 32), t), (W * .72, y - m(40, 32), t), (W - t, y + m(40, 34), t)])
        return g
    if n == "asterisk":
        import math; g = Glyph(); R, t = m(132, 116), m(54, 37)
        for i in range(5): a = math.radians(90 + 72 * i); g.roll([(200, 560, t * .9), (200 + R * math.cos(a), 560 + R * math.sin(a), t)], m(16, 10))
        return g
    if n == "numbersign":
        t = m(54, 40); W = m(600, 540); g = Glyph(c.foot)
        for x in (W * .34, W * .68): g.roll([(x - 34, t, t), (x + 34, C - t, t)], c.join)
        for y in (m(240, 246), m(478, 472)): g.roll([(t, y, t), (W - t, y, t)], c.join)
        return g
    if n == "percent":
        g = Glyph(c.sole); W = m(800, 730); w = m(330, 300)
        for cx, cy in ((w / 2, C - m(170, 158)), (W - w / 2, m(170, 158))): g.ring(cx, cy, w / 2 - m(66, 43), m(170, 158) - m(56, 39), 0, 360, m(66, 43), m(56, 39))
        return g.roll([(W * .26, m(50, 40), m(50, 36)), (W * .74, C - m(50, 40), m(50, 36))])
    if n == "ampersand":
        W = m(690, 604); g = Glyph(c.foot); t = m(76, 50)
        g.bend([(W - m(92, 60), m(50, 32), m(94, 59), 128), (m(196, 158), m(536, 536), m(86, 55), 100), (m(318, 266), C - t + c.os, t, 0), (m(440, 374), m(556, 556), m(84, 54), 270), (m(286, 246), m(372, 376), m(78, 53), 212), (m(108, 64), m(204, 196), m(106, 62), 270), (m(290, 246), t - c.os, t + 4, 0), (W - m(84, 56), m(318, 310), m(76, 51), 74)]); return g
    if n == "at":
        W = m(800, 730); t = m(56, 39); g = Glyph(); cy = 290; g.ring(W / 2, cy, W / 2 - t, m(400, 380) - t, 322, 18 - 360 + 0, t, t); 
        g.ring(W * .47, cy, m(150, 134), m(148, 136), 0, 360, m(60, 41), m(52, 38)); return g.roll([(W * .67, cy + m(160, 140), t), (W * .67, cy - m(60, 70), t), (W * .8, cy - m(120, 120), t), (W - t, cy + 10, t)], c.join)
    if n in ("periodcentered", "bullet"): r = m(80, 52) if n == "periodcentered" else m(120, 96); return Glyph().roll([(r, 290, r)])
    if n == "degree": r = m(150, 126); g = Glyph(); g.ring(r, A - r, r - m(56, 38), r - m(50, 37), 0, 360, m(56, 38), m(50, 37)); return g
    if n in ("dollar", "cent"):
        g = upper(c, "S") if n == "dollar" else lower(c, "c"); g.floor = None; x0, y0, x1, y1 = g.bounds(); x = (x0 + x1) / 2; t = m(54, 38)
        g.roll([(x, y1 + m(70, 64) - t, t), (x, y1 - 40, t)], c.join); return g.roll([(x, y0 - m(70, 64) + t, t), (x, y0 + 40, t)], c.join)
    if n == "sterling":
        W, t = m(560, 490), m(82, 52); g = Glyph(c.foot); g.bend([(W - m(96, 72), C - m(168, 146), m(82, 53), 112), (W * .57, C - t + c.os, t, 180), (m(212, 170), C - m(260, 236), m(98, 59), 270), (m(212, 172), m(280, 260), m(92, 57), 270), (m(130, 100), t, m(84, 53), 232)]); g.roll([(m(90, 56), t * .92, t), (W - t, t * .9, t)], m(24, 14)); return g.roll([(m(70, 46), m(326, 332), m(58, 40)), (W - m(150, 128), m(326, 332), m(58, 40))], c.join)
    if n == "Euro":
        W = m(620, 560); g = Glyph(c.sole); g.ring(W / 2 + m(40, 34), C / 2, W / 2 - c.VC, C / 2 + c.os - c.HC, m(43, 46), m(319, 315), c.VC, c.HC, tilt=10, ends=m(86, 56)); t = m(44, 34)
        for y in (m(420, 418), m(298, 300)): g.roll([(t, y, t), (m(380, 340), y, t)], c.join)
        return g
    if n == "yen":
        g = upper(c, "Y"); W = m(604, 540); t = m(44, 34)
        for y in (m(286, 280), m(160, 160)): g.roll([(W * .16, y, t), (W * .84, y, t)], c.join)
        return g
    if n in ("copyright", "registered"):
        R = m(330, 310); t = m(44, 31); g = Glyph(); g.ring(R, 360, R - t, R - t, 0, 360, t, t, n=2.0); u = m(50, 36)
        if n == "copyright": return g.ring(R + 8, 360, m(110, 116), m(110, 116), 44, 316, u, u * .95, n=2.0)
        x = R - m(76, 72); g.roll([(x, 360 + m(130, 130), u), (x, 360 - m(130, 130), u)]); g.roll([(x, 360 + m(128, 130), u * .9), (R + 30, 360 + m(128, 130), u * .9), (R + m(90, 84), 360 + m(66, 66), u), (R + 30, 360 + 4, u * .85), (x, 360 + 2, u * .85)], 10); return g.roll([(R + 20, 360, u * .85), (R + m(90, 86), 360 - m(130, 130), u)], 10)
    if n in ("arrowright", "arrowleft", "arrowup", "arrowdown"):
        t = m(62, 44); L = m(620, 580); h = m(170, 164); f = {"arrowright": lambda a, b: (a, 290 + b), "arrowleft": lambda a, b: (L - a, 290 + b), "arrowup": lambda a, b: (h + t + b, a + 20), "arrowdown": lambda a, b: (h + t + b, L - a + 20)}[n]
        g = Glyph(); g.roll([(*f(t, 0), t), (*f(L - t, 0), t)]); g.roll([(*f(L - t - h, h), t), (*f(L - t, 0), t)], c.join); return g.roll([(*f(L - t - h, -h), t), (*f(L - t, 0), t)], c.join)
    if n == "asciicircum": t = m(56, 40); return Glyph().roll([(t, 500, t), (m(210, 190), C - t, t)]).roll([(m(210, 190), C - t, t), (m(420, 380) - t, 500, t)])


def special(c, n):
    m = c.m
    if n == "germandbls":
        r = m(98, 59); g = Glyph(c.foot); t = m(76, 50); g.bend([(r, r * .5, r, 90), (r, 300, r * .92, 90), (r, 530, r * .94, 90), (m(262, 216), A - t + c.os, t, 0), (m(404, 344), m(594, 590), m(84, 54), 270), (m(290, 246), m(420, 408), m(66, 48), 206)]); return g.bend([(m(290, 246), m(420, 408), m(66, 48), 330), (m(446, 388), m(208, 196), m(100, 60), 270), (m(320, 268), m(74, 48), m(76, 50), 180), (m(280, 230), m(78, 54), m(72, 48), 172)])
    if n in ("ae", "oe"):
        g = Glyph(c.foot); e = lower(c, "e"); dx = m(400, 336)
        if n == "ae": c.bowl(g, m(262, 212), m(524, 424), -c.os, X + c.os, (m(120, 298), m(180, 420)), at=(m(252, 214), 262), turn=m(-30, -7))
        else: c.bowl(g, m(262, 226), m(524, 452), -c.os, X + c.os, (m(120, 324), m(190, 420)), at=(m(252, 226), 262), turn=m(-12, -6))
        move = lambda f: (lambda x, y: f(x - dx, y))
        for kind, q, k in e.parts: h = move(q); h.box = (q.box[0] + dx, q.box[1], q.box[2] + dx, q.box[3]); g.parts.append((kind, h, 6))
        g.holes += [move(h) for h in e.holes]; return g
    if n in ("AE", "OE"):
        g = Glyph(c.foot); e = upper(c, "E"); dx = m(300, 262) if n == "AE" else m(370, 330)
        for kind, q, k in e.parts: q = q.copy(); q[:, 0] += dx; g.parts.append((kind, q, k))
        if n == "AE": r = m(96, 61); g.roll([(dx + m(110, 60), C - r, r), (r, r * .5, r)], c.join); g.roll([(m(190, 150), m(170, 190), m(56, 43)), (dx + 60, m(170, 190), m(56, 43))], c.join)
        else: g.ring(m(330, 300), C / 2, m(330, 300) - c.VC, C / 2 - c.HC, 60, 300, c.VC, c.HC, k=c.join)
        return g
    base = {"oslash": "o", "Oslash": "O", "lslash": "l", "Lslash": "L", "dcroat": "d", "Dcroat": "D", "eth": "o", "thorn": "b", "Thorn": "P", "hbar": "h", "Hbar": "H", "tbar": "t"}.get(n)
    if n == "thorn": g = lower(c, "p"); g.roll([(c.V, X - 60, c.V * .92), (c.V + m(16, 4), A - c.V, c.V * .96)]); return g
    if n == "Thorn":
        W, t, V = m(550, 480), m(80, 52), c.VC; g = Glyph(c.foot); c.stem(g, V, C, V); return g.roll([(V, m(580, 576), t), (m(290, 260), m(580, 576), t), (W - V, m(386, 388), V * .95), (m(290, 260), m(200, 204), t), (V, m(200, 204), t)], c.join)
    if n == "eth": g = lower(c, "o"); W = m(546, 470); r = m(90, 56); g.roll([(W - r - 6, 280, r), (W * .62, 560, r * .85), (W * .34, A - 50, m(64, 44))], c.join); t = m(44, 32); return g.roll([(W * .24, m(590, 580), t), (W * .82, m(690, 672), t)], c.join)
    g = (lower if base.islower() else upper)(c, base); x0, y0, x1, y1 = g.bounds(); t = m(46, 34)
    if n in ("oslash", "Oslash"): return g.roll([(x0 + 24, -16, t), (x1 - 24, (X if n == "oslash" else C) + 16, t)], c.join)
    if n in ("lslash", "Lslash"): x = m(116, 70) if n == "lslash" else c.VC; y = 380; return g.roll([(x - m(130, 100), y - m(60, 50), t), (x + m(140, 110), y + m(70, 56), t)], c.join)
    if n in ("dcroat", "hbar"): x = m(490, 398) if n == "dcroat" else c.V + 20; return g.roll([(x - m(170, 140), m(632, 636), t), (x + m(140, 110), m(632, 636), t)], c.join)
    if n == "tbar": return g.roll([(t, m(270, 280), t), (m(320, 270), m(270, 280), t)], c.join)
    if n == "Dcroat": return g.roll([(-m(40, 40), 364, t + 6), (m(330, 290), 364, t + 6)], c.join)
    if n == "Hbar": return g.roll([(-m(20, 30), m(560, 566), t), (x1 + m(20, 30), m(560, 566), t)], c.join)


def accent(c, n):
    """Centred on 0, standing on 0: placed over the letter by the builder."""
    m = c.m; t = m(56, 38); g = Glyph()
    if n == "gravecomb": return g.roll([(-m(74, 62), m(150, 136) - t * .2, t), (m(54, 44), t, t * .86)])
    if n == "acutecomb": return g.roll([(m(74, 62), m(150, 136) - t * .2, t), (-m(54, 44), t, t * .86)])
    if n in ("circumflexcomb", "caroncomb"):
        f = (lambda y: y) if n[0] == "c" and n[1] == "i" else (lambda y: m(160, 140) - y); w = m(116, 96); g.roll([(-w, f(t * .9), t * .86), (0, f(m(160, 140) - t * .9), t)]); return g.roll([(0, f(m(160, 140) - t * .9), t), (w, f(t * .9), t * .86)], 8)
    if n == "tildecomb": w = m(142, 116); return g.roll([(-w, t * .8, t * .8), (-w * .42, m(92, 76), t * .86), (w * .42, m(60, 46), t * .86), (w, m(110, 92), t * .8)])
    if n == "dieresiscomb": r = m(70, 48); w = m(94, 78); g.roll([(-w, r, r)]); return g.roll([(w, r, r)])
    if n == "dotaccentcomb": r = m(82, 58); return g.roll([(0, r, r)])
    if n == "ringcomb": R = m(108, 86); return g.ring(0, R, R - m(44, 29), R - m(42, 28), 0, 360, m(44, 29), m(42, 28), n=2.0)
    if n == "brevecomb": w = m(112, 94); return g.roll([(-w, m(130, 112), t * .8), (0, t * .9, t * .92), (w, m(130, 112), t * .8)])
    if n == "macroncomb": w = m(120, 100); return g.roll([(-w, t, t * .86), (w, t, t * .86)])
    if n == "hungarumlautcomb": g.roll([(-m(20, 22), m(140, 126), t * .86), (-m(104, 80), t, t * .74)]); return g.roll([(m(120, 92), m(140, 126), t * .86), (m(36, 34), t, t * .74)])
    if n == "cedillacomb": t = m(44, 30); return g.roll([(m(10, 6), 20, t), (m(4, 2), -m(50, 44), t * .9), (m(48, 38), -m(110, 92), t * .95), (-m(20, 14), -m(168, 138), t * .9), (-m(70, 52), -m(150, 124), t * .8)])
    if n == "commaaccentcomb": r = m(62, 42); return g.roll([(0, -m(90, 80), r), (m(4, 2), -m(130, 112), r * .8), (-m(34, 24), -m(196, 164), r * .55)])
    if n == "ogonekcomb": t = m(44, 30); return g.roll([(m(24, 16), 26, t), (-m(26, 18), -m(60, 50), t), (m(6, 6), -m(136, 114), t), (m(74, 60), -m(128, 108), t * .8)])


LOWER = {x: x for x in "abcdefghijklmnopqrstuvwxyz"} | {"dotlessi": "ı", "dotlessj": "ȷ"}
UPPER = {x: x for x in "ABCDEFGHIJKLMNOPQRSTUVWXYZ"}
FIGURES = dict(zip("zero one two three four five six seven eight nine".split(), "0123456789"))
MARKS = dict(period=".", colon=":", comma=",", semicolon=";", ellipsis="…", exclam="!", question="?", hyphen="-", endash="–", emdash="—", underscore="_", slash="/", backslash="\\", bar="|", parenleft="(", parenright=")",
    bracketleft="[", bracketright="]", braceleft="{", braceright="}", quotesingle="'", quotedbl='"', quoteright="’", quotedblright="”", quoteleft="‘", quotedblleft="“", quotesinglbase="‚", quotedblbase="„",
    guilsinglleft="‹", guilsinglright="›", guillemotleft="«", guillemotright="»", plus="+", minus="−", multiply="×", divide="÷", equal="=", less="<", greater=">", plusminus="±", asciitilde="~", asterisk="*", numbersign="#",
    percent="%", ampersand="&", at="@", periodcentered="·", bullet="•", degree="°", dollar="$", cent="¢", sterling="£", Euro="€", yen="¥", copyright="©", registered="®", arrowright="→", arrowleft="←", arrowup="↑", arrowdown="↓",
    asciicircum="^")
SPECIAL = dict(germandbls="ß", ae="æ", oe="œ", AE="Æ", OE="Œ", oslash="ø", Oslash="Ø", lslash="ł", Lslash="Ł", dcroat="đ", Dcroat="Đ", eth="ð", thorn="þ", Thorn="Þ", hbar="ħ", Hbar="Ħ", tbar="ŧ")
ACCENTS = dict(gravecomb="̀", acutecomb="́", circumflexcomb="̂", caroncomb="̌", tildecomb="̃", dieresiscomb="̈", dotaccentcomb="̇", ringcomb="̊", brevecomb="̆", macroncomb="̄", hungarumlautcomb="̋", cedillacomb="̧", commaaccentcomb="̦", ogonekcomb="̨")


def draw(c, name):
    if name in LOWER: return lower(c, name)
    if name in UPPER: return upper(c, name)
    if name in FIGURES: return figure(c, FIGURES[name])
    if name in MARKS: return mark(c, name)
    if name in SPECIAL: return special(c, name)
    return accent(c, name)
