extends SceneTree
## 完整拖拽**结果**验证：从袋子拖到书页上，到底摆上去了没有？
##
## 前两个脚本只证明"拖拽能启动"（`_drag` 非空、25/25 点都能按）。
## 用户看到的"拖不动"更可能是**松手之后什么都没发生**：
##   · `_finish_drag()` 走了摆放分支，但 C++ 说 `ok=false`（没铺书页 / 位置冲突）
##   · toast 一闪而过 → 玩家只看到"拖了一下又弹回来"
##
## 这个脚本带**真的书页**（铺满 30 格），拖到格盘中心，打印 C++ 的返回。

const GRANT := "res://_dbg_place_grant.json"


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
	await _wait(0.2)

	var doc := {
		"version": 1, "floor": 3, "px": 1, "py": 9, "fx": 0, "fy": -1,
		"hp": 1000, "max_hp": 1000, "atk": 10, "def": 10, "gold": 40,
		"exp": 0, "level": 1, "key_yellow": 9, "key_blue": 9, "key_red": 9,
		"victory": false, "boss_dead": false, "grid": [],
		# 铺满 30 格：每行一张 4 格长条 + 一张 2 格长条
		"pages": [
			{"shape": 4, "rot": 0, "x": 0, "y": 0}, {"shape": 1, "rot": 0, "x": 4, "y": 0},
			{"shape": 4, "rot": 0, "x": 0, "y": 1}, {"shape": 1, "rot": 0, "x": 4, "y": 1},
			{"shape": 4, "rot": 0, "x": 0, "y": 2}, {"shape": 1, "rot": 0, "x": 4, "y": 2},
			{"shape": 4, "rot": 0, "x": 0, "y": 3}, {"shape": 1, "rot": 0, "x": 4, "y": 3},
			{"shape": 4, "rot": 0, "x": 0, "y": 4}, {"shape": 1, "rot": 0, "x": 4, "y": 4},
		],
		"bag": [{"id": 6, "count": 1, "grade": 1}],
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
	print("PLACE 书页信息 pages=%d placements=%d stash=%d icons=%d" % [
		(book.get("_pages") as Array).size(),
		(book.get("_placements") as Array).size(),
		(book.get("_stash") as Array).size(),
		(book.get("_bag_icons") as Array).size()])
	var cards: Array = book.get("_bag_icons")
	if cards.is_empty():
		print("PLACE 没有图标")
		quit(1)
		return
	var card: Control = cards[0]
	var from: Vector2 = root.get_final_transform() * (card.global_position + card.size * 0.5)
	# 目标：书页格盘中心
	var page: Control = book.get("_page")
	var prect: Rect2 = book.get("_page_rect")
	var center_pp: Vector2 = page.global_position + prect.position + prect.size * 0.5
	var to: Vector2 = root.get_final_transform() * center_pp
	print("PLACE from=%s to=%s" % [from, to])

	_click(true, from)
	await _wait(0.05)
	print("PLACE press: drag=%s" % str(not (book.get("_drag") as Dictionary).is_empty()))
	# 分几步移动（真实拖拽要有 motion 事件，否则 _pointer 不更新）
	for i in range(8):
		var t := float(i + 1) / 8.0
		_motion(from.lerp(to, t))
		await _wait(0.04)
	print("PLACE 移动后 pointer=%s drag_over=%s drop_cell=%s" % [
		book.get("_pointer"), book.get("_drag_over"), book.get("_drop_cell")])
	_click(false, to)
	await _wait(0.4)

	var info: Dictionary = main._api.get_book_info()
	print("PLACE 松手后：placements=%d stash=%d toast=%s" % [
		(info.get("placements", []) as Array).size(),
		(info.get("stash", []) as Array).size(),
		book.get("_toast").text if book.get("_toast") != null else "?"])
	print("PLACE_RESULT=DONE")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(GRANT))
	quit()


func _click(pressed: bool, pos: Vector2) -> void:
	var mb := InputEventMouseButton.new()
	mb.button_index = MOUSE_BUTTON_LEFT
	mb.pressed = pressed
	mb.position = pos
	mb.global_position = pos
	root.push_input(mb)


func _motion(pos: Vector2) -> void:
	var mm := InputEventMouseMotion.new()
	mm.position = pos
	mm.global_position = pos
	mm.button_mask = MOUSE_BUTTON_MASK_LEFT
	root.push_input(mm)
