# -*- coding: utf-8 -*-
"""第三十改 · 需求 2（界面侧）：把 `recipe` 画成一行图标等式。

## 目标样子

    红药水 → 【绿】
    [红药水×2]  =  [红药水·绿]

    深海大剑 → 【绿】
    [深海大剑] + [淬潮石]  =  [深海大剑·绿]

图标一律用 `SpriteLib.tex(sprite)`（和袋子里的图标同一套图），
品级用**外框颜色**表达（`grade_color`）—— 不改贴图本身，
沿用第六十一轮那条「贴图是玩家认东西的唯一凭据，别染色」。

## 怎么放进现有浮层

`_craft_box` 是个 `Panel`，里面现有 `_craft_title`（一行）+ `_craft_body`（多行文字）。
新增一个**图标行** `_craft_icons`（自定义 Control，自己 `_draw()`），
放在标题与正文之间，高度 44*s。正文下移。

⚠️ 浮层高度 `craft_h` 从 96 加到 138 —— 多了图标行之后 96 会挤掉正文最后一行。
`verify_book_ui.gd` 里有断言检查浮层不压住格盘，改高度前先确认那个上界。

## 绘制细节

- 每件图标 32×32*s，彼此间距 8*s，等号/加号画在中间
- 数量 > 1 时右下角画 `×N`
- 品级框：`grade > 1` 才画（白色不画框，和书页上保持一致）
- 缺图（`tex` 为 null）时退回 `FALLBACK_COLORS` 色块

全部读 `recipe` 的数据，**不自己判断"能不能合"** —— `symbol` 也是后端给
（`"="` 能做 / `"…"` 材料不够）。
"""
import io

P = "scripts/ui/book_panel.gd"
s = io.open(P, encoding="utf-8").read()

# ---------------------------------------------------------------- 成员
old = u"""var _craft_src := ""          ## "page" / "bag" / ""（空 = 没在显示）
var _craft_index := -1        ## `_placements` / `_stash` 的下标（不是后端下标）"""
new = u"""var _craft_src := ""          ## "page" / "bag" / ""（空 = 没在显示）
var _craft_index := -1        ## `_placements` / `_stash` 的下标（不是后端下标）
## 图标配方行（第二十九/三十改）：`Z = X + Y`，道具用图标表示。
## 内容**全部**来自 C++ `get_craft_info()` 的 `recipe` 字段，
## 本面板只负责把 (sprite, grade, count) 画成图标。
var _craft_icons: Control = null
var _craft_recipe: Dictionary = {}"""
assert old in s, "MEMBER"
s = s.replace(old, new, 1)

# ---------------------------------------------------------------- 构建
old_h = u"""	var craft_h: float = 96.0 * _s"""
new_h = u"""	# ★ 第二十九改：多了一行图标配方（44*s），浮层高度 96 → 140。
	#   96 的时候正文最后一行会被挤出浮层下沿。
	var craft_h: float = 140.0 * _s"""
assert old_h in s, "CRAFT_H"
s = s.replace(old_h, new_h, 1)

old_build = u"""	_craft_body = UiKit.make_label("", UiKit.fs(11, _s), MtPalette.TEXT)"""
new_build = u"""	# 图标配方行：`Z = X + Y`。自己 `_draw()`，内容由 `_craft_recipe` 驱动。
	var icons_c := RecipeView.new()
	icons_c.host = self
	icons_c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	icons_c.position = Vector2(8.0 * _s, 24.0 * _s)
	icons_c.size = Vector2(craft_in_w, 44.0 * _s)
	_craft_icons = icons_c
	_craft_box.add_child(icons_c)

	_craft_body = UiKit.make_label("", UiKit.fs(11, _s), MtPalette.TEXT)"""
assert old_build in s, "BUILD"
s = s.replace(old_build, new_build, 1)

# 正文下移
old_pos = u"""	_craft_body.position = Vector2(8.0 * _s, 26.0 * _s)
	_craft_body.size = Vector2(craft_in_w, craft_h - 32.0 * _s)"""
new_pos = u"""	_craft_body.position = Vector2(8.0 * _s, 72.0 * _s)
	_craft_body.size = Vector2(craft_in_w, craft_h - 78.0 * _s)"""
assert old_pos in s, "BODY_POS"
s = s.replace(old_pos, new_pos, 1)

# ---------------------------------------------------------------- 赋值
old_set = u"""	_craft_box.visible = true"""
new_set = u"""	# ★ 图标配方：原样交给 RecipeView，界面不做任何判断。
	_craft_recipe = info.get("recipe", {}) if info.get("recipe") is Dictionary else {}
	if _craft_icons != null:
		_craft_icons.set("recipe", _craft_recipe)
		_craft_icons.queue_redraw()
	_craft_box.visible = true"""
assert old_set in s, "SET"
s = s.replace(old_set, new_set, 1)

# 收起时清空
old_hide = u"""	if _craft_box != null:
		_craft_box.visible = false"""
new_hide = u"""	if _craft_box != null:
		_craft_box.visible = false
	_craft_recipe = {}"""
