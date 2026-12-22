extends SceneTree
## 精确复现用户截图：**3 瓶红药水**，拖第 3 瓶在袋内移动。
##
## 截图里的关键线索是那句提示「拖到书页上放下「红药水」」——
## `_drag_hint()` 只在 `_drag_over != "bag"` 且 `_drop_cell.x < 0` 时返回它。
## 也就是说：**指针在袋子里，但 `_bag_hit.has_point(_pointer)` 判成了 false**。
##
## 这个脚本把 `_bag_hit` / `_pointer` / `_box.position` / `_bag_area` 全打出来，
## 并在拖动过程中**逐帧**采样，看是哪一环对不上。

const GRANT := "res://_dbg_repro_grant.json"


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

	# 与用户截图一致：3 瓶红药水（各自独立一格）
	var doc := {
		"version": 2, "floor": 1, "px": 1, "py": 9, "fx": 0, "fy": -1,
		"hp": 1000, "max_hp": 1000, "atk": 10, "def": 10, "gold": 0,
		"exp": 0, "level": 1, "key_yellow": 2, "key_blue": 0, "key_red": 0,
		"victory": false, "boss_dead": false, "grid": [], "pages": [],
		"bag": [
			{"id": 1, "count": 1, "grade": 1},
			{"id": 1, "count": 1, "grade": 1},
			{"id": 1, "count": 1, "grade": 1},
		],
	}
	var f := FileAccess.open(GRANT, FileAccess.WRITE)
	f.store_string(JSON.stringify(doc))
	f.close()
	main._api.load_game(GRANT)
	main.get_node("Board").refresh_all()
	main._sync_state()
	main._refresh_bag_panels()
	await _wait(0.45)

	var book: Control = main.get_node_or_null("BookPanel")
	var vp := root.get_viewport()
	var cards: Array = book.get("_bag_icons")
	print("RP 卡片数=%d order=%s" % [cards.size(), str(book.get("_bag_order"))])
	if cards.size() < 3:
		print("RP 卡片不足，退出")
		quit(1)
		return

	var box: Control = book.get("_box")
	var area: Rect2 = book.get("_bag_area")
	var hit: Rect2 = book.get("_bag_hit")
	print("RP _box.position = %s   _box.size = %s" % [box.position, box.size])
	print("RP _bag_area(box局部) = %s" % area)
	print("RP _bag_hit(面板坐标) = %s" % hit)
	print("RP 推算：_box.position+area = %s" % (box.position + area.position))
	for i in range(cards.size()):
		var c: Control = cards[i]
		print("RP 卡片#%d pos(box)=%s  global=%s" % [i, c.position, c.global_position])

	# 拖第 3 张卡（截图里被红框圈住的那个位置）
	var src: Control = cards[2]
	var from_vp: Vector2 = src.global_position + src.size * 0.5
	var to_vp: Vector2 = from_vp + Vector2(0, src.size.y * 1.4)
	var from: Vector2 = vp.get_final_transform() * from_vp
	var to: Vector2 = vp.get_final_transform() * to_vp
	print("RP 拖动 from(视口)=%s to=%s" % [from_vp, to_vp])

	_click(true, from)
	await _wait(0.06)
	print("RP 按下后 drag 非空=%s" % str(not (book.get("_drag") as Dictionary).is_empty()))

	for i in range(6):
		var t := float(i + 1) / 6.0
		_motion(from.lerp(to, t))
		await _wait(0.05)
		var ptr: Vector2 = book.get("_pointer")
		var ov: String = book.get("_drag_over")
		print("RP   step%d pointer=%s over='%s' in_bag_hit=%s 提示='%s'" % [
			i, ptr, ov, str((book.get("_bag_hit") as Rect2).has_point(ptr)),
			book.call("_drag_hint")])

	_click(false, to)
	await _wait(0.35)
	print("RP 松手后 _bag_pos=%s" % str(book.get("_bag_pos")))
	var after: Array = book.get("_bag_icons")
	print("RP 松手后卡片位置：")
	for i in range(after.size()):
		print("RP   #%d pos(box)=%s" % [i, (after[i] as Control).position])
	var moved := not (book.get("_bag_pos") as Dictionary).is_empty()
	print("RP_RESULT=%s" % ("MOVED" if moved else "NO_MOVE"))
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


func _motion(pos: Vector2) -> void:
	var mm := InputEventMouseMotion.new()
	mm.position = pos
	mm.global_position = pos
	mm.button_mask = MOUSE_BUTTON_MASK_LEFT
	Input.parse_input_event(mm)
