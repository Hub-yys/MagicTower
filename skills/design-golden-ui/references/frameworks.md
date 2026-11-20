# 各框架落地代码（DesignGoldenUI）

公式只有一条，API 各家不同。下面每段都可直接抄，变量名统一为 `g`（`g.width/g.height/g.x/g.y`）。
所有框架的共同前提：**用逻辑像素/设备无关像素（DIP），不要用物理像素**。

---

## 0. 通用：先把公式封装成一处

任何项目里只允许有一个"黄金几何"函数，其余位置调用它。

**Python**

```python
# layout_golden.py
import math

W_RATIO, H_RATIO = 0.82, 0.87

def golden(screen_w, screen_h, taskbar):
    ah = screen_h - taskbar
    w = math.floor(screen_w * W_RATIO + 0.5)
    h = math.floor(ah * H_RATIO + 0.5)
    return w, h, math.floor((screen_w - w) / 2 + 0.5), math.floor((ah - h) / 2 + 0.5)
```

本 skill 的 `scripts/golden_geometry.py` 就是这份实现的加强版（带系统探测与自检），可以直接 `import`。

**TypeScript / JS**

```ts
// layout-golden.ts
export const W_RATIO = 0.82;
export const H_RATIO = 0.87;
export const roundHalfUp = (v: number) => Math.floor(v + 0.5);

export function golden(screenW: number, screenH: number, taskbar: number) {
  const ah = screenH - taskbar;
  const width = roundHalfUp(screenW * W_RATIO);
  const height = roundHalfUp(ah * H_RATIO);
  return { width, height, x: roundHalfUp((screenW - width) / 2), y: roundHalfUp((ah - height) / 2) };
}
```

**C#**

```csharp
public static class GoldenGeometry
{
    public const double W = 0.82, H = 0.87;
    static int R(double v) => (int)Math.Floor(v + 0.5);

    public static (int Width, int Height, int X, int Y) Compute()
    {
        var area = System.Windows.SystemParameters.WorkArea;   // 已扣除任务栏
        double sw = System.Windows.SystemParameters.PrimaryScreenWidth;
        double sh = System.Windows.SystemParameters.PrimaryScreenHeight;
        int tb = (int)Math.Round(sh - area.Height);

        int w = R(sw * W);
        int h = R((sh - tb) * H);
        // 相对"可用区域"居中：任务栏在顶部/侧边时也不会偏
        return (w, h, R(area.Left + (area.Width - w) / 2.0), R(area.Top + (area.Height - h) / 2.0));
    }
}
```

---

## 1. Qt（PyQt5 / PyQt6 / PySide2 / PySide6 / C++）

```python
from PyQt6.QtGui import QGuiApplication
from PyQt6.QtWidgets import QApplication, QMainWindow
# PyQt5：from PyQt5.QtWidgets import QApplication, QMainWindow
#        from PyQt5.QtGui import QGuiApplication —— 同名同义，代码不用改

app = QApplication([])
screen = QGuiApplication.primaryScreen()
geo, avail = screen.geometry(), screen.availableGeometry()

sw, sh = geo.width(), geo.height()
tb = sh - avail.height()                          # 任务栏 / 面板占用
w = int(sw * 0.82 + 0.5)
h = int((sh - tb) * 0.87 + 0.5)

win = QMainWindow()
win.resize(w, h)
win.move((sw - w) // 2, avail.top() + (avail.height() - h) // 2)
win.setMinimumSize(w // 2, h // 2)                # 允许缩小，但别小到布局崩
win.show()
app.exec()
```

C++ 版同理：`QGuiApplication::primaryScreen()->availableGeometry()`。
Qt 若开了高 DPI（Qt6 默认），`geometry()` 已是逻辑像素，不要再除 `devicePixelRatio`。

---

## 2. Tkinter

```python
import tkinter as tk

root = tk.Tk()
sw, sh = root.winfo_screenwidth(), root.winfo_screenheight()

# Windows 取任务栏厚度
import ctypes
from ctypes import wintypes
r = wintypes.RECT()
ctypes.windll.user32.SystemParametersInfoW(0x0030, 0, ctypes.byref(r), 0)
tb = sh - (r.bottom - r.top) if r.bottom else 40

w = int(sw * 0.82 + 0.5)
h = int((sh - tb) * 0.87 + 0.5)
x = (sw - w) // 2
y = (sh - tb - h) // 2

root.geometry(f"{w}x{h}+{x}+{y}")
root.minsize(w // 2, h // 2)
root.mainloop()
```

`winfo_screenheight()` 在 Windows 上返回的是**主屏**逻辑高度；多屏场景要先 `root.winfo_vrootwidth()` 或改用 `ctypes` 枚举监视器。

---

## 3. WPF（.NET）

```csharp
// App.xaml.cs
protected override void OnStartup(StartupEventArgs e)
{
    base.OnStartup(e);
    var (w, h, x, y) = GoldenGeometry.Compute();
    var win = new MainWindow
    {
        Width = w, Height = h, Left = x, Top = y,
        WindowStartupLocation = WindowStartupLocation.Manual,
    };
    win.Show();
}
```

