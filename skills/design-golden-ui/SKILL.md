---
name: design-golden-ui
description: 界面设计阶段的窗口几何规范（DesignGoldenUI），桌面软件与游戏窗口都适用。凡是要定主窗口/游戏窗口的默认外框尺寸（新建窗口、setGeometry、resize、WPF Width/Height、Electron BrowserWindow、Tauri、Godot display/window/size、Unity 独立播放器、Unreal、LÖVE、pygame、Bevy、GameMaker、Java Swing/JavaFX、Flutter desktop）时加载：窗口宽 = 屏幕宽 × 0.82，窗口高 = (屏幕高 − 任务栏高度) × 0.87，两者四舍五入取整并居中；固定宽高比的游戏再在黄金框内等比收缩或 letterbox/pillarbox 适配。不用于窗口内的 HUD、血条、准星、网页响应式排版、运行时最大化/全屏开关。
whenToUse: 用户说"界面设计/UI设计/窗口多大/默认尺寸/初始窗口/游戏窗口/游戏分辨率/适配屏幕/别顶到任务栏/DesignGoldenUI"，或在写第一版窗口创建代码、要定 layout 外框或游戏窗口尺寸时。
---

# DesignGoldenUI —— 默认窗口几何黄金规则

界面设计阶段的第一件事是定窗口的**默认外框**。本 skill 把这件事变成一条可复现、可断言的规则：**桌面软件与游戏**的主窗口，默认尺寸都按屏幕与任务栏算出来，而不是拍脑袋写 `800×600`。

**只在界面设计阶段用。** 它管的是"窗口第一次出现时多大、出现在哪"——**软件窗口和游戏窗口都算**。窗口/画面**内部**的控件布局、游戏内 HUD、血条、准星、网页响应式断点，都不归它管；运行时用户拖拽 / 最大化 / 全屏 / 改分辨率逻辑也不归它管（但最大化的下限要能被这套尺寸包住，游戏的全屏切换要能以这套尺寸为窗口模式基准）。

## 1. 术语对齐（先看这条，避免搞反）

需求原文里的"长度/宽度"是中文习惯说法，落到代码里只有一个映射，**不许反向理解**：

| 需求原文 | 代码里 | 屏幕维度 |
|---|---|---|
| 软件界面的**长度** = 屏幕 × 0.82 | `width`（横向，X） | 用**整块屏幕宽** |
| 软件界面的**宽度** = (屏幕 − 任务栏) × 0.87 | `height`（纵向，Y） | 用**屏幕高 − 任务栏厚** |

也就是说：**横着吃满整屏宽度的 82%，竖着吃满"去掉任务栏后的可用高度"的 87%**。任务栏只从纵向扣一次，横向不减。

游戏窗口用**同一个框**：先算出这块黄金矩形，再看游戏是不是固定宽高比（§6）。

## 2. 唯一公式

```
SW, SH  = 屏幕宽、屏幕高（逻辑像素）
TB      = 任务栏厚度（任务栏在底部时的纵向占用；不显示任务栏时 = 0）
available_h = SH - TB

width  = round_half_up(SW * 0.82)
height = round_half_up(available_h * 0.87)

x = round_half_up((SW - width) / 2)
y = round_half_up((available_h - height) / 2)      # 相对"可用区域"居中，不压任务栏
```

- `round_half_up` = **四舍五入**（.5 进位）。Python 的 `round()` 是银行家舍入、JS 的 `Math.round` 对负数不是 .5 进位、C 的 `(int)` 是截断——都**不要直接拿来当四舍五入**。用 `floor(x + 0.5)`（x ≥ 0 时等价）。
- 两个比例**只取整一次**，中间量保留浮点。先乘后除、别先 round 再乘，会偏 1~3 px。
- 只在算完之后做**一次**安全夹取：低于框架硬下限（脚本里是 320×240）或超出屏幕时夹住，并把 `clamped=True` 记进日志。夹取发生在曲线正常范围内的机器上**永远不会触发**；触发了说明屏幕/任务栏探测有问题，要去看那一行。

### 基准算例（用来对答案）

| 屏幕 | 任务栏 | width = round(SW×0.82) | available_h | height = round(ah×0.87) |
|---|---|---|---|---|
| 1920×1080 | 40 | 1574.4 → **1574** | 1040 | 904.8 → **905** |
| 2560×1440 | 48 | 2099.2 → **2099** | 1392 | 1211.04 → **1211** |
| 1366×768 | 40 | 1120.12 → **1120** | 728 | 633.36 → **633** |
| 3840×2160（无缩放，物理） | 40 | 3148.8 → **3149** | 2120 | 1844.4 → **1844** |
| 3840×2160 @200% → 逻辑 1920×1080 | 40 | 1574.4 → **1574** | 1040 | 904.8 → **905** |

