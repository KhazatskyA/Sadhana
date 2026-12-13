"""Turn a black-on-white doodle into a monoline SVG: the ink is thinned to
its centre line, traced into strokes and written out with one stroke width.

usage: centerline.py raw.jpg out.svg [stroke]
"""
import math
import sys

import numpy as np
from PIL import Image, ImageFilter

SIZE = 24.0  # icon grid
STROKE = float(sys.argv[3]) if len(sys.argv) > 3 else 1.7
MARGIN = 1.0  # space around the drawing, in grid units, besides half a stroke


def load(path, work=640):
    im = Image.open(path).convert('L')
    im = im.resize((work, work), Image.LANCZOS)
    a = np.asarray(im, dtype=np.float32)
    ink = a < 140
    # Close pinholes and drop specks.
    img = Image.fromarray((ink * 255).astype(np.uint8))
    # Only fill single-pixel pinholes, so close lines (fingers, dashes) stay
    # apart.
    img = img.filter(ImageFilter.MedianFilter(3))
    ink = np.asarray(img) > 127
    return ink


def thin(img):
    """Zhang-Suen thinning, vectorised with numpy."""
    img = img.copy().astype(np.uint8)
    changed = True
    while changed:
        changed = False
        for step in (0, 1):
            p = np.pad(img, 1)
            P2 = p[:-2, 1:-1]; P3 = p[:-2, 2:]; P4 = p[1:-1, 2:]
            P5 = p[2:, 2:]; P6 = p[2:, 1:-1]; P7 = p[2:, :-2]
            P8 = p[1:-1, :-2]; P9 = p[:-2, :-2]
            ns = [P2, P3, P4, P5, P6, P7, P8, P9]
            B = sum(n.astype(np.int32) for n in ns)
            seq = ns + [P2]
            A = sum(((seq[i] == 0) & (seq[i + 1] == 1)).astype(np.int32)
                    for i in range(8))
            if step == 0:
                c1 = (P2 * P4 * P6) == 0
                c2 = (P4 * P6 * P8) == 0
            else:
                c1 = (P2 * P4 * P8) == 0
                c2 = (P2 * P6 * P8) == 0
            m = (img == 1) & (B >= 2) & (B <= 6) & (A == 1) & c1 & c2
            if m.any():
                img[m] = 0
                changed = True
    return img.astype(bool)


NB = [(-1, -1), (-1, 0), (-1, 1), (0, -1), (0, 1), (1, -1), (1, 0), (1, 1)]


def trace(sk):
    h, w = sk.shape
    pts = set(zip(*np.nonzero(sk)))

    def nbrs(p):
        # Diagonal steps only where no orthogonal pixel already links the
        # two; otherwise every staircase would look like a junction.
        y, x = p
        out = []
        for dy, dx in NB:
            q = (y + dy, x + dx)
            if q not in pts:
                continue
            if dy and dx and ((y + dy, x) in pts or (y, x + dx) in pts):
                continue
            out.append(q)
        return out

    deg = {p: len(nbrs(p)) for p in pts}
    used = set()  # undirected edges

    def key(a, b):
        return (a, b) if a < b else (b, a)

    paths = []
    nodes = [p for p in pts if deg[p] != 2]

    def walk(start, nxt):
        path = [start, nxt]
        used.add(key(start, nxt))
        prev, cur = start, nxt
        while deg[cur] == 2:
            cand = [n for n in nbrs(cur) if n != prev and key(cur, n) not in used]
            if not cand:
                break
            n = cand[0]
            used.add(key(cur, n))
            path.append(n)
            prev, cur = cur, n
        return path

    for s in nodes:
        for n in nbrs(s):
            if key(s, n) not in used:
                paths.append(walk(s, n))
    # Closed loops with no nodes.
    for p in pts:
        for n in nbrs(p):
            if key(p, n) not in used:
                paths.append(walk(p, n))
    return paths


