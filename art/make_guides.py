#!/usr/bin/env python3
"""出图参考底图：把 art/export_guides.lua 录下的程序画版本栅格化，按出图宫格排好（白底）。

这些图只做「图生图」的构图 / 位置 / 轮廓参考，不进游戏包。
运行（仓库根目录）：lua5.4 art/export_guides.lua && python3 art/make_guides.py
输出：docs/art/guides/G_*.png
"""
import os
import sys

from PIL import Image, ImageDraw

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
sys.path.insert(0, os.path.join(ROOT, "art"))
import render_preview as rp  # noqa: E402

SRC = os.path.join(ROOT, "build", "guides")
OUT = os.path.join(ROOT, "docs", "art", "guides")
WHITE = (255, 255, 255)

# 调色（与 scripts/render/Pix.lua 一致）
INK = (30, 20, 18)
WOOD = [(52, 33, 26), (84, 54, 38), (122, 78, 50), (162, 108, 66), (204, 150, 96)]
CREAM, PAPER, PAPER_DK = (255, 247, 226), (246, 232, 200), (222, 198, 152)
GOLD, GOLD_HI, AMBER = (255, 206, 64), (255, 244, 170), (255, 198, 92)
TEXT_DK, RED = (70, 44, 30), (226, 80, 64)
WALLPAPER, WALLPAPER_HI = (58, 92, 80), (68, 106, 92)
FLOOR_A, FLOOR_B, FLOOR_LN = (190, 138, 90), (176, 126, 82), (142, 96, 62)
RUG, RUG_HI, RUG_EDGE = (156, 64, 60), (196, 92, 74), (228, 182, 98)
WALL, WALL_HI, WALL_DK = (108, 70, 50), (138, 94, 66), (72, 46, 34)
SKY, SKY_HI = (150, 206, 236), (214, 240, 252)
QCOL = [(150, 150, 150), (184, 140, 92), (92, 164, 236), (182, 110, 244), (255, 196, 48)]


def raster(name, scale):
    rp.DIR, rp.S = SRC, scale
    return Image.open(rp.render(name)).convert("RGB")


class Px:
    """按「格子像素」画小图，最后最近邻放大。"""

    def __init__(self, w, h, bg=WHITE):
        self.im = Image.new("RGB", (w, h), bg)
        self.d = ImageDraw.Draw(self.im)

    def r(self, x, y, w, h, c, a=255):
        if w <= 0 or h <= 0:
            return
        if a >= 255:
            self.d.rectangle([x, y, x + w - 1, y + h - 1], fill=c)
            return
        for yy in range(y, y + h):
            for xx in range(x, x + w):
                o = self.im.getpixel((xx, yy))
                k = a / 255
                self.im.putpixel((xx, yy), tuple(int(o[i] * (1 - k) + c[i] * k) for i in range(3)))


