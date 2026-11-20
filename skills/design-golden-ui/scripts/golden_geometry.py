#!/usr/bin/env python3
"""DesignGoldenUI —— 默认窗口几何计算器（软件窗口 + 游戏窗口）。

规则（唯一权威实现，可 import 可 CLI）：
    width  = round_half_up(screen_w * 0.82)
    height = round_half_up((screen_h - taskbar) * 0.87)
    x      = round_half_up((screen_w - width) / 2)
    y      = round_half_up(((screen_h - taskbar) - height) / 2)

游戏窗口在黄金框里再按宽高比适配：
    shrink     → 窗口本身缩到框内、保持 AR（窗口化游戏首选，无黑边）
    letterbox  → 窗口不动，画面在框内居中留边

用法：
    py -3 golden_geometry.py
    py -3 golden_geometry.py --screen 1920x1080 --taskbar 40
    py -3 golden_geometry.py --json
    py -3 golden_geometry.py --framework qt|tk|wpf|electron|godot|swing|javafx
    py -3 golden_geometry.py --aspect 16:9                 # 游戏：收缩窗口
    py -3 golden_geometry.py --aspect 4:3 --fit letterbox   # 游戏：留黑边
    py -3 golden_geometry.py --aspect 21:9 --json

作为库：
    from golden_geometry import golden_geometry, golden_game_geometry
    g = golden_geometry()          # 自动探测本机
    win.resize(g["width"], g["height"]); win.move(g["x"], g["y"])

    gg = golden_game_geometry(aspect=16 / 9, fit="shrink")
    win.resize(gg["width"], gg["height"]); win.move(gg["x"], gg["y"])
"""

from __future__ import annotations

import argparse
import json
import math
import os
import sys

WIDTH_RATIO = 0.82
HEIGHT_RATIO = 0.87

# 兜底任务栏厚度：只在探测失败时使用，并且一定打日志。
FALLBACK_TASKBAR = {"win32": 48, "darwin": 25, "linux": 40}

_MIN_WIDTH = 320
_MIN_HEIGHT = 240

FIT_MODES = ("shrink", "letterbox")
COMMON_ASPECTS = {
    "16:9": 16 / 9,
    "16:10": 1.6,
    "21:9": 21 / 9,
    "32:9": 32 / 9,
    "4:3": 4 / 3,
    "5:4": 1.25,
    "1:1": 1.0,
}


def round_half_up(value: float) -> int:
    """四舍五入（.5 进位）。不要换成 builtins.round（银行家舍入）或 int()（截断）。"""
    return int(math.floor(value + 0.5))


def compute(screen_w: int, screen_h: int, taskbar: int) -> dict:
    """纯函数：给屏幕与任务栏，返回窗口几何。"""
    if screen_w <= 0 or screen_h <= 0:
        raise ValueError("screen size must be positive")
    taskbar = max(0, int(taskbar))
    available_h = screen_h - taskbar
    if available_h <= 0:
        raise ValueError("taskbar taller than the screen")

    width = round_half_up(screen_w * WIDTH_RATIO)
    height = round_half_up(available_h * HEIGHT_RATIO)

    clamped = False
    if width < _MIN_WIDTH or width > screen_w:
        width = max(_MIN_WIDTH, min(width, screen_w))
        clamped = True
    if height < _MIN_HEIGHT or height > available_h:
        height = max(_MIN_HEIGHT, min(height, available_h))
        clamped = True

    x = round_half_up((screen_w - width) / 2)
    y = round_half_up((available_h - height) / 2)

    return {
        "screen": {"width": screen_w, "height": screen_h},
        "taskbar": taskbar,
        "availableHeight": available_h,
        "width": width,
        "height": height,
        "x": x,
        "y": y,
        "clamped": clamped,
        "ratios": {"width": WIDTH_RATIO, "height": HEIGHT_RATIO},
    }


# ---------------------------------------------------------------- game fit