def rdp(points, eps):
    if len(points) < 3:
        return points
    a, b = np.array(points[0]), np.array(points[-1])
    ab = b - a
    nrm = np.hypot(*ab)
    best, idx = 0.0, 0
    for i in range(1, len(points) - 1):
        p = np.array(points[i])
        if nrm == 0:
            d = np.hypot(*(p - a))
        else:
            d = abs(ab[0] * (a[1] - p[1]) - ab[1] * (a[0] - p[0])) / nrm
        if d > best:
            best, idx = d, i
    if best > eps:
        return rdp(points[:idx + 1], eps)[:-1] + rdp(points[idx:], eps)
    return [points[0], points[-1]]


def smooth(points, passes=2):
    pts = np.array(points, dtype=float)
    closed = len(pts) > 3 and np.hypot(*(pts[0] - pts[-1])) < 1.5
    for _ in range(passes):
        if len(pts) < 3:
            break
        new = pts.copy()
        new[1:-1] = (pts[:-2] + 2 * pts[1:-1] + pts[2:]) / 4
        if closed:
            new[0] = new[-1] = (pts[-2] + 2 * pts[0] + pts[1]) / 4
        pts = new
    return pts


def main(src, dst):
    ink = load(src)
    sk = thin(ink)
    paths = [p for p in trace(sk) if len(p) >= 4 or True]
    # Merge tiny spurs: drop paths shorter than 3% of the size that end free.
    total = sk.shape[0]
    strokes = []
    ends = {}
    for p in paths:
        for e in (p[0], p[-1]):
            ends[e] = ends.get(e, 0) + 1
    for p in paths:
        pts = [(x, y) for y, x in p]
        length = sum(math.dist(pts[i], pts[i + 1]) for i in range(len(pts) - 1))
        free = sum(ends[e] == 1 for e in (p[0], p[-1]))
        # Little whiskers off a line, and dust.
        if (free == 1 and length < total * 0.03) or (free == 2 and length < total * 0.015):
            continue
        pts = smooth(pts, 3)
        pts = rdp([tuple(q) for q in pts], 1.4)
        strokes.append(pts)
    if not strokes:
        raise SystemExit('nothing traced')
    allp = np.concatenate([np.array(s) for s in strokes])
    x0, y0 = allp.min(0)
    x1, y1 = allp.max(0)
    span = max(x1 - x0, y1 - y0)
    room = SIZE - 2 * MARGIN - STROKE
    k = room / span
    ox = (SIZE - (x1 - x0) * k) / 2 - x0 * k
    oy = (SIZE - (y1 - y0) * k) / 2 - y0 * k

    def f(v):
        return ('%.2f' % v).rstrip('0').rstrip('.')

    ds = []
    for s in strokes:
        q = [(x * k + ox, y * k + oy) for x, y in s]
        if len(q) == 2:
            ds.append(f'M{f(q[0][0])} {f(q[0][1])}L{f(q[1][0])} {f(q[1][1])}')
            continue
        # Quadratic curves through midpoints for a soft hand line.
        d = f'M{f(q[0][0])} {f(q[0][1])}'
        for i in range(1, len(q) - 1):
            mx, my = (q[i][0] + q[i + 1][0]) / 2, (q[i][1] + q[i + 1][1]) / 2
            last = i == len(q) - 2
            ex, ey = (q[-1] if last else (mx, my))
            d += f'Q{f(q[i][0])} {f(q[i][1])} {f(ex)} {f(ey)}'
        ds.append(d)
    svg = (f'<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 24 24" '
           f'fill="none" stroke="#000" stroke-width="{STROKE}" '
           f'stroke-linecap="round" stroke-linejoin="round">'
           f'<path d="{"".join(ds)}"/></svg>\n')
    open(dst, 'w').write(svg)
    print(dst, len(strokes), 'strokes', len(svg), 'bytes')


if __name__ == '__main__':
    main(sys.argv[1], sys.argv[2])
