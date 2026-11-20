extends SceneTree

## 第六十四轮：斜走修复的**真实窗口**目视确认（用户 m07491）。
##
## headless 探针（`tools/verify_move_corner.gd`）用「到 L 形折线的偏离」把行为测死了，
## 但那个判定是数出来的，不是看出来的。这份脚本做两件事：
##   1. 在拐弯补间的**中间时刻**连拍 3 张图 —— 如果还在斜切，前两张里人物会
##      出现在两个格子的对角连线上；修好之后前两张应该分别在「第一格的后半程」
##      和「拐角格中心附近」。
##   2. 打印三个采样时刻的行进坐标，肉眼可对（前一段只该变 x，后一段只该变 y）。
##
##   ⚠️ 必须窗口模式跑（要 get_viewport().get_texture()）：
##     APPDATA=<可写目录> Godot --path . --script res://tools/shot_walk_corner.gd
##
## 输出：_shot_walk_corner_0.png / _1.png / _2.png（2400×1350）

const STEP_ANIM_WAIT_CANDIDATE := 0.02


func _wait(t: float) -> void:
	await create_timer(t).timeout


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var main: Node = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	await _wait(1.4)

	var api: Object = main.get("_api")
	var board: Node = main.get_node("Board")
	api.set_monster_ai_enabled(false)
	await _wait(0.3)

	var a_cell: Vector2i = board.player_cell()
	print("START cell=", a_cell, " _player_px=", board._player_px,
		" tile=", board.tile_size, " MOVE_DUR=", board.MOVE_DUR)

	# ⚠️ `MOVE_DUR` 是 **const**，改不了。要放慢只能动 `Engine.time_scale`
	# —— 它同时缩放缓动补间与 `create_timer()`，所以下面所有时间都是「补间时间」，
	# 相对时序完全不变，只是每段多出 4 倍的帧可以截图。
	# 0.22 秒的补间在 60fps 下只有 13 帧，直接抓容易错过中间时刻。
	Engine.time_scale = 0.25
	print("MOVE_DUR=", board.MOVE_DUR, "  time_scale -> ", Engine.time_scale)

	# 右移一步，然后在 27% 处再向上 —— 正是玩家快速连按两个方向的时序。
	main.call("_on_dir_pressed", Vector2i(1, 0))
	await _wait(STEP_ANIM_WAIT_CANDIDATE * 3.0)
	main.call("_on_dir_pressed", Vector2i(0, -1))

	# 三个采样时刻：第一格走一半 / 到拐角 / 第二格走一半
	var marks := [0.18, 0.36, 0.54]
	for i in range(marks.size()):
		await _wait(float(marks[i]) if i == 0 else float(marks[i]) - float(marks[i - 1]))
		var px: Vector2 = board._player_px
		var cell_px: float = float(board.tile_size)
		var rel: Vector2 = px / cell_px
		print("MARK%d t=%.2f _player_px=%s  (格坐标 %.2f, %.2f)  _player_cell=%s"
			% [i, float(marks[i]), px, rel.x, rel.y, board._player_cell])
		await _shot("_shot_walk_corner_%d.png" % i)

	Engine.time_scale = 1.0
	await _wait(0.8)
	print("END cell=", board._player_cell, " _player_px=", board._player_px)
	quit()


func _shot(name: String) -> void:
	await RenderingServer.frame_post_draw
	var img: Image = root.get_viewport().get_texture().get_image()
	var out := "res://" + name
	img.save_png(out)
	print("SHOT=", out, "  ", img.get_width(), "x", img.get_height())
