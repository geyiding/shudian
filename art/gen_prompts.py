#!/usr/bin/env python3
"""根据 art/assets.json 生成 docs/出图提示词.md（格位 ↔ 文件对照与切图配置永远一致）。

改了 assets.json（加图、改尺寸、改描述）后重新运行：python3 art/gen_prompts.py
"""
import json
import os

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
A = json.load(open(os.path.join(ROOT, "art", "assets.json"), encoding="utf-8"))
OUT = os.path.join(ROOT, "docs", "出图提示词.md")
RES = A["resDir"] + A["resPrefix"]

# ---------------------------------------------------------------- Style Bible 锚句（每条提示词开头都带上）
ANCHOR = {
    "scene": (
        "高精度像素画（hi-bit pixel art）游戏素材，3/4 俯视视角（略带正面），1 像素深棕描边（#1E1412，不用纯黑），"
        "左上方暖色主光，顶部 1 像素高光、底部 1 像素暗边，少量有序抖动，无抗锯齿，大色块平涂；"
        "「暖灯旧书店」配色：胡桃木（#34211A #543626 #7A4E32 #A26C42 #CC9660）、米黄纸（#F6E8C8 #FFF7E2）、"
        "琥珀灯光（#FFC65C #D68234）、墨绿墙纸（#3A5C50）、薄荷绿（#52B2A6），温暖治愈",
        "hi-bit pixel art game asset, 3/4 top-down view with a slight front tilt, crisp 1px dark brown outline "
        "(#1E1412, never pure black), warm key light from the top-left, 1px top highlight and 1px bottom shade, "
        "minimal ordered dithering, no anti-aliasing, flat color clusters, cozy warm-lamp vintage bookstore palette: "
        "walnut wood (#34211A #543626 #7A4E32 #A26C42 #CC9660), cream paper (#F6E8C8 #FFF7E2), amber lamp light "
        "(#FFC65C #D68234), deep green wallpaper (#3A5C50), mint teal (#52B2A6), warm and healing mood",
    ),
    "ui": (
        "高精度像素画（hi-bit pixel art）游戏 UI 素材，正视图（UI 元素正对镜头），1 像素深棕描边（#1E1412），"
        "左上暖光，顶部 1 像素高光、底部 1 像素暗边，无抗锯齿，大色块平涂，中间区域平涂无花纹（方便拉伸）；"
        "配色：胡桃木（#34211A #543626 #7A4E32 #A26C42 #CC9660）、米黄纸（#F6E8C8 #FFF7E2）、琥珀（#FFC65C #D68234）",
        "hi-bit pixel art game UI element, front orthographic view facing the camera, crisp 1px dark brown outline "
        "(#1E1412), warm light from the top-left, 1px top highlight and 1px bottom shade, no anti-aliasing, flat color "
        "clusters, flat plain center area with no pattern (it will be stretched), palette: walnut wood (#34211A #543626 "
        "#7A4E32 #A26C42 #CC9660), cream paper (#F6E8C8 #FFF7E2), amber (#FFC65C #D68234)",
    ),
    "icon": (
        "像素图标（pixel art icon），正视图，每个图标按 24×24 像素网格设计，粗壮简洁的剪影，1 像素深棕描边（#1E1412），"
        "每个图标 2~4 个主色 + 1 个高光色，左上高光，无抗锯齿，缩到 12 像素仍能认出；暖色复古游戏风",
        "pixel art icon, front view, each icon designed on a 24x24 pixel grid, bold simple silhouette, crisp 1px dark "
        "brown outline (#1E1412), 2-4 main colors plus one highlight per icon, highlight at the top-left, no "
        "anti-aliasing, still readable when downscaled to 12 pixels, warm retro game style",
    ),
    "art": (
        "温暖治愈的绘本插画风，水粉厚涂质感、可见柔和笔触，干净的深棕色线稿（#1E1412），左上暖光 + 柔和琥珀色边缘光，"
        "复古低饱和色调 + 一个主题强调色，细腻纸张肌理，精致但不写实",
        "cozy storybook illustration, gouache painting with soft visible brush strokes, clean dark-brown line art "
        "(#1E1412), warm key light from the top-left with a gentle amber rim light, muted vintage palette with one "
        "accent color, subtle paper grain, refined but not photorealistic, warm healing mood",
    ),
    "uiart": (
        "精致的休闲手游 UI 素材（非像素画），正视图正对镜头，圆润厚实的造型，柔和渐变 + 顶部内高光 + 底部加深的厚度感，"
        "干净的深棕色描边（#3A2418，粗细均匀），材质：暖胡桃木、奶油色纸、拉丝黄铜、琥珀金、酒红丝绒；明亮、温暖、治愈的书店主题；"
        "高清矢量感带一点手绘质感；中间区域纯平无花纹（游戏用九宫格拉伸），边角装饰只放在四角和四边",
        "polished casual mobile game UI asset (not pixel art), front orthographic view facing the camera, chunky rounded "
        "shapes, soft gradients with a top inner highlight and a darker thick bottom edge, clean dark brown outline "
        "(#3A2418) of even weight, materials: warm walnut wood, cream paper, brushed brass, amber gold, burgundy velvet; "
        "bright, warm and cozy bookstore theme; crisp vector-like look with a light hand-painted touch; flat plain center "
        "with no pattern (9-slice stretched in game), ornaments only on the corners and edges",
    ),
    "iconart": (
        "精致的休闲手游图标（非像素画），正视图，圆润饱满的造型，柔和渐变 + 左上高光，干净的深棕色描边（#3A2418），"
        "色彩明亮饱和但温暖，剪影清晰，缩到 24 像素仍能一眼认出；暖色书店主题",
        "polished casual mobile game icon (not pixel art), front view, chunky rounded shapes, soft gradients with a "
        "top-left highlight, clean dark brown outline (#3A2418), bright saturated but warm colors, clear silhouette that "
        "still reads at 24 pixels, warm bookstore theme",
    ),
}

