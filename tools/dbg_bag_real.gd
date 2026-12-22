extends SceneTree
## 用 **`Input.parse_input_event`（真实事件管线）** 而不是 `push_input` 复现拖拽。
##
## 前面三个脚本都用 `root.push_input()`，它直接进 viewport 的 GUI 分发，
## **绕过了 `Node._input()`** —— 而 `book_panel.gd` 的拖拽完全靠 `_input` 驱动：
##
## ```gdscript
## func _input(event):
##     if _drag.is_empty(): return
##     if event is InputEventMouseMotion:
##         _pointer = make_input_local(event).position
##         _update_drag()
## ```
##
## 也就是说：`_drag` 是在 GUI 路径里建立的，但**更新和结束只在 `_input` 里**。
## 只要 `_input` 收不到 motion，影子就永远不动、松手也走不到 `_finish_drag()`
## —— 玩家看到的就是"拖不动"。
##
## 这个脚本用 `Input.parse_input_event()`，它走的是真正的输入管线
## （先进 `Node._input`，再进 GUI），与真实鼠标一致。

const GRANT := "res://_dbg_real_grant.json"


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
		"version": 2, "floor": 3, "px": 1, "py": 9, "fx": 0, "fy": -1,
		"hp": 1000, "max_hp": 1000, "atk": 10, "def": 10, "gold": 40,
		"exp": 0, "level": 1, "key_yellow": 9, "key_blue": 9, "key_red": 9,
		"victory": false, "boss_dead": false, "grid": [],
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
	var cards: Array = book.get("_bag_icons")
	var card: Control = cards[0]
	var from: Vector2 = card.global_position + card.size * 0.5
	var page: Control = book.get("_page")
	var prect: Rect2 = book.get("_page_rect")
	var to: Vector2 = page.global_position + prect.position + prect.size * 0.5
	print("REAL from=%s to=%s" % [from, to])

	_real_click(true, from)
	await _wait(0.06)
	print("REAL press 后 drag 非空 = %s" % str(not (book.get("_drag") as Dictionary).is_empty()))

	for i in range(8):
		var t := float(i + 1) / 8.0
		_real_motion(from.lerp(to, t))
		await _wait(0.05)
	print("REAL 移动后 pointer=%s drag_over=%s drop_cell=%s" % [
		book.get("_pointer"), book.get("_drag_over"), book.get("_drop_cell")])
	_real_click(false, to)
	await _wait(0.4)
	var info: Dictionary = main._api.get_book_info()
	print("REAL 松手后 placements=%d stash=%d toast=%s" % [
		(info.get("placements", []) as Array).size(), (info.get("stash", []) as Array).size(),
		book.get("_toast").text if book.get("_toast") != null else "?"])
	print("REAL_RESULT=DONE")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(GRANT))
	quit()


func _real_click(pressed: bool, pos: Vector2) -> void:
	var mb := InputEventMouseButton.new()
	mb.button_index = MOUSE_BUTTON_LEFT
	mb.pressed = pressed
	mb.position = pos
	mb.global_position = pos
	if pressed:
		mb.button_mask = MOUSE_BUTTON_MASK_LEFT
	Input.parse_input_event(mb)


func _real_motion(pos: Vector2) -> void:
	var mm := InputEventMouseMotion.new()
	mm.position = pos
	mm.global_position = pos
	mm.button_mask = MOUSE_BUTTON_MASK_LEFT
	Input.parse_input_event(mm)
