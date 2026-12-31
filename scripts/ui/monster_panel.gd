extends Control

## MonsterPanel —— 怪物信息面板（参考图里的「怪物信息界面」）。
##
## 显示「主角正前方那一格」的怪物详情：立绘 + 生命/攻击/防御 + 击杀奖励 + 能否打赢。
##
## 铁律：所有判断（能不能打赢 / 会掉多少血）都来自 C++ 的
## GameApi.get_monster_info()（契约 §6）的 can_defeat / damage_taken / safe 字段，
## 本文件**不做任何战斗公式推算**。
##
## 两种显示模式（第五十九轮，用户 m02142「右键查看的怪物信息显示在图1标注处」）：
##   · **朝向模式**（默认）：跟着主角朝向自动刷新，见 main.gd 的 `_refresh_monster_panel()`。
##   · **查看模式**：右键点了某只怪就驻留显示那一只，不再被「转身」冲掉 ——
##     否则右键看完信息、顺手按方向键，面板会在下一步立刻变回「前方没有怪物」，
##     玩家等于什么都没看到。查看模式由 `clear_view()` 退出（移动 / Esc / 再点空地）。
## 面板标题也跟着变（「怪物信息」/「查看怪物」），玩家能看出自己现在在看的是哪一个。
##
## 布局：**全比例**（task-14）。原来所有字号（15/17/16/13/12）和行距（26/52/78/102）
## 都是写死的像素，容器一变矮就溢出；现在统一由 `u = minf(w, h * 0.62)` 推出 ——
## u 是「一条参考边长」，横向被宽度卡住、纵向被高度卡住，两个方向都不会顶破。
## 内容块（立绘 → 名字 → 数值 → 奖励 → 结论）按流式堆叠，堆完若还有富余就
## 把一部分并进行距、剩下的上下居中；若不够就整体等比收缩（字号跟着缩），
## 保证结论那两行 autowrap 永远有地方放。

const MtPalette = preload("res://scripts/core/mt_palette.gd")
const UiKit = preload("res://scripts/ui/ui_kit.gd")
const SpriteLib = preload("res://scripts/core/sprite_lib.gd")

## 参考边长系数：u = minf(w, h * U_H_RATIO)。
## 0.62 是「宽高都不顶破」的经验值 —— 面板再高 u 也不会超过宽度，再窄也不会超过高度。
const U_H_RATIO := 0.62

## 以下系数都是「除以 u」得到的（基准：u≈422.8 时等于原来的写死像素值）。
const PAD_R := 0.0331          ## 14px
const Y_TITLE_R := 0.0237      ## 10px
const Y_SEP_R := 0.0804        ## 34px
const Y_EMPTY_R := 0.1420      ## 60px
const BOX_TOP_R := 0.1041      ## 44px
const GAP_NAME_R := 0.0189     ## 8px
const NAME_H_R := 0.0568       ## 24px
const GAP_ROWS_R := 0.0142     ## 6px
const ROW_STEP_R := 0.0615     ## 26px
const ROW_H_R := 0.0520        ## 22px
const REWARD_H_R := 0.0473     ## 20px
const VERDICT_H_R := 0.1041    ## 44px
## 立绘框边长系数（相对 body 高度）。
const PORTRAIT_BODY_R := 0.42

const FS_TITLE_R := 0.0355     ## 15px
const FS_NAME_R := 0.0402      ## 17px
const FS_VALUE_R := 0.0378     ## 16px
const FS_TAG_R := 0.0307       ## 13px
const FS_REWARD_R := 0.0284    ## 12px
const FS_VERDICT_R := 0.0307   ## 13px

var _box: Panel
var _portrait: TextureRect
var _title: Label
var _title_bar: ColorRect
var _name_label: Label
var _hp_label: Label
var _atk_label: Label
var _def_label: Label
var _reward_label: Label
var _verdict_bg: Panel
var _verdict_label: Label
var _empty_label: Label
var _empty_decor: Control
var _detail_root: Control


