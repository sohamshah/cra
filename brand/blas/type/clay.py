"""Letters as rolled clay: strokes of changing thickness, joined softly and set down on the baseline."""
import numpy as np
from skimage.measure import find_contours

STEP = 4.0   # units between the points where the shape is measured


def smin(a, b, k):
    if k <= 0: return np.minimum(a, b)
    h = np.maximum(k - np.abs(a - b), 0) / k
    return np.minimum(a, b) - h * h * k / 4


def smax(a, b, k): return -smin(-a, -b, k)


def resample(points, closed=False, spacing=3.0):
    """Points and radii along a smooth curve through `points` (x, y, radius)."""
    p = np.asarray(points, float)
    if len(p) == 1: return p
    if len(p) == 2 and not closed:
        n = max(2, int(np.hypot(*(p[1] - p[0])[:2]) / spacing) + 1)
        t = np.linspace(0, 1, n)[:, None]
        return p[0] * (1 - t) + p[1] * t
    q = np.vstack([p[-1], p, p[0], p[1]]) if closed else np.vstack([2 * p[0] - p[1], p, 2 * p[-1] - p[-2]])
    out = []
    for i in range(1, len(q) - 2):
        p0, p1, p2, p3 = q[i - 1:i + 3]
        # Centripetal, so that points at unequal distances make no loops.
        d = [max(np.hypot(*(b - a)[:2]), 1e-6) ** 0.5 for a, b in ((p0, p1), (p1, p2), (p2, p3))]
        m1 = (p1 - p0) / d[0] - (p2 - p0) / (d[0] + d[1]) + (p2 - p1) / d[1]
        m2 = (p2 - p1) / d[1] - (p3 - p1) / (d[1] + d[2]) + (p3 - p2) / d[2]
        m1, m2 = m1 * d[1], m2 * d[1]
        n = max(2, int(np.hypot(*(p2 - p1)[:2]) * 1.15 / spacing) + 1)
        t = np.linspace(0, 1, n, endpoint=False)[:, None]
        out.append((2 * t**3 - 3 * t**2 + 1) * p1 + (t**3 - 2 * t**2 + t) * m1 + (3 * t**2 - 2 * t**3) * p2 + (t**3 - t**2) * m2)
    if not closed: out.append(p[-1:])
    return np.vstack(out)


def arc(cx, cy, ax, ay, t0, t1, rv, rh, tilt=0.0, n=2.2, ends=None):
    """Part of a rounded ring from t0 to t1 degrees. `rv` is its half thickness at the sides, `rh` at top and bottom."""
    t = np.radians(np.linspace(t0, t1, max(8, int(abs(t1 - t0)))))
    c, s = np.cos(t), np.sin(t)
    k = (np.abs(c) ** n + np.abs(s) ** n) ** (-1 / n)
    r = rh + (rv - rh) * np.cos(t - np.radians(tilt)) ** 2
    if ends is not None:
        e = np.linspace(0, 1, len(t))
        near = np.clip(1 - np.minimum(e, 1 - e) / 0.16, 0, 1) ** 2
        r = r * (1 - near) + ends * near
    return np.column_stack([cx + ax * k * c, cy + ay * k * s, r])


def flow(points, spacing=3.0, k=0.57):
    """A stroke through points (x, y, radius, heading in degrees): between two of them it bends as a part of an ellipse does."""
    out = []
    for (x0, y0, r0, a0), (x1, y1, r1, a1) in zip(points, points[1:]):
        p0, p3 = np.array([x0, y0], float), np.array([x1, y1], float); chord = p3 - p0; size = max(np.hypot(*chord), 1e-6)
        t0, t1 = (np.array([np.cos(np.radians(a)), np.sin(np.radians(a))]) for a in (a0, a1))
        p1, p2 = p0 + t0 * k * max(abs(chord @ t0), 0.4 * size), p3 - t1 * k * max(abs(chord @ t1), 0.4 * size)
        t = np.linspace(0, 1, max(3, int(size * 1.3 / spacing)))[:, None]; e = 3 * t**2 - 2 * t**3
        q = (1 - t)**3 * p0 + 3 * t * (1 - t)**2 * p1 + 3 * t * t * (1 - t) * p2 + t**3 * p3
        out.append(np.column_stack([q, r0 + (r1 - r0) * e])[:-1])
    out.append(np.array([points[-1][:3]], float)); return np.vstack(out)


