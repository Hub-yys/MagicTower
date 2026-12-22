extends SceneTree
## 真实窗口 + **操作系统级鼠标事件**（`Input.warp_mouse` + 反射的 `InputEvent`）。
##
## 前面几版都还是"程序合成事件"，`push_input` 与 `parse_input_event` 都成功。
## 用户实测拖不动，说明差异在**真实窗口的输入路径**：
##   · 窗口模式下 `stretch/mode="canvas_items"` 会缩放视口，
##     `make_input_local()` 与 `get_final_transform()` 折算链更长；
##   · 而 `_input()` 拿到的 `event.position` 是**视口坐标**，
##     `make_input_local()` 用的是 `get_global_transform_with_canvas()`。两者
##     只要有一处不匹配，`_pointer` 就会错位 —— 表现为"影子不动 / 松手落不到格盘"。
##
## 这个脚本必须在**窗口模式**跑（不能 --headless），并且打印
## 视口尺寸 / stretch / 卡片位置 / `_pointer` 三者的关系。

const GRANT := "res://_dbg_win_grant.json"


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

	var vp := root.get_viewport()
	print("WIN 窗口模式 = %s" % DisplayServer.get_name())
	print("WIN viewport size = %s   visible_rect = %s" % [vp.get_visible_rect().size,
		vp.get_visible_rect()])
	print("WIN stretch: mode=%s scale=%.4f" % [
		ProjectSettings.get_setting("display/window/stretch/mode", "?"),
		vp.get_final_transform().get_scale().x])

	var book: Control = main.get_node_or_null("BookPanel")
	var cards: Array = book.get("_bag_icons")
	if cards.is_empty():
		print("WIN 没有图标")
		quit(1)
		return
	var card: Control = cards[0]
	print("WIN 卡片 global_rect = %s  rot=%.4f" % [card.get_global_rect(), card.rotation])
	# get_final_transform 是**视口坐标**；Input.warp_mouse 用的是**窗口坐标**
	# 两者在 stretch 模式下不等 —— 这里两个都算出来对比。
	var center_vp: Vector2 = card.global_position + card.size * 0.5
	var center_win: Vector2 = vp.get_final_transform() * center_vp
	print("WIN 卡片中心 视口坐标=%s  窗口坐标=%s  屏幕=%s" % [
		center_vp, center_win, DisplayServer.mouse_get_position()])

	# 直接用窗口坐标发事件（真实鼠标给的就是窗口坐标）
	_send_click(true, center_win)
	await _wait(0.06)
	print("WIN press 后 drag 非空 = %s" % str(not (book.get("_drag") as Dictionary).is_empty()))
	var page: Control = book.get("_page")
	var prect: Rect2 = book.get("_page_rect")
	var to_vp: Vector2 = page.global_position + prect.position + prect.size * 0.5
	var to_win: Vector2 = vp.get_final_transform() * to_vp
	for i in range(8):
		_send_motion(center_win.lerp(to_win, float(i + 1) / 8.0))
		await _wait(0.05)
	print("WIN 移动后 pointer=%s drag_over=%s drop_cell=%s" % [
		book.get("_pointer"), book.get("_drag_over"), book.get("_drop_cell")])
	_send_click(false, to_win)
	await _wait(0.4)
	var info: Dictionary = main._api.get_book_info()
	print("WIN 松手后 placements=%d stash=%d" % [
		(info.get("placements", []) as Array).size(), (info.get("stash", []) as Array).size()])
	print("WIN_RESULT=DONE")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(GRANT))
	quit()


func _send_click(pressed: bool, pos: Vector2) -> void:
	var mb := InputEventMouseButton.new()
	mb.button_index = MOUSE_BUTTON_LEFT
	mb.pressed = pressed
	mb.position = pos
	mb.global_position = pos
	if pressed:
		mb.button_mask = MOUSE_BUTTON_MASK_LEFT
	Input.parse_input_event(mb)


func _send_motion(pos: Vector2) -> void:
	var mm := InputEventMouseMotion.new()
	mm.position = pos
	mm.global_position = pos
	mm.button_mask = MOUSE_BUTTON_MASK_LEFT
	Input.parse_input_event(mm)
