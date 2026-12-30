# -*- coding: utf-8 -*-
"""把 AI 生成的 2×2 序列图（tools/art/ai_src/player_*.png）切成游戏用的动画帧。

    py tools/art/build_player_frames.py

每张源图是 2 列 × 2 行的 4 帧网格、纯品红底。流程：

  1. 抠底：按「与背景色的距离」算软 alpha，再把边缘混进来的品红反算掉；
  2. 去影子：AI 会偷偷在脚下画一条深紫色影子，色相落在品红区间（≈294°），
     角色身上没有这个色相（裙子是 240° 的蓝），所以按色相整片清掉；
  3. 切格 → 丢碎屑；
  4. 定位：**所有动作共用同一个锚点** —— 白色发箍的顶边 y 和水平重心 x。
     AI 把角色在格子里摆的位置每格都不一样（实测同一张图里 cx 差 47px），
     按包围盒居中等于把摆位抖动当成动作；发箍每一帧都在、位置最稳，
     而且尾巴甩到哪都不会动它（攻击帧的尾巴会扫过头顶、扫过脚下）。
  5. 缩放：整张图共用一个 scale（角色大小在帧间不许变），而且**所有动作的
     角色大小必须一致** —— 先用走路图量出「发箍顶 → 脚底」在成品里的像素数，
     攻击/待机图按同一把尺子反推自己的 scale，否则走→攻会突然变大变小。

输出 256×256，内容区仍是纵向 67..249（board_view.gd 的 ANIM_CONTENT_TOP /
ANIM_CONTENT_BOTTOM）。攻击帧的尾巴会扫出内容区，所以 board_view 画攻击帧时
取整张画布，尾巴不会被裁掉。
"""

from __future__ import annotations

import os
import sys

import numpy as np
from PIL import Image

try:
    sys.stdout.reconfigure(encoding="utf-8", errors="replace")
except Exception:
    pass

HERE = os.path.dirname(os.path.abspath(__file__))
SRC = os.path.join(HERE, "ai_src")
ANIM = os.path.join(os.path.dirname(os.path.dirname(HERE)), "assets", "sprites", "anim")
PREVIEW = os.path.join(os.path.dirname(os.path.dirname(HERE)), "docs", "player_frames_preview.png")

CANVAS = 256
CONTENT_TOP = 67          # 与 board_view.gd 的 ANIM_CONTENT_TOP 一致
CONTENT_BOTTOM = 249      # 与 board_view.gd 的 ANIM_CONTENT_BOTTOM 一致
CONTENT_H = CONTENT_BOTTOM - CONTENT_TOP

## 攻击帧的尾巴会甩出 256 画布（实测切掉 10~17px），所以攻击帧用更大的画布：
## 角色大小、锚点完全不变，只是四边各多出 PAD 像素给尾巴。
## board_view.gd 画攻击帧时取整张画布，PAD 必须和这里一致。
ATTACK_CANVAS = 384
ATTACK_PAD = (ATTACK_CANVAS - CANVAS) // 2

# action -> 源图、网格、定位方式、参考帧、是否镜像出另一个方向
#   walk：逐帧脚底贴 y=249（走路的起伏靠帧本身），scale 取整张图最高的帧
#   pose：逐帧按发箍对齐（尾巴会扫出身体轮廓），scale 由走路图量出的尺子反推
SHEETS = {
    "idle": {"src": "player_idle.png", "cols": 2, "rows": 2, "mode": "stand", "ref": 0},
    "walk_down": {"src": "player_walk_down.png", "cols": 2, "rows": 2, "mode": "walk"},
    "walk_up": {"src": "player_walk_up.png", "cols": 2, "rows": 2, "mode": "walk"},
    "walk_left": {"src": "player_walk_left.png", "cols": 2, "rows": 2, "mode": "walk",
                  "mirror": "walk_right"},
    "attack_down": {"src": "player_attack_down.png", "cols": 2, "rows": 2, "mode": "pose",
                    "ref": 0, "canvas": ATTACK_CANVAS},
    "attack_up": {"src": "player_attack_up.png", "cols": 2, "rows": 2, "mode": "pose",
                  "ref": 0, "canvas": ATTACK_CANVAS},
    "attack_left": {"src": "player_attack_left.png", "cols": 2, "rows": 2, "mode": "pose",
                    "ref": 1, "canvas": ATTACK_CANVAS, "mirror": "attack_right"},
}