NEG = {
    "pixel": "blurry, anti-aliasing, soft gradient, photorealistic, 3D render, smooth shading, painterly, noise, "
             "jpeg artifacts, text, letters, numbers, watermark, logo, signature, grid lines, dividing lines, borders, "
             "frames around cells, drop shadow, cast shadow, cropped, touching the edges, overlapping objects, "
             "extra objects, people",
    "uiart": "pixel art, pixelated, blocky, jagged edges, photorealistic, 3D render, CGI, harsh contrast, neon colors, "
             "text, letters, numbers, watermark, logo, signature, grid lines, dividing lines, frames around cells, "
             "drop shadow, cast shadow, outer glow, cropped, touching the edges, overlapping objects, busy pattern in the "
             "center",
    "art": "photorealistic, 3D render, CGI, harsh contrast, neon colors, text, letters, numbers, watermark, logo, "
           "signature, grid lines, dividing lines, borders, frames around cells, drop shadow, cast shadow, cropped, "
           "touching the edges, overlapping objects, deformed, extra limbs, bad hands",
}

STRENGTH = {"S1": "0.5~0.65", "S2": "0.5~0.65", "U1": "0.5~0.6", "U2": "0.5~0.6", "I1": "0.55~0.7",
            "I2": "0.55~0.7", "I3": "0.55~0.7", "B": "0.7~0.8（只借位置和大小）", "K": "0.5~0.6（窗口位置必须保住）"}
CANVAS = {"1:1": "1:1（≥1024×1024，能出 2048×2048 更好）", "3:2": "3:2（≥1536×1024，能出 3072×2048 更好）",
          "2:3": "2:3（1024×1536）"}

EXTRA = {
    "S1": ("所有家具同一个视角、同一个光照、同一套木色；书架隔层里不要放书（书由游戏画）",
           "all furniture shares the same view angle, lighting and wood colors; keep the bookshelf compartments empty"),
    "S2": ("窗户玻璃画成纯色平涂（游戏会盖上随时间变化的天空），挂钟不画指针（指针由游戏画）",
           "window glass as flat solid color (the game paints a time-of-day sky over it), clock without hands"),
    "U1": ("每个框的边角花纹只放在四角和四边，中间大面积平涂（游戏用九宫格拉伸）",
           "decoration only on the corners and edges of each frame, large flat center (9-slice stretched in game)"),
    "U2": ("四个按钮造型完全相同、只换颜色；按钮正面平涂，不写字", "the four buttons have identical shape and only differ "
           "in color; flat button faces with no text"),
    "I1": ("九个图标同一套描边粗细和高光方向", "all nine icons share the same outline weight and highlight direction"),
    "I2": ("九个图标同一套描边粗细和高光方向", "all nine icons share the same outline weight and highlight direction"),
    "I3": ("三个图标同一套描边粗细和高光方向；第 2 行第 2 格留空（纯白）", "the three icons share the same outline "
           "weight and highlight direction; leave row 2 column 2 empty (pure white)"),
    "B": ("三个盒子都是正面略俯视、立放；盖子是一条水平直线分开的独立部件，约占盒子高度上部 35~40%；第 2 行第 2 格留空（纯白）",
          "all three boxes front view slightly from above, standing upright; the lid is a separate part divided by a "
          "straight horizontal seam and takes the top 35-40% of the box height; leave row 2 column 2 empty (pure white)"),
    "K": ("每张卡都是正对镜头的竖长方形（宽:高≈2:3.1），六张版式完全一致：顶部居中一块空白小标签牌；中部一块大窗口，"
          "窗口里平涂中灰色（#808080）、四周一圈深色内框；底部一块宽的米白空白铭牌。只换材质，不换版式",
          "each card is a flat front-facing portrait rectangle (width:height about 2:3.1) with an identical layout: a "
          "small blank tag plate at the top center; a large window in the middle filled with flat mid grey (#808080) "
          "and surrounded by a dark inner border; a wide blank cream name plate at the bottom. Only the material "
          "changes, never the layout"),
    "D": ("都是贴在书封上的小装饰，正面平视", "small decorations to be placed on a book cover, flat front view"),
    "C": ("每格是一张正对镜头的竖版书封（3:4），满版插画、封面内没有白边，不画书脊、不做 3D 立体书效果；"
          "四本同一类别，画风和强调色统一",
          "each cell is one flat front-facing portrait book cover (3:4), full-bleed illustration with no white margin "
          "inside the cover, no spine, no 3D book mockup; the four covers are the same genre with a consistent style "
          "and accent color"),
    "S3": ("所有家具与现有店内家具同一个视角、同一个光照；展柜和书桌上不要放书（书由游戏画），玻璃平涂",
           "same view angle and lighting as the existing shop furniture; keep the display cabinet and the table empty "
           "(books are drawn by the game), flat glass"),
    "U4": ("每个框的花纹只放在四角和四边，中间大面积纯平（游戏用九宫格拉伸）；同一套描边粗细、同一套木色和金色",
           "ornaments only on the corners and edges of each frame, large flat center (9-slice stretched in game); all "
           "pieces share the same outline weight, wood color and gold color"),
    "U5": ("四个长按钮造型完全相同、只换颜色；按钮正面平整、不写字", "the four long buttons have identical shape and only "
           "differ in color; flat button faces with no text"),
    "I5": ("九个图标同一套描边粗细、同一个高光方向、同样的饱满程度", "all nine icons share the same outline weight, highlight "
           "direction and level of chunkiness"),
    "I6": ("九个图标同一套描边粗细、同一个高光方向、同样的饱满程度", "all nine icons share the same outline weight, highlight "
           "direction and level of chunkiness"),
    "K2": ("这些是拼在书封上的材质件，正面平视；第 3 行第 3 格留空（纯白）",
           "these are material pieces composited onto a book cover, flat front view; leave row 3 column 3 empty (pure "
           "white)"),
}
GENRE_ACCENT = {"C1": ("小说", "#D65246 砖红", "brick red #D65246"), "C2": ("漫画", "#F69C34 橘橙", "tangerine #F69C34"),
                "C3": ("科普", "#52B060 叶绿", "leaf green #52B060"), "C4": ("历史", "#96623E 赭石", "ochre #96623E"),
                "C5": ("诗歌", "#46AABA 湖蓝", "lake blue #46AABA")}