最后两行是同一块 4K 屏的两种缩放设置：**只有按逻辑像素算，200% 缩放才不会让界面缩水一半**。也就是说 200% 缩放机上的 4K 屏，窗口就是 1574×905，和 1080p 一样。

## 3. 取任务栏厚度

优先"可用工作区"反推，而不是写死 40：

```
TB = SH - work_area_height
```

- **Windows**：`SystemParametersInfoW(SPI_GETWORKAREA, 0, &rect, 0)`。任务栏换到左侧/顶部时会自动体现在 work area 上，比量任务栏窗口更稳（不必去找 `Shell_TrayWnd`，也就不会撞上 `TrayNotifyWnd`、`ReBarWindow32` 这些子窗口）。
- **Qt（PyQt/PySide/C++）**：`QGuiApplication.primaryScreen()`；`screen.geometry().height() - screen.availableGeometry().height()`。
- **Tkinter**：`root.winfo_screenwidth()/winfo_screenheight()` 拿整屏，任务栏用 ctypes `SPI_GETWORKAREA`（Windows）。
- **Electron**：`screen.getPrimaryDisplay().size` 与 `.workAreaSize`，`TB = size.height - workAreaSize.height`。
- **WPF/WinForms**：`SystemParameters.WorkArea` / `Screen.PrimaryScreen.WorkingArea`。
- **Tauri**：`monitor.size()` 转逻辑像素，任务栏走 `windows` crate 的 `SPI_GETWORKAREA`。
- **Godot 4**：`DisplayServer.screen_get_size()` 与 `screen_get_usable_rect()`。
- **Unity**：`Display.main.systemWidth/Height` + user32 `SPI_GETWORKAREA`（没有内置工作区 API）。
- **Unreal**：`FDisplayMetrics`（`FDisplayMetrics::RebuildDisplayMetrics`）的 `WorkArea`。
- **LÖVE**：`love.window.getDesktopDimensions()` 只给整屏；任务栏走 OS API 或按平台常量。
- **Linux X11**：`_NET_WORKAREA` 根窗口属性；Wayland 下多数合成器不暴露，按 0 处理并记日志。
- **macOS**：菜单栏 + Dock 都在 `NSScreen.visibleFrame` 里扣掉了，`TB = frame.height - visibleFrame.height`（Dock 在侧边时纵向扣 0）。
- 探测失败 → `TB = 0` 或平台默认值兜底，并**记一条日志**。静默用 40 假装成功，是后面"窗口被任务栏切掉一截"的根因。

## 4. 居中，别贴边

`x/y` 用上面的公式：横向相对整屏居中，纵向相对**可用区域**居中。这样窗口底边永远在任务栏上方，四边留白比例视觉上对称（都是 ~9%/6.5%）。

多显示器：用**窗口将要出现的那块屏幕**（Electron `screen.getDisplayNearestPoint`、Qt `screenAt(pos)`），不要固定 primary。副屏坐标是全局坐标，`x/y` 要加上该屏的 `geometry().x/y`。

## 5. 落地到框架（软件窗口）

公式一致，API 不同。逐框架可直接抄的代码见 `references/frameworks.md`：

- Python：PyQt5/PyQt6/PySide6、Tkinter
- .NET：WPF、WinForms
- 前端壳：Electron、Tauri、Web（PWA/浏览器窗口）
- JVM：Swing、JavaFX
- 原生壳：Flutter Desktop（`windows/runner/main.cpp`）

通用写法（伪代码）：

```
(W, H, X, Y) = golden_geometry()
create_window(size=(W, H), position=(X, Y))
```

**不要**在这些地方写死数字：`.ui`/`.xaml` 里的 `Width/Height`、`project.godot` 的 `viewport_width/height`、`BrowserWindow({width, height})` 字面量、`root.geometry("800x600")`。设计阶段的默认值必须由公式算；允许在**设置面板**里给用户改，但初始值来自公式。

## 6. 游戏窗口（和软件窗口同一套规则）

游戏只是"窗口里有固定宽高比画面"的软件，**黄金框照样先算**，只是多了第二步：把这个框**适配到游戏的宽高比**。

### 6.1 窗口模式的默认值