## 空态时的精致深海罗盘微饰（纯视觉，不挡点击）。
class EmptyRadar extends Control:
	func _draw() -> void:
		var c := size * 0.5
		var r := minf(size.x, size.y) * 0.42
		if r < 6.0:
			return
		var col := Color(MtPalette.ACCENT.r, MtPalette.ACCENT.g, MtPalette.ACCENT.b, 0.22)
		var col_dim := Color(MtPalette.BORDER.r, MtPalette.BORDER.g, MtPalette.BORDER.b, 0.24)
		draw_arc(c, r, 0.0, TAU, 36, col_dim, 1.5, true)
		draw_arc(c, r * 0.62, 0.0, TAU, 28, col, 1.2, true)
		draw_line(c + Vector2(-r * 1.15, 0.0), c + Vector2(r * 1.15, 0.0), col_dim, 1.0)
		draw_line(c + Vector2(0.0, -r * 1.15), c + Vector2(0.0, r * 1.15), col_dim, 1.0)
		var d := r * 0.16
		draw_colored_polygon(PackedVector2Array([
			c + Vector2(0.0, -d), c + Vector2(d, 0.0),
			c + Vector2(0.0, d), c + Vector2(-d, 0.0),
		]), Color(MtPalette.ACCENT.r, MtPalette.ACCENT.g, MtPalette.ACCENT.b, 0.42))

## _build() 期间算出来、_add_row() 要用的尺度（避免重复推算）。
var _u := 422.8
var _pad := 14.0
var _fs_tag := 13
var _fs_value := 16
var _row_h := 22.0

var _built_for := Vector2.ZERO   ## 上次 _build() 用的尺寸，尺寸变了才重建

## 查看模式（第五十九轮）：非空时面板**不跟着朝向刷新**，驻留显示右键点的那只。
## 存的是那只怪的格子，退出查看模式时用它判断「是不是同一只」。
var _view_lock := false
var _view_cell := Vector2i(-1, -1)
## 查看目标的怪物类型 id。格子本身不是身份：怪物回合里 A 走出格子、B 紧接着
## 走进同一个格子时格子仍然「有怪」。main 会用 move 事件跟随 A 的新格子；
## 这里的 id 作为额外防线，防止同格换成不同种类怪物时继续显示错目标。
var _view_id := -1


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	# ⚠️ 不能写 custom_minimum_size = size（会把 .tscn 的旧像素尺寸冻成下限，
	# 顶回 main.gd 按比例算的新尺寸）。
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
	for child in get_children():
		remove_child(child)
		child.queue_free()
	_box = null
	_portrait = null
	_title = null
	_title_bar = null
	_name_label = null
	_hp_label = null
	_atk_label = null
	_def_label = null
	_reward_label = null
	_verdict_bg = null
	_verdict_label = null
	_empty_label = null
	_empty_decor = null
	_detail_root = null
	_build()


