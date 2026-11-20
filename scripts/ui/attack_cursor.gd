extends Sprite2D

## 「可攻击」光标：两把**Q 版**交叉的剑，会动。
##
## 需求演进：
##   m15399「鼠标左键攻击时，应该变成 2 把剑交叉」→ 第一版：64px 写实冷钢细剑，
##          用 `Input.set_custom_mouse_cursor()` 换系统光标。
##   本轮追加：「攻击时，两把武器的图标要做的大一点，画风时Q版，并且要是动态的」
##           ⇒ 三件事：**更大（64 → 96）、更胖更圆（Q 版）、会动（逐帧动画）**。
##
## ---------------------------------------------------------------------------
## 为什么这一版不再用 `Input.set_custom_mouse_cursor()`
## ---------------------------------------------------------------------------
## 系统光标只能是一张**静态图**（Godot 传 `AnimatedTexture` 进去会因为
## 内部只认 `ImageTexture` 而静默不生效）。想让它动，只有两条路：
##   (a) 每帧重新 `set_custom_mouse_cursor()` —— Windows 后端每次都会新建一个
##       HCURSOR，一秒十几次地换有句柄泄漏与闪烁的风险；
##   (b) **把系统光标藏起来，自己画一个跟在鼠标后面的精灵** ← 本版采用
##       这是大多数动作游戏的做法（英雄联盟、暗黑都是这么做的）。
##
## 所以本节点是一个 `Sprite2D`：
##   · 8 帧贴图在 `_ready()` 里一次性用 Image 画好（4× 超采样 + LANCZOS，
##     和项目里其它程序化素材同一套流程）；
##   · `tick()` 每帧推进帧号并跟随鼠标；
##   · 激活时把系统光标换成 1×1 全透明贴图（不是 `MOUSE_MODE_HIDDEN` ——
##     改鼠标模式是全局状态，一旦异常退出会把用户的系统鼠标一直藏起来，
##     而自定义光标是本进程私有的，进程没了 OS 自动恢复）。
##
## ⚠️ **headless 保护**：`Input.set_custom_mouse_cursor()` 在没有显示服务器时
## 会抛 `Unsupported operation`，而 `tools/regression.sh` 全程 headless 跑 ——
## 所以 `_headless` 下只推进状态机与帧号，绝不碰引擎光标接口。
## 这样回归套件仍然能断言「尺寸变大了 / 帧数 > 1 / 帧号在推进」。
##
## ---------------------------------------------------------------------------
## Q 版是怎么量出来的（不是随口说"画可爱一点"）
## ---------------------------------------------------------------------------
## 「Q 版」在像素上等于三件事，全部做成了可断言的数：
##   ① **胖**：刃身半宽 ÷ 剑全长 = 8.2 / 82 ≈ 0.100
##      （旧的写实细剑是 2.7 / 62 ≈ 0.044，肉眼就是"细长"与"敦实"的差别）
##   ② **粗描边**：描边厚 ÷ 画布 = 3.0 / 96 ≈ 0.031（旧版 1.6 / 64 = 0.025）
##   ③ **大配重球 + 圆刃尖**：配重球半径 ÷ 刃身半宽 = 5.5 / 8.2 ≈ 0.67
##      （旧版 2.3 / 2.7 ≈ 0.85 但绝对值只有 2.3px，缩到 64 里像根针）
## `shape_metrics()` 把这些数暴露出来，`verify_cursor.gd` 的 H 组直接断言。

const SIZE := 96                 ## 每帧画布边长（旧版 64 —— 用户要求「大一点」）
const SUPERSAMPLE := 3           ## 4 倍太慢（8 帧要几百毫秒），3 倍已经看不出锯齿
const FRAMES := 8                ## 动画帧数
const FPS := 14.0                ## 动画帧率（14fps 的"发抖"感刚好，再快就糊了）
const APP_DUR := 0.14            ## 出现时的弹入时长

