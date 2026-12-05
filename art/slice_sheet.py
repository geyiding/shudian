#!/usr/bin/env python3
"""拾页书店切图工具：按 art/assets.json 将原图切分为游戏贴图与 ArtManifest.lua。

用法（仓库根目录）：
  python art/slice_sheet.py                 切 art/src/ 里所有存在的原图（缺的跳过）
  python art/slice_sheet.py S1 K            只切指定编号/单图名
  python art/slice_sheet.py --from-guides   用 docs/art/guides/G_*.png 当假原图（P0 自测）
"""
import argparse
import collections
import json
import os
import shutil
import subprocess
import sys

import numpy as np
from PIL import Image, ImageDraw, ImageFont

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
ASSETS_JSON = os.path.join(ROOT, "art", "assets.json")
MANIFEST_LUA = os.path.join(ROOT, "scripts", "render", "ArtManifest.lua")
REPORT_PNG = os.path.join(ROOT, "build", "slice_report.png")
OUTLINE_DEFAULT = (30, 20, 18)


def hex_to_rgb(s):
    s = s.lstrip("#")
    return tuple(int(s[i:i + 2], 16) for i in (0, 2, 4))


def srgb_to_linear(c):
    c = c / 255.0
    return np.where(c <= 0.04045, c / 12.92, ((c + 0.055) / 1.055) ** 2.4)


def rgb_to_oklab(rgb_arr):
    lin = srgb_to_linear(rgb_arr.astype(np.float64))
    r, g, b = lin[..., 0], lin[..., 1], lin[..., 2]
    l = 0.4122214708 * r + 0.5363325363 * g + 0.0514459929 * b
    m = 0.2119034982 * r + 0.6806995451 * g + 0.1073969566 * b
    s = 0.0883024619 * r + 0.2817188376 * g + 0.6299787005 * b
    l_ = np.cbrt(np.maximum(0.0, l))
    m_ = np.cbrt(np.maximum(0.0, m))
    s_ = np.cbrt(np.maximum(0.0, s))
    L = 0.2104542553 * l_ + 0.7936177850 * m_ - 0.0040720468 * s_
    A = 1.9779984951 * l_ - 2.4285922050 * m_ + 0.4505937099 * s_
    B = 0.0259040371 * l_ + 0.7827717662 * m_ - 0.8086757660 * s_
    return np.stack([L, A, B], axis=-1)


def is_near_white(rgb, tol=24):
    return np.all(rgb >= 255 - tol, axis=-1)


def flood_remove_white(rgba, tol=24):
    arr = rgba.copy()
    h, w, _ = arr.shape
    rgb = arr[..., :3]
    bg_mask = is_near_white(rgb, tol) | (arr[..., 3] == 0)
    visited = np.zeros((h, w), dtype=bool)
    q = collections.deque()

    for x in range(w):
        if bg_mask[0, x] and not visited[0, x]:
            visited[0, x] = True
            q.append((0, x))
        if bg_mask[h - 1, x] and not visited[h - 1, x]:
            visited[h - 1, x] = True
            q.append((h - 1, x))
    for y in range(h):
        if bg_mask[y, 0] and not visited[y, 0]:
            visited[y, 0] = True
            q.append((y, 0))
        if bg_mask[y, w - 1] and not visited[y, w - 1]:
            visited[y, w - 1] = True
            q.append((y, w - 1))

    while q:
        y, x = q.popleft()
        if y > 0 and bg_mask[y - 1, x] and not visited[y - 1, x]:
            visited[y - 1, x] = True
            q.append((y - 1, x))
        if y + 1 < h and bg_mask[y + 1, x] and not visited[y + 1, x]:
            visited[y + 1, x] = True
            q.append((y + 1, x))
        if x > 0 and bg_mask[y, x - 1] and not visited[y, x - 1]:
            visited[y, x - 1] = True
            q.append((y, x - 1))
        if x + 1 < w and bg_mask[y, x + 1] and not visited[y, x + 1]:
            visited[y, x + 1] = True
            q.append((y, x + 1))

    arr[visited, 3] = 0
    arr[visited, :3] = 0
    return arr


def white2alpha(rgba):
    arr = rgba.astype(np.float32)
    rgb = arr[..., :3]
    orig_a = arr[..., 3] / 255.0
    a = (1.0 - np.min(rgb, axis=-1) / 255.0) * orig_a
    a = np.clip(a, 0.0, 1.0)
    out = np.zeros_like(arr)
    mask = a > 0.02
    a_safe = np.where(mask, a, 1.0)[..., None]
    unmix = (rgb - (1.0 - a[..., None]) * 255.0) / a_safe
    out[..., :3] = np.where(mask[..., None], np.clip(unmix, 0.0, 255.0), 0.0)
    out[..., 3] = np.where(mask, np.clip(a * 255.0, 0.0, 255.0), 0.0)
    return out.astype(np.uint8)


