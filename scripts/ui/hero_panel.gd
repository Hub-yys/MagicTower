extends Control

## HeroPanel —— 左栏上半「人物信息」（task-14 按参考图重做版式）。
##
## 版式（用户 m23786 明确选了「属性塞进左上人物信息里，和立绘并列」）：
##   ┌ 人物信息 ────────────────────────┐
##   │ ─────────────────────────────── │  ← 标题 + 分隔线，占顶部约 9%
##   │  ┌────────┐   鲸鱼娘      Lv.7 │
##   │  │        │   ▇▇▇▇▇▇▇▇▇▇▇▇▇  │  ← 血条
##   │  │ 立绘    │   生命    420 / 420│
##   │  │ (方形)  │   攻击            38│
##   │  │        │   防御            22│
##   │  │        │   金币           130│
##   │  └────────┘   钥匙  黄 1 蓝 0 红 0│
##   │             经验    12 / 30      │
##   │             ▇▇▇▇▇▇▇▇▇▇▇▇▇▇▇  │
##   └──────────────────────────────────┘
##
## 铁律：所有数值都来自 C++ 的 get_stats()，本文件不含任何规则判定。
##
## 布局：**全比例**，不写死任何像素。纵向位置取本控件高度的比例、横向取宽度比例、
## 字号按高度缩放。容器高度随参考图比例变化（三栏区的 43.6%）时内容不会溢出：
## 右栏是一套流式布局 —— 先按比例算出所需高度，超出 body 时整体按 k 等比收缩
## （字号跟着缩，保证「行高一定放得下字」这条不变式）。

const MtPalette = preload("res://scripts/core/mt_palette.gd")
const UiKit = preload("res://scripts/ui/ui_kit.gd")
const SpriteLib = preload("res://scripts/core/sprite_lib.gd")

## 内边距（占宽度）。
const PAD_R := 0.048
## 标题 / 分隔线（占本控件高度，合计约 9%）。
const Y_TITLE := 0.016
const Y_SEP := 0.082
## body 区（标题下方整块）的上下边界（占本控件高度）。
const BODY_TOP_R := 0.098
## 底部留白：取 max(8px, h*0.018)，保证「底部留 ≥8px」这条硬要求。
const BODY_BOTTOM_PAD_R := 0.018
## 立绘框边长 = min(inner_w * 0.44, body_h * 0.94)，竖向居中。
const PORTRAIT_W_R := 0.44
const PORTRAIT_H_R := 0.94
## 立绘与右栏之间的横向间距（占 inner_w）。
const COL_GAP_R := 0.045

## 字号（占本控件高度）。
const FS_TITLE := 0.030
const FS_NAME := 0.038
const FS_LV := 0.032
const FS_TAG := 0.028
const FS_VALUE := 0.034
const FS_EXP := 0.026

var _portrait: TextureRect = null
var _name_label: Label = null
var _lv_label: Label = null
var _rows: Dictionary = {}
var _bar_hp: ProgressBar = null
var _bar_exp: ProgressBar = null
var _exp_tag: Label = null
var _exp_label: Label = null

var _built_for := Vector2.ZERO


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	# ⚠️ 不能写 custom_minimum_size = size：那会把 .tscn 里的旧像素尺寸
	# 冻成「不可缩小的下限」，main.gd 按比例算出的尺寸会被顶回旧值。
	_build()


## 由 main.gd 的 _setup_layout() 调用。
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
	_rows.clear()
	_bar_hp = null
	_bar_exp = null
	_portrait = null
	_name_label = null
	_lv_label = null
	_exp_tag = null
	_exp_label = null
	_build()


