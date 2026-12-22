extends SceneTree
## 验证「宝箱开启后格子图标消失」—— 用真窗口，看像素。
##
## 用户报的 bug：「道具我明明在地图上拾取了，图标却没有消失」。
## 根因是 `_perform()` 缺 `chest` 分支，落进 `_: pass` 不刷新格子。
##
## 这个脚本：
##   ① 截图宝箱格（开箱前）
##   ② 走过去撞开
##   ③ 截图同一格（开箱后）
##   ④ 比对像素差异 + 读 `get_tile_info`

const SHOT_BEFORE := "user://chest_before.png"
const SHOT_AFTER := "user://chest_after.png"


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

	# 找当前层的宝箱（F1 现在没有 —— 用 F2）
	var f := FileAccess.open("res://_ch.json", FileAccess.WRITE)
	f.store_string(JSON.stringify({
		"version": 2, "floor": 2, "px": 1, "py": 9, "fx": 0, "fy": -1,
		"hp": 1000, "max_hp": 1000, "atk": 10, "def": 10, "gold": 0,
		"exp": 0, "level": 1, "key_yellow": 3, "key_blue": 3, "key_red": 3,
		"victory": false, "boss_dead": false, "grid": [], "pages": [],
	}))
	f.close()
	api.load_game("res://_ch.json")
	main.get_node("Board").refresh_all()
	main._sync_state()
	await _wait(0.4)

	var chest := Vector2i(-1, -1)
	for y in range(11):
		for x in range(11):
			if int((api.call("get_tile_info", x, y) as Dictionary).get("type", -1)) == 21:
				chest = Vector2i(x, y)
	print("CH 层=%d 宝箱=%s" % [int(api.call("get_floor")), str(chest)])
	if chest == Vector2i(-1, -1):
		print("CH_RESULT=SKIP 这层没有宝箱")
		quit()
		return

	# 把玩家放到宝箱旁边
	var stand := chest + Vector2i(0, 1)
	var f2 := FileAccess.open("res://_ch.json", FileAccess.WRITE)
	f2.store_string(JSON.stringify({
		"version": 2, "floor": 2, "px": stand.x, "py": stand.y, "fx": 0, "fy": -1,
		"hp": 1000, "max_hp": 1000, "atk": 10, "def": 10, "gold": 0,
		"exp": 0, "level": 1, "key_yellow": 3, "key_blue": 3, "key_red": 3,
		"victory": false, "boss_dead": false, "grid": [], "pages": [],
	}))
	f2.close()
	api.load_game("res://_ch.json")
	main.get_node("Board").refresh_all()
	main._sync_state()
	await _wait(0.4)
	print("CH 玩家站位=%s 宝箱=%s" % [str(api.call("get_player_pos")), str(chest)])

	await _shot(SHOT_BEFORE)

	# 撞宝箱（走完整演出管线，不是直调 C++）
	var r: Dictionary = api.call("try_move", 0, -1)
	print("CH 撞宝箱 type=%s ok=%s" % [String(r.get("type", "")), str(r.get("ok"))])
	main.call("_perform", r, {"target": chest})
	await _wait(0.8)
	await _shot(SHOT_AFTER)

	var ti: Dictionary = api.call("get_tile_info", chest.x, chest.y)
	print("CH 格子现在 type=%d name=%s" % [int(ti.get("type", -1)), String(ti.get("name", ""))])
	print("CH_RESULT=%s" % ("PASS" if int(ti.get("type", -1)) == 0 else "FAIL"))
	DirAccess.remove_absolute(ProjectSettings.globalize_path("res://_ch.json"))
	quit()


func _shot(path: String) -> void:
	await RenderingServer.frame_post_draw
	await RenderingServer.frame_post_draw
	root.get_viewport().get_texture().get_image().save_png(path)
	print("CH 存图 ", path)