def lump(cx, cy, w, h, n=2.0, turn=0.0, slump=0.0):
    """How far each point is from the edge of a rounded lump, less than 0 inside it. `slump` makes its foot wider than its head."""
    a, b, c, s = w / 2, h / 2, np.cos(np.radians(turn)), np.sin(np.radians(turn))
    def at(x, y):
        u, v = (x - cx) * c + (y - cy) * s, (y - cy) * c - (x - cx) * s
        u = u / (1 - slump * np.clip(v / b, -1, 1))
        pu, pv = np.maximum(np.abs(u / a), 1e-4), np.maximum(np.abs(v / b), 1e-4)
        q = (pu ** n + pv ** n) ** (1 / n)
        return (q - 1) / np.maximum(q ** (1 - n) * np.hypot(pu ** (n - 1) / a, pv ** (n - 1) / b), 1e-6)
    at.box = (cx - a * 1.12, cy - b * 1.02, cx + a * 1.12, cy + b * 1.02)
    return at


class Glyph:
    def __init__(self, floor=None):
        self.parts, self.floor = [], floor

    def roll(self, points, k=0, closed=False, raw=False):
        self.parts.append(("add", np.asarray(points, float) if raw else resample(points, closed), k)); return self

    def bend(self, points, k=0): return self.roll(flow(points), k, raw=True)

    def ring(self, *a, k=0, **kw): return self.roll(arc(*a, **kw), k, raw=True)

    def cut(self, points, k=0): self.parts.append(("cut", resample(points), k)); return self

    def press(self, shape, k=0): self.parts.append(("cut", shape, k)); return self
    def lay(self, shape, k=0): self.parts.append(("add", shape, k)); return self

    def bounds(self):
        rows = [q for kind, q, _ in self.parts if kind == "add" and not callable(q)]
        for kind, q, _ in self.parts:
            if kind == "add" and callable(q): rows.append(np.array([(q.box[0], q.box[1], 0), (q.box[2], q.box[3], 0)], float))
        p = np.vstack(rows)
        return (p[:, 0] - p[:, 2]).min(), (p[:, 1] - p[:, 2]).min(), (p[:, 0] + p[:, 2]).max(), (p[:, 1] + p[:, 2]).max()

    def field(self):
        x0, y0, x1, y1 = self.bounds()
        xs = np.arange(np.floor(x0 / STEP) * STEP - 6 * STEP, x1 + 7 * STEP, STEP)
        ys = np.arange(np.floor(y0 / STEP) * STEP - 6 * STEP, y1 + 7 * STEP, STEP)
        gx, gy = np.meshgrid(xs, ys)
        total = self.at(gx, gy, self.parts)
        # Holes go through everything that was laid, whatever came after them.
        for h in getattr(self, "holes", []): total = smax(total, -h(gx, gy), h.k) if getattr(h, "k", 0) else np.maximum(total, -h(gx, gy))
        if self.floor is not None: total = smax(total, -gy, self.floor)
        return xs, ys, total

    def at(self, gx, gy, parts=None):
        total = None
        for kind, q, k in self.parts if parts is None else parts:
            if callable(q): d = q(gx, gy)
            else:
                d = np.full(gx.shape, 1e9)
                for i in range(0, len(q), 64):
                    c = q[i:i + 64]
                    d = np.minimum(d, (np.hypot(gx[..., None] - c[:, 0], gy[..., None] - c[:, 1]) - c[:, 2]).min(-1))
            total = d if total is None else smin(total, d, k) if kind == "add" else smax(total, -d, k)
        return total

    def outlines(self):
        """Closed curves of cubic pieces, outside ones clockwise as TrueType wants them."""
        xs, ys, d = self.field()
        loops = []
        for c in find_contours(d, 0.0):
            pts = np.column_stack([xs[0] + c[:, 1] * STEP, ys[0] + c[:, 0] * STEP])[:-1]
            if len(pts) < 12: continue
            loops.append(pts)
        if not loops: return []
        area = lambda p: 0.5 * np.sum(p[:, 0] * np.roll(p[:, 1], -1) - np.roll(p[:, 0], -1) * p[:, 1])
        flip = area(max(loops, key=lambda p: abs(area(p)))) > 0
        return [fit(p[::-1] if flip else p) for p in loops if abs(area(p)) > 60]


