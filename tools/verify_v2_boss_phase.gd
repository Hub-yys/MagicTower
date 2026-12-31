extends SceneTree

## 2.0 Phase4 首批：Boss 大血条数据 + 三阶段血量阈值 + 阶段弹幕/节奏强化。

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
	var main: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await _wait(1.8)
	var menu: Node = main.get_node_or_null("Overlays/MenuPanel")
	if menu != null:
		menu.call("close")
	main.call("_set_title_screen", false)
	await _wait(0.35)
	var api: Object = main._api
	api.set_monster_ai_enabled(false)
	# 第5层是 1-5 潮汐守卫的 Boss 房（kLevelBoss[4][0]=58）
	api.reset_to_floor(5)
	var arena: Node2D = main.call("realtime_arena")
	arena.call("rebuild_current_floor")
	await _wait(0.35)
	arena.call("set_combat_paused", true)
	_ok(bool(arena.call("is_boss_prep_phase")), "1-5 开局先进入安全战前整备阶段")
	_ok((arena.call("get_boss_hud_state") as Dictionary).is_empty(), "整备阶段 Boss 尚未现身、不显示 Boss 大血条")
	var pp: Dictionary = arena.call("get_room_progress")
	_ok(bool(pp.get("prep_phase", false)) and int(pp.get("boss_pending", 0)) == 1,
		"小地图进度标明 Boss 待开启（pending=1）")
	var prep_rec: Dictionary = arena.get("_prep_rec")
	_ok(not prep_rec.is_empty() and String(prep_rec.get("name", "")).contains("战前整备"),
		"房间内生成战前整备交互点")
	var walls_before: int = _interior_wall_count(arena)
	_ok(walls_before > 4, "整备阶段仍是普通带礁石房间（内部墙格 %d）" % walls_before)
	var banners: Array = []
	arena.boss_entrance.connect(func(b: String, _c: Color) -> void: banners.append(b))
	# 主动开启 Boss 战（真实交互入口）
	arena.call("_activate_pickup_or_station", prep_rec)
	await _wait(0.15)
	_ok(not bool(arena.call("is_boss_prep_phase")), "互动后整备阶段结束，Boss 正式登场")
	var walls_after: int = _interior_wall_count(arena)
	_ok(walls_after <= 4 and walls_after < walls_before,
		"开战时重排为开阔 Boss 斗兽场（内部墙格 %d → %d，最多4立柱）" % [walls_before, walls_after])
	_ok(bool((arena.call("get_room_progress") as Dictionary).get("boss_arena_active", false)),
		"小地图进度标记 boss_arena_active=true")
	_ok(banners.size() == 1 and String(banners[0]).contains("潮汐守卫") and String(banners[0]).contains("第1/3阶段"),
		"Boss登场发出中央大横幅信号：%s" % (String(banners[0]) if banners.size() > 0 else "无"))
	_ok(main.has_method("_on_arena_boss_entrance"), "主线已连接 boss_entrance → FxLayer.center_banner")
	var boss: EnemyActor = null
	for e in arena.get("_enemies"):
		if is_instance_valid(e) and e.is_boss:
			boss = e
			break
	_ok(boss != null, "1-5 Boss 房生成 Boss 单位（%s）" % (boss.monster_name if boss != null else "null"))
	if boss == null:
		print("V2BOSSPHASE_RESULT=FAIL")
		quit(1)
		return
	var hud0: Dictionary = arena.call("get_boss_hud_state")
	_ok(not hud0.is_empty() and String(hud0.get("name", "")) == boss.monster_name, "Boss HUD 数据源返回当前 Boss 名称")
	_ok(int(hud0.get("phase", 0)) == 1 and float(hud0.get("ratio", 0)) > 0.99,
		"满血时第 1 阶段、血条比例≈1.0")
	_ok(is_equal_approx(float(hud0.get("phase2_at", 0)), 0.66) and is_equal_approx(float(hud0.get("phase3_at", 0)), 0.33),
		"HUD 标明 66% / 33% 两个阶段分割点")
	var phases_seen: Array = []
	boss.boss_phase_changed.connect(func(_e: EnemyActor, p: int) -> void: phases_seen.append(p))
	var counts: Array = [0]
	boss.projectile_fired.connect(func(_spec: Dictionary) -> void: counts[0] += 1)
	# Phase 1 环形弹幕基数
	boss.set("_attack_kind", "boss_ring")
	boss.set("_attack_dir", Vector2.RIGHT)
	boss.call("_execute_attack")
	var ring1: int = int(counts[0])
	var cd1: float = float(boss.get("_attack_cd"))
	_ok(ring1 == 8, "第1阶段 boss_ring 发射 8 枚弹幕（实际 %d）" % ring1)
	# 压到约 60% → Phase 2
	boss.take_damage(boss.hp - int(float(boss.max_hp) * 0.60), true, Vector2.ZERO)
	await _wait(0.12)
	var hud1: Dictionary = arena.call("get_boss_hud_state")
	_ok(int(hud1.get("phase", 0)) == 2 and phases_seen.has(2), "血量到 60% → 进入第2阶段并发出阶段信号")
	_ok(float(boss.get("_haste_t")) > 0.0, "潮汐守卫第2阶段专属「潮汐怒涛」急速生效（剩余%.1fs）" % float(boss.get("_haste_t")))
	counts[0] = 0
	boss.call("_execute_attack")
	var ring2: int = int(counts[0])
	var cd2: float = float(boss.get("_attack_cd"))
	_ok(ring2 == 12, "第2阶段 boss_ring 扩为 12 枚弹幕（实际 %d）" % ring2)
	_ok(cd2 < cd1, "第2阶段出手冷却缩短 %.2fs → %.2fs" % [cd1, cd2])
	# 压到约 30% → Phase 3
	boss.take_damage(boss.hp - int(float(boss.max_hp) * 0.30), true, Vector2.ZERO)
	await _wait(0.12)
	var hud2: Dictionary = arena.call("get_boss_hud_state")
	_ok(int(hud2.get("phase", 0)) == 3 and phases_seen.has(3), "血量到 30% → 进入第3阶段")
	counts[0] = 0
	boss.call("_execute_attack")
	var ring3: int = int(counts[0])
	var cd3: float = float(boss.get("_attack_cd"))
	_ok(ring3 == 16, "第3阶段 boss_ring 爆发为 16 枚弹幕（实际 %d）" % ring3)
	_ok(cd3 < cd2 and cd3 < cd1, "第3阶段节奏最快 %.2fs < %.2fs < %.2fs" % [cd3, cd2, cd1])
	# 击杀后 HUD 清空
	boss.take_damage(999999, true, Vector2.ZERO)
	await _wait(0.1)
	_ok((arena.call("get_boss_hud_state") as Dictionary).is_empty(), "Boss 死亡后大血条数据清空（HUD 不再显示）")
	# 最终首领专属：第3阶段交替偏移的寒潮副环（16+8=24发），第2阶段不加副环
	var final_def: Dictionary = api.rt_get_monster_def(81)
	final_def["is_boss"] = true
	final_def["id"] = 81
	final_def["hp"] = 36180
	var final_boss: EnemyActor = EnemyActor.new()
	final_boss.setup_from_def(final_def, Vector2i(-1, -1), arena.get("player"), Callable())
	arena.add_child(final_boss)
	var final_shots: Array = [0]
	final_boss.projectile_fired.connect(func(_spec: Dictionary) -> void: final_shots[0] += 1)
	final_boss.boss_phase = 2
	final_boss.set("_attack_kind", "boss_ring")
	final_boss.set("_attack_dir", Vector2.RIGHT)
	final_boss.call("_execute_attack")
	_ok(int(final_shots[0]) == 12, "最终首领第2阶段仍为通用12发主环（%d）" % int(final_shots[0]))
	final_shots[0] = 0
	final_boss.boss_phase = 3
	final_boss.call("_execute_attack")
	_ok(int(final_shots[0]) == 24, "最终首领第3阶段专属双环：16发主环+8发交错寒潮副环=24（%d）" % int(final_shots[0]))
	# 其余代表首领的专属阶段能力（由 Arena 阶段信号统一发放）
	var spec_defs: Array = [[59, "礁石蟹将"], [61, "珊瑚巨像"], [64, "幽灵船长"], [70, "潮汐双子·涨"], [72, "鲸骨卫士"], [75, "鲸骨王"]]
	for row in spec_defs:
		var sd: Dictionary = api.rt_get_monster_def(int(row[0]))
		sd["is_boss"] = true
		sd["id"] = int(row[0])
		sd["hp"] = int(sd.get("hp", 10000))
		var sb: EnemyActor = EnemyActor.new()
		sb.setup_from_def(sd, Vector2i(-1, -1), arena.get("player"), Callable())
		arena.add_child(sb)
		arena.call("_on_boss_phase_changed", sb, 2)
		var expect_haste: bool = int(row[0]) in [70, 75]
		_ok(sb.shield > 0 and (not expect_haste or float(sb.get("_haste_t")) > 0.0),
			"%s 第2阶段专属：护盾+%d%s" % [String(row[1]), sb.shield, "、急速生效" if expect_haste else ""])
	# 疾潮型小Boss（裂谷潜伏者66）：只有急速，不给护盾
	var d66: Dictionary = api.rt_get_monster_def(66)
	d66["is_boss"] = true
	d66["id"] = 66
	var b66: EnemyActor = EnemyActor.new()
	b66.setup_from_def(d66, Vector2i(-1, -1), arena.get("player"), Callable())
	arena.add_child(b66)
	arena.call("_on_boss_phase_changed", b66, 2)
	_ok(b66.shield == 0 and float(b66.get("_haste_t")) > 0.0, "裂谷潜伏者 第2阶段专属「疾潮」：无盾但急速生效")
	# 唤灵型小Boss（深渊触须67）：阶段获得护盾并召唤2只眷属
	var d67: Dictionary = api.rt_get_monster_def(67)
	d67["is_boss"] = true
	d67["id"] = 67
	var b67: EnemyActor = EnemyActor.new()
	b67.setup_from_def(d67, Vector2i(-1, -1), arena.get("player"), Callable())
	arena.add_child(b67)
	# 真实 Boss 由 _spawn_enemy 创建时会连接该信号；手工实例同样补上，验证实际召唤链路。
	b67.summon_requested.connect(Callable(arena, "_on_enemy_summon_requested"))
	var live_before: int = int(arena.call("_get_live_enemies").size())
	arena.call("_on_boss_phase_changed", b67, 2)
	var live_after: int = int(arena.call("_get_live_enemies").size())
	_ok(b67.shield > 0 and live_after == live_before + 2, "深渊触须 第2阶段「唤灵」：护盾+%d，并实际召唤2只眷属（%d→%d）" % [b67.shield, live_before, live_after])
	print("V2BOSSPHASE_ASSERTIONS=%d" % checks)
	print("V2BOSSPHASE_RESULT=", "PASS" if fails == 0 else "FAIL")
	quit(0 if fails == 0 else 1)


func _interior_wall_count(arena: Node2D) -> int:
	var walls: Array = arena.get("_walls")
	var n := 0
	for y in range(1, 15):
		for x in range(1, 23):
			if bool((walls[y] as Array)[x]):
				n += 1
	return n