## ---- 动画序列（每帧一组参数，写死而不是用 sin 算） -------------------------
## 为什么要写死：`sin(t)` 生成的序列不闭合到起始值，循环时会有一个"跳"。
## 手写 8 帧可以让首尾自然接上（-6 → +6 → -6 的往返），看起来是"两把剑在互相敲"。
##
## SPREAD：两把剑相对静止角的开合量（度）。正值 = 刃身张开（像剪刀打开）。
const SPREAD_DEG: Array[float] = [-6.0, -3.0, 0.0, 3.0, 6.0, 3.0, 0.0, -3.0]
## PULSE：整体缩放脉动。和 SPREAD 反相 —— 张开的瞬间收一点，合拢时鼓一下，
## 这样读起来是"咬合"而不是"胀缩"。
const PULSE: Array[float] = [1.00, 1.02, 1.05, 1.07, 1.05, 1.02, 1.00, 0.99]
## SPARK：交叉点的四角星芒强度。在最"紧"的两帧最亮 —— 那一下像磕出了火星。
const SPARK: Array[float] = [0.20, 0.55, 1.00, 0.62, 0.18, 0.55, 1.00, 0.60]

## ---- 剑的几何（96px 画布坐标，沿剑轴从柄到尾的"轴向距离"） ----------------
const CROSS_AT := 38.0           ## 交叉点所在的轴向位置（= 视觉重心，让整把剑对称）
const POMMEL_R := 5.5            ## 柄尾配重球半径（Q 版要圆、要明显）
const GRIP_A0 := 2.2             ## 握柄起点
const GRIP_A1 := 15.5            ## 握柄终点
const GRIP_HW := 3.6             ## 握柄半宽
const GUARD_A := 17.5            ## 护手中心
const GUARD_HL := 13.0           ## 护手半长（垂直剑轴）
const GUARD_HT := 3.4            ## 护手半厚（沿剑轴）
const BLADE_A0 := 20.0           ## 刃身根部
const BLADE_A1 := 76.0           ## 刃身直段末端（再往外是圆头）
const BLADE_HW0 := 8.2           ## 刃身根部半宽 —— Q 版的"胖"就在这个数
const BLADE_HW1 := 6.0           ## 刃身末端半宽
const OUTLINE := 3.0             ## 深色外描边厚度（Q 版要粗）

## ---- 配色（深海奇幻 + Q 版高饱和） ----------------------------------------
const C_OUTLINE := Color(0.071, 0.137, 0.169, 1.0)   # #12232b 深蓝黑，不用纯黑
const C_BLADE := Color(0.910, 0.957, 1.000, 1.0)     # #e8f4ff 近白冷钢
const C_BLADE_HI := Color(1.000, 1.000, 1.000, 1.0)  # 纯白高光带
const C_BLADE_SH := Color(0.659, 0.776, 0.855, 1.0)  # #a8c6da 刃身暗面
const C_GUARD := Color(1.000, 0.820, 0.400, 1.0)     # #ffd166 暖金护手
const C_GUARD_SH := Color(0.851, 0.659, 0.235, 1.0)  # #d9a83c
const C_GRIP := Color(0.478, 0.294, 0.180, 1.0)      # #7a4b2e 皮革握柄
const C_GRIP_SH := Color(0.306, 0.184, 0.110, 1.0)   # #4e2f1c
const C_SPARK := Color(0.749, 0.957, 1.000, 1.0)     # #bff4ff 冷青火星

var _frames: Array[Texture2D] = []
var _blank_cursor: ImageTexture = null
var _active := false
var _headless := false
var _t := 0.0
var _frame := -1
var _os_hidden := false


func _ready() -> void:
	_headless = DisplayServer.get_name() == "headless"
	visible = false
	centered = true
	z_index = 100                      # 压在棋盘与特效之上；面板开着时本来就会隐藏
	set_process(false)
	_build_frames()
	_build_blank_cursor()
	texture = _frames[0]
	if _frames.is_empty():
		push_warning("AttackCursor 生成失败（0 帧），攻击光标将不显示")


# ================================================================ 对外接口

## 是否处于「交叉双剑」状态。headless 下同样有效（供回归套件断言状态机）。
func is_active() -> bool:
	return _active


## 想要/不想要攻击光标。重复设置同一状态不会重置动画进度（避免每帧抖动）。
func set_wanted(want: bool) -> void:
	if want == _active:
		return
	_active = want
	if not _active:
		visible = false
		scale = Vector2.ONE
		_hide_os_cursor(false)
		set_process(false)
		return

	# 每次重新亮起来都从第 0 帧开始 —— 这样「出现」和「开始动」是同一个瞬间，
	# 不会出现"刚出现就停在某个中间相位"的怪样子。
	_t = 0.0
	_frame = -1
	_update_frame()
	global_position = get_global_mouse_position()
	scale = Vector2(0.62, 0.62)
	visible = true
	_hide_os_cursor(true)
	set_process(true)