注意：WPF 的 `Width/Height` 是**外框**（含标题栏边框），和公式语义一致。
如果 `.xaml` 里已经写了 `Width="800" Height="600"`，**删掉**，否则会覆盖代码里的值。

---

## 4. WinForms

```csharp
protected override void OnLoad(EventArgs e)
{
    base.OnLoad(e);
    var screen = Screen.PrimaryScreen!;
    Rectangle bounds = screen.Bounds;        // 整屏（含任务栏）
    Rectangle area   = screen.WorkingArea;   // 可用区（已扣任务栏）

    int tb = bounds.Height - area.Height;    // 任务栏只扣纵向
    int w = (int)(bounds.Width * 0.82 + 0.5);
    int h = (int)((bounds.Height - tb) * 0.87 + 0.5);

    Size = new Size(w, h);
    Location = new Point(
        bounds.Left + (bounds.Width - w) / 2,
        area.Top + (area.Height - h) / 2);   // 相对可用区居中，避免压任务栏
}
```

设计器里的 `this.Size = new Size(800, 600)` 必须移除（`Form1.Designer.cs` 或 `.resx`）。

---

## 5. Electron

```js
// src/main/main.js
const { app, BrowserWindow, screen } = require('electron');
const { goldenGeometry } = require('./golden_geometry.cjs');   // 见 scripts/

app.whenReady().then(() => {
  const g = goldenGeometry();                    // 已按主屏 + 任务栏算好、含多屏偏移
  const win = new BrowserWindow({
    width: g.width, height: g.height, x: g.x, y: g.y,
    show: false, backgroundColor: '#111',
    webPreferences: { contextIsolation: true, nodeIntegration: false },
  });
  win.once('ready-to-show', () => win.show());
  win.loadFile('index.html');
});
```

- `useContentSize: true` 会让宽高指"网页内容区"，多出标题栏高度 → 和公式语义不符，**保持默认 false**。
- 用户改过窗口大小要记忆时，用 `electron-store` 存 `bounds`，但**首次启动**必须用公式。
- 副屏：`screen.getDisplayNearestPoint(cursorPoint)` 拿目标屏，`goldenGeometry({display})` 会带上 `bounds.x/y`。

---

## 6. Tauri（2.x）

```rust
// src-tauri/src/lib.rs  —— Tauri 2.x
use tauri::{LogicalPosition, LogicalSize, Manager};

const W_RATIO: f64 = 0.82;
const H_RATIO: f64 = 0.87;

fn round_half_up(v: f64) -> f64 {
    // f64::round 是"远离零"舍入，对正数等价四舍五入，但保持单一实现更稳
    (v + 0.5).floor()
}

#[tauri::command]
fn apply_golden(window: tauri::Window) -> Result<(), String> {
    let monitor = window
        .current_monitor()
        .map_err(|e| e.to_string())?
        .ok_or("no monitor")?;

    let scale = monitor.scale_factor();
    let size = monitor.size().to_logical::<f64>(scale);   // 逻辑像素
    let pos = monitor.position().to_logical::<f64>(scale);

    let taskbar = taskbar_height().unwrap_or(48.0);       // 探测失败兜底 + 记日志
    let avail_h = size.height - taskbar;

    let w = round_half_up(size.width * W_RATIO);
    let h = round_half_up(avail_h * H_RATIO);

    window
        .set_size(LogicalSize::new(w, h))
        .map_err(|e| e.to_string())?;
    window
        .set_position(LogicalPosition::new(
            pos.x + (size.width - w) / 2.0,
            pos.y + (avail_h - h) / 2.0,
        ))
        .map_err(|e| e.to_string())?;
    Ok(())
}

#[cfg(windows)]
fn taskbar_height() -> Option<f64> {
    use windows::Win32::Foundation::RECT;
    use windows::Win32::UI::WindowsAndMessaging::{
        GetSystemMetrics, SystemParametersInfoW, SM_CYSCREEN, SPI_GETWORKAREA,
    };
    unsafe {
        let mut r = RECT::default();
        SystemParametersInfoW(SPI_GETWORKAREA, 0, Some(&mut r as *mut _ as *mut _), 0).ok()?;
        let sh = GetSystemMetrics(SM_CYSCREEN) as f64;
        let work_h = (r.bottom - r.top) as f64;
        Some(sh - work_h)
    }
}

#[cfg(not(windows))]
fn taskbar_height() -> Option<f64> {
    None    // macOS / Linux 由窗口管理器负责，按 0~常量兜底
}
```

配置文件 `tauri.conf.json` 的 `app.windows[0].width/height` 要么删掉让代码接管，要么同步改。

---

## 7. Godot 3 / 4

Godot 的窗口尺寸在 `project.godot` 里；设计阶段要么算好后写死，要么在 `_ready` 里改（改完要 `DisplayServer.window_set_size` + `window_set_position`）。

