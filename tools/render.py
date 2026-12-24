"""Draws the scene file written by tools/export.rb as a PNG, with numpy and Pillow only.

  python render.py scene.bin out.png [--view iso|back|front|right|left|top|"az,el"] [--size 1400x900]
                   [--sheet] [--plain] [--timing]

az = 0 looks from the front (from -Y towards +Y); it grows as the viewer walks round to the
right (+X). el is the height of the viewer in degrees. Named flat views have no perspective.
How it works: a z-buffer that stores the nearest triangle per pixel (twice the final size), then
shading per pixel with a soft shadow map, ambient occlusion and hidden-line-tested edges.
"""
import argparse
import json
import re
import sys
import time

import numpy as np
from PIL import Image, ImageDraw, ImageFont

VIEWS = {"iso": (-38, 26), "back": (142, 26), "front": (0, 0), "right": (90, 0), "left": (270, 0),
         "rear": (180, 0), "top": (0, 90), "bottom": (0, -90)}
NAMES = {"glass": "#a9cbd6", "wood": "#c79a63", "timber": "#c79a63", "oak": "#c9a26b", "walnut": "#6f4a33",
         "steel": "#9aa1a8", "metal": "#9aa1a8", "alumin": "#c3c7cb", "concrete": "#b4b2ac", "brick": "#a8583f",
         "copper": "#b8734a", "brass": "#c0a050", "grass": "#7f9f5a", "white": "#f4f4f2", "black": "#333333",
         "red": "#b8433a", "green": "#5f8f5a", "blue": "#4a72a8", "yellow": "#dcb645", "orange": "#d98841",
         "grey": "#9a9a9a", "gray": "#9a9a9a"}
FRONT = (0.955, 0.95, 0.935)   # SketchUp's default white front
BACK = (0.62, 0.68, 0.78)      # and blue-grey back
NEUTRAL = (0.78, 0.76, 0.73)
SS = 2                         # samples per pixel along each side
T0 = time.time()
TIMING = False


def tick(what):
    if TIMING:
        print(f"    {time.time() - T0:6.2f} s  {what}")


def parse_color(name):
    m = re.fullmatch(r"#?([0-9a-fA-F]{6})", name.strip())
    if m:
        h = m.group(1)
    else:
        m3 = re.fullmatch(r"#([0-9a-fA-F]{3})", name.strip())
        if m3:
            h = "".join(c * 2 for c in m3.group(1))
        else:
            h = next((v[1:] for k, v in NAMES.items() if k in name.lower()), None)
    if h is None:
        return NEUTRAL
    return tuple(int(h[i:i + 2], 16) / 255 for i in (0, 2, 4))


def ranges(starts, counts):
    """Joined arange(s, s + c) for each pair."""
    counts = np.asarray(counts, np.int64)
    total = int(counts.sum())
    if total == 0:
        return np.zeros(0, np.int64)
    ends = np.cumsum(counts)
    return np.arange(total) + np.repeat(np.asarray(starts, np.int64) - (ends - counts), counts)


def norm(v):
    return v / np.maximum(np.sqrt((v * v).sum(-1, keepdims=True)), 1e-20)


