extends SceneTree
## 落点标记 **一个完整周期** 的时间序列截图（30fps，与参考录像同帧率）。
##
## 为什么需要它：`shot_marker_seq.gd` 采的是 0.092~0.600 九个点，那是为了看**衰减**；
## 而第十八改要对照的是**环**——它只活在点击后头 3 帧（0~0.10s），
## 原来那套采样几乎全落在环消失之后，拍出来永远是"没有环"。
##
## 用法（窗口模式，headless 截不出图）：
##   export APPDATA='D:\AI WorkSpace\DeepseekSpace\MagicTower\.appdata'
##   "/d/Godot 4.7/Godot_v4.7.2-stable_win64_console.exe" --path . \
##       --script res://tools/shot_click_cycle.gd --resolution 2400x1350 --quit-after 3000
##
## 输出 `user://cyc_%02d.png`（10 帧，t = POP_DUR + k/30）。

const N := 10
const OUT := "user://cyc_%02d.png"

var _main: Node = null
var _board: Node = null
var _marker: Node2D = null


func _initialize() -> void:
	OS.set_environment("MT_TITLE_MENU", "0")
	var scene: PackedScene = load("res://scenes/main.tscn")
	_main = scene.instantiate()
	root.add_child(_main)
	_run.call_deferred()


func _run() -> void:
	await _wait(1.6)
	_board = _main.get_node_or_null("Board")
	_marker = _main.get_node_or_null("ClickMarker")
	if _board == null or _marker == null:
		print("CYC_RESULT=FAIL 节点缺失")
		quit(1)
		return
	(_main.get("_api") as Object).call("set_monster_ai_enabled", false)

	var menu: Node = _main.get_node_or_null("Overlays/MenuPanel")
	if menu != null:
		menu.call("close")
	_main.call("_set_title_screen", false)
	await _wait(0.20)

	var cell := Vector2i(5, 5)
	var world: Vector2 = _board.to_global(_board.call("cell_center_px", cell))
	var sc: float = float(_board.get("view_scale"))

	_marker.call("show_at", world, sc)
	_marker.call("set_process", false)
	var g: Vector2 = _marker.global_position
	print("CYC_AT=%.1f,%.1f SCALE=%.3f" % [g.x, g.y, sc])

	# 从**点击瞬间**开始，按 30fps 走一个周期（参考 8 帧 = 0.267s，这里多拍两帧）
	var pop: float = float(_marker.get("POP_DUR")) if _marker.get("POP_DUR") != null else 0.055
	var acc := 0.0
	for k in range(N):
		var target: float = pop + float(k) / 30.0
		while acc < target:
			_marker.call("_process", 1.0 / 60.0)
			acc += 1.0 / 60.0
		_marker.call("queue_redraw")
		await RenderingServer.frame_post_draw
		root.get_viewport().get_texture().get_image().save_png(OUT % k)
		print("CYC k=%d t=%.3f shock=%s r=%.1f decay=%.3f"
			% [k, target, str(_marker.call("shock_active")),
			   float(_marker.call("shock_radius")), float(_marker.call("decay_amount"))])
	print("CYC_RESULT=PASS frames=%d" % N)
	quit()


func _wait(s: float) -> void:
	await create_timer(s).timeout