```gdscript
# main.gd —— Godot 4
extends Node

func _ready() -> void:
    var screen := DisplayServer.screen_get_size()                    # 逻辑尺寸
    var usable := DisplayServer.screen_get_usable_rect()             # 已扣任务栏（Godot 4）
    var tb := screen.y - usable.size.y
    var w := int(round(screen.x * 0.82))
    var h := int(round((screen.y - tb) * 0.87))
    DisplayServer.window_set_size(Vector2i(w, h))
    DisplayServer.window_set_position(Vector2i((screen.x - w) / 2, usable.position.y + (usable.size.y - h) / 2))
```

Godot 3 没有 `screen_get_usable_rect()`，用 `OS.get_screen_size()` 后按平台探测任务栏（Windows 走 GDNative/插件，或直接按 40 兜底并写进注释）。
`project.godot` 里的 `window/size/viewport_width` 也要同步（否则内容布局按旧尺寸排）：

```ini
window/size/viewport_width=1574
window/size/viewport_height=905
window/size/window_width_override=1574
window/size/window_height_override=905
```

---

## 8. Unity 独立播放器

```csharp
// 放在启动场景的一个 MonoBehaviour 上
void Awake()
{
    var res = Screen.currentResolution;          // 主屏分辨率（Unity 未做 DPI 逻辑化）
    int sw = res.width, sh = res.height;
    int tb = 48;                                 // 独立播放器拿不到任务栏，按平台给常量
    int w = (int)(sw * 0.82f + 0.5f);
    int h = (int)((sh - tb) * 0.87f + 0.5f);

    Screen.SetResolution(w, h, FullScreenMode.Windowed);

    // 位置：Unity 无跨平台 API，Windows 下用 SetWindowPos
#if UNITY_STANDALONE_WIN && !UNITY_EDITOR
    var hwnd = GetActiveWindow();
    SetWindowPos(hwnd, IntPtr.Zero, (sw - w) / 2, (sh - tb - h) / 2, 0, 0,
                 SWP_NOSIZE | SWP_NOZORDER);
#endif
}
```

`ProjectSettings/ProjectSettings.asset` 里 `defaultScreenWidth/Height` 要一起改，否则打包后先闪一下旧尺寸。
注意 Unity 的 `Screen.currentResolution` 在部分驱动下返回的是**显示器原生**分辨率，与系统缩放假定不一致；设计阶段按"逻辑 1920×1080"这类常见值核对结果与 §2 算例一致即可。

---

## 9. Java Swing / JavaFX

```java
// Swing
Rectangle bounds = GraphicsEnvironment.getLocalGraphicsEnvironment()
        .getMaximumWindowBounds();                 // 已扣任务栏
Dimension screen = Toolkit.getDefaultToolkit().getScreenSize();
int tb = screen.height - bounds.height;
int w = (int) Math.round(screen.width * 0.82);
int h = (int) Math.round((screen.height - tb) * 0.87);
frame.setSize(w, h);
frame.setLocation((screen.width - w) / 2, (screen.height - tb - h) / 2);
```

```java
// JavaFX
Rectangle2D vb = Screen.getPrimary().getVisualBounds();
Rectangle2D b  = Screen.getPrimary().getBounds();
double tb = b.getHeight() - vb.getHeight();
double w = Math.round(b.getWidth() * 0.82);
double h = Math.round((b.getHeight() - tb) * 0.87);
stage.setWidth(w);
stage.setHeight(h);
stage.setX(Math.round((b.getWidth() - w) / 2));
stage.setY(Math.round((b.getHeight() - tb - h) / 2));
```

---

## 10. Flutter Desktop / Web 壳

Flutter 桌面端最稳的做法是在 `windows/runner/main.cpp` 里改 `Win32Window::Create` 的 `size`：

```cpp
// windows/runner/main.cpp —— 换成运行时计算
#include <windows.h>
RECT work{}; SystemParametersInfoW(SPI_GETWORKAREA, 0, &work, 0);
int sh = GetSystemMetrics(SM_CYSCREEN);
int sw = GetSystemMetrics(SM_CXSCREEN);
int tb = sh - (work.bottom - work.top);
int w = (int)(sw * 0.82 + 0.5);
int h = (int)((sh - tb) * 0.87 + 0.5);
window.Create(L"My App", origin + Win32Window::Point((sw - w) / 2, (sh - tb - h) / 2),
              Win32Window::Size(w, h));
```

Web/PWA 只能 `window.resizeTo()`（受浏览器限制），不作为的设计阶段的默认值来源；网页请用响应式断点，不套本规则。

---

## 11. 与"设计稿"对齐

界面设计（Figma / 手绘 / 截图）时，画布就用算出来的 `W×H`：

- Figma Frame 直接建 `1574×905`（1920×1080 + 40 任务栏的机器）。
- 别按 `1920×1080` 画满屏再"缩到 82%"，那样字号会不对。
- 关键断点：宽度 < `W*0.66` 时进入紧凑布局（侧栏折叠），高度 < `H*0.62` 时进入滚动容器。