def anti(rows, cols):
    cn = (f"严格按 {rows} 行 {cols} 列排布，按上面逐格指定的位置放置；每个主体在自己的格子里居中、占格子 72~78%，"
          "不碰格子边缘，主体之间留足白色间隔；无网格线、无分隔框、无边框、格子周围无框，纯平白色背景（#FFFFFF），"
          "无投影、无落地阴影，无文字、无数字")
    en = (f"strict {rows}x{cols} grid layout ({rows} rows, {cols} columns), each subject placed exactly in its listed "
          "cell; each subject centered in its own cell and occupying 72-78% of the cell, not touching the cell edges, "
          "generous white space between subjects; no grid lines, no dividing boxes, no borders, no frames around "
          "cells, pure flat solid white background (#FFFFFF), no drop shadow, no cast shadow, no text, no numbers")
    return cn, en


def out_of(sheet, c):
    if c.get("icon"):
        idx = icon_index[c["name"]]
        return " / ".join(f"`{RES}icons/icons_{s}.png` 第 {idx + 1} 个" for s in A["classes"]["icon"]["sizes"]), \
            "12 / 24 / 36"
    if c.get("split"):
        sp = c["split"]
        h = c["size"][1]
        return (f"`{RES}{sp['top']['out']}`（上 {sp['at']} 行）+ `{RES}{sp['bottom']['out']}`（下 {h - sp['at']} 行）",
                f"{c['size'][0]}×{c['size'][1]}")
    return f"`{RES}{c['out']}`", f"{c['size'][0]}×{c['size'][1]}"


icon_index = {}
for sh in A["sheets"]:
    for c in sh["cells"]:
        if c.get("icon"):
            icon_index[c["name"]] = len(icon_index)


def sheet_block(sh):
    cols, rows = sh["grid"]
    cls = sh["class"]
    style = "scene" if cls == "scene" else cls
    a_cn, a_en = ANCHOR[style]
    key = "C" if sh["id"].startswith("C") else sh["id"]
    x_cn, x_en = EXTRA[key]
    L = []
    L.append(f"### {sh['id']} · {sh['title']}（{rows} 行 × {cols} 列）\n")
    L.append(f"- 画布：{CANVAS[sh['ratio']]}")
    if sh.get("guide"):
        L.append(f"- 参考图：`{sh['guide']}`（图生图 / 垫图，重绘强度 {STRENGTH.get(sh['id'], '0.5~0.65')}；"
                 "工具不支持参考图就只用文字）")
    else:
        L.append("- 参考图：无（纯文字生成）")
    L.append(f"- 出图后存为：`{A['srcDir']}{sh['src']}`\n")
    cells_cn, cells_en = [], []
    for c in sh["cells"]:
        r, col = c["cell"]
        if c.get("empty"):
            cells_cn.append(f"第{r}行第{col}格：留空（纯白）")
            cells_en.append(f"row {r} column {col}: empty (pure white)")
        else:
            cells_cn.append(f"第{r}行第{col}格：{c['prompt_cn']}")
            cells_en.append(f"row {r} column {col}: {c['prompt_en']}")
    t_cn, t_en = anti(rows, cols)
    if key == "C":
        g, acc_cn, acc_en = GENRE_ACCENT[sh["id"]]
        x_cn += f"；本组强调色 {acc_cn}"
        x_en += f"; accent color of this set: {acc_en}"
    L.append("**正向（中文）**\n")
    L.append("```text")
    L.append(a_cn + "。")
    L.append(f"一张 {rows} 行 {cols} 列的素材表：")
    L.extend(cells_cn)
    L.append(x_cn + "。")
    L.append(t_cn + "。")
    L.append("```\n")
    L.append("**Prompt（English）**\n")
    L.append("```text")
    L.append(a_en + ".")
    L.append(f"A {rows}x{cols} asset sheet:")
    L.extend(c + ";" for c in cells_en)
    L.append(x_en + ".")
    L.append(t_en + ".")
    L.append("```\n")
    L.append("**负向 Negative**\n")
    L.append("```text")
    L.append(NEG["uiart"] if cls in ("uiart", "iconart") else NEG["art" if cls == "art" else "pixel"])
    L.append("```\n")
    L.append("| 格位 | 内容 | 切图输出 | 最终尺寸（贴图像素） |")
    L.append("|---|---|---|---|")
    for c in sh["cells"]:
        r, col = c["cell"]
        if c.get("empty"):
            L.append(f"| 第{r}行第{col}格 | 留空 | — | — |")
            continue
        o, size = out_of(sh, c)
        label = c.get("desc") or c["prompt_cn"].split("：")[0].split("，")[0]
        if c.get("meta", {}).get("title"):
            label = c["meta"]["title"]
        L.append(f"| 第{r}行第{col}格 | {label}（`{c['name']}`） | {o} | {size} |")
    L.append("")
    return "\n".join(L)