func _build() -> void:
	if _built_for == Vector2.ZERO:
		_built_for = size
	var w := size.x
	var h := size.y
	if w < 8.0 or h < 8.0:
		return

	# ---- 尺度：一条参考边长推全部
	var u: float = minf(w, h * U_H_RATIO)
	_u = u
	var pad: float = maxf(5.0, u * PAD_R)
	_pad = pad
	var inner_w: float = maxf(8.0, w - pad * 2.0)

	var fs_title: int = maxi(9, int(round(u * FS_TITLE_R)))
	var fs_name: int = maxi(10, int(round(u * FS_NAME_R)))
	var fs_value: int = maxi(9, int(round(u * FS_VALUE_R)))
	var fs_tag: int = maxi(8, int(round(u * FS_TAG_R)))
	var fs_reward: int = maxi(8, int(round(u * FS_REWARD_R)))
	var fs_verdict: int = maxi(8, int(round(u * FS_VERDICT_R)))
	_fs_tag = fs_tag
	_fs_value = fs_value

	var y_title: float = maxf(4.0, u * Y_TITLE_R)
	var y_sep: float = maxf(y_title + float(fs_title) * 1.5, u * Y_SEP_R)

	var panel := UiKit.make_glass_panel(Vector2(w, h), MtPalette.PANEL_GLASS,
		MtPalette.BORDER_SOFT, 12, y_sep, MtPalette.ACCENT, 12, true)
	panel.size = Vector2(w, h)
	add_child(panel)

	var title_h := maxf(float(fs_title) * 1.5, u * 0.05)
	_title_bar = ColorRect.new()
	_title_bar.color = MtPalette.BORDER
	_title_bar.position = Vector2(pad, y_title + title_h * 0.20)
	_title_bar.size = Vector2(maxf(3.0, w * 0.007), title_h * 0.60)
	_title_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_child(_title_bar)

	_title = UiKit.make_label("怪物信息", fs_title, Color(MtPalette.TEXT.r, MtPalette.TEXT.g, MtPalette.TEXT.b, 0.88))
	_title.position = Vector2(pad + _title_bar.size.x + 8.0, y_title)
	_title.size = Vector2(inner_w - 14.0, title_h)
	_title.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	panel.add_child(_title)

	var sep := UiKit.make_soft_divider(inner_w,
		Color(MtPalette.ACCENT.r, MtPalette.ACCENT.g, MtPalette.ACCENT.b, 0.42), false)
	sep.position = Vector2(pad, y_sep)
	panel.add_child(sep)

	# ---- 「前方没有怪物」占位（居中排布：深海罗盘微饰 + 主文案 + 操作引导）
	var body_top: float = maxf(y_sep + u * 0.012, u * BOX_TOP_R)
	var body_bottom: float = h - maxf(6.0, pad * 0.6)
	var body_h: float = maxf(24.0, body_bottom - body_top)

	var radar_sz := clampf(minf(inner_w * 0.26, body_h * 0.22), 36.0, 96.0)
	var empty_mid_y := body_top + body_h * 0.44
	_empty_decor = Control.new()
	_empty_decor.position = Vector2.ZERO
	_empty_decor.size = Vector2(w, h)
	_empty_decor.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_child(_empty_decor)

	var radar := EmptyRadar.new()
	radar.position = Vector2(pad + (inner_w - radar_sz) * 0.5, empty_mid_y - radar_sz - 12.0)
	radar.size = Vector2(radar_sz, radar_sz)
	radar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_empty_decor.add_child(radar)

	var empty_h := maxf(float(fs_name) * 1.6, u * 0.065)
	_empty_label = UiKit.make_label("前方没有怪物", fs_name, Color(MtPalette.TEXT.r, MtPalette.TEXT.g, MtPalette.TEXT.b, 0.72))
	_empty_label.position = Vector2(pad, empty_mid_y)
	_empty_label.size = Vector2(inner_w, empty_h)
	_empty_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_empty_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	panel.add_child(_empty_label)

	var empty_sub := UiKit.make_label("靠近怪物或左/右键点击地图怪物\n即可查看属性与胜负预判",
		maxi(9, fs_reward), Color(MtPalette.DIM.r, MtPalette.DIM.g, MtPalette.DIM.b, 0.76))
	empty_sub.position = Vector2(pad, empty_mid_y + empty_h + 6.0)
	empty_sub.size = Vector2(inner_w, maxf(float(fs_reward) * 3.4, u * 0.12))
	empty_sub.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	empty_sub.vertical_alignment = VERTICAL_ALIGNMENT_TOP
	empty_sub.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_empty_decor.add_child(empty_sub)

	# ---- 详情根节点（有怪物时显示）
	_detail_root = Control.new()
	_detail_root.position = Vector2.ZERO
	_detail_root.size = Vector2(w, h)
	_detail_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_detail_root.visible = false
	panel.add_child(_detail_root)

	# ---- 内容块流式排版（立绘 → 名字 → 3列属性卡 → 奖励胶囊 → 胜负徽章）
	var side: float = clampf(body_h * PORTRAIT_BODY_R, 8.0, inner_w * 0.72)

	var name_h: float = maxf(float(fs_name) * 1.6, u * 0.068)
	var stat_card_h: float = maxf(float(fs_tag + fs_value) * 1.55, u * 0.155)
	var reward_h: float = maxf(float(fs_reward) * 2.1, u * 0.072)
	var verdict_h: float = maxf(float(fs_verdict) * 3.0, u * 0.115)

	var gap_name: float = u * 0.022
	var gap_rows: float = u * 0.024
	var gap_small: float = u * 0.020

	var fixed_sum: float = side + gap_name + name_h + gap_rows \
		+ stat_card_h + gap_small + reward_h + gap_small + verdict_h
	var spare: float = body_h - fixed_sum
	var k: float = 1.0
	if spare < 0.0:
		k = maxf(0.30, body_h / fixed_sum)
		side *= k
		name_h *= k
		stat_card_h *= k
		reward_h *= k
		verdict_h *= k
		gap_name *= k
		gap_rows *= k
		gap_small *= k
		spare = 0.0
		fs_name = maxi(9, int(round(float(fs_name) * k)))
		fs_value = maxi(8, int(round(float(fs_value) * k)))
		fs_tag = maxi(7, int(round(float(fs_tag) * k)))
		fs_reward = maxi(7, int(round(float(fs_reward) * k)))
		fs_verdict = maxi(8, int(round(float(fs_verdict) * k)))
		_fs_tag = fs_tag
		_fs_value = fs_value

	if spare > 0.0:
		var extra := clampf(spare / 7.0, 0.0, u * 0.026)
		gap_name += extra
		gap_rows += extra
		gap_small += extra
	var used: float = side + gap_name + name_h + gap_rows \
		+ stat_card_h + gap_small + reward_h + gap_small + verdict_h
	var y: float = body_top + maxf(0.0, (body_h - used) * 0.5)

	# 立绘舞台框（深海凹槽，边框随胜负动态着色）
	var box_w: float = minf(side, inner_w)
	var box_x: float = pad + (inner_w - box_w) * 0.5
	_box = Panel.new()
	_box.position = Vector2(box_x, y)
	_box.size = Vector2(box_w, side)
	_box.add_theme_stylebox_override("panel",
		UiKit.well_style(MtPalette.PANEL_WELL, MtPalette.BORDER_SOFT, 12))
	_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_detail_root.add_child(_box)

	var stage_rim := UiKit.make_soft_divider(maxf(8.0, box_w - 24.0),
		Color(MtPalette.ACCENT.r, MtPalette.ACCENT.g, MtPalette.ACCENT.b, 0.35), true)
	stage_rim.position = Vector2(12.0, 2.0)
	_box.add_child(stage_rim)

	_portrait = TextureRect.new()
	_portrait.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_portrait.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_portrait.position = Vector2(8, 8)
	_portrait.size = Vector2(maxf(1.0, box_w - 16.0), maxf(1.0, side - 16.0))
	_portrait.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_box.add_child(_portrait)
	y += side + gap_name

	# 名字
	_name_label = UiKit.make_label("", maxi(fs_name + 2, fs_name), MtPalette.DANGER)
	_name_label.add_theme_color_override("font_outline_color", Color(0.01, 0.04, 0.06, 0.85))
	_name_label.add_theme_constant_override("outline_size", 3)
	_name_label.position = Vector2(pad, y)
	_name_label.size = Vector2(inner_w, name_h)
	_name_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_name_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_detail_root.add_child(_name_label)
	y += name_h + gap_rows

	# 三列紧凑属性卡（生命 / 攻击 / 防御）
	var card_gap := maxf(6.0, inner_w * 0.025)
	var card_w := (inner_w - card_gap * 2.0) / 3.0
	_hp_label = _add_stat_card(_detail_root, "生命", pad, y, card_w, stat_card_h, MtPalette.HP)
	_atk_label = _add_stat_card(_detail_root, "攻击", pad + card_w + card_gap, y, card_w, stat_card_h, MtPalette.ATK_COLOR)
	_def_label = _add_stat_card(_detail_root, "防御", pad + (card_w + card_gap) * 2.0, y, card_w, stat_card_h, MtPalette.DEF_COLOR)
	y += stat_card_h + gap_small

	# 击杀奖励胶囊
	var rew_bg := Panel.new()
	rew_bg.position = Vector2(pad, y)
	rew_bg.size = Vector2(inner_w, reward_h)
	rew_bg.add_theme_stylebox_override("panel",
		UiKit.well_style(Color(0.12, 0.11, 0.05, 0.45),
			Color(MtPalette.GOLD.r, MtPalette.GOLD.g, MtPalette.GOLD.b, 0.30), 8))
	rew_bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_detail_root.add_child(rew_bg)

	_reward_label = UiKit.make_label("", fs_reward + 1, MtPalette.GOLD)
	_reward_label.set_anchors_preset(Control.PRESET_FULL_RECT)
	_reward_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_reward_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	rew_bg.add_child(_reward_label)
	y += reward_h + gap_small

	# 结论状态徽章（能不能打赢）
	_verdict_bg = Panel.new()
	_verdict_bg.position = Vector2(pad, y)
	_verdict_bg.size = Vector2(inner_w, verdict_h)
	_verdict_bg.add_theme_stylebox_override("panel",
		UiKit.pill_style(Color(0.06, 0.22, 0.16, 0.65),
			Color(MtPalette.SAFE.r, MtPalette.SAFE.g, MtPalette.SAFE.b, 0.55), 10, 1))
	_verdict_bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_detail_root.add_child(_verdict_bg)

	_verdict_label = UiKit.make_label("", fs_verdict + 1, MtPalette.SAFE)
	_verdict_label.set_anchors_preset(Control.PRESET_FULL_RECT)
	_verdict_label.offset_left = 8.0
	_verdict_label.offset_right = -8.0
	_verdict_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_verdict_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_verdict_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_verdict_bg.add_child(_verdict_label)


