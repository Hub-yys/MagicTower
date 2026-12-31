extends Node2D

## main.gd —— MagicTower 表现层主控。
##
## 职责（契约 §0 表现层边界）：
##   · 输入采集与分发（方向键/WASD 移动，回车/空格交互，Esc 关面板）
##   · 把动作交给 C++（GameApi），再按 ActionResult.type 编排演出
##   · 刷新 HUD / 日志 / 商店 / 对话 / 结束界面
##
## 铁律：**本文件不含任何游戏规则计算**。
## 所有判定（能不能走、打不打得过、钥匙够不够、升不升级、是否通关）
## 一律由 C++ 给出结果，表现层只根据返回的 type 与现成数值演出。
##
## 若 C++ 层未就绪，切到 ErrorScreen，并在「重试」时热重载游戏，不崩溃。

const GameApi = preload("res://scripts/core/game_api.gd")
const SpriteLib = preload("res://scripts/core/sprite_lib.gd")
const MtPalette = preload("res://scripts/core/mt_palette.gd")
const InputSetup = preload("res://scripts/core/input_setup.gd")
const UiKit = preload("res://scripts/ui/ui_kit.gd")
const AttackCursor = preload("res://scripts/ui/attack_cursor.gd")
const AudioManager = preload("res://scripts/core/audio_manager.gd")
const WindowGeometry = preload("res://scripts/core/window_geometry.gd")
const I18n = preload("res://scripts/core/i18n.gd")
const Arena2DScript = preload("res://scripts/combat/arena_2d.gd")

# ---------------------------------------------------------------- 布局比例（契约 §1）
#
# ⚠️ 这里**只放比例，不放像素**。所有尺寸都乘视口尺寸算出来，
#    换任何分辨率（甚至窗口拉伸）都按同一套比例铺开，不会写死。
#
# 比例取自用户给的参考图（2225×1212 截图，去掉 31px 系统标题栏后为 2225×1181）。
# 红笔标出的三个区域实测（注意：红线是手绘近似值，真实面板边界以亮度剖面为准）：
#     左栏           x   54..293  → 宽 10.74%（上「人物信息」/ 下「怪物信息」）
#     中栏           x  293..1941 → 宽 74.07%（地图）
#     右栏           x 1941..2185 → 宽 10.97%（消息日志）
#     左右外边距     左 2.43% / 右 1.80%
#     左栏上下分界   y 580 → 内容区 46.49%
#
# ⚠️ 第二十一轮重构（用户反馈「左右空着的是做什么…还有空出来的用来扩大地图」）：
#   1. 删掉顶部状态条 —— 它显示的生命/攻击/防御/金币/钥匙/等级与左栏
#      「人物信息」完全重复，白占 5.9% 的高度。
#   2. 三栏区上移贴住顶栏、下沿几乎铺到视口底，多出来的高度全部给棋盘。
#   3. 左右栏宽度**不再**钉死参考图的 10.74% / 10.97%：16:9 视口里 11×11
#      正方形棋盘受高度限制、宽度只有视口一半，按参考图钉死会在棋盘两侧
#      各留一条 15% 宽的空洞。改成「棋盘吃满高度 → 中栏宽 = 棋盘宽 →
#      剩余横向空间按 10.74 : 10.97 全部分给左右栏」，见 _setup_layout()。
const R_TOP_BAR_H := 0.0703    ## 顶栏高度（占视口高）
## 左右外边距（含在左右栏宽度之外，参考图实测左 2.43% / 右 1.80%）。
const R_MARGIN_L := 0.0190     ## 左外边距（占视口宽）
const R_MARGIN_R := 0.0190     ## 右外边距（占视口宽）
## 三栏区域上沿 = 顶栏下沿（状态条已删除，见上面第 1 条）。
const R_COL_TOP := 0.0703      ## 三栏区域上边界（占视口高）
## 三栏区域高度：从顶栏下沿一直铺到视口底部只留 2.5% 余量。
const R_COL_H := 0.9047        ## 三栏区域高度（占视口高）
## 左右栏宽度比例（只用来决定「剩余空间怎么分」，不是绝对宽度）。
const R_COL_L := 0.1074        ## 左栏权重（参考图实测 10.74%）
const R_COL_R := 0.1097        ## 右栏权重（参考图实测 10.97%）
const R_GAP := 0.006           ## 栏间距（占视口宽）
## 左栏内「人物信息」占三栏区的高度比例。
## 参考图左栏分界线实测 y=580（内容区 46.49%），换算到新的三栏区内：
## (0.4649 - 0.0703) / 0.9047 = 0.4364。
const R_HERO_SPLIT := 0.4364
const R_MAP_PAD := 0.0067      ## 地图面板相对棋盘的外扩（占视口宽，≈16px @2400）
## 棋盘上下的留白（占视口高，各一份）—— 棋盘是正方形且受高度限制，
## 没有这份留白它会顶到顶栏底边、底边贴死视口。
const R_MAP_PAD_Y := 0.016

# ---- 由上面比例算出来的实际尺寸（每帧重算，外部只读）
var BOARD_ORIGIN := Vector2.ZERO
var BOARD_PX := 0.0
var LEFT_X := 0.0
var RIGHT_X := 0.0
var COL_TOP := 0.0
var COL_H := 0.0
var HERO_H := 0.0
var MON_H := 0.0

var LOG_X := 0.0
var LOG_Y := 0.0
var LOG_W := 0.0
var LOG_H := 0.0

# ---------------------------------------------------------------- 动作节奏
## 连续按键的最小间隔。现在**唯一作用**是防止同一帧里被重复触发
## （比如 InputEvent 和 _process 轮询同时命中），所以可以取得很小。
## 旧值 0.085 会让一次正常的轻点在 85ms 内被吞掉。
const STEP_COOLDOWN := 0.025
## 走一步之后 `_play_move` 还要等多久才把 `_busy` 放开。
## ⚠️ 这个值**必须远小于** board_view.gd 的 MOVE_DUR（0.22）！
## 实测过：写成 0.17 时每步都要等位移补间彻底走完、速度归零，再等下一次
## REPEAT_DELAY —— 于是每格之间必然出现 100ms 以上的静止帧，观感就是「跳一格、停、再跳一格」。
## 现在只留一个极短的让位（0.02），位移补间由 board_view 自己跑完；
## 连走节奏完全交给 REPEAT_DELAY 控制，下一步在上一步收尾前就接力，速度连续。
const STEP_ANIM_WAIT := 0.02
## 输入缓冲：按键被 `_busy` / `_input_lock` 挡下时先记着，等能走了立刻补上。
## 不这么做的话，连续轻点会被直接丢弃 —— 实测连点 5 次只走 4 格，
## 玩家感受到的就是「迟钝、有时候按了没反应」。
const STEP_BUFFER_TTL := 0.22      # 缓冲最多存这么久
const STEP_BUFFER_MAX := 4         # 同方向最多攒几步
## 屏幕上的人物最多允许落后逻辑格号多少格，超过就不再放行新的走步。
##
## 这是「像飞过来一样」的**根因补丁**。
## `_play_move()` 只等 `STEP_ANIM_WAIT`（0.02 秒）就放开 `_busy`，而位移补间要
## `MOVE_DUR`（0.22 秒）—— 这个不对称是刻意的（等满会一格一顿），但它允许
## 逻辑格号**无限领先**：0.06 秒间隔连点 5 次，逻辑立刻走完 5 格，屏幕只走了
## 1.5 格，落后 3.4 格；松手之后人物还要自己滑 3.2 格才停，玩家看到的就是
## 「按一下，人自己飘过去」。
## tools/verify_move_lag.gd 实测（改前）：连点 5 次 lag_max=3.42 格、滑行 3.20 格。
## 现在超过 `LAG_MAX_CELLS` 就把按键压回缓冲，等屏幕追上再放行 ——
## 既不牺牲连走的顺滑（每格仍是 0.22 秒匀速），也不让落后量滚雪球。
const LAG_MAX_CELLS := 0.55
## 撞墙后要等多久才允许再尝试。
## play_bump() 全程 0.055 + 0.11 = 0.165 秒（纯挤压，**没有任何位移**）。
## 等 0.19 秒保证挤压演完再放下一次输入，避免连按方向键时挤压被反复打断。
const BLOCKED_ANIM_WAIT := 0.19
const SFX_GAP := 0.02

# ---------------------------------------------------------------- 节点引用
@onready var _board: Node2D = $Board
@onready var _fx: Control = $FxLayer
@onready var _water: Node2D = get_node_or_null("WaterOverlay")
@onready var _map_frame: Control = get_node_or_null("MapFrame")
# TopHud 已被左栏的 HeroPanel 取代；若场景里没有这个节点也不该崩
@onready var _hero: Control = $HeroPanel
@onready var _monster: Control = $MonsterPanel
## 消息日志：**面板已按用户要求删除**（第五十五轮 / task-13，原话「可以把消息日志删掉」）。
##
## 但 `_log` 这个名字还得留着 —— 文件里有 4 处 `_log.replace_all(...)` /
## `_log.append_lines(...)`，且 `scripts/_dev/_e2e.gd` 还在调 `_main._log.replace_all()`。
## 所以这里挂一个**接口一致的桥接对象**（LogBridge），实现改成往棋盘下沿打一行
## 一次性飘字：玩家仍然能看到「刚才发生了什么」这句 C++ 权威描述，而屏幕右侧
## 不再被一栏日志常年占着。
##
## 为什么不直接把调用全删掉：C++ 的 `log` 是事件回执的唯一来源
## （「门开了」「拾起了红药水」「来到了第 3 层」）。全删等于操作没有文字反馈，
## 而重建一份「表现层自己拼的回执」就是让表现层猜规则 —— 违反层边界铁律。
var _log: Object = null
@onready var _shop: Control = $Overlays/ShopPanel
@onready var _dialogue: Control = $Overlays/DialoguePanel
## 书页面板（BOOK_SPEC §7）。场景里没有这个节点时按空引用处理，不影响开局。
## 书页（6×5 格盘 + 道具区）。**第五十六轮起常驻右栏**，不再是 `Overlays` 里的弹窗，
## 所以路径从 `Overlays/BookPanel` 变成 `BookPanel`（挂在 Main 下，与 Hero/Monster 同级）。
@onready var _book: Control = get_node_or_null("BookPanel")
@onready var _end_screen: Control = $Overlays/EndScreen
@onready var _error_screen: Control = $Overlays/ErrorScreen
## 游戏菜单（第六十五轮，用户 m08021 需求 2）：标题画面 / Esc 暂停 / 载入 / 图鉴 / 设置。
## 场景里没有这个节点时按空引用处理 —— 但不能静默：菜单是我们这轮加的**主入口**，
## 缺了它玩家连「开始游戏」都点不到，`_boot()` 里会明确报错而不是假装正常。
@onready var _menu: Control = get_node_or_null("Overlays/MenuPanel")
@onready var _topbar: Control = $TopBar
## 右键落点标记（场景里挂在 Board 之后、FxLayer 之前）。英雄联盟式：贴地箭头 + 光环，无文字。
@onready var _marker: Node2D = get_node_or_null("ClickMarker")

# ---------------------------------------------------------------- 2.0 即时动作战场
var _realtime_mode: bool = true
var _arena_host: SubViewportContainer = null
var _arena_vp: SubViewport = null
var _arena: Node2D = null
var _arena_lmb_down: bool = false
var _book_collapsed: bool = false
var _book_toggle_btn: Button = null

# ---------------------------------------------------------------- 运行状态
var _api: Object = null
var _busy := false                 ## 演出进行中，屏蔽输入
var _input_lock := 0.0             ## 冷却计时
var _last_stats: Dictionary = {}
var _last_level := 1
var _running := false
## 是否停在标题画面（还没有进行中的游戏）。
##
## ★ 为什么需要这个标志而不是「问菜单 open 了没」：暂停菜单也是 open 的，
##   但暂停时玩家必须看得见战场。两者要分开，否则标题画面那套「藏游戏世界」
##   会被误用到暂停画面上 —— 按 Esc 就变成整块黑屏。
var _title_screen := false
## 左键「交叉双剑」光标的状态机 + 程序化贴图（headless 下自动退化为纯状态）。
var _cursor: Object = null
## 音频总线（BGM + 音效）。见 scripts/core/audio_manager.gd。
##
## ⚠️ 用 `_audio != null` 而不是 `get_node_or_null` 到处判 —— 音频是**可选**的：
##    资源缺失时 `_audio` 仍存在但 `play_*` 全部空转，游戏照常能玩。
##    「加音乐」不应该变成「没音乐就不能玩」。
var _audio: Node = null
## 上一次播脚步声的游戏时间 —— 用来给连走加最小间隔，避免一帧内叠两个脚步声。
var _last_step_t := -1.0
## 玩家按 M 静音了没有。**这个状态存在 main 而不是 audio_manager**：
## audio_manager 的 `_enabled` 是「这一次调用要不要出声」的执行开关，
## 而「玩家想不想听」是游戏层的事 —— 两件事混在一个变量里，
## 以后想加「设置面板里的音乐/音效分离开关」就得推倒重来。
var _muted := false
## 战斗倍速（1× / 2× / 3×）。只加快实时战斗的模拟推进，不改书页规则、
## 不改属性，也不能在战斗中手动操作；顶栏按钮或 T 键循环切换。
const COMBAT_SPEEDS: Array[float] = [1.0, 2.0, 3.0]
var _combat_speed_index := 0
## BGM 的场景态：普通战斗 / Boss 战只在实际交战期间占主题，结束立刻回本章探索曲。
var _combat_music_active := false
var _combat_is_boss := false
## 每帧鼠标悬停格（-1 表示不在棋盘上）。
var _hover_cell := Vector2i(-1, -1)


## 书页是否开着。**第五十六轮起恒为 false** ——
##
## `_any_panel_open()` 用它决定「方向键要不要拦下来」。书页面板以前是模态弹窗，
## 开着时当然不该让玩家走格子；现在它是常驻右栏的一块，永远显示在屏幕上，
## 如果这里还返回 true，键盘移动会被永久锁死（走一步都不行）。
## 保留这个函数是因为 `_unhandled_input` 等十几处都在调它，语义改成恒 false 即可。
func _book_open() -> bool:
	return false


## 消息日志的**替身**（第五十五轮 / task-13）。
##
## 用户原话：「可以把消息日志删掉」。右侧那一栏 `LogPanel` 已从场景树移除，
## 但 `main.gd` 里有 4 个调用点（`replace_all` / `append_lines` /
## `append_line`）拿的是 C++ `log` 里的权威回执。这些回执不能一起删掉 ——
## 「门开了」「拾起了红药水」「来到了第 3 层」是玩家唯一能读到的操作反馈，
## 而由表现层自己拼一套回执等于猜规则（层边界铁律不允许）。
##
## 所以这里保留**同名同签名**的三个方法，实现改成把最新一行打到棋盘下沿：
##   · `append_lines` 只取最后一行 —— 一次动作最多回一行，全打会糊成一片；
##   · `replace_all` 是「重开 / 换层」时的一次性同步，不打字（否则一进游戏
##     就飘出一条开场白，每次换层再来一条，噪音大于信息）；
##   · `append_line` 给 M 键静音这种单条系统提示用。
##
## 位置算在 `_log_anchor()`：棋盘下沿 + 一点余量。不写死像素 —— 布局是
## 按视口比例算的（`_setup_layout()`），写死就会在别的分辨率下飘到别处。
class LogBridge extends RefCounted:
	var _host: Object = null

	func _init(host: Object) -> void:
		_host = host

	## 「重开 / 换层」时的整批同步：不打字。
	func replace_all(_lines: Array) -> void:
		pass

	func append_lines(lines: Array, color: Color = Color(0.87, 0.95, 0.97)) -> void:
		if lines.is_empty():
			return
		append_line(String(lines.back()), color)

	func append_line(text: String, color: Color = Color(0.87, 0.95, 0.97)) -> void:
		if _host == null or not is_instance_valid(_host):
			return
		var t := text.strip_edges()
		if t.is_empty():
			return
		var anchor: Vector2 = _host._log_anchor()
		_host._fx.notice(t, anchor, color, 17)


## 是否有任何面板（商店 / 对话 / 菜单）开着。棋盘输入要被它们整体拦下。
##
## ★ 第六十五轮：菜单加进来。它必须是**第一个**判的 ——
##   标题画面上游戏还没开始，这时候方向键绝不该驱动棋盘。
##   暂停语义（用户 m08126 选择「暂停输入与怪物回合」）就落在这里：
##   `_poll_monster_turn()` 的早退条件里也有 `_any_panel_open()`，
##   所以菜单一开怪物就不再行动 —— 玩家看菜单时不会被打死。
func _any_panel_open() -> bool:
	return _menu_open() or _shop.is_open() or _dialogue.is_open()


## 鼠标点在「合成/升阶浮层」矩形内吗？（第一百七十八改）
##
## 浮层挪到屏幕中央后盖在棋盘上，而 `_input` 会把棋盘上的点击全吃掉
## （拿去攻击/寻路）。所以这里先判断一次：点在浮层上 → 不拦截，
## 让事件正常落到浮层的按钮 / 关闭处理上。
func _craft_overlay_open() -> bool:
	if _book == null:
		return false
	if not _book.has_method("is_craft_open") or not bool(_book.call("is_craft_open")):
		return false
	return true


func _craft_overlay_hit(global_pos: Vector2) -> bool:
	if not _craft_overlay_open():
		return false
	var box: Control = _book.get("_craft_box")
	if box == null or not box.visible:
		return false
	return box.get_global_rect().has_point(global_pos)


func _menu_open() -> bool:
	return _menu != null and _menu.call("is_open")


func _ready() -> void:
	randomize()
	# ★ 窗口几何**必须第一个设**：后面所有布局都按视口比例算，
	#   若先算布局再改窗口，比例会按旧视口做，换屏幕就错位。
	#
	#   规则来自 design-golden-ui skill：
	#     width  = round(屏幕宽 × 0.82)
	#     height = round((屏幕高 − 任务栏) × 0.87)
	#   再按 16:9 等比收缩，在可用区内居中。
	#
	#   headless（跑探针）时没有真实窗口，内部会跳过。
	if DisplayServer.get_name() != "headless":
		WindowGeometry.new().apply_golden_window()
	# 语言：从 user://settings.cfg 读，缺省简体中文
	I18n.load_lang()
	InputSetup.ensure_actions()
	# 音频总线：BGM + 音效。资源缺失时内部全空转，不影响开局。
	_audio = AudioManager.new()
	_audio.name = "Audio"
	add_child(_audio)
	# 攻击光标（交叉双剑）：headless 下内部自动短路，只有状态机在跑。
	#
	# ⚠️ 第五十四轮起它从 `RefCounted` 变成了 `Sprite2D`（要画 8 帧动画，
	#    系统光标只能是一张静态图，所以改成「藏起系统光标 + 自己画一个跟随
	#    鼠标的精灵」）。**必须 add_child 才会渲染** —— 旧版是 RefCounted，
	#    只 new 出来当状态机用，不入树也能工作，所以这里以前没有 add_child。
	_cursor = AttackCursor.new()
	_cursor.name = "AttackCursor"
	add_child(_cursor)
	# 日志面板已从场景树移除（task-13），改由 LogBridge 把 C++ 回执打成飘字。
	# 必须在 _setup_layout() 之前建好：_boot() 里第一件事就是 _log.replace_all()。
	_log = LogBridge.new(self)
	_realtime_mode = (OS.get_environment("MT_LEGACY_BOARD") != "1")
	if _realtime_mode:
		_init_realtime_arena()
	_setup_layout()
	# 窗口尺寸/视口变化时重排 —— 布局全部由比例算出，缩放到任意分辨率都该跟着走。
	# 第一次回调会拿到和 _ready() 相同的尺寸，apply_rect() 内部有 is_equal_approx
	# 判断，不会重复重建。
	var vp := get_viewport()
	if vp != null and not vp.size_changed.is_connected(_on_viewport_resized):
		vp.size_changed.connect(_on_viewport_resized)
	# 第六十六轮（用户 m08499）：「还没开始游戏，怎么游戏界面就显示出来了？」
	# 根因：标题菜单只是一层 alpha 0.78 的半透明遮罩，`_boot()` 已经把第 1 层
	# 铺好了，于是玩家透过遮罩看见棋盘、左右栏、顶栏 —— 那是「已经在玩了」的样子。
	# 修法：标题画面**先**把游戏世界整块藏起来（藏的是节点，不是遮罩的透明度，
	# 因为暂停菜单恰恰需要看见战场），并且这一步必须在 `_boot()` **之前**置位，
	# 否则铺棋盘的那一帧会先露一次脸。
	var title_screen: bool = (_menu != null and _title_menu_enabled())
	_set_title_screen(title_screen)
	_connect_signals()
	_boot()
	# 菜单本身仍然在 `_boot()` **之后**才打开：它要显示「继续/载入」的存档槽信息，
	# 而那些信息是 `_collect_slots()` 通过 C++ 的 `has_save()` 问出来的，
	# `_api` 还没建好时问不到（`_boot()` 里才 new GameApi）。
	if title_screen:
		_refresh_menu_state()
		_menu.call("open", true, 0)


