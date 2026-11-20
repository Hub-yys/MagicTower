extends SceneTree
## 直接验证 NPC 奖励：把玩家**传送到 NPC 旁边**再 interact。
##
## 关键：`interact()` 只作用于**玩家面前那一格**（`m_px + m_fx`）。
## 所以必须先让玩家站在 NPC 相邻格、朝向它。

const GRANT := "res://_npc_grant.json"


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

	var tested := 0
	for fl in [1, 2, 4, 5, 8]:
		# 先读一遍地图找 NPC 坐标
		var f := FileAccess.open(GRANT, FileAccess.WRITE)
		f.store_string(JSON.stringify({
			"version": 1, "floor": fl,
			"px": 1, "py": 9, "fx": 0, "fy": -1,
			"hp": 500, "max_hp": 1000, "atk": 10, "def": 10, "gold": 0,
			"exp": 0, "level": 1, "key_yellow": 0, "key_blue": 0, "key_red": 0,
			"victory": false, "boss_dead": false, "grid": [], "pages": [],
		}))
		f.close()
		api.load_game(GRANT)
		main.get_node("Board").refresh_all()
		await _wait(0.15)

		var npc := Vector2i(-1, -1)
		for y in range(11):
			for x in range(11):
				if int((api.call("get_tile_info", x, y) as Dictionary).get("type", -1)) == 16:
					npc = Vector2i(x, y)
					break
			if npc.x >= 0:
				break
		if npc == Vector2i(-1, -1):
			print("F%-2d 没有 NPC" % fl)
			continue

		# 找一个相邻的可站立格
		var stand := Vector2i(-1, -1)
		var facing := Vector2i.ZERO
		for d in [Vector2i(0, 1), Vector2i(0, -1), Vector2i(1, 0), Vector2i(-1, 0)]:
			var c: Vector2i = npc + d
			if int((api.call("get_tile_info", c.x, c.y) as Dictionary).get("type", 1)) == 0:
				stand = c
				facing = -d
				break
		if stand == Vector2i(-1, -1):
			print("F%-2d NPC@%s 四周没有空地" % [fl, str(npc)])
			continue

		# 重新 load，把玩家直接放到 stand
		var f2 := FileAccess.open(GRANT, FileAccess.WRITE)
		f2.store_string(JSON.stringify({
			"version": 1, "floor": fl,
			"px": stand.x, "py": stand.y, "fx": facing.x, "fy": facing.y,
			"hp": 500, "max_hp": 1000, "atk": 10, "def": 10, "gold": 0,
			"exp": 0, "level": 1, "key_yellow": 0, "key_blue": 0, "key_red": 0,
			"victory": false, "boss_dead": false, "grid": [], "pages": [],
		}))
		f2.close()
		api.load_game(GRANT)
		main.get_node("Board").refresh_all()
		main._sync_state()
		await _wait(0.15)

		print("\nF%-2d NPC@%s 玩家@%s 朝向%s" % [fl, str(npc), str(stand), str(facing)])
		var st0: Dictionary = api.call("get_stats")
		print("  撞前：hp=%d/%d atk=%d def=%d gold=%d 钥=%d/%d/%d" % [
			int(st0.get("hp", 0)), int(st0.get("max_hp", 0)),
			int(st0.get("atk", 0)), int(st0.get("def", 0)), int(st0.get("gold", 0)),
			int(st0.get("key_yellow", 0)), int(st0.get("key_blue", 0)),
			int(st0.get("key_red", 0))])

		var r: Dictionary = api.call("interact")
		var st1: Dictionary = api.call("get_stats")
		print("  interact type=%s reward=%s" % [
			String(r.get("type", "")), String(r.get("reward", ""))])
		print("  撞后：hp=%d/%d atk=%d def=%d gold=%d 钥=%d/%d/%d" % [
			int(st1.get("hp", 0)), int(st1.get("max_hp", 0)),
			int(st1.get("atk", 0)), int(st1.get("def", 0)), int(st1.get("gold", 0)),
			int(st1.get("key_yellow", 0)), int(st1.get("key_blue", 0)),
			int(st1.get("key_red", 0))])
		var ti: Dictionary = api.call("get_tile_info", npc.x, npc.y)
		print("  NPC 现在 type=%d（0=已消失）" % int(ti.get("type", -1)))
		tested += 1

	print("\nNPC_TEST=%d 层已验" % tested)
	DirAccess.remove_absolute(ProjectSettings.globalize_path(GRANT))
	quit()
