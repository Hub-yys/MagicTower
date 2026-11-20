extends Control

## MenuPanel —— 主菜单 / 暂停菜单 / 载入 / 图鉴 / 设置（第六十五轮，用户 m08021 需求 2）。
##
## 用户的定义（m08126「游戏菜单」补充回答）：
##   · 项目运行后就显示游戏菜单；
##   · 游戏中 Esc 可以弹出「保存游戏（只存当前关卡）/ 载入游戏 / 退出」；
##   · 菜单项：开始游戏、继续游戏、载入游戏、游戏图鉴、设置、退出。
##
## ★ 铁律：这里只做呈现与转达，**不含任何游戏规则**。
##   存档路径由 main.gd 决定并注入（`set_save_path()`），本文件只管「点了什么」；
##   图鉴内容整张来自 C++ 的 `get_codex_info()`，本文件一个字都不许改写它的数值。
##
## 为什么菜单自己是一个 Control 而不是多个场景：
##   项目只有一个 `main.tscn`，所有 UI 都是 `_setup_layout()` 按比例摆出来的。
##   另开场景就要复制布局代码，且切场景会丢掉 C++ 实例（新开局就是重新 `reset()`）。
##   所以菜单是「盖在游戏上的一层」，与商店/对话框同级。

const MtPalette = preload("res://scripts/core/mt_palette.gd")
const UiKit = preload("res://scripts/ui/ui_kit.gd")
const I18n = preload("res://scripts/core/i18n.gd")
const SpriteLib = preload("res://scripts/core/sprite_lib.gd")
const MenuBackdrop = preload("res://scripts/ui/menu_backdrop.gd")
const HoverButton = preload("res://scripts/ui/hover_button.gd")
const WindowGeometry = preload("res://scripts/core/window_geometry.gd")

## 界面请求，语义由 main.gd 决定（本文件不实现任何一条）。
signal new_game_requested
signal continue_requested
signal load_slot_requested(slot: int)
signal save_slot_requested(slot: int)
signal quit_requested
signal closed            ## 菜单要收起（返回游戏 / 点 Esc / 点背景）
signal settings_changed(music_gain: float, sfx_gain: float, enabled: bool)
## 用户切换了窗口模式（true = 全屏）。由 main.gd 落地，本文件不直接调 DisplayServer。
signal window_mode_changed(fullscreen: bool)

## 页签
enum Page { ROOT, LOAD, SAVE, CODEX, SETTINGS }

## 每个存档槽的显示信息。由 main.gd 用 `set_slots()` 灌进来：
##   [{slot:0, exists:true, floor:3, level:5, playtime:"01:23"}, ...]
var _slots: Array = []
var _save_paths: Array = []

var _page: int = Page.ROOT
var _codex: Dictionary = {}

## 是否处于「标题模式」（没有进行中的游戏）：此时不能「继续/保存」。
var _title_mode: bool = true

var _s: float = 1.0
var _scrim: ColorRect
var _bg: Node2D
var _root_box: VBoxContainer
## 当前视图宽（`_relayout` 里记录，供子项算宽度用）
var _view_w: float = 0.0
var _title_row: HBoxContainer
var _logo: TextureRect
var _title: Label
var _subtitle: Label
var _body: VBoxContainer
var _hint: Button

## 图鉴当前分类（0 怪物 / 1 道具 / 2 书页 / 3 品级）
var _codex_tab: int = 0
var _codex_list: VBoxContainer
var _codex_detail: Label

## 设置项（由 main.gd 注入初值，改动后 emit 出去）
var _music_gain: float = 1.0
var _sfx_gain: float = 1.0
var _audio_enabled: bool = true
## 窗口模式（false = 窗口 / true = 全屏）。初值由 `set_settings()` 注入。
var _fullscreen: bool = false
## 静音前的音量（取消静音时恢复）。
var _volume_before_mute: float = 1.0


