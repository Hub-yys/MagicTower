extends SceneTree
## 验证：踩宝石立刻加属性（先给钥匙开门进去）。

const GRANT := "res://_gem.json"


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

	# 给 9 把钥匙，玩家放在门正下方
	var f := FileAccess.open(GRANT, FileAccess.WRITE)
	f.store_string(JSON.stringify({
		"version": 1, "floor": 1, "px": 2, "py": 4, "fx": 0, "fy": -1,
		"hp": 1000, "max_hp": 1000, "atk": 10, "def": 10, "gold": 0,
		"exp": 0, "level": 1, "key_yellow": 9, "key_blue": 9, "key_red": 9,
		"victory": false, "boss_dead": false, "grid": [], "pages": [],
	}))
	f.close()
	api.load_game(GRANT)
	main.get_node("Board").refresh_all()
	await _wait(0.3)

	var st0: Dictionary = api.call("get_stats")
	print("初始 atk=%d def=%d 钥匙=%d" % [
		int(st0.get("atk", 0)), int(st0.get("def", 0)),
		int(st0.get("key_yellow", 0))])

	# 向上撞黄门 (2,3)
	var r0: Dictionary = api.call("try_move", 0, -1)
	print("撞门 → type=%s" % String(r0.get("type", "")))
	# 再向上走 (2,2) 是墙，(1,2)/(3,2) 是宝石
	# 先进房间：门开了，(2,3) 是空地，(2,2) 是墙
	# 所以要从 (1,3)/(3,3)?? 看地图：#Y# 表示 (1,3)=# (2,3)=Y (3,3)=#
	# 门开后，(2,3) 可走；向上 (2,2)=C(宝箱)
	var r1: Dictionary = api.call("try_move", 0, -1)
	print("再上 → type=%s" % String(r1.get("type", "")))

	# 现在在 (2,2)，左右是 gem_red (1,2)/(3,2)
	for d in [Vector2i(-1, 0), Vector2i(1, 0)]:
		var st_b: Dictionary = api.call("get_stats")
		var rr: Dictionary = api.call("try_move", d.x, d.y)
		var st_a: Dictionary = api.call("get_stats")
		print("走 %s → type=%s atk %d→%d def %d→%d" % [
			str(d), String(rr.get("type", "")),
			int(st_b.get("atk", 0)), int(st_a.get("atk", 0)),
			int(st_b.get("def", 0)), int(st_a.get("def", 0))])
		# 走回去
		api.call("try_move", -d.x, -d.y)

	var bag: Dictionary = api.call("get_bag_info")
	print("背包件数 = %d" % int(bag.get("used", 0)))
	print("GEM_CHK=DONE")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(GRANT))
	quit()