## 每帧推进动画 + 跟随鼠标。
##
## `main.gd` 的 `_process()` 里调用。**非激活时直接返回**：
## 隐藏状态下没有理由每帧算位置和换贴图。
func tick(delta: float) -> void:
	if not _active:
		return
	_t += delta
	global_position = get_global_mouse_position()

	var app := 1.0
	if _t < APP_DUR:
		app = lerpf(0.62, 1.0, _ease_out_back(clampf(_t / APP_DUR, 0.0, 1.0)))
	scale = Vector2(app, app)

	_update_frame()


## 强制把系统光标状态刷成当前状态（换窗口 / 重建后调用）。
func refresh() -> void:
	_hide_os_cursor(_active)


## 当前帧贴图（测试/预览用）。
##
## ⚠️ 函数名不能用 `texture()` —— `Sprite2D` 自己有一个 `texture` 属性，
## 同名函数会把它遮成一个常量，于是 `texture = _frames[0]` 报
## 「Cannot assign a new value to a constant」，而报错位置指向赋值那一行、
## 完全看不出是函数名撞了（第五十四轮踩过）。
func frame_texture() -> Texture2D:
	return _frames[_frame] if _frame >= 0 and _frame < _frames.size() else null


func frame_count() -> int:
	return _frames.size()


func frame_index() -> int:
	return _frame


## 取第 i 帧贴图（测试用：逐帧比对像素，验「8 帧真的不一样」）。
func frame_at(i: int) -> Texture2D:
	if i < 0 or i >= _frames.size():
		return null
	return _frames[i]


func cursor_size() -> int:
	return SIZE


## Q 版的三个可量化特征（`verify_cursor.gd` H 组直接断言这三个数）。
##
## 都是**比值**而不是绝对值 —— 将来想把光标整体放大到 128 也不会让断言失效，
## 而「悄悄画回细长写实风」会被立刻抓出来。
func shape_metrics() -> Dictionary:
	var sword_len := BLADE_A1 + BLADE_HW1            # 柄尾到刃尖的总轴向长度
	return {
		"size": float(SIZE),
		"sword_len": sword_len,
		"blade_half": BLADE_HW0,
		"outline": OUTLINE,
		"pommel_r": POMMEL_R,
		# ① 胖：刃身半宽 / 剑全长
		"fatness": BLADE_HW0 / maxf(1.0, sword_len),
		# ② 粗描边：描边 / 画布
		"outline_ratio": OUTLINE / float(SIZE),
		# ③ 大配重球：配重球半径 / 刃身半宽
		"pommel_ratio": POMMEL_R / maxf(0.001, BLADE_HW0),
	}


# ================================================================ 内部

func _update_frame() -> void:
	if _frames.is_empty():
		return
	var idx: int = int(_t * FPS) % _frames.size()
	if idx == _frame:
		return
	_frame = idx
	texture = _frames[idx]


## 藏 / 还系统光标。
##
## 用「1×1 全透明自定义光标」而不是 `Input.set_mouse_mode(MOUSE_MODE_HIDDEN)`：
## 后者改的是**全局**鼠标模式，一旦在某条异常路径上没恢复，玩家的系统鼠标
## 就一直不显示了；而自定义光标是本进程私有的，进程结束 OS 自动还原。
func _hide_os_cursor(hide: bool) -> void:
	if _headless:
		return
	if hide == _os_hidden:
		return
	_os_hidden = hide
	if hide and _blank_cursor != null:
		Input.set_custom_mouse_cursor(_blank_cursor, Input.CURSOR_ARROW, Vector2(0, 0))
	else:
		Input.set_custom_mouse_cursor(null, Input.CURSOR_ARROW)


func _build_blank_cursor() -> void:
	var img := Image.create_empty(1, 1, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))
	_blank_cursor = ImageTexture.create_from_image(img)


func _exit_tree() -> void:
	# 兜底：节点被移除时一定把系统光标还回去
	_hide_os_cursor(false)