def resize_premultiplied(rgba, target_w, target_h, is_pixel):
    arr = rgba.astype(np.float32)
    a = arr[..., 3] / 255.0
    pm = arr[..., :3] * a[..., None]
    resample = Image.Resampling.BOX if is_pixel else Image.Resampling.LANCZOS

    a_im = Image.fromarray(a, mode="F").resize((target_w, target_h), resample)
    a_out = np.clip(np.asarray(a_im, dtype=np.float32), 0.0, 1.0)

    rgb_out = np.zeros((target_h, target_w, 3), dtype=np.float32)
    for ch in range(3):
        c_im = Image.fromarray(pm[..., ch], mode="F").resize((target_w, target_h), resample)
        rgb_out[..., ch] = np.asarray(c_im, dtype=np.float32)

    if is_pixel:
        opaque = a_out >= 0.5
        a_safe = np.where(a_out > 1e-4, a_out, 1.0)
        rgb = np.where(opaque[..., None], np.clip(rgb_out / a_safe[..., None], 0.0, 255.0), 0.0)
        out = np.zeros((target_h, target_w, 4), dtype=np.uint8)
        out[..., :3] = np.round(rgb).astype(np.uint8)
        out[..., 3] = np.where(opaque, 255, 0).astype(np.uint8)
        return out
    else:
        opaque = a_out > (0.5 / 255.0)
        a_safe = np.where(opaque, a_out, 1.0)
        rgb = np.where(opaque[..., None], np.clip(rgb_out / a_safe[..., None], 0.0, 255.0), 0.0)
        out = np.zeros((target_h, target_w, 4), dtype=np.uint8)
        out[..., :3] = np.round(rgb).astype(np.uint8)
        out[..., 3] = np.where(opaque, np.clip(np.round(a_out * 255.0), 0, 255), 0).astype(np.uint8)
        return out


def quantize_palette(rgba, max_colors, palette_rgb, palette_oklab, snap_de):
    if not max_colors:
        return rgba
    arr = rgba.copy()
    mask = arr[..., 3] > 0
    pts = arr[mask, :3]
    if len(pts) == 0:
        return arr

    # 统计唯一颜色权重，加速并保持确定性
    packed = (pts[:, 0].astype(np.int32) << 16) | (pts[:, 1].astype(np.int32) << 8) | pts[:, 2].astype(np.int32)
    uniq_p, inv, counts = np.unique(packed, return_inverse=True, return_counts=True)
    uniq_rgb = np.stack([(uniq_p >> 16) & 255, (uniq_p >> 8) & 255, uniq_p & 255], axis=-1).astype(np.float64)

    k = min(int(max_colors), len(uniq_rgb))
    if k == len(uniq_rgb):
        centers = uniq_rgb.copy()
        labels = np.arange(k)
    else:
        # 确定性最远点初始化 + 加权 k-means
        idx0 = int(np.argmax(counts))
        centers = [uniq_rgb[idx0].copy()]
        dists = np.sum((uniq_rgb - centers[0]) ** 2, axis=1)
        for _ in range(1, k):
            nxt = int(np.argmax(dists * np.sqrt(counts)))
            centers.append(uniq_rgb[nxt].copy())
            dists = np.minimum(dists, np.sum((uniq_rgb - centers[-1]) ** 2, axis=1))
        centers = np.array(centers, dtype=np.float64)

        w = counts[:, None].astype(np.float64)
        for _ in range(16):
            d2 = np.sum((uniq_rgb[:, None, :] - centers[None, :, :]) ** 2, axis=2)
            labels = np.argmin(d2, axis=1)
            new_centers = centers.copy()
            for ci in range(k):
                cm = labels == ci
                if np.any(cm):
                    new_centers[ci] = np.sum(uniq_rgb[cm] * w[cm], axis=0) / np.sum(w[cm])
            if np.max(np.abs(new_centers - centers)) < 0.25:
                centers = new_centers
                break
            centers = new_centers

    centers_u8 = np.clip(np.round(centers), 0, 255).astype(np.uint8)
    centers_lab = rgb_to_oklab(centers_u8)
    snap_thresh = (snap_de or 8) / 100.0
    final_colors = centers_u8.copy()
    for ci in range(len(centers_u8)):
        d = np.sqrt(np.sum((palette_oklab - centers_lab[ci]) ** 2, axis=1))
        best = int(np.argmin(d))
        if d[best] <= snap_thresh:
            final_colors[ci] = palette_rgb[best]

    mapped_pts = final_colors[labels[inv]]
    arr[mask, :3] = mapped_pts
    return arr


def add_outline(rgba, color_rgb):
    h, w, _ = rgba.shape
    canvas = np.zeros((h + 2, w + 2, 4), dtype=np.uint8)
    canvas[1:h + 1, 1:w + 1] = rgba
    opaque = canvas[..., 3] > 0
    nbr = np.zeros_like(opaque)
    nbr[:-1, :] |= opaque[1:, :]
    nbr[1:, :] |= opaque[:-1, :]
    nbr[:, :-1] |= opaque[:, 1:]
    nbr[:, 1:] |= opaque[:, :-1]
    edge = nbr & (~opaque)
    canvas[edge, 0] = color_rgb[0]
    canvas[edge, 1] = color_rgb[1]
    canvas[edge, 2] = color_rgb[2]
    canvas[edge, 3] = 255
    return canvas


def mode_color(pixels_rgba):
    flat = pixels_rgba.reshape(-1, 4)
    opaque = flat[flat[:, 3] > 128]
    if len(opaque) > 0:
        flat = opaque
    packed = (
        (flat[:, 0].astype(np.int64) << 24)
        | (flat[:, 1].astype(np.int64) << 16)
        | (flat[:, 2].astype(np.int64) << 8)
        | flat[:, 3].astype(np.int64)
    )
    vals, counts = np.unique(packed, return_counts=True)
    m = vals[int(np.argmax(counts))]
    return np.array([(m >> 24) & 255, (m >> 16) & 255, (m >> 8) & 255, m & 255], dtype=np.uint8)


