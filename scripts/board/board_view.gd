extends Node2D

## BoardView —— 11×11 棋盘渲染 + 玩家 + 演出。
##
## 铁律：本文件不含任何游戏规则。所有数据来自 GameApi（即 C++ 的 get_tile_info 等），
## 这里只负责「把 C++ 说的样子画出来」。
##
## 缺图容错：assets/sprites/<name>.png 不存在时，用 MtPalette 的纯色块 + 字形占位。
##
## 坐标约定：本节点局部坐标 (0,0) = 棋盘左上角；外部用 position 定位。

const SpriteLib = preload("res://scripts/core/sprite_lib.gd")
const MtPalette = preload("res://scripts/core/mt_palette.gd")

# ---------------------------------------------------------------- 动画参数
## 一格位移的时长（秒）= 4.5 格/秒。
##
## ⚠️ 这个值与 main.gd 的 `REPEAT_DELAY` **必须基本相等**（差一帧以内）：
##   · 小于它 → 补间在上一步没走完时被新的接管，人物会**永远追不上目标格**
##     （实测 0.13 vs 0.14 时稳态滞后约 7px；若差距拉大会滞后近一整格）
##   · 大于它 → 到了格心还要干等，每格之间出现静止帧，就是"停一下再走"
## 所以连走节奏不是靠"缩短间隔"，而是靠**缩短一格本身的时长 + 动画跟着位移走**。
const MOVE_DUR := 0.22
const LUNGE_DUR := 0.075        # 撞击/攻击前冲
const FX_ITEM_DUR := 0.30       # 拾取/开门消失
const GRID_LINE_ALPHA := 0.045

# ---------------------------------------------------------------- 精灵内容对齐
# 抽出来的帧是 256×256 画布，但角色内容只占其中一块（下方 71%）。
# 实测（旧 anim 全帧并集；Qoder v4 重画稿逐帧量过，四向也全部落在同一范围内）：
#   TOP = 67  BOTTOM = 249  →  src_h = 182
# （单帧各自不同，必须取并集否则会切到头；v4 的头发/抬脚没有越界）
# 水平中心 ≈128（正好是画布中心），垂直中心 = (67+249)/2 = 158。
#
# ⚠️ 第五十七轮回退：v8 那一版把画布重导出到 384 并把显示尺寸拉到 1.8 格
# （见 docs/FIXES.md 第五十五轮），用户反馈「莫名奇妙把人物变大了」，要求回退。
# 现在画布回到 256、显示高度回到 0.91 格，人物与格子、怪物、道具的尺寸关系
# 回到第五十五轮之前的样子。
const ANIM_CANVAS := 256.0
const ANIM_CONTENT_TOP := 67.0
const ANIM_CONTENT_BOTTOM := 249.0
## 整张画布相对格子的比例。
##
## 1.28 是「整张 256 画布」相对格子的比例，实际内容只有画布高的 71%
## （纵向 67..249 共 182px），所以真实身高约 0.91 格。
const PLAYER_CANVAS_RATIO := 1.28

# ---------------------------------------------------------------- 运行状态
var api: Object = null

var map_w: int = 11
var map_h: int = 11
var tile_size: int = 96
## 当前章节（1..6）：决定地面/墙体主题贴图与机关配色。
var _chapter: int = 1
var _tile_size_from_layout: bool = false    ## true = 显示尺寸由 main.gd 的布局指定
## 整体缩放系数：格子**始终**按精灵原生尺寸（96）绘制，然后整个棋盘节点
## 统一缩放。这样相邻格的贴图边缘严格对齐、无缝；如果改成把 tile_size
## 拉到 109，最近邻采样会把每张贴图外圈的暗边放大成一条条粗网格线。
var view_scale: float = 1.0

var _tiles: Array = []                      ## [y][x] -> 契约 §5 规范化字典
var _player_cell: Vector2i = Vector2i.ZERO
var _facing: Vector2i = Vector2i(0, 1)
var _player_px: Vector2 = Vector2.ZERO      ## 玩家绘制左上角（补间中为中间值）
var _move_tween: Tween = null
var _squash_tween: Tween = null             ## 挤压拉伸补间（必须可杀，否则连走时互相抢值）
var _since_last_step: float = 99.0          ## 距上一次移动过了多久（判断"是否从静止起步"）

var _fx: Dictionary = {}                    ## Vector2i -> {"kind":String,"t":float,"dur":float}
var _swings: Array = []                     ## 甩尾横扫特效列表
var _shake_t: float = 0.0
var _shake_dur: float = 0.0
var _shake_amp: float = 0.0

var _font: Font = null
var _flash: float = 0.0                     ## 全屏闪烁（上下楼/受伤）
var _squash: float = 1.0                    ## 纵向挤压系数：<1 压扁，>1 拉长
var _tail_phase: float = 0.0                ## 尾巴摆动相位（走路时累加）
var _bob_t: float = 0.0                     ## 待机呼吸/浮动的累计时间
var _anim_t: float = 0.0                    ## 动画计时器（帧序列播放）
## 步幅相位（0..1 一个完整步态循环 = 左右脚各迈一次）。**由实际位移驱动**，
## 不是计时器：走一格 = 半个循环（一条腿迈出到另一条腿落地），脚踩的节奏
## 与移动距离严格挂钩，无论连走多快多慢都不会打滑。
var _walk_phase: float = 0.0
var _walk_prev_px: Vector2 = Vector2.ZERO   ## 上一帧的绘制坐标，用来算这帧走了多远
## 一个完整跑步循环要走过多少格。
## v4 每向正好 8 帧一个闭合循环，对应左右腿各迈一次 = 两格。
const WALK_CYCLE_GRIDS := 2.0

## 每个走路动作「一个循环」实际占多少帧（来自上面那组自相关测量）。
## v4：Qoder 用旧帧角色重画的四向步态，每向都是干净闭合的 8 帧循环。
const WALK_CYCLE_FRAMES := {
	"walk_right": 8,
	"walk_left": 8,
	"walk_up": 8,
	"walk_down": 8,
}

## 每个走路动作「一个循环」跨几格。
## v4 的 8 帧里两只脚各迈一次（左脚 phase、右脚 phase+0.5），所以一个完整
## 循环 = 两步 = 两格；每格走半个循环（4 帧），0.22s 一格约 18fps 步频。
## 四向同一节奏，不再为上下走单独塞 6/7 帧的拼凑循环。
const WALK_CYCLE_GRIDS_FOR := {
	"walk_up": 2.0,
	"walk_down": 2.0,
	"walk_left": 2.0,
	"walk_right": 2.0,
}
## 身体扭转角（攻击甩尾时用；单位度）。位移永远是 0，甩尾靠**旋转**表现。
var _body_twist: float = 0.0
var _twist_tween: Tween = null              ## 拧腰补间（必须可杀，否则连招时互相抢值）
var _move_timer: float = 0.0                ## >0 表示正在移动，倒计时归零回待机
var _anim_frames: Dictionary = {}           ## 动作名 -> 帧纹理数组（懒加载）


func _ready() -> void:
	_font = ThemeDB.fallback_font
	# 常驻处理：主角有待机呼吸动画，不能停
	set_process(true)


# ================================================================ 外部接口

## 显式指定每个格子的显示边长（像素）。
##
## 为什么需要：C++ 的 get_tile_size() 是**逻辑契约值**（96），但屏幕上的
## 棋盘要按当前视口放大/缩小。显示尺寸与逻辑尺寸分开，判定仍按格子坐标走。
## 必须在 bind() 之前调用，否则会被 bind 里的契约值覆盖。
func set_tile_size(px: int) -> void:
	if px <= 0:
		return
	tile_size = px
	_tile_size_from_layout = true
	_player_px = _cell_to_px(_player_cell)
	queue_redraw()


## 整体缩放：格子仍按原生 96 像素绘制，整个节点统一放大。
##
## 这样做是因为精灵图**四边自带一圈暗色描边**，96px 正方形平铺时
## 相邻两格的描边正好拼成一条细线（看起来是砖缝）；一旦把 tile_size
## 拉到 109 做非整数缩放，每张贴图的外圈描边就被放大成一条粗网格，
## 整片地面变成"窗格"。等比缩放整节点则保持像素对齐，不会出现该问题。
func set_view_scale(s: float) -> void:
	if s <= 0.0:
		return
	view_scale = s
	scale = Vector2(s, s)
	queue_redraw()


## 切换章节主题。只换绘制素材，不改任何规则/格子数据。
func set_chapter(chapter: int) -> void:
	var c := clampi(chapter, 1, 6)
	if c == _chapter:
		return
	_chapter = c
	queue_redraw()


## 绑定数据源并整体重建。
func bind(game_api: Object) -> void:
	api = game_api
	map_w = int(api.get_map_width())
	map_h = int(api.get_map_height())
	if not _tile_size_from_layout:
		tile_size = int(api.get_tile_size())
	refresh_all()


## 读取当前楼层全部 tile + 玩家位置（无动画，用于切层/初始化）。
func refresh_all() -> void:
	_tiles.clear()
	for y in range(map_h):
		var row: Array = []
		for x in range(map_w):
			row.append(api.get_tile_info(x, y))
		_tiles.append(row)

	_fx.clear()
	_player_cell = api.get_player_pos()
	_facing = api.get_player_facing()
	_player_px = _cell_to_px(_player_cell)
	queue_redraw()


## 只刷新单格（拾取/开门/战斗后）。
func refresh_tile(cell: Vector2i) -> void:
	if not _in_bounds(cell):
		return
	while _tiles.size() <= cell.y:
		_tiles.append([])
	var row: Array = _tiles[cell.y]
	while row.size() <= cell.x:
		row.append({})
	row[cell.x] = api.get_tile_info(cell.x, cell.y)
	queue_redraw()


## 整体重读（状态可能大范围变化时用）。
func refresh_snapshot() -> void:
	for y in range(map_h):
		if y >= _tiles.size():
			break
		var row: Array = _tiles[y]
		for x in range(map_w):
			if x < row.size():
				row[x] = api.get_tile_info(x, y)
	_player_cell = api.get_player_pos()
	_facing = api.get_player_facing()
	_player_px = _cell_to_px(_player_cell)
	queue_redraw()