static func _ease_out_back(k: float) -> float:
	const C1 := 1.70158
	const C3 := C1 + 1.0
	var x := k - 1.0
	return 1.0 + C3 * x * x * x + C1 * x * x


# ================================================================ 生成贴图

func _build_frames() -> void:
	_frames.clear()
	_frames.resize(FRAMES)
	for i in range(FRAMES):
		_frames[i] = _render_frame(i)


## 渲染第 idx 帧。
##
## 先按 SUPERSAMPLE 倍尺寸逐像素填充多边形，再 LANCZOS 降到 SIZE ——
## 和项目里其它程序化素材（`tools/art/*.py`）同一套做法，斜边不出锯齿。
func _render_frame(idx: int) -> Texture2D:
	var big: int = SIZE * SUPERSAMPLE
	var img := Image.create_empty(big, big, false, Image.FORMAT_RGBA8)
	img.fill(Color(0, 0, 0, 0))

	var s := float(SUPERSAMPLE)
	var center := Vector2(float(big), float(big)) * 0.5
	var spread := deg_to_rad(SPREAD_DEG[idx % SPREAD_DEG.size()])
	var sc := float(PULSE[idx % PULSE.size()]) * s

	# 两把剑的基准方向：右上 / 左上（各自偏离竖直 45°），
	# 再各自朝相反方向转 spread/2 —— 这就是"剪刀开合"。
	var base := Vector2(0.7071, -0.7071)
	var dir_a := base.rotated(spread * 0.5)
	var dir_b := Vector2(-base.x, base.y).rotated(-spread * 0.5)

	# 先画 B（在后），再画 A（在前）：A 的深色描边压在 B 的刃身上，
	# 交叉处自然形成一道暗缝，层次立刻读得出来。
	_draw_sword(img, center, dir_b, sc)
	_draw_sword(img, center, dir_a, sc)

	# 交叉点的四角星芒：画在最后，压在两道剑身上，
	# 读起来像"两把剑磕在一起迸出火星"。
	var spark: float = SPARK[idx % SPARK.size()]
	if spark > 0.01:
		_draw_spark(img, center, (11.0 + 5.0 * spark) * s, spark)

	img.resize(SIZE, SIZE, Image.INTERPOLATE_LANCZOS)
	return ImageTexture.create_from_image(img)


