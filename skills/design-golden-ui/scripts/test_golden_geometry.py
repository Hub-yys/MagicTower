#!/usr/bin/env python3
"""DesignGoldenUI 公式自测：比例、四舍五入、居中、不压任务栏、多分辨率一致性。

    py -3 scripts/test_golden_geometry.py
"""

from __future__ import annotations

import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))

from golden_geometry import (  # noqa: E402
    check,
    compute,
    fit_aspect,
    golden_game_geometry,
    golden_geometry,
    round_half_up,
)

FAILED: list[str] = []


def eq(actual, expected, label: str) -> None:
    if actual != expected:
        FAILED.append(f"{label}: got {actual!r}, want {expected!r}")
        print(f"FAIL {label}: got {actual!r}, want {expected!r}")
    else:
        print(f"ok   {label} = {actual!r}")


def test_reference_cases() -> None:
    """需求基准：宽 = 屏幕宽×0.82，高 = (屏幕高−任务栏)×0.87，四舍五入。"""
    cases = [
        # (screen_w, screen_h, taskbar, width, height)
        (1920, 1080, 40, 1574, 905),   # 1574.4 -> 1574 ; 1040*0.87=904.8 -> 905
        (2560, 1440, 48, 2099, 1211),  # 2099.2 -> 2099 ; 1392*0.87=1211.04 -> 1211
        (1366, 768, 40, 1120, 633),    # 1120.12 -> 1120 ; 728*0.87=633.36 -> 633
        (3840, 2160, 40, 3149, 1844),  # 3148.8 -> 3149 ; 2120*0.87=1844.4 -> 1844
        (1920, 1200, 40, 1574, 1009),  # 1160*0.87=1009.2 -> 1009
    ]
    for sw, sh, tb, want_w, want_h in cases:
        g = compute(sw, sh, tb)
        eq(g["width"], want_w, f"width {sw}x{sh}")
        eq(g["height"], want_h, f"height {sw}x{sh} tb={tb}")
        check(g)


def test_rounding() -> None:
    eq(round_half_up(904.5), 905, "round_half_up(.5) 进位")
    eq(round_half_up(904.4999), 904, "round_half_up(.4999) 舍去")
    eq(round_half_up(2.5), 3, "round_half_up(2.5) != 银行家舍入 2")


def test_taskbar_variants() -> None:
    """任务栏只吃纵向，横向永远用整屏宽。"""
    a = compute(1920, 1080, 0)
    b = compute(1920, 1080, 48)
    eq(a["width"], b["width"], "任务栏不影响宽度")
    if not b["height"] < a["height"]:
        FAILED.append("任务栏变厚，高度应变矮")
    eq(b["height"], round_half_up((1080 - 48) * 0.87), "任务栏 48 的高度")


def test_centering() -> None:
    for sw, sh, tb in ((1920, 1080, 40), (2560, 1440, 48), (1366, 768, 40), (3840, 2160, 60)):
        g = compute(sw, sh, tb)
        left = g["x"]
        right = sw - (g["x"] + g["width"])
        if abs(left - right) > 1:
            FAILED.append(f"{sw}x{sh} 左右留白不等: {left} vs {right}")
        top = g["y"]
        bottom = g["availableHeight"] - (g["y"] + g["height"])
        if abs(top - bottom) > 1:
            FAILED.append(f"{sw}x{sh} 上下留白不等: {top} vs {bottom}")
        check(g)


def test_ratio_tolerance() -> None:
    """任何分辨率下，比例误差都不超过 0.5px（一次取整的必然误差）。"""
    for sw in range(800, 4000, 7):
        for sh in range(600, 2400, 11):
            for tb in (0, 24, 40, 48, 60, 96):
                if sh - tb <= 240:
                    continue
                g = compute(sw, sh, tb)
                if abs(g["width"] / sw - 0.82) > 0.001:
                    FAILED.append(f"width ratio drift {sw}x{sh}: {g['width']}")
                if abs(g["height"] / (sh - tb) - 0.87) > 0.001:
                    FAILED.append(f"height ratio drift {sw}x{sh} tb={tb}: {g['height']}")
                check(g)


def test_high_dpi() -> None:
    """200% 缩放下，物理 3840x2160 + 80px 任务栏 == 逻辑 1920x1080 + 40px 任务栏。"""
    scale = 2.0
    logical = compute(int(3840 / scale), int(2160 / scale), int(80 / scale))
    native = compute(1920, 1080, 40)
    eq(logical["width"], native["width"], "200% 缩放宽度不变")
    eq(logical["height"], native["height"], "200% 缩放高度不变")


def test_library_entry() -> None:
    g = golden_geometry(screen=(1920, 1080), taskbar=40)
    eq(g["width"], 1574, "golden_geometry 库入口宽度")
    eq(g["height"], 905, "golden_geometry 库入口高度")
    eq(g["source"], "explicit", "source 标记")


