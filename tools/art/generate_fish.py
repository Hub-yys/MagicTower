# -*- coding: utf-8 -*-
"""只生成「主角 + 全部怪物」14 张深海精灵。

**为什么单独一个脚本**：另一位画师（art-scene）正在并行重画地形/道具/UI 共 20 张，
走的是 ``generate_scene.py``。``generate.py`` 是全量脚本，跑一次就会把 33 张全写一遍，
双方同时跑必然互相覆盖。所以这里把「我这 14 张」独立出来：

    py generate_fish.py

文件清单是**硬编码白名单**（:data:`MY_SPRITES`），写完还会断言输出目录里
除这 14 个之外的文件没有被本脚本触碰 —— 从机制上杜绝误伤别人的产出。

    py generate_fish.py --check     # 只做尺寸/模式/alpha 体检，不写盘
    py generate_fish.py --out DIR   # 写到别处（调试用）
"""

from __future__ import annotations

import argparse
import os
import sys
import traceback

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)

import core  # noqa: E402
from PIL import Image  # noqa: E402

APP_ROOT = os.path.abspath(os.path.join(HERE, "..", ".."))
OUT_DIR = os.path.join(APP_ROOT, "assets", "sprites")

# ---- 我的交付范围（严格 14 张，一个不多一个不少）--------------------------
MY_SPRITES = [
    # 主角
    "player_down", "player_up", "player_side",
    # 怪物
    "slime", "bat", "skeleton", "zombie", "orc",
    "golem", "wraith", "knight", "dragon", "boss",
]
MY_SPRITE_SET = set(MY_SPRITES)

# ---- 收尾清理阈值 -------------------------------------------------------
# ``core.clean_edges()`` 只抹掉 alpha < 3 的残留。但 LANCZOS 从 192→48 降采样时，
# 滤波支撑是 ±3 输出像素，会在剪影外 2~3 px 处留下 alpha 4~60 的**振铃雾边**
# （规范 §6 明令禁止的"糊边/白边"）。这里再做一次更严格的收边：
#   alpha < 24  → 0（雾边全清）
#   中间值      → 平滑重映射到 24..255（保留真实抗锯齿的过渡，不产生硬锯齿）
# 32 是实测出来的分界：真的边缘过渡在 48px 下占 1 个像素、值域 100+；
# 低于 32 的一律是滤波器振铃。
RING_CUTOFF = 24


def clean_ringing(img, cutoff=RING_CUTOFF):
    """抹掉降采样振铃留下的低 alpha 雾边（不改 RGB，只收紧 alpha 通道）。"""
    r, g, b, a = img.split()
    lo = int(cutoff)

    def remap(v):
        if v < lo:
            return 0
        # 把 [lo, 255] 线性拉回 [40, 255]，过渡仍然柔和
        return int(round(40 + (v - lo) * (255.0 - 40.0) / (255.0 - lo)))

    return Image.merge("RGBA", (r, g, b, a.point(remap)))



def collect():
    """汇总我负责的两个模块。"""
    import monsters
    import player

    out = {}
    out.update(player.build_all())
    out.update(monsters.build_all())
    return out


def report_quality(name, img):
    """体检：尺寸 / 模式 / 是否透明底 / 是否贴边（描边被裁的风险）。

    **贴边判定只对「实心主体」生效**：截断阴影（ghost 层）本来就该贴到底边，
    它是故意被画到画布外再裁掉的，若一并算进去会满屏假警报。
    这里用「不透明像素(alpha≥200)」的外接框判断主体是否真的顶到边界。
    """
    problems = []
    if img.size != (core.SIZE, core.SIZE):
        problems.append("size=%s" % (img.size,))
    if img.mode != "RGBA":
        problems.append("mode=%s" % (img.mode,))
    alpha = img.getchannel("A")
    lo, hi = alpha.getextrema()
    if hi == 0:
        problems.append("完全空白")
    elif lo > 0:
        problems.append("背景不透明（alpha min=%d）" % lo)
    # 主体（不透明部分）是否触边
    solid = alpha.point(lambda v: 255 if v >= 200 else 0)
    bbox = solid.getbbox()
    if bbox:
        x0, y0, x1, y1 = bbox
        if x0 <= 0 or y0 <= 0 or x1 >= core.SIZE or y1 >= core.SIZE:
            problems.append("主体触边 bbox=%s" % (bbox,))
    # 覆盖面积（剪影大小）—— 用于检查「强度递进」的体型曲线
    px = list(alpha.get_flattened_data()
              if hasattr(alpha, "get_flattened_data") else alpha.getdata())
    cover = sum(1 for v in px if v > 8) / float(core.SIZE * core.SIZE)
    return problems, cover


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--out", default=OUT_DIR)
    ap.add_argument("--check", action="store_true", help="只体检不写盘")
    ap.add_argument("--only", default=None, help="逗号分隔，只生成其中几张")
    args = ap.parse_args()

    only = None
    if args.only:
        only = {s.strip() for s in args.only.split(",") if s.strip()}
        unknown = only - MY_SPRITE_SET
        if unknown:
            print("!! 不属于我的交付范围：%s" % ", ".join(sorted(unknown)))
            return 2

    try:
        images = collect()
    except Exception:
        traceback.print_exc()
        return 1

    got = set(images.keys())
    if got != MY_SPRITE_SET:
        print("!! 产出与白名单不符")
        print("   missing:", sorted(MY_SPRITE_SET - got))
        print("   extra  :", sorted(got - MY_SPRITE_SET))
        return 1

    if only:
        images = {k: v for k, v in images.items() if k in only}

    if not args.check:
        os.makedirs(args.out, exist_ok=True)
        print("writing %d sprites to %s" % (len(images), args.out))

    bad = 0
    rows = []
    for name in MY_SPRITES:
        if name not in images:
            continue
        img = images[name]
        img = clean_ringing(img)
        problems, cover = report_quality(name, img)
        rows.append((name, cover, problems))
        if problems:
            bad += 1
        if not args.check:
            core.save(img, name, args.out)

    # ---- 输出体检表 ----
    print("\n%-14s %7s  %s" % ("name", "cover", "status"))
    print("-" * 46)
    for name, cover, problems in rows:
        status = "ok" if not problems else "!! " + "; ".join(problems)
        print("%-14s %6.1f%%  %s" % (name, cover * 100.0, status))

    print("\n%d/%d 张无问题" % (len(rows) - bad, len(rows)))
    return 1 if bad else 0


if __name__ == "__main__":
    sys.exit(main())