| 模式 | 默认尺寸 |
|---|---|
| **窗口化（默认）** | 黄金框；固定宽高比游戏按 §6.2 收缩或留边 |
| 无边框窗口（Borderless） | 黄金框（整块框就是画面区，没有标题栏可扣） |
| 独占全屏（Exclusive Fullscreen） | **用显示器原生分辨率**，不走 0.82/0.87——全屏时任务栏不存在 |
| 无边框全屏 / 桌面全屏 | 显示器原生分辨率（同上） |

也就是说：**只有"窗口"这个模式吃黄金规则**。别把全屏也乘 0.82，那会得到一圈无法解释的黑边。

### 6.2 固定宽高比：两种适配策略

设黄金框 `W×H`，游戏宽高比 `AR = aw/ah`（16:9 = 1.7778，4:3 = 1.3333，21:9 ≈ 2.3333）。

**策略 A —— 收缩窗口（窗口化游戏首选，无黑边）**

窗口本身缩到框内，保持 AR：

```
if W/H > AR:                 # 框比游戏"更宽" → 高度顶满
    ch = H ; cw = round(H * AR)
else:                        # 框比游戏"更高/更方" → 宽度顶满
    cw = W ; ch = round(W / AR)

# 收缩后的窗口仍在原框内居中
wx = x + (W - cw) // 2
wy = y + (H - ch) // 2
```

**策略 B —— 框不动，画面 letterbox / pillarbox（嵌入视口、编辑器内预览、UI 边框必须撑满时用）**

```
if W/H > AR:  ch = H ; cw = round(H * AR) ; ox = (W-cw)//2 ; oy = 0     # 左右柱（pillarbox）
else:         cw = W ; ch = round(W / AR) ; ox = 0 ; oy = (H-ch)//2     # 上下条（letterbox）
```

`(cw, ch)` 是**渲染视口**，`(ox, oy)` 是它在窗口内的偏移；黑边就是剩下的像素，用背景色填充（不要用透明，某些合成器会闪）。

基准：1920×1080 + 任务栏 40 → 黄金框 1574×905，`AR=16/9`：
`1574/905 = 1.739 < 1.7778` → 宽度顶满，`ch = round(1574/1.7778) = 885`，上下各 10px 黑边（策略 A 的窗口就是 **1574×885 @ +173+78**）。

> 黄金框本身接近 1.739:1，比 16:9 略"方"。所以 16:9 游戏只丢 ~1% 高度，几乎看不出来；4:3 游戏会明显上下留边，那是几何必然，不是 bug。21:9 游戏则会左右留柱。

### 6.3 分辨率与缩放策略

1. **设计分辨率（reference resolution）** 用黄金框在基准机上的整数尺寸，例如 1574×885；或向上取到 1600×900 便于算布局。
2. 渲染分辨率跟窗口走（`AR` 保持），UI 用**等比缩放 + 安全区**，别用固定像素。
3. 允许玩家改分辨率，但**首次启动**必须来自黄金公式。
4. 高 DPI：Windows 上给游戏 exe 加 `dpiAware=true`（manifest 或 `SetProcessDpiAwareness`），否则系统会把你的 1574 拉伸成模糊的 1574×1.5。
5. 给窗口设最小尺寸（例如 `cw*0.5`），低于它 HUD 会挤爆。

### 6.4 引擎映射（详细代码见 `references/game-windows.md`）

| 引擎 | 窗口尺寸 API | 固定 AR 的做法 |
|---|---|---|
| **Godot 4** | `DisplayServer.window_set_size` / `project.godot` `window/size/*` | `display/window/stretch/aspect="keep"`（黑边）或 `"expand"`（多给空间）；`content_scale_size` 设设计分辨率 |
| **Godot 3** | `OS.window_size`、`OS.set_window_size` | `stretch/aspect="keep"` |
| **Unity** | `Screen.SetResolution(w,h,FullScreenMode.Windowed)`、`Screen.mainWindowPosition`（2021.2+） | `Camera.rect` 手算视口；或 `AspectRatioFitter` 用在 UI |
| **Unreal** | `UGameUserSettings::SetScreenResolution`、`r.setres 1574x885w` | `DefaultGameUserSettings.ini` + `bUseBorderlessWindow`；视口由引擎按 AR 处理 |
| **LÖVE** | `conf.lua` `t.window.width/height`、`love.window.setMode` | canvas + `love.graphics.setScissor` 手动 letterbox |
| **pygame** | `pygame.display.set_mode((w,h), pygame.RESIZABLE)` | `pygame.SCALED` 自动按逻辑尺寸缩放；或自己 blit 到居中矩形 |
| **Bevy** | `WindowPlugin` 的 `Window { resolution, position }` | `Camera` 的 `Viewport` / `ScalingMode::Fixed` |
| **GameMaker** | `window_set_size`、`display_set_gui_size` | `view_set_*` 端口 + `application_surface` 缩放 |

