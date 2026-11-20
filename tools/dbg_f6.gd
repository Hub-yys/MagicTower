extends SceneTree
## 打印 F6 的 walkable 可达性 —— 直接看 autoplay 为什么说无路径。

const GRANT := "res://_f6probe.json"


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var main: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await create_timer(1.2).timeout
	var api: Object = main.get("_api")
	api.call("set_monster_ai_enabled", false)

	var doc := {
		"version": 1, "floor": 5,
		"px": 1, "py": 9, "fx": 0, "fy": -1,
		"hp": 5000, "max_hp": 5000, "atk": 100, "def": 50, "gold": 0,
		"exp": 0, "level": 1, "key_yellow": 9, "key_blue": 9, "key_red": 9,
		"victory": false, "boss_dead": false, "grid": [], "pages": [],
	}
	var f := FileAccess.open(GRANT, FileAccess.WRITE)
	f.store_string(JSON.stringify(doc))
	f.close()
	api.load_game(GRANT)
	main.get_node("Board").refresh_all()
	main._sync_state()
	await _wait(0.3)

	print("层=%d 玩家=%s" % [int(api.call("get_floor")), str(api.call("get_player_pos"))])

	# BFS：只走 walkable=true 的格子
	var start: Vector2i = api.call("get_player_pos")
	var seen := {start: true}
	var q: Array = [start]
	while not q.is_empty():
		var cur: Vector2i = q.pop_front()
		for d in [Vector2i(0, 1), Vector2i(1, 0), Vector2i(0, -1), Vector2i(-1, 0)]:
			var n: Vector2i = cur + d
			if n.x < 0 or n.y < 0 or n.x >= 11 or n.y >= 11 or seen.has(n):
				continue
			var ti: Dictionary = api.call("get_tile_info", n.x, n.y)
			if not bool(ti.get("walkable", false)):
				continue
			seen[n] = true
			q.append(n)

	print("walkable 可达 %d 格" % seen.size())
	var up := Vector2i(-1, -1)
	for y in range(11):
		for x in range(11):
			if int((api.call("get_tile_info", x, y) as Dictionary).get("type", -1)) == 2:
				up = Vector2i(x, y)
	print("上楼格 = %s  可达 = %s" % [str(up), str(seen.has(up))])

	print("\n地图（· = walkable 可达，其他原样）：")
	for y in range(11):
		var line := ""
		for x in range(11):
			var ti: Dictionary = api.call("get_tile_info", x, y)
			var t := int(ti.get("type", -1))
			var ch := "?"
			match t:
				0: ch = "."
				1: ch = "#"
				2: ch = "<"
				3: ch = ">"
				4: ch = "Y"
				5: ch = "B"
				6: ch = "R"
				7: ch = "y"
				8: ch = "b"
				9: ch = "r"
				10: ch = "p"
				11: ch = "P"
				12: ch = "g"
				13: ch = "G"
				14: ch = "$"
				15: ch = "M"
				16: ch = "N"
				17: ch = "S"
				18: ch = "A"
				19: ch = "D"
				20: ch = "E"
				21: ch = "C"
				22: ch = "W"
			if seen.has(Vector2i(x, y)) and t == 0:
				ch = "·"
			line += ch
		print("  %d %s" % [y, line])

	# 列出所有不可达的 key 块
	print("\n不可达但非墙的格子：")
	for y in range(11):
		for x in range(11):
			if seen.has(Vector2i(x, y)):
				continue
			var ti2: Dictionary = api.call("get_tile_info", x, y)
			var t2 := int(ti2.get("type", -1))
			if t2 == 1:
				continue
			print("  (%d,%d) type=%d walkable=%s name=%s" % [
				x, y, t2, str(ti2.get("walkable")), String(ti2.get("name", "?"))])

	print("F6PROBE=DONE")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(GRANT))
	quit()


func _wait(t: float) -> void:
	await create_timer(t).timeout
