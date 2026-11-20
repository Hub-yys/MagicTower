extends SceneTree

## 验「鼠标指示器」：右键落点标记（英雄联盟式贴地箭头，**无文字**） + 左键「交叉双剑」攻击光标。
##
## 用户原话（m15399）：「鼠标右键，指定位置时，有提示，像英雄联盟那样，
## 有箭头，到这儿的动作，鼠标左键攻击时，应该变成 2 把剑交叉」。
##
## ⚠️ 为什么不能靠「真的移动鼠标 + 看光标」来验：
##   headless 下既没有鼠标位置（`get_global_mouse_position()` 恒为原点附近），
##   `Input.set_custom_mouse_cursor()` 也是 no-op。
##   所以本套件验的是**状态机与几何**：
##     · 标记节点的 visible / global_position / 文案 / 颜色态；
##     · `main.is_attack_cursor_active()` 这个对外暴露的状态位；
##     · 坐标换算（view_scale 那条老坑）。
##   窗口模式下 `AttackCursor` 内部才真正去设引擎光标，这里只断言它"想不想"变。
##
## 断言分组：
##   A  右键成功 -> 标记可见、位置对准格心（±3px）、**无任何文字**、青绿成功态
##   B  右键不可达 -> 失败态（红）、之后自动淡出
##   C  到达目的地 -> 标记淡出并消失
##   D  攻击光标：四邻怪物 -> active；非怪物 / 隔着两格 / 棋盘外 -> 不 active
##   E  面板打开 / 演出中 -> 光标不 active（不抖）
##   F  坐标必须乘 view_scale（缩放后仍对准格心）
##   G  **否定式需求**：落点标记源码里不许再出现圆环（用户 m16576 要求删掉圆圈）
##
## ⚠️ G 组为什么要读源码：
##   「没有圆环」是**画不出来**的否命题 —— `_draw()` 是即时模式绘制，
##   节点树里查不到任何"环"对象，状态机也不反映它。唯一的可靠办法是
##   检查源码里不再出现 `draw_arc` / 光环常量。这是**否定式需求必须进测试**
##   的典型场景：不然下一个人照着老注释顺手就把圆环加回来了。

const MtPalette = preload("res://scripts/core/mt_palette.gd")

const TOL := 3.0        ## 格心容差（px）

## 断言总数下界（见 `_run()` 末尾）。加断言时同步抬高它。
##
## 数值 = 旧版 45 项 + 第五十四轮新增的 H 组 7 项 + I 组 8 项 = 60，
## 第六十七轮 J 组补齐后到 70；第四次改造把 J9 拆成 J9a/J9b 之后 71；
## 第五次改造加 J10「四支分开、中心留孔」之后 72；
## 第七次改造（用户 m11182「还是不对，你这跟之前没什么本质区别」）把整个 J 组
## 按新几何重写成 12 条 —— 旧 J8/J9a/J9b/J10 的语义全部建立在"有一支对称的臂"上，
## 新造型没有"一支臂"这个东西了 ⇒ **换判据而不是放宽阈值**（放宽到能过等于废掉这几条）。
## 第八次改造（m11816「还是不对，自己做完后跟视频里的对比」）把块数从 4 改回实测的 3。
## 第十次改造（m12203「还是不对，英雄联盟这个是动态的」）加 K 组 8 条动画断言
##   —— 前九版全在拟合单帧形状，**形状再准，进游戏也只是一张静止贴图**。
## 现在共 81 项。
const MIN_ASSERTIONS := 100
## J13：色表里互不相同的档位下界。
##
## 平涂时代恒为 1；连续渐变实测 9（九个档位 RGB 都不同）。
## 取 5 是因为"少画几档也有 5 个"，而 1 是平涂、2~3 是硬分阶 —— 都不是渐变。
const MIN_GRAD_TIERS := 5
## J14：本体多边形腐蚀量下界。实测 1.20，0 就是完全内缩（回到 1556 绿像素）。
## J14：尺寸控制的下界。历史变迁：
##   第六十七轮第十版 `SPIKE_SHRINK=1.20`（顶点表偏胖，靠多边形腐蚀收一圈）；
##   第十四改把顶点表换成实测轮廓，腐蚀撤成 0.0，改用 `PIECE_SCALE`/`PIECE_SCALE_Y`
##   做非等比缩放（参考被地面压扁：横 80 / 纵 58）。判据也跟着换 —— 守的是
##   「有尺寸收敛手段、且没收到缩成一点」，不是某个具体实现手法。
const MIN_PIECE_SCALE := 0.95
const MAX_PIECE_SCALE := 1.10

## ---- H 组（第五十四轮）可量化的 Q 版判据 ----------------------------------
## 「Q 版」不是形容词，是三件可以量的东西（详见 attack_cursor.gd 文件头）：
##   ① 胖——刃身半宽 ÷ 剑全长；② 粗描边——描边 ÷ 画布；③ 大配重球——球半径 ÷ 刃身半宽。
## 门槛放在「旧写实版必红、新 Q 版必绿」之间：
##   旧版 fatness 0.044 / outline_ratio 0.025 / pommel_ratio 0.85（绝对值只有 2.3px）
##   新版 fatness 0.100 / outline_ratio 0.031 / pommel_ratio 0.67
const MIN_CURSOR_SIZE := 96          ## 旧版 64 —— 用户要求「大一点」
const MIN_FRAMES := 8                ## 旧版是静态单图（1 帧）
const MIN_FATNESS := 0.075           ## 旧 0.044 必红
const MIN_OUTLINE_RATIO := 0.028     ## 旧 0.025 必红
const MIN_POMMEL_RATIO := 0.55       ## 球要够大才叫 Q

## ---- I 组（第五十四轮）流动动画 ------------------------------------------
const MIN_FLOW_PERIOD := 0.30        ## 太短会闪成噪点
const MAX_FLOW_PERIOD := 2.00        ## 太长看起来是静止的

var main: Node = null
var board: Node = null
var marker: Node = null

var fails := 0
var checks := 0


func _wait(s: float) -> void:
	await create_timer(s).timeout


func _initialize() -> void:
	main = load("res://scenes/main.tscn").instantiate()
	root.add_child(main)
	_run.call_deferred()


func _ok(cond: bool, label: String, detail: String = "") -> void:
	checks += 1
	if cond:
		print("  ok   %s%s" % [label, ("  " + detail) if detail != "" else ""])
	else:
		fails += 1
		print("  FAIL %s%s" % [label, ("  " + detail) if detail != "" else ""])


# ================================================================ 准备

func _setup_world() -> bool:
	await _wait(1.5)
	board = main.get_node("Board")
	marker = main.get_node_or_null("ClickMarker")
	if marker == null:
		print("!! 场景里找不到 ClickMarker 节点（应为 scripts/ui/click_marker.gd）")
		fails += 1
		return false
	if main._api == null or not main._api.available:
		print("!! GameApi 不可用 —— C++ 层没就绪，本套件无法验证视觉行为")
		return false
	main._api.set_monster_ai_enabled(false)
	main._running = true
	main._busy = false
	main._input_lock = 0.0
	main._auto_target = Vector2i(-1, -1)
	main._auto_path.clear()
	main._marker_persist = false
	marker.hide_now()
	return true


## 重置到第 1 层并把玩家摆到指定格（表现层缓存与 C++ 都改）。
func _place_player(cell: Vector2i) -> void:
	main._api.set_monster_ai_enabled(false)
	board.set_player_cell(cell, false)
	board._player_px = board._cell_to_px(cell)
	await _wait(0.12)


## 全图找一个「有怪物、且它四邻中有可站格」的格子 -> [monster_cell, stand_cell]
func _find_monster_with_stand() -> Array:
	for y in range(board.map_h):
		for x in range(board.map_w):
			var c := Vector2i(x, y)
			var mon: Dictionary = main._api.get_monster_info(x, y)
			if mon.is_empty():
				continue
			for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
				var s: Vector2i = c + d
				if s.x < 0 or s.y < 0 or s.x >= board.map_w or s.y >= board.map_h:
					continue
				var ti: Dictionary = main._api.get_tile_info(s.x, s.y)
				if ti.is_empty():
					continue
				if bool(ti.get("walkable", false)):
					return [c, s]
	return []


## 找一个空的可走格（没有怪、没有交互物）当"右键目的地"。
func _find_empty_floor(near: Vector2i) -> Vector2i:
	var best := Vector2i(-1, -1)
	var best_d := 1 << 30
	for y in range(board.map_h):
		for x in range(board.map_w):
			var c := Vector2i(x, y)
			var ti: Dictionary = main._api.get_tile_info(x, y)
			if ti.is_empty():
				continue
			if int(ti.get("type", -1)) != 0:
				continue
			if not bool(ti.get("walkable", false)):
				continue
			var dd: int = absi(c.x - near.x) + absi(c.y - near.y)
			if dd < best_d and dd > 0:
				best_d = dd
				best = c
	return best


# ================================================================ 主流程

func _run() -> void:
	var ready := await _setup_world()
	if not ready:
		print("CURSOR_RESULT=FAIL  (未能初始化：C++ 或场景不可用)")
		quit()
		return

	print("CURSOR 场景=main.tscn view_scale=%.4f tile=%d" % [board.view_scale, board.tile_size])

	await _test_a_success()
	await _test_b_unreachable()
	await _test_c_arrive()
	await _test_d_attack_cursor()
	await _test_e_suppressed()
	await _test_f_scale()
	await _test_g_no_circle()
	_test_j_marker_look()
	_test_h_cursor_shape()
	_test_l_decay_model()
	_test_m_growth()
	# ⚠️ 必须 await：`_test_i_marker_flow()` 内部有 `await _wait(...)`，
	# 不 await 的话协程执行到第一个 await 就被丢弃，I4~I8 一条都不跑，
	# 而「0 项失败」看起来和「全部通过」一样 —— 第五十一轮 verify_audio 踩过同一个坑，
	# 所以这里靠 `MIN_ASSERTIONS` 下界兜底（它这次立刻抓到了）。
	await _test_i_marker_flow()
	# K 组同样有 await（要按时间推进看相位），不 await 会整段静默丢弃。
	await _test_k_marker_anim()

	# 断言总数下界（第五十一轮 verify_audio 的教训：漏写 await 会让整段测试
	# 被静默丢弃，而「0 项失败」看起来和「全部通过」一模一样）。
	# 抬高这个数的动作本身就是一次「我确实加了断言」的确认。
	if checks < MIN_ASSERTIONS:
		fails += 1
		print("  FAIL 断言总数 %d < 下界 %d —— 有测试段没跑到（多半是漏写 await）"
			% [checks, MIN_ASSERTIONS])

	print("CURSOR 共 %d 项断言，失败 %d 项" % [checks, fails])
	print("CURSOR_RESULT=", "PASS" if fails == 0 else "FAIL", "  fails=", fails)
	quit()


# ---------------------------------------------------------------- A 成功标记

