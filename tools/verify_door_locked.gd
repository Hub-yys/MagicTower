extends SceneTree

## Lead 验证问题3(b)：无钥匙时门必须挡住玩家，**不能穿过去**。
## 用第 5 层的蓝门（初始蓝钥匙=0）。
## 跑法： Godot --headless --path . --script res://_lead_door_locked.gd

var main: Node = null
var board: Node = null
var api = null
var fails: Array = []


func _initialize() -> void:
	print("DOORLOCKED_BEGIN")
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	_run.call_deferred()


func _run() -> void:
	await _wait(1.0)
	board = main.get_node("Board")
	api = main._api

	# 找第一层带蓝门的关卡（蓝门从第三章 3-1 起才有；旧版写死第 5 层）。
	var floor_no := -1
	var door := Vector2i(-1, -1)
	for f in range(1, int(api.get_max_floor()) + 1):
		api.reset_to_floor(f)
		var d := _find_type(5)
		if d.x >= 0:
			floor_no = f
			door = d
			break
	board.refresh_all()
	await _wait(0.4)

	var stand := _adjacent_walkable(door)
	var keys: int = int(api.get_stats().key_blue)
	print("   第%d层 蓝门=%s 落点=%s 蓝钥匙=%d" % [floor_no, str(door), str(stand), keys])
	_assert(floor_no > 0, "找到带蓝门的关卡")
	_assert(keys == 0, "初始蓝钥匙为 0（缺钥匙场景成立）")
	_assert(door.x >= 0 and stand.x >= 0, "找到蓝门与落点")

	# 把玩家挪到落点（C++ + 表现层）
	await _walk_api_to(stand)
	board.set_player_cell(api.get_player_pos(), false)
	var before: Vector2i = api.get_player_pos()
	print("   玩家=", before, " 面向蓝门")

	# 真实触发一次移动（走完整演出链路）
	var dir: Vector2i = door - before
	await main._do_move(dir)
	await _wait(0.7)

	var after: Vector2i = api.get_player_pos()
	var cached: Dictionary = board._tile_at(door)
	var dtype := int(cached.get("type", -1))
	var bcell: Vector2i = board.player_cell()
	var px: Vector2 = board._player_px
	var expect_px := Vector2(before) * float(board.tile_size)

	print("   结果: C++玩家 ", before, "->", after, " 门格type=", dtype,
		" 表现层玩家=", bcell, " px=", px)

	_assert(after == before, "问题3 C++ 玩家没穿过去（原地不动）")
	_assert(dtype == 5, "问题3 蓝门仍在（未被打开/穿过）")
	_assert(bcell == before, "问题3 表现层玩家没穿过去 (%s)" % bcell)
	_assert(px.distance_to(expect_px) < 0.01, "问题3 玩家绘制坐标原地归位")

	print("DOORLOCKED_RESULT=", "PASS" if fails.is_empty() else "FAIL")
	for f in fails:
		print("  FAILED: ", f)
	quit()


func _walk_api_to(target: Vector2i) -> void:
	var guard := 0
	while api.get_player_pos() != target and guard < 300:
		guard += 1
		var cur: Vector2i = api.get_player_pos()
		var d: Vector2i = target - cur
		var dir := Vector2i.ZERO
		if d.x != 0: dir = Vector2i(signi(d.x), 0)
		elif d.y != 0: dir = Vector2i(0, signi(d.y))
		if dir == Vector2i.ZERO: break
		var r: Dictionary = api.try_move(dir.x, dir.y)
		var t := String(r.get("type", ""))
		if t in ["blocked", "door_locked", "none", "combat_lose"]:
			break
		if api.get_player_pos() == cur:
			break


func _find_type(t: int) -> Vector2i:
	for y in range(11):
		for x in range(11):
			if int(api.get_tile_info(x, y).get("type", -1)) == t:
				return Vector2i(x, y)
	return Vector2i(-1, -1)


func _adjacent_walkable(door: Vector2i) -> Vector2i:
	for d in [Vector2i(0, 1), Vector2i(0, -1), Vector2i(-1, 0), Vector2i(1, 0)]:
		var c: Vector2i = door + d
		if c.x < 0 or c.y < 0 or c.x >= 11 or c.y >= 11: continue
		if bool(api.get_tile_info(c.x, c.y).get("walkable", false)):
			return c
	return Vector2i(-1, -1)


func _assert(cond: bool, desc: String) -> void:
	if cond:
		print("PASS  ", desc)
	else:
		print("FAIL  ", desc)
		fails.append(desc)


func _wait(sec: float) -> void:
	await create_timer(sec).timeout
