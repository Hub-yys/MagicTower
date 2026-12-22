extends SceneTree
## 验证「门真的锁住东西」：把门换成墙后，房内内容是否不可达。
##
## ⚠️ 只读验证，不改地图文件。

const GRANT := "res://_door_grant.json"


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

	var total_doors := 0
	var real_doors := 0

	for fl in range(1, 11):
		var f := FileAccess.open(GRANT, FileAccess.WRITE)
		f.store_string(JSON.stringify({
			"version": 2, "floor": fl,
			"px": 1, "py": 9, "fx": 0, "fy": -1,
			"hp": 5000, "max_hp": 5000, "atk": 100, "def": 100, "gold": 0,
			"exp": 0, "level": 1, "key_yellow": 9, "key_blue": 9, "key_red": 9,
			"victory": false, "boss_dead": false, "grid": [], "pages": [],
		}))
		f.close()
		api.load_game(GRANT)
		main.get_node("Board").refresh_all()
		await _wait(0.12)

		# 找起点（楼梯/出生点）和门
		var start := Vector2i(-1, -1)
		var doors: Array = []
		var grid := {}
		for y in range(11):
			for x in range(11):
				var t := int((api.call("get_tile_info", x, y) as Dictionary).get("type", -1))
				grid[Vector2i(x, y)] = t
				if t == 2 or t == 3:
					if start == Vector2i(-1, -1):
						start = Vector2i(x, y)
				if t == 4 or t == 5 or t == 6:
					doors.append(Vector2i(x, y))
		if doors.is_empty() or start == Vector2i(-1, -1):
			print("F%-2d 无门或无起点" % fl)
			continue

		# 基准：所有门当"可过"（门是 type 4/5/6，视为可通过）
		var base := _bfs(grid, start, {})
		var real := 0
		for d in doors:
			# 把这扇门当墙
			var blocked := {d: true}
			var after := _bfs(grid, start, blocked)
			var lost := 0
			for k in base.keys():
				if not after.has(k):
					var t2 := int(grid.get(k, 1))
					if t2 != 1:
						lost += 1
			if lost > 0:
				real += 1
			print("F%-2d 门@%s 封住后不可达内容 %d 个 %s" % [
				fl, str(d), lost, "✓ 有效" if lost > 0 else "✗ 摆设"])
		total_doors += doors.size()
		real_doors += real

	print("\n合计：门 %d 扇，**有效 %d 扇**" % [total_doors, real_doors])
	print("DOOR_CHECK=%s" % ("PASS" if real_doors == total_doors and total_doors > 0 else "FAIL"))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(GRANT))
	quit()


func _bfs(grid: Dictionary, start: Vector2i, blocked: Dictionary) -> Dictionary:
	var seen := {start: true}
	var q: Array = [start]
	while not q.is_empty():
		var cur: Vector2i = q.pop_front()
		for d in [Vector2i(0, -1), Vector2i(1, 0), Vector2i(0, 1), Vector2i(-1, 0)]:
			var n: Vector2i = cur + d
			if n.x < 0 or n.y < 0 or n.x > 10 or n.y > 10:
				continue
			if seen.has(n) or blocked.has(n):
				continue
			var t := int(grid.get(n, 1))
			if t == 1:
				continue
			seen[n] = true
			q.append(n)
	return seen
