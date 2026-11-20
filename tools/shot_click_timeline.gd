extends SceneTree
## 落点标记 **从点击瞬间（t=0）开始的逐帧序列**，与参考录像同帧率（30fps）。
##
## 为什么不能再用 `shot_marker_seq.gd`：它的采样从 0.092 起，那是**脉冲的 f3**。
## 参考的点击帧是 f0（a026），而 f0~f2 这三帧我们从来没有对应截图 ——
## 而实测显示差距恰好在前三帧：参考 f0 时中心 28px 内**一个绿像素都没有**，
## 箭头全在外圈（28~46）；我们同一时刻中心已经有 80 个。
##
## 输出 `user://tl_%02d.png` + 每帧的 grow / assemble / decay / shock 数值。
## 用法（窗口模式）：
##   export APPDATA='D:\AI WorkSpace\DeepseekSpace\MagicTower\.appdata'
##   "/d/Godot 4.7/Godot_v4.7.2-stable_win64_console.exe" --path . \
##     --script res://tools/shot_click_timeline.gd --resolution 2400x1350 --quit-after 3000

const N := 12
const OUT := "user://tl_%02d.png"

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
		print("TL_RESULT=FAIL 节点缺失")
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

	# ★ 从 t=0 拍起：`show_at` 之后 `_t` 是 0，本脚本接管 `_process`。
	_marker.call("show_at", world, sc)
	_marker.call("set_process", false)
	_marker.set("_t", 0.0)

	var acc := 0.0
	for k in range(N):
		var target: float = float(k) / 30.0
		while acc < target - 0.0001:
			var dt := minf(1.0 / 60.0, target - acc)
			_marker.set("_t", float(_marker.get("_t")) + dt)
			_marker.call("_apply_transform")
			_marker.call("queue_redraw")
			acc += dt
		_marker.call("queue_redraw")
		await RenderingServer.frame_post_draw
		root.get_viewport().get_texture().get_image().save_png(OUT % k)
		print("TL k=%d t=%.3f grow=%.3f asm=%.3f shk=%s r=%.1f dk=%.3f"
			% [k, target, float(_marker.call("grow_amount")),
			   float(_marker.call("assemble_phase")), str(_marker.call("shock_active")),
			   float(_marker.call("shock_radius")), float(_marker.call("decay_amount"))])
	print("TL_RESULT=PASS frames=%d" % N)
	quit()


func _wait(s: float) -> void:
	await create_timer(s).timeout
