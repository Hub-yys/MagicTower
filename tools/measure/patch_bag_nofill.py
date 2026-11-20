# -*- coding: utf-8 -*-
"""第五十改 · 需求 2：袋子里**只显示道具本身**，不要周围的填充。

## 用户原话
「只显示道具本身，不需要道具周围的填充」

## 现在画了什么（`_make_bag_icon()`）

```
Panel（样式盒：深色底 + 描边 + 8px 圆角）   ← 就是"填充"
  └ TextureRect（道具贴图，内缩 3px）
```

那个 `UiKit.panel_style(深色, 描边, 圆角)` 是为了"让图标在袋子里立得住"加的，
但袋子的底色本身就是深色，这层卡片底色和描边是**重复的框架**。
用户要的是图标本身直接浮在袋子底上。

## 改法

- **去掉 Panel 的样式盒**（`add_theme_stylebox_override("panel", StyleBoxEmpty)`）；
- 卡片仍然存在（要接 `gui_input` / `mouse_entered`，也要有 size 做命中判定），
  但**画面上只剩贴图**；
- **品级描边保留** —— 它是信息（白/绿/蓝/紫/金/红），不是装饰；
  但要画在**贴图的外沿**而不是卡片矩形外沿，否则一个圆图标配一个方框很奇怪。
  做法：`grade > 1` 时画一圈紧贴贴图边界的描边（用 `SpriteLib` 贴图的
  `get_size()` 决定方框大小），否则不画。
- 缺图兜底（短匕/长矛没有美术）保留纯色块 —— 没有贴图时它就是"道具本身"。

⚠️ 拖拽/悬停的命中区不变（仍是整张卡片），不然图标小、可点区域更小，
   会变成另一种"拖不动"。
"""
import io

P = "scripts/ui/book_panel.gd"
s = io.open(P, encoding="utf-8").read()

old = u"""	var card := Panel.new()
	card.size = Vector2(sz, sz)
	card.mouse_filter = Control.MOUSE_FILTER_STOP
	# ★ 第六十一轮：武器带品级就把**边框**换成品级色，
	#   图标本身（贴图）一律不动。给一件白剑染成绿色会让玩家以为它已经升级了。
	#   没品级（grade < 1，比如药水）时 `_grade_col()` 返回透明，回到原来的描边色。
	var gcol := _grade_col(it)
	var edge_col: Color = gcol if gcol.a > 0.0 else (col if can else Color(col.r, col.g, col.b, 0.40))
	var edge_w := 2 if gcol.a > 0.0 else 1
	card.add_theme_stylebox_override("panel",
		UiKit.panel_style(Color(col.r * 0.34, col.g * 0.34, col.b * 0.34, 0.94),
			edge_col, edge_w, int(8.0 * _s)))

	var icon := TextureRect.new()
	icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	icon.position = Vector2(3.0 * _s, 3.0 * _s)
	icon.size = Vector2(sz - 6.0 * _s, sz - 6.0 * _s)
	icon.texture = SpriteLib.tex(String(it.get("sprite", "")))
	card.add_child(icon)"""

new = u"""	var card := Panel.new()
	card.size = Vector2(sz, sz)
	card.mouse_filter = Control.MOUSE_FILTER_STOP
	# ★ 第五十改（用户：「只显示道具本身，不需要道具周围的填充」）：
	#   卡片**不画任何样式盒**。原来这里挂的是
	#   `UiKit.panel_style(深色底, 描边, 8px 圆角)` —— 深色底 + 描边 + 圆角，
	#   而袋子的底色本来就是深色，那层卡片底色完全是重复的框架。
	#   现在画面上只剩贴图；卡片本身仍保留（接 gui_input / 有 size 做命中判定），
	#   只是它什么都不画。
	card.add_theme_stylebox_override("panel", StyleBoxEmpty.new())

	var icon := TextureRect.new()
	icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	# 去掉了填充，贴图可以铺得更大一点（原来内缩 3px 是为了让底色露出来）
	icon.position = Vector2(1.0 * _s, 1.0 * _s)
	icon.size = Vector2(sz - 2.0 * _s, sz - 2.0 * _s)
	icon.texture = SpriteLib.tex(String(it.get("sprite", "")))
	card.add_child(icon)

	# ★ 第五十改：品级描边保留（它是信息，不是装饰），但改成**紧贴贴图**
	#   的一圈，而不是卡片矩形的外框 —— 否则一个圆药瓶配一个方框很怪。
	#   白色（grade<=1）不画，和书页上的规则一致。
	var gcol := _grade_col(it)
	if gcol.a > 0.0:
		var ring := Panel.new()
		ring.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var pad_r := 4.0 * _s
		ring.position = icon.position - Vector2(pad_r, pad_r)
		ring.size = icon.size + Vector2(pad_r, pad_r) * 2.0
		ring.add_theme_stylebox_override("panel",
			UiKit.panel_style(Color(0, 0, 0, 0), gcol, 2, int(6.0 * _s)))
		card.add_child(ring)"""
assert old in s, "ICON"
s = s.replace(old, new, 1)

# 缺图兜底：有贴图时不要再画纯色块（原来只有在 texture == null 时才画，逻辑已对）
old_fb = u"""	if icon.texture == null:
		# 缺图兜底：用名字首字，别让格子里空一块（短匕/长矛目前就没有图）
		var ch := UiKit.make_label(String(it.get("name", "?")).substr(0, 1),
			UiKit.fs(int(sz * 0.40), _s), Color(1, 1, 1, 0.92))"""
new_fb = u"""	if icon.texture == null:
		# 缺图兜底：没有贴图时，"道具本身"就只能用一块色 + 名字首字表示。
		var fb := Panel.new()
		fb.mouse_filter = Control.MOUSE_FILTER_IGNORE
		fb.position = icon.position
		fb.size = icon.size
		fb.add_theme_stylebox_override("panel",
			UiKit.panel_style(Color(col.r, col.g, col.b, 0.80), Color(0, 0, 0, 0), 0,
				int(6.0 * _s)))
		card.add_child(fb)
		var ch := UiKit.make_label(String(it.get("name", "?")).substr(0, 1),
			UiKit.fs(int(sz * 0.40), _s), Color(1, 1, 1, 0.92))"""
assert old_fb in s, "FALLBACK"
s = s.replace(old_fb, new_fb, 1)

io.open(P, "w", encoding="utf-8", newline="").write(s)
print("PATCH_BAG_NOFILL_OK")