## 玩家移到新格；animate=true 时走一段有"生命感"的移动。
##
## 之前只是线性平移 0.10 秒，看起来像贴图滑动，很生硬。
## 现在做成一次小跳跃：
##   · 位置    ：起跳加速、落地减速（EASE_IN_OUT），并在中途稍微抬高 → 有"跳一格"的感觉
##   · 挤压拉伸：起跳瞬间纵向拉长、落地瞬间压扁，是卡通角色最重要的生命感来源
##   · 尾巴摆动：移动期间 _tail_phase 累加，侧面/背面时尾巴跟着摆
func set_player_cell(cell: Vector2i, animate: bool = true) -> void:
	var from_px := _player_px
	# ⚠️ 上一格必须在覆盖 `_player_cell` **之前**存下来。
	# 走路补间只跑了一半就被下一步打断时（`main.gd` 的 `_play_move()` 只等
	# `STEP_ANIM_WAIT = 0.02s` 就放开 `_busy`，而一格要走 `MOVE_DUR = 0.22s`），
	# 这一段「还没走完的腿」的终点正是**旧的** `_player_cell` 格心 ——
	# 见 `_move_waypoints()`：拐弯必须先走到那里再拐。
	var prev_cell := _player_cell
	_player_cell = cell
	var to_px := _cell_to_px(cell)
	if not animate:
		_kill_move_tween()
		# ⚠️ 不是无脑瞬移：换层 / 读档这种"真的隔了好几格"的才允许硬跳，
		# 相邻一格的差异（`_sync_state` 的兜底对齐）必须平滑收拢，
		# 否则半路补间被 `_sync_state` 一帧拽到目标格，就是"飞过来"。
		var jump := (_player_px - to_px).length()
		if jump > float(maxi(1, tile_size)) * 1.6:
			_player_px = to_px
			_squash = 1.0
		else:
			_settle_to_cell(0.06)
		queue_redraw()
		return

	# ⚠️ "从静止起步"要用**距上一步的时间**来判断，不能用 _move_timer ——
	# 连走时如果中间有停顿（演出、冷却），_move_timer 会归零，
	# 于是每走一格都被误判成"刚起步"，每格都重播一次挤压 → 整个人在抖。
	var starting_from_idle := _since_last_step > 0.35
	_since_last_step = 0.0

	_kill_move_tween()

	# ⚠️ 补间时长必须**按距离算**，不能固定 MOVE_DUR。
	#
	# 固定时长的唯一自洽前提是"每次调用都正好走一格"。而输入缓冲会把积压的
	# 按键按 `STEP_COOLDOWN = 0.025` 秒的间隔快速放出来（演出结束后一次性倾泻），
	# 于是 0.22 秒里发生了 4 次 `set_player_cell`：
	#   第 1 次目标 1 格外，跑 11% 被杀；
	#   第 2 次目标变成 2 格外，仍只给 0.22 秒 → 速度翻倍；
	#   第 3 次 3 格外、第 4 次 4 格外 —— 最后一段要以 3~4 倍速冲刺才追得上，
	# 视觉上就是人物"嗖"地飞过好几格。实测逐帧截图：正常走路 4~7px/帧，
	# 缓冲倾泻时段 12~13px/帧（2.5 倍），第一帧还有 36px 的单帧跳变。
	#
	# 改成恒定速度后：一格的距离 => span == MOVE_DUR，正常走路完全不变；
	# 落后几格则按比例拉长时间，人物始终以同一个速度走，只是把落下的路补完。
	var walk_speed := float(maxi(1, tile_size)) / maxf(0.01, MOVE_DUR)
	# ⚠️ 拐弯必须先走完这一格，再拐 —— 不能半路斜切。
	#
	# 起点是 `_player_px`（当前实际绘制坐标，可能停在半路），终点是新格中心。
	# 只连这两点的话，「向右走到 27% 又改按上」就会被画成一条**对角线**：
	# 人物从半格处斜着飞进斜对面那格，中间那一格（拐角格）根本没经过。
	# 用户 m07491 的截图红字「走路为什么有时候会从这一格直接走到箭头那一格？」
	# 说的就是这个。
	#
	# 正确做法是加**途经点**：上半程走完到旧格中心（补完没走完的那半格），
	# 下半程再从旧格中心沿新方向走一格。总路程变长（半格 + 一格 = 1.5 格），
	# 但速度仍是 `walk_speed` 这个常数 —— 视觉上就是「先把这步迈完再拐弯」。
	var points := _move_waypoints(from_px, prev_cell, cell, to_px)
	var total := 0.0
	for i in range(1, points.size()):
		total += (points[i] - points[i - 1]).length()
	var span := clampf(total / maxf(1.0, walk_speed), MOVE_DUR * 0.35, MOVE_DUR * 4.0)
	_move_timer = span + 0.06
	_tail_phase += 1.6      # 每走一步尾巴摆一下

	_move_tween = create_tween()
	# ⚠️ 一律用**线性**，不要 EASE_IN_OUT。
	# EASE_IN_OUT 每一格都"加速→峰值→减速到 0"，而连走时下一步紧接着开始，
	# 于是速度曲线变成「59px/s → 0 → 30px/s → 0 …」的锯齿。
	# 实测第一格峰值 59.2px/s、后续格恒定 30.1px/s —— 同一个人忽快忽慢，
	# 就是用户说的「走路很重、不丝滑」。
	# 线性 + REPEAT_DELAY == MOVE_DUR，上一格刚走完下一格就接上，
	# 速度在整个连走过程中是同一个常数，脚就不用"重新起步"。
	# 折线（拐弯）时每段按**段长比例**分时长，段内仍线性 ⇒ 全程恒速。
	#
	# 注意 `points` 至少要两个点；`_move_waypoints()` 保证这一点。
	for i in range(1, points.size()):
		var seg_from: Vector2 = points[i - 1]
		var seg_to: Vector2 = points[i]
		var seg_len := (seg_to - seg_from).length()
		if seg_len < 0.01:
			continue
		var seg_span := span * (seg_len / maxf(1.0, total))
		_move_tween.tween_method(_apply_player_px, seg_from, seg_to, seg_span) \
			.set_trans(Tween.TRANS_LINEAR)

	if starting_from_idle:
		# 只有从静止起步才做一次极轻的挤压（6% → 现在收窄到 3%），
		# 而且整段必须在**一格之内**走完 —— 旧版 1.5×MOVE_DUR 会拖进第二格，
		# 第二格开头 _kill_squash_tween() 把 _squash 直接砸回 1.0，又是一次弹跳。
		var from_sq := clampf(_squash, 0.97, 1.02)
		_kill_squash_tween()
		_squash_tween = create_tween()
		_squash_tween.tween_method(_apply_squash, from_sq, 0.98, MOVE_DUR * 0.30) \
			.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
		_squash_tween.tween_method(_apply_squash, 0.98, 1.005, MOVE_DUR * 0.32) \
			.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_IN_OUT)
		_squash_tween.tween_method(_apply_squash, 1.005, 1.0, MOVE_DUR * 0.35) \
			.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	else:
		# 连走中：完全不做挤压。跑步动画本身就自带上下起伏，
		# 再叠一层每秒五六次的挤压/回弹，看起来就是整个人在抖。
		_kill_squash_tween()
		_squash = 1.0


func _apply_squash(v: float) -> void:
	_squash = v
	queue_redraw()


## 玩家当前格（表现层自己的记录，注意补间期间也可能是新格）。
func player_cell() -> Vector2i:
	return _player_cell


## 仅更新朝向（用于撞墙时转身）。
func set_facing(dir: Vector2i) -> void:
	if dir == Vector2i.ZERO:
		return
	_facing = dir
	queue_redraw()


## 只转向、**不移动**：把绘制坐标平滑收拢回当前格中心。
## 撞墙 / 开门失败 / 打不过 时用这个，保证「原地转身」，
## 顺带兜住任何残留的移动补间（见 `_settle_to_cell()` 的说明）。
func turn_facing(dir: Vector2i) -> void:
	_settle_to_cell(0.10)
	if dir != Vector2i.ZERO:
		_facing = dir
	queue_redraw()


## 播放「物件消失」特效（拾取 / 开门 / 击杀）。
func play_vanish(cell: Vector2i, kind: String = "pop") -> void:
	set_process(true)
	_fx[cell] = {"kind": kind, "t": 0.0, "dur": FX_ITEM_DUR}
	queue_redraw()


## 撞墙反馈：**只做原地挤压，绝不产生位移**。
##
## 历史坑：这里原来是 play_lunge()，会把绘制坐标往墙里推 0.32 格再弹回
## （96×0.32 ≈ 30.7px）。墙格是实心贴图，于是看起来"撞上去还在摆动"，
## 往下走时人物甚至穿进下面那格墙里。用户明确要求「遇到墙时，那就是不能动了」。
##
## 现在只动**缩放**不动位置：0.94 压扁 → 1.0 回弹，一帧都不离开本格中心。
func play_bump() -> void:
	# 保险：万一上一步补间没走完，平滑收拢回格心（**不能硬赋值**，见 _settle_to_cell）
	_settle_to_cell(0.08)
	_kill_squash_tween()
	_squash_tween = create_tween()
	_squash_tween.tween_method(_apply_squash, _squash, 0.94, 0.055) 		.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	_squash_tween.tween_method(_apply_squash, 0.94, 1.0, 0.11) 		.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN_OUT)
	queue_redraw()


## 播放「撞击/战斗」前冲（**只给战斗用**；撞墙请用 play_bump）。
func play_lunge(dir: Vector2i) -> void:
	if dir == Vector2i.ZERO:
		dir = _facing
	# 起点同样是**当前实际绘制坐标**，不能硬取格心（见 _settle_to_cell 的说明）
	_kill_move_tween()
	var base := _player_px
	var home := _cell_to_px(_player_cell)
	var target := base + Vector2(dir.x, dir.y) * float(tile_size) * 0.32
	_move_timer = maxf(_move_timer, LUNGE_DUR * 2.6)
	_move_tween = create_tween()
	_move_tween.tween_method(_apply_player_px, base, target, LUNGE_DUR) \
		.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	_move_tween.tween_method(_apply_player_px, target, home, LUNGE_DUR * 1.6) \
		.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_IN_OUT)


## 屏幕震动（战斗命中 / 受伤）。
func shake(amplitude: float = 6.0, duration: float = 0.22) -> void:
	_shake_amp = amplitude
	_shake_dur = duration
	_shake_t = duration
	set_process(true)


## 单格闪烁（怪物被击中）。
func flash_cell(cell: Vector2i) -> void:
	play_vanish(cell, "flash")


## 棋盘中心像素（供飘字定位）。
func cell_center_px(cell: Vector2i) -> Vector2:
	return _cell_to_px(cell) + Vector2(tile_size, tile_size) * 0.5


## 屏幕（全局）坐标 -> 格子坐标。越界返回 (-1,-1)。
func global_to_cell(global_pos: Vector2) -> Vector2i:
	var local := (global_pos - global_position) / maxf(0.001, view_scale)
	var cx := int(floor(local.x / float(tile_size)))
	var cy := int(floor(local.y / float(tile_size)))
	if cx < 0 or cy < 0 or cx >= map_w or cy >= map_h:
		return Vector2i(-1, -1)
	return Vector2i(cx, cy)


## 棋盘在屏幕上的矩形（供鼠标命中检测）。
func get_board_rect() -> Rect2:
	return Rect2(global_position,
		Vector2(map_w, map_h) * float(tile_size) * view_scale)


## 该格当前的表现层缓存数据（契约 §5 形状）。
func tile_at(cell: Vector2i) -> Dictionary:
	return _tile_at(cell)


## 攻击时的身体动作：**拧腰甩尾**。
##
## 用户连着两轮反馈：先「前面有怪不是去撞」，再「用尾巴攻击应该是甩尾巴的动作」。
## 前两版都在**平移**（旧版突进 0.46 格；上一版改成小幅度前后蹭 0.12 格），
## 平移无论多小都不是"甩"—— 甩是**绕轴旋转**，不是位移。
##
## 现在改成真正的扭转：
##   · 位置完全不动（`_player_px` 钉死在格心，绝不产生位移）
##   · `_body_twist` 让整个身体绕脚底**旋转**：先反向蓄力 -16°，
##     再猛甩到 +26°（越过目标方向一点，有过冲才有"抽"的力感），
##     回弹到 +12°，最后归零
##   · 尾巴的运动由 play_swing() 的扇形扫掠负责，身体的扭转幅度与之呼应
##
## 旋转而不是位移还有个好处：脚踩在格心不动，不会看起来像在滑步。
func play_attack(dir: Vector2i, strength: float = 1.0) -> void:
	if dir == Vector2i.ZERO:
		dir = _facing
	_facing = dir
	var p := clampf(strength, 0.6, 1.6)
	# 朝左甩和朝右甩，身体拧的方向要镜像，否则看起来是往反方向用力
	var sgn := 1.0
	if dir.x < 0:
		sgn = -1.0
	elif dir.x == 0:
		# 上下甩尾时用固定的左拧（人物是右手持尾），和左右甩区分开
		sgn = -1.0

	# 位置平滑收拢回格心（**不能硬赋值**，见 _settle_to_cell 的说明）
	_settle_to_cell(0.08)
	_kill_twist_tween()

	_twist_tween = create_tween()
	# 四段节奏必须和 _draw_swings() 里的三段曲线对齐，否则「身体在拧、尾巴还没动」
	# 或者反过来「尾巴都抽完了、身体还在回弹」，看着就散了。
	# 甩尾曲线：蓄力 0~0.22、猛甩 0.22~0.64、余势 0.64~1.0（总 dur）。
	# 1) 反向蓄力：往甩尾的反方向拧（含手臂后拉的感觉）
	_twist_tween.tween_method(_apply_twist, _body_twist, -18.0 * sgn * p, 0.075) \
		.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	# 2) 猛甩：越过目标方向，过冲才有"抽"的力感
	_twist_tween.tween_method(_apply_twist, -18.0 * sgn * p, 28.0 * sgn * p, 0.130) \
		.set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
	# 3) 回弹到一个略微倾斜的落点（尾巴还在惯性里）
	_twist_tween.tween_method(_apply_twist, 28.0 * sgn * p, 11.0 * sgn * p, 0.090) \
		.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
	# 4) 站稳
	_twist_tween.tween_method(_apply_twist, 11.0 * sgn * p, 0.0, 0.120) \
		.set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_OUT)

	# 尾巴相位跟着猛推，静态精灵的尾巴也会甩一下
	_tail_phase += 2.4
	queue_redraw()