def single_block(s, idx, title, strength, extra_cn, extra_en):
    a_cn, a_en = ANCHOR[s["class"]]
    L = [f"### {idx} · {title}（单图）\n"]
    L.append(f"- 画布：{CANVAS[s['ratio']]}")
    if s.get("guide"):
        L.append(f"- 参考图：`{s['guide']}`（图生图，重绘强度 {strength}）")
    L.append(f"- 出图后存为：`{A['srcDir']}{s['src']}` → 切图输出 `{RES}{s['out']}`（{s['size'][0]}×{s['size'][1]}）\n")
    L.append("**正向（中文）**\n\n```text")
    L.append(f"{a_cn}。{s['prompt_cn']}。{extra_cn}")
    L.append("```\n\n**Prompt（English）**\n\n```text")
    L.append(f"{a_en}. {s['prompt_en']}. {extra_en}")
    L.append("```\n\n**负向 Negative**\n\n```text")
    L.append(NEG["pixel"].replace("people", "people, furniture, windows, clock").replace(", frames around cells", ""))
    L.append("```\n")
    return "\n".join(L)


HEAD = """# 拾页书店 · 出图提示词

> 本文由 `python3 art/gen_prompts.py` 根据 `art/assets.json` 生成，**请改 assets.json 再重新生成，不要手改本文**。
> 落地实现（切图、引擎接入、逐函数替换）见《[贴图落地方案](贴图落地方案.md)》。

## 0. 怎么用

1. **先锁 Style Bible（第 1 节）**：所有提示词开头都已经带上对应的风格锚句，不要删。
2. **按表出图**：每一节是一张图。宫格图里每个格子放什么、最后切成哪个文件，都写在该节末尾的对照表里。
3. **带参考图**：`docs/art/guides/G_*.png` 是用现在程序画的版本排好的「参考底图」，格位、比例和最终贴图一一对应。
   工具支持图生图 / 垫图时一定带上它，位置和轮廓才对得上（重绘强度见每节）。
4. **存原图**：生成满意的图按每节写的文件名存进 `art/src/`，然后运行切图工具（落地方案第 4 节），
   看 `build/slice_report.png` 检查切出来的效果。
5. **小件一律宫格**：2~4 件用 2×2，5~6 件用 3×2，7~9 件用 3×3，超过 9 件先排满 3×3 再用最小宫格装剩下的。
   全屏背景、无缝纹理才用单图。书封虽然是大插画，也按类别 4 本一张 2×2，保证同类画风一致。
6. **防粘连硬条款**（已写进每条宫格提示词末尾，不能删）：严格行列、逐格指定；主体居中占格子 72~78% 不贴边；
   无网格线、无分隔框、无边框、纯白底 #FFFFFF、无投影、无文字无数字。
7. **贴图里永远不要文字**：店名、书名、价格、品质标签全部由游戏用像素字体现画。

### 生成后自检（每张都过一遍）

- [ ] 行列数和对照表一致，每个格子的内容在对的位置；留空的格子是纯白
- [ ] 背景纯白、干净；主体之间不粘连、不贴格子边
- [ ] 没有任何文字、数字、水印、签名
- [ ] 像素类（场景 / UI / 图标）放大看是方块像素、描边连续，没有糊边和渐变
- [ ] 卡框：中间灰色窗口完整、四周有深色内框；六张卡版式一致
- [ ] 书封：满版、封面内无白边、无书名字样；四本风格统一
- [ ] 盲盒：盖子和盒身之间是一条水平分界线

## 1. Style Bible（锁定）

| 项 | 规定 |
|---|---|
| 世界观 | 开在老街拐角的小书店；暖木、米黄纸、琥珀灯光、墨绿墙纸；傍晚会亮起串灯 |
| 光照 | 主光固定在**左上**，暖色；阴影偏暖棕，不偏灰蓝（夜景除外） |
| 描边 | 深棕 `#1E1412`，不用纯黑；像素类 1 像素，立绘类干净线稿 |
| 主色 | 胡桃木 `#34211A #543626 #7A4E32 #A26C42 #CC9660` · 米黄纸 `#F6E8C8 #DEC698 #FFF7E2` · 琥珀 `#FFC65C #D68234 #FFD68C` · 墨绿 `#3A5C50` · 薄荷 `#52B2A6 #2C7874` |
| 品质色 | 只用在书 / 卡框上：盗版 `#969696` · 二手 `#B88C5C` · 平装 `#5CA4EC` · 精装 `#B66EF4` · 签名 `#FFC430` |
| 类别色 | 小说 `#D65246` · 漫画 `#F69C34` · 科普 `#52B060` · 历史 `#96623E` · 诗歌 `#46AABA` |

三种画风（同一世界观、同一光照、同一描边色）：

| 画风 | 用在 | 中文锚句 | English anchor |
|---|---|---|---|
| A 场景像素 | 背景、家具、墙面小件 | {scene_cn} | {scene_en} |
| B UI 像素 | 面板、按钮、格子 | {ui_cn} | {ui_en} |
| C 像素图标 | 全部 UI 图标 | {icon_cn} | {icon_en} |
| D 立绘 | 书封、卡框、盲盒、贴花、宣传图 | {art_cn} | {art_en} |
"""