def flatten_nine(rgba, nine):
    l, t, r, b = nine
    h, w, _ = rgba.shape
    arr = rgba.copy()
    if w - l - r > 0 and h - t - b > 0:
        mc = mode_color(arr[t:h - b, l:w - r])
        mask = arr[t:h - b, l:w - r, 3] > 128
        arr[t:h - b, l:w - r][mask] = mc
    if w - l - r > 0:
        for y in range(t):
            row = arr[y:y + 1, l:w - r]
            if np.any(row[..., 3] > 128):
                mc = mode_color(row)
                rmask = row[..., 3] > 128
                row[rmask] = mc
        for y in range(h - b, h):
            row = arr[y:y + 1, l:w - r]
            if np.any(row[..., 3] > 128):
                mc = mode_color(row)
                rmask = row[..., 3] > 128
                row[rmask] = mc
    if h - t - b > 0:
        for x in range(l):
            col = arr[t:h - b, x:x + 1]
            if np.any(col[..., 3] > 128):
                mc = mode_color(col)
                cmask = col[..., 3] > 128
                col[cmask] = mc
        for x in range(w - r, w):
            col = arr[t:h - b, x:x + 1]
            if np.any(col[..., 3] > 128):
                mc = mode_color(col)
                cmask = col[..., 3] > 128
                col[cmask] = mc
    return arr


def find_largest_component(mask):
    h, w = mask.shape
    vis = np.zeros((h, w), dtype=bool)
    best_box = None
    best_area = 0
    ys, xs = np.nonzero(mask)
    for y0, x0 in zip(ys, xs):
        if vis[y0, x0]:
            continue
        vis[y0, x0] = True
        q = collections.deque([(int(y0), int(x0))])
        minx = maxx = int(x0)
        miny = maxy = int(y0)
        area = 0
        while q:
            y, x = q.popleft()
            area += 1
            if x < minx:
                minx = x
            if x > maxx:
                maxx = x
            if y < miny:
                miny = y
            if y > maxy:
                maxy = y
            for ny, nx in ((y - 1, x), (y + 1, x), (y, x - 1), (y, x + 1)):
                if 0 <= ny < h and 0 <= nx < w and mask[ny, nx] and not vis[ny, nx]:
                    vis[ny, nx] = True
                    q.append((ny, nx))
        if area > best_area:
            best_area = area
            best_box = (minx, miny, maxx + 1, maxy + 1, area)
    return best_box


def fit_cover(cell_rgba, target_w, target_h):
    """书封：找格子里非近白主体矩形，按 3:4 等比居中裁切。"""
    h, w, _ = cell_rgba.shape
    non_white = (~is_near_white(cell_rgba[..., :3], tol=20)) & (cell_rgba[..., 3] > 0)
    # 先按行/列密度过滤零星噪点
    row_ok = np.sum(non_white, axis=1) > max(2, int(w * 0.05))
    col_ok = np.sum(non_white, axis=0) > max(2, int(h * 0.05))
    ys = np.nonzero(row_ok)[0]
    xs = np.nonzero(col_ok)[0]
    if len(xs) == 0 or len(ys) == 0:
        return cell_rgba, ["书封未找到非白内容"]
    x0, x1 = int(xs[0]), int(xs[-1]) + 1
    y0, y1 = int(ys[0]), int(ys[-1]) + 1
    sub = cell_rgba[y0:y1, x0:x1]
    sh, sw, _ = sub.shape
    # 按 target 宽高比 (3:4) 居中裁切
    tr = target_w / target_h
    sr = sw / sh
    if sr > tr:
        nw = max(1, int(round(sh * tr)))
        ox = (sw - nw) // 2
        sub = sub[:, ox:ox + nw]
    elif sr < tr:
        nh = max(1, int(round(sw / tr)))
        oy = (sh - nh) // 2
        sub = sub[oy:oy + nh, :]
    return sub, []


