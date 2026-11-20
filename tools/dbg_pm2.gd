extends SceneTree
## 验证：① 浮层方向 `Z = X + Y`（结果在左）② **书页上**的药水也能合成。
##
## 存档直接构造「书页上 1 瓶 + 袋里 1 瓶」——正是用户截图的状态。

const GRANT := "res://_dbg_pm2_grant.json"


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

	var doc := {
		"version": 1, "floor": 1, "px": 1, "py": 9, "fx": 0, "fy": -1,
		"hp": 1000, "max_hp": 1000, "atk": 10, "def": 10, "gold": 28,
		"exp": 0, "level": 1, "key_yellow": 1, "key_blue": 0, "key_red": 0,
		"victory": false, "boss_dead": false, "grid": [],
		"pages": [
			{"shape": 4, "rot": 0, "x": 0, "y": 0}, {"shape": 1, "rot": 0, "x": 4, "y": 0},
			{"shape": 4, "rot": 0, "x": 0, "y": 1}, {"shape": 1, "rot": 0, "x": 4, "y": 1},
			{"shape": 4, "rot": 0, "x": 0, "y": 2}, {"shape": 1, "rot": 0, "x": 4, "y": 2},
		],
		# 书页上那件：placements 由存档的 book 字段恢复（键名见 load_game）
		"book": [{"id": 7, "x": 0, "y": 0, "grade": 1}],
		"bag": [{"id": 1, "count": 1, "grade": 1}],
	}
	var f := FileAccess.open(GRANT, FileAccess.WRITE)
	f.store_string(JSON.stringify(doc))
	f.close()
	print("PM load -> %s" % str(main._api.load_game(GRANT)))
	main.get_node("Board").refresh_all()
	main._sync_state()
	main._refresh_bag_panels()
	await _wait(0.45)

	var book: Control = main.get_node_or_null("BookPanel")
	var info: Dictionary = main._api.get_book_info()
	var pls: Array = info.get("placements", [])
	print("PM placements=%d stash=%d" % [pls.size(),
		(info.get("stash", []) as Array).size()])
	for i in range(pls.size()):
		var p: Dictionary = pls[i]
		print("PM   pl[%d] id=%d item_id=%d grade=%d name=%s" % [i,
			int(p.get("id", -1)), int(p.get("item_id", -1)),
			int(p.get("grade", 0)), String(p.get("name", "?"))])
	if pls.is_empty():
		print("PM 书页上没有东西，改用拖拽方式摆放")
		print("PM_RESULT=SKIP")
		DirAccess.remove_absolute(ProjectSettings.globalize_path(GRANT))
		quit()
		return

	# 右键书页上那瓶
	var page: Control = book.get("_page")
	var prect: Rect2 = book.get("_page_rect")
	var csz: float = book.call("_cell_px")
	var target_vp: Vector2 = page.global_position + prect.position + Vector2(csz * 0.5, csz * 0.5)
	_rclick(target_vp)
	await _wait(0.35)
	print("PM 浮层 visible=%s kind='%s'" % [
		str((book.get("_craft_box") as Control).visible), book.get("_craft_kind")])
	var act: Button = book.get("_craft_action")
	print("PM 按钮 visible=%s disabled=%s text='%s'" % [
		str(act.visible), str(act.disabled), act.text])

	var before: Array = main._api.get_book_info().get("placements", [])
	var before_g := int((before[0] as Dictionary).get("grade", -1)) if before.size() > 0 else -1
	print("PM 点击前 placements=%d grade=%d" % [before.size(), before_g])

	# 点按钮
	var vp := root.get_viewport()
	var bp: Vector2 = vp.get_final_transform() * (act.global_position + act.size * 0.5)
	_click(true, bp)
	await _wait(0.08)
	_click(false, bp)
	await _wait(0.5)

	var after: Array = main._api.get_book_info().get("placements", [])
	var after_g := int((after[0] as Dictionary).get("grade", -1)) if after.size() > 0 else -1
	print("PM 点击后 placements=%d grade=%d" % [after.size(), after_g])
	print("PM_RESULT=%s" % ("MERGED" if after_g > before_g else "NO_CHANGE"))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(GRANT))
	quit()


func _click(pressed: bool, pos: Vector2) -> void:
	var mb := InputEventMouseButton.new()
	mb.button_index = MOUSE_BUTTON_LEFT
	mb.pressed = pressed
	mb.position = pos
	mb.global_position = pos
	if pressed:
		mb.button_mask = MOUSE_BUTTON_MASK_LEFT
	Input.parse_input_event(mb)


func _rclick(pos: Vector2) -> void:
	var w := root.get_viewport().get_final_transform() * pos
	for pressed in [true, false]:
		var e := InputEventMouseButton.new()
		e.button_index = MOUSE_BUTTON_RIGHT
		e.pressed = pressed
		e.position = w
		e.global_position = w
		Input.parse_input_event(e)