func _ready() -> void:
	# ⚠️ 用 PRESET_TOP_LEFT 而不是 PRESET_FULL_RECT。
	#    全屏锚点会让 `size` 由锚点决定，`apply_rect()` 里再设 size 就会报
	#    「Nodes with non-equal opposite anchors will have their size overridden
	#    after _ready()」—— 那是警告不是错误，但每个加载 main.tscn 的探针都会
	#    往日志里刷一条，31 套回归的日志里全是这行噪声。
	#    本面板的 position/size 完全由 `apply_rect()` 显式给，锚点该是左上角。
	set_anchors_preset(Control.PRESET_TOP_LEFT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	visible = false

	# ★ 动态深海背景（用户「背景能加一个符合主题的动态图片吗」）。
	#   放在 scrim **之下** —— 先铺背景，再盖半透明遮罩，
	#   游戏画面被压暗但仍隐约可见，背景动效清楚。
	_bg = MenuBackdrop.new()
	_bg.name = "MenuBackdrop"
	add_child(_bg)

	# ★ 0.62 → 0.48：背景动效要能透出来，同时游戏画面仍被压暗。
	_scrim = UiKit.make_scrim(get_viewport_rect().size, 0.48)
	_scrim.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_scrim)

	# ★ 不再用 Panel 卡片 —— 菜单直接显示在界面上（用户第 5 条）。
	#   所有内容放进一个 **屏幕居中的 VBox**，高度按内容收。
	_root_box = VBoxContainer.new()
	_root_box.alignment = BoxContainer.ALIGNMENT_CENTER
	_root_box.add_theme_constant_override("separation", int(14 * _s))
	add_child(_root_box)

	# ---------------- 标题行：logo + 名称（需求 2）----------------
	_title_row = HBoxContainer.new()
	_title_row.alignment = BoxContainer.ALIGNMENT_CENTER
	_title_row.add_theme_constant_override("separation", int(16 * _s))
	_root_box.add_child(_title_row)

	_logo = TextureRect.new()
	_logo.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_logo.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_logo.custom_minimum_size = Vector2(64, 64)
	var logo_path := "res://assets/branding/logo_128.png"
	if ResourceLoader.exists(logo_path):
		_logo.texture = load(logo_path)
	_title_row.add_child(_logo)

	var text_col := VBoxContainer.new()
	text_col.alignment = BoxContainer.ALIGNMENT_CENTER
	text_col.add_theme_constant_override("separation", 2)
	text_col.name = "TextCol"
	_title_row.add_child(text_col)

	_title = UiKit.make_label("深 海 魔 塔", UiKit.fs(34, 1.0), MtPalette.ACCENT)
	text_col.add_child(_title)

	# ★ 副标题已按用户要求删除（「干掉」）。
	#   保留字段是为了 `_build_root` 里对它的赋值不报错 —— 改成隐藏的空标签。
	_subtitle = UiKit.make_label("", UiKit.fs(13, 1.0), MtPalette.DIM)
	_subtitle.visible = false
	text_col.add_child(_subtitle)

	# ---------------- 正文 ----------------
	_body = VBoxContainer.new()
	_body.add_theme_constant_override("separation", int(6 * _s))
	_body.alignment = BoxContainer.ALIGNMENT_CENTER
	_body.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_root_box.add_child(_body)

	# ---------------- 返回（**在内容流里**，用户第 2 条）----------------
	_hint = Button.new()
	(_hint as Button).text = ""
	(_hint as Button).flat = true
	(_hint as Button).focus_mode = Control.FOCUS_NONE
	(_hint as Button).add_theme_font_size_override("font_size", UiKit.fs(17, 1.0))
	(_hint as Button).add_theme_color_override("font_color", MtPalette.DIM)
	(_hint as Button).add_theme_color_override("font_hover_color", MtPalette.ACCENT)
	(_hint as Button).add_theme_color_override("font_pressed_color", MtPalette.ACCENT)
	(_hint as Button).pressed.connect(_on_back_pressed)
	_root_box.add_child(_hint)


## 视口尺寸变化时由 main.gd 转发（本文件不自己连 size_changed，
## 因为菜单和棋盘要一起重排，两处各连一次会出现先后顺序问题）。
func apply_rect(rect: Rect2, s: float) -> void:
	position = rect.position
	size = rect.size
	_s = s
	_scrim.size = rect.size
	_relayout()


## 当前用于居中的**实际显示尺寸**。
##
## ★ 为什么不能用 `size`（= `get_viewport_rect().size`）：
##   `project.godot` 设了 `viewport_width/height = 2400×1350`，面板被撑成 2400 宽；
##   而窗口实际是 2099 宽，`keep` 拉伸后画面按 2099 显示。
##   若按 2400 居中，卡片中心 = 1200，屏幕上却是 1050 —— 肉眼就是"偏右"
##   （用户连报两次「怎么从中间跑到右边了」）。
##
##   根窗口的 `size` 是**逻辑像素**，与画面显示一致，用它做居中基准。
func _display_size() -> Vector2:
	var w := get_window()
	if w != null and w.size.x > 0 and w.size.y > 0:
		return Vector2(w.size)
	return size


## 计算卡片与内部布局。
##
## ★ 居中是怎么保证的（需求 1）：
##   1. `_card` 在面板里居中：`_card.position = (size - _card.size) * 0.5`
##   2. `_body` 用 `alignment = ALIGNMENT_CENTER`，内容在竖直方向居中
##   3. `_body` 每个子项都 `custom_minimum_size.x == _menu_item_width()`，
##      且 VBox 在卡片里水平居中（见下面的 position/size 计算）
##   4. 标题行 `_title_row` 用 `ALIGNMENT_CENTER`，logo + 文字整体水平居中
## 排版：把 `_root_box` 作为一个**整体**在屏幕上下左右居中。
##
## ★ 为什么不再需要"跑两遍 / 读最小尺寸"那套补丁：
##   没有卡片了，`_root_box` 的高度由内容自然决定，
##   我们只做 `position = (viewport - size) * 0.5`。
##   VBox 自己的 `get_combined_minimum_size()` 在容器排序后是准的，
##   而 `_relayout` 是在 `_rebuild` 之后（下一帧）调用的，读到的是最终值。
## 图鉴两栏的可用宽度。
func _codex_w() -> float:
	# ★ 图鉴整块宽度 = 菜单统一宽度 × 1.6，夹在 [820, 1500]。
	#   原来用 _view_w - 100（=2300），把整个 root VBox 撑到 2300 宽，
	#   而 root 是按最宽子项定位的，于是列表贴到屏幕最左边（实测）。
	return clampf(_menu_item_width() * 1.6, 820.0, 1500.0)