func _build() -> void:
	if _built_for == Vector2.ZERO:
		_built_for = size
	var w := size.x
	var h := size.y
	if w < 8.0 or h < 8.0:
		return

	var pad: float = w * PAD_R
	var inner_w: float = w - pad * 2.0

	var panel := UiKit.make_glass_panel(Vector2(w, h), MtPalette.PANEL_GLASS,
		MtPalette.BORDER_SOFT, 12, h * Y_SEP, MtPalette.ACCENT, 12, true)
	panel.size = Vector2(w, h)
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(panel)

	# ---------- 字号（按本控件高度取比例，最小可读值兜底）
	var fs_title: int = maxi(9, int(round(h * FS_TITLE)))
	var fs_name: int = maxi(10, int(round(h * FS_NAME)))
	var fs_lv: int = maxi(9, int(round(h * FS_LV)))
	var fs_tag: int = maxi(8, int(round(h * FS_TAG)))
	var fs_value: int = maxi(9, int(round(h * FS_VALUE)))
	var fs_exp: int = maxi(8, int(round(h * FS_EXP)))

	# ---------- 标题 + 竖条海光饰标 + 渐变分隔线（顶部约 9%）
	var accent_bar := ColorRect.new()
	accent_bar.color = MtPalette.ACCENT
	accent_bar.position = Vector2(pad, h * Y_TITLE + h * 0.009)
	accent_bar.size = Vector2(maxf(3.0, w * 0.007), h * 0.032)
	accent_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_child(accent_bar)

	var title := UiKit.make_label("人物信息", fs_title, Color(MtPalette.TEXT.r, MtPalette.TEXT.g, MtPalette.TEXT.b, 0.88))
	title.position = Vector2(pad + accent_bar.size.x + 8.0, h * Y_TITLE)
	title.size = Vector2(inner_w - 14.0, h * 0.05)
	title.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	panel.add_child(title)

	var sep := UiKit.make_soft_divider(inner_w,
		Color(MtPalette.ACCENT.r, MtPalette.ACCENT.g, MtPalette.ACCENT.b, 0.42), false)
	sep.position = Vector2(pad, h * Y_SEP)
	panel.add_child(sep)

	# ---------- body 区域
	var body_top: float = h * BODY_TOP_R
	var body_bottom: float = h - maxf(8.0, h * BODY_BOTTOM_PAD_R)
	var body_h: float = maxf(16.0, body_bottom - body_top)

	# ---------- 左：方形立绘框（深海凹槽 + 柔和内框 + 竖向居中）
	var side: float = minf(inner_w * PORTRAIT_W_R, body_h * PORTRAIT_H_R)
	var pbox_y: float = body_top + (body_h - side) * 0.5
	var box := Panel.new()
	box.position = Vector2(pad, pbox_y)
	box.size = Vector2(side, side)
	var box_sb := UiKit.well_style(MtPalette.PANEL_WELL,
		Color(MtPalette.ACCENT.r, MtPalette.ACCENT.g, MtPalette.ACCENT.b, 0.36), 10)
	box_sb.shadow_color = Color(0.0, 0.02, 0.04, 0.45)
	box_sb.shadow_size = 8
	box.add_theme_stylebox_override("panel", box_sb)
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_child(box)

	# 柔和中心微晕（避免硬边横切线）
	var halo := UiKit.make_soft_divider(maxf(8.0, side - 24.0),
		Color(MtPalette.ACCENT.r, MtPalette.ACCENT.g, MtPalette.ACCENT.b, 0.35), true)
	halo.position = Vector2(12.0, 2.0)
	box.add_child(halo)

	_portrait = TextureRect.new()
	_portrait.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_portrait.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_portrait.position = Vector2(6, 6)
	_portrait.size = Vector2(maxf(1.0, side - 12.0), maxf(1.0, side - 12.0))
	_portrait.mouse_filter = Control.MOUSE_FILTER_IGNORE
	# 优先用专门画的立绘（assets/sprites/portrait.png，512×512 透明底）；
	# 没有就退回地图上的主角精灵，保证任何时候都不是空白框。
	var tex: Texture2D = SpriteLib.tex("portrait")
	if tex == null:
		tex = SpriteLib.tex("player_down")
	if tex != null:
		_portrait.texture = tex
	box.add_child(_portrait)

	# ---------- 右：属性列（流式布局，见文件头注释）
	var gap_x: float = maxf(8.0, inner_w * COL_GAP_R)
	var right_x: float = pad + side + gap_x
	var right_w: float = maxf(40.0, inner_w - side - gap_x)

	# 各项的「名义高度」（占 body 高度 / 控件高度）
	var name_h: float = maxf(float(fs_name) * 1.50, body_h * 0.105)
	var hp_bar_h: float = maxf(4.0, h * 0.019)
	var row_h: float = maxf(float(fs_value) * 1.45, body_h * 0.098)
	var exp_tag_h: float = maxf(float(fs_exp) * 1.45, body_h * 0.088)
	var exp_bar_h: float = maxf(6.0, h * 0.020)

	# 9 个块（名字/血条/5 行/经验行/经验条）之间共 8 个间隙。
	# 先按固定高度算剩余空间，再把它均摊进间隙（上限 body_h*0.035），
	# 这样正常尺寸下右栏刚好铺满 body，不会一大块空白也不会溢出。
	# 6 行：生命 / 攻击 / 防御 / 金币 / 钥匙 / 战斗（第一百七十二改新增「战斗」行）
	var fixed_sum: float = name_h + hp_bar_h + row_h * 6.0 + exp_tag_h + exp_bar_h
	var gap: float = clampf((body_h - fixed_sum) / 8.0, 3.0, maxf(3.0, body_h * 0.035))
	var needed: float = fixed_sum + gap * 8.0
	var k: float = 1.0
	if needed > body_h:
		k = body_h / needed

	# k < 1 说明容器太矮 —— 字号跟着一起缩，保证行高仍然放得下字。
	var fsn: int = maxi(8, int(round(float(fs_name) * k)))
	var fsl: int = maxi(8, int(round(float(fs_lv) * k)))
	var fst: int = maxi(7, int(round(float(fs_tag) * k)))
	var fsv: int = maxi(8, int(round(float(fs_value) * k)))
	var fse: int = maxi(7, int(round(float(fs_exp) * k)))

	var y: float = body_top + maxf(0.0, (body_h - needed * k) * 0.5)

	# ---- 名字 + 等级胶囊徽章
	var lv_w: float = clampf(right_w * 0.34, 44.0, 96.0)
	_name_label = UiKit.make_label("鲸鱼娘", fsn, MtPalette.ACCENT)
	_name_label.add_theme_color_override("font_outline_color", Color(0.01, 0.04, 0.06, 0.80))
	_name_label.add_theme_constant_override("outline_size", 3)
	_name_label.position = Vector2(right_x, y)
	_name_label.size = Vector2(maxf(1.0, right_w - lv_w - 4.0), name_h * k)
	_name_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	panel.add_child(_name_label)

	var lv_pill_h := maxf(16.0, name_h * k * 0.78)
	var lv_pill := Panel.new()
	lv_pill.position = Vector2(right_x + right_w - lv_w, y + (name_h * k - lv_pill_h) * 0.5)
	lv_pill.size = Vector2(lv_w, lv_pill_h)
	lv_pill.add_theme_stylebox_override("panel",
		UiKit.pill_style(Color(0.08, 0.24, 0.16, 0.78),
			Color(MtPalette.EXP_COLOR.r, MtPalette.EXP_COLOR.g, MtPalette.EXP_COLOR.b, 0.55),
			int(round(lv_pill_h * 0.5)), 1))
	lv_pill.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_child(lv_pill)

	_lv_label = UiKit.make_label("Lv.1", fsl, MtPalette.EXP_COLOR)
	_lv_label.set_anchors_preset(Control.PRESET_FULL_RECT)
	_lv_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_lv_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	lv_pill.add_child(_lv_label)
	y += (name_h + gap) * k

	# ---- 血条（数值写在它下方的「生命」行里，避免和条重叠）
	_bar_hp = UiKit.make_bar(Vector2(right_w, hp_bar_h * k), MtPalette.HP)
	_bar_hp.position = Vector2(right_x, y)
	_bar_hp.max_value = 1.0
	_bar_hp.value = 1.0
	panel.add_child(_bar_hp)
	y += (hp_bar_h + gap) * k

	# ---- 属性五行
	var r_h: float = row_h * k
	_rows["hp"] = _add_row(panel, "生命", y, r_h, right_w, right_x, fst, fsv, MtPalette.HP)
	y += (row_h + gap) * k
	_rows["atk"] = _add_row(panel, "攻击", y, r_h, right_w, right_x, fst, fsv, MtPalette.ATK_COLOR)
	y += (row_h + gap) * k
	_rows["def"] = _add_row(panel, "防御", y, r_h, right_w, right_x, fst, fsv, MtPalette.DEF_COLOR)
	y += (row_h + gap) * k
	_rows["gold"] = _add_row(panel, "金币", y, r_h, right_w, right_x, fst, fsv, MtPalette.GOLD)
	y += (row_h + gap) * k

	# ---- 钥匙行：文案是「黄 N   蓝 N   红 N」三段，比其它行宽得多。
	# 右栏被立绘挤窄后固定字号会溢出，所以按可用宽度实测把字号压到刚好放得下。
	var key_fs: int = fsv
	var key_val_w: float = right_w * 0.70
	while key_fs > 7 and ThemeDB.fallback_font.get_string_size(
			"黄 99   蓝 99   红 99", HORIZONTAL_ALIGNMENT_LEFT, -1.0, key_fs).x > key_val_w:
		key_fs -= 1
	_rows["key"] = _add_row(panel, "钥匙", y, r_h, right_w, right_x, fst, key_fs, MtPalette.TEXT)
	y += (row_h + gap) * k

	# ---- 实时战斗三属性（第一百七十二改）----
	# 三项压在一行里，格式「速 1.0   准 100   闪 0」。
	# 和钥匙行同样的处理：右栏窄，按实测宽度压字号，避免溢出。
	var fight_fs: int = fsv
	var fight_w: float = right_w * 0.70
	while fight_fs > 7 and ThemeDB.fallback_font.get_string_size(
			"速 1.0   准 999   闪 999", HORIZONTAL_ALIGNMENT_LEFT, -1.0, fight_fs).x > fight_w:
		fight_fs -= 1
	_rows["fight"] = _add_row(panel, "战斗", y, r_h, right_w, right_x, fst, fight_fs, MtPalette.ACCENT)
	y += (row_h + gap) * k

	# ---- 经验行 + 经验条
	var exp_tag_w: float = right_w * 0.34
	_exp_tag = UiKit.make_label("经验", fse, MtPalette.DIM)
	_exp_tag.position = Vector2(right_x, y)
	_exp_tag.size = Vector2(exp_tag_w, exp_tag_h * k)
	_exp_tag.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	panel.add_child(_exp_tag)

	_exp_label = UiKit.make_label("0/20", fse, MtPalette.DIM)
	_exp_label.position = Vector2(right_x + exp_tag_w, y)
	_exp_label.size = Vector2(maxf(1.0, right_w - exp_tag_w), exp_tag_h * k)
	_exp_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_exp_label.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	panel.add_child(_exp_label)
	y += (exp_tag_h + gap) * k

	_bar_exp = UiKit.make_bar(Vector2(right_w, exp_bar_h * k), MtPalette.EXP_COLOR)
	_bar_exp.position = Vector2(right_x, y)
	_bar_exp.max_value = 1.0
	_bar_exp.value = 0.0
	panel.add_child(_bar_exp)