def fit_window(trimmed_rgba, target_w, target_h, meta_window, is_pixel):
    """卡框：定位中间纯灰矩形，最小二乘缩放平移对齐到 target 与 meta.window，并挖空窗口。"""
    warns = []
    h, w, _ = trimmed_rgba.shape
    rgb = trimmed_rgba[..., :3].astype(np.int32)
    ch_span = np.max(rgb, axis=-1) - np.min(rgb, axis=-1)
    mean_v = np.mean(rgb, axis=-1)
    # 兼容 AI 出的 #808080 (±24) 与参考底图中的 (160~200) 中灰斜线窗
    grey_mask = (ch_span <= 24) & (mean_v >= 100) & (mean_v <= 212) & (trimmed_rgba[..., 3] > 128)
    # 排除最外圈卡边，确保只认内部挖空窗
    mx, my = max(2, int(w * 0.08)), max(2, int(h * 0.08))
    interior_mask = grey_mask.copy()
    interior_mask[:my, :] = False
    interior_mask[h - my:, :] = False
    interior_mask[:, :mx] = False
    interior_mask[:, w - mx:] = False

    box = find_largest_component(interior_mask)
    wx, wy, ww, wh = meta_window
    if box is None:
        warns.append("未检测到灰色挖空窗口，回退直接拉伸")
        out = resize_premultiplied(trimmed_rgba, target_w, target_h, is_pixel)
    else:
        gx0, gy0, gx1, gy1, _ = box
        # 最小二乘解：src_x -> dst_x（外框 + 窗口共 4 条边）
        sx_pts = np.array([0.0, float(w), float(gx0), float(gx1)])
        dx_pts = np.array([0.0, float(target_w), float(wx), float(wx + ww)])
        sy_pts = np.array([0.0, float(h), float(gy0), float(gy1)])
        dy_pts = np.array([0.0, float(target_h), float(wy), float(wy + wh)])

        kx, tx = np.polyfit(sx_pts, dx_pts, 1)
        ky, ty = np.polyfit(sy_pts, dy_pts, 1)
        err_x = np.max(np.abs(kx * sx_pts + tx - dx_pts))
        err_y = np.max(np.abs(ky * sy_pts + ty - dy_pts))
        if err_x > 4.0 or err_y > 4.0:
            warns.append(f"卡窗对齐偏差 {max(err_x, err_y):.1f}px")

        nw = max(1, int(round(w * kx)))
        nh = max(1, int(round(h * ky)))
        scaled = resize_premultiplied(trimmed_rgba, nw, nh, is_pixel)
        ox = int(round(tx))
        oy = int(round(ty))
        out = np.zeros((target_h, target_w, 4), dtype=np.uint8)
        sx0 = max(0, -ox)
        sy0 = max(0, -oy)
        dx0 = max(0, ox)
        dy0 = max(0, oy)
        cw = min(nw - sx0, target_w - dx0)
        ch = min(nh - sy0, target_h - dy0)
        if cw > 0 and ch > 0:
            out[dy0:dy0 + ch, dx0:dx0 + cw] = scaled[sy0:sy0 + ch, sx0:sx0 + cw]

    # 精确挖空 meta.window
    out[wy:wy + wh, wx:wx + ww, :] = 0
    return out, warns


def fit_and_resize(cell_rgba, trimmed_rgba, fit_mode, target_w, target_h, is_pixel, meta, item):
    warns = []
    if fit_mode == "crop":
        cx, cy, cw, ch = item["crop"]
        bw, bh = item["cropBase"]
        ih, iw, _ = cell_rgba.shape
        x0 = max(0, int(round(cx * iw / bw)))
        y0 = max(0, int(round(cy * ih / bh)))
        x1 = min(iw, int(round((cx + cw) * iw / bw)))
        y1 = min(ih, int(round((cy + ch) * ih / bh)))
        sub = cell_rgba[y0:y1, x0:x1]
        return resize_premultiplied(sub, target_w, target_h, is_pixel), warns
    if fit_mode == "centerSquare":
        ih, iw, _ = cell_rgba.shape
        s = min(iw, ih)
        ox, oy = (iw - s) // 2, (ih - s) // 2
        sub = cell_rgba[oy:oy + s, ox:ox + s]
        return resize_premultiplied(sub, target_w, target_h, is_pixel), warns
    if fit_mode == "cover":
        sub, w2 = fit_cover(cell_rgba, target_w, target_h)
        warns.extend(w2)
        return resize_premultiplied(sub, target_w, target_h, is_pixel), warns
    if fit_mode == "window":
        return fit_window(trimmed_rgba, target_w, target_h, meta["window"], is_pixel)
    if fit_mode == "stretch":
        return resize_premultiplied(trimmed_rgba, target_w, target_h, is_pixel), warns
    if fit_mode in ("contain", "containBottom"):
        th, tw, _ = trimmed_rgba.shape
        k = min(target_w / max(1, tw), target_h / max(1, th))
        nw = max(1, int(round(tw * k)))
        nh = max(1, int(round(th * k)))
        scaled = resize_premultiplied(trimmed_rgba, nw, nh, is_pixel)
        canvas = np.zeros((target_h, target_w, 4), dtype=np.uint8)
        ox = (target_w - nw) // 2
        oy = (target_h - nh) if fit_mode == "containBottom" else (target_h - nh) // 2
        canvas[oy:oy + nh, ox:ox + nw] = scaled
        return canvas, warns
    raise ValueError(f"未知 fit 模式: {fit_mode}")


def trim_alpha(rgba, remove_bg, cell_size):
    warns = []
    cw, ch = cell_size
    if remove_bg == "none":
        return rgba, warns
    ys, xs = np.nonzero(rgba[..., 3] > 20)
    if len(xs) == 0:
        ys, xs = np.nonzero(rgba[..., 3] > 0)
    if len(xs) == 0:
        warns.append("去背景后全透明")
        return rgba, warns
    x0, x1 = int(xs.min()), int(xs.max()) + 1
    y0, y1 = int(ys.min()), int(ys.max()) + 1
    if x0 < 1 or y0 < 1 or (cw - x1) < 1 or (ch - y1) < 1:
        warns.append("可能粘连 / 被裁")
    return rgba[y0:y1, x0:x1], warns


