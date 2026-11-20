extends SceneTree
## 截「拖拽中」的样子：验证影子没有色块、道具可自由摆放。
##
## 三张：
##   user://drag_dragging.png  拖动中的瞬态（看影子长什么样）
##   user://drag_after.png     松手后（道具停在新位置）
##   user://drag_full.png      整块右栏

const GRANT := "res://_shot_drag2_grant.json"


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
	await _shot("drag_before.png")

	# 拖第 3 瓶到下方空处，**按住不放**截图
	var src: Control = cards[2]
	var from_vp: Vector2 = src.global_position + src.size * 0.5
	var to_vp: Vector2 = from_vp + Vector2(0, src.size.y * 1.55)
	var from: Vector2 = vp.get_final_transform() * from_vp
	var to: Vector2 = vp.get_final_transform() * to_vp

	_click(true, from)
	await _wait(0.07)
	for i in range(6):
		_motion(from.lerp(to, float(i + 1) / 6.0))
		await _wait(0.05)
	print("SDRAG 拖动中 提示='%s'" % book.call("_drag_hint"))
	await _shot("drag_dragging.png")
	_click(false, to)
	await _wait(0.35)
	await _shot("drag_after.png")
	print("SDRAG 松手后 _bag_pos=%s" % str(book.get("_bag_pos")))
	print("SDRAG_RESULT=DONE")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(GRANT))
	quit()


func _shot(name: String) -> void:
	await RenderingServer.frame_post_draw
	await RenderingServer.frame_post_draw
	root.get_viewport().get_texture().get_image().save_png("user://" + name)
	print("SDRAG 存图 ", name)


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
