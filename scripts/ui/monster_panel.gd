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
var _name_label: Label
var _hp_label: Label
var _atk_label: Label
var _def_label: Label
var _reward_label: Label
var _verdict_label: Label
var _empty_label: Label
var _detail_root: Control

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
	_name_label = null
	_hp_label = null
	_atk_label = null
	_def_label = null
	_reward_label = null
	_verdict_label = null
	_empty_label = null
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

	var panel := UiKit.make_panel(Vector2(w, h), MtPalette.PANEL, MtPalette.BORDER, 12)
	panel.size = Vector2(w, h)
	add_child(panel)

	var y_title: float = maxf(4.0, u * Y_TITLE_R)
	_title = UiKit.make_label("怪物信息", fs_title, MtPalette.DIM)
	_title.position = Vector2(pad, y_title)
	_title.size = Vector2(inner_w, maxf(float(fs_title) * 1.5, u * 0.05))
	panel.add_child(_title)

	var y_sep: float = maxf(y_title + float(fs_title) * 1.5, u * Y_SEP_R)
	var sep := UiKit.make_separator(inner_w)
	sep.position = Vector2(pad, y_sep)
	sep.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_child(sep)

	# ---- 「前方没有怪物」占位（没有怪时显示，位置在分隔线下方居中偏上）
	var empty_top: float = maxf(y_sep + u * 0.02, u * Y_EMPTY_R)
	_empty_label = UiKit.make_label("前方没有怪物", fs_tag, MtPalette.DIM)
	_empty_label.position = Vector2(pad, empty_top)
	_empty_label.size = Vector2(inner_w, maxf(float(fs_tag) * 1.8, u * 0.06))
	_empty_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_empty_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	panel.add_child(_empty_label)

	# ---- 详情根节点（有怪物时显示）
	_detail_root = Control.new()
	_detail_root.position = Vector2.ZERO
	_detail_root.size = Vector2(w, h)
	_detail_root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_detail_root.visible = false
	panel.add_child(_detail_root)

	# ---- 内容块流式排版
	var body_top: float = maxf(y_sep + u * 0.012, u * BOX_TOP_R)
	var body_bottom: float = h - maxf(6.0, pad * 0.6)
	var body_h: float = maxf(24.0, body_bottom - body_top)

	# 立绘框边长：按 body 高度的 0.42，且不超过可用宽度
	var side: float = clampf(body_h * PORTRAIT_BODY_R, 8.0, inner_w)

	var name_h: float = maxf(float(fs_name) * 1.5, u * NAME_H_R)
	var row_h: float = maxf(float(fs_value) * 1.40, u * ROW_H_R)
	var row_step: float = maxf(row_h + 2.0, u * ROW_STEP_R)
	_row_h = row_h
	var reward_h: float = maxf(float(fs_reward) * 1.7, u * REWARD_H_R)
	var verdict_h: float = maxf(float(fs_verdict) * 3.2, u * VERDICT_H_R)

	var gap_name: float = u * GAP_NAME_R
	var gap_rows: float = u * GAP_ROWS_R
	var gap_small: float = u * GAP_ROWS_R

	# 立绘 → 名字 → 三行数值 → 奖励 → 结论
	var fixed_sum: float = side + gap_name + name_h + gap_rows \
		+ row_step * 2.0 + row_h + gap_small + reward_h + gap_small + verdict_h
	var spare: float = body_h - fixed_sum
	var k: float = 1.0
	if spare < 0.0:
		# 太矮：整体等比收缩（字号跟着缩，保证行高仍放得下字）
		k = maxf(0.30, body_h / fixed_sum)
		side *= k
		name_h *= k
		row_h *= k
		row_step *= k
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
		_row_h = row_h

	# 富余空间：一半并进间隙（上限 u*0.03/个），剩下的上下居中
	var extra: float = 0.0
	if spare > 0.0:
		extra = clampf(spare / 8.0, 0.0, u * 0.030)
		gap_name += extra
		gap_rows += extra
		gap_small += extra
		gap_small += extra
	var used: float = side + gap_name + name_h + gap_rows \
		+ row_step * 2.0 + row_h + gap_small + reward_h + gap_small + verdict_h
	var y: float = body_top + maxf(0.0, (body_h - used) * 0.5)

	# 立绘框
	var box_w: float = minf(side, inner_w)
	var box_x: float = pad + (inner_w - box_w) * 0.5
	_box = Panel.new()
	_box.position = Vector2(box_x, y)
	_box.size = Vector2(box_w, side)
	_box.add_theme_stylebox_override("panel",
		UiKit.panel_style(Color(0.10, 0.05, 0.10, 0.75), MtPalette.BORDER, 1, 8))
	_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_detail_root.add_child(_box)

	_portrait = TextureRect.new()
	_portrait.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_portrait.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_portrait.position = Vector2(4, 4)
	_portrait.size = Vector2(maxf(1.0, box_w - 8.0), maxf(1.0, side - 8.0))
	_portrait.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_box.add_child(_portrait)
	y += side + gap_name

	# 名字
	_name_label = UiKit.make_label("", fs_name, MtPalette.DANGER)
	_name_label.position = Vector2(pad, y)
	_name_label.size = Vector2(inner_w, name_h)
	_name_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_name_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_detail_root.add_child(_name_label)
	y += name_h + gap_rows

	# 三条数值
	_hp_label = _add_row(_detail_root, "生命", y, MtPalette.HP)
	_atk_label = _add_row(_detail_root, "攻击", y + row_step, MtPalette.ATK_COLOR)
	_def_label = _add_row(_detail_root, "防御", y + row_step * 2.0, MtPalette.DEF_COLOR)
	y += row_step * 2.0 + row_h + gap_small

	# 奖励
	_reward_label = UiKit.make_label("", fs_reward, MtPalette.GOLD)
	_reward_label.position = Vector2(pad, y)
	_reward_label.size = Vector2(inner_w, reward_h)
	_reward_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_reward_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_detail_root.add_child(_reward_label)
	y += reward_h + gap_small

	# 结论（能不能打赢）—— 两行 autowrap，故高度按 3.2 倍行高给足
	_verdict_label = UiKit.make_label("", fs_verdict, MtPalette.SAFE)
	_verdict_label.position = Vector2(pad, y)
	_verdict_label.size = Vector2(inner_w, verdict_h)
	_verdict_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_verdict_label.vertical_alignment = VERTICAL_ALIGNMENT_TOP
	_verdict_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_detail_root.add_child(_verdict_label)


