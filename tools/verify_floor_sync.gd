extends SceneTree

## 验证：用真实上下楼流程切层时，顶栏/棋盘楼层始终一致
## 跑法： Godot --path . --script res://tools/verify_floor_sync.gd

var main: Node = null
var board: Node = null
var api = null
var fails: Array = []


func _wait(sec: float) -> void:
	await create_timer(sec).timeout


func _initialize() -> void:
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	_run.call_deferred()


func _run() -> void:
	await _wait(1.4)
	board = main.get_node("Board")
	api = main._api
	api.set_monster_ai_enabled(false)

	# 从第 1 层连续上到第 3 层，每层都检查顶栏/棋盘/API 三层是否一致
	for i in range(2):
		var up := _find_type(2)
		if up.x < 0:
			print("本层没有上楼梯")
			break
		var stand := _adjacent(up)
		if stand.x < 0:
			break
		await _walk(stand)
		if board.player_cell() != stand:
			print("走不到楼梯旁 ", stand)
			break
		# 踩上楼梯
		var d: Vector2i = up - board.player_cell()
		main._do_move(d)
		await _wait(0.9)
		await _idle()

		var api_floor := int(api.get_floor())
		var hud_floor := int(main._last_stats.get("floor", -1))
		var top_text := String(main._topbar._lbl_floor.text)
		var board_ok: bool = board.player_cell() == api.get_player_pos()
		var want_label := String(api.get_level_label())
		print("上到第%d层: API=%d stats=%d 顶栏='%s' 棋盘同步=%s"
			% [api_floor, api_floor, hud_floor, top_text, board_ok])

		_assert(top_text == want_label,
			"顶栏关卡标签与 API 一致（'%s' vs %s）" % [top_text, want_label])
		_assert(hud_floor == api_floor, "stats.floor 与 API 一致")
		_assert(board_ok, "棋盘玩家位置与 API 一致")

	# 再下楼一次验证反向
	var down := _find_type(3)
	if down.x >= 0:
		var stand2 := _adjacent(down)
		if stand2.x >= 0:
			await _walk(stand2)
			var d2: Vector2i = down - board.player_cell()
			main._do_move(d2)
			await _wait(0.9)
			await _idle()
			var af := int(api.get_floor())
			var tt := String(main._topbar._lbl_floor.text)
			var want2 := String(api.get_level_label())
			print("下楼后: API=%d 顶栏='%s'" % [af, tt])
			_assert(tt == want2, "下楼后顶栏一致（'%s' vs %s）" % [tt, want2])

	print("FLOORSYNC_RESULT=", "PASS" if fails.is_empty() else "FAIL")
	for f in fails:
		print("  FAILED: ", f)
	quit()


func _idle() -> void:
	var g := 0
	while main._busy and g < 60:
		g += 1
		await _wait(0.08)
	await _wait(0.2)


func _find_type(t: int) -> Vector2i:
	for y in range(11):
		for x in range(11):
			if int(api.get_tile_info(x, y).get("type", -1)) == t:
				return Vector2i(x, y)
	return Vector2i(-1, -1)


func _adjacent(c: Vector2i) -> Vector2i:
	for d in [Vector2i(0, 1), Vector2i(0, -1), Vector2i(-1, 0), Vector2i(1, 0)]:
		var n: Vector2i = c + d
		if n.x < 0 or n.y < 0 or n.x >= 11 or n.y >= 11:
			continue
		if bool(api.get_tile_info(n.x, n.y).get("walkable", false)):
			return n
	return Vector2i(-1, -1)


func _walk(target: Vector2i) -> void:
	var guard := 0
	while board.player_cell() != target and guard < 200:
		guard += 1
		var d: Vector2i = target - board.player_cell()
		var dir := Vector2i.ZERO
		if d.x != 0:
			dir = Vector2i(signi(d.x), 0)
		elif d.y != 0:
			dir = Vector2i(0, signi(d.y))
		if dir == Vector2i.ZERO:
			return
		var before: Vector2i = board.player_cell()
		main._do_move(dir)
		await _wait(0.14)
		if board.player_cell() == before:
			return


func _assert(cond: bool, desc: String) -> void:
	if cond:
		print("PASS  ", desc)
	else:
		print("FAIL  ", desc)
		fails.append(desc)
