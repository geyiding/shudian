#!/usr/bin/env python3
"""把 tests/preview.lua 录下的 NanoVG 指令栅格化成 PNG（美术定调看图用，不是引擎渲染）。

支持：矩形 / 圆角矩形 / 多边形 / 圆 / 椭圆 / 弧线 / 贝塞尔填充与描边，纯色、径向渐变、线性渐变，
叠加混合（lighter），全局透明度，仿射变换（平移/旋转/缩放），双字体（像素 FusionPixel12 / 平滑 UI 字体）。
用法（仓库根目录）：python3 art/render_preview.py [倍数=2]
"""
import math
import os
import sys

import numpy as np
from PIL import Image, ImageDraw, ImageFont

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
DIR = os.path.join(ROOT, "build", "preview")
ASSETS = os.path.join(ROOT, "assets")
FONT_PIXEL = os.path.join(ROOT, "assets", "Fonts", "FusionPixel12.ttf")
FONT_SANS = r"C:\Windows\Fonts\msyh.ttc" if os.path.exists(r"C:\Windows\Fonts\msyh.ttc") else FONT_PIXEL
FONT_SANS_BOLD = r"C:\Windows\Fonts\msyhbd.ttc" if os.path.exists(r"C:\Windows\Fonts\msyhbd.ttc") else FONT_SANS
S = int(sys.argv[1]) if len(sys.argv) > 1 else 2
LIGHTER = 6
_fonts = {}
_img_cache = {}


def load_tex(rel_path):
    if rel_path not in _img_cache:
        full = os.path.join(ASSETS, rel_path.replace("/", os.sep))
        im = Image.open(full).convert("RGBA")
        _img_cache[rel_path] = np.asarray(im, dtype=np.float32) / 255.0
    return _img_cache[rel_path]


def font(face, size):
    key = (face, size)
    if key not in _fonts:
        if face == "sans":
            path = FONT_SANS
        elif face == "sans-bold" or face == "bold":
            path = FONT_SANS_BOLD
        else:
            path = FONT_PIXEL
        _fonts[key] = ImageFont.truetype(path, max(6, int(size)))
    return _fonts[key]


def col(v):
    return np.array([v[0], v[1], v[2]], dtype=np.float32) / 255.0, v[3] / 255.0