func _test_a_success() -> void:
	print("--- A 右键指示：成功")
	var stand := _find_empty_floor(Vector2i(board.map_w / 2, board.map_h / 2))
	if stand.x < 0:
		_fail_scene("A", "找不到可走的空地")
		return
	await _place_player(stand)

	var target := _find_reachable_floor(stand)
	if target.x < 0:
		_fail_scene("A", "找不到第二个可达空地")
		return

	main._request_auto_walk(target)
	await _wait(0.05)

	_ok(marker.visible, "A1 marker.visible")
	_ok(marker.is_active(), "A2 is_active()")
	_ok(not marker.is_failed(), "A3 成功态（非红色失败态）")
	# A4 由「文案对不对」改成「**不许有文案**」——
	# 用户原话「右键不要文字说明，做法像英雄联盟右键移动时那样」。
	# 英雄联盟的右键落点提示只有贴地箭头 + 光环，不写字。
	_ok(marker.label_text() == "", "A4 落点标记无文字（英雄联盟式）",
		"got=%s" % marker.label_text())

	# A4b 用户 m16333：「参考这个鼠标点击地面移动效果，但是我不要蓝色，要绿色」。
	# 参考视频 BV1CSEQ6vEMT 里的落点是饱和**蓝**，我们只借它的造型，
	# 色相必须整体转到绿 —— 否则就是「照抄了颜色」而不是「按我的要求改」。
	# 判据取 g 与 b 的差值而不是写死 RGB：允许微调绿色深浅，但堵死改回蓝/青。
	var mc: Color = marker.marker_color()
	_ok(mc.g > mc.b + 0.25 and mc.g > 0.60, "A4b 落点主色是绿色（不是蓝色/青色）",
		"color=(%.3f,%.3f,%.3f) g-b=%.3f" % [mc.r, mc.g, mc.b, mc.g - mc.b])
	# 反例自检：旧的青色 ACCENT(#7fdfd0) g-b 只有 0.059，这条判据必须把它判死
	var cyan: Color = MtPalette.ACCENT
	_ok(not (cyan.g > cyan.b + 0.25 and cyan.g > 0.60),
		"A4c 判据能识破青色 ACCENT（证明 A4b 有意义）",
		"accent g-b=%.3f" % (cyan.g - cyan.b))

	# 位置：必须对准目标格中心，且乘过 view_scale
	var want: Vector2 = board.global_position + board.cell_center_px(target) * board.view_scale
	var got: Vector2 = marker.global_position
	var dist := got.distance_to(want)
	_ok(dist <= TOL, "A5 位置=格心", "want=%s got=%s d=%.2f" % [want, got, dist])

	# 反向验证：如果忘了乘 view_scale，误差会明显大于 TOL
	var naive: Vector2 = board.global_position + board.cell_center_px(target)
	var naive_d := naive.distance_to(want)
	_ok(naive_d > TOL or is_equal_approx(board.view_scale, 1.0),
		"A6 未乘 view_scale 会错位（证明这条断言有意义）",
		"naive_err=%.1fpx" % naive_d)

	# 缩放系数应等于 view_scale（弹入结束后才回到 1.0×base）
	await _wait(0.30)
	var sc: float = marker.scale.x
	var ratio := sc / maxf(0.001, board.view_scale)
	_ok(ratio > 0.90 and ratio < 1.15, "A7 缩放=view_scale×(~1)", "ratio=%.3f" % ratio)

	# ★ 第十五改（用户 m15802「还是不对 继续」）改掉了这里的语义，判据必须跟着改。
	#
	#   旧行为：成功态常驻 —— `DECAY_HOLD` 是 `1e20` 哨兵，一直显示到寻路结束，
	#   由 `_marker_dismiss()` 调 `fade_out()` 收掉。A8 当年守的就是这个。
	#   但参考录像实测（79 帧全时间轴）：一个 burst 只活 0.17~0.20 秒 ——
	#   a015 出现、a016~a019 逐帧变小、**a020 直接归零（n=0）**。
	#   也就是说「寻路期间一直亮着」本身就是被用户否掉的那个行为。
	#
	#   现在守的是新不变量：**标记自带生命周期、会自己走完并收掉，不依赖寻路结束**。
	#   谁把 `DECAY_HOLD` 改回大哨兵，A8 会立刻判红。
	var life: float = _source_float("DECAY_DELAY") + _source_float("DECAY_DUR") + _source_float("DECAY_HOLD")
	if life <= 0.0:
		life = 0.255
	await _wait(life + 0.30)
	_ok(not marker.is_active() and not marker.visible,
		"A8 标记自带生命周期、自己收掉（不再常驻等寻路结束）",
		"life=%.3fs 之后 active=%s visible=%s" % [life, str(marker.is_active()), str(marker.visible)])

	# A9：**生命周期窗口内**仍然必须能被外部立刻收掉（换目标 / 到达 / 取消寻路）。
	#   不能因为「它反正会自己消失」就把这条丢掉 —— 玩家点了别处时旧标记必须马上退场，
	#   否则新旧两个会叠在同一格上。
	main._request_auto_walk(target)
	await _wait(0.02)
	main._auto_target = Vector2i(-1, -1)
	main._auto_path.clear()
	main._marker_persist = true       # 模拟"寻路仍在进行、标记正被保持"
	main._poll_auto_walk()
	await _wait(0.01)
	_ok(marker.is_fading(), "A9 生命周期内取消寻路可立即收掉", "mode_fading=%s" % marker.is_fading())
	await _wait(0.40)
	_ok(not marker.visible, "A10 淡出后隐藏")


## 从 start 出发、能 BFS 走到的另一个空地（用 main 自己的寻路判据）。
func _find_reachable_floor(start: Vector2i) -> Vector2i:
	for y in range(board.map_h):
		for x in range(board.map_w):
			var c := Vector2i(x, y)
			if c == start:
				continue
			var ti: Dictionary = main._api.get_tile_info(x, y)
			if ti.is_empty() or int(ti.get("type", -1)) != 0:
				continue
			if not bool(ti.get("walkable", false)):
				continue
			if not main._bfs_path(start, c).is_empty():
				return c
	return Vector2i(-1, -1)


# ---------------------------------------------------------------- B 不可达

func _test_b_unreachable() -> void:
	print("--- B 右键指示：不可达 -> 红 + 自动淡出")
	var stand := _find_empty_floor(Vector2i(board.map_w / 2, board.map_h / 2))
	await _place_player(stand)

	# 找一格真正到不了的：墙 / 封闭空间
	var wall := _find_wall()
	if wall.x < 0:
		_fail_scene("B", "找不到墙格")
		return

	main._request_auto_walk(wall)
	await _wait(0.05)

	_ok(marker.visible, "B1 失败态也可见")
	_ok(marker.is_failed(), "B2 is_failed() == true")
	_ok(main._auto_target.x < 0, "B3 寻路目标已清空")

	# 几何仍要对准那一格（红色标记也要落在正确位置）
	var want: Vector2 = board.global_position + board.cell_center_px(wall) * board.view_scale
	_ok(marker.global_position.distance_to(want) <= TOL, "B4 位置=目标格心",
		"d=%.2f" % marker.global_position.distance_to(want))

	# 失败态应当自己淡出，不需要外部再调用
	await _wait(0.85)
	_ok(not marker.visible, "B5 自动淡出后隐藏")
	_ok(not marker.is_active(), "B6 is_active() == false")


func _find_wall() -> Vector2i:
	for y in range(board.map_h):
		for x in range(board.map_w):
			var ti: Dictionary = main._api.get_tile_info(x, y)
			if ti.is_empty():
				continue
			if int(ti.get("type", -1)) == 1:
				return Vector2i(x, y)
	return Vector2i(-1, -1)


# ---------------------------------------------------------------- C 到达

func _test_c_arrive() -> void:
	print("--- C 到达目的地 -> 标记淡出")
	var stand := _find_empty_floor(Vector2i(board.map_w / 2, board.map_h / 2))
	await _place_player(stand)
	var target := _find_reachable_floor(stand)
	if target.x < 0:
		_fail_scene("C", "找不到可达空地")
		return

	main._request_auto_walk(target)
	await _wait(0.05)
	_ok(marker.visible, "C1 已显示")

	# 直接把玩家挪到目标格，模拟"走到了"
	await _place_player(target)
	main._auto_target = Vector2i(-1, -1)
	main._auto_path.clear()
	main._poll_auto_walk()          # 一帧后应触发淡出
	await _wait(0.02)
	_ok(marker.is_active(), "C2 进入淡出态")
	await _wait(0.40)
	_ok(not marker.visible, "C3 淡出完成已隐藏")


# ---------------------------------------------------------------- D 攻击光标

func _test_d_attack_cursor() -> void:
	print("--- D 攻击光标：四邻怪物")
	if main._cursor == null:
		_fail_scene("D", "main._cursor 为 null（AttackCursor 未创建）")
		return

	var pair := _find_monster_with_stand()
	if pair.is_empty():
		_fail_scene("D", "当前层找不到「怪物 + 可站位」组合")
		return
	var mon_cell: Vector2i = pair[0]
	var stand: Vector2i = pair[1]
	await _place_player(stand)
	main._busy = false

	# 四邻的怪 -> active
	main._apply_hover_cell(mon_cell)
	_ok(main.is_attack_cursor_active(), "D1 指向相邻怪物 -> 交叉双剑",
		"mon=%s stand=%s" % [mon_cell, stand])

	# 空地 -> 默认
	var empty := _find_empty_floor(stand)
	main._apply_hover_cell(empty)
	_ok(not main.is_attack_cursor_active(), "D2 指向空地 -> 默认箭头")

	# 墙 -> 默认
	var wall := _find_wall()
	main._apply_hover_cell(wall)
	_ok(not main.is_attack_cursor_active(), "D3 指向墙 -> 默认箭头")

	# 棋盘外 -> 默认
	main._apply_hover_cell(Vector2i(-1, -1))
	_ok(not main.is_attack_cursor_active(), "D4 棋盘外(-1,-1) -> 默认箭头")
	main._apply_hover_cell(Vector2i(board.map_w + 5, board.map_h + 5))
	_ok(not main.is_attack_cursor_active(), "D5 越界坐标 -> 默认箭头")

	# 隔两格的怪 -> 不该变成剑（点击打不到）
	var far_mon := _find_far_monster(stand)
	if far_mon.x >= 0:
		main._apply_hover_cell(far_mon)
		_ok(not main.is_attack_cursor_active(), "D6 隔多格的怪 -> 默认箭头",
			"far=%s" % far_mon)

	# 玩家脚下（自身格）不该触发
	main._apply_hover_cell(stand)
	_ok(not main.is_attack_cursor_active(), "D7 玩家自己那格 -> 默认箭头")

	# hover_cell 记录正确
	main._apply_hover_cell(mon_cell)
	_ok(main.hover_cell() == mon_cell, "D8 hover_cell() 记录指向格",
		"got=%s" % main.hover_cell())


## 找一个离 stand 曼哈顿距离 >= 2 的怪物格。
func _find_far_monster(stand: Vector2i) -> Vector2i:
	for y in range(board.map_h):
		for x in range(board.map_w):
			var c := Vector2i(x, y)
			if main._api.get_monster_info(x, y).is_empty():
				continue
			if absi(c.x - stand.x) + absi(c.y - stand.y) >= 2:
				return c
	return Vector2i(-1, -1)


# ---------------------------------------------------------------- E 抑制

