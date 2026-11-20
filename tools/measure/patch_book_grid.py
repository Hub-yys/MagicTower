# -*- coding: utf-8 -*-
"""第二十七改 · 需求 1：书页上「铺满的格子」去掉。

## 用户原话
「书页上铺满的格子去掉」

## 现在的画面（`_shot_book_clean.png`）

右栏书页区是 6×5 的方格，**每一格都画了底色和边框**：

```gdscript
for gy in range(_bh):
    for gx in range(_bw):
        var r := Rect2(ox + gx*c, oy + gy*c, c, c)
        if owner >= 0:
            draw_rect(r.grow(-2s), Color(pc, 0.30), true)      # 页的底色
            draw_rect(r.grow(-2s), Color(0.18,0.35,0.40,0.9), false, 1s)  # 格线
        else:
            draw_rect(r.grow(-2s), Color(0.035,0.075,0.095,0.55), true)
            draw_rect(r.grow(-2s), Color(0.10,0.18,0.21,0.55), false, 1s)
```

于是 30 个方格把整块铺满，看起来像"一张格纸"，而不是"几张纸片贴上去"。
而 `_draw_page_outline()` 本来就在画**每张页的异形轮廓**（只描外缘、不描内部格线）——
那才是这套设计真正想表达的。两层一起画，轮廓就被方格底噪埋掉了。

## 改法

判据不变（谁占哪格仍由 C++ 的 `page_grid` 决定），只改**画什么**：

| 状态 | 原来 | 现在 |
|---|---|---|
| 有页覆盖的格 | 页色底 + 格线 | **什么都不画**（只留页轮廓） |
| 没有被页覆盖的格 | 深色底 + 暗格线 | **什么都不画**（留空） |
| 整块底 | 半透明深色 + 边框 | 保留（这块是"格子区"，需要一个边界） |

但**没了格子，放东西就没有参照**了。所以补一层极淡的**网格参考点**：
每格中心一个 2px 的点（`GRID_DOT_ALPHA`），只在鼠标进入书页区时才显示。
这样静止时是干净的纸，要摆东西时才看得见落点。

⚠️ 拖拽/悬停时的**落点高亮**不改（那是交互反馈，不是装饰）。
"""
import io

P = "scripts/ui/book_panel.gd"
s = io.open(P, encoding="utf-8").read()

# ---------------------------------------------------------------- 常量
old = u"""## 书页层（第六十轮）：每张页按下标轮着用这组色，让「这是几张不同的纸」看得出来。"""
new = u"""## 网格参考点的透明度（**鼠标进入书页区时**才显示）。
##
## ★ 第二十七改（用户：「书页上铺满的格子去掉」）：原来每一格都画底色 + 格线，
## 30 个方格把整块铺满，看起来像一张"格纸"；而 `_draw_page_outline()` 本来
## 就在画每张页的异形轮廓 —— 两层一起画，轮廓被方格底噪埋掉了。
## 现在平时**一格不画**，只在鼠标进来时用极淡的点标出落点，摆东西有参照。
const GRID_DOT_ALPHA := 0.22
const GRID_DOT_R := 1.6

## 书页层（第六十轮）：每张页按下标轮着用这组色，让「这是几张不同的纸」看得出来。"""
assert old in s, "CONST_ANCHOR"
s = s.replace(old, new, 1)

# ---------------------------------------------------------------- 画法
old_draw = u"""	# ---- 2. 每格底色：有页 / 没页
	for gy in range(_bh):
		for gx in range(_bw):
			var r := Rect2(ox + float(gx) * c, oy + float(gy) * c, c, c)
			var owner := _page_owner(gx, gy)
			if owner >= 0:
				var pc: Color = PAGE_TINTS[owner % PAGE_TINTS.size()]
				view.draw_rect(r.grow(-2.0 * _s), Color(pc.r, pc.g, pc.b, 0.30), true)
				view.draw_rect(r.grow(-2.0 * _s), Color(0.18, 0.35, 0.40, 0.9), false, 1.0 * _s)
			else:
				# 没有书页：几乎只有一点点底色，明确「这里摆不了东西」
				view.draw_rect(r.grow(-2.0 * _s), Color(0.035, 0.075, 0.095, 0.55), true)
				view.draw_rect(r.grow(-2.0 * _s), Color(0.10, 0.18, 0.21, 0.55), false, 1.0 * _s)"""
new_draw = u"""	# ---- 2. 网格参考点（**只在鼠标进入书页区时**画）
	#
	# ★ 第二十七改：这一整段原来画的是「每格底色 + 每格格线」，
	#   30 个方格把整块铺满 —— 用户要的就是去掉它。
	#   现在平时一格不画；只在指针进来时用极淡的点标出落点，
	#   让"要往哪儿放"有个参照，静止时是一块干净的纸。
	if _hover_page >= 0 or _hover_cell.x >= 0 or not _drag.is_empty():
		var dot: Color = Color(0.62, 0.86, 0.90, GRID_DOT_ALPHA)
		var dr: float = GRID_DOT_R * _s
		for gy in range(_bh):
			for gx in range(_bw):
				var cx := ox + (float(gx) + 0.5) * c
				var cy := oy + (float(gy) + 0.5) * c
				view.draw_circle(Vector2(cx, cy), dr, dot)"""
assert old_draw in s, "DRAW_ANCHOR"
s = s.replace(old_draw, new_draw, 1)

# 书页底色仍然需要一点"这张纸在这儿"的存在感 —— 交给轮廓层加一层极淡填充。
old_outline = u"""	var thick := 2.0 * _s
	for rel in cells:"""
new_outline = u"""	# ★ 第二十七改：格底色去掉之后，页本身需要**一点点**填充才看得出"这是张纸"。
	#   只填这张页真正占的格（异形，不是包围盒），alpha 很低 —— 它只是让页有体积，
	#   不是把格子画回来。原来 `draw_page` 里那层 0.30 的逐格底色就承担这个作用，
	#   但它同时也把"格"画了出来；挪到这里之后，填充边界由页形状决定。
	var fill := Color(base.r, base.g, base.b, 0.16)
	if pi == _hover_page:
		fill = Color(base.r, base.g, base.b, 0.26)
	for rel0 in cells:
		var fx: int = x0 + int(rel0[0])
		var fy: int = y0 + int(rel0[1])
		view.draw_rect(Rect2(ox + float(fx) * c, oy + float(fy) * c, c, c), fill, true)
	var thick := 2.0 * _s
	for rel in cells:"""
assert old_outline in s, "OUTLINE_ANCHOR"
s = s.replace(old_outline, new_outline, 1)

io.open(P, "w", encoding="utf-8", newline="").write(s)
print("PATCH_GRID_OK")
