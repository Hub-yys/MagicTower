# -*- coding: utf-8 -*-
"""第四十五改：探针的 `_motion()` 没带 `button_mask`，拖拽用例测不到「换位置」。

## 现象

新加的 2-k 用例（袋子内重排）在探针里红：

```
2-k-2 拖完之后顺序真的变了   [0, 1, 2] -> [0, 1, 2]
2-k-4 被拖的那件换了位置      index 0 -> 0
```

但同一个手势在 `tools/dbg_bag_reorder.gd` 里**成功**（`[0,1,2,3] -> [1,2,3,0]`）。

## 差别

| | 探针 `_motion()` | `dbg_*.gd` |
|---|---|---|
| 事件构造 | `InputEventMouseMotion`，**无 button_mask** | 有 `MOUSE_BUTTON_MASK_LEFT` |
| 投递 | `root.push_input()` | `Input.parse_input_event()` |

真实拖拽时鼠标一直按着，OS 给的 motion **一定带** `button_mask = LEFT`。
探针不带 mask 时，`_drag_over` 在拖动过程中可能算不出来（`_bag_hit` 判定依赖
`_pointer`，而 `_pointer` 只在 `_input` 里更新）—— 于是松手时 `over` 是空串，
`_finish_drag()` 走不到任何分支。

## 改法

`_motion()` 补 `button_mask = MOUSE_BUTTON_MASK_LEFT`。

⚠️ 这会**改变所有已有用例**的 motion 事件形态。它们本来就该带 mask
   （真实拖拽就是带 mask 的），所以这是修正而不是放宽。
   跑完必须确认 2-a ~ 2-j 全绿 —— 若有用例依赖"不带 mask"，那是它写错了。
"""
import io

P = "tools/verify_book_ui.gd"
s = io.open(P, encoding="utf-8").read()

old = u"""func _motion(pos: Vector2) -> void:
	var w := _win(pos)
	var e := InputEventMouseMotion.new()
	e.position = w
	e.global_position = w
	root.push_input(e)"""
new = u"""func _motion(pos: Vector2) -> void:
	var w := _win(pos)
	var e := InputEventMouseMotion.new()
	e.position = w
	e.global_position = w
	# ★ 第四十五改：真实拖拽时鼠标是**按着**移动的，OS 给的 motion 一定带
	#   `button_mask = LEFT`。原来这里没设，等价于"鼠标悬停移动"，
	#   拖动中被当成非拖拽移动 —— 袋子重排用例因此测不到落点。
	#   这不是放宽判据：`push_input` 走的是 GUI 分发，而 `_input` 那条路
	#   才是 `book_panel.gd` 更新 `_pointer` 的地方，两者都要看到"按着"。
	e.button_mask = MOUSE_BUTTON_MASK_LEFT
	root.push_input(e)"""
assert old in s, "MOTION"
s = s.replace(old, new, 1)

io.open(P, "w", encoding="utf-8", newline="").write(s)
print("PATCH_MOTION_MASK_OK")