## 一行「柔底胶囊 + 语义色条 + 标签 + 数值」，返回数值 Label。
func _add_row(parent: Control, tag_text: String, y: float, row_h: float,
		inner_w: float, pad: float, fs_tag: int, fs_value: int, color: Color) -> Label:
	var row_bg := Panel.new()
	row_bg.position = Vector2(pad, y)
	row_bg.size = Vector2(inner_w, row_h)
	row_bg.add_theme_stylebox_override("panel",
		UiKit.well_style(MtPalette.PANEL_ROW,
			Color(MtPalette.BORDER.r, MtPalette.BORDER.g, MtPalette.BORDER.b, 0.22), 6))
	row_bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(row_bg)

	var bar_h := maxf(8.0, row_h * 0.52)
	var dot := ColorRect.new()
	dot.color = Color(color.r, color.g, color.b, 0.85)
	dot.position = Vector2(6.0, (row_h - bar_h) * 0.5)
	dot.size = Vector2(3.0, bar_h)
	dot.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row_bg.add_child(dot)

	var text_left := 15.0
	var text_right := 8.0
	var avail_w := maxf(16.0, inner_w - text_left - text_right)
	var tag_w: float = avail_w * 0.28
	var t := UiKit.make_label(tag_text, fs_tag, MtPalette.DIM)
	t.position = Vector2(text_left, 0.0)
	t.size = Vector2(tag_w, row_h)
	t.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	row_bg.add_child(t)

	var v := UiKit.make_label("-", fs_value, color)
	v.position = Vector2(text_left + tag_w, 0.0)
	v.size = Vector2(avail_w - tag_w, row_h)
	v.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	v.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	row_bg.add_child(v)
	return v


