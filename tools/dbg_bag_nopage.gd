extends SceneTree
## 复现用户截图里的状态：**书页只覆盖 7 格**，拖到没有书页的格子上会怎样。
##
## 用户截图里右栏是 `书页 0 / 7 格`（不是 30），说明只铺了一两张页。
## 如果他把道具拖到**没铺页的格子**上，`can_place` 早就是 false（那边压暗了），
## 松手时 C++ 拒绝 → 道具弹回袋子 → 玩家看到的就是"拖不动"。
##
## 但还有另一种更糟的可能：`_drag` 顺利建立、影子跟着走，
## 松手却因为 `_drop_cell` 落在无页区而被拒 —— 全程没有任何视觉反馈说明原因
## （toast 一闪而过），读起来就是"完全拖不动"。

const GRANT := "res://_dbg_nopage_grant.json"


func _wait(t: float) -> void:
	await create_timer(t).timeout


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var main: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await _wait(1.5)
	(main._api as Object).call("set_monster_ai_enabled", false)
	var menu: Node = main.get_node_or_null("Overlays/MenuPanel")
	if menu != null:
		menu.call("close")
	main.call("_set_title_screen", false)
	await _wait(0.3)

	# 只铺一张 3 格长条 → 书页覆盖 3 格（模拟截图里"只有 7 格"的状态）
	var doc := {
		"version": 2, "floor": 1, "px": 1, "py": 9, "fx": 0, "fy": -1,
		"hp": 1000, "max_hp": 1000, "atk": 10, "def": 10, "gold": 0,
		"exp": 0, "level": 1, "key_yellow": 2, "key_blue": 0, "key_red": 0,
		"victory": false, "boss_dead": false, "grid": [],
		"pages": [{"shape": 3, "rot": 0, "x": 0, "y": 0}],
		"bag": [{"id": 1, "count": 1, "grade": 1}],
	}
	var f := FileAccess.open(GRANT, FileAccess.WRITE)
	f.store_string(JSON.stringify(doc))
	f.close()
	main._api.load_game(GRANT)
	main.get_node("Board").refresh_all()
	main._sync_state()
	main._refresh_bag_panels()
	await _wait(0.4)

	var book: Control = main.get_node_or_null("BookPanel")
	print("NOPAGE 页面信息=", main._api.get_book_info().get("page_cells", "?"),
		" used=", main._api.get_book_info().get("used_cells", "?"))
	var cards: Array = book.get("_bag_icons")
	if cards.is_empty():
		print("NOPAGE 没有图标")
		quit(1)
		return
	var card: Control = cards[0]
	print("NOPAGE 卡片 can_place 压暗？ modulate=%s" % card.modulate)

	# A) 拖到**有页**的格（左上）
	print("NOPAGE --- A 有页区 ---")
	await _drag_to(book, main, card, Vector2i(0, 0), "有页区 (0,0)")
	print("NOPAGE --- B 无页区 ---")
	main._api.load_game(GRANT)
	main.get_node("Board").refresh_all()
	main._sync_state()
	main._refresh_bag_panels()
	await _wait(0.4)
	cards = book.get("_bag_icons")
	print("NOPAGE B 前卡片数 = %d" % cards.size())
	if cards.size() > 0:
		await _drag_to(book, main, cards[0], Vector2i(5, 4), "无页区 (5,4)")

	print("NOPAGE_RESULT=DONE")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(GRANT))
	quit()


func _drag_to(book: Control, main: Node, card: Control, cell: Vector2i, tag: String) -> void:
	var from: Vector2 = card.global_position + card.size * 0.5
	var page: Control = book.get("_page")
	var prect: Rect2 = book.get("_page_rect")
	var c: float = book.call("_cell_px")
	var to_vp: Vector2 = page.global_position + prect.position \
		+ Vector2((float(cell.x) + 0.5) * c, (float(cell.y) + 0.5) * c)
	var vp := root.get_viewport()
	var from_w: Vector2 = vp.get_final_transform() * from
	var to_w: Vector2 = vp.get_final_transform() * to_vp
	_click(true, from_w)
	await _wait(0.06)
	var started: bool = not (book.get("_drag") as Dictionary).is_empty()
	for i in range(8):
		_motion(from_w.lerp(to_w, float(i + 1) / 8.0))
		await _wait(0.04)
	var over: String = String(book.get("_drag_over"))
	var hint: String = book.call("_drag_hint")
	var subtext: String = book.get("_sub").text if book.get("_sub") != null else "?"
	var dc: Vector2i = book.get("_drop_cell")
	_click(false, to_w)
	await _wait(0.35)
	var info: Dictionary = main._api.get_book_info()
	print("NOPAGE [%s] 提示='%s' 副标题='%s'" % [tag, hint, subtext])
	print("NOPAGE [%s] 起拖=%s drag_over=%s drop_cell=%s → placements=%d stash=%d toast='%s'"
		% [tag, str(started), over, str(dc),
			(info.get("placements", []) as Array).size(),
			(info.get("stash", []) as Array).size(),
			book.get("_toast").text if book.get("_toast") != null else "?"])


func _click(pressed: bool, pos: Vector2) -> void:
	var mb := InputEventMouseButton.new()
	mb.button_index = MOUSE_BUTTON_LEFT
	mb.pressed = pressed
	mb.position = pos
	mb.global_position = pos
	if pressed:
		mb.button_mask = MOUSE_BUTTON_MASK_LEFT
	Input.parse_input_event(mb)


func _motion(pos: Vector2) -> void:
	var mm := InputEventMouseMotion.new()
	mm.position = pos
	mm.global_position = pos
	mm.button_mask = MOUSE_BUTTON_MASK_LEFT
	Input.parse_input_event(mm)