assert old_hide in s, "HIDE"
s = s.replace(old_hide, new_hide, 1)

# ---------------------------------------------------------------- RecipeView 类
# 追加到文件末尾（和 BagView / GhostShapeView 同样的内部类写法）
old_tail = u"""class PageView extends Control:"""
new_class = u"""## 图标配方行：`[X ×2]  =  [Z]` 或 `[剑] + [材料]  =  [绿剑]`。
##
## 数据全部来自 C++ 的 `recipe`：
##   inputs: Array[ {item_id, name, sprite, grade, grade_color, grade_name, count} ]
##   output: 同上一条
##   symbol: "=" 能做 / "…" 材料不够
##
## 本类**不判断**任何事 —— 连"能不能做"都只是读 `symbol`。
## 缺 `recipe` 时整行不画（`_craft_body` 的文字说明还在，不会变成空白浮层）。
class RecipeView:
	extends Control
	var host: Control = null
	var recipe: Dictionary = {}

	const ICON := 34.0
	const GAP := 7.0
	const OPS := 16.0

	func _draw() -> void:
		if recipe.is_empty():
			return
		var ins: Array = recipe.get("inputs", []) if recipe.get("inputs") is Array else []
		var out: Dictionary = recipe.get("output", {}) if recipe.get("output") is Dictionary else {}
		if ins.is_empty() or out.is_empty():
			return
		var f: Font = get_theme_default_font()
		var sc: float = host._s if host != null else 1.0
		var ic: float = ICON * sc
		var gap: float = GAP * sc
		var ops: float = OPS * sc
		var y: float = (size.y - ic) * 0.5
		var x: float = 2.0 * sc
		var first := true
		for it in ins:
			if not first:
				_draw_op(f, x, y, ic, ops, "+", sc)
				x += ops + gap
			first = false
			_draw_icon(it, x, y, ic, sc, f)
			x += ic + gap
		# 等号 / 省略号
		x += gap * 0.5
		_draw_op(f, x, y, ic, ops, String(recipe.get("symbol", "=")), sc)
		x += ops + gap + gap * 0.5
		_draw_icon(out, x, y, ic, sc, f)

	func _draw_op(f: Font, x: float, y: float, ic: float, ops: float, txt: String, sc: float) -> void:
		var fsz: int = int(15.0 * sc)
		var w: float = f.get_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fsz).x
		draw_string(f, Vector2(x + (ops - w) * 0.5, y + ic * 0.5 + float(fsz) * 0.36),
			txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fsz, Color(0.62, 0.86, 0.90, 0.95))

	func _draw_icon(it: Dictionary, x: float, y: float, ic: float, sc: float, f: Font) -> void:
		var r := Rect2(x, y, ic, ic)
		var sprite := String(it.get("sprite", ""))
		var tex: Texture2D = SpriteLib.tex(sprite)
		# 底：半透明深色格子，让图标在任何页色上都立得住
		draw_rect(r, Color(0.03, 0.09, 0.12, 0.85), true)
		if tex != null:
			draw_texture_rect(tex, r.grow(-2.0 * sc), false)
		else:
			var c: Color = FALLBACK_COLORS.get(int(it.get("item_id", 0)), Color(0.4, 0.5, 0.6))
			draw_rect(r.grow(-2.0 * sc), Color(c.r, c.g, c.b, 0.75), true)
		# 品级框：白色（grade<=1）不画，和书页上一致
		var grade := int(it.get("grade", 0))
		if grade > 1:
			var gc := Color.html(String(it.get("grade_color", ""))) \\
				if not String(it.get("grade_color", "")).is_empty() else MtPalette.ACCENT
			draw_rect(r, gc, false, 2.0 * sc)
		else:
			draw_rect(r, Color(0.20, 0.38, 0.44, 0.9), false, 1.0 * sc)
		# 数量：>1 才画
		var cnt := int(it.get("count", 1))
		if cnt > 1:
			var t := "×%d" % cnt
			var fsz: int = int(11.0 * sc)
			var tw: float = f.get_string_size(t, HORIZONTAL_ALIGNMENT_LEFT, -1, fsz).x
			draw_rect(Rect2(r.position.x + ic - tw - 3.0 * sc,
				r.position.y + ic - float(fsz) - 2.0 * sc, tw + 3.0 * sc, float(fsz) + 2.0 * sc),
				Color(0.03, 0.09, 0.12, 0.92), true)
			draw_string(f, Vector2(r.position.x + ic - tw - 1.5 * sc,
				r.position.y + ic - 3.0 * sc), t, HORIZONTAL_ALIGNMENT_LEFT, -1, fsz,
				Color(1.0, 0.92, 0.62, 0.98))


class PageView extends Control:"""
# 只替换**文件里第一次出现**的 `func _draw() -> void:`（那是某个内部类，非本类）
idx = s.find(old_tail)
assert idx > 0, "TAIL"
s = s[:idx] + new_class + s[idx + len(old_tail):]

io.open(P, "w", encoding="utf-8", newline="").write(s)
print("BOOK_RECIPE_UI_OK")
