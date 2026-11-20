extends SceneTree
## 直接验证 F1 哨兵 (8,1) 击杀后是否清空。

const GRANT := "res://_gf_grant.json"


func _initialize() -> void:
	_run.call_deferred()


func _wait(t: float) -> void:
	await create_timer(t).timeout


func _run() -> void:
	var main: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await _wait(1.2)
	var api: Object = main.get("_api")
	api.call("set_monster_ai_enabled", false)

	# 站到 (8,2)，面朝上打 (8,1)
	var doc := {
		"version": 1, "floor": 1,
		"px": 8, "py": 2, "fx": 0, "fy": -1,
		"hp": 1000, "max_hp": 1000, "atk": 200, "def": 50, "gold": 0,
		"exp": 0, "level": 1, "key_yellow": 0, "key_blue": 0, "key_red": 0,
		"victory": false, "boss_dead": false, "grid": [], "pages": [],
	}
	var f := FileAccess.open(GRANT, FileAccess.WRITE)
	f.store_string(JSON.stringify(doc))
	f.close()
	api.load_game(GRANT)
	main.get_node("Board").refresh_all()
	main._sync_state()
	await _wait(0.3)

	print("玩家 %s" % str(api.call("get_player_pos")))
	var before: Dictionary = api.call("get_tile_info", 8, 1)
	print("(8,1) 击杀前: type=%d walkable=%s name=%s" % [
		int(before.get("type", -1)), str(before.get("walkable")), String(before.get("name", ""))])
	var mv: Dictionary = api.call("get_monster_info", 8, 1)
	print("怪物信息: %s" % str(mv))

	api.call("face_to", 0, -1)
	var b: Dictionary = api.call("begin_combat")
	print("begin_combat -> type=%s ok=%s" % [String(b.get("type", "")), str(b.get("ok"))])
	var swings := 0
	while bool(api.call("is_in_combat")) and swings < 100:
		swings += 1
		api.call("combat_strike")
	print("挥刀 %d 次" % swings)
	var e: Dictionary = api.call("end_combat")
	print("end_combat -> type=%s killed=%s" % [String(e.get("type", "")), str(e.get("killed"))])

	var after: Dictionary = api.call("get_tile_info", 8, 1)
	print("(8,1) 击杀后: type=%d name=%s" % [
		int(after.get("type", -1)), String(after.get("name", ""))])
	print("HP=%d" % int((api.call("get_stats") as Dictionary).get("hp", 0)))
	print("GF_RESULT=%s" % ("PASS" if int(after.get("type", -1)) == 0 else "FAIL"))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(GRANT))
	quit()