## 当前战斗倍率（测试与战斗循环共用唯一来源）。
func combat_speed() -> float:
	return COMBAT_SPEEDS[clampi(_combat_speed_index, 0, COMBAT_SPEEDS.size() - 1)]


func _apply_combat_speed_ui() -> void:
	if _topbar != null and _topbar.has_method("set_combat_speed_text"):
		var sp := combat_speed()
		_topbar.call("set_combat_speed_text", "战斗 ×%d" % int(sp), sp > 1.0)


func _cycle_combat_speed() -> void:
	_combat_speed_index = (_combat_speed_index + 1) % COMBAT_SPEEDS.size()
	_apply_combat_speed_ui()
	if _arena != null and _arena.has_method("set_combat_speed_mult"):
		_arena.call("set_combat_speed_mult", combat_speed())
	if _fx != null and _fx.has_method("notice"):
		var vp := get_viewport_rect().size
		_fx.notice("战斗速度 ×%d" % int(combat_speed()), Vector2(vp.x * 0.5, vp.y * 0.09),
			MtPalette.GOLD, 18)


## 标题菜单要不要在开机时自动弹出。
##
## ★ headless 下默认**不弹**，原因与「菜单本身有问题」无关：
##   十几个现有探针（verify_book_ui / verify_cursor / verify_map_playability …）
##   都是加载 `main.tscn` 之后直接往棋盘上发鼠标、键盘事件来测交互。
##   标题菜单是全屏覆盖层（带 STOP 的遮罩），它会把这些事件全吃掉，
##   于是所有与棋盘相关的断言一起变红 —— 而产品其实完全正常。
##   这类「探针环境与玩家环境不同」的假红已经在第六十轮踩过一次
##   （`--headless` 下 `get_local_mouse_position()` 返回垃圾）。
##
## 但「开机就弹菜单」这条行为本身必须可测 —— 所以留一个环境变量开关：
##   `MT_TITLE_MENU=1` 时 headless 也照弹（`tools/verify_menu.gd` 用它测真路径）。
func _title_menu_enabled() -> bool:
	if DisplayServer.get_name() != "headless":
		return true
	return OS.get_environment("MT_TITLE_MENU") == "1"


## 标题画面开关：把「游戏世界」整块藏起来 / 放回来。
##
## ★ 为什么不是「把菜单遮罩做不透明」：
##   用户投诉的是「还没开始游戏就显示游戏界面」。遮罩 alpha 0.78 的确是直接
##   原因，但不透明度这一个参数**同时服务两种画面**：标题画面希望一点都看不见，
##   暂停画面恰恰希望看得见战场（玩家要边看边决定要不要继续）。
##   一个参数满足不了两个相反的需求，所以按模式切换节点可见性。
##
## ★ 藏的是哪些节点：`Background`（深色底）与 `Backdrop`（深海背景层）**留着** ——
##   标题画面也该是深海的，不该是一块纯色；其余凡是「一局游戏里才有的东西」
##   （棋盘/地图边框/水纹/顶栏/左侧人物与怪物栏/右侧书页盘/特效层）全藏。
##
## ★ `ClickMarker`（右键落点箭头）单独处理：它自己有生命周期（`show_at`/`fade_out`），
##   离开标题画面时**不去点亮它**，否则会在棋盘上闪一下上一个落点。
func _set_title_screen(on: bool) -> void:
	if _title_screen == on:
		return
	_title_screen = on
	for n in [_map_frame, _topbar, _hero, _monster, _fx]:
		if n != null:
			n.visible = not on
	if _realtime_mode:
		if _board != null:
			_board.visible = false
		if _water != null:
			_water.visible = false
		if _arena_host != null:
			_arena_host.visible = not on
		if _book != null:
			_book.visible = (not on) and (not _book_collapsed)
		if _book_toggle_btn != null:
			_book_toggle_btn.visible = not on
	else:
		if _board != null:
			_board.visible = not on
		if _water != null:
			_water.visible = not on
		if _book != null:
			_book.visible = not on
	if _marker != null and on:
		_marker.visible = false
	if on:
		# 标题画面播放专属主题，不再静音冷场，也不能沿用塔内探索曲。
		if _audio != null:
			_audio.play_bgm("title", 0.45)
		if _cursor != null:
			_cursor.set_wanted(false)
	else:
		_sync_bgm()


func _on_viewport_resized() -> void:
	_setup_layout()


# ================================================================ 启动 / 重启

func _boot() -> void:
	_api = GameApi.new()

	# 书页面板需要 C++ 的摆放 API。显式注入而不是让它自己沿父节点找 ——
	# 那种写法在节点被挪进容器后会静默失效（见 book_panel.gd 的 api_ref 注释）。
	if _book != null:
		_book.set("api_ref", _api)

	# 类不存在 / 方法没实现齐 -> 明确报错，绝不画一块空棋盘假装正常
	if not _api.available or not _api.is_contract_complete():
		_show_fatal_error()
		return

	_api.reset()
	_error_screen.hide_error()
	_running = true

	_apply_chapter_visual()
	_board.bind(_api)
	if _realtime_mode and _arena != null:
		_board.visible = false
		if _water != null:
			_water.visible = false
		_arena.call("bind", _api)
		_arena.call("set_combat_speed_mult", combat_speed())
		_arena.call("set_combat_paused", _title_screen)
	_last_stats = _api.get_stats()
	_last_level = int(_last_stats.get("level", 1))

	if _hero != null:
		_hero.update_stats(_last_stats)
	_log.replace_all(_api.get_log())

	_shop.close()
	_dialogue.close()
	_end_screen.hide_result()

	# 书页常驻右栏：开局灌一次数据（不是「打开」，是「填内容」）
	if _book != null:
		_book.set("api_ref", _api)
		_book.refresh(_api.get_book_info())
		if _book.has_method("close"):
			_book.call("close")

	_topbar.set_level_label(String(_last_stats.get("level_label", "1-1")))
	if _realtime_mode:
		_topbar.set_hint("自由移动  WASD/方向键 · 鲸尾冲刺  Space/Shift · 按住左键  自动索敌攻击\n"
			+ "交互  E · 自动开火开关  F · 旋转书页/道具  R · 收起/展开书页  Tab/B · 战斗倍速  T · 记忆手札  C")
	else:
		_topbar.set_hint("移动  WASD/方向键 · 交互  Enter · 左键  查看怪物/道具详情\n"
			+ "右键  空地寻路 / 怪物自动战斗 / 道具合成升阶\n"
		+ "T  战斗倍速 · R  旋转书页 · B  整理书页 · C  记忆手札")
	_apply_combat_speed_ui()
	_topbar.visible = not _title_screen

	# 开局音乐：标题画面播专属 title；开始/重开后按当前章节选探索主题。
	# 标题画面不再冷场，也不会误播塔内曲。
	if _title_screen:
		if _audio != null:
			_audio.play_bgm("title", 0.4)
	else:
		_sync_bgm()

	print("[main] ready — ", _api.describe())


func _show_fatal_error() -> void:
	_running = false
	_topbar.visible = false
	_error_screen.show_error(_api.last_error, _api.missing_methods)
	_board.visible = false


## 错误画面「重试」：热探测 C++ 层，就绪则直接开局。
func _on_retry_pressed() -> void:
	print("[main] retry probing C++ layer ...")
	_api.retry()
	if not _api.available or not _api.is_contract_complete():
		_error_screen.show_error(_api.last_error, _api.missing_methods)
		return
	SpriteLib.clear_cache()
	# 第六十六轮：标题画面上棋盘本来就该藏着 —— 直接写 true 会把它露出来。
	_board.visible = not _title_screen
	_fx.clear_all()
	_boot()


func _on_restart_pressed() -> void:
	_fx.clear_all()
	_shop.close()
	_dialogue.close()
	_end_screen.hide_result()
	_boot()


# ================================================================ 场景装配

func _setup_layout() -> void:
	# ---- 全比例三栏布局（不写死任何像素尺寸）
	#
	# 几何约束：11×11 的**正方形**棋盘在 16:9 视口里受**高度**限制，
	# 所以棋盘本身永远占不到参考图的 74% 宽 —— 74% 是「地图面板」这一整块
	# 区域的宽度，正方形棋盘居中放在里面。
	var vp := get_viewport_rect().size
	if vp.x < 100.0:      # headless 首帧可能拿不到真实视口
		vp = Vector2(2400, 1350)

	# ---- 三段竖向分区（顶栏 / 三栏区），全部由比例算出
	var top_bar_h: float = vp.y * R_TOP_BAR_H

	COL_TOP = vp.y * R_COL_TOP
	COL_H = vp.y * R_COL_H
	var gap: float = vp.x * R_GAP

	# ---- 中栏宽度：先让棋盘按「正方形、受高度限制」定出边长，
	# 再把**剩余宽度**分给左右栏，让三栏之间没有空洞。
	#
	# 为什么不能直接把参考图的左 10.74% / 右 10.97% 钉死：
	# 16:9 视口里 11×11 的正方形棋盘受高度限制，宽度只有视口的 50% 左右，
	# 按参考图钉死左右栏会在棋盘两侧各留一条 15% 宽的空洞 ——
	# 用户原话「左右空着的是做什么…还有空出来的用来扩大地图」。
	# 所以改成：棋盘吃满能给的高度（地图最大），剩下的横向空间全部按参考图的
	# 左右栏宽度比（10.74 : 10.97）分给两栏，只保留参考图同款的外边距。
	const TILE_NATIVE := 96
	# 地图面板相对棋盘的外扩（左右各一份 / 上下各一份）
	var pad: float = vp.x * R_MAP_PAD
	var pad_y: float = vp.y * R_MAP_PAD_Y
	# 棋盘是正方形且受高度限制 —— 边长吃到「三栏区高 - 上下留白」为止
	var board_side: float = minf(COL_H - pad_y * 2.0, vp.x - pad * 2.0)
	var s: float = board_side / (11.0 * float(TILE_NATIVE))
	if s < 0.2:
		s = 0.2
	BOARD_PX = 11.0 * float(TILE_NATIVE) * s
	var tile := TILE_NATIVE
	var mid_w: float = BOARD_PX + pad * 2.0

	# 外边距与栏间距先扣掉，剩下的全部由左右栏分（比例来自参考图）
	var margin_l: float = vp.x * R_MARGIN_L
	var margin_r: float = vp.x * R_MARGIN_R
	var side_total: float = vp.x - margin_l - margin_r - mid_w - gap * 2.0
	var ratio_l: float = R_COL_L / (R_COL_L + R_COL_R)
	var left_w: float = side_total * ratio_l
	var right_w: float = side_total - left_w
	if side_total < vp.x * 0.12:
		# 极窄视口：左右栏退化为按比例压缩，保证不溢出
		var k: float = maxf(0.05, (vp.x * 0.12) / maxf(1.0, side_total))
		left_w *= k
		right_w *= k

	LEFT_X = margin_l
	var mid_x: float = LEFT_X + left_w + gap
	RIGHT_X = vp.x - margin_r - right_w

	# ---- 左栏上下拆分 + 右栏常驻书页（第五十六轮 / 用户 m23584「按照图中所示重做一下」）
	#
	# 参考图（用户手绘红框标了四块）：
	#   左上「这块区域显示人物信息」／左下「这块区域显示怪物信息」
	#   右上「这块是背包显示界面」（书页 6×5 格盘）／右下「这块是所有道具拾取/购买后放置的区域」
	#
	# 所以：
	#   · 左栏上下拆两块 —— 上 HeroPanel（R_HERO_SPLIT 比例）、下 MonsterPanel 吃剩余高度。
	#     之前（task-13）MonsterPanel 在右栏，是因为删掉消息日志后右栏空了一大块；
	#     现在那块要用来放书页，怪物信息就按参考图回到左下。
	#   · 右栏整列给 BookPanel，并且从**模态弹窗**改成**常驻**（见 book_panel.gd 文件头）。
	#     它不再是「按 B 弹出来、Esc 关掉」那种东西，而是像人物/怪物面板一样一直显示。
	#
	# 两块之间留一条缝（col_gap），与三栏之间的 gap 同一个量级，视觉上才是一组。
	var col_gap: float = vp.y * 0.007
	HERO_H = COL_H * R_HERO_SPLIT
	MON_H = COL_H - HERO_H - col_gap

	if _realtime_mode:
		# 2.0 宽屏动作战斗布局：左栏紧凑信息 + 中央超大自由移动视口 + 右栏可折叠书页
		var rt_left_w: float = clampf(vp.x * 0.142, 230.0, 360.0)
		var rt_right_w: float = 0.0 if _book_collapsed else clampf(vp.x * 0.228, 390.0, 560.0)
		LEFT_X = margin_l
		var rt_mid_x: float = LEFT_X + rt_left_w + gap
		var rt_mid_w: float = vp.x - margin_l - margin_r - rt_left_w - rt_right_w - gap * (1.0 if _book_collapsed else 2.0)
		rt_mid_w = maxf(480.0, rt_mid_w)
		RIGHT_X = vp.x - margin_r - rt_right_w

		var frame_pad: float = clampf(vp.x * 0.0045, 6.0, 12.0)
		var arena_pos := Vector2(rt_mid_x + frame_pad, COL_TOP + frame_pad)
		var arena_size := Vector2(maxf(320.0, rt_mid_w - frame_pad * 2.0), maxf(240.0, COL_H - frame_pad * 2.0))
		BOARD_ORIGIN = arena_pos
		BOARD_PX = arena_size.y

		if _map_frame != null:
			_map_frame.position = Vector2(rt_mid_x, COL_TOP)
			_map_frame.size = Vector2(rt_mid_w, COL_H)
		if _arena_host != null:
			_arena_host.position = arena_pos
			_arena_host.size = arena_size
		if _hero != null:
			_hero.apply_rect(Vector2(LEFT_X, COL_TOP), Vector2(rt_left_w, HERO_H))
		if _monster != null:
			_monster.apply_rect(Vector2(LEFT_X, COL_TOP + HERO_H + col_gap), Vector2(rt_left_w, MON_H))
		if _book != null:
			_book.visible = (not _title_screen) and (not _book_collapsed)
			if not _book_collapsed:
				_book.apply_rect(Vector2(RIGHT_X, COL_TOP), Vector2(rt_right_w, COL_H))
		if _book_toggle_btn != null:
			var btn_w: float = 124.0
			var btn_h: float = 34.0
			var bx: float = rt_mid_x + rt_mid_w - btn_w - 16.0
			_book_toggle_btn.position = Vector2(bx, COL_TOP + 14.0)
			_book_toggle_btn.size = Vector2(btn_w, btn_h)
			_book_toggle_btn.text = "展开书页 [Tab]" if _book_collapsed else "收起书页 [Tab]"
			_book_toggle_btn.visible = not _title_screen

		LOG_X = RIGHT_X
		LOG_Y = COL_TOP
		LOG_W = rt_right_w
		LOG_H = COL_H
	else:
		BOARD_ORIGIN = Vector2(mid_x + pad, COL_TOP + (COL_H - BOARD_PX) * 0.5)

		# ---- 应用到节点
		if _map_frame != null:
			_map_frame.position = BOARD_ORIGIN - Vector2(pad, pad)
			_map_frame.size = Vector2(BOARD_PX + pad * 2.0, BOARD_PX + pad * 2.0)

		_board.position = BOARD_ORIGIN
		_board.set_tile_size(tile)
		_board.set_view_scale(s)
		if _water != null:
			_water.position = BOARD_ORIGIN
			_water.set_board_size(Vector2(BOARD_PX, BOARD_PX))

		if _hero != null:
			_hero.apply_rect(Vector2(LEFT_X, COL_TOP), Vector2(left_w, HERO_H))
		if _monster != null:
			_monster.apply_rect(Vector2(LEFT_X, COL_TOP + HERO_H + col_gap),
				Vector2(left_w, MON_H))
		if _book != null:
			_book.apply_rect(Vector2(RIGHT_X, COL_TOP), Vector2(right_w, COL_H))

		LOG_X = RIGHT_X
		LOG_Y = COL_TOP
		LOG_W = right_w
		LOG_H = COL_H

	# 顶栏高度也按比例（参考图里顶栏占内容高 7.03%，到那条亮分隔线为止）
	if _topbar != null:
		_topbar.apply_rect(Vector2.ZERO, Vector2(vp.x, top_bar_h))

	# 菜单是整屏覆盖层（第六十五轮）。用 apply_rect 而不是直接写 size —— 理由同上面
	# HeroPanel：它的 _ready() 已按 .tscn 的 2400×1350 建过一次子节点，直接赋 size
	# 不会触发内部重排，卡片会留在旧坐标。
	if _menu != null:
		_menu.call("apply_rect", Rect2(Vector2.ZERO, vp), UiKit.ui_scale(vp))


func _connect_signals() -> void:
	_shop.item_bought.connect(_on_shop_item_bought)
	_shop.refresh_requested.connect(_on_shop_refresh)
	_shop.closed.connect(_on_shop_closed)
	_end_screen.restart_pressed.connect(_on_restart_pressed)
	_end_screen.quit_pressed.connect(_on_quit_pressed)
	_error_screen.retry_pressed.connect(_on_retry_pressed)
	_error_screen.quit_pressed.connect(_on_quit_pressed)
	if _topbar != null and _topbar.has_signal("speed_cycle_requested"):
		_topbar.connect("speed_cycle_requested", _cycle_combat_speed)
	if _book != null and _book.has_signal("action_done"):
		_book.connect("action_done", _on_book_action_done)

	# ---- 游戏菜单（第六十五轮，用户 m08021 需求 2）
	if _menu != null:
		_menu.connect("new_game_requested", _on_menu_new_game)
		_menu.connect("load_slot_requested", _on_menu_load_slot)
		_menu.connect("save_slot_requested", _on_menu_save_slot)
		_menu.connect("quit_requested", _on_quit_pressed)
		_menu.connect("closed", _on_menu_closed)
		_menu.connect("settings_changed", _on_menu_settings_changed)
		_menu.connect("window_mode_changed", _on_menu_window_mode_changed)


# ================================================================ 游戏菜单

