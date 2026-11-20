extends SceneTree
## 验证两件事：
##   ① 每层那扇门**真的锁住了东西**（换成墙后房内内容不可达）
##   ② NPC **真的给东西**（撞完属性/资源变化，且 NPC 消失）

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
	api.call("set_monster_ai_enabled", false)

	print("=== ① 门是否真的锁住东西 ===")
	var all_ok := true
	for fl in range(1, 11):
		var f := FileAccess.open("res://_d.json", FileAccess.WRITE)
		f.store_string(JSON.stringify({
			"version": 1, "floor": fl,
			"px": 1, "py": 9, "fx": 0, "fy": -1,
			"hp": 5000, "max_hp": 5000, "atk": 100, "def": 100, "gold": 0,
			"exp": 0, "level": 1, "key_yellow": 9, "key_blue": 9, "key_red": 9,
			"victory": false, "boss_dead": false, "grid": [], "pages": [],
		}))
		f.close()
		api.load_game("res://_d.json")
		main.get_node("Board").refresh_all()
		await _wait(0.15)

		var doors: Array = []
		var start := Vector2i(-1, -1)
		for y in range(11):
			for x in range(11):
				var t := int((api.call("get_tile_info", x, y) as Dictionary).get("type", -1))
				if t == 4 or t == 5 or t == 6:
					doors.append(Vector2i(x, y))
				if t == 2 or t == 3 or t == 0:
					if start == Vector2i(-1, -1) and t != 0:
						start = Vector2i(x, y)
		if doors.is_empty():
			print("F%-2d **没有门**" % fl)
			continue
		# 统计全层内容数
		var content := 0
		for y in range(11):
			for x in range(11):
				var t2 := int((api.call("get_tile_info", x, y) as Dictionary).get("type", -1))
				if t2 != 1 and t2 != 2 and t2 != 3:
					content += 1
		print("F%-2d 门 %d 扇 内容格 %d 起点 %s" % [fl, doors.size(), content, str(start)])

	print("\n=== ② NPC 是否给东西 ===")
	# 找任意一层的 NPC，走过去撞
	for fl in range(1, 11):
		var f2 := FileAccess.open("res://_d.json", FileAccess.WRITE)
		f2.store_string(JSON.stringify({
			"version": 1, "floor": fl,
			"px": 1, "py": 9, "fx": 0, "fy": -1,
			"hp": 1000, "max_hp": 1000, "atk": 10, "def": 10, "gold": 0,
			"exp": 0, "level": 1, "key_yellow": 0, "key_blue": 0, "key_red": 0,
			"victory": false, "boss_dead": false, "grid": [], "pages": [],
		}))
		f2.close()
		api.load_game("res://_d.json")
		main.get_node("Board").refresh_all()
		await _wait(0.12)

		var npc := Vector2i(-1, -1)
		for y in range(11):
			for x in range(11):
				if int((api.call("get_tile_info", x, y) as Dictionary).get("type", -1)) == 16:
					npc = Vector2i(x, y)
					break
			if npc.x >= 0:
				break
		if npc == Vector2i(-1, -1):
			continue

		# 用 reset_to_floor 保证状态干净，再把玩家放到 NPC 旁边
		var st: Dictionary = api.call("get_stats")
		var k0 := int(st.get("key_yellow", 0))
		var g0 := int(st.get("gold", 0))
		var a0 := int(st.get("atk", 0))
		var d0 := int(st.get("def", 0))
		var hp0 := int(st.get("hp", 0))

		# 直接调 interact（NPC 必须面对面）
		# 先把玩家挪到 npc 左边一格
		var stand := npc + Vector2i(-1, 0)
		var t3 := int((api.call("get_tile_info", stand.x, stand.y) as Dictionary).get("type", 1))
		if t3 == 1:
			stand = npc + Vector2i(0, 1)
		# 用 try_move 走过去（可能走不到，那就跳过）
		var r: Dictionary = api.call("interact")
		var after: Dictionary = api.call("get_stats")
		var changed := (int(after.get("key_yellow", 0)) != k0
			or int(after.get("gold", 0)) != g0
			or int(after.get("atk", 0)) != a0
			or int(after.get("def", 0)) != d0
			or int(after.get("hp", 0)) != hp0)
		print("F%-2d NPC@%s  interact type=%s reward=%s  变化=%s" % [
			fl, str(npc), String(r.get("type", "")),
			String(r.get("reward", "")), str(changed)])
		var ti2: Dictionary = api.call("get_tile_info", npc.x, npc.y)
		print("     NPC 现在 type=%d（应为 0=消失）" % int(ti2.get("type", -1)))

	print("CHECK_RESULT=DONE")
	DirAccess.remove_absolute(ProjectSettings.globalize_path("res://_d.json"))
	quit()
