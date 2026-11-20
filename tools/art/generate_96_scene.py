# -*- coding: utf-8 -*-
"""96×96 生成脚本 —— 只写**地形/道具 20 张 + 怪物 10 张**，共 30 张。

    py generate_96_scene.py              # 生成全部 30 张
    py generate_96_scene.py --only floor wall
    py generate_96_scene.py --dry        # 只画不写盘

## 为什么要有这个脚本（而不是用 generate.py）
`generate.py` 会全量重建 33 张 —— 其中 **3 张主角（player_down/up/side）
由 art-chibi 并行重画中**，跑全量会覆盖掉他的工作。
本脚本把写盘名单**硬编码成白名单 + 三道断言**，从代码层面保证不会写到主角。

## 96px 改造要点（docs/ART_STYLE_WHALE.md §3）
* 尺寸全部由 `core.SIZE` 派生，脚本里不出现尺寸字面量；
* 不是拉伸：画布从 192 提到 256（4× 超采样），细节密度与线宽同步提升；
* `floor` / `wall` 走环绕降采样，保持零接缝（见 terrain._tile_render）。
"""

from __future__ import annotations

import argparse
import os
import sys
import time
import traceback

try:
    sys.stdout.reconfigure(encoding="utf-8", errors="replace")
    sys.stderr.reconfigure(encoding="utf-8", errors="replace")
except Exception:
    pass

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)

from PIL import Image  # noqa: E402

import core  # noqa: E402

APP_ROOT = os.path.abspath(os.path.join(HERE, "..", ".."))
OUT_DIR = os.path.join(APP_ROOT, "assets", "sprites")

# ===========================================================================
# 白名单 —— 本画师负责的 30 张（规范 §3：地形/物件 20 + 怪物 10）
# ===========================================================================
TERRAIN_NAMES = ["floor", "wall", "stairs_up", "stairs_down"]
DOOR_NAMES = ["door_yellow", "door_blue", "door_red"]
KEY_NAMES = ["key_yellow", "key_blue", "key_red"]
POTION_NAMES = ["potion_red", "potion_blue"]
GEM_NAMES = ["gem_red", "gem_blue"]
MISC_NAMES = ["gold", "sword", "shield", "npc", "shop", "exit"]
MONSTER_NAMES = ["slime", "bat", "skeleton", "zombie", "orc",
                 "golem", "wraith", "knight", "dragon", "boss"]

SCENE_NAMES = (TERRAIN_NAMES + DOOR_NAMES + KEY_NAMES + POTION_NAMES
               + GEM_NAMES + MISC_NAMES)
ALL_NAMES = SCENE_NAMES + MONSTER_NAMES
ALL_SET = frozenset(ALL_NAMES)
TILE_NAMES = frozenset(["floor", "wall"])

# 主角 3 张 —— 归 art-chibi，本脚本**永远不写**
PLAYER_NAMES = frozenset(["player_down", "player_up", "player_side"])

assert len(SCENE_NAMES) == 20, "地形/道具应为 20 张，实际 %d" % len(SCENE_NAMES)
assert len(MONSTER_NAMES) == 10, "怪物应为 10 张，实际 %d" % len(MONSTER_NAMES)
assert len(ALL_NAMES) == 30, "合计应为 30 张，实际 %d" % len(ALL_NAMES)
assert not (ALL_SET & PLAYER_NAMES), "白名单与 art-chibi 的主角重叠！"


