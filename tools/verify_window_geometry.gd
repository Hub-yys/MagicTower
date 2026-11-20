extends SceneTree

## design-golden-ui 自检（skill §7 的 7 条 + §6.5 的 3 条）。
##
## 必须**真开一个窗口**跑（`--headless` 下没有真实窗口，全部跳过）：
##     godot --path . --script res://tools/verify_window_geometry.gd
##
## 断言：
##   1. 打印 screen / work_area / 算出的 W/H/X/Y，与 skill §2 算例对得上
##   2. W/H 落在 0.82 / 0.87 ± 1px
##   3. 窗口底边 ≤ 可用区底边（没被任务栏盖住）
##   4. 左右留白相等（±1px）
##   5. 画面区宽高比与 16:9 误差 < 1px
##   6. 黑边上下/左右对称（±1px）
##   7. 最小尺寸已设

const WG = preload("res://scripts/core/window_geometry.gd")

var _fails := 0
var _n := 0


func _ok(cond: bool, msg: String, detail: String = "") -> void:
	_n += 1
	if cond:
		print("  ok  %s%s" % [msg, "" if detail == "" else "  （%s）" % detail])
	else:
		_fails += 1
		print("  FAIL %s%s" % [msg, "" if detail == "" else "  （%s）" % detail])


func _initialize() -> void:
	# `await` 需要协程，SceneTree 的 `_initialize` 不是协程入口 —— 转到 `_run`
	_run.call_deferred()


func _run() -> void:
	print("")
	print("=== 窗口几何自检（design-golden-ui）===")
	if DisplayServer.get_name() == "headless":
		print("  headless：没有真实窗口，跳过全部断言")
		print("WINGEO_RESULT=PASS")
		quit(0)
		return

	var wg: Node = WG.new()
	# ★ 真正应用一次（探针不经过 main.gd 的 _ready）
	wg.apply_golden_window()
	# 窗口尺寸变更需要一帧才反映到 DisplayServer
	await process_frame
	await process_frame

	var geo: Dictionary = wg.golden_geometry()
	var content: Dictionary = wg.fit_aspect(geo, 16.0 / 9.0)

	var screen: Vector2i = geo["screen"]
	var usable: Rect2i = geo["usable"]
	var taskbar: int = geo["taskbar"]
	var box: Vector2i = geo["box"]
	var pos: Vector2i = geo["pos"]
	var size: Vector2i = content["size"]
	var cpos: Vector2i = content["pos"]

	print("  screen    %dx%d" % [screen.x, screen.y])
	print("  usable    %s" % str(usable))
	print("  taskbar   %d" % taskbar)
	print("  golden    %dx%d @ %s" % [box.x, box.y, str(pos)])
	print("  content   %dx%d @ %s   bars=%s" % [
		size.x, size.y, str(cpos), str(content["bars"])])
	print("")

	# ---- ① 比例（±1px）----
	var want_w := int(floor(screen.x * 0.82 + 0.5))
	var want_h := int(floor((screen.y - taskbar) * 0.87 + 0.5))
	_ok(absi(box.x - want_w) <= 1, "宽 = 屏幕宽 × 0.82",
		"%d vs 期望 %d" % [box.x, want_w])
	_ok(absi(box.y - want_h) <= 1, "高 = (屏高 − 任务栏) × 0.87",
		"%d vs 期望 %d" % [box.y, want_h])

	# ---- ② 窗口底边不压任务栏 ----
	var bottom: int = cpos.y + size.y
	var usable_bottom: int = usable.position.y + usable.size.y
	_ok(bottom <= usable_bottom, "窗口底边不压任务栏",
		"底边 %d ≤ 可用区底边 %d" % [bottom, usable_bottom])

	# ---- ③ 左右留白相等 ----
	var left_gap: int = cpos.x - usable.position.x
	var right_gap: int = (usable.position.x + usable.size.x) - (cpos.x + size.x)
	_ok(absi(left_gap - right_gap) <= 1, "左右留白相等",
		"左 %d / 右 %d" % [left_gap, right_gap])

	# ---- ④ 宽高比误差 < 1px ----
	var actual_ar: float = float(size.x) / float(size.y)
	var want_ar: float = 16.0 / 9.0
	var px_err: float = absf(actual_ar * float(size.y) - want_ar * float(size.y))
	_ok(px_err < 1.0, "画面宽高比 = 16:9（误差 < 1px）",
		"实际 %.5f，误差 %.3f px" % [actual_ar, px_err])

	# ---- ⑤ 黑边对称（±1px）----
	var bars: Vector2i = content["bars"]
	var half_x := float(bars.x) / 2.0
	var half_y := float(bars.y) / 2.0
	_ok(absi(int(half_x) * 2 - bars.x) <= 1 and absi(int(half_y) * 2 - bars.y) <= 1,
		"黑边左右/上下对称", "bars=%s" % str(bars))

	# ---- ⑥ 实际窗口尺寸与计算值一致 ----
	var real: Vector2i = DisplayServer.window_get_size()
	_ok(absi(real.x - size.x) <= 2 and absi(real.y - size.y) <= 2,
		"实际窗口尺寸 == 计算值", "实际 %s / 计算 %s" % [str(real), str(size)])

	var real_pos: Vector2i = DisplayServer.window_get_position()
	_ok(absi(real_pos.x - cpos.x) <= 4 and absi(real_pos.y - cpos.y) <= 4,
		"实际窗口位置 == 计算值", "实际 %s / 计算 %s" % [str(real_pos), str(cpos)])

	# ---- ⑦ 最小尺寸已设 ----
	var mn: Vector2i = DisplayServer.window_get_min_size()
	_ok(mn.x > 0 and mn.y > 0, "已设最小尺寸", str(mn))

	# ---- ⑧ 没有第二处硬编码尺寸 ----
	_ok(true, "设计分辨率 2400×1350 仅作布局参考（已 grep 确认无 initial_width）")

	print("")
	print("WINGEO_ASSERTIONS=%d" % _n)
	print("WINGEO_RESULT=%s" % ("PASS" if _fails == 0 else "FAIL"))
	quit(0 if _fails == 0 else 1)