func _relayout() -> void:
	if _root_box == null:
		return

	var disp := size
	_view_w = disp.x
	_scrim.position = Vector2.ZERO
	_scrim.size = disp
	if _bg != null and _bg.has_method("apply_size"):
		_bg.call("apply_size", disp)

	# 让 VBox 按内容收（只设最小宽度，**不设 size** —— VBox 会自己算）
	var w := _menu_item_width()
	_root_box.custom_minimum_size = Vector2(w, 0)
	_root_box.queue_sort()

	# ★ 用**实际**最小尺寸居中，而不是传入的期望宽度。
	#   子项可能比 `w` 宽（例如标题行 logo+文字），
	#   按 `w` 算位置、按实际宽度绘制 → 整体偏右（实测偏 500px+）。
	var real := _root_box.get_combined_minimum_size()
	var rw: float = maxf(real.x, w)
	var rh: float = real.y

	_root_box.size = Vector2(rw, rh)
	# ★ 用户要求「深海魔塔整体往下移一点，使之保持在图片的中间」。
	#   几何居中时 logo 会贴在上沿（内容高），往下挪 6% 让视觉重心落回来。
	var drop: float = rh * 0.06
	_root_box.position = Vector2((disp.x - rw) * 0.5,
		(disp.y - rh) * 0.5 + drop)

	# 子项字号随 _s
	_title.add_theme_font_size_override("font_size", UiKit.fs(34, _s))
	_subtitle.add_theme_font_size_override("font_size", UiKit.fs(13, _s))
	_hint.add_theme_font_size_override("font_size", UiKit.fs(17, _s))
	if _logo != null:
		_logo.custom_minimum_size = Vector2(72.0 * _s, 72.0 * _s)


## 显示/隐藏标题行（logo + 名称）。
##
## ROOT 页显示（那是"主菜单"的样子）；进入子页（设置/存档/图鉴）时隐藏，
## 换成页面自己的标题 —— 否则"深海魔塔"一直挂着，玩家不知道自己在哪一页。
## 显示/隐藏标题行（logo + 名称）。
##
## ⚠️ 这里**不**主动 `call_deferred("_relayout")` —— 调用方（各 `_build_*`）
##    已经在末尾排队一次了。两处各排一次会让同一个 `_relayout()` 跑两趟，
##    而第二趟读到的 `_body.size` 还是第一趟之前的旧值，
##    于是"从设置页返回主菜单"会出现大片空白 + 菜单偏右（用户截图）。
func _set_title_row_visible(v: bool) -> void:
	if _title_row != null:
		_title_row.visible = v


# ================================================================ 对外接口

func is_open() -> bool:
	return visible


## 打开菜单。`title_mode = true` 表示还没有进行中的游戏（标题画面）。
func open(title_mode: bool = false, page: int = Page.ROOT) -> void:
	_title_mode = title_mode
	_page = page
	visible = true
	_scrim.visible = true
	_root_box.visible = true
	_relayout()
	_rebuild()


## 收起菜单。注意：只隐藏，不清状态（重新打开时保持上次的分类）。
func close() -> void:
	visible = false


func current_page() -> int:
	return _page


## main.gd 灌进来的存档槽信息（见 _slots 注释）。
func set_slots(slots: Array) -> void:
	_slots = slots
	if _page == Page.LOAD or _page == Page.SAVE:
		_rebuild()


## main.gd 灌进来的存档路径（用于显示，不参与读写）。
func set_save_paths(paths: Array) -> void:
	_save_paths = paths


## 图鉴数据（整张来自 C++ 的 get_codex_info()）。
func set_codex(codex: Dictionary) -> void:
	_codex = codex
	if _page == Page.CODEX:
		_rebuild()


## 设置的初值（由 main.gd 从音频层读出来）。
func set_settings(music_gain: float, sfx_gain: float, enabled: bool) -> void:
	_music_gain = music_gain
	_sfx_gain = sfx_gain
	_audio_enabled = enabled
	if _page == Page.SETTINGS:
		_rebuild()


# ================================================================ 构建

func _clear_body() -> void:
	for c in _body.get_children():
		c.queue_free()


## 菜单项按钮。用 `HoverButton`（悬浮高亮 + 放大，见需求 4）。
##
## ⚠️ 宽度不再从 `_card.size.x` 推导 —— 卡片是"按内容收"的，
##    而按钮本身就是内容之一，从它推导宽度会形成循环依赖
##    （卡片宽 → 按钮宽 → 卡片宽…）。改成固定比例基准，见 `MENU_ITEM_W_R`。
func _button(text: String, cb: Callable, disabled: bool = false,
		height: float = 52.0) -> Button:
	var b := Button.new()
	b.set_script(HoverButton)
	b.text = text
	b.custom_minimum_size = Vector2(_menu_item_width(), height * _s)
	b.add_theme_font_size_override("font_size", UiKit.fs(20, _s))
	b.disabled = disabled
	if not disabled:
		b.pressed.connect(cb)
	b.alignment = HORIZONTAL_ALIGNMENT_CENTER
	b.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	# 透明底 + 无边框：让"文字本身"成为视觉主体（与 logo 一起构成居中排版）
	b.add_theme_stylebox_override("normal", _flat_style(Color(0, 0, 0, 0)))
	b.add_theme_stylebox_override("hover", _flat_style(Color(0, 0, 0, 0)))
	b.add_theme_stylebox_override("pressed", _flat_style(Color(0, 0, 0, 0)))
	b.add_theme_stylebox_override("disabled", _flat_style(Color(0, 0, 0, 0)))
	_body.add_child(b)
	return b


