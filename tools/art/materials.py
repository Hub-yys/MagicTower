# -*- coding: utf-8 -*-
"""升阶材料 / 矿石晶簇（第六十一轮，用户 m04097 需求 2）。

  淬潮石 → 绿   凝露珠 → 蓝   深渊紫晶 → 紫   鎏金珊瑚 → 金   炽血珊瑚 → 红

为什么单独一个文件而不是并进 `items.py`：`items.py` 的 `__main__` 会重建
全部 12 张旧精灵，而这一轮只新增 5 张。并进去等于顺手改动 12 个既有资产的
字节 —— 一次「只想加图」的改动不该有那种风险。造型仍然完全遵守同一套规范
（`core.Canvas` + 统一光照 + 统一描边 + 接触阴影），所以并排放着看不出接缝。

## 识别设计

三件事，缺一不可：

1. **颜色 = 目标品级色**。这里的色值不是随手挑的，直接取自
   `src/book_data.h` 的 `grade_color()`（白 #e6e9ec / 绿 #4ade80 / 蓝 #60a5fa /
   紫 #c084fc / 金 #fbbf24 / 红 #f87171）。玩家在袋子里看到边框是绿的、
   晶簇也是绿的，不用读文字就知道这颗能把武器升到绿。
2. **造型必须是「矿」而不是「宝石」**。既有的 `gem_red`（红珍珠球）与
   `gem_blue`（六面切工）都是**单颗、抛光、无底座**；材料则是一簇
   **高低不一的棱柱晶簇 + 深色母岩 + 碎屑**。哪怕灰度下也不会拿错 ——
   把材料当成宝石塞进嘴里，是这个系统最贵的误操作。
3. **母岩压住重心**。晶簇直接长在画布中央会像浮空的箭头；一块深色母岩
   把它「种」在地面上，小尺寸下才立得住。
"""

from __future__ import annotations

import palette as P
import core


# ---------------------------------------------------------------------------
# 品级色板 —— 必须与 src/book_data.h 的 grade_color() 一致。
# 改任何一边都要同步另一边，否则「袋子里的晶簇颜色」会与「武器边框颜色」
# 对不上，而玩家正是靠这两个颜色相等来判断该拖给谁。
# ---------------------------------------------------------------------------
GRADE_MATERIALS = [
    # (sprite 名, 品级名, 目标品级, 主色)
    ("gem_up_green", "淬潮石", 2, "#4ade80"),
    ("gem_up_blue", "凝露珠", 3, "#60a5fa"),
    ("gem_up_purple", "深渊紫晶", 4, "#c084fc"),
    ("gem_up_gold", "鎏金珊瑚", 5, "#fbbf24"),
    ("gem_up_red", "炽血珊瑚", 6, "#f87171"),
]


def _shades(base_hex):
    """一个主色 → (dark, base, light, spec) 四档。

    纯按比例压暗/提亮而不是另配一套色：材料的主色必须能被读成
    「就是那个品级色」，一旦为了好看换色相，和边框的对应关系就断了。
    """
    dark = core.scale_color(base_hex, 0.40)
    base = core.mix(base_hex, "#0d2a33", 0.18)      # 入水一点，贴深海调
    light = core.mix(base_hex, "#ffffff", 0.34)
    spec = core.mix(base_hex, "#ffffff", 0.80)
    return dark, base, light, spec


