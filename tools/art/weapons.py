# -*- coding: utf-8 -*-
"""短匕 / 长矛（第六十一轮补图）。

为什么需要这个文件：`src/book_data.h` 的 `book_table()` 里 `dagger`（淬毒短匕）
与 `spear`（骨刺长矛）一直引用这两个 sprite 名，但 `assets/sprites/` 里从来没
有对应的 PNG —— 书页上这两件一直走「缺图降级」（纯色块 + 名字）。第六十一轮
用户 m04097 需求 3 说的是「拖过去应该保持道具的样子不变」，而这两件根本没有
「样子」可言。

为什么单独一个文件而不是并进 `items.py`：同 `materials.py` 的理由 ——
`items.py` 的 `__main__` 会重建全部 12 张既有精灵，只想加 2 张的改动不该
顺手改动另外 12 个资产的字节。造型规范完全一样（`core.Canvas` + 统一光照 +
统一描边 + 接触阴影）。

## 识别设计（三件武器必须**在灰度下**也能分开）

已有的 `sword` 是**剑鱼长吻**：极细长、向尖端收窄、带锯齿、骨白护手、珍珠柄头，
整体是**一根竖线**。新增的两件必须避开这个剪影：

1. **dagger = 短、宽、带毒**。刃是宽厚的水滴形（叶形短刃），长度只有剑的三分
   之二，刃面上有一道**毒液流痕**（苔绿），护手是一小截贝壳边。它要和
   sword 的差别一眼可见 —— 差别在**宽高比**，不在颜色。
2. **spear = 长杆 + 鱼叉头**。下面三分之二是**木杆**（横向只有剑的六分之一
   粗，且带缠绕的绳结），顶端是**带倒钩的骨刺叉头**。sword 是「一根没有
   杆的刃」，spear 是「一根杆上插了个叉」—— 中段有没有杆，是小尺寸下最好的
   区分点。
"""

from __future__ import annotations

import palette as P
import core


def _binding(c, y0, y1, half_w, cord_dark, cord_base):
    """杆上的缠绕绳结：三道斜向绳圈。

    单独画「一个粗矩形」的杆子在小尺寸下会像一根木棍；三道绳结给了它
    「这是被加固过的武器」的信息，也让杆子有了明暗节奏。
    """
    for i in range(3):
        t = i / 2.0
        y = y0 + (y1 - y0) * t
        h = (y1 - y0) * 0.13
        # 斜向的一圈：左低右高（模仿真实缠绕）
        c.poly([(-half_w * 1.35, y + h), (-half_w * 1.35, y),
                (half_w * 1.35, y - h), (half_w * 1.35, y - h * 2.0)],
               cord_dark)
        c.poly([(-half_w * 1.35, y + h * 0.74), (-half_w * 1.35, y + h * 0.10),
                (half_w * 1.35, y - h * 0.90), (half_w * 1.35, y - h * 1.60)],
               cord_base)