PROMO = """## 6. 宣传三件套（不进游戏包）

### 6.1 1:1 九宫格头像（3 行 × 3 列）

- 画布：1:1（2048×2048）；画风 D 立绘，Q 版半身头像；每格主体占格子 **65~80%**
- 出图后存为：`art/promo/avatar_sheet.png`，按格切成 `art/promo/avatar_r{{行}}c{{列}}.png`

| 格位 | 主体 | 表情 / 动作 | 道具 / 细节 |
|---|---|---|---|
| 第1行第1格 | 店主（棕发青年，绿色围裙） | 微笑，抱着一摞书 | 围裙口袋插着书签 |
| 第1行第2格 | 店员（蓝衣、围裙） | 眨眼，单手托一杯橙汁 | 杯子插红吸管 |
| 第1行第3格 | 学生顾客（双肩包、圆眼镜） | 惊喜，双手捧着一本漫画 | 书封有速度线 |
| 第2行第1格 | 上班族（衬衫、松开的领带） | 放松地靠着，喝葡萄汁 | 腿上摊着一本书 |
| 第2行第2格 | 典藏盲盒（主视觉） | 盖子弹开，金光四射 | 三张卡片飞出 |
| 第2行第3格 | 书虫收藏家（白发老先生、圆眼镜） | 举放大镜，眼睛发亮 | 手里一本金框签名书 |
| 第3行第1格 | 果汁机 | 刀片转动，果块翻滚 | 柠檬、橙子、西瓜块飞起 |
| 第3行第2格 | 限量签名版书 | 金框闪光、签名笔迹 | 火漆印、金色碎屑 |
| 第3行第3格 | 窗边阅读座 | 台灯亮着 | 一杯葡萄汁 + 摊开的书 + 串灯 |

**正向（中文）**

```text
{art_cn}。Q 版半身头像九宫格，3 行 3 列：第1行第1格 棕发青年店主系绿色围裙，微笑抱着一摞书；第1行第2格 蓝衣围裙店员眨眼，单手托一杯插红吸管的橙汁；第1行第3格 背双肩包戴圆眼镜的学生，惊喜地双手捧着一本漫画；第2行第1格 穿衬衫松开领带的上班族放松地喝葡萄汁，腿上摊着一本书；第2行第2格 典藏盲盒盖子弹开、金光四射、三张卡片飞出；第2行第3格 白发圆眼镜的老收藏家举着放大镜、眼睛发亮，手里一本金框签名书；第3行第1格 果汁机刀片飞转，柠檬橙子西瓜块飞起；第3行第2格 一本金框闪光的限量签名书，火漆印和金色碎屑；第3行第3格 窗边阅读座，台灯亮着，一杯葡萄汁、摊开的书、上方一串暖色灯泡。每个主体在自己的格子里居中、占格子 65~80%，不碰格子边缘，主体之间留足白色间隔；无网格线、无分隔框、无边框、格子周围无框，纯平白色背景（#FFFFFF），无投影、无落地阴影，无文字、无数字。
```

**Prompt（English）**

```text
{art_en}. A 3x3 sheet of chibi half-body avatars: row 1 column 1, a young brown-haired bookstore owner in a green apron smiling and hugging a stack of books; row 1 column 2, a clerk in blue with an apron winking and holding a glass of orange juice with a red straw; row 1 column 3, a student with a backpack and round glasses joyfully holding a comic book with both hands; row 2 column 1, an office worker in a shirt with a loosened tie relaxing with a glass of grape juice, an open book on the lap; row 2 column 2, a premium blind box bursting open with golden light and three cards flying out; row 2 column 3, a white-haired old collector with round glasses holding a magnifying glass, eyes sparkling, holding a gold-framed signed book; row 3 column 1, a juicer with spinning blades and lemon, orange and watermelon pieces flying; row 3 column 2, a sparkling gold-framed limited signed edition book with a wax seal and gold flakes; row 3 column 3, a window-side reading seat with a lit table lamp, a glass of grape juice, an open book and warm string lights above. Each subject centered in its own cell and occupying 65-80% of the cell, not touching the cell edges, generous white space between subjects; no grid lines, no dividing boxes, no borders, no frames around cells, pure flat solid white background (#FFFFFF), no drop shadow, no cast shadow, no text, no numbers.
```

### 6.2 16:9 Key Art（主视觉）

- 画布：16:9（3840×2160 或 1920×1080）；画风 D 立绘；`no text`，标题后期排版
- 出图后存为：`art/promo/key_art.png`

| 层次 | 内容 |
|---|---|
| 前景 | 右侧三分线：店主双手捧着刚弹开的典藏盲盒，金色光柱冲出，三张卡片扇形飞出，最前面一张是金框签名版 |
| 中景 | 暖灯书店内部：胡桃木书架摆满书，红地毯上的阅读座有顾客看书喝果汁，左侧果汁吧台的果汁机在工作 |
| 背景 | 三扇大窗，窗外黄昏老街，屋檐下一串暖色灯泡；墨绿条纹墙纸 + 挂钟 |

**标题安全区建议**：左上 1/3（墙纸 + 窗光区域）保持低细节，放「拾页书店」Logo；底部 12% 留给商店角标 / 「立即游玩」；
主体（盲盒金光）放右侧三分线，四周 5% 内不放关键内容（各平台裁切）。

**正向（中文）**

```text
{art_cn}。16:9 横版游戏主视觉。前景右侧三分线处，系绿色围裙的年轻店主双手捧着刚弹开的深紫色典藏盲盒，金色光柱冲出，三张卡片扇形飞出，最前面一张是金框闪光的签名版书；中景是暖灯旧书店内部，胡桃木书架摆满彩色书，红地毯上的阅读座有顾客在看书喝果汁，左侧薄荷绿果汁吧台上果汁机正在榨汁；背景是三扇大窗，窗外黄昏的老街，屋檐下挂着一串暖色灯泡，墨绿条纹墙纸和一只挂钟。左上三分之一保持低细节作为标题区，暖色电影感光影，景深层次分明，无文字。
```

**Prompt（English）**

```text
{art_en}. 16:9 key art for a cozy bookstore management game. Foreground on the right third: a young bookstore owner in a green apron holds a premium deep purple blind box that just burst open, a golden light pillar shooting up, three cards fanning out, the front one a sparkling gold-framed signed edition. Midground: the warm-lit interior of a vintage bookstore, walnut bookshelves full of colorful books, customers reading and sipping juice at a reading seat on a burgundy rug, a juicer working on the mint-teal juice bar on the left. Background: three large windows showing an old street at dusk, a string of warm light bulbs under the eaves, deep green striped wallpaper and a wall clock. Keep the top-left third low in detail as a title safe area, cinematic warm lighting, clear depth layering, no text.
```

### 6.3 16:9 15 秒宣传视频

- 画幅 16:9，1920×1080，24/30fps；画风 D 立绘动态化（或用游戏实录 + 立绘转场）；画面里不生成文字，字幕后期加

**完整英文提示词（单条生成用）**

```text
{art_en}. A 15-second 16:9 promotional video for a cozy pixel bookstore management game. 0-3s: extreme close-up of a deep purple premium blind box trembling harder and harder on a wooden counter, golden light leaking from the lid seam, then the lid pops off with a burst of light. 3-9s: fast rhythmic montage across the warm-lit bookstore in 3/4 top-down view: the owner slides books onto a walnut shelf and each spine lights up, the door bell swings as customers stream in, the juicer blends grape juice and a cup hops with a ding, coins pop out at the checkout, the windows shift from morning blue to dusk orange and the string lights switch on. 9-13s: full-screen card reveal: three cards fly out and flip one by one, the third one bursts into a golden light pillar with gold confetti rain, a handwritten signature draws itself across a gold-framed book cover, slow motion with a slight camera shake. 13-15s: pull back to the full key-art composition of the cozy bookstore at dusk and hold, the top-left area left clean for the title. Warm cinematic lighting, smooth camera moves, no text.
```

**4 段分镜**

| 时间 | 画面（中文提示词） | Prompt（EN） | 镜头 | 音效 | 字幕建议 |
|---|---|---|---|---|---|
| 0–3s 钩子 | 柜台上的典藏盲盒越抖越凶，盖缝漏出金光，「砰」地弹开，金光冲出 | extreme close-up of a premium purple blind box trembling on a wooden counter, golden light leaking from the seam, the lid pops off in a burst of light | 微距特写，快速推近，弹开瞬间轻微震屏 | 心跳鼓点渐快 → 「砰」+ 风铃 | 「今天能开出签名版吗？」 |
| 3–9s 玩法升级 | 快剪：上架时书脊一本本亮起 → 门铃摇摆顾客涌入 → 果汁机榨葡萄汁、杯子「叮」地跳起 → 收银台弹出金币 → 窗外从上午蓝变黄昏橙，串灯亮起 | fast montage in 3/4 top-down view: books slid onto a shelf with spines lighting up, door bell swinging as customers stream in, the juicer blending grape juice and a cup hopping with a ding, coins popping at the checkout, windows shifting from morning blue to dusk orange as string lights turn on | 3/4 俯视横移 + 匹配剪辑，每 1~1.5 秒一切 | 翻书、门铃、榨汁嗡嗡、「叮」、金币叮当，节奏鼓点 | 「上架 · 卖书 · 借书 · 榨果汁」 |
| 9–13s 全屏高潮 | 全屏翻牌：三张卡依次飞出翻开，第三张金色光柱 + 金纸雨，金框书封上手写签名逐笔出现 | full-screen card reveal: three cards fly out and flip one by one, the third explodes into a golden light pillar with gold confetti rain, a handwritten signature draws itself on a gold-framed book cover | 正面平视，翻第三张时升格慢放 + 轻震 | 鼓点渐强 → 金属「锵」→ 合唱长音 | 「限量签名版！」 |
| 13–15s 主视觉定格 | 拉远成主视觉构图：黄昏暖灯书店全景，左上留标题区，停 2 秒 | pull back to the full key-art composition of the cozy bookstore at dusk, hold for two seconds, top-left area left clean for the title | 缓慢拉远后定格 | 温暖钢琴尾音 + 门铃一声 | 「拾页书店 · 今天开张」+ 下载 / 预约按钮 |
"""