## 存档槽：3 个，固定路径。**只保存当前关卡**（用户 m08126 的原话）。
##
## ★ 为什么是「关卡存档」而不是「整局存档」：用户在菜单需求里明确写了
##   「保存游戏（只保存当前关卡的存档）」。C++ 的 `save_game()` 存的正是
##   当前这一层的完整状态（楼层/坐标/属性/背包/书页/网格），天然就是一关一档。
##
## 路径用 `user://` —— 与 `tools/verify_book.gd` 的 `res://_book_grant.json`
## 那种测试用临时档刻意分开，玩家的档不该写进项目目录。
const SAVE_DIR := "user://saves"
const SAVE_SLOTS := 3


func _save_path(slot: int) -> String:
	return "%s/slot_%d.json" % [SAVE_DIR, slot]


## 读所有槽的元信息，喂给菜单。
## ⚠️ 元信息只能来自 C++ 的存档本身，界面不许自己记「上次存了第几层」——
##    那样一定会出现「菜单显示第 3 层、读进去是第 5 层」。
func _collect_slots() -> void:
	if _menu == null:
		return
	var slots: Array = []
	var paths: Array = []
	for i in range(SAVE_SLOTS):
		var p := _save_path(i)
		paths.append(p)
		var exists := false
		var info := {"slot": i, "exists": false, "floor": 1, "level": 1,
				"level_label": "?", "playtime": ""}
		if _api != null and _api.has_save(p):
			exists = true
			# 只有「真的有这个档」才去读，避免为每个空槽付一次解析成本。
			info["exists"] = true
			# 存的是当前关卡状态，楼层/等级直接问 C++ 的存档文件。
			var meta := _read_save_meta(p)
			info["floor"] = int(meta.get("floor", 1))
			info["level"] = int(meta.get("level", 1))
			info["level_label"] = String(meta.get("level_label", "?"))
			info["playtime"] = String(meta.get("playtime", ""))
		elif not exists:
			info["exists"] = false
		slots.append(info)
	_menu.call("set_slots", slots)
	_menu.call("set_save_paths", paths)


## 从存档 JSON 里抠出「第几层 / 等级」用于列表显示。
## 只读、不改游戏状态；解析失败就当作空槽（宁可显示「空」也不显示假数据）。
func _read_save_meta(path: String) -> Dictionary:
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null:
		return {}
	var txt := f.get_as_text()
	f.close()
	var parsed: Variant = JSON.parse_string(txt)
	if typeof(parsed) != TYPE_DICTIONARY:
		return {}
	var doc := parsed as Dictionary
	return {
		"floor": int(doc.get("floor", 1)),
		"level": int(doc.get("level", 1)),
		# 「章-关」标签由 C++ 存档时写好（见 save_game）。老档没有这个键，
		# 存档版本号又不被接受（v1 会被 load_game 拒掉），所以这里不做兜底推算。
		"level_label": String(doc.get("level_label", "?")),
		"playtime": "",
	}


func _on_menu_new_game() -> void:
	_menu.call("close")
	# 离开标题画面：先把游戏世界放回来，再 `_boot()` 铺内容。
	# 顺序反了会「铺完才显示」—— 那一帧玩家看不见，但同样不该赌。
	_set_title_screen(false)
	_boot()
	_refresh_menu_state()
	# 2.0 Phase5：实时版新开局先播放第一章开场对话（沧翁引导）。
	# 旧格子版保持直接开局，避免 legacy 回归/旧玩家流程被打断。
	if _realtime_mode and _api != null and _api.has_method("get_chapter_story") and _dialogue != null:
		var prologue: Dictionary = _api.get_chapter_story(1)
		if not prologue.is_empty():
			_dialogue.show_dialogue(String(prologue.get("text", "")), String(prologue.get("speaker", "沧翁")))


func _on_menu_load_slot(slot: int) -> void:
	if _api == null:
		return
	var path := _save_path(slot)
	if not _api.has_save(path):
		return
	if not _api.load_game(path):
		return
	_menu.call("close")
	_set_title_screen(false)
	_running = true
	_error_screen.hide_error()
	# 读档之后要按新状态整屏刷新：属性栏 / 棋盘 / 书页 / 顶栏 / BGM。
	_sync_state()
	_board.refresh_all()
	if _realtime_mode and _arena != null:
		_arena.call("rebuild_current_floor")
	_sync_bgm()
	_refresh_menu_state()


func _on_menu_save_slot(slot: int) -> void:
	if _api == null:
		return
	if not DirAccess.dir_exists_absolute(ProjectSettings.globalize_path(SAVE_DIR)):
		DirAccess.make_dir_recursive_absolute(
			ProjectSettings.globalize_path(SAVE_DIR))
	# `_api` 是 Object（鸭子类型），返回值类型推断不出来，必须显式标 bool。
	var ok: bool = bool(_api.save_game(_save_path(slot)))
	if ok:
		_fx.notice("已保存到槽 %d" % (slot + 1), _log_anchor(), MtPalette.SAFE, 17)
	else:
		_fx.notice("保存失败", _log_anchor(), MtPalette.DANGER, 17)
	_collect_slots()


func _on_menu_closed() -> void:
	# 从暂停菜单返回游戏：只有「本来就在玩」才恢复。
	# 标题画面点 Esc 不该把玩家扔进棋盘（那时 _running 还是 false）。
	_menu.call("close")


## 用户在下拉里切了窗口模式。
##
## ★ 只在"窗口 ↔ 全屏"之间切，**不碰尺寸**：
##   窗口尺寸已经由 `window_geometry.gd` 按 DesignGoldenUI 算好并应用过；
##   切回窗口模式时 Godot 会恢复之前的窗口尺寸，正好是那个黄金框。
##
## ⚠️ skill §6.1：全屏用显示器原生分辨率，**不套** 0.82/0.87 —— 所以这里
##   只调 `window_set_mode()`，不传尺寸。
func _on_menu_window_mode_changed(fullscreen: bool) -> void:
	if DisplayServer.get_name() == "headless":
		return
	if fullscreen:
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN)
	else:
		DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_WINDOWED)
		# 从全屏切回来时重新套一次黄金框（有些平台不会自动恢复）
		WindowGeometry.new().apply_golden_window()


func _on_menu_settings_changed(music_gain: float, sfx_gain: float,
		enabled: bool) -> void:
	if _audio == null:
		return
	_audio.set_music_gain(music_gain)
	_audio.set_sfx_gain(sfx_gain)
	_audio.set_enabled(enabled)


## 把当前状态灌给菜单（槽位 + 图鉴 + 设置初值）。开局与每次存档后调用。
func _refresh_menu_state() -> void:
	if _menu == null:
		return
	_collect_slots()
	if _api != null and _api.has_method("get_codex_info"):
		_menu.call("set_codex", _api.get_codex_info())
	if _audio != null:
		_menu.call("set_settings", 1.0, 1.0, true)
	# 窗口模式同步给菜单（下拉框的当前选中项）
	var is_full := DisplayServer.window_get_mode() == DisplayServer.WINDOW_MODE_FULLSCREEN
	_menu.set("_fullscreen", is_full)


## Esc：游戏中弹出暂停菜单；菜单开着时由菜单自己处理（回子页/关闭）。
func _toggle_menu() -> void:
	if _menu == null:
		return
	if bool(_menu.call("is_open")):
		_menu.call("close")
		return
	_collect_slots()
	_menu.call("open", false, 0)


func _on_quit_pressed() -> void:
	get_tree().quit()


func _on_shop_closed() -> void:
	# 关闭商店本身也需要通知 C++ 刷新（商店开关状态由 C++ 持有）
	_sync_state()
	_sync_bgm()


# ================================================================ 书页 / 道具袋（BOOK_SPEC §7）
#
# 第六十轮：旧的扁平 `BagPanel`（12 格键盘背包）已**整体删除**，道具袋改成书页
# 面板下半的拖拽网格（第五十八轮）。同一份背包数据不再有两个入口互相打架。
# 剩下的入口只有一个 `_refresh_bag_panels()` —— 谁改了背包谁就调它。
#
# 铁律不变：**可用性判定全在 C++**。表现层只做两件事：
#   ① 把数据原样喂回面板；
#   ② 演出（飘字 / 屏震 / 日志）。

## B / Tab / K —— 书页已经是常驻右栏，没有「打开」这个动作了。
##
## 第五十六轮之前这里是 `_book.open_with(...)` 打开一个模态弹窗；现在书页永远显示，
## 所以按 B 的意义变成「刷新一下 + 亮一下」：刷新是因为可能在背包里换了东西，
## 亮一下（`flash()`）是为了让按下去有反馈 —— 否则玩家按 B 什么都看不到变化，
## 会以为键没响应。
##
## 保留这个入口还有一层作用：玩家翻到书页上找东西时，本来可能在等一个「操作位」，
## 现在直接给一次数据同步，比什么都不做更接近预期。
func _open_book() -> void:
	if _book == null:
		return
	if not _running or _end_screen.is_showing():
		return
	_book.set("api_ref", _api)
	_book.refresh(_api.get_book_info())
	if _book.has_method("flash"):
		_book.call("flash")
	if _book.has_method("toast"):
		_book.call("toast", "书页已整理", MtPalette.ACCENT)
	if _cursor != null:
		_cursor.set_wanted(false)
	_hover_cell = Vector2i(-1, -1)


## 兼容旧调用点。书页常驻后没有「切」这个动作，等同于「刷新 + 亮一下」。
func _toggle_book() -> void:
	_open_book()


# 旧 `BagPanel` 的五个回调（`_toggle_bag` / `_on_bag_item_used` /
# `_on_bag_item_dropped` / `_on_bag_closed` / `_refresh_after_bag_action`）随面板一起删除了，
# 只写 `_board.shake()` 的 `_pulse_bag_feedback()` 也一并删掉（它唯一的调用者在上面那几个回调里）。
# 它们的语义现在全部在 `book_panel.gd` 里：摆放/收回/使用走 `place_book_item` /
# `remove_book_item` / `use_book_tool`，结果由它自己的 `_report()` 处理并 `refresh()`；
# HUD 的属性同步由 `_apply_stats()` 负责（`_sync_state()` 与 `_perform()` 都会调它），
# 没有一行逻辑需要在这里补。


## 书页 / 道具袋是**同一份数据**的两种视角（见 magic_game.h 的「一套账」注释），
## 所以任何改动背包的路径都必须调这个函数，否则格子会和账本对不上。
##
## 第六十轮起只有一个消费者：常驻右栏的 `BookPanel`。旧 `BagPanel` 已删除，
## 连 `_bag_open()` 这个门面函数一起去掉了 —— 它唯一的用途就是问「扁平背包开着吗」，
## 没有节点可问之后它就是恒 false 的死开关。也**不再判 `_book_open()`**
## （那个仍然恒为 false，见上面的说明）—— 只要节点在就刷。
##
## 本函数被 `_sync_state()` 调用，也就是每个怪物回合都会走一次；同时它也被
## `verify_book_ui.gd` / `shot_book_panel.gd` 当「强制刷新」用。所以这里不能
## 加任何副作用（不能改运行态、不能发信号）。
func _refresh_bag_panels() -> void:
	if _book == null:
		return
	# ⚠️ 拖拽中不要灌数据：book_panel._apply_info() 的第一件事就是 _cancel_drag()，
	# 会把玩家手上正拖着的那件东西取消掉（数据一变下标就失效了，它自己也是故意这么做的）。
	# 但「每 0.85 秒一次的怪物回合」不该成为取消拖拽的理由 —— 那会让人觉得手滑。
	# 松手时 book_panel._report() 自己会 refresh，所以这一次跳过不会丢数据。
	var drag: Variant = _book.get("_drag")
	if drag is Dictionary and not (drag as Dictionary).is_empty():
		return
	_book.refresh(_api.get_book_info())


## 取道具名（用于飘字）。取不到就返回「道具」，绝不因为展示层缺失而报错。
func _bag_item_name(item_id: int) -> String:
	var info: Dictionary = _api.get_bag_info()
	var items: Array = info.get("items", [])
	for it in items:
		if typeof(it) != TYPE_DICTIONARY:
			continue
		var d: Dictionary = it
		if int(d.get("id", -1)) == item_id:
			var n := String(d.get("name", ""))
			if not n.is_empty():
				return n
	return "道具"


# ================================================================ 输入

## 相邻两次「长按连走」之间的间隔（秒）。
##
## ⚠️ 必须与 board_view.gd 的 `MOVE_DUR` **相等**（现在两边都是 0.22）。
## 之前把它设得比 MOVE_DUR 小（0.13 vs 0.16），本意是"让下一步在上一步收尾前接力，
## 速度连续"，但实测证明那是错的：新补间被 `_kill_move_tween()` 从半路接管后，
## 目标格仍然向前推进，人物**永远差一截追不上**，稳态落后约 7px，
## 而且每步的起始点和速度起点都在变，反而更不顺。
## 真正让连走丝滑的不是缩间隔，而是（1）一格本身走得更从容、
## （2）**走路动画按位移推进**（见 board_view.gd 的 `_walk_phase`）——
## 脚踩的节奏和身体移动严格同步，才不会像贴图在滑。
const REPEAT_DELAY := 0.22
## 长按起步前的延迟：刚按下时先走一步，停顿一会儿再开始连走，
## 避免轻点一下就走两格。
## 首次连走的间隔。**必须明显大于一次"轻点"的时长**。
## 旧值 0.22 与 REPEAT_DELAY 相同，等于「按住超过 0.22 秒就走第二格」——
## 而这正好落在人的正常点击时长范围内（快速点击 80~200ms），
## 于是「想走一格」经常变成走两格，就是用户说的「有时候会多走一格」。
## 现在拉到 0.26 秒：轻点（≤200ms）绝不会触发第二格。
##
## ⚠️ 这个值**不能比 MOVE_DUR（0.22）大太多**。
## 曾经取 0.34，实测按住时的步间隔是：
##     第 1→2 格 0.317s  （MOVE_DUR 0.22 + 多等的 0.12）
##     第 2→3 格 0.228s
##     之后每格   0.221s
## 第 2 格前凭空多停了近 0.1 秒，位移补间早就到终点了，人却在原地站着等 ——
## 用户原话：「走到第二格的时候，明显停顿了一下」。
## 走路动画按位移推进（board_view 的 `_walk_phase`），静止期间相位不动，
## 所以这一停直接表现为「腿停了半拍再迈」。
## 现在 0.26 = MOVE_DUR + 0.04，只多留 2 帧余量，衔接几乎无缝。
## 证据：tools/probe_hold_cadence.gd
const REPEAT_FIRST_DELAY := 0.26

## 输入缓冲：被 `_busy`（上一格的演出还没结束）或 `_input_lock` 挡下的方向输入
## 不丢弃，而是记在这里，等空闲后立刻消费。见 `_poll_hold_move()`。
var _buf_dir: Vector2i = Vector2i.ZERO
var _buf_steps: int = 0
var _buf_t: float = 0.0

## 怪物自己的行动节奏（秒）。怪物**不随玩家动作触发**，
## 而是按这个间隔自己走一步 / 打一下，像真实的塔内生物。
const MONSTER_TICK := 0.85

var _hold_dir: Vector2i = Vector2i.ZERO   ## 当前长按的方向（ZERO = 没按）
var _hold_t: float = 0.0                  ## 距离下一次连走还剩多久
var _monster_t: float = MONSTER_TICK      ## 距离下一次怪物行动还剩多久


func _process(delta: float) -> void:
	if _input_lock > 0.0:
		_input_lock = maxf(0.0, _input_lock - delta)

	if _realtime_mode:
		_tick_realtime_arena()
		if _cursor != null:
			_cursor.set_wanted(false)
			_cursor.tick(delta)
		return

	# ---- 长按方向键：持续朝该方向移动（需求 2）
	_poll_hold_move(delta)

	# ---- 右键自动寻路：有目标时每帧推进一步（和长按互斥，寻路时按方向键会接管）
	_poll_auto_walk()

	# ---- 怪物自己的回合（与玩家输入解耦，按固定间隔推进）
	_poll_monster_turn(delta)

	# ---- 鼠标悬停：指向可攻击的相邻怪物时换成「交叉双剑」光标
	_poll_hover_cursor()

	# ---- 攻击光标自己的动画（8 帧开合 + 交叉点火星 + 弹入）
	#
	# 放在 _poll_hover_cursor() 之后：这一帧刚被设成「要显示」的话，
	# tick() 立刻就把贴图推上去了，不会有一帧的空白。
	# 非激活时 tick() 内部直接 return，不做无谓的鼠标位置查询。
	if _cursor != null:
		_cursor.tick(delta)


## 怪物按自己的节奏行动。玩家什么也不做时，怪物照样巡逻/攻击。
func _poll_monster_turn(delta: float) -> void:
	if not _running or _busy or _end_screen.is_showing():
		return
	# 背包打开时也停下 —— 「屯药水到快死才喝」正是要在被怪打的时候开背包
	# 合成/升阶浮层打开时同样冻结怪物回合计时，关掉浮层再从原进度继续。
	if _any_panel_open() or _craft_overlay_open():
		return
	if _api.is_game_over() or _api.is_victory():
		return
	if _api.is_in_combat():
		return

	_monster_t -= delta
	if _monster_t > 0.0:
		return
	_monster_t = MONSTER_TICK
	_play_monster_turn()


# ================================================================ 鼠标指示器
#
# 用户原话（m15399）：「鼠标右键，指定位置时，有提示，像英雄联盟那样，
# 有箭头，到这儿的动作，鼠标左键攻击时，应该变成 2 把剑交叉」。
# 后续追加：「右键不要文字说明，做法像英雄联盟右键移动时那样」——
# 所以标记只画贴地箭头 + 光环，一个字都不写。
#
# 两个指示器都是**纯表现**：
#   · 右键标记的颜色只由 `_auto_target` 是否被接受决定（寻路在别的函数里做）；
#   · 攻击光标只问 C++「这格有没有怪」（`get_monster_info`），
#     顺便只判**几何相邻**（这是"能不能点到"，不是"打不打得过"）。
#     打不打得过由 C++ 的 `can_defeat` 说了算，本文件不推算。


## 每帧判定鼠标指向的格子，决定要不要「交叉双剑」。
##
## 只在真正空闲时需要光标：演出中 / 面板开着 / 已经结束 都恢复默认箭头，
## 否则战斗中光标会一闪一闪（`_busy` 期间点击被吞，光标却还在变）。
func _poll_hover_cursor() -> void:
	if _cursor == null:
		return
	if not _can_hover():
		_apply_hover_cell(Vector2i(-1, -1))
		return
	_apply_hover_cell(_board.global_to_cell(get_global_mouse_position()))


## 根据「鼠标指向哪一格」更新 `_hover_cell` 与光标状态。
##
## ⚠️ 门禁 `_can_hover()` 放在**这里**而不只是 `_poll_hover_cursor()` 里：
## 这样任何调用方（包括以后新增的调试入口、回归套件直接喂格子）都不可能
## 在演出中/面板打开时把光标点亮成「交叉双剑」。
func _apply_hover_cell(cell: Vector2i) -> void:
	if _cursor == null:
		return
	if not _can_hover():
		# 不可交互时连悬停格也清掉，避免把"上次指向的怪"残留在状态里
		_hover_cell = Vector2i(-1, -1)
		_cursor.set_wanted(false)
		return
	_hover_cell = cell
	_cursor.set_wanted(cell.x >= 0 and _is_attackable_neighbour(cell))


## 当前是否允许显示攻击光标。
func _can_hover() -> bool:
	if not _running or _busy or _end_screen.is_showing():
		return false
	if _any_panel_open() or _error_screen.visible or _craft_overlay_open():
		return false
	if _api == null:
		return false
	if _api.is_game_over() or _api.is_victory() or _api.is_in_combat():
		return false
	return true


