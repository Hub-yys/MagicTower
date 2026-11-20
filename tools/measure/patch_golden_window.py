"""接入 design-golden-ui：窗口尺寸改为运行时计算。

## 改动

1. 新建 `scripts/core/window_geometry.gd` —— 黄金框 + 宽高比适配的纯计算模块
2. `main.gd::_ready()` 最前面调用它（在布局计算之前设窗口，否则比例会按旧视口算）
3. `project.godot` 的 `viewport_width/height` 保留 2400×1350 作为**设计分辨率**，
   但 `window/size/mode` 改成窗口化，实际外框由脚本设

## skill 的关键约束（逐条对应）

| skill 条目 | 本实现 |
|---|---|
| §2 四舍五入用 floor(x+0.5) | `_round_half_up()` 显式写，不用 `roundi()` |
| §3 任务栏 = 屏高 − 可用区高 | `screen_get_usable_rect()` 反推 |
| §4 纵向相对**可用区**居中 | `y` 计算里加了 `usable.position.y` |
| §6.1 全屏不套 0.82/0.87 | 只在 `_ready()` 设一次窗口尺寸 |
| §6.2 固定宽高比等比例收缩 | `fit_aspect()` 策略 A |
| §6.3 最小尺寸 | `window_set_min_size(0.5x)` |
| §9 按逻辑像素算 | `DisplayServer.screen_get_size()` 本身是逻辑像素 |
"""
import io

# ---------------------------------------------------------------- ① project.godot
P_PROJ = "project.godot"
s = io.open(P_PROJ, encoding="utf-8").read()

old_display = """[display]

window/size/viewport_width=2400
window/size/viewport_height=1350
window/stretch/mode="canvas_items"
window/stretch/aspect="keep"
"""

new_display = """[display]

; 设计分辨率（UI 布局的参考基准）。**不是窗口外框尺寸** ——
; 实际窗口大小由 scripts/core/window_geometry.gd 按 DesignGoldenUI 规则在运行时算：
;   width  = round(屏幕宽 × 0.82)
;   height = round((屏幕高 − 任务栏) × 0.87)
; 再按 16:9 等比收缩后在可用区内居中。
;
; 保留这两个值是因为 UI 的间距/字号全部按视口比例算（见 main.gd 的布局常量），
; 需要一个稳定的参考系。改窗口不会影响这里的比例换算。
window/size/viewport_width=2400
window/size/viewport_height=1350
; 窗口化启动（不要写死 window/size/initial_width，那会覆盖运行时的计算结果）
window/size/mode=0
window/size/resizable=true
window/stretch/mode="canvas_items"
window/stretch/aspect="keep"
"""

if old_display in s:
    s = s.replace(old_display, new_display, 1)
else:
    # 逐条替换
    s = s.replace('window/size/viewport_width=2400',
                  '; 设计分辨率（见下方注释），实际窗口由 window_geometry.gd 算\n'
                  'window/size/viewport_width=2400', 1)
    s = s.replace('window/stretch/aspect="keep"',
                  'window/size/mode=0\nwindow/size/resizable=true\n'
                  'window/stretch/aspect="keep"', 1)

io.open(P_PROJ, "w", encoding="utf-8", newline="").write(s)
print("patched project.godot")

# ---------------------------------------------------------------- ② main.gd
P_MAIN = "scripts/main.gd"
s = io.open(P_MAIN, encoding="utf-8").read()

# a) 加 preload
old_pre = 'const AudioManager = preload("res://scripts/core/audio_manager.gd")'
new_pre = ('const AudioManager = preload("res://scripts/core/audio_manager.gd")\n'
           'const WindowGeometry = preload("res://scripts/core/window_geometry.gd")')
assert old_pre in s, "PRELOAD"
s = s.replace(old_pre, new_pre, 1)

# b) _ready 最前面调窗口几何（必须在任何布局计算之前）
old_ready = """func _ready() -> void:
	randomize()
	InputSetup.ensure_actions()"""
new_ready = """func _ready() -> void:
	randomize()
	# ★ 窗口几何**必须第一个设**：后面所有布局都按视口比例算，
	#   若先算布局再改窗口，比例会按旧视口做，换屏幕就错位。
	#
	#   规则来自 design-golden-ui skill：
	#     width  = round(屏幕宽 × 0.82)
	#     height = round((屏幕高 − 任务栏) × 0.87)
	#   再按 16:9 等比收缩，在可用区内居中。
	#
	#   headless（跑探针）时没有真实窗口，内部会跳过。
	if DisplayServer.get_name() != "headless":
		WindowGeometry.new().apply_golden_window()
	InputSetup.ensure_actions()"""
assert old_ready in s, "READY"
s = s.replace(old_ready, new_ready, 1)

io.open(P_MAIN, "w", encoding="utf-8", newline="").write(s)
print("patched main.gd")
