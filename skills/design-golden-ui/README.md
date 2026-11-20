# DesignGoldenUI

**界面设计阶段的默认窗口几何规范——桌面软件和游戏窗口都算。**

```
窗口宽  width  = round_half_up(屏幕宽 × 0.82)
窗口高  height = round_half_up((屏幕高 − 任务栏厚度) × 0.87)
位置    x / y  = 分别在整屏宽 / 可用高度内居中

游戏再补一步：在这个"黄金框"里按游戏宽高比适配
    shrink    → 窗口本身缩到 AR 尺寸（窗口化首选，无黑边）
    letterbox → 窗口不动，画面居中留黑边
```

- 横向吃满**整屏宽**的 82%
- 纵向吃满**扣掉任务栏后的可用高**的 87%
- 两者都**四舍五入取整**，只取整一次，然后居中
- 居中后窗口永远压在任务栏上方
- **独占全屏不套这个规则**（用显示器原生分辨率）

> 命名对齐：项目名是 `DesignGoldenUI`；DSH 的 skill 标识必须是 kebab-case，所以叫 `design-golden-ui`（`~/.dsh/skills/design-golden-ui/`）。

## 只在"界面设计阶段"用

| 用 | 不用 |
|---|---|
| 新建窗口、定初次尺寸、`resize` / `setGeometry` / `WindowStartupLocation` | 运行时最大化/全屏/用户拖拽记忆 |
| `project.godot` 视口尺寸、`BrowserWindow({width,height})`、`.xaml Width/Height` | 窗口**内部**的 HUD、血条、准星布局 |
| **游戏窗口的默认外框、窗口模式分辨率、AR 适配与黑边** | 全屏分辨率（用原生分辨率） |
| 出设计稿时定 Figma Frame / 设计分辨率 | 网页响应式断点、移动端布局 |
| "窗口多大合适 / 别被任务栏挡住 / 游戏窗口开多大" | 控件内部排版、间距、字号 |

窗口/画面内部怎么排，归别的 skill / 常规 UI 规范；这里只管**外框的第一次尺寸和位置**——软件和游戏同一套。

## 落地算例

**软件窗口**

| 屏幕 | 任务栏 | 窗口 | 位置 |
|---|---|---|---|
| 1920×1080 | 40 | **1574×905** | +173+68 |
| 2560×1440 | 48 | **2099×1211** | +231+91 |
| 1366×768 | 40 | **1120×633** | +123+48 |
| 3840×2160（200% 缩放 → 逻辑 1920×1080） | 40 | **1574×905** | +173+68 |

**游戏窗口**（1920×1080 + 任务栏 40 → 黄金框 1574×905）

| 游戏 AR | shrink 窗口 | letterbox 画面区 | 黑边 |
|---|---|---|---|
| 16:9 | **1574×885** @ +173+78 | 1574×885 | 上下各 10 |
| 16:10 | **1448×905** @ +236+68 | 1448×905 | 左右各 63 |
| 4:3 | **1207×905** @ +356+68 | 1207×905 | 左右 183/184 |
| 21:9 | **1574×675** @ +173+183 | 1574×675 | 上下各 115 |
| 32:9 | **1574×443** @ +173+299 | 1574×443 | 上下各 231 |

黄金框比值 ≈ 1.739，比 16:9（1.778）略"方"，所以 16:9 只丢 ~1% 高度；比它更"方"的（4:3、16:10）会左右留柱，更宽的（21:9、32:9）会上下留条——这是几何必然。

## 目录

```
DesignGoldenUI/
├── SKILL.md                       # skill 正文（安装到 ~/.dsh/skills/design-golden-ui/SKILL.md）
├── README.md
├── references/
│   ├── frameworks.md              # 软件窗口：Qt/Tk/WPF/WinForms/Electron/Tauri/Swing/JavaFX/Flutter
│   └── game-windows.md            # 游戏窗口：Godot/Unity/Unreal/LÖVE/pygame/Bevy/SDL/Raylib…
└── scripts/
    ├── golden_geometry.py         # 计算器 + 系统探测 + 框架片段（软件 + 游戏），可 import
    ├── golden_geometry.mjs        # Node 版
    ├── golden_geometry.cjs        # Electron 主进程用（自动读 screen）
    ├── test_golden_geometry.py    # 公式/取整/居中/任务栏/DPI/AR 适配/非法输入
    ├── test_golden_geometry.mjs   # 同一组算例的 Node 版
    └── smoke_tk_window.py         # 真开窗口验证框架认账
```

## 用

```bash
# 软件窗口：探测本机屏幕与任务栏
py -3 scripts/golden_geometry.py
py -3 scripts/golden_geometry.py --screen 1920x1080 --taskbar 40
py -3 scripts/golden_geometry.py --screen 2560x1440 --taskbar 48 --json
py -3 scripts/golden_geometry.py --framework qt      # 直出 PyQt 片段
py -3 scripts/golden_geometry.py --table             # 软件+游戏 对照表

# 游戏窗口：在黄金框里按宽高比适配
py -3 scripts/golden_geometry.py --aspect 16:9
py -3 scripts/golden_geometry.py --aspect 4:3 --fit letterbox
py -3 scripts/golden_geometry.py --aspect 21:9 --json

node scripts/golden_geometry.mjs --aspect 16:9 --screen 2560x1440 --taskbar 48

# 全绿才算交付
py -3 scripts/test_golden_geometry.py && node scripts/test_golden_geometry.mjs && py -3 scripts/smoke_tk_window.py
```

作为库：

```python
from golden_geometry import golden_geometry, golden_game_geometry, compute, fit_aspect, check

g = golden_geometry()                                   # 软件窗口
win.resize(g["width"], g["height"]); win.move(g["x"], g["y"])

gg = golden_game_geometry(aspect=16/9, fit="shrink")    # 游戏窗口
win.resize(gg["width"], gg["height"]); win.move(gg["x"], gg["y"])

compute(1920, 1080, 40)                                 # 纯函数
fit_aspect(1574, 905, 16/9)                             # 只算 AR 适配
```

```js
const { compute, fitAspect, goldenGameGeometry } = require('./scripts/golden_geometry.mjs');
const { goldenGeometry } = require('./scripts/golden_geometry.cjs');   // Electron 主进程
```

## 三条必须记住的坑

1. **按逻辑像素算**，不要按物理像素。200% 缩放机上按物理算，窗口只有一半大。
2. **`round()` 不是四舍五入**。Python 是银行家舍入、C 的 `(int)` 是截断。统一 `floor(x + 0.5)`。
3. **全屏别套 0.82/0.87**。全屏 = 显示器原生分辨率；只有窗口模式吃黄金规则，否则会得到一圈没法解释的黑边。

## 安装到 DSH

```bash
cp -r DesignGoldenUI/SKILL.md DesignGoldenUI/README.md \
      DesignGoldenUI/scripts DesignGoldenUI/references \
      ~/.dsh/skills/design-golden-ui/
```

装好后新会话的 skill 目录会列出 `design-golden-ui`；说"给这个软件/游戏定默认窗口尺寸"就会命中。
