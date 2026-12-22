extends SceneTree
## 检查 F1 每个格的 type / sprite / name，找出"宝石被画成钥匙"或反之的原因。

const GRANT := "res://_chk.json"


func _wait(t: float) -> void:
	await create_timer(t).timeout


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var main: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await _wait(1.5)
	var api: Object = main.get("_api")

	var f := FileAccess.open(GRANT, FileAccess.WRITE)
	f.store_string(JSON.stringify({
		"version": 2, "floor": 1, "px": 1, "py": 9, "fx": 0, "fy": -1,
		"hp": 1000, "max_hp": 1000, "atk": 10, "def": 10, "gold": 0,
		"exp": 0, "level": 1, "key_yellow": 0, "key_blue": 0, "key_red": 0,
		"victory": false, "boss_dead": false, "grid": [], "pages": [],
	}))
	f.close()
	api.load_game(GRANT)
	main.get_node("Board").refresh_all()
	await _wait(0.3)

	print("F1 逐格 type/sprite/name：")
	for y in range(1, 10):
		var line := ""
		for x in range(1, 10):
			var ti: Dictionary = api.call("get_tile_info", x, y)
			var t := int(ti.get("type", -1))
			var sp := String(ti.get("sprite", ""))
			line += "%2d:%-12s " % [t, sp]
		print("y=%d %s" % [y, line])

	print("\n关键几个格子：")
	for pt in [Vector2i(2, 1), Vector2i(3, 1), Vector2i(5, 1), Vector2i(8, 5)]:
		var ti2: Dictionary = api.call("get_tile_info", pt.x, pt.y)
		print("  (%d,%d) type=%d sprite=%s name=%s" % [
			pt.x, pt.y, int(ti2.get("type", -1)),
			String(ti2.get("sprite", "")), String(ti2.get("name", ""))])

	print("CHK_DONE")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(GRANT))
	quit()