func _add_stat_card(parent: Control, tag_text: String, x: float, y: float,
		card_w: float, card_h: float, color: Color) -> Label:
	var card := Panel.new()
	card.position = Vector2(x, y)
	card.size = Vector2(card_w, card_h)
	card.add_theme_stylebox_override("panel",
		UiKit.well_style(MtPalette.PANEL_ROW,
			Color(color.r, color.g, color.b, 0.28), 8))
	card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(card)

	var top_bar := ColorRect.new()
	top_bar.color = Color(color.r, color.g, color.b, 0.80)
	top_bar.position = Vector2(card_w * 0.22, 2.0)
	top_bar.size = Vector2(card_w * 0.56, 2.5)
	top_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	card.add_child(top_bar)

	var tag_h := card_h * 0.38
	var t := UiKit.make_label(tag_text, _fs_tag, MtPalette.DIM)
	t.position = Vector2(2.0, 5.0)
	t.size = Vector2(card_w - 4.0, tag_h)
	t.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	t.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	card.add_child(t)

	var v := UiKit.make_label("-", _fs_value + 1, color)
	v.position = Vector2(2.0, tag_h + 2.0)
	v.size = Vector2(card_w - 4.0, card_h - tag_h - 6.0)
	v.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	v.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	card.add_child(v)
	return v