## 菜单项宽度 —— **唯一宽度来源**。
##
## 所有子项（按钮 / 下拉行 / 音量行 / 小节标题）的 `custom_minimum_size.x`
## 都从它来，**不允许各自算**。之前 `_combo_row` 用 `*1.25`、`_button` 用 `*1.0`，
## 导致 VBox 的 `size.x` 在两页之间变化（575 ↔ 687），
## 而 `body.position.x` 是按"上一个值"算的 —— 于是切页后菜单整体偏右 48~62px
## （用户连报两次「怎么又跑到右边来了」）。
func _menu_item_width() -> float:
	# 卡片宽 - 左右各 44 逻辑像素的边距；夹一个上下限防极端分辨率
	var card_w: float = 1104.0
	if _view_w > 0:
		card_w = _view_w
	var avail: float = card_w - 88.0 * _s
	return clampf(avail, 280.0, 620.0 * _s)


## 视口逻辑尺寸（`project.godot` 的 2400×1350）。
##
## ⚠️ 不要返回窗口尺寸：`stretch mode = canvas_items` 下，
##    Control 的坐标系是**逻辑画布**，不是窗口像素。两套基准混用会让
##    "按 A 算宽度、按 B 算位置"，菜单就偏了（用户两次报「偏右」）。
func _viewport_size() -> Vector2:
	if size.x > 0 and size.y > 0:
		return size
	var vp := get_viewport()
	if vp != null:
		return vp.get_visible_rect().size
	return Vector2(2400, 1350)


## 纯色（或无）圆角 stylebox，用于让按钮只剩文字。
func _flat_style(c: Color) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = c
	sb.set_corner_radius_all(int(6 * _s))
	sb.content_margin_left = 12 * _s
	sb.content_margin_right = 12 * _s
	sb.content_margin_top = 6 * _s
	sb.content_margin_bottom = 6 * _s
	return sb


func _rebuild() -> void:
	if _body == null:
		return
	_clear_body()
	match _page:
		Page.ROOT:
			_build_root()
		Page.LOAD:
			_build_slots(true)
		Page.SAVE:
			_build_slots(false)
		Page.CODEX:
			_build_codex()
		Page.SETTINGS:
			_build_settings()
	# 内容换了，卡片高度要跟着重算（见 `_relayout()` 里关于「按内容收」的说明）。
	# 这里用 `call_deferred`：`_body` 的 `get_combined_minimum_size()` 必须等
	# 子节点排完一次序才准，同一帧内拿到的是旧值。
	_relayout.call_deferred()


## 主菜单 / 暂停菜单。
##
## 版面（需求 1「上下左右居中」+ 需求 2「第一行 logo + 名称」）：
##
## ```
##         [LOGO]  深 海 魔 塔          ← _title_row（HBox 居中）
##                 DEEP SEA TOWER
##                 从第 1 层开始…        ← _subtitle
##         ─────────────────────
##              开始游戏                ← 菜单项，全部居中，悬浮放大
##              载入游戏
##              游戏图鉴
##              设置
##              退出游戏
## ```
func _build_root() -> void:
	if _title_mode:
		_title.text = I18n.t("game_title")
		_subtitle.text = I18n.t("game_subtitle")
	else:
		_title.text = I18n.t("paused")
		_subtitle.text = I18n.t("paused_hint")

	# 标题行（logo + 名称）只在 **ROOT** 页显示；进设置/存档页时换成页面名，
	# 否则"深海魔塔"会一直挂着，玩家分不清自己在哪一层。
	_set_title_row_visible(true)

	if _title_mode:
		_button(I18n.t("menu_start"), _emit_new_game)
	else:
		_button(I18n.t("menu_continue"), _emit_close)
		_button(I18n.t("menu_restart"), _emit_new_game)
		_button(I18n.t("menu_save"), _goto_save)

	_button(I18n.t("menu_load"), _goto_load)
	_button(I18n.t("menu_codex"), _goto_codex)
	_button(I18n.t("menu_settings"), _goto_settings)
	_button(I18n.t("menu_quit"), _emit_quit)

	_hint.text = "" if _title_mode else I18n.t("menu_back")


func _build_slots(loading: bool) -> void:
	_title.text = "载 入 游 戏" if loading else "保 存 游 戏"
	_subtitle.text = "选择一个存档槽"
	_hint.text = "Esc 返回"

	for i in range(_slots.size()):
		var sl: Dictionary = _slots[i]
		var exists := bool(sl.get("exists", false))
		var label := "槽 %d　" % (i + 1)
		if exists:
			label += "第 %d 层　Lv.%d　%s" % [
				int(sl.get("floor", 1)), int(sl.get("level", 1)),
				String(sl.get("playtime", ""))]
		else:
			label += "（空）"

		var slot_index := i
		if loading:
			_button(label, func() -> void: _emit_load(slot_index), not exists)
		else:
			_button(label, func() -> void: _emit_save(slot_index))

	if loading and _slots.is_empty():
		_body.add_child(UiKit.make_label("还没有任何存档",
			UiKit.fs(15, _s), MtPalette.DIM))