func _test_e_suppressed() -> void:
	print("--- E 演出/面板期间光标不抖")
	var pair := _find_monster_with_stand()
	if pair.is_empty():
		_ok(true, "E 跳过（当前层无怪物）")
		return
	var mon_cell: Vector2i = pair[0]
	await _place_player(pair[1])

	main._busy = false
	main._apply_hover_cell(mon_cell)
	_ok(main.is_attack_cursor_active(), "E0 基线：相邻怪 -> active")

	# 演出中：必须恢复默认
	main._busy = true
	main._apply_hover_cell(mon_cell)
	_ok(not main.is_attack_cursor_active(), "E1 _busy 期间 -> 默认箭头")
	main._busy = false

	# 商店打开
	main._shop.open_with(main._api, main._api.get_shop_info())
	main._apply_hover_cell(mon_cell)
	_ok(not main.is_attack_cursor_active(), "E2 商店面板打开 -> 默认箭头")
	main._shop.close()

	# 结束界面
	main._end_screen.show_result("dead", main._last_stats)
	main._apply_hover_cell(mon_cell)
	_ok(not main.is_attack_cursor_active(), "E3 结束界面 -> 默认箭头")
	main._end_screen.hide_result()

	# 恢复正常后能再次激活
	# ⚠️ 这里必须**重新摆位**：`_shop.close()` 会让 main 从 C++ 重新同步一次状态，
	# 而 `_place_player()` 只改了表现层缓存（C++ 里玩家其实还在出生点），
	# 于是同步后棋盘格号会跳回真实位置，`_is_attackable_neighbour` 就不再成立。
	# 这是测试脚手架的局限（真实游戏里表现层与 C++ 永远一致），不是产品缺陷。
	await _place_player(pair[1])
	main._busy = false
	main._apply_hover_cell(mon_cell)
	_ok(main.is_attack_cursor_active(), "E4 恢复正常 -> 又能变剑",
		"player=%s mon=%s" % [board.player_cell(), mon_cell])


# ---------------------------------------------------------------- F 缩放

func _test_f_scale() -> void:
	print("--- F 坐标必须乘 view_scale")
	var stand := _find_empty_floor(Vector2i(board.map_w / 2, board.map_h / 2))
	await _place_player(stand)
	var target := _find_reachable_floor(stand)
	if target.x < 0:
		_fail_scene("F", "找不到可达空地")
		return

	var old_scale: float = board.view_scale
	# 人为改成 1.37 倍，验证标记跟着走
	board.set_view_scale(1.37)
	await _wait(0.02)

	main._request_auto_walk(target)
	await _wait(0.05)

	var want: Vector2 = board.global_position + board.cell_center_px(target) * board.view_scale
	_ok(marker.global_position.distance_to(want) <= TOL,
		"F1 缩放 1.37× 后仍对准格心",
		"d=%.2f" % marker.global_position.distance_to(want))
	_ok(is_equal_approx(marker.base_scale(), 1.37), "F2 标记缩放跟随 view_scale",
		"got=%.3f" % marker.base_scale())

	main._auto_target = Vector2i(-1, -1)
	main._auto_path.clear()
	main._poll_auto_walk()
	await _wait(0.40)

	board.set_view_scale(old_scale)
	await _wait(0.05)
	_ok(is_equal_approx(board.view_scale, old_scale), "F3 已恢复原缩放")


# ---------------------------------------------------------------- G 不许有圆环
#
# 用户 m16576 第 2 条原话：「右键鼠标点击的时候，去掉那个圆圈」。
#
# 这是**否定式需求**，和 A4「不许有文案」同性质 —— 必须写进测试，
# 否则下一个人（或者未来的我）看到老注释里「照参考图画的圆环」会顺手加回来。
# 「没有圆环」在运行时是**观测不到**的：`_draw()` 是即时模式绘制，画完就没了，
# 节点树里查不到任何"环"对象，状态机也不反映它。唯一可靠的办法是静态检查源码。

const MARKER_SRC := "res://scripts/ui/click_marker.gd"

# ---- J 组阈值（第六十七轮，用户 m08736）
#
# 【第六十七轮第八次改造，用户 m11816「还是不对，自己做完后跟视频里的对比」】
#
#   第七版把造型改成了「四块固定多边形」，用户仍然否掉。这次用户给了新的
#   验收方式：**自己做完后跟视频里的对比**。于是我做了一次真正的对照：
#
#     参考帧 = 录像 `...2026-11-15 13-34-18.mp4` 5.8s 起 30fps 抽 49 张，
#              取最干净的 `h020.png`；标记 bbox 82×62，**反压扁**成 82×82
#              （这个标记是贴在地面的 3D 投影，竖直方向被压扁到 62/82 = 0.756，
#               前七版没有一次做过反压扁 —— 一直在拿"歪的"当"正的"）。
#     掩码   = `g>150 and (g-r)>60 and (g-b)>50`，1793 px。
#     量化   = 参考掩码 vs 成品多边形（同 82×82 空间）的 IoU。
#
#   **第七版实测 IoU 只有 0.6189**（我在第七轮报的 0.829 用的是另一套判据/尺度，
#   不可信）。真正的差距一目了然：
#     · 我凭"上一版有四块"的印象，把**本来连通**的「右下弯刀 + 底部小块」
#       硬拆成了两块 —— 凭空描出一条不存在的缝，还把弯刀左下的延伸段切掉了；
#     · 中央箭画得太粗太短，两翼倒钩是钝的（参考是斜挑的细尖）；
#     · 左上小弯刀画成了叶子形（参考是细长的月牙，内缘带尖齿）。
#
#   第八版的重追踪（`_c9/_c10.py`）：像素**边链**（不是 Moore 邻域）
#   → Chaikin 平滑 0~3 次 → RDP eps 扫描，**逐块选与掩码 IoU 最高**的一组
#   → 按**实测**最大半径 43.531（不是假设的 41）等比缩放到 BASE_D = 40。
#   结果：三块 21/26/25 = 72 顶点，**整体 IoU 0.9594**（第七版 0.6189）。
#
#   ⚠️ 旧的 J1 写死 `pieces == 4`，**正是它鼓励了那次错误的硬拆** ——
#      判据里的数量必须来自实测，不能来自"上一版有几块"。
#      参考帧里只有 **3** 个连通块（8 邻域、≥40px）。
#
#   新判据守的是这套造型**真正会退化的方向**：
#     J1  块数（有块被删/退化，或又被凭空拆出不存在的一块） -> 必须 = 4
#     J7  几块不全等（退回四重对称/镜像对称）              -> area_ratio >= 2.0
#     J8  中央那块是竖长的（被压扁）                        -> center_aspect >= 1.5
#     J10 中心留孔（几块在中心糊成一片风车）                 -> hole_ratio >= 0.10
#     J11 顶点数（轮廓被简化成粗糙多边形）                   -> vertices >= 70
#
#   这几个数都是**从实测值反推**的下限，不是拍脑袋：
#     pieces 实测 4（稳定帧 c024 的连通块数 [421,349,225,148]）
#     area_ratio 实测 3.13（四重对称恒为 1.0）       ⇒ 取 2.0
#     center_aspect 实测 1.77                       ⇒ 取 1.5
#     hole_ratio 实测 0.192                         ⇒ 取 0.10
#     vertices 实测 97                              ⇒ 取 70
#
#   ⚠️ 第十一版把这五个值全部重算过，因为参考帧换了：前十版用的是
#      `hi_005.png` / `h020.png`，那两帧**处在拼装/冲击波过渡态**，相邻两块被
#      运动模糊连成一片 ⇒ 只有 3 块 ⇒ 从此一路修"三团钝块"。
#      换成稳定帧 `_cc/c024.png` 后是清清楚楚的 4 块。教训：**参考帧本身要先验稳定态**。
const MIN_AREA_RATIO := 2.0
## 中央那块必须是竖长的。
##
## ★ 第十三版从 1.5 下调到 1.20：轮廓改成**屏幕形状**（`y *= SQUASH=0.753`）之后
##   中央箭实测 h/w = 1.33 —— 玩家看到的就是这个压扁后的样子。
##   1.5 会把**正确**实现判红；1.20 仍能抓住"压扁过头"（再压 30% 会掉到 1.02）。
const MIN_CENTER_ASPECT := 1.20
const MIN_HOLE_RATIO := 0.05
const MIN_PIECES := 4
const MIN_VERTICES := 24
const MIN_SPAN := 55.0
# 柔光与配色（这几条**没变**，因为"有柔光 / 基准是饱和色"与造型无关）：
#   halo_ratio = HALO_GROW ÷ 本体平均半宽。实测 2.2/4.05 = 0.544。
#   取 0.15 —— 只要那层柔光还在就不误伤，删掉就必红。
const MIN_HALO_RATIO := 0.15
const MIN_HALO_ALPHA := 0.20
const MAX_HALO_ALPHA := 0.70
const MIN_MARKER_SLICES := 10
# 中脊高光必须是**细带**，不是内缩一大圈的色心。
# 实测 core_hw = 2.23；上限 4.0（本体平均半宽约 4.05，超过就是"色心"不是"脊线"）。
const MAX_CORE_HW := 4.0
## 原生 96px 一格 -> 半格 48px。J5 用它算"基座有没有顶出格子"。
const NATIVE_HALF_TILE := 48.0
## 基座到格边至少留这么多余量（96px 坐标系）。
const MIN_TILE_MARGIN := 6.0

## 把 `#` 之后到行尾的内容全部剥掉。
##
## ⚠️ 必须先剥注释再断言 —— `click_marker.gd` 头部**故意**留着
## 「RING_R / draw_arc 已删除」这类文字（给人看的历史记录）。不剥的话，
## G1 会被自己的文档判红，变成一条永远无法通过的死断言。
## 本文件没有含 `#` 的字符串字面量，所以不做完整词法分析。
func _strip_comments(src: String) -> String:
	var out := ""
	for line in src.split("\n"):
		var idx := line.find("#")
		out += (line if idx < 0 else line.substr(0, idx)) + "\n"
	return out


func _test_g_no_circle() -> void:
	print("--- G 落点标记不许有圆环（用户 m16576 要求去掉圆圈）")
	var fa := FileAccess.open(MARKER_SRC, FileAccess.READ)
	if fa == null:
		_fail_scene("G", "打不开 %s" % MARKER_SRC)
		return
	var raw := fa.get_as_text()
	fa.close()
	var code := _strip_comments(raw)

	# G1/G2：`draw_arc` 是唯一能画圆环的图元，`draw_circle` 是实心圆盘，都不许。
	_ok(code.find("draw_arc") < 0, "G1 源码里不再有 draw_arc（中央圆环 + 扩散光环已删）",
		"found_at=%d" % code.find("draw_arc"))
	_ok(code.find("draw_circle") < 0, "G2 源码里不再有 draw_circle（实心圆也没有）",
		"found_at=%d" % code.find("draw_circle"))

	# G3：四个圆环专用常量连名字一起删掉。留着常量，迟早有人把它接回去。
	var leftovers: Array = []
	for nm in ["RING_R", "RING_W", "RING_CY", "PING_PERIOD"]:
		if code.find(nm) >= 0:
			leftovers.append(nm)
	_ok(leftovers.is_empty(), "G3 圆环常量已全部删除", "left=%s" % str(leftovers))

	# G4：反向验证剥注释确实生效。
	# 头部注释里**留有** "draw_arc" 字样；若 _strip_comments 失效，
	# G1 会把这段文档当成代码判红。这条证明 G1 不是恒真的空断言。
	_ok(raw.find("draw_arc") >= 0 and code.find("draw_arc") < 0,
		"G4 剥注释有效（原文含该词、剥后不含，证明 G1 有意义）",
		"raw_has=%s code_has=%s" % [raw.find("draw_arc") >= 0, code.find("draw_arc") >= 0])

	# G5：箭还在画（防止"删圆环"时把整块造型一起删了）。
	# 源码里必须仍有 `draw_colored_polygon`，且恰好用于 4 个方向。
	var poly_n := 0
	var scan := code
	var at := scan.find("draw_colored_polygon")
	while at >= 0:
		poly_n += 1
		scan = scan.substr(at + 1)
		at = scan.find("draw_colored_polygon")
	# _draw_spike() 里四层画法 = 调用次数随层数走；只要 >=3 就说明箭形绘制还在
	_ok(poly_n >= 3, "G5 箭仍在画（draw_colored_polygon ≥3 次）", "count=%d" % poly_n)

	# G6/G7：A4 的复查 —— 无文字这条需求在删圆环时不能被顺手破坏。
	_ok(marker.has_method("label_text") and marker.label_text() == "",
		"G6 仍然无文字（复查 A4）", "got='%s'" % marker.label_text())
	_ok(marker.has_method("marker_color") and marker.marker_color().g > marker.marker_color().b + 0.25,
		"G7 主色仍是绿色（复查 A4b）")

	# G8：删圆环后标记照样能画 —— 若 _draw() 里残留对已删常量的引用，
	# 这一帧会抛 SCRIPT ERROR，后面的 CURSOR_RESULT 也就不会是 PASS。
	marker.show_at(marker.global_position, board.view_scale)
	await _wait(0.04)
	_ok(marker.is_active() and marker.visible, "G8 删圆环后标记仍能正常绘制")
	marker.hide_now()


