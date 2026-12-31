extends SceneTree

## 2.0 Phase3：辅助型（海皇侍从→护盾+急速）与召唤型（引魂灯笼鱼→召唤小水母）AI。

var checks := 0
var fails := 0
var arena: Node2D

func _initialize() -> void:
	_run.call_deferred()

func _wait(s: float) -> void:
	await create_timer(s).timeout

func _ok(cond: bool, msg: String) -> void:
	checks += 1
	print(("  PASS  " if cond else "  FAIL  ") + msg)
	if not cond:
		fails += 1

func _spawn(cell: Vector2i, nm: String, sprite: String, hp: int, atk: int) -> EnemyActor:
	var def: Dictionary = {"id": 0, "name": nm, "sprite": sprite, "hp": hp, "atk": atk, "def": 0,
		"gold": 2, "exp": 2, "is_boss": false, "speed": 1.0, "accuracy": 100, "evasion": 0}
	arena.call("_spawn_enemy", cell, Vector2i(-1, -1), def)
	var arr: Array = arena.get("_enemies")
	return arr[arr.size() - 1] as EnemyActor

func _run() -> void:
	OS.set_environment("MT_LEGACY_BOARD", "0")
	var main: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await _wait(1.8)
	var menu: Node = main.get_node_or_null("Overlays/MenuPanel")
	if menu != null:
		menu.call("close")
	main.call("_set_title_screen", false)
	await _wait(0.4)
	arena = main.call("realtime_arena")
	arena.call("_clear_entities")
	var support: EnemyActor = _spawn(Vector2i(5, 8), "海皇侍从", "m57", 300, 20)
	var ally: EnemyActor = _spawn(Vector2i(6, 8), "深海守卫", "m05", 300, 20)
	var summoner: EnemyActor = _spawn(Vector2i(8, 8), "引魂灯笼鱼", "m19", 320, 24)
	_ok(int(support.archetype) == int(EnemyActor.AiArchetype.SUPPORT), "海皇侍从 → SUPPORT 辅助原型")
	_ok(int(summoner.archetype) == int(EnemyActor.AiArchetype.SUMMONER), "引魂灯笼鱼 → SUMMONER 召唤原型")
	_ok(String(support.get_inspect_dict().get("verdict_text", "")).contains("辅助"), "怪物面板显示辅助定位")
	_ok(String(summoner.get_inspect_dict().get("verdict_text", "")).contains("召唤"), "怪物面板显示召唤定位")
	# 缩短初动计时，观察真实 physics 帧里的周期性行为
	support.set("_aggroed", true)
	summoner.set("_aggroed", true)
	support.set("_support_cd", 0.04)
	summoner.set("_summon_cd", 0.04)
	await _wait(0.38)
	_ok(int(ally.shield) > 0, "辅助祭司成功给附近友军施加护盾（%d）" % int(ally.shield))
	_ok(float(ally.get("_haste_t")) > 0.0, "同伴同时获得急速 buff（剩余%.2fs）" % float(ally.get("_haste_t")))
	# 护盾实际吸收伤害
	var hp_before: int = ally.hp
	var absorbed_test: int = ally.shield + 5
	var returned: int = ally.take_damage(absorbed_test, true, Vector2.ZERO)
	_ok(ally.shield == 0 and hp_before - ally.hp == 5 and returned == 5,
		"护盾先吸收伤害，仅溢出5点扣血（HP %d→%d，返回%d）" % [hp_before, ally.hp, returned])
	# 召唤灯笼真的唤出两只小水母
	var live: Array = arena.call("_get_live_enemies")
	var summoned: Array = []
	for e in live:
		if String(e.monster_name).contains("唤灵"):
			summoned.append(e)
	_ok(summoned.size() == 2, "引魂灯笼鱼一次召唤 2 只小水母（实际 %d）" % summoned.size())
	# 召唤物不再递归召唤/辅助
	if summoned.size() > 0:
		var s0: EnemyActor = summoned[0]
		_ok(int(s0.archetype) == int(EnemyActor.AiArchetype.KITER) and not s0.is_boss,
			"召唤物是普通 KITER 小怪，不会递归召唤")
	print("V2AI_ASSERTIONS=%d" % checks)
	print("V2AI_RESULT=", "PASS" if fails == 0 else "FAIL")
	quit(0 if fails == 0 else 1)