func _add_row(parent: Control, tag_text: String, y: float, color: Color) -> Label:
	var tag_w: float = minf(_u * 0.123, size.x * 0.30)
	var t := UiKit.make_label(tag_text, _fs_tag, MtPalette.DIM)
	t.position = Vector2(_pad, y)
	t.size = Vector2(tag_w, _row_h)
	t.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	parent.add_child(t)

	var v := UiKit.make_label("-", _fs_value, color)
	v.position = Vector2(_pad + tag_w, y)
	v.size = Vector2(maxf(1.0, size.x - _pad * 2.0 - tag_w), _row_h)
	v.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	v.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	parent.add_child(v)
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
		_title.add_theme_color_override("font_color", MtPalette.DIM)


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

	var mon_name := String(mon.get("name", "不明生物"))
	var hp := int(mon.get("hp", 0))
	var atk := int(mon.get("atk", 0))
	var dfn := int(mon.get("def", 0))
	var gold := int(mon.get("gold", 0))
	var exp := int(mon.get("exp", 0))
	var can_beat := bool(mon.get("can_defeat", false))
	var dmg := int(mon.get("damage_taken", 0))
	var safe := bool(mon.get("safe", false))

	_name_label.text = mon_name
	_name_label.add_theme_color_override("font_color",
		MtPalette.SAFE if can_beat else MtPalette.DANGER)
	_hp_label.text = str(hp)
	_atk_label.text = str(atk)
	_def_label.text = str(dfn)
	_reward_label.text = "%d 金币   %d 经验" % [gold, exp]

	if can_beat:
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
	_portrait.texture = null
