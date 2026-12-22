extends SceneTree

const GRANT_SAVE := "res://_tmp_book_grant.json"


func _wait(t: float) -> void:
	await create_timer(t).timeout


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var main: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await _wait(1.4)

	var api = main._api
	var board = main.get_node("Board")
	var book: Control = main.get_node_or_null("BookPanel")
	api.set_monster_ai_enabled(false)
	var menu: Node = main.get_node_or_null("Overlays/MenuPanel")
	if menu != null:
		menu.call("close")
	main.call("_set_title_screen", false)

	var doc := {
		"version": 2, "floor": 3,
		"px": 1, "py": 9, "fx": 0, "fy": -1,
		"hp": 1000, "max_hp": 1000, "atk": 10, "def": 10,
		"gold": 40, "exp": 0, "level": 1,
		"key_yellow": 9, "key_blue": 9, "key_red": 9,
		"victory": false, "boss_dead": false, "grid": [],
		"pages": [
			{"shape": 5, "rot": 0, "x": 0, "y": 0},
			{"shape": 2, "rot": 0, "x": 2, "y": 0},
			{"shape": 1, "rot": 1, "x": 5, "y": 0},
			{"shape": 3, "rot": 0, "x": 2, "y": 1},
			{"shape": 7, "rot": 0, "x": 0, "y": 2},
			{"shape": 6, "rot": 0, "x": 2, "y": 3},
		],
		"bag": [
			{"id": 6, "count": 1},
			{"id": 7, "count": 1},
			{"id": 4, "count": 2},
			{"id": 5, "count": 1},
			{"id": 1, "count": 3},
			{"id": 3, "count": 1},
		],
	}
	var f := FileAccess.open(GRANT_SAVE, FileAccess.WRITE)
	f.store_string(JSON.stringify(doc))
	f.close()
	print("load_game -> ", api.load_game(GRANT_SAVE))
	board.refresh_all()
	main._sync_state()
	main._refresh_bag_panels()
	await _wait(0.5)

	print("place sword -> ", api.place_book_item(1, 0, 0).get("ok"))
	print("place gem_r -> ", api.place_book_item(5, 1, 0).get("ok"))
	print("place gem_b -> ", api.place_book_item(6, 3, 0).get("ok"))
	print("place pot_r -> ", api.place_book_item(7, 2, 1).get("ok"))
	print("place elixir -> ", api.place_book_item(9, 5, 0).get("ok"))
	main._refresh_bag_panels()
	await _wait(0.4)
	await _shot("_shot_book_page_idle.png")

	var c: float = book._cell_px()
	_move(book._page.global_position + book._page_rect.position + Vector2(2.5 * c, 1.5 * c))
	await _wait(0.35)
	await _shot("_shot_book_page_hover.png")

	var card: Control = book._bag_icons[2]
	var cpos: Vector2 = card.global_position + card.size * 0.5
	_drag(cpos, book._page.global_position + book._page_rect.position + Vector2(1.5 * c, 1.5 * c))
	await _wait(0.35)
	await _shot("_shot_book_page_drag.png")

	if FileAccess.file_exists(GRANT_SAVE):
		DirAccess.remove_absolute(ProjectSettings.globalize_path(GRANT_SAVE))
	quit()


func _shot(name: String) -> void:
	var img: Image = root.get_viewport().get_texture().get_image()
	img.save_png("res://" + name)
	print("SHOT=", name, "  ", img.get_width(), "x", img.get_height())


func _win(pos: Vector2) -> Vector2:
	return root.get_final_transform() * pos


func _move(pos: Vector2) -> void:
	var w := _win(pos)
	var m := InputEventMouseMotion.new()
	m.position = w
	m.global_position = w
	root.push_input(m)


func _drag(from: Vector2, to: Vector2) -> void:
	var w0 := _win(from)
	var press := InputEventMouseButton.new()
	press.button_index = MOUSE_BUTTON_LEFT
	press.pressed = true
	press.position = w0
	press.global_position = w0
	root.push_input(press)
	for i in range(1, 7):
		_move(from.lerp(to, float(i) / 6.0))
