# 游戏窗口落地代码（DesignGoldenUI · 游戏篇）

桌面软件的外框规则（`SKILL.md` §2）**不区分程序类型**——游戏窗口照样先算出黄金框：

```
黄金框 W×H = round(屏幕宽×0.82) × round((屏幕高−任务栏)×0.87)
```

游戏只多一步：把这块框**适配到游戏的宽高比**。先读 `SKILL.md` §6（策略与判据），这里给可直接抄的实现。

术语：

| 符号 | 含义 |
|---|---|
| `W×H` | 黄金框（1550×905 这种，随机器变） |
| `AR` | 游戏宽高比 `aw/ah`，16:9 ≈ 1.7778 |
| `cw×ch` | 画面/渲染视口尺寸，`≈ cw/ch = AR` |
| `ox, oy` | 画面在窗口内的偏移（黑边宽度） |
| `shrink` | 窗口**本身**缩到 `cw×ch`，无黑边，游戏窗口化首选 |
| `letterbox` | 窗口保持 `W×H`，画面居中，四周填黑边 |

---

## 0. 现成结果（拿来对答案）

1920×1080 + 任务栏 40 → 黄金框 **1574×905**：

| 游戏 AR | shrink 窗口 | letterbox 画面区 | 黑边 |
|---|---|---|---|
| 16:9 | **1574×885** @ +173+78 | 1574×885 | 上下各 10 |
| 16:10 | **1448×905** @ +236+68 | 1448×905 | 左右 63/63 |
| 4:3 | **1207×905** @ +356+68 | 1207×905 | 左右 183/184 |
| 21:9 | **1574×675** @ +173+183 | 1574×675 | 上下各 115 |
| 32:9 | **1574×443** @ +173+299 | 1574×443 | 上下各 231 |

16:10 那行值得注意：黄金框 1574×905 的比值是 1.739，**比 16:10（1.6）更宽**，所以 16:10 游戏会被宽度顶住。别手动改成 1574×984——那会超出任务栏。

---

## 1. Godot 4

```gdscript
# golden_geometry.gd —— 把公式落成一个 autoload（项目里只允许这一处）
extends Node

const W_RATIO := 0.82
const H_RATIO := 0.87

func golden() -> Dictionary:
    var screen := DisplayServer.screen_get_size()
    var usable := DisplayServer.screen_get_usable_rect()      # 已扣任务栏
    var tb: int = screen.y - usable.size.y
    var w := int(round(screen.x * W_RATIO))
    var h := int(round((screen.y - tb) * H_RATIO))
    return {
        "w": w, "h": h,
        "x": (screen.x - w) / 2,
        "y": usable.position.y + (usable.size.y - h) / 2,
        "tb": tb,
    }

func fit(w: int, h: int, aspect: float) -> Dictionary:
    var cw: int
    var ch: int
    if float(w) / h > aspect:
        ch = h
        cw = int(round(h * aspect))
    else:
        cw = w
        ch = int(round(w / aspect))
    return {"w": cw, "h": ch, "ox": (w - cw) / 2, "oy": (h - ch) / 2}

# shrink：窗口本身已经是 AR 尺寸
func apply_shrink(aspect := 16.0 / 9.0) -> void:
    var g := golden()
    var c := fit(g.w, g.h, aspect)
    DisplayServer.window_set_size(Vector2i(c.w, c.h))
    DisplayServer.window_set_position(Vector2i(g.x + c.ox, g.y + c.oy))

# letterbox：窗口 = 黄金框，画面靠 content_scale 自己留边
func apply_letterbox(aspect := 16.0 / 9.0) -> void:
    var g := golden()
    var c := fit(g.w, g.h, aspect)
    DisplayServer.window_set_size(Vector2i(g.w, g.h))
    DisplayServer.window_set_position(Vector2i(g.x, g.y))
    var win := get_window()
    win.content_scale_size = Vector2i(c.w, c.h)
    win.content_scale_mode = Window.CONTENT_SCALE_MODE_CANVAS_ITEMS
    win.content_scale_aspect = Window.CONTENT_SCALE_ASPECT_KEEP
```

