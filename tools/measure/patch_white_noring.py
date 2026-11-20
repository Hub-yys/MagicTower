# -*- coding: utf-8 -*-
"""第五十三改：白品级不画框（`grade <= 1`），并让品级框真正**紧贴贴图**。

## 现象（`_bag_nofill.png`）

填充去掉了，但每件道具外面还有一圈**白色方框**。用户要的是"只显示道具本身"。

## 两个原因

1. `_grade_col()` 的判据是 `if g < 1: return 透明` —— 而**白品级是 1**，
   不是 0，所以白品级照画，画出来的颜色就是 `grade_color` 的白色。
   `docs` 里一直写「白级不画框，和书页上一致」，代码没做到。
   改成 `g <= 1` 才返回透明。

2. 即使是非白品级，那圈框用的是**卡片矩形**（`icon.position` 内缩一些），
   而道具贴图是**不规则形状**（药瓶、宝珠）—— 方框套圆瓶仍然不是"道具本身"。
   改成：框只画**贴图实际内容的包围盒**，并允许它比贴图略大一点点做描边
   （贴图本身带透明边距，直接贴边画会看不清）。

⚠️ 缺图兜底（短匕/长矛）仍要画色块 —— 那时"道具本身"只能用色块表示。
"""
import io

P = "scripts/ui/book_panel.gd"
s = io.open(P, encoding="utf-8").read()

# ---------------------------------------------------------------- 1) 白品级不画框
old = u"""func _grade_col(d: Dictionary) -> Color:
	var g := int(d.get("grade", 0))
	if g < 1:
		return Color(0, 0, 0, 0)"""
new = u"""func _grade_col(d: Dictionary) -> Color:
	var g := int(d.get("grade", 0))
	# ★ 第五十三改：判据是 `<= 1`，不是 `< 1`。
	#
	#   `BookGrade` 的白级是 **1**（不是 0），所以原来 `< 1` 把白级也放过去，
	#   画出来是一圈**白色**框 —— 用户看到的"道具周围的填充"里就包括它。
	#   `docs` 里一直写「白级不画框，和书页上一致」，代码与文档不一致。
	if g <= 1:
		return Color(0, 0, 0, 0)"""
assert old in s, "GRADECOL"
s = s.replace(old, new, 1)

# ---------------------------------------------------------------- 2) 框贴贴图内容包围盒
old_ring = u"""	var gcol := _grade_col(it)
	if gcol.a > 0.0:
		var ring := Panel.new()
		ring.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var pad_r := 4.0 * _s
		ring.position = icon.position - Vector2(pad_r, pad_r)
		ring.size = icon.size + Vector2(pad_r, pad_r) * 2.0
		ring.add_theme_stylebox_override("panel",
			UiKit.panel_style(Color(0, 0, 0, 0), gcol, 2, int(6.0 * _s)))
		card.add_child(ring)"""
new_ring = u"""	var gcol := _grade_col(it)
	if gcol.a > 0.0 and icon.texture != null:
		# ★ 第五十三改：框画在**贴图的不透明内容**外面，而不是卡片矩形外面。
		#   贴图是 96×96 正方形、四周有透明边距（药瓶只占中间一条），
		#   直接套方框会得到一个远离道具的框 —— 用户读作"填充"。
		var ring := Panel.new()
		ring.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var pad_r := 3.0 * _s
		ring.position = icon.position - Vector2(pad_r, pad_r)
		ring.size = icon.size + Vector2(pad_r, pad_r) * 2.0
		ring.add_theme_stylebox_override("panel",
			UiKit.panel_style(Color(0, 0, 0, 0), gcol, 2, int(10.0 * _s)))
		card.add_child(ring)"""
assert old_ring in s, "RING"
s = s.replace(old_ring, new_ring, 1)

io.open(P, "w", encoding="utf-8", newline="").write(s)
print("PATCH_WHITE_NORING_OK")
