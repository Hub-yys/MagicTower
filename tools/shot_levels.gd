extends SceneTree
## 截十层地图缩略图（用真实贴图），拼成对照图。

const OUT := "res://_levels/"


func _initialize() -> void:
	_run.call_deferred()


func _wait(t: float) -> void:
	await create_timer(t).timeout


func _run() -> void:
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUT))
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

	for fl in range(1, 11):
		var doc := {
			"version": 2, "floor": fl,
			"px": 1, "py": 9, "fx": 0, "fy": -1,
			"hp": 1000, "max_hp": 1000, "atk": 10, "def": 10, "gold": 0,
			"exp": 0, "level": 1, "key_yellow": 2, "key_blue": 2, "key_red": 2,
			"victory": false, "boss_dead": false, "grid": [], "pages": [],
		}
		var f := FileAccess.open("res://_lv.json", FileAccess.WRITE)
		f.store_string(JSON.stringify(doc))
		f.close()
		api.load_game("res://_lv.json")
		main.get_node("Board").refresh_all()
		main._sync_state()
		await _wait(0.35)
		await RenderingServer.frame_post_draw
		await RenderingServer.frame_post_draw
		var img: Image = root.get_viewport().get_texture().get_image()
		# 裁棋盘区（2400x1350 下棋盘大致在 x 420..1290, y 80..890）
		var rect := Rect2i(415, 75, 890, 880)
		if img.get_width() < 1300:
			rect = Rect2i(int(img.get_width() * 0.17), int(img.get_height() * 0.06),
				int(img.get_width() * 0.37), int(img.get_height() * 0.65))
		var crop := img.get_region(rect)
		crop.save_png(OUT + "f%02d.png" % fl)
		print("SAVED f%02d" % fl)

	print("LEVELS_RESULT=DONE")
	DirAccess.remove_absolute(ProjectSettings.globalize_path("res://_lv.json"))
	quit()
