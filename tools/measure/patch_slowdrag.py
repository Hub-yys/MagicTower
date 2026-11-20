# -*- coding: utf-8 -*-
"""第四十七改：探针里手写**带 await 的拖拽**，不用一次跑完的 `_drag()`。

## 根因

`Input.parse_input_event()` 是**队列化**的：事件进入队列，在下一帧处理时
才派发到 `_input()` / GUI。而探针的 `_drag()` 是纯同步函数：

```gdscript
func _drag(from, to):
    _press(from)              # 入队
    for i in 8: _motion(...)  # 入队 8 个
    # 立即 push 一个 release   ← 也在同一帧入队
```

等到事件真正被处理时，**队列里 8 个 motion 和 release 挤在同一帧**。
`book_panel._input()` 收到第一个 motion 时 `_drag` 还是空的（press 的处理顺序
取决于 GUI 是否先吃掉它），于是全部 `return`；随后 release 也因 `_drag` 为空
而忽略 —— 松手后 `_drag_over` 是空串，重排永远不发生。

## 改法

新用例里**手写**拖拽，每一步之间 `await _wait(0.02)`，让事件真正被消费。
公共 `_drag()` 不动 —— 2-a~2-j 靠它跑得好好的，改它等于重新验证十套用例。

（`dbg_bag_reorder.gd` 一直是这么做的：每步 `await _wait(0.04)`，
 所以它在窗口模式下能成功。）
"""
import io

P = "tools/verify_book_ui.gd"
s = io.open(P, encoding="utf-8").read()

old = u"""	var src: Control = icons[0]
	var dst: Control = icons[2]
	_drag(dst.global_position + dst.size * 0.5, src.global_position + src.size * 0.5)
	await _wait(0.30)"""
new = u"""	var src: Control = icons[0]
	var dst: Control = icons[2]
	# ★ 第四十七改：手写**逐步 await** 的拖拽。
	#   `_drag()` 是同步的，而 `parse_input_event` 是队列化的 ——
	#   全部事件挤在同一帧派发时，第一个 motion 到达前 `_drag` 还没建立，
	#   于是整串事件被 `_input()` 忽略，松手后 `_drag_over` 是空串。
	await _slow_drag(src.global_position + src.size * 0.5,
		dst.global_position + dst.size * 0.5)
	await _wait(0.20)"""
assert old in s, "CASE"
s = s.replace(old, new, 1)

old_fn = u"""## 需求 2-k：**袋子内拖动 = 换位置**（第七十一轮）。"""
new_fn = u"""> 这段必须在"按着移动"的语义下才算数，见 `_slow_drag()`。
##
## 需求 2-k：**袋子内拖动 = 换位置**（第七十一轮）。"""
s = s.replace(old_fn, new_fn, 1)

# 撤掉调试打印
s = s.replace(u"""	print("  [2-k dbg] drag 非空=%s over=%s drop_bag=%s pointer=%s" % [
		str(not (book.get("_drag") as Dictionary).is_empty()),
		str(book.get("_drag_over")), str(book.get("_drop_bag")), str(book.get("_pointer"))])
""", u"")

# 新增 _slow_drag 辅助（放在 _drag 附近）
old_drag = u"""func _drag(from: Vector2, to: Vector2) -> void:"""
new_drag = u"""## 逐步 await 的拖拽：每一步之间让事件真正被消费。
##
## ★ 第四十七改：`parse_input_event()` 是队列化的，同步连发全部事件会让它们
##   挤在同一帧派发 —— 第一个 motion 到达前 `_drag` 还没建立，
##   `_input()` 于是把它们全部忽略。凡是**依赖 motion 更新状态**的手势
##   （袋子内重排、悬停三值）都必须用这个版本。
func _slow_drag(from: Vector2, to: Vector2) -> void:
	_press(from)
	await _wait(0.05)
	var steps := 8
	for i in range(1, steps + 1):
		_motion(from.lerp(to, float(i) / float(steps)))
		await _wait(0.03)
	var w1 := _win(to)
	var rel := InputEventMouseButton.new()
	rel.button_index = MOUSE_BUTTON_LEFT
	rel.pressed = false
	rel.position = w1
	rel.global_position = w1
	Input.parse_input_event(rel)
	await _wait(0.05)


func _drag(from: Vector2, to: Vector2) -> void:"""
assert old_drag in s, "DRAGFN"
s = s.replace(old_drag, new_drag, 1)

io.open(P, "w", encoding="utf-8", newline="").write(s)
print("PATCH_SLOWDRAG_OK")
