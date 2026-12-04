# art/ 美术工具

- `fonts/fusion-pixel-full.ttf`：Fusion Pixel 12px 完整字体（OFL 1.1，作者 TakWolf），只作为裁剪源，不打包。
- `subset_font.py`：裁剪出 `assets/Fonts/FusionPixel12.ttf`（GB2312 一级汉字 + 标点 + 代码里出现的所有字符）。**新增文案后重新运行**，输出里会列出字体缺字。
- `render_preview.py`：把 `tests/preview.lua` 录下的 NanoVG 绘制指令栅格化成 PNG（2 倍图，输出到 `build/preview/`），用于美术定调时看图；不是引擎渲染，不做真机验收。

```bash
python3 art/subset_font.py
```

```bash
lua5.4 tests/preview.lua && python3 art/render_preview.py
```

美术定调说明见 `docs/设计方案.md` 第 12 节。