`project.godot` 里的兜底值（防止启动瞬间闪一个 1152×648）：

```ini
[display]
window/size/viewport_width=1574
window/size/viewport_height=885
window/size/window_width_override=1574
window/size/window_height_override=885
window/stretch/mode="canvas_items"
window/stretch/aspect="keep"
```

Godot 3 没有 `screen_get_usable_rect()`：用 `OS.get_screen_size()`，任务栏要么走插件，要么按平台常量并在日志里标注。

---

## 2. Unity（独立播放器）

```csharp
// GoldenWindow.cs
using UnityEngine;

public static class GoldenWindow
{
    const float W = 0.82f, H = 0.87f;

    public struct Geo { public int WinW, WinH, X, Y, VisW, VisH, OffX, OffY; }

    public static Geo Compute(float aspect = 16f / 9f, bool letterbox = false)
    {
        int sw = Display.main.systemWidth;
        int sh = Display.main.systemHeight;
        int tb = TaskbarHeight();                     // Windows: SPI_GETWORKAREA

        int gw = Mathf.RoundToInt(sw * W);
        int gh = Mathf.RoundToInt((sh - tb) * H);

        int cw, ch;
        if ((float)gw / gh > aspect) { ch = gh; cw = Mathf.RoundToInt(gh * aspect); }
        else                          { cw = gw; ch = Mathf.RoundToInt(gw / aspect); }

        return new Geo
        {
            WinW = letterbox ? gw : cw,
            WinH = letterbox ? gh : ch,
            X = (sw - gw) / 2 + (letterbox ? 0 : (gw - cw) / 2),
            Y = (sh - tb - gh) / 2 + (letterbox ? 0 : (gh - ch) / 2),
            VisW = cw, VisH = ch,
            OffX = letterbox ? (gw - cw) / 2 : 0,
            OffY = letterbox ? (gh - ch) / 2 : 0,
        };
    }

    public static void Apply(Camera cam, float aspect = 16f / 9f, bool letterbox = false)
    {
        var g = Compute(aspect, letterbox);
        Screen.SetResolution(g.WinW, g.WinH, FullScreenMode.Windowed);
#if UNITY_2021_2_OR_NEWER
        Screen.mainWindowPosition = new Vector2Int(g.X, g.Y);
#endif
        if (letterbox)
        {
            // 视口比例：normalized
            cam.rect = new Rect(
                g.OffX / (float)g.WinW,
                g.OffY / (float)g.WinH,
                g.VisW / (float)g.WinW,
                g.VisH / (float)g.WinH);
            cam.backgroundColor = Color.black;
        }
    }

    static int TaskbarHeight()
    {
#if UNITY_STANDALONE_WIN && !UNITY_EDITOR
        var r = new RECT();
        if (SystemParametersInfo(SPI_GETWORKAREA, 0, ref r, 0))
            return Display.main.systemHeight - (r.bottom - r.top);
#endif
        return 48;
    }
    // [DllImport("user32.dll")] static extern bool SystemParametersInfo(uint a, uint b, ref RECT c, uint d);
}
```

`ProjectSettings/ProjectSettings.asset` 的 `defaultScreenWidth/Height` 一起改，否则打包后先闪旧尺寸。
2021.2 以前没有 `mainWindowPosition`，只能靠 `SetWindowPos`（Windows）。

---

## 3. Unreal Engine 5

```ini
; Config/DefaultGameUserSettings.ini —— 首次启动的兜底（1574x885 = 16:9 的黄金窗口）
[/Script/Engine.GameUserSettings]
ResolutionSizeX=1574
ResolutionSizeY=885
FullscreenMode=2          ; 2 = Windowed（不要用 0，0 是独占全屏）
LastConfirmedFullscreenMode=2
PreferredFullscreenMode=2
bUseVSync=True
```

运行时算（`GameUserSettings` 在手，但黄金框要自己算）：