def compute_adaptive_grid(sheet_rgba, rows, cols):
    """按零透明度谷值自适应寻找 rows×cols 裁切框，防止偏出均分线的素材被裁断。"""
    h, w, _ = sheet_rgba.shape
    mask = sheet_rgba[..., 3] > 20
    rs = mask.sum(axis=1)
    y_splits = [0]
    win_y = max(24, int(h * 0.12))
    for k in range(1, rows):
        mid = int(round(k * h / rows))
        lo, hi = max(y_splits[-1] + 16, mid - win_y), min(h - 16, mid + win_y)
        win = rs[lo:hi]
        zeros = np.where(win == 0)[0]
        y_cut = (lo + int(np.median(zeros))) if len(zeros) else (lo + int(np.argmin(win)))
        y_splits.append(y_cut)
    y_splits.append(h)

    boxes = {}
    win_x = max(24, int(w * 0.14))
    for r in range(rows):
        y0, y1 = y_splits[r], y_splits[r + 1]
        cs = mask[y0:y1, :].sum(axis=0)
        x_splits = [0]
        for k in range(1, cols):
            mid = int(round(k * w / cols))
            lo, hi = max(x_splits[-1] + 16, mid - win_x), min(w - 16, mid + win_x)
            win = cs[lo:hi]
            zeros = np.where(win == 0)[0]
            x_cut = (lo + int(np.median(zeros))) if len(zeros) else (lo + int(np.argmin(win)))
            x_splits.append(x_cut)
        x_splits.append(w)
        for c in range(cols):
            boxes[(r + 1, c + 1)] = (x_splits[c], y0, x_splits[c + 1], y1)
    return boxes


def save_png(rgba, out_path, is_pixel, has_pngquant, has_oxipng):
    os.makedirs(os.path.dirname(out_path), exist_ok=True)
    im = Image.fromarray(rgba, mode="RGBA")
    if not is_pixel and not has_pngquant:
        if int(rgba[..., 3].min()) == 255:
            qim = im.convert("RGB").quantize(
                colors=256,
                method=Image.Quantize.MEDIANCUT,
                dither=Image.Dither.FLOYDSTEINBERG,
            )
        else:
            qim = im.quantize(
                colors=256,
                method=Image.Quantize.FASTOCTREE,
                dither=Image.Dither.FLOYDSTEINBERG,
            )
        qim.save(out_path, format="PNG", optimize=True, compress_level=9)
        return
    im.save(out_path, format="PNG", optimize=True, compress_level=9)
    if not is_pixel and has_pngquant:
        subprocess.run(
            ["pngquant", "--quality=70-90", "--force", "--output", out_path, out_path],
            check=False, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
        )
    elif is_pixel and has_oxipng:
        subprocess.run(
            ["oxipng", "-o", "3", "-q", out_path],
            check=False, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
        )


def validate_cfg(cfg):
    def check_item(it, label, cols=None, rows=None):
        if it.get("empty"):
            return
        if "cell" in it and cols is not None:
            r, c = it["cell"]
            if not (1 <= r <= rows and 1 <= c <= cols):
                raise ValueError(f"{label}: cell [{r},{c}] 越界 (grid {cols}x{rows})")
        if it.get("icon"):
            return
        sz = it.get("size")
        if not sz or sz[0] <= 0 or sz[1] <= 0:
            raise ValueError(f"{label}: 非正 size {sz}")
        w, h = sz
        nine = it.get("nine")
        if nine:
            l, t, r_, b = nine
            if l + r_ >= w or t + b >= h:
                raise ValueError(f"{label}: nine 边距之和 >= 尺寸 ({nine} vs {sz})")
            if it.get("lip") is not None and it["lip"] >= b:
                raise ValueError(f"{label}: lip ({it['lip']}) >= nine[4] ({b})")

    for s in cfg.get("singles", []):
        check_item(s, s["name"])
    for sh in cfg.get("sheets", []):
        cols, rows = sh["grid"]
        for c in sh["cells"]:
            check_item(c, f"{sh['id']}/{c.get('name', 'empty')}", cols, rows)


def process_pixel_or_art(cell_rgba, cls_cfg, item, size, palette_rgb, palette_oklab, remove_bg_override=None):
    cls = item.get("class")
    ccfg = cls_cfg[cls] if cls else cls_cfg
    remove_bg = item.get("removeBg", remove_bg_override or ccfg["removeBg"])
    outline = item.get("outline", ccfg.get("outline"))
    max_colors = item.get("maxColors", ccfg.get("maxColors"))
    snap = item.get("snap", ccfg.get("snap", 8))
    is_pixel = ccfg["filter"] != "smooth"
    fit_mode = item.get("fit", "stretch")
    meta = item.get("meta") or {}

    if remove_bg == "flood":
        work = flood_remove_white(cell_rgba)
    elif remove_bg == "white2alpha":
        work = white2alpha(cell_rgba)
    elif remove_bg == "none":
        work = cell_rgba.copy()
    else:
        raise ValueError(f"未知 removeBg: {remove_bg}")

    warns = []
    trimmed, tw = trim_alpha(work, remove_bg, (cell_rgba.shape[1], cell_rgba.shape[0]))
    warns.extend(tw)

    tw_target, th_target = size[0], size[1]
    if outline:
        if tw_target <= 2 or th_target <= 2:
            raise ValueError(f"{item.get('name')}: 尺寸过小无法补描边 {size}")
        tw_target -= 2
        th_target -= 2

    out, fw = fit_and_resize(work, trimmed, fit_mode, tw_target, th_target, is_pixel, meta, item)
    warns.extend(fw)

    if is_pixel and max_colors:
        out = quantize_palette(out, max_colors, palette_rgb, palette_oklab, snap)

    if outline:
        out = add_outline(out, hex_to_rgb(outline))

    if is_pixel and item.get("flattenCenter") and item.get("nine"):
        out = flatten_nine(out, item["nine"])

    return out, warns