def fit(points, tolerance=1.1):
    """Cubic pieces through a closed line of points: split where it turns level or upright and at tight bends."""
    n = len(points)
    seg = np.hypot(*(np.roll(points, -1, 0) - points).T)
    s = np.concatenate([[0], np.cumsum(seg)])
    count = max(24, int(s[-1] / 3))
    u = np.linspace(0, s[-1], count, endpoint=False)
    closed = np.vstack([points, points[:1]])
    p = np.column_stack([np.interp(u, s, closed[:, i]) for i in (0, 1)])
    kernel = np.array([1, 4, 6, 4, 1]) / 16
    for _ in range(2): p = sum(w * np.roll(p, j - 2, 0) for j, w in enumerate(kernel))
    tangent = np.roll(p, -1, 0) - np.roll(p, 1, 0)
    tangent /= np.maximum(np.hypot(*tangent.T), 1e-9)[:, None]
    angle = np.unwrap(np.arctan2(tangent[:, 1], tangent[:, 0]))
    bend = np.abs(np.gradient(angle))
    marks = set()
    for i in range(count):
        a, b = tangent[i], tangent[(i + 1) % count]
        for axis in (0, 1):
            if a[axis] * b[axis] < 0 or (a[axis] == 0 and b[axis] != 0): marks.add(i)
        if bend[i] > 0.16 and bend[i] == bend[np.arange(i - 5, i + 6) % count].max(): marks.add(i)
    kept = []
    for m in sorted(marks):
        if not kept or m - kept[-1] > 4: kept.append(m)
    if len(kept) > 1 and kept[0] + count - kept[-1] <= 4: kept.pop()
    if len(kept) < 2: kept = [0, count // 2]
    pieces = []
    for i, a in enumerate(kept):
        b = kept[(i + 1) % len(kept)]
        if b <= a: b += count
        _fit(p, tangent, a, b, tolerance, pieces)
    return pieces


def _snap(t):
    """A tangent that is nearly level or upright is meant to be."""
    if abs(t[0]) < 0.06: return np.array([0.0, np.sign(t[1])])
    if abs(t[1]) < 0.06: return np.array([np.sign(t[0]), 0.0])
    return t


def _fit(p, tangent, a, b, tolerance, out):
    n = len(p)
    q = p[np.arange(a, b + 1) % n]
    t0, t1 = _snap(tangent[a % n]), _snap(tangent[b % n])
    if len(q) < 4:
        out.append((q[0], q[0] + (q[-1] - q[0]) / 3, q[-1] - (q[-1] - q[0]) / 3, q[-1])); return
    d = np.concatenate([[0], np.cumsum(np.hypot(*np.diff(q, axis=0).T))]); u = d / d[-1]
    best = None
    for _ in range(6):
        b0, b1, b2, b3 = (1 - u) ** 3, 3 * u * (1 - u) ** 2, 3 * u * u * (1 - u), u ** 3
        rest = q - (b0 + b1)[:, None] * q[0] - (b2 + b3)[:, None] * q[-1]
        A0, A1 = b1[:, None] * t0, -b2[:, None] * t1
        m = np.array([[np.sum(A0 * A0), np.sum(A0 * A1)], [np.sum(A0 * A1), np.sum(A1 * A1)]])
        v = np.array([np.sum(A0 * rest), np.sum(A1 * rest)])
        l = np.linalg.solve(m, v) if abs(np.linalg.det(m)) > 1e-9 else np.array([d[-1] / 3] * 2)
        if min(l) < d[-1] * 0.05 or max(l) > d[-1] * 1.2: l = np.array([d[-1] / 3] * 2)
        c = [q[0], q[0] + t0 * l[0], q[-1] - t1 * l[1], q[-1]]
        curve = b0[:, None] * c[0] + b1[:, None] * c[1] + b2[:, None] * c[2] + b3[:, None] * c[3]
        off = np.hypot(*(curve - q).T)
        if best is None or off.max() < best[0]: best = (off.max(), int(off.argmax()), c)
        d1 = 3 * ((1 - u) ** 2)[:, None] * (c[1] - c[0]) + 6 * (u * (1 - u))[:, None] * (c[2] - c[1]) + 3 * (u ** 2)[:, None] * (c[3] - c[2])
        u = np.clip(u - np.sum((curve - q) * d1, 1) / np.maximum(np.sum(d1 * d1, 1), 1e-9), 0, 1)
        u[0], u[-1] = 0, 1
        u = np.maximum.accumulate(u)
    if best[0] <= tolerance or b - a < 8: out.append(tuple(best[2])); return
    middle = a + min(max(best[1], 3), b - a - 3)
    _fit(p, tangent, a, middle, tolerance, out); _fit(p, tangent, middle, b, tolerance, out)