# ================================================================ 对外接口

## 朝向模式：显示**主角正前方那一格**的怪物（mon 为契约 §6 的
## get_monster_info 返回；空字典 = 前方没怪）。由 main.gd 的
## `_refresh_monster_panel()` 在每次状态同步后调用。
##
## 查看模式下这里**直接返回**：右键看完某只怪之后，玩家顺手按一下方向键，
## 朝向一变大方向就变了 —— 若这里照常刷新，面板会立刻跳回「前方没有怪物」，
## 玩家看到的信息一闪而过。退出查看模式由 `clear_view()` 负责。
func show_monster(mon: Dictionary) -> void:
	if _view_lock:
		return
	_render(mon)


## 查看模式：右键点了某只怪，面板驻留显示**那一只**，不再跟着朝向变。
## cell 只用来记「我在看哪一格」，方便后续判断，不参与任何渲染。
func show_monster_view(mon: Dictionary, cell: Vector2i) -> void:
	_view_lock = true
	_view_cell = cell
	_view_id = int(mon.get("id", -1))
	if _title != null:
		_title.text = "查看怪物"
		_title.add_theme_color_override("font_color", MtPalette.ACCENT)
	if _title_bar != null:
		_title_bar.color = MtPalette.ACCENT
	_render(mon)


## 退出查看模式，回到「跟着朝向自动刷新」。
## main.gd 在**玩家真的动作了**（移动/攻击/交互）时调用 —— 不动就退出的话，
## 玩家右键看一眼信息、手抖碰了下方向键，刚看到的内容就没了。
func clear_view() -> void:
	if not _view_lock:
		return
	_view_lock = false
	_view_cell = Vector2i(-1, -1)
	_view_id = -1
	if _title != null:
		_title.text = "怪物信息"
		_title.add_theme_color_override("font_color", Color(MtPalette.TEXT.r, MtPalette.TEXT.g, MtPalette.TEXT.b, 0.88))
	if _title_bar != null:
		_title_bar.color = MtPalette.BORDER


func is_viewing() -> bool:
	return _view_lock


