extends Control

## LogPanel —— 消息日志区：滚动显示中文日志（契约 §8 的 `log` 字段 / §3 get_log）。
##
## 铁律：日志文本一律来自 C++，本文件不生成任何游戏结论性文字，
## 只负责「排版 + 滚动 + 淡入动画」。
##
## 布局：本节点尺寸由 main.tscn / main.gd 决定（16:9 布局下是棋盘右侧的高条），
## 这里全部按自身 size 自适应，不再写死像素，改窗口大小时只需改 tscn。

const MtPalette = preload("res://scripts/core/mt_palette.gd")
const UiKit = preload("res://scripts/ui/ui_kit.gd")

const MAX_LINES := 150

var _scroll: ScrollContainer
var _list: VBoxContainer
var _line_count := 0
var _scroll_queued := false
var _text_w := 640.0        ## 自动换行的可用宽度，_build() 里按面板实际宽度算


var _built_for := Vector2.ZERO   ## 上次 _build() 用的尺寸，尺寸变了才重建


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	# ⚠️ 不能写 custom_minimum_size = size（会把 .tscn 的旧像素尺寸冻成下限，
	# 顶回 main.gd 按比例算的新尺寸 —— 栏底 97.78% 的真凶）。
	_build()


## main.gd 的 _setup_layout() 调用。
func apply_rect(p: Vector2, s: Vector2) -> void:
	position = p
	if s.x < 1.0 or s.y < 1.0:
		return
	size = s
	if _built_for.is_equal_approx(s):
		return
	_built_for = s
	_rebuild()


func _rebuild() -> void:
	var keep: Array = []
	if _list != null:
		for child in _list.get_children():
			_list.remove_child(child)
			keep.append(child)
	for child in get_children():
		remove_child(child)
		child.queue_free()
	_scroll = null
	_list = null
	_build()
	# 重建后把历史日志重新排一遍，免得切分辨率时日志被清空
	for node in keep:
		_list.add_child(node)
	_line_count = _list.get_child_count()
	_queue_scroll()


func _build() -> void:
	if _built_for == Vector2.ZERO:
		_built_for = size
	var w := size.x
	var h := size.y

	var panel := UiKit.make_panel(Vector2(w, h), MtPalette.PANEL, MtPalette.BORDER, 12)
	panel.size = Vector2(w, h)
	add_child(panel)

	var title := UiKit.make_label("消息日志", 15, MtPalette.DIM)
	title.position = Vector2(18, 12)
	title.size = Vector2(w - 36, 20)
	panel.add_child(title)

	var sep := UiKit.make_separator(w - 36)
	sep.position = Vector2(18, 38)
	panel.add_child(sep)

	_scroll = ScrollContainer.new()
	_scroll.position = Vector2(18, 48)
	_scroll.size = Vector2(w - 36, h - 62)
	_scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	_scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	_scroll.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_child(_scroll)

	_list = VBoxContainer.new()
	_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_list.add_theme_constant_override("separation", 4)
	_list.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_scroll.add_child(_list)

	_text_w = w - 56.0


# ================================================================ 外部接口

## 追加一组日志行（来自 ActionResult.log）。
func append_lines(lines: Array, color: Color = MtPalette.TEXT) -> void:
	for line in lines:
		_append_one(String(line), color)
	_queue_scroll()


## 追加单行。
func append_line(line: String, color: Color = MtPalette.TEXT) -> void:
	_append_one(line, color)
	_queue_scroll()


## 用完整日志重填（切层 / 重开时对齐 C++ 的 get_log）。
func replace_all(lines: Array) -> void:
	_clear()
	for line in lines:
		_append_one(String(line), MtPalette.TEXT, false)
	_queue_scroll()


func _clear() -> void:
	for child in _list.get_children():
		_list.remove_child(child)
		child.queue_free()
	_line_count = 0


# ================================================================ 内部

func _append_one(text: String, color: Color, animate: bool = true) -> void:
	if text.strip_edges().is_empty():
		return

	var lbl := UiKit.make_label(text, 15, color)
	lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	lbl.custom_minimum_size = Vector2(_text_w, 0)
	_list.add_child(lbl)
	_line_count += 1

	if animate:
		lbl.modulate = Color(1, 1, 1, 0)
		var t := create_tween()
		t.tween_property(lbl, "modulate", Color.WHITE, 0.18)

	# 裁剪过老的行，避免无限增长
	while _line_count > MAX_LINES and _list.get_child_count() > 0:
		var oldest := _list.get_child(0)
		_list.remove_child(oldest)
		oldest.queue_free()
		_line_count -= 1


## 合并同一帧内的多次滚动请求，避免布局未完成时滚动错位。
func _queue_scroll() -> void:
	if _scroll_queued:
		return
	_scroll_queued = true
	await get_tree().process_frame
	await get_tree().process_frame
	_scroll_queued = false
	if is_instance_valid(_scroll):
		var bar := _scroll.get_v_scroll_bar()
		if bar != null:
			_scroll.scroll_vertical = int(bar.max_value)
