extends Node

## 窗口几何 —— **按 DesignGoldenUI 规则在运行时计算**，不写死尺寸。
##
## ## 规则（design-golden-ui skill）
##
## ```
## width  = round(屏幕宽 × 0.82)
## height = round((屏幕高 − 任务栏) × 0.87)
## x = round((屏幕宽 − width) / 2)
## y = round((可用高 − height) / 2)
## ```
##
## 固定宽高比的游戏再在黄金框内**等比收缩**（策略 A，无黑边）。
##
## ## 为什么必须在运行时算
##
## 写死 2400×1350 会在不同屏幕上出错：
## - 1080p 屏只有 1920×1040 可用 → 窗口比屏幕还大，被切掉
## - 200% 缩放机上物理 4K 但逻辑 1920×1080 → 窗口占满全屏，看不到桌面
##
## Godot 的 `DisplayServer.screen_get_size()` 返回的是**逻辑像素**（已考虑 DPI 缩放），
## 正是 skill §9「按物理像素算」那个坑的解药。
##
## ## 只在窗口模式下生效
##
## skill §6.1：全屏用显示器原生分辨率，**不套** 0.82/0.87。
## 用户切到全屏时这里什么都不做（Godot 自己处理）。

const WIDTH_RATIO := 0.82
const HEIGHT_RATIO := 0.87
const MIN_W := 320
const MIN_H := 240

## 游戏的设计宽高比（16:9）。画面按这个比例在黄金框内等比收缩。
const ASPECT := 16.0 / 9.0


func _ready() -> void:
	# 只处理游戏内窗口；编辑器里跑脚本时不碰窗口
	if Engine.is_editor_hint():
		return
	apply_golden_window()


## 按黄金规则设置窗口尺寸与位置。返回实际应用的 `Rect2i`，便于探针断言。
func apply_golden_window() -> Rect2i:
	var geo := golden_geometry()
	var content := fit_aspect(geo, ASPECT)

	DisplayServer.window_set_size(content["size"])
	DisplayServer.window_set_position(content["pos"])

	# 最小尺寸：低于此值 HUD 会挤爆（skill §6.3 第 5 条）
	DisplayServer.window_set_min_size(Vector2i(
		int(content["size"].x * 0.5), int(content["size"].y * 0.5)))

	print("[window] screen=%s usable=%s taskbar=%d → golden=%s content=%s @ %s" % [
		geo["screen"], geo["usable"], geo["taskbar"],
		geo["box"], content["size"], content["pos"]])

	return Rect2i(content["pos"], content["size"])


## 纯计算：黄金框（不含宽高比适配）。
func golden_geometry() -> Dictionary:
	var screen := DisplayServer.screen_get_size()
	var usable := DisplayServer.screen_get_usable_rect()

	# 任务栏 = 整屏高 − 可用区高。skill §3 推荐这种反推法，
	# 比去找任务栏窗口稳（任务栏换到左侧/顶部时也自动正确）。
	var taskbar: int = max(0, screen.y - usable.size.y)

	var sw := screen.x
	var sh := screen.y
	var avail_h := sh - taskbar

	var w := _round_half_up(sw * WIDTH_RATIO)
	var h := _round_half_up(avail_h * HEIGHT_RATIO)

	# 只在算完之后夹一次（skill §2：正常屏幕上永不触发）
	var clamped := false
	if w < MIN_W:
		w = MIN_W
		clamped = true
	if h < MIN_H:
		h = MIN_H
		clamped = true
	if w > sw:
		w = sw
		clamped = true
	if h > avail_h:
		h = avail_h
		clamped = true

	# 横向相对整屏居中；纵向相对**可用区**居中（不压任务栏）
	var x := _round_half_up((sw - w) / 2.0)
	var y := _round_half_up((avail_h - h) / 2.0) + usable.position.y

	return {
		"screen": Vector2i(sw, sh),
		"usable": Rect2i(usable.position, usable.size),
		"taskbar": taskbar,
		"box": Vector2i(w, h),
		"pos": Vector2i(x, y),
		"clamped": clamped,
	}


## 把黄金框按宽高比**等比收缩**（skill §6.2 策略 A）。
##
## 框比游戏更宽 → 高度顶满；框比游戏更高 → 宽度顶满。
## 收缩后仍在原框内居中，因此视觉上四边留白均匀。
func fit_aspect(geo: Dictionary, ar: float) -> Dictionary:
	var box: Vector2i = geo["box"]
	var pos: Vector2i = geo["pos"]

	var cw: int
	var ch: int
	if float(box.x) / float(box.y) > ar:
		# 框比游戏「更宽」→ 高度顶满，宽度按比例缩
		ch = box.y
		cw = _round_half_up(ch * ar)
	else:
		# 框比游戏「更高/更方」→ 宽度顶满，高度按比例缩
		cw = box.x
		ch = _round_half_up(cw / ar)

	var wx := pos.x + (box.x - cw) / 2
	var wy := pos.y + (box.y - ch) / 2

	return {
		"size": Vector2i(cw, ch),
		"pos": Vector2i(wx, wy),
		"box": box,
		"bars": Vector2i(box.x - cw, box.y - ch),
	}


## 四舍五入（.5 进位）。
##
## ⚠️ skill §2 明确：`int()` 是截断、GDScript 的 `roundi()` 用的是
## 银行家舍入（round-half-to-even），两者都不对。这里显式 floor(x+0.5)。
func _round_half_up(v: float) -> int:
	return int(floor(v + 0.5))
