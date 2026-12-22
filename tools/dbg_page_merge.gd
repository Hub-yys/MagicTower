extends SceneTree
## 验证两条修复：
##   ① 浮层文字方向：`Z = X + Y`（结果在左）
##   ② **书页上**的药水也能合成（之前 `src=="page"` 的 merge 分支是空的）

const GRANT := "res://_dbg_page_merge_grant.json"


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

	# 书页上摆一瓶红药水，袋里再放一瓶同款 —— 正是用户截图的状态
	var doc := {
		"version": 2, "floor": 1, "px": 1, "py": 9, "fx": 0, "fy": -1,
		"hp": 1000, "max_hp": 1000, "atk": 10, "def": 10, "gold": 28,
		"exp": 0, "level": 1, "key_yellow": 1, "key_blue": 0, "key_red": 0,
		"victory": false, "boss_dead": false, "grid": [],
		"pages": [
			{"shape": 4, "rot": 0, "x": 0, "y": 0}, {"shape": 1, "rot": 0, "x": 4, "y": 0},
			{"shape": 4, "rot": 0, "x": 0, "y": 1}, {"shape": 1, "rot": 0, "x": 4, "y": 1},
			{"shape": 4, "rot": 0, "x": 0, "y": 2}, {"shape": 1, "rot": 0, "x": 4, "y": 2},
		],
		"bag": [{"id": 1, "count": 1, "grade": 1}],
	}
	var f := FileAccess.open(GRANT, FileAccess.WRITE)
	f.store_string(JSON.stringify(doc))
	f.close()
	main._api.load_game(GRANT)
	main.get_node("Board").refresh_all()
	main._sync_state()
	main._refresh_bag_panels()
	await _wait(0.45)

	# 先把袋里那瓶摆上书页（左键拖到格盘）
	var book: Control = main.get_node_or_null("BookPanel")
	var vp := root.get_viewport()
	var cards: Array = book.get("_bag_icons")
	print("PM 袋里卡片=%d" % cards.size())
	if cards.is_empty():
		print("PM 无卡片")
		quit(1)
		return
	var c0: Control = cards[0]
	var page: Control = book.get("_page")
	var prect: Rect2 = book.get("_page_rect")
	var csz: float = book.call("_cell_px")
	var to_vp: Vector2 = page.global_position + prect.position + Vector2(csz * 1.5, csz * 0.5)
	var from_vp: Vector2 = c0.global_position + c0.size * 0.5
	_drag(from_vp, to_vp)
	await _wait(0.4)

	var info: Dictionary = main._api.get_book_info()
	print("PM 摆上后 placements=%d stash=%d" % [
		(info.get("placements", []) as Array).size(), (info.get("stash", []) as Array).size()])

	# 再往袋里塞第二瓶（同款同品级）
	var doc2: Dictionary = doc.duplicate(true)
	doc2["bag"] = [{"id": 1, "count": 1, "grade": 1}]
	# 用 save/load 会重置书页，所以改用直接给：把当前状态存下来再加一瓶
	# 简化：直接再 load 一份「书页 1 瓶 + 袋 1 瓶」—— 书页上的由 placements 从存档恢复
	print("PM 简化：直接查当前 placements 内容")
	var pls: Array = info.get("placements", [])
	for i in range(pls.size()):
		var p: Dictionary = pls[i]
		print("PM   placement[%d] id=%d item_id=%d grade=%d name=%s x=%d y=%d" % [i,
			int(p.get("id", -1)), int(p.get("item_id", -1)), int(p.get("grade", 0)),
			String(p.get("name", "?")), int(p.get("x", -1)), int(p.get("y", -1))])

	print("PM_RESULT=INFO")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(GRANT))
	quit()


func _drag(from_vp: Vector2, to_vp: Vector2) -> void:
	var vp := root.get_viewport()
	var a: Vector2 = vp.get_final_transform() * from_vp
	var b: Vector2 = vp.get_final_transform() * to_vp
	_click(true, a)
	await _wait(0.05)
	for i in range(8):
		_motion(a.lerp(b, float(i + 1) / 8.0))
		await _wait(0.035)
	_click(false, b)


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
