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
##   怪物 / 道具的数值来自 C++ 的 `get_codex_info()`；「升级」页展示 Qoder
##   绘制的六品级道具美术稿，名称与设计数值来自随资源一起导入的
##   assets/codex/upgraded_items.json，界面只排版，不计算、不改写。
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

## Qoder 六品级道具图鉴（9 系列 × 6 品级 = 54 枚独立图标）。
const UPGRADED_CODEX_PATH := "res://assets/codex/upgraded_items.json"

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
## 当前页可用的主菜单按钮（键盘 ↑↓ 导航，跳过 disabled）。
var _key_buttons: Array[Button] = []
var _key_focus: int = 0

## 图鉴当前分类（0 怪物 / 1 道具 / 2 升级）
var _codex_tab: int = 0
## 「道具」页合并出来的条目（道具 + 书页物件 + 场景地块，按贴图去重），见 `_codex_object_rows()`
var _codex_objects: Array = []
## 「升级」页：Qoder 设计的 54 件六品级道具（懒加载，见 `_codex_upgraded_rows()`）。
var _codex_upgraded: Array = []
var _codex_list: GridContainer
## 图鉴悬浮浮层（第一百七十五改）。
## 替代原来右侧的固定详情栏 —— 用户要的是「鼠标移上去弹一个框」。
var _codex_tooltip: PanelContainer
var _codex_tooltip_label: Label
## 浮层延迟显示的计时器：鼠标划过时不至于闪成一串。
var _codex_tooltip_timer: Timer
## 当前悬浮的条目下标（-1 = 没有）
var _codex_hover_idx: int = -1
## 当前悬浮的卡片节点（浮层定位参考）
var _codex_pending_card: Control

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
	# 背景是动态深海（光柱 + 水母），纯色标题压不住 —— 加一圈深色描边。
	_title.add_theme_color_override("font_outline_color", Color(0.016, 0.055, 0.078, 0.92))
	_title.add_theme_constant_override("outline_size", 8)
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
## 图鉴占位（用户给的红框，按视口比例量出来的）：
##   左右各留 4.3%，上下各留 ~8.5%，整块 = 视口宽 91.3% × 视口高 83.1%。
##   图鉴是内容密集页，但**不许溢出屏幕** —— 红框下沿离窗口底还有 8%，
##   卡片网格在框内滚动，而不是把最后一行切在窗口边上。
const CODEX_RECT_R := Rect2(0.043, 0.087, 0.913, 0.831)


## 图鉴占位（视口坐标）。
func _codex_rect() -> Rect2:
	var vs := _viewport_size()
	return Rect2(vs.x * CODEX_RECT_R.position.x, vs.y * CODEX_RECT_R.position.y,
		vs.x * CODEX_RECT_R.size.x, vs.y * CODEX_RECT_R.size.y)


## 图鉴内容宽度 = 红框宽度。
func _codex_w() -> float:
	return _codex_rect().size.x


## 当前图鉴页的网格列数：怪物 / 道具 8 列；「升级」页 6 列，
## 正好一行一个系列、六列依次为 白→绿→蓝→紫→金→红。
func _codex_columns() -> int:
	return 6 if _codex_tab == 2 else 8


## 图鉴卡片边长：随当前页列数同源计算，保证网格不溢出内容宽度。
func _codex_card_px() -> float:
	var area := _codex_w()
	var cols := float(_codex_columns())
	var gaps := 10.0 * _s * (cols - 1.0)
	var side := (area - gaps) / cols
	return clampf(side, 56.0 * _s, 240.0 * _s)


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

	if _page == Page.CODEX:
		# 图鉴不居中、不按内容收 —— 钉在用户给的红框上（见 `CODEX_RECT_R`）。
		# 高度有富余时由网格吃掉（`_build_codex` 里 scroll 是 EXPAND_FILL），
		# 所以整块永远不会超出红框。
		var r := _codex_rect()
		_root_box.custom_minimum_size = Vector2(r.size.x, 0)
		_root_box.size = r.size
		_root_box.position = r.position
	else:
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
	_title.add_theme_font_size_override("font_size", UiKit.fs(44, _s))
	_subtitle.add_theme_font_size_override("font_size", UiKit.fs(13, _s))
	_hint.add_theme_font_size_override("font_size", UiKit.fs(17, _s))
	if _logo != null:
		_logo.custom_minimum_size = Vector2(96.0 * _s, 96.0 * _s)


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
	_codex_objects = []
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