def fit_aspect(width: int, height: int, aspect: float, fit: str = "shrink") -> dict:
    """把 width×height 的框适配到给定宽高比（aspect = w/h）。

    fit="shrink"    → 返回框内保持 AR 的最大矩形，并给出它在原框内的居中偏移（游戏窗口用）
    fit="letterbox" → 返回同样的内容矩形，偏移用于把画面放进不动的窗口（黑边用）
    两者返回的 content 相同，区别只在你拿它去改窗口还是改视口。
    """
    if aspect <= 0:
        raise ValueError("aspect must be positive")
    if fit not in FIT_MODES:
        raise ValueError(f"fit must be one of {FIT_MODES}")

    content_w, content_h = (round_half_up(height * aspect), height) if width / height > aspect \
        else (width, round_half_up(width / aspect))

    # 二次校正：取整后与理想 AR 的像素误差超过 1px 时，按受限的那一边重算另一边
    if abs(content_w - aspect * content_h) > 1.5:
        if content_w >= width:
            content_h = max(1, round_half_up(width / aspect))
        else:
            content_w = max(1, round_half_up(content_h * aspect))

    content_w = min(content_w, width)
    content_h = min(content_h, height)

    off_x = (width - content_w) // 2
    off_y = (height - content_h) // 2

    return {
        "aspect": aspect,
        "fit": fit,
        "content": {"width": content_w, "height": content_h},
        "offset": {"x": off_x, "y": off_y},
        # 画面之外被吃掉的空间（黑边宽度）：左右各 off_x，上下各 off_y
        "bars": {"left": off_x, "right": width - content_w - off_x,
                 "top": off_y, "bottom": height - content_h - off_y},
        "letterboxed": off_y > 0,
        "pillarboxed": off_x > 0,
    }


def golden_game_geometry(screen=None, taskbar=None, aspect: float = 16 / 9,
                         fit: str = "shrink") -> dict:
    """游戏窗口：黄金框 + 宽高比适配。

    fit="shrink"    → 返回的 width/height/x/y 是**缩小后的窗口**（无黑边，窗口化首选）
    fit="letterbox" → 返回的 width/height/x/y 是**黄金框本身**，content/offset 描述画面区
    """
    base = golden_geometry(screen=screen, taskbar=taskbar)
    fitted = fit_aspect(base["width"], base["height"], aspect, fit)

    out = dict(base)
    out["game"] = fitted

    if fit == "shrink":
        cw, ch = fitted["content"]["width"], fitted["content"]["height"]
        out["width"], out["height"] = cw, ch
        out["x"] = base["x"] + fitted["offset"]["x"]
        out["y"] = base["y"] + fitted["offset"]["y"]
        out["content"] = {"width": cw, "height": ch}
        out["offset"] = {"x": 0, "y": 0}
    else:
        out["content"] = dict(fitted["content"])
        out["offset"] = dict(fitted["offset"])

    return out


# ---------------------------------------------------------------- probing


def _probe_windows() -> tuple[int, int, int, str]:
    import ctypes
    from ctypes import wintypes

    user32 = ctypes.windll.user32
    try:
        user32.SetProcessDPIAware()  # 让 GetSystemMetrics 返回逻辑像素，与布局一致
    except Exception:  # pragma: no cover - 老系统没有这个导出
        pass

    sw = int(user32.GetSystemMetrics(0))  # SM_CXSCREEN
    sh = int(user32.GetSystemMetrics(1))  # SM_CYSCREEN

    rect = wintypes.RECT()
    SPI_GETWORKAREA = 0x0030
    ok = user32.SystemParametersInfoW(SPI_GETWORKAREA, 0, ctypes.byref(rect), 0)
    if ok:
        work_h = int(rect.bottom - rect.top)
        return sw, sh, max(0, sh - work_h), "SPI_GETWORKAREA"
    return sw, sh, FALLBACK_TASKBAR["win32"], "fallback"


