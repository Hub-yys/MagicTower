#!/usr/bin/env python3
"""冒烟测试：真开 Tk 窗口验证 DesignGoldenUI 算出的尺寸框架认账。

覆盖两种场景：
  1. 软件窗口（黄金框本身）
  2. 游戏窗口（黄金框内 16:9 shrink）

    py -3 scripts/smoke_tk_window.py
"""

from __future__ import annotations

import sys
import tkinter as tk
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))

from golden_geometry import golden_game_geometry, golden_geometry  # noqa: E402


def open_and_measure(w: int, h: int, x: int, y: int, title: str) -> tuple[int, int, int, int]:
    root = tk.Tk()
    root.title(title)
    root.geometry(f"{w}x{h}+{x}+{y}")
    root.update_idletasks()
    root.update()
    measured = (root.winfo_width(), root.winfo_height(), root.winfo_x(), root.winfo_y())
    root.destroy()
    return measured


def verify(target: tuple[int, int, int, int], measured: tuple[int, int, int, int],
           label: str, tol_w: int = 16, tol_h: int = 40, tol_pos: int = 8) -> list[str]:
    tw, th, tx, ty = target
    mw, mh, mx, my = measured
    print(f"{label}: target {tw}x{th} @ +{tx}+{ty} | actual {mw}x{mh} @ +{mx}+{my}")
    problems = []
    if abs(mw - tw) > tol_w:
        problems.append(f"{label} width {mw} vs {tw}")
    if abs(mh - th) > tol_h:
        problems.append(f"{label} height {mh} vs {th}")
    if abs(mx - tx) > tol_pos or abs(my - ty) > tol_pos:
        problems.append(f"{label} position {mx},{my} vs {tx},{ty}")
    return problems


def main() -> int:
    problems: list[str] = []

    g = golden_geometry()
    print(f"screen {g['screen']['width']}x{g['screen']['height']}, taskbar {g['taskbar']}px "
          f"(source {g['source']}) -> golden box {g['width']}x{g['height']}")

    problems += verify(
        (g["width"], g["height"], g["x"], g["y"]),
        open_and_measure(g["width"], g["height"], g["x"], g["y"], "DesignGoldenUI smoke · software"),
        "software",
    )

    gg = golden_game_geometry(aspect=16 / 9, fit="shrink")
    print(f"game 16:9 shrink -> {gg['width']}x{gg['height']} @ +{gg['x']}+{gg['y']}")
    problems += verify(
        (gg["width"], gg["height"], gg["x"], gg["y"]),
        open_and_measure(gg["width"], gg["height"], gg["x"], gg["y"], "DesignGoldenUI smoke · game"),
        "game 16:9",
    )

    if problems:
        print("FAIL " + "; ".join(problems))
        return 1
    print("ok   软件窗口与 16:9 游戏窗口都按 DesignGoldenUI 尺寸/位置创建成功")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