# ===========================================================================
# 淬毒短匕 dagger（1×2）
# ===========================================================================
def draw_dagger():
    """叶形短刃 + 毒液流痕 + 贝壳护手。

    长度只到画布中部偏下（尖端 -0.72、柄头 0.74），**明显比 sword 短**；
    刃宽是 sword 的三倍左右 —— 这两个比例差就是玩家区分它们的依据。
    """
    c = core.Canvas()
    tip = (0.02, -0.72)
    guard_y = 0.10

    # ---- 刃：叶形（中段最宽，靠护手处收紧）----
    # ⚠️ 第一版把「最宽处」直接放在护手上方，画出来是一个大三角 ——
    #   和 spear 的叉头剪影撞车。叶形短刃的关键是**中段鼓起、根部收窄**：
    #   根部只有中段的六成宽，这样即使只有 48px 也读得出「刃有腰」。
    blade = [(tip[0], tip[1]),
             (-0.235, -0.30),
             (-0.255, -0.10),
             (-0.150, guard_y),
             (0.150, guard_y),
             (0.255, -0.10),
             (0.240, -0.30)]
    c.poly(blade, P.IRON_DARK)
    # 左受光面 / 右背光面（中脊分界，和晶簇同一套打光逻辑）
    c.poly([tip, (-0.235, -0.30), (-0.255, -0.10), (-0.150, guard_y), (0.02, guard_y)],
           P.IRON_LIGHT)
    c.poly([tip, (0.02, guard_y), (0.150, guard_y), (0.255, -0.10), (0.240, -0.30)],
           P.IRON_BASE)
    # 中脊
    c.line([(tip[0], tip[1] + 0.04), (0.02, guard_y - 0.02)],
           P.IRON_SPEC, 1.2, cap=False)

    # ---- 毒液流痕：刃面上一道苔绿，从上往下越流越宽 ----
    # 这条绿是 dagger 唯一的彩色信息，也是它「淬毒」二字的全部依据。
    # 宽度压在刃宽的 1/3 以内 —— 铺满整面会让刀刃看起来是绿的（塑料剑）。
    c.poly([(-0.10, -0.48), (-0.15, -0.14), (-0.05, -0.11), (-0.02, -0.45)],
           P.MOSS_DARK)
    c.poly([(-0.09, -0.46), (-0.13, -0.16), (-0.08, -0.14), (-0.05, -0.44)],
           P.MOSS_BASE)
    # 滴到护手上的一小颗（毒还在往下流）
    c.circle(-0.09, 0.02, 0.050, P.MOSS_DARK)
    c.circle(-0.105, -0.002, 0.029, P.MOSS_LIGHT)

    # ---- 护手：一小截贝壳弧（比剑的短，匕首的护手不该有剑那么长）----
    c.rect(-0.30, guard_y, 0.32, guard_y + 0.10, P.GOLD_DARK, radius=0.03)
    c.rect(-0.30, guard_y, 0.32, guard_y + 0.04, P.GOLD_BASE, radius=0.03)
    c.rect(-0.27, guard_y + 0.004, -0.08, guard_y + 0.028, P.GOLD_SPEC, radius=0.02)

    # ---- 握柄：皮绳缠绕 ----
    c.rect(-0.105, guard_y + 0.10, 0.135, 0.66, P.LEATHER_DARK, radius=0.03)
    _binding(c, guard_y + 0.17, guard_y + 0.42, 0.110, P.LEATHER_DARK, P.LEATHER_LIGHT)

    # ---- 柄头：一颗小珍珠（和 sword 的柄头同语汇，说明是同一套装备）----
    c.circle(0.015, 0.74, 0.105, P.PEARL_DARK)
    c.circle(0.015, 0.735, 0.082, P.PEARL_BASE)
    c.circle(-0.02, 0.71, 0.034, P.PEARL_SPEC)

    c.paint_ghost(c.ellipse_mask(0.0, 0.88, 0.30, 0.055),
                  core.with_alpha(P.SEA_SHADOW, 0.50))
    return c.finish()