```cpp
// GoldenWindowSubsystem.cpp
#include "GenericPlatform/GenericApplication.h"
#include "Widgets/Application/SWindowTitleBar.h"

void UGoldenWindowSubsystem::ApplyGameWindow(float Aspect)
{
    FDisplayMetrics M;
    FDisplayMetrics::RebuildDisplayMetrics(M);

    const int32 SW = M.PrimaryDisplayWidth;
    const int32 SH = M.PrimaryDisplayHeight;
    const int32 TB = SH - M.PrimaryDisplayWorkAreaRect.Bottom;   // 任务栏厚度

    const int32 GW = FMath::RoundToInt(SW * 0.82f);
    const int32 GH = FMath::RoundToInt((SH - TB) * 0.87f);

    int32 CW, CH;
    if ((float)GW / GH > Aspect) { CH = GH; CW = FMath::RoundToInt(GH * Aspect); }
    else                         { CW = GW; CH = FMath::RoundToInt(GW / Aspect); }

    const int32 OX = (GW - CW) / 2;
    const int32 OY = (GH - CH) / 2;

    if (UGameUserSettings* S = GEngine->GetGameUserSettings())
    {
        S->SetScreenResolution(FIntPoint(CW, CH));      // shrink：窗口=画面
        S->SetFullscreenMode(EWindowMode::Windowed);
        S->ApplyResolutionSettings(false);
    }

    if (TSharedPtr<SWindow> Win = GEngine->GameViewport->GetWindow())
    {
        Win->MoveWindowTo(FVector2D(
            GW == CW ? 0 : 0, 0));                       // 位置：见下
    }
}
```

Unreal 里"窗口位置"没有一等 API，实际做法是启动参数：

```bash
MyGame.exe -ResX=1574 -ResY=885 -WinX=173 -WinY=78 -windowed
```

或多显示器场景用 `-windowed -ResX -ResY` 让 `GameUserSettings` 记住位置。**全屏时不要传黄金尺寸**——UE 会把窗口尺寸当渲染分辨率，得到一圈黑边。

---

## 4. LÖVE (Love2D)

```lua
-- conf.lua —— 只放兜底值；真正的尺寸在 main.lua 里算
function love.conf(t)
    t.window.width  = 1574
    t.window.height = 885      -- 16:9 shrink 后
    t.window.resizable = true
    t.window.highdpi = true
    t.window.vsync = 1
end
```

```lua
-- main.lua
local DESIGN = { w = 1574, h = 885 }     -- 设计分辨率（黄金框内按 AR 收缩）
local canvas, sx, sy

local function compute()
    -- Windows 上取屏幕与任务栏
    local sw, sh
    if love._os == "Windows" then
        -- love.window 没有工作区 API，用 Ffi 调 SystemParametersInfoW
        local ffi = require("ffi")
        ffi.cdef[[
            typedef struct { long left, top, right, bottom; } RECT;
            bool SystemParametersInfoW(unsigned a, unsigned b, void* c, unsigned d);
        ]]
        local r = ffi.new("RECT")
        ffi.C.SystemParametersInfoW(0x0030, 0, r, 0)
        sw, sh = love.window.getDesktopDimensions()
        return math.floor(sw * 0.82 + 0.5), math.floor((r.bottom - r.top) * 0.87 + 0.5)
    end
    sw, sh = love.window.getDesktopDimensions()
    return math.floor(sw * 0.82 + 0.5), math.floor((sh - 48) * 0.87 + 0.5)
end

function love.load()
    local w, h = compute()
    love.window.setMode(w, h, { resizable = true, highdpi = true })
    canvas = love.graphics.newCanvas(DESIGN.w, DESIGN.h)
end

function love.draw()
    love.graphics.setCanvas(canvas)
        love.graphics.clear(0, 0, 0)
        -- 画游戏
    love.graphics.setCanvas()

    local ww, wh = love.graphics.getDimensions()
    local s = math.min(ww / DESIGN.w, wh / DESIGN.h)
    love.graphics.setColor(1, 1, 1)
    love.graphics.draw(canvas, (ww - DESIGN.w * s) / 2, (wh - DESIGN.h * s) / 2, 0, s, s)
end
```

---

## 5. pygame