def lua_val(v):
    if isinstance(v, bool):
        return "true" if v else "false"
    if isinstance(v, (int, float)):
        return str(int(v)) if isinstance(v, int) or v == int(v) else f"{v:g}"
    if isinstance(v, str):
        esc = v.replace("\\", "\\\\").replace('"', '\\"')
        return f'"{esc}"'
    if isinstance(v, list):
        return "{ " + ", ".join(lua_val(x) for x in v) + " }"
    if isinstance(v, dict):
        items = [f"{k} = {lua_val(val)}" for k, val in v.items()]
        return "{ " + ", ".join(items) + " }"
    return "nil"


def collect_manifest_entries(cfg):
    res_dir = os.path.join(ROOT, cfg["resDir"])
    prefix = cfg["resPrefix"]
    cls_cfg = cfg["classes"]
    images = []

    def add_entry(name, out_rel, w, h, flt, extra_meta):
        full = os.path.join(res_dir, prefix + out_rel)
        if not os.path.isfile(full):
            return
        entry = {"name": name, "file": prefix + out_rel, "w": int(w), "h": int(h), "filter": flt}
        skip_keys = {"note", "world", "faces"}
        for k, v in extra_meta.items():
            if k not in skip_keys:
                entry[k] = v
        images.append(entry)

    for s in cfg.get("singles", []):
        meta = dict(s.get("meta") or {})
        flt = "tile" if meta.get("tile") else cls_cfg[s["class"]]["filter"]
        add_entry(s["name"], s["out"], s["size"][0], s["size"][1], flt, meta)

    icon_names = []
    for sh in cfg.get("sheets", []):
        sh_cls = sh["class"]
        for c in sh["cells"]:
            if c.get("empty"):
                continue
            if c.get("icon"):
                icon_names.append(c["name"])
                continue
            cls = c.get("class", sh_cls)
            flt = cls_cfg[cls]["filter"]
            if c.get("split"):
                sp = c["split"]
                w, h = c["size"]
                at = sp["at"]
                add_entry(sp["top"]["name"], sp["top"]["out"], w, at, flt, sp["top"].get("meta") or {})
                add_entry(sp["bottom"]["name"], sp["bottom"]["out"], w, h - at, flt, sp["bottom"].get("meta") or {})
            else:
                meta = dict(c.get("meta") or {})
                if c.get("nine"):
                    meta["nine"] = c["nine"]
                if c.get("lip") is not None:
                    meta["lip"] = c["lip"]
                add_entry(c["name"], c["out"], c["size"][0], c["size"][1], flt, meta)

    # 图标图集
    sizes = cls_cfg["icon"]["sizes"]
    atlas_ready = all(
        os.path.isfile(os.path.join(res_dir, prefix + f"icons/icons_{sz}.png")) for sz in sizes
    )
    active_icons = []
    if atlas_ready:
        # 从最小图集宽推算实际切出的图标个数（仅当图标全齐时全纳入）
        im0 = Image.open(os.path.join(res_dir, prefix + f"icons/icons_{sizes[0]}.png"))
        count = im0.width // sizes[0]
        # 如果存有顺序文件则优先使用；否则按 assets.json 顺序取前 count 个（全切齐时一致）
        order_path = os.path.join(res_dir, prefix + "icons/.icon_order.json")
        if os.path.isfile(order_path):
            active_icons = json.load(open(order_path, encoding="utf-8"))
        else:
            active_icons = icon_names[:count]
        for sz in sizes:
            add_entry(f"icons_{sz}", f"icons/icons_{sz}.png", len(active_icons) * sz, sz, "nearest", {})

    return images, sizes, active_icons


def write_manifest(cfg):
    images, sizes, active_icons = collect_manifest_entries(cfg)
    lines = [
        "-- 由 art/slice_sheet.py 根据 art/assets.json 自动生成，请勿手改",
        "return {",
        "    version = 1,",
        "    images = {",
    ]
    for e in images:
        fields = [
            f"file = {lua_val(e['file'])}",
            f"w = {e['w']}",
            f"h = {e['h']}",
            f"filter = {lua_val(e['filter'])}",
        ]
        for k, v in e.items():
            if k not in ("name", "file", "w", "h", "filter"):
                fields.append(f"{k} = {lua_val(v)}")
        lines.append(f"        {e['name']} = {{ {', '.join(fields)} }},")
    lines.append("    },")
    lines.append("    icons = {")
    lines.append(f"        sizes = {lua_val(sizes)},")
    idx_items = [f"{nm} = {i}" for i, nm in enumerate(active_icons)]
    lines.append(f"        index = {{ {', '.join(idx_items)} }},")
    lines.append("    },")
    lines.append("}")
    lines.append("")
    with open(MANIFEST_LUA, "w", encoding="utf-8") as f:
        f.write("\n".join(lines))
    return len(images), len(active_icons)


