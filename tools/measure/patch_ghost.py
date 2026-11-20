# -*- coding: utf-8 -*-
"""第六十四改：拖拽中的**影子**也要"只显示道具本身"。

## 用户第 1 条

「拖拽道具时，周围的颜色填充怎么又出现了？」

指的是拖动时跟着鼠标走的那块**半透明方块**（`_drag_ghost`）：

```gdscript
_drag_ghost.add_theme_stylebox_override("panel",
    UiKit.panel_style(body_color, body_alpha=0.88, edge, 2, radius 8))
```

它是一块带色底 + 描边的圆角矩形。而袋子里的道具本体在第六十改之后
**已经没有填充了**（只剩贴图）—— 于是一拿起来就"长"出一块色块，
正是用户说的"又出现了"。

## 但影子不能完全不可见

影子的作用是"我现在拿着这件东西、松手会落在哪"。完全没有它，
拖动时玩家手里什么都没有，更糟。

## 改法：影子只留**贴图 + 一圈细描边**

- 底色 alpha 0（不画）；
- 描边保留（2px 强调色）—— 它是"这是被拿起来的那件"的唯一提示，
  而且**紧贴贴图区域**，不是一块大色块；
- 袋子内拖动时（`over == "bag"`）描边用强调色；格盘上按能不能放
  切 SAFE / DANGER（已有逻辑）。

⚠️ 书页本体（`pagebody`）例外：它的影子是**异形格块**（`_ghost_cells`），
   那本来就是"这张页占哪几格"的信息，不属于"填充"，保持原样。
"""
import io

P = "scripts/ui/book_panel.gd"
s = io.open(P, encoding="utf-8").read()

old = u"""	if _drag_ghost != null:
		if _ghost_cells.is_empty():
			_drag_ghost.add_theme_stylebox_override("panel",
				UiKit.panel_style(Color(body.r, body.g, body.b, body_alpha),
					edge, 2, int(8.0 * _s)))"""
new = u"""	if _drag_ghost != null:
		if _ghost_cells.is_empty():
			# ★ 第六十四改：**不画底色**，只留一圈细描边。
			#
			#   用户：「拖拽道具时，周围的颜色填充怎么又出现了？」
			#   袋子里的道具本体已经去掉填充（第六十改），
			#   而影子还是一块 0.88 alpha 的色块 + 8px 圆角 ——
			#   一拿起来就"长"出一块色块。
			#
			#   影子必须留着（否则拖动时手里什么都没有），但它只需要
			#   "这是被拿起的那件"这个信息 —— 一圈描边足够。
			_drag_ghost.add_theme_stylebox_override("panel",
				UiKit.panel_style(Color(body.r, body.g, body.b, 0.0),
					edge, 2, int(8.0 * _s)))"""
assert old in s, "GHOST"
s = s.replace(old, new, 1)

io.open(P, "w", encoding="utf-8", newline="").write(s)
print("PATCH_GHOST_OK")
