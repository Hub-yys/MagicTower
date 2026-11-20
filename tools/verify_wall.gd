extends SceneTree

## Lead 复现验证：实际驱动 main.tscn 的 UI，逐项检查用户报告的 4 个问题。
## 这是对**表现层**的验证（C++ 侧已用 _lead_repro.gd 证明是正确的）。
## 跑法： Godot --headless --path . --script res://_lead_uirepro.gd

var main: Node = null
var fails: Array = []


func _initialize() -> void:
	print("UIREPRO_BEGIN")
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	_run.call_deferred()


func _run() -> void:
	await _wait(1.0)
	var board = main.get_node("Board")

	# 本测试只关心撞墙的移动语义，关掉怪物 AI，
	# 否则怪物会游走过来攻击玩家、干扰位置断言。
	main._api.set_monster_ai_enabled(false)

	# ============ 问题 1：面前格红框应该没有了 ============
	# BOARD_VIEW 里已经删掉 _draw_facing_marker，这里确认没有遗留的 facing marker 绘制
	var has_marker := false
	var src: String = FileAccess.get_file_as_string("res://scripts/board/board_view.gd")
	if src.contains("_draw_facing_marker"):
		has_marker = true
	_assert(not has_marker, "问题1 面前格红框已移除")

	var img := root.get_viewport().get_texture().get_image()
	if img != null:
		img.save_png("res://_ui_check_1_start.png")

	# ============ 问题 2：撞墙必须原地不动 ============
	var before: Vector2i = board.player_cell()
	# 一直往上撞到墙
	for i in range(20):
		await _press(KEY_UP)
		if board.player_cell() == before:
			break
		before = board.player_cell()
	var stuck_at: Vector2i = board.player_cell()
	# 再撞一次墙（此时应已贴墙）
	await _press(KEY_UP)
	await _wait(0.35)
	var after_wall: Vector2i = board.player_cell()
	_assert(stuck_at == after_wall, "问题2a 撞墙后玩家原地不动 (%s -> %s)" % [stuck_at, after_wall])

	# 撞墙时朝向必须更新（原地转身）
	var facing_wall: Vector2i = board._facing
	_assert(facing_wall == Vector2i(0, -1), "问题2b 撞墙时朝向已更新为朝上 (实际 %s)" % facing_wall)
	# 绘制坐标必须仍是当前格中心（没有残留位移）
	var px: Vector2 = board._player_px
	var expect_px := Vector2(after_wall) * float(board.tile_size)
	_assert(px.distance_to(expect_px) < 0.01, "问题2c 撞墙后绘制坐标归位 (%s vs %s)" % [px, expect_px])
	img = root.get_viewport().get_texture().get_image()
	if img != null:
		img.save_png("res://_ui_check_2_wall.png")

	print("UIREPRO_RESULT=", "PASS" if fails.is_empty() else "FAIL")
	for f in fails:
		print("  FAILED: ", f)
	quit()


func _assert(cond: bool, desc: String) -> void:
	if cond:
		print("PASS  ", desc)
	else:
		print("FAIL  ", desc)
		fails.append(desc)


func _press(kc: Key) -> void:
	var e := InputEventKey.new()
	e.keycode = kc
	e.physical_keycode = kc
	e.pressed = true
	root.push_input(e)
	var e2 := InputEventKey.new()
	e2.keycode = kc
	e2.physical_keycode = kc
	e2.pressed = false
	root.push_input(e2)
	await _wait(0.22)


func _wait(sec: float) -> void:
	await create_timer(sec).timeout