def _polish(img, name):
    """成品收尾：把非 tile 精灵的**极低 alpha 残留 / 孤立雾点**清干净。

    两个阶段：
      1. **阈值清理**：alpha < 12 直接归零 —— LANCZOS 在大面积发光体周围留下的
         亚阈值残渣。
      2. **孤立雾点清理**：alpha 仍偏低（< 64）且**周围没有实心邻居**的像素归零。
         这类点是超采样降采样时从描边/光晕边缘甩出来的"飞点"，肉眼几乎看不见，
         但在白底截图里会是一个发亮的小点。真正的发光体是**连成一片**的，
         周围一定有实心像素，所以这条规则不会误伤光晕。

    tile 两阶段都跳过：地面必须完全不透明，减 alpha 会让窗口底色透出来。
    """
    if name in TILE_NAMES:
        return img

    r, g, b, a = img.split()
    a = a.point(lambda v: 0 if v < 12 else v)

    px = a.load()
    w, h = a.size
    drop = []
    for y in range(h):
        for x in range(w):
            v = px[x, y]
            if v == 0 or v >= 64:
                continue
            # 3×3 邻域里有没有"实心"像素（>= 200）
            solid = False
            for dy in (-1, 0, 1):
                for dx in (-1, 0, 1):
                    if dx == 0 and dy == 0:
                        continue
                    nx, ny = x + dx, y + dy
                    if 0 <= nx < w and 0 <= ny < h and px[nx, ny] >= 200:
                        solid = True
                        break
                if solid:
                    break
            if not solid:
                drop.append((x, y))
    for (x, y) in drop:
        px[x, y] = 0

    return Image.merge("RGBA", (r, g, b, a))


def collect():
    """汇总 terrain / items / monsters 三个模块的 build_all()。"""
    import terrain
    import items
    import monsters

    out = {}
    out.update(terrain.build_all())
    out.update(items.build_all())
    out.update(monsters.build_all())
    return {k: _polish(v, k) for k, v in out.items()}


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--only", nargs="*", default=None,
                    help="只生成指定的名字（空格分隔）")
    ap.add_argument("--dry", action="store_true", help="只画不写盘")
    args = ap.parse_args()

    print("core.SIZE=%d  SS=%d  CANVAS=%d  OUTLINE_W=%.2f"
          % (core.SIZE, core.SS, core.CANVAS, core.OUTLINE_W))

    t0 = time.time()
    images = collect()
    print("rendered %d sprites in %.2fs" % (len(images), time.time() - t0))

    # ---- 校验 1：名单必须与白名单完全一致 ----
    produced = set(images)
    missing = ALL_SET - produced
    extra = produced - ALL_SET
    if missing:
        print("!! 缺少：%s" % ", ".join(sorted(missing)))
        return 1
    if extra:
        print("!! 越界（不在我的白名单里）：%s" % ", ".join(sorted(extra)))
        return 1

    # ---- 校验 2：绝不碰主角 ----
    assert not (produced & PLAYER_NAMES), "collect() 里混进了主角文件！"

    names = ALL_NAMES if not args.only else [n for n in ALL_NAMES
                                             if n in set(args.only)]
    if not names:
        print("!! --only 没匹配到任何名字")
        return 1

    # ---- 校验 3：尺寸 / 模式 / 透明底契约 ----
    bad = []
    for name in names:
        img = images[name]
        if img.size != (core.SIZE, core.SIZE):
            bad.append("%s 尺寸 %s != (%d, %d)"
                       % (name, img.size, core.SIZE, core.SIZE))
        if img.mode != "RGBA":
            bad.append("%s 模式 %s != RGBA" % (name, img.mode))
        lo, hi = img.getchannel("A").getextrema()
        if name in TILE_NAMES and lo != 255:
            bad.append("%s 是 tile，必须完全不透明（alpha 最低 %d）" % (name, lo))
        if name not in TILE_NAMES and lo != 0:
            bad.append("%s 必须透明底（alpha 最低 %d）" % (name, lo))
        if name not in TILE_NAMES and hi != 255:
            bad.append("%s 主体没有不透明像素（alpha 最高 %d）" % (name, hi))
    if bad:
        print("!! 契约校验失败：")
        for b in bad:
            print("   -", b)
        return 1

    if args.dry:
        print("--dry：不写盘。以下将被写出：")
        for n in names:
            print("   %-14s %s" % (n, images[n].size))
        return 0

    os.makedirs(OUT_DIR, exist_ok=True)
    print("writing %d sprites to %s" % (len(names), OUT_DIR))
    for name in names:
        img = images[name]
        assert name in ALL_SET and name not in PLAYER_NAMES
        core.save(img, name, OUT_DIR)
        print("  %-14s %s alpha=%s"
              % (name, img.size, img.getchannel("A").getextrema()))
    print("\n完成：%d 张，%.1fs" % (len(names), time.time() - t0))
    return 0


if __name__ == "__main__":
    try:
        sys.exit(main())
    except Exception:
        traceback.print_exc()
        sys.exit(1)