### 6.5 游戏窗口自检（额外 3 条）

7. 窗口化时窗口底边没被任务栏切掉（和软件同一判据）？
8. 画面区宽高比与游戏 `AR` 误差 < 1px，且黑边左右/上下对称（差 ≤ 1px）？
9. 全屏时用的是原生分辨率、**没有**套 0.82/0.87（用 `print` 打出来核一遍）？

## 7. 自检（提交前逐条过）

1. 打印实际 `screen`、`work_area`、算出的 `W/H/X/Y`，和 §2 算例对得上？
2. 换 1366×768、2560×1440、200% 缩放三档，`W/H` 都落在 `0.82/0.87 ± 1px`？
3. 窗口底边 ≤ 可用区域底边（没被任务栏盖住）？
4. 左右留白相等（`X_left == X_right`，允许 1px 差）？
5. 没有第二处硬编码尺寸覆盖它（grep `800x600`、`Width="`、`width:`）？
6. 记了日志：实际用的 TB 是探测还是兜底？
7. 游戏另加 §6.5 的三条。

## 8. 现成计算器

脚本已随本 skill 提供，路径 `scripts/`（相对本 skill 目录，通常为 `~/.dsh/skills/design-golden-ui/scripts/`）：

```bash
py -3 scripts/golden_geometry.py                      # 探测本机并打印
py -3 scripts/golden_geometry.py --screen 1920x1080 --taskbar 40
py -3 scripts/golden_geometry.py --json               # 给程序吃
py -3 scripts/golden_geometry.py --framework qt       # 直出片段（qt/tk/wpf/electron/godot/godot_project/unity/love/swing/javafx）

# 游戏窗口：在黄金框里按宽高比适配
py -3 scripts/golden_geometry.py --screen 1920x1080 --taskbar 40 --aspect 16:9
py -3 scripts/golden_geometry.py --aspect 4:3 --fit letterbox
py -3 scripts/golden_geometry.py --aspect 21:9 --fit shrink --json
py -3 scripts/golden_geometry.py --table              # 常用分辨率对照表
```

- `golden_geometry.py`：`from golden_geometry import golden_geometry, compute, check, fit_aspect, golden_game_geometry`。
  - `golden_geometry()` → `dict(width, height, x, y, screen, taskbar, availableHeight, clamped, source)`
  - `golden_game_geometry(aspect=16/9, fit="shrink")` → 在黄金结果上追加 `aspect / content / bars / letterboxed`
- `golden_geometry.cjs`：Electron 主进程用，`goldenGeometry()` 自动读 `screen.getPrimaryDisplay()`，副屏会带上 `bounds` 偏移。
- `golden_geometry.mjs`：Node 纯计算，CLI + 可 import。
- `test_golden_geometry.py` / `.mjs`：改完公式先跑它，全绿再交付。
- `smoke_tk_window.py`：真开一个 Tk 窗口并按公式摆好、读回实际尺寸再关掉。**证明框架认账，而不只是算式漂亮**。

```bash
py -3 scripts/test_golden_geometry.py && node scripts/test_golden_geometry.mjs && py -3 scripts/smoke_tk_window.py
```

三条全绿才算完。任一失败通常只有三种原因：有人把 `round` 换成截断、任务栏被减了两次、或算出来之后又被第二处硬编码尺寸覆盖（`grep -rn "800x600\|Width=\"\|width:"`）。

## 9. 常见坑

- **按物理像素算**：200% 缩放机上窗口只剩一半大小。永远用逻辑像素 / DIP。
- **减两次任务栏**：`availableGeometry` 已经扣过了，再减就少 40px。
- **两边都取整**：`round(SW) * 0.82` 再 round → 偏差累积。
- **用 `int()` 截断**：1574.4 变 1574（碰巧对），904.8 变 904（错 1px）。统一 `floor(x+0.5)`。
- **居中用整屏而非可用区域**：竖向上窗口会被任务栏压住一截。
- **把比例写成常量散落各处**：`0.82/0.87` 只允许出现在一个常量文件里（本 skill 的脚本/一个 `LayoutGolden.swift` 类似的模块）。
- **游戏专属**：把全屏也乘 0.82（得到莫名其妙一圈黑边）；窗口化却按 16:9 硬写 `1600×900` 而不看屏幕；黑边用透明色（合成器下会闪/透出桌面）；设计分辨率与 ST 拉伸模式不匹配（Godot 里 `canvas_items` + `expand` 会让 HUD 位置在不同机器上漂移）。
