"""重做菜单 UI —— 用户的四条排版要求。

## 需求

1. **内容必须上下、左右居中**
2. **第一行必须是游戏 logo + 游戏名称**（类似标题）
3. **设置至少包含**：
   - 语言设置（英文 / 简体中文，默认简体中文）
   - 窗口模式设置（窗口 / 全屏，**下拉列表**）
   - 声音设置（参考 Windows 音量滑块：一个喇叭图标 + 长滑块）
4. **菜单项鼠标悬浮时字体高亮并放大一点**

## 实现要点

### 居中（需求 1）

原来是 `_body` 是 `VBoxContainer` 顶对齐，卡片高度按内容收。
改成：**一个居中的 `VBoxContainer`**，`alignment = ALIGNMENT_CENTER`，
且卡片本身在视口里水平垂直居中（`apply_rect()` 已负责 position）。

### Logo + 标题（需求 2）

用上一步画的 `assets/branding/logo_128.png` 放在标题左边，
`HBoxContainer` 包住「logo + 竖向的文字块」。

### 设置页（需求 3）

| 项 | 控件 |
|---|---|
| 语言 | `OptionButton`（下拉） |
| 窗口模式 | `OptionButton`（下拉：窗口 / 全屏） |
| 音量 | 参考截图：喇叭图标 + `HSlider` + 静音按钮 |

### 悬浮动效（需求 4）

用新建的 `menu_button.gd`：缩放 1.08 + 颜色切到 `ACCENT`。

## 兼容

- 保留所有 signal 与 `Page` 枚举（`main.gd` 依赖它们）
- 保留 `set_settings()` / `set_slots()` / `set_codex()` 接口
- 双语只在菜单生效，游戏内文案不动
"""
import io
import re

P = "scripts/ui/menu_panel.gd"
s = io.open(P, encoding="utf-8").read()

# ---------------------------------------------------------------- ① 加 preload
s = s.replace(
'''const MtPalette = preload("res://scripts/core/mt_palette.gd")
const UiKit = preload("res://scripts/ui/ui_kit.gd")''',
'''const MtPalette = preload("res://scripts/core/mt_palette.gd")
const UiKit = preload("res://scripts/ui/ui_kit.gd")
const I18n = preload("res://scripts/core/i18n.gd")
const MenuButton = preload("res://scripts/ui/menu_button.gd")
const WindowGeometry = preload("res://scripts/core/window_geometry.gd")''', 1)

# ---------------------------------------------------------------- ② 加窗口模式信号
s = s.replace(
'''signal settings_changed(music_gain: float, sfx_gain: float, enabled: bool)''',
'''signal settings_changed(music_gain: float, sfx_gain: float, enabled: bool)
## 用户切换了窗口模式（true = 全屏）。由 main.gd 落地，本文件不直接调 DisplayServer。
signal window_mode_changed(fullscreen: bool)''', 1)

# ---------------------------------------------------------------- ③ 加状态字段
s = s.replace(
'''var _music_gain: float = 1.0
var _sfx_gain: float = 1.0
var _audio_enabled: bool = true''',
'''var _music_gain: float = 1.0
var _sfx_gain: float = 1.0
var _audio_enabled: bool = true
## 窗口模式（false = 窗口 / true = 全屏）。初值由 `set_settings()` 注入。
var _fullscreen: bool = false''', 1)

# ---------------------------------------------------------------- ④ 按钮改成 MenuButton
s = s.replace(
'''func _button(text: String, cb: Callable, disabled: bool = false,
		height: float = 46.0) -> Button:
	var b := UiKit.make_button(text,
		Vector2(_card.size.x - 88.0 * _s, height * _s), UiKit.fs(17, _s))
	b.disabled = disabled
	if not disabled:
		b.pressed.connect(cb)
	_body.add_child(b)
	return b''',
'''## 菜单项按钮。用 `MenuButton`（悬浮高亮 + 放大，见需求 4）。
##
## ⚠️ 宽度不再从 `_card.size.x` 推导 —— 卡片是"按内容收"的，
##    而按钮本身就是内容之一，从它推导宽度会形成循环依赖
##    （卡片宽 → 按钮宽 → 卡片宽…）。改成固定比例基准，见 `MENU_ITEM_W_R`。
func _button(text: String, cb: Callable, disabled: bool = false,
		height: float = 52.0) -> Button:
	var b := Button.new()
	b.set_script(MenuButton)
	b.text = text
	b.custom_minimum_size = Vector2(_menu_item_width(), height * _s)
	b.add_theme_font_size_override("font_size", UiKit.fs(20, _s))
	b.disabled = disabled
	if not disabled:
		b.pressed.connect(cb)
	b.alignment = HORIZONTAL_ALIGNMENT_CENTER
	# 透明底 + 无边框：让"文字本身"成为视觉主体（与 logo 一起构成居中排版）
	b.add_theme_stylebox_override("normal", _flat_style(Color(0, 0, 0, 0)))
	b.add_theme_stylebox_override("hover", _flat_style(Color(0, 0, 0, 0)))
	b.add_theme_stylebox_override("pressed", _flat_style(Color(0, 0, 0, 0)))
	b.add_theme_stylebox_override("disabled", _flat_style(Color(0, 0, 0, 0)))
	_body.add_child(b)
	return b


## 菜单项宽度：视口宽的 26%，夹在 [280, 460] 之间。
## 用视口比例而不是卡片宽度，避免上面说的循环依赖。
func _menu_item_width() -> float:
	var vp := _viewport_size()
	return clampf(vp.x * 0.26, 280.0, 460.0)


func _viewport_size() -> Vector2:
	var p := get_parent()
	while p != null:
		if p is Control:
			return (p as Control).size
		p = p.get_parent()
	return Vector2(1600, 900)


## 纯色（或无）圆角 stylebox，用于让按钮只剩文字。
func _flat_style(c: Color) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = c
	sb.set_corner_radius_all(int(6 * _s))
	sb.content_margin_left = 12 * _s
	sb.content_margin_right = 12 * _s
	sb.content_margin_top = 6 * _s
	sb.content_margin_bottom = 6 * _s
	return sb''', 1)

io.open(P, "w", encoding="utf-8", newline="").write(s)
print("step 1 ok: preload / signal / button")