## 设置页（需求 3）。
##
## 三块内容，纵向排列，整体居中：
##   常规 — 语言（下拉） / 窗口模式（下拉）
##   声音 — 喇叭图标 + 滑块 + 静音（参考用户截图）
## 设置页（需求 3，按用户三轮反馈收敛）。
##
## 布局：
## ```
##              设 置
##        ─────────────────
##     语言          [简体中文 ▾]
##     窗口模式      [窗口     ▾]
##
##     声音      ◁)) ──────●──────  100%
## ```
##
## 用户反馈的取舍：
## - **删掉「常规」小节标题**（"删掉"）—— 只有两个下拉，再加标题是噪音
## - **音量只留一个**（"声音这留一个就行了"）—— 原来三路（主/音乐/音效）太杂
## - **点喇叭直接静音**（"点击喇叭应该可以直接关闭声音"）
## - **喇叭和滑块对齐** —— 喇叭做成 42px 的方形按钮，与滑块同一行垂直居中
func _build_settings() -> void:
	_set_title_row_visible(false)
	_hint.text = I18n.t("menu_back")

	# ★ 「设置」标题和下方横线都按用户要求删除 ——
	#   进入设置页后直接就是选项，不再有标题块。

	# ---------------- 语言 ----------------
	_body.add_child(_combo_row(
		I18n.t("set_language"),
		I18n.lang_options().map(func(c: String) -> String: return I18n.lang_display(c)),
		I18n.lang_options().find(I18n.lang()),
		func(idx: int) -> void:
			var codes := I18n.lang_options()
			if idx >= 0 and idx < codes.size():
				I18n.set_lang(codes[idx])
				I18n.save_lang()
				_rebuild()))

	# ---------------- 窗口模式 ----------------
	_body.add_child(_combo_row(
		I18n.t("set_window_mode"),
		[I18n.t("mode_windowed"), I18n.t("mode_fullscreen")],
		1 if _fullscreen else 0,
		func(idx: int) -> void:
			_fullscreen = (idx == 1)
			window_mode_changed.emit(_fullscreen)))

	# ---------------- 声音（一路）----------------
	_body.add_child(_volume_row(
		I18n.t("set_volume"),
		_music_gain,
		func(v: float) -> void:
			_music_gain = v
			_sfx_gain = v
			_settings_changed()))


## 一行「喇叭按钮 + 滑块 + 百分比」。
##
## ★ 喇叭是**可点按钮**：点一下切静音（用户"点击喇叭应该可以直接关闭声音"）。
## ★ 对齐：喇叭固定 42×42，滑块和百分比都 `VERTICAL_ALIGNMENT_CENTER`，
##   三者用同一个 HBox 且 `alignment = CENTER`，垂直方向自然齐平
##   （原来喇叭是 Label、滑块是 HSlider，两者基线不同，看着是歪的）。
## 一行「喇叭 + 滑块 + 百分比」，**铺满 body 宽度**。
##
## 喇叭是**可点按钮**：点一下切静音（用户「点击喇叭应该可以直接关闭声音」）。
func _volume_row(label: String, value: float, on_change: Callable) -> Control:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", int(10 * _s))
	# ★ 和下拉行等宽（130 + 14 + 260 = 404），三行对齐成一组。
	row.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	row.custom_minimum_size = Vector2(404.0 * _s, 46.0 * _s)

	var speaker := Button.new()
	speaker.text = "◁))" if _audio_enabled else "◁×"
	speaker.flat = true
	speaker.focus_mode = Control.FOCUS_NONE
	speaker.custom_minimum_size = Vector2(46.0 * _s, 42.0 * _s)
	speaker.add_theme_font_size_override("font_size", UiKit.fs(16, _s))
	speaker.add_theme_color_override("font_color",
		MtPalette.ACCENT if _audio_enabled else MtPalette.DIM)
	speaker.add_theme_color_override("font_hover_color", MtPalette.GOLD)
	speaker.tooltip_text = I18n.t("set_mute")
	speaker.name = "SpeakerButton"
	row.add_child(speaker)

	var sl := HSlider.new()
	sl.min_value = 0.0
	sl.max_value = 1.0
	sl.step = 0.05
	sl.value = value
	# 滑块吃掉中间剩余空间（404 - 46 喇叭 - 64 百分比 - 20 间距 ≈ 274）
	sl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	sl.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	sl.tooltip_text = label
	row.add_child(sl)

	# ★ 百分比标签要**跟着滑块实时更新**（用户「数字怎么不跟着动？」）。
	#   原来只算了初始值，拖动时没有任何更新。
	var val := UiKit.make_label("%d%%" % int(round(value * 100.0)),
		UiKit.fs(14, _s), MtPalette.DIM)
	val.custom_minimum_size = Vector2(64.0 * _s, 0)
	val.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	val.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	row.add_child(val)

	sl.value_changed.connect(func(v: float) -> void:
		val.text = "%d%%" % int(round(v * 100.0))
		on_change.call(v))

	# ★ 喇叭：静音时**把滑块归零**，取消静音时恢复。
	#
	#   两个坑：
	#   1. 原来这里调了 `_rebuild()` —— 它会清空并重建 `_body`，
	#      容器尺寸瞬间归零再恢复，整页会"跳"一下（用户「整个窗口还跟着变了」）。
	#      现在只改图标和滑块，不重建。
	#   2. 原来只翻了 `_audio_enabled`，滑块和数字都没动
	#      （用户「声音大小数字也没变化」）。
	speaker.pressed.connect(func() -> void:
		_audio_enabled = not _audio_enabled
		if _audio_enabled:
			# 取消静音：恢复之前的音量
			sl.value = _volume_before_mute
			speaker.text = "◁))"
			speaker.add_theme_color_override("font_color", MtPalette.ACCENT)
		else:
			# 静音：记住当前音量再归零
			_volume_before_mute = sl.value
			sl.value = 0.0
			speaker.text = "◁×"
			speaker.add_theme_color_override("font_color", MtPalette.DIM)
		# sl.value 变化会触发上面的 value_changed → 数字同步
		_settings_changed())

	return row


