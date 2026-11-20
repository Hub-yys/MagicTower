# -*- coding: utf-8 -*-
"""第七十五改：补「书页上的药水点按钮能合成」断言。

## 为什么

用户：「明明道具都足够了，为什么点合成没反应？」

实测（`tools/dbg_pm2.gd`，书页 1 瓶 + 袋 1 瓶）：

```
PM 浮层 visible=true kind='merge'
PM 按钮 visible=true disabled=false text='合成'
PM 点击前 placements=1 grade=1
PM 点击后 placements=1 grade=1      ← 没变
```

两个原因叠在一起：

1. `_on_craft_action()` 的 `elif src == "page"` 分支**只处理 upgrade**，
   `merge` 落进空分支 —— 静默什么都不做；
2. 补了分支之后仍然失败：C++ `merge_book_item(bag_a, book_b, bag_c)`
   **要求 A 必须在背包里**，而我把书页下标塞进了 `bag_index_a`（传 -1），
   直接被 "目标位置没有东西" 拒掉。

## 断言

界面层：`_craft_action` 在 `src=="page"` 且 `kind=="merge"` 时**必须可见且可用**，
并且点下去 `placements[i].grade` 真的升一级。

⚠️ 这是**端到端**断言（右键 → 按钮 → 后端），不是只查函数返回值。
   上面两个 bug 都能让"函数返回 true"而画面不动。
"""
import io

P = "tools/verify_book_ui.gd"
s = io.open(P, encoding="utf-8").read()

old = u"""	# 收尾：把袋子清空（后续用例不依赖它）"""
new = u"""	# ★ 第七十五改：**书页上**的药水点「合成」按钮必须真的合成。
	#
	#   用户「明明道具都足够了，为什么点合成没反应」的真因有两条：
	#     ① `elif src == "page"` 分支只处理 upgrade，merge 落进空分支；
	#     ② C++ `merge_book_item(bag_a, book_b, bag_c)` 要求 **A 在背包里**，
	#        而书页那瓶必须走 `book_index_b`。
	#   任何一条复发，用户看到的都是"按钮能点、画面不动"。
	await _grant([], 1)
	var pm_doc := {
		"version": 1, "floor": 1, "px": 1, "py": 9, "fx": 0, "fy": -1,
		"hp": 1000, "max_hp": 1000, "atk": 10, "def": 10, "gold": 0,
		"exp": 0, "level": 1, "key_yellow": 2, "key_blue": 0, "key_red": 0,
		"victory": false, "boss_dead": false, "grid": [], "pages": _pages_full_area(),
		# 书页上摆一瓶红药水（id=7 是书页 id 空间里的红药水）
		"book": [{"id": 7, "x": 0, "y": 0, "grade": 1}],
		# 袋里再放一瓶同款同品级
		"bag": [{"id": 1, "count": 1, "grade": 1}],
	}
	var pmf := FileAccess.open(BOOK_UI_GRANT, FileAccess.WRITE)
	if pmf != null:
		pmf.store_string(JSON.stringify(pm_doc))
		pmf.close()
	api.load_game(BOOK_UI_GRANT)
	board.refresh_all()
	main._sync_state()
	main._refresh_bag_panels()
	await _wait(0.35)

	var pm_pl: Array = api.get_book_info().get("placements", [])
	_ok(pm_pl.size() == 1, "2-l-1 书页上摆了一瓶药水", "%d 件" % pm_pl.size())
	if pm_pl.size() != 1:
		_skipped += 3
		return
	var g_before := int((pm_pl[0] as Dictionary).get("grade", -1))

	# 右键书页上那瓶
	var p_view: Control = book.get("_page")
	var p_rect: Rect2 = book.get("_page_rect")
	var cell_px: float = book.call("_cell_px")
	_rclick(p_view.global_position + p_rect.position + Vector2(cell_px * 0.5, cell_px * 0.5))
	await _wait(0.30)
	var pm_box: Control = book.get("_craft_box")
	var pm_act: Button = book.get("_craft_action")
	_ok(pm_box != null and pm_box.visible
			and String(book.get("_craft_kind")) == "merge",
		"2-l-2 右键书页上的药水弹出**合成**浮层",
		"visible=%s kind=%s" % [str(pm_box.visible) if pm_box != null else "?",
			String(book.get("_craft_kind"))])
	_ok(pm_act != null and pm_act.visible and not pm_act.disabled,
		"2-l-3 「合成」按钮可见且可用（材料够）",
		"visible=%s disabled=%s" % [str(pm_act.visible) if pm_act != null else "?",
			str(pm_act.disabled) if pm_act != null else "?"])

	# 点按钮（真事件）
	if pm_act != null and pm_act.visible and not pm_act.disabled:
		var bp: Vector2 = pm_act.global_position + pm_act.size * 0.5
		var wbp := _win(bp)
		for pressed in [true, false]:
			var ev := InputEventMouseButton.new()
			ev.button_index = MOUSE_BUTTON_LEFT
			ev.pressed = pressed
			ev.position = wbp
			ev.global_position = wbp
			Input.parse_input_event(ev)
		await _wait(0.45)
		var pm_after: Array = api.get_book_info().get("placements", [])
		var g_after := int((pm_after[0] as Dictionary).get("grade", -1)) \
			if pm_after.size() > 0 else -1
		_ok(g_after > g_before,
			"2-l-4 点「合成」后书页上那瓶**真的升了一级**（不是静默失败）",
			"grade %d -> %d" % [g_before, g_after])

	# 收尾：把袋子清空（后续用例不依赖它）"""
assert old in s, "ANCHOR"
s = s.replace(old, new, 1)

s = s.replace(u"const MIN_ASSERTIONS := 74", u"const MIN_ASSERTIONS := 78", 1)

io.open(P, "w", encoding="utf-8", newline="").write(s)
print("PATCH_PAGEMERGE_PROBE_OK")
