"""接窗口模式信号 + 启动时加载语言。"""
import io

P = "scripts/main.gd"
s = io.open(P, encoding="utf-8").read()

# ① 连接新信号
s = s.replace(
'''		_menu.connect("settings_changed", _on_menu_settings_changed)''',
'''		_menu.connect("settings_changed", _on_menu_settings_changed)
		_menu.connect("window_mode_changed", _on_menu_window_mode_changed)''', 1)

# ② 加处理函数
s = s.replace(
'''func _on_menu_settings_changed(music_gain: float, sfx_gain: float,
		enabled: bool) -> void:''',
'''## 用户在下拉里切了窗口模式。
##
## ★ 只在"窗口 ↔ 全屏"之间切，**不碰尺寸**：
##   窗口尺寸已经由 `window_geometry.gd` 按 DesignGoldenUI 算好并应用过；
##   切回窗口模式时 Godot 会恢复之前的窗口尺寸，正好是那个黄金框。
##
## ⚠️ skill §6.1：全屏用显示器原生分辨率，**不套** 0.82/0.87 —— 所以这里
##   只调 `window_set_mode()`，不传尺寸。
func _on_menu_window_mode_changed(fullscreen: bool) -> void:
	if DisplayServer.get_name() == "headless":
		return
	if fullscreen:
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN)
	else:
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)
		# 从全屏切回来时重新套一次黄金框（有些平台不会自动恢复）
		WindowGeometry.new().apply_golden_window()


func _on_menu_settings_changed(music_gain: float, sfx_gain: float,
		enabled: bool) -> void:''', 1)

# ③ 启动时加载语言（在 _ready 的窗口几何之后）
s = s.replace(
'''	if DisplayServer.get_name() != "headless":
		WindowGeometry.new().apply_golden_window()
	InputSetup.ensure_actions()''',
'''	if DisplayServer.get_name() != "headless":
		WindowGeometry.new().apply_golden_window()
	# 语言：从 user://settings.cfg 读，缺省简体中文
	I18n.load_lang()
	InputSetup.ensure_actions()''', 1)

# ④ 加 I18n preload
s = s.replace(
'''const WindowGeometry = preload("res://scripts/core/window_geometry.gd")''',
'''const WindowGeometry = preload("res://scripts/core/window_geometry.gd")
const I18n = preload("res://scripts/core/i18n.gd")''', 1)

# ⑤ 菜单打开时告诉它当前窗口模式
s = s.replace(
'''	if _audio != null:
		_menu.call("set_settings", 1.0, 1.0, true)''',
'''	if _audio != null:
		_menu.call("set_settings", 1.0, 1.0, true)
	# 窗口模式同步给菜单（下拉框的当前选中项）
	var is_full := DisplayServer.window_get_mode() == DisplayServer.WINDOW_MODE_FULLSCREEN
	_menu.set("_fullscreen", is_full)''', 1)

io.open(P, "w", encoding="utf-8", newline="").write(s)
print("main.gd wired")