func _apply_twist(v: float) -> void:
	_body_twist = v
	queue_redraw()


func _kill_twist_tween() -> void:
	if _twist_tween != null and _twist_tween.is_valid():
		_twist_tween.kill()
	_twist_tween = null


## 一次尾巴横扫：鲸鱼娘的鲸尾从身后甩向 dir 方向（攻击的核心表现）。
## slot 用于让连续几次横扫错开角度，看起来像左右来回抽打。
func play_swing(dir: Vector2i, slot: int = 0, power: float = 1.0) -> void:
	if dir == Vector2i.ZERO:
		dir = _facing
	# ⚠️ 一次只留一条甩尾。战斗循环每 0.16s 出一刀，而一条甩尾全程 0.30s，
	# 不清理就会同时挂 2 条，屏幕上出现两条尾巴从不同角度乱甩。
	# 动作是"连续抽"，不是"多尾巴"，所以新的直接顶掉旧的。
	_swings.clear()
	_swings.append({
		"dir": Vector2(dir.x, dir.y),
		"t": 0.0,
		# 时长必须等于战斗循环的出刀间隔（main.gd 里 0.075 + 0.085），
		# 否则一刀还没甩完下一刀就把动作重置了，永远看不到"收尾"。
		"dur": 0.16,
		"slot": slot,
		"power": power,
	})
	set_process(true)
	queue_redraw()


## 受击回弹（怪物反击时人物被顶一下再复位）。
##
## ⚠️ 两条硬约束，都是踩出来的：
## 1. 起点必须是**当前实际绘制坐标** `_player_px`，不能用 `_cell_to_px(_player_cell)`。
##    走路补间跑到一半时硬取格心，人物会被一帧拽回去 —— 这就是用户说的"飞过来"。
## 2. 回弹段**禁止用 `TRANS_ELASTIC`**。弹性缓动前 1/6 段速度是均速的 4~6 倍，
##    而回弹距离在走路中途被触发时能到 80px（0.68 格 + 顶退 0.16 格），
##    实测单帧 48.8px（50.8% 格）—— 还是一帧瞬移，只是换了个更晚的时刻。
##    现在改成按走路速度反推时长的 SINE/EASE_OUT，观感是"被顶开再弹回"，
##    峰值速度只比走路快 1.6 倍。
func hit_recoil(dir: Vector2i) -> void:
	if dir == Vector2i.ZERO:
		dir = _facing
	_kill_move_tween()
	var base := _player_px
	var home := _cell_to_px(_player_cell)
	var push := Vector2(-dir.x, -dir.y) * float(tile_size) * 0.16
	var back := (base + push).distance_to(home)
	var walk_speed := float(maxi(1, tile_size)) / maxf(0.01, MOVE_DUR)
	var span := clampf(back / maxf(1.0, walk_speed) * 0.85, 0.06, MOVE_DUR)
	_move_timer = maxf(_move_timer, 0.07 + span)
	_move_tween = create_tween()
	_move_tween.tween_method(_apply_player_px, base, base + push, 0.07) \
		.set_trans(Tween.TRANS_QUAD).set_ease(Tween.EASE_OUT)
	_move_tween.tween_method(_apply_player_px, base + push, home, span) \
		.set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)


func player_center_px() -> Vector2:
	return _player_px + Vector2(tile_size, tile_size) * 0.5


## 屏幕上的角色**落后逻辑格号多少格**（0 = 已经站正、1 = 刚好差一整格）。
##
## 为什么需要这个数：`main.gd` 的 `_play_move()` 只等 `STEP_ANIM_WAIT`（0.02 秒）
## 就放开 `_busy`，而位移补间要 `MOVE_DUR`（0.22 秒）。所以只要按键间隔短于
## 0.22 秒（人连点、或缓冲回放），**逻辑格号就能一路往前跑，屏幕只能匀速慢慢追**，
## 落后量会累积。tools/verify_move_lag.gd 实测：0.06 秒间隔连点 5 次，
## 逻辑已经走了 5 格，屏幕最大落后 **3.44 格** —— 松手之后人物还要自己飘
## 好一段才停，玩家看到的就是「飞过来」。
##
## 修法不是把 `STEP_ANIM_WAIT` 提到 `MOVE_DUR`（那样每格都要等补间跑完，
## 连走会一格一顿，旧注释里已经否决过），而是**让输入节奏参考这个滞后量**：
## 落后的格数超过一格就把新按键先压进缓冲，等屏幕追上再放行。
func visual_lag_cells() -> float:
	var want := _cell_to_px(_player_cell)
	return (_player_px - want).length() / maxf(1.0, float(maxi(1, tile_size)))


# ================================================================ 绘制

func _process(delta: float) -> void:
	var busy := false

	# 待机呼吸：一直推进，让角色在原地也是"活"的
	_bob_t += delta
	_since_last_step += delta

	# ⚠️ 走路帧**不再用墙钟推进**，改成按实际位移推进。
	# 旧版 _anim_t 按 delta 累加、30 帧 @15fps = 2 秒一个循环，
	# 而走一格只要 0.14~0.25 秒 —— 走完一整格腿才动 2~3 帧，
	# 脚基本是静止的、位移却已经发生，视觉上就是「贴图在滑」，
	# 加上每格的挤压/缓动，整体感觉就是"很重、不丝滑"。
	# 现在：位移多少就迈多少步，脚踩节奏与移动距离严格同步。
	var moved := (_player_px - _walk_prev_px).length()
	_walk_prev_px = _player_px
	# 瞬移（换层/读档/撞墙钉回格心）时 moved 可能是好几格，
	# 会让相位转好几圈看起来像原地抽搐 —— 限幅到一格以内。
	if moved > 0.0001:
		var steps := minf(moved, float(maxi(1, tile_size))) / float(maxi(1, tile_size))
		var action := _anim_action_for(_facing.y, _facing.x)
		_walk_phase = fmod(_walk_phase + steps / _cycle_grids_for(action), 1.0)
	_anim_t += delta

	if _move_timer > 0.0:
		_move_timer = maxf(0.0, _move_timer - delta)

	if _shake_t > 0.0:
		_shake_t = maxf(0.0, _shake_t - delta)
		busy = true

	for cell in _fx.keys():
		var rec: Dictionary = _fx[cell]
		rec["t"] = float(rec["t"]) + delta
		if float(rec["t"]) >= float(rec["dur"]):
			_fx.erase(cell)
			# 特效结束：重新问一次 C++ 这一格现在是什么。
			# 但如果玩家已经站到这一格上，不要动它 —— 否则会把玩家脚下的
			# 地形刷成"特效结束时的样子"，看起来像残留了一只怪。
			if cell != _player_cell:
				refresh_tile(cell)
		else:
			busy = true

	if _flash > 0.0:
		_flash = maxf(0.0, _flash - delta * 2.5)
		busy = true

	# ---- 甩尾横扫
	for i in range(_swings.size() - 1, -1, -1):
		var sw: Dictionary = _swings[i]
		sw["t"] = float(sw["t"]) + delta
		if float(sw["t"]) >= float(sw["dur"]):
			_swings.remove_at(i)
		else:
			busy = true

	queue_redraw()
	# 注意：**始终不关闭 _process**。
	# 主角有待机呼吸（_bob_t），水下光效也要一直动。关掉的话画面会僵死。
	# 每帧一次 queue_redraw 的开销可以忽略。
	pass


func _draw() -> void:
	var origin := _shake_offset()
	var board_px := Vector2(map_w, map_h) * float(tile_size)

	# ---- 棋盘底板
	draw_rect(Rect2(origin - Vector2(3, 3), board_px + Vector2(6, 6)), MtPalette.BOARD_BORDER, false, 2.0)

	# ---- 地面（floor 精灵存在则平铺，否则纯色 + 棋盘格）
	_draw_ground(origin)

	# ---- 逐格物件
	for y in range(map_h):
		for x in range(map_w):
			var cell := Vector2i(x, y)
			var info := _tile_at(cell)
			var t := int(info.get("type", 0))

			# 地面类 tile 已经由 _draw_ground 处理，只额外画标记
			var fx: Variant = _fx.get(cell, null)
			_draw_tile(origin, cell, info, t, fx)

	# ---- 网格线已移除
	# 深海美术的 floor/wall 是**无缝平铺**的连续表面（接缝比已验证 <1），
	# 再叠一层白色网格线会把整片墙重新切成一格格，反而像贴瓷砖。
	# 玩家靠"格子尺寸"和精灵本身就能判读位置，不需要辅助线。

	# ---- 甩尾：**画在人物之前**。
	# 尾巴从腰后长出来，根部被身体挡住一截才自然（画在人物之后会像贴纸贴在她身上）。
	# 前提是尾巴要**足够长**才能露出身体轮廓外 —— 之前长度只有 0.4 格，
	# 整条都落在她的剪影里，屏幕上只剩尾尖一点点，看着像"闪过一道蓝光"。
	# 现在 0.62→1.14 格，可从侧面完整甩出。
	_draw_swings(origin)

	# ---- 玩家（画在物件之上）
	_draw_player(origin)

	# 注：水下光效是独立节点 WaterOverlay（z_index 更高），不在这里画 ——
	# 否则 Board 要每帧重绘 121 格贴图，会严重掉帧。

	# ---- 全屏闪光
	if _flash > 0.0:
		draw_rect(Rect2(origin, board_px), Color(1, 1, 1, _flash * 0.35))



func _draw_ground(origin: Vector2) -> void:
	var floor_tex := SpriteLib.tex("floor")
	var themed := SpriteLib.tex("chapter/ch%d_floor" % _chapter)
	if themed != null:
		floor_tex = themed
	var board_px := Vector2(map_w, map_h) * float(tile_size)

	if floor_tex != null:
		# 地面逐格绘制，但**每格用不同翻转**打散重复感。
		#
		# 之前的三种做法与结局（别重走）：
		#   1. 每格加亚像素偏移 → 相邻格错开，露出底板，整片像贴窗格。
		#   2. 每格画大 1px 想盖住缝 → 缝没盖住，反而错位。
		#   3. 平铺模式一次性铺满 → 无缝隙了，但 121 格长得一模一样，
		#      像墙纸（用户反馈"太假"）。
		#
		# 现在：格子边长 == 贴图原生尺寸（96）时按 1:1 绘制（像素完全不糊），
		# 再用 _cell_hash 决定每格是否水平/垂直翻转（4 种组合），
		# 重复感被打散，而接缝位置不受影响（贴图自身边缘就是缝）。
		for y in range(map_h):
			for x in range(map_w):
				var cell_pos := origin + Vector2(x, y) * float(tile_size)
				var h := _cell_hash(x, y)
				var tint := 0.97 + 0.06 * h
				var variant := int(h * 4.0) % 4
				_draw_tile_flipped(floor_tex,
					Rect2(cell_pos, Vector2(tile_size, tile_size)),
					(variant & 1) != 0, (variant & 2) != 0,
					Color(tint, tint, tint * 1.01, 1.0))

		# 整体轻微压暗，让上方的物件更跳（但不能压太狠，要保持"地面比墙亮"）
		draw_rect(Rect2(origin, board_px), Color(0, 0, 0, 0.06))
		return

	# 纯色 + 微弱棋盘格，避免大块死板
	draw_rect(Rect2(origin, board_px), MtPalette.FLOOR)
	for y in range(map_h):
		for x in range(map_w):
			if (x + y) % 2 == 0:
				var r := Rect2(origin + Vector2(x, y) * float(tile_size),
					Vector2(tile_size, tile_size))
				draw_rect(r, MtPalette.FLOOR_ALT)