## 正在查看的那只怪的格子（未查看时是 Vector2i(-1,-1)）。
## main.gd 的 `_refresh_monster_panel()` 用它判断「面板上这只怪还在不在」。
func view_cell() -> Vector2i:
	return _view_cell


## 怪物移动事件给出的新落点：查看锁定从旧格跟到新格（目标不换）。
func follow_view_cell(cell: Vector2i) -> void:
	if _view_lock:
		_view_cell = cell


## 当前格上的怪是否仍属于正在查看的目标（按类型 id 校验；HP 可变，渲染时更新）。
func view_matches(mon: Dictionary) -> bool:
	if not _view_lock or mon.is_empty():
		return false
	return int(mon.get("id", -2)) == _view_id


func _render(mon: Dictionary) -> void:
	if mon.is_empty():
		_clear()
		return

	_detail_root.visible = true
	_empty_label.visible = false
	if _empty_decor != null:
		_empty_decor.visible = false

	var mon_name := String(mon.get("name", "不明生物"))
	var hp := int(mon.get("hp", 0))
	var atk := int(mon.get("atk", 0))
	var dfn := int(mon.get("def", 0))
	var gold := int(mon.get("gold", 0))
	var exp := int(mon.get("exp", 0))
	var can_beat := bool(mon.get("can_defeat", false))
	var dmg := int(mon.get("damage_taken", 0))
	var safe := bool(mon.get("safe", false))

	var tone: Color = MtPalette.SAFE if (can_beat and safe) \
		else (MtPalette.ATK_COLOR if can_beat else MtPalette.DANGER)
	_name_label.text = mon_name
	_name_label.add_theme_color_override("font_color",
		MtPalette.SAFE if can_beat else MtPalette.DANGER)
	if _box != null:
		var box_sb := UiKit.well_style(MtPalette.PANEL_WELL,
			Color(tone.r, tone.g, tone.b, 0.48), 12)
		box_sb.shadow_color = Color(0.0, 0.02, 0.04, 0.45)
		box_sb.shadow_size = 8
		_box.add_theme_stylebox_override("panel", box_sb)
	_hp_label.text = str(hp)
	_atk_label.text = str(atk)
	_def_label.text = str(dfn)
	_reward_label.text = "战利品  %d 金币 · %d 经验" % [gold, exp]

	var custom_verdict := String(mon.get("verdict_text", ""))
	if not custom_verdict.is_empty():
		_verdict_label.text = custom_verdict
		_verdict_label.add_theme_color_override("font_color", MtPalette.ACCENT if safe else MtPalette.ATK_COLOR)
	elif can_beat:
		if safe:
			_verdict_label.text = "可以无伤击杀"
			_verdict_label.add_theme_color_override("font_color", MtPalette.SAFE)
		else:
			# 用户明确不要“预期损血”这类数字：实时战斗有命中/闪避随机，
			# 写死一个“将损失”既可能与实战不一致，也不是决策必需信息。
			_verdict_label.text = "可以击败"
			_verdict_label.add_theme_color_override("font_color", MtPalette.ATK_COLOR)
	else:
		if dmg > 0:
			_verdict_label.text = "打不过"
		else:
			_verdict_label.text = "打不过\n攻击不足以破防"
		_verdict_label.add_theme_color_override("font_color", MtPalette.DANGER)

	if _verdict_bg != null:
		_verdict_bg.add_theme_stylebox_override("panel",
			UiKit.pill_style(Color(tone.r, tone.g, tone.b, 0.14),
				Color(tone.r, tone.g, tone.b, 0.52), 10, 1))

	# 立绘：契约 §9 的 sprite 名。棋盘用的 96px 贴图放大到面板会糊，
	# 所以取同名的高清版 <sprite>_big.png（SpriteLib 找不到会自己退回 <sprite>.png）。
	var sprite := String(mon.get("sprite", ""))
	var tex: Texture2D = null
	if not sprite.is_empty():
		tex = SpriteLib.tex(sprite + "_big")
	if tex != null:
		_portrait.texture = tex


## 清空（前方没怪 / 换层 / 重开）。
func _clear() -> void:
	_detail_root.visible = false
	_empty_label.visible = true
	if _empty_decor != null:
		_empty_decor.visible = true
	_portrait.texture = null
