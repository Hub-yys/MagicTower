extends SceneTree
## 截 F1 实景，确认门后真的有两件东西。

const GRANT := "res://_f1.json"
const DOOR_POS := [Vector2i(1, 2), Vector2i(6, 2)]


func _wait(t: float) -> void:
	await create_timer(t).timeout


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var main: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await _wait(1.5)
	var api: Object = main.get("_api")
	api.call("set_monster_ai_enabled", false)
	var menu: Node = main.get_node_or_null("Overlays/MenuPanel")
	if menu != null:
		menu.call("close")
	main.call("_set_title_screen", false)
	await _wait(0.3)

	var f := FileAccess.open(GRANT, FileAccess.WRITE)
	f.store_string(JSON.stringify({
		"version": 2, "floor": 1, "px": 4, "py": 4, "fx": 0, "fy": -1,
		"hp": 1000, "max_hp": 1000, "atk": 10, "def": 10, "gold": 0,
		"exp": 0, "level": 1, "key_yellow": 2, "key_blue": 0, "key_red": 0,
		"victory": false, "boss_dead": false, "grid": [], "pages": [],
	}))
	f.close()
	api.load_game(GRANT)
	main.get_node("Board").refresh_all()
	main._sync_state()
	await _wait(0.6)

	for d in DOOR_POS:
		var ddx: int = d.x
		var ddy: int = d.y
		print("\n门 (%d,%d) 周围：" % [ddx, ddy])
		for y in range(maxi(0, ddy - 1), mini(11, ddy + 2)):
			var row := ""
			for x in range(maxi(0, ddx - 1), mini(11, ddx + 3)):
				var ti: Dictionary = api.call("get_tile_info", x, y)
				row += "(%d,%d)%s " % [x, y, String(ti.get("name", ""))]
			print("   " + row)

	await RenderingServer.frame_post_draw
	await RenderingServer.frame_post_draw
	root.get_viewport().get_texture().get_image().save_png("user://f1.png")
	print("SHOT_SAVED")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(GRANT))
	quit()
