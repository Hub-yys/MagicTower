extends Control

## ErrorScreen —— C++ 层不可用时的明确错误提示画面（而不是崩溃）。
##
## 触发条件：`ClassDB.instantiate("MagicGame")` 失败，或契约方法缺失。
## 本文件只做诊断信息展示与重试，绝不尝试自己实现游戏逻辑。
##
## 布局：固定 960×720 窗口下使用绝对定位，避免容器在长文本下互相挤压。

const MtPalette = preload("res://scripts/core/mt_palette.gd")
const UiKit = preload("res://scripts/ui/ui_kit.gd")

signal retry_pressed
signal quit_pressed

const PANEL_W := 760
const PANEL_H := 540

var _detail_label: RichTextLabel
var _sub_label: Label
var _hint_label: Label
var _btn_retry: Button


func _ready() -> void:
	set_anchors_preset(Control.PRESET_FULL_RECT)
	visible = false
	_build()


func _build() -> void:
	var vp := get_viewport_rect().size

	# ---- 全屏底色（挡住下层一切）
	var bg := ColorRect.new()
	bg.color = MtPalette.BG
	bg.position = Vector2.ZERO
	bg.size = vp
	bg.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(bg)

	# ---- 居中主面板
	var panel := Panel.new()
	panel.size = Vector2(PANEL_W, PANEL_H)
	panel.position = Vector2((vp.x - PANEL_W) * 0.5, (vp.y - PANEL_H) * 0.5)
	panel.add_theme_stylebox_override("panel",
		UiKit.panel_style(MtPalette.PANEL, MtPalette.DANGER, 2, 12))
	panel.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(panel)

	# ---- 标题
	var title := UiKit.make_label("逻辑层未就绪", 32, MtPalette.DANGER)
	title.position = Vector2(0, 24)
	title.size = Vector2(PANEL_W, 44)
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	panel.add_child(title)

	_sub_label = UiKit.make_label("", 14, MtPalette.DIM)
	_sub_label.position = Vector2(0, 74)
	_sub_label.size = Vector2(PANEL_W, 22)
	_sub_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	panel.add_child(_sub_label)

	var sep := UiKit.make_separator(PANEL_W - 60)
	sep.position = Vector2(30, 110)
	panel.add_child(sep)

	# ---- 诊断详情（可滚动，长文本不会撑破面板）
	_detail_label = RichTextLabel.new()
	_detail_label.bbcode_enabled = false
	_detail_label.scroll_active = true
	_detail_label.scroll_following = false
	_detail_label.position = Vector2(30, 122)
	_detail_label.size = Vector2(PANEL_W - 60, 290)
	_detail_label.add_theme_font_size_override("normal_font_size", 13)
	_detail_label.add_theme_color_override("default_color", MtPalette.TEXT)
	_detail_label.add_theme_constant_override("line_separation", 3)
	_detail_label.mouse_filter = Control.MOUSE_FILTER_STOP
	panel.add_child(_detail_label)

	# ---- 提示
	_hint_label = UiKit.make_label("", 13, MtPalette.ACCENT)
	_hint_label.position = Vector2(30, 420)
	_hint_label.size = Vector2(PANEL_W - 60, 22)
	_hint_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	panel.add_child(_hint_label)

	# ---- 按钮行
	var btn_w := 200
	var gap := 20
	var row_w := btn_w * 2 + gap
	var row_x := (PANEL_W - row_w) * 0.5

	_btn_retry = UiKit.make_button("重试  (Enter)", Vector2(btn_w, 46), 16)
	_btn_retry.position = Vector2(row_x, 456)
	_btn_retry.pressed.connect(_emit_retry)
	panel.add_child(_btn_retry)

	var btn_quit := UiKit.make_button("退出  (Esc)", Vector2(btn_w, 46), 15)
	btn_quit.position = Vector2(row_x + btn_w + gap, 456)
	btn_quit.pressed.connect(_emit_quit)
	panel.add_child(btn_quit)


func _emit_retry() -> void:
	retry_pressed.emit()


func _emit_quit() -> void:
	quit_pressed.emit()


# ================================================================ 对外接口

## 展示错误。reason 来自 GameApi.last_error；missing 为缺失方法列表。
func show_error(reason: String, missing: PackedStringArray = PackedStringArray()) -> void:
	visible = true

	_sub_label.text = "表现层已加载，但 C++ MagicGame 类不可用或未按契约实现。"

	var lines: PackedStringArray = PackedStringArray()
	lines.append("【原因】")
	lines.append(reason)
	lines.append("")

	if not missing.is_empty():
		lines.append("【缺失的契约方法】共 %d 个" % missing.size())
		lines.append("  " + ", ".join(missing))
		lines.append("")

	lines.append("【排查步骤】")
	lines.append("  1. 运行 build.bat 构建 C++ 扩展")
	lines.append("  2. 确认 bin/ 下存在 magictower_core.template_debug.x86_64.dll")
	lines.append("  3. 确认 .godot/extension_list.cfg 含 res://magictower.gdextension")
	lines.append("  4. 首次构建后需先跑一次编辑器扫描：")
	lines.append("     Godot --headless --editor --path <项目路径> --quit")
	lines.append("  5. 确认 src/register_types.cpp 已注册 MagicGame 类")
	lines.append("")
	lines.append("【说明】")
	lines.append("  表现层严格遵循 docs/API_CONTRACT.md，不含任何游戏规则计算。")
	lines.append("  地图/战斗/道具/门/商店等判定全部由 C++ 提供，")
	lines.append("  因此逻辑层就绪前无法进入游戏——这是预期行为，不是缺陷。")
	lines.append("  C++ 就绪后点「重试」即可直接开局，无需重启。")

	_detail_label.text = "\n".join(lines)
	_detail_label.scroll_to_line(0)
	_hint_label.text = "构建完成后点击「重试」即可继续，无需重启。"

	if _btn_retry != null:
		_btn_retry.grab_focus()

	print("[ErrorScreen] ", reason)
	if not missing.is_empty():
		print("[ErrorScreen] missing methods: ", ", ".join(missing))


func hide_error() -> void:
	visible = false


func _unhandled_input(event: InputEvent) -> void:
	if not visible:
		return
	if event.is_action_pressed("mt_confirm") or event.is_action_pressed("ui_accept"):
		retry_pressed.emit()
		get_viewport().set_input_as_handled()
	elif event.is_action_pressed("mt_cancel") or event.is_action_pressed("ui_cancel"):
		quit_pressed.emit()
		get_viewport().set_input_as_handled()