## 这一格是不是「玩家四邻的怪物」。
##
## ⚠️ 这里**不做战斗判定**：只要那格有怪、且与玩家四向相邻，
## 左键就一定能触发攻击流程（打不打得过让 C++ 去说）。
## 「相邻」是点击可达性，属于输入处理，不是游戏规则。
func _is_attackable_neighbour(cell: Vector2i) -> bool:
	if cell.x < 0 or _api == null:
		return false
	var mon: Dictionary = _api.get_monster_info(cell.x, cell.y)
	if mon.is_empty():
		return false
	var d: Vector2i = cell - _board.player_cell()
	return absi(d.x) + absi(d.y) == 1


## 供测试读取：当前是否处于「交叉双剑」态（headless 下同样有效）。
func is_attack_cursor_active() -> bool:
	return _cursor != null and bool(_cursor.is_active())


## 供测试读取：当前悬停的格子（不在棋盘上为 (-1,-1)）。
func hover_cell() -> Vector2i:
	return _hover_cell


# ---------------------------------------------------------------- 右键目的地标记

## 在 target 格地面上显示落点标记（英雄联盟式贴地箭头，无文字）。
## ok=false 时显示红色失败态并自动淡出。
func _marker_show(target: Vector2i, ok: bool) -> void:
	if _marker == null:
		return
	# ⚠️ 必须乘 view_scale：棋盘节点整体缩放过，直接用 cell_center_px 会错位。
	var sc: float = _board.view_scale
	var pos: Vector2 = _board.global_position + _board.cell_center_px(target) * sc
	if ok:
		_marker.show_at(pos, sc)
	else:
		_marker.fail_at(pos, sc)


## 寻路结束（到达 / 取消 / 走不过去）→ 标记淡出。
func _marker_dismiss() -> void:
	if _marker != null:
		_marker.fade_out()


## 供测试读取目的地标记节点（不存在时为 null）。
func click_marker() -> Node2D:
	return _marker


## 供测试读取攻击光标控制器。
func attack_cursor() -> Object:
	return _cursor


## 采样当前按住的方向。优先取「最后按下」的那个键，
## 多键同按时不会互相抵消。
func _held_dir() -> Vector2i:
	# 后按的优先：用 Input.is_action_pressed 逐方向判定，
	# 顺序上让「最近按下的」赢——这里用一个简单的轮转记忆。
	var dirs := [
		["mt_left", Vector2i(-1, 0)],
		["mt_right", Vector2i(1, 0)],
		["mt_up", Vector2i(0, -1)],
		["mt_down", Vector2i(0, 1)],
	]
	var found := Vector2i.ZERO
	for d in dirs:
		var action: String = d[0]
		if Input.is_action_pressed(action) or _alias_pressed(action):
			found = d[1]
	return found


## ui_* 兼容：本层只注册了 mt_* 时，ui_* 也可能是内置动作。
func _alias_pressed(action: String) -> bool:
	var alias := ""
	match action:
		"mt_left": alias = "ui_left"
		"mt_right": alias = "ui_right"
		"mt_up": alias = "ui_up"
		"mt_down": alias = "ui_down"
	if alias.is_empty():
		return false
	return InputMap.has_action(alias) and Input.is_action_pressed(alias)


## 长按连续移动。按住不动时按 REPEAT_DELAY 的节奏不断往前走。
## 注意：这里**不能用 _busy 做门禁**——_busy 在一整段演出（含 await）期间都为 true，
## 会把连走完全挡住，表现为「按住只走一格」。改为用 _input_lock 这个短冷却来控制节奏。
func _poll_hold_move(delta: float) -> void:
	# 合成/升阶弹框打开 = 游戏自动暂停：不推进长按/缓冲，保留现场。
	if _craft_overlay_open():
		return
	if not _running or _end_screen.is_showing():
		_hold_dir = Vector2i.ZERO
		_clear_buffer()
		return
	# 面板打开时不移动
	if _any_panel_open():
		_hold_dir = Vector2i.ZERO
		_clear_buffer()
		return

	# 缓冲里的方向如果过期了就丢掉，避免"松手很久后才补走一步"
	if _buf_steps > 0:
		# ⚠️ 只有**真正空闲**时才允许过期。下面三种都算"忙"：
		#   ① `_input_lock > 0` 且还有多步排队 —— 正在按 `REPEAT_DELAY` 回放；
		#   ② `_lag_blocked()` —— 屏幕还没追上，按键在排队等它（`LAG_MAX_CELLS`）；
		#   ③ 演出中（`_busy`）由 `_perform()` 结尾统一 flush，这里也不用管。
		# 曾经漏掉 ②：快速连点时攒下的步数在等屏幕追的期间被 TTL 清掉，
		# 实测连点 5 下只走了 2 格。
		var waiting := _lag_blocked() or (_buf_steps > 1 and _input_lock > 0.0)
		if not waiting:
			_buf_t -= delta
			if _buf_t <= 0.0:
				_clear_buffer()

	var held := _held_dir()

	# 松手（或者换方向由新的事件处理）：停掉连走计时
	if held == Vector2i.ZERO or held != _hold_dir:
		_hold_dir = held
		if held == Vector2i.ZERO:
			# 没有按住任何方向，但缓冲里可能还有攒着的一步（快速连点留下的）
			# ⚠️ 这里必须用 `_flush_buffer()`（它自带 `_busy` 守卫、**消费**一格），
			# 不能用 `_try_step()` —— 后者在忙的时候会**再往缓冲里加一格**，
			# 于是同一个等待补写的按键会被逐帧重复计数，5 次点击最后走出 6~8 格。
			_flush_buffer()
			return
		# 换方向而事件没来得及处理（理论上不会），按新按下算
		_hold_t = REPEAT_FIRST_DELAY
		_try_step(held)
		return

	# 按住中：到点就走一格
	_hold_t -= delta
	if _hold_t > 0.0:
		return
	_hold_t = REPEAT_DELAY
	_try_step(_hold_dir)


## 方向键**按下**的唯一入口（由 `_unhandled_input` 调用）。
## 移动只有这一条通路：按下事件走一步，`_poll_hold_move()` 只负责按住后的连走。
## 旧代码在这里和事件处理里各 `_do_move()` 一次，一次按下被吃两格；
## 再加按住超时的第三格，就是用户说的「按一下走 3 格」。
func _on_dir_pressed(dir: Vector2i) -> void:
	if dir == Vector2i.ZERO:
		return
	_hold_dir = dir
	_hold_t = REPEAT_FIRST_DELAY
	_try_step(dir)


## 走一步（带输入缓冲）。走不了时把这一步**记进缓冲**而不是丢掉。
## 用户感知的"迟钝 / 按了没反应"几乎都来自这里：旧代码 `_busy` 时直接 return，
## 那一次按键就彻底消失了。
func _try_step(dir: Vector2i) -> void:
	if dir == Vector2i.ZERO:
		return
	if _busy or _input_lock > 0.0 or _lag_blocked():
		# 上一格还在演出（或刚触发过冷却、或屏幕还没追上）：记下来，等空了立刻补上。
		if _buf_dir == dir:
			_buf_steps = mini(_buf_steps + 1, STEP_BUFFER_MAX)
		else:
			_buf_dir = dir
			_buf_steps = 1
		_buf_t = STEP_BUFFER_TTL
		return
	_clear_buffer()
	_input_lock = STEP_COOLDOWN
	_do_move(dir)


## 屏幕落后太多时禁止再往前走一步（见 `LAG_MAX_CELLS` 的说明）。
func _lag_blocked() -> bool:
	if _board == null:
		return false
	return _board.visual_lag_cells() > LAG_MAX_CELLS


## 消费缓冲（由 `_perform()` 结束时调用）。
##
## ⚠️ 回放节奏必须是 `REPEAT_DELAY`（== 走路一格的时间），**不能是 `STEP_COOLDOWN`**。
## 旧代码用 `STEP_COOLDOWN = 0.025`：演出（战斗约 2 秒）期间手多按的几下会在
## 演出结束后的 0.1 秒内全部发出去 —— 逻辑格号瞬间前进 4 格，而位移补间每格
## 要 0.22 秒，于是人物要用 3~4 倍速冲刺去追，视觉上就是「嗖地飞过好几格」。
## 逐帧截图为证：正常走路 4~7px/帧，缓冲倾泻时段 12~13px/帧。
##
## `STEP_COOLDOWN` 的职责只是「防止同一帧里被重复触发」，它不该管回放节奏。
func _flush_buffer() -> void:
	if _buf_steps <= 0:
		return
	if _busy or _input_lock > 0.0:
		return
	# 屏幕还落后一大截：先不出手，把缓冲续命等它追上（`LAG_MAX_CELLS`）。
	# 不加这个判断的话，`STEP_BUFFER_TTL` 会在等待期间把这几步判过期清掉。
	if _lag_blocked():
		_buf_t = STEP_BUFFER_TTL
		return
	var d: Vector2i = _buf_dir
	_buf_steps -= 1
	if _buf_steps <= 0:
		_clear_buffer()
	else:
		# ⚠️ 每消费一格就续命，否则 `STEP_BUFFER_TTL`(0.22) 会在回放第一格
		# 的冷却期间把剩下几步判过期清掉 —— 实测按 4 下只走 1 格。
		_buf_t = STEP_BUFFER_TTL
	_input_lock = REPEAT_DELAY
	_do_move(d)


func _clear_buffer() -> void:
	_buf_dir = Vector2i.ZERO
	_buf_steps = 0
	_buf_t = 0.0


# ============================================================ 右键自动寻路
## 右键点击某格 → 自己一格一格走过去。走的是和键盘完全相同的 _do_move 通路，
## 所以撞墙、遇怪、开门、拾取的规则一致，表现层不做任何额外判定。
##
## 设计取舍：
## - 只走「地形上可通行」的格子；能打过的怪物视为可通行，打不过的当障碍（不送死）。
## - 网格只有 11×11，BFS 每步重算的代价可忽略，换来的是怪物移动后路径立刻正确。
## - 目标格本身若是怪/道具/门/商店/楼梯走不进去，就走到它旁边停下。
const AUTO_MAX_STEPS := 64

var _auto_target := Vector2i(-1, -1)
var _auto_path: Array = []          ## Array[Vector2i]，待走的格子序列
var _auto_stuck := 0                ## 连续没走动就放弃，避免死循环
var _auto_issued := false           ## 上一步已经发出、但还没核实结果
var _auto_from := Vector2i(-1, -1)  ## 发那一步时玩家所在的格子
## 目的地标记是否应当"一直保持到寻路结束"（成功态为 true，失败态为 false）。
## 寻路一旦停止（到达 / 取消 / 卡住），`_poll_auto_walk()` 统一把它淡出。
var _marker_persist := false


## 右键请求：从当前格寻路到 target。
func _request_auto_walk(target: Vector2i) -> void:
	if not _running or _end_screen.is_showing():
		return
	var from: Vector2i = _board.player_cell()
	_auto_stuck = 0
	_auto_path.clear()
	_marker_persist = false
	if target == from:
		# 点自己脚下：当成"交互"（面前有商店/NPC 时很有用）
		_auto_target = Vector2i(-1, -1)
		_marker_dismiss()
		_do_interact()
		return
	_auto_target = target
	_rebuild_auto_path()

	# 走到这儿的路有没有被接受？（`_rebuild_auto_path` 失败时会把目标清空）
	if _auto_target.x < 0:
		# 不可达：标记变红后自己淡出（"走不过去" 的飘字已在上面发过）
		_marker_show(target, false)
	else:
		_marker_show(target, true)
		_marker_persist = true


## 根据当前玩家位置重建到目标的路径。
func _rebuild_auto_path() -> void:
	_auto_path.clear()
	if _auto_target.x < 0:
		return
	var start: Vector2i = _board.player_cell()
	var path := _bfs_path(start, _auto_target)
	if not path.is_empty():
		_auto_path = path
	else:
		# 目标格走不进去（怪/门/商店…），那就走到它旁边
		var near := _nearest_adjacent_to(start, _auto_target)
		if near == start:
			# ★ 已经站在目标旁边了（第一百八十二改）。
			#   以前这里走 `_bfs_path(start, near)`，而 `_bfs_path` 对
			#   `from == to` 直接返回空 → 被当成「走不过去」，于是
			#   `_auto_target` 被清空 —— 表现为「右键点相邻的怪毫无反应」，
			#   而且只有在玩家已经贴身时才复现（远处点怪是能走的）。
			#   保持空路径、保留 `_auto_target`：`_poll_auto_walk` 的
			#   「tgt_type == 15 且相邻」分支会立刻触发战斗。
			return
		if near.x >= 0:
			_auto_path = _bfs_path(start, near)
		if _auto_path.is_empty():
			_auto_target = Vector2i(-1, -1)
			_fx.notice("走不过去", _board_center(start) + Vector2(0, -20), MtPalette.DIM, 15)
			return
	if _auto_path.size() > AUTO_MAX_STEPS:
		_auto_path = _auto_path.slice(0, AUTO_MAX_STEPS)


## 四向 BFS。途经格必须 _cell_passable；终点格允许"可踩"或"可交互"。
func _bfs_path(from: Vector2i, to: Vector2i) -> Array:
	if from == to:
		return []
	if not (_cell_passable(to) or _cell_is_interactable(to)):
		return []
	var prev: Dictionary = {}
	var seen: Dictionary = {from: true}
	var q: Array = [from]
	var guard := 0
	while not q.is_empty() and guard < 4096:
		guard += 1
		var cur: Vector2i = q.pop_front()
		for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
			var nx: Vector2i = cur + d
			if seen.has(nx):
				continue
			if nx == to:
				if not (_cell_passable(nx) or _cell_is_interactable(nx)):
					continue
			elif not _cell_passable(nx):
				continue
			seen[nx] = true
			prev[nx] = cur
			if nx == to:
				var out: Array = []
				var walk: Vector2i = nx
				while prev.has(walk):
					out.push_front(walk)
					walk = prev[walk]
				return out
			q.push_back(nx)
	return []


## 这一格的地形能不能踩上去（不含战斗结算）。全部问 C++。
## ⚠️ 怪物格一律不算可通行：走路撞怪只会得到 blocked（走路不攻击），
## 把怪物当"可通行"会让 BFS 规划出一条走两步就被挡死的路径。
## 想打怪就把怪当**目标**（_cell_is_interactable），寻路会走到它旁边再开打。
func _cell_passable(cell: Vector2i) -> bool:
	var ti: Dictionary = _api.get_tile_info(cell.x, cell.y)
	if ti.is_empty():
		return false
	var t := int(ti.get("type", 1))
	if t == 15:
		return false
	return bool(ti.get("walkable", false))


## 这一格是不是"值得走过去交互"的目标（怪物/商店/NPC/门/楼梯/道具）。
func _cell_is_interactable(cell: Vector2i) -> bool:
	var ti: Dictionary = _api.get_tile_info(cell.x, cell.y)
	if ti.is_empty():
		return false
	var t := int(ti.get("type", 0))
	if t == 0 or t == 1:
		return false
	if t == 15:
		var mon: Dictionary = _api.get_monster_info(cell.x, cell.y)
		return bool(mon.get("can_defeat", false))
	return true


## 找 target 四邻中离 from 最近、且可走的那一格。
func _nearest_adjacent_to(from: Vector2i, target: Vector2i) -> Vector2i:
	var best := Vector2i(-1, -1)
	var best_d := 1 << 30
	for d in [Vector2i(1, 0), Vector2i(-1, 0), Vector2i(0, 1), Vector2i(0, -1)]:
		var c: Vector2i = target + d
		if not _cell_passable(c):
			continue
		var dd: int = absi(c.x - from.x) + absi(c.y - from.y)
		if dd < best_d:
			best_d = dd
			best = c
	return best


## 每帧推进自动行走：空闲时朝路径的下一步发一步。
func _poll_auto_walk() -> void:
	# 浮层打开时冻结自动寻路（不要清除目标，关掉后可从同一格继续）。
	if _craft_overlay_open():
		return
	if _auto_target.x < 0:
		# 没在寻路了 —— 成功态的落点标记该淡出了（失败态自己会淡出）
		if _marker_persist:
			_marker_persist = false
			_marker_dismiss()
		return
	if not _running or _end_screen.is_showing() or _any_panel_open():
		_auto_target = Vector2i(-1, -1)
		_auto_path.clear()
		if _marker_persist:
			_marker_persist = false
			_marker_dismiss()
		return
	if _busy or _input_lock > 0.0:
		return

	var here: Vector2i = _board.player_cell()

	# 核实上一步的结果。⚠️ 不能在同一帧里判断 —— _do_move 是协程，
	# 发出去那一刻玩家坐标还没变，立刻比较会永远得到"没走动"，
	# 于是任何一次寻路都会在 3 帧内被判为卡住而放弃。
	if _auto_issued:
		_auto_issued = false
		if here == _auto_from:
			_auto_stuck += 1
			if _auto_stuck >= 3:
				_auto_stuck = 0
				_auto_target = Vector2i(-1, -1)
				_auto_path.clear()
				_fx.notice("走不过去", _board_center(here) + Vector2(0, -20), MtPalette.DIM, 15)
				return
		else:
			_auto_stuck = 0

	if here == _auto_target:
		_auto_target = Vector2i(-1, -1)
		_auto_path.clear()
		return

	# 目标格是怪物、且已经走到它旁边 → 直接甩尾开打（右键点怪＝走过去打）
	var tgt_info: Dictionary = _api.get_tile_info(_auto_target.x, _auto_target.y)
	var tgt_type := int(tgt_info.get("type", 0))
	if tgt_type == 15:
		var dv: Vector2i = _auto_target - here
		if absi(dv.x) + absi(dv.y) == 1:
			var mon: Dictionary = _api.get_monster_info(_auto_target.x, _auto_target.y)
			_auto_target = Vector2i(-1, -1)
			_auto_path.clear()
			if bool(mon.get("can_defeat", false)):
				_fight_by_tail(_board.player_cell() + dv, mon)
			else:
				_fx.notice("打不过「%s」" % String(mon.get("name", "?")),
					_board_center(here) + Vector2(0, -20), MtPalette.DANGER, 15)
			return

	# 目标格本身走不进去（商店 / NPC / 门），且已经站在它旁边 → 停下并交互。
	# ⚠️ 少了这一段会死循环：走到旁边后 _bfs_path(相邻格 → 目标格) 返回空，
	# _nearest_adjacent_to 又算出"就站在旁边那格"，BFS 起点等于终点也返回空，
	# 于是寻路以为"走不过去"直接放弃 —— 表现为右键商店只会走到旁边干站着。
	if not _cell_passable(_auto_target):
		var dvi: Vector2i = _auto_target - here
		if absi(dvi.x) + absi(dvi.y) == 1:
			_auto_target = Vector2i(-1, -1)
			_auto_path.clear()
			# 统一走 _do_move：C++ 的 try_move 里对「商店 / NPC / 门」都会返回
			# shop_open / npc / door 这些 type（撞上去不移动），和玩家用键盘
			# 朝那格按一下方向键的结果完全一致。
			# ⚠️ 不能用 _do_interact()：interact 读的是 **C++ 侧**的朝向，
			# 而 _board.set_facing() 只改表现层缓存，C++ 还以为朝别处。
			_do_move(dvi)
			return

	if _auto_path.is_empty():
		_rebuild_auto_path()
		if _auto_path.is_empty():
			_auto_target = Vector2i(-1, -1)
			return

	# 路径首步必须与当前位置相邻，否则说明玩家中途手动走偏了 → 重建
	var step: Vector2i = _auto_path[0]
	var d: Vector2i = step - here
	if absi(d.x) + absi(d.y) != 1:
		_rebuild_auto_path()
		if _auto_path.is_empty():
			_auto_target = Vector2i(-1, -1)
			return
		step = _auto_path[0]
		d = step - here

	_auto_path.pop_front()
	# 节奏必须和「按住方向键连走」一致（REPEAT_DELAY），否则自动寻路会明显比手动快，
	# 看起来像瞬移。_input_lock 在这里同时充当"上一格还没走完就别发下一格"的闸门。
	_input_lock = REPEAT_DELAY
	_auto_issued = true
	_auto_from = here
	_do_move(d)