def matte(img: Image.Image, tol_lo: float = 26.0, tol_hi: float = 84.0) -> Image.Image:
    a = np.asarray(img.convert("RGB")).astype(np.float32)
    border = np.concatenate([a[0], a[-1], a[:, 0], a[:, -1]])
    bg = np.median(border, axis=0)
    dist = np.sqrt(((a - bg) ** 2).sum(axis=2))
    alpha = np.clip((dist - tol_lo) / (tol_hi - tol_lo), 0.0, 1.0)

    # 脚下影子 / 溅到角色身上的品红：色相在 275°~345° 且有饱和度 → 直接清掉。
    mx = a.max(axis=2)
    mn = a.min(axis=2)
    d = mx - mn
    r, g, b = a[..., 0], a[..., 1], a[..., 2]
    with np.errstate(invalid="ignore", divide="ignore"):
        hue = np.where(mx == r, ((g - b) / np.maximum(d, 1e-5)) % 6.0,
                       np.where(mx == g, (b - r) / np.maximum(d, 1e-5) + 2.0,
                                (r - g) / np.maximum(d, 1e-5) + 4.0)) * 60.0
    sat = np.where(mx > 1e-5, d / np.maximum(mx, 1e-5), 0.0)
    stain = (hue >= 275.0) & (hue <= 345.0) & (sat > 0.18) & (d > 8.0)
    alpha = np.where(stain, 0.0, alpha)

    safe = np.maximum(alpha, 1e-4)[..., None]
    fg = np.clip((a - bg * (1.0 - alpha)[..., None]) / safe, 0.0, 255.0)
    out = np.dstack([fg, alpha * 255.0]).astype(np.uint8)
    return Image.fromarray(out, "RGBA")


def drop_specks(img: Image.Image, min_area: int = 60) -> Image.Image:
    """丢掉与主体不相连的小碎屑（抠底残留、水印碎片）。"""
    a = np.asarray(img.getchannel("A"))
    solid = a > 24
    h, w = solid.shape
    seen = np.zeros_like(solid, dtype=bool)
    keep = np.zeros_like(solid, dtype=bool)
    for y0 in range(h):
        for x0 in range(w):
            if not solid[y0, x0] or seen[y0, x0]:
                continue
            stack = [(y0, x0)]
            seen[y0, x0] = True
            pts = []
            while stack:
                y, x = stack.pop()
                pts.append((y, x))
                for ny, nx in ((y + 1, x), (y - 1, x), (y, x + 1), (y, x - 1)):
                    if 0 <= ny < h and 0 <= nx < w and solid[ny, nx] and not seen[ny, nx]:
                        seen[ny, nx] = True
                        stack.append((ny, nx))
            if len(pts) >= min_area:
                ys, xs = zip(*pts)
                keep[ys, xs] = True
    out = img.copy()
    out.putalpha(Image.fromarray(np.where(keep, a, 0).astype(np.uint8), "L"))
    return out


def bbox(img: Image.Image) -> tuple[int, int, int, int]:
    bb = img.getchannel("A").point(lambda v: 255 if v > 24 else 0).getbbox()
    return bb if bb else (0, 0, img.size[0], img.size[1])


def slice_sheet(img: Image.Image, cols: int, rows: int) -> list[Image.Image]:
    w, h = img.size
    cw, ch = w // cols, h // rows
    return [img.crop((c * cw, r * ch, (c + 1) * cw, (r + 1) * ch))
            for r in range(rows) for c in range(cols)]


def head_anchor(img: Image.Image) -> tuple[int, float]:
    """白色发箍的顶边 y 和那一段的水平重心 x。

    攻击帧的尾巴会扫到脚下、甚至扫过头顶，按包围盒对齐会把整个人拽走；
    发箍是每一帧都在、且位置最稳的部分，所以所有动作都按它定位。
    """
    a = np.asarray(img.convert("RGBA")).astype(np.int32)
    alpha = a[..., 3]
    white = (a[..., :3].min(axis=2) > 185) & (alpha > 128)
    bb = bbox(img)
    band_h = max(6, int((bb[3] - bb[1]) * 0.10))
    rows = np.where(white.any(axis=1))[0]
    if rows.size == 0:
        top = bb[1]
        band = alpha[top:top + band_h].astype(np.float32)
    else:
        top = int(rows[0])
        band = white[top:top + band_h].astype(np.float32)
    xs = np.arange(band.shape[1], dtype=np.float32)
    total = float(band.sum())
    cx = float((band.sum(axis=0) * xs).sum() / max(total, 1e-5))
    return top, cx