class Scene:
    """World-space triangles with smooth corner normals, edges, curves and dots."""

    def __init__(self, path):
        with open(path, "rb") as f:
            self.head = json.loads(f.readline())
            raw = f.read()

        def block(name, *shape):
            t, at, n = self.head["blocks"][name]
            return np.frombuffer(raw, dtype=t, count=n // int(t[2]), offset=at).reshape(-1, *shape)

        verts, tris, edges = block("verts", 3), block("tris", 4), block("edges", 3)
        meshes, places = block("meshes", 9), block("places", 3)
        xf = block("xforms", 4, 3)
        colors = np.array([parse_color(c) for c in self.head["colors"]] + [FRONT])  # -1 = the last one
        self.empty = not len(places) and not self.head["blocks"]["cplaces"][2] and not self.head["blocks"]["dots"][2]
        self._meshes(verts, tris, edges, meshes, places, xf, colors)
        self._curves(block("cpoints", 3), block("curves", 2), block("cplaces", 2), block("cxforms", 4, 3), colors)
        self.dots = block("dots", 3)
        dc = block("dotcolors")
        self.dot_rgb = np.where((dc < 0)[:, None], np.array([[0.80, 0.25, 0.18]]), colors[dc])
        pts = [a for a in (self.tri.reshape(-1, 3), self.segs.reshape(-1, 3), self.dots) if len(a)]
        self.points = np.concatenate(pts) if pts else np.zeros((1, 3))
        self.lo, self.hi = self.points.min(0), self.points.max(0)

    def _meshes(self, verts, tris, edges, meshes, places, xf, colors):
        nf = int(meshes[:, 7].sum()) if len(meshes) else 0
        if not nf or not len(tris):
            self.tri = np.zeros((0, 3, 3))
            self.nrm = np.zeros((0, 3, 3))
            self.flat = np.zeros((0, 3))
            self.rgb = np.zeros((0, 3))
            self.plain = np.zeros(0, bool)
            self.edge = np.zeros((0, 2, 3))
            self.edge_n = np.zeros((0, 2, 3))
            self.edge_hard = np.zeros(0, bool)
            return
        # Points at the same place count as one, within each mesh.
        owner = np.repeat(np.arange(len(meshes)), meshes[:, 1])
        q = np.round(verts * 1000).astype(np.int64)
        order = np.lexsort((q[:, 2], q[:, 1], q[:, 0], owner))
        s = q[order]
        so = owner[order]
        new = np.ones(len(s), bool)
        new[1:] = (s[1:] != s[:-1]).any(1) | (so[1:] != so[:-1])
        weld = np.empty(len(s), np.int64)
        weld[order] = np.cumsum(new) - 1
        nv = int(new.sum())

        a, b, c = verts[tris[:, 0]], verts[tris[:, 1]], verts[tris[:, 2]]
        cr = np.cross(b - a, c - a)
        face = tris[:, 3]
        area_n = np.stack([np.bincount(face, cr[:, k], nf) for k in range(3)], 1)
        fn = norm(area_n)
        soften = np.repeat(meshes[:, 8] / 100.0, meshes[:, 7])
        cos_soft = np.cos(np.radians(np.minimum(soften, 180)))

        # Smooth normals: at each corner, average the neighbouring faces within the soften angle.
        key = weld[tris[:, :3]] * nf + face[:, None]
        pair, inv = np.unique(key, return_inverse=True)
        inv = inv.reshape(-1, 3)
        pv, pf = pair // nf, pair % nf
        cnt = np.bincount(pv, minlength=nv)
        first = np.cumsum(cnt) - cnt
        soft = np.nonzero(soften[pf] > 0)[0]
        pn = fn[pf].copy()
        i = np.repeat(soft, cnt[pv[soft]])
        j = ranges(first[pv[soft]], cnt[pv[soft]])
        ok = (fn[pf[i]] * fn[pf[j]]).sum(1) >= cos_soft[pf[i]] - 1e-9
        i, j = i[ok], j[ok]
        acc = np.stack([np.bincount(i, area_n[pf[j], k], len(pair)) for k in range(3)], 1)
        pn[soft] = norm(acc[soft])
        corner = pn[inv]

        # Edges: hard where one face ends, or two meet at more than the soften angle.
        ea, eb = weld[edges[:, 0]], weld[edges[:, 1]]
        keep = np.nonzero(ea != eb)[0]
        ek = np.minimum(ea, eb)[keep] * nv + np.maximum(ea, eb)[keep]
        eo = keep[np.argsort(ek, kind="stable")]
        ek = np.sort(ek)
        head = np.nonzero(np.r_[True, ek[1:] != ek[:-1]])[0]
        num = np.diff(np.r_[head, len(ek)])
        e0 = eo[head]
        e1 = eo[np.minimum(head + 1, len(eo) - 1)]
        f0 = edges[e0, 2]
        f1 = np.where(num > 1, edges[e1, 2], f0)
        dot = (fn[f0] * fn[f1]).sum(1)
        hard = (num != 2) | (soften[f0] <= 0) | (dot < cos_soft[f0] - 1e-9)
        eown = owner[edges[e0, 0]]
        ecount = np.bincount(eown, minlength=len(meshes))
        estart = np.cumsum(ecount) - ecount
        eorder = np.argsort(eown, kind="stable")
        e0, f0, f1, hard = e0[eorder], f0[eorder], f1[eorder], hard[eorder]

        # Copy everything to where it is placed.
        m = places[:, 0]
        ax, off = xf[:, :3], xf[:, 3]          # rows are the images of X, Y, Z
        cof = np.stack([np.cross(ax[:, 1], ax[:, 2]), np.cross(ax[:, 2], ax[:, 0]), np.cross(ax[:, 0], ax[:, 1])], 1)
        cof = cof * np.where((ax[:, 0] * cof[:, 0]).sum(1) < 0, -1.0, 1.0)[:, None, None]
        ti = ranges(meshes[m, 2], meshes[m, 3])
        to = np.repeat(np.arange(len(m)), meshes[m, 3])
        self.tri = np.einsum("tci,tij->tcj", verts[tris[ti, :3]], ax[to]) + off[to][:, None]
        self.nrm = np.einsum("tci,tij->tcj", corner[ti], cof[to])
        self.flat = norm(np.einsum("ti,tij->tj", fn[face[ti]], cof[to]))
        pc = places[:, 1]
        self.rgb = colors[pc[to]]
        self.plain = (pc < 0)[to]
        ei = ranges(estart[m], ecount[m])
        eo = np.repeat(np.arange(len(m)), ecount[m])
        self.edge = np.einsum("tci,tij->tcj", verts[edges[e0[ei], :2]], ax[eo]) + off[eo][:, None]
        self.edge_n = np.einsum("tci,tij->tcj", np.stack([fn[f0[ei]], fn[f1[ei]]], 1), cof[eo])
        self.edge_hard = hard[ei]

    def _curves(self, pts, rows, places, xf, colors):
        if not len(places):
            self.segs = np.zeros((0, 2, 3))
            self.seg_rgb = np.zeros((0, 3))
            return
        c = places[:, 0]
        n = np.maximum(rows[c, 1] - 1, 0)
        i = ranges(rows[c, 0], n)
        o = np.repeat(np.arange(len(c)), n)
        two = pts[np.stack([i, i + 1], 1)]
        self.segs = np.einsum("tci,tij->tcj", two, xf[o, :3]) + xf[o, 3][:, None]
        pc = places[:, 1]
        rgb = np.where((pc < 0)[:, None], np.array([[0.13, 0.33, 0.55]]), colors[pc] * 0.85)
        self.seg_rgb = rgb[o]


class Camera:
    """Depth is linear across the screen in both kinds of view: distance, or -1/distance."""

    def __init__(self, scene, view, w, h, margin=0.07):
        flat = view in VIEWS and view not in ("iso", "back")
        az, el = VIEWS[view] if view in VIEWS else tuple(float(x) for x in view.split(","))
        el = max(-90.0, min(90.0, el))
        a, e = np.radians(az), np.radians(el)
        self.back = np.array([np.sin(a) * np.cos(e), -np.cos(a) * np.cos(e), np.sin(e)])   # towards the viewer
        self.right = np.array([np.cos(a), np.sin(a), 0.0])
        self.up = np.cross(self.back, self.right)
        self.w, self.h, self.persp, self.el = w, h, not flat, el
        mid = (scene.lo + scene.hi) / 2
        p = scene.points - mid
        x, y, z = p @ self.right, p @ self.up, p @ self.back
        reach = max(float(np.abs(p).max()), 1.0)
        fw, fh = w * (1 - 2 * margin), h * (1 - 2 * margin)
        cx, cy = (x.min() + x.max()) / 2, (y.min() + y.max()) / 2
        if self.persp:
            t = np.tan(np.radians(18) / 2)               # half the field of view, over the height
            tx, ty = t * fw / h, t * fh / h
            for _ in range(12):
                dist = max(float((np.abs(x - cx) / tx + z).max()), float((np.abs(y - cy) / ty + z).max()), float(z.max()) + reach * 0.05)
                sx, sy = (x - cx) / (dist - z), (y - cy) / (dist - z)
                cx += (sx.min() + sx.max()) / 2 * dist
                cy += (sy.min() + sy.max()) / 2 * dist
            dist = max(float((np.abs(x - cx) / tx + z).max()), float((np.abs(y - cy) / ty + z).max()), float(z.max()) + reach * 0.05)
            self.scale = h / 2 / t
        else:
            dist = float(z.max()) + reach
            self.scale = min(fw / max(np.ptp(x), reach * 1e-3), fh / max(np.ptp(y), reach * 1e-3))
        self.eye = mid + self.right * cx + self.up * cy + self.back * dist
        self.dist = dist
        self.reach = reach

    def project(self, p):
        """World points -> screen x, y, depth, and the size of a pixel there."""
        d = p - self.eye
        w = -(d @ self.back)
        k = self.scale / np.maximum(w, 1e-6) if self.persp else np.full(w.shape, self.scale)
        depth = -1.0 / np.maximum(w, 1e-6) if self.persp else w
        return self.w / 2 + (d @ self.right) * k, self.h / 2 - (d @ self.up) * k, depth, 1.0 / k

    def rays(self, px, py):
        """Start and direction (one unit deep) for screen positions."""
        u = ((px - self.w / 2) / self.scale)[..., None]
        v = ((self.h / 2 - py) / self.scale)[..., None]
        if self.persp:
            return self.eye, self.right * u + self.up * v - self.back
        return self.eye + self.right * u + self.up * v, np.broadcast_to(-self.back, u.shape[:-1] + (3,))

    def unproject(self, px, py, depth):
        o, d = self.rays(px, py)
        return o + d * (-1.0 / depth if self.persp else depth)[..., None]


def raster(x, y, d, w, h, budget=4_000_000):
    """Nearest triangle and its depth for every pixel. x, y, d: (triangles, 3)."""
    none = np.uint64(0xFFFFFFFFFFFFFFFF)
    buf = np.full(w * h, none, np.uint64)
    if not len(x):
        return np.full((h, w), -1, np.int32), np.full((h, w), np.inf)
    lo, hi = float(d.min()), float(d.max())
    span = max(hi - lo, abs(hi) * 1e-9, 1e-12)
    det = (x[:, 1] - x[:, 0]) * (y[:, 2] - y[:, 0]) - (x[:, 2] - x[:, 0]) * (y[:, 1] - y[:, 0])
    ids = np.nonzero(np.abs(det) > 1e-9)[0]
    x, y, d, det = x[ids], y[ids], d[ids], det[ids]
    # Depth as a flat function of the screen position.
    e1, e2 = d[:, 1] - d[:, 0], d[:, 2] - d[:, 0]
    dx = (e1 * (y[:, 2] - y[:, 0]) - e2 * (y[:, 1] - y[:, 0])) / det
    dy = (e2 * (x[:, 1] - x[:, 0]) - e1 * (x[:, 2] - x[:, 0])) / det
    d0 = d[:, 0] - dx * x[:, 0] - dy * y[:, 0]
    dmin, dmax = d.min(1), d.max(1)
    o = np.argsort(y, 1)
    x, y = np.take_along_axis(x, o, 1), np.take_along_axis(y, o, 1)
    r0 = np.clip(np.ceil(y[:, 0] - 0.5), 0, h).astype(np.int64)
    r1 = np.clip(np.ceil(y[:, 2] - 0.5), 0, h).astype(np.int64)
    rows = np.maximum(r1 - r0, 0)
    est = np.cumsum(rows * (np.minimum(np.ptp(x, 1), w) * 0.6 + 2))
    start = 0
    while start < len(ids):
        base = est[start - 1] if start else 0
        stop = max(start + 1, int(np.searchsorted(est, base + budget)))
        t = np.repeat(np.arange(start, stop), rows[start:stop])
        py = ranges(r0[start:stop], rows[start:stop])
        yc = py + 0.5
        X, Y = x[t], y[t]
        with np.errstate(divide="ignore", invalid="ignore"):
            long_ = X[:, 0] + (X[:, 2] - X[:, 0]) * (yc - Y[:, 0]) / (Y[:, 2] - Y[:, 0])
            low = X[:, 0] + (X[:, 1] - X[:, 0]) * (yc - Y[:, 0]) / (Y[:, 1] - Y[:, 0])
            high = X[:, 1] + (X[:, 2] - X[:, 1]) * (yc - Y[:, 1]) / (Y[:, 2] - Y[:, 1])
        short = np.where(yc < Y[:, 1], low, high)
        short = np.where(np.isfinite(short), short, X[:, 1])
        c0 = np.clip(np.ceil(np.minimum(long_, short) - 0.5), 0, w).astype(np.int64)
        c1 = np.clip(np.ceil(np.maximum(long_, short) - 0.5), 0, w).astype(np.int64)
        n = np.maximum(c1 - c0, 0)
        px = ranges(c0, n)
        at = np.repeat(py * w, n) + px
        tt = np.repeat(t, n)
        z = np.repeat(d0[t] + dy[t] * yc, n) + dx[tt] * (px + 0.5)
        z = np.clip(z, dmin[tt], dmax[tt])
        q = np.clip((z - lo) / span * 4294967290.0, 0, 4294967290.0).astype(np.uint64)
        np.minimum.at(buf, at, (q << np.uint64(32)) | ids[tt].astype(np.uint64))
        start = stop
    hit = buf != none
    tri = np.where(hit, (buf & np.uint64(0xFFFFFFFF)).astype(np.int64), -1).astype(np.int32)
    depth = np.where(hit, (buf >> np.uint64(32)).astype(np.float64) / 4294967290.0 * span + lo, np.inf)
    return tri.reshape(h, w), depth.reshape(h, w)


class Shadow:
    """Soft shadows from one far light."""

    def __init__(self, scene, light, size=1800):
        self.z = light
        self.x = norm(np.cross([0.0, 0.0, 1.0], light))
        self.y = np.cross(light, self.x)
        p = scene.tri
        self.size = size
        self.on = len(p) > 0
        if not self.on:
            return
        u, v = p @ self.x, p @ self.y
        self.u0, self.v0 = u.min(), v.min()
        self.px = max(np.ptp(u), np.ptp(v)) / (size - 10) or 1.0
        _, self.map = raster((u - self.u0) / self.px + 5, (v - self.v0) / self.px + 5, -(p @ self.z), size, size)

    def lit(self, pos, nrm, radius):
        """0 = in shadow, 1 = lit."""
        if not self.on:
            return np.ones(len(pos), np.float32)
        if not len(pos):
            return np.zeros(0, np.float32)
        rad = max(radius / self.px, 1.2)
        # Step off the surface so it does not shade itself.
        p = pos + nrm * (self.px * 2.0)
        u = ((p @ self.x - self.u0) / self.px + 5).astype(np.float32)
        v = ((p @ self.y - self.v0) / self.px + 5).astype(np.float32)
        d = -(p @ self.z)
        slope = self.px * 0.6 * rad * np.clip(1.0 / np.maximum(np.abs(nrm @ self.z), 0.15), 1, 6)
        turn = np.random.default_rng(3).random(len(pos), np.float32) * 0.9
        near = self.map.ravel()

        def count(idx, spots):
            out = np.zeros(len(idx), np.float32)
            for r, a in spots:
                q = turn[idx] + np.float32(a)
                # The outermost cells of the map are empty, so anything outside it is lit.
                ux = np.clip(u[idx] + np.cos(q) * np.float32(r * rad), 0, self.size - 1).astype(np.int64)
                vx = np.clip(v[idx] + np.sin(q) * np.float32(r * rad), 0, self.size - 1).astype(np.int64)
                out += near[vx * self.size + ux] > d[idx] - self.px * 0.5 - slope[idx] * r
            return out

        # Four samples round the rim settle most places; only the soft borders need the rest.
        out = count(np.arange(len(pos)), [(1.0, k * np.pi / 2) for k in range(4)])
        edge = np.nonzero((out > 0) & (out < 4))[0]
        spots = [(np.sqrt((k + 0.5) / 10), k * 2.39996 + 0.6) for k in range(10)]
        extra = count(edge, spots)
        out /= 4
        out[edge] = (out[edge] * 4 + extra) / 14
        return out


def box_blur(a, r):
    if r < 1:
        return a
    for axis in (0, 1):
        pad = [(0, 0)] * a.ndim
        pad[axis] = (r + 1, r)
        c = np.cumsum(np.pad(a, pad, mode="edge"), axis=axis, dtype=np.float64)
        n = 2 * r + 1
        hi = np.take(c, range(n, c.shape[axis]), axis)
        lo = np.take(c, range(0, c.shape[axis] - n), axis)
        a = (hi - lo) / n
    return a


def occlusion(pos, nrm, valid, pixel, radius):
    """Ambient occlusion from the visible surface around each pixel. pixel = world size of one."""
    h, w = valid.shape
    pos = pos.astype(np.float32)
    nrm = nrm.astype(np.float32)
    ao = np.zeros((h, w), np.float32)
    reach = float(np.clip(radius / np.median(pixel[valid]), 4, min(h, w) * 0.12)) if valid.any() else 4
    taps = 16
    for k in range(taps):
        r = reach * ((k + 0.7) / taps) ** 1.5
        a = k * 2.39996
        dx, dy = int(round(np.cos(a) * r)), int(round(np.sin(a) * r))
        if dx == 0 and dy == 0:
            dx = 1
        ys, xs = slice(max(0, -dy), h - max(0, dy)), slice(max(0, -dx), w - max(0, dx))
        yt, xt = slice(max(0, dy), h - max(0, -dy)), slice(max(0, dx), w - max(0, -dx))
        v = pos[yt, xt] - pos[ys, xs]
        l2 = np.einsum("ijk,ijk->ij", v, v) + 1e-6
        c = np.einsum("ijk,ijk->ij", v, nrm[ys, xs]) / np.sqrt(l2)
        ao[ys, xs] += np.where(valid[yt, xt], np.maximum(c - 0.08, 0) / (1 + l2 / (radius * radius)), 0)
    return np.clip(1 - 1.9 * ao / taps, 0.25, 1)


def stroke(cam, depth, near, seg, rgb, img, width, bias, alpha=1.0):
    """Draws world-space segments that are in front of (or on) what is in the depth buffer."""
    if not len(seg):
        return
    h, w = depth.shape
    ax, ay, ad, _ = cam.project(seg[:, 0])
    bx, by, bd, _ = cam.project(seg[:, 1])
    n = np.maximum(np.abs(bx - ax), np.abs(by - ay))
    n = np.minimum(np.ceil(n).astype(np.int64) + 1, 4 * (w + h))
    lim = np.cumsum(n)
    start = 0
    mask = np.zeros(h * w, bool)
    color = np.zeros((h * w, 3), np.float32) if rgb.ndim == 2 else None
    top = np.full(h * w, np.inf) if color is not None else None
    r = (width - 1) / 2
    off = [(i, j) for i in range(-3, 4) for j in range(-3, 4)
           if (i - (0.5 if width % 2 == 0 else 0)) ** 2 + (j - (0.5 if width % 2 == 0 else 0)) ** 2 <= max(r * r, 0.5) + 0.05]
    while start < len(n):
        base = lim[start - 1] if start else 0
        stop = max(start + 1, int(np.searchsorted(lim, base + 3_000_000)))
        s = np.repeat(np.arange(start, stop), n[start:stop])
        t = ranges(np.zeros(stop - start, np.int64), n[start:stop]) / np.maximum(n[s] - 1, 1)
        x = np.floor(ax[s] + (bx[s] - ax[s]) * t).astype(np.int64)
        y = np.floor(ay[s] + (by[s] - ay[s]) * t).astype(np.int64)
        d = ad[s] + (bd[s] - ad[s]) * t
        ok = (x >= 0) & (x < w) & (y >= 0) & (y < h)
        x, y, d, s = x[ok], y[ok], d[ok], s[ok]
        # Depth allowance: a step in world units, turned into this view's depth measure.
        eps = bias * (d * d if cam.persp else 1.0)
        ok = (d <= near[y, x] + eps * 0.15) & (d <= depth[y, x] + eps * 4)
        x, y, d, s = x[ok], y[ok], d[ok], s[ok]
        for i, j in off:
            xx, yy = x + i, y + j
            k = (xx >= 0) & (xx < w) & (yy >= 0) & (yy < h)
            at = yy[k] * w + xx[k]
            mask[at] = True
            if color is not None:
                o = np.argsort(-d[k], kind="stable")
                top[at[o]] = d[k][o]
                color[at[o]] = rgb[s[k][o]]
        start = stop
    m = mask.reshape(h, w)
    if color is None:
        img[m] = img[m] * (1 - alpha) + np.asarray(rgb, np.float32) * alpha
    else:
        img[m] = color.reshape(h, w, 3)[m]


def local_far(depth):
    """The furthest depth in each 3 x 3 block, so a line on a slanted face still counts as on it."""
    out = depth.copy()
    for axis in (0, 1):
        a = out.copy()
        one = [slice(None)] * 2
        two = [slice(None)] * 2
        one[axis], two[axis] = slice(1, None), slice(None, -1)
        np.maximum(out[tuple(one)], a[tuple(two)], out=out[tuple(one)])
        np.maximum(out[tuple(two)], a[tuple(one)], out=out[tuple(two)])
    return out


def background(w, h):
    t = np.linspace(0, 1, h)[:, None, None]
    top, low = np.array([0.90, 0.925, 0.945]), np.array([0.965, 0.963, 0.955])
    return np.broadcast_to(top + (low - top) * np.clip(t * 1.3, 0, 1), (h, w, 3)).astype(np.float32)


class Surfaces:
    """What is seen at given samples: position, normal, and which triangle."""

    def __init__(self, scene, cam):
        self.cam = cam
        f = np.float32
        t = scene.tri
        self.a = t[:, 0]
        v0, v1 = t[:, 1] - t[:, 0], t[:, 2] - t[:, 0]
        d00, d01, d11 = (v0 * v0).sum(1), (v0 * v1).sum(1), (v1 * v1).sum(1)
        den = d00 * d11 - d01 * d01
        den = np.where(np.abs(den) < 1e-30, 1.0, den)[:, None]
        # Dotting with these gives the weights of the second and third corner.
        self.g1 = (v0 * d11[:, None] - v1 * d01[:, None]) / den
        self.g2 = (v1 * d00[:, None] - v0 * d01[:, None]) / den
        self.n = scene.nrm.astype(f)
        self.flat = scene.flat.astype(f)

    def at(self, t, px, py, depth):
        p = self.cam.unproject(px, py, depth)
        v = p - self.a[t]
        w1 = np.clip(np.einsum("ij,ij->i", v, self.g1[t]), 0, 1).astype(np.float32)[:, None]
        w2 = np.clip(np.einsum("ij,ij->i", v, self.g2[t]), 0, 1).astype(np.float32)[:, None]
        c = self.n[t]
        n = c[:, 0] * (1 - w1 - w2) + c[:, 1] * w1 + c[:, 2] * w2
        n /= np.sqrt(np.einsum("ij,ij->i", n, n))[:, None] + 1e-20
        eye = self.cam.eye - p if self.cam.persp else np.broadcast_to(self.cam.back, p.shape)
        away = np.einsum("ij,ij->i", self.flat[t], eye) < 0
        n[away] *= -1
        return p, n, away


def draw(scene, view, width, height):
    w, h = width * SS, height * SS
    cam = Camera(scene, view, w, h)
    level = norm(cam.back * [1, 1, 0]) if abs(cam.el) < 80 else cam.up * -0.6
    light = norm(cam.right * -0.62 + np.array([0, 0, 1.0]) * 0.95 + level * 0.80)
    size = float(np.linalg.norm(scene.hi - scene.lo)) or 1.0

    if len(scene.tri):
        x, y, d, _ = cam.project(scene.tri.reshape(-1, 3))
        ids, depth = raster(x.reshape(-1, 3), y.reshape(-1, 3), d.reshape(-1, 3), w, h)
    else:
        ids, depth = np.full((h, w), -1, np.int32), np.full((h, w), np.inf)
    tick("visibility")

    # One sample per final pixel, plus every sample where a pixel sees more than one triangle.
    rep = ids[SS // 2::SS, SS // 2::SS]
    same = np.logical_and.reduce([ids[i::SS, j::SS] == rep for i in range(SS) for j in range(SS)])
    surf = Surfaces(scene, cam) if len(scene.tri) else None
    P = np.zeros((height, width, 3))
    N = np.zeros((height, width, 3), np.float32)
    N[..., 2] = 1
    hit = rep >= 0
    away = np.zeros(hit.shape, bool)
    gy, gx = np.mgrid[0:height, 0:width] * float(SS) + SS // 2 + 0.5
    if hit.any():
        P[hit], N[hit], away[hit] = surf.at(rep[hit], gx[hit], gy[hit], depth[SS // 2::SS, SS // 2::SS][hit])
    ground = np.zeros(hit.shape, bool)
    if cam.el > 4:
        miss = ~hit
        o, r = cam.rays(gx[miss], gy[miss])
        z = r[..., 2]
        o = np.broadcast_to(o, r.shape)
        with np.errstate(divide="ignore", invalid="ignore"):
            t = (scene.lo[2] - size * 1e-4 - o[..., 2]) / z
        ok = (z < -1e-6) & (t > 0) & (t < cam.dist * 6)
        P[miss] = np.where(ok[:, None], o + r * np.where(ok, t, 0)[:, None], 0)
        ground[miss] = ok
    tick("positions")

    some = ground | hit
    lit = np.ones(hit.shape, np.float32)
    want = some & (N @ light.astype(np.float32) > 0)
    lit[hit & ~want] = 0
    lit[want] = Shadow(scene, light).lit(P[want], N[want], size * 0.005)
    tick("shadow")
    if cam.persp:
        pixel = np.sqrt(((P - cam.eye) ** 2).sum(2)) / cam.scale * SS
    else:
        pixel = np.full(hit.shape, SS / cam.scale)
    ao = box_blur(occlusion(P, N, some, pixel, size * 0.05), 2)
    lit = box_blur(lit, 1)
    tick("occlusion")

    right, behind = cam.right, cam.back
    lamps = np.stack([light, norm(right * 0.8 + behind * 0.7 + np.array([0, 0, 0.1]))], 1).astype(np.float32)
    cool, warm = np.array([0.97, 1.0, 1.05], np.float32), np.array([1.04, 1.0, 0.94], np.float32)
    base = scene.rgb.astype(np.float32)

    def shade(t, n, side, lit_, ao_):
        rgb = base[t]
        side = side & scene.plain[t]
        rgb[side] = BACK
        k = np.maximum(n @ lamps, 0)
        soft = (0.50 + 0.10 * n[:, 2] + 0.21 * k[:, 1]) * ao_
        return np.clip(rgb * (soft[:, None] * cool + (k[:, 0] * lit_ * 0.55)[:, None] * warm), 0, 1)

    small = background(width, height).copy()
    if ground.any():
        g = 1 - (1 - lit[ground]) * 0.24 - (1 - ao[ground]) * 0.35
        small[ground] *= np.clip(g, 0.4, 1).astype(np.float32)[:, None]
    behind_img = small.copy()
    if hit.any():
        small[hit] = shade(rep[hit], N[hit], away[hit], lit[hit].astype(np.float32), ao[hit].astype(np.float32))
    img = small.repeat(SS, 0).repeat(SS, 1)
    by, bx = np.nonzero(~same)
    if len(by):
        iy = (by[:, None] * SS + np.repeat(np.arange(SS), SS)).ravel()
        ix = (bx[:, None] * SS + np.tile(np.arange(SS), SS)).ravel()
        t = ids[iy, ix]
        qy, qx = np.repeat(by, SS * SS), np.repeat(bx, SS * SS)
        img[iy, ix] = behind_img[qy, qx]
        k = t >= 0
        iy, ix, t, qy, qx = iy[k], ix[k], t[k], qy[k], qx[k]
        _, n, side = surf.at(t, ix + 0.5, iy + 0.5, depth[iy, ix])
        img[iy, ix] = shade(t, n, side, lit[qy, qx].astype(np.float32), ao[qy, qx].astype(np.float32))
    tick("shading")

    step = size / w
    if len(scene.edge):
        e, en = scene.edge, scene.edge_n
        see = cam.eye - e[:, 0] if cam.persp else np.broadcast_to(cam.back, (len(e), 3))
        s0, s1 = (en[:, 0] * see).sum(1) >= 0, (en[:, 1] * see).sum(1) >= 0
        rim = s0 != s1
        shown = s0 | s1 | (en[:, 0] == en[:, 1]).all(1)
        inner = scene.edge_hard & ~rim & shown
        far = local_far(depth)
        # Lines fade when they would be closer together than the pixels can show.
        crowd = crowding(cam, e[inner | rim], ids >= 0)
        ink = np.array([0.12, 0.12, 0.13], np.float32)
        x, y, _, _ = cam.project(e.reshape(-1, 3))
        short = np.hypot(x[0::2] - x[1::2], y[0::2] - y[1::2]) < 9   # facets too fine to outline
        stroke(cam, depth, far, e[inner & ~short], ink, img, 2, step, 0.72 * crowd)
        stroke(cam, depth, far, e[inner & short], ink, img, 2, step, 0.22 * crowd)
        stroke(cam, depth, far, e[rim], ink, img, 2, step * 4, 0.9 * max(crowd, 0.5))
    if len(scene.segs):
        stroke(cam, depth, local_far(depth), scene.segs, scene.seg_rgb, img, 5, step * 4)
    if len(scene.dots):
        dots(cam, depth, scene.dots, scene.dot_rgb, img, step * 8)
    tick("lines")
    small = sum(img[i::SS, j::SS] for i in range(SS) for j in range(SS)) / (SS * SS)
    return Image.fromarray((np.clip(small, 0, 1) * 255 + 0.5).astype(np.uint8))


def crowding(cam, e, hit):
    if not len(e):
        return 1.0
    ax, ay, _, _ = cam.project(e[:, 0])
    bx, by, _, _ = cam.project(e[:, 1])
    ink = float(np.hypot(bx - ax, by - ay).sum()) / 2      # about half are hidden
    return float(np.clip(0.30 * max(hit.sum(), 1) / max(ink * SS, 1), 0.25, 1.0))


def dots(cam, depth, p, rgb, img, bias):
    h, w = depth.shape
    x, y, d, _ = cam.project(p)
    r = 7 if len(p) < 400 else 5 if len(p) < 4000 else 3
    j, i = np.mgrid[-r:r + 1, -r:r + 1]
    q = i * i + j * j
    order = np.argsort(-d)
    x, y, d, rgb = np.floor(x[order]).astype(int), np.floor(y[order]).astype(int), d[order], rgb[order]
    ok = (x >= 0) & (x < w) & (y >= 0) & (y < h)
    x, y, d, rgb = x[ok], y[ok], d[ok], rgb[ok]
    eps = bias * (d * d if cam.persp else 1.0)
    ok = d <= local_far(depth)[y, x] + eps
    x, y, rgb = x[ok], y[ok], rgb[ok]
    for ring, inside in ((np.array([1.0, 1.0, 1.0]), q <= (r + 1.2) ** 2), (None, q <= (r - 1.0) ** 2)):
        ii, jj = i[inside], j[inside]
        xx, yy = (x[:, None] + ii).ravel(), (y[:, None] + jj).ravel()
        c = np.repeat(rgb if ring is None else np.broadcast_to(ring, rgb.shape), len(ii), 0)
        k = (xx >= 0) & (xx < w) & (yy >= 0) & (yy < h)
        img[yy[k], xx[k]] = c[k]


def font(size):
    for name in ("segoeui.ttf", "arial.ttf", "DejaVuSans.ttf"):
        try:
            return ImageFont.truetype(name, size)
        except OSError:
            continue
    return ImageFont.load_default()


def length(mm):
    return f"{mm / 1000:.2f} m" if mm >= 1000 else f"{mm:.0f} mm"


def main(argv=None):
    global TIMING
    ap = argparse.ArgumentParser()
    ap.add_argument("scene")
    ap.add_argument("png")
    ap.add_argument("--view", default="iso")
    ap.add_argument("--size", default="1400x900")
    ap.add_argument("--sheet", action="store_true")
    ap.add_argument("--plain", action="store_true", help="no text on the picture")
    ap.add_argument("--timing", action="store_true")
    o = ap.parse_args(argv)
    TIMING = o.timing
    if o.view not in VIEWS and not re.fullmatch(r"\s*-?[\d.]+\s*,\s*-?[\d.]+\s*", o.view):
        sys.exit(f"Unknown view '{o.view}'. Use {', '.join(VIEWS)} or two angles such as -38,26")
    w, h = (int(v) for v in o.size.split("x"))
    scene = Scene(o.scene)
    tick(f"read {len(scene.tri)} triangles, {len(scene.edge)} edges")
    if scene.empty:
        sys.exit("There is nothing to draw")
    if o.sheet:
        out = Image.new("RGB", (w, h), (255, 255, 255))
        gap = 3
        cw, ch = (w - gap) // 2, (h - gap) // 2
        for k, v in enumerate(("iso", "front", "right", "top")):
            cell = draw(scene, v, cw, ch)
            if not o.plain:
                ImageDraw.Draw(cell).text((12, 8), {"iso": "Iso"}.get(v, v.capitalize()), fill=(90, 95, 100), font=font(15))
            out.paste(cell, ((k % 2) * (cw + gap), (k // 2) * (ch + gap)))
    else:
        out = draw(scene, o.view, w, h)
    if not o.plain:
        dims = " x ".join(length(v) for v in scene.hi - scene.lo)
        title = scene.head.get("title")
        text = f"{title}   {dims}" if title else dims
        ImageDraw.Draw(out).text((12, h - 28), text, fill=(90, 95, 100), font=font(15))
    out.save(o.png, format="PNG", compress_level=4)
    tick("saved")


if __name__ == "__main__":
    main()