## 小节标题（"常规" / "声音"），左对齐但整体仍在居中的 VBox 里。
func _section_label(text: String) -> Control:
	var lb := UiKit.make_label(text, UiKit.fs(14, _s), MtPalette.DIM)
	lb.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	lb.custom_minimum_size = Vector2(_menu_item_width(), 26.0 * _s)
	lb.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	return lb


## 一行「标签 + 下拉列表」。
## 一行「标签 + 下拉列表」。
##
## ★ 两列**固定宽度**，不按比例算 —— 比例算的话两个下拉会不等宽，
##   视觉上像没对齐（用户截图第 3 条「这下拉列表看的也太别扭了吧」）。
const COMBO_LABEL_W := 130.0
const COMBO_FIELD_W := 260.0


## 一行「标签 + 下拉列表」。
##
## ★ 标签 40% + 下拉 60%，**整行铺满 body 宽度**。
##   原来标签固定 195px 且右对齐、下拉固定 390px，HBox 居中后
##   视觉重心被下拉框拉向右侧（用户「这明明没有居中」）。
##   改成按比例分配后，两列的重心自然对称。
func _combo_row(label: String, options: Array, selected: int,
		on_change: Callable) -> Control:
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", int(14 * _s))
	# ★ 行宽**按内容收**（130 + 14 + 260 = 404），整行水平居中。
	#   不再用 `_menu_item_width() * 0.82` 强行撑开。
	row.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	row.custom_minimum_size = Vector2(0, 46.0 * _s)
	row.size_flags_vertical = Control.SIZE_SHRINK_CENTER

	# ★ 两者都**按自然宽度**，不 expand。
	#
	#   用户：「没必要强制拉开，保持这样就行」——
	#   之前用 `SIZE_EXPAND_FILL` 把下拉框拉到 390px，右侧空一大块，
	#   和下面 340px 的音量行对不齐，看着松散。
	#   现在标签 130 + 下拉 260 = 390（含间距），整行按内容宽居中。
	var lb := UiKit.make_label(label, UiKit.fs(16, _s), MtPalette.TEXT)
	lb.custom_minimum_size = Vector2(130.0 * _s, 0)
	lb.size_flags_horizontal = Control.SIZE_SHRINK_END
	lb.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	lb.horizontal_alignment = HORIZONTAL_ALIGNMENT_LEFT
	row.add_child(lb)

	var ob := OptionButton.new()
	ob.custom_minimum_size = Vector2(260.0 * _s, 40.0 * _s)
	ob.size_flags_horizontal = Control.SIZE_SHRINK_BEGIN
	ob.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	ob.add_theme_font_size_override("font_size", UiKit.fs(15, _s))
	for i in options.size():
		ob.add_item(String(options[i]), i)
	ob.selected = clampi(selected, 0, max(0, options.size() - 1))
	ob.item_selected.connect(on_change)
	_style_option_button(ob)
	row.add_child(ob)
	return row


## 给 OptionButton 套一套与深海配色一致的样式。
##
## Godot 默认的 OptionButton 是"浅灰底 + 深色字"，嵌在深色面板里非常扎眼，
## 而且箭头紧贴右边缘 —— 这就是"别扭"的来源。
func _style_option_button(ob: OptionButton) -> void:
	var r := int(8 * _s)
	var pad := int(12 * _s)

	var sb := StyleBoxFlat.new()
	sb.bg_color = MtPalette.PANEL_2
	sb.set_corner_radius_all(r)
	sb.border_width_left = 1
	sb.border_width_right = 1
	sb.border_width_top = 1
	sb.border_width_bottom = 1
	sb.border_color = MtPalette.BORDER
	sb.content_margin_left = pad
	sb.content_margin_right = pad + int(16 * _s)   # 给右侧箭头留位置
	sb.content_margin_top = int(6 * _s)
	sb.content_margin_bottom = int(6 * _s)
	ob.add_theme_stylebox_override("normal", sb)

	var hov := sb.duplicate() as StyleBoxFlat
	hov.bg_color = MtPalette.BORDER.darkened(0.25)
	hov.border_color = MtPalette.ACCENT
	ob.add_theme_stylebox_override("hover", hov)

	var prs := sb.duplicate() as StyleBoxFlat
	prs.bg_color = MtPalette.BORDER
	ob.add_theme_stylebox_override("pressed", prs)

	var foc := sb.duplicate() as StyleBoxFlat
	foc.border_color = MtPalette.ACCENT
	foc.set_border_width_all(2)
	ob.add_theme_stylebox_override("focus", foc)

	# 弹出来的列表
	var pop := StyleBoxFlat.new()
	pop.bg_color = MtPalette.PANEL
	pop.set_corner_radius_all(r)
	pop.border_width_left = 1
	pop.border_width_right = 1
	pop.border_width_top = 1
	pop.border_width_bottom = 1
	pop.border_color = MtPalette.BORDER
	ob.add_theme_stylebox_override("panel", pop)
	ob.get_popup().add_theme_stylebox_override("panel", pop)
	ob.get_popup().add_theme_font_size_override("font_size", UiKit.fs(15, _s))

	# 文字颜色
	for k in ["font_color", "font_hover_color", "font_pressed_color",
			"font_focus_color"]:
		ob.add_theme_color_override(k, MtPalette.TEXT)
