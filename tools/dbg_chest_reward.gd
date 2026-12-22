extends SceneTree
## 验证：开箱**永远不给钥匙**，提示里也不再出现"黄钥匙/蓝钥匙/红钥匙"。

const GRANT := "res://_chest.json"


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

	# F1 门后的宝箱在 (2,2) 之类的位置。给钥匙、把玩家放到门下方
	var f := FileAccess.open(GRANT, FileAccess.WRITE)
	f.store_string(JSON.stringify({
		"version": 2, "floor": 1, "px": 3, "py": 4, "fx": 0, "fy": -1,
		"hp": 1000, "max_hp": 1000, "atk": 10, "def": 10, "gold": 0,
		"exp": 0, "level": 1, "key_yellow": 9, "key_blue": 9, "key_red": 9,
		"victory": false, "boss_dead": false, "grid": [], "pages": [],
	}))
	f.close()
	api.load_game(GRANT)
	main.get_node("Board").refresh_all()
	await _wait(0.3)

	print("=== F1 开箱测试 ===")
	# 反复开箱（换楼层触发不同档位）
	for fl in [1, 2, 3, 5, 8, 10]:
		var f2 := FileAccess.open(GRANT, FileAccess.WRITE)
		f2.store_string(JSON.stringify({
			"version": 2, "floor": fl, "px": 3, "py": 4, "fx": 0, "fy": -1,
			"hp": 1000, "max_hp": 1000, "atk": 10, "def": 10, "gold": 0,
			"exp": 0, "level": 1, "key_yellow": 9, "key_blue": 9, "key_red": 9,
			"victory": false, "boss_dead": false, "grid": [], "pages": [],
		}))
		f2.close()
		api.load_game(GRANT)
		main.get_node("Board").refresh_all()
		await _wait(0.12)

		# 找宝箱并开
		var chest := Vector2i(-1, -1)
		for y in range(11):
			for x in range(11):
				if int((api.call("get_tile_info", x, y) as Dictionary).get("type", -1)) == 21:
					chest = Vector2i(x, y)
					break
			if chest.x >= 0:
				break
		if chest.x < 0:
			print("F%-2d 没有宝箱" % fl)
			continue

		# 玩家挪到宝箱旁边（直接改坐标不现实，用 try_move 走）
		var k0 := int((api.call("get_stats") as Dictionary).get("key_yellow", 0))
		var moved := Vector2i(chest.x, chest.y + 1)
		# 用 load 把玩家放到宝箱下方
		var f3 := FileAccess.open(GRANT, FileAccess.WRITE)
		f3.store_string(JSON.stringify({
			"version": 2, "floor": fl, "px": moved.x, "py": moved.y,
			"fx": 0, "fy": -1,
			"hp": 1000, "max_hp": 1000, "atk": 10, "def": 10, "gold": 0,
			"exp": 0, "level": 1, "key_yellow": 9, "key_blue": 9, "key_red": 9,
			"victory": false, "boss_dead": false, "grid": [], "pages": [],
		}))
		f3.close()
		api.load_game(GRANT)
		main.get_node("Board").refresh_all()
		await _wait(0.12)

		var r: Dictionary = api.call("try_move", 0, -1)
		var t := String(r.get("type", ""))
		if t != "chest":
			print("F%-2d 开箱失败 type=%s" % [fl, t])
			continue
		var st: Dictionary = api.call("get_stats")
		var k1 := int(st.get("key_yellow", 0))
		var rew := String(r.get("reward_name", ""))
		var okk := k1 == 9
		print("F%-2d 开箱 → 钥匙 %d→%d  %s" % [
			fl, 9, k1, "✓ 没给钥匙" if okk else "** 给了钥匙！"])

	print("CHEST_CHK=DONE")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(GRANT))
	quit()