## 动作判定：优先用本层注册的 mt_*（含 WASD），
## 同时兼容 Godot 内置 ui_*（已在 project.godot 里时也能用）。
func _pressed(event: InputEvent, action: String) -> bool:
	if event.is_action_pressed(action):
		return true
	# mt_left <-> ui_left 之类的对应关系
	var alias := ""
	match action:
		"mt_left": alias = "ui_left"
		"mt_right": alias = "ui_right"
		"mt_up": alias = "ui_up"
		"mt_down": alias = "ui_down"
		"mt_confirm": alias = "ui_accept"
		"mt_cancel": alias = "ui_cancel"
		"ui_cancel": alias = "mt_cancel"
		"ui_accept": alias = "mt_confirm"
	if alias.is_empty():
		return false
	return event.is_action_pressed(alias)


## 鼠标处理单独放在 _input()：
## _input 早于 _unhandled_input，能保证「棋盘上的鼠标操作」先于
## DialoguePanel / ShopPanel 等子节点拿到事件，避免互相吞掉。
func _input(event: InputEvent) -> void:
	if not _running:
		return
	if _end_screen.is_showing():
		return
	if _craft_overlay_open():
		# 合成/升阶浮层是模态的：只让落在浮层内的点击交给 GUI（按钮/关闭）；
		# 点外面收起浮层，但绝不穿透到棋盘触发寻路或攻击。
		if event is InputEventMouseButton and (event as InputEventMouseButton).pressed:
			var cmb := event as InputEventMouseButton
			if not _craft_overlay_hit(cmb.position):
				_book.call("_hide_craft")
				get_viewport().set_input_as_handled()
		return
	if not (event is InputEventMouseButton):
		return

	if _realtime_mode:
		var rmb := event as InputEventMouseButton
		if rmb.button_index == MOUSE_BUTTON_LEFT:
			if not rmb.pressed:
				_arena_lmb_down = false
				if _arena != null:
					_arena.call("set_fire_held", false)
				return
			if _any_panel_open() or _craft_overlay_hit(rmb.position):
				return
			if _arena_host != null and _arena_host.get_global_rect().has_point(rmb.position):
				# 点在收起/展开书页按钮上时不触发开火
				if _book_toggle_btn != null and _book_toggle_btn.visible \
						and _book_toggle_btn.get_global_rect().has_point(rmb.position):
					return
				_arena_lmb_down = true
				if _arena != null:
					_arena.call("set_fire_held", true)
				get_viewport().set_input_as_handled()
		elif rmb.button_index == MOUSE_BUTTON_RIGHT and rmb.pressed:
			if _dialogue.is_open():
				_dialogue.close()
				get_viewport().set_input_as_handled()
				return
			if _shop.is_open():
				_shop.close()
				get_viewport().set_input_as_handled()
				return
		return

	if not event.pressed:
		return

	# ★ 第一百七十七改：左右键语义对调（用户要求）
	#
	#   右键点怪物 → 自动寻路走到它旁边 → 持续攻击（走一步打一步）
	#   左键点怪物 → 查看这只怪的信息（左栏怪物信息面板）
	#   右键点空地 → 自动寻路（原样保留）
	#
	#   以前是反的：左键点相邻怪 = 立即攻击；右键点怪 = 只查看不寻路。
	#   用户明确要求「右键点到敌人时，可以走过去一直攻击」，
	#   并确认「左键查看信息」+「探针同步更新」。
	#
	# ★ 第一百七十八改：合成/升阶浮层挪到屏幕中央后落在棋盘上方，
	#   主输入必须**放行**落在浮层上的点击，否则「合成」按钮收不到 ——
	#   实测 2-l-4/5/6 三条断言因按钮点不动而全红。
	if _craft_overlay_hit(event.position):
		return

	if event.button_index == MOUSE_BUTTON_LEFT:
		if _any_panel_open():
			# 面板开着时左键交给面板自己（推进对话 / 选择商品 / 使用道具）
			return
		if _busy:
			get_viewport().set_input_as_handled()
			return
		if _board.get_board_rect().has_point(event.position):
			_do_left_click(event.position)
			get_viewport().set_input_as_handled()
		return

	if event.button_index == MOUSE_BUTTON_RIGHT:
		if _dialogue.is_open():
			_dialogue.close()
			get_viewport().set_input_as_handled()
			return
		if _shop.is_open():
			_shop.close()
			get_viewport().set_input_as_handled()
			return
		if _end_screen.is_showing():
			return
		if _board.get_board_rect().has_point(event.position):
			var cell: Vector2i = _board.global_to_cell(event.position)
			if cell.x >= 0:
				if not _api.get_monster_info(cell.x, cell.y).is_empty():
					# 怪物格：寻路过去自动开打（第一百七十七改）。
					# 到达相邻格后由 _poll_auto_walk 里的「tgt_type == 15」分支
					# 自动触发 _fight_by_tail —— 不需要额外状态位。
					_request_auto_walk(cell)
				else:
					_request_auto_walk(cell)
			get_viewport().set_input_as_handled()
		return


func _unhandled_input(event: InputEvent) -> void:
	if not _running:
		return
	if _end_screen.is_showing():
		return
	if _craft_overlay_open():
		# 暂停期间的键盘输入不驱动游戏；Esc 只收起合成/升阶浮层。
		if event is InputEventKey:
			var ck := event as InputEventKey
			if ck.pressed and not ck.echo and ck.keycode == KEY_ESCAPE:
				_book.call("_hide_craft")
				get_viewport().set_input_as_handled()
		return

	# ---- T：战斗倍速循环 1× → 2× → 3×（实时战斗期间也可切）
	if event is InputEventKey:
		var tk := event as InputEventKey
		if tk.pressed and not tk.echo and tk.keycode == KEY_T:
			_cycle_combat_speed()
			get_viewport().set_input_as_handled()
			return

	# ---- B / Tab / K：开关**书页**（背包乱斗的 6×5 格盘，BOOK_SPEC §7.2）
	#
	# ⚠️ 第五十五轮（task-13）改了绑定，原因记在案：
	#   书页系统早就做好了，但一直绑在 K 上；而 B/Tab 打开的是**旧的扁平背包**。
	#   用户原话（m22551）：「背包乱斗的机制没加进来啊，我不是要背包，背包乱斗
	#   肯定要放东西的界面」—— 他按 B 看到扁平列表，就以为格盘没做。
	#   所以 B/Tab/K 三个键现在**都开书页**，K 留作别名不破坏老习惯。
	#
	# 放在最前面，连 _busy 都不管：战斗中被打的时候正是最想翻书页的时刻。
	# 这里直接判 keycode，因为 input_setup.gd 里没有注册 mt_bag 这类动作
	# （那是 lead 改 project.godot 才有的东西，我用运行时判定就够，不动配置）。
	if event is InputEventKey:
		var bk := event as InputEventKey
		var open_book_key: bool = bk.keycode == KEY_B or bk.keycode == KEY_TAB \
			or bk.keycode == KEY_K
		if bk.pressed and not bk.echo and open_book_key:
			# 第六十六轮：标题画面上书页还是藏着的，按 B 不该有反应
			# （刷新+闪光本身无害，但「按了没反应」比「按了偷偷刷一次」更诚实）。
			if _title_screen:
				return
			if _realtime_mode:
				_toggle_book_collapsed()
				get_viewport().set_input_as_handled()
				return
			if _book_open():
				return
			_open_book()
			get_viewport().set_input_as_handled()
			return

	# ---- M：静音 / 取消静音
	# 放在最前面（跟 B 同级），战斗中被打了也能立刻闭嘴。
	# 只在主控这里判一次 keycode，不注册 input action —— 理由同 B 键。
	if event is InputEventKey:
		var mk := event as InputEventKey
		if mk.pressed and not mk.echo and mk.keycode == KEY_M:
			_toggle_mute()
			get_viewport().set_input_as_handled()
			return
		if mk.pressed and not mk.echo and mk.keycode == KEY_C and not _title_screen:
			if not _dialogue.is_open() and not _shop.is_open() and not _craft_overlay_open():
				_open_memory_archive()
				get_viewport().set_input_as_handled()
				return

	# ---- Esc：游戏中弹出暂停菜单（第六十五轮，用户 m08021 需求 2）
	#
	# 放在 B/Tab/K 之后、方向键之前。菜单开着时不在这里关 ——
	# 菜单自己的 `_input()` 处理 Esc（子页回主菜单、主菜单收起），
	# 两处都关会出现「按一下 Esc 连退两级」。
	if event is InputEventKey:
		var ek := event as InputEventKey
		if ek.pressed and not ek.echo and ek.keycode == KEY_ESCAPE:
			if _menu != null and not bool(_menu.call("is_open")) \
					and not _shop.is_open() and not _dialogue.is_open() \
					and not _end_screen.is_showing():
				_toggle_menu()
				get_viewport().set_input_as_handled()
				return

	# ---- 2.0 即时动作快捷键（冲刺 / 交互 / 自动开火开关）
	if _realtime_mode and not _any_panel_open() and not _title_screen:
		if event is InputEventKey:
			var rk := event as InputEventKey
			if rk.pressed and not rk.echo:
				if rk.keycode == KEY_SPACE or rk.keycode == KEY_SHIFT:
					if _arena != null:
						_arena.call("trigger_dash")
					get_viewport().set_input_as_handled()
					return
				elif rk.keycode == KEY_E:
					if _arena != null:
						_arena.call("trigger_interact")
					get_viewport().set_input_as_handled()
					return
				elif rk.keycode == KEY_F:
					if _arena != null:
						var on: bool = bool(_arena.call("toggle_auto_fire"))
						_fx.notice("自动开火：" + ("开启" if on else "关闭"), _log_anchor(),
							MtPalette.ACCENT if on else MtPalette.DIM, 18)
					get_viewport().set_input_as_handled()
					return
		# 实时模式下移动由 PlayerActor._physics_process 直接采样 WASD/方向键，不走格子步进
		return

	# ---- 方向键：**必须在 _busy 检查之前**
	# 上一格的演出还没结束时按下的方向键不能丢，要进输入缓冲（_try_step 会处理），
	# 否则就是用户说的「点了没反应」。面板打开时不走这一步。
	if not _any_panel_open():
		var ev_dir := Vector2i.ZERO
		if _pressed(event, "mt_left"):
			ev_dir = Vector2i(-1, 0)
		elif _pressed(event, "mt_right"):
			ev_dir = Vector2i(1, 0)
		elif _pressed(event, "mt_up"):
			ev_dir = Vector2i(0, -1)
		elif _pressed(event, "mt_down"):
			ev_dir = Vector2i(0, 1)
		if ev_dir != Vector2i.ZERO:
			_on_dir_pressed(ev_dir)
			get_viewport().set_input_as_handled()
			return

	if _busy:
		return

	# 面板优先吃掉输入
	if _shop.is_open():
		if _pressed(event, "mt_cancel"):
			_shop.close()
			get_viewport().set_input_as_handled()
		return

	if _dialogue.is_open():
		if _pressed(event, "mt_confirm") or _pressed(event, "mt_cancel"):
			_dialogue.advance()
			get_viewport().set_input_as_handled()
		return

	# 第六十轮：这里原本还有一段 `if _bag_open(): return` 的键盘兜底。
	# 扁平 `BagPanel` 删除后 `_bag_open()` 也一起删了（恒 false 的死开关），
	# 兜底成了死代码，一并去掉。现在没有任何面板会走到这个位置还「吃键盘」
	# —— 商店/对话在上面已经 return 了。

	# ---- 移动（方向键 + WASD）
	# ⚠️ 这里**故意不处理**方向键。移动全部由 `_poll_hold_move()` 每帧轮询按键状态驱动。
	#
	# 旧代码在这里也 `_do_move()` 了一次，于是**一按一下走两步**：
	#   1. 按键事件 -> `_unhandled_input` 立刻走一格；
	#   2. 下一帧 `_poll_hold_move` 发现 `dir != _hold_dir`，以为"刚按下"，
	#      又调 `_try_step()` —— 此时 `_busy` 为真，这一步进了输入缓冲，
	#      等动画结束 `_flush_buffer()` 再补一格。
	# 加上按住超过 0.34 秒的连走，一次长按就能走出三格。用户报的
	# "按一下走了3格" 就是这个重复触发 + 缓冲叠加造成的。
	#
	# 事件里的方向键仍然要 `set_input_as_handled()`，否则会被 ui_* 默认动作再吃一遍。

	var ev_dir := Vector2i.ZERO
	if _pressed(event, "mt_left"):
		ev_dir = Vector2i(-1, 0)
	elif _pressed(event, "mt_right"):
		ev_dir = Vector2i(1, 0)
	elif _pressed(event, "mt_up"):
		ev_dir = Vector2i(0, -1)
	elif _pressed(event, "mt_down"):
		ev_dir = Vector2i(0, 1)
	if ev_dir != Vector2i.ZERO:
		get_viewport().set_input_as_handled()
		return

	if _pressed(event, "mt_confirm"):
		_do_interact()
		get_viewport().set_input_as_handled()
		return

	if _pressed(event, "mt_cancel"):
		# 无面板时的 Esc：退出「查看怪物」模式（第五十九轮）——
		# 右键看完某只怪后想收起这块信息，Esc 是最自然的动作。
		# 不在查看模式时仍然无操作（保留给后续菜单）。
		#
		# 退掉查看模式后必须**立刻重画一次**：Esc 不经过 _perform()，
		# 没有 _sync_state() 兜底，否则面板会一直挂着刚才那只怪的旧信息。
		if _monster.is_viewing():
			_monster.clear_view()
			_refresh_monster_panel()
		get_viewport().set_input_as_handled()


# ================================================================ 动作：移动

func _do_move(dir: Vector2i) -> void:
	# 一动手就退出「查看怪物」模式（第五十九轮）：玩家已经决定不看了，
	# 面板该回到「跟着朝向刷新」的本职。放在这里而不是 _try_step()，
	# 是因为 _try_step() 可能只是把这一步塞进输入缓冲、人根本没动。
	_monster.clear_view()

	# 先记下「出发格 / 这步要踩的格子」，必须在调 C++ 之前算，
	# 因为 C++ 结算后玩家位置已经变了，事后再用 _fc() 会指到别的格子。
	var from_cell: Vector2i = _board.player_cell()
	var target_cell: Vector2i = from_cell + dir

	# 只转向，**不要**用 turn_facing()：turn_facing 会把绘制坐标
	# 硬钉回「当前格中心」，而 set_player_cell() 已经把 _player_cell
	# 更新成新格了 —— 如果上一步的位移补间还在跑，这一钉就等于
	# 把角色从半路瞬移到格子中心（实测一帧跳 39.5px），连走时看着就是抽动。
	_board.set_facing(dir)

	# 注意：**走路不会攻击**。撞到怪物时 C++ 会返回 blocked，
	# 玩家停在原地。要攻击必须用鼠标左键点那只怪物（见 _do_mouse_attack）。
	var r: Dictionary = _api.try_move(dir.x, dir.y)
	await _perform(r, {"from": from_cell, "target": target_cell})


# ================================================================ 甩尾战斗

## 甩尾上限：保证一定能打完（正常 3~6 下，10 层怪也不会超）。
const MAX_SWINGS := 40


