extends SceneTree
## 截 F2（含上下楼漩涡），确认图标已统一。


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

	var f := FileAccess.open("res://_v.json", FileAccess.WRITE)
	f.store_string(JSON.stringify({
		"version": 2, "floor": 2, "px": 4, "py": 5, "fx": 0, "fy": -1,
		"hp": 1000, "max_hp": 1000, "atk": 20, "def": 15, "gold": 30,
		"exp": 0, "level": 1, "key_yellow": 2, "key_blue": 0, "key_red": 0,
		"victory": false, "boss_dead": false, "grid": [], "pages": [],
	}))
	f.close()
	api.load_game("res://_v.json")
	main.get_node("Board").refresh_all()
	main._sync_state()
	await _wait(0.5)

	# 读一下上下楼的 sprite 名
	for y in range(11):
		for x in range(11):
			var ti: Dictionary = api.call("get_tile_info", x, y)
			var t := int(ti.get("type", -1))
			if t == 2 or t == 3:
				print("(%d,%d) type=%d sprite=%s name=%s" % [
					x, y, t, String(ti.get("sprite", "")), String(ti.get("name", ""))])

	await RenderingServer.frame_post_draw
	await RenderingServer.frame_post_draw
	root.get_viewport().get_texture().get_image().save_png("user://vortex.png")
	print("SHOT done")
	DirAccess.remove_absolute(ProjectSettings.globalize_path("res://_v.json"))
	quit()
