extends SceneTree

## 2.0 Phase3：普通层 1~3 个连续房间；实体分批生成，清空当前房才可进下一房，楼梯只在最终房。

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

func _clear_live(arena: Node2D) -> void:
	for e in arena.call("_get_live_enemies"):
		e.take_damage(999999, true, Vector2.ZERO)
	await _wait(0.12)

func _has_stairs(arena: Node2D) -> bool:
	for rec in arena.get("_pickups"):
		if int(rec.get("type", 0)) == 2 or int(rec.get("type", 0)) == 20:
			return true
	return false

func _wall_signature(arena: Node2D) -> String:
	var walls: Array = arena.get("_walls")
	var s := ""
	for y in range(1, 15):
		for x in range(1, 23):
			s += "#" if bool((walls[y] as Array)[x]) else "."
	return s

func _entity_cells_open(arena: Node2D) -> bool:
	var walls: Array = arena.get("_walls")
	var player: Node2D = arena.get("player")
	var tp: float = float(arena.get("TILE_PX"))
	var pc: Vector2i = Vector2i(int(player.global_position.x / tp), int(player.global_position.y / tp))
	if bool((walls[pc.y] as Array)[pc.x]):
		return false
	for rec in arena.get("_pickups"):
		var c: Vector2i = Vector2i(int(rec["pos"].x / tp), int(rec["pos"].y / tp))
		if bool((walls[c.y] as Array)[c.x]):
			return false
	for e in arena.call("_get_live_enemies"):
		var ec: Vector2i = Vector2i(int(e.global_position.x / tp), int(e.global_position.y / tp))
		if bool((walls[ec.y] as Array)[ec.x]):
			return false
	return true