## 确定性伪随机（0..1）：同一格永远同一个值，重绘不会闪烁。
func _cell_hash(x: int, y: int) -> float:
	var h := (x * 374761393 + y * 668265263) & 0x7FFFFFFF
	h = (h ^ (h >> 13)) * 1274126177
	h = h & 0x7FFFFFFF
	return float(h % 10000) / 10000.0


## 绘制一张贴图，可选水平/垂直翻转（用于打散地面的重复感）。
func _draw_tile_flipped(tex: Texture2D, rect: Rect2, flip_h: bool, flip_v: bool,
		modulate: Color) -> void:
	if not flip_h and not flip_v:
		draw_texture_rect(tex, rect, false, modulate)
		return
	var c := rect.get_center()
	draw_set_transform(c, 0.0, Vector2(-1.0 if flip_h else 1.0, -1.0 if flip_v else 1.0))
	draw_texture_rect(tex, Rect2(-rect.size * 0.5, rect.size), false, modulate)
	draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)


func _draw_tile(origin: Vector2, cell: Vector2i, info: Dictionary, t: int, fx: Variant) -> void:
	var base := origin + Vector2(cell) * float(tile_size)

	# ---- 特效进度
	var anim_scale := 1.0
	var anim_alpha := 1.0
	var anim_lift := 0.0
	var anim_tint := Color.WHITE

	if fx != null:
		var rec: Dictionary = fx
		var k := clampf(float(rec["t"]) / maxf(0.001, float(rec["dur"])), 0.0, 1.0)
		var kind := String(rec["kind"])
		if kind == "flash":
			# 被击中：白闪两下，不消失
			anim_tint = Color(1, 1, 1, 1).lerp(Color(2.2, 1.6, 1.6, 1.0), sin(k * PI * 2.0) * 0.5 + 0.5)
			anim_scale = 1.0 + sin(k * PI) * 0.12
		else:
			# 拾取 / 开门 / 击杀：放大上浮 + 淡出
			anim_scale = 1.0 + k * 0.45
			anim_alpha = 1.0 - k
			anim_lift = -k * float(tile_size) * 0.35

	# ---- 类型分派
	var rect := Rect2(
		base + Vector2(tile_size, tile_size) * 0.5 * (1.0 - anim_scale) + Vector2(0, anim_lift),
		Vector2(tile_size, tile_size) * anim_scale
	)

	match t:
		0:  # 空地：地面已画，什么都不做
			return
		1:  # 墙
			_draw_wall(rect, info, anim_alpha, cell.x * 11 + cell.y)
		22: # 暗墙（裂缝墙）：画成墙 + 可见裂纹
			_draw_wall(rect, info, anim_alpha, cell.x * 11 + cell.y)
			_draw_crack(rect, anim_alpha, cell.x * 11 + cell.y)
		31, 32, 33, 34, 35, 36, 37, 38, 39, 40:
			_draw_mechanism(rect, info, t, anim_alpha, anim_tint)
		_:
			_draw_object(rect, info, t, anim_alpha * 1.0, anim_tint)


## 给「裂缝墙」（TILE_FAKE_WALL）画裂纹。
## 用户要求：「暗墙做个裂缝，通过攻击可以打碎，然后可以进去」。
## 以前暗墙和真墙用同一张贴图、完全看不出区别，玩家只能靠走路乱撞；
## 现在改成：裂纹**能看见**（提示这里有东西），但必须**主动攻击**才碎。
##
## 裂纹用固定种子生成，保证同一格每次重绘位置一致（不能用随机，否则会闪）。
func _draw_crack(rect: Rect2, a: float, seed_key: int) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = seed_key * 2654435761
	# 从中心向三个方向裂开，末端带分叉 —— 三条主纹够读出"这墙要塌了"
	var c := rect.get_center()
	var reach := rect.size.x * 0.42
	for i in 3:
		var ang := rng.randf_range(-PI, PI)
		var length := reach * rng.randf_range(0.65, 1.0)
		var end := c + Vector2(cos(ang), sin(ang)) * length
		# 主裂纹：偏亮的缝，深色描边让它在深色墙上也能看见
		draw_line(c, end, Color(0.06, 0.10, 0.12, 0.85 * a), 2.6)
		draw_line(c, end, Color(0.72, 0.86, 0.90, 0.55 * a), 1.1)
		# 分叉
		var mid := c.lerp(end, rng.randf_range(0.45, 0.7))
		var bang := ang + rng.randf_range(-0.9, 0.9)
		draw_line(mid, mid + Vector2(cos(bang), sin(bang)) * length * 0.35,
			Color(0.06, 0.10, 0.12, 0.75 * a), 1.8)


func _ellipse_points(c: Vector2, rx: float, ry: float, n: int = 18) -> PackedVector2Array:
	var pts := PackedVector2Array()
	for i in n:
		var ang := TAU * float(i) / float(n)
		pts.append(c + Vector2(cos(ang) * rx, sin(ang) * ry))
	return pts