```python
import os
import pygame

W_RATIO, H_RATIO = 0.82, 0.87


def golden(dpi_aware=True):
    """返回 ((W,H), (x,y))：黄金框内的 16:9 窗口。"""
    if dpi_aware and os.name == "nt":
        import ctypes
        ctypes.windll.shcore.SetProcessDpiAwareness(1)

    info = pygame.display.Info()          # 必须在 pygame.init() 之后
    sw, sh = info.current_w, info.current_h

    tb = 0
    if os.name == "nt":
        import ctypes
        from ctypes import wintypes
        r = wintypes.RECT()
        if ctypes.windll.user32.SystemParametersInfoW(0x0030, 0, ctypes.byref(r), 0):
            tb = sh - (r.bottom - r.top)

    gw = round(sw * W_RATIO)
    gh = round((sh - tb) * H_RATIO)
    ar = 16 / 9
    cw, ch = (round(gh * ar), gh) if gw / gh > ar else (gw, round(gw / ar))
    return (cw, ch), ((sw - cw) // 2, (sh - tb - ch) // 2)


pygame.init()
size, pos = golden()
screen = pygame.display.set_mode(size, pygame.RESIZABLE)
os.environ["SDL_VIDEO_WINDOW_POS"] = f"{pos[0]},{pos[1]}"   # 必须在 set_mode 前
```

pygame 的坑：`SDL_VIDEO_WINDOW_POS` 要在 `set_mode()` **之前**设置；`pygame.display.Info()` 要在 `init()` **之后**；Windows 上不声明 DPI aware 会被系统拉伸。

---

## 6. 其他引擎速查

| 引擎 | 窗口尺寸 | 位置 | AR 处理 |
|---|---|---|---|
| **Bevy** | `Window { resolution: WindowResolution::new(1574., 885.), .. }` | `WindowPosition::Centered` 或 `At(IVec2)` | `Camera { viewport: Some(Viewport { physical_size, .. }), .. }` |
| **GameMaker** | `window_set_size(1574, 885)` | `window_set_position(173, 78)` | `application_surface_draw_enable` + `display_set_gui_size` |
| **Ebitengine** | `ebiten.SetWindowSize(1574, 885)` | `ebiten.SetWindowPosition(173, 78)` | `ebiten.SetWindowResizingMode(WindowResizingModeEnabled)` + 自己算 Layout |
| **SDL2/SDL3** | `SDL_CreateWindow(..., w, h, SDL_WINDOW_RESIZABLE)` | `SDL_SetWindowPosition` | 渲染目标 `SDL_SetRenderLogicalPresentation`（SDL3） |
| **Raylib** | `InitWindow(w, h, "...")` | `SetWindowPosition(x, y)` | `SetWindowState(FLAG_WINDOW_RESIZABLE)` + `RenderTexture2D` 缩放 |
| **Phaser / Web** | 只能 `scale: { mode: Phaser.Scale.FIT }`，由外层 Electron 定窗口 | Electron `BrowserWindow` | `Scale.FIT` + `autoCenter` |

---

## 7. 全屏与分辨率切换（别踩）

```
窗口化       → 黄金框 / 收缩后的 AR 尺寸     ← 本 skill 管的
无边框窗口   → 黄金框（画面区=整块框）
独占全屏     → 显示器原生分辨率，不乘 0.82/0.87
无边框全屏   → 显示器原生分辨率
```

切换时要保存"窗口模式下的尺寸/位置"，回到窗口化时恢复它们，**不要重新算**——玩家可能已经拖过窗口。

---

## 8. 验收脚本（自动化）

```bash
# 软件窗口
py -3 scripts/golden_geometry.py --screen 1920x1080 --taskbar 40
# 游戏窗口：16:9 shrink / 4:3 letterbox / 21:9 shrink
py -3 scripts/golden_geometry.py --screen 1920x1080 --taskbar 40 --aspect 16:9
py -3 scripts/golden_geometry.py --aspect 4:3 --fit letterbox
node scripts/golden_geometry.mjs --screen 2560x1440 --taskbar 48 --aspect 21:9 --json
```

把上面 4 条的输出和引擎里 `print` 出来的实际窗口尺寸/视口尺寸对一遍。对不上就是引擎有第二处覆盖（`project.godot` 的 override、`Screen.SetResolution` 的第二次调用、`conf.lua` 里的残留值）。
