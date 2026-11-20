extends SceneTree

## shot_marker_anim —— 右键落点标记的**动画序列**截图（临时脚本，看完即删）
##
## 为什么要它：用户 m12203「还是不对，英雄联盟这个是动态的」。
## 单帧截图拍不出"动起来像不像"，必须按固定间隔连拍一串，和录像抽帧并排比。
##
## 拍 10 帧，间隔 0.05 秒（≈ 录像 30fps 的 1.5 帧），覆盖：
##   拼装（碎片飞入）→ 冲击波扫过 → 稳定闪动
##
## 跑法（窗口模式，headless 截不出图）：
##   cd MagicTower
##   $env:APPDATA="$(Get-Location)\.appdata"
##   & "D:\Godot 4.7\Godot_v4.7.2-stable_win64_console.exe" --path . `
##       --script res://tools/shot_marker_anim.gd --quit-after 4000

## 拍 16 帧，覆盖 1.2 秒 —— 与录像的 36 帧 @30fps 同级。
##
## ⚠️ **不能靠 `await create_timer(1/30)` 来按帧推进**：一帧 2400×1350 的 PNG 落盘
##   要 ~0.1 秒，真实间隔是"等待 + 截图"，比 1/30 大好几倍。第一次这么写，拍出来
##   的 16 帧全落在 0.45 / 0.92 两个相位上来回跳 —— 看到的不是动画，是采样共振。
##
##   正确做法：**直接设定 `_t`**（标记内部计时器），每帧想拍哪个时刻就设哪个时刻，
##   然后只等一帧把它画出来。这样帧号与动画相位一一对应，才能和录像逐帧比对。
const FRAMES := 16
const STEP := 0.075         # 每帧推进的动画时间（16 × 0.075 = 1.2 秒）

var _main: Node = null
var _board: Node = null
var _marker: Node2D = null


func _initialize() -> void:
	OS.set_environment("MT_TITLE_MENU", "0")
	var scene: PackedScene = load("res://scenes/main.tscn")
	if scene == null:
		print("ANIM_RESULT=FAIL  主场景加载失败")
		quit(1)
		return
	_main = scene.instantiate()
	root.add_child(_main)
	_run.call_deferred()


func _run() -> void:
	await _wait(1.6)
	_board = _main.get_node_or_null("Board")
	_marker = _main.get_node_or_null("ClickMarker")
	if _board == null or _marker == null:
		print("ANIM_RESULT=FAIL  Board/ClickMarker 缺失")
		quit(1)
		return
	var api: Object = _main.get("_api")
	api.call("set_monster_ai_enabled", false)

	var menu: Node = _main.get_node_or_null("Overlays/MenuPanel")
	if menu != null:
		menu.call("close")
	_main.call("_set_title_screen", false)
	await _wait(0.20)

	var cell := Vector2i(5, 5)
	var cell_px: Vector2 = _board.call("cell_center_px", cell)
	var world: Vector2 = _board.to_global(cell_px)
	var sc: float = float(_board.get("view_scale"))

	# 标记放大到 2.4 倍再拍：96px 一格在 2400 宽的画面里太小，
	# 拼装/冲击波这种细节必须放大才看得清。
	var big := sc * 2.4
	_marker.call("show_at", world, big)
	var g: Vector2 = _marker.global_position
	print("MARKER_AT=%.1f,%.1f SCALE=%.3f VIEW=%d,%d" % [
		g.x, g.y, float(_marker.get("scale").x),
		root.get_viewport().get_visible_rect().size.x,
		root.get_viewport().get_visible_rect().size.y])

	# ★ 冻结 `_process()`，否则它在"设 `_t` → 截图"之间那几帧里继续累加 delta，
	#   帧号与动画相位就对不上了（实测设 0.076 打出来 0.208，偏差三帧）。
	#   冻结之后 `_t` 只有我们自己在写，帧号 = 相位。
	_marker.call("set_process", false)

	for i in range(FRAMES):
		# ★ 直接设定内部计时器，而不是等真实时间。
		#   `_process()` 已被冻结，所以这里设的值就是那一刻的相位，绝无漂移。
		_marker.set("_t", float(i) * STEP + 0.001)
		_marker.call("_apply_transform")
		_marker.call("queue_redraw")
		await RenderingServer.frame_post_draw

		var ap: float = float(_marker.call("assemble_phase"))
		var sp: float = float(_marker.call("shock_phase"))
		var sr: float = float(_marker.call("shock_radius"))
		var dim: float = float(_marker.call("shock_body_dim"))
		var offs: Array = _marker.call("piece_offsets")
		var scs: Array = _marker.call("piece_scales")
		print("F%02d t=%.3f assemble=%.3f shock=%.3f r=%6.1f dim=%.2f active=%s offs=%s scales=%s" % [
			i, float(_marker.get("_t")), ap, sp, sr, dim,
			str(_marker.call("shock_active")), _fmt(offs), _fmt(scs)])
		await _shot("_shot_anim_%02d.png" % i)

	print("ANIM_RESULT=PASS")
	quit(0)


func _fmt(a: Array) -> String:
	var parts := PackedStringArray()
	for v in a:
		parts.append("%.2f" % float(v))
	return "[" + ", ".join(parts) + "]"


func _wait(sec: float) -> void:
	await create_timer(sec).timeout


func _shot(name: String) -> void:
	await RenderingServer.frame_post_draw
	var img: Image = root.get_viewport().get_texture().get_image()
	if img == null:
		print("SHOT %s FAILED" % name)
		return
	var path := ProjectSettings.globalize_path("res://") + name
	var err := img.save_png(path)
	print("SHOT=%s err=%d" % [name, err])