## 六章机关的程序化图标（34..40 等类型）。纯几何、随状态实时变化：
## 珊瑚机关/门成对配色；潮汐机关高亮当前潮位；骨碑有各自颜色的符文与光环。
func _draw_mechanism(rect: Rect2, info: Dictionary, t: int, a: float, tint: Color) -> void:
	var c := rect.get_center()
	var s := rect.size.x
	var col_a := Color(1.0, 0.52, 0.44)
	var col_b := Color(0.43, 0.72, 1.0)
	if t == 31 or t == 33:
		# 赤珊瑚机关 / 门
		var active := bool(info.get("active", false))
		var open := bool(info.get("walkable", false))
		if t == 31:
			draw_circle(c + Vector2(0, s * 0.03), s * 0.37, Color(0.10, 0.035, 0.05, 0.78 * a))
			if active:
				draw_circle(c, s * 0.45, Color(col_a.r, col_a.g, col_a.b, 0.24 * a))
			draw_arc(c, s * 0.34, 0, TAU, 28, Color(col_a.r, col_a.g, col_a.b, (1.0 if active else 0.55) * a), s * 0.065)
			draw_arc(c, s * 0.23, 0, TAU, 24, Color(1.0, 0.85, 0.77, (0.95 if active else 0.45) * a), s * 0.045)
			# 三瓣珊瑚纹
			for k in 3:
				var ang2 := -PI * 0.5 + float(k - 1) * 0.72
				var tip := c + Vector2(cos(ang2), sin(ang2)) * s * 0.28
				draw_line(c, tip, Color(1.0, 0.63, 0.52, (1.0 if active else 0.62) * a), s * 0.075)
				draw_circle(tip, s * 0.048, Color(1.0, 0.86, 0.74, (1.0 if active else 0.6) * a))
		else:
			if open:
				# 门已开：只剩两侧珊瑚柱与地面光痕，玩家/怪物通过不被遮住
				draw_line(c + Vector2(-s * 0.38, s * 0.43), c + Vector2(-s * 0.38, -s * 0.40),
					Color(col_a.r, col_a.g, col_a.b, 0.46 * a), s * 0.075)
				draw_line(c + Vector2(s * 0.38, s * 0.43), c + Vector2(s * 0.38, -s * 0.40),
					Color(col_a.r, col_a.g, col_a.b, 0.46 * a), s * 0.075)
				draw_arc(c + Vector2(0, s * 0.36), s * 0.34, PI, TAU, 18, Color(1.0, 0.72, 0.62, 0.32 * a), s * 0.035)
			else:
				draw_rect(Rect2(c - Vector2(s * 0.36, s * 0.40), Vector2(s * 0.72, s * 0.80)), Color(0.18, 0.035, 0.07, 0.92 * a), true)
				for k in 5:
					var x := c.x + (float(k) - 2.0) * s * 0.135
					draw_line(Vector2(x, c.y - s * 0.36), Vector2(x, c.y + s * 0.36), Color(col_a.r, col_a.g, col_a.b, 0.95 * a), s * 0.072)
					draw_circle(Vector2(x, c.y - s * 0.33), s * 0.045, Color(1.0, 0.83, 0.72, 0.95 * a))
				draw_arc(c, s * 0.19, 0, TAU, 18, col_a, s * 0.06)
				draw_circle(c, s * 0.085, Color(1.0, 0.90, 0.78, a))
		return
	if t == 32 or t == 34:
		# 蓝珊瑚机关 / 门
		var active2 := bool(info.get("active", false))
		var open2 := bool(info.get("walkable", false))
		if t == 32:
			draw_circle(c + Vector2(0, s * 0.03), s * 0.37, Color(0.025, 0.08, 0.15, 0.78 * a))
			if active2:
				draw_circle(c, s * 0.45, Color(col_b.r, col_b.g, col_b.b, 0.24 * a))
			draw_arc(c, s * 0.34, 0, TAU, 28, Color(col_b.r, col_b.g, col_b.b, (1.0 if active2 else 0.55) * a), s * 0.065)
			draw_arc(c, s * 0.23, 0, TAU, 24, Color(0.82, 0.94, 1.0, (0.95 if active2 else 0.45) * a), s * 0.045)
			# 四瓣水花纹
			for k in 4:
				var ang3 := float(k) * PI * 0.5 + PI * 0.25
				draw_line(c, c + Vector2(cos(ang3), sin(ang3)) * s * 0.25,
					Color(0.56, 0.83, 1.0, (1.0 if active2 else 0.62) * a), s * 0.07)
			draw_circle(c, s * 0.065, Color(0.9, 0.98, 1.0, a))
		else:
			if open2:
				draw_line(c + Vector2(-s * 0.38, s * 0.43), c + Vector2(-s * 0.38, -s * 0.40),
					Color(col_b.r, col_b.g, col_b.b, 0.46 * a), s * 0.075)
				draw_line(c + Vector2(s * 0.38, s * 0.43), c + Vector2(s * 0.38, -s * 0.40),
					Color(col_b.r, col_b.g, col_b.b, 0.46 * a), s * 0.075)
				draw_arc(c + Vector2(0, s * 0.36), s * 0.34, PI, TAU, 18, Color(0.64, 0.86, 1.0, 0.32 * a), s * 0.035)
			else:
				draw_rect(Rect2(c - Vector2(s * 0.36, s * 0.40), Vector2(s * 0.72, s * 0.80)), Color(0.025, 0.07, 0.16, 0.92 * a), true)
				for k in 5:
					var x2 := c.x + (float(k) - 2.0) * s * 0.135
					draw_line(Vector2(x2, c.y - s * 0.36), Vector2(x2, c.y + s * 0.36), Color(col_b.r, col_b.g, col_b.b, 0.95 * a), s * 0.072)
					draw_circle(Vector2(x2, c.y - s * 0.33), s * 0.045, Color(0.8, 0.93, 1.0, 0.95 * a))
				draw_arc(c, s * 0.19, 0, TAU, 18, col_b, s * 0.06)
				draw_circle(c, s * 0.085, Color(0.9, 0.98, 1.0, a))
		return
	if t == 35:
		# 潮汐机关：高亮当前潮位，上浮=涨潮、下沉=退潮
		var high := bool(info.get("active", false))
		var tc := Color(0.46, 0.78, 1.0) if high else Color(1.0, 0.72, 0.41)
		draw_circle(c, s * 0.43, Color(0.02, 0.05, 0.12, 0.82 * a))
		draw_arc(c, s * 0.39, 0, TAU, 30, Color(tc.r, tc.g, tc.b, 0.95 * a), s * 0.055)
		draw_arc(c, s * 0.25, PI * 0.08, PI * 0.92, 16, Color(tc.r, tc.g, tc.b, 0.82 * a), s * 0.05)
		draw_arc(c + Vector2(0, s * 0.07), s * 0.25, PI * 1.08, PI * 1.92, 16, Color(tc.r, tc.g, tc.b, 0.82 * a), s * 0.05)
		if high:
			for k in 3:
				draw_line(c + Vector2(0, s * 0.10 + k * s * 0.09), c + Vector2(s * 0.22 * (1.0 - k * 0.22), s * 0.10 + k * s * 0.09),
					Color(0.70, 0.90, 1.0, 0.8 * a), s * 0.035)
		else:
			var tri := PackedVector2Array([c + Vector2(-s * 0.16, -s * 0.09), c + Vector2(0, -s * 0.27),
				c + Vector2(s * 0.16, -s * 0.09)])
			draw_colored_polygon(tri, Color(tc.r, tc.g, tc.b, 0.9 * a))
		draw_circle(c + Vector2(s * 0.26, -s * 0.24), s * 0.055, Color(0.95, 0.98, 1.0, 0.9 * a))
		return
	if t == 36:
		# 退潮岩桥：可走=露出黑岩；不可走=被水淹没
		if bool(info.get("walkable", false)):
			for k in 3:
				var off := Vector2((float(k) - 1.0) * s * 0.28, (float(k % 2) - 0.5) * s * 0.12)
				var pts := _ellipse_points(c + off + Vector2(0, s * 0.05), s * 0.23, s * 0.14)
				draw_colored_polygon(pts, Color(0.17, 0.10, 0.24, 0.96 * a))
				pts.append(pts[0])
				draw_polyline(pts, Color(1.0, 0.66, 0.39, 0.66 * a), s * 0.04, true)
			draw_line(c + Vector2(-s * 0.34, -s * 0.23), c + Vector2(s * 0.34, -s * 0.23), Color(1.0, 0.76, 0.48, 0.5 * a), s * 0.035)
		else:
			draw_rect(Rect2(c - Vector2(s * 0.46, s * 0.46), Vector2(s * 0.92, s * 0.92)), Color(0.04, 0.14, 0.30, 0.58 * a), true)
			for k in 3:
				var y := c.y - s * 0.22 + k * s * 0.22
				var pts2 := PackedVector2Array()
				for j in 13:
					pts2.append(Vector2(c.x - s * 0.33 + j * s * 0.055, y + sin(j * 0.85 + k) * s * 0.045))
				draw_polyline(pts2, Color(0.48, 0.76, 1.0, 0.55 * a), s * 0.035, true)
		return
	if t == 37:
		# 涨潮水道：可走=流动的蓝色水道；不可走=干涸暗槽
		if bool(info.get("walkable", false)):
			draw_rect(Rect2(c - Vector2(s * 0.45, s * 0.44), Vector2(s * 0.90, s * 0.88)), Color(0.06, 0.26, 0.48, 0.48 * a), true)
			for k in 3:
				var y2 := c.y - s * 0.22 + k * s * 0.22
				var pts3 := PackedVector2Array()
				for j in 13:
					pts3.append(Vector2(c.x - s * 0.33 + j * s * 0.055, y2 + sin(j * 0.8 + k * 1.2) * s * 0.05))
				draw_polyline(pts3, Color(0.52, 0.86, 1.0, 0.78 * a), s * 0.045, true)
			var chev := PackedVector2Array([c + Vector2(-s * 0.25, -s * 0.07), c + Vector2(0, -s * 0.27),
				c + Vector2(s * 0.25, -s * 0.07), c + Vector2(0, -s * 0.15)])
			draw_colored_polygon(chev, Color(0.86, 0.96, 1.0, 0.68 * a))
		else:
			draw_rect(Rect2(c - Vector2(s * 0.45, s * 0.44), Vector2(s * 0.90, s * 0.88)), Color(0.025, 0.02, 0.05, 0.70 * a), true)
			var crack := PackedVector2Array([c + Vector2(-s * 0.34, -s * 0.18), c + Vector2(-s * 0.10, -s * 0.04),
				c + Vector2(-s * 0.18, s * 0.10), c + Vector2(s * 0.05, s * 0.24), c + Vector2(s * 0.22, s * 0.14),
				c + Vector2(s * 0.34, s * 0.28)])
			draw_polyline(crack, Color(1.0, 0.53, 0.35, 0.55 * a), s * 0.045, true)
		return
	if t >= 38 and t <= 40:
		# 骨碑：铁骨=钢蓝盾；狂潮=赤紫雷；复苏=青绿魂火。范围通过脚下光环示意。
		var bc := Color(0.52, 0.74, 1.0)
		var symbol := "iron"
		if t == 39:
			bc = Color(1.0, 0.44, 0.68)
			symbol = "fury"
		elif t == 40:
			bc = Color(0.42, 0.94, 0.74)
			symbol = "revive"
		draw_circle(c + Vector2(0, s * 0.31), s * 0.40, Color(bc.r, bc.g, bc.b, 0.10 * a))
		draw_arc(c + Vector2(0, s * 0.31), s * 0.40, 0, TAU, 26, Color(bc.r, bc.g, bc.b, 0.42 * a), s * 0.035)
		# 碑身：梯形塔碑 + 金边
		var ob := PackedVector2Array([c + Vector2(-s * 0.16, s * 0.34), c + Vector2(-s * 0.11, -s * 0.26),
			c + Vector2(0, -s * 0.40), c + Vector2(s * 0.11, -s * 0.26), c + Vector2(s * 0.16, s * 0.34)])
		draw_colored_polygon(ob, Color(0.08, 0.10, 0.16, 0.96 * a))
		ob.append(ob[0])
		draw_polyline(ob, Color(bc.r, bc.g, bc.b, 0.92 * a), s * 0.038, true)
		draw_rect(Rect2(c + Vector2(-s * 0.23, s * 0.30), Vector2(s * 0.46, s * 0.10)), Color(0.04, 0.05, 0.09, 0.95 * a), true)
		if symbol == "iron":
			var sh := PackedVector2Array([c + Vector2(-s * 0.10, -s * 0.20), c + Vector2(s * 0.10, -s * 0.20),
				c + Vector2(s * 0.11, s * 0.06), c + Vector2(0, s * 0.20), c + Vector2(-s * 0.11, s * 0.06)])
			draw_colored_polygon(sh, Color(bc.r, bc.g, bc.b, 0.92 * a))
			draw_line(c + Vector2(-s * 0.05, -s * 0.04), c + Vector2(s * 0.05, -s * 0.04), Color(0.08, 0.12, 0.20, a), s * 0.04)
		elif symbol == "fury":
			var bolt := PackedVector2Array([c + Vector2(s * 0.045, -s * 0.26), c + Vector2(-s * 0.13, s * 0.01),
				c + Vector2(-s * 0.025, s * 0.01), c + Vector2(-s * 0.08, s * 0.25), c + Vector2(s * 0.14, -s * 0.06),
				c + Vector2(s * 0.025, -s * 0.06)])
			draw_colored_polygon(bolt, Color(1.0, 0.84, 0.90, a))
		else:
			draw_line(c + Vector2(-s * 0.10, s * 0.02), c + Vector2(s * 0.10, s * 0.02), Color(0.84, 1.0, 0.92, a), s * 0.065)
			draw_line(c + Vector2(0, -s * 0.15), c + Vector2(0, s * 0.18), Color(0.84, 1.0, 0.92, a), s * 0.065)
			draw_circle(c + Vector2(0, -s * 0.28), s * 0.055, Color(0.80, 1.0, 0.93, a))


## BOSS 脚下的暗影：让它「站」在地面上，和漂浮的杂兵拉开层次。
func _draw_under_glow(rect: Rect2, a: float) -> void:
	var c := rect.get_center()
	var rx := rect.size.x * 0.36
	var ry := rect.size.y * 0.16
	var pts := PackedVector2Array()
	for i in 16:
		var t := TAU * float(i) / 16.0
		pts.append(c + Vector2(cos(t) * rx, sin(t) * ry + rect.size.y * 0.34))
	draw_colored_polygon(pts, Color(0.02, 0.06, 0.09, 0.55 * a))


## BOSS 头顶的王冠标记：纯几何，不依赖美术资源。
##
## 为什么还要这个：单靠「换贴图 + 放大」在缩略拼图里仍然不够醒目，
## 王冠是三段直线折出的尖顶，缩到 100px 也一眼能认出「这是关底」。
func _draw_boss_marker(rect: Rect2, a: float) -> void:
	var top := rect.position.y - rect.size.y * 0.06
	var w := rect.size.x * 0.34
	var cx := rect.get_center().x
	var h := rect.size.y * 0.16
	var gold := Color(0.98, 0.82, 0.35, a)
	var pts := PackedVector2Array([
		Vector2(cx - w * 0.5, top + h),
		Vector2(cx - w * 0.5, top),
		Vector2(cx - w * 0.17, top + h * 0.45),
		Vector2(cx, top - h * 0.15),
		Vector2(cx + w * 0.17, top + h * 0.45),
		Vector2(cx + w * 0.5, top),
		Vector2(cx + w * 0.5, top + h),
	])
	draw_colored_polygon(pts, gold)
	draw_polyline(pts + PackedVector2Array([pts[0]]), Color(0.35, 0.22, 0.05, a), 1.4)


func _draw_wall(rect: Rect2, info: Dictionary, a: float, tint_key: int = 0) -> void:
	var themed := SpriteLib.tex("chapter/ch%d_wall" % _chapter)
	var tex: Texture2D = themed if themed != null else SpriteLib.tex(String(info.get("sprite", "wall")))
	if tex != null:
		# 逐格给确定性的细微色差，避免"同一块礁石贴满整屏"的重复感
		var h := _cell_hash(tint_key * 7 + 31, tint_key * 13 + 57)
		# 墙体要明显比地面**暗**，否则整屏混成一片分不清哪里能走。
		var tint := (0.86 + 0.12 * h) if themed != null else (0.66 + 0.10 * h)
		draw_texture_rect(tex, rect, false, Color(tint, tint, tint * 1.02, a))
		return

	# 占位：深色砖块 + 上下两道缝
	var col := MtPalette.tile_color(1)
	col.a = a
	draw_rect(rect, col)
	draw_rect(rect, Color(0, 0, 0, 0.35 * a), false, 1.5)
	var mid_y := rect.position.y + rect.size.y * 0.5
	draw_line(Vector2(rect.position.x + 3, mid_y), Vector2(rect.end.x - 3, mid_y),
		Color(0, 0, 0, 0.22 * a), 1.0)


