#!/usr/bin/env python3
"""裁剪 Fusion Pixel 字体：GB2312 一级汉字 + ASCII + 常用标点 + 代码里出现的所有字符。新增文案后重新运行。"""
import os, glob
from fontTools import subset
from fontTools.ttLib import TTFont

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SRC = os.path.join(ROOT, "art", "fonts", "fusion-pixel-full.ttf")
DST = os.path.join(ROOT, "assets", "Fonts", "FusionPixel12.ttf")

chars = set(chr(c) for c in range(0x20, 0x7f))
for hi in range(0xB0, 0xD8):                       # GB2312 一级汉字
    for lo in range(0xA1, 0xFF):
        try:
            chars.add(bytes([hi, lo]).decode("gb2312"))
        except UnicodeDecodeError:
            pass
for hi in (0xA1, 0xA3):                            # 全角标点
    for lo in range(0xA1, 0xFF):
        try:
            chars.add(bytes([hi, lo]).decode("gb2312"))
        except UnicodeDecodeError:
            pass
chars |= set("¥·…—“”‘’《》【】、，。！？：；（）")
for path in glob.glob(os.path.join(ROOT, "scripts", "**", "*.lua"), recursive=True):
    norm = path.replace("\\", "/")
    if "/book_texts/" in norm:
        continue
    chars |= set(open(path, encoding="utf-8").read())
cmap = TTFont(SRC).getBestCmap()
keep = sorted(c for c in chars if ord(c) in cmap)
missing = sorted(c for c in chars if ord(c) not in cmap and ord(c) > 0x7f and not c.isspace())
os.makedirs(os.path.dirname(DST), exist_ok=True)
opts = subset.Options()
opts.layout_features = []
opts.name_IDs = ["*"]
opts.notdef_outline = True
font = TTFont(SRC)
sub = subset.Subsetter(opts)
sub.populate(unicodes=[ord(c) for c in keep])
sub.subset(font)
font.save(DST)
print(f"保留 {len(keep)} 个字符，输出 {DST}（{os.path.getsize(DST) // 1024} KB）")
if missing:
    print("字体里没有的字符（会显示为方块，请避免使用）:", "".join(missing[:80]))