def head_width(img: Image.Image) -> int:
    """发箍那一段的宽度（成品里用来核对各动作的头大小是否一致）。"""
    a = np.asarray(img.convert("RGBA")).astype(np.int32)
    white = (a[..., :3].min(axis=2) > 185) & (a[..., 3] > 128)
    rows = np.where(white.any(axis=1))[0]
    if rows.size == 0:
        return 0
    top = int(rows[0])
    bb = bbox(img)
    band = white[top:top + max(6, int((bb[3] - bb[1]) * 0.10))]
    cols = np.where(band.any(axis=0))[0]
    return int(cols[-1] - cols[0] + 1) if cols.size else 0


def paste(canvas: Image.Image, small: Image.Image, x: int, y: int) -> str:
    """贴上去，允许越界；返回被画布边界切掉的像素数（0 = 没切）。"""
    over = max(0, -x) + max(0, -y) \
        + max(0, x + small.size[0] - canvas.size[0]) \
        + max(0, y + small.size[1] - canvas.size[1])
    sx0, sy0 = max(0, -x), max(0, -y)
    sx1 = min(small.size[0], canvas.size[0] - x)
    sy1 = min(small.size[1], canvas.size[1] - y)
    if sx1 > sx0 and sy1 > sy0:
        canvas.alpha_composite(small.crop((sx0, sy0, sx1, sy1)), (x + sx0, y + sy0))
    return "切掉 %dpx" % over if over else ""


def load_cells(cfg: dict) -> list[Image.Image]:
    sheet = matte(Image.open(os.path.join(SRC, cfg["src"])))
    return [drop_specks(c) for c in slice_sheet(sheet, cfg["cols"], cfg["rows"])]


def build_walk(cells: list[Image.Image], scale: float | None = None) -> tuple[list[Image.Image], float]:
    boxes = [bbox(c) for c in cells]
    if scale is None:
        union_h = max(b[3] - b[1] for b in boxes)
        union_w = max(b[2] - b[0] for b in boxes)
        scale = CONTENT_H / float(union_h)
        if union_w * scale > CANVAS - 8:
            scale = (CANVAS - 8) / float(union_w)
    frames = []
    for i, (cell, bb) in enumerate(zip(cells, boxes)):
        _, cx = head_anchor(cell)
        crop = cell.crop(bb)
        nw = max(1, int(round(crop.size[0] * scale)))
        nh = max(1, int(round(crop.size[1] * scale)))
        small = crop.resize((nw, nh), Image.LANCZOS)
        canvas = Image.new("RGBA", (CANVAS, CANVAS), (0, 0, 0, 0))
        x = int(round(CANVAS * 0.5 - (cx - bb[0]) * scale))
        y = CONTENT_BOTTOM - nh
        note = paste(canvas, small, x, y)
        if note:
            print("    第 %d 帧 %s" % (i, note))
        frames.append(canvas)
    return frames, scale


def build_stand(cells: list[Image.Image], ref: int,
                hb_feet_out: float) -> tuple[list[Image.Image], float]:
    """待机：脚底钉在 y=249（呼吸的起伏靠帧自己），scale 由尺子反推。"""
    ref_top, _ = head_anchor(cells[ref])
    scale = hb_feet_out / float(bbox(cells[ref])[3] - ref_top)
    return build_walk(cells, scale)


def build_pose(cells: list[Image.Image], ref: int,
               hb_top_out: float, hb_feet_out: float,
               canvas_size: int = CANVAS) -> tuple[list[Image.Image], float]:
    boxes = [bbox(c) for c in cells]
    ref_top, _ = head_anchor(cells[ref])
    body_h = boxes[ref][3] - ref_top
    scale = hb_feet_out / float(body_h)
    pad = (canvas_size - CANVAS) // 2
    frames = []
    for i, (cell, bb) in enumerate(zip(cells, boxes)):
        top, cx = head_anchor(cell)
        crop = cell.crop(bb)
        nw = max(1, int(round(crop.size[0] * scale)))
        nh = max(1, int(round(crop.size[1] * scale)))
        small = crop.resize((nw, nh), Image.LANCZOS)
        canvas = Image.new("RGBA", (canvas_size, canvas_size), (0, 0, 0, 0))
        x = int(round(canvas_size * 0.5 - (cx - bb[0]) * scale))
        y = int(round(hb_top_out + pad - (top - bb[1]) * scale))
        note = paste(canvas, small, x, y)
        if note:
            print("    第 %d 帧 %s" % (i, note))
        frames.append(canvas)
    return frames, scale