def _probe_tk() -> tuple[int, int, int, str]:
    import tkinter

    root = tkinter.Tk()
    root.withdraw()
    try:
        sw = int(root.winfo_screenwidth())
        sh = int(root.winfo_screenheight())
    finally:
        root.destroy()

    if sys.platform == "win32":
        try:
            _, _, tb, source = _probe_windows()
            return sw, sh, tb, source
        except Exception:
            pass
    return sw, sh, FALLBACK_TASKBAR.get(sys.platform.split("-")[0], 40), "tk+fallback"


def probe() -> dict:
    """探测本机主屏与任务栏，返回 compute() 结果（含 source 字段）。"""
    engine = os.environ.get("DESIGN_GOLDEN_UI_PROBE", "").lower()

    if engine == "tk" or sys.platform != "win32":
        try:
            sw, sh, tb, source = _probe_tk()
        except Exception as exc:  # pragma: no cover - 无显示环境
            raise SystemExit(f"[golden-ui] cannot probe screen: {exc}")
    else:
        try:
            sw, sh, tb, source = _probe_windows()
        except Exception as exc:  # pragma: no cover
            print(f"[golden-ui] windows probe failed: {exc}; falling back to tk", file=sys.stderr)
            sw, sh, tb, source = _probe_tk()

    result = compute(sw, sh, tb)
    result["source"] = source
    if source == "fallback":
        print(
            f"[golden-ui] WARN taskbar height not detected, using {tb}px fallback",
            file=sys.stderr,
        )
    return result


def golden_geometry(screen: tuple[int, int] | None = None, taskbar: int | None = None) -> dict:
    """对外入口：可全自动探测，也可传 (screen_w, screen_h) / taskbar 覆盖。"""
    if screen is None and taskbar is None:
        return probe()

    base = None
    if screen is None or taskbar is None:
        base = probe()  # 只借用缺的那一项

    if screen is None:
        assert base is not None
        screen = (base["screen"]["width"], base["screen"]["height"])
    if taskbar is None:
        taskbar = base["taskbar"] if base is not None else 0

    out = compute(int(screen[0]), int(screen[1]), int(taskbar))
    out["source"] = "explicit" if base is None else f"explicit+{base['source']}"
    return out


# ---------------------------------------------------------------- snippets