## 站在原地面向怪物连续甩尾，直到打死才走进去（需求 1 + 需求 2）。
## 每一刀的伤害/反击都由 C++ 的 combat_strike() 结算，本函数只负责演出节奏。
func _fight_by_tail(monster_cell: Vector2i, mon: Dictionary) -> void:
	# 开打＝玩家真的动手了，退出「查看怪物」模式（第五十九轮）。
	# 否则这只怪被打死后，面板还驻留着它的旧信息（血量是不会自己变的，
	# MonsterPanel 只是渲染一次快照），看起来像「打完了面板没反应」。
	_monster.clear_view()
	_busy = true

	var facing: Vector2i = monster_cell - _board.player_cell()
	# ★ 第一百七十九改：**必须同时把 C++ 侧的朝向也改到这里**。
	#
	#   `begin_combat()` 取目标的顺序是「先看 m_px+m_fx, m_py+m_fy，
	#   没有才四向扫描」。如果只改表现层 `_board.turn_facing()`，
	#   C++ 的 m_fx/m_fy 还停在上一次移动的方向上 —— 玩家站在两只怪中间、
	#   点左边那只，而 m_fx 恰好指向右边时，会**打错成右边那只**。
	#   用户反馈的「攻击前面这个，后面那个却消失了」就是这个。
	#
	#   放在这里而不是各个调用方：`_fight_by_tail` 是唯一的开战入口
	#   （左键/右键/自动寻路都走它），放这一处就不存在「某个调用方忘了同步」。
	_api.face_to(facing.x, facing.y)
	_board.turn_facing(facing)

	# ---- 1) 进入战斗（打不过会在这里被拦下，玩家不动）
	var begin: Dictionary = _api.begin_combat()
	var btype := String(begin.get("type", "none"))

	if btype == "combat_lose":
		_feed_logs(begin)
		await _play_combat_lose(begin, {"target": monster_cell})
		_busy = false
		_sync_state(begin)
		return

	if btype != "combat_begin":
		# C++ 判定不能打（比如已结束），退回普通移动逻辑
		_busy = false
		_sync_state(begin)
		return

	var mon_name := String(begin.get("monster", {}).get("name", "敌人"))
	# 进入实时交战：普通怪切 battle，Boss 切 boss；结束/死亡后再回本章探索曲。
	_combat_music_active = true
	_combat_is_boss = bool(begin.get("monster", {}).get("is_boss", mon.get("is_boss", false)))
	_sync_bgm()

	# 开战横幅（放在棋盘上方中央，不要压住怪物区域）
	# ⚠️ 纵向坐标必须按视口比例算：这里曾经写死 Vector2(480, 150)，
	# 那是 960×720 时代的坐标 —— 在 2400×1350 下 150 会顶到顶栏、
	# 而 480 更是直接把横幅甩到画面左侧（center_banner_at 只用 y，x 无害，
	# 但同一个 480 出现在商店 notice 里就是「飘字飞到人物面板」的真 bug）。
	_fx.center_banner_at("对战  %s" % mon_name,
		Vector2(0, get_viewport_rect().size.y * 0.11), MtPalette.DANGER, 26)
	await _wait(0.22)

	# ---- 2) 实时战斗循环（第一百七十二改）----
	#
	#   旧版是「await 每一刀」的假实时：每刀之间固定等 0.09 秒，
	#   速度完全由演出代码写死。现在改成真正由时间驱动的实时：
	#   双方各按 1/speed 的节奏出手，本循环只负责把 C++ 结算出的事件演出来。
	#
	#   ⚠️ 循环退出条件必须是「C++ 说战斗结束了」，
	#   不能用固定次数 —— 速度低时可能要打很久，速度高时几帧就结束。
	var center: Vector2 = _board_center(monster_cell)
	var mon_max_hp := int(begin.get("monster_max_hp", 1))
	var elapsed := 0.0
	const MAX_COMBAT_SECONDS := 45.0   # 兜底，防止异常情况死循环
	var swing_i := 0
	var combat_over := false
	var delta_prev := 1.0 / 60.0

	while elapsed < MAX_COMBAT_SECONDS:
		# ★ 用**真实经过时间**作为 delta，而不是写死 1/60。
		#   headless 下 create_timer 精度很差（实测一帧 30~80ms），
		#   写死 1/60 会让「战斗时间」比真实时间慢好几倍 ——
		#   表现为探针等 15 秒、战斗其实只推进了 4 秒，永远打不完。
		var t0 := Time.get_ticks_msec()
		# 倍速只放大实时战斗的时间步：结果仍完全由 C++ 书页/属性结算决定，
		# 玩家不能也不会在战斗中插入手动喝药/技能。三档只改变等待时长。
		var speed_now: float = combat_speed()
		var events: Array = _api.combat_tick(delta_prev * speed_now)
		var spent := float(Time.get_ticks_msec() - t0) / 1000.0

		if events.is_empty():
			await _wait(1.0 / 60.0)
			var real_now := Time.get_ticks_msec()
			delta_prev = maxf(0.001, float(real_now - t0) / 1000.0)
			elapsed += delta_prev * speed_now
			continue

		# 有事件：按真实耗时累加，避免漏计时
		elapsed += maxf(0.001, spent) * speed_now
		delta_prev = maxf(0.001, spent)

		for ev in events:
			var kind := String(ev.get("kind", ""))
			match kind:
				"player_hit":
					var my_dmg := int(ev.get("dmg", 0))
					var mon_hp := int(ev.get("monster_hp", 0))
					_fx.set_enemy_hp_bar(center + Vector2(0, -38), mon_hp, mon_max_hp, mon_name)
					_board.play_attack(facing, 0.85 + 0.15 * float(swing_i % 3) * 0.2)
					_board.play_swing(facing, swing_i)
					_board.shake(4.5, 0.14)
					_board.flash_cell(monster_cell)
					_fx.damage_number(my_dmg, center)
					swing_i += 1
				"player_miss":
					# 打空：只播挥击动画，不弹伤害数字。
					# ⚠️ damage_number(amount, pos) 只有 **2 个参数**，
					#   而且 amount<=0 时直接 return —— 传 3 个参数会抛
					#   "Expected 2 argument(s)" 并中断整个战斗协程，
					#   表现为打空一次后战斗永远卡住（本轮踩过）。
					_board.play_attack(facing, 0.85)
					swing_i += 1
				"enemy_hit":
					var enemy_dmg := int(ev.get("dmg", 0))
					# 逐击实时同步：combat_tick 的 enemy_hit 事件自带本刀结算后的
					# 玩家 HP（字段 hp）。在演出这一刀的同帧就刷新左栏血条/数值，
					# 不能等整个实时战斗循环结束、end_combat 返回后才统一结算。
					_apply_live_hp(int(ev.get("hp", _last_stats.get("hp", 0))))
					if enemy_dmg > 0:
						_board.hit_recoil(facing)
						_board.shake(2.5, 0.10)
						var pc: Vector2 = _player_center()
						_fx.player_damage_number(enemy_dmg, pc)
				"enemy_miss":
					pass
				"kill", "player_died":
					# 战斗分出胜负：立刻跳出循环。
					# ⚠️ 这里必须真的 break —— 只靠 elapsed 上限会让循环
					#   空转到 45 秒，探针（等 _busy 12 秒）就会全部超时失败。
					combat_over = true

		if combat_over:
			break
		await _wait(1.0 / 60.0)

	# 清掉血条
	_fx.clear_enemy_hp_bar()
	# 战斗结束先收走残留的伤害飘字，经验/金币从空位置弹出，不和上一刀叠字。
	_fx.clear_damage_numbers()

	# ---- 3) 收尾：怪物已死则由 C++ 清格并让玩家走进去
	var fin: Dictionary = _api.end_combat()
	var ftype := String(fin.get("type", "none"))
	if ftype == "combat":
		# 用 C++ 权威返回的"被清空格子"来收尾，而不是用点击时的旧坐标。
		# 否则怪物若在战斗中移动过，就会刷错格子、留下幽灵。
		var cleared := monster_cell
		if fin.has("cleared_x") and fin.has("cleared_y"):
			cleared = Vector2i(int(fin.get("cleared_x", monster_cell.x)),
				int(fin.get("cleared_y", monster_cell.y)))

		# 怪物死亡特效
		_board.play_vanish(cleared, "kill")
		await _wait(0.18)
		_board.refresh_tile(cleared)
		# 点击坐标和被清空格不同时，两个都刷一遍（防御性）
		if cleared != monster_cell:
			_board.refresh_tile(monster_cell)

		var exp_gain := int(fin.get("exp_gain", 0))
		var gold_gain := int(fin.get("gold_gain", 0))
		if exp_gain > 0:
			_fx.gain_number("exp +", exp_gain, center + Vector2(-26, 16), MtPalette.EXP_COLOR)
		if gold_gain > 0:
			_fx.gain_number("gold +", gold_gain, center + Vector2(26, 16), MtPalette.GOLD)

		# 玩家走进怪物原来的格子
		_board.set_player_cell(cleared, true)
		await _wait(0.12)
		_feed_logs(fin)
		_apply_stats(fin, fin.get("stats", {}))
	elif ftype == "game_over":
		_feed_logs(fin)
		await _play_game_over(fin)

	_check_level_up()

	# 注：怪物回合由 _poll_monster_turn 按固定节奏推进，不在这里触发

	_busy = false

	# 结局判定一律问 C++
	if _running:
		if _api.is_victory() and not _end_screen.is_showing():
			_show_end("victory")
		elif _api.is_game_over() and not _end_screen.is_showing():
			_show_end("dead")
	# 战斗结束/结算画面不再占用战斗曲：活着回到本章探索，结局曲由 _show_end 锁定。
	_combat_music_active = false
	_combat_is_boss = false
	if _running and not _end_screen.is_showing():
		_sync_bgm()


# ================================================================ 动作：交互

func _do_interact() -> void:
	# 交互＝玩家真的动手了，退出「查看怪物」模式（第五十九轮）
	_monster.clear_view()
	var from_cell: Vector2i = _board.player_cell()
	var target_cell: Vector2i = from_cell + _facing_of_api()
	var r: Dictionary = _api.interact()
	await _perform(r, {"from": from_cell, "target": target_cell})


# ================================================================ 动作：鼠标

## 左键点了某个格子：
##   - 点到怪物，且该怪物就在玩家相邻格 -> 朝它攻击（走 try_move 的完整战斗流程）
##   - 点到其他格子 -> 无操作（不自动寻路，避免误触走位）
##
## ⚠️ 第一百七十七改之后：**这个函数不再由左键调用**。
##    左键改成「查看信息」，攻击走「右键点怪 → 寻路 → 自动开打」。
##    函数本身保留（没有外部调用者，但语义仍然正确），
##    方便将来加「邻近点一下直接打」的快捷操作。
##
## 左键点了棋盘：查看该格信息（第一百七十七改）。
##
## 左右键语义对调后，左键不再攻击，统一走「查看」：
##   · 怪物格 → 左栏怪物信息面板进入查看模式（原 _do_mouse_inspect）
##   · 其它格 → 飘一个名字提示（原 _do_mouse_inspect 的非怪物分支）
func _do_left_click(global_pos: Vector2) -> void:
	_do_mouse_inspect(global_pos)


func _do_mouse_attack(global_pos: Vector2) -> void:
	var cell: Vector2i = _board.global_to_cell(global_pos)
	if cell.x < 0:
		return

	# 该格有没有怪物？只问 C++，不自己算
	var mon: Dictionary = _api.get_monster_info(cell.x, cell.y)
	if mon.is_empty():
		return                      # 不是怪物：左键不做事

	var player: Vector2i = _board.player_cell()
	var delta: Vector2i = cell - player
	# 只处理四向相邻（不允许斜着或隔空打）
	if absi(delta.x) + absi(delta.y) != 1:
		_fx.notice("走近一点再攻击", _board_center(cell) + Vector2(0, -6), MtPalette.DIM, 14)
		return

	# ★ 转向必须同时改 C++ 的朝向，不能只转画面。
	# `begin_combat()` 取目标是「先看面前，再四向扫描」，而 m_fx/m_fy 还停在
	# 上一次键盘移动的方向上 —— 面前恰好有另一只怪时就会打错目标
	# （第五十五轮两只哨兵相邻时稳定复现：点 (8,1) 打了 (9,2)）。
	_api.face_to(delta.x, delta.y)
	_board.turn_facing(delta)
	await _fight_by_tail(cell, mon)


## 点了某个格子：查看该格怪物详情（不消耗任何东西、不移动）。
## 第一百七十七改后由**左键**调用（原来由右键调用）。
func _do_mouse_inspect(global_pos: Vector2) -> void:
	var cell: Vector2i = _board.global_to_cell(global_pos)
	if cell.x < 0:
		return

	var mon: Dictionary = _api.get_monster_info(cell.x, cell.y)
	if mon.is_empty():
		# 不是怪物：显示该格是什么（道具/门/楼梯等，名字由 C++ 给）
		var ti: Dictionary = _api.get_tile_info(cell.x, cell.y)
		var tname := String(ti.get("name", ""))
		if not tname.is_empty():
			_fx.notice(tname, _board_center(cell) + Vector2(0, -6), MtPalette.ACCENT, 15)
		return

	# 怪物信息面板（全部数值来自 C++，表现层不推算）
	#
	# 第五十九轮（用户 m02142「右键查看的怪物信息显示在图1标注处」）：
	# 以前这里调 `_dialogue.show_monster_info(...)` 弹一个**居中的对话面板**，
	# 挡在棋盘正中间；用户要求改成显示在**左栏「怪物信息」面板**里
	# （就是 HeroPanel 下面那块，平时跟着朝向自动刷新的常驻面板）。
	#
	# 于是给它加了「查看模式」：右键点哪只就驻留显示哪只，不被「朝向变了」
	# 冲掉 —— 否则右键看完、顺手按方向键，面板立刻变回「前方没有怪物」。
	# 退出条件是玩家**真的动了手**（走 / 打 / 交互 / Esc），见各动作入口的
	# `_monster.clear_view()`，以及 `_refresh_monster_panel()` 里对
	# 「那只怪还在不在」的校验。
	_monster.show_monster_view(mon, cell)


# ================================================================ 动作：商店购买

func _on_shop_item_bought(index: int) -> void:
	var r: Dictionary = _api.buy_shop_item(index)
	var t := String(r.get("type", "none"))

	if t == "shop_fail":
		_shop.toast("金币不足", MtPalette.DANGER)
		_board.shake(3.0, 0.14)
	elif t == "shop_buy":
		_shop.toast("购买成功：%s" % String(r.get("item_name", "")), MtPalette.SAFE)

	_feed_logs(r)
	_apply_stats(r, r.get("stats", {}))
	_shop.refresh_stats(_stats_now())
	# 第六十轮（用户需求）：「包括购买的」—— 买到的东西是直接进背包的
	# （C++ 侧 `buy_shop_item` 走 `bag_add()`），所以在这里立刻把账本推给
	# 常驻右栏的道具袋，别让玩家关掉商店、再按一次 B 才看到新东西。
	# 买失败（金币不足 / 背包已满）时也调一次是无害的：账本没变，刷新是幂等的。
	_refresh_bag_panels()
	if _realtime_mode and _arena != null:
		_arena.call("refresh_book_loadout")

	if _shop.is_open():
		var shop_info: Dictionary = _api.get_shop_info()
		if not bool(shop_info.get("open", true)):
			_shop.close()
		else:
			# 货架是**无限库存**（经典魔塔商店：同一件可以反复买），
			# 所以买完不需要把卡片变空位 —— 只是金币变了，
			# 把最新货架推回去让面板上的金币数/刷新按钮保持一致。
			_shop.apply_shop_info(shop_info)


## 花金币刷新上架（契约 §7 refresh_shop）。判定全在 C++：这里只演出结果。
func _on_shop_refresh() -> void:
	var r: Dictionary = _api.refresh_shop()
	var t := String(r.get("type", "none"))

	if t == "shop_refresh":
		_shop.toast("已刷新 · 花费 %d 金" % _shop.refresh_cost(), MtPalette.ACCENT)
		_sfx("sfx_shop", 1.12)
		if _shop.is_open():
			_shop.apply_shop_info(r.get("shop", {}))
	elif t == "shop_fail":
		_shop.toast("金币不足，刷新要 %d 金" % _shop.refresh_cost(), MtPalette.DANGER)
		_sfx("sfx_locked", 1.08, -2.0)
		_board.shake(3.0, 0.14)

	_feed_logs(r)
	_apply_stats(r, r.get("stats", {}))
	if _shop.is_open():
		_shop.refresh_stats(_stats_now())


# ================================================================ 音频

## 播一个音效。**所有音频调用都从这里走** —— 集中一处的好处是：
## ① `_audio` 为 null、资源缺失、音量设为 0 时，一行都不用改；
## ② 想知道「哪些动作有声音」只需要看这一个函数被谁调用。
func _sfx(key: String, pitch: float = 1.0, db_offset: float = 0.0) -> void:
	if _audio == null:
		return
	_audio.play_sfx(key, pitch, db_offset)


## 按当前场景同步 BGM：标题主题 / 商店 / 普通战斗 / Boss 战 / 本章探索。
## 优先级从高到低：标题与结局由各自入口锁定；之后是商店、交战、探索。
## 同一首正在播时 AudioManager 内部直接返回（不重头开始）。
func _sync_bgm() -> void:
	if _audio == null:
		return
	if _title_screen:
		_audio.play_bgm("title", 0.4)
		return
	if _api == null:
		return
	if _end_screen != null and _end_screen.is_showing():
		return
	if _shop != null and _shop.is_open():
		_audio.play_bgm("shop", 0.28)
		return
	if _combat_music_active:
		_audio.play_bgm("boss" if _combat_is_boss else "battle", 0.22)
		return
	var info: Dictionary = _api.get_level_info()
	var chapter := int(info.get("chapter", 1))
	_audio.play_bgm(_audio.explore_bgm_for_chapter(chapter), 0.45)


## 把当前章节号推给棋盘/水光层：六章的地面、墙体与机关配色随之切换。
func _apply_chapter_visual() -> void:
	if _api == null:
		return
	var info: Dictionary = _api.get_level_info()
	var ch := int(info.get("chapter", 1))
	if _board != null and _board.has_method("set_chapter"):
		_board.set_chapter(ch)
	if _water != null and _water.has_method("set_chapter"):
		_water.set_chapter(ch)


## M 键：静音 / 取消静音。
##
## 只切「能不能听见」，不切「播不播」：静音时 BGM 继续走，
## 取消静音后接的是当前这一小节，而不是从头开始。
## 如果静音时把 BGM stop 掉，来回按两次 M 就会把曲子打断重来 ——
## 那不是玩家按下静音时期待的行为。
func _toggle_mute() -> void:
	if _audio == null:
		return
	_muted = not _muted
	_audio.set_enabled(not _muted)
	_log_raw("音效已关闭（再按 M 打开）" if _muted else "音效已打开")
	if not _muted:
		_sync_bgm()


## Phase5：C 键打开《潮汐手札》记忆残片档案（只读 C++ get_memory_fragments，不复制解锁规则）。
func _open_memory_archive() -> void:
	if _api == null or not _api.has_method("get_memory_fragments"):
		return
	var data: Dictionary = _api.get_memory_fragments()
	if data.is_empty():
		return
	var lines: Array = []
	lines.append("记忆残片  %d / 6    深渊契约  %d / 3 层    净化圣印：%s" % [
		int(data.get("clues", 0)), int(data.get("abyss_contract", 0)),
		"已持有" if bool(data.get("purify_sigil", false)) else "未持有"])
	lines.append("")
	for e in data.get("entries", []):
		var ed: Dictionary = e
		if bool(ed.get("unlocked", false)):
			lines.append("【%d】%s\n%s" % [int(ed.get("index", 0)), String(ed.get("title", "")), String(ed.get("text", ""))])
		else:
			lines.append("【%d】？？？  —— 尚未寻回的记忆残片" % int(ed.get("index", 0)))
		lines.append("")
	lines.append("（点击对话或按 Enter 关闭回忆 · 再次按 C 可随时翻阅）")
	_dialogue.show_dialogue("\n".join(lines), "潮汐手札")


## 脚步声：加最小间隔 + 轻微随机音高。
##
## 为什么要有间隔：`_play_move()` 的 `STEP_ANIM_WAIT` 是 0.02 秒，
## 连走时会以 20Hz 触发 —— 一帧内走两格（补间追赶）就会把两个脚步声
## 叠在同一帧，听感变成「噗」的一声爆音。给 0.09 秒间隔（≈11Hz）后，
## 连走的步频听起来仍然连贯，但不会叠。
##
## 为什么音高要随机：同一个采样连播 5 次是「机器在打点」。
## ±6% 的随机（约 ±100 音分）听起来像真的在走，又不会走调。
func _sfx_step() -> void:
	var now := Time.get_ticks_msec() / 1000.0
	if _last_step_t >= 0.0 and now - _last_step_t < 0.09:
		return
	_last_step_t = now
	_sfx("sfx_step", randf_range(0.94, 1.06), -3.0)


# ================================================================ 演出编排核心

## 按 ActionResult.type 分派演出（契约 §8）。
## **不做任何规则判断**：只读 type 与 C++ 已算好的数值。
##
## ctx 由调用方在「调 C++ 之前」算好并传入：
##   ctx.from   = 动作发起时玩家所在格
##   ctx.target = 这步要结算的格子（通常 = from + 朝向）
## 这两个值不能在这里用 _pc()/_fc() 现算——C++ 结算后位置已经变了，
## 现算会把消失动画/格子刷新打到错误的格子上。
func _perform(r: Dictionary, ctx: Dictionary = {}) -> void:
	_busy = true
	var t := String(r.get("type", "none"))

	_feed_logs(r)

	match t:
		"none":
			pass

		"blocked":
			await _play_blocked(r)

		"move":
			await _play_move(r)

		"combat":
			await _play_combat(r, ctx)
		"combat_lose":
			await _play_combat_lose(r, ctx)

		"pickup":
			await _play_pickup(r, ctx)

		# ★ 第一百零二改：**宝箱**（第十一轮新增的地块）。
		#
		#   漏掉这两个分支的后果就是用户报的「东西捡了、图标还在」：
		#   落进 `_: pass` → 不 refresh_tile → 画面停在旧贴图，
		#   而 C++ 那边格子已经是空地了。
		#
		#   ⚠️ 新增 action type 必须**两处都加**：
		#     · `GameApi.ACTION_TYPES` 白名单（否则 type 被改写成 none）
		#     · 这里的分派表（否则 pass，画面不动）
		"chest":
			await _play_chest(r, ctx)

		# ★ 第一百零二改：**暗墙**撞开。玩家**不移动** ——
		#   C++ 的 `secret_wall` 分支明确写了「撞开当回合停在原地」，
		#   表现层跟着走进去会造成"穿墙而过"的错觉。
		"secret_wall":
			await _play_secret_wall(r, ctx)
		"mechanism":
			await _play_mechanism(r)

		# ---- 背包（BAG_SPEC §4）：地图上捡道具不再立刻生效，而是进背包
		"bag_moved":
			await _play_bag_moved(r, ctx)

		# 背包满了：**不是失败动作** —— 玩家没动、格子没消耗，
		# 只是原地提示（BAG_SPEC §3 的注）。所以这里不移动、不刷格子。
		"bag_full":
			await _play_bag_full(r, ctx)

		"door":
			await _play_door(r, ctx)

		"door_locked":
			await _play_door_locked(r, ctx)

		"stairs":
			await _play_stairs(r)

		"npc":
			await _play_npc(r)

		"shop_open":
			await _play_shop_open(r)

		"shop_fail":
			pass   # 由 _on_shop_item_bought 处理

		"shop_buy":
			pass   # 由 _on_shop_item_bought 处理

		# 背包槽级动作（use_item / drop_item）已经没有面板会发起了 ——
		# 旧的扁平 BagPanel（以及它的 `_on_bag_item_*` 回调）第六十轮已删除。
		# 但 C++ 的 `use_item` / `drop_item` 接口仍在（BAG_SPEC §2 的契约没变），
		# 所以这里保留这三个 type 的空分支：万一从别处（存档迁移脚本、
		# 以后的快捷栏）漏进来，_perform 也不会因为「没见过的 type」掉进 default。
		"bag_used", "bag_fail", "bag_dropped":
			pass

		"victory":
			await _play_victory(r)

		"game_over":
			await _play_game_over(r)

		_:
			pass

	# 动作完成后的统一同步（stats 可能已在分支里应用，这里再兜底一次）
	_sync_state(r)

	# 契约 §8 注意：升级不单独占 type，比对 level 变化即可演出
	_check_level_up()

	# 注：怪物回合不在这里触发 —— 怪物按自己的节奏行动（见 _poll_monster_turn）

	# 结局判定一律问 C++
	if _running:
		if _api.is_victory() and not _end_screen.is_showing():
			_show_end("victory")
		elif _api.is_game_over() and not _end_screen.is_showing():
			_show_end("dead")

	_busy = false
	# 演出结束：如果刚才有被挡下的按键，立刻补走一步（输入缓冲）。
	# 这就是"连点 5 次却只走 4 格"的修复点 —— 旧代码把挡下的按键直接丢了。
	if _running and not _end_screen.is_showing():
		_flush_buffer()


