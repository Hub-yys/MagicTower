extends SceneTree
## 验证「拖第 2 瓶不会移动第 1 瓶」。
##
## 两瓶同款红药水摊成 2 张卡（同 bag_index、sub=0/1）。
## 拖**第 2 张**到空处，断言：
##   · `_bag_pos` 里出现的是 (bag_index, 1)，不是 (bag_index, 0)
##   · 第 1 张卡位置**不动**，第 2 张动

const GRANT := "res://_dbg_sub_grant.json"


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

	# 一格红药水 ×2 → 摊 2 张卡（同 bag_index）
	var doc := {
		"version": 2, "floor": 1, "px": 1, "py": 9, "fx": 0, "fy": -1,
		"hp": 1000, "max_hp": 1000, "atk": 10, "def": 10, "gold": 0,
		"exp": 0, "level": 1, "key_yellow": 2, "key_blue": 0, "key_red": 0,
		"victory": false, "boss_dead": false, "grid": [], "pages": [],
		"bag": [{"id": 1, "count": 2, "grade": 1}],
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
	print("SUB 卡片数=%d" % cards.size())
	for i in range(cards.size()):
		var c: Control = cards[i]
		print("SUB   #%d bag_index=%d sub=%d pos=%s" % [i,
			int(c.get_meta("bag_index", -1)), int(c.get_meta("bag_sub", -1)), c.position])
	if cards.size() < 2:
		print("SUB 卡片不足")
		quit(1)
		return

	var p0_before: Vector2 = (cards[0] as Control).position
	var p1_before: Vector2 = (cards[1] as Control).position
	var second: Control = cards[1]
	var from_vp: Vector2 = second.global_position + second.size * 0.5
	var to_vp: Vector2 = from_vp + Vector2(0, second.size.y * 1.5)
	var from: Vector2 = vp.get_final_transform() * from_vp
	var to: Vector2 = vp.get_final_transform() * to_vp

	_click(true, from)
	await _wait(0.07)
	for i in range(8):
		_motion(from.lerp(to, float(i + 1) / 8.0))
		await _wait(0.04)
	_click(false, to)
	await _wait(0.4)

	print("SUB _bag_pos=%s" % str(book.get("_bag_pos")))
	var after: Array = book.get("_bag_icons")
	var p0_after: Vector2 = (after[0] as Control).position
	var p1_after: Vector2 = (after[1] as Control).position
	print("SUB 卡片#0 %s -> %s  (动了吗: %s)" % [p0_before, p0_after,
		str(p0_before.distance_to(p0_after) > 4.0)])
	print("SUB 卡片#1 %s -> %s  (动了吗: %s)" % [p1_before, p1_after,
		str(p1_before.distance_to(p1_after) > 4.0)])
	var ok: bool = p0_before.distance_to(p0_after) < 4.0 and p1_before.distance_to(p1_after) > 4.0
	print("SUB_RESULT=%s" % ("OK 只动了第2张" if ok else "BAD"))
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