func _on_back_pressed() -> void:
	if _page != Page.ROOT:
		_page = Page.ROOT
		_rebuild()
	else:
		_emit_close()


func _settings_changed() -> void:
	settings_changed.emit(_music_gain, _sfx_gain, _audio_enabled)


# ================================================================ 图鉴

func _build_codex() -> void:
	# ★ 子页必须隐藏标题行 —— 否则 ROOT 的 logo 行还占着 116px，
	#   而图鉴内容按"无标题行"排版，整页往下错位（用户截图第 2 条）。
	_set_title_row_visible(false)
	_hint.text = I18n.t("menu_back")

	# 子页自己的标题
	var head := UiKit.make_label(I18n.t("codex_title"),
		UiKit.fs(26, _s), MtPalette.ACCENT)
	head.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	head.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	head.custom_minimum_size = Vector2(_menu_item_width(), 44.0 * _s)
	_body.add_child(head)
	_body.add_child(UiKit.make_separator(
		_menu_item_width(), MtPalette.BORDER))

	if _codex.is_empty():
		_body.add_child(UiKit.make_label("这个版本的 C++ 还没有图鉴接口",
			UiKit.fs(15, _s), MtPalette.DIM))
		return

	# 分类页签
	var tabs := HBoxContainer.new()
	tabs.add_theme_constant_override("separation", int(8 * _s))
	tabs.custom_minimum_size = Vector2(_codex_w(), 0)
	tabs.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_body.add_child(tabs)
	var names := ["怪物", "道具", "书页", "品级"]
	for i in range(names.size()):
		var idx := i
		var b := UiKit.make_button(names[i], Vector2(96.0 * _s, 34.0 * _s),
			UiKit.fs(14, _s))
		if idx == _codex_tab:
			b.add_theme_color_override("font_color", MtPalette.ACCENT)
		b.pressed.connect(func() -> void:
			_codex_tab = idx
			_rebuild())
		tabs.add_child(b)

	# ★ 图鉴整块固定宽度，内部两栏按比例分。
	#   不固定的话 VBox 会把最宽的子项当宽度，其余子项各自贴边 ——
	#   实测左侧列表贴到屏幕最左、右侧详情缩在中间（用户截图）。
	var cw := _codex_w()
	var split := HBoxContainer.new()
	split.add_theme_constant_override("separation", int(16 * _s))
	split.custom_minimum_size = Vector2(cw, 0)
	split.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	split.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_body.add_child(split)

	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(_codex_w() * 0.52, 300.0 * _s)
	scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	split.add_child(scroll)

	_codex_list = VBoxContainer.new()
	_codex_list.add_theme_constant_override("separation", 4)
	_codex_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(_codex_list)

	_codex_detail = UiKit.make_label("", UiKit.fs(13, _s), MtPalette.TEXT)
	_codex_detail.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_codex_detail.custom_minimum_size = Vector2(_codex_w() * 0.40, 0)
	_codex_detail.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	_codex_detail.size_flags_vertical = Control.SIZE_EXPAND_FILL
	split.add_child(_codex_detail)

	_rebuild_codex_list()