def save_frames(action: str, frames: list[Image.Image]) -> None:
    for i, f in enumerate(frames):
        f.save(os.path.join(ANIM, "%s_%03d.png" % (action, i)))


def preview(groups: dict[str, list[Image.Image]]) -> None:
    from PIL import ImageDraw
    names = [n for n in groups if groups[n]]
    if not names:
        return
    cell = 176
    cols = 4
    rows = len(names)
    sheet = Image.new("RGBA", (cols * cell + 150, rows * (cell + 6)), (14, 24, 32, 255))
    d = ImageDraw.Draw(sheet)
    for r, name in enumerate(names):
        d.text((8, r * (cell + 6) + cell // 2), name, fill=(200, 226, 236))
        for c, f in enumerate(groups[name][:cols]):
            sheet.alpha_composite(f.resize((cell, cell), Image.LANCZOS), (150 + c * cell, r * (cell + 6)))
    sheet.save(PREVIEW)
    print("预览 ->", PREVIEW)


def main() -> None:
    os.makedirs(ANIM, exist_ok=True)
    groups: dict[str, list[Image.Image]] = {}

    # 走路图先出：它们量出「发箍顶 → 脚底」在成品里的像素数，
    # 攻击/待机图按这把尺子反推 scale，角色大小才不会在动作之间跳。
    hb_tops: list[float] = []
    for action, cfg in SHEETS.items():
        if cfg["mode"] != "walk":
            continue
        if not os.path.exists(os.path.join(SRC, cfg["src"])):
            print("  %-12s 跳过（缺 %s）" % (action, cfg["src"]))
            continue
        frames, scale = build_walk(load_cells(cfg))
        hb_tops.append(sum(head_anchor(f)[0] for f in frames) / float(len(frames)))
        print("  %-12s %d 帧  scale=%.3f  头宽=%d" % (action, len(frames), scale, head_width(frames[0])))
        save_frames(action, frames)
        groups[action] = frames
        mirror = cfg.get("mirror")
        if mirror:
            flipped = [f.transpose(Image.FLIP_LEFT_RIGHT) for f in frames]
            save_frames(mirror, flipped)
            groups[mirror] = flipped
            print("  %-12s %d 帧（%s 镜像）" % (mirror, len(flipped), action))

    if not hb_tops:
        print("没有走路图，量不出尺子，攻击/待机帧跳过")
        preview(groups)
        return
    hb_top_out = sum(hb_tops) / float(len(hb_tops))
    hb_feet_out = CONTENT_BOTTOM - hb_top_out
    print("  尺子：发箍顶 y=%.1f，脚底 y=%d（发箍顶→脚底 %.1fpx）"
          % (hb_top_out, CONTENT_BOTTOM, hb_feet_out))

    for action, cfg in SHEETS.items():
        if cfg["mode"] == "walk":
            continue
        if not os.path.exists(os.path.join(SRC, cfg["src"])):
            print("  %-12s 跳过（缺 %s）" % (action, cfg["src"]))
            continue
        cells = load_cells(cfg)
        if cfg["mode"] == "stand":
            frames, scale = build_stand(cells, int(cfg.get("ref", 0)), hb_feet_out)
        else:
            frames, scale = build_pose(cells, int(cfg.get("ref", 0)), hb_top_out, hb_feet_out,
                                       int(cfg.get("canvas", CANVAS)))
        print("  %-12s %d 帧  scale=%.3f  头宽=%d" % (action, len(frames), scale, head_width(frames[0])))
        save_frames(action, frames)
        groups[action] = frames
        mirror = cfg.get("mirror")
        if mirror:
            flipped = [f.transpose(Image.FLIP_LEFT_RIGHT) for f in frames]
            save_frames(mirror, flipped)
            groups[mirror] = flipped
            print("  %-12s %d 帧（%s 镜像）" % (mirror, len(flipped), action))

    preview(groups)


if __name__ == "__main__":
    main()
