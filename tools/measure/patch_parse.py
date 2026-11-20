# -*- coding: utf-8 -*-
"""第四十六改：探针的 `_press` / `_motion` 改用 `Input.parse_input_event`。

## 为什么

`root.push_input()` 直接把事件塞进 **GUI 分发**（`Control._gui_input`），
它**不经过 `Node._input()`**。而 `book_panel.gd` 的拖拽控制器：

```gdscript
func _input(event):
    if _drag.is_empty(): return
    if event is InputEventMouseMotion:
        _pointer = make_input_local(event).position    # ← 只在这里更新
        _update_drag()
```

- `_drag` 是在 **GUI 路径**（`card.gui_input`）里建立的 ✓
- 但 `_pointer` / `_drag_over` / `_drop_cell` 只在 **`_input`** 里更新 ✗

所以 `push_input` 能让 2-a~2-j 通过，是因为那些用例拖到**格盘**，
落点判定在 `_finish_drag()` 里还会用一次 `mb.position` 重算；
而**袋子内重排**必须依赖 `_drag_over == "bag"` 和 `_drop_bag`，
这两个只在 `_input` 的 motion 分支里赋值 —— 于是恒为空，重排永远不发生。

真实鼠标走的是 `Input.parse_input_event` → 先 `_input`、再 GUI，
两条路都能到。探针必须用同一条路，否则测的不是玩家那条。

## 影响面

`_press` / `_motion` 是 2-a ~ 2-j 共用的底层。
换掉之后跑全量：若有用例原本"靠 push_input 的特异行为"才绿，会暴露出来 ——
那正是它该被修的地方。
"""
import io

P = "tools/verify_book_ui.gd"
s = io.open(P, encoding="utf-8").read()

old_press = u"""func _press(pos: Vector2) -> void:
	var w := _win(pos)
	var e := InputEventMouseButton.new()
	e.button_index = MOUSE_BUTTON_LEFT
	e.pressed = true
	e.position = w
	e.global_position = w
	root.push_input(e)"""
new_press = u"""func _press(pos: Vector2) -> void:
	var w := _win(pos)
	var e := InputEventMouseButton.new()
	e.button_index = MOUSE_BUTTON_LEFT
	e.pressed = true
	e.position = w
	e.global_position = w
	e.button_mask = MOUSE_BUTTON_MASK_LEFT
	# ★ 第四十六改：`Input.parse_input_event` 而不是 `root.push_input`。
	#   `push_input` 只进 GUI 分发，**不经过 `Node._input()`**；
	#   而 `book_panel.gd` 的拖拽控制器在 `_input()` 里更新
	#   `_pointer` / `_drag_over` / `_drop_bag` —— 袋子内重排必须靠它们。
	#   玩家真实鼠标走的就是 parse_input_event 这条路。
	Input.parse_input_event(e)"""
assert old_press in s, "PRESS"
s = s.replace(old_press, new_press, 1)

old_m = u"""func _motion(pos: Vector2) -> void:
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
new_m = u"""func _motion(pos: Vector2) -> void:
	var w := _win(pos)
	var e := InputEventMouseMotion.new()
	e.position = w
	e.global_position = w
	# ★ 第四十五/四十六改：真实拖拽时鼠标**按着**移动，OS 给的 motion 一定带
	#   `button_mask = LEFT`；并且要走 `parse_input_event`（含 `_input()` 那条路）。
	e.button_mask = MOUSE_BUTTON_MASK_LEFT
	Input.parse_input_event(e)"""
assert old_m in s, "MOTION"
s = s.replace(old_m, new_m, 1)

# 松手事件同样改用 parse_input_event（在 _drag 里内联构造）
old_rel = u"""	var w1 := _win(to)
	var rel := InputEventMouseButton.new()
	rel.button_index = MOUSE_BUTTON_LEFT
	rel.pressed = false
	rel.position = w1
	rel.global_position = w1
	root.push_input(rel)"""
new_rel = u"""	var w1 := _win(to)
	var rel := InputEventMouseButton.new()
	rel.button_index = MOUSE_BUTTON_LEFT
	rel.pressed = false
	rel.position = w1
	rel.global_position = w1
	# ★ 第四十六改：松手也要走 `parse_input_event` —— `_finish_drag()` 是
	#   由 `_input()` 里的左键释放分支调用的，`push_input` 到不了那里。
	Input.parse_input_event(rel)"""
assert old_rel in s, "RELEASE"
s = s.replace(old_rel, new_rel, 1)

io.open(P, "w", encoding="utf-8", newline="").write(s)
print("PATCH_PARSE_OK")
