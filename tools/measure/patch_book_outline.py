# -*- coding: utf-8 -*-
"""第二十八改：书页轮廓的**短线段拼接**改成整段连续折线。

## 现象（`_book_zoom.png`，2× 放大）

页与页之间的接缝上有一排**断断续续的小线段**，每段长度等于一格，
段与段之间留 3px 空隙（`in1 = 1.5*s` 两端各缩一次）。看起来像虚线。

## 原因

`_draw_page_outline()` 是**逐格**画的：对每一格，检查四条边的邻居，
不属于本页就画一条 `left+in1 → left+c-in1` 的线。
缩进 `in1` 是为了让拐角处不叠出去，但代价是**每段都被缩短了 3px** ——
10 格长的直边被切成 10 段、每段两头各短 1.5px，于是成了虚线。

## 改法

按「行 / 列」把连续的边**合并成一整段**再画：

  · 水平边：对每一行 y 的「上边界（y-1 不属于本页）」和「下边界（y+1 不属于本页）」，
    扫一遍 x，把连续的 gx 并成一段，只画一条线（两端各缩 in1）；
  · 垂直边：对称处理。

这样一条 4 格长的边仍然是一条线，拐角处由两端的 in1 让位，
段数从 ~40 降到 ~12，虚线感消失。
"""
import io

P = "scripts/ui/book_panel.gd"
s = io.open(P, encoding="utf-8").read()

old = u"""	var thick := 2.0 * _s
	for rel in cells:
		var gx: int = x0 + int(rel[0])
		var gy: int = y0 + int(rel[1])
		var left := ox + float(gx) * c
		var top := oy + float(gy) * c
		var in1 := 1.5 * _s
		# 上
		if _page_owner(gx, gy - 1) != pi:
			view.draw_line(Vector2(left + in1, top + in1),
				Vector2(left + c - in1, top + in1), col, thick)
		# 下
		if _page_owner(gx, gy + 1) != pi:
			view.draw_line(Vector2(left + in1, top + c - in1),
				Vector2(left + c - in1, top + c - in1), col, thick)
		# 左
		if _page_owner(gx - 1, gy) != pi:
			view.draw_line(Vector2(left + in1, top + in1),
				Vector2(left + in1, top + c - in1), col, thick)
		# 右
		if _page_owner(gx + 1, gy) != pi:
			view.draw_line(Vector2(left + c - in1, top + in1),
				Vector2(left + c - in1, top + c - in1), col, thick)"""

new = u"""	var thick := 2.0 * _s
	# ★ 第二十八改：**按段合并**，不再逐格画。
	#
	#   原来对每一格分别判断四条边、各画一条 `left+in1 → left+c-in1` 的短线。
	#   缩进 `in1=1.5*s` 是为了拐角不叠出去，但代价是**每段两头各短 1.5px**：
	#   一条 4 格长的边被切成 4 段、段间留 3px 空隙 —— 2× 放大一看就是一排虚线。
	#   现在先把「这一行/这一列上连续的边」扫成区间，一段只画一条线。
	var in1 := 1.5 * _s
	var owner := func(gx: int, gy: int) -> int:
		return _page_owner(gx, gy)
	# ---- 水平边（上边界 / 下边界）
	for gy in range(-1, _bh):
		for edge in [0, 1]:
			var run := -1
			for gx in range(0, _bw + 1):
				var inside_cell := (gx < _bw)
				var has := false
				if inside_cell and owner.call(gx, gy) == pi:
					has = (owner.call(gx, gy + 1) != pi) if edge == 0 else (owner.call(gx, gy - 1) != pi)
				if has and run < 0:
					run = gx
				elif not has and run >= 0:
					var yy := oy + float(gy + 1) * c if edge == 0 else oy + float(gy) * c
					view.draw_line(Vector2(ox + float(run) * c + in1, yy),
						Vector2(ox + float(gx) * c - in1, yy), col, thick)
					run = -1
	# ---- 垂直边（左边界 / 右边界）
	for gx in range(-1, _bw):
		for edge in [0, 1]:
			var run := -1
			for gy in range(0, _bh + 1):
				var inside_cell := (gy < _bh)
				var has := false
				if inside_cell and owner.call(gx, gy) == pi:
					has = (owner.call(gx + 1, gy) != pi) if edge == 0 else (owner.call(gx - 1, gy) != pi)
				if has and run < 0:
					run = gy
				elif not has and run >= 0:
					var xx := ox + float(gx + 1) * c if edge == 0 else ox + float(gx) * c
					view.draw_line(Vector2(xx, oy + float(run) * c + in1),
						Vector2(xx, oy + float(gy) * c - in1), col, thick)
					run = -1"""

assert old in s, "OUTLINE_BODY"
s = s.replace(old, new, 1)

io.open(P, "w", encoding="utf-8", newline="").write(s)
print("PATCH_OUTLINE_OK")