func _draw_object(rect: Rect2, info: Dictionary, t: int, a: float, tint: Color) -> void:
	var sprite := String(info.get("sprite", ""))
	# ★ BOSS 画成 1.45 格 + 脚下暗影 + 头顶王冠，压住旁边两格 —— 「比普通怪大一圈」
	#   是最直接的等级感。贴图用怪物自己的（82 只各有专属精灵），缺图才退回 boss.png。
	var is_boss := bool(info.get("is_boss", false))
	var tex := SpriteLib.tex(sprite) if not sprite.is_empty() else null
	if tex == null and is_boss:
		tex = SpriteLib.tex("boss")
	var modulate := Color(tint.r, tint.g, tint.b, tint.a * a)

	if tex != null:
		# 物件略内缩，读起来像「摆在地面上的东西」
		var inset := rect.grow(-3.0)
		if is_boss:
			# 放大到 1.45 格：向四周扩出去，视觉上压住相邻格。
			# 用 grow 而不是改 rect.size，是为了保持格中心不动（否则会偏心）。
			var grow_by := inset.size.x * 0.45 * 0.5
			inset = inset.grow(grow_by)
			# 脚下加一圈暗影，让它"站"在地面上而不是浮着
			_draw_under_glow(inset, a)
		draw_texture_rect(tex, inset, false, modulate)
		if is_boss:
			_draw_boss_marker(inset, a)
		return

	# ---------- 缺图占位 ----------
	var color := MtPalette.tile_color(t)
	color.a = a * tint.a
	var inset_rect := rect.grow(-5.0)

	match t:
		15:  # 怪物：菱形
			var c := inset_rect.get_center()
			var r := inset_rect.size * 0.5
			var pts := PackedVector2Array([
				c + Vector2(0, -r.y), c + Vector2(r.x, 0),
				c + Vector2(0, r.y), c + Vector2(-r.x, 0),
			])
			draw_colored_polygon(pts, color)
			draw_polyline(pts + PackedVector2Array([pts[0]]), Color(0, 0, 0, 0.45 * a), 1.5)
			_draw_glyph(inset_rect, MtPalette.tile_glyph(t), Color(1, 1, 1, a))
		7, 8, 9:  # 钥匙：上方圆环 + 竖杆
			var cx := inset_rect.get_center().x
			draw_circle(Vector2(cx, inset_rect.position.y + inset_rect.size.y * 0.28),
				inset_rect.size.x * 0.18, color)
			draw_circle(Vector2(cx, inset_rect.position.y + inset_rect.size.y * 0.28),
				inset_rect.size.x * 0.08, Color(0, 0, 0, 0.35 * a))
			draw_rect(Rect2(
				Vector2(cx - 2, inset_rect.position.y + inset_rect.size.y * 0.40),
				Vector2(4, inset_rect.size.y * 0.42)), color)
		14:  # 金币：圆
			draw_circle(inset_rect.get_center(), inset_rect.size.x * 0.30, color)
			draw_arc(inset_rect.get_center(), inset_rect.size.x * 0.30, 0, TAU,
				16, Color(0, 0, 0, 0.35 * a), 1.5)
		12, 13:  # 宝石
			draw_colored_polygon(PackedVector2Array([
				inset_rect.position + Vector2(inset_rect.size.x * 0.5, 0),
				inset_rect.position + Vector2(inset_rect.size.x, inset_rect.size.y * 0.45),
				inset_rect.position + Vector2(inset_rect.size.x * 0.5, inset_rect.size.y),
				inset_rect.position + Vector2(0, inset_rect.size.y * 0.45),
			]), color)
		10, 11:  # 药水：瓶身
			var body := Rect2(
				inset_rect.position + Vector2(inset_rect.size.x * 0.26, inset_rect.size.y * 0.28),
				Vector2(inset_rect.size.x * 0.48, inset_rect.size.y * 0.60))
			draw_rect(Rect2(
				inset_rect.position + Vector2(inset_rect.size.x * 0.40, inset_rect.size.y * 0.14),
				Vector2(inset_rect.size.x * 0.20, inset_rect.size.y * 0.16)), color)
			draw_rect(body, color)
			draw_rect(body, Color(1, 1, 1, 0.3 * a), false, 1.0)
		2, 3, 4, 5, 6, 16, 17, 18, 19, 20:
			# 楼梯/门/NPC/商店/剑盾/出口：圆角块 + 字形
			var cr := minf(6.0, inset_rect.size.x * 0.2)
			draw_rect(inset_rect, color)
			draw_rect(inset_rect, Color(0, 0, 0, 0.40 * a), false, 1.5)
			# 左上角亮度斜面，增加立体感
			draw_line(inset_rect.position + Vector2(cr, 1),
				inset_rect.position + Vector2(inset_rect.size.x + 1, 1),
				Color(1, 1, 1, 0.16 * a), 1.0)
			_draw_glyph(inset_rect, MtPalette.tile_glyph(t), Color(0, 0, 0, 0.85 * a))
		_:
			draw_rect(inset_rect, color)
			_draw_glyph(inset_rect, MtPalette.tile_glyph(t), Color(1, 1, 1, a))


func _draw_glyph(rect: Rect2, glyph: String, col: Color) -> void:
	if glyph.is_empty() or _font == null:
		return
	var fs := int(float(tile_size) * 0.42)
	var asc := _font.get_ascent(fs)
	var desc := _font.get_descent(fs)
	var baseline_y := rect.position.y + rect.size.y * 0.5 + (asc - desc) * 0.5
	draw_string(_font, Vector2(rect.position.x, baseline_y), glyph,
		HORIZONTAL_ALIGNMENT_CENTER, rect.size.x, fs, col)


func _draw_player(origin: Vector2) -> void:
	var rect := Rect2(origin + _player_px, Vector2(tile_size, tile_size))
	# 主角内容高 = 0.91 格（第五十七轮回退；v8 曾一度是 1.80 格）。
	# 实机 2400×1350 下内容约 98 屏幕像素，源 182px → 1.86 倍采样点，够锐。
	var cell_center := rect.get_center()

	var facing_y := _facing.y
	var facing_x := _facing.x

	# 契约 §9：player_down / player_up / player_side（side 靠 flip_h）
	var sprite_name := "player_down"
	var flip := false
	if facing_y < 0:
		sprite_name = "player_up"
	elif facing_x != 0:
		sprite_name = "player_side"
		flip = facing_x < 0

	# ---- 生命感：待机呼吸 + 走路挤压拉伸 + 尾巴摆动
	# 这些都在**绘制时**做，不改动逻辑坐标，所以不会影响任何判定。
	# 96px 精灵下浮动幅度必须按格子尺寸比例给，绝对值太小会看不出来。
	#
	# ⚠️ 待机浮动/呼吸只在**站着**的时候生效。
	# 跑步帧本身已经画了上下的身体起伏，再叠一层正弦浮动 + 呼吸缩放，
	# 两个频率不同的上下运动会互相打架，看起来就是在抖。
	# ⚠️ 待机浮动只有在**真正停稳之后**才允许出现，而且必须渐入。
	# 旧版在步尾（_move_timer < MOVE_DUR）就把浮动拉起来，可下一步又把
	# _move_timer 重置成 MOVE_DUR+0.06 —— 幅度从「73% 的 4.3px」瞬间掉回 0，
	# 每走一步就弹一下。走一格 0.22s，这个突变每秒要发生 4~5 次，
	# 就是用户说的「走路很重、不丝滑」。
	# 现在：移动期间严格为 0（跑动帧自带的起伏已经够了），
	# 停稳后再用 0.30s 慢慢淡入，起步时也自然淡出。
	var idle_k := 0.0
	if _move_timer <= 0.0:
		# _since_last_step 是「距上一步开始」的时间；减去补间全程才是「停稳了多久」。
		var settled := _since_last_step - (MOVE_DUR + 0.06)
		idle_k = clampf(settled / 0.30, 0.0, 1.0)
	var bob_amp := float(tile_size) * 0.045 * idle_k       # 96px → 约 4.3px
	var bob := sin(_bob_t * 2.2) * bob_amp
	# 呼吸：极小幅度缩放（±1.8%），让"站着"也有生命
	var breath := 1.0 + sin(_bob_t * 2.2) * 0.018 * idle_k
	var sq := _squash * breath                             # <1 压扁，>1 拉长
	# 画布尺寸 → 换算成「内容区域」的显示尺寸。
	# canvas_side 由 PLAYER_CANVAS_RATIO 反推，保证 content_h == tile * 0.91。
	# 宽度用 1/sqrt(sq) 反向补偿，保持**面积感**不变（标准卡通挤压拉伸）。
	var canvas_side := float(tile_size) * PLAYER_CANVAS_RATIO
	var px_per_tex := canvas_side / ANIM_CANVAS
	var content_src_h := ANIM_CONTENT_BOTTOM - ANIM_CONTENT_TOP
	# ⚠️ 宽度必须用**画布宽**（ANIM_CANVAS），不能用内容高。
	# 绘制源区域是「整幅宽 256 × 纵向 67..249」，dest 若也取 182 宽，
	# 等于把 256 宽的图压到 182 宽 —— 人物横向被压扁 29%，看着就不像了。
	# dest 的宽高比必须与 src 一致：256 : 182。
	var content_h := content_src_h * px_per_tex * sq
	var content_w := ANIM_CANVAS * px_per_tex / sqrt(maxf(0.5, sq))
	# 内容中心对齐格子中心。内容高 0.91 格时脚落在中心下方 0.455 格，
	# 与格子底边只差 0.045 格，视觉上等价；挤压拉伸时脚会跟着上下滑一点，
	# 但幅度很小（±4% 身高），不影响观感。
	var body_rect := Rect2(
		cell_center + Vector2(0, bob) - Vector2(content_w, content_h) * 0.5,
		Vector2(content_w, content_h))
	# 尾巴摆动：侧面时左右甩，其余轻微
	var tail_sway := sin(_tail_phase) * 1.6
	# 攻击甩尾时整个身体绕**脚底**旋转（不是平移）。
	# 支点取 body_rect 底边中点 = 脚踩的位置，转起来才像"拧腰"而不是"飘起来"。
	var pivot := Vector2(body_rect.get_center().x, body_rect.position.y + body_rect.size.y)

	# 优先用帧动画（dsh-pet 抽帧），没有帧则退回静态精灵
	var action := _anim_action_for(facing_y, facing_x)
	var tex := _anim_frame_tex(action)
	# ⚠️ 帧动画本身就是按方向分好的：
	#   walk_left 的帧全部朝左、walk_right 的帧全部朝右、idle 是正面。
	# 所以用帧动画时**绝对不能再 flip**，否则朝左的帧会被翻回朝右。
	# 只有回退到静态 player_side（画的是朝右的图）时才需要用 flip_h 表示朝左。
	var use_flip := flip if tex == null else false
	if tex == null:
		tex = SpriteLib.tex(sprite_name)
		use_flip = flip
	if tex != null:
		var twist := deg_to_rad(_body_twist)
		draw_set_transform(pivot + Vector2(tail_sway, 0), twist,
			Vector2(-1.0 if use_flip else 1.0, 1.0))
		# 只画内容区域（纵向 67..249），而不是整张 256 画布 ——
		# 画布上下各有大片透明，按整张画会把内容压偏。
		draw_texture_rect_region(tex,
			Rect2(-body_rect.size * 0.5 + (body_rect.get_center() - pivot), body_rect.size),
			Rect2(0.0, ANIM_CONTENT_TOP, ANIM_CANVAS, content_src_h))
		draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
		return

	# ---------- 缺图占位：圆滚滚的大肥鱼 ----------
	# 主体是个大圆（暖橙），腹部浅色，加眼睛和鳍 —— 就算没有美术资源，
	# 也要能一眼看出"这是条胖鱼"。
	var body := Rect2(
		cell_center + Vector2(0, bob) - Vector2(content_w, content_h) * 0.5,
		Vector2(content_w, content_h))
	var c := body.get_center()
	var radius := minf(body.size.x, body.size.y) * 0.46 * sq

	# 鱼身
	draw_circle(c, radius, Color(1.0, 0.66, 0.24))
	# 腹部浅色区（下半）
	draw_circle(c + Vector2(0, radius * 0.28), radius * 0.72,
		Color(1.0, 0.94, 0.83))
	# 背鳍（朝面向的反方向）
	var fd := Vector2(facing_x, facing_y)
	if fd == Vector2.ZERO:
		fd = Vector2(0, 1)
	var back := -fd
	var fin_base := c + back * radius * 0.85
	var fin_tip := c + back * radius * 1.35
	var side := Vector2(-fd.y, fd.x) * radius * 0.42
	draw_colored_polygon(PackedVector2Array([fin_base + side, fin_tip, fin_base - side]),
		Color(1.0, 0.54, 0.24))

	# 描边
	draw_arc(c, radius, 0, TAU, 28, Color(0.24, 0.12, 0.04, 0.85), 1.6)

	# 眼睛：朝下/朝侧时画在身体前方，朝上时看不到脸
	if facing_y >= 0:
		var eye_off := Vector2(radius * 0.34, -radius * 0.10)
		if facing_x != 0:
			eye_off = Vector2(facing_x * radius * 0.42, -radius * 0.12)
		var eye := c + eye_off + Vector2(0, radius * 0.10)
		draw_circle(eye, radius * 0.24, Color(1, 1, 1))
		draw_circle(eye + Vector2(0, radius * 0.02), radius * 0.13,
			Color(0.12, 0.07, 0.05))
		# 高光 —— "有神"的关键
		draw_circle(eye + Vector2(-radius * 0.06, -radius * 0.07), radius * 0.055,
			Color(1, 1, 1))
	else:
		# 朝上：只画背鳍示意
		pass


# ================================================================ 工具

