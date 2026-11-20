# -*- coding: utf-8 -*-
"""art-scene 专用生成脚本 —— **只生成深海地形 / 道具这 20 张**。

    py generate_scene.py               # 生成全部 20 张
    py generate_scene.py --only floor  # 只生成指定几张（调试用）
    py generate_scene.py --dry         # 只画不写盘，用来快速验证代码不炸

为什么要有这个脚本，而不直接用 `generate.py`：
`generate.py` 会**全量重建 33 张**，而主角 / 怪物那 14 张由另一位画师
（art-fish）并行重画中 —— 跑全量会把他们正在改的文件覆盖掉。
本脚本把写盘名单**硬编码成白名单 + 断言**，从代码上保证不会写到别人的文件。
"""

from __future__ import annotations

import argparse
import io
import os
import sys
import time
import traceback

# Windows 控制台默认 GBK，中文/符号直接乱码。统一成 UTF-8（写失败就退回替换）。
try:
    sys.stdout.reconfigure(encoding="utf-8", errors="replace")
    sys.stderr.reconfigure(encoding="utf-8", errors="replace")
except Exception:
    pass

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)

import core  # noqa: E402

from PIL import Image  # noqa: E402

APP_ROOT = os.path.abspath(os.path.join(HERE, "..", ".."))
OUT_DIR = os.path.join(APP_ROOT, "assets", "sprites")

# ===========================================================================
# 白名单 —— 本画师负责的 20 张（规范 §3「地形 / 物件」整组）
# ===========================================================================
SCENE_NAMES = [
    "floor", "wall", "stairs_up", "stairs_down",
    "door_yellow", "door_blue", "door_red",
    "key_yellow", "key_blue", "key_red",
    "potion_red", "potion_blue", "gem_red", "gem_blue",
    "gold", "sword", "shield", "npc", "shop", "exit",
]
SCENE_SET = frozenset(SCENE_NAMES)
TILE_NAMES = frozenset(["floor", "wall"])

# 另一位画师负责的 14 张 —— 本脚本**永远不写**这些
FISH_NAMES = frozenset([
    "player_down", "player_up", "player_side",
    "slime", "bat", "skeleton", "zombie", "orc",
    "golem", "wraith", "knight", "dragon", "boss",
])
assert not (SCENE_SET & FISH_NAMES), "白名单与 art-fish 的名单重叠！"
assert len(SCENE_NAMES) == 20, "应该是 20 张"


def _polish(img, name):
    """成品收尾：把非 tile 精灵的**极低 alpha 残留**清干净。

    `core.finish()` 已经用 `clean_edges(cutoff=3)` 抹过一遍雾边，但 LANCZOS
    会在发光体（光柱 / 珍珠高光）周围再留下几个 alpha 只有 3~20 的孤立像素。
    肉眼几乎看不见，但它们会以「糊边」的形式出现在截图审查里，也会让
    半透明排序多几个无意义的精灵。这里对**非 tile** 再清一次（tile 不能用：
    地面必须完全不透明，减 alpha 会让窗口底色透出来）。
    """
    if name in TILE_NAMES:
        return img
    r, g, b, a = img.split()
    a = a.point(lambda v: 0 if v < 12 else v)
    return Image.merge("RGBA", (r, g, b, a))


def collect():
    """汇总 terrain + items 两个模块的 build_all()。"""
    import terrain
    import items

    out = {}
    out.update(terrain.build_all())
    out.update(items.build_all())
    return {k: _polish(v, k) for k, v in out.items()}


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--only", nargs="*", default=None,
                    help="只生成指定的名字（空格分隔）")
    ap.add_argument("--dry", action="store_true", help="只画不写盘")
    args = ap.parse_args()

    t0 = time.time()
    images = collect()
    print("rendered %d sprites in %.2fs" % (len(images), time.time() - t0))

    # ---- 硬性校验 1：名单必须与白名单完全一致 ----
    produced = set(images)
    missing = SCENE_SET - produced
    extra = produced - SCENE_SET
    if missing:
        print("!! 缺少：%s" % ", ".join(sorted(missing)))
        return 1
    if extra:
        print("!! 越界（不在我的白名单里）：%s" % ", ".join(sorted(extra)))
        print("   —— 本脚本拒绝写出这几个，请在 terrain/items 的 build_all() 里删掉。")
        return 1

    # ---- 硬性校验 2：绝不碰 art-fish 的 14 张 ----
    assert not (produced & FISH_NAMES), "collect() 里混进了 art-fish 的文件！"

    names = SCENE_NAMES if not args.only else [n for n in SCENE_NAMES
                                               if n in set(args.only)]
    if not names:
        print("!! --only 没匹配到任何名字")
        return 1

    # ---- 硬性校验 3：尺寸 / 模式 / 透明底契约 ----
    tiles = {"floor", "wall"}
    bad = []
    for name in names:
        img = images[name]
        if img.size != (core.SIZE, core.SIZE):
            bad.append("%s 尺寸 %s != (%d, %d)" % (name, img.size, core.SIZE, core.SIZE))
        if img.mode != "RGBA":
            bad.append("%s 模式 %s != RGBA" % (name, img.mode))
        alpha = img.getchannel("A")
        lo, hi = alpha.getextrema()
        if name in tiles and lo != 255:
            bad.append("%s 是 tile，必须完全不透明（alpha 最低 %d）" % (name, lo))
        if name not in tiles and lo != 0:
            bad.append("%s 必须透明底（alpha 最低 %d，说明背景没抠干净）"
                       % (name, lo))
        if name not in tiles and hi != 255:
            bad.append("%s 主体没有不透明像素（alpha 最高 %d）" % (name, hi))
    if bad:
        print("!! 契约校验失败：")
        for b in bad:
            print("   -", b)
        return 1

    if args.dry:
        print("--dry：不写盘。以下将被写出：")
        for n in names:
            print("   %-14s %s %s" % (n, images[n].size, images[n].mode))
        return 0

    os.makedirs(OUT_DIR, exist_ok=True)
    print("writing %d sprites to %s" % (len(names), OUT_DIR))
    for name in names:
        img = images[name]
        assert name in SCENE_SET and name not in FISH_NAMES
        core.save(img, name, OUT_DIR)
        a = img.getchannel("A")
        print("  %-14s %s %s alpha=%s" % (name, img.size, img.mode, a.getextrema()))
    print("\n完成：%d 张，%.1fs" % (len(names), time.time() - t0))
    return 0


if __name__ == "__main__":
    try:
        sys.exit(main())
    except Exception:
        traceback.print_exc()
        sys.exit(1)