## 菜单项按钮 —— 无框文字项（用户反馈：选中项外面的圆角胶囊框是多余的）。
##
## ⚠️ 宽度不再从 `_card.size.x` 推导 —— 卡片是"按内容收"的，
##    而按钮本身就是内容之一，从它推导宽度会形成循环依赖
##    （卡片宽 → 按钮宽 → 卡片宽…）。改成固定基准，见 `_item_width()`。
##
## `parent` 默认为 `_body`；存档槽 / 设置行要放进内容面板里时传内层 VBox。
func _button(text: String, cb: Callable, disabled: bool = false,
		height: float = ITEM_H, parent: Control = null,
		width: float = -1.0) -> Button:
	var b := Button.new()
	b.set_script(HoverButton)
	b.text = text
	var w := _item_width() if width <= 0.0 else width
	b.custom_minimum_size = Vector2(w, height * _s)
	b.add_theme_font_size_override("font_size", UiKit.fs(21, _s))
	b.disabled = disabled
	if not disabled:
		b.pressed.connect(cb)
	b.alignment = HORIZONTAL_ALIGNMENT_CENTER
	b.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	# 菜单项直接显示在动态深海背景上：不画任何胶囊底、描边、投影或焦点框。
	# 透明 StyleBoxEmpty 仍保留原按钮的宽高作为点击热区；悬浮反馈只由
	# HoverButton 的 scale + 字体变强调色完成（不改字号、不重排）。
	var bare := StyleBoxEmpty.new()
	b.add_theme_stylebox_override("normal", bare)
	b.add_theme_stylebox_override("hover", bare)
	b.add_theme_stylebox_override("pressed", bare)
	b.add_theme_stylebox_override("disabled", bare)
	b.add_theme_stylebox_override("focus", bare)
	if disabled:
		b.add_theme_color_override("font_disabled_color", MtPalette.DIM)
	(parent if parent != null else _body).add_child(b)
	if not disabled:
		_key_buttons.append(b)
		b.mouse_entered.connect(_on_key_button_mouse_entered.bind(b))
	return b


# ================================================================ 深海主题构件

## 菜单项基准尺寸（逻辑像素，实际再乘 `_s`）。
const ITEM_W := 400.0
const ITEM_H := 58.0


## 圆角「气泡」样式：仍供图鉴分类页签等带明确边界的子页控件使用。
## 主菜单 / 暂停菜单的按钮不再使用它（见 `_button` 的透明热区）。
func _pill(fill: Color, border: Color, radius_px: float,
		shadow: bool = true) -> StyleBoxFlat:
	var sb := StyleBoxFlat.new()
	sb.bg_color = fill
	sb.border_color = border
	sb.set_border_width_all(1)
	sb.set_corner_radius_all(int(radius_px * _s))
	sb.content_margin_left = 18.0 * _s
	sb.content_margin_right = 18.0 * _s
	sb.content_margin_top = 8.0 * _s
	sb.content_margin_bottom = 8.0 * _s
	if shadow:
		sb.shadow_color = Color(0.0, 0.03, 0.05, 0.45)
		sb.shadow_size = int(8.0 * _s)
		sb.shadow_offset = Vector2(0.0, 3.0 * _s)
	return sb


## 菜单项宽度：固定基准，不跟着视口宽度跑（按钮太宽会像一条横幅）。
func _item_width() -> float:
	return ITEM_W * _s


## 内容面板（存档槽 / 设置）—— 深渊色底 + 细描边 + 圆角。
func _make_card(w: float) -> VBoxContainer:
	var pc := PanelContainer.new()
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.035, 0.098, 0.133, 0.88)
	sb.border_color = MtPalette.BORDER
	sb.set_border_width_all(1)
	sb.set_corner_radius_all(int(16.0 * _s))
	sb.content_margin_left = 34.0 * _s
	sb.content_margin_right = 34.0 * _s
	sb.content_margin_top = 28.0 * _s
	sb.content_margin_bottom = 28.0 * _s
	sb.shadow_color = Color(0.0, 0.02, 0.04, 0.50)
	sb.shadow_size = int(14.0 * _s)
	sb.shadow_offset = Vector2(0.0, 4.0 * _s)
	pc.add_theme_stylebox_override("panel", sb)
	pc.custom_minimum_size = Vector2(w, 0.0)
	pc.size_flags_horizontal = Control.SIZE_SHRINK_CENTER

	var inner := VBoxContainer.new()
	inner.add_theme_constant_override("separation", int(14.0 * _s))
	inner.alignment = BoxContainer.ALIGNMENT_CENTER
	pc.add_child(inner)
	_body.add_child(pc)
	return inner