SNIPPETS = {
    "qt": """\
from PyQt6.QtWidgets import QApplication, QMainWindow   # PyQt5 / PySide6 同理
from golden_geometry import golden_geometry

g = golden_geometry()
win = QMainWindow()
win.setGeometry(g["x"], g["y"], g["width"], g["height"])   # 或 resize + move
win.setMinimumSize(g["width"] // 2, g["height"] // 2)
win.show()
""",
    "tk": """\
import tkinter as tk
from golden_geometry import golden_geometry

g = golden_geometry()
root = tk.Tk()
root.geometry(f'{g["width"]}x{g["height"]}+{g["x"]}+{g["y"]}')
root.minsize(g["width"] // 2, g["height"] // 2)
root.mainloop()
""",
    "wpf": """\
// App.xaml.cs —— 覆盖 StartupUri 的手动挂载
var g = GoldenGeometry.Compute();
var win = new MainWindow { Width = g.Width, Height = g.Height };
win.WindowStartupLocation = WindowStartupLocation.Manual;
win.Left = g.X; win.Top = g.Y;
win.Show();
""",
    "electron": """\
const { app, BrowserWindow, screen } = require('electron');
const { goldenGeometry } = require('./golden_geometry.cjs');

app.whenReady().then(() => {
  const g = goldenGeometry();
  new BrowserWindow({
    width: g.width, height: g.height, x: g.x, y: g.y,
    useContentSize: false, show: false,
  }).once('ready-to-show', function () { this.show(); });
});
""",
    "godot": """\
# main.gd —— Godot 4：真窗口尺寸与设计分辨率要分开设
extends Node

func _ready() -> void:
    # 下面的数字来自 golden_geometry.py --aspect 16:9 --json
    var win_w := 1574
    var win_h := 885          # shrink: 黄金框 1574x905 内按 16:9 收缩后的窗口
    var content_w := 1574
    var content_h := 885

    DisplayServer.window_set_size(Vector2i(win_w, win_h))
    DisplayServer.window_set_position(Vector2i(173, 78))

    var w := get_window()
    w.content_scale_size = Vector2i(content_w, content_h)
    w.content_scale_mode = Window.CONTENT_SCALE_MODE_CANVAS_ITEMS
    w.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_KEEP   # keep=保 AR 留边；expand=多给空间
""",
    "godot_project": """\
; project.godot —— 首次启动的兜底值（运行时会覆盖，但别留 800x600）
[display]

window/size/viewport_width=1574
window/size/viewport_height=885
window/size/window_width_override=1574
window/size/window_height_override=885
window/stretch/mode="canvas_items"
window/stretch/aspect="keep"
""",
    "unity": """\
// GameBootstrap.cs —— Unity 2021.2+ 独立播放器
void Start()
{
    // shrink：窗口本身就是按 AR 收缩后的大小
    Screen.SetResolution(1574, 885, FullScreenMode.Windowed);
    Screen.mainWindowPosition = new Vector2Int(173, 78);

    // letterbox：窗口用黄金框 1574x905，再给相机设视口
    // float bar = (905f - 885f) / 2f;                       // 10
    // cam.rect = new Rect(0f, bar / 905f, 1f, 885f / 905f);
}
""",
    "love": """\
-- conf.lua（shrink：窗口已按 16:9 收缩）
function love.conf(t)
    t.window.width  = 1574
    t.window.height = 885
    t.window.resizable = true
    t.window.highdpi = true
end

-- main.lua（letterbox：窗口跟黄金框走，画面自己居中留边）
function love.load()
    DESIGN_W, DESIGN_H = 1574, 885
    canvas = love.graphics.newCanvas(DESIGN_W, DESIGN_H)
end

function love.draw()
    love.graphics.setCanvas(canvas)
        -- 画游戏
    love.graphics.setCanvas()
    local ww, wh = love.graphics.getDimensions()
    local scale = math.min(ww / DESIGN_W, wh / DESIGN_H)
    love.graphics.draw(canvas, (ww - DESIGN_W * scale) / 2, (wh - DESIGN_H * scale) / 2, 0, scale, scale)
end
""",
    "swing": """\
var g = GoldenGeometry.compute();
var frame = new JFrame();
frame.setSize(g.width(), g.height());
frame.setLocation(g.x(), g.y());
frame.setVisible(true);
""",
    "javafx": """\
var g = GoldenGeometry.compute();
Scene scene = new Scene(root, g.width(), g.height());
stage.setX(g.x()); stage.setY(g.y());
stage.setScene(scene); stage.show();
""",
}


def _parse_aspect(text: str) -> float:
    """'16:9' / '1.7778' → float。"""
    if ":" in text:
        w, h = text.split(":", 1)
        return float(w) / float(h)
    return float(text)