class Canvas:
    def __init__(self, w, h):
        self.w, self.h = w * S, h * S
        self.px = np.zeros((self.h, self.w, 3), dtype=np.float32)
        self.op = 0
        self.ga = 1.0
        # 2D affine matrix [a, b, c, d, tx, ty]
        self.m = [1.0, 0.0, 0.0, 1.0, 0.0, 0.0]
        self.scissor = None
        self.stack = []
        self.path = []
        self.paint = ("C", np.zeros(3, np.float32), 1.0)
        self.scol = (np.zeros(3, np.float32), 1.0)
        self.sw = 1.0
        self.ff = "pixel"
        self.fs = 12
        self.align = 1 + 8

    def xform_pt(self, x, y):
        a, b, c, d, tx, ty = self.m
        return a * x + c * y + tx, b * x + d * y + ty

    def is_axis_aligned(self):
        return abs(self.m[1]) < 1e-6 and abs(self.m[2]) < 1e-6

    def concat(self, na, nb, nc, nd, ntx, nty):
        a, b, c, d, tx, ty = self.m
        self.m = [
            a * na + c * nb,
            b * na + d * nb,
            a * nc + c * nd,
            b * nc + d * nd,
            a * ntx + c * nty + tx,
            b * ntx + d * nty + ty,
        ]

    def blend(self, x0, y0, cov, paint=None):
        h, w = cov.shape
        x1, y1 = x0 + w, y0 + h
        cx0, cy0, cx1, cy1 = max(0, x0), max(0, y0), min(self.w, x1), min(self.h, y1)
        if self.scissor is not None:
            sx0, sy0, sx1, sy1 = self.scissor
            cx0, cy0, cx1, cy1 = max(cx0, sx0), max(cy0, sy0), min(cx1, sx1), min(cy1, sy1)
        if cx0 >= cx1 or cy0 >= cy1:
            return
        cov = cov[cy0 - y0:cy1 - y0, cx0 - x0:cx1 - x0]
        p = paint or self.paint
        kind = p[0]
        if kind == "C":
            rgb, a = p[1], p[2]
            src = np.broadcast_to(rgb, cov.shape + (3,))
            alpha = cov * a
        elif kind == "I":
            _, tex, fmode, ox, oy, ex, ey, ia = p
            ih, iw = tex.shape[0], tex.shape[1]
            yy, xx = np.mgrid[cy0:cy1, cx0:cx1].astype(np.float32) + 0.5
            u = (xx - ox) / (ex if abs(ex) > 1e-6 else 1e-6)
            v = (yy - oy) / (ey if abs(ey) > 1e-6 else 1e-6)
            if fmode == "tile":
                u = np.mod(u, 1.0)
                v = np.mod(v, 1.0)
            else:
                u = np.clip(u, 0.0, 1.0 - 1e-6)
                v = np.clip(v, 0.0, 1.0 - 1e-6)
            if fmode == "smooth":
                fx = np.clip(u * iw - 0.5, 0.0, iw - 1.0)
                fy = np.clip(v * ih - 0.5, 0.0, ih - 1.0)
                x_a = np.floor(fx).astype(np.int32)
                y_a = np.floor(fy).astype(np.int32)
                x_b = np.minimum(x_a + 1, iw - 1)
                y_b = np.minimum(y_a + 1, ih - 1)
                wx = (fx - x_a)[..., None]
                wy = (fy - y_a)[..., None]
                rgba = (
                    tex[y_a, x_a] * (1.0 - wx) * (1.0 - wy)
                    + tex[y_a, x_b] * wx * (1.0 - wy)
                    + tex[y_b, x_a] * (1.0 - wx) * wy
                    + tex[y_b, x_b] * wx * wy
                )
            else:
                ix = np.clip(np.floor(u * iw).astype(np.int32), 0, iw - 1)
                iy = np.clip(np.floor(v * ih).astype(np.int32), 0, ih - 1)
                rgba = tex[iy, ix]
            src = rgba[..., :3]
            alpha = cov * rgba[..., 3] * ia
        else:
            yy, xx = np.mgrid[cy0:cy1, cx0:cx1].astype(np.float32) + 0.5
            if kind == "R":
                _, cx, cy, r1, r2, c1, a1, c2, a2 = p
                d = np.sqrt((xx - cx) ** 2 + (yy - cy) ** 2)
                t = np.clip((d - r1) / max(1e-3, r2 - r1), 0, 1)
            elif kind in ("B", "G"):
                _, bx, by, bw, bh, br, bf, c1, a1, c2, a2 = p
                cx = bx + bw * 0.5
                cy = by + bh * 0.5
                ex = max(0.0, bw * 0.5 - br)
                ey = max(0.0, bh * 0.5 - br)
                dx = np.abs(xx - cx) - ex
                dy = np.abs(yy - cy) - ey
                sd = np.minimum(np.maximum(dx, dy), 0.0) + np.sqrt(np.maximum(dx, 0.0) ** 2 + np.maximum(dy, 0.0) ** 2) - br
                if kind == "B":
                    t = np.clip((sd + bf * 0.5) / max(1e-3, bf), 0.0, 1.0)
                else:
                    sigma = max(1e-3, bf * 0.36)
                    z = sd / (sigma * math.sqrt(2.0))
                    az = np.abs(z)
                    u = 1.0 / (1.0 + 0.3275911 * az)
                    poly = (((((1.061405429 * u - 1.453152027) * u) + 1.421413741) * u - 0.284496736) * u + 0.254829592) * u
                    erf_az = 1.0 - poly * np.exp(-az * az)
                    erf_z = np.where(z >= 0.0, erf_az, -erf_az)
                    t = np.clip(0.5 * (1.0 + erf_z), 0.0, 1.0)
            else:
                _, x1_, y1_, x2_, y2_, c1, a1, c2, a2 = p
                dx, dy = x2_ - x1_, y2_ - y1_
                ln = max(1e-3, dx * dx + dy * dy)
                t = np.clip(((xx - x1_) * dx + (yy - y1_) * dy) / ln, 0, 1)
            src = c1[None, None, :] * (1 - t[..., None]) + c2[None, None, :] * t[..., None]
            alpha = cov * (a1 * (1 - t) + a2 * t)
        alpha = alpha * self.ga
        dst = self.px[cy0:cy1, cx0:cx1]
        if self.op == LIGHTER:
            dst += src * alpha[..., None]
            np.clip(dst, 0, 1, out=dst)
        else:
            dst *= (1 - alpha[..., None])
            dst += src * alpha[..., None]

    def _poly_fill(self, pts, paint=None):
        if len(pts) < 3:
            return
        xs, ys = [p[0] for p in pts], [p[1] for p in pts]
        x0, y0 = int(np.floor(min(xs))), int(np.floor(min(ys)))
        x1, y1 = int(np.ceil(max(xs))) + 1, int(np.ceil(max(ys))) + 1
        if x1 - x0 > 4 * self.w or y1 - y0 > 4 * self.h or x1 <= x0 or y1 <= y0:
            return
        m = Image.new("L", (x1 - x0, y1 - y0), 0)
        ImageDraw.Draw(m).polygon([(px - x0, py - y0) for px, py in pts], fill=255)
        self.blend(x0, y0, np.asarray(m, np.float32) / 255.0, paint=paint)

    def _shape_pts(self, shape):
        kind = shape[0]
        if kind == "R":
            _, x, y, w, h = shape
            return [self.xform_pt(px, py) for px, py in ((x, y), (x + w, y), (x + w, y + h), (x, y + h))]
        if kind == "RR":
            _, x, y, w, h, r = shape
            r = min(r, abs(w) * 0.5, abs(h) * 0.5)
            pts = []
            corners = [
                (x + w - r, y + r, -math.pi / 2, 0),
                (x + w - r, y + h - r, 0, math.pi / 2),
                (x + r, y + h - r, math.pi / 2, math.pi),
                (x + r, y + r, math.pi, math.pi * 1.5),
            ]
            for ccx, ccy, a0, a1 in corners:
                for k in range(5):
                    ang = a0 + (a1 - a0) * k / 4.0
                    pts.append(self.xform_pt(ccx + math.cos(ang) * r, ccy + math.sin(ang) * r))
            return pts
        if kind == "EL":
            _, cx, cy, rx, ry = shape
            return [self.xform_pt(cx + math.cos(2 * math.pi * k / 24) * rx, cy + math.sin(2 * math.pi * k / 24) * ry) for k in range(24)]
        if kind == "C":
            _, cx, cy, r = shape
            return [self.xform_pt(cx + math.cos(2 * math.pi * k / 24) * r, cy + math.sin(2 * math.pi * k / 24) * r) for k in range(24)]
        if kind == "P":
            return [self.xform_pt(px, py) for px, py in shape[1]]
        return []

    def fill(self):
        for shape in self.path:
            if shape[0] == "R" and self.is_axis_aligned():
                _, x, y, w, h = shape
                ax0, ay0 = self.xform_pt(x, y)
                ax1, ay1 = self.xform_pt(x + w, y + h)
                vx0, vx1 = min(ax0, ax1), max(ax0, ax1)
                vy0, vy1 = min(ay0, ay1), max(ay0, ay1)
                x0, y0 = int(round(vx0 * S)), int(round(vy0 * S))
                x1, y1 = int(round(vx1 * S)), int(round(vy1 * S))
                if x1 > x0 and y1 > y0:
                    self.blend(x0, y0, np.ones((y1 - y0, x1 - x0), np.float32))
            elif shape[0] == "C" and self.is_axis_aligned() and abs(abs(self.m[0]) - abs(self.m[3])) < 1e-4:
                _, cx, cy, r = shape
                tcx, tcy = self.xform_pt(cx, cy)
                tr = r * abs(self.m[0])
                tcx, tcy, tr = tcx * S, tcy * S, tr * S
                x0, y0 = int(np.floor(tcx - tr)), int(np.floor(tcy - tr))
                x1, y1 = int(np.ceil(tcx + tr)) + 1, int(np.ceil(tcy + tr)) + 1
                yy, xx = np.mgrid[y0:y1, x0:x1].astype(np.float32) + 0.5
                cov = np.clip(tr - np.sqrt((xx - tcx) ** 2 + (yy - tcy) ** 2) + 0.5, 0, 1)
                self.blend(x0, y0, cov)
            else:
                pts = [(px * S, py * S) for px, py in self._shape_pts(shape)]
                self._poly_fill(pts)

    def stroke(self):
        rgb, a = self.scol
        paint = ("C", rgb, a)
        sc = math.hypot(self.m[0], self.m[1])
        sw = max(1, int(round(self.sw * sc * S)))
        pad = sw + 2
        for shape in self.path:
            if shape[0] == "ARC":
                _, cx, cy, r, a0, a1, dr = shape
                pts = []
                steps = 24
                if dr == 1 and a1 > a0:
                    a1 -= 2 * math.pi
                elif dr == 2 and a1 < a0:
                    a1 += 2 * math.pi
                for k in range(steps + 1):
                    ang = a0 + (a1 - a0) * k / steps
                    px, py = self.xform_pt(cx + math.cos(ang) * r, cy + math.sin(ang) * r)
                    pts.append((px * S, py * S))
            else:
                pts = [(px * S, py * S) for px, py in self._shape_pts(shape)]
                if shape[0] in ("R", "RR", "EL", "C") and pts:
                    pts.append(pts[0])
            if len(pts) < 2:
                continue
            xs, ys = [p[0] for p in pts], [p[1] for p in pts]
            x0, y0 = int(np.floor(min(xs))) - pad, int(np.floor(min(ys))) - pad
            x1, y1 = int(np.ceil(max(xs))) + pad + 1, int(np.ceil(max(ys))) + pad + 1
            if x1 - x0 > 4 * self.w or y1 - y0 > 4 * self.h or x1 <= x0 or y1 <= y0:
                continue
            m = Image.new("L", (x1 - x0, y1 - y0), 0)
            ImageDraw.Draw(m).line([(px - x0, py - y0) for px, py in pts], fill=255, width=sw, joint="curve")
            self.blend(x0, y0, np.asarray(m, np.float32) / 255.0, paint=paint)

    def text(self, x, y, s):
        tx, ty = self.xform_pt(x, y)
        ha = self.align & 7
        anchor = {1: "la", 2: "ma", 4: "ra"}.get(ha, "la")
        sc = math.hypot(self.m[0], self.m[1])
        ang = math.atan2(self.m[1], self.m[0])
        is_rot = abs(ang) >= 1e-4
        if self.ff == "pixel":
            f = font("pixel", self.fs)
            l, t, r, b = f.getbbox(s, anchor=anchor)
            w, h = max(1, r - l), max(1, b - t)
            m = Image.new("L", (w, h), 0)
            d = ImageDraw.Draw(m)
            d.fontmode = "1"
            d.text((-l, -t), s, font=f, fill=255, anchor=anchor)
            mul = S * (sc if is_rot else 1.0)
            rw, rh = max(1, int(round(w * mul))), max(1, int(round(h * mul)))
            m = m.resize((rw, rh), Image.NEAREST)
            sl, st, sr, sb = l * mul, t * mul, r * mul, b * mul
            if not is_rot:
                self.blend(int(round(tx * S + sl)), int(round(ty * S + st)), np.asarray(m, np.float32) / 255.0)
                return
        else:
            px_sz = max(8, int(round(self.fs * S * (sc if (self.is_axis_aligned() or is_rot) else 1.0))))
            f = font(self.ff, px_sz)
            l, t, r, b = f.getbbox(s, anchor=anchor)
            w, h = max(1, r - l), max(1, b - t)
            m = Image.new("L", (w, h), 0)
            d = ImageDraw.Draw(m)
            d.text((-l, -t), s, font=f, fill=255, anchor=anchor)
            if not is_rot:
                self.blend(int(round(tx * S + l)), int(round(ty * S + t)), np.asarray(m, np.float32) / 255.0)
                return
            sl, st, sr, sb = float(l), float(t), float(r), float(b)

        cs, sn = math.cos(ang), math.sin(ang)
        corners = ((sl, st), (sr, st), (sr, sb), (sl, sb))
        rxs = [u * cs - v * sn for u, v in corners]
        rys = [u * sn + v * cs for u, v in corners]
        bx0 = int(math.floor(min(rxs))) - 1
        by0 = int(math.floor(min(rys))) - 1
        bx1 = int(math.ceil(max(rxs))) + 2
        by1 = int(math.ceil(max(rys))) + 2
        bw, bh = max(1, bx1 - bx0), max(1, by1 - by0)
        # Map destination (dx, dy) -> source mask pixel (sx, sy) under inverse affine transform
        data = (
            cs,
            sn,
            bx0 * cs + by0 * sn - sl,
            -sn,
            cs,
            -bx0 * sn + by0 * cs - st,
        )
        rm = m.transform((bw, bh), Image.AFFINE, data, resample=Image.BICUBIC)
        self.blend(int(round(tx * S + bx0)), int(round(ty * S + by0)), np.asarray(rm, np.float32) / 255.0)