## 装饰分隔线：两段细线夹一颗海光菱形。
func _make_ornament(w: float) -> Control:
	var row := HBoxContainer.new()
	row.alignment = BoxContainer.ALIGNMENT_CENTER
	row.add_theme_constant_override("separation", int(12.0 * _s))
	row.custom_minimum_size = Vector2(w, int(20.0 * _s))
	row.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE

	var gem := UiKit.make_label("◆", UiKit.fs(11, _s), MtPalette.ACCENT)
	gem.size_flags_vertical = Control.SIZE_SHRINK_CENTER

	for side in range(2):
		var line := ColorRect.new()
		line.color = Color(MtPalette.BORDER.r, MtPalette.BORDER.g, MtPalette.BORDER.b, 0.85)
		line.custom_minimum_size = Vector2(w * 0.28, 1.0)
		line.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		line.mouse_filter = Control.MOUSE_FILTER_IGNORE
		row.add_child(line)
		if side == 0:
			row.add_child(gem)
	return row


## 子页页眉：页名 + 装饰线。ROOT 页不用它（ROOT 有 logo 标题行）。
func _page_header(text: String, w: float) -> void:
	var lb := UiKit.make_label(text, UiKit.fs(30, _s), MtPalette.ACCENT)
	lb.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	lb.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	lb.custom_minimum_size = Vector2(w, int(46.0 * _s))
	_body.add_child(lb)
	_body.add_child(_make_ornament(w))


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


func _rebuild() -> void:
	if _body == null:
		return
	_key_buttons.clear()
	_key_focus = 0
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
	_apply_key_focus.call_deferred()


func _on_key_button_mouse_entered(btn: Button) -> void:
	for i in range(_key_buttons.size()):
		if _key_buttons[i] == btn:
			_key_focus = i
		elif is_instance_valid(_key_buttons[i]):
			_key_buttons[i].call("set_keyboard_focus", false)


func _apply_key_focus() -> void:
	for i in range(_key_buttons.size()):
		var b := _key_buttons[i]
		if is_instance_valid(b):
			b.call("set_keyboard_focus", i == _key_focus and is_visible_in_tree())