def main(argv: list[str] | None = None) -> int:
    ap = argparse.ArgumentParser(description="DesignGoldenUI window geometry (software + game)")
    ap.add_argument("--screen", help="WxH，例如 1920x1080；省略则自动探测")
    ap.add_argument("--taskbar", type=int, help="任务栏厚度（px）；省略则自动探测")
    ap.add_argument("--json", action="store_true", help="输出 JSON")
    ap.add_argument("--framework", choices=sorted(SNIPPETS), help="同时打印该框架的落地片段")
    ap.add_argument("--table", action="store_true", help="打印常用分辨率的对照表")
    ap.add_argument("--aspect", help="游戏宽高比，例如 16:9 / 4:3 / 21:9；给了就走游戏窗口模式")
    ap.add_argument("--fit", choices=FIT_MODES, default="shrink",
                    help="shrink=窗口收缩到 AR（默认）；letterbox=窗口不动、画面留边")
    args = ap.parse_args(argv)

    screen = None
    if args.screen:
        try:
            w, h = args.screen.lower().split("x")
            screen = (int(w), int(h))
        except ValueError:
            ap.error("--screen 格式应为 1920x1080")

    aspect = None
    if args.aspect:
        try:
            aspect = _parse_aspect(args.aspect)
        except (ValueError, ZeroDivisionError):
            ap.error("--aspect 格式应为 16:9 或 1.7778")

    if args.table:
        head = "mode      screen        tb   -> window          @ position"
        print(head)
        for sw, sh, tb in ((1920, 1080, 40), (2560, 1440, 48), (1366, 768, 40),
                           (3840, 2160, 40), (2880, 1800, 40), (3440, 1440, 48)):
            g = compute(sw, sh, tb)
            print(f"software  {sw}x{sh:<7} {tb:<4} -> {g['width']}x{g['height']:<9} @ ({g['x']},{g['y']})")
            for ar in (16 / 9, 21 / 9, 4 / 3):
                gg = golden_game_geometry((sw, sh), tb, ar, "shrink")
                label = f"g{ar:.4f}"[:7]
                print(f"  {label} {sw}x{sh:<7} {tb:<4} -> {gg['width']}x{gg['height']:<9} @ ({gg['x']},{gg['y']})")
        return 0

    if aspect is not None:
        g = golden_game_geometry(screen=screen, taskbar=args.taskbar, aspect=aspect, fit=args.fit)
    else:
        g = golden_geometry(screen=screen, taskbar=args.taskbar)

    if args.json:
        print(json.dumps(g, ensure_ascii=False, indent=2))
    else:
        s = g["screen"]
        print(f"screen      {s['width']}x{s['height']}  (source: {g['source']})")
        print(f"taskbar     {g['taskbar']}px   -> available height {g['availableHeight']}px")
        print(f"golden box  {round_half_up(s['width'] * WIDTH_RATIO)}x{round_half_up(g['availableHeight'] * HEIGHT_RATIO)}")
        if "game" in g:
            game = g["game"]
            c, off = game["content"], game["offset"]
            print(f"aspect      {args.aspect}  fit={args.fit}")
            print(f"content     {c['width']}x{c['height']}  (offset {off['x']},{off['y']})")
            bars = game["bars"]
            if game["letterboxed"] or game["pillarboxed"]:
                print(f"bars        L{bars['left']} R{bars['right']} T{bars['top']} B{bars['bottom']}")
        print(f"window      {g['width']}x{g['height']}")
        print(f"position    +{g['x']}+{g['y']}   (centered on work area)")
        check(g)

    if args.framework:
        print()
        print(SNIPPETS[args.framework])

    return 0


def check(g: dict) -> dict:
    """自检：比例、居中、不压任务栏。失败抛 ValueError，方便 CI。"""
    sw, sh = g["screen"]["width"], g["screen"]["height"]
    ah = g["availableHeight"]
    problems = []
    if not g.get("clamped") and "game" not in g:
        if g["width"] != round_half_up(sw * WIDTH_RATIO):
            problems.append("width off ratio")
        if g["height"] != round_half_up(ah * HEIGHT_RATIO):
            problems.append("height off ratio")
    if "game" in g:
        game = g["game"]
        c = game["content"]
        # 画面区必须保持 AR（允许 1.5px 取整误差）
        if abs(c["width"] - game["aspect"] * c["height"]) > 1.5:
            problems.append("content aspect drift")
    if g["x"] < 0 or g["y"] < 0:
        problems.append("negative offset")
    if g["x"] + g["width"] > sw:
        problems.append("overflows horizontally")
    if g["y"] + g["height"] > ah:
        problems.append("window would be covered by the taskbar")
    if problems:
        raise ValueError("; ".join(problems))
    return g


if __name__ == "__main__":
    raise SystemExit(main())
