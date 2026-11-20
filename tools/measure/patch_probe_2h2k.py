# -*- coding: utf-8 -*-
"""第五十四改：修两个被「合成入口搬家」带出来的探针问题。

## ① 2-k 的 `_bag_order` 带着上一个用例的残留

`_bag_order` 是**成员变量**，`load_game()` 之后 `_sync_bag_order()` 只做
"多退少补"，**保留已有相对顺序** —— 于是新存档的 3 件道具按上一个用例的
顺序排，`order0[0]` 不再等于"第 0 张卡指向的 bag_index"。

断言写的是 `order0[0]`（假定等于 0），实际拿到的可能是 1
⇒ `2-k-5` 算出 `dst@1 src@0` 这种自相矛盾的结果。

改法：**不假设顺序**。拖拽前从卡片 meta 里读 `src/dst` 的 bag_index，
断言用这两个真实 id。

## ② 药水合成的用例还在用「拖到一起」

第五十一改把拖拽合成删了（那是"拖不动"的真凶），合成入口搬到右键浮层的按钮。
原来的 2-h 用例仍是"拖 A 到 B 上 → 期望合掉一瓶"，现在必然红。

改法：2-h 改为**直接验证按钮路径** ——
右键点药水 → 浮层出现 → 按钮可见且可用 → 调 `_on_craft_action()` → 合成生效。
这同时覆盖了"右键 → 按钮"这条新的主路径。
"""
import io

P = "tools/verify_book_ui.gd"
s = io.open(P, encoding="utf-8").read()

# ---------------------------------------------------------------- ① 2-k 用真实 id
old = u"""	var src_bag_id := int(order0[0])
	var dst_bag_id := int(order0[2])"""
new = u"""	# ★ 第五十四改：**不要**假设 `order0[0]` 就是被拖的那件。
	#   `_bag_order` 是成员变量，`load_game()` 后 `_sync_bag_order()` 只做
	#   "多退少补"，会保留上一个用例留下的相对顺序 —— 于是下标与 bag_index
	#   不再对应。从卡片 meta 读真实的 id，断言才不会被上一个用例污染。
	var src_bag_id := int(src.get_meta("bag_index", -1))
	var dst_bag_id := int(dst.get_meta("bag_index", -1))"""
assert old in s, "ORDER_ID"
s = s.replace(old, new, 1)

# ---------------------------------------------------------------- ② 2-h 改用按钮
old_h_start = s.find(u"""	print("=== 需求 2-h：同款同品级药水拖到彼此身上 = 合成（第六十二轮） ===")""")
assert old_h_start > 0, "2H"
# 找到该函数结束（下一个 func）
next_fn = s.find(u"\nfunc ", old_h_start)
assert next_fn > old_h_start, "2H_END"
old_h = s[old_h_start:next_fn]

new_h = u"""	print("=== 需求 2-h：同款同品级药水右键合成（第七十二轮改入口） ===")
	# ★ 第五十四改：合成入口从「拖到一起」搬到「右键浮层的按钮」。
	#
	#   原因见第五十一改：两瓶并排时，拖拽的最短路径终点天然是对方**中心**，
	#   于是每一次"想换个位置"都被当成合成，一瓶凭空消失 ——
	#   用户三次报「不能自由拖拽」的真因就是它。
	#   拖拽现在**永远只做重排**，合并在右键浮层里点按钮。
	await _grant([], 1)
	api.load_game(_potion_pair_doc())
	board.refresh_all()
	main._sync_state()
	main._refresh_bag_panels()
	await _wait(0.25)

	var icons2: Array = book.get("_bag_icons")
	if icons2.size() < 2:
		_ok(false, "合成用例需要两个袋子图标", "实际 %d" % icons2.size())
		_skipped += 4
		return
	_ok(true, "两个药水图标都画出来了", "%d 个" % icons2.size())

	# ① 拖拽**不再**合成 —— 这是本轮的核心不变量
	var before_n := int((api.get_book_info().get("stash", []) as Array).size())
	await _slow_drag((icons2[0] as Control).global_position + (icons2[0] as Control).size * 0.5,
		(icons2[1] as Control).global_position + (icons2[1] as Control).size * 0.5)
	await _wait(0.25)
	var after_n := int((api.get_book_info().get("stash", []) as Array).size())
	_ok(after_n == before_n, "2-h-1 拖拽**不消耗**道具（两瓶都还在）",
		"stash %d -> %d" % [before_n, after_n])

	# ② 右键 → 浮层 → 按钮
	icons2 = book.get("_bag_icons")
	if icons2.size() < 2:
		_ok(false, "按钮用例需要两个图标", "实际 %d" % icons2.size())
		_skipped += 3
		return
	var c0: Control = icons2[0]
	_rclick(c0.global_position + c0.size * 0.5)
	await _wait(0.30)
	var box: Control = book.get("_craft_box")
	var act: Button = book.get("_craft_action")
	_ok(box != null and box.visible, "2-h-2 右键弹出合成浮层")
	_ok(act != null and act.visible and not act.disabled,
		"2-h-3 浮层里有可用的合成按钮",
		"visible=%s disabled=%s" % [str(act.visible) if act != null else "?",
			str(act.disabled) if act != null else "?"])
	if act == null or not act.visible or act.disabled:
		_skipped += 1
		return
	book.call("_on_craft_action")
	await _wait(0.35)
	var after2: Dictionary = api.get_book_info()
	var st2: Array = after2.get("stash", [])
	_ok(st2.size() == 1, "2-h-4 合成后袋里只剩一瓶", "实际 %d" % st2.size())
	var g2 := int((st2[0] as Dictionary).get("grade", 0)) if st2.size() > 0 else -1
	_ok(g2 == 2, "2-h-5 剩下那瓶升到绿级", "grade=%d" % g2)
"""
s = s[:old_h_start] + new_h + s[next_fn:]

# ---------------------------------------------------------------- 辅助：药水对 + 右键
old_helper = u"""func _cell_screen_center(cell: Vector2i) -> Vector2:"""
new_helper = u"""## 两瓶白级红药水（同款同品级 → 可合成）。
func _potion_pair_doc() -> Dictionary:
	return {
		"version": 1, "floor": 1, "px": 1, "py": 9, "fx": 0, "fy": -1,
		"hp": 1000, "max_hp": 1000, "atk": 10, "def": 10, "gold": 0,
		"exp": 0, "level": 1, "key_yellow": 2, "key_blue": 0, "key_red": 0,
		"victory": false, "boss_dead": false, "grid": [], "pages": [],
		"bag": [
			{"id": 1, "count": 1, "grade": 1},
			{"id": 1, "count": 1, "grade": 1},
		],
	}


## 右键单击（供「右键浮层」类用例使用）。
func _rclick(pos: Vector2) -> void:
	var w := _win(pos)
	for pressed in [true, false]:
		var e := InputEventMouseButton.new()
		e.button_index = MOUSE_BUTTON_RIGHT
		e.pressed = pressed
		e.position = w
		e.global_position = w
		Input.parse_input_event(e)


func _cell_screen_center(cell: Vector2i) -> Vector2:"""
assert old_helper in s, "HELPER"
s = s.replace(old_helper, new_helper, 1)

io.open(P, "w", encoding="utf-8", newline="").write(s)
print("PATCH_PROBE_2H_2K_OK")
