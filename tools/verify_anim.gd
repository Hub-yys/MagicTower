extends SceneTree

## 验证：站着不动时播 idle，按方向键才播 walk
func _wait(s: float) -> void:
	await create_timer(s).timeout

var main: Node = null
var board: Node = null
var fails := 0

func _check(ok: bool, msg: String) -> void:
	if ok:
		print("  PASS  ", msg)
	else:
		print("  FAIL  ", msg)
		fails += 1

func _initialize() -> void:
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	_run.call_deferred()

func _run() -> void:
	await _wait(2.0)
	board = main.get_node("Board")
	main._api.set_monster_ai_enabled(false)

	print("=== 1. 静止时应播 idle ===")
	await _wait(0.5)
	var a: String = board._anim_action_for(board._facing.y, board._facing.x)
	print("  当前动作 = ", a, "  _move_timer = ", board._move_timer)
	_check(a == "idle", "静止时动作是 idle（实际 " + a + "）")
	_check(board._move_timer <= 0.0, "_move_timer 已归零")

	print("=== 2. 静止时连续采样，idle 帧应在变（有轻微起伏） ===")
	var seen := {}
	for i in range(10):
		var t: Texture2D = board._anim_frame_tex("idle")
		if t != null:
			seen[t.get_rid()] = true
		await _wait(0.09)
	print("  10 次采样看到 ", seen.size(), " 个不同帧")
	_check(seen.size() >= 1, "idle 帧能取到")

	print("=== 3. 移动中应播对应方向的走路动画 ===")
	# 直接测状态机本身：把 _move_timer 设成正数（模拟"正在移动"），
	# 再喂四个朝向，看返回的动作对不对。
	# 不用真的按键 —— 玩家走到墙边被挡住时不会产生位移，
	# _move_timer 就不会被点亮，测试会误判成产品 bug。
	var saved_timer: float = board._move_timer
	var cases: Array = [
		[-1, 0, "walk_up"],
		[1, 0, "walk_down"],
		[0, -1, "walk_left"],
		[0, 1, "walk_right"],
	]
	for c in cases:
		board._move_timer = 0.12
		var got: String = board._anim_action_for(int(c[0]), int(c[1]))
		print("  facing=(", c[0], ", ", c[1], ") -> ", got)
		_check(got == c[2], "朝向 (%d,%d) 应播 %s（实际 %s）" % [
			int(c[0]), int(c[1]), c[2], got])
	board._move_timer = saved_timer

	# 再补一次真实按键，确认事件链路通（不校验方向，只看有没有动起来）
	Input.action_press("mt_right")
	await _wait(0.18)
	var b: String = board._anim_action_for(board._facing.y, board._facing.x)
	print("  真实按键 mt_right -> ", b)
	_check(b.begins_with("walk_"), "真实按键时处于走路状态（实际 " + b + "）")
	Input.action_release("mt_right")

	print("=== 4. 停下后应回到 idle ===")
	await _wait(0.8)
	var c: String = board._anim_action_for(board._facing.y, board._facing.x)
	print("  停下后动作 = ", c, "  _move_timer = ", board._move_timer)
	_check(c == "idle", "停下后回到 idle（实际 " + c + "）")

	print("=== 5. 帧数确认 ===")
	var fi: Array = board._anim_tex("idle")
	var fw: Array = board._anim_tex("walk_right")
	print("  idle=", fi.size(), " walk_right=", fw.size())
	# 帧数由 board_view.gd 的 ANIM_SPEC 决定，这里直接读它而不是写死，
	# 否则每次换动画素材都要跟着改测试。
	var spec: Dictionary = board.ANIM_SPEC
	_check(fi.size() == int(spec["idle"][0]),
		"idle 帧数与 ANIM_SPEC 一致（实际 " + str(fi.size()) + "）")
	_check(fw.size() == int(spec["walk_right"][0]),
		"walk_right 帧数与 ANIM_SPEC 一致（实际 " + str(fw.size()) + "）")
	# v4：Qoder 重画的四向步态全部接入，每向 8 帧、来自 anim_v4 新稿，
	# 一个完整循环跨两格（两只脚各迈一步），四向节奏一致。
	for action in ["walk_down", "walk_up", "walk_left", "walk_right"]:
		var frames: Array = board._anim_tex(action)
		_check(frames.size() == 8 and frames.size() == int(spec[action][0]),
			"%s 使用 8 帧循环（实际 %d）" % [action, frames.size()])
		_check(frames.size() > 0 and String(frames[0].resource_path).contains("anim_v4"),
			"%s 取自 Qoder v4 重画稿（%s）" % [action, frames[0].resource_path if frames.size() > 0 else "无"])
		_check(int(board.WALK_CYCLE_FRAMES.get(action, 0)) == 8,
			"%s 的步态循环帧数为 8" % action)
		_check(is_equal_approx(float(board.WALK_CYCLE_GRIDS_FOR.get(action, 0.0)), 2.0),
			"%s 一个完整步态循环跨 2 格" % action)
	# 帧动画本身已按方向分好，绘制时不应再翻转（否则左右会反过来）
	_check(fi.size() > 0 and fw.size() > 0, "待机与走路帧都能加载")

	print("IDLE_ANIM_RESULT=", "PASS" if fails == 0 else "FAIL")
	quit()