# ================================================================ 怪物回合

## 推进一个怪物回合并演出：走到新位置的怪物平移过去，攻击的怪物扑一下玩家。
## 所有判定（能否走、打多少血、玩家死没死）都由 C++ 决定，这里只负责演。
func _play_monster_turn() -> void:
	if not _running or _end_screen.is_showing():
		return
	if _api.is_game_over() or _api.is_victory():
		return
	# 战斗中不进行怪物回合（逐回合战斗内部已经处理了反击）
	if _api.is_in_combat():
		return

	var res: Dictionary = _api.monster_turn()
	var events: Array = res.get("events", [])
	if events.is_empty():
		return
	# 被查看的怪移动后继续跟随它：move 事件带旧格 → 新格；只认「从当前查看格
	# 出发」的那一条，不跟随随后把它旧格填上的另一只怪。
	_follow_monster_view_for_moves(events)

	# 先把所有"移动"事件一次性应用，避免动画互相打断
	for ev in events:
		if String(ev.get("kind", "")) != "move":
			continue
		var fx := int(ev.get("from_x", -1))
		var fy := int(ev.get("from_y", -1))
		if fx >= 0:
			_board.refresh_tile(Vector2i(fx, fy))
		var nx := int(ev.get("x", -1))
		var ny := int(ev.get("y", -1))
		if nx >= 0:
			_board.refresh_tile(Vector2i(nx, ny))

	# 再播攻击反馈
	for ev in events:
		if String(ev.get("kind", "")) != "attack":
			continue
		var dmg := int(ev.get("damage", 0))
		var cell := Vector2i(int(ev.get("x", 0)), int(ev.get("y", 0)))
		var center: Vector2 = _board_center(cell)
		_board.shake(3.5, 0.14)
		if dmg > 0:
			var pc: Vector2 = _player_center()
			_fx.player_damage_number(dmg, pc + Vector2(0, -10))
			# 朝向这只怪物，让玩家看起来是被打到的
			var d: Vector2i = cell - _board.player_cell()
			if absi(d.x) + absi(d.y) == 1:
				_board.turn_facing(d)
		_fx.notice("%s 攻击" % String(ev.get("name", "怪物")),
			center + Vector2(0, -4), MtPalette.DANGER, 13)

	# 日志
	var lines: Array = res.get("log", [])
	if not lines.is_empty():
		_log.append_lines(lines)

	_sync_state({})
	await _wait(0.06)


# ---------------------------------------------------------------- 各类型演出

func _play_blocked(r: Dictionary = {}) -> void:
	# 撞墙：**完全不动**（只做原地挤压反馈）。
	# 旧版这里调 play_lunge() 会把人物往墙里推 0.32 格再弹回，
	# 墙是实心的 → 看起来在墙里摆动，往下走还会穿进下面那格。
	# 用户原话：「遇到墙时，那就是不能动了」。
	_board.play_bump()
	# 撞墙音 —— 低沉的闷响。不给随机音高：撞墙应该是「每次一样」的确定反馈，
	# 随机化反而像脚步。
	if String(r.get("blocked_by", "")) == "monster":
		_sfx("sfx_blocked", 1.0, -4.0)
	else:
		_sfx("sfx_blocked", 1.0, -6.0)

	# 被怪物挡住时给个明确提示：要攻击得用鼠标左键点它
	if String(r.get("blocked_by", "")) == "monster":
		var cell: Vector2i = _board.player_cell() + _facing_of_api()
		var mon: Dictionary = _api.get_monster_info(cell.x, cell.y)
		var mname := String(mon.get("name", "怪物"))
		_fx.notice("右键点「%s」自动战斗" % mname,
			_board_center(cell) + Vector2(0, -6), MtPalette.ACCENT, 14)

	await _wait(BLOCKED_ANIM_WAIT)
	_board.turn_facing(_facing_of_api())


func _play_move(r: Dictionary) -> void:
	# 契约：附加字段 from / to (Vector2i)
	var to: Variant = r.get("to", null)
	var cell: Vector2i
	if typeof(to) == TYPE_VECTOR2I:
		cell = to
	elif typeof(to) == TYPE_VECTOR2:
		cell = Vector2i(int(to.x), int(to.y))
	else:
		cell = _pc()

	_board.set_facing(_facing_of_api())
	_board.set_player_cell(cell, true)
	_sfx_step()
	# ⚠️ 这里必须等满位移补间（board_view.gd 的 MOVE_DUR = 0.16 秒）。
	# 原来只等 0.09 秒，于是每走一格、补间才跑到一半 _busy 就解除了，
	# 玩家立刻触发下一步 → 上一步的补间被打断在半路（只有加速段没有减速段），
	# 速度曲线变成「加速→截断→加速」的锯齿，看起来就是人物在抽动。
	await _wait(STEP_ANIM_WAIT)


## 六章机关：开关切换后整盘重绘（门/潮汐路可通行性改变），并在玩家头顶给状态提示。
func _play_mechanism(r: Dictionary) -> void:
	var to_v: Variant = r.get("to", null)
	var to_cell := _pc()
	if typeof(to_v) == TYPE_VECTOR2I:
		to_cell = to_v
	elif typeof(to_v) == TYPE_VECTOR2:
		to_cell = Vector2i(int(to_v.x), int(to_v.y))
	_board.set_facing(_facing_of_api())
	_board.set_player_cell(to_cell, true)
	_board.refresh_all()
	var kind := String(r.get("mechanism", ""))
	var msg := ""
	var col: Color = MtPalette.ACCENT
	if kind == "coral":
		var is_a := String(r.get("channel", "a")) == "a"
		var now_open := bool(r.get("open", false))
		msg = "%s珊瑚门 · %s" % ["赤" if is_a else "蓝", "开启" if now_open else "闭合"]
		col = Color(1.0, 0.58, 0.52) if is_a else Color(0.62, 0.76, 1.0)
		_sfx("sfx_door", 1.22 if is_a else 1.08, -2.0)
	elif kind == "tide":
		var high := bool(r.get("tide_high", false))
		msg = "涨潮 · 水道接通 / 岩桥淹没" if high else "退潮 · 岩桥露出 / 水道断流"
		col = Color(0.56, 0.78, 1.0) if high else Color(1.0, 0.76, 0.45)
		_sfx("sfx_stairs", 1.18 if high else 0.86, -3.0)
	else:
		var sup := String(r.get("support", "bone"))
		msg = {"iron": "铁骨碑已拆除 · 敌方防御强化解除",
			"fury": "狂潮碑已拆除 · 敌方攻速强化解除",
			"revive": "复苏碑已拆除 · 敌方恢复支援解除"}.get(sup, "骨碑已拆除")
		col = MtPalette.GOLD
		_sfx("sfx_kill", 1.28, -3.0)
	if not msg.is_empty():
		_fx.notice(msg, _board_center(to_cell) + Vector2(0, -52), col, 18)
	await _wait(0.20)


func _play_combat(r: Dictionary, ctx: Dictionary = {}) -> void:
	var damage := int(r.get("damage_taken", 0))
	var exp_gain := int(r.get("exp_gain", 0))
	var gold_gain := int(r.get("gold_gain", 0))
	var killed := bool(r.get("killed", false))

	# 怪物所在的格子 = 动作发起时玩家面前那格。
	# **必须用 ctx**：C++ 击杀后已经把玩家挪进去了，事后再算 _fc() 会指错格。
	var monster_cell: Vector2i = _ctx_target(ctx)

	# 1) 攻击动画：蓄力 -> 突进 -> 命中顿帧 -> 回位（需求 4）
	var facing: Vector2i = _facing_of_api()
	_board.play_attack(facing)
	# 突进命中约在 0.13s 处，这里等它到位再放命中特效，
	# 打击感来自"动画到位"和"特效/屏震"同时发生。
	await _wait(0.13)

	# 2) 命中反馈：屏震 + 怪物闪白 + 伤害飘字
	_board.shake(7.0, 0.24)
	_board.flash_cell(monster_cell)
	# 命中音与「动画到位」同时发生 —— 打击感来自视听同步，不是音量大。
	# 每次攻击加 ±4% 随机音高，连砍 5 刀才不会像单个采样在循环。
	_sfx("sfx_hit", randf_range(0.96, 1.04))

	var center: Vector2 = _board_center(monster_cell)
	_fx.damage_number(damage, center + Vector2(0, -8))
	if exp_gain > 0:
		_fx.gain_number("exp +", exp_gain, center + Vector2(-26, 16), MtPalette.EXP_COLOR)
	if gold_gain > 0:
		_fx.gain_number("gold +", gold_gain, center + Vector2(26, 16), MtPalette.GOLD)

	# 3) 怪物反击：玩家被顶一下 + 屏震（体现"损失了 HP"）
	if damage > 0:
		await _wait(0.06)
		_board.hit_recoil(facing)
		_board.shake(3.0, 0.12)
		# 受伤音比命中音低一档 —— 两刀之间如果同音量，听不出「谁打谁」。
		_sfx("sfx_hurt", 1.0, -2.0)

	await _wait(0.20)

	# 4) 击杀：怪物先消失，再让玩家走进去，最后把该格刷成空地
	if killed:
		_sfx("sfx_kill")
		_board.play_vanish(monster_cell, "kill")
		await _wait(0.16)
		_board.refresh_tile(monster_cell)
		_board.set_player_cell(monster_cell, true)
		await _wait(0.12)

	_apply_stats(r, r.get("stats", {}))


func _play_combat_lose(r: Dictionary, ctx: Dictionary = {}) -> void:
	var monster: Dictionary = r.get("monster", {})
	var target_cell: Vector2i = _ctx_target(ctx)
	var center: Vector2 = _board_center(target_cell)

	# 契约 §8：combat_lose **不执行**，主角不动、血量不变。
	_board.shake(4.0, 0.18)
	_sfx("sfx_combat_lose")
	_fx.notice("无法战胜", center + Vector2(0, -10), MtPalette.DANGER, 20)

	var mname := String(monster.get("name", ""))
	if not mname.is_empty():
		_fx.notice(mname, center + Vector2(0, 18), MtPalette.DIM, 14)

	await _wait(0.30)
	# 原地转身，清掉可能残留的位移
	_board.turn_facing(_facing_of_api())


## 宝箱：格子开箱 → 刷新成空地 → 玩家走进去 → 飘出奖励名。
##
## 与 `_play_pickup` 的区别只在反馈：宝箱要说"开出了什么"，
## 而 `_play_pickup` 说的是"这东西立刻生效了"。
func _play_chest(r: Dictionary, ctx: Dictionary = {}) -> void:
	var cell: Vector2i = _ctx_target(ctx)
	var center: Vector2 = _board_center(cell)
	var reward_name := String(r.get("reward_name", "道具"))
	var reward_count := int(r.get("reward_count", 1))

	_sfx("sfx_pickup", 0.92)          # 比普通拾取低一点，箱子更"沉"
	_board.play_vanish(cell, "pop")
	await _wait(0.14)

	# ★ 这一行是关键：不刷新的就是它 —— 用户看到的"图标没消失"。
	_board.refresh_tile(cell)
	_board.set_player_cell(cell, true)
	_apply_stats(r, r.get("stats", {}))
	_refresh_bag_panels()
	if _realtime_mode and _arena != null:
		_arena.call("refresh_book_loadout")

	var txt := reward_name if reward_count <= 1 else "%s ×%d" % [reward_name, reward_count]
	_fx.notice("宝箱：%s" % txt, center + Vector2(0, -20), MtPalette.GOLD, 17)
	await _wait(0.10)


## 暗墙：墙塌 → 刷新成空地 → **玩家不移动**。
func _play_secret_wall(r: Dictionary, ctx: Dictionary = {}) -> void:
	var cell: Vector2i = _ctx_target(ctx)
	var center: Vector2 = _board_center(cell)

	_sfx("sfx_bagfull", 0.8)          # 低沉的"碎"感
	_board.shake(4.0, 0.16)
	_board.play_vanish(cell, "pop")
	await _wait(0.12)

	_board.refresh_tile(cell)
	# ⚠️ 不调 `set_player_cell` —— 玩家原地不动（见 C++ 的 secret_wall 分支注释）
	_fx.notice("暗门！", center + Vector2(0, -18), MtPalette.ACCENT, 17)
	await _wait(0.12)


func _play_pickup(r: Dictionary, ctx: Dictionary = {}) -> void:
	# 道具所在格 = 动作发起时面前那格（拾取会走进该格）
	var cell: Vector2i = _ctx_target(ctx)
	var center: Vector2 = _board_center(cell)

	_sfx("sfx_pickup")
	_board.play_vanish(cell, "pop")
	await _wait(0.12)

	_board.refresh_tile(cell)
	_board.set_player_cell(cell, true)
	_apply_stats(r, r.get("stats", {}))
	await _wait(0.08)


## 拾取成功 → 道具进了背包（BAG_SPEC §4）。
##
## 和 `_play_pickup` 的区别只在**反馈文案**：这一版没有立刻生效的属性变化，
## 所以要明确告诉玩家「东西进包了，右栏道具有了」。格子照样消耗、玩家照样走进去
## —— 这些是 C++ 已经结算完的事实，表现层跟着演就行。
func _play_bag_moved(r: Dictionary, ctx: Dictionary = {}) -> void:
	var cell: Vector2i = _ctx_target(ctx)
	var center: Vector2 = _board_center(cell)
	var data: Dictionary = r.get("data", {}) if typeof(r.get("data", {})) == TYPE_DICTIONARY else {}
	var item_id := int(data.get("item_id", 0))
	var name_txt := _bag_item_name(item_id)
	var stack := int(data.get("count", 1))

	_sfx("sfx_pickup", 1.08)   # 比「立刻生效」的拾取高一点点，区分两种手感
	_board.play_vanish(cell, "pop")
	await _wait(0.12)

	_board.refresh_tile(cell)
	_board.set_player_cell(cell, true)
	_apply_stats(r, r.get("stats", {}))

	# 第六十轮（用户需求）：「拾取到就应该显示在道具袋」——
	# 不等 `_perform()` 收尾的 `_sync_state()`，拾到的那一刻就推一次账本，
	# 让右栏道具袋在飘字出现之前已经多了一格。
	_refresh_bag_panels()
	if _realtime_mode and _arena != null:
		_arena.call("refresh_book_loadout")

	# 拾取飘字：青绿色，和「立刻生效」的老 pick-up 区分开。
	# stack > 1 表示叠到了已有格子上，数字写出来玩家才知道是第几个。
	var txt := name_txt if stack <= 1 else "%s ×%d" % [name_txt, stack]
	_fx.notice("+ %s" % txt, center + Vector2(0, -18), MtPalette.ACCENT, 17)
	await _wait(0.06)


## 背包满 → 拾取失败，格子保留（BAG_SPEC §3 注：这不是失败动作，玩家原地不动）。
func _play_bag_full(r: Dictionary, ctx: Dictionary = {}) -> void:
	var cell: Vector2i = _ctx_target(ctx)
	var center: Vector2 = _board_center(cell)

	# 不移动、不 vanish、不 refresh_tile：格子和玩家都没变。
	# ⚠️ 这里**不查道具名** —— 背包满了说明这东西没进包，`get_bag_info()`
	# 里根本查不到它（查的是「背包里有什么」）。硬查会显示成「道具 拿不下了」，
	# 不如不指名。真要显示名字得让 C++ 在 data 里带上 name，那是改契约，不做。
	_board.shake(3.0, 0.14)
	_sfx("sfx_bagfull")
	_fx.notice("背包已满，拿不下了",
		center + Vector2(0, -18), MtPalette.DANGER, 16)
	await _wait(0.18)


func _play_door(r: Dictionary, ctx: Dictionary = {}) -> void:
	var door := String(r.get("door", "yellow"))
	# 门所在格 = 动作发起时面前那格（开门后会走进去）
	var cell: Vector2i = _ctx_target(ctx)
	var center: Vector2 = _board_center(cell)
	var color := _door_color(door)

	# 开门动画：白闪 + 放大消失
	_board.flash_cell(cell)
	_sfx("sfx_door")
	await _wait(0.10)
	_board.play_vanish(cell, "pop")
	_fx.notice("门开了", center + Vector2(0, -6), color, 15)
	await _wait(0.18)

	# 先把门那格刷成空地，再让玩家走进去
	_board.refresh_tile(cell)
	_board.set_facing(_facing_of_api())
	_board.set_player_cell(cell, true)
	_apply_stats(r, r.get("stats", {}))
	await _wait(0.08)


func _play_door_locked(r: Dictionary, ctx: Dictionary = {}) -> void:
	var door := String(r.get("door", "yellow"))
	var cell: Vector2i = _ctx_target(ctx)
	var center: Vector2 = _board_center(cell)

	_board.shake(3.0, 0.14)
	_sfx("sfx_locked")
	_fx.notice("缺少钥匙", center + Vector2(0, -6), _door_color(door), 16)
	await _wait(0.22)
	# 门没开：明确停在原地（只转身，不位移）
	_board.turn_facing(_facing_of_api())


func _play_stairs(r: Dictionary) -> void:
	var dir := String(r.get("dir", "up"))
	var to_floor := int(r.get("to_floor", _api.get_floor()))

	_fx.center_banner("%s　%s" % [_api.get_level_label_of(to_floor),
			_api.get_chapter_name_of(to_floor)], MtPalette.ACCENT, 30)
	_board.shake(2.0, 0.10)
	_sfx("sfx_stairs")
	await _wait(0.22)

	# 切层：整块棋盘重读
	_apply_chapter_visual()
	_board.refresh_all()
	_log.replace_all(_api.get_log())
	_topbar.set_level_label(_api.get_level_label_of(to_floor))
	# 换层了：旧的落点目标已经无意义，标记与寻路一起清掉
	_marker_persist = false
	_auto_target = Vector2i(-1, -1)
	_auto_path.clear()
	# 换层了：正在「查看」的那只怪留在上一层，查看模式必须退掉（第五十九轮）
	_monster.clear_view()
	if _marker != null:
		_marker.hide_now()
	if _hero != null:
		_hero.flash_floor()
	_apply_stats(r, r.get("stats", {}))
	# 换层后切 BGM：有 BOSS 的关放 boss 曲，其余放 tower。
	# 同一首时 play_bgm 内部直接返回，不会把正在播的曲子从头开始。
	_sync_bgm()
	await _wait(0.16)