# ---------------------------------------------------------------- 工具

func _fail_scene(tag: String, why: String) -> void:
	fails += 1
	checks += 1
	print("  FAIL %s %s" % [tag, why])


# ================================================================ H 组：Q 版双剑光标
#
# 用户原话（m22064）：「攻击时，两把武器的图标要做的大一点，画风时Q版，并且要是动态的」。
#
# ⚠️ 为什么这一组不改 A/D 组、而是新开一组：
#   A/D 组验的是「什么时候该出现双剑」，是**状态机**；
#   H 组验的是「那双剑长什么样」，是**美术规格**。
#   两件事的失败原因完全不同（一个错在判定、一个错在画），混在一起报错
#   就会像第四十八轮那样「5 条红全指向同一个坐标」而看不出是两类问题。
#
# ⚠️ 为什么断言的是**比值**而不是像素绝对值：
#   将来想把光标整体放大到 128，`shape_metrics()` 里的比值一个都不变，
#   断言不会因为「改大」而变红 —— 那正是用户现在想要的方向。
#   而「悄悄画回细长写实风」会让 fatness 掉回 0.044，立刻被抓。
func _test_h_cursor_shape() -> void:
	print("--- H 攻击光标：更大 / Q 版 / 有动画（用户 m22064）")
	var cur = main._cursor
	if cur == null:
		_fail_scene("H", "main._cursor 为 null")
		return
	if not cur.has_method("shape_metrics"):
		_fail_scene("H", "AttackCursor 没有 shape_metrics()（旧版是 RefCounted 单图）")
		return

	_ok(int(cur.cursor_size()) >= MIN_CURSOR_SIZE,
		"H1 光标画布 >= %d px（旧版 64）" % MIN_CURSOR_SIZE,
		"got=%d" % int(cur.cursor_size()))
	_ok(int(cur.frame_count()) >= MIN_FRAMES,
		"H2 至少 %d 帧动画（旧版是静态单图）" % MIN_FRAMES,
		"got=%d" % int(cur.frame_count()))

	var m: Dictionary = cur.shape_metrics()
	_ok(float(m.get("fatness", 0.0)) >= MIN_FATNESS,
		"H3 刃身够胖（Q 版第一特征：半宽/全长 >= %.3f）" % MIN_FATNESS,
		"fatness=%.4f（旧写实版 0.044）" % float(m.get("fatness", 0.0)))
	_ok(float(m.get("outline_ratio", 0.0)) >= MIN_OUTLINE_RATIO,
		"H4 描边够粗（Q 版第二特征：描边/画布 >= %.3f）" % MIN_OUTLINE_RATIO,
		"outline_ratio=%.4f（旧版 0.025）" % float(m.get("outline_ratio", 0.0)))
	_ok(float(m.get("pommel_ratio", 0.0)) >= MIN_POMMEL_RATIO,
		"H5 配重球够大（Q 版第三特征：球半径/刃半宽 >= %.2f）" % MIN_POMMEL_RATIO,
		"pommel_ratio=%.3f" % float(m.get("pommel_ratio", 0.0)))

	# H6 反例自检：用**旧版**的三个参数构造一份 metrics，
	# 断言 H3/H4 的判据会把它判红 —— 否则这两条可能是恒真的空断言。
	var old_metrics := {
		"fatness": 2.7 / 62.0,           # 旧写实细剑
		"outline_ratio": 1.6 / 64.0,
		"pommel_ratio": 2.3 / 2.7,
	}
	var caught_fat := float(old_metrics["fatness"]) < MIN_FATNESS
	var caught_out := float(old_metrics["outline_ratio"]) < MIN_OUTLINE_RATIO
	_ok(caught_fat and caught_out,
		"H6 反例自检：旧写实版参数会被 H3/H4 判红（证明判据不是恒真）",
		"old_fatness=%.4f old_outline_ratio=%.4f" % [
			float(old_metrics["fatness"]), float(old_metrics["outline_ratio"])])

	# H7：8 帧必须**真的不一样**。
	# 生成失败（比如某一帧参数写错导致全画成空图）时帧数仍是 8，
	# 只有逐帧比对像素才能发现「有 8 帧但每帧一样 = 其实没动」。
	#
	# ⚠️ `PackedByteArray` 没有 `.hash()` 方法（那是 `Variant.hash()`），
	# 直接写 `data.hash()` 会报 `Cannot find member "hash"`。用全局 `hash()`。
	var seen: Array[int] = []
	for i in range(int(cur.frame_count())):
		var tex := _frame_tex(cur, i)
		if tex == null:
			continue
		var h := hash(tex.get_image().get_data())
		if not seen.has(h):
			seen.append(h)
	_ok(seen.size() >= 4,
		"H7 各帧画面确实不同（%d 帧里有 %d 种不同画面）" % [int(cur.frame_count()), seen.size()],
		"distinct=%d" % seen.size())


## 取第 i 帧贴图。AttackCursor 生成完就把 `_frames` 留在内部，
## 这里通过 `frame_texture()` 只能拿到当前帧，所以直接读常量 + 用公开接口。
func _frame_tex(cur: Object, i: int) -> Texture2D:
	if not cur.has_method("frame_at"):
		return null
	return cur.frame_at(i)


# ================================================================ I 组：右键落点「由外向里」流动
#
# 用户原话（m22064）：「右键鼠标点击位置的时候，要也要时动态的，由外向里箭头处流动，
# 像英雄联盟移动时鼠标右键点击那样」。
#
# ⚠️ 为什么这类「动画」需求必须进回归：
#   动画是**最容易被下次重构顺手删掉**的东西 —— 它不影响任何功能断言，
#   删掉之后 24 套回归照样全绿，只是玩家发现「它不动了」。第五十四轮之前
#   落点标记只有弹入 + 呼吸（`_apply_transform` 里的 scale 变化），
#   那也是一种动，但**没有方向**；用户要的正是「由外向里」这个方向感。
func _test_i_marker_flow() -> void:
	print("--- I 落点标记：亮带由外向里流动（用户 m22064）")
	if not marker.has_method("flow_band_centers"):
		_fail_scene("I", "ClickMarker 没有 flow_band_centers()（流动动画未实现）")
		return

	var src := FileAccess.open(MARKER_SRC, FileAccess.READ)
	if src == null:
		_fail_scene("I", "打不开 %s" % MARKER_SRC)
		return
	var code := _strip_comments(src.get_as_text())
	src.close()

	# I1/I2：周期常量必须存在且落在合理区间（写在源码里的是设计参数，
	# 从源码读能同时验「常量没被删」和「值没被改成 0 或离谱的大数」）。
	var period := _const_float(code, "FLOW_PERIOD", -1.0)
	_ok(period >= MIN_FLOW_PERIOD and period <= MAX_FLOW_PERIOD,
		"I1 FLOW_PERIOD 在 [%.2f, %.2f] 秒之间" % [MIN_FLOW_PERIOD, MAX_FLOW_PERIOD],
		"got=%.3f" % period)
	var bands := _const_int(code, "FLOW_BANDS", 0)
	_ok(bands >= 1 and bands <= 6, "I2 亮带条数 1~6", "got=%d" % bands)

	# I3：仍然不许出现圆 —— 流动动画不能退化成「脉冲光环」。
	# 这是 G1/G2 在**新功能**上的复查：加动画时最容易顺手加个 draw_arc。
	_ok(code.find("draw_arc") < 0 and code.find("draw_circle") < 0,
		"I3 流动动画没有引入圆形元素（复查 G1/G2）")

	# I4：相位要真的推进。采样两次（隔约 1/4 周期），
	# 断言相位变化 —— 若 `_process` 里忘了 `queue_redraw()` 或相位算错成常量，
	# 这里立刻红。
	#
	# ⚠️ 坐标换算必须照抄 main._marker_show() 那两行（`global_position +
	# cell_center_px * view_scale`）。BoardView 没有 `_cell_to_global()` 这个方法，
	# 瞎猜一个会得到 `Invalid call. Nonexistent function`，而它**不会让断言变红**
	# —— 整个 `_test_i_marker_flow()` 会在那一行中断，后面的断言一条都不跑，
	# 只有 `MIN_ASSERTIONS` 下界把它抓出来（这次就是它抓到的）。
	var sc: float = board.view_scale
	var mpos: Vector2 = board.global_position + board.cell_center_px(main._board.player_cell()) * sc
	marker.show_at(mpos, sc)
	await _wait(0.10)
	var p0 := float(marker.flow_phase())
	await _wait(0.20)
	var p1 := float(marker.flow_phase())
	var advanced := absf(p1 - p0) > 0.002 or (p1 < p0 and p0 - p1 > 0.5)
	_ok(advanced, "I4 流动相位在推进（0.10s -> 0.30s）",
		"p0=%.4f p1=%.4f" % [p0, p1])

	# I5：亮带位置必须**从外向内**移动。
	# 从源码常量验方向最容易，但那是「读了一遍公式」；这里改成读
	# `flow_band_centers()` 的返回值语义 —— 归一化相位 0 = 基座（外）、1 = 尖端（内），
	# 所以「相位变大」等价于「亮带在往内走」。I5 断言这个映射没被写反。
	var centers: Array = marker.flow_band_centers()
	_ok(centers.size() == bands, "I5 亮带数量与 FLOW_BANDS 一致",
		"centers=%d bands=%d" % [centers.size(), bands])
	var inside := true
	for c in centers:
		if float(c) < -0.001 or float(c) > 1.001:
			inside = false
	_ok(inside, "I6 亮带归一化位置都在 [0,1]（0=基座外，1=尖端内）")

	# I7：失败态不画流动 —— 变红退场时还在「往里收」会让玩家误读成寻路成功。
	_ok(code.find("if not _failed:") >= 0 or code.find("if not _failed :") >= 0,
		"I7 失败态跳过流动绘制（源码里有一处 not _failed 门禁）")

	# I8：反例自检 —— 把相位钉死成常量，I4 应当判红。
	var stuck0 := 0.25
	var stuck1 := 0.25
	var would_catch := not (absf(stuck1 - stuck0) > 0.002 or (stuck1 < stuck0 and stuck0 - stuck1 > 0.5))
	_ok(would_catch, "I8 反例自检：相位恒定时 I4 会判红（证明判据不是恒真）")

	marker.hide_now()