def main():
    L = [HEAD.format(scene_cn=ANCHOR["scene"][0], scene_en=ANCHOR["scene"][1], ui_cn=ANCHOR["ui"][0],
                     ui_en=ANCHOR["ui"][1], icon_cn=ANCHOR["icon"][0], icon_en=ANCHOR["icon"][1],
                     art_cn=ANCHOR["art"][0], art_en=ANCHOR["art"][1])]
    S = {s["name"]: s for s in A["singles"]}
    sheets = {sh["id"]: sh for sh in A["sheets"]}
    L.append("> **v2 新增素材**（瓦片地板、扩建家具、精致非像素 UI、书本材质）见《[出图提示词 v2](出图提示词_v2.md)》。"
             "K 卡框在 v2 起废弃。\n")
    L.append("## 2. 场景像素（画风 A）\n")
    L.append("场景贴图的像素密度是现在的 2 倍（1 贴图像素 = 0.5 格内世界像素），切图工具会自动缩到准确尺寸并贴色板，"
             "出图时只管画得干净。\n")
    L.append(single_block(S["scene_bg"], "BG", "店内背景", "0.4~0.55（要保住墙线、地毯、门洞位置）",
                          "竖版构图，正俯视略带透视，画面四周一圈深棕砖色边，整体平整、细节均匀，无人物、无家具、无文字",
                          "Portrait composition, top-down with a slight perspective, a thin dark brick-brown border "
                          "around the image, even level of detail, no people, no furniture, no text"))
    L.append(single_block(S["scene_brick"], "BR", "店外砖墙（无缝）", "—",
                          "四方连续无缝平铺，正面平视，低对比，无文字",
                          "seamless tileable in both directions, flat front view, low contrast, no text"))
    L.append(sheet_block(sheets["S1"]))
    L.append(sheet_block(sheets["S2"]))
    L.append("## 3. UI 像素（画风 B）\n")
    L.append("UI 框都用九宫格拉伸：四角和四边保留花纹，中间平涂。切图工具会把中间区域压成单色，避免拉伸后花纹变形。\n")
    L.append(sheet_block(sheets["U1"]))
    L.append(sheet_block(sheets["U2"]))
    L.append("## 4. 图标（画风 C）\n")
    L.append("一张源图切出 12 / 24 / 36 三档像素图标（分别像素化，不是简单缩放）。12 像素档如果糊了，游戏自动回退到现有程序画图标。\n")
    for k in ("I1", "I2", "I3"):
        L.append(sheet_block(sheets[k]))
    L.append("## 5. 立绘（画风 D）\n")
    L.append("立绘不做像素化，平滑缩放 + mipmap。品质差异靠卡框 + 贴花表现，**每本书只出一张封面**，不按品质出 5 张。\n")
    for k in ("B", "K", "D", "C1", "C2", "C3", "C4", "C5"):
        L.append(sheet_block(sheets[k]))
    L.append(PROMO.format(art_cn=ANCHOR["art"][0], art_en=ANCHOR["art"][1]))
    L.append("## 7. 出图总表\n")
    L.append("| 编号 | 内容 | 宫格 | 画布 | 原图文件 |")
    L.append("|---|---|---|---|---|")
    L.append(f"| BG | 店内背景 | 单图 | 2:3 | `{A['srcDir']}{S['scene_bg']['src']}` |")
    L.append(f"| BR | 店外砖墙 | 单图 | 1:1 | `{A['srcDir']}{S['scene_brick']['src']}` |")
    for sh in A["sheets"]:
        if sh.get("phase") == "v2":
            continue
        n = sum(1 for c in sh["cells"] if not c.get("empty"))
        cols, rows = sh["grid"]
        L.append(f"| {sh['id']} | {sh['title']}（{n} 件） | {rows} 行×{cols} 列 | {sh['ratio']} | `{A['srcDir']}{sh['src']}` |")
    L.append("| P1 | 九宫格头像 | 3 行×3 列 | 1:1 | `art/promo/avatar_sheet.png` |")
    L.append("| P2 | Key Art | 单图 | 16:9 | `art/promo/key_art.png` |")
    L.append("| P3 | 15 秒视频 | 4 段 | 16:9 | — |")
    L.append("")
    open(OUT, "w", encoding="utf-8").write("\n".join(L))
    print("written", os.path.relpath(OUT, ROOT))