def render(name):
    lines = open(os.path.join(DIR, name + ".cmd"), encoding="utf-8").read().split("\n")
    _, w, h = lines[0].split()
    cv = Canvas(int(w), int(h))
    poly = None
    for ln in lines[1:]:
        if not ln:
            continue
        op, _, rest = ln.partition(" ")
        if op == "B":
            cv.path, poly = [], None
        elif op == "R":
            cv.path.append(("R",) + tuple(float(v) for v in rest.split()))
        elif op == "RR":
            cv.path.append(("RR",) + tuple(float(v) for v in rest.split()))
        elif op == "EL":
            cv.path.append(("EL",) + tuple(float(v) for v in rest.split()))
        elif op == "ARC":
            cv.path.append(("ARC",) + tuple(float(v) for v in rest.split()))
        elif op == "M":
            poly = [tuple(float(v) for v in rest.split())]
            cv.path.append(("P", poly))
        elif op == "L":
            poly.append(tuple(float(v) for v in rest.split()))
        elif op == "BZ":
            c1x, c1y, c2x, c2y, ex, ey = [float(v) for v in rest.split()]
            if poly:
                x0_, y0_ = poly[-1]
                for step in range(1, 9):
                    t = step / 8.0
                    u = 1.0 - t
                    bx = (u**3)*x0_ + 3*(u**2)*t*c1x + 3*u*(t**2)*c2x + (t**3)*ex
                    by = (u**3)*y0_ + 3*(u**2)*t*c1y + 3*u*(t**2)*c2y + (t**3)*ey
                    poly.append((bx, by))
        elif op == "Z":
            poly = None
        elif op == "C":
            cv.path.append(("C",) + tuple(float(v) for v in rest.split()))
        elif op == "FC":
            rgb, a = col([int(v) for v in rest.split()])
            cv.paint = ("C", rgb, a)
        elif op == "SCOL":
            rgb, a = col([int(v) for v in rest.split()])
            cv.scol = (rgb, a)
        elif op == "SW":
            cv.sw = float(rest)
        elif op in ("FPR", "FPL", "FPB", "FPG"):
            v = rest.split()
            sc = math.hypot(cv.m[0], cv.m[1])
            if op in ("FPB", "FPG"):
                bx_, by_ = cv.xform_pt(float(v[0]), float(v[1]))
                geo = [bx_ * S, by_ * S, float(v[2]) * sc * S, float(v[3]) * sc * S, float(v[4]) * sc * S, float(v[5]) * sc * S]
                c1, a1 = col([int(t) for t in v[6:10]])
                c2, a2 = col([int(t) for t in v[10:14]])
                cv.paint = (op[2],) + tuple(geo) + (c1, a1, c2, a2)
            else:
                x1_, y1_ = cv.xform_pt(float(v[0]), float(v[1]))
                if op == "FPR":
                    geo = [x1_ * S, y1_ * S, float(v[2]) * sc * S, float(v[3]) * sc * S]
                else:
                    x2_, y2_ = cv.xform_pt(float(v[2]), float(v[3]))
                    geo = [x1_ * S, y1_ * S, x2_ * S, y2_ * S]
                c1, a1 = col([int(t) for t in v[4:8]])
                c2, a2 = col([int(t) for t in v[8:12]])
                cv.paint = (op[2],) + tuple(geo) + (c1, a1, c2, a2)
        elif op == "IMG":
            v = rest.split()
            tex = load_tex(v[0])
            ox, oy = cv.xform_pt(float(v[2]), float(v[3]))
            cv.paint = ("I", tex, v[1], ox * S, oy * S, float(v[4]) * cv.m[0] * S, float(v[5]) * cv.m[3] * S, float(v[6]))
        elif op == "F":
            cv.fill()
        elif op == "S":
            cv.stroke()
        elif op == "OP":
            cv.op = int(rest)
        elif op == "GA":
            cv.ga = float(rest)
        elif op == "TR":
            dx, dy = [float(t) for t in rest.split()]
            cv.concat(1.0, 0.0, 0.0, 1.0, dx, dy)
        elif op == "ROT":
            ang = float(rest)
            cs, sn = math.cos(ang), math.sin(ang)
            cv.concat(cs, sn, -sn, cs, 0.0, 0.0)
        elif op == "SC":
            rx, ry = [float(t) for t in rest.split()]
            cv.concat(rx, 0.0, 0.0, ry, 0.0, 0.0)
        elif op == "SCI":
            x, y, rw, rh = [float(t) for t in rest.split()]
            ax0, ay0 = cv.xform_pt(x, y)
            ax1, ay1 = cv.xform_pt(x + rw, y + rh)
            sc = (int(round(min(ax0, ax1) * S)), int(round(min(ay0, ay1) * S)),
                  int(round(max(ax0, ax1) * S)), int(round(max(ay0, ay1) * S)))
            if cv.scissor is not None:
                cv.scissor = (max(cv.scissor[0], sc[0]), max(cv.scissor[1], sc[1]),
                              min(cv.scissor[2], sc[2]), min(cv.scissor[3], sc[3]))
            else:
                cv.scissor = sc
        elif op == "RSCI":
            cv.scissor = None
        elif op == "SV":
            cv.stack.append((cv.op, cv.ga, list(cv.m), cv.scissor))
        elif op == "RS":
            if cv.stack:
                cv.op, cv.ga, cv.m, cv.scissor = cv.stack.pop()
            else:
                cv.op, cv.ga, cv.m, cv.scissor = 0, 1.0, [1.0, 0.0, 0.0, 1.0, 0.0, 0.0], None
        elif op == "FF":
            cv.ff = rest.strip()
        elif op == "FS":
            cv.fs = int(float(rest))
        elif op == "TA":
            cv.align = int(rest)
        elif op == "T":
            x, _, rest2 = rest.partition(" ")
            y, _, s = rest2.partition(" ")
            cv.text(float(x), float(y), s)
    img = Image.fromarray((np.clip(cv.px, 0, 1) * 255).astype(np.uint8), "RGB")
    out = os.path.join(DIR, name + ".png")
    img.save(out)
    return out


def main():
    names = open(os.path.join(DIR, "list.txt"), encoding="utf-8").read().split()
    for n in names:
        print("render", render(n))


if __name__ == "__main__":
    main()