def _shard(c, cx, base_y, half_w, height, dark, base, light, spec, lean=0.0):
    """一根棱柱晶簇：锥形剪影 + 左受光/右背光两个面 + 中脊高光。

    ``lean`` 让顶端左右偏一点 —— 三根全都笔直朝上会排成篱笆，看起来
    像「四个一样的图标」，而材料要能一眼数出是「一簇」。
    """
    tip_x = cx + lean
    shoulder_y = base_y - height * 0.74

    # 剪影：底面 → 两侧收窄 → 尖端
    sil = [(cx - half_w, base_y),
           (cx - half_w * 0.80, shoulder_y),
           (tip_x, base_y - height),
           (cx + half_w * 0.80, shoulder_y),
           (cx + half_w, base_y)]
    c.poly(sil, dark)

    # 左面受光：**不能直接用 light**。整根晶簇有一半面积是这个面，
    # 用最亮档会让四张图在袋子里看起来都发白、和品级色对不上
    # （第一版就是这样，绿变成了浅橄榄、红变成了奶粉）。
    # 只往 base 提一档，饱和的主色才留得住。
    c.poly([(cx - half_w * 0.94, base_y),
            (cx - half_w * 0.78, shoulder_y),
            (tip_x, base_y - height),
            (tip_x + half_w * 0.06, base_y)], core.mix(base, light, 0.42))
    # 右面背光：往 dark 压，但不压到底 —— 压到纯 dark 就和描边糊在一起，
    # 晶体轮廓在深色袋底上会变成一个整体色块。
    c.poly([(tip_x + half_w * 0.06, base_y),
            (tip_x, base_y - height),
            (cx + half_w * 0.80, shoulder_y),
            (cx + half_w * 0.94, base_y)], core.mix(dark, base, 0.30))

    # 中脊（晶面的折线）—— 小尺寸下这条线比任何明暗都更能读出「晶体」
    c.line([(tip_x, base_y - height * 0.96), (tip_x + half_w * 0.05, base_y - half_w * 0.10)],
           spec, 1.15, cap=False)
    # 尖端的一点点自发亮（水晶透光的招牌）
    c.circle(tip_x, base_y - height * 0.90, half_w * 0.12, spec)


def draw_material(idx):
    """idx 0..4 → 淬潮石/凝露珠/深渊紫晶/鎏金珊瑚/炽血珊瑚。"""
    _name, _grade_name, _target, base_hex = GRADE_MATERIALS[idx]
    dark, base, light, spec = _shades(base_hex)
    c = core.Canvas()

    # ---- 母岩：深色石块，压住重心 ----
    c.ellipse(0.0, 0.62, 0.62, 0.24, P.STONE_DARK)
    c.ellipse(-0.06, 0.58, 0.52, 0.18, P.STONE_BASE)
    c.ellipse(-0.16, 0.52, 0.26, 0.08, P.STONE_LIGHT)
    # 母岩上的裂纹（石头的语言，和宝石的抛光面区分开）
    c.line([(-0.40, 0.66), (-0.12, 0.72), (0.16, 0.66)], P.STONE_DARK, 1.0, cap=False)
    c.line([(0.10, 0.78), (0.34, 0.74)], P.STONE_DARK, 1.0, cap=False)

    # ---- 三根晶簇：后排高、前排矮，先画后排 ----
    _shard(c, -0.02, 0.56, 0.20, 1.02, dark, base, light, spec, lean=0.06)   # 主晶（最高）
    _shard(c, -0.40, 0.60, 0.15, 0.62, dark, base, light, spec, lean=-0.07)  # 左副晶
    _shard(c, 0.34, 0.62, 0.16, 0.72, dark, base, light, spec, lean=0.05)    # 右副晶

    # ---- 散落的碎屑（材料是「采」出来的，不是「捡」到的）----
    for (sx, sy, sr) in [(-0.60, 0.80, 0.055), (0.56, 0.84, 0.045),
                         (0.18, 0.88, 0.038)]:
        c.ellipse(sx, sy + sr * 0.25, sr, sr * 0.66, dark)
        c.poly([(sx - sr, sy), (sx, sy - sr * 1.5), (sx + sr, sy)], light)
        c.ellipse(sx - sr * 0.25, sy - sr * 0.35, sr * 0.34, sr * 0.22, spec)

    # ---- 接触阴影（不参与描边）----
    c.paint_ghost(c.ellipse_mask(0.0, 0.86, 0.56, 0.075),
                  core.with_alpha(P.SEA_SHADOW, 0.55))
    return c.finish()


def build_all():
    out = {}
    for i, (name, _gn, _tgt, _hex) in enumerate(GRADE_MATERIALS):
        out[name] = draw_material(i)
    return out


if __name__ == "__main__":
    import os

    here = os.path.dirname(os.path.abspath(__file__))
    root = os.path.abspath(os.path.join(here, "..", ".."))
    dest = os.path.join(root, "assets", "sprites")
    for name, img in build_all().items():
        core.save(img, name, dest)
        print("  %-14s %s" % (name, img.size))