OUT_V2 = os.path.join(ROOT, "docs", "出图提示词_v2.md")
HEAD_V2 = """# 拾页书店 · 出图提示词 v2（改版新增）

> 本文由 `python3 art/gen_prompts.py` 根据 `art/assets.json` 中 `"phase": "v2"` 的条目生成，**请改 assets.json 再重新生成，不要手改**。
> 改版设计见《[改版方案 v2](改版方案v2.md)》；v1 素材（像素家具、像素图标、书封立绘等）见《[出图提示词](出图提示词.md)》。

## 0. v2 美术双轨规则（先读）

| 轨道 | 用在哪里 | 画风 | 素材类 |
|---|---|---|---|
| **像素世界** | 店内地图、家具、人物、场景里的气泡和小图标（会动、跟着镜头走的东西） | 高精度像素画（沿用 v1 Style Bible A/C） | `scene` / `icon` |
| **精致界面** | 顶栏、底部导航、所有弹窗、按钮、开盒演出、书本展示（贴在屏幕上不动的东西） | 非像素的精致休闲手游风：圆润、柔和渐变、内高光、干净描边 | `uiart` / `iconart` / `art` |

- 精致界面一律按 **2 倍密度** 出图：切图后的贴图是显示尺寸的 2 倍（`meta.density = 2`），高分屏不糊。
- 精致界面的文字改用平滑字体（见改版方案 §5.4），贴图里**依然不能有任何文字**。
- 宫格规则、防粘连硬条款、出图后自检与 v1 相同（见 v1 文档第 0 节）。v2 全部是纯文字生成，没有参考底图。
- 瓦片（`tile_*`）是**单图**、必须**四方连续无缝**；出完把图横竖各拼 2 张看接缝，接缝明显就重出。

### 风格锚句

**精致 UI（uiart）**

```text
{uiart_cn}
```

```text
{uiart_en}
```

**精致图标（iconart）**

```text
{iconart_cn}
```

```text
{iconart_en}
```
"""