# ================================================================ 对外接口

## 千分位分组（金币等需要精确保留的数）。
func _group_int(n: int) -> String:
	var s := str(absi(n))
	var out := s
	var i := s.length() - 3
	while i > 0:
		out = out.substr(0, i) + "," + out.substr(i)
		i -= 3
	return ("-" if n < 0 else "") + out


## 面板紧凑数字：1 万以下用千分位；1 万以上缩成「x.xx万」/「x.xx亿」，
## 避免后期 HP/攻防变成一长串难读的数字。浮点只用于显示，不参与任何规则。
func _compact_int(n: int) -> String:
	var a := absi(n)
	var sign_txt := "-" if n < 0 else ""
	if a >= 100000000:
		var yi := float(a) / 100000000.0
		var sy := "%.2f" % yi
		while sy.ends_with("0"):
			sy = sy.substr(0, sy.length() - 1)
		if sy.ends_with("."):
			sy = sy.substr(0, sy.length() - 1)
		return sign_txt + sy + "亿"
	if a >= 10000:
		var wan := float(a) / 10000.0
		var sw := "%.2f" % wan
		while sw.ends_with("0"):
			sw = sw.substr(0, sw.length() - 1)
		if sw.ends_with("."):
			sw = sw.substr(0, sw.length() - 1)
		return sign_txt + sw + "万"
	return _group_int(n)