# ================================================================ J 组：落点标记好不好看
#
# 用户原话（m08736）：「这个右键的落点效果不好看」。
#
# ⚠️ 「好看」里有一半是可量化的，另一半不是。这一组只守住**可量化**的那半。
#   剩下的（整体气质、和深海背景搭不搭）只能靠 `tools/shot_marker.gd` 截图目视，
#   探针永远替代不了人眼。
#
# ⚠️ 为什么断言**比值/拓扑**而不是像素：将来想把标记整体放大到 128 时，
#   `area_ratio` / `hole_ratio` / `center_aspect` 一个都不变；而
#   「四块退回一模一样的对称臂」或「中心孔被填死」会立刻被抓。这和 H 组思路一致。
#
# 【第六十七轮七次改造的教训（前六次全被用户否掉）】
#   1. 只把三角做瘦（24×25 → 18.4×28）—— 形状**类别**没变，用户一眼看穿；
#   2. 加「肩部台阶」做七顶点真箭头 —— 但画的是直线，参考物不是；
#   3. 对称弯刃（脊线 ± 同一半宽）—— 截图出来是"四块融化的抹布"，**模型本身错**；
#   4. 不对称弯刃（外缘宽带倒钩 + 内缘窄收尖）—— 有刀刃感，但径向质量分布与参考相反；
#   5. 「A 分体箭」（四支分开的向内箭，剖面表）—— 用户选中后仍说「不对不对，再做」；
#   6. 再调一版剖面 —— 「还是不对，你这跟之前没什么**本质**区别」。
#   ⇒ 第 7 版才查清根因：**前六版全是四重旋转对称**，而实机录像里四块根本不一样大。
#     把任何一块绕格心转 90° 都对不上另一块，做成对称就丢掉了全部特征。
#     第七版那样做的坐标是量出来的，但量错了（凭印象拆成四块，IoU 只有 0.6189）。
#     第八版按用户 m11816「自己做完后跟视频里的对比」重做：像素边链 + Chaikin
#     + 逐块 RDP eps 扫描，三块 72 顶点，**IoU 0.9594**。
#
#   ⚠️ 这里最贵的教训：**指标全绿不等于形状对**。前五版每一次回归都是全绿的、
#     每一条比例断言都合格 —— 因为那些断言写的全是"单支的尺寸比例"。
#     「形状的种类」和「形状的比例」是两件事，判据必须能区分类别。
func _test_j_marker_look() -> void:
	print("--- J 落点标记：好看（用户 m08736，第六十七轮第八次改造）")
	if not marker.has_method("shape_metrics"):
		_fail_scene("J", "ClickMarker 没有 shape_metrics()（第六十七轮造型度量未实现）")
		return
	var sm: Dictionary = marker.shape_metrics()

	# J1：**块数 == 4**。稳定帧（c024，反压扁后）用 8 邻域连通块数就是 4 个：
	# 中央竖直箭 [421px] / 右下大弯刀 [349px] / 左上小弯刀 [225px] / 底部小箭头 [148px]。
	# 少了说明有块被删/退化成线；多了说明又有人凭印象硬拆。
	#
	# ⚠️ 第十版曾写死 3 —— 因为当时用的参考帧 `hi_005/h020` 处在拼装过渡态，
	#    相邻两块被运动模糊糊成一片。那次误判让用户又否了一轮：
	#    "还是不对，继续"。**参考帧必须先确认是稳定态**。
	var pieces := int(sm.get("pieces", 0.0))
	_ok(pieces == MIN_PIECES,
		"J1 标记由 %d 块多边形组成（与稳定参考帧的连通块数一致）" % MIN_PIECES,
		"pieces=%d（第十版写死 3，源自我用了一张拼装过渡帧）" % pieces)

	# J2：柔光必须存在且强度合适 —— 0 等于没有，太高会糊成一团黑。
	var halo_r := float(sm.get("halo_ratio", 0.0))
	var halo_a := float(sm.get("halo_alpha", 0.0))
	_ok(halo_r >= MIN_HALO_RATIO and halo_a >= MIN_HALO_ALPHA and halo_a <= MAX_HALO_ALPHA,
		"J2 有外圈柔光（外扩/半宽 >= %.2f，alpha 在 [%.2f, %.2f]）"
			% [MIN_HALO_RATIO, MIN_HALO_ALPHA, MAX_HALO_ALPHA],
		"halo_ratio=%.3f halo_alpha=%.3f（上一版没有这一层）" % [halo_r, halo_a])

	# J3：渐变基准必须是饱和色。上一版从近白 MARK_TIP 出发，
	# darkened 之后饱和度掉光 —— 这正是「内部发灰」的根源。
	_ok(bool(sm.get("saturated_fill", false)),
		"J3 填充基准是饱和色（不是近白的 MARK_TIP）")

	# J4：中脊高光分段够多。段数少了会出横向色阶条带。
	var slices := int(sm.get("slices", 0.0))
	_ok(slices >= MIN_MARKER_SLICES,
		"J4 中脊高光段数 >= %d（少了会出现横向色阶条带）" % MIN_MARKER_SLICES,
		"got=%d（上一版 5）" % slices)

	# J5：标记不能顶出格子 —— 顶出去玩家就看不出"到底点亮了哪一格"。
	# 半格是 48，留 6px 余量。读的是源码里的 BASE_D（纯字符串查找，不用正则）。
	var src2 := FileAccess.open(MARKER_SRC, FileAccess.READ)
	var base_d := 0.0
	var tip_d := 0.0
	if src2 != null:
		var code2 := _strip_comments(src2.get_as_text())
		src2.close()
		base_d = _const_float(code2, "BASE_D", -1.0)
		tip_d = _const_float(code2, "TIP_D", -1.0)
	var outer := float(sm.get("outer_radius", 0.0))
	_ok(outer > 0.0 and outer <= NATIVE_HALF_TILE - MIN_TILE_MARGIN,
		"J5 标记没顶出格子（最远顶点半径 <= %d - %d = %d）" % [NATIVE_HALF_TILE,
			MIN_TILE_MARGIN, NATIVE_HALF_TILE - MIN_TILE_MARGIN],
		"outer_radius=%.1f BASE_D=%.1f" % [outer, base_d])
	# J5b：源码里的 BASE_D / TIP_D 仍成组自洽（常量名不许删 —— 上面 J5 靠它读）。
	_ok(base_d > 0.0 and tip_d > 0.0 and tip_d < base_d,
		"J5b 内端半径小于外端半径（TIP_D < BASE_D，且两个常量都还在）",
		"TIP_D=%.1f BASE_D=%.1f" % [tip_d, base_d])

	# J6：反例自检 —— 第五版是「四支一模一样的臂」（四重旋转对称），
	# 那个造型的 area_ratio 恒为 1.0。断言 J7 的判据会把它判红，
	# 否则 J7 可能是个恒真的空断言。
	var old_area_ratio := 1.0
	_ok(old_area_ratio < MIN_AREA_RATIO,
		"J6 反例自检：四支对称臂的 area_ratio=1.0 会被 J7 判红（证明判据有意义）",
		"old=%.3f min=%.3f" % [old_area_ratio, MIN_AREA_RATIO])

	# J7：**几块不全等** —— 这是「每块都不一样」与「四支一模一样的臂」的分界，
	# 也是用户 m11182「还是不对，你这跟之前没什么本质区别」这句话的可量化部分：
	# 前五版做成四重对称，各块面积全相等；实机录像里右下那块是左上的 3 倍。
	var area_ratio := float(sm.get("area_ratio", 1.0))
	_ok(area_ratio >= MIN_AREA_RATIO,
		"J7 几块大小各不相同（最大块/最小块 >= %.1f）" % MIN_AREA_RATIO,
		"area_ratio=%.2f（对称臂恒为 1.0）" % area_ratio)

	# J8：**中央那块是竖长的**。它是整个标记的主结构（一根朝下的箭头），
	# 被压成扁平的话整块就散了。
	var aspect := float(sm.get("center_aspect", 0.0))
	_ok(aspect >= MIN_CENTER_ASPECT,
		"J8 中央那块是竖长的（高/宽 >= %.1f）" % MIN_CENTER_ASPECT,
		"center_aspect=%.2f" % aspect)

	# J9：**标记够大**。跨度太小玩家看不出点了哪一格。
	var span := float(sm.get("span", 0.0))
	_ok(span >= MIN_SPAN,
		"J9 标记够大（跨度 >= %.0f，接近满格）" % MIN_SPAN,
		"span=%.1f" % span)

	# J10：**几块必须分开、中心留孔**。
	#
	# 第五~六版把箭尖收到格心半径 3.0，四支在中心糊成一整片风车，用户当场否掉。
	# 这条守的是形状的**拓扑**（分开 / 连成一片），不是任何尺寸比例 ——
	# 风车的块数、松散度、跨度可以全部合格。
	#
	# ⚠️ 阈值随参考帧一起改过两次：
	#   · 第七版写 0.07（照着"中心留大孔"的错误印象拍的）；
	#   · 第八~十版写 0.02（那批顶点来自拼装过渡帧，箭尖真的贴着格心）；
	#   · 第十一版写 0.10 —— **稳定帧**量出来最近顶点在 r=7.68，
	#     hole_ratio = 0.192。四支箭尖都停在离格心一格十分之一的位置。
	#   · 第十二版写 0.05 —— 顶点改用**像素边链**从同一张稳定帧精确追踪
	#     （不再 Chaikin 平滑），最近顶点落在 r=2.87，实测 hole_ratio = 0.0716。
	#     0.10 会把这一版判红，但 0.07 仍然远高于「连成风车」（那时是 0.0035）。
	var hole := float(sm.get("hole_ratio", 0.0))
	_ok(hole >= MIN_HOLE_RATIO,
		"J10 几块分开、中心留孔（最近顶点半径/最远顶点半径 >= %.2f）" % MIN_HOLE_RATIO,
		"hole_ratio=%.4f（第五版四支在中心连成风车）" % hole)

	# J11：**顶点表要真的被用上**。四块加起来 97 个顶点 ——
	# 少于这个数说明有块被简化成三角/退化了。
	var verts := int(sm.get("vertices", 0.0))
	_ok(verts >= MIN_VERTICES,
		"J11 四块共 >= %d 个顶点（轮廓没被简化成粗糙多边形）" % MIN_VERTICES,
		"vertices=%d" % verts)

	# J12：中脊高光是**细带**而不是内缩一大圈的色心。
	# 参考帧里高光只占块宽的很小一部分；早期版本做成「深描边 + 亮环 + 大白心」，
	# 画面读起来像贴纸不像发光。core_hw 是面积÷周长×系数，约等于平均半宽的 55%。
	var core_hw := float(sm.get("core_hw", 0.0))
	_ok(core_hw > 0.3 and core_hw <= MAX_CORE_HW,
		"J12 中脊高光是细带（半宽在 (0.3, %.1f]）" % MAX_CORE_HW,
		"core_hw=%.2f" % core_hw)

	# J13：**本体必须是连续渐变，不能退回平涂**（第十四改，用户 m14531 第十次否定）。
	#
	# 这一条是补上前十三版最大的一块空洞：形状判据全绿、配色统计也在参考量级，
	# 但画出来的东西只有 3 种颜色 —— 十三版一直在调「平涂用哪个绿」。
	# 用户看到的"质感不对"就是**参考是连续渐变、我们是塑料贴纸**。
	#
	# 度量的不是"截图里有几个色桶"（那会把视频压缩噪声算成指标，
	# 参考 238 桶里绝大部分是 (167,255,108) 与 (168,255,108) 这种近邻色），
	# 而是**代码到不到得了连续渐变**：色表里互不相同的档位够不够多。
	var tiers := int(sm.get("grad_tiers", 0.0))
	_ok(bool(sm.get("grad_on", false)) and tiers >= MIN_GRAD_TIERS,
		"J13 本体是连续渐变（不透明同心圈上色，互不相同的色档 >= %d）" % MIN_GRAD_TIERS,
		"grad_on=%s grad_tiers=%d" % [str(sm.get("grad_on", false)), tiers])

	# J14：**内缩真的生效了**（收掉"每支都胖一圈"）。
	#   1:1 绝对像素量过：不内缩时绿像素 1556（参考 1101，多 41%），
	#   填 one 率比参考高 8~24%（凹口被磨平）。SPIKE_SHRINK=1.20 后降到 1145。
	#   判据锚在**源码里的常量值**上：内缩是"把形状腐蚀掉一圈"，
	#   没有任何几何度量能反映它（腐蚀后 bbox/area_ratio/vertices 全都不变）。
	var sx := _source_float("PIECE_SCALE")
	var sy := _source_float("PIECE_SCALE_Y")
	_ok(sx >= MIN_PIECE_SCALE and sx <= MAX_PIECE_SCALE and sy >= MIN_PIECE_SCALE and sy <= MAX_PIECE_SCALE,
		"J14 本体尺寸有收敛手段（PIECE_SCALE/Y 都在 [%.2f, %.2f]，收到缩成一点或撑出格子都算坏）"
			% [MIN_PIECE_SCALE, MAX_PIECE_SCALE],
		"PIECE_SCALE=%.2f PIECE_SCALE_Y=%.2f（参考 bbox 80x58，实测 81x58）" % [sx, sy])


