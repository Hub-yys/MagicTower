extends SceneTree
## 复现「走过去提示开了宝箱，但目标格是空的」。
##
## 用户第二张图：红框标着一个**空格**，提示却是「打开宝箱：黄钥匙」。
## 怀疑：`_play_chest` 里的 `_ctx_target(ctx)` 拿到的格子与实际开箱格不一致。

const GRANT := "res://_chest_off_grant.json"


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
	var menu: Node = main.get_node_or_null("Overlays/MenuPanel")
	if menu != null:
		menu.call("close")
	main.call("_set_title_screen", false)
	await _wait(0.3)

	# F2 的宝箱在 (9,9)。玩家放 (9,8)，朝下。
	var f := FileAccess.open(GRANT, FileAccess.WRITE)
	f.store_string(JSON.stringify({
		"version": 1, "floor": 2, "px": 9, "py": 8, "fx": 0, "fy": 1,
		"hp": 1000, "max_hp": 1000, "atk": 20, "def": 15, "gold": 30,
		"exp": 0, "level": 1, "key_yellow": 2, "key_blue": 0, "key_red": 0,
		"victory": false, "boss_dead": false, "grid": [], "pages": [],
	}))
	f.close()
	api.load_game(GRANT)
	main.get_node("Board").refresh_all()
	main._sync_state()
	await _wait(0.4)

	print("层=%d 玩家=%s 朝向=%s" % [int(api.call("get_floor")),
		str(api.call("get_player_pos")), str(api.call("get_player_facing"))])
	for y in range(7, 11):
		var row := ""
		for x in range(7, 11):
			var ti: Dictionary = api.call("get_tile_info", x, y)
			row += "%d:%s " % [int(ti.get("type", -1)), String(ti.get("name", ""))]
		print("  y=%d %s" % [y, row])

	# 模拟点击走一格（走 _perform 的完整链路）
	var from_cell: Vector2i = api.call("get_player_pos")
	var target_cell := from_cell + Vector2i(0, 1)
	print("\n发起移动到 %s" % str(target_cell))
	var r: Dictionary = api.call("try_move", 0, 1)
	print("try_move -> type=%s ok=%s" % [String(r.get("type", "")), str(r.get("ok"))])
	print("返回里有没有 chest 字段：%s" % str(r.has("chest")))
	print("返回的 reward_name=%s" % String(r.get("reward_name", "")))

	main.call("_perform", r, {"from": from_cell, "target": target_cell})
	await _wait(0.9)

	print("\n再查目标格 %s：" % str(target_cell))
	var ti2: Dictionary = api.call("get_tile_info", target_cell.x, target_cell.y)
	print("  type=%d name=%s" % [int(ti2.get("type", -1)), String(ti2.get("name", ""))])
	print("玩家现在=%s" % str(api.call("get_player_pos")))
	print("CHEST_OFF_RESULT=DONE")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(GRANT))
	quit()