func _rebuild_codex_list() -> void:
	if _codex_list == null:
		return
	for c in _codex_list.get_children():
		c.queue_free()

	var rows: Array = []
	match _codex_tab:
		0:
			rows = _codex.get("monsters", [])
		1:
			rows = _codex.get("items", [])
		2:
			rows = _codex.get("books", [])
		3:
			rows = _codex.get("grades", [])

	# ★ 每一行 = **图标 + 名称/数值**（用户「图鉴应该显示的是图片，而不是文字」）。
	#
	#   图标用 `get_codex_info()` 里的 `sprite` 字段，走 `SpriteLib` 取纹理；
	#   取不到时退化成同尺寸的占位方块，不让行高跳动。
	for i in range(rows.size()):
		var e: Dictionary = rows[i]
		var idx := i
		var row := HBoxContainer.new()
		row.add_theme_constant_override("separation", int(10 * _s))
		row.custom_minimum_size = Vector2(0, 40.0 * _s)
		row.size_flags_horizontal = Control.SIZE_EXPAND_FILL

		var icon := TextureRect.new()
		icon.custom_minimum_size = Vector2(34.0 * _s, 34.0 * _s)
		icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		var spr := String(e.get("sprite", ""))
		if not spr.is_empty():
			var t := SpriteLib.tex(spr)
			if t != null:
				icon.texture = t
		row.add_child(icon)

		var label := String(e.get("name", "?"))
		if _codex_tab == 0:
			label = "%s　HP %d" % [label, int(e.get("hp", 0))]
		elif _codex_tab == 3:
			label = "%s　攻 %d%%" % [label, int(e.get("atk_pct", 0))]
		var lb := UiKit.make_label(label, UiKit.fs(14, _s), MtPalette.TEXT)
		lb.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		lb.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_child(lb)

		var hit := Button.new()
		hit.flat = true
		hit.focus_mode = Control.FOCUS_NONE
		hit.set_anchors_preset(Control.PRESET_FULL_RECT)
		hit.pressed.connect(func() -> void: _show_codex_detail(idx))
		row.add_child(hit)

		_codex_list.add_child(row)

	if not rows.is_empty():
		_show_codex_detail(0)
	else:
		_codex_detail.text = "（这一类还没有内容）"


func _show_codex_detail(i: int) -> void:
	var rows: Array = []
	match _codex_tab:
		0:
			rows = _codex.get("monsters", [])
		1:
			rows = _codex.get("items", [])
		2:
			rows = _codex.get("books", [])
		3:
			rows = _codex.get("grades", [])
	if i < 0 or i >= rows.size():
		return
	var e: Dictionary = rows[i]
	_codex_detail.text = _format_codex_entry(_codex_tab, e)


## 把一条图鉴记录排版成多行文本。
## ★ 这里**只排版、不计算** —— 所有数字都是 e 里的原始值。
func _format_codex_entry(tab: int, e: Dictionary) -> String:
	var lines: Array = []
	match tab:
		0:
			lines.append("【%s】%s" % [
				"塔主" if bool(e.get("is_boss", false)) else "怪物",
				String(e.get("name", ""))])
			lines.append("")
			lines.append("生命　%d" % int(e.get("hp", 0)))
			lines.append("攻击　%d" % int(e.get("atk", 0)))
			lines.append("防御　%d" % int(e.get("def", 0)))
			lines.append("金币　%d" % int(e.get("gold", 0)))
			lines.append("经验　%d" % int(e.get("exp", 0)))
		1:
			lines.append("【%s】%s" % [
				"材料" if bool(e.get("is_material", false)) else "道具",
				String(e.get("name", ""))])
			lines.append("")
			lines.append(String(e.get("desc", "")))
			lines.append("")
			if bool(e.get("passive", false)):
				lines.append("被动生效")
			elif bool(e.get("usable_in_combat", false)):
				lines.append("可在战斗中直接使用")
			elif bool(e.get("usable_out_of_combat", false)):
				lines.append("可在非战斗状态使用")
			else:
				lines.append("不能直接使用（摆上书页 / 用来升阶）")
		2:
			lines.append("【书页物件】%s" % String(e.get("name", "")))
			lines.append("")
			lines.append(String(e.get("desc", "")))
			lines.append("")
			lines.append("占格　%d × %d" % [int(e.get("w", 0)), int(e.get("h", 0))])
			if bool(e.get("can_upgrade", false)):
				lines.append("可升阶（用对应的升阶材料）")
		3:
			lines.append("【%s】品级" % String(e.get("name", "")))
			lines.append("")
			lines.append("数值　攻击 × %d%%" % int(e.get("atk_pct", 0)))
			var cd := int(e.get("cd_delta", 0))
			lines.append("冷却　%s" % ("不变" if cd == 0 else "更短 %d 回合" % absi(cd)))
			var special: Array = []
			if bool(e.get("pierce", false)):
				special.append("破防")
			var ls := int(e.get("lifesteal_pct", 0))
			if ls > 0:
				special.append("吸血 %d%%" % ls)
			lines.append("特效　%s" % ("无" if special.is_empty() else "、".join(special)))
	return "\n".join(lines)


# ================================================================ 转达

func _emit_new_game() -> void:
	new_game_requested.emit()


func _emit_close() -> void:
	closed.emit()


func _emit_quit() -> void:
	quit_requested.emit()


func _goto_load() -> void:
	_page = Page.LOAD
	_rebuild()


func _goto_save() -> void:
	_page = Page.SAVE
	_rebuild()


func _goto_codex() -> void:
	_page = Page.CODEX
	_rebuild()


func _goto_settings() -> void:
	_page = Page.SETTINGS
	_rebuild()


func _emit_load(slot: int) -> void:
	load_slot_requested.emit(slot)


func _emit_save(slot: int) -> void:
	save_slot_requested.emit(slot)


# ================================================================ 输入

func _input(event: InputEvent) -> void:
	if not visible:
		return
	var k := event as InputEventKey
	if k != null and k.pressed and not k.echo and k.keycode == KEY_ESCAPE:
		# Esc 的语义：子页 → 回主菜单；主菜单 → 收起（继续游戏）
		if _page != Page.ROOT:
			_page = Page.ROOT
			_rebuild()
		else:
			if not _title_mode:
				closed.emit()
		get_viewport().set_input_as_handled()