def place(sheet, img, cols, rows, idx, occupy=0.75, integer=True):
    """把 img 放进第 idx 格（0 起，行优先），等比放大到格子的 occupy，居中。"""
    cw, ch = sheet.width // cols, sheet.height // rows
    k = min(cw * occupy / img.width, ch * occupy / img.height)
    if integer and k >= 1:
        k = int(k)
    w, h = max(1, round(img.width * k)), max(1, round(img.height * k))
    big = img.resize((w, h), Image.NEAREST)
    col, row = idx % cols, idx // cols
    sheet.paste(big, (col * cw + (cw - w) // 2, row * ch + (ch - h) // 2))


def save(img, name):
    path = os.path.join(OUT, name + ".png")
    img.save(path)
    print("guide", os.path.relpath(path, ROOT), img.size)


# ---------------------------------------------------------------- 场景背景（世界像素 80×124）
def guide_bg():
    p = Px(80, 124)
    oy = 12                                   # 世界 y=-12 → 图 y=0
    p.r(0, 0, 80, 20, WALLPAPER)
    for x in range(1, 80, 4):
        p.r(x, 0, 1, 14, WALLPAPER_HI)
    p.r(0, 2 + oy, 80, 6, WOOD[2])
    p.r(0, 2 + oy, 80, 1, WOOD[3])
    for x in range(0, 80, 10):
        p.r(x, 3 + oy, 1, 5, WOOD[1])
    p.r(0, 7 + oy, 80, 1, WOOD[0])
    # 地板
    p.r(0, 8 + oy, 80, 96, FLOOR_A)
    for k in range(24):
        y = 8 + k * 4 + oy
        if k % 2 == 1:
            p.r(0, y, 80, 4, FLOOR_B)
        p.r(0, y + 3, 80, 1, FLOOR_LN, 150)
        off = (k % 2) * 4 + ((k // 2) % 2) * 2
        for x in range(off, 80, 8):
            p.r(x, y, 1, 3, FLOOR_LN, 150)
    p.r(0, 8 + oy, 1, 96, WOOD[0])
    p.r(79, 8 + oy, 1, 96, WOOD[0])
    p.r(0, 8 + oy, 80, 1, INK, 70)
    # 阅读区地毯
    rx, ry, rw, rh = 43, 36 + oy, 34, 32
    p.r(rx, ry, rw, rh, RUG_EDGE)
    p.r(rx + 1, ry + 1, rw - 2, rh - 2, RUG)
    for x in range(rx + 3, rx + rw - 3, 4):
        p.r(x, ry + 2, 2, 1, RUG_HI)
        p.r(x, ry + rh - 3, 2, 1, RUG_HI)
    p.r(rx + 3, ry + 4, rw - 6, 1, RUG_EDGE, 120)
    p.r(rx + 3, ry + rh - 5, rw - 6, 1, RUG_EDGE, 120)
    # 门垫 + 前墙 + 门框
    p.r(32, 104 + oy, 16, 8, FLOOR_A)
    p.r(33, 106 + oy, 14, 5, RUG)
    p.r(34, 107 + oy, 12, 3, RUG_HI)
    for x0 in (0, 48):
        p.r(x0, 104 + oy, 32, 8, WALL)
        p.r(x0, 104 + oy, 32, 1, WALL_HI)
        for x in range(x0 + 2, x0 + 31, 6):
            p.r(x, 106 + oy, 4, 1, WALL_DK)
    p.r(31, 102 + oy, 2, 10, WOOD[1])
    p.r(47, 102 + oy, 2, 10, WOOD[1])
    p.r(31, 102 + oy, 18, 1, WOOD[2])
    # 放进 1024×1536（2:3）：12 倍 = 960×1488，四周留 32/24 的砖墙色
    canvas = Image.new("RGB", (1024, 1536), WOOD[0])
    canvas.paste(p.im.resize((960, 1488), Image.NEAREST), (32, 24))
    save(canvas, "G_bg")


# ---------------------------------------------------------------- 家具宫格
def crops():
    rects = {}
    for ln in open(os.path.join(SRC, "rects.txt"), encoding="utf-8"):
        k, *v = ln.split()
        rects[k] = [int(t) for t in v]
    furn = raster("furn", 1)
    out = {}
    for k, v in rects.items():
        if k == "zoom" or k.endswith("_mask"):
            continue
        x, y, w, h = v
        im = furn.crop((x, y, x + w, y + h))
        m = rects.get(k + "_mask")
        if m:
            ImageDraw.Draw(im).rectangle([m[0] - x, m[1] - y, m[0] - x + m[2] - 1, m[1] - y + m[3] - 1], fill=WHITE)
        z = rects["zoom"][0]
        out[k] = im.resize((w // z, h // z), Image.NEAREST)      # 回到世界像素
    return out


def guide_sign():
    p = Px(88, 34)
    p.r(14, 0, 2, 8, INK)
    p.r(72, 0, 2, 8, INK)
    x, y, w, h = 0, 6, 88, 26
    p.r(x + 1, y, w - 2, h, INK)
    p.r(x, y + 1, w, h - 2, INK)
    p.r(x + 1, y + 1, w - 2, h - 2, WOOD[1])
    p.r(x + 2, y + 1, w - 4, 1, WOOD[3])
    p.r(x + 2, y + 2, w - 4, h - 4, INK)
    p.r(x + 3, y + 3, w - 6, h - 6, WOOD[3])
    p.r(x + 3, y + h - 4, w - 6, 1, WOOD[2])
    return p.im


def guide_window():
    p = Px(8, 14)
    p.r(0, 0, 8, 14, INK)
    p.r(1, 1, 6, 12, CREAM)
    p.r(2, 2, 4, 10, SKY)
    p.r(2, 2, 4, 1, SKY_HI)
    p.r(4, 2, 1, 10, CREAM)
    p.r(2, 6, 4, 1, CREAM)
    p.r(0, 13, 8, 1, WOOD[4])
    return p.im


def guide_clock():
    p = Px(7, 7)
    p.r(0, 0, 7, 7, INK)
    p.r(1, 1, 5, 5, CREAM)
    p.r(3, 1, 1, 3, TEXT_DK)
    p.r(3, 3, 2, 1, RED)
    return p.im


def guide_scene_sheets():
    c = crops()
    s1 = Image.new("RGB", (1024, 1024), WHITE)
    order = ["shelf", "shelf_locked", "counter", "bar", "juicer_base", "juicer_jar", "table", "chair"]
    for i, k in enumerate(order):
        place(s1, c[k], 3, 3, i)
    place(s1, guide_sign(), 3, 3, 8)
    save(s1, "G_S1_furniture")
    s2 = Image.new("RGB", (1024, 1024), WHITE)
    place(s2, guide_window(), 2, 2, 0)
    place(s2, guide_clock(), 2, 2, 1)
    place(s2, c["plant"], 2, 2, 2)
    save(s2, "G_S2_wall")


# ---------------------------------------------------------------- 卡牌（3×2，1536×1024）
CARD_W, CARD_H = 106, 166
TAG = (25, 6, 56, 16)
WINDOW = (17, 26, 72, 96)
TITLE = (12, 126, 82, 34)


def card_img(q):
    p = Px(CARD_W, CARD_H)
    p.r(0, 0, CARD_W, CARD_H, INK)
    if q == 0:
        p.r(2, 2, CARD_W - 4, CARD_H - 4, WOOD[2])
        for k, (x, y, w, h) in enumerate([(5, 5, CARD_W - 10, 1), (5, CARD_H - 6, CARD_W - 10, 1),
                                          (5, 5, 1, CARD_H - 10), (CARD_W - 6, 5, 1, CARD_H - 10)]):
            p.r(x, y, w, h, GOLD)
        cx, cy = CARD_W // 2, CARD_H // 2
        for k in range(12):
            p.r(cx - k, cy - 12 + k, 2 * k + 1, 1, GOLD)
            p.r(cx - k, cy + 12 - k, 2 * k + 1, 1, GOLD)
        p.r(cx - 3, cy - 3, 7, 7, GOLD_HI)
        return p.im
    qc = QCOL[q - 1]
    p.r(2, 2, CARD_W - 4, CARD_H - 4, qc)
    p.r(5, 5, CARD_W - 10, CARD_H - 10, INK)
    p.r(6, 6, CARD_W - 12, CARD_H - 12, PAPER)
    p.r(*TAG, qc)
    x, y, w, h = WINDOW
    p.r(x - 1, y - 1, w + 2, h + 2, INK)
    p.r(x, y, w, h, (200, 200, 200))
    for k in range(0, h, 2):           # 斜线：表示「封面放这里、会被挖空」
        xx = x + int(k * w / h)
        p.r(xx, y + k, 2, 2, (160, 160, 160))
        p.r(x + w - 2 - int(k * w / h), y + k, 2, 2, (160, 160, 160))
    p.r(*TITLE, PAPER_DK)
    if q == 5:
        for (x, y) in [(2, 2), (CARD_W - 10, 2), (2, CARD_H - 10), (CARD_W - 10, CARD_H - 10)]:
            p.r(x, y, 8, 8, GOLD_HI)
    return p.im


def guide_cards():
    s = Image.new("RGB", (1536, 1024), WHITE)
    for i in range(6):
        place(s, card_img(i), 3, 2, i, occupy=0.76, integer=False)
    save(s, "G_K_cards")


# ---------------------------------------------------------------- UI 宫格（最终贴图尺寸画好，裁出来放大）
U1 = ["ui_panel", "ui_pill", "ui_cell", "ui_cell_sel", "ui_inset", "bubble", "ui_toast", "ui_nav", "ui_banner"]
U2 = ["ui_btn_normal", "ui_btn_primary", "ui_btn_danger", "ui_btn_disabled", "ui_toggle_on", "ui_toggle_off",
      "ui_dot", "ui_close"]


def guide_ui():
    im = raster("ui", 1)
    rects = {}
    for ln in open(os.path.join(SRC, "ui_rects.txt"), encoding="utf-8"):
        k, *v = ln.split()
        x, y, w, h = (int(t) for t in v)
        rects[k] = im.crop((x, y, x + w, y + h))
    for name, items in (("G_U1_frames", U1), ("G_U2_buttons", U2)):
        s = Image.new("RGB", (1024, 1024), WHITE)
        for i, k in enumerate(items):
            place(s, rects[k], 3, 3, i)
        save(s, name)


def main():
    os.makedirs(OUT, exist_ok=True)
    guide_bg()
    guide_scene_sheets()
    for n in ("I1", "I2", "I3"):
        save(raster(n, 1), "G_" + n + "_icons")
    guide_ui()
    save(raster("B", 1), "G_B_boxes")
    guide_cards()


if __name__ == "__main__":
    main()