def main_v2():
    L = [HEAD_V2.format(uiart_cn=ANCHOR["uiart"][0], uiart_en=ANCHOR["uiart"][1], iconart_cn=ANCHOR["iconart"][0],
                        iconart_en=ANCHOR["iconart"][1])]
    L.append("## 1. 像素世界：地板 / 墙面瓦片（单图 × 5）\n")
    L.append("大地图改成瓦片拼接（v1 的整张 `scene_bg` 只在旧布局回退时用）。每张都是 1:1 单图，切成 32×32 贴图像素（= 2×2 格）。\n")
    for i, s_ in enumerate([x for x in A["singles"] if x.get("phase") == "v2"], 1):
        L.append(single_block(s_, f"T{i}", s_["prompt_cn"].split("：")[0].split("，")[0], "—",
                              "四方连续无缝平铺，明亮温暖，低对比，无文字", "seamless tileable, bright and warm, low contrast, no text"))
    v2 = [sh for sh in A["sheets"] if sh.get("phase") == "v2"]
    sec = {"S3": "## 2. 像素世界：扩建家具与街景\n", "U4": "## 3. 精致界面：框体与按钮（uiart，2 倍密度）\n",
           "I5": "## 4. 精致界面：图标（iconart）\n", "K2": "## 5. 书本材质（art，平滑）\n"}
    for sh in v2:
        if sh["id"] in sec:
            L.append(sec[sh["id"]])
        L.append(sheet_block(sh))
    L.append("## 6. v2 出图总表\n")
    L.append("| 编号 | 内容 | 宫格 | 画布 | 原图文件 |")
    L.append("|---|---|---|---|---|")
    for i, s_ in enumerate([x for x in A["singles"] if x.get("phase") == "v2"], 1):
        L.append(f"| T{i} | {s_['name']} 瓦片 | 单图 | 1:1 | `{A['srcDir']}{s_['src']}` |")
    for sh in v2:
        n = sum(1 for c in sh["cells"] if not c.get("empty"))
        cols, rows = sh["grid"]
        L.append(f"| {sh['id']} | {sh['title']}（{n} 件） | {rows} 行×{cols} 列 | {sh['ratio']} | `{A['srcDir']}{sh['src']}` |")
    L.append("")
    L.append("出完放进 `art/src/` 后运行 `python3 art/slice_sheet.py T1 S3 U4 ...`（或不带参数全切），看 `build/slice_report.png`。")
    L.append("")
    open(OUT_V2, "w", encoding="utf-8").write("\n".join(L))
    print("written", os.path.relpath(OUT_V2, ROOT))


if __name__ == "__main__":
    main()
    main_v2()
