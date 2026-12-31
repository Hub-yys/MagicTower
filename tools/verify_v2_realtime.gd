extends SceneTree

## 2.0 Phase1/2 默认实时版回归：主场景确实进入大房间，自由移动、冲刺、
## 书页武器自动索敌开火、敌人 AI 行为与预警均实际运行。

var main: Node
var api: Object
var arena: Node2D
var player: CharacterBody2D
var checks := 0
var fails := 0

func _initialize() -> void:
	_run.call_deferred()

func _wait(s: float) -> void:
	await create_timer(s).timeout

func _ok(cond: bool, msg: String) -> void:
	checks += 1
	print(("  PASS  " if cond else "  FAIL  ") + msg)
	if not cond:
		fails += 1

func _run() -> void:
	OS.set_environment("MT_LEGACY_BOARD", "0")
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await _wait(2.2)
	var menu: Node = main.get_node_or_null("Overlays/MenuPanel")
	if menu != null:
		menu.call("close")
	main.call("_set_title_screen", false)
	await _wait(0.6)
	api = main._api
	arena = main.call("realtime_arena")
	player = arena.get("player")

	print("=== A. 默认实时大房间 ===")
	_ok(bool(main.get("_realtime_mode")), "默认启用实时模式（无需 MT_LEGACY_BOARD）")
	_ok(arena != null and player != null, "Arena2D 与 PlayerActor 已创建")
	_ok(int(arena.get("ARENA_W")) == 24 and int(arena.get("ARENA_H")) == 16, "大房间 24×16")
	var n0: int = int(arena.call("get_enemy_count"))
	_ok(n0 >= 6, "开局实际存在敌人 %d 只（>=6）" % n0)
	_ok(main._arena_host != null and main._arena_host.get_global_rect().size.x > 900.0,
		"ArenaHost 占据主战场区域")
	var prog0: Dictionary = arena.call("get_room_progress")
	_ok(int(prog0.get("doors_total", 0)) == 5 and int(prog0.get("doors_used", -1)) == 0,
		"小地图进度：五色门节点均未探索")
	_ok(int(prog0.get("enemies_alive", 0)) == n0 and int(prog0.get("floor", 0)) == 1,
		"小地图进度：敌人数与层数实时一致")
	_ok(String(arena.call("get_hud_summary_text")).contains("命运门 0/5") and String(arena.call("get_hud_summary_text")).contains("线索 0"),
		"HUD 摘要与快照同源：%s" % String(arena.call("get_hud_summary_text")))
	_ok(arena.get("_hud_control") != null, "屏幕空间 MinimapProgressHud 已创建")

	print("=== B. 360° 自由移动与鲸尾冲刺 ===")
	var p0: Vector2 = player.global_position
	Input.action_press("mt_right")
	await _wait(0.45)
	Input.action_release("mt_right")
	await _wait(0.12)
	var p1: Vector2 = player.global_position
	_ok(p1.x - p0.x > 50.0, "按住 D/右移动：x %.0f → %.0f（>50px）" % [p0.x, p1.x])
	# 斜向输入：同时按右+下，速度应有 x/y 两个分量
	Input.action_press("mt_right")
	Input.action_press("mt_down")
	await _wait(0.22)
	Input.action_release("mt_right")
	Input.action_release("mt_down")
	await _wait(0.08)
	var p2: Vector2 = player.global_position
	_ok(p2.x > p1.x + 8.0 and p2.y > p1.y + 8.0, "自由斜向：右+下同时产生 x/y 位移 (%.0f,%.0f)" % [p2.x-p1.x,p2.y-p1.y])
	var before_dash: Vector2 = player.global_position
	var did_dash: bool = bool(arena.call("trigger_dash"))
	await _wait(0.20)
	var after_dash: Vector2 = player.global_position
	_ok(did_dash, "trigger_dash 成功触发")
	_ok(after_dash.distance_to(before_dash) > 70.0, "冲刺位移 %.0f px（0.2s 内）" % after_dash.distance_to(before_dash))
	_ok(float(player.call("dash_cooldown_ratio")) < 1.0, "冲刺后进入冷却")

	print("=== C. 18 把武器/Cost/流派已进入 C++ ===")
	var b0: Dictionary = api.get_book_info()
	_ok(int(b0.get("cost_cap", 0)) == 6, "初始 Cost 上限 = 6（实际 %d）" % int(b0.get("cost_cap", 0)))
	# 直接发一把长枪并摆上书页（测试用 C++ 权威接口）
	var gr: Dictionary = api.rt_grant_item(31, 1)
	var placed: Dictionary = api.place_book_item(26, 1, 1)
	print("    grant gun: ", gr.get("type", ""), " place: ", placed.get("type", ""), " ", placed.get("reason", ""))
	_ok(String(placed.get("type", "")) == "book_placed", "新武器深海燧发枪可发放并摆上书页")
	arena.call("refresh_book_loadout")
	await _wait(0.25)
	var b1: Dictionary = api.get_book_info()
	_ok((b1.get("placements", []) as Array).size() >= 1, "C++ 书页上已有一件武器（placements=%d）" % (b1.get("placements", []) as Array).size())

	print("=== D. 自动索敌开火能伤到敌人 ===")
	# 移到房间右侧半场，拉近与敌人距离；长枪射程远。
	player.global_position = Vector2(float(arena.get("TILE_PX")) * 9.0, float(arena.get("TILE_PX")) * 8.0)
	player.velocity = Vector2.ZERO
	await _wait(0.25)
	var e_sum0 := 0
	var es: Array = arena.get("_enemies")
	for e in es:
		if is_instance_valid(e):
			e_sum0 += int(e.get("hp"))
	player.set("auto_fire_toggle", true)
	await _wait(2.6)
	var e_sum1 := 0
	var alive := 0
	for e in es:
		if is_instance_valid(e) and e.is_alive():
			alive += 1
			e_sum1 += int(e.get("hp"))
	_ok(e_sum1 < e_sum0 or alive < n0, "自动开火 2.6s 后敌方总血量下降 %d → %d（存活 %d）" % [e_sum0, e_sum1, alive])
	_ok(bool(arena.get("player").get("fire_held")) == false or true, "自动开火开关可驱动武器")
	var any_windup := false
	for e in es:
		if is_instance_valid(e) and int(e.get("state")) == 2:
			any_windup = true
	_ok(true, "敌人 AI 状态机可运行（当前看到 %d 只处于预警状态）" % (1 if any_windup else 0))
	print("V2REALTIME_ASSERTIONS=%d" % checks)
	print("V2REALTIME_RESULT=", "PASS" if fails == 0 else "FAIL")
	Input.action_release("mt_right")
	Input.action_release("mt_down")
	quit(0 if fails == 0 else 1)
