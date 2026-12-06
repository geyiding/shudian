import collections
from pathlib import Path
import numpy as np
from PIL import Image, ImageFilter

ROOT = Path(__file__).resolve().parent.parent
SRC = ROOT / "build" / "v18_box_wrap_candidates_raw.png"
DST = ROOT / "assets" / "Textures" / "shudian" / "art" / "book_wrap.png"

OUT_W, OUT_H = 216, 288
PAD = 4


def remove_ivory_bg(img_rgb: Image.Image) -> Image.Image:
    arr = np.array(img_rgb, dtype=np.uint8)
    h, w, _ = arr.shape
    r = arr[:, :, 0].astype(np.float32)
    g = arr[:, :, 1].astype(np.float32)
    b = arr[:, :, 2].astype(np.float32)

    # Sample border pixels to estimate ivory background color
    border = np.concatenate([arr[0, :, :], arr[-1, :, :], arr[:, 0, :], arr[:, -1, :]], axis=0)
    bg_med = np.median(border, axis=0)
    dr = r - float(bg_med[0])
    dg = g - float(bg_med[1])
    db = b - float(bg_med[2])
    dist = np.sqrt(dr * dr + dg * dg + db * db)

    # Near-ivory / light-beige cast shadow background mask (stops at dark wood outline)
    max_c = np.maximum(np.maximum(r, g), b)
    min_c = np.minimum(np.minimum(r, g), b)
    sat = max_c - min_c
    is_bg_cand = (dist < 105) | ((max_c > 175) & (min_c > 115) & (sat < 95))

    visited = np.zeros((h, w), dtype=bool)
    q = collections.deque()

    for x in range(w):
        for y in (0, h - 1):
            if is_bg_cand[y, x] and not visited[y, x]:
                visited[y, x] = True
                q.append((y, x))
    for y in range(h):
        for x in (0, w - 1):
            if is_bg_cand[y, x] and not visited[y, x]:
                visited[y, x] = True
                q.append((y, x))

    while q:
        cy, cx = q.popleft()
        for dy in (-1, 0, 1):
            for dx in (-1, 0, 1):
                if dy == 0 and dx == 0:
                    continue
                ny, nx = cy + dy, cx + dx
                if 0 <= ny < h and 0 <= nx < w and not visited[ny, nx] and is_bg_cand[ny, nx]:
                    visited[ny, nx] = True
                    q.append((ny, nx))

    # Keep only the largest foreground connected component after stripping 1-3px shadow tendrils
    fg = ~visited
    fg_img = Image.fromarray(np.where(fg, 255, 0).astype(np.uint8), mode="L")
    core_img = fg_img.filter(ImageFilter.MinFilter(15)).filter(ImageFilter.MaxFilter(15))
    core = np.array(core_img, dtype=np.uint8) > 0
    fg = fg & core
    comp = np.zeros((h, w), dtype=np.int32)
    cid = 0
    best_id, best_area = 0, 0
    for sy in range(h):
        for sx in range(w):
            if fg[sy, sx] and comp[sy, sx] == 0:
                cid += 1
                cq = collections.deque([(sy, sx)])
                comp[sy, sx] = cid
                area = 0
                while cq:
                    cy, cx = cq.popleft()
                    area += 1
                    for ny, nx in ((cy - 1, cx), (cy + 1, cx), (cy, cx - 1), (cy, cx + 1)):
                        if 0 <= ny < h and 0 <= nx < w and fg[ny, nx] and comp[ny, nx] == 0:
                            comp[ny, nx] = cid
                            cq.append((ny, nx))
                if area > best_area:
                    best_area = area
                    best_id = cid

    alpha = np.where(comp == best_id, 255, 0).astype(np.uint8)
    alpha_img = Image.fromarray(alpha, mode="L")
    # 1px soft alpha feather to clean jagged cutouts while keeping edges crisp
    feathered = alpha_img.filter(ImageFilter.GaussianBlur(radius=0.65))
    # Keep solid interior untouched
    alpha_arr = np.minimum(alpha, np.array(feathered, dtype=np.uint8))

    # De-fringe pixels on the 1px boundary touching background
    rgba = np.dstack([arr, alpha_arr])
    return Image.fromarray(rgba, mode="RGBA")


def main():
    src = Image.open(SRC).convert("RGB")
    sw, sh = src.size
    cw, ch = sw // 3, sh // 2
    # Style E: bottom-center (col=1, row=1)
    cell = src.crop((cw * 1 + 10, ch * 1 + 10, cw * 2 - 10, ch * 2 - 10))

    cut = remove_ivory_bg(cell)
    bbox = cut.getbbox()
    if not bbox:
        raise RuntimeError("Empty bbox after background removal")
    trimmed = cut.crop(bbox)

    tw, th = trimmed.size
    avail_w = OUT_W - PAD * 2
    avail_h = OUT_H - PAD * 2
    scale = min(avail_w / tw, avail_h / th)
    nw = max(1, int(round(tw * scale)))
    nh = max(1, int(round(th * scale)))
    resized = trimmed.resize((nw, nh), Image.Resampling.LANCZOS)

    canvas = Image.new("RGBA", (OUT_W, OUT_H), (0, 0, 0, 0))
    ox = (OUT_W - nw) // 2
    oy = (OUT_H - nh) // 2
    canvas.paste(resized, (ox, oy), resized)

    DST.parent.mkdir(parents=True, exist_ok=True)
    canvas.save(DST, format="PNG")
    print(f"Saved {DST} size={canvas.size} content=({nw}x{nh}) at ({ox},{oy})")


if __name__ == "__main__":
    main()