func _play_npc(r: Dictionary) -> void:
	var text := String(r.get("text", ""))
	_sfx("sfx_npc")
	_dialogue.show_dialogue(text, "神秘人")
	await _wait(0.10)


func _play_shop_open(r: Dictionary) -> void:
	var shop: Dictionary = r.get("shop", {})
	if shop.is_empty():
		shop = _api.get_shop_info()
	_sfx("sfx_shop")
	_shop.open_with(_api, shop)
	_sync_bgm()
	await _wait(0.10)


func _play_victory(_r: Dictionary) -> void:
	_fx.center_banner("通  关", MtPalette.ACCENT, 48)
	_board.shake(4.0, 0.3)
	# 结局换曲：胜利曲是 D 大调上行，和塔里的 D 小调是同一个主音，
	# 所以从 tower 切过来不会「跑到另一个调上去」。
	if _audio != null:
		_audio.play_bgm("victory", 0.35)
	await _wait(0.6)
	_show_end("victory")


func _play_game_over(_r: Dictionary) -> void:
	_fx.center_banner("你 倒 下 了", MtPalette.DANGER, 42)
	_board.shake(9.0, 0.4)
	await _wait(0.7)
	_show_end("dead")


# ================================================================ 状态同步

## 应用动作返回的 stats（契约 §8 说会带，省一次调用）；空则重新取一次。
func _apply_stats(_r: Dictionary, stats: Dictionary) -> void:
	var s := stats
	if s.is_empty():
		s = _api.get_stats()
	_last_stats = s
	if _hero != null:
		_hero.update_stats(s)
	_topbar.set_level_label(String(s.get("level_label", "1-1")))
	_refresh_monster_panel()


## 实时战斗中只更新玩家 HP 的轻量同步（不推进回合/背包/怪物面板等其它状态）。
## 数据来自 C++ combat_tick 每刀的 `hp` 字段；`_last_stats` 也同步更新，
## 下一次其它结算读「上一份 stats」时不会拿到旧血量。
func _apply_live_hp(hp: int) -> void:
	var s: Dictionary = _last_stats.duplicate()
	if s.is_empty():
		s = _api.get_stats()
	s["hp"] = maxi(0, hp)
	_last_stats = s
	if _hero != null:
		_hero.update_stats(s)


## 左栏下半「怪物信息」：始终显示**玩家正前方那一格**的怪物。
## 战斗中的攻击目标是鼠标点的那只，但面板固定显示正前方，和角色朝向一致。
##
## 第五十九轮的例外：右键点过某只怪之后面板进入**查看模式**，驻留显示那一只
## （`MonsterPanel.show_monster()` 在查看模式下自己会忽略朝向刷新）。
## 这里负责一件事：那只怪**已经没了**（被打死 / 换层 / 重开）就把查看模式退掉，
## 否则面板会一直挂着一只不存在的怪的信息。
func _refresh_monster_panel() -> void:
	if _monster == null or _api == null or not _api.available:
		return
	if _monster.is_viewing():
		var vc: Vector2i = _monster.view_cell()
		var now_mon: Dictionary = _api.get_monster_info(vc.x, vc.y)
		# 位于已跟随的新格时，把当前 HP/攻防/能否战胜等最新数据重新画进面板，
		# 保持查看模式；只有目标真的消失或同格换成了别的怪才退出。
		if now_mon.is_empty() or not _monster.view_matches(now_mon):
			_monster.clear_view()
		else:
			_monster.show_monster_view(now_mon, vc)
			return
	var facing: Vector2i = _facing_of_api()
	var cell: Vector2i = _pc() + facing
	var mon: Dictionary = _api.get_monster_info(cell.x, cell.y)
	_monster.show_monster(mon)


## 怪物行动返回的 move 事件是「哪一只怪离开哪一格、走到哪里」的权威凭据。
## 被查看的怪一旦移动，把查看锁定从旧格迁到新落点；之后 `_sync_state()`
## 刷新面板时会在新格读到同一只怪并更新数值，因此信息不会消失也不会过期。
## 只跟随「从本回合开始时的查看格出发」那条事件：目标只有一步，不能把随后
## 走进它旧格的另一只怪误当成目标继续跟。
func _follow_monster_view_for_moves(events: Array) -> void:
	if _monster == null or not _monster.is_viewing():
		return
	var vc: Vector2i = _monster.view_cell()
	for ev in events:
		if String(ev.get("kind", "")) != "move":
			continue
		var from_cell := Vector2i(int(ev.get("from_x", -1)), int(ev.get("from_y", -1)))
		if from_cell == vc:
			_monster.follow_view_cell(Vector2i(int(ev.get("x", -1)), int(ev.get("y", -1))))
			return


func _sync_state(r: Dictionary = {}) -> void:
	var stats: Dictionary = r.get("stats", {}) if not r.is_empty() else {}
	_apply_stats(r, stats)

	# 位置/朝向以 C++ 为唯一真相。
	# 各 type 对「玩家是否移动」的规定不同（例如 pickup / stairs 会移动，
	# combat_lose 明确不动），表现层不去猜，直接同步。
	if _api != null and _api.available:
		_apply_chapter_visual()
		var want_cell: Vector2i = _pc()
		if want_cell != _board._player_cell:
			_board.set_player_cell(want_cell, false)
		_board.set_facing(_facing_of_api())
		# 兜底：楼层标题也跟 C++ 对齐，避免任何路径下顶栏与棋盘楼层不一致
		_topbar.set_level_label(_api.get_level_label())
		# 朝向可能变了 -> 正前方的怪物也跟着变
		_refresh_monster_panel()

	# 第六十轮（用户需求）：「为什么按 B 道具才显示在道具袋？拾取到就应该显示
	# 在道具袋，包括购买的」—— 在这里收口：任何一次状态同步都把背包账本推给
	# 常驻右栏的书页/道具袋，玩家不用再按一次 B 才看得到新拿到的东西。
	# 放在这里而不是各个调用点：`_sync_state()` 已经是「动作结束后统一同步」的
	# 唯一出口，逐点补必然会漏一个（历史上漏过"购买后不刷新"）。
	_refresh_bag_panels()
	if _realtime_mode and _arena != null:
		_arena.call("refresh_book_loadout")


func _stats_now() -> Dictionary:
	return _last_stats


## 日志飘字的落点（第五十五轮 / task-13 删掉日志面板后的替代位置）。
##
## 放在棋盘**下沿**：不压怪物信息、不压顶栏，而且紧贴玩家视线中心。
## 全部由 `BOARD_ORIGIN` / `BOARD_PX` 推出来 —— 这两个值是 `_setup_layout()`
## 按视口比例算的，写死像素会在别的分辨率下飘走（历史上踩过 960×720 时代的
## 硬编码坐标，2023 年的 Vector2(480,150) 在 2400×1350 下直接飞到画面左侧）。
func _log_anchor() -> Vector2:
	var vp := get_viewport_rect().size
	if vp.x < 100.0:
		vp = Vector2(2400, 1350)
	var bottom: float = BOARD_ORIGIN.y + BOARD_PX
	# 落点离棋盘底留一点余量，但绝不越过视口底（否则飘字会被裁掉一半）
	var y: float = minf(bottom + vp.y * 0.022, vp.y - vp.y * 0.03)
	return Vector2(vp.x * 0.5, y)


func _feed_logs(r: Dictionary) -> void:
	var lines: Array = r.get("log", [])
	if lines.is_empty():
		return
	if _log != null:
		_log.append_lines(lines)


func _log_raw(text: String) -> void:
	if _log != null:
		_log.append_line(text, MtPalette.DIM)


## 契约 §8：升级不单独占 type，比对 level 变化即可演出。
func _check_level_up() -> void:
	var lv := int(_last_stats.get("level", 1))
	if lv > _last_level:
		_last_level = lv
		_fx.center_banner("LEVEL UP  →  Lv.%d" % lv, MtPalette.EXP_COLOR, 30)
		_sfx("sfx_levelup")
		if _hero != null:
			_hero.flash_stat("level", MtPalette.EXP_COLOR)
			_hero.flash_stat("atk", MtPalette.ATK_COLOR)
			_hero.flash_stat("def", MtPalette.DEF_COLOR)
			_hero.flash_stat("hp", MtPalette.HP)
		_board.shake(3.0, 0.2)


func _show_end(mode: String) -> void:
	_busy = false
	_shop.close()
	_dialogue.close()
	if _book != null:
		_book.close()
	# 收掉所有鼠标指示器：结束后棋盘不再接受操作
	_marker_persist = false
	_auto_target = Vector2i(-1, -1)
	_auto_path.clear()
	if _marker != null:
		_marker.hide_now()
	if _cursor != null:
		_cursor.set_wanted(false)
	_hover_cell = Vector2i(-1, -1)
	# 结束画面：通关放胜利曲（已经在 _play_victory 里切过，这里只兜底死亡），
	# 失败放失败曲。两首都**不循环**，播完就静音。
	if _audio != null:
		if mode == "victory":
			_audio.play_bgm("victory", 0.35)
		else:
			_audio.play_bgm("gameover", 0.35)
	var end_stats: Dictionary = _last_stats.duplicate()
	if _api != null:
		end_stats["level_label"] = _api.get_level_label()
		end_stats["chapter_name"] = _api.get_chapter_name()
	var ending: Dictionary = {}
	if mode == "victory" and _api != null and _api.has_method("get_ending_info"):
		ending = _api.get_ending_info()
		end_stats["ending_id"] = String(ending.get("id", ""))
		end_stats["ending_title"] = String(ending.get("title", ""))
		end_stats["clues"] = int(ending.get("clues", 0))
		end_stats["purify_sigil"] = bool(ending.get("purify_sigil", false))
		end_stats["abyss_contract"] = int(ending.get("abyss_contract", 0))
	_end_screen.show_result(mode, end_stats, ending)


# ================================================================ 工具

## 玩家当前格（类型化包装，避免从 Object 推断失效）。
func _pc() -> Vector2i:
	var v: Variant = _api.get_player_pos()
	if typeof(v) == TYPE_VECTOR2I:
		return v
	if typeof(v) == TYPE_VECTOR2:
		var v2: Vector2 = v
		return Vector2i(int(v2.x), int(v2.y))
	return Vector2i.ZERO


## 动作发起时玩家所在格（ctx 缺失时退回当前格）。
func _ctx_from(ctx: Dictionary) -> Vector2i:
	var v: Variant = ctx.get("from", null)
	if typeof(v) == TYPE_VECTOR2I:
		return v
	return _pc()


## 这步要结算的目标格（ctx 缺失时退回「当前格 + 朝向」）。
func _ctx_target(ctx: Dictionary) -> Vector2i:
	var v: Variant = ctx.get("target", null)
	if typeof(v) == TYPE_VECTOR2I:
		return v
	return _fc()


## 玩家面朝的那一格。
func _fc() -> Vector2i:
	return _pc() + _facing_of_api()


## 当前朝向（契约 §3 get_player_facing）。
func _facing_of_api() -> Vector2i:
	var f: Variant = _api.get_player_facing()
	if typeof(f) == TYPE_VECTOR2I:
		return f
	if typeof(f) == TYPE_VECTOR2:
		var f2: Vector2 = f
		return Vector2i(int(f2.x), int(f2.y))
	return Vector2i(0, 1)


## 某格中心在全局坐标系中的像素位置。
## 棋盘节点本身做了整体缩放（view_scale），所以这里要把局部坐标乘回去。
func _board_center(cell: Vector2i) -> Vector2:
	return BOARD_ORIGIN + _board.cell_center_px(cell) * _board.view_scale


## 主角中心在全局坐标系中的像素位置。
func _player_center() -> Vector2:
	return BOARD_ORIGIN + _board.player_center_px() * _board.view_scale


func _wait(seconds: float) -> void:
	await get_tree().create_timer(seconds).timeout


func _door_color(door: String) -> Color:
	match door:
		"yellow": return MtPalette.tile_color(4)
		"blue": return MtPalette.tile_color(5)
		"red": return MtPalette.tile_color(6)
		_: return MtPalette.ACCENT


# ================================================================ 2.0 即时动作战场管理

func _init_realtime_arena() -> void:
	_arena_host = SubViewportContainer.new()
	_arena_host.name = "ArenaHost"
	_arena_host.stretch = true
	_arena_host.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_arena_host)
	if _map_frame != null:
		move_child(_arena_host, _map_frame.get_index() + 1)

	_arena_vp = SubViewport.new()
	_arena_vp.name = "ArenaViewport"
	_arena_vp.world_2d = World2D.new()
	_arena_vp.handle_input_locally = false
	_arena_vp.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	_arena_host.add_child(_arena_vp)

	_arena = Arena2DScript.new()
	_arena.name = "Arena2D"
	_arena_vp.add_child(_arena)

	_arena.connect("stats_changed", _on_arena_stats_changed)
	_arena.connect("book_changed", _on_arena_book_changed)
	_arena.connect("monster_inspected", _on_arena_monster_inspected)
	_arena.connect("shop_requested", _on_arena_shop_requested)
	_arena.connect("npc_requested", _on_arena_npc_requested)
	_arena.connect("floor_changed", _on_arena_floor_changed)
	_arena.connect("victory_reached", _on_arena_victory)
	_arena.connect("game_over_reached", _on_arena_game_over)
	_arena.connect("combat_notice", _on_arena_notice)
	_arena.connect("sfx_requested", _on_arena_sfx)
	_arena.connect("boss_entrance", _on_arena_boss_entrance)
	_arena.connect("sigil_awakened", _on_arena_sigil_awakened)

	# 书页展开/收起浮标按钮（方便鼠标党一键扩大走位视野）
	_book_toggle_btn = Button.new()
	_book_toggle_btn.name = "BookToggleBtn"
	_book_toggle_btn.focus_mode = Control.FOCUS_NONE
	_book_toggle_btn.text = "收起书页 [Tab]"
	_book_toggle_btn.z_index = 22
	var normal_sb := UiKit.pill_style(Color(0.05, 0.17, 0.24, 0.88),
		Color(MtPalette.ACCENT.r, MtPalette.ACCENT.g, MtPalette.ACCENT.b, 0.65), 8, 1)
	var hover_sb := UiKit.pill_style(Color(0.08, 0.25, 0.34, 0.96), MtPalette.ACCENT, 8, 1)
	_book_toggle_btn.add_theme_stylebox_override("normal", normal_sb)
	_book_toggle_btn.add_theme_stylebox_override("hover", hover_sb)
	_book_toggle_btn.add_theme_stylebox_override("pressed", hover_sb)
	_book_toggle_btn.add_theme_color_override("font_color", MtPalette.TEXT)
	_book_toggle_btn.add_theme_font_size_override("font_size", 13)
	_book_toggle_btn.pressed.connect(_toggle_book_collapsed)
	add_child(_book_toggle_btn)


func _tick_realtime_arena() -> void:
	if _arena == null or _arena_vp == null or _arena_host == null:
		return
	var should_pause: bool = (not _running) or _title_screen or _any_panel_open() \
		or _craft_overlay_open() or _end_screen.is_showing() or _error_screen.visible
	_arena.call("set_combat_paused", should_pause)
	if should_pause:
		if _arena_lmb_down:
			_arena_lmb_down = false
			_arena.call("set_fire_held", false)
		return

	# 把主视口鼠标坐标映射到 SubViewport 的 2D 世界坐标（自动计入 Camera2D 平移）
	var local_mouse: Vector2 = get_viewport().get_mouse_position() - _arena_host.global_position
	var world_mouse: Vector2 = _arena_vp.get_canvas_transform().affine_inverse() * local_mouse
	_arena.call("update_mouse_world", world_mouse)

	# 兜底同步按住左键状态（防止鼠标拖出窗口释放时卡住开火）
	if _arena_lmb_down and not Input.is_mouse_button_pressed(MOUSE_BUTTON_LEFT):
		_arena_lmb_down = false
		_arena.call("set_fire_held", false)


func _toggle_book_collapsed() -> void:
	_book_collapsed = not _book_collapsed
	_setup_layout()
	if not _book_collapsed and _book != null and _api != null:
		_book.set("api_ref", _api)
		_book.refresh(_api.get_book_info())
		if _book.has_method("flash"):
			_book.call("flash")


func _on_book_action_done(_action_type: String, ok: bool, _message: String) -> void:
	if not ok or _api == null:
		return
	_apply_stats({}, _api.get_stats())
	if _realtime_mode and _arena != null:
		_arena.call("refresh_book_loadout")


func _on_arena_stats_changed(stats: Dictionary) -> void:
	_apply_stats({}, stats)


func _on_arena_book_changed() -> void:
	_refresh_bag_panels()


func _on_arena_monster_inspected(info: Dictionary) -> void:
	if _monster != null:
		_monster.show_monster(info)


func _on_arena_shop_requested(shop_info: Dictionary) -> void:
	_sfx("sfx_shop")
	_shop.open_with(_api, shop_info)
	_sync_bgm()


func _on_arena_npc_requested(text: String) -> void:
	var speaker: String = "沧翁"
	var body: String = text
	if text.begins_with("【"):
		var end_i: int = text.find("】")
		if end_i > 1:
			speaker = text.substr(1, end_i - 1)
			body = text.substr(end_i + 1)
	_dialogue.show_dialogue(body, speaker)


func _on_arena_floor_changed(_new_floor: int) -> void:
	_apply_chapter_visual()
	if _api != null:
		_topbar.set_level_label(_api.get_level_label())
		_fx.center_banner("%s  %s" % [_api.get_chapter_name(), _api.get_level_label()], MtPalette.ACCENT, 34)
	_sync_bgm()


func _on_arena_victory() -> void:
	_fx.center_banner("通  关", MtPalette.ACCENT, 48)
	if _audio != null:
		_audio.play_bgm("victory", 0.35)
	_show_end("victory")


func _on_arena_game_over(_cause: String) -> void:
	_fx.center_banner("你 倒 下 了", MtPalette.DANGER, 42)
	_show_end("dead")


func _on_arena_notice(text: String, color: Color) -> void:
	if _fx != null:
		_fx.notice(text, _log_anchor(), color, 18)


func _on_arena_boss_entrance(banner: String, color: Color) -> void:
	# Phase4：Boss 登场大横幅（中央大字，区别于底部 combat_notice 流水提示）
	if _fx != null:
		_fx.center_banner(banner, color, 44)


func _on_arena_sigil_awakened() -> void:
	# Phase5：第五枚记忆残片拼合，中央大字宣告净化圣印觉醒。
	if _fx != null:
		_fx.center_banner("净化圣印 · 觉醒", Color(0.68, 1.0, 0.92), 46)


func _on_arena_sfx(sfx_name: String) -> void:
	match sfx_name:
		"hit": _sfx("sfx_hit", randf_range(0.95, 1.12), -4.0)
		"hurt": _sfx("sfx_hurt")
		"kill": _sfx("sfx_kill")
		"pickup": _sfx("sfx_pickup")
		"door": _sfx("sfx_door")
		"locked": _sfx("sfx_locked")
		"stairs": _sfx("sfx_stairs")
		"levelup": _sfx("sfx_levelup")
		"step": _sfx("sfx_step", 1.25, -4.0)
		"npc": _sfx("sfx_npc")
		"bagfull": _sfx("sfx_bagfull")
		_: pass


## 供测试读取 2.0 即时动作战场节点。
func realtime_arena() -> Node2D:
	return _arena
