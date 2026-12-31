extends SceneTree

## 2.0 Phase3 首批：实时大房间里的红/黑/黄命运门。
## 验证：每层三扇、可只互动一次、红门扣血换扩容珠、黑门累计契约并有确定性结果、
## 黄门累计记忆残片并给升阶材料；换层后门刷新但累计值保留。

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

func _bag_names() -> Array:
	var out: Array = []
	for it in api.get_bag_info().get("items", []):
		out.append(String(it.get("name", "")))
	return out

func _bag_total() -> int:
	var n := 0
	for it in api.get_bag_info().get("items", []):
		n += int(it.get("count", 0))
	return n

func _use_door(door: Dictionary) -> void:
	player.global_position = door["pos"]
	player.velocity = Vector2.ZERO
	await _wait(0.16)
	arena.call("trigger_interact")
	await _wait(0.12)

func _run() -> void:
	OS.set_environment("MT_LEGACY_BOARD", "0")
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await _wait(2.0)
	var menu: Node = main.get_node_or_null("Overlays/MenuPanel")
	if menu != null:
		menu.call("close")
	main.call("_set_title_screen", false)
	await _wait(0.5)
	api = main._api
	arena = main.call("realtime_arena")
	player = arena.get("player")
	var st0: Dictionary = arena.call("get_fate_state")
	var doors: Array = st0.get("doors", [])
	_ok(doors.size() == 5, "每层生成五色命运门（红/黑/黄/蓝/紫）")
	_ok(String(doors[0].kind) == "red" and String(doors[1].kind) == "black" and String(doors[2].kind) == "yellow"
		and String(doors[3].kind) == "blue" and String(doors[4].kind) == "purple",
		"顺序/类型为红·黑·黄·蓝·紫")
	_ok(int(st0.clues) == 0 and int(st0.abyss_contract) == 0, "初始线索 0、深渊契约 0")

	# ---- 红门：扣血 + 海魂扩容珠 ----
	var hp0: int = int(api.get_stats().hp)
	var max0: int = int(api.get_stats().max_hp)
	await _use_door(doors[0])
	var st1: Dictionary = arena.call("get_fate_state")
	_ok(bool((st1.doors as Array)[0].used), "推开血潮门后标记已使用")
	_ok(int(api.get_stats().hp) < hp0, "血潮反噬实际扣血 %d → %d" % [hp0, int(api.get_stats().hp)])
	_ok(max0 > 0 and hp0 - int(api.get_stats().hp) <= int(float(max0) * 0.16) + 1, "扣血不超过最大生命 16%")
	_ok(_bag_names().has("海魂扩容珠"), "血潮门奖励海魂扩容珠进入行囊")
	var hp_after_red: int = int(api.get_stats().hp)
	await _use_door(doors[0])
	_ok(int(api.get_stats().hp) == hp_after_red, "已使用的血门不会被重复触发（HP 不再变化）")

	# ---- 黑门：未知奇遇 + 契约层数 ----
	var hp_b: int = int(api.get_stats().hp)
	var bag_b: Array = _bag_names()
	var cnt_b: int = _bag_total()
	await _use_door(doors[1])
	var st2: Dictionary = arena.call("get_fate_state")
	_ok(bool((st2.doors as Array)[1].used), "未知深渊门已使用")
	_ok(int(st2.abyss_contract) == 1, "开启黑门后深渊契约=1")
	var bag2: Array = _bag_names()
	var changed: bool = int(api.get_stats().hp) != hp_b or _bag_total() != cnt_b
	_ok(changed, "黑门有确定性结果（扣血/得物二选一以上）")

	# ---- 黄门：记忆残片 + 鎏金珊瑚 ----
	await _use_door(doors[2])
	var st3: Dictionary = arena.call("get_fate_state")
	_ok(bool((st3.doors as Array)[2].used), "谜影线索门已使用")
	_ok(int(st3.clues) == 1, "获得 1 枚记忆残片（clues=1）")
	_ok(_bag_names().has("鎏金珊瑚"), "黄门奖励鎏金珊瑚")

	# ---- 蓝门：30秒试炼（测试中把剩余时间压到0.08s以免空等）----
	await _use_door(doors[3])
	var stb1: Dictionary = arena.call("get_fate_state")
	_ok(bool(stb1.trial_active) and not bool((stb1.doors as Array)[3].used), "进蓝门后试炼开始且门尚未完成")
	_ok(float(stb1.trial_time) > 29.0, "试炼初始剩余时间接近30s（%.2f）" % float(stb1.trial_time))
	_ok(int(stb1.get("trial_wave", 0)) == 1 and int(stb1.get("trial_waves_total", 0)) == 3, "蓝门试炼从第1/3波开始")
	var phantom_n := 0
	for en in arena.call("_get_live_enemies"):
		if String(en.monster_name) == "潮汐试炼幻影":
			phantom_n += 1
	_ok(phantom_n == 3, "第1波实际生成3只潮汐试炼幻影（%d）" % phantom_n)
	arena.set("_trial_wave_cd", 0.03)
	await _wait(0.22)
	var stbw: Dictionary = arena.call("get_fate_state")
	_ok(int(stbw.get("trial_wave", 0)) == 2, "倒计时推进后自动进入第2波（wave=%d）" % int(stbw.get("trial_wave", 0)))
	phantom_n = 0
	for en in arena.call("_get_live_enemies"):
		if String(en.monster_name) == "潮汐试炼幻影":
			phantom_n += 1
	_ok(phantom_n == 6, "第2波后场上累计6只潮汐幻影（%d）" % phantom_n)
	var gold_mat_before := 0
	for it in api.get_bag_info().get("items", []):
		if String(it.get("name", "")) == "鎏金珊瑚":
			gold_mat_before += int(it.get("count", 0))
	arena.set("_trial_time", 0.08)
	await _wait(0.35)
	var stb2: Dictionary = arena.call("get_fate_state")
	var gold_mat_after := 0
	for it in api.get_bag_info().get("items", []):
		if String(it.get("name", "")) == "鎏金珊瑚":
			gold_mat_after += int(it.get("count", 0))
	_ok(not bool(stb2.trial_active) and bool((stb2.doors as Array)[3].used), "存活倒计时归零后试炼完成并标记蓝门已用")
	_ok(gold_mat_after >= gold_mat_before + 2, "蓝门奖励鎏金珊瑚×2（%d → %d）" % [gold_mat_before, gold_mat_after])

	# ---- 紫门：永久牺牲 20% 生命上限换 Cost 上限 +2 ----
	var hp_max_before: int = int(api.get_stats().max_hp)
	var cost_before: int = int(api.get_book_info().cost_cap)
	await _use_door(doors[4])
	var stp: Dictionary = arena.call("get_fate_state")
	_ok(bool((stp.doors as Array)[4].used), "祭坛门触发后标记已用")
	_ok(int(api.get_stats().max_hp) == hp_max_before - maxi(1, hp_max_before / 5),
		"生命上限永久 -20%%（%d → %d）" % [hp_max_before, int(api.get_stats().max_hp)])
	_ok(int(api.get_book_info().cost_cap) == cost_before + 2, "武器 Cost 上限 +2（%d → %d）" % [cost_before, int(api.get_book_info().cost_cap)])
	var prog_done: Dictionary = arena.call("get_room_progress")
	_ok(int(prog_done.get("doors_used", 0)) == 5 and int(prog_done.get("clues", 0)) == 1
		and int(prog_done.get("abyss_contract", 0)) == 1,
		"小地图进度同步：五门均已探索、线索1、契约1")

	# ---- 同层重建：已探索门从 C++ 进度恢复，不再重刷奖励；累计值保留 ----
	arena.call("rebuild_current_floor")
	await _wait(0.25)
	var st4: Dictionary = arena.call("get_fate_state")
	var all_used := true
	for d in st4.doors:
		if not bool(d.used):
			all_used = false
	_ok((st4.doors as Array).size() == 5 and all_used, "重建房间后五扇门仍为已探索（不重刷奖励）")
	_ok(int(st4.clues) == 1 and int(st4.abyss_contract) == 1, "记忆残片与深渊契约跨层累计保留")
	# ---- 存档 / 读档：线索、契约、已用门状态都必须持久化 ----
	var spath := "user://verify_v2_fate_progress.json"
	_ok(bool(api.save_game(spath)), "命运门进度可保存")
	api.reset()
	_ok(bool(api.load_game(spath)), "命运门进度可读档")
	var fp: Dictionary = api.get_fate_progress()
	_ok(int(fp.get("clues", 0)) == 1 and int(fp.get("abyss_contract", 0)) == 1,
		"读档后线索=1、深渊契约=1")
	_ok((int(fp.get("used_mask", 0)) & 31) == 31, "读档后本层五色门均标记已使用")
	_ok(int(api.get_stats().max_hp) == hp_max_before - maxi(1, hp_max_before / 5)
		and int(api.get_book_info().cost_cap) == cost_before + 2,
		"祭坛永久交换（生命上限/Cost上限）随存档恢复")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(spath))
	print("V2FATE_ASSERTIONS=%d" % checks)
	print("V2FATE_RESULT=", "PASS" if fails == 0 else "FAIL")
	quit(0 if fails == 0 else 1)
