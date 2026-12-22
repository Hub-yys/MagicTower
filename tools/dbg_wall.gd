extends SceneTree
## 验证暗墙：**不移动**，只看初始状态 + 一次定向撞击。

const GRANT := "res://_wall2_grant.json"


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

	# F7 的暗墙在 (6,8)。把玩家放到 (6,9)（正下方），朝向朝上。
	var doc := {
		"version": 2, "floor": 7,
		"px": 6, "py": 9, "fx": 0, "fy": -1,
		"hp": 1000, "max_hp": 1000, "atk": 10, "def": 10, "gold": 0,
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

	print("层=%d  玩家=%s" % [int(api.call("get_floor")), str(api.call("get_player_pos"))])

	# 找暗墙（不移动）
	var found := Vector2i(-1, -1)
	for y in range(11):
		for x in range(11):
			var info: Dictionary = api.call("get_tile_info", x, y)
			if int(info.get("type", -1)) == 22:
				found = Vector2i(x, y)
	print("暗墙位置：%s" % str(found))

	var real_wall: Dictionary = api.call("get_tile_info", 0, 0)
	print("真墙  ：type=%d sprite=%s" % [int(real_wall.get("type", -1)),
		String(real_wall.get("sprite", ""))])

	if found == Vector2i(-1, -1):
		print("WALL_TEST=FAIL 这一层没有暗墙（解析或地图有问题）")
		quit(1)
		return

	var fw: Dictionary = api.call("get_tile_info", found.x, found.y)
	print("暗墙格：type=%d sprite=%s name=%s" % [int(fw.get("type", -1)),
		String(fw.get("sprite", "")), String(fw.get("name", ""))])
	var same_sprite := String(fw.get("sprite", "")) == String(real_wall.get("sprite", ""))
	print("视觉与真墙相同：%s" % str(same_sprite))

	# 把玩家挪到暗墙正下方再撞（不依赖之前的位置）
	var below := found + Vector2i(0, 1)
	print("玩家现在 %s，暗墙下方是 %s" % [str(api.call("get_player_pos")), str(below)])
	# 先走到底下（若已在那就不用动）
	for _i in range(20):
		var cur: Vector2i = api.call("get_player_pos")
		if cur == below:
			break
		var dx := signi(below.x - cur.x)
		var dy := signi(below.y - cur.y)
		var moved := false
		for d in [Vector2i(dx, 0), Vector2i(0, dy), Vector2i(0, 1), Vector2i(1, 0)]:
			if d == Vector2i.ZERO:
				continue
			var rr: Dictionary = api.call("try_move", d.x, d.y)
			if bool(rr.get("ok", false)) and api.call("get_player_pos") != cur:
				moved = true
				break
		if not moved:
			break
	print("走到 %s" % str(api.call("get_player_pos")))

	var before_type := int((api.call("get_tile_info", found.x, found.y) as Dictionary).get("type", -1))
	var r: Dictionary = api.call("try_move", 0, -1)
	print("撞 -> type=%s ok=%s" % [String(r.get("type", "")), str(r.get("ok"))])
	var after_type := int((api.call("get_tile_info", found.x, found.y) as Dictionary).get("type", -1))
	print("暗墙格 %d -> %d（22=暗墙，0=已破除）" % [before_type, after_type])
	print("WALL_TEST=%s" % ("PASS" if before_type == 22 and after_type == 0 else "FAIL"))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(GRANT))
	quit()