func _advance(arena: Node2D) -> bool:
	var gate: Dictionary = arena.get("_room_gate_rec")
	if gate.is_empty():
		return false
	arena.call("_activate_pickup_or_station", gate)
	await _wait(0.12)
	return true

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
	var arena: Node2D = main.call("realtime_arena")

	print("=== A. 多房间数量规则 ===")
	for f in [1, 2, 3, 4, 5, 6, 7]:
		api.reset_to_floor(f)
		arena.call("rebuild_current_floor")
		await _wait(0.15)
		var prog: Dictionary = arena.call("get_room_progress")
		var want: int = 1 if f == 5 else (1 + ((f - 1) % 3))
		_ok(int(prog.get("room_total", 0)) == want and int(prog.get("room_index", -1)) == 0,
			"第%d层：房间数 %d（Boss层固定1），开局索引0" % [f, want])

	print("=== B. 第2层：两个房间，清场后才可前进，楼梯仅后殿 ===")
	api.reset_to_floor(2)
	arena.call("rebuild_current_floor")
	await _wait(0.2)
	var p0: Dictionary = arena.call("get_room_progress")
	var live0: int = int(p0.get("enemies_alive", 0))
	_ok(live0 > 0 and live0 < live0 + int(p0.get("enemies_deferred", 0)),
		"前厅只生成首批敌人 %d，另有 %d 只留在后续房间" % [live0, int(p0.get("enemies_deferred", 0))])
	_ok(not _has_stairs(arena), "前厅没有楼梯/出口实体")
	_ok(String(arena.call("get_hud_summary_text")).begins_with("房间 1/2"), "HUD摘要显示 房间1/2")
	var sig_room0: String = _wall_signature(arena)
	var gate0: Dictionary = arena.get("_room_gate_rec")
	_ok(not gate0.is_empty() and bool(gate0.get("room_gate", false)), "前厅生成探索门实体")
	arena.call("_activate_pickup_or_station", gate0)
	await _wait(0.1)
	_ok(int((arena.call("get_room_progress") as Dictionary).get("room_index", -1)) == 0, "仍有敌人时探索门拒绝前进")
	await _clear_live(arena)
	_ok(int((arena.call("get_room_progress") as Dictionary).get("enemies_alive", -1)) == 0, "清场后当前房存活敌人=0")
	var ok_adv: bool = await _advance(arena)
	var p1: Dictionary = arena.call("get_room_progress")
	_ok(ok_adv and int(p1.get("room_index", -1)) == 1 and int(p1.get("enemies_alive", 0)) > 0,
		"进入第2/2房：索引1，下一批敌人已生成（%d）" % int(p1.get("enemies_alive", 0)))
	_ok(_has_stairs(arena), "最终房才出现楼梯/出口实体")
	_ok((arena.get("_room_gate_rec") as Dictionary).is_empty(), "最终房不再生成探索门")
	var sig_room1: String = _wall_signature(arena)
	_ok(sig_room0 != sig_room1, "进入第2房后礁石墙体布局按房间种子实际重排（不同签名）")
	_ok(_entity_cells_open(arena), "重排后玩家/楼梯/拾取物/敌人位置均不在墙格内")

	print("=== B2. 分支：精英猎杀门强化下一房并给奖励 ===")
	api.reset_to_floor(2)
	arena.call("rebuild_current_floor")
	await _wait(0.2)
	var elite_gate: Dictionary = arena.get("_elite_gate_rec")
	_ok(not elite_gate.is_empty() and bool(elite_gate.get("elite_gate", false)) and String(elite_gate.name).contains("精英猎杀门"),
		"清场前已预告第二扇精英猎杀门")
	await _clear_live(arena)
	arena.call("_activate_pickup_or_station", elite_gate)
	await _wait(0.15)
	var elite_names: Array = []
	for e in arena.call("_get_live_enemies"):
		elite_names.append(String(e.monster_name))
	_ok(int((arena.call("get_room_progress") as Dictionary).get("room_index", -1)) == 1
		and elite_names.size() > 0 and String(elite_names[0]).begins_with("精英·"),
		"选择精英门进入第2房：敌人全部为「精英·」强化变体（%s）" % str(elite_names))
	var elite0: EnemyActor = arena.call("_get_live_enemies")[0]
	_ok(elite0.max_hp == int(162.0 * 1.35) and elite0.atk == int(30.0 * 1.25),
		"精英强化数值生效：浅滩蝠鲼 HP 162→%d、ATK 30→%d" % [elite0.max_hp, elite0.atk])
	var has_mat := false
	for it in api.get_bag_info().get("items", []):
		if String(it.get("name", "")) == "鎏金珊瑚":
			has_mat = true
	_ok(has_mat, "精英猎杀道入口额外奖励「鎏金珊瑚 ×1」进入背包")

	print("=== C. 第3层：三个房间顺序推进 ===")
	api.reset_to_floor(3)
	arena.call("rebuild_current_floor")
	await _wait(0.2)
	var first_live: int = int((arena.call("get_room_progress") as Dictionary).get("enemies_alive", 0))
	await _clear_live(arena)
	await _advance(arena)
	var mid: Dictionary = arena.call("get_room_progress")
	_ok(int(mid.get("room_index", -1)) == 1 and int(mid.get("enemies_alive", 0)) > 0 and int(mid.get("room_total", 0)) == 3,
		"第1房清场 → 第2/3房（%d只敌人）" % int(mid.get("enemies_alive", 0)))
	_ok(not _has_stairs(arena) and not (arena.get("_room_gate_rec") as Dictionary).is_empty(), "中间房仍有探索门、无楼梯")
	await _clear_live(arena)
	await _advance(arena)
	var endp: Dictionary = arena.call("get_room_progress")
	_ok(int(endp.get("room_index", -1)) == 2 and int(endp.get("enemies_alive", 0)) > 0 and _has_stairs(arena),
		"第2房清场 → 第3/3房终殿：敌人生成且楼梯出现")
	_ok(first_live > 0, "第3层第1房初始也有敌人（%d）" % first_live)

	print("=== D. Boss层不被房间流干扰 ===")
	api.reset_to_floor(5)
	arena.call("rebuild_current_floor")
	await _wait(0.2)
	var bp: Dictionary = arena.call("get_room_progress")
	_ok(int(bp.get("room_total", 0)) == 1 and bool(bp.get("prep_phase", false)) and (arena.get("_room_gate_rec") as Dictionary).is_empty(),
		"Boss层固定单房、走战前整备，不生成普通探索门")
	print("V2MULTIROOM_ASSERTIONS=%d" % checks)
	print("V2MULTIROOM_RESULT=", "PASS" if fails == 0 else "FAIL")
	quit(0 if fails == 0 else 1)