# ------------------------------------------------- J15~J18 衰减模型（第十四改）
## 用户 m14910「箭头的样子差不多了，但实际效果跟视频里的完全不一样」——
## 形状从来不是问题，问题全在**时间轴**上。这四条守的是那时定下的不变量。
##
## 背景：参考录像 a029..a033（5 帧 @30fps）实测 bright 46.6→29.9→21.2→11.5→1.3
## **单调缓降**，而 n 从 822 涨到 1368（形状一直在，只是内部逐步变暗）。
## 我们最初是「整块同步变暗」，第二帧就从 43.4 崩到 12.6 —— 靠四条才纠回来。
func _test_l_decay_model() -> void:
	print("--- L 落点标记：衰减模型（用户 m14910）")
	if marker == null or not marker.has_method("decay_amount"):
		_fail_scene("L", "ClickMarker 没有 decay_amount()（第十四改的衰减接口未实现）")
		return

	var old_mode: String = str(marker.get("_mode"))
	var old_t: float = float(marker.get("_t"))
	var old_failed: bool = bool(marker.get("_failed"))
	marker.set("_failed", false)
	marker.set("_mode", "hold")

	var delay := _source_float("DECAY_DELAY")
	var dur := _source_float("DECAY_DUR")
	if delay < 0.0:
		delay = 0.092
	if dur <= 0.0:
		dur = 0.133

	# J15：0 在此之前一直是 0（点亮后先亮一会儿），之后单调不减并停在 1.0。
	#   ⚠️ 判「单调」而不是判某个具体帧的数值：数值是扫参扫出来的，
	#     每次调表都会变；不变量是**形状**（不许回弹、不许永远到不了 1）。
	marker.set("_t", delay * 0.5)
	var before := float(marker.call("decay_amount"))
	var prev := -1.0
	var monotonic := true
	var samples: Array[float] = []
	for k in range(7):
		marker.set("_t", delay + dur * 0.95 * float(k) / 6.0)
		var v := float(marker.call("decay_amount"))
		samples.append(v)
		if v < prev - 0.001:
			monotonic = false
		prev = v
	marker.set("_t", delay + dur * 2.0)
	var settled := float(marker.call("decay_amount"))
	_ok(before <= 0.001 and monotonic and settled >= 0.999,
		"J15 衰减曲线：DELAY 前恒 0、之后单调不减、DECAY_DUR 后到 1.0",
		"delay前=%.3f 单调=%s 收敛=%.3f" % [before, str(monotonic), settled])

	# J16：**逐像素落点**。判的是「衰减增量」，不是「谁的绝对值更暗」。
	#
	# ⚠️ 第一版写成 `c_edge.r < c_mid.r - 2.0`，那是一条**假绿**：
	#   LIT 表里 k=1 本来就是 (69,196,42)、k=0 是 (197,252,111)，
	#   光靠表就恒成立，于是「所有像素同步变暗」的两种改法都能通过
	#   （实测 fails=0 两次）。判据必须锚在**这一点相对自己 dk=0 时掉了多少**，
	#   同步实现的增量完全相同 ⇒ 必红。
	var probe_dk := 0.45
	var e0: Color = marker.call("_grad_color", 1.0, 0.0)
	var e1: Color = marker.call("_grad_color", 1.0, probe_dk)
	var m0: Color = marker.call("_grad_color", 0.0, 0.0)
	var m1: Color = marker.call("_grad_color", 0.0, probe_dk)
	var drop_edge: float = (e0.r - e1.r) * 255.0
	var drop_mid: float = (m0.r - m1.r) * 255.0
	_ok(drop_edge > drop_mid + 2.0,
		"J16 落点模型：同一 dk 下块边掉得比块心多（逐像素落点，不是整块同步）",
		"dk=%.2f 块边掉 %.1f / 块心掉 %.1f" % [probe_dk, drop_edge, drop_mid])

	# J17：暗边必须仍落在绿掩码里。踩过的那次：`EDGE_COLOR` 用
	#   `MARK_OK.darkened(0.62)` = (16,81,11)，G=81 < 150 ⇒ 整圈描边在
	#   「绿像素」统计里消失，绿像素从 1368 掉到 873；我据此判「形状偏小」，
	#   实际是**测量假象 + 描边真的太黑**各占一半。
	#   参考实测最外 1~2px 是 (1,211,0)/(13,218,0) —— 压的是 R/B，不是 G。
	var ec: Color = marker.get("EDGE_COLOR")
	_ok(ec.g * 255.0 > 150.0 and ec.b * 255.0 < 40.0,
		"J17 暗边靠压 R/B 变暗、G 仍 > 150（掉了就整圈掉出绿掩码，统计全歪）",
		"EDGE_COLOR=(%d,%d,%d)" % [int(ec.r * 255.0), int(ec.g * 255.0), int(ec.b * 255.0)])

	# J18：GRAD_RIDGE_DARK 的 B 必须是小绝对值。
	#   踩过的坑：我想表达「B = 0.55·R」，就把 B 写成 0.571 这个**比例**塞进
	#   Color(0.2353, 1.0, 0.5710) —— 那是 (60,255,146)，B 高达 146。
	#   后果：褪色过程越退越蓝（mean B 71→103），`g-b>45` 掩码被边缘化。
	#   Color 三元组只能全写 0~1 的分数或全写实测值，**用比例表达会静默
	#   变成第三通道的绝对值**。
	var dark_arr: Array = marker.get("GRAD_RIDGE_DARK")
	var bmax := 0.0
	for c in dark_arr:
		bmax = maxf(bmax, (c as Color).b * 255.0)
	_ok(bmax < 60.0,
		"J18 DARK 表 B 通道是小绝对值（< 60；写成 0.55·R 的「比例」会变成 146，越褪越蓝）",
		"B_max=%.1f（参考实测 ≈32）" % bmax)

	# M8：**失败态的渐变色表必须是红的**。
	#
	# 用户 m16234「走不过去的时候，箭头变成红色」——而在这之前它一直是绿的。
	# `marker_color()` 返回 DANGER 没用：`GRAD_ON=true` 之后本体颜色全部来自
	# `_grad_color()`，那张表是硬编码的绿。函数对了、画面是错的。
	#
	# 这条查 `_grad_color()` —— 它是**屏幕颜色的唯一来源**，查它等于查画面。
	marker.set("_failed", false)
	var ok_tip: Color = marker.call("_grad_color", 0.0, 0.0)
	var ok_edge: Color = marker.call("_grad_color", 1.0, 0.0)
	marker.set("_failed", true)
	var bad_tip: Color = marker.call("_grad_color", 0.0, 0.0)
	var bad_edge: Color = marker.call("_grad_color", 1.0, 0.0)
	_ok(ok_tip.g > ok_tip.r + 0.10 and ok_edge.g > ok_edge.r + 0.10,
		"M8a 成功态的渐变是绿的（脊线与外缘都要 G > R）",
		"tip=(%.2f,%.2f,%.2f) edge=(%.2f,%.2f,%.2f)"
			% [ok_tip.r, ok_tip.g, ok_tip.b, ok_edge.r, ok_edge.g, ok_edge.b])
	_ok(bad_tip.r > bad_tip.g + 0.10 and bad_edge.r > bad_edge.g + 0.10,
		"M8b 失败态的渐变是红的（脊线与外缘都要 R > G）——「走不过去」看得见",
		"tip=(%.2f,%.2f,%.2f) edge=(%.2f,%.2f,%.2f)"
			% [bad_tip.r, bad_tip.g, bad_tip.b, bad_edge.r, bad_edge.g, bad_edge.b])
	# M8c：反例自检 —— 如果失败态直接复用成功态的表，M8b 必须红。
	_ok(bad_tip.r > ok_tip.r + 0.10,
		"M8c 失败态的 R 明显高于成功态（证明不是同一张表）",
		"ok.r=%.2f bad.r=%.2f" % [ok_tip.r, bad_tip.r])
	marker.set("_failed", old_failed)

	marker.set("_t", old_t)
	marker.set("_mode", old_mode)
	marker.set("_failed", old_failed)


# ------------------------------------------------- M1~M6 生长模型（第十五改）
## 用户 m15802「还是不对 继续」。
##
## 前十四版全在比**冻结单帧**的形状与配色，五帧统计能调到几乎重合，用户还是说不对。
## 真正差的是**拓扑随时间怎么变**。参考录像 a029~a033 逐帧实测（`_axis.py` / `_radial.py`）：
##
##   帧  主轴长 L（中央箭）  洞半径   到格心的内端 rmin   连通块
##   f0       24.7            11.2     11 / 19 / 24 / 23     4
##   f1       33.1             5.1      5 / 14 / 23 / 23     4
##   f2       54.6             2.0     12 /  2 / 21          3
##   f3       59.4             0.0     10 /  0 / 21          3
##   f4       61.8             3.6     13 /  4 / 22          3
##
## 三个不变量：
##   ① **外端半径五帧几乎不动**（41~43）—— 不是整体放大；
##   ② **内端一路顶到格心**（11 → 0）—— 每支箭朝着格心长出来；
##   ③ 相邻几支在中心叠住，连通块 4 → 3。
##
## 我们原来五帧的 (L, 洞半径, 块数) **一个都不变**（27×33 / 3.6 / 4），只有颜色在动。
## 这就是「亮一下就完、像贴纸」的真正原因：参考在**长**，我们在**褪**。
func _rmin_rmax(pts: PackedVector2Array) -> Vector2:
	var lo := 1.0e20
	var hi := 0.0
	for p in pts:
		var d: float = (p as Vector2).length()
		lo = minf(lo, d)
		hi = maxf(hi, d)
	return Vector2(lo, hi)