func _move_key_focus(delta_i: int) -> void:
	if _key_buttons.is_empty():
		return
	_key_focus = posmod(_key_focus + delta_i, _key_buttons.size())
	_apply_key_focus()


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
	else:
		_title.text = I18n.t("paused")

	# 标题行（logo + 名称）只在 **ROOT** 页显示；进设置/存档页时换成页面名，
	# 否则"深海魔塔"会一直挂着，玩家分不清自己在哪一层。
	_set_title_row_visible(true)
	_body.add_child(_make_ornament(_item_width()))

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
	_set_title_row_visible(false)
	var w := _item_width() * 1.25
	_page_header("载 入 游 戏" if loading else "保 存 游 戏", w)
	_hint.text = "Esc 返回"

	var inner := _make_card(w)
	for i in range(_slots.size()):
		var sl: Dictionary = _slots[i]
		var exists := bool(sl.get("exists", false))
		var label := "槽 %d　" % (i + 1)
		if exists:
			label += "%s　Lv.%d　%s" % [
				String(sl.get("level_label", "")), int(sl.get("level", 1)),
				String(sl.get("playtime", ""))]
		else:
			label += "（空）"

		var slot_index := i
		if loading:
			_button(label, func() -> void: _emit_load(slot_index), not exists,
				ITEM_H, inner, w - 68.0 * _s)
		else:
			_button(label, func() -> void: _emit_save(slot_index), false,
				ITEM_H, inner, w - 68.0 * _s)

	if loading and _slots.is_empty():
		inner.add_child(UiKit.make_label("还没有任何存档",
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
	var w := _item_width() * 1.25
	_page_header(I18n.t("menu_settings"), w)
	_hint.text = I18n.t("menu_back")

	var inner := _make_card(w)

	# ---------------- 语言 ----------------
	inner.add_child(_combo_row(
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
	inner.add_child(_combo_row(
		I18n.t("set_window_mode"),
		[I18n.t("mode_windowed"), I18n.t("mode_fullscreen")],
		1 if _fullscreen else 0,
		func(idx: int) -> void:
			_fullscreen = (idx == 1)
			window_mode_changed.emit(_fullscreen)))

	# ---------------- 声音（一路）----------------
	inner.add_child(_volume_row(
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


# ================================================================ 图鉴悬浮浮层

## 创建浮层节点（第一百七十五改）。
##
## 为什么挂在 MenuPanel 根上而不是卡片里：浮层必须能**画出卡片边界**，
## 挂在卡片里会被 ScrollContainer 裁掉。所以挂在面板最外层，用 z_index 压住一切。
func _make_codex_tooltip() -> PanelContainer:
	var tip := PanelContainer.new()
	tip.visible = false
	tip.mouse_filter = Control.MOUSE_FILTER_IGNORE   # 浮层不吃鼠标事件
	tip.z_index = 200                                # 高于所有卡片
	var sb := StyleBoxFlat.new()
	sb.bg_color = Color(0.043, 0.114, 0.149, 0.97)   # 比面板更深一档，读得出层次
	sb.set_corner_radius_all(int(10 * _s))
	sb.border_width_left = 1
	sb.border_width_top = 1
	sb.border_width_right = 1
	sb.border_width_bottom = 1
	sb.border_color = MtPalette.ACCENT
	sb.content_margin_left = 14 * _s
	sb.content_margin_right = 14 * _s
	sb.content_margin_top = 10 * _s
	sb.content_margin_bottom = 10 * _s
	tip.add_theme_stylebox_override("panel", sb)

	var lb := UiKit.make_label("", UiKit.fs(13, _s), MtPalette.TEXT)
	lb.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	lb.custom_minimum_size = Vector2(360.0 * _s, 0)
	tip.add_child(lb)

	add_child(tip)

	_codex_tooltip_label = lb
	# 延迟计时器：0.15 秒后才显示，鼠标快速划过时不会闪一串
	_codex_tooltip_timer = Timer.new()
	_codex_tooltip_timer.one_shot = true
	_codex_tooltip_timer.wait_time = 0.15
	_codex_tooltip_timer.timeout.connect(func() -> void: _commit_codex_tooltip())
	add_child(_codex_tooltip_timer)

	return tip


## 鼠标进入卡片：记下目标，延迟 0.15 秒后真正显示。
func _request_codex_tooltip(idx: int, card: Control) -> void:
	_codex_hover_idx = idx
	_codex_pending_card = card
	if _codex_tooltip_timer != null:
		_codex_tooltip_timer.start()


## 计时器到点：填内容 + 定位。
func _commit_codex_tooltip() -> void:
	if _codex_tooltip == null or _codex_hover_idx < 0:
		return
	var rows: Array = _codex_rows_for_tab()
	if _codex_hover_idx >= rows.size():
		return
	var e: Dictionary = rows[_codex_hover_idx]
	_codex_tooltip_label.text = _format_codex_entry(_codex_tab, e)
	_codex_tooltip.visible = true
	_codex_tooltip.reset_size()
	_place_codex_tooltip()


## 把浮层放在悬浮卡片的右侧；右边放不下就放左侧，再不行放卡片下方 / 上方。
## 关键是**不遮住正在看的卡片**，同时始终夹在可视区内。
func _place_codex_tooltip() -> void:
	if _codex_tooltip == null:
		return
	var vp: Vector2 = _viewport_size()
	var m: Vector2 = get_global_mouse_position()
	var sz: Vector2 = _codex_tooltip.size
	var pad := 16.0 * _s

	if _codex_pending_card != null and is_instance_valid(_codex_pending_card):
		var cr: Rect2 = _codex_pending_card.get_global_rect()
		var x := cr.position.x
		var y := cr.position.y
		# 优先右侧；放不下翻到左侧。
		if cr.position.x + cr.size.x + pad + sz.x <= vp.x - pad:
			x = cr.position.x + cr.size.x + pad
			y = cr.position.y
		elif cr.position.x - pad - sz.x >= pad:
			x = cr.position.x - pad - sz.x
			y = cr.position.y
		elif cr.position.y + cr.size.y + pad + sz.y <= vp.y - pad:
			x = cr.position.x
			y = cr.position.y + cr.size.y + pad
		else:
			x = cr.position.x
			y = cr.position.y - pad - sz.y
		x = clampf(x, pad, maxf(pad, vp.x - sz.x - pad))
		y = clampf(y, pad, maxf(pad, vp.y - sz.y - pad))
		_codex_tooltip.position = Vector2(x, y)
		return

	var x := m.x + pad
	var y := m.y + pad
	# 右边放不下 -> 翻到鼠标左侧
	if x + sz.x > vp.x - pad:
		x = m.x - sz.x - pad
	# 下边放不下 -> 翻到鼠标上方
	if y + sz.y > vp.y - pad:
		y = m.y - sz.y - pad
	# 兜底夹取，保证永不越界
	x = clampf(x, pad, maxf(pad, vp.x - sz.x - pad))
	y = clampf(y, pad, maxf(pad, vp.y - sz.y - pad))
	_codex_tooltip.position = Vector2(x, y)


## 鼠标离开卡片：立即收起（不等待）。
func _hide_codex_tooltip() -> void:
	_codex_hover_idx = -1
	_codex_pending_card = null
	if _codex_tooltip_timer != null:
		_codex_tooltip_timer.stop()
	if _codex_tooltip != null:
		_codex_tooltip.visible = false


## 当前分类的条目列表。
func _codex_rows_for_tab() -> Array:
	if _codex_tab == 0:
		return _codex.get("monsters", [])
	if _codex_tab == 1:
		return _codex_object_rows()
	# 「升级」页：Qoder 画的六品级道具图鉴（9 系列 × 6 品级 = 54 件）。
	return _codex_upgraded_rows()


## 读取 Qoder 六品级道具图鉴数据并展平成 54 行卡片。
##
## 图标原稿由 Qoder 提供（icons/*_g0..g5.png，256×256 RGBA），已原样复制到
## assets/sprites/upgraded/；名称、设计主属性与效果一并来自 Qoder 的
## render_recipes.py / render_codex.py，导入到 assets/codex/upgraded_items.json。
## 这一页是「美术设计稿」图鉴：不参与战斗结算，数值也不冒充当前版本规则。
func _codex_upgraded_rows() -> Array:
	if not _codex_upgraded.is_empty():
		return _codex_upgraded
	if not FileAccess.file_exists(UPGRADED_CODEX_PATH):
		push_warning("升级图鉴数据缺失: " + UPGRADED_CODEX_PATH)
		return []
	var parsed: Variant = JSON.parse_string(FileAccess.get_file_as_string(UPGRADED_CODEX_PATH))
	if typeof(parsed) != TYPE_DICTIONARY:
		push_warning("升级图鉴数据不是合法 JSON 对象: " + UPGRADED_CODEX_PATH)
		return []
	var payload: Dictionary = parsed
	var note := String(payload.get("note", ""))
	var series_list: Array = payload.get("series", [])
	for s in series_list:
		if typeof(s) != TYPE_DICTIONARY:
			continue
		var ser: Dictionary = s
		var grades: Array = ser.get("grades", [])
		for g in grades:
			if typeof(g) != TYPE_DICTIONARY:
				continue
			var gd: Dictionary = g
			_codex_upgraded.append({
				"sprite": String(gd.get("icon", "")),
				"name": String(gd.get("name", "")),
				"series": String(ser.get("series", "")),
				"category": String(ser.get("category", "")),
				"category_name": String(ser.get("category_name", "")),
				"role": String(ser.get("role", "")),
				"tier": String(gd.get("tier", "")),
				"tier_color": String(gd.get("tier_color", "")),
				"grade_index": int(gd.get("grade_index", 0)),
				"grade_total": grades.size(),
				"stat": String(gd.get("stat", "")),
				"effects": gd.get("effects", []),
				"design_note": note,
			})
	return _codex_upgraded


## 「道具」页 = 游戏里出现过的**所有东西**：背包道具 + 书页物件 + 场景地块。
##
## 三张表按贴图去重 —— 同一张图（红药水 / 大剑 / 宝石…）在三张表里各有一条，
## 卡片只画一张，鼠标移上去把三种身份都列出来（见 `_format_codex_entry`）。
## 结果按「道具 → 书页物件 → 场景物件」排序，先看能用的，再看地上的。
func _codex_object_rows() -> Array:
	if not _codex_objects.is_empty():
		return _codex_objects

	var out: Array = []
	var seen := {}
	var sources := [
		["道具", _codex.get("items", [])],
		["书页物件", _codex.get("books", [])],
		["场景物件", _codex.get("tiles", [])],
	]
	for src in sources:
		var kind: String = src[0]
		for e in src[1]:
			var spr := String(e.get("sprite", ""))
			if spr.is_empty():
				continue
			var part: Dictionary = e.duplicate()
			part["kind"] = kind
			if seen.has(spr):
				out[seen[spr]]["parts"].append(part)
			else:
				seen[spr] = out.size()
				out.append({"sprite": spr, "parts": [part]})

	_codex_objects = out
	return out




func _build_codex() -> void:
	# ★ 子页必须隐藏标题行 —— 否则 ROOT 的 logo 行还占着 116px，
	#   而图鉴内容按"无标题行"排版，整页往下错位（用户截图第 2 条）。
	_set_title_row_visible(false)
	_hint.text = I18n.t("menu_back")

	# 子页自己的页眉（页名 + 装饰线）
	_page_header(I18n.t("codex_title"), _codex_w())

	if _codex.is_empty():
		_body.add_child(UiKit.make_label("这个版本的 C++ 还没有图鉴接口",
			UiKit.fs(15, _s), MtPalette.DIM))
		return

	# 分类页签（第一百七十六改：整体放大）
	#
	# 用户反馈「标签页太小了」。原来 96×34、字号 14，在图鉴放大到近满屏后
	# 显得像一行小注脚。现在 168×56、字号 22，间距也拉开。
	#
	# 「怪物 / 道具 / 升级」三页：书页物件已并进「道具」页；「升级」页展示
	# Qoder 画的六品级道具造型图鉴（白→绿→蓝→紫→金→红）。
	var tabs := HBoxContainer.new()
	tabs.add_theme_constant_override("separation", int(16 * _s))
	tabs.custom_minimum_size = Vector2(_codex_w(), 0)
	tabs.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_body.add_child(tabs)
	var names := ["怪物", "道具", "升级"]
	for i in range(names.size()):
		var idx := i
		var b := Button.new()
		b.text = names[i]
		b.custom_minimum_size = Vector2(168.0 * _s, 56.0 * _s)
		b.add_theme_font_size_override("font_size", UiKit.fs(22, _s))
		b.focus_mode = Control.FOCUS_NONE
		var on := idx == _codex_tab
		b.add_theme_stylebox_override("normal", _pill(
			Color(0.118, 0.329, 0.384, 0.96) if on
			else Color(0.055, 0.145, 0.188, 0.72),
			MtPalette.ACCENT if on else MtPalette.BORDER, 14.0, false))
		b.add_theme_stylebox_override("hover", _pill(
			Color(0.118, 0.329, 0.384, 0.96), MtPalette.ACCENT, 14.0, false))
		b.add_theme_stylebox_override("pressed", _pill(
			Color(0.063, 0.180, 0.224, 0.98), MtPalette.ACCENT, 14.0, false))
		b.add_theme_color_override("font_color",
			MtPalette.ACCENT if on else MtPalette.TEXT)
		b.add_theme_color_override("font_hover_color", MtPalette.ACCENT)
		b.add_theme_color_override("font_pressed_color", MtPalette.ACCENT)
		b.pressed.connect(func() -> void:
			_codex_tab = idx
			_rebuild())
		tabs.add_child(b)

	# 卡片区占满整个图鉴宽度（第一百七十五改）。
	#
	# 用户要求：「把右边专门用来展示详情的框干掉，详情改成弹出一个框」。
	# 所以这里不再有左右两栏 —— 只有一块卡片网格，
	# 详情走 _codex_tooltip 浮层（见 _show_codex_tooltip）。
	#
	# ★ 高度不再写死比例：红框高度由 `_relayout()` 钉死，这里让网格把
	#   标题/页签之外剩下的高度全部吃掉（EXPAND_FILL），卡片在框内滚动。
	_body.size_flags_vertical = Control.SIZE_EXPAND_FILL

	var scroll := ScrollContainer.new()
	scroll.custom_minimum_size = Vector2(_codex_w(), 0)
	scroll.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	_body.add_child(scroll)

	# 卡片网格：宽度放大后 6 列仍合适（一屏 30 张）。
	_codex_list = GridContainer.new()
	_codex_list.columns = _codex_columns()
	_codex_list.add_theme_constant_override("h_separation", int(10 * _s))
	_codex_list.add_theme_constant_override("v_separation", int(10 * _s))
	_codex_list.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	scroll.add_child(_codex_list)

	# 悬浮浮层（第一百七十五改）—— 替代原来右侧的固定详情栏。
	#
	# ⚠️ 浮层和它的计时器挂在**面板根**上（不能进 `_body`，会被滚动区裁掉），
	#    所以 `_clear_body()` 清不掉它们。换页时必须自己收掉 —— 否则上一页的
	#    浮层会原样留在屏幕上（切到「道具」页时怪物浮层还挂着）。
	_hide_codex_tooltip()
	if _codex_tooltip != null:
		_codex_tooltip.queue_free()
		_codex_tooltip = null
	if _codex_tooltip_timer != null:
		_codex_tooltip_timer.queue_free()
		_codex_tooltip_timer = null
	_codex_tooltip = _make_codex_tooltip()

	_rebuild_codex_list()


func _rebuild_codex_list() -> void:
	if _codex_list == null:
		return
	for c in _codex_list.get_children():
		c.queue_free()

	var rows: Array = _codex_rows_for_tab()

	# 卡片：只画图标，不带任何文字。
	#
	# 用户要求「卡片只显示图片，文字悬浮才显示」。
	# 卡片是一个 TextureRect + 透明 Button 覆盖层：
	#   · Button 负责 mouse_entered / mouse_exited（TextureRect 收不到这些信号）
	#   · 悬浮时给卡片加一圈高亮描边，视觉上确认「鼠标在这一张上」
	for i in range(rows.size()):
		var e: Dictionary = rows[i]
		var idx := i

		var card := PanelContainer.new()
		card.custom_minimum_size = Vector2(_codex_card_px(), _codex_card_px())
		var sb := StyleBoxFlat.new()
		sb.bg_color = MtPalette.PANEL_2
		sb.set_corner_radius_all(int(8 * _s))
		sb.border_width_left = 1
		sb.border_width_top = 1
		sb.border_width_right = 1
		sb.border_width_bottom = 1
		sb.border_color = MtPalette.BORDER
		card.add_theme_stylebox_override("panel", sb)

		var icon := TextureRect.new()
		icon.expand_mode = TextureRect.EXPAND_FIT_WIDTH_PROPORTIONAL
		icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
		icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var spr := String(e.get("sprite", ""))
		if not spr.is_empty():
			icon.texture = SpriteLib.tex(spr)
		card.add_child(icon)
		_codex_list.add_child(card)

		var hit := Button.new()
		hit.flat = true
		hit.focus_mode = Control.FOCUS_NONE
		hit.mouse_default_cursor_shape = Control.CURSOR_POINTING_HAND
		hit.set_anchors_preset(Control.PRESET_FULL_RECT)
		# 悬浮：高亮描边 + 弹出详情浮层（第一百七十五改）
		hit.mouse_entered.connect(func() -> void:
			sb.border_color = MtPalette.ACCENT
			sb.bg_color = MtPalette.PANEL_2.lightened(0.18)
			_request_codex_tooltip(idx, card))
		# 移出：描边复原 + 立即收起浮层
		hit.mouse_exited.connect(func() -> void:
			sb.border_color = MtPalette.BORDER
			sb.bg_color = MtPalette.PANEL_2
			_hide_codex_tooltip())
		hit.pressed.connect(func() -> void: _show_codex_detail(idx))
		card.add_child(hit)

	# 不预填详情：等悬停（见上面注释）


## 点击卡片时也弹浮层（第一百七十五改）。
##
## 原来这里是往右侧固定详情栏写文字；那个栏已经被移除，
## 所以点击改成「立即显示浮层」，与悬停并存（悬停是延迟 0.15s，点击是立刻）。
func _show_codex_detail(i: int) -> void:
	var rows: Array = _codex_rows_for_tab()
	if i < 0 or i >= rows.size():
		return
	_codex_hover_idx = i
	if _codex_list != null and i < _codex_list.get_child_count():
		_codex_pending_card = _codex_list.get_child(i)
	else:
		_codex_pending_card = null
	if _codex_tooltip_timer != null:
		_codex_tooltip_timer.stop()
	_commit_codex_tooltip()


## 把一条图鉴记录排版成多行文本。
## ★ 这里**只排版、不计算** —— 所有数字都是 e 里的原始值。
func _format_codex_entry(tab: int, e: Dictionary) -> String:
	var lines: Array = []
	if tab == 0:
		lines.append("【%s】%s" % [
			"塔主" if bool(e.get("is_boss", false)) else "怪物",
			String(e.get("name", ""))])
		lines.append("")
		lines.append("生命　%d" % int(e.get("hp", 0)))
		lines.append("攻击　%d" % int(e.get("atk", 0)))
		lines.append("防御　%d" % int(e.get("def", 0)))
		# 实时战斗三属性（第一百七十三改）。
		# 放在攻防之后、收益之前：先给"怎么打"，再给"打赢拿多少"。
		lines.append("速度　%.1f 次/秒" % float(e.get("speed", 1.0)))
		lines.append("精准　%d" % int(e.get("accuracy", 0)))
		lines.append("闪避　%d" % int(e.get("evasion", 0)))
		lines.append("金币　%d" % int(e.get("gold", 0)))
		lines.append("经验　%d" % int(e.get("exp", 0)))
		return "\n".join(lines)
	if tab == 2:
		return _format_upgraded_entry(e)

	# 「道具」页：一张卡片可能对应好几条记录（同一张图在道具 / 书页 / 场景
	# 三张表里各有一条），每条一段，段与段之间空一行。
	var parts: Array = e.get("parts", [])
	for i in range(parts.size()):
		var p: Dictionary = parts[i]
		var kind := String(p.get("kind", ""))
		if i > 0:
			lines.append("")
		lines.append("【%s】%s" % [
			"材料" if kind == "道具" and bool(p.get("is_material", false)) else kind,
			String(p.get("name", ""))])
		lines.append("")
		lines.append(String(p.get("desc", "")))
		if kind == "道具":
			lines.append("")
			if bool(p.get("is_material", false)):
				var target_name := String(p.get("target_grade_name", ""))
				if target_name.is_empty():
					lines.append("用途　升阶材料（不能食用，也不能摆上书页）")
				else:
					lines.append("用途　升阶材料：把武器或防具升到【%s】品级（不能食用，也不能摆上书页）" % target_name)
			elif bool(p.get("passive", false)):
				lines.append("被动生效")
			elif bool(p.get("usable_in_combat", false)):
				lines.append("可在战斗中直接使用")
			elif bool(p.get("usable_out_of_combat", false)):
				lines.append("可在非战斗状态使用")
			else:
				lines.append("不能直接使用（摆上书页 / 用来升阶）")
		elif kind == "书页物件":
			lines.append("")
			lines.append("占格　%d × %d" % [int(p.get("w", 0)), int(p.get("h", 0))])
			if bool(p.get("can_upgrade", false)):
				lines.append("可升阶（用对应的升阶材料；六品级造型见图鉴「升级」页）")
	return "\n".join(lines)


## 「升级」页条目：Qoder 六品级图鉴。只排版 JSON 中的原始名称、设计主属性
## 与设计效果；明确标注是美术设计稿，避免把设计数值当成当前战斗规则。
func _format_upgraded_entry(e: Dictionary) -> String:
	var lines: Array = []
	var series := String(e.get("series", ""))
	var uname := String(e.get("name", ""))
	lines.append("【六品级图鉴 · %s】%s" % [String(e.get("category_name", "")), uname])
	if uname == series:
		lines.append("%s品（%d/%d）" % [
			String(e.get("tier", "")), int(e.get("grade_index", 0)), int(e.get("grade_total", 6))])
	else:
		lines.append("%s系列　%s品（%d/%d）" % [
			series, String(e.get("tier", "")), int(e.get("grade_index", 0)),
			int(e.get("grade_total", 6))])
	lines.append("")
	lines.append(String(e.get("role", "")))
	lines.append("")
	lines.append("设计主属性　%s" % String(e.get("stat", "")))
	var effects: Array = e.get("effects", [])
	if not effects.is_empty():
		lines.append("设计效果")
		for ef in effects:
			lines.append("· %s" % String(ef))
	lines.append("")
	lines.append("说明　Qoder 美术设计稿；实际规则以升阶面板为准。")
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
	if k != null and k.pressed and not k.echo:
		if k.keycode == KEY_UP or k.keycode == KEY_W:
			if not _key_buttons.is_empty():
				_move_key_focus(-1)
				get_viewport().set_input_as_handled()
			return
		if k.keycode == KEY_DOWN or k.keycode == KEY_S:
			if not _key_buttons.is_empty():
				_move_key_focus(1)
				get_viewport().set_input_as_handled()
			return
		if k.keycode == KEY_ENTER or k.keycode == KEY_KP_ENTER or k.keycode == KEY_SPACE:
			if not _key_buttons.is_empty():
				var focused := _key_buttons[posmod(_key_focus, _key_buttons.size())]
				if is_instance_valid(focused) and not focused.disabled:
					focused.emit_signal("pressed")
					get_viewport().set_input_as_handled()
			return
	if k != null and k.pressed and not k.echo and k.keycode == KEY_ESCAPE:
		# Esc 的语义：子页 → 回主菜单；主菜单 → 收起（继续游戏）
		if _page != Page.ROOT:
			_page = Page.ROOT
			_rebuild()
		else:
			if not _title_mode:
				closed.emit()
		get_viewport().set_input_as_handled()