## 画一把剑。
##
## `dir` 是**从柄指向刃尖**的单位向量；`center` 是交叉点（剑的视觉重心）。
## 所有几何按轴向距离描述，这样"把剑加长"只需要改 BLADE_A1 一个数。
func _draw_sword(img: Image, center: Vector2, dir: Vector2, s: float) -> void:
	var perp := Vector2(-dir.y, dir.x)
	var hilt: Vector2 = center - dir * (CROSS_AT * s)

	var o: float = OUTLINE * s

	# ---- 各部件几何 ----
	var grip := _quad(hilt, dir, perp, GRIP_A0, GRIP_A1, GRIP_HW, GRIP_HW, s)
	var gx := (GUARD_A - GUARD_HT) * s
	var guard := _quad(hilt, dir, perp, GUARD_A - GUARD_HT, GUARD_A + GUARD_HT, GUARD_HL, GUARD_HL, s)
	var blade := _quad(hilt, dir, perp, BLADE_A0, BLADE_A1, BLADE_HW0, BLADE_HW1, s)

	var blade_tip: Vector2 = hilt + dir * (BLADE_A1 * s)
	var guard_l: Vector2 = hilt + dir * (GUARD_A * s) + perp * (GUARD_HL * s)
	var guard_r: Vector2 = hilt + dir * (GUARD_A * s) - perp * (GUARD_HL * s)
	var pommel: Vector2 = hilt

	# ---- 第一遍：深色轮廓（凸多边形按半径膨胀 = 各边粗描 + 各顶点画圆） ----
	for poly in [grip, guard, blade]:
		_stroke_convex(img, poly, o, C_OUTLINE)
	_fill_circle(img, blade_tip, BLADE_HW1 * s + o, C_OUTLINE)
	_fill_circle(img, pommel, POMMEL_R * s + o, C_OUTLINE)
	# 护手两端做成圆头 —— Q 版不能有方角
	_fill_circle(img, guard_l, GUARD_HT * s + o, C_OUTLINE)
	_fill_circle(img, guard_r, GUARD_HT * s + o, C_OUTLINE)

	# ---- 第二遍：本体 ----
	#
	# ⚠️ 刃身必须**沿轴向劈成明暗两半**，不能只填一块平色。
	#    第一版是「整块 C_BLADE + 正中一道窄亮条 + 正中一道窄暗条」，
	#    但那两条都骑在轴线上、左右对称，渲染出来就是一根白棒子
	#    （截图里完全看不出是刃，像两根筷子 —— 见 docs/cursor_swords_q.png
	#     参考图对比：那边刃身左上半亮、右下半暗，一眼就认得出是刀）。
	# 现在按 `perp` 分界：-perp 一侧（受光侧）压亮，+perp 一侧（背光侧）压暗，
	# 中间那道分界线本身就是刃脊。
	_fill(img, blade, C_BLADE)
	_fill(img, _side_quad(hilt, dir, perp, BLADE_A0, BLADE_A1,
		BLADE_HW0, BLADE_HW1, s, 1.0), C_BLADE_SH)     # 背光侧
	_fill(img, _side_quad(hilt, dir, perp, BLADE_A0 + 1.4, BLADE_A1 - 2.0,
		BLADE_HW0 * 0.80, BLADE_HW1 * 0.80, s, -1.0), C_BLADE_HI)  # 受光侧
	# 刃脊：沿轴向的一条极细亮线，让两半之间有"折过一刀"的转折
	_fill(img, _quad(hilt, dir, perp, BLADE_A0 + 1.0, BLADE_A1 - 2.0,
		0.55, 0.45, s), C_BLADE_HI)
	_fill_circle(img, blade_tip, BLADE_HW1 * s, C_BLADE)
	# 圆头补一次受光侧，否则亮面会在圆头前突然断掉
	_fill_circle(img, blade_tip - dir * (2.0 * s) - perp * (BLADE_HW1 * 0.22 * s),
		BLADE_HW1 * s * 0.46, C_BLADE_HI)

	_fill(img, guard, C_GUARD)
	_fill_circle(img, guard_l, GUARD_HT * s, C_GUARD)
	_fill_circle(img, guard_r, GUARD_HT * s, C_GUARD)
	# 护手下半压暗，做出圆柱感
	_fill(img, _quad(hilt, dir, perp, GUARD_A + GUARD_HT * 0.10, GUARD_A + GUARD_HT,
		GUARD_HL * 0.96, GUARD_HL * 0.96, s), C_GUARD_SH)
	_fill_circle(img, guard_l, GUARD_HT * s * 0.45, C_GUARD_SH)
	_fill_circle(img, guard_r, GUARD_HT * s * 0.45, C_GUARD_SH)

	_fill(img, grip, C_GRIP)
	# 握柄缠绳：两道横向暗纹
	for k in range(2):
		var a0: float = GRIP_A0 + 2.0 + float(k) * 5.4
		_fill(img, _quad(hilt, dir, perp, a0, a0 + 1.5, GRIP_HW * 0.95, GRIP_HW * 0.95, s), C_GRIP_SH)

	_fill_circle(img, pommel, POMMEL_R * s, C_GUARD)
	_fill_circle(img, pommel + dir * (0.9 * s) - perp * (1.4 * s), POMMEL_R * s * 0.42, C_BLADE_HI)

	# 未使用变量消除（gx 保留给将来调护手位置时做参考）
	if gx < 0.0:
		pass


## 四角星芒（交叉点闪光）。
func _draw_spark(img: Image, center: Vector2, r: float, strength: float) -> void:
	if r <= 1.0:
		return
	var pts := PackedVector2Array()
	var inner := r * 0.16
	for i in range(8):
		var ang: float = TAU * float(i) / 8.0 - PI * 0.5
		var rad: float = r if (i % 2 == 0) else inner
		pts.append(center + Vector2(cos(ang), sin(ang)) * rad)
	var col := Color(C_SPARK.r, C_SPARK.g, C_SPARK.b, clampf(strength, 0.0, 1.0))
	_fill(img, pts, col)


# ---------------------------------------------------------------- 几何图元

