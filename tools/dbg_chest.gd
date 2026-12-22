extends SceneTree
## 验证宝箱与暗墙：用**直接传送到旁边**的方式，避开复杂的寻路。
##
## 传送靠 `load_game` 给一份"玩家就在宝箱旁边"的存档 —— 干净可靠。

const GRANT := "res://_chest_grant.json"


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

	# ---- 先确认 F1 的宝箱位置 ----
	var chest_at := Vector2i(-1, -1)
	for y in range(11):
		for x in range(11):
			var info: Dictionary = api.call("get_tile_info", x, y)
			if int(info.get("type", -1)) == 21:
				chest_at = Vector2i(x, y)
	print("F1 宝箱在 %s" % str(chest_at))
	if chest_at == Vector2i(-1, -1):
		print("CHEST_TEST=FAIL 没有宝箱")
		quit(1)
		return

	# ---- 造一份「玩家站在宝箱左边」的存档 ----
	# F1 的宝箱在 (1,2)（见地图 "#C..N..."），左边是墙，所以从右边 (2,2) 过去。
	var stand := Vector2i(chest_at.x + 1, chest_at.y)
	var doc := {
		"version": 2, "floor": 1,
		"px": stand.x, "py": stand.y, "fx": -1, "fy": 0,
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
	print("玩家位置 %s（宝箱在 %s）" % [str(api.call("get_player_pos")), str(chest_at)])

	var before: Dictionary = api.call("get_stats")
	print("开箱前：gold=%d keys=%d/%d/%d hp=%d" % [
		int(before.get("gold", 0)), int(before.get("key_yellow", 0)),
		int(before.get("key_blue", 0)), int(before.get("key_red", 0)),
		int(before.get("hp", 0))])

	# 朝左撞宝箱
	var rb: Dictionary = api.call("try_move", -1, 0)
	print("撞宝箱 -> type=%s ok=%s chest=%s" % [
		String(rb.get("type", "")), str(rb.get("ok")), str(rb.get("chest", false))])
	var after: Dictionary = api.call("get_stats")
	print("开箱后：gold=%d keys=%d/%d/%d hp=%d" % [
		int(after.get("gold", 0)), int(after.get("key_yellow", 0)),
		int(after.get("key_blue", 0)), int(after.get("key_red", 0)),
		int(after.get("hp", 0))])
	var t2: Dictionary = api.call("get_tile_info", chest_at.x, chest_at.y)
	print("宝箱格现在 type=%d name=%s" % [int(t2.get("type", -1)), String(t2.get("name", "?"))])

	var gained := (int(after.get("gold", 0)) > int(before.get("gold", 0))) \
		or (int(after.get("key_yellow", 0)) > int(before.get("key_yellow", 0))) \
		or (int(after.get("key_blue", 0)) > int(before.get("key_blue", 0))) \
		or (int(after.get("key_red", 0)) > int(before.get("key_red", 0))) \
		or (int(after.get("hp", 0)) != int(before.get("hp", 0))) \
		or (int(after.get("atk", 0)) > int(before.get("atk", 0))) \
		or (int(after.get("def", 0)) > int(before.get("def", 0)))
	print("宝箱给东西了吗：%s" % str(gained))
	print("CHEST_TEST=%s" % ("PASS" if gained else "FAIL"))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(GRANT))
	quit()