## 供测试与 HUD 共用的生命文本（避免测试另写一份格式）。
func hp_text(hp: int, max_hp: int) -> String:
	return "%s / %s" % [_compact_int(hp), _compact_int(max_hp)]


## 用契约 §4 的 stats 字典刷新。
func update_stats(st: Dictionary) -> void:
	if _rows.is_empty():
		return

	var hp := int(st.get("hp", 0))
	var max_hp := maxi(1, int(st.get("max_hp", 1)))
	if _rows.has("hp"):
		(_rows["hp"] as Label).text = hp_text(hp, max_hp)
		(_rows["hp"] as Label).add_theme_color_override("font_color",
			MtPalette.hp_color(float(hp) / float(max_hp)))
	if _bar_hp != null:
		_bar_hp.value = clampf(float(hp) / float(max_hp), 0.0, 1.0)
		# 条的颜色要跟着血量走（满血绿 / 中等橙 / 濒死红），与状态条保持一致。
		var sb: StyleBoxFlat = _bar_hp.get_theme_stylebox("fill")
		if sb != null:
			sb.bg_color = MtPalette.hp_color(float(hp) / float(max_hp))

	if _rows.has("atk"):
		(_rows["atk"] as Label).text = _compact_int(int(st.get("atk", 0)))
	if _rows.has("def"):
		(_rows["def"] as Label).text = _compact_int(int(st.get("def", 0)))
	if _rows.has("gold"):
		(_rows["gold"] as Label).text = _group_int(int(st.get("gold", 0)))
	if _rows.has("key"):
		(_rows["key"] as Label).text = "黄 %d   蓝 %d   红 %d" % [
			int(st.get("key_yellow", 0)),
			int(st.get("key_blue", 0)),
			int(st.get("key_red", 0))]
	if _rows.has("fight"):
		(_rows["fight"] as Label).text = "速 %.1f   准 %d   闪 %d" % [
			float(st.get("speed", 1.0)),
			int(st.get("accuracy", 100)),
			int(st.get("evasion", 0))]

	var lv := int(st.get("level", 1))
	if _lv_label != null:
		_lv_label.text = "Lv.%d" % lv

	var exp := int(st.get("exp", 0))
	var exp_next := maxi(1, int(st.get("exp_next", 1)))
	if _bar_exp != null:
		_bar_exp.value = clampf(float(exp) / float(exp_next), 0.0, 1.0)
	if _exp_label != null:
		_exp_label.text = "%d / %d" % [exp, exp_next]


## 某个数值闪一下（升级 / 受伤时表示"这里变了"）。
## 这是从旧的 TopHud 迁移过来的接口，main.gd 的演出代码在调它。
func flash_stat(which: String, color: Color = MtPalette.ACCENT) -> void:
	var target: Label = null
	match which:
		"hp":
			target = _rows.get("hp")
		"atk":
			target = _rows.get("atk")
		"def":
			target = _rows.get("def")
		"gold":
			target = _rows.get("gold")
		"keys", "key":
			target = _rows.get("key")
		"level":
			target = _lv_label
		"exp":
			target = _exp_label
		_:
			target = null
	if target == null:
		return
	var original: Color = target.get_theme_color("font_color")
	target.add_theme_color_override("font_color", color)
	var tw := create_tween()
	tw.tween_property(target, "modulate", Color(1.7, 1.7, 1.7, 1.0), 0.08)
	tw.tween_property(target, "modulate", Color.WHITE, 0.26)
	tw.tween_callback(func() -> void:
		if is_instance_valid(target):
			target.add_theme_color_override("font_color", original))


## 换层时让楼层数字闪一下（楼层面板不在本控件里，这里只闪等级/名字区域）。
func flash_floor() -> void:
	if _name_label == null:
		return
	var tw := create_tween()
	tw.tween_property(_name_label, "modulate", Color(1.6, 1.9, 1.9, 1.0), 0.10)
	tw.tween_property(_name_label, "modulate", Color.WHITE, 0.28)