## 沿剑轴的一个梯形（a0..a1 是轴向区间，hw0/hw1 是两端半宽）。
func _quad(hilt: Vector2, dir: Vector2, perp: Vector2,
		a0: float, a1: float, hw0: float, hw1: float, s: float) -> PackedVector2Array:
	var p0: Vector2 = hilt + dir * (a0 * s)
	var p1: Vector2 = hilt + dir * (a1 * s)
	return PackedVector2Array([
		p0 + perp * (hw0 * s), p1 + perp * (hw1 * s),
		p1 - perp * (hw1 * s), p0 - perp * (hw0 * s)])


## 沿剑轴的**半边**梯形：从轴线到一侧边缘。`side` = +1 或 -1 选哪一侧。
##
## 用来给刃身做明暗分面 —— 整块一个颜色的刃看起来像筷子，
## 从轴线劈成两半、一侧亮一侧暗，立刻就有了"刀"的形状。
func _side_quad(hilt: Vector2, dir: Vector2, perp: Vector2,
		a0: float, a1: float, hw0: float, hw1: float, s: float,
		side: float) -> PackedVector2Array:
	var p0: Vector2 = hilt + dir * (a0 * s)
	var p1: Vector2 = hilt + dir * (a1 * s)
	return PackedVector2Array([
		p0, p1,
		p1 + perp * (hw1 * s * side),
		p0 + perp * (hw0 * s * side)])


## 粗线段 -> 四边形。
func _seg(a: Vector2, b: Vector2, half_w: float) -> PackedVector2Array:
	var d: Vector2 = (b - a).normalized()
	var p := Vector2(-d.y, d.x) * half_w
	return PackedVector2Array([a + p, b + p, b - p, a - p])


## 把凸多边形向四周膨胀 `radius` 后填色（= 边粗描 ∪ 顶点圆）。
## 只要外面再压一遍原尺寸的本体色，就得到均匀贴合剪影的描边。
func _stroke_convex(img: Image, poly: PackedVector2Array, radius: float, col: Color) -> void:
	var n := poly.size()
	for i in range(n):
		_fill(img, _seg(poly[i], poly[(i + 1) % n], radius), col)
	for p in poly:
		_fill_circle(img, p, radius, col)


# ---------------------------------------------------------------- 填充

## even-odd 扫描线填充多边形（凸/凹 / 顺逆时针都可以）。
func _fill(img: Image, pts: PackedVector2Array, col: Color) -> void:
	if pts.size() < 3 or col.a <= 0.001:
		return

	var n := pts.size()
	var min_y := 1e20
	var max_y := -1e20
	for p in pts:
		min_y = minf(min_y, p.y)
		max_y = maxf(max_y, p.y)

	var y0: int = maxi(0, int(floor(min_y)))
	var y1: int = mini(img.get_height() - 1, int(ceil(max_y)))
	for y in range(y0, y1 + 1):
		var sy := float(y) + 0.5
		var xs: Array[float] = []
		for i in range(n):
			var a: Vector2 = pts[i]
			var b: Vector2 = pts[(i + 1) % n]
			if (a.y <= sy and b.y > sy) or (b.y <= sy and a.y > sy):
				var t: float = (sy - a.y) / (b.y - a.y)
				xs.append(a.x + t * (b.x - a.x))
		if xs.size() < 2:
			continue
		xs.sort()
		var k := 0
		while k + 1 < xs.size():
			var x0: int = maxi(0, int(ceil(xs[k] - 0.5)))
			var x1: int = mini(img.get_width() - 1, int(floor(xs[k + 1] - 0.5)))
			for x in range(x0, x1 + 1):
				img.set_pixel(x, y, col)
			k += 2


func _fill_circle(img: Image, center: Vector2, radius: float, col: Color) -> void:
	if radius <= 0.0 or col.a <= 0.001:
		return
	var r2: float = radius * radius
	var x0: int = maxi(0, int(floor(center.x - radius)))
	var x1: int = mini(img.get_width() - 1, int(ceil(center.x + radius)))
	var y0: int = maxi(0, int(floor(center.y - radius)))
	var y1: int = mini(img.get_height() - 1, int(ceil(center.y + radius)))
	for y in range(y0, y1 + 1):
		var dy: float = float(y) + 0.5 - center.y
		for x in range(x0, x1 + 1):
			var dx: float = float(x) + 0.5 - center.x
			if dx * dx + dy * dy <= r2:
				img.set_pixel(x, y, col)