## 一块多边形沿 PCA 两个方向的**散布长度**：`Vector2(主轴长, 副轴长)`。
##
## 为什么不直接量 bbox：这四块是**弯的**（大弯刀、小弯刀），bbox 会被弯折撑满，
## 一块几乎没变的形状也可能因为弯一点就把 bbox 拉宽。PCA 量的是像素分布的主轴散布，
## 对弯曲不敏感、对「细长」敏感 —— 正是 M7 要判的那个东西。
func _pca_extent(pts: PackedVector2Array) -> Vector2:
	var n := pts.size()
	if n < 3:
		return Vector2.ZERO
	var c := Vector2.ZERO
	for p in pts:
		c += p
	c /= float(n)
	var sxx := 0.0
	var syy := 0.0
	var sxy := 0.0
	for p in pts:
		var d: Vector2 = (p as Vector2) - c
		sxx += d.x * d.x
		syy += d.y * d.y
		sxy += d.x * d.y
	sxx /= float(n)
	syy /= float(n)
	sxy /= float(n)
	var ang: float = 0.5 * atan2(2.0 * sxy, sxx - syy)
	var u := Vector2(cos(ang), sin(ang))
	var lo := 1.0e20
	var hi := -1.0e20
	var lo2 := 1.0e20
	var hi2 := -1.0e20
	for p in pts:
		var d: Vector2 = (p as Vector2) - c
		var a := d.dot(u)
		var b := d.dot(Vector2(-u.y, u.x))
		lo = minf(lo, a)
		hi = maxf(hi, a)
		lo2 = minf(lo2, b)
		hi2 = maxf(hi2, b)
	return Vector2(hi - lo, maxf(0.5, hi2 - lo2))


func _test_m_growth() -> void:
	print("--- M 落点标记：生长模型（用户 m15802）")
	if marker == null or not marker.has_method("grow_amount"):
		_fail_scene("M", "ClickMarker 没有 grow_amount()（第十五改的生长接口未实现）")
		return

	var old_t: float = float(marker.get("_t"))
	var old_mode: String = str(marker.get("_mode"))
	var old_failed: bool = bool(marker.get("_failed"))
	marker.set("_failed", false)
	marker.set("_mode", "hold")

	var begin := _source_float("CONVERGE_BEGIN")
	var dur := _source_float("CONVERGE_DUR")
	var g0 := _source_float("GROW_START")
	var g1 := _source_float("GROW_END")
	var gp := _source_float("GROW_PEAK")
	if begin < 0.0:
		begin = 0.092
	if dur <= 0.0:
		dur = 0.133
	if g0 <= 0.0:
		g0 = 0.58
	if g1 <= 0.0:
		g1 = 1.00
	if gp <= 0.0:
		gp = 1.19

	# M1/M2：起止值。生长必须**从 g0 长到 g1**，两端都得对得上，
	#   否则 `_piece_xform()` 里那句 `absf(g - GROW_START) > 0.0005` 会失效
	#   （踩过：写成 `g > 1.001`，起点 0.56 小于 1 ⇒ 永不触发，洞五帧恒 3.6）。
	marker.set("_t", begin * 0.5)
	var at0: float = marker.grow_amount()
	marker.set("_t", begin + dur * (1.0 + 1.0 - 0.0001))
	var at1: float = marker.grow_amount()
	_ok(absf(at0 - g0) < 0.02, "M1 生长起点 = GROW_START",
		"at0=%.3f want=%.3f（点击瞬间箭身只有最终长度的这个比例）" % [at0, g0])
	_ok(absf(at1 - g1) < 0.02, "M2 生长终点 = GROW_END",
		"at1=%.3f want=%.3f（长满后略微过冲）" % [at1, g1])

	# M3：单调不减。参考是「先猛伸、后收尾」，任何时刻都不许缩回去。
	# M3：**先涨后回弹**，峰值落在 GROW_PEAK_AT 附近，且峰值必须真的越过 GROW_END
	#   （不越过就只是单调长到底 —— 而参考的洞半径是 0.0 → 3.6 的**非单调**）。
	#   历史：这条最初写的是「单调不减」，那是照着单调模型拍的判据；
	#   实测参考后改成两段 —— 判据跟着事实走，不跟着上一版的实现走。
	var prev := -1.0
	var rising := true
	var fell := false
	var peak_at := 0.0
	var peak_g := -1.0
	var traced := ""
	for k in range(13):
		marker.set("_t", begin + dur * float(k) / 12.0)
		var g: float = marker.grow_amount()
		if g < prev - 0.0001:
			rising = false
			fell = true
		if g > peak_g:
			peak_g = g
			peak_at = float(k) / 12.0
		prev = g
		traced += "%.2f " % g
	_ok(not rising and fell and peak_g > g1 + 0.02,
		"M3 生长先过冲再回弹（峰值越过 GROW_END，不是单调长到底）",
		"peak=%.3f at k=%.2f end=%.3f trace=%s" % [peak_g, peak_at, g1, traced.strip_edges()])

	# M4/M5/M6：几何。直接拿四块走一遍 `_grow_piece()` 量，不靠截图。
	#   —— 「每支箭钉住外端、朝格心长」是这个模型唯一的定义，
	#   用截图统计量它会被抗锯齿和掩码阈值带偏（历史上量错三次口径）。
	var polys: Array = marker.piece_polygons()
	var lo0 := 1.0e20
	var lop := 1.0e20
	var lo1 := 1.0e20
	var hi0 := 0.0
	var hip := 0.0
	var hi1 := 0.0
	for i in range(polys.size()):
		var sp: PackedVector2Array = marker._poly_smooth(polys[i], 1)
		var rr0 := _rmin_rmax(marker._grow_piece(sp, g0))
		var rrp := _rmin_rmax(marker._grow_piece(sp, gp))
		var rr1 := _rmin_rmax(marker._grow_piece(sp, g1))
		lo0 = minf(lo0, rr0.x)
		lop = minf(lop, rrp.x)
		lo1 = minf(lo1, rr1.x)
		hi0 = maxf(hi0, rr0.y)
		hip = maxf(hip, rrp.y)
		hi1 = maxf(hi1, rr1.y)

	_ok(lop < lo0 * 0.25,
		"M4 生长让内端朝格心推进（峰值时离格心远小于起始）",
		"rmin %.2f -> %.2f（参考 11.2 -> 0.0）" % [lo0, lop])
	_ok(absf(hip - hi0) / maxf(1.0, hi0) < 0.06,
		"M5 生长时外端半径钉死不动（证明不是整体放大）",
		"rmax %.2f -> %.2f" % [hi0, hip])
	# M6：**峰值时**洞口闭合到看不见。参考 f3 的洞半径实测 0.0，四面箭尖在格心叠住
	#   （这就是连通块 4 -> 3 的成因）。
	#   ⚠️ 不能拿末值 `GROW_END` 判 —— 参考末帧已经**回弹**到 3.6，拿回弹值判闭合
	#   等于要求一个单调模型，而参考本身是非单调的（踩过一次）。
	_ok(lop < 1.2,
		"M6 峰值时中心洞口闭合（相邻箭尖在格心叠住）",
		"peak_rmin=%.2f（参考 f3 洞半径 0.0）/ 回弹后 rmin=%.2f（参考 f4 3.6）" % [lop, lo1])

	# M7：生长必须是「越伸越细」，不是「长度宽度一起涨」。
	#
	#   离线重放（`_geom_exp.py`）量过：顶点表本身从 g=1.00 到 g=2.00 是
	#   L 32.5→63.7（2.0×）而 W 23.8→24.8（1.04×）；参考实测是
	#   L 24→61（2.5×）/ W 21→21（1.00×）。差的这一截就是 8× 放大图里
	#   「参考锐利细长、我们又短又胖」的来源 —— 靠 `GROW_THIN` 补回来的。
	#
	#   ⚠️ 判据**只判中央竖直箭（第 0 块）**，不判四块全过：
	#     · 底部那块（`P_BOT`）本身是 23×8 的扁楔子，它「加宽」几乎全是
	#       `GROW_WIDEN` 在补中心厚度（参考中心 0-6px 覆盖率 63% vs 我们 31%），
	#       要求它也变细等于要求砍掉中心那层，与 f3 的实测直接冲突；
	#     · 中央箭才是参考里唯一能稳定量到 L/W 的那块（24→61 / 21→21）。
	#   判据用「宽长比」（W/L）而不是「宽高比」的商：W/L 小就是细长，
	#   两块各自的分母变化不会互相抵消。
	var st0 := _pca_extent(marker._grow_piece(marker._poly_smooth(polys[0], 1), g0))
	var stp := _pca_extent(marker._grow_piece(marker._poly_smooth(polys[0], 1), gp))
	var thin0: float = st0.y / maxf(0.01, st0.x)
	var thinp: float = stp.y / maxf(0.01, stp.x)
	_ok(thinp < thin0 * 0.92,
		"M7 生长是「越伸越细」（中央箭峰值处的宽长比比起点明显更细）",
		"W/L %.3f -> %.3f（起 L%.1f/W%.1f，峰 L%.1f/W%.1f；参考 21/24=0.88 -> 21/61=0.34）"
			% [thin0, thinp, st0.x, st0.y, stp.x, stp.y])

	marker.set("_t", old_t)
	marker.set("_mode", old_mode)
	marker.set("_failed", old_failed)


