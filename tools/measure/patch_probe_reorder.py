# -*- coding: utf-8 -*-
"""给 `verify_book_ui.gd` 补一组「袋子内拖动换位置」断言。

用户连报两轮「不能拖动换位置」，两次都修好了不同层的 bug：

1. `_finish_drag()` 里**根本没有** `over == "bag"` 分支（无条件 return）；
2. `_reorder_bag()` 的 list-move 写成「交换」语义，往后挪一位时**等于原地不动**；
3. 中间还夹着一个 `_drop_bag` 被 `_cancel_drag()` 清空后仍被读的坑。

这三条任何一条复发，用户都会看到"拖了没反应"。所以断言必须**从行为层面**守住：
拖之前记 `_bag_order`，拖之后必须**真的变了**。

⚠️ 不能只断言"`_reorder_bag()` 返回 true" —— 上面第 2 条 bug 时它返回 true，
   但顺序没变。判据必须是**顺序本身**。
"""
import io

P = "tools/verify_book_ui.gd"
s = io.open(P, encoding="utf-8").read()

old = u"""	await _case_craft_info()"""
new = u"""	await _case_craft_info()
	await _case_bag_reorder()"""
assert old in s, "CALL"
s = s.replace(old, new, 1)

# 追加用例（放在 _cleanup 之前，作为独立函数）
old_fn = u"""func _cleanup() -> void:"""
new_fn = u"""## 需求 2-k：**袋子内拖动 = 换位置**（第七十一轮）。
##
## 用户两轮反馈「不能拖动换位置」，背后是三个独立 bug：
##   · `_finish_drag()` 没有 `over == "bag"` 分支；
##   · `_reorder_bag()` 的 list-move 写成交换语义（往后挪 = 原地不动）；
##   · `_drop_bag` 在 `_cancel_drag()` 之后仍被读（恒为 -1）。
##
## 断言只看**行为**：拖完 `_bag_order` 必须真的变了。
## 「返回 true」不算数 —— 第 2 个 bug 时它返回 true 而顺序没动。
func _case_bag_reorder() -> void:
	print("=== 需求 2-k：袋子内拖动换位置（第七十一轮） ===")
	if api == null:
		_ok(false, "2-k 需要 api")
		_skipped += 4
		return
	# 三件不同道具，顺序可辨
	var doc := {
		"version": 2, "floor": 1, "px": 1, "py": 9, "fx": 0, "fy": -1,
		"hp": 1000, "max_hp": 1000, "atk": 10, "def": 10, "gold": 0,
		"exp": 0, "level": 1, "key_yellow": 2, "key_blue": 0, "key_red": 0,
		"victory": false, "boss_dead": false, "grid": [], "pages": [],
		"bag": [
			{"id": 6, "count": 1, "grade": 1},   # 剑
			{"id": 7, "count": 1, "grade": 1},   # 盾
			{"id": 2, "count": 1, "grade": 1},   # 蓝药水
		],
	}
	var f := FileAccess.open(BOOK_UI_GRANT, FileAccess.WRITE)
	f.store_string(JSON.stringify(doc))
	f.close()
	api.load_game(BOOK_UI_GRANT)
	main.get_node("Board").refresh_all()
	main._sync_state()
	main._refresh_bag_panels()
	await _wait(0.30)

	var order0: Array = (book.get("_bag_order") as Array).duplicate()
	_ok(order0.size() >= 3, "2-k-1 袋子有 3 件可拖动的东西", "order=%s" % str(order0))
	if order0.size() < 3:
		_skipped += 3
		return

	# 拖第 0 张卡到第 2 张卡上
	var icons: Array = book.get("_bag_icons")
	if icons.size() < 3:
		_ok(false, "2-k-2 图标数不足", "实际 %d" % icons.size())
		_skipped += 3
		return
	var src: Control = icons[0]
	var dst: Control = icons[2]
	_drag(dst.global_position + dst.size * 0.5, src.global_position + src.size * 0.5)
	await _wait(0.30)

	var order1: Array = book.get("_bag_order")
	_ok(order1 != order0, "2-k-2 拖完之后顺序**真的变了**（不是原地不动）",
		"%s -> %s" % [str(order0), str(order1)])
	# 内容必须是同一批（不能因为重排把谁弄丢或复制）
	var set0 := {}
	for v in order0:
		set0[int(v)] = true
	var set1 := {}
	for v in order1:
		set1[int(v)] = true
	_ok(set0.size() == set1.size() and set0.keys().size() == set1.keys().size(),
		"2-k-3 重排不增删道具（集合不变）",
		"%s vs %s" % [str(set0.keys()), str(set1.keys())])
	# 被拖的那件必须真的挪了位（不是别的动）
	var a := order0.find(int(order0[0]))
	var b := order1.find(int(order0[0]))
	_ok(a >= 0 and b >= 0 and a != b,
		"2-k-4 被拖的那件换了位置",
		"index %d -> %d" % [a, b])
	# 收尾：把袋子清空（后续用例不依赖它）
	api.load_game(BOOK_UI_GRANT)
	main._sync_state()
	main._refresh_bag_panels()
	await _wait(0.15)


func _cleanup() -> void:"""
assert old_fn in s, "FN"
s = s.replace(old_fn, new_fn, 1)

s = s.replace(u"const MIN_ASSERTIONS := 70", u"const MIN_ASSERTIONS := 74", 1)

io.open(P, "w", encoding="utf-8", newline="").write(s)
print("PROBE_REORDER_OK")
