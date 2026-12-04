#!/usr/bin/env python3
"""把 tests/preview.lua 录下的 NanoVG 指令栅格化成 PNG（美术定调看图用，不是引擎渲染）。

支持：矩形 / 多边形 / 圆 路径填充，纯色、径向渐变、线性渐变，叠加混合（lighter），
全局透明度，像素字体文字（Fusion Pixel 原生尺寸渲染后最近邻放大，保持锐利）。
用法（仓库根目录）：python3 art/render_preview.py [倍数=2]
"""
import os
import sys

import numpy as np
from PIL import Image, ImageDraw, ImageFont

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
DIR = os.path.join(ROOT, "build", "preview")
FONT = os.path.join(ROOT, "assets", "Fonts", "FusionPixel12.ttf")
S = int(sys.argv[1]) if len(sys.argv) > 1 else 2
LIGHTER = 6
_fonts = {}


def font(size):
    if size not in _fonts:
        _fonts[size] = ImageFont.truetype(FONT, size)
    return _fonts[size]


def col(v):
    return np.array([v[0], v[1], v[2]], dtype=np.float32) / 255.0, v[3] / 255.0


class Canvas:
    def __init__(self, w, h):
        self.w, self.h = w * S, h * S
        self.px = np.zeros((self.h, self.w, 3), dtype=np.float32)
        self.op = 0
        self.ga = 1.0
        self.stack = []
        self.path = []
        self.paint = ("C", np.zeros(3, np.float32), 1.0)
        self.fs = 12
        self.align = 1 + 8

    # 把覆盖率 mask（局部区域）按当前画笔混合进画布
    def blend(self, x0, y0, cov):
        h, w = cov.shape
        x1, y1 = x0 + w, y0 + h
        cx0, cy0, cx1, cy1 = max(0, x0), max(0, y0), min(self.w, x1), min(self.h, y1)
        if cx0 >= cx1 or cy0 >= cy1:
            return
        cov = cov[cy0 - y0:cy1 - y0, cx0 - x0:cx1 - x0]
        kind = self.paint[0]
        if kind == "C":
            rgb, a = self.paint[1], self.paint[2]
            src = np.broadcast_to(rgb, cov.shape + (3,))
            alpha = cov * a
        else:
            yy, xx = np.mgrid[cy0:cy1, cx0:cx1].astype(np.float32) + 0.5
            if kind == "R":
                _, cx, cy, r1, r2, c1, a1, c2, a2 = self.paint
                d = np.sqrt((xx - cx) ** 2 + (yy - cy) ** 2)
                t = np.clip((d - r1) / max(1e-3, r2 - r1), 0, 1)
            else:
                _, x1_, y1_, x2_, y2_, c1, a1, c2, a2 = self.paint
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

    def fill(self):
        for shape in self.path:
            if shape[0] == "R":
                _, x, y, w, h = shape
                x0, y0 = int(round(x * S)), int(round(y * S))
                x1, y1 = int(round((x + w) * S)), int(round((y + h) * S))
                if x1 > x0 and y1 > y0:
                    self.blend(x0, y0, np.ones((y1 - y0, x1 - x0), np.float32))
            elif shape[0] == "P":
                pts = [(px * S, py * S) for px, py in shape[1]]
                if len(pts) < 3:
                    continue
                xs, ys = [p[0] for p in pts], [p[1] for p in pts]
                x0, y0 = int(np.floor(min(xs))), int(np.floor(min(ys)))
                x1, y1 = int(np.ceil(max(xs))) + 1, int(np.ceil(max(ys))) + 1
                if x1 - x0 > 4 * self.w or y1 - y0 > 4 * self.h:
                    continue
                m = Image.new("L", (max(1, x1 - x0), max(1, y1 - y0)), 0)
                ImageDraw.Draw(m).polygon([(px - x0, py - y0) for px, py in pts], fill=255)
                self.blend(x0, y0, np.asarray(m, np.float32) / 255.0)
            elif shape[0] == "C":
                _, cx, cy, r = shape
                cx, cy, r = cx * S, cy * S, r * S
                x0, y0 = int(np.floor(cx - r)), int(np.floor(cy - r))
                x1, y1 = int(np.ceil(cx + r)) + 1, int(np.ceil(cy + r)) + 1
                yy, xx = np.mgrid[y0:y1, x0:x1].astype(np.float32) + 0.5
                cov = np.clip(r - np.sqrt((xx - cx) ** 2 + (yy - cy) ** 2) + 0.5, 0, 1)
                self.blend(x0, y0, cov)

    def text(self, x, y, s):
        f = font(self.fs)
        ha = self.align & 7
        anchor = {1: "la", 2: "ma", 4: "ra"}.get(ha, "la")
        l, t, r, b = f.getbbox(s, anchor=anchor)
        w, h = max(1, r - l), max(1, b - t)
        m = Image.new("L", (w, h), 0)
        d = ImageDraw.Draw(m)
        d.fontmode = "1"
        d.text((-l, -t), s, font=f, fill=255, anchor=anchor)
        m = m.resize((w * S, h * S), Image.NEAREST)
        self.blend(int(round((x + l) * S)), int(round((y + t) * S)), np.asarray(m, np.float32) / 255.0)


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
        elif op == "M":
            poly = [tuple(float(v) for v in rest.split())]
            cv.path.append(("P", poly))
        elif op == "L":
            poly.append(tuple(float(v) for v in rest.split()))
        elif op == "Z":
            poly = None
        elif op == "C":
            cv.path.append(("C",) + tuple(float(v) for v in rest.split()))
        elif op == "FC":
            rgb, a = col([int(v) for v in rest.split()])
            cv.paint = ("C", rgb, a)
        elif op in ("FPR", "FPL"):
            v = rest.split()
            geo = [float(t) * S for t in v[:4]]
            c1, a1 = col([int(t) for t in v[4:8]])
            c2, a2 = col([int(t) for t in v[8:12]])
            cv.paint = (op[2],) + tuple(geo) + (c1, a1, c2, a2)
        elif op == "F":
            cv.fill()
        elif op == "OP":
            cv.op = int(rest)
        elif op == "GA":
            cv.ga = float(rest)
        elif op == "SV":
            cv.stack.append((cv.op, cv.ga))
        elif op == "RS":
            cv.op, cv.ga = cv.stack.pop() if cv.stack else (0, 1.0)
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