# ===========================================================================
# 骨刺长矛 spear（1×3）
# ===========================================================================
def draw_spear():
    """木杆 + 鱼叉式骨刺头 + 倒钩。

    杆子从 -0.30 一路到 0.90 贯穿下半部，是画面里最长的连续竖线；
    叉头占上面三分之一，两侧带向下的倒钩 —— 这是「矛」而非「剑」的关键。
    """
    c = core.Canvas()
    shaft_hw = 0.085          # 杆半宽：只有 sword 刃根宽度的三分之一
    shaft_top = -0.10
    shaft_bot = 0.92

    # ---- 杆：木质感 + 左受光的高光条 ----
    c.rect(-shaft_hw, shaft_top, shaft_hw, shaft_bot, P.WOOD_DARK, radius=0.04)
    c.rect(-shaft_hw, shaft_top, -shaft_hw * 0.15, shaft_bot, P.WOOD_BASE, radius=0.04)
    c.rect(-shaft_hw * 0.92, shaft_top + 0.04, -shaft_hw * 0.52, shaft_bot - 0.04,
           P.WOOD_LIGHT, radius=0.03)

    # ---- 杆上的缠绳（三段，靠近叉头处最密 —— 受力的地方要加固）----
    _binding(c, -0.02, 0.40, shaft_hw * 1.25, P.LEATHER_DARK, P.LEATHER_LIGHT)

    # ---- 叉头：骨白色的三角主刺 ----
    tip = (0.0, -0.90)
    head_top = -0.10
    c.poly([tip, (-0.30, head_top), (0.30, head_top)], P.BONEWHITE_DARK)
    # 骨刺的左右两个面（骨头的圆柱感来自这里，而不是靠描边）
    c.poly([tip, (-0.30, head_top), (0.0, head_top)], P.BONEWHITE_BASE)
    c.poly([tip, (0.0, head_top), (0.30, head_top)], P.BONEWHITE_DARK)
    c.line([(0.0, tip[1] + 0.10), (0.0, head_top - 0.02)],
           P.BONEWHITE_SPEC, 1.3, cap=False)

    # ---- 倒钩：从金箍底下**长出来**，向下外侧扫出去 ----
    # 这两根是「鱼叉」而不是「长矛」的全部依据，必须明确朝下 ——
    # 朝上就会被读成一顶王冠（塔主那顶踩过这个坑）。
    #
    # ⚠️ 第一版从 (±0.26, head_top+0.06) 起步、末端甩到 ±0.62，还给了个
    #   高光小球做尖。渲染出来是**两片飘在空中的碎骨**：起点落在叉头三角
    #   内部被盖住，末端离杆太远，中间那段就成了无源之水。
    #   现在根部钻进金箍里（±0.08，会被后面画的箍盖掉），根部宽、末端窄，
    #   中间有连续的厚度 —— 读起来才是「从杆上长出来的一根钩子」。
    for side in (-1.0, 1.0):
        root_up = (side * 0.08, head_top + 0.02)
        # 上缘是**凹**的（往杆子方向弯回来），下缘是直的 ——
        # 这样钩子朝下外侧扫出去，而不是像两片机翼那样平着张开。
        # 第一版上下缘都接近直线、跨度到 ±0.60，看着像翅膀；收到 ±0.46
        # 并把上缘弯出凹口之后才有「倒钩」的弯势。
        root_lo = (side * 0.10, head_top + 0.21)
        tip_pt = (side * 0.46, head_top + 0.52)
        tip_up = (side * 0.30, head_top + 0.16)
        tip_lo = (side * 0.36, head_top + 0.50)
        c.poly([root_up, tip_up, tip_pt, tip_lo, root_lo], P.BONEWHITE_DARK)
        # 上半面受光：从根部一路收到尖端，避免整根钩子是死白
        c.poly([root_up,
                (side * 0.24, head_top + 0.12),
                (side * 0.40, head_top + 0.46),
                (side * 0.30, head_top + 0.44),
                (side * 0.09, head_top + 0.10)], P.BONEWHITE_BASE)
        # 倒钩内侧的凹口：一根细的骨色暗线，把钩子的「弯」说出来
        c.line([(side * 0.14, head_top + 0.19), (side * 0.42, head_top + 0.50)],
               P.BONEWHITE_SPEC, 0.9, cap=False)

    # ---- 叉头与杆的接头：一圈金箍 ----
    c.rect(-0.15, head_top - 0.02, 0.16, head_top + 0.11, P.GOLD_DARK, radius=0.02)
    c.rect(-0.15, head_top - 0.02, 0.16, head_top + 0.03, P.GOLD_BASE, radius=0.02)
    c.rect(-0.12, head_top + 0.02, 0.02, head_top + 0.06, P.GOLD_SPEC, radius=0.01)

    c.paint_ghost(c.ellipse_mask(0.0, 0.92, 0.34, 0.05),
                  core.with_alpha(P.SEA_SHADOW, 0.50))
    return c.finish()


def build_all():
    return {
        "dagger": draw_dagger(),
        "spear": draw_spear(),
    }


if __name__ == "__main__":
    import os

    here = os.path.dirname(os.path.abspath(__file__))
    root = os.path.abspath(os.path.join(here, "..", ".."))
    dest = os.path.join(root, "assets", "sprites")
    for name, img in build_all().items():
        core.save(img, name, dest)
        print("  %-14s %s" % (name, img.size))