# ---------------------------------------------------------------- 尾巴素材
# 攻击特效不再用程序化画的锥形鞭子（用户原话：「太抽象了，而且压根不是人物的尾巴」）。
# 现在用 dsh-pet「用鲸鱼尾巴拍打地面」动作里抠出来的**她自己那条鲸尾**，
# 见 tools/art/build_tail_sprites.py。12 帧覆盖「收起 → 甩出 → 拍地 → 回收」。
const TAIL_CANVAS := 256.0
const TAIL_ANCHOR := Vector2(96.0, 128.0)   ## 尾根在精灵画布上的位置
const TAIL_NATURAL_ANGLE := 62.0            ## 精灵里尾巴的自然朝向（度，+X 为 0）
const TAIL_REACH := 153.0                   ## 精灵内「尾根 → 尾尖」的像素距离
const TAIL_FRAME_COUNT := 12

var _tail_frames_cache: Array = []


## 画尾巴横扫：鲸鱼娘的鲸尾从身后甩出、扫过 dir 方向的扇形区域。
##
## 为什么不用刀剑弧光：
##   用户明确要求「攻击方式改成用尾巴攻击」。角色本来就是鲸鱼娘，
##   尾巴是她的身份特征，攻击时把尾巴甩出去比凭空变出一把剑合理得多。
## 画甩尾。
func _draw_swings(origin: Vector2) -> void:
	if _swings.is_empty():
		return
	var frames := _tail_frames()
	var cell_center := origin + _player_px + Vector2(tile_size, tile_size) * 0.5
	# 尾根在**腰后偏下**。素材里尾根在画布顶部，尾巴主体全挂在根点下方，
	# 所以根点必须压到腰线以下，否则整条尾巴会从她肩膀位置长出来、扫过脸。
	#
	# 位置按「脚上方 21% 身高」定，而不是写死格数：内容高 0.91 格、内容中心
	# 对齐格子中心时 = 中心下方 0.26 格。
	var hip := cell_center + Vector2(0.0, float(tile_size) * 0.26)
	var nat := deg_to_rad(TAIL_NATURAL_ANGLE)

	for sw in _swings:
		var k := clampf(float(sw["t"]) / maxf(0.001, float(sw["dur"])), 0.0, 1.0)
		var dir: Vector2 = sw["dir"]
		var base_ang := dir.angle()
		var slot := int(sw["slot"])
		var power := float(sw["power"])
		# 连续几次横扫左右交替，像来回抽打
		var side := 1.0 if slot % 2 == 0 else -1.0

		# ---------------------------------------------------------------
		# 甩尾分三段：蓄力 → 猛甩 → 余势。
		# 之前只有一段（从身后直接扫到面前，sqrt 缓动收尾），
		# 结果尾巴"出现—扫过—消失"全在 0.3 秒里，看不出是**甩**，
		# 更像是特效里闪过一条蓝色。分段之后：
		#   · 蓄力段把尾巴先往后上方拉起来（观众能看清"她要甩了"）
		#   · 猛甩段走完大半圆弧，且加速度最大
		#   · 余势段保持在前方微微回落，让"抽完还在晃"成立
		# ---------------------------------------------------------------
		# 尾巴的四个角度（Godot 里 0 = 右，+PI/2 = 下，-PI/2 = 上）。
		# 这是一记**过肩劈**：从侧上方抬起 → 掠过身前 → 甩到目标另一侧。
		# ⚠️ 整段弧线必须留在**攻击方向的同一侧**（base_ang ± 不到 PI/2），
		# 因为尾巴画在人物之前（根部要被身体挡住才像长在身上）：
		# 一旦把蓄力角摆到身体另一侧，那半段就被她的头发和裙子完全挡住，
		# 屏幕上只剩"抽"的一下 —— 用户看到的"看不到甩尾巴"就是这个。
		# 同时蓄力角也不能接近正上方，否则整条尾巴会盖住她的脑袋。
		var rest_ang := base_ang - side * 0.60    # 侧上方待机
		var wind_ang := base_ang - side * 1.12    # 抬到侧上方蓄力（不越过头顶）
		var hit_ang := base_ang + side * 0.30     # 劈过身前、甩到目标另一侧

		var ang := rest_ang
		var reach_k := 0.0
		var tail_k := 0.0           # 0..1，映射到 12 帧尾巴序列
		var alpha := 1.0
		if k < 0.22:
			var u := k / 0.22
			ang = lerpf(rest_ang, wind_ang, _ease_out_cubic(u))
			reach_k = 0.35 * _ease_out_cubic(u)
			tail_k = 0.10 * u
			# ⚠️ 不要在这里淡入。之前写成 clampf(k/0.05, 0, 1)，
			# 尾巴在头 5% 里是"凭空长出来"的，之后又被身体挡住一半，
			# 视觉上就成了"一道蓝色特效闪过"而不是"她的尾巴在甩"。
			# 尾巴本来就是她身体的一部分，从头到尾都该是实的。
			alpha = 1.0
		elif k < 0.64:
			var u := (k - 0.22) / 0.42
			# 甩击本身用 ease-out：出手一瞬间最快，然后减速 —— 这是"抽"的力感来源
			var e := 1.0 - pow(1.0 - u, 2.2)
			ang = lerpf(wind_ang, hit_ang, e)
			reach_k = lerpf(0.35, 1.0, e)
			tail_k = lerpf(0.10, 0.82, e)
			alpha = 1.0
		else:
			var u := (k - 0.64) / 0.36
			ang = lerpf(hit_ang, hit_ang - side * 0.13, _ease_out_cubic(u))
			reach_k = lerpf(1.0, 0.55, u)
			tail_k = lerpf(0.82, 1.0, u)
			# 只在最后 20% 淡出，表示这一抽的余势收掉了
			alpha = 1.0 - clampf((u - 0.80) / 0.20, 0.0, 1.0)

		# 尾巴精灵是按「尾巴下垂」画的（自然朝向 62°，即朝右下）。
		# 缩放用 TAIL_REACH 归一成「尾根到尾尖的屏幕上长度」。
		# ⚠️ 这个长度是**尾尖长度**，不是画布边长：精灵画布 256 里尾巴只占
		# 153px 长，所以铺满一格会得到一块 1.7 格宽的蓝色巨物。
		# 0.40→0.74 格是实测「像一条尾巴而不像一面帆」的区间。
		var tail_len := float(tile_size) * (0.62 + 0.52 * reach_k)
		var sc := tail_len / TAIL_REACH
		alpha *= clampf(power, 0.0, 1.0)

		var reach_len := tail_len
		var tip := hip + Vector2(cos(ang), sin(ang)) * reach_len

		if frames.is_empty():
			# 缺图回退：一条简单的锥形尾，保证游戏不崩、也还看得出在甩尾
			var seg := 8
			var spine := PackedVector2Array()
			var ctrl := (hip + tip) * 0.5 + Vector2(-sin(ang), cos(ang)) * reach_len * 0.36 * side
			for i in range(seg + 1):
				spine.append(_bezier2(hip, ctrl, tip, float(i) / float(seg)))
			for i in range(spine.size() - 1):
				var f := float(i) / float(seg)
				draw_line(spine[i], spine[i + 1],
					Color(0.02, 0.10, 0.18, 0.85 * alpha),
					lerpf(float(tile_size) * 0.17, float(tile_size) * 0.06, f) + 5.0)
			for i in range(spine.size() - 1):
				var f := float(i) / float(seg)
				var c := _tail_color(f, 1.0, 1.0)
				c.a = alpha
				draw_line(spine[i], spine[i + 1], c,
					lerpf(float(tile_size) * 0.17, float(tile_size) * 0.06, f))
			continue

		var fi := clampi(int(tail_k * float(frames.size())), 0, frames.size() - 1)
		var tex: Texture2D = frames[fi]
		var dest := Rect2(-TAIL_ANCHOR, Vector2(TAIL_CANVAS, TAIL_CANVAS))

		# ---- 1) 拖影：沿扫过方向放两份，越靠后越淡
		var ghost_a := (1.0 - k) * 0.30 * power
		if ghost_a > 0.02:
			for g in range(2, 0, -1):
				var lag := float(g) * 0.13
				var ga := lerpf(ang, wind_ang, lag)
				var ga_a := ghost_a * (1.0 - float(g) * 0.35)
				draw_set_transform(hip, ga - nat, Vector2(sc, sc) * 0.96)
				draw_texture_rect(tex, dest, false, Color(0.72, 0.92, 1.0, ga_a))
			draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)

		# ---- 2) 尾巴本体（真实素材：她自己的鲸尾）
		draw_set_transform(hip, ang - nat, Vector2(sc, sc))
		draw_texture_rect(tex, dest, false, Color(1.0, 1.0, 1.0, alpha))
		draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)

		# ---- 3) 命中瞬间的水花：k≈0.55~0.7 时在尾尖炸开
		if k > 0.50 and k < 0.86:
			var burst := 1.0 - absf(k - 0.63) / 0.18
			if burst > 0.0:
				burst = clampf(burst, 0.0, 1.0)
				for b in range(8):
					var ba := TAU * float(b) / 8.0 + float(slot) * 0.7
					var br := float(tile_size) * (0.12 + 0.24 * burst) * burst
					var bp := tip + Vector2(cos(ba), sin(ba)) * br
					draw_circle(bp, float(tile_size) * 0.028 * burst,
						Color(0.88, 0.98, 1.0, 0.80 * burst * power))


## ease-out 三次方（0→1，起步快、收尾慢）。
func _ease_out_cubic(t: float) -> float:
	var u := clampf(t, 0.0, 1.0)
	return 1.0 - pow(1.0 - u, 3.0)


## 懒加载尾巴序列帧（她自己那条鲸尾，见 tools/art/build_tail_sprites.py）。
func _tail_frames() -> Array:
	if not _tail_frames_cache.is_empty():
		return _tail_frames_cache
	for i in range(TAIL_FRAME_COUNT):
		var path := "res://assets/sprites/tail/tail_%02d.png" % i
		if ResourceLoader.exists(path):
			var t: Texture2D = ResourceLoader.load(path)
			if t != null:
				_tail_frames_cache.append(t)
	return _tail_frames_cache


## 尾巴配色：根部亮青 → 末端近白。
##
## 之前根部用深蓝 (0.16,0.31,0.55)，在深海蓝绿背景上**几乎看不见**
## （实测截图里尾巴像几道浅划痕）。深海场景本来整体偏青蓝，
## 特效必须比背景亮一大截才跳得出来 —— 所以整条尾巴都用高亮青白，
## 再靠一圈深色描边压出轮廓。
func _tail_color(f: float, fade: float, power: float) -> Color:
	var root := Color(0.42, 0.80, 0.98)
	var mid := Color(0.72, 0.94, 1.00)
	var tip := Color(0.97, 1.00, 1.00)
	var c: Color
	if f < 0.5:
		c = root.lerp(mid, f / 0.5)
	else:
		c = mid.lerp(tip, (f - 0.5) / 0.5)
	c.a = clampf(0.98 * fade * power, 0.0, 1.0)
	return c


## 二次贝塞尔取点。
func _bezier2(p0: Vector2, p1: Vector2, p2: Vector2, t: float) -> Vector2:
	var u := 1.0 - t
	return u * u * p0 + 2.0 * u * t * p1 + t * t * p2


func _cell_to_px(cell: Vector2i) -> Vector2:
	return Vector2(cell) * float(tile_size)


