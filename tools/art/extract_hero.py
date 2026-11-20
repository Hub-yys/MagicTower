"""
从用户提供的参考图直接生成主角精灵（256x256）。

思路：不手工重绘，而是**从参考图抠出角色本体**，去掉背景，缩放到游戏尺寸。
这样能最大程度保证"像"，绕开"像素画手绘做不到"的瓶颈。

用法： py tools/art/extract_hero.py
产出： assets/sprites/player_down.png  (256x256)
"""

import sys
from pathlib import Path

from PIL import Image, ImageFilter

ART = Path(__file__).parent
ROOT = ART.parent.parent
REF = ART / "_ref_char.png"
OUT_DIR = ROOT / "assets" / "sprites"

TARGET = 256


def flood_bg_to_alpha(im: Image.Image, tol: int = 26) -> Image.Image:
    """从四边向内 flood fill，把背景变成透明（背景是浅灰白渐变）。"""
    im = im.convert("RGBA")
    w, h = im.size
    px = im.load()

    # 采样四角与四边中点，估计背景色
    samples = [
        px[2, 2], px[w - 3, 2], px[2, h - 3], px[w - 3, h - 3],
        px[w // 2, 1], px[1, h // 2], px[w - 2, h // 2],
    ]
    br = sum(s[0] for s in samples) / len(samples)
    bg = sum(s[1] for s in samples) / len(samples)
    bb = sum(s[2] for s in samples) / len(samples)
    print(f"  背景色估计 RGB=({br:.0f},{bg:.0f},{bb:.0f})")

    visited = bytearray(w * h)
    stack = []
    for x in range(w):
        stack.append((x, 0))
        stack.append((x, h - 1))
    for y in range(h):
        stack.append((0, y))
        stack.append((w - 1, y))

    while stack:
        x, y = stack.pop()
        if x < 0 or y < 0 or x >= w or y >= h:
            continue
        idx = y * w + x
        if visited[idx]:
            continue
        r, g, b, a = px[x, y]
        if a == 0:
            visited[idx] = 1
            continue
        # 与背景色的距离
        d = abs(r - br) + abs(g - bg) + abs(b - bb)
        if d > tol * 3:
            continue
        visited[idx] = 1
        px[x, y] = (r, g, b, 0)
        stack.append((x + 1, y))
        stack.append((x - 1, y))
        stack.append((x, y + 1))
        stack.append((x, y - 1))
    return im


def trim_and_fit(im: Image.Image, size: int = TARGET, pad: float = 0.96) -> Image.Image:
    """按不透明区域裁剪，等比缩放并居中放进 size×size。"""
    bbox = im.getbbox()
    if bbox is None:
        raise SystemExit("抠图后全空，背景检测失败")
    im = im.crop(bbox)
    w, h = im.size
    scale = (size * pad) / max(w, h)
    nw, nh = max(1, round(w * scale)), max(1, round(h * scale))
    im = im.resize((nw, nh), Image.LANCZOS)

    canvas = Image.new("RGBA", (size, size), (0, 0, 0, 0))
    canvas.paste(im, ((size - nw) // 2, (size - nh) // 2), im)
    return canvas


def main() -> int:
    if not REF.exists():
        print(f"缺少参考图: {REF}")
        return 1

    print(f"读取参考图 {REF.name} ...")
    src = Image.open(REF)
    print(f"  原始尺寸 {src.size}")

    print("抠背景（从四边 flood fill）...")
    cut = flood_bg_to_alpha(src)

    # 轻微收缩边缘，去掉残留的半透明灰边
    alpha = cut.getchannel("A")
    alpha = alpha.filter(ImageFilter.MinFilter(3))
    alpha = alpha.filter(ImageFilter.GaussianBlur(0.6))
    cut.putalpha(alpha)

    print("裁剪 + 缩放 ...")
    hero = trim_and_fit(cut, TARGET)

    OUT_DIR.mkdir(parents=True, exist_ok=True)
    # 只写 down（正面）—— 这张参考图就是正面
    out = OUT_DIR / "player_down.png"
    hero.save(out)
    print(f"  写出 {out}  ({hero.size[0]}x{hero.size[1]})")

    # 同时存一份放大预览，便于肉眼检查
    prev = hero.resize((TARGET * 2, TARGET * 2), Image.NEAREST)
    prev_path = ART / "_hero_from_ref_preview.png"
    prev.save(prev_path)
    print(f"  预览 {prev_path}")

    # 统计
    a = hero.getchannel("A")
    solid = sum(1 for v in a.getdata() if v > 16)
    print(f"  不透明像素 {solid} / {TARGET*TARGET} = {solid*100/(TARGET*TARGET):.1f}%")
    return 0


if __name__ == "__main__":
    sys.exit(main())