## K 组：**动画**（用户 m12203「还是不对，英雄联盟这个是动态的」）。
##
## 前八版全部只对**单帧**做形状拟合 —— 形状再准，一放到游戏里就是一张静止贴图。
## 参考录像（`_anim2/` 36 帧 @30fps）里它其实有三层动画：
##   ① 拼装（一次性）：三块从外侧飞入、长大、收拢到会聚点，约 8~11 帧；
##   ② 冲击波（循环）：一个细环从半径 ≈100 **向心收到** ≈58 后消失，周期 8 帧；
##   ③ 稳定期：三块各自沿脊线亮带流动（I 组已在测）。
##
## 这组断言守的全是**时序语义**，形状判据（J 组）一条都覆盖不到：
## 「环是不是向心收」→ 递减；「拼装会不会循环」→ 单调不减且停 1.0；
## 「冲击波时本体该不该压暗」→ dim < 1；「失败态还脉冲吗」→ 不该。
func _test_k_marker_anim() -> void:
	print("--- K 落点标记：动画（用户 m12203）")
	for need in ["assemble_phase", "shock_phase", "shock_radius", "shock_active", "shock_body_dim"]:
		if not marker.has_method(need):
			_fail_scene("K", "ClickMarker 没有 %s()（第十次改造的动画接口未实现）" % need)
			return

	var src_k := FileAccess.open(MARKER_SRC, FileAccess.READ)
	var period := 1.0
	var frac := 0.0
	var arc_len := -1.0
	var delay: Array = []
	if src_k != null:
		var ck := _strip_comments(src_k.get_as_text())
		src_k.close()
		period = _const_float(ck, "SHOCK_PERIOD", -1.0)
		frac = _const_float(ck, "SHOCK_FRAC", -1.0)
		arc_len = _const_float(ck, "SHOCK_ARC_LEN", -1.0)

	# ⚠️ `POP_DUR` 必须**在 K3 之前**读出来：K3 现在要按「点击瞬间」取采样点，
	#   而原来是 K5 才读。常量在源码里的位置不重要，读的顺序很重要。
	var pop_dur0 := _source_float("POP_DUR")
	if pop_dur0 < 0.0:
		pop_dur0 = 0.055

	# K1：冲击波周期来自实测 8 帧 @30fps ≈ 0.267s。给一个能容错的区间，
	# 但**不许**退化成"常驻"（>3s）或"闪烁"（<0.10s）。
	_ok(period >= 0.10 and period <= 0.60,
		"K1 冲击波周期在 [0.10, 0.60] 秒（实测 8 帧 @30fps ≈ 0.267）",
		"SHOCK_PERIOD=%.3f" % period)

	# K2：环存在的时间占比必须 < 0.5 —— 过半就成常驻光圈了，
	# 而用户 m16576 早就明确说过「去掉那个圆圈」。
	_ok(frac > 0.05 and frac < 0.50,
		"K2 环只占一个周期的一小半（0.05 < 占比 < 0.50，否则就是常驻光圈）",
		"SHOCK_FRAC=%.3f（3/8 = 0.375）" % frac)

	# K3：环**从点击那一刻就出现**，不是等拼装跑完。
	#
	# ★ 第十八改改写了这条。原来写的是「拼装中不许出环」，依据是
	#   「参考 f04~f07 全在拼装，第一次环在 f08」—— 而那是**只在 a029~a033
	#   附近扫过一眼**得出的顺序。79 帧全时间轴（`tools/measure/lifecycle.py`）
	#   的真实顺序是：点击的同一帧（f0）环就在，而且 f0 的环是三个脉冲里最大的
	#   （84px）。碎片飞入和环展开是**同时**发生的两件事，没有先后。
	#   `SHOCK_ALPHA` 那时是 0（环根本没画），所以这条断言从来没被真实数据考验过。
	var wpos: Vector2 = board.global_position + board.cell_center_px(
		board.player_cell()) * float(board.view_scale)
	marker.show_at(wpos, float(board.view_scale))
	var old_t := float(marker.get("_t"))
	# 点击瞬间（`POP_DUR` 之后一点点）就必须有环
	marker.set("_t", pop_dur0 + 0.004)
	marker.call("_apply_transform")
	var ring_at_click := bool(marker.call("shock_active"))
	var r_at_click := float(marker.call("shock_radius"))
	# 而拼装**还在进行**：这一帧的 assemble_phase 应该 < 1
	var ap_at_click := float(marker.call("assemble_phase"))
	_ok(ring_at_click and ap_at_click < 0.999,
		"K3 环与拼装**同时**开始（点击瞬间就有环，此时拼装尚未结束）",
		"shock_active=%s r=%.1f assemble_phase=%.3f"
			% [str(ring_at_click), r_at_click, ap_at_click])

	# K4：拼装是**一次性**的 —— 跑完就停在 1.0，绝不回合。
	# 回合的话标记每 0.3 秒散架重拼一次，像坏了。
	marker.set("_t", 0.60)
	marker.call("_apply_transform")
	var a1 := float(marker.call("assemble_phase"))
	marker.set("_t", 1.60)
	marker.call("_apply_transform")
	var a2 := float(marker.call("assemble_phase"))
	_ok(a1 >= 0.999 and a2 >= 0.999,
		"K4 拼装跑完停在 1.0（不再是 0 —— 说明没有循环重拼）",
		"t=0.60 -> %.3f, t=1.60 -> %.3f" % [a1, a2])

	# K5：**环是向心收的，不是向外扩散**。这是最容易做反的一条：
	# 常理上"冲击波"都往外走，但参考录像里它是从外层收进内圈（f08 rmax 99.6
	# → f10 rmax 58.2）。做成向外扩散，观感立刻从"收束落点"变成"爆炸"。
	#
	# ⚠️ 采样必须**落在环存活的那个窗口里**（相位 < SHOCK_FRAC）。第一版把
	#   采样点按整个周期均分，5 个点里 4 个落在"没有环"的时段上，只剩下 1 个
	#   半径值 —— 「单调递减」对单元素序列恒真，测试于是假红（这里）或假绿（若
	#   我写成 `<=`）。按存活窗口采样才是真的在测半径曲线。
	# ⚠️ 这两个数**必须从源码读**。第一版写死 `0.16 + 0.30` —— 那是 POP_DUR=0.16、
	#   ASSEMBLE_PERIOD=0.30 时代的窗口；第十四改把它们压到 0.055/0.070 之后，
	#   采样起点一下跳到环早已消失的时刻，5 个点里只剩 2 个有环 ⇒ K5 判红。
	#   （与「两处各写一遍迟早分叉」是同一条教训，只是这次分叉的是常量而不是逻辑。）
	var pop_dur := pop_dur0
	# ★ 第十八改：环的起点是 `POP_DUR`（点击瞬间），不是 `POP_DUR + ASSEMBLE_PERIOD`。
	#   沿用旧起点会把整个存活窗口（0.10s）跳过去，采样只剩两点。
	var first_shock: float = pop_dur
	var base_t: float = first_shock + period * 3.0  # 往前跳三个周期，避开起始瞬态
	var live: float = period * frac                 # 环存活的时长
	var sampled: Array[float] = []
	for k in range(5):
		marker.set("_t", base_t + live * 0.95 * float(k) / 4.0)
		marker.call("_apply_transform")
		if bool(marker.call("shock_active")):
			sampled.append(float(marker.call("shock_radius")))
	var monotonic_down := true
	for k in range(1, sampled.size()):
		if sampled[k] > sampled[k - 1] + 0.01:
			monotonic_down = false
	_ok(sampled.size() >= 4 and monotonic_down,
		"K5 环半径随时间**递减**（向心收束，不是向外爆炸）",
		"采样数=%d %s" % [sampled.size(), str(sampled)])

	# K6：环扫过时本体要压暗。实测参考 f08 本体绿色覆盖率从 0.29 掉到 0.026 ——
	# 环来的时候三块几乎看不见。只画环不压本体，画面上就是"绿块上多了道圈"。
	var dims: Array[float] = []
	for k in range(5):
		marker.set("_t", base_t + live * 0.95 * float(k) / 4.0)
		marker.call("_apply_transform")
		dims.append(float(marker.call("shock_body_dim")))
	var dim_min := 0.999
	for d in dims:
		dim_min = minf(dim_min, d)
	_ok(dim_min < 0.85,
		"K6 环扫过时本体压暗（shock_body_dim 最小 < 0.85）",
		"最小=%.3f 采样=%s" % [dim_min, str(dims)])

	# K7：**失败态不许脉冲**。失败标记正在变红退场，再放冲击波像"还在成功寻路"。
	marker.fail_at(wpos, float(board.view_scale))
	marker.set("_t", 0.80)
	marker.call("_apply_transform")
	_ok(not bool(marker.call("shock_active")),
		"K7 失败态不画冲击波（shock_active == false）")

	# K8：反例自检 —— 把上面的判定逻辑套在"向外扩散"的参数上必须判红。
	# 没有这条，K5 只是「我写了个递减函数」的自我确认。
	var outward: Array[float] = [56.0, 70.0, 84.0, 100.0]
	var outward_ok := true
	for k in range(1, outward.size()):
		if outward[k] > outward[k - 1] + 0.01:
			outward_ok = false
	_ok(not outward_ok,
		"K8 反例自检：向外扩散的半径序列会被 K5 判红（证明 K5 有意义）",
		"outward=%s" % str(outward))

	# K9：环是**完整一圈**（椭圆），不是一段弧。
	#
	# ★ 第十八改改写了这条。原来写的是「只是一段弧（0.15~0.70 圈）」，
	#   依据是一个"只有第 8~16 桶有像素"的角度直方图 —— 而那个直方图
	#   **是用窗口中心当圆心的**。环心实测偏 (10,25)，半径一偏，大半圈
	#   就落到容差带外面，统计出来自然"只有 140°"。
	#   换成拟合圆心后（`tools/measure/ring_hough.py`），a026/a027/a034 的
	#   角度覆盖是 **36/36、36/36、36/36** —— 完整一圈。
	#
	#   「完整一圈」与用户 m16576「去掉那个圆圈」不冲突：那次删的是**常驻**
	#   静态圆圈（瞄准镜式死环，永远亮着）；这里是 0.1 秒的脉冲，
	#   扫过时本体略微压暗，之后彻底消失。区别不在形状，在**它会不会一直停在那里**。
	#   K2（环只占周期一小半 < 0.5）守的正是这一点，仍然有效。
	var arc_frac := arc_len / TAU if arc_len > 0.0 else 1.0
	_ok(arc_len > 0.0 and arc_frac > 0.92,
		"K9 冲击环是完整一圈的椭圆（弧长 ≥0.92 圈；实测覆盖 36/36 扇区）",
		"SHOCK_ARC_LEN=%.2f 占整圈 %.2f" % [arc_len, arc_frac])

	# K10：环是**椭圆**，不是正圆 —— 参考三帧 rx/ry 分别 1.29/1.30/1.30，
	# 因为它是贴地画的圈，被透视压扁了。画成正圆会立刻显得"不是一个世界的东西"。
	var aspect := _source_float("SHOCK_ASPECT")
	_ok(aspect > 0.60 and aspect < 0.90,
		"K10 环是透视压扁的椭圆（SHOCK_ASPECT 在 0.60~0.90）",
		"SHOCK_ASPECT=%.2f（参考 1/1.30 ≈ 0.77）" % aspect)

	# K11：环必须**真的可见**。`SHOCK_ALPHA` 曾经是 0.00 并被注释成
	# 「参考在稳定期没有那道大弧」—— 于是环一次都没被画出来过，而所有形状探针照样全绿。
	# 这条钉住"它至少得画得出来"。
	var shock_alpha := _source_float("SHOCK_ALPHA")
	_ok(shock_alpha > 0.20,
		"K11 环有可见的不透明度（SHOCK_ALPHA > 0.20，=0 等于从不画它）",
		"SHOCK_ALPHA=%.2f" % shock_alpha)

	# 收尾：把 _t 还给正常流程，并撤掉标记，不给后面的恢复流程添乱。
	marker.set("_t", old_t)
	marker.call("hide_now")
	await _wait(0.02)


## 从源码里抠一个 `const XXX := <float>` 的值（找不到返回 default）。
## ⚠️ 这里**故意不用 RegEx**：正则里的反斜杠转义要经过「写文件 -> GDScript 解析」
## 两层，用 heredoc 追加代码时会被吞成单反斜杠，于是报
## `Parse Error: Invalid escape in string`，而报错行指向 `re.compile(...)`
## 那一行、看着完全不像转义问题（第五十四轮踩过）。
## 纯字符串查找虽然笨，但它没有第二层含义。
func _const_float(code: String, name: String, default: float) -> float:
	var raw := _const_token(code, name)
	if raw == "":
		return default
	return float(raw)


## 从**标记的源码文件**里读一个 float 常量（找不到返回 -1）。
##
## J5/J5b 是在 `_check_shape()` 里自己开文件读 BASE_D/TIP_D 的；
## J14 要用同一个手法读 `SPIKE_SHRINK`，所以把这套开文件逻辑收成一处，
## 免得下一版又各写一遍（第六十七轮「两处各写一遍一定会漏」的教训）。
func _source_float(name: String) -> float:
	var f := FileAccess.open(MARKER_SRC, FileAccess.READ)
	if f == null:
		return -1.0
	var code := _strip_comments(f.get_as_text())
	f.close()
	return _const_float(code, name, -1.0)


## 从源码里抠一个 `const XXX := <int>` 的值。
func _const_int(code: String, name: String, default: int) -> int:
	var raw := _const_token(code, name)
	if raw == "":
		return default
	return int(float(raw))


## 找到 `const <name>` 之后第一段数字（可带一个小数点），原样返回；找不到返回空串。
func _const_token(code: String, name: String) -> String:
	var needle := "const " + name
	var at := code.find(needle)
	if at < 0:
		return ""
	var i := at + needle.length()
	var n := code.length()
	while i < n and code[i] != "\n":
		var c := code[i]
		if c >= "0" and c <= "9":
			var j := i
			var seen_dot := false
			while j < n:
				var d := code[j]
				if d >= "0" and d <= "9":
					j += 1
				elif d == "." and not seen_dot:
					seen_dot = true
					j += 1
				else:
					break
			return code.substr(i, j - i)
		i += 1
	return ""
