extends SceneTree
## 从每层的「下楼」出发，检查「上楼」是否真的可达。

const GRANT := "res://_st_grant.json"
const NEI := [Vector2i(0, -1), Vector2i(1, 0), Vector2i(0, 1), Vector2i(-1, 0)]


func _wait(t: float) -> void:
	await create_timer(t).timeout


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var main: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await _wait(1.5)
	var api: Object = main.get("_api")

	for fl in range(1, 11):
		var f := FileAccess.open(GRANT, FileAccess.WRITE)
		f.store_string(JSON.stringify({
			"version": 1, "floor": fl,
			"px": 1, "py": 9, "fx": 0, "fy": -1,
			"hp": 99999, "max_hp": 99999, "atk": 9999, "def": 9999, "gold": 0,
			"exp": 0, "level": 1, "key_yellow": 99, "key_blue": 99, "key_red": 99,
			"victory": false, "boss_dead": true, "grid": [], "pages": [],
		}))
		f.close()
		api.load_game(GRANT)
		await _wait(0.1)

		var grid := {}
		var start := Vector2i(-1, -1)
		var up := Vector2i(-1, -1)
		var dn := Vector2i(-1, -1)
		for y in range(11):
			for x in range(11):
				var t := int((api.call("get_tile_info", x, y) as Dictionary).get("type", -1))
				grid[Vector2i(x, y)] = t
				if t == 2:
					up = Vector2i(x, y)
				elif t == 3:
					dn = Vector2i(x, y)
				elif t == 0 and start == Vector2i(-1, -1):
					pass
		# 起点：F1 用出生点，其它层用下楼
		if fl == 1:
			var pp: Vector2i = api.call("get_player_pos")
			start = pp
		else:
			start = dn
		var seen := _bfs(grid, start, {})
		var ok := up != Vector2i(-1, -1) and seen.has(up)
		print("F%-2d 起点=%s 上楼=%s 可达=%s  (楼层已读=%d)" % [
			fl, str(start), str(up), "✓" if ok else "**不可达**",
			int(api.call("get_floor"))])

	print("STAIRS_CHECK=DONE")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(GRANT))
	quit()


func _bfs(grid: Dictionary, start: Vector2i, blocked: Dictionary) -> Dictionary:
	if start == Vector2i(-1, -1):
		return {}
	var seen := {start: true}
	var q: Array = [start]
	while not q.is_empty():
		var cur: Vector2i = q.pop_front()
		for d in NEI:
			var n: Vector2i = cur + d
			if n.x < 0 or n.y < 0 or n.x > 10 or n.y > 10:
				continue
			if seen.has(n) or blocked.has(n):
				continue
			if int(grid.get(n, 1)) == 1:
				continue
			seen[n] = true
			q.append(n)
	return seen