def test_invalid_input() -> None:
    for args, label in (((0, 1080, 40), "屏幕宽 0"), ((1920, 40, 40), "任务栏高过屏幕")):
        try:
            compute(*args)
        except ValueError:
            print(f"ok   拒绝非法输入：{label}")
        else:
            FAILED.append(f"未拒绝非法输入：{label}")


def test_game_shrink() -> None:
    """16:9 在 1920x1080/40 的黄金框里收缩：1574x905 → 1574x885，无黑边。"""
    g = golden_game_geometry(screen=(1920, 1080), taskbar=40, aspect=16 / 9, fit="shrink")
    check(g)
    eq(g["width"], 1574, "16:9 shrink 窗口宽")
    eq(g["height"], 885, "16:9 shrink 窗口高")
    eq(g["x"], 173, "16:9 shrink 窗口 x")
    eq(g["y"], 78, "16:9 shrink 窗口 y（68 + 10）")
    eq(g["offset"], {"x": 0, "y": 0}, "shrink 后窗口内无偏移")


def test_game_letterbox() -> None:
    """4:3 在 16:9 框里留边：窗口不动，画面 1207x905 居中。"""
    g = golden_game_geometry(screen=(1920, 1080), taskbar=40, aspect=4 / 3, fit="letterbox")
    check(g)
    eq(g["width"], 1574, "letterbox 窗口宽不变（黄金框）")
    eq(g["height"], 905, "letterbox 窗口高不变（黄金框）")
    eq(g["content"]["width"], 1207, "画面宽")
    eq(g["content"]["height"], 905, "画面高")
    bars = g["game"]["bars"]
    if abs(bars["left"] - bars["right"]) > 1:
        FAILED.append(f"4:3 柱状黑边不对齐: {bars}")
    if not g["game"]["pillarboxed"]:
        FAILED.append("4:3 应判为 pillarbox")


def test_game_ultrawide() -> None:
    """21:9 比 16:9 更宽，但黄金框 1.739 < 2.333 → 宽度顶满、上下留边。"""
    g = golden_game_geometry(screen=(1920, 1080), taskbar=40, aspect=21 / 9, fit="shrink")
    check(g)
    eq(g["height"], 675, "21:9 shrink 高度")
    if not g["game"]["letterboxed"]:
        FAILED.append("21:9 应判为上下留边")


def test_game_aspect_invariant() -> None:
    """任何屏幕/比例下，画面区与目标 AR 的误差 ≤ 1.5px，且不超出黄金框。"""
    for sw, sh, tb in ((1920, 1080, 40), (2560, 1440, 48), (1366, 768, 40), (3440, 1440, 48)):
        for ar in (16 / 9, 16 / 10, 21 / 9, 32 / 9, 4 / 3, 5 / 4, 1.0):
            for fit in ("shrink", "letterbox"):
                g = golden_game_geometry(screen=(sw, sh), taskbar=tb, aspect=ar, fit=fit)
                check(g)
                c = g["content"]
                if abs(c["width"] - ar * c["height"]) > 1.5:
                    FAILED.append(f"AR 漂移 {sw}x{sh} {ar:.3f} {fit}: {c}")
                base = compute(sw, sh, tb)
                if c["width"] > base["width"] + 1 or c["height"] > base["height"] + 1:
                    FAILED.append(f"画面超出黄金框 {sw}x{sh} {ar:.3f} {fit}")


def test_fit_aspect_pure() -> None:
    f = fit_aspect(1574, 905, 16 / 9, "shrink")
    eq(f["content"], {"width": 1574, "height": 885}, "fit_aspect 纯函数")
    eq(f["bars"]["top"], 10, "上下黑边各 10")
    try:
        fit_aspect(100, 100, 0, "shrink")
    except ValueError:
        print("ok   拒绝 aspect<=0")
    else:
        FAILED.append("未拒绝 aspect<=0")
    try:
        fit_aspect(100, 100, 16 / 9, "stretch")
    except ValueError:
        print("ok   拒绝未知 fit")
    else:
        FAILED.append("未拒绝未知 fit")


def main() -> int:
    for fn in (
        test_reference_cases,
        test_rounding,
        test_taskbar_variants,
        test_centering,
        test_ratio_tolerance,
        test_high_dpi,
        test_library_entry,
        test_invalid_input,
        test_game_shrink,
        test_game_letterbox,
        test_game_ultrawide,
        test_game_aspect_invariant,
        test_fit_aspect_pure,
    ):
        print(f"\n== {fn.__name__} ==")
        fn()

    print()
    if FAILED:
        print(f"{len(FAILED)} 项失败：")
        for item in FAILED:
            print(" -", item)
        return 1
    print("全部通过：公式、取整、居中、任务栏、DPI、非法输入、游戏宽高比适配")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