## 走一格的途经点列表（第六十四轮，用户 m07491：走路会斜着跨格）。
##
## 问题的形状：`main.gd` 的 `_play_move()` 只等 `STEP_ANIM_WAIT = 0.02s` 就放开
## `_busy`，而一格位移补间要 `MOVE_DUR = 0.22s`。所以「向右」还没走完，
## 「向上」就到了 —— 如果补间直接连 `from_px`（半路坐标）到 `to_px`（新格中心），
## 屏幕上就是一条**对角线**：人物从半格处斜着飞进斜对面那格，拐角格根本没经过。
##
## 正确做法是把这一趟拆成两段：
##   1. 从当前实际位置走到**旧格中心**（把没走完的那半格补完）；
##   2. 再从旧格中心沿新方向走到**新格中心**。
## 两点直连（同一直线上）时第 1 段长度为 0，会被下面折掉 —— 直线走一格
## 仍然是原来那一段补间，行为与本轮改动之前完全一致（`verify_move_smooth`
## 那套「恒定速度、无单帧瞬移」的判据因此不受影响）。
##
## 为什么要显式传 `prev_cell` / `cell` 而不是从成员推：`set_player_cell()` 在
## 调用这个函数之前已经把 `_player_cell` 覆盖成新格了，旧格只能靠局部变量带进来。
func _move_waypoints(from_px: Vector2, prev_cell: Vector2i, cell: Vector2i,
		to_px: Vector2) -> Array:
	var prev_px := _cell_to_px(prev_cell)
	var seg := cell - prev_cell
	# 只在「真的换格」且**方向变了**（正交拐弯）时才插拐点。
	# 同一直线上的连续两步（连按同一方向）不需要拐点：此时
	# `from_px → prev_px → to_px` 三点共线，插进来只会把一段补间拆成两段，
	# 段边界处多一次 tween_method 调用，对判据无益。
	var turning: bool = (absi(seg.x) + absi(seg.y)) == 1
	if turning:
		var to_dir := to_px - prev_px
		var from_dir := prev_px - from_px
		# 还没走到旧格中心（半路被打断）+ 方向不同 ⇒ 这就是拐弯。
		if from_dir.length() > 1.0 and absf(from_dir.normalized().dot(to_dir.normalized())) < 0.99:
			return [from_px, prev_px, to_px]
	return [from_px, to_px]



func _tile_at(cell: Vector2i) -> Dictionary:
	if cell.y < 0 or cell.y >= _tiles.size():
		return _empty_tile()
	var row: Array = _tiles[cell.y]
	if cell.x < 0 or cell.x >= row.size():
		return _empty_tile()
	var d: Variant = row[cell.x]
	if typeof(d) != TYPE_DICTIONARY:
		return _empty_tile()
	return d


func _empty_tile() -> Dictionary:
	return {"type": 0, "walkable": true, "sprite": "floor", "monster_id": -1, "name": ""}


func _in_bounds(cell: Vector2i) -> bool:
	return cell.x >= 0 and cell.y >= 0 and cell.x < map_w and cell.y < map_h


func _apply_player_px(v: Vector2) -> void:
	_player_px = v
	queue_redraw()


func _kill_move_tween() -> void:
	if _move_tween != null and _move_tween.is_valid():
		_move_tween.kill()
	_move_tween = null


## 把绘制坐标从**当前实际位置**平滑收拢到当前格中心。
##
## ⚠️ 这条函数是「人物像飞过来一样」的最终修法，别改回硬赋值。
##
## 历史：`turn_facing()` / `play_bump()` / `play_attack()` / `hit_recoil()`
## 原来都是 `_player_px = _cell_to_px(_player_cell)` —— 直接把绘制坐标写死到格心。
## 走路补间平时没事，但 `main.gd` 的 `_play_move()` 只等 `STEP_ANIM_WAIT = 0.02s`
## 就放开 `_busy`，而一格位移补间 `MOVE_DUR = 0.22s` 还要再跑 0.20 秒。
## 在这 0.20 秒窗口里，只要来一次硬吸附（怪物回合每 0.85 秒就有一次 `turn_facing`），
## 角色就会被**一帧拽到格心**。tools/verify_move_smooth.gd 实测：
##   · 补间走到 25% 时硬吸附 → 单帧跳变 **71.9px（75% 格）**
##   · 走到 82% 时硬吸附 → 单帧跳变 17.7px（18.5% 格）
## 用户看到的"飞过来"就是这个。
##
## 现在改成一段极短的收敛补间：位置永远连续，视觉上是"顺手把脚并拢"，
## 既保证了撞墙/转身时人物仍然踩在格心，又不会有一帧拖影。
func _settle_to_cell(base_dur: float = 0.10) -> void:
	_kill_move_tween()
	var to_px := _cell_to_px(_player_cell)
	var dist := (_player_px - to_px).length()
	if dist < 0.5:
		_player_px = to_px
		queue_redraw()
		return
	# ⚠️ 收敛速度必须**等于走路速度**，不能按固定时长。
	# 一格 96px / MOVE_DUR 0.22 = 436px/s 是玩家已经习惯的速度。
	# 曾经写成"固定 0.08 秒按比例"，补间走到 25% 被打断时要补 72px，
	# 0.096 秒跑完 = 750px/s，视觉上就是猛地窜一下（探针实测单帧仍有 24px）。
	var walk_speed := float(maxi(1, tile_size)) / maxf(0.01, MOVE_DUR)
	# ⚠️ 上限**不能卡在 MOVE_DUR**。
	#
	# 曾经写的是 `clampf(dist / walk_speed, base_dur * 0.5, MOVE_DUR)`，
	# 等于说"不管落后多少格，都必须在 0.22 秒内补完"。
	# 平时 dist 小于半格看不出问题；但连点几下之后 `_player_px` 可能落后
	# `_player_cell` **3 格以上**（`_play_move` 只等 0.02 秒就放开 `_busy`，
	# 逻辑可以一路跑），这时再被 `turn_facing()`/`play_bump()` 打断，
	# 就要在 0.22 秒里跑完 3.4 格 = **1455px/s，是正常走路 436px/s 的 3.3 倍**
	# —— 这正是用户反复说的「像飞过来一样」。
	# 现在上限放到 4 格，收敛速度恒等于走路速度，只是补得久一点。
	var span := clampf(dist / maxf(1.0, walk_speed), base_dur * 0.5, MOVE_DUR * 4.0)
	_move_timer = maxf(_move_timer, span)
	_move_tween = create_tween()
	# ⚠️ 和走路补间一样用**线性**，不要 SINE/EASE_OUT。
	#
	# 上面已经把「收敛速度恒等于走路速度」写死了，但 EASE_OUT 的**瞬时**速度
	# 并不等于平均速度：正弦缓动起步时是平均速度的 π/2 ≈ 1.57 倍，然后一路降到 0。
	# 于是 27px 的收敛段第一帧就能推 1.57 倍，遇到引擎卡顿（实测一次 53.9ms 的
	# delta 在下一帧被补掉）单帧位移会被放大到 25~30px = 26~31% 格，
	# `verify_move_smooth` 直接判「一帧瞬移」。
	# 线性 + 与走路同速 ⇒ 任何一个正常帧的位移都恒等于 walk_speed * dt，
	# 卡顿帧最多也只是「匀速走了更久」，不会出现速度尖峰。
	_move_tween.tween_method(_apply_player_px, _player_px, to_px, span) \
		.set_trans(Tween.TRANS_LINEAR)


## 结束挤压补间。
##
## 这个函数的存在是个教训：位置补间一直有 `_kill_move_tween()` 保护，
## 但挤压补间当初是 `var t2 := create_tween()` 的**局部变量**，
## 没人能再引用它、也就杀不掉。连续走格时多个 t2 同时跑，
## 全都往 `_squash` 上写值，人物大小就会来回乱跳。
func _kill_squash_tween() -> void:
	if _squash_tween != null and _squash_tween.is_valid():
		_squash_tween.kill()
	_squash_tween = null


func _shake_offset() -> Vector2:
	if _shake_t <= 0.0 or _shake_dur <= 0.0:
		return Vector2.ZERO
	var k := _shake_t / _shake_dur
	var amp := _shake_amp * k * k
	var step := float(Engine.get_process_frames())
	return Vector2(
		sin(step * 2.7) * amp,
		cos(step * 3.9) * amp * 0.7
	)

# ================================================================ 帧动画

## 帧动画配置：动作名 -> (帧数, 每秒帧数)
## 帧数必须和 assets/sprites/anim/ 下实际生成的帧数一致。
##
## 素材来源：
##   idle       = assets/sprites/anim/idle_000..055（原待机呼吸，不变）
##   walk_*     = assets/sprites/anim_v4/ 下 Qoder 用旧帧角色重画的四向步态
##                （down/up/left/right 各 8 帧；两只脚交替落地，裙摆/头发跟随）。
## 走路不用墙钟 fps，而是由位移相位 `_walk_phase` 推进，所以这里的 fps 只对
## idle 生效；帧数 8 必须与 WALK_CYCLE_FRAMES 和实际文件数一致。
const ANIM_SPEC := {
	# 待机：29 帧原片正放 + 倒放 = 56 帧严格闭合（接缝差 1.69 / 相邻均值 2.60）
	"idle": [56, 12.0],
	# Qoder v4 四向步态：每向 8 帧，一个循环两只脚各迈一步。
	"walk_right": [8, 12.0],
	"walk_left": [8, 12.0],
	"walk_up": [8, 12.0],
	"walk_down": [8, 12.0],
}


## 懒加载某个动作的帧纹理。
func _anim_tex(action: String) -> Array:
	if _anim_frames.has(action):
		return _anim_frames[action]

	var spec: Array = ANIM_SPEC.get(action, [0, 1.0])
	var count := int(spec[0])
	var out: Array = []
	# 走路只认 Qoder v4 重画稿；旧 anim/walk_* 不再混用（长度、帧数都不同）。
	var base_dir := "res://assets/sprites/anim_v4/" if action.begins_with("walk_") else "res://assets/sprites/anim/"
	for i in range(count):
		var path := "%s%s_%03d.png" % [base_dir, action, i]
		if ResourceLoader.exists(path):
			var t: Texture2D = ResourceLoader.load(path)
			if t != null:
				out.append(t)
	_anim_frames[action] = out
	return out


## 当前应该播哪个动作。
##
## v3 的 bug：只看朝向不看是否移动，导致站着不动也在循环"走路"。
## 现在的判据是"是否在移动"（_move_timer > 0），朝向只决定往左还是往右。
func _anim_action_for(facing_y: int, facing_x: int) -> String:
	if _move_timer <= 0.0:
		return "idle"
	# 上下优先：素材里正面走路的循环可以同时当"朝上/朝下"用。
	# 旧版只判断左右，facing_y != 0 时 facing_x == 0，
	# 于是上下移动会落到 walk_right —— 人物朝右，明显不对。
	if facing_y < 0:
		return "walk_up"
	if facing_y > 0:
		return "walk_down"
	if facing_x < 0:
		return "walk_left"
	return "walk_right"


## 取当前帧纹理。
##
## 待机用墙钟（`_anim_t`，呼吸循环本来就跟时间走）；
## **走路用位移相位**（`_walk_phase`）—— 见 `_process()` 里的说明，
## 这是"脚不打滑"的关键。
##
## ⚠️ 侧向跑动素材的 30 帧里其实有 **2.5 个循环**（自相关 p=12 最强），
## 所以「帧数组长度」≠「一个循环的长度」。两者必须分开处理，
## 否则腿会以 2.5 倍速飞转 —— 这就是旧版「走路不像走、像抖」的根因。
func _cycle_frames_for(action: String, total: int) -> int:
	var c: int = int(WALK_CYCLE_FRAMES.get(action, total))
	if c <= 1 or c > total:
		return total
	return c


## 该动作「一个循环」横跨几格（决定相位推进速度）。
func _cycle_grids_for(action: String) -> float:
	var g: float = float(WALK_CYCLE_GRIDS_FOR.get(action, WALK_CYCLE_GRIDS))
	return maxf(0.25, g)


func _anim_frame_tex(action: String) -> Texture2D:
	var frames := _anim_tex(action)
	if frames.is_empty():
		return null
	var idx := 0
	if action == "idle":
		var spec: Array = ANIM_SPEC.get(action, [frames.size(), 1.0])
		idx = int(_anim_t * float(spec[1])) % frames.size()
	else:
		# 走路：相位 → 该动作**真实循环内的**帧号。
		# 关键是不要用 frames.size() 当循环长度 —— 侧向 30 帧里其实塞了 2.5 个循环，
		# 按 30 算等于腿转 2.5 圈，就是"腿在飞"。循环长度见 WALK_CYCLE_FRAMES。
		var cyc := _cycle_frames_for(action, frames.size())
		var sub := int(_walk_phase * float(cyc)) % cyc
		idx = sub % frames.size()
	return frames[idx]