def make_report(cfg, generated_items):
    os.makedirs(os.path.dirname(REPORT_PNG), exist_ok=True)
    if not generated_items:
        im = Image.new("RGB", (640, 80), (40, 32, 28))
        ImageDraw.Draw(im).text((20, 30), "No images sliced.", fill=(240, 220, 180))
        im.save(REPORT_PNG)
        return

    cards = []
    try:
        font = ImageFont.truetype("C:/Windows/Fonts/msyh.ttc", 13)
    except Exception:
        font = ImageFont.load_default()

    for label, rgba, is_pixel, warns in generated_items:
        scale = 4 if is_pixel else 1
        im = Image.fromarray(rgba, "RGBA")
        if scale > 1:
            im = im.resize((im.width * scale, im.height * scale), Image.Resampling.NEAREST)
        if im.width > 360:
            k = 360 / im.width
            im = im.resize((360, max(1, int(im.height * k))), Image.Resampling.NEAREST if is_pixel else Image.Resampling.LANCZOS)
        # 棋盘底衬出透明边
        bg = Image.new("RGB", im.size, (224, 214, 198))
        d = ImageDraw.Draw(bg)
        for yy in range(0, im.height, 8):
            for xx in range((yy // 8 % 2) * 8, im.width, 16):
                d.rectangle([xx, yy, min(im.width - 1, xx + 7), min(im.height - 1, yy + 7)], fill=(198, 188, 172))
        bg.paste(im, (0, 0), im)
        pad_w = max(180, bg.width + 16)
        txt_h = 34 + 16 * len(warns)
        card = Image.new("RGB", (pad_w, bg.height + txt_h + 12), (52, 38, 30))
        cd = ImageDraw.Draw(card)
        cd.rectangle([0, 0, pad_w - 1, card.height - 1], outline=(130, 96, 68))
        card.paste(bg, ((pad_w - bg.width) // 2, 8))
        ty = bg.height + 14
        cd.text((8, ty), f"{label} ({rgba.shape[1]}x{rgba.shape[0]})", fill=(250, 240, 210), font=font)
        for wi, wtxt in enumerate(warns):
            cd.text((8, ty + 18 + wi * 16), f"! {wtxt}", fill=(255, 140, 100), font=font)
        cards.append(card)

    max_w = 1280
    x, y, row_h = 12, 12, 0
    positions = []
    for card in cards:
        if x + card.width > max_w - 12 and x > 12:
            y += row_h + 10
            x, row_h = 12, 0
        positions.append((x, y, card))
        x += card.width + 10
        row_h = max(row_h, card.height)
    sheet = Image.new("RGB", (max_w, y + row_h + 16), (34, 24, 20))
    for px, py, card in positions:
        sheet.paste(card, (px, py))
    sheet.save(REPORT_PNG)


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--from-guides", action="store_true", help="使用 docs/art/guides/G_*.png 当原图")
    parser.add_argument("ids", nargs="*", help="可选：只切指定 ID 或单图 name")
    args = parser.parse_args()

    cfg = json.load(open(ASSETS_JSON, encoding="utf-8"))
    validate_cfg(cfg)

    palette_rgb = np.array([hex_to_rgb(h) for h in cfg["palette"]], dtype=np.uint8)
    palette_oklab = rgb_to_oklab(palette_rgb)
    cls_cfg = cfg["classes"]
    res_dir = os.path.join(ROOT, cfg["resDir"])
    prefix = cfg["resPrefix"]
    src_dir = os.path.join(ROOT, cfg["srcDir"])

    has_pngquant = shutil.which("pngquant") is not None
    has_oxipng = shutil.which("oxipng") is not None
    if not has_pngquant and not has_oxipng:
        print("[slice] 未找到 pngquant/oxipng，使用 Pillow 最大无损压缩（可正常交付）")

    targets = set(args.ids) if args.ids else None
    all_warnings = []
    report_items = []

    def resolve_src(item):
        if args.from_guides:
            g = item.get("guide")
            return os.path.join(ROOT, g) if g else None
        return os.path.join(src_dir, item["src"])

    # 1. Singles
    for s in cfg.get("singles", []):
        if targets and s["name"] not in targets:
            continue
        sp = resolve_src(s)
        if not sp or not os.path.isfile(sp):
            print(f"[slice] 跳过单图 {s['name']}（无原图：{sp or 'no guide'}）")
            continue
        raw = np.array(Image.open(sp).convert("RGBA"))
        out, warns = process_pixel_or_art(raw, cls_cfg, s, s["size"], palette_rgb, palette_oklab)
        for wtxt in warns:
            all_warnings.append(f"{s['name']}: {wtxt}")
        out_path = os.path.join(res_dir, prefix + s["out"])
        is_px = cls_cfg[s["class"]]["filter"] != "smooth"
        save_png(out, out_path, is_px, has_pngquant, has_oxipng)
        report_items.append((s["name"], out, is_px, warns))
        print(f"[slice] {s['name']} -> {prefix}{s['out']} ({out.shape[1]}x{out.shape[0]})")

    # 2. Sheets
    icon_cells_sliced = {}  # sheet_id -> list of (name, cell_rgba, item)
    for sh in cfg.get("sheets", []):
        sid = sh["id"]
        if targets and sid not in targets:
            continue
        sp = resolve_src(sh)
        if not sp or not os.path.isfile(sp):
            print(f"[slice] 跳过宫格 {sid}（无原图：{sp or 'no guide'}）")
            continue
        sheet_img = Image.open(sp).convert("RGBA")
        sw, sh_h = sheet_img.size
        cols, rows = sh["grid"]
        sh_cls = sh["class"]
        sheet_arr = np.array(sheet_img)
        has_true_alpha = int(sheet_arr[0, 0, 3]) == 0 and np.mean(sheet_arr[..., 3] == 0) > 0.15
        adaptive_boxes = compute_adaptive_grid(sheet_arr, rows, cols) if (sh.get("phase") == "v2" and has_true_alpha) else None

        for c in sh["cells"]:
            r_idx, c_idx = c["cell"]
            if adaptive_boxes is not None:
                x0, y0, x1, y1 = adaptive_boxes[(r_idx, c_idx)]
            else:
                x0 = int(round((c_idx - 1) * sw / cols))
                x1 = int(round(c_idx * sw / cols))
                y0 = int(round((r_idx - 1) * sh_h / rows))
                y1 = int(round(r_idx * sh_h / rows))
            cell_rgba = np.array(sheet_img.crop((x0, y0, x1, y1)))

            if c.get("empty"):
                non_w = (~is_near_white(cell_rgba[..., :3], tol=24)) & (cell_rgba[..., 3] > 20)
                if np.sum(non_w) > 16:
                    msg = f"{sid} cell[{r_idx},{c_idx}]: 留空格被画了东西"
                    all_warnings.append(msg)
                    print(f"[slice] 警告: {msg}")
                continue

            if c.get("icon"):
                icon_cells_sliced.setdefault(sid, []).append((c["name"], cell_rgba, c))
                continue

            cls = c.get("class", sh_cls)
            c_item = dict(c)
            c_item["class"] = cls
            out, warns = process_pixel_or_art(cell_rgba, cls_cfg, c_item, c["size"], palette_rgb, palette_oklab)
            for wtxt in warns:
                all_warnings.append(f"{sid}/{c['name']}: {wtxt}")
            is_px = cls_cfg[cls]["filter"] != "smooth"

            if c.get("split"):
                sp_cfg = c["split"]
                at = sp_cfg["at"]
                top_rgba = out[:at, :]
                bot_rgba = out[at:, :]
                for part_key, part_rgba in (("top", top_rgba), ("bottom", bot_rgba)):
                    part = sp_cfg[part_key]
                    p_out = os.path.join(res_dir, prefix + part["out"])
                    save_png(part_rgba, p_out, is_px, has_pngquant, has_oxipng)
                    report_items.append((part["name"], part_rgba, is_px, warns))
                    print(f"[slice] {part['name']} -> {prefix}{part['out']} ({part_rgba.shape[1]}x{part_rgba.shape[0]})")
            else:
                p_out = os.path.join(res_dir, prefix + c["out"])
                save_png(out, p_out, is_px, has_pngquant, has_oxipng)
                report_items.append((c["name"], out, is_px, warns))
                print(f"[slice] {c['name']} -> {prefix}{c['out']} ({out.shape[1]}x{out.shape[0]})")

    # 3. Icons atlases（若切了任何 I1/I2/I3，则按切出的顺序拼三档横条图集）
    if icon_cells_sliced:
        ordered_icons = []
        for sh in cfg.get("sheets", []):
            if sh["id"] in icon_cells_sliced:
                ordered_icons.extend(icon_cells_sliced[sh["id"]])
        # 若只是重切其中一个 I* 且已有旧顺序缓存，保留其他已切 I* 不容易单切，这里鼓励一次切全 I1/I2/I3，若部分切也保持连续
        sizes = cls_cfg["icon"]["sizes"]
        os.makedirs(os.path.join(res_dir, prefix + "icons"), exist_ok=True)
        with open(os.path.join(res_dir, prefix + "icons/.icon_order.json"), "w", encoding="utf-8") as f:
            json.dump([nm for nm, _, _ in ordered_icons], f, ensure_ascii=False)
        for sz in sizes:
            atlas = np.zeros((sz, sz * len(ordered_icons), 4), dtype=np.uint8)
            for idx, (nm, cell_rgba, item) in enumerate(ordered_icons):
                c_item = dict(item)
                c_item["class"] = "icon"
                c_item["fit"] = "contain"
                icon_out, warns = process_pixel_or_art(cell_rgba, cls_cfg, c_item, [sz, sz], palette_rgb, palette_oklab)
                for wtxt in warns:
                    all_warnings.append(f"icon/{nm}@{sz}: {wtxt}")
                atlas[:, idx * sz:(idx + 1) * sz] = icon_out
            p_out = os.path.join(res_dir, prefix + f"icons/icons_{sz}.png")
            save_png(atlas, p_out, True, has_pngquant, has_oxipng)
            report_items.append((f"icons_{sz}", atlas, True, []))
            print(f"[slice] icons_{sz} -> {prefix}icons/icons_{sz}.png ({atlas.shape[1]}x{sz})")

    n_img, n_icon = write_manifest(cfg)
    make_report(cfg, report_items)

    # 统计体积
    total_bytes = 0
    for root_d, _, files in os.walk(os.path.join(res_dir, prefix.rstrip("/"))):
        for fn in files:
            if fn.endswith(".png"):
                total_bytes += os.path.getsize(os.path.join(root_d, fn))
    print(f"[slice] 清单写入完成：{n_img} 张贴图，{n_icon} 个图标，总体积 {total_bytes / 1024:.1f} KB")
    if all_warnings:
        print(f"[slice] 汇总警告 ({len(all_warnings)}):")
        for w in all_warnings:
            print("  -", w)


if __name__ == "__main__":
    main()
