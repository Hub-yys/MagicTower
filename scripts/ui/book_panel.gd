extends Control

## BookPanel —— 书页（6×5 格盘）+ 道具袋，**常驻右栏**。
##
## 契约：`docs/BOOK_SPEC.md`。需求来源：用户 m20518「背包乱斗那个机制，
## 书页上可以放置各种武器、道具，战斗时自动使用这个武器、道具」。
##
## ★ 第五十六轮（用户 m23584）：本面板从**模态居中弹窗**改成**常驻右栏的上/下两块**。
## ★ 第五十八轮（用户 m00635 需求 2 + m00731 选定「全拖拽」）：下半从
##   **12 行槽位列表**改成**一个道具袋** ——
##     上半：书页格盘（6×5），标题行带「N / M 格」与常驻加成；
##     下半：一个袋子，所有未摆放的道具图标都在里面，可自由拖拽。
##   动机（用户原话）：「这里就一个袋子，道具的图标都放在这里，可自己随意拖拽」、
##   「但不是一行一行放的」。一行一行的清单逼玩家先把眼睛从图标切到文字再点，
##   而「把道具放上书页」本质是**搬东西**，用拖的比用点的直接。
##
##   ⚠️ 交互取代关系：旧的三条（左键点条目自动放 / 左键选物件再点空格 / 右键拿回）
##   **全部由拖拽承担**，不再保留。所以本文件里没有「选中」这个概念了
##   （原来的 `_selected` 已删除）——状态越少，错配越少。
##
## 与 BagPanel 的分工（不变）：
## - BagPanel 是**扁平清单**，问的是「点了使用有没有生效」；
## - BookPanel 是**空间摆放**，问的是「摆进去之后战斗里的数值变了没有」。
## 两者共用同一份数据源：背包就是「袋子」，书页只是它的摆放方式
## （见 magic_game.h 里那段「一套账」注释）。
##
## 铁律（不变）：**判定全在 C++**。本文件只读 `can_place` / `used_cells` 决定
## 要不要压暗一个图标、要不要给按钮上色，绝不自己算「放不放得下」——放得下的定义
## 只有一处（`mt::book_fits` / `book_cell_blocked`）。拖拽只在「松手落在第几格」
## 这个纯坐标问题上自己算，算完照样交给 C++ 裁决；放不下时原样显示 C++ 给的原因。
##
## ⚠️ **`is_open()` 恒返回 false**。它以前表示「模态面板开着」，而 `main.gd` 的
## `_any_panel_open()` 用它来锁方向键（面板开着时不许走格子）。改成常驻右栏之后
## 本面板永远「开着」，如果还返回 true，键盘移动会被永久锁死。
##
## 交互：
## - 从袋子里拖图标到书页格盘 → 松手即摆放（放不下由 C++ 拒绝并给原因）
## - 拖书页上的物件到别的格 → 移动（同一套拖拽，目标格换了而已）
## - 拖书页上的物件回袋子 → 收回背包
## - 悬停 → 详情
## - Delete → 拿回鼠标下面那件（键盘兜底，和拖回袋子等价）

const MtPalette = preload("res://scripts/core/mt_palette.gd")
const UiKit = preload("res://scripts/ui/ui_kit.gd")
const SpriteLib = preload("res://scripts/core/sprite_lib.gd")

signal action_done(action_type: String, ok: bool, message: String)

## 设计基准（按容器尺寸自适应缩放，见 `_local_scale()`）。
const BASE_W := 540.0
const BASE_H := 1180.0

const HEAD_H := 62.0        ## 标题 + 副标题 + 分隔线占的高度
const GRID_RATIO := 0.545   ## 上半（书页格盘）占内容区的比例
const BLOCK_GAP := 10.0

## 袋子的图标网格。固定 4 列 × 3 行（= BAG_CAP 12），这样图标尺寸恒定、
## 不管袋子里有几件东西都不会忽大忽小 —— 尺寸随「件数」变会让拖拽手感变化。
const BAG_COLS := 4
const BAG_ROWS := 3
const BAG_GAP := 6.0

## 桌面式散放的抖动幅度（占图标边长的比例）与最大旋转角（弧度）。
##
## ★ 第三十三改（用户：「像放在桌子上一样可以随意的放着」）：
##   原来 `col_i = i % 4` / `row_i = i / 4` 排成方阵，一眼就是"格子"。
##   这里给每件道具一点**确定性**的位移与歪斜 —— 用 bag_index 当种子，
##   所以每次 refresh 位置不变（真随机会让人以为道具在乱动）。
const BAG_JITTER := 0.11        ## 位移幅度（×图标边长）。0.20 时最左列会出袋子
const BAG_TILT := 0.085         ## 最大旋转（弧度，≈5°）
## 行距比列距多出来的部分（×gap）。桌上的东西是往四周摊开的，
## 等距方阵仍然会读出「格子」。
const BAG_ROW_EXTRA := 0.55
## 散放区域相对袋子**四边各留多少**（×图标边长）。
##
## ★ 第三十六改：`_bag_isz` 是按"4 列刚好排满宽度"算的，
##   所以第 0 列的基准 x **恰好等于袋子左沿** —— 再叠抖动就出界被切。
##   内缩 0.10 之后左右都有余量，4 列仍然排得下（图标整体小一号）。
const BAG_INSET := 0.12
## 药水「合成」的落点半径（相对目标图标半边长）。
##
## ★ 第四十九改：用户第三次报「不能自由拖拽」，真因是**每次拖动都被当成合成**
##   消耗掉了 —— 两瓶红药水一拖就变一瓶，看起来就是"拖一下就没了"。
##   合成是用户要的功能（第六十二轮 m05990 第 3 条），不能删；但它必须
##   只在**瞄准**时触发。落在中心区（0.55 半边长 ≈ 图标内圈）才合成，
##   落在外圈或空白处 → 走重排/不动。
const BAG_MERGE_RADIUS := 0.55

## 缺图时的占位色（按书页 id 取）。纯表现层兜底，不参与任何判定。
const FALLBACK_COLORS := {
	0: Color(0.30, 0.52, 0.62),
	1: Color(0.66, 0.70, 0.76),   # 大剑
	2: Color(0.44, 0.60, 0.42),   # 重盾
	3: Color(0.52, 0.62, 0.34),   # 短匕
	4: Color(0.72, 0.62, 0.40),   # 长矛
	5: Color(0.82, 0.28, 0.30),   # 攻击宝珠
	6: Color(0.24, 0.56, 0.86),   # 防御宝珠
	7: Color(0.72, 0.22, 0.26),   # 红药水
	8: Color(0.20, 0.42, 0.78),   # 蓝药水
	9: Color(0.36, 0.72, 0.78),   # 灵药
	10: Color(0.52, 0.34, 0.26),  # 炸弹
	11: Color(0.80, 0.52, 0.82),  # 潮汐之心
	12: Color(0.78, 0.68, 0.42),  # 回城卷轴
}

## Qoder 六品级重画稿 → 本局道具贴图名。只有可升阶到对应品级且资源存在时才用；
## 白级仍沿用原来的写实贴图，升阶后（绿/蓝/紫/金/红）必须换图，不能只靠描边。
## 值对应 `assets/sprites/upgraded/<key>_g<grade-1>.png`（grade 1..6 ↔ g0..g5）。
const UPGRADED_ART := {
	"sword": "01_sword",
	"dagger": "02_dagger",
	"shield": "03_shield",
	"spear": "04_spear",
	"potion_red": "05_potion_red",
	"potion_blue": "06_potion_blue",
	"bomb": "07_bomb",
	"revive": "08_revive",
}

## 左键按下后移动不超过这个逻辑像素数才算「点击查看详情」；超过就进入拖拽。
const DRAG_CLICK_SLOP := 6.0

## 网格参考点的透明度（**鼠标进入书页区时**才显示）。
##
## ★ 第二十七改（用户：「书页上铺满的格子去掉」）：原来每一格都画底色 + 格线，
## 30 个方格把整块铺满，看起来像一张"格纸"；而书页本体本来就在画每张页的
## 异形轮廓 —— 两层一起画，轮廓被方格底噪埋掉了。
## 现在平时**一格不画**，只在鼠标进来时用极淡的点标出落点，摆东西有参照。
const GRID_DOT_ALPHA := 0.22
const GRID_DOT_R := 1.6

## 书页层（第六十轮）：每张页按下标轮着用这组色，让「这是几张不同的纸」看得出来。
## 纯配色，不参与任何判定 —— 页的覆盖关系一律读 C++ 给的 `page_grid`。
##
## ★ 第六十八轮重做美术（第四次）：前三版分别被指「不符合深海主题」「不像书页」
## 「配色不符合、像有书的厚度」。第四版在**实际尺寸**下被指「完全没有纸张的感觉」——
## 纸纹那类细节缩小后根本看不见，深色块放在黑底上就是一块块色板。
##
## 所以纸感改由**小尺寸下也成立的东西**承担：
##   ① 纸比桌面亮（深海色的**彩纸**：潮汐青/深渊蓝/海藻绿/珊瑚紫/鲸骨青，中等明度、
##      饱和度不低，一眼还是海色）；
##   ② 撕纸边：纸边是一圈**浅色毛边**（彩纸撕开露出的浅色纸芯），不是硬描边；
##   ③ 每张页一个**折角**（纸背的浅色小三角 + 折痕下的投影）；
##   ④ 只留一层很淡的投影 —— 它是**一张薄纸**，不能有书的厚度。
## 纸色仍然只负责区分「哪张是哪张」，判定一律读 C++。
const PAGE_TINTS: Array[Color] = [
	Color(0.184, 0.561, 0.588),   # 潮汐青
	Color(0.184, 0.416, 0.659),   # 深渊蓝
	Color(0.173, 0.541, 0.447),   # 海藻绿
	Color(0.357, 0.310, 0.659),   # 珊瑚紫
	Color(0.227, 0.639, 0.678),   # 鲸骨青
]
## 纸面上的「海光」印线（内框 / 格线 / 拐角花饰 / 落点参考点）。
const PAGE_LINE := Color(0.80, 0.96, 0.94)
## 纸上的墨色（投影 / 折痕 / 道具凹槽）。
const PAGE_INK := Color(0.020, 0.071, 0.098)
## 纸面贴图在 SpriteLib 里的名字（缺图时退回纯色纸面）。
const PAPER_SPRITE := "book_paper"

var _s := 1.0
var _built_for := Vector2.ZERO

var _info: Dictionary = {}
var _bw := 6
var _bh := 5
var _placements: Array = []
var _stash: Array = []
var _hover := -1             ## 悬停的 placements 下标
var _hover_cell := Vector2i(-1, -1)

var _title: Label = null
var _sub: Label = null
var _page: Control = null
var _page_rect := Rect2()    ## **PageView 局部坐标**下的格盘矩形
var _box: Control = null     ## 下半块容器（道具袋 + 详情）
var _bag_head: Label = null
var _bag_view: Control = null
var _bag_area := Rect2()     ## **`_box` 局部坐标**下的袋子可放置区域
var _bag_hit := Rect2()      ## **面板坐标**下的袋子命中区（拖拽落点判定用）
var _bag_icons: Array = []
## 袋子里的**显示顺序**（`bag_index` 的排列）。
##
## ★ 第四十一改：用户要「袋子内拖动换位置」。`_stash` 的顺序由后端
##   `bag_index` 决定，改它会牵动存档与背包语义 —— 所以这里单独维护一份
##   纯表现层的顺序。默认 = 升序（与后端一致）；拖拽重排只改这一份，
##   **不进存档**（重开游戏回默认顺序，用户要的是"能挪"）。
var _bag_order: Array = []
## 每件道具的**自由摆放位置**：`bag_index -> Vector2(0..1, 0..1)`（袋子局部归一化）。
##
## ★ 第六十二改。前三轮做的是"拖到另一张卡上 → 重排列表"，
##   而用户要的是**桌面上随意放**：拖到空处，东西就停在那儿。
##   实测"拖到空白"时 `_drop_bag = -1`、什么都不发生 —— 玩家读作"拖不动"。
##
##   存归一化坐标：面板会缩放（`_s` 变化），绝对像素会错位。
##   不进存档（纯视觉偏好，重开回默认）。
var _bag_pos: Dictionary = {}
## 绘制顺序（bag_index 列表），后画的在上。拖动松手时把该件提到末尾。
var _bag_z: Array = []
## 袋子内容的**指纹**：变了就说明"这一袋东西换了"，自由位置全部作废。
##
## ★ 第六十七改：原来只按 bag_index 存活来清 `_bag_pos`，而两份**不同**的存档
##   往往用同样的 0/1/2 下标 —— 旧位置会直接套到新道具上（实测串味）。
var _bag_sig := ""

var _bag_isz := 0.0          ## 袋子图标边长（由 `_layout_bag()` 算，不随件数变）
var _inner_w := 0.0          ## 下半块可用宽度（`_build()` 里存下来给重排用）
var _box_h := 0.0            ## 下半块总高（同上）

## 书页层（第六十轮，用户 m02503 需求 4）：铺在 6×5 区域上的若干张俄罗斯方块页。
## 全部由 C++ 推过来，本面板**不自己算形状/旋转/覆盖** —— 文件头铁律。
var _pages: Array = []       ## 每张：index/shape/rot/x/y/w/h/cells/name/cells_rel
var _page_grid: Array = []   ## 6×5，每格归属页下标，-1 = 没有页
var _hover_page := -1        ## 悬停的书页下标（-1 = 没悬停）
## 拖拽中悬在哪个袋子图标上（-1 = 没有）。升阶材料要能被“扔到武器上”，就得知道落点是哪一件。
var _drop_bag := -1
var _toast: Label = null
var _toast_tween: Tween = null

## 右键查看的「合成/升阶信息」浮层（第六十三轮）。
##
## 为什么是**浮层**而不是挤进布局里：
##   格盘位置 `_page_rect` 是从 `size` 和各块高度一层层算出来的（见 `_build()`），
##   它上面每一个像素都意味着探针 `verify_book_ui.gd` 里所有鼠标坐标要跟着改。
##   一块「点一下才出现」的提示没有理由去挤动常驻布局 —— 它盖在面板上就好。
##
## 为什么 `mouse_filter = STOP` 而不是 IGNORE：
##   浮层上按左键/右键的含义是「把这块关掉」。用 IGNORE 的话这次点击会穿下去，
##   落到格盘上就变成「拖起那件装备」—— 玩家想关个提示，结果把装备拖跑了。
##   只有 STOP 才能把这一下吃掉。
##
## ⚠️ 内容全部来自 C++ `get_craft_info()` 的 title / lines，
##   本面板**不做任何规则判断**（能不能升、要什么材料、还差几件）。
var _craft_box: Panel = null
var _craft_title: Label = null
var _craft_body: Label = null
## 左键道具详情：与右键合成/升阶共用同一张居中卡片，但换成「大图标 +
## 名称/品级/类型 + 具体效果正文」。打开时 `_craft_kind == "detail"`。
var _craft_detail_slot: Panel = null
var _craft_detail_icon: TextureRect = null
var _craft_detail_meta: Label = null
var _craft_src := ""          ## "page" / "bag" / ""（空 = 没在显示）
var _craft_index := -1        ## `_placements` / `_stash` 的下标（不是后端下标）
## 图标配方行（第二十九/三十改）：`Z = X + Y`，道具用图标表示。
## 内容**全部**来自 C++ `get_craft_info()` 的 `recipe` 字段，
## 本面板只负责把 (sprite, grade, count) 画成图标。
var _craft_icons: Control = null
var _craft_recipe: Dictionary = {}
## 升阶需要的材料 item_id（第一百八十改）。
##
## ⚠️ 为什么单独存：`_on_craft_action` 原来从 `_craft_recipe` 里读
##   `need_item_id`，但后端把它放在 **`get_craft_info` 顶层** 而不是 `recipe` 里
##   （recipe 只有 inputs/output/symbol），于是永远读到 -1 → 每次都弹
##   「袋里没有对应材料」→ 用户看到的「材料都齐了却不能升级」。
var _craft_need_item_id: int = -1
## 右键浮层里的「合成」按钮（第五十二改）。
##
## 拖拽已经不负责合成了（第五十一改），这里是唯一的入口。
## 显示/可用与否全部读后端 `recipe`，界面不自己判"能不能合"。
var _craft_action: Button = null
## 当前浮层对应的 `kind`（merge / upgrade / material / none / alt）。
## 由 `_show_craft()` 从后端写进来，按钮回调按它分流。
var _craft_kind := ""
## 多途径合成/升阶切换条（专属材料 / 同名融合 / 宝石淬炼 / 跨系调和 / 材料提纯 / 晶心凝聚）。
var _craft_tabs_bar: HBoxContainer = null
var _craft_paths: Array = []
var _craft_active_path := 0
var _craft_alt_id := ""


## 拖拽状态。空字典 = 没有在拖。
## 键：kind("stash"|"page") / index / id / w / h / name / sprite / grab_n
## `grab_n` 是「按下点在这件物件的块里归一化到 0~1 的位置」——
## 用它才能让「抓住剑柄拖，剑尖还在原来的相对位置」，而不是一抓就瞬移到左上角。
var _drag: Dictionary = {}
## 左键起手时的指针与是否真的拖开（用来区分单击查看详情 / 拖动摆放）。
var _drag_press_pointer := Vector2.ZERO
var _drag_moved := false
## 升阶图标用 ImageTexture 直接建：自定义 `_draw()` 里与原始贴图走同一条
## 绘制路径（部分 CompressedTexture2D 在深海主题的 GLES3 自定义绘制中会
## 出现整块白占位，TextureRect 则正常 —— 统一成 RGBA ImageTexture 规避）。
var _upgraded_tex_cache: Dictionary = {}
var _drag_over := ""         ## "page" / "bag" / ""（松手会落在哪）
var _drop_cell := Vector2i(-1, -1)   ## 松手后物件左上角会落在哪一格
var _drag_ghost: Control = null
var _ghost_icon: TextureRect = null
## 第六十二轮：影子里那层「按书页真实形状逐格画」的展示层。
##
## ⚠️ 它只是 `_drag_ghost` 的**子节点**，不改 `_drag_ghost` 的 size / position：
## 那两样是「松手后会落在哪」的语义（吸附的落点格左上角 + 包围盒尺寸），
## 探针 `verify_book_ui.gd` 的 `_case_ghost_snap()` 就是按这个口径断言的。
## 换的是「包围盒里面怎么画」—— 折角页 3 格不再是 2×2 四方块。
var _ghost_shape: Control = null
## 形状层要画的东西：相对格（`page.cells_rel` 原样）、填充色、描边色。
## 由 `_apply_ghost_look()` 写入，`draw_ghost_cells()` 读取。
var _ghost_cells: Array = []
var _ghost_body := Color(0.4, 0.5, 0.6)
var _ghost_edge := Color(1, 1, 1)

## 指针在**本面板局部坐标**下的位置，由鼠标事件推出来。
##
## ⚠️ 不要用 `get_local_mouse_position()` 做拖拽的位置来源：
## 它读的是「操作系统光标落在窗口哪儿」，在 `--headless` 下这个值没有意义
## （实测返回 (0,-525) 之类的垃圾），于是拖拽影子会跑到面板外，
## `_drag_over` 永远是 ""，松手什么都不会发生 —— 而且**没有任何报错**。
## 探针正是靠 `push_input` 造假鼠标事件来跑这条链路的，读 OS 光标等于
## 让探针测不到真实逻辑。所以位置一律由事件自己带。
##
## 用 `Vector2.INF` 当「还不知道」的哨兵：真指针永远到不了这个值。
var _pointer := Vector2.INF

## C++ 逻辑层的引用，由 main.gd 在 _ready 里注入。
##
## ⚠️ 不用「沿父节点往上找 _api」那种写法：面板在场景树里的位置是 .tscn 决定的，
## 哪天被挪进一层容器就静默失效（找到 null，按钮全部没反应，还不报错）。
## 显式注入的话，漏了就是 `_api == null`，一眼看得出来。
var api_ref: Object = null


func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	size_flags_horizontal = Control.SIZE_EXPAND_FILL
	size_flags_vertical = Control.SIZE_EXPAND_FILL
	set_anchors_preset(Control.PRESET_TOP_LEFT)
	# 拖拽要跟踪面板外的鼠标移动，所以必须有 _input（而不是只靠子控件的 gui_input）
	set_process_input(true)


## 本面板常驻，永远不算「挡着键盘」。详见文件头。
func is_open() -> bool:
	return false


func open_with(info: Dictionary) -> void:
	visible = true
	_apply_info(info)


func close() -> void:
	_cancel_drag()
	_hide_craft()
	_hover = -1
	_hover_cell = Vector2i(-1, -1)
	_refresh_detail()
	if _page != null:
		_page.queue_redraw()


# ================================================================ 提示

func toast(text: String, color: Color) -> void:
	if _toast == null:
		return
	_toast.text = text
	_toast.add_theme_color_override("font_color", color)
	if _toast_tween != null and _toast_tween.is_valid():
		_toast_tween.kill()
	_toast.modulate = Color(1, 1, 1, 0)
	_toast_tween = create_tween()
	_toast_tween.tween_property(_toast, "modulate", Color(1, 1, 1, 1), 0.10)
	_toast_tween.tween_interval(0.95)
	_toast_tween.tween_property(_toast, "modulate", Color(1, 1, 1, 0), 0.30)


func flash() -> void:
	var tw := create_tween()
	tw.tween_property(self, "modulate", Color(1.25, 1.35, 1.35, 1), 0.08)
	tw.tween_property(self, "modulate", Color(1, 1, 1, 1), 0.22)


# ================================================================ 布局

func apply_rect(p: Vector2, s: Vector2) -> void:
	if s.x < 40.0 or s.y < 80.0:
		return
	position = p
	size = s
	if _built_for.is_equal_approx(s):
		# 尺寸没变但位置可能变了：浮层要重新算居中（第一百七十八改）
		_place_craft_center()
		return
	_built_for = s
	_rebuild()


func _local_scale() -> float:
	return clampf(minf(size.x / BASE_W, size.y / BASE_H), 0.62, 1.45)


func _rebuild() -> void:
	for c in get_children():
		c.queue_free()
	_cancel_drag()
	_title = null
	_sub = null
	_page = null
	_page_rect = Rect2()
	_box = null
	_bag_head = null
	_bag_view = null
	_bag_area = Rect2()
	_bag_hit = Rect2()
	_bag_icons = []
	_toast = null
	_craft_box = null
	_craft_action = null
	_craft_tabs_bar = null
	_craft_paths = []
	_craft_active_path = 0
	_craft_alt_id = ""
	_craft_title = null
	_craft_body = null
	_craft_src = ""
	_craft_index = -1
	_drag_ghost = null
	_ghost_icon = null
	_ghost_shape = null
	_ghost_cells = []
	_build()


func _build() -> void:
	if size.x < 40.0 or size.y < 80.0:
		return
	_s = _local_scale()
	var pad: float = 13.0 * _s
	var inner_w: float = size.x - pad * 2.0

	# 整块底板：与 HeroPanel / MonsterPanel 统一的深海玻璃面板风格。
	var head_line_y := pad * 0.55 + HEAD_H * _s * 0.80
	var bg := UiKit.make_glass_panel(Vector2(size.x, size.y),
		MtPalette.PANEL_GLASS, MtPalette.BORDER_SOFT, 12, head_line_y, MtPalette.ACCENT, 12, true)
	bg.position = Vector2.ZERO
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(bg)

	# ---- 标题行（左侧海光饰条 + 标题 + 副标题 + 渐变分隔线）
	var title_bar := ColorRect.new()
	title_bar.color = MtPalette.ACCENT
	title_bar.position = Vector2(pad, pad * 0.55 + 4.0 * _s)
	title_bar.size = Vector2(maxf(3.0, 3.5 * _s), 16.0 * _s)
	title_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(title_bar)

	_title = UiKit.make_label("书页", UiKit.fs(16, _s), MtPalette.ACCENT)
	_title.position = Vector2(pad + title_bar.size.x + 8.0 * _s, pad * 0.55)
	_title.size = Vector2(inner_w - 14.0 * _s, 22.0 * _s)
	add_child(_title)

	_sub = UiKit.make_label("", UiKit.fs(11, _s), Color(MtPalette.DIM.r, MtPalette.DIM.g, MtPalette.DIM.b, 0.92))
	_sub.position = Vector2(pad + title_bar.size.x + 8.0 * _s, pad * 0.55 + 23.0 * _s)
	_sub.size = Vector2(inner_w - 14.0 * _s, 18.0 * _s)
	add_child(_sub)

	var sep := UiKit.make_soft_divider(inner_w,
		Color(MtPalette.ACCENT.r, MtPalette.ACCENT.g, MtPalette.ACCENT.b, 0.42), false)
	sep.position = Vector2(pad, head_line_y)
	add_child(sep)

	# ---- 内容区上下分块
	var body_top: float = pad * 0.55 + HEAD_H * _s
	var body_h: float = size.y - body_top - pad * 0.5

	# 格盘：先按「宽度放得下 6 列」和「上半区高度放得下 5 行」取较小的 cell，
	# 然后**用实际格盘高度**去推下面那块的位置 —— 不要写死比例。
	#
	# ⚠️ 早先的写法是 `grid_h = (body_h - gap) * GRID_RATIO`，再把这整块高度
	# 让给格盘。可是格子宽高必须相等（不然方块会变成长方形），实际格盘高度
	# 是 `cell * bh`，通常比上面那个比例小得多 —— 于是格盘下面空出 190px 的
	# 死白，袋子被挤到很下面，看起来像布局错位。
	var cell: float = minf(inner_w / float(_bw), (body_h - BLOCK_GAP * _s) * GRID_RATIO / float(_bh))
	var gw: float = cell * float(_bw)
	var gh: float = cell * float(_bh)
	var grid_h: float = gh
	var box_h: float = body_h - grid_h - BLOCK_GAP * _s

	_page_rect = Rect2((inner_w - gw) * 0.5, 0.0, gw, gh)

	var pv := PageView.new()
	pv.host = self
	pv.mouse_filter = Control.MOUSE_FILTER_STOP
	pv.position = Vector2(pad, body_top)
	pv.size = Vector2(inner_w, grid_h)
	pv.gui_input.connect(_on_page_input)
	pv.mouse_exited.connect(_on_page_mouse_exit)
	_page = pv
	add_child(_page)

	# ---- 下半：道具袋 + 详情
	_box = Control.new()
	_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_box.position = Vector2(pad, body_top + grid_h + BLOCK_GAP * _s)
	_box.size = Vector2(inner_w, box_h)
	# ★ 第三十七改：显式关掉裁剪。图标有旋转，外接矩形会比 size 大一点；
	#   任何一层开了 clip 都会把边角切掉，而那种"切"看起来像坐标算错，
	#   极难从数字上定位（实测坐标全在面板内，画面却是缺的）。
	_box.clip_contents = false
	add_child(_box)
	_inner_w = inner_w
	_box_h = box_h

	var bag_bar := ColorRect.new()
	bag_bar.color = MtPalette.GOLD
	bag_bar.position = Vector2(0.0, 3.0 * _s)
	bag_bar.size = Vector2(maxf(3.0, 3.0 * _s), 13.0 * _s)
	bag_bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_box.add_child(bag_bar)

	_bag_head = UiKit.make_label("道具袋", UiKit.fs(13, _s), Color(MtPalette.TEXT.r, MtPalette.TEXT.g, MtPalette.TEXT.b, 0.92))
	_bag_head.position = Vector2(bag_bar.size.x + 7.0 * _s, 0.0)
	_bag_head.size = Vector2(inner_w - 12.0 * _s, 19.0 * _s)
	_bag_head.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_box.add_child(_bag_head)

	var bv := BagView.new()
	bv.host = self
	bv.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bv.position = Vector2(0.0, 20.0 * _s)
	bv.size = Vector2(inner_w, 56.0 * _s)
	_bag_view = bv
	_box.add_child(bv)

	# 袋子高度随「实际有几行图标」伸缩，详情区吃掉剩下的高度。
	_layout_bag()

	_toast = UiKit.make_outlined_label("", UiKit.fs(13, _s), MtPalette.ACCENT)
	_toast.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_toast.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_toast.size = Vector2(inner_w, 22.0 * _s)
	_toast.position = Vector2(pad, pad * 0.55 + 40.0 * _s)
	_toast.modulate = Color(1, 1, 1, 0)
	_toast.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(_toast)

	# ---- 右键合成/升阶信息浮层（第六十三轮）------------------------------
	# ★ 第一百七十八改：从右栏内嵌改成**屏幕中央弹出**（用户要求
	#   「这个升级弹框放到游戏中间来」）。
	#
	#   原来 `_craft_box` 是 `book_panel` 的子节点、定位在右栏内部
	#   （`position = pad, ...`），玩家要盯着右栏小块看。现在它作为
	#   独立浮层挂在 Main 下（由 `main.gd` 的 `_layout_craft_overlay`
	#   或本类的 `_place_craft_center` 统一摆到视口中央）。这里仍然
	#   建在 book_panel 下，但定位改由 `_place_craft_center()` 计算
	#   **相对本面板的屏幕中心坐标**。
	# ---- 弹框比例重做（用户：太长太扁，内容显小） -------------------------
	# 旧版 1104×180（6.1:1）是一条几乎铺满棋盘的细长横条：图标 44、正文 15、
	# 按钮 80×44 缩在两头，中间大片空白。现在改为紧凑卡片比例约 2:1：
	# 视口宽 32%（2400 → 768，夹在 640..820），高度 372；
	# 标题 30、图标 78、正文 21、主按钮高 60 —— 每个内容都明显放大，
	# 同时缩短横向长度，不再横跨整块棋盘。
	var craft_h: float = 372.0 * _s
	var craft_w: float = clampf(_viewport_w() * 0.32, 640.0 * _s, 820.0 * _s)
	_craft_box = UiKit.make_glass_panel(Vector2(craft_w, craft_h),
		Color(0.048, 0.135, 0.178, 0.97), Color(MtPalette.ACCENT.r, MtPalette.ACCENT.g, MtPalette.ACCENT.b, 0.65),
		int(14.0 * _s), 74.0 * _s, MtPalette.ACCENT, 22, true)
	_craft_box.size = Vector2(craft_w, craft_h)
	_craft_box.z_index = 60          # 盖住格盘/袋子，但在拖拽影子（200）之下
	_craft_box.visible = false
	# STOP 而不是 IGNORE：这一层要吃掉「点一下关掉它」的那次点击，
	# 否则点击会穿到格盘上变成拖拽（理由见成员区 `_craft_box` 注释）。
	_craft_box.mouse_filter = Control.MOUSE_FILTER_STOP
	_craft_box.gui_input.connect(_on_craft_input)
	add_child(_craft_box)
	_place_craft_center()

	# 内部采用大留白：标题 → 大图标配方行 → 正文，按钮与配方行右侧对齐居中。
	var craft_pad: float = 30.0 * _s
	var craft_in_w: float = craft_w - craft_pad * 2.0
	var craft_title_h: float = 46.0 * _s
	_craft_title = UiKit.make_label("", UiKit.fs(30, _s), MtPalette.ACCENT)
	_craft_title.position = Vector2(craft_pad, 20.0 * _s)
	_craft_title.size = Vector2(craft_in_w, craft_title_h)
	_craft_title.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_craft_box.add_child(_craft_title)

	# 多途径切换页签条（当有 ≥2 条或额外跨系途径时自动显示）
	_craft_tabs_bar = HBoxContainer.new()
	_craft_tabs_bar.position = Vector2(craft_pad, 68.0 * _s)
	_craft_tabs_bar.size = Vector2(craft_in_w, 34.0 * _s)
	_craft_tabs_bar.add_theme_constant_override("separation", int(10.0 * _s))
	_craft_tabs_bar.visible = false
	_craft_box.add_child(_craft_tabs_bar)

	# ---- 左键道具详情（默认隐藏，复用同一张弹卡） ----------------------
	_craft_detail_slot = Panel.new()
	_craft_detail_slot.position = Vector2(craft_pad, 84.0 * _s)
	_craft_detail_slot.size = Vector2(132.0 * _s, 132.0 * _s)
	_craft_detail_slot.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_craft_detail_slot.add_theme_stylebox_override("panel", UiKit.panel_style(
		Color(0.030, 0.085, 0.110, 0.96), MtPalette.BORDER, 1, int(14.0 * _s)))
	_craft_detail_slot.visible = false
	_craft_box.add_child(_craft_detail_slot)
	_craft_detail_icon = TextureRect.new()
	_craft_detail_icon.position = Vector2(10.0 * _s, 10.0 * _s)
	_craft_detail_icon.size = Vector2(112.0 * _s, 112.0 * _s)
	_craft_detail_icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_craft_detail_icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_craft_detail_icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_craft_detail_slot.add_child(_craft_detail_icon)
	_craft_detail_meta = UiKit.make_label("", UiKit.fs(20, _s), MtPalette.TEXT)
	_craft_detail_meta.position = Vector2(craft_pad + 158.0 * _s, 84.0 * _s)
	_craft_detail_meta.size = Vector2(craft_in_w - 158.0 * _s, 132.0 * _s)
	_craft_detail_meta.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_craft_detail_meta.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
	_craft_detail_meta.visible = false
	_craft_box.add_child(_craft_detail_meta)

	# 图标配方行：`Z = X + Y`。自己 `_draw()`，内容由 `_craft_recipe` 驱动。
	# 78px 大图标把「结果 / 等号 / 两件材料」画成可一眼读懂的等式。
	var icons_c := RecipeView.new()
	icons_c.host = self
	icons_c.mouse_filter = Control.MOUSE_FILTER_IGNORE
	icons_c.position = Vector2(craft_pad, 84.0 * _s)
	icons_c.size = Vector2(craft_in_w, 96.0 * _s)
	_craft_icons = icons_c
	_craft_box.add_child(icons_c)

	# 主操作按钮：不再用 Godot 默认的小灰钮，改为 60 高的大按钮，与配方行
	# 垂直居中；禁用态同样保持清晰可读（显示「材料不足」）。
	var act := Button.new()
	act.text = "合成"
	act.visible = false
	act.position = Vector2(craft_pad + craft_in_w - 150.0 * _s, 102.0 * _s)
	act.size = Vector2(150.0 * _s, 60.0 * _s)
	act.add_theme_font_size_override("font_size", UiKit.fs(22, _s))
	act.add_theme_color_override("font_color", Color(0.93, 1.0, 0.985))
	act.add_theme_color_override("font_hover_color", Color(1.0, 1.0, 1.0))
	act.add_theme_color_override("font_pressed_color", Color(0.93, 1.0, 0.985))
	act.add_theme_color_override("font_focus_color", Color(0.93, 1.0, 0.985))
	act.add_theme_color_override("font_disabled_color", Color(0.56, 0.70, 0.74, 0.82))
	var btn_r := int(12.0 * _s)
	act.add_theme_stylebox_override("normal", UiKit.panel_style(
		Color(0.095, 0.345, 0.380, 0.98), MtPalette.ACCENT, 1, btn_r))
	act.add_theme_stylebox_override("hover", UiKit.panel_style(
		Color(0.150, 0.495, 0.500, 1.0), Color(0.93, 1.0, 0.985, 0.95), 2, btn_r))
	act.add_theme_stylebox_override("pressed", UiKit.panel_style(
		Color(0.070, 0.270, 0.320, 1.0), MtPalette.ACCENT, 2, btn_r))
	act.add_theme_stylebox_override("disabled", UiKit.panel_style(
		Color(0.065, 0.145, 0.170, 0.92), Color(0.20, 0.34, 0.38, 0.9), 1, btn_r))
	act.add_theme_stylebox_override("focus", UiKit.panel_style(
		Color(0.0, 0.0, 0.0, 0.0), Color(0.0, 0.0, 0.0, 0.0), 0, btn_r))
	act.pressed.connect(_on_craft_action)
	_craft_action = act
	_craft_box.add_child(act)

	_craft_body = UiKit.make_label("", UiKit.fs(21, _s), MtPalette.TEXT)
	# 正文自动换行；字号 21 时三行也远在 372 高的卡片内，不再被裁切。
	_craft_body.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_craft_body.position = Vector2(craft_pad, 204.0 * _s)
	_craft_body.size = Vector2(craft_in_w, craft_h - 204.0 * _s - 26.0 * _s)
	_craft_box.add_child(_craft_body)

	# 拖拽时跟着鼠标走的影子块。放在本面板上、z_index 抬高，
	# 这样它盖得住格盘和袋子，但不会影响任何命中判定（mouse_filter = IGNORE）。
	_drag_ghost = Panel.new()
	_drag_ghost.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_drag_ghost.z_index = 200
	_drag_ghost.visible = false
	_ghost_icon = TextureRect.new()
	_ghost_icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_ghost_icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_ghost_icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_drag_ghost.add_child(_ghost_icon)
	# ★ 第六十二轮：异形书页的影子要按真实格位画，不能靠 Panel 的矩形底。
	#   这一层撑满影子的包围盒、只负责画形状；矩形底（Panel 样式盒）
	#   在有形状层时会被样式盒的色块透出来一点点 —— 所以形状层画的是
	#   **不透明**的格块 + 描边，把底下的矩形压掉。
	#
	# ⚠️ `_drag_ghost` 的 size / position 一个都不动：
	#   那是「松手落在哪」的语义，`verify_book_ui.gd::_case_ghost_snap()` 按它断言。
	_ghost_shape = GhostShapeView.new()
	_ghost_shape.host = self
	_ghost_shape.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_ghost_shape.set_anchors_preset(Control.PRESET_FULL_RECT)
	_drag_ghost.add_child(_ghost_shape)
	add_child(_drag_ghost)

	_refresh_header()
	_rebuild_bag()
	_refresh_detail()
	if _page != null:
		_page.queue_redraw()


# ================================================================ 数据

func _apply_info(info: Dictionary) -> void:
	# 数据一变（比如战斗里用掉一件），袋子里图标的数量/下标就都换了，
	# 正在进行的拖拽会指向一个已经不存在的下标 —— 直接取消，别让它拖出个幽灵。
	_cancel_drag()
	_info = info
	_bw = maxi(1, int(info.get("w", 6)))
	_bh = maxi(1, int(info.get("h", 5)))
	_placements = info.get("placements", []) if info.get("placements") is Array else []
	_stash = info.get("stash", []) if info.get("stash") is Array else []
	_pages = info.get("pages", []) if info.get("pages") is Array else []
	_page_grid = info.get("page_grid", []) if info.get("page_grid") is Array else []
	# ★ 第六十三轮：`_pointer` 是「鼠标最后停在哪」的唯一可信来源（headless 下
	#   `get_local_mouse_position()` 返回垃圾），数据一换就按它把悬停三值重算一遍。
	#   不重算的话，`_hover_page` 会是**上一批 pages 的下标** —— 而 `_pages` 已经
	#   换了一份，「悬停的页」和「格子上真正那张页」从此对不上，R 键就转错页。
	_resync_hover_from_pointer()
	if _hover >= _placements.size():
		_hover = -1
	if _hover_page >= _pages.size():
		_hover_page = -1
	# 浮层显示的那件东西可能已经不在列表里了（被用掉/被拿起）。只在「目标消失」时
	# 关掉：数据刷新本身不该把玩家正在看的信息收走。
	if _craft_src != "" and not _craft_target_alive():
		_hide_craft()
	_refresh_header()
	_layout_bag()
	_rebuild_bag()
	_refresh_detail()
	if _page != null:
		_page.queue_redraw()


## 重新灌一批数据（摆放 / 拿下 / 战斗后由 main.gd 推进来）。
func refresh(info: Dictionary) -> void:
	_apply_info(info)


func _refresh_header() -> void:
	if _title == null:
		return
	var used := int(_info.get("used_cells", 0))
	var cells := int(_info.get("page_cells", _info.get("cells", _bw * _bh)))
	var c_used := int(_info.get("cost_used", 0))
	var c_cap := int(_info.get("cost_cap", 6))
	var wcls := String(_info.get("weapon_class_name", "未锁定"))
	_title.text = "书页 %d/%d格 · %s · Cost %d/%d" % [used, cells, wcls, c_used, c_cap]
	_show_sub_default()


## 排「下半块」：袋子 + 详情。
##
## 两个坑，都是这次调出来的：
##
## ① 袋子不能「按当前件数收缩」。收缩之后空出来的高度会跑到袋子**外面**，
##    变成一块没有归属的空白 —— 看起来像面板坏了。袋子是容器，装 6 件时
##    下面留空正是「袋子还有地方」，那是它的内容，不是漏洞。
##
## ② 图标不能「按 BAG_ROWS 行算完网格再整体垂直居中」：
##    只装 2 行时网格仍按 3 行算高度，于是图标被吊在袋子正中间，上下各留一大块。
##    行数按**当前实际件数**算，并且从袋子口往下排（见 `_rebuild_bag()`）。
##
## ⚠️ 图标边长 `_bag_isz` 由「宽度 / 最多 BAG_ROWS 行」定，**不随件数变**：
## 若让它随行数伸缩，往袋子里多拖一件（行数 1→2）整个袋子的图标会一起缩小、
## 位置全跳一遍，拖拽手感会突然变形。
func _layout_bag() -> void:
	if _box == null or _bag_view == null:
		return
	var head_h: float = 20.0 * _s
	var gap: float = BAG_GAP * _s
	var pad_v: float = 10.0 * _s
	# 第六十轮（用户 m02503 需求 1）：「道具占标注的整个区域，文字说明删掉」。
	# 原来这里给底部详情区留了 26% 高度，袋子上方还挂着一句操作说明 ——
	# 用户圈了整块区域说「道具占满这里、说明删掉」。所以现在：
	#   · 袋子吃掉「标签下面的全部高度」（不再减 detail_h）；
	#   · 底部那句说明整个删除（悬停详情改写到标题下面的副标题行 `_sub`）。
	var bag_h: float = maxf(56.0 * _s, _box_h - head_h)

	# 图标边长取「4 列排满宽度」与「3 行放得进袋子高度」两者的小值，
	# 这样件数从 1 件涨到 12 件，图标尺寸和位置都不会跳。
	#
	# ⚠️ `BAG_ROWS` 只用来定**图标初始尺寸**（保证 12 件也放得下），
	# 不代表袋子只有 3 行 —— 袋子高度是满的，多出来的空间就是「还能再装」。
	# ★ 第三十六改：先按"两侧各留 BAG_INSET 个图标宽"算可用宽度，
	#   再分 4 列 —— 这样基准 x 不会压在袋子边上。
	var inset_guess: float = 0.0
	var by_w: float = (_inner_w - gap * float(BAG_COLS - 1)) / float(BAG_COLS)
	# 内缩量依赖图标边长，边长又依赖内缩：用两步收敛（第二遍已经足够精确）。
	for _it in range(2):
		inset_guess = BAG_INSET * by_w
		by_w = (_inner_w - 2.0 * inset_guess - gap * float(BAG_COLS - 1)) / float(BAG_COLS)
	var by_h: float = (bag_h - pad_v - gap * float(BAG_ROWS - 1)) / float(BAG_ROWS)
	_bag_isz = maxf(18.0 * _s, minf(by_w, by_h))

	_bag_area = Rect2(Vector2(0.0, head_h), Vector2(_inner_w, bag_h))
	# ★ 第三十七改：**底色铺满整块下半区**，不再只盖 `_bag_area`。
	#   原来 `_bag_view.size = _bag_area.size`，而 `_bag_area` 只从 head_h 往下
	#   到 `_box_h`；图标按 4 列排，第 2 行会落到 `_bag_area` 之外（实测
	#   `pos(box).y=211`，而 `_bag_area` 高度 686 —— 在范围内，但**底色没画到那么低**，
	#   因为 BagView 自己画的是 `Rect2(Vector2.ZERO, size)`，而 size 只有 686 里的一部分）。
	#   铺满之后图标都在袋子底色上，读起来才是"放在桌上的东西"。
	_bag_view.position = Vector2(0.0, head_h)
	_bag_view.size = Vector2(_inner_w, maxf(40.0 * _s, _box_h - head_h))
	_bag_view.queue_redraw()
	_bag_hit = Rect2(_box.position + _bag_area.position, _bag_area.size)


## 照着 `_stash` 重建袋子里的图标。
##
## ⚠️ 每次 refresh 都整批重建，而不是「复用已有节点只改文字」：
## 袋子里的东西会进出（放上书页就少一件），复用旧节点要处理「第 i 个是谁」
## 这类下标漂移，比重建更容易错，而一屏最多 12 个图标，重建的代价可以忽略。
func _rebuild_bag() -> void:
	for ic in _bag_icons:
		if ic != null and is_instance_valid(ic):
			ic.queue_free()
	_bag_icons = []
	if _bag_view != null:
		_bag_view.queue_redraw()
	if _box == null or _stash.is_empty():
		return
	if _bag_area.size.x <= 1.0 or _bag_area.size.y <= 1.0:
		return

	var gap := BAG_GAP * _s
	var isz: float = _bag_isz
	if isz <= 1.0:
		return
	var grid_w: float = isz * float(BAG_COLS) + gap * float(BAG_COLS - 1)
	# ★ 第三十六改：基准从"居中"改成"居中后再内缩"。
	#   居中时第 0 列的 x 恰好压在袋子左沿（grid_w ≈ _inner_w），抖动一出界就切图。
	var inset: float = BAG_INSET * isz
	var ox: float = _bag_area.position.x + (_bag_area.size.x - grid_w) * 0.5 + inset * 0.5
	# 从袋子顶部往下排（见 `_layout_bag()` 注释②）：只装 2 行时图标贴着袋子口，
	# 下面留的空是「袋子还有地方」，而不是把 2 行图标吊在袋子正中间。
	var oy: float = _bag_area.position.y + 5.0 * _s + BAG_INSET * isz * 0.4

	# ★ 第三十三改：**同款不堆叠** —— 一格 count=N 摊成 N 个图标。
	#
	#   用户要的是"两瓶红药水分开放"，而堆叠是数据层规则（`BAG_STACK_MAX`，
	#   牵动存档与 bag_add 全路径，另有 verify_bag 一组断言守着），这一版只改表现。
	#   每个摊出来的图标仍然指向**同一个** bag_index，
	#   拖走任意一个 = 后端 count 减 1，语义不变。
	# ★ 第四十一改：按 `_bag_order` 排（默认 = bag_index 升序，与后端一致）。
	#   顺序失效（新增/移除了道具）时重建一份默认顺序。
	_sync_bag_order()
	var by_bag := {}
	for si0 in range(_stash.size()):
		var bi0 := int((_stash[si0] as Dictionary).get("bag_index", si0))
		by_bag[bi0] = si0
	var slots: Array = []      ## 每一项: [bag_index, stash_index, 格内序号]
	for bi in _bag_order:
		if not by_bag.has(bi):
			continue
		var si0: int = int(by_bag[bi])
		var c := maxi(1, int((_stash[si0] as Dictionary).get("count", 1)))
		for k in range(c):
			# ★ 第六十八改：带上**格内序号**。摊开的 N 张卡是 N 个独立实体，
			#   各占一个位置；只用 bag_index 当键会让同格的两张卡叠在一起
			#   （实测：拖一张宝石，两张都跳到同一坐标 —— 看着像"少了一件"）。
			slots.append([int(bi), si0, k])

	for i in range(slots.size()):
		var bag_i := int(slots[i][0])
		var si2 := int(slots[i][1])
		var sub := int(slots[i][2])
		var pos_key := Vector2i(bag_i, sub)
		var card := _make_bag_icon(si2, isz, i)
		# ⚠️ 下标已经不等于 `_stash` 下标了：卡片必须自己记住指向哪一格。
		card.set_meta("bag_index", bag_i)
		card.set_meta("stash_index", si2)
		card.set_meta("bag_sub", sub)
		# 每个摊开的实例是否还显示 ×N？不显示 —— 摊开之后每件都是"1 件"。
		var cnt_lbl: Node = card.get_node_or_null("CountBadge")
		if cnt_lbl != null:
			(cnt_lbl as Label).visible = false
		var col_i: int = i % BAG_COLS
		var row_i: int = floori(float(i) / float(BAG_COLS))
		# ★ 第三十五改：行距略大于列距。等距方阵即使加了抖动，整体轮廓仍然读作"格子"。
		var row_step: float = (isz + gap) * (1.0 + BAG_ROW_EXTRA)
		var base := Vector2(ox + float(col_i) * (isz + gap),
			oy + float(row_i) * row_step)
		# 桌面式抖动：按 bag_index + 第几件 定种子，同一件每次都在同一位置。
		var seedv: int = bag_i * 97 + i * 31 + sub * 7
		var jx: float = _jitter(seedv, 1) * BAG_JITTER * isz
		var jy: float = _jitter(seedv, 2) * BAG_JITTER * isz
		var p := base + Vector2(jx, jy)
		# ★ 第六十二改：用户拖过的位置优先。
		#   `_bag_pos` 存的是**归一化**坐标（0..1），乘回袋子区域即绝对位置，
		#   左下角对齐（道具的左上角 = 那个点），这样"拖到哪就落在哪"。
		if _bag_pos.has(pos_key):
			var np: Vector2 = _bag_pos[pos_key]
			p = _bag_area.position + Vector2(np.x * _bag_area.size.x, np.y * _bag_area.size.y)
		# ★ 第三十五改：**限幅**在袋子区域内。左列 `col_i=0` 时基准 x 就是 `ox`，
		#   再减 0.20 格就出界了（实测最左那件溢出到面板外）。
		#   旋转会把外接矩形再撑大一点，所以留 pad。
		var pad: float = 3.0 * _s
		p.x = clampf(p.x, _bag_area.position.x + pad,
			_bag_area.position.x + _bag_area.size.x - isz - pad)
		p.y = clampf(p.y, _bag_area.position.y + pad,
			_bag_area.position.y + _bag_area.size.y - isz - pad)
		card.position = p
		card.pivot_offset = Vector2(isz, isz) * 0.5
		card.rotation = _jitter(seedv, 3) * BAG_TILT
		_box.add_child(card)
		_bag_icons.append(card)


## 保证 `_bag_order` 与当前 `_stash` 一一对应（多退少补，保持已有相对顺序）。
##
## 新增的道具按 bag_index 升序**追加**到末尾 —— 而不是插到最前，
## 否则每捡一件东西，整袋东西都会重排一次，玩家刚记住的位置又变了。
func _sync_bag_order() -> void:
	var present: Array = []
	for si in range(_stash.size()):
		present.append(int((_stash[si] as Dictionary).get("bag_index", si)))
	# 去掉已经不存在的
	var kept: Array = []
	for bi in _bag_order:
		if present.has(bi) and not kept.has(bi):
			kept.append(bi)
	# 追加新出现的（升序）
	var extra: Array = []
	for bi in present:
		if not kept.has(bi) and not extra.has(bi):
			extra.append(bi)
	extra.sort()
	kept.append_array(extra)
	_bag_order = kept
	# ★ 第六十六改：顺手清掉 `_bag_pos` / `_bag_z` 里**已经不存在的** bag_index。
	#
	#   `_bag_pos` 是成员变量，`load_game()` 换存档时不清它 ——
	#   `bag_index` 在新存档里指向另一件东西时，上一轮记的位置会直接套上来
	#   （实测：拖完读到的还是上一次的位置）。
	#
	#   ⚠️ 只清"不存在"的，**不重置**仍存在的 —— 否则玩家拖好的位置会在
	#      每次刷新（捡到一件东西）时被打回默认。
	# ★ 第六十七改：先看**这一袋是不是同一袋**。
	#   两份不同存档常用同样的 0/1/2 下标，只判"存在"会串味。
	var sig_parts: Array = []
	for si3 in range(_stash.size()):
		var it3: Dictionary = _stash[si3]
		sig_parts.append("%d:%d:%d" % [int(it3.get("bag_index", si3)),
			int(it3.get("item_id", -1)), int(it3.get("grade", 0))])
	sig_parts.sort()
	var sig := ",".join(sig_parts)
	if sig != _bag_sig:
		_bag_sig = sig
		_bag_pos.clear()
		_bag_z.clear()

	var alive := {}
	for bi2 in kept:
		alive[int(bi2)] = true
	var dead: Array = []
	for k in _bag_pos.keys():
		var ki: Vector2i = k
		if not alive.has(ki.x):
			dead.append(k)
	for k in dead:
		_bag_pos.erase(k)
	var z2: Array = []
	for bi3 in _bag_z:
		var kz: Vector2i = bi3
		if alive.has(kz.x):
			z2.append(kz)
	_bag_z = z2


## 把 `bag_index` 这一件放到**当前指针**处（自由摆放）。
##
## 指针是面板坐标，先换算成袋子局部再归一化。位置会被**限幅**在袋子内 ——
## 否则可以把道具拖到看不见的地方，再也拿不回来。
func _drop_bag_at_pointer(bag_index: int, sub: int) -> void:
	var local: Vector2 = _pointer - _box.position - _bag_area.position
	var isz: float = _bag_isz
	if isz <= 1.0 or _bag_area.size.x <= 1.0 or _bag_area.size.y <= 1.0:
		return
	# 以道具**左上角**为准（`card.position` 是左上角），限制在区域里
	var max_x: float = maxf(0.0, _bag_area.size.x - isz)
	var max_y: float = maxf(0.0, _bag_area.size.y - isz)
	local.x = clampf(local.x - isz * 0.5, 0.0, max_x)
	local.y = clampf(local.y - isz * 0.5, 0.0, max_y)
	_bag_pos[Vector2i(bag_index, sub)] = Vector2(local.x / _bag_area.size.x,
		local.y / _bag_area.size.y)
	# 拖过的东西压在最上面：桌面上"刚放下的那张"总在最前
	_bag_z.erase(Vector2i(bag_index, sub))
	_bag_z.append(Vector2i(bag_index, sub))
	_rebuild_bag()
	_refresh_detail()


## 把 `src_bag` 这一件挪到 `dst_bag` 那一件所在的位置（list move 语义）。
##
## ⚠️ 同一 `bag_index` 可能有**多张卡**（一格 count=N 摊开）。它们必须
##   整体保持相邻 —— 这里操作的是 bag_index 级别的顺序，天然满足。
func _reorder_bag(src_bag: int, dst_bag: int) -> bool:
	_sync_bag_order()
	var a := _bag_order.find(src_bag)
	var b := _bag_order.find(dst_bag)
	if a < 0 or b < 0 or a == b:
		return false
	_bag_order.remove_at(a)
	# ★ 第四十四改：这里原来写的是「a < b 就 b -= 1 再 insert」，那是**交换**语义，
	#   而往后挪一位时它算出来等于原地不动：
	#     [0,1,2] 拖 0 到 1 上 → remove(0) [1,2] → b=0 → insert(0,0) → [0,1,2]
	#   于是"拖了没反应"。用户要的是「把它放到那个位置」，即**插到对方之后**。
	#
	#   正确做法：删除后直接 `insert(b)`，**不做 b -= 1**。
	#   往后拖：b 是原下标，删除后目标前移一位，insert(b) 正好插在它后面；
	#   往前拖：b 不变，insert(b) 插在它前面。两种都是"替换它的位置"。
	_bag_order.insert(b, src_bag)
	_rebuild_bag()
	_refresh_detail()
	return true


## 确定性伪随机：同一个种子 + 同一个通道永远给同一个 [-1,1] 值。
##
## 为什么不用 `randf()`：袋子每次 refresh 都重建图标，真随机会让道具
## 每次刷新都换位置 —— 玩家会以为它在动。这里用整数位混合，纯函数、无状态。
func _jitter(seedv: int, ch: int) -> float:
	var x: int = (seedv * 73856093) ^ (ch * 19349663)
	x = (x ^ (x >> 13)) * 1274126177
	x = x ^ (x >> 16)
	return float(absi(x) % 2000) / 1000.0 - 1.0


## 道具当前应显示哪张图：由后端给的 `sprite` + `grade` 决定。
## 升阶道具（grade >= 2）优先用 Qoder 按品级重画的整套图标；白级或没有
## 对应重画稿的道具（如长矛）仍回落到原贴图，缺图兜底逻辑不变。
func _item_texture(d: Dictionary) -> Texture2D:
	var g := int(d.get("grade", 0))
	var sprite := String(d.get("sprite", ""))
	if g >= 2 and UPGRADED_ART.has(sprite):
		var key: String = UPGRADED_ART[sprite]
		var path := "res://assets/sprites/upgraded/%s_g%d.png" % [
			key, clampi(g - 1, 0, 5)]
		if ResourceLoader.exists(path):
			if _upgraded_tex_cache.has(path):
				return _upgraded_tex_cache[path]
			var img := Image.load_from_file(ProjectSettings.globalize_path(path))
			if img != null and not img.is_empty():
				var upgraded := ImageTexture.create_from_image(img)
				if upgraded != null:
					_upgraded_tex_cache[path] = upgraded
					return upgraded
			var fallback := load(path) as Texture2D
			if fallback != null:
				_upgraded_tex_cache[path] = fallback
				return fallback
	return SpriteLib.tex(sprite)


func _make_bag_icon(idx: int, sz: float, icon_idx: int = -1) -> Control:
	var it: Dictionary = _stash[idx]
	var pid := int(it.get("id", 0))
	var col: Color = FALLBACK_COLORS.get(pid, Color(0.4, 0.5, 0.6))
	var can: bool = bool(it.get("can_place", false))

	# ★ 第六十改：用 `BagCard`（纯矩形命中）而不是 `Panel`。
	#
	#   原来这里是 `Panel` + `StyleBoxEmpty`：为了"只显示道具本身"去掉样式盒，
	#   却没意识到 `Panel` 的命中测试**就是按样式盒算的** ——
	#   空样式盒 ⇒ `has_point()` 恒 false ⇒ 卡片收不到任何鼠标事件
	#   ⇒ 任何拖动都不行。这是"看起来改样式、实际改了交互"的典型。
	var card := BagCard.new()
	card.size = Vector2(sz, sz)
	card.mouse_filter = Control.MOUSE_FILTER_STOP

	var icon := TextureRect.new()
	icon.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	icon.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	# 去掉了填充，贴图可以铺得更大一点（原来内缩 3px 是为了让底色露出来）
	icon.position = Vector2(1.0 * _s, 1.0 * _s)
	icon.size = Vector2(sz - 2.0 * _s, sz - 2.0 * _s)
	icon.texture = _item_texture(it)
	card.add_child(icon)

	# ★ 第一百八十一改：**去掉道具袋图标的品级描边**（用户：「这个框去掉」）。
	#
	#   第五十改时给袋里图标画了一圈紧贴贴图的品级色框（绿/紫/金/红）。
	#   但袋子里堆着多个图标时，每个都套一圈彩色方框 → 视觉噪音很重，
	#   玩家第一眼看到的是「一堆框」而不是道具本身。
	#   品级信息仍然保留在别处：书页上已摆放的物件仍有品级描边、
	#   右键浮层里有品级名、悬停副标题里也有。
	#   所以这里直接不画 ring，不删 `_grade_col`（书页那边还要用）。

	if icon.texture == null:
		# 缺图兜底：没有贴图时，"道具本身"就只能用一块色 + 名字首字表示。
		var fb := Panel.new()
		fb.mouse_filter = Control.MOUSE_FILTER_IGNORE
		fb.position = icon.position
		fb.size = icon.size
		fb.add_theme_stylebox_override("panel",
			UiKit.panel_style(Color(col.r, col.g, col.b, 0.80), Color(0, 0, 0, 0), 0,
				int(6.0 * _s)))
		card.add_child(fb)
		var ch := UiKit.make_label(String(it.get("name", "?")).substr(0, 1),
			UiKit.fs(int(sz * 0.40), _s), Color(1, 1, 1, 0.92))
		ch.mouse_filter = Control.MOUSE_FILTER_IGNORE
		ch.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		ch.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		ch.position = Vector2.ZERO
		ch.size = Vector2(sz, sz)
		card.add_child(ch)

	var cnt := int(it.get("count", 1))
	if cnt > 1:
		var badge := UiKit.make_label("×%d" % cnt, UiKit.fs(int(10.0 * _s), _s), MtPalette.GOLD)
		badge.name = "CountBadge"   # 摊开时按名字找到它并隐藏
		badge.mouse_filter = Control.MOUSE_FILTER_IGNORE
		badge.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		badge.position = Vector2(0.0, sz - 15.0 * _s)
		badge.size = Vector2(sz - 4.0 * _s, 14.0 * _s)
		card.add_child(badge)

	var wcost := int(it.get("cost", 0))
	if wcost > 0:
		var cbadge := Panel.new()
		cbadge.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var cbw: float = maxf(20.0, 22.0 * _s)
		var cbh: float = maxf(14.0, 15.0 * _s)
		cbadge.position = Vector2(sz - cbw - 1.0 * _s, 1.0 * _s)
		cbadge.size = Vector2(cbw, cbh)
		var wcol := Color.from_string(String(it.get("weapon_class_color", "#60e0ff")), MtPalette.ACCENT)
		cbadge.add_theme_stylebox_override("panel",
			UiKit.pill_style(Color(0.02, 0.08, 0.13, 0.90), Color(wcol.r, wcol.g, wcol.b, 0.85), 5, 1))
		var clbl := UiKit.make_label("C%d" % wcost, UiKit.fs(10, _s), wcol)
		clbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		clbl.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		clbl.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		clbl.position = Vector2.ZERO
		clbl.size = cbadge.size
		cbadge.add_child(clbl)
		card.add_child(cbadge)

	if not can:
		# can_place 来自 C++：现在书页上没有任何位置放得下它。
		# 压暗只是提示，**不阻止拖拽** —— 玩家可能正想先把别的东西挪开。
		card.modulate = Color(1, 1, 1, 0.55)

	# ★ 第七十一改：bind **图标下标**（`icon_idx`），不是 `_stash` 下标。
	#
	#   `idx` 是 `_stash` 下标，用来取道具数据；而同格摊开的多张卡
	#   `stash_idx` **完全相同**（都指向那一格）。原来两个下标混用一个参数，
	#   于是点第 2 张卡、`_on_bag_icon_input` 收到的还是第 1 张的下标
	#   ⇒ `bag_sub` 恒为 0 ⇒ 拖第 2 瓶移动的是第 1 瓶的位置。
	var bind_idx: int = icon_idx if icon_idx >= 0 else idx
	card.gui_input.connect(_on_bag_icon_input.bind(bind_idx))
	card.mouse_entered.connect(_on_bag_icon_hover.bind(bind_idx))
	return card


## 品级颜色 → Color。C++ 送过来的是 `"#4ade80"` 这种字符串（`grade_color()`）。
##
## ⚠️ 颜色**只用来描边**，不参与任何判定；也无法从这里反推品级高低 ——
## 界面要显示「这是什么级」就读 `grade_name`。老 DLL 没有这两个键，
## `grade` 缺省 0 ⇒ 这里返回透明，等于不画边框（优雅降级）。
func _grade_col(d: Dictionary) -> Color:
	var g := int(d.get("grade", 0))
	# ★ 第五十三改：判据是 `<= 1`，不是 `< 1`。
	#
	#   `BookGrade` 的白级是 **1**（不是 0），所以原来 `< 1` 把白级也放过去，
	#   画出来是一圈**白色**框 —— 用户看到的"道具周围的填充"里就包括它。
	#   `docs` 里一直写「白级不画框，和书页上一致」，代码与文档不一致。
	if g <= 1:
		return Color(0, 0, 0, 0)
	var hex := String(d.get("grade_color", ""))
	if hex.is_empty() or not Color.html_is_valid(hex):
		return Color(0, 0, 0, 0)
	return Color.html(hex)


## 标题下面那行副标题：**没悬停**时显示常驻加成，**悬停**时显示那件东西的要点。
##
## 第六十轮（用户 m02503 需求 1）把原来面板底部那块三行高的详情区删掉了 ——
## 用户说「道具占标注的整个区域，文字说明删掉」。信息不能凭空消失，
## 于是缩成一行塞进副标题里，鼠标移开就回到「常驻 攻 +x 防 +y」。
## 只写一行是硬约束：副标题就一行高，多了会撞下面的分隔线。
func _show_sub_default() -> void:
	if _sub == null:
		return
	var atk_b := int(_info.get("atk_bonus", 0))
	var def_b := int(_info.get("def_bonus", 0))
	var c_used := int(_info.get("cost_used", 0))
	var c_cap := int(_info.get("cost_cap", 6))
	var wcls_name := String(_info.get("weapon_class_name", "未锁定"))
	var wcls_id := int(_info.get("weapon_class", 0))
	_sub.text = "流派 %s · Cost %d/%d · 常驻 攻+%d 防+%d" % [wcls_name, c_used, c_cap, atk_b, def_b]
	if c_used >= c_cap:
		_sub.add_theme_color_override("font_color", MtPalette.GOLD)
	elif wcls_id > 0:
		var wcol := Color.from_string(String(_info.get("weapon_class_color", "#60e0ff")), MtPalette.ACCENT)
		_sub.add_theme_color_override("font_color", wcol)
	else:
		_sub.add_theme_color_override("font_color", MtPalette.DIM)


func _refresh_detail() -> void:
	if _sub == null:
		return
	# ★ 第三十九改：**拖拽中优先显示提示**。
	#   拖动时玩家最需要知道的是"松手会发生什么 / 为什么这儿不行"，
	#   而悬停详情是静止状态的信息，这时候让位。
	if not _drag.is_empty():
		_sub.text = _drag_hint()
		_sub.add_theme_color_override("font_color",
			MtPalette.SAFE if _drag_fits() else MtPalette.DANGER)
		return
	# 悬停在「书页」上（而不是某件道具上）时，说这张页是什么。
	if _hover < 0 and _hover_page >= 0 and _hover_page < _pages.size():
		var pg: Dictionary = _pages[_hover_page]
		# 第六十二轮：这里是唯一一处「告诉玩家页能转」的地方，右键和 R 都要提，
		# 否则玩家只会发现其中一个入口。只写一行是硬约束（副标题就一行高）。
		_sub.text = "%s　%d 格　·　右键/R 旋转" % [
			String(pg.get("name", "书页")), int(pg.get("cells", 0))]
		_sub.add_theme_color_override("font_color", MtPalette.ACCENT)
		return
	var target: Dictionary = {}
	if _hover >= 0 and _hover < _placements.size():
		target = _placements[_hover]
	if target.is_empty():
		_show_sub_default()
		return
	_sub.text = _compact_detail(target)
	# 悬停到带品级的武器时，副标题也用品级色 —— 眼睛不用在小字里找「【金】」两个字。
	var gc := _grade_col(target)
	if gc.a > 0.0:
		_sub.add_theme_color_override("font_color", gc)
		return
	_sub.add_theme_color_override("font_color", MtPalette.TEXT)


## 把一件东西的要点压成一行。取舍顺序：名字/尺寸 → 攻击或防御 → 冷却 → 耐久。
func _compact_detail(d: Dictionary) -> String:
	var parts: Array[String] = []
	# 武器带品级：把「白/绿/蓝…」放在最前面，因为它是这件东西最要紧的信息
	# （同一把剑的白版和红版数值差 4 倍，只看名字看不出区别）。
	var g := int(d.get("grade", 0))
	var gn := String(d.get("grade_name", ""))
	if g >= 1 and not gn.is_empty():
		parts.append("[%s]" % gn)
	var wcost := int(d.get("cost", 0))
	var wcls := String(d.get("weapon_class_name", ""))
	if wcost > 0 and not wcls.is_empty() and wcls != "未锁定":
		parts.append("%s·C%d" % [wcls, wcost])
	parts.append("%s %d×%d" % [String(d.get("name", "?")),
		int(d.get("w", 1)), int(d.get("h", 1))])
	var ab := int(d.get("atk_bonus", 0))
	var db := int(d.get("def_bonus", 0))
	var cd := int(d.get("cooldown", 0))
	if ab > 0:
		parts.append("攻击 +%d%s" % [ab, "（开火）" if cd > 0 else ""])
	if db > 0:
		parts.append("防御 +%d" % db)
	if cd > 0:
		parts.append("冷却 %d 回合" % cd)
	var dur := int(d.get("durability", 0))
	if dur > 0:
		parts.append("耐久 %d/%d" % [int(d.get("durability_left", dur)), dur])
	return "　·　".join(parts)

# ================================================================ 绘制

## 由 PageView 在它自己的 `_draw()` 里回调 —— 这时 draw_* 方法才合法。
## 坐标一律是 **PageView 局部坐标**（`_page_rect` 也是局部坐标）。
##
## 画层顺序：
##   1. 桌面（书封底板）
##   2. 书页本体 —— 投影 → 纸面 → 页内格线 → 内框 → 海光描边
##   3. 落点参考点（只在鼠标进来时）
##   4. 已摆放的物件
##   5. 拖拽落点预览
func draw_page(view: Control) -> void:
	if view == null:
		return
	var c := _cell_px()
	if c <= 0.0:
		return
	var ox := _page_rect.position.x
	var oy := _page_rect.position.y
	var font: Font = view.get_theme_default_font()

	_draw_desk(view)
	# 投影先一次画完：混在各自的纸面里画的话，后画的页会把影子压在先画那张的纸面上。
	# 两层很淡的影子 —— 纸被微微掀起一点，但**没有厚度**（书页就是一张薄纸）。
	var loops: Array[PackedVector2Array] = []
	var flaps: Array[PackedVector2Array] = []
	for pi in range(_pages.size()):
		var loop := _page_loop(pi, c, ox, oy)
		var flap := PackedVector2Array()
		if loop.size() >= 3:
			var cut := _chamfer_corner(loop, 0.24 * c)
			loop = cut[0]
			flap = cut[1]
		loops.append(loop)
		flaps.append(flap)
		if loop.size() < 3:
			continue
		view.draw_colored_polygon(_shift_poly(loop, Vector2(2.0, 3.0) * _s),
			Color(PAGE_INK.r, PAGE_INK.g, PAGE_INK.b, 0.50))
		view.draw_colored_polygon(_shift_poly(loop, Vector2(4.5, 6.5) * _s),
			Color(PAGE_INK.r, PAGE_INK.g, PAGE_INK.b, 0.26))
	for pi in range(_pages.size()):
		_draw_page_sheet(view, pi, loops[pi], flaps[pi], c, ox, oy)
	_draw_cell_dots(view, c, ox, oy)
	# ---- 4. 已摆放的物件（多格合并成一个块）
	for i in range(_placements.size()):
		var p: Dictionary = _placements[i]
		var px := int(p.get("x", 0))
		var py := int(p.get("y", 0))
		var pw := int(p.get("w", 1))
		var ph := int(p.get("h", 1))
		var pid := int(p.get("id", 0))
		var r2 := Rect2(ox + float(px) * c, oy + float(py) * c,
			c * float(pw), c * float(ph))
		r2 = r2.grow(-3.0 * _s)
		var col: Color = FALLBACK_COLORS.get(pid, Color(0.4, 0.5, 0.6))
		var dim := 0.55 if _spent(p) else 1.0
		# 正在被拖走的那一件画成半透明 —— 玩家要能看出「它已经离开原位了」
		var dragging_this := (not _drag.is_empty()
			and String(_drag.get("kind", "")) == "page"
			and int(_drag.get("index", -1)) == i)
		# 第六十一轮（用户 m04097 第 3 条）：**摆上书页的物件要保持它自己的样子**。
		#
		# 以前这里只画一块 `FALLBACK_COLORS` 的纯色矩形 —— 从袋子里拖过去的剑
		# 一松手就变成一块青蓝色方块，玩家根本认不出那是剑。占格形状和颜色在
		# 这里本来就由格子表达（1×3 的块 + 页底色），再叠一层纯色只会盖掉道具本身。
		#
		# 现在的规则：**贴图是主角，纯色退成衬托**。缺图（`SpriteLib.tex()` 返回
		# null，比如 dagger/spear 还没有美术）才让纯色块当主角并补名字兜底。
		var tex: Texture2D = _item_texture(p)
		# 衬托底色：纸面上的一格「凹槽」，只为了圈出「这件东西占哪几格」。
		var well := StyleBoxFlat.new()
		well.bg_color = Color(PAGE_INK.r, PAGE_INK.g, PAGE_INK.b,
			0.10 if dragging_this else 0.16 * dim)
		well.border_color = Color(PAGE_INK.r, PAGE_INK.g, PAGE_INK.b,
			0.12 if dragging_this else 0.22 * dim)
		well.set_border_width_all(1)
		well.set_corner_radius_all(int(5.0 * _s))
		view.draw_style_box(well, r2)
		if i == _hover and not dragging_this:
			var hl := StyleBoxFlat.new()
			hl.draw_center = false
			hl.border_color = Color(MtPalette.ACCENT.r, MtPalette.ACCENT.g,
				MtPalette.ACCENT.b, 0.9)
			hl.set_border_width_all(int(maxf(2.0, 2.0 * _s)))
			hl.set_corner_radius_all(int(5.0 * _s))
			view.draw_style_box(hl, r2)
		if tex != null:
			# 贴图是 96×96 正方形，占格可能是 1×3 这种长条。
			# 直接铺满整块会把它拉变形，所以取块内**居中的正方形**来放 ——
			# 看起来就是「这格上摆着这件道具」，和袋子里的图标长得一样。
			var side: float = minf(r2.size.x, r2.size.y) - 4.0 * _s
			if side > 0.0:
				var sq := Rect2(r2.position + (r2.size - Vector2(side, side)) * 0.5,
					Vector2(side, side))
				var tint_c := Color(1, 1, 1, (0.35 if dragging_this else 1.0) * dim)
				var prot := ((int(p.get("rot", 0)) % 4) + 4) % 4
				if prot != 0:
					view.draw_set_transform(sq.get_center(), float(prot) * (PI * 0.5))
					view.draw_texture_rect(tex,
						Rect2(-Vector2(side, side) * 0.5, Vector2(side, side)), false, tint_c)
					view.draw_set_transform(Vector2.ZERO, 0.0)
				else:
					view.draw_texture_rect(tex, sq, false, tint_c)
		else:
			# 缺图兜底：纯色块 + 名字（块够大才画，避免 1×1 里塞四个字挤成一团）
			view.draw_rect(r2, Color(col.r, col.g, col.b, 0.72 * dim), true)
			var nm := String(p.get("name", ""))
			if (pw >= 2 or ph >= 2) and not nm.is_empty():
				var fsz := int(maxf(9.0 * _s, c * 0.20))
				var tw: float = font.get_string_size(
					nm, HORIZONTAL_ALIGNMENT_LEFT, -1, fsz).x
				view.draw_string(font,
					Vector2(r2.position.x + (r2.size.x - tw) * 0.5,
						r2.position.y + r2.size.y * 0.5 + float(fsz) * 0.36),
					nm, HORIZONTAL_ALIGNMENT_LEFT, -1, fsz,
					Color(1, 1, 1, 0.95 * dim))
		# ★ 第六十一轮：武器品级描边。
		#   为何用「描边」而不是给小图标换颜色：贴图是玩家认东西的唯一凭据，
		#   染成绿/红就变成另一件东西；描边只加一圈壳，贴图原样保留。
		#   画在贴图**之后**，否则会被贴图盖住一半。
		var gcol := _grade_col(p)
		if gcol.a > 0.0:
			var gb := StyleBoxFlat.new()
			gb.draw_center = false
			gb.border_color = Color(gcol.r, gcol.g, gcol.b, 0.95 * dim)
			gb.set_border_width_all(int(maxf(2.0, 2.0 * _s)))
			gb.set_corner_radius_all(int(6.0 * _s))
			view.draw_style_box(gb, r2.grow(1.5 * _s))

	# 拖拽中：把「松手会落在哪几格」画出来（绿色=看起来放得下，红=看起来不行）。
	# ⚠️ 这只是预览，**不代替 C++ 的裁决** —— 松手后照样走 place/move，由 C++ 定夺。
	#
	# 书页本体走另一条路：页是异形的，画一个包围盒框会骗人
	# （L 形页的凹角明明空着，框却把它涂满）。所以逐格画它真正占的格。
	if not _drag.is_empty() and _drag_over == "page" and _drop_cell.x >= 0:
		var fits := _drag_fits()
		var hc: Color = MtPalette.SAFE if fits else MtPalette.DANGER
		if String(_drag.get("kind", "")) == "pagebody":
			var pi := int(_drag.get("index", -1))
			if pi >= 0 and pi < _pages.size():
				for rel in _pages[pi].get("cells_rel", []):
					var gx: int = _drop_cell.x + int(rel[0])
					var gy: int = _drop_cell.y + int(rel[1])
					if gx < 0 or gy < 0 or gx >= _bw or gy >= _bh:
						continue
					var rr := Rect2(ox + float(gx) * c, oy + float(gy) * c,
						c, c).grow(-2.0 * _s)
					view.draw_rect(rr, Color(hc.r, hc.g, hc.b, 0.26), true)
					view.draw_rect(rr, hc, false, 1.5 * _s)
		else:
			var dw := int(_drag.get("w", 1))
			var dh := int(_drag.get("h", 1))
			var dr := Rect2(ox + float(_drop_cell.x) * c, oy + float(_drop_cell.y) * c,
				c * float(dw), c * float(dh)).grow(-3.0 * _s)
			view.draw_rect(dr, Color(hc.r, hc.g, hc.b, 0.22), true)
			view.draw_rect(dr, hc, false, 2.0 * _s)


## 桌面：书页铺在上面的那块深色底板（深海古书封皮）。
func _draw_desk(view: Control) -> void:
	var r := _page_rect.grow(6.0 * _s)
	var desk_sb := UiKit.well_style(Color(0.025, 0.078, 0.110, 0.96),
		Color(MtPalette.BORDER.r, MtPalette.BORDER.g, MtPalette.BORDER.b, 0.72), int(10.0 * _s))
	view.draw_style_box(desk_sb, r)
	# 柔和海光径向微晕（无硬边切线，让桌面有深海书封质感）
	var center := r.position + r.size * 0.5
	var glow_r := minf(r.size.x, r.size.y) * 0.48
	view.draw_circle(center, glow_r, Color(MtPalette.ACCENT.r, MtPalette.ACCENT.g, MtPalette.ACCENT.b, 0.025))
	view.draw_circle(center, glow_r * 0.62, Color(MtPalette.ACCENT.r, MtPalette.ACCENT.g, MtPalette.ACCENT.b, 0.028))
	# 内框细线
	var inner_sb := StyleBoxFlat.new()
	inner_sb.draw_center = false
	inner_sb.border_color = Color(MtPalette.BORDER.r, MtPalette.BORDER.g, MtPalette.BORDER.b, 0.28)
	inner_sb.set_border_width_all(1)
	inner_sb.set_corner_radius_all(int(7.0 * _s))
	view.draw_style_box(inner_sb, r.grow(-5.0 * _s))
	# 中央极淡深海罗盘暗纹（仅作书封质感，不画格子）
	var wm_r := minf(r.size.x, r.size.y) * 0.22
	var wm_col := Color(MtPalette.ACCENT.r, MtPalette.ACCENT.g, MtPalette.ACCENT.b, 0.065)
	view.draw_arc(center, wm_r, 0.0, TAU, 36, wm_col, 1.4 * _s, true)
	view.draw_arc(center, wm_r * 0.62, 0.0, TAU, 28, wm_col, 1.0 * _s, true)
	# 四角精致金属包角
	var k := 14.0 * _s
	var corner_col := Color(MtPalette.ACCENT.r, MtPalette.ACCENT.g,
		MtPalette.ACCENT.b, 0.62)
	for sgn in [Vector2(1, 1), Vector2(-1, 1), Vector2(1, -1), Vector2(-1, -1)]:
		var px := r.position.x + 2.0 * _s if sgn.x > 0.0 else r.end.x - 2.0 * _s
		var py := r.position.y + 2.0 * _s if sgn.y > 0.0 else r.end.y - 2.0 * _s
		view.draw_line(Vector2(px, py), Vector2(px + sgn.x * k, py), corner_col, 2.0 * _s, true)
		view.draw_line(Vector2(px, py), Vector2(px, py + sgn.y * k), corner_col, 2.0 * _s, true)


## 落点参考点（**只在鼠标进入书页区时**画）。
##
## ★ 第二十七改：原来这里画的是「每格底色 + 每格格线」，30 个方格把整块铺满 ——
##   用户要的就是去掉它。现在平时一格不画，只在指针进来时用很淡的点标出落点。
##   纸是深青色的，所以有页的格用海光点，没页的格仍然用更淡的海光点。
func _draw_cell_dots(view: Control, c: float, ox: float, oy: float) -> void:
	if _hover_page < 0 and _hover_cell.x < 0 and _drag.is_empty():
		return
	var dr: float = GRID_DOT_R * _s
	for gy in range(_bh):
		for gx in range(_bw):
			var on_page := _page_owner(gx, gy) >= 0
			var dot: Color = Color(PAGE_INK.r, PAGE_INK.g, PAGE_INK.b, 0.45) \
				if on_page else Color(0.62, 0.86, 0.90, GRID_DOT_ALPHA)
			view.draw_circle(Vector2(ox + (float(gx) + 0.5) * c,
				oy + (float(gy) + 0.5) * c), dr, dot)


## 一张书页本体：纸面 → 做旧边 → 页内格线 → 内框 → 撕纸毛边 → 折角
##（投影在 `draw_page` 里统一先画）。
##
## 页的形状**不自己算** —— 覆盖关系一律读 C++ 给的 `page_grid`（`_page_owner()`），
## 这里只是把「这张页占哪些格」走成一条闭合折线，再按纸的样子画出来。
## `loop` 已经是**切掉折角之后**的折线，`flap` 是折回来的那一小片三角。
func _draw_page_sheet(view: Control, pi: int, loop: PackedVector2Array,
		flap: PackedVector2Array, c: float, ox: float, oy: float) -> void:
	if pi < 0 or pi >= _pages.size():
		return
	if (_pages[pi].get("cells_rel", []) as Array).is_empty():
		return
	var tint: Color = PAGE_TINTS[pi % PAGE_TINTS.size()]
	var hovered := (pi == _hover_page)
	if loop.size() < 3:
		# 轮廓走不通（形状不连通 / 有洞）：退回逐格画，功能不受影响。
		_draw_page_cells(view, pi, c, ox, oy, tint, hovered)
		return

	# 1) 纸面：圆角 + 撕边；贴图按格盘位置取，同一张页跨格连续。
	#    只做很轻的上亮下暗 —— 它是**一张薄纸**，不能靠明暗去暗示厚度。
	var paper := _deckle(_round_poly(loop, 4.0 * _s), pi, 1.1 * _s)
	var top := tint.lightened(0.05)
	var bot := tint.darkened(0.06)
	if hovered:
		top = top.lightened(0.08)
		bot = bot.lightened(0.08)
	var y0 := oy
	var y1 := oy + c * float(_bh)
	var tex: Texture2D = SpriteLib.tex(PAPER_SPRITE)
	var uvs := PackedVector2Array()
	var cols := PackedColorArray()
	for p in paper:
		var t := clampf((p.y - y0) / maxf(1.0, y1 - y0), 0.0, 1.0)
		cols.append(top.lerp(bot, t))
		uvs.append(Vector2(clampf((p.x - ox) / (c * float(_bw)), 0.0, 1.0),
			clampf((p.y - oy) / (c * float(_bh)), 0.0, 1.0)))
	if tex != null:
		view.draw_polygon(paper, cols, uvs, tex)
	else:
		view.draw_polygon(paper, cols)

	# 1b) 做旧：贴着纸边往里压一圈暗 —— 旧纸的边总是比中间深。
	#     两道都画在**纸内**（往里收了再描），否则会压到相邻那张页的纸面上。
	var aged_a := _round_poly(_inset_poly(loop, 4.0 * _s), 3.0 * _s)
	aged_a.append(aged_a[0])
	view.draw_polyline(aged_a, Color(PAGE_INK.r, PAGE_INK.g, PAGE_INK.b, 0.15),
		8.0 * _s, true)
	var aged_b := _round_poly(_inset_poly(loop, 2.0 * _s), 2.0 * _s)
	aged_b.append(aged_b[0])
	view.draw_polyline(aged_b, Color(PAGE_INK.r, PAGE_INK.g, PAGE_INK.b, 0.18),
		4.0 * _s, true)

	# 2) 页内格线 + 一道海浪水印（主题落点）
	_draw_page_ruling(view, pi, c, ox, oy)
	_draw_page_wave(view, pi, c, ox, oy)

	# 3) 内框：往里收一圈的海光细线 + 拐角上的小圆点（印在纸上的双线框）。
	#    收得比描边深不少 —— 贴着边画就变成玻璃砖的「高光边」了。
	var inset := _inset_poly(loop, 7.0 * _s)
	var inner := _round_poly(inset, 3.0 * _s)
	inner.append(inner[0])
	view.draw_polyline(inner, Color(PAGE_LINE.r, PAGE_LINE.g, PAGE_LINE.b, 0.26),
		1.0 * _s, true)
	for q in inset:
		view.draw_circle(q, 1.7 * _s,
			Color(PAGE_LINE.r, PAGE_LINE.g, PAGE_LINE.b, 0.48))

	# 4) 撕纸边：彩纸撕开露出的**浅色纸芯** —— 小尺寸下唯一还看得见的「这是纸」。
	#    先压一道很细的墨线把相邻两张页分开，再把浅色毛边盖在上面。
	var edge := paper.duplicate()
	edge.append(paper[0])
	view.draw_polyline(edge, Color(PAGE_INK.r, PAGE_INK.g, PAGE_INK.b, 0.80),
		3.0 * _s, true)
	view.draw_polyline(edge, tint.lightened(0.34), 1.7 * _s, true)
	if hovered:
		view.draw_polyline(edge, Color(MtPalette.ACCENT.r, MtPalette.ACCENT.g,
			MtPalette.ACCENT.b, 0.95), 2.6 * _s, true)

	# 5) 折角：纸背的浅色小三角 + 折痕下的一道投影
	if flap.size() == 3:
		view.draw_colored_polygon(_shift_poly(flap, Vector2(1.5, 2.5) * _s),
			Color(PAGE_INK.r, PAGE_INK.g, PAGE_INK.b, 0.42))
		view.draw_colored_polygon(flap, tint.lightened(0.50))
		var fold := flap.duplicate()
		fold.append(flap[0])
		view.draw_polyline(fold, Color(PAGE_INK.r, PAGE_INK.g, PAGE_INK.b, 0.55),
			1.0 * _s, true)


## 页内格线：同一张页里相邻两格之间的那条线（不画页的外轮廓）。
func _draw_page_ruling(view: Control, pi: int, c: float, ox: float, oy: float) -> void:
	var ink := Color(PAGE_LINE.r, PAGE_LINE.g, PAGE_LINE.b, 0.16)
	var w := maxf(1.0, 1.0 * _s)
	for gy in range(_bh):
		for gx in range(_bw):
			if _page_owner(gx, gy) != pi:
				continue
			if _page_owner(gx + 1, gy) == pi:
				var xx := ox + float(gx + 1) * c
				view.draw_line(Vector2(xx, oy + float(gy) * c),
					Vector2(xx, oy + float(gy + 1) * c), ink, w)
			if _page_owner(gx, gy + 1) == pi:
				var yy := oy + float(gy + 1) * c
				view.draw_line(Vector2(ox + float(gx) * c, yy),
					Vector2(ox + float(gx + 1) * c, yy), ink, w)


## 页内的一行海浪水印：每排格子中间一道正弦波，只画在这张页真正占的格子里。
## 相位按全局 x 算，所以同一张页跨格时波是连着的。
func _draw_page_wave(view: Control, pi: int, c: float, ox: float, oy: float) -> void:
	var col := Color(PAGE_LINE.r, PAGE_LINE.g, PAGE_LINE.b, 0.26)
	for gy in range(_bh):
		var x0 := 0
		while x0 < _bw:
			if _page_owner(x0, gy) != pi:
				x0 += 1
				continue
			var x1 := x0
			while x1 < _bw and _page_owner(x1, gy) == pi:
				x1 += 1
			var xa := ox + float(x0) * c + 7.0 * _s
			var xb := ox + float(x1) * c - 7.0 * _s
			x0 = x1
			if xb - xa < 6.0:
				continue
			var yc := oy + (float(gy) + 0.5) * c
			var pts := PackedVector2Array()
			var n := maxi(8, int((xb - xa) / (4.0 * _s)))
			for k in range(n + 1):
				var x := lerpf(xa, xb, float(k) / float(n))
				pts.append(Vector2(x, yc + sin(x / (9.0 * _s)) * 3.4 * _s))
			view.draw_polyline(pts, col, 1.1 * _s, true)


## 轮廓走不通时的兜底：逐格画纸块（形状仍然只读 `_page_owner()`）。
func _draw_page_cells(view: Control, pi: int, c: float, ox: float, oy: float,
		tint: Color, hovered: bool) -> void:
	var edge_col := Color(MtPalette.ACCENT.r, MtPalette.ACCENT.g,
		MtPalette.ACCENT.b, 0.95) if hovered \
		else Color(PAGE_INK.r, PAGE_INK.g, PAGE_INK.b, 0.85)
	for gy in range(_bh):
		for gx in range(_bw):
			if _page_owner(gx, gy) != pi:
				continue
			var r := Rect2(ox + float(gx) * c, oy + float(gy) * c, c, c)
			view.draw_rect(r, tint, true)
			view.draw_rect(r, edge_col, false, 1.8 * _s)


# ------------------------------------------------------------ 书页轮廓几何

## 把这张页真正占的格子走成一条**闭合折线**（只留拐角），格盘局部像素坐标。
##
## 走法：每格把「邻居不归这张页」的那条边记成一条有向边（顺时针），再从任意一条
## 边出发首尾相接。走不通、或者围出来的面积和格数对不上，就返回空数组 ——
## 调用方退回逐格画，绝不画出一条错的轮廓。
func _page_loop(pi: int, c: float, ox: float, oy: float) -> PackedVector2Array:
	var edges := {}
	var total := 0
	var cell_n := 0
	for gy in range(_bh):
		for gx in range(_bw):
			if _page_owner(gx, gy) != pi:
				continue
			cell_n += 1
			if _page_owner(gx, gy - 1) != pi:
				_push_edge(edges, Vector2i(gx, gy), Vector2i(gx + 1, gy))
				total += 1
			if _page_owner(gx + 1, gy) != pi:
				_push_edge(edges, Vector2i(gx + 1, gy), Vector2i(gx + 1, gy + 1))
				total += 1
			if _page_owner(gx, gy + 1) != pi:
				_push_edge(edges, Vector2i(gx + 1, gy + 1), Vector2i(gx, gy + 1))
				total += 1
			if _page_owner(gx - 1, gy) != pi:
				_push_edge(edges, Vector2i(gx, gy + 1), Vector2i(gx, gy))
				total += 1
	if total < 4 or edges.is_empty():
		return PackedVector2Array()

	var start: Vector2i = edges.keys()[0]
	var cur := start
	var raw: Array[Vector2i] = []
	while raw.size() <= total:
		raw.append(cur)
		var outs: Array = edges.get(cur, [])
		if outs.is_empty():
			return PackedVector2Array()
		var nxt: Vector2i = outs.pop_back()
		edges[cur] = outs
		cur = nxt
		if cur == start:
			break
	if cur != start or raw.size() != total:
		return PackedVector2Array()
	for k in edges.keys():
		if not (edges[k] as Array).is_empty():
			return PackedVector2Array()

	# 面积对账：围出来的面积必须正好等于格数，否则说明走出了一圈假的轮廓
	var area2 := 0
	var n := raw.size()
	for i in range(n):
		var a := raw[i]
		var b := raw[(i + 1) % n]
		area2 += a.x * b.y - b.x * a.y
	if absi(area2) != cell_n * 2:
		return PackedVector2Array()
	if area2 < 0:
		raw.reverse()

	var out := PackedVector2Array()
	for i in range(n):
		var p := raw[i]
		var prev := raw[(i - 1 + n) % n]
		var next := raw[(i + 1) % n]
		if (p - prev) != (next - p):      # 去掉共线点，只留真正的拐角
			out.append(Vector2(ox + float(p.x) * c, oy + float(p.y) * c))
	if out.size() < 3:
		return PackedVector2Array()
	return out


func _push_edge(edges: Dictionary, a: Vector2i, b: Vector2i) -> void:
	if not edges.has(a):
		edges[a] = []
	(edges[a] as Array).append(b)


func _shift_poly(poly: PackedVector2Array, d: Vector2) -> PackedVector2Array:
	var out := PackedVector2Array()
	for p in poly:
		out.append(p + d)
	return out


## 把**最靠左上**的那个拐角切掉一个小三角（折角）。
##
## 返回 `[切完的折线, 折回来的那片三角]`。挑「x+y 最小」的顶点：简单多边形在
## 这个方向上的极值点一定是凸角，切出来的折角永远朝外，不会翻进纸里。
func _chamfer_corner(poly: PackedVector2Array, k: float) -> Array:
	var n := poly.size()
	if n < 3:
		return [poly, PackedVector2Array()]
	var best := 0
	var best_v := INF
	for i in range(n):
		var v := poly[i].x + poly[i].y
		if v < best_v:
			best_v = v
			best = i
	var p := poly[best]
	var prev := poly[(best - 1 + n) % n]
	var next := poly[(best + 1) % n]
	var u := (prev - p).normalized()
	var w := (next - p).normalized()
	var kk := minf(k, minf(p.distance_to(prev), p.distance_to(next)) * 0.4)
	var a := p + u * kk
	var b := p + w * kk
	var out := PackedVector2Array()
	for i in range(n):
		if i == best:
			out.append(a)
			out.append(b)
		else:
			out.append(poly[i])
	return [out, PackedVector2Array([a, b, p + (u + w) * kk])]


## 拐角倒圆：每个拐角换成一段四分之一圆弧。
func _round_poly(poly: PackedVector2Array, r: float) -> PackedVector2Array:
	var out := PackedVector2Array()
	var n := poly.size()
	for i in range(n):
		var p := poly[i]
		var prev := poly[(i - 1 + n) % n]
		var next := poly[(i + 1) % n]
		var u := (p - prev).normalized()
		var v := (next - p).normalized()
		var rr := minf(r, minf(p.distance_to(prev), p.distance_to(next)) * 0.45)
		var ctr := p - u * rr + v * rr
		out.append(p - u * rr)
		out.append(ctr + (-v * cos(PI / 6.0) + u * sin(PI / 6.0)) * rr)
		out.append(ctr + (-v * cos(PI / 3.0) + u * sin(PI / 3.0)) * rr)
		out.append(p + v * rr)
	return out


## 往里收一圈（顺时针折线，内侧 = 行进方向左手边）。
func _inset_poly(poly: PackedVector2Array, d: float) -> PackedVector2Array:
	var out := PackedVector2Array()
	var n := poly.size()
	for i in range(n):
		var p := poly[i]
		var u := (p - poly[(i - 1 + n) % n]).normalized()
		var v := (poly[(i + 1) % n] - p).normalized()
		out.append(p + (Vector2(-u.y, u.x) + Vector2(-v.y, v.x)) * d)
	return out


## 毛边：把长边切成小段并做确定性的小幅抖动，让纸边不是一条死直线。
func _deckle(poly: PackedVector2Array, seedv: int, amp: float) -> PackedVector2Array:
	var out := PackedVector2Array()
	var n := poly.size()
	var step := 7.0 * _s
	for i in range(n):
		var a := poly[i]
		var b := poly[(i + 1) % n]
		out.append(a)
		var d := b - a
		var steps := int(d.length() / step)
		if steps < 2:
			continue
		var nrm := Vector2(-d.y, d.x).normalized()
		for k in range(1, steps):
			var t := float(k) / float(steps)
			out.append(a + d * t + nrm * (_jitter(seedv * 7919 + i * 131 + k, 3) * amp))
	return out


## 由 BagView 在它自己的 `_draw()` 里回调。坐标是 BagView 局部坐标。
func draw_bag(view: Control) -> void:
	if view == null:
		return
	var r := Rect2(Vector2.ZERO, view.size)
	# 袋身：圆角深海凹槽（拖拽中去掉高亮外框，沿用既有交互约束）
	var bag_sb := StyleBoxFlat.new()
	bag_sb.bg_color = Color(0.028, 0.084, 0.116, 0.94)
	bag_sb.set_corner_radius_all(int(10.0 * _s))
	bag_sb.anti_aliasing = true
	if _drag.is_empty():
		bag_sb.border_color = Color(MtPalette.BORDER.r, MtPalette.BORDER.g, MtPalette.BORDER.b, 0.62)
		bag_sb.set_border_width_all(1)
	view.draw_style_box(bag_sb, r)
	# 袋口抽绳微饰：两侧渐隐细线 + 中央海光扣点
	var y_mouth := 10.0 * _s
	view.draw_line(Vector2(14.0 * _s, y_mouth),
		Vector2(r.size.x - 14.0 * _s, y_mouth),
		Color(MtPalette.ACCENT.r, MtPalette.ACCENT.g, MtPalette.ACCENT.b, 0.30), 1.4 * _s, true)
	var mid_x := r.size.x * 0.5
	var d := 3.2 * _s
	view.draw_colored_polygon(PackedVector2Array([
		Vector2(mid_x, y_mouth - d), Vector2(mid_x + d, y_mouth),
		Vector2(mid_x, y_mouth + d), Vector2(mid_x - d, y_mouth),
	]), Color(MtPalette.ACCENT.r, MtPalette.ACCENT.g, MtPalette.ACCENT.b, 0.55))
	if _stash.is_empty():
		var font: Font = view.get_theme_default_font()
		# 空袋子别只留一个 11px 的「袋子是空的」——利用这块常驻空间给出
		# 下一步该做什么，让早期的大空栏也有信息价值。
		var fsz := UiKit.fs(17, _s)
		var fsmall := UiKit.fs(13, _s)
		var lines: Array = [
			["袋子是空的", fsz, Color(0.68, 0.88, 0.90, 0.92)],
			["拾取或购买道具后，会先进入这里", fsmall, Color(0.56, 0.74, 0.78, 0.86)],
			["拖到上方书页即可生效 · 按 B 整理", fsmall, Color(0.56, 0.74, 0.78, 0.86)],
		]
		var yy: float = r.size.y * 0.42
		for ln in lines:
			var txt: String = String(ln[0])
			var sz: int = int(ln[1])
			var tw: float = font.get_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, -1, sz).x
			view.draw_string(font, Vector2((r.size.x - tw) * 0.5, yy + float(sz) * 0.36),
				txt, HORIZONTAL_ALIGNMENT_LEFT, -1, sz, ln[2])
			yy += float(sz) * 1.75


## 拖拽影子里那层「按书页真实形状逐格画」的展示层，由 GhostShapeView 回调。
##
## 为什么需要它：`_drag_ghost` 是个 Panel，样式盒只能画一个矩形（包围盒）。
## 折角页 3 格、包围盒 2×2 —— 影子看起来是 4 格，落点预览却是 3 格，
## 玩家会以为「拖的时候是 4 格、放下变 3 格」。这里逐格画 cells_rel，
## 影子的形状就和落点预览、和真正摆下去的样子完全一致。
##
## 坐标是**本层局部**（本层被 PRESET_FULL_RECT 撑满 `_drag_ghost` 的包围盒），
## 所以格 (rx, ry) 就画在 `(rx*c, ry*c)`，不需要再加落点偏移 —— 偏移在
## `_drag_ghost.position` 上，已经由父节点承担了。
##
## `_ghost_cells` 为空（道具/材料/书页上的一件）时什么都不画，
## 沿用 Panel 自己的矩形外观 —— 那些东西本来就是矩形占格。
func draw_ghost_cells(view: Control) -> void:
	if view == null or _ghost_cells.is_empty():
		return
	var c := _cell_px()
	if c <= 0.0:
		return
	var body := _ghost_body
	var edge := _ghost_edge
	var fill := Color(body.r, body.g, body.b, 0.62)
	var thick := 2.0 * _s
	var inset := 2.0 * _s
	for rel in _ghost_cells:
		if rel is not Array or (rel as Array).size() < 2:
			continue
		var rr := Rect2(float(int(rel[0])) * c, float(int(rel[1])) * c,
			c, c).grow(-inset)
		if rr.size.x <= 0.0 or rr.size.y <= 0.0:
			continue
		view.draw_rect(rr, fill, true)
		view.draw_rect(rr, edge, false, thick)


## 这件物件是不是已经「用完」（耐久耗尽）—— 耗尽后还占格但不再提供加成。
func _spent(p: Dictionary) -> bool:
	var dur := int(p.get("durability", 0))
	if dur <= 0:
		return false
	return int(p.get("durability_left", dur)) <= 0


# ================================================================ 坐标

## 一格在屏幕上的边长（格盘局部坐标系，也是拖拽影子的尺度）。
func _cell_px() -> float:
	if _page_rect.size.x <= 0.0 or _page_rect.size.y <= 0.0:
		return 0.0
	return minf(_page_rect.size.x / float(_bw), _page_rect.size.y / float(_bh))


func _cell_at(local: Vector2) -> Vector2i:
	var c := _cell_px()
	if c <= 0.0:
		return Vector2i(-1, -1)
	var gx := int(floor((local.x - _page_rect.position.x) / c))
	var gy := int(floor((local.y - _page_rect.position.y) / c))
	if gx < 0 or gy < 0 or gx >= _bw or gy >= _bh:
		return Vector2i(-1, -1)
	return Vector2i(gx, gy)


## 哪个 placements 盖住了这一格（-1 = 空格）。
## 鼠标（面板局部坐标）落在哪个袋子图标上，-1 = 没命中。
##
## 为何不用 `mouse_entered` 信号：拖拽中鼠标一直被拖拽层截着，
## 图标的 hover 信号不会再发 —— 而「松手落在哪件武器上」恰恰要在拖拽中判。
func _bag_icon_at(local: Vector2) -> int:
	for i in range(_bag_icons.size()):
		var c: Control = _bag_icons[i]
		if c == null or not is_instance_valid(c):
			continue
		var r := Rect2(_box.position + c.position, c.size)
		if r.has_point(local):
			return i
	return -1


func _placement_at(cell: Vector2i) -> int:
	for i in range(_placements.size()):
		var p: Dictionary = _placements[i]
		var px := int(p.get("x", 0))
		var py := int(p.get("y", 0))
		var pw := int(p.get("w", 1))
		var ph := int(p.get("h", 1))
		if cell.x >= px and cell.x < px + pw and cell.y >= py and cell.y < py + ph:
			return i
	return -1


## 这块区域在格盘上是不是**既没有页冲突、也没放东西**（纯几何搜索）。
##
## ⚠️ 第六十轮起它多了两条用途，必须分清：
##   · `_drag_fits()` 用它 —— 加上「每格都要有书页」，那是**给玩家看的预览色**；
##   · 别处不要用它代替 `_area_free()`，**放不放得下最终仍由 C++ 裁决**。
func _area_free(x: int, y: int, w: int, h: int, skip_index: int = -1) -> bool:
	if x < 0 or y < 0 or x + w > _bw or y + h > _bh:
		return false
	for i in range(_placements.size()):
		if i == skip_index:
			continue
		var p: Dictionary = _placements[i]
		var px := int(p.get("x", 0))
		var py := int(p.get("y", 0))
		var pw := int(p.get("w", 1))
		var ph := int(p.get("h", 1))
		if x < px + pw and px < x + w and y < py + ph and py < y + h:
			return false
	return true


## 格 (x,y) 被哪张书页覆盖（-1 = 没有任何页）。
## 优先读 C++ 推过来的 `page_grid` —— 那是产品的权威答案；
## 只有在它没给（旧版 C++ / 空数组）时才退回本地按 `cells_rel` 数一遍。
func _page_owner(x: int, y: int) -> int:
	if x < 0 or y < 0 or x >= _bw or y >= _bh:
		return -1
	if y < _page_grid.size():
		var row: Variant = _page_grid[y]
		if row is Array and x < (row as Array).size():
			return int((row as Array)[x])
	# 兜底：本地按每张页的相对格列表找。
	for pi in range(_pages.size()):
		var pg: Dictionary = _pages[pi]
		var x0 := int(pg.get("x", 0))
		var y0 := int(pg.get("y", 0))
		for rel in pg.get("cells_rel", []):
			if x0 + int(rel[0]) == x and y0 + int(rel[1]) == y:
				return pi
	return -1


## 按「鼠标最后一次落在哪」重算悬停三值（第六十三轮）。
##
## 为什么需要它：`_hover_cell` / `_hover` / `_hover_page` 这三个值是**缓存**，
## 只在 motion 事件里更新。可数据变了（挪完一件道具 → 后端回新 `pages`）
## 之后缓存还停在旧的下标上，而 `_pages` 已经是另一份 —— 于是「鼠标明明在
## 这张页上」和「`_hover_page` 指向的那张」分家，按 R 转的是别的页，或者
## 因为下标越界而直接提示「把鼠标移到书页上」（用户报的正是这个）。
##
## 不变式（改这里的时候守住）：只要 `_pointer` 有效，就有
##   `_hover_cell == _cell_at(_pointer - _page.position)`
##   `_hover_page == _page_owner(_hover_cell.x, _hover_cell.y)`   ← **无条件**
##   `_hover      == _placement_at(_hover_cell)`
## `_hover_page` 以前只在「没命中道具」时才算（那是给副标题用的：
## 悬停在道具上时该显示道具信息，不是页信息）。但 R 键要的是「鼠标底下是哪张页」，
## 和有没有命中道具无关 —— 两个语义共用了一个变量，现在统一按「页」算，
## 副标题的分支判断留在 `_refresh_detail()` 里。
func _resync_hover_from_pointer() -> void:
	if _page == null:
		return
	if _pointer == Vector2.INF:
		return
	var cell := _cell_at(_pointer - _page.position)
	if cell.x < 0 or cell.y < 0:
		_hover_cell = Vector2i(-1, -1)
		_hover = -1
		_hover_page = -1
		return
	_hover_cell = cell
	_hover = _placement_at(cell)
	_hover_page = _page_owner(cell.x, cell.y)


## 拖动中的这一件，松手之后「看起来」放得下吗？
##
## 两种被拖的东西判法不同：
##   · 道具 —— ①每格都落在某张书页上；②不与别的道具重叠（书页取不到就算了，
##     同处两张页本来就不可能同时存在，`_page_owner` 已经有答案）。
##   · 书页本体 —— ①形状每一格都在格盘内；②这些格子上没有别的页。
##     页**不需要**垫在别的页上，它自己就是那一层。
##
## 只用来给预览框/影子描边上色 —— **不是判定**。真正的裁决在 C++。
func _drag_fits() -> bool:
	if _drag.is_empty() or _drop_cell.x < 0:
		return false
	if String(_drag.get("kind", "")) == "pagebody":
		return _page_fits(int(_drag.get("index", -1)), _drop_cell)
	if String(_drag.get("kind", "")) == "stash":
		var block_reason := String(_drag.get("place_block_reason", ""))
		if not block_reason.is_empty():
			return false
	var w := maxi(1, int(_drag.get("w", 1)))
	var h := maxi(1, int(_drag.get("h", 1)))
	var skip := int(_drag.get("index", -1)) \
		if String(_drag.get("kind", "")) == "page" else -1
	if not _area_free(_drop_cell.x, _drop_cell.y, w, h, skip):
		return false
	for gy in range(_drop_cell.y, _drop_cell.y + h):
		for gx in range(_drop_cell.x, _drop_cell.x + w):
			if _page_owner(gx, gy) < 0:
				return false
	return true


## 拖拽中副标题的那句话：**为什么放不下 / 松手会怎样**。
##
## ★ 第三十九改。`_drag_fits()` 只给 bool，玩家看到的是"框变红了"——
##   红色说明"不行"，不说明"为什么、怎么办"。而判据就在同一个函数里，
##   展开成一句话几乎是免费的。
##
## ⚠️ 这里只**解释** `_drag_fits()` 的结论，不另外判一次规则。
##   真正的裁决始终在 C++ `book_can_place()`，松手后按 `reason` 报。
func _drag_hint() -> String:
	if _drag.is_empty():
		return ""
	var nm := String(_drag.get("name", "这件东西"))
	if String(_drag.get("kind", "")) == "pagebody":
		var pi := int(_drag.get("index", -1))
		var pname := "书页"
		if pi >= 0 and pi < _pages.size():
			pname = String((_pages[pi] as Dictionary).get("name", "书页"))
		if _drop_cell.x < 0:
			return "把「%s」拖到格盘上" % pname
		if _drag_fits():
			return "松手铺上「%s」" % pname
		return "这里放不下这张页"
	# ★ 第四十二改：先看是不是落在**袋子**上。
	#   原来只判 `_drop_cell.x < 0` 就说"拖到书页上" —— 袋子里的落点
	#   `_drop_cell` 恒为 -1，于是拖到袋子上也显示"拖到书页上"，
	#   玩家以为袋子不能放，干脆不试。
	if _drag_over == "bag":
		var di := int(_drop_bag)
		if di >= 0 and di < _bag_icons.size():
			var dsi := _stash_index_of(di)
			if dsi >= 0 and dsi < _stash.size():
				var dname := String((_stash[dsi] as Dictionary).get("name", ""))
				var sb := int(_drag.get("bag_index", -1))
				var db := _stash_index_of_bag(di)
				if sb == db:
					return "放回原处"
				return "松手放在「%s」旁边" % dname
		# ★ 第六十三改：落在袋子**空处**是正当操作（自由摆放），
		#   不能再掉到下面那个"拖到书页上"的分支 —— 那句是写给格盘的，
		#   而实测 `over='bag'` 时它照样会返回，提示与状态自相矛盾。
		return "松手放在这里"
	if _drop_cell.x < 0:
		return "拖到书页上放下「%s」" % nm
	if String(_drag.get("kind", "")) == "stash":
		var block_reason := String(_drag.get("place_block_reason", ""))
		if not block_reason.is_empty():
			return block_reason
	var w := maxi(1, int(_drag.get("w", 1)))
	var h := maxi(1, int(_drag.get("h", 1)))
	# 先看有没有格没铺页 —— 这是"拖不动"最常见的那个原因，优先说它。
	for gy in range(_drop_cell.y, _drop_cell.y + h):
		for gx in range(_drop_cell.x, _drop_cell.x + w):
			if _page_owner(gx, gy) < 0:
				return "这几格没有书页 —— 先铺一张页再放「%s」" % nm
	var skip := int(_drag.get("index", -1)) \
		if String(_drag.get("kind", "")) == "page" else -1
	if not _area_free(_drop_cell.x, _drop_cell.y, w, h, skip):
		var who := _occupant_name(_drop_cell.x, _drop_cell.y, w, h, skip)
		if who.is_empty():
			return "这里被别的东西占着"
		return "这里被「%s」占着" % who
	if _drag_fits():
		return "松手放下「%s」" % nm
	return "这里放不下"


## 落点矩形里第一件挡路的东西叫什么（只用于提示文案）。
func _occupant_name(x: int, y: int, w: int, h: int, skip: int) -> String:
	for i in range(_placements.size()):
		if i == skip:
			continue
		var p: Dictionary = _placements[i]
		var px := int(p.get("x", 0))
		var py := int(p.get("y", 0))
		var pw := maxi(1, int(p.get("w", 1)))
		var ph := maxi(1, int(p.get("h", 1)))
		if px < x + w and x < px + pw and py < y + h and y < py + ph:
			return String(p.get("name", ""))
	return ""


## 某张书页摆到 `at` 时，几何上看得过去吗？
## `skip_index` = 正在被挪动的那张页自己（拿它自己的格去和它自己比会永远重叠）。
func _page_fits(skip_index: int, at: Vector2i) -> bool:
	if skip_index < 0 or skip_index >= _pages.size():
		return false
	var pg: Dictionary = _pages[skip_index]
	var cells: Array = pg.get("cells_rel", [])
	if cells.is_empty():
		return false
	for rel in cells:
		var gx: int = at.x + int(rel[0])
		var gy: int = at.y + int(rel[1])
		if gx < 0 or gy < 0 or gx >= _bw or gy >= _bh:
			return false
		var owner_pi := _page_owner(gx, gy)
		if owner_pi >= 0 and owner_pi != skip_index:
			return false
	return true


# ================================================================ 输入

## 格盘上的鼠标：悬停高亮 + 按下即开始拖。
##
## 第六十轮起格盘上叠了两层东西，按下的含义要分开：
##   · 按下点落在**已摆好的道具**上 → 拖那件道具（kind = "page"）；
##   · 落在**空白页格**上 → 拖那张书页本体（kind = "pagebody"）；
##   · 落在没有页的格子上 → 什么也不做（那里本来就不该有东西）。
## 右键点书页 = 把那张页转 90°（用户 m02755 选的「带旋转」）。
func _on_page_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion:
		var mm := event as InputEventMouseMotion
		var cell := _cell_at(mm.position)
		var hit := _placement_at(cell) if cell.x >= 0 else -1
		# ★ 第六十三轮：`_hover_page` 改成**无条件**算 —— 鼠标底下是哪张页，
		#   就记哪张，不管有没有命中道具。以前只在 `hit < 0` 时算，于是
		#   「鼠标在道具上」时 `_hover_page` 会停在**上一个**值上，R 键就转了
		#   鼠标根本没停的那张页（用户报的「挪完页按 R 转不了」的一个来源）。
		#   副标题要「悬停道具时显示道具信息」的分支判断留在 `_refresh_detail()`。
		var pg := _page_owner(cell.x, cell.y) if cell.x >= 0 else -1
		if cell != _hover_cell or hit != _hover or pg != _hover_page:
			_hover_cell = cell
			_hover = hit
			_hover_page = pg
			_refresh_detail()
			_page.queue_redraw()
		return
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if not mb.pressed:
			return
		var cell := _cell_at(mb.position)
		if mb.button_index == MOUSE_BUTTON_RIGHT:
			# 右键点**已摆好的道具**：查它的合成/升阶信息（第六十三轮）。
			# 这一支必须排在「右键点空白页格 = 旋转」**前面** —— 两者都是右键，
			# 靠「按在哪里」区分：按在道具上问信息，按在页的空白格上转页。
			if cell.x >= 0:
				var hit := _placement_at(cell)
				if hit >= 0:
					_show_craft("page", hit)
					get_viewport().set_input_as_handled()
					return
			# 右键放在页面上 = 旋转这张页。
			if cell.x < 0:
				return
			var owner_pi := _page_owner(cell.x, cell.y)
			if owner_pi < 0:
				return
			_do_rotate_page(owner_pi)
			get_viewport().set_input_as_handled()
			return
		if mb.button_index != MOUSE_BUTTON_LEFT:
			return
		if cell.x < 0:
			return
		var c := _cell_px()
		if c <= 0.0:
			return
		var hit := _placement_at(cell)
		if hit >= 0:
			# ---- 拖已摆好的道具 ----
			var p: Dictionary = _placements[hit]
			var px := int(p.get("x", 0))
			var py := int(p.get("y", 0))
			var pw := maxi(1, int(p.get("w", 1)))
			var ph := maxi(1, int(p.get("h", 1)))
			var tl := _page_rect.position + Vector2(float(px) * c, float(py) * c)
			var bs := Vector2(float(pw) * c, float(ph) * c)
			if bs.x <= 0.0 or bs.y <= 0.0:
				return
			var grab := Vector2((mb.position.x - tl.x) / bs.x,
				(mb.position.y - tl.y) / bs.y)
			# 事件坐标是 `_page` 局部坐标，`_update_drag()` 要的是**本面板**坐标。
			_pointer = _page.position + mb.position
			_begin_drag("page", hit, grab)
			get_viewport().set_input_as_handled()
			return
		# ---- 拖书页本体 ----
		var pi := _page_owner(cell.x, cell.y)
		if pi < 0 or pi >= _pages.size():
			return
		var pgd: Dictionary = _pages[pi]
		# `index` 是 C++ 给的**页数组下标**，它和 `_pages` 的数组下标目前一致，
		# 但用产品给的更保险（排序/过滤变了也不会错位）。
		var pgi := int(pgd.get("index", pi))
		var pgx := int(pgd.get("x", 0))
		var pgy := int(pgd.get("y", 0))
		var pgw := maxi(1, int(pgd.get("w", 1)))
		var pgh := maxi(1, int(pgd.get("h", 1)))
		var ptl := _page_rect.position + Vector2(float(pgx) * c, float(pgy) * c)
		var pbs := Vector2(float(pgw) * c, float(pgh) * c)
		if pbs.x <= 0.0 or pbs.y <= 0.0:
			return
		var pgrab := Vector2((mb.position.x - ptl.x) / pbs.x,
			(mb.position.y - ptl.y) / pbs.y)
		_pointer = _page.position + mb.position
		_begin_drag("pagebody", pgi, pgrab)
		get_viewport().set_input_as_handled()


func _on_page_mouse_exit() -> void:
	# ★ 第六十三轮：`_hover_page` 也一起清。它以前在鼠标离开格盘后还留着旧值，
	#   于是「鼠标已经不在盘上」却仍能被 R 键当成命中 —— 转的是玩家看不见的页。
	#   这里**不关**合成信息浮层：鼠标移到浮层上去看信息是很正常的动作，
	#   离开格盘就收走的话根本没法看。
	if _hover != -1 or _hover_cell.x >= 0 or _hover_page != -1:
		_hover = -1
		_hover_cell = Vector2i(-1, -1)
		_hover_page = -1
		_refresh_detail()
		if _page != null:
			_page.queue_redraw()


func _on_bag_icon_input(event: InputEvent, idx: int) -> void:
	if not (event is InputEventMouseButton):
		return
	var mb := event as InputEventMouseButton
	# ★ 第六十三轮：右键问「这件怎么升/怎么合」。必须排在左键判断**前面** ——
	#   否则右键在 `button_index != LEFT` 那里就被 return 掉了，浮层永远不会出现。
	# ★ 第三十四改：`idx` 是 `_bag_icons` 的下标，摊开后**不等于** `_stash` 下标。
	#   卡片在 `_rebuild_bag()` 里记了自己的 `stash_index`，这里必须读它。
	var si := _stash_index_of(idx)
	if si < 0:
		return
	if mb.pressed and mb.button_index == MOUSE_BUTTON_RIGHT:
		var it_r: Dictionary = _stash[si]
		if int(it_r.get("item_id", 0)) == 33 and api_ref != null:
			var bag_i := int(it_r.get("bag_index", -1))
			if bag_i >= 0:
				var res: Dictionary = api_ref.use_item(bag_i)
				_report(res, "武器 Cost 上限 +1！")
				accept_event()
				return
		_show_craft("bag", si)
		accept_event()
		return
	if not mb.pressed or mb.button_index != MOUSE_BUTTON_LEFT:
		return
	if idx < 0 or idx >= _bag_icons.size():
		return
	var card: Control = _bag_icons[idx]
	if card == null or not is_instance_valid(card):
		return
	var sz := Vector2(maxf(1.0, card.size.x), maxf(1.0, card.size.y))
	var grab := Vector2(mb.position.x / sz.x, mb.position.y / sz.y)
	# 事件坐标是图标卡的局部坐标；`_update_drag()` 要的是本面板坐标。
	# 注意 `card.position` 在 `_rebuild_bag()` 里已经算进了 `_bag_area.position`，
	# 所以这里只再叠 `_box.position`，不要再加一次袋子原点。
	_pointer = _box.position + card.position + mb.position
	# ★ 第七十改：把**图标下标**也带进去 —— 同格多张卡靠它区分 `bag_sub`。
	_begin_drag("stash", si, grab, idx)
	get_viewport().set_input_as_handled()


## `_stash` 第 `stash_idx` 格此刻被拖的是**摊开后的第几张**。
##
## 同 `bag_index` 可能对应多张图标卡（一格 count=N 摊开），
## 自由摆放要给它们各记一个位置 —— 键是 `(bag_index, sub)`。
## 这里从 `_bag_icons` 里找 meta 匹配的那张；找不到返回 0。
func _bag_sub_of_icon(icon_idx: int) -> int:
	# ★ 第七十改：**必须按图标下标取**，不能按 `stash_index` 遍历。
	#
	#   同格摊开的 N 张卡 `stash_index` 完全相同（都指向同一格），
	#   只有 `bag_sub` 不同。原来按 `stash_index` 找、找到就 break ⇒
	#   永远返回 sub=0 ⇒ 拖第 2 瓶时移动的是第 1 瓶的位置
	#   （用户：「我拖拽这个怎么变成了移动另外一个？」）。
	if icon_idx < 0 or icon_idx >= _bag_icons.size():
		return 0
	var c: Control = _bag_icons[icon_idx]
	if c == null or not is_instance_valid(c):
		return 0
	return int(c.get_meta("bag_sub", 0))


## 落点是否**瞄准**了第 `icon_idx` 张图标的中心区。
##
## 用于区分「合成」与「换位置」：合成要瞄准（落在图标内圈），
## 换位置随手一拖（落在外圈）也算数。判据只在表现层用，
## **能不能合**仍然全部由 C++ 判。
func _drop_aims_at_icon(icon_idx: int) -> bool:
	if icon_idx < 0 or icon_idx >= _bag_icons.size():
		return false
	var card: Control = _bag_icons[icon_idx]
	if card == null or not is_instance_valid(card):
		return false
	# `_pointer` 是面板坐标；卡片位置也要换成面板坐标（卡片挂在 `_box` 下）。
	var center: Vector2 = _box.position + card.position + card.size * 0.5
	var half: float = maxf(1.0, minf(card.size.x, card.size.y) * 0.5)
	var r: float = BAG_MERGE_RADIUS * half
	return _pointer.distance_to(center) <= r


## 第 `icon_idx` 张图标指向后端的哪个 `bag_index`。
##
## 与 `_stash_index_of()` 的区别：那个给的是 `_stash` 数组下标（查详情/查配方用），
## 这个给的是**后端背包下标**（重排、升阶、合成用）。
func _stash_index_of_bag(icon_idx: int) -> int:
	if icon_idx < 0 or icon_idx >= _bag_icons.size():
		return -1
	var card: Control = _bag_icons[icon_idx]
	if card == null or not is_instance_valid(card):
		return -1
	return int(card.get_meta("bag_index", -1))


## 第 `icon_idx` 张图标对应 `_stash` 的哪一格。
##
## 摊开之后两者不再一一对应（一格 count=N 会变成 N 张卡片）。
## 卡片上由 `_rebuild_bag()` 写入 `stash_index`；取不到时才退回下标本身
## （兼容"没摊开"的情况，也兼容老代码路径）。
func _stash_index_of(icon_idx: int) -> int:
	if icon_idx < 0 or icon_idx >= _bag_icons.size():
		return -1
	var card: Control = _bag_icons[icon_idx]
	if card == null or not is_instance_valid(card):
		return -1
	var v: Variant = card.get_meta("stash_index", icon_idx)
	return int(v)


func _on_bag_icon_hover(idx: int) -> void:
	# ★ 第三十四改：`idx` 是图标下标，先翻成 `_stash` 下标。
	var si := _stash_index_of(idx)
	if si < 0 or si >= _stash.size():
		return
	var it: Dictionary = _stash[si]
	# 袋子里的条目没有 placements 结构，临时拼一个给详情用
	var fake := {
		"name": it.get("name", "?"),
		"w": it.get("w", 1), "h": it.get("h", 1),
		"desc": it.get("desc", ""),
		"atk_bonus": it.get("atk_bonus", 0),
		"def_bonus": it.get("def_bonus", 0),
		"cooldown": it.get("cooldown", 0),
		"durability": 0,
	}
	_hover = -1
	_render_detail_dict(fake)
	if _page != null:
		_page.queue_redraw()


func _render_detail_dict(d: Dictionary) -> void:
	if _sub == null:
		return
	_sub.text = _compact_detail(d)
	_sub.add_theme_color_override("font_color", MtPalette.TEXT)


# ================================================================ 拖拽

## 开始拖。
##
## `kind`：
##   · `"stash"`    —— 从袋子拿起一件道具；
##   · `"page"`     —— 从书页上拿起已摆好的一件道具；
##   · `"pagebody"` —— 拿起一张书页本体（第六十轮）。
## `grab_n`：按下点在这件东西的块里归一化到 0~1 的位置，见 `_drag` 注释。
func _begin_drag(kind: String, index: int, grab_n: Vector2, icon_idx: int = -1) -> void:
	if not _drag.is_empty() or _drag_ghost == null:
		return
	# 开始拖了就把合成信息浮层收起来：它盖在格盘/袋子上半部，
	# 拖动中一直挡着落点预览会挡住玩家看「松手会落在哪」。
	_hide_craft()
	var src: Dictionary = {}
	if kind == "stash":
		if index < 0 or index >= _stash.size():
			return
		var it: Dictionary = _stash[index]
		src = {
			"kind": "stash", "index": index,
			"id": int(it.get("id", 0)),
			"w": maxi(1, int(it.get("w", 1))),
			"h": maxi(1, int(it.get("h", 1))),
			"rot": 0,
			"name": String(it.get("name", "?")),
			"sprite": String(it.get("sprite", "")),
			"grade": int(it.get("grade", 0)),
			# ★ 第六十一轮：拖拽中这三个字段决定“松手是摆放还是升阶”。
			#   `bag_index` 是后端背包下标（不是 stash 下标），升阶接口要的就是它。
			"bag_index": int(it.get("bag_index", -1)),
			# ★ 第六十八改：同格摊开的多张卡要靠 `bag_sub` 区分，否则位置共用。
			#   `index` 是 `_stash` 下标；同格多张卡要靠图标卡上的 meta 取 sub。
			"bag_sub": _bag_sub_of_icon(icon_idx),
			"is_material": bool(it.get("is_material", false)),
			"is_weapon": bool(it.get("is_weapon", false)),
			"place_block_reason": String(it.get("place_block_reason", "")),
			"cost": int(it.get("cost", 0)),
			"weapon_class_name": String(it.get("weapon_class_name", "")),
			# ★ 第六十二轮：药水合成用。**必须读后端给的这两个字段**，
			#   别自己写 `id == 1 or id == 2` —— 哪天「哪些算药水」「红级还能不能合」
			#   的规则变了，界面会静默地不认，且没有任何报错可查。
			#   `is_potion`：这是红药水/蓝药水；`can_merge`：是药水且还没到红级。
			#   两者与 `is_material` 互斥（材料不会同时是药水），分流顺序见 `_finish_drag()`。
			"is_potion": bool(it.get("is_potion", false)),
			"can_merge": bool(it.get("can_merge", false)),
		}
	elif kind == "page":
		if index < 0 or index >= _placements.size():
			return
		var p: Dictionary = _placements[index]
		src = {
			"kind": "page", "index": index,
			"id": int(p.get("id", 0)),
			"w": maxi(1, int(p.get("w", 1))),
			"h": maxi(1, int(p.get("h", 1))),
			"rot": int(p.get("rot", 0)),
			"name": String(p.get("name", "?")),
			"sprite": String(p.get("sprite", "")),
			"grade": int(p.get("grade", 0)),
			"is_weapon": bool(p.get("is_weapon", false)),
		}
	elif kind == "pagebody":
		if index < 0 or index >= _pages.size():
			return
		var pg: Dictionary = _pages[index]
		# 书页本体的尺寸是**旋转后的包围盒**（宽高由 C++ 算好一起送过来），
		# 别自己按 shape 再算一遍位图 —— 那份逻辑只能有一处。
		src = {
			"kind": "pagebody", "index": int(pg.get("index", index)),
			"id": -1,
			"w": maxi(1, int(pg.get("w", 1))),
			"h": maxi(1, int(pg.get("h", 1))),
			"shape": int(pg.get("shape", 0)),
			"rot": int(pg.get("rot", 0)),
			"name": String(pg.get("name", "书页")),
			"sprite": "",
		}
	if src.is_empty():
		return
	src["grab_n"] = Vector2(clampf(grab_n.x, 0.0, 0.999), clampf(grab_n.y, 0.0, 0.999))
	_drag_press_pointer = _pointer
	_drag_moved = false
	_drag = src
	_show_ghost(src)
	_update_drag()


## 影子的外观：填充色 / 描边色 / （书页本体才有的）异形格列表，一次算完。
##
## 第六十二轮把「算 body 色」从 `_show_ghost()` 和 `_update_drag()` 两处合并到这里：
## 两处各算一遍时，加第三条信息（异形格）很容易只改一处，于是「刚按下去是矩形、
## 鼠标一动变异形」—— 那种一闪而过的跳变最难查。
##
## 有异形格时把 Panel 自己的样式盒改成**全透明**：样式盒只能画矩形，
## 留着它会把折角页缺的那一格涂上色，影子看起来还是 2×2 四方块。
## 此时外观完全由 `draw_ghost_cells()` 负责。
##
## ⚠️ 只动样式盒和 `_ghost_cells`，**不动 `_drag_ghost.size/position`** ——
## 那两样是「松手落在哪」的语义，探针按它断言。
func _apply_ghost_look(d: Dictionary, edge: Color, body_alpha: float) -> void:
	var kind := String(d.get("kind", ""))
	var body: Color = FALLBACK_COLORS.get(int(d.get("id", 0)), Color(0.4, 0.5, 0.6))
	if kind == "pagebody":
		body = PAGE_TINTS[int(d.get("index", 0)) % PAGE_TINTS.size()]
	_ghost_body = body
	_ghost_edge = edge
	_ghost_cells = []
	if kind == "pagebody":
		var pi := int(d.get("index", -1))
		if pi >= 0 and pi < _pages.size():
			var cells: Variant = _pages[pi].get("cells_rel", [])
			if cells is Array and not (cells as Array).is_empty():
				_ghost_cells = cells
	if _drag_ghost != null:
		if _ghost_cells.is_empty():
			# ★ 第六十四改：**不画底色**，只留一圈细描边。
			#
			#   用户：「拖拽道具时，周围的颜色填充怎么又出现了？」
			#   袋子里的道具本体已经去掉填充（第六十改），
			#   而影子还是一块 0.88 alpha 的色块 + 8px 圆角 ——
			#   一拿起来就"长"出一块色块。
			#
			#   影子必须留着（否则拖动时手里什么都没有），但它只需要
			#   "这是被拿起的那件"这个信息 —— 一圈描边足够。
			_drag_ghost.add_theme_stylebox_override("panel",
				UiKit.panel_style(Color(body.r, body.g, body.b, 0.0),
					edge, 2, int(8.0 * _s)))
		else:
			# 形状层接管：矩形底和矩形描边都必须消失。
			_drag_ghost.add_theme_stylebox_override("panel",
				UiKit.panel_style(Color(0, 0, 0, 0), Color(0, 0, 0, 0), 0,
					int(8.0 * _s)))
	if _ghost_shape != null:
		_ghost_shape.queue_redraw()


func _show_ghost(d: Dictionary) -> void:
	if _drag_ghost == null:
		return
	_apply_ghost_look(d, MtPalette.ACCENT, 0.88)
	if _ghost_icon != null:
		_ghost_icon.texture = _item_texture(d)
	_drag_ghost.visible = true


## 每帧跟着鼠标更新影子 + 重算落点预览。
func _update_drag() -> void:
	if _drag.is_empty() or _drag_ghost == null:
		return
	if _pointer == Vector2.INF:
		return
	var m := _pointer
	var c := _cell_px()
	if c <= 0.0:
		return
	var dw := float(int(_drag.get("w", 1)))
	var dh := float(int(_drag.get("h", 1)))
	var bs := Vector2(c * dw, c * dh)
	var grab_n: Vector2 = _drag.get("grab_n", Vector2(0.5, 0.5))

	# ---- 先算「松手会落到哪」，再决定影子画在哪 ----------------
	var page_m := m - _page.position
	if _page_rect.grow(6.0 * _s).has_point(page_m):
		var cell := _cell_at(page_m)
		var gx := clampi(int(grab_n.x * dw), 0, int(dw) - 1)
		var gy := clampi(int(grab_n.y * dh), 0, int(dh) - 1)
		_drop_cell = Vector2i(cell.x - gx, cell.y - gy)
		_drag_over = "page"
		# 把落点夹回格盘内：玩家抓一件 1×3 的剑时手多半落在中间那格，
		# 直接减偏移会算出 y = -1 —— 这件东西其实「有一半在盘外」。
		# 真人拖拽的预期是"能放下就贴边放下"，所以这里夹一下；
		# 放不放得下（会不会跟别的东西重叠）仍然交给 C++ 判。
		if cell.x >= 0:
			_drop_cell.x = clampi(_drop_cell.x, 0, maxi(0, _bw - int(dw)))
			_drop_cell.y = clampi(_drop_cell.y, 0, maxi(0, _bh - int(dh)))
	elif _bag_hit.has_point(m):
		_drag_over = "bag"
		_drop_cell = Vector2i(-1, -1)
		_drop_bag = _bag_icon_at(m)
	else:
		_drag_over = ""
		_drop_cell = Vector2i(-1, -1)
		_drop_bag = -1
	if _drag_over != "bag":
		_drop_bag = -1

	# ---- 影子：在格盘上就**吸附到落点格**，别处才跟着手 ----------------
	#
	# 只跟手的话，影子中心和绿色落点预览框会错开最多半件物件 ——
	# 抓 1×3 的剑时差 1.5 格，玩家看到「影子在这儿、框在那儿」，
	# 松手落在哪一侧全靠猜。影子就是「松手之后它会去哪」的答案，
	# 它必须和 `_drop_cell` 完全重合。
	_drag_ghost.size = bs
	if _ghost_icon != null:
		var iside := maxf(8.0, minf(bs.x, bs.y) - 6.0 * _s)
		_ghost_icon.size = Vector2(iside, iside)
		_ghost_icon.position = (bs - _ghost_icon.size) * 0.5
		_ghost_icon.pivot_offset = _ghost_icon.size * 0.5
		_ghost_icon.rotation = float(((int(_drag.get("rot", 0)) % 4) + 4) % 4) * (PI * 0.5)
	if _drag_over == "page" and _drop_cell.x >= 0:
		_drag_ghost.position = _page.position + _page_rect.position \
			+ Vector2(float(_drop_cell.x) * c, float(_drop_cell.y) * c)
	else:
		_drag_ghost.position = m - Vector2(grab_n.x * bs.x, grab_n.y * bs.y)

	# 影子吸到落点之后会**盖住** `draw_page()` 里那圈落点预览框，
	# 于是「放不放得下」这个信息就没了。把它并进影子的描边色：
	# 绿 = 看起来放得下，红 = 看起来会撞。仍然只是预览，裁决在 C++。
	var edge: Color = MtPalette.ACCENT
	if _drag_over == "page" and _drop_cell.x >= 0:
		edge = MtPalette.SAFE if _drag_fits() else MtPalette.DANGER
	elif _drag_over == "bag":
		# 道具拖回袋子永远成立；书页也能拖回袋子（收起来），同样成立。
		edge = MtPalette.SAFE
	# 外观（底色/描边/异形格）统一由 `_apply_ghost_look()` 算，
	# 别在这里再抄一遍 body 的推导 —— 见那个函数的注释。
	_apply_ghost_look(_drag, edge, 0.62)

	# ★ 第三十九改：每次移动都刷新副标题，让「为什么放不下」实时可见。
	_refresh_detail()
	if _page != null:
		_page.queue_redraw()
	if _bag_view != null:
		_bag_view.queue_redraw()


func _finish_drag() -> void:
	var d := _drag
	var over := _drag_over
	var spot := _drop_cell
	# ⚠️ `_drop_bag` 必须在 `_cancel_drag()` 之前拿出来：
	#   `_cancel_drag()` 会把它清成 -1，事后读就永远是空的 ——
	#   “材料拖到武器上升阶”会静默地什么都不发生。
	var drop_bag := _drop_bag
	_cancel_drag()
	# ★ 第六十三轮：拖完把悬停三值按「松手时鼠标在哪」重算一遍。
	#   拖拽期间 `_pointer` 一直在更新，但 `_hover_*` 三值是 motion 事件
	#   **穿过格盘**时才更新的 —— 拖到袋子里松手时它们还停在拿起那一格上。
	#   而后端回的 `pages` 已经变了（比如这张页被挪走了），旧下标就指向
	#   另一张页甚至越界 → 紧接着按 R 会提示「把鼠标移到书页上」。
	_resync_hover_from_pointer()
	if d.is_empty():
		return
	var api := _api()
	if api == null:
		return
	var kind := String(d.get("kind", ""))
	if kind == "stash":
		# ★ 第六十一轮：升阶材料拖到武器上 = 升阶。
		#   这个手势必须在「摆放」之前分流，否则材料会被当成普通道具去找空位
		#   摆上去（而材料 can_place 恒 false，只会得到一句「放不下」）。
		if bool(d.get("is_material", false)):
			var mat_bag := int(d.get("bag_index", -1))
			var tgt_book := -1
			var tgt_bag := -1
			if over == "page" and spot.x >= 0:
				var hit := _placement_at(spot)
				if hit >= 0 and hit < _placements.size():
					var tp: Dictionary = _placements[hit]
					# ⚠️ 判据是 `can_upgrade`，**不是** `is_weapon`。
					#   珊瑚重盾（第六十二轮起可升阶）的 is_weapon 是 false，
					#   判 is_weapon 会让「材料拖到重盾上」被界面自己拦掉 ——
					#   玩家永远升不了防具，而且没有任何报错（判据写错了层，
					#   与第六十一轮「材料显示成空」是同一类故障）。
					if bool(tp.get("can_upgrade", false)):
						tgt_book = hit
			elif over == "bag" and drop_bag >= 0 and drop_bag < _stash.size():
				var ti: Dictionary = _stash[drop_bag]
				if bool(ti.get("can_upgrade", false)):
					tgt_bag = int(ti.get("bag_index", -1))
			if tgt_book >= 0 or tgt_bag >= 0:
				_do_upgrade(mat_bag, tgt_book, tgt_bag)
				return
			# ★ 第一百一十六改：**不再无条件 return**。
			#
			#   原来这里 `return` 掉了，于是材料成为袋子里**唯一拖不动**的道具 ——
			#   用户圈着淬潮石问「这个为什么不能拖拽？」就是这个。
			#
			#   错误的根源：把「材料只做升阶」和「材料不能做任何别的事」混为一谈。
			#   升阶手势与重排手势确实互斥，但**重排是通用的** ——
			#   任何道具（包括材料）都应该能在袋子里换位置。
			#
			#   现在：落在可升阶目标上 → 升阶；否则**往下走重排**。
			#   只在**书页上**（真放不了）才提示，且文案说明"它能升阶"。
			if over == "page":
				toast("升阶材料要拖到武器或防具上（在袋子里可以自由摆放）",
					MtPalette.DIM)
				return
			# over == "bag" → 落到下面的重排分支
		# ★ 第五十一改：**拖拽不再合成药水**。
		#
		#   原来这里是"同款同品级药水拖到彼此身上 = 合成"（第六十二轮）。
		#   但 ④ 用户三次报「不能自由拖拽」，真因就是它：
		#   两瓶药水并排时，拖拽的最短路径终点恰好是对方**中心**，
		#   于是每一次"想换个位置"都被当成合成，一瓶凭空消失。
		#   第四十九改试过"瞄准中心才算合成"，实测**仍然失败** ——
		#   中心正是玩家自然会落下的地方。**两个功能共用一个手势，
		#   靠几何精度分不开。**
		#
		#   现在：拖拽**永远只做重排/摆放**，绝不消耗道具；
		#   合成改到右键浮层里的按钮（第六十二轮的功能仍在，入口更明确）。
		# ★ 第四十一/四十二改：**袋子内拖动 = 换位置**。
		#
		#   原来这里只有 `over == "page"` 一个分支，其余无条件 return ——
		#   于是「把剑拖到袋子另一处」什么都不发生，图标弹回原位。
		#   用户报的「还是不能拖动换位置」就是这一条。
		#
		#   落在**另一张卡**上 → 重排到它的位置；落在袋子空白处 → 不做事
		#   （"随手一放"没有语义，硬给一个位置反而会打乱玩家刚摆好的顺序）。
		if over == "bag":
			# ★ 第六十二改：**自由摆放** —— 拖到袋子里的任何地方，就落在那里。
			#
			#   前三轮做的是"拖到另一张卡上 → 重排列表"，而玩家最自然的动作是
			#   "往空处一放"。实测那时 `drop_bag = -1`，什么都不发生，
			#   用户连着三轮报"拖不动"。
			#
			#   ⚠️ `drop_bag` 是 `_cancel_drag()` **之前**存的局部副本；
			#      这里不再需要它 —— 位置用 `_pointer`（松手点）算。
			var src_bag := int(d.get("bag_index", -1))
			var src_sub := int(d.get("bag_sub", 0))
			if src_bag >= 0:
				_drop_bag_at_pointer(src_bag, src_sub)
			return
		# 从袋子拖到书页 → 摆放（带上拖拽期间按 R 翻转后的朝向 rot）。
		if over == "page" and spot.x >= 0:
			_do_place(int(d.get("id", 0)), spot, String(d.get("name", "")),
				int(d.get("rot", 0)))
		return
	if kind == "pagebody":
		# 书页本体：拖回袋子 = 收起来；拖到格盘别处 = 挪过去。
		if over == "bag":
			_do_remove_page(int(d.get("index", -1)))
			return
		if over != "page" or spot.x < 0:
			return
		var pg_i := int(d.get("index", -1))
		if pg_i < 0 or pg_i >= _pages.size():
			return
		var src_page: Dictionary = _pages[pg_i]
		if spot.x == int(src_page.get("x", 0)) and spot.y == int(src_page.get("y", 0)):
			return
		_do_move_page(pg_i, spot)
		return
	# 从书页拖出
	if over == "bag":
		_do_remove(int(d.get("index", -1)))
	elif over == "page" and spot.x >= 0:
		# 拖回原来的位置且朝向没变才不算移动；按 R 翻转后原地放下允许提交旋转。
		var src_i := int(d.get("index", -1))
		var new_rot := ((int(d.get("rot", 0)) % 4) + 4) % 4
		if src_i >= 0 and src_i < _placements.size():
			var p: Dictionary = _placements[src_i]
			if spot.x == int(p.get("x", 0)) and spot.y == int(p.get("y", 0)) \
					and new_rot == ((int(p.get("rot", 0)) % 4) + 4) % 4:
				return
		_do_move(src_i, spot, new_rot)


## 拖拽结束后恢复副标题（延迟一帧：此刻 `_drag` 可能还没清空）。
func _refresh_detail_after_drag() -> void:
	_refresh_detail()


func _cancel_drag() -> void:
	# ★ 第三十九改：拖拽结束（无论成功/取消）都要把副标题从"拖拽提示"换回来，
	#   否则那行字会一直停在「这几格没有书页 —— …」。
	call_deferred("_refresh_detail_after_drag")
	_drag = {}
	_drag_moved = false
	_drag_press_pointer = Vector2.ZERO
	_drag_over = ""
	_drop_cell = Vector2i(-1, -1)
	_drop_bag = -1
	if _drag_ghost != null:
		_drag_ghost.visible = false
	if _page != null:
		_page.queue_redraw()
	if _bag_view != null:
		_bag_view.queue_redraw()


## 拖拽期间由本节点统一收鼠标事件。
##
## ⚠️ 必须是 `_input` 而不是子控件的 `gui_input`：拖到别处松手时，鼠标早就不在
## 起手的那个图标上了，`gui_input` 收不到 release，拖拽会永远粘在手上。
## 这里只在「正在拖」的时候拦截，平时不碰任何事件。
func _input(event: InputEvent) -> void:
	# 合成/升阶浮层打开时，Esc 只关浮层；其它按键先被它吃掉，不驱动棋盘。
	# 必须放在 `_drag` 判断之前：此时没有拖拽，浮层仍可能是开着的。
	if event is InputEventKey:
		var key := event as InputEventKey
		if _craft_box != null and _craft_box.visible:
			if key.pressed and not key.echo:
				if key.keycode == KEY_ESCAPE:
					_hide_craft()
				get_viewport().set_input_as_handled()
			return
	if _drag.is_empty():
		return
	if event is InputEventKey:
		var dk := event as InputEventKey
		if dk.pressed and not dk.echo:
			if dk.keycode == KEY_R:
				_rotate_drag_item()
				get_viewport().set_input_as_handled()
				return
			if dk.keycode == KEY_ESCAPE:
				_cancel_drag()
				get_viewport().set_input_as_handled()
				return
	if event is InputEventMouseMotion:
		# 事件在视口坐标里，`_update_drag()` 要面板局部坐标。
		# `make_input_local()` 就是干这个的（它把 canvas transform 一起折算掉了），
		# 不要手写 `global_position` 相减 —— 那样在带 stretch 的视口下会差一截。
		_pointer = make_input_local(event).position
		if not _drag_moved:
			# 还没超过点击容差：只更新指针，不把一次手抖当成拖拽。
			if _pointer.distance_to(_drag_press_pointer) < DRAG_CLICK_SLOP * _s:
				get_viewport().set_input_as_handled()
				return
			_drag_moved = true
		_update_drag()
		get_viewport().set_input_as_handled()
		return
	if event is InputEventMouseButton:
		var mb := event as InputEventMouseButton
		if mb.button_index == MOUSE_BUTTON_LEFT and not mb.pressed:
			# 松手这一刻的位置才是落点，别用上一次 motion 的（真人可能按下就不动）。
			var rel := make_input_local(mb) as InputEventMouseButton
			if rel != null:
				_pointer = rel.position
			if not _drag_moved:
				# 左键单击（未拖离起手点）= 道具详情：名称 / 品级 / 类型 / 具体效果。
				# 右键才是合成/升阶配方；按住并移动超过容差仍是原拖拽。
				var kind := String(_drag.get("kind", ""))
				var index := int(_drag.get("index", -1))
				_cancel_drag()
				if kind == "stash" and index >= 0:
					_show_item_detail("bag", index)
				elif kind == "page" and index >= 0:
					_show_item_detail("page", index)
				get_viewport().set_input_as_handled()
				return
			_finish_drag()
			get_viewport().set_input_as_handled()
		elif mb.button_index == MOUSE_BUTTON_RIGHT and mb.pressed:
			# 右键取消拖拽（东西回原位，不发生任何 C++ 调用）
			_cancel_drag()
			get_viewport().set_input_as_handled()


# ================================================================ 合成信息浮层

## 浮层正在显示的那件东西，现在还在吗？
##
## `_craft_src` / `_craft_index` 存的是**面板下标**（`_placements` / `_stash`），
## 后端数据一换（战斗里用掉一瓶、把装备挪走），同一个下标可能已经指向
## 另一件东西了。这里按「下标还在范围内」判断就够了：真正换了内容的极端情形
## （用掉一件、后面的整批前移）宁可少关一次，也不要误关玩家正在看的浮层。
func _craft_target_alive() -> bool:
	if _craft_index < 0:
		return false
	if _craft_src == "page":
		return _craft_index < _placements.size()
	if _craft_src == "bag":
		return _craft_index < _stash.size()
	return false


func _hide_craft() -> void:
	_craft_src = ""
	_craft_index = -1
	_craft_kind = ""
	if _craft_box != null:
		_craft_box.visible = false
	_craft_recipe = {}
	if _craft_detail_slot != null:
		_craft_detail_slot.visible = false
	if _craft_detail_meta != null:
		_craft_detail_meta.visible = false
	if _craft_icons != null:
		_craft_icons.visible = true


## 左键单击道具：显示这件东西**本身**的名称、品级、类型、位置与具体效果。
## 与右键的 `_show_craft()`（合成 / 升阶配方）分开，共用同一张居中浮层。
func _show_item_detail(src: String, index: int) -> void:
	if _craft_box == null:
		return
	var d: Dictionary = {}
	if src == "page":
		if index < 0 or index >= _placements.size():
			return
		d = _placements[index]
	elif src == "bag":
		if index < 0 or index >= _stash.size():
			return
		d = _stash[index]
	else:
		return
	# 同一件再左键一次：收起。
	if _craft_kind == "detail" and _craft_src == src and _craft_index == index:
		_hide_craft()
		return

	_craft_src = src
	_craft_index = index
	_craft_kind = "detail"
	_craft_recipe = {}
	_craft_need_item_id = -1

	var w: float = clampf(_viewport_w() * 0.32, 640.0 * _s, 820.0 * _s)
	var h: float = 428.0 * _s
	var pad: float = 30.0 * _s
	var in_w: float = w - pad * 2.0
	_craft_box.size = Vector2(w, h)
	for ch in _craft_box.get_children():
		if ch is UiKit.PanelChrome:
			ch.size = _craft_box.size
			ch.queue_redraw()
	if _craft_tabs_bar != null:
		_craft_tabs_bar.visible = false
	if _craft_icons != null:
		_craft_icons.visible = false
	if _craft_action != null:
		_craft_action.visible = false

	var g := int(d.get("grade", 0))
	var gn := String(d.get("grade_name", ""))
	var gcol: Color = _grade_col(d)
	if gcol.a <= 0.0:
		gcol = MtPalette.TEXT if g == 1 else MtPalette.ACCENT

	if _craft_title != null:
		var title := String(d.get("name", "?"))
		if g >= 1 and not gn.is_empty():
			title += "  ·  %s品" % gn
		_craft_title.text = title
		_craft_title.position = Vector2(pad, 22.0 * _s)
		_craft_title.size = Vector2(in_w, 46.0 * _s)
		_craft_title.add_theme_color_override("font_color", gcol)

	if _craft_detail_slot != null:
		_craft_detail_slot.position = Vector2(pad, 84.0 * _s)
		_craft_detail_slot.size = Vector2(132.0 * _s, 132.0 * _s)
		_craft_detail_slot.add_theme_stylebox_override("panel", UiKit.panel_style(
			Color(0.030, 0.085, 0.110, 0.96),
			gcol if g > 1 else MtPalette.BORDER, 2 if g > 1 else 1, int(14.0 * _s)))
		_craft_detail_slot.visible = true
	if _craft_detail_icon != null:
		_craft_detail_icon.texture = _item_texture(d)

	if _craft_detail_meta != null:
		var meta_lines: Array[String] = []
		var kind_name := _item_kind_label(d)
		var size_text := ""
		if not bool(d.get("is_material", false)):
			size_text = "　·　占用 %d×%d" % [int(d.get("w", 1)), int(d.get("h", 1))]
		meta_lines.append("类型：%s%s" % [kind_name, size_text])
		if g >= 1 and not gn.is_empty():
			meta_lines.append("品级：%s品" % gn)
		elif bool(d.get("is_material", false)):
			meta_lines.append("品级：无（升阶材料不参与品级）")
		else:
			meta_lines.append("品级：无（普通道具）")
		meta_lines.append(_item_location_text(d, src))
		_craft_detail_meta.text = "\n".join(meta_lines)
		_craft_detail_meta.position = Vector2(pad + 158.0 * _s, 84.0 * _s)
		_craft_detail_meta.size = Vector2(in_w - 158.0 * _s, 132.0 * _s)
		_craft_detail_meta.add_theme_font_size_override("font_size", UiKit.fs(20, _s))
		_craft_detail_meta.add_theme_color_override("font_color", MtPalette.TEXT)
		_craft_detail_meta.visible = true

	if _craft_body != null:
		_craft_body.add_theme_font_size_override("font_size", UiKit.fs(20, _s))
		_craft_body.position = Vector2(pad, 236.0 * _s)
		_craft_body.size = Vector2(in_w, h - 236.0 * _s - 24.0 * _s)
		_craft_body.add_theme_color_override("font_color", MtPalette.TEXT)
		_craft_body.text = _item_detail_text(d, src)

	_place_craft_center()
	_craft_box.visible = true


func _item_kind_label(d: Dictionary) -> String:
	if bool(d.get("is_material", false)):
		return "升阶材料"
	if bool(d.get("is_potion", false)):
		return "药水"
	if bool(d.get("is_weapon", false)):
		return "武器"
	if bool(d.get("can_upgrade", false)):
		return "防具 / 装备"
	return "道具"


func _item_location_text(d: Dictionary, src: String) -> String:
	if src == "page":
		var dur := int(d.get("durability", 0))
		if dur > 0 and int(d.get("durability_left", dur)) <= 0:
			return "位置：已摆上书页 · 耐久已耗尽"
		return "位置：已摆上书页 · 效果生效中"
	if bool(d.get("is_material", false)):
		return "位置：背包中 · 拖到装备上使用"
	if bool(d.get("can_place", false)):
		return "位置：背包中 · 可摆上书页"
	return "位置：背包中"


## 详情正文：规则说明取自后端的 desc；数值直接读后端算好的 atk_bonus /
## def_bonus / cooldown / durability 等字段，表现层不另算一遍战斗公式。
func _item_detail_text(d: Dictionary, src: String) -> String:
	var lines: Array[String] = []
	var desc := String(d.get("desc", "")).strip_edges()
	if not desc.is_empty():
		lines.append("效果：" + desc)
	var facts: Array[String] = []
	var atk := int(d.get("atk_bonus", 0))
	var dfn := int(d.get("def_bonus", 0))
	var cd := int(d.get("cooldown", 0))
	var is_potion := bool(d.get("is_potion", false))
	if is_potion and cd > 0:
		facts.append("自动触发：每 %d 回合" % cd)
	elif atk > 0 and cd > 0:
		facts.append("触发间隔：每 %d 回合" % cd)
	if atk > 0:
		if cd > 0:
			facts.append("当前品级实际追加伤害：+%d" % atk)
		else:
			facts.append("当前常驻攻击加成：+%d" % atk)
	if dfn > 0:
		facts.append("当前常驻防御加成：+%d" % dfn)
	if bool(d.get("pierce", false)):
		facts.append("特效：无视怪物防御")
	var ls := int(d.get("lifesteal_pct", 0))
	if ls > 0:
		facts.append("特效：吸血 %d%%" % ls)
	var dur := int(d.get("durability", 0))
	if dur > 0:
		facts.append("耐久：%d/%d" % [int(d.get("durability_left", dur)), dur])
	if not facts.is_empty():
		lines.append("当前数值：" + "　·　".join(facts))
	if src == "bag" and (not is_potion) and (atk > 0 or dfn > 0):
		lines.append("提示：摆上书页后生效。")
	return "\n".join(lines)


## 显示「这件东西怎么升阶 / 怎么合成」。
##
## `src`：`"page"`（书页上已摆好的）或 `"bag"`（袋子里的）；`index` 是对应数组下标。
##
## ★ 铁律：内容**全部**来自 C++ 的 `get_craft_info()`，本面板只负责排版。
##   什么能升、升到哪一级、要哪颗材料、袋里够不够 —— 一个字都不在这里判。
##   以前「能不能升阶」这类判据在表现层抄过一遍（`is_weapon` 那次），
##   C++ 一改规则界面就悄悄不认，而且没有任何报错。
##
## 同一件再右键一次 = 收起（toggle）：浮层盖在格盘上，总得有办法关掉它，
## 而「再点一下同一个地方」是最不需要学的关法。
func _show_craft(src: String, index: int) -> void:
	if _craft_box == null:
		return
	# 同一件再按一次：收起。
	# 注意：左键的「道具详情」不是合成浮层；在详情上右键同一件时应切到
	# 合成/升阶信息，而不是把面板收掉。
	if _craft_src == src and _craft_index == index and _craft_kind != "detail":
		_hide_craft()
		return

	# ---- 把面板下标翻成后端下标 ----
	# ⚠️ `_placements[i].index` 才是 m_book 下标，`_stash[i].bag_index` 才是
	#   背包槽位；直接传数组下标在「中间那件被拿掉」之后就会查错东西。
	var book_index := -1
	var bag_index := -1
	if src == "page":
		if index < 0 or index >= _placements.size():
			return
		book_index = int((_placements[index] as Dictionary).get("index", index))
	else:
		if index < 0 or index >= _stash.size():
			return
		bag_index = int((_stash[index] as Dictionary).get("bag_index", index))

	var api := _api()
	if api == null:
		return
	# 缺接口时给一句人话，别抛 null 调用。写法照 `_do_merge()` 的 `has_merge`：
	# 老版本 C++ 没有这个方法，玩家看到的是提示而不是一次脚本报错。
	var info := {}
	if api.has_method("get_craft_info"):
		info = api.call("get_craft_info", book_index, bag_index) as Dictionary
	else:
		# 转发还没加时的兜底：直接问 game_api 里包着的那个 C++ 实例。
		var g: Variant = api.get("game")
		if g != null and (g as Object).has_method("get_craft_info"):
			info = (g as Object).call("get_craft_info", book_index, bag_index) as Dictionary
	if info.is_empty():
		toast("这个版本的 C++ 还不支持查看合成信息", MtPalette.DIM)
		_hide_craft()
		return
	if not bool(info.get("ok", false)):
		# 后端说「查不到」时 reason 已经是人话了（比如「这件东西不在了」）。
		var reason := String(info.get("reason", ""))
		toast(reason if not reason.is_empty() else "查不到这件东西的信息", MtPalette.DANGER)
		_hide_craft()
		return

	# 从「左键详情」切回「右键合成/升阶」：恢复配方行的尺寸、字号和控件。
	var alts: Array = info.get("alt_paths", []) if info.get("alt_paths") is Array else []
	_craft_paths = []
	var base_kind := String(info.get("kind", ""))
	var base_rec: Dictionary = info.get("recipe", {}) if info.get("recipe") is Dictionary else {}
	var base_lines: Array = info.get("lines", []) if info.get("lines") is Array else []
	var base_parts: Array[String] = []
	for ln in base_lines:
		base_parts.append(String(ln))
	var base_body := "\n".join(base_parts)
	if base_kind == "upgrade" and not base_rec.is_empty():
		_craft_paths.append({
			"mode": "upgrade",
			"alt_id": "",
			"label": "材料升阶",
			"action_text": "升阶",
			"ready": bool(info.get("ready", false)),
			"recipe": base_rec,
			"body": base_body,
		})
	elif base_kind == "merge" and not base_rec.is_empty():
		_craft_paths.append({
			"mode": "merge",
			"alt_id": "",
			"label": "同款合成",
			"action_text": "合成",
			"ready": bool(info.get("ready", false)),
			"recipe": base_rec,
			"body": base_body,
		})
	for a in alts:
		if typeof(a) != TYPE_DICTIONARY:
			continue
		var ad: Dictionary = a
		_craft_paths.append({
			"mode": "alt",
			"alt_id": String(ad.get("id", "")),
			"label": String(ad.get("label", "合成")),
			"action_text": String(ad.get("action_text", "合成")),
			"ready": bool(ad.get("ready", false)),
			"recipe": ad.get("recipe", {}) if ad.get("recipe") is Dictionary else {},
			"body": String(ad.get("desc", base_body)),
		})

	var show_tabs := _craft_paths.size() >= 2 or (not alts.is_empty() and base_rec.is_empty())
	var extra_h: float = 42.0 * _s if show_tabs else 0.0
	var recipe_w: float = clampf(_viewport_w() * 0.34, 660.0 * _s, 840.0 * _s)
	var recipe_h: float = 372.0 * _s + extra_h
	_craft_box.size = Vector2(recipe_w, recipe_h)
	for ch in _craft_box.get_children():
		if ch is UiKit.PanelChrome:
			ch.size = _craft_box.size
			ch.queue_redraw()
	if _craft_detail_slot != null:
		_craft_detail_slot.visible = false
	if _craft_detail_meta != null:
		_craft_detail_meta.visible = false
	if _craft_icons != null:
		_craft_icons.visible = true
		_craft_icons.position = Vector2(30.0 * _s, 84.0 * _s + extra_h)
		_craft_icons.size = Vector2(recipe_w - 60.0 * _s, 96.0 * _s)
	if _craft_action != null:
		_craft_action.position.y = 102.0 * _s + extra_h
	if _craft_title != null:
		_craft_title.position = Vector2(30.0 * _s, 20.0 * _s)
		_craft_title.size = Vector2(recipe_w - 60.0 * _s, 46.0 * _s)
	if _craft_body != null:
		_craft_body.add_theme_font_size_override("font_size", UiKit.fs(20, _s))
		_craft_body.position = Vector2(30.0 * _s, 200.0 * _s + extra_h)
		_craft_body.size = Vector2(recipe_w - 60.0 * _s,
			recipe_h - (200.0 * _s + extra_h) - 24.0 * _s)

	# ---- 排版：title + 多途径切换条 + 配方行 + 正文 ----
	_craft_src = src
	_craft_index = index
	_craft_need_item_id = int(info.get("need_item_id", -1))
	if _craft_title != null:
		_craft_title.text = String(info.get("title", ""))
		var gc := Color.html(String(info.get("grade_color", ""))) \
			if not String(info.get("grade_color", "")).is_empty() else MtPalette.ACCENT
		_craft_title.add_theme_color_override("font_color", gc)

	_craft_active_path = 0
	if _craft_tabs_bar != null:
		for c in _craft_tabs_bar.get_children():
			c.queue_free()
		_craft_tabs_bar.visible = show_tabs
		_craft_tabs_bar.size = Vector2(recipe_w - 60.0 * _s, 36.0 * _s)
		if show_tabs:
			for pi in range(_craft_paths.size()):
				var pd: Dictionary = _craft_paths[pi]
				var p_idx := pi
				var ready_dot := "● " if bool(pd.get("ready", false)) else ""
				var tb := Button.new()
				tb.text = ready_dot + String(pd.get("label", ""))
				tb.focus_mode = Control.FOCUS_NONE
				tb.custom_minimum_size = Vector2(120.0 * _s, 34.0 * _s)
				tb.add_theme_font_size_override("font_size", UiKit.fs(15, _s))
				tb.pressed.connect(func() -> void:
					_select_craft_path(p_idx, base_body))
				_craft_tabs_bar.add_child(tb)

	if _craft_paths.is_empty():
		_craft_recipe = base_rec
		_craft_kind = base_kind
		_craft_alt_id = ""
		if _craft_body != null:
			_craft_body.text = base_body
		if _craft_action != null:
			_craft_action.visible = false
		if _craft_icons != null:
			_craft_icons.set("recipe", _craft_recipe)
			_craft_icons.queue_redraw()
	else:
		_select_craft_path(0, base_body)
	# 每次显示都重新居中一次：窗口可能被玩家调过大小/拖过位置（第一百七十八改）
	_place_craft_center()
	_craft_box.visible = true


func _select_craft_path(path_idx: int, fallback_body: String = "") -> void:
	if path_idx < 0 or path_idx >= _craft_paths.size():
		return
	_craft_active_path = path_idx
	var pd: Dictionary = _craft_paths[path_idx]
	_craft_kind = String(pd.get("mode", ""))
	_craft_alt_id = String(pd.get("alt_id", ""))
	_craft_recipe = pd.get("recipe", {}) if pd.get("recipe") is Dictionary else {}
	if _craft_body != null:
		var bt := String(pd.get("body", ""))
		_craft_body.text = bt if not bt.is_empty() else fallback_body
	if _craft_tabs_bar != null and _craft_tabs_bar.visible:
		for i in range(_craft_tabs_bar.get_child_count()):
			var b := _craft_tabs_bar.get_child(i) as Button
			if b == null:
				continue
			var on := (i == path_idx)
			var rd := bool((_craft_paths[i] as Dictionary).get("ready", false))
			var bd := MtPalette.ACCENT if on else (MtPalette.SAFE if rd else MtPalette.BORDER)
			var bg := Color(0.11, 0.32, 0.38, 0.96) if on else Color(0.04, 0.12, 0.16, 0.85)
			var sb := UiKit.pill_style(bg, bd, int(10.0 * _s), 1)
			sb.content_margin_left = 14.0 * _s
			sb.content_margin_right = 14.0 * _s
			b.add_theme_stylebox_override("normal", sb)
			b.add_theme_stylebox_override("hover", UiKit.pill_style(Color(0.13, 0.36, 0.42, 0.98), MtPalette.ACCENT, int(10.0 * _s), 1))
			b.add_theme_stylebox_override("pressed", sb)
			b.add_theme_color_override("font_color",
				MtPalette.SAFE if (rd and not on) else (Color(0.95, 1.0, 0.99) if on else MtPalette.DIM))
	if _craft_action != null:
		var rsym := String(_craft_recipe.get("symbol", "")) if not _craft_recipe.is_empty() else ""
		var is_ready := (rsym == "=")
		_craft_action.visible = true
		_craft_action.disabled = not is_ready
		_craft_action.text = String(pd.get("action_text", "合成")) if is_ready else "材料不足"
		var fnt: Font = _craft_action.get_theme_default_font()
		if fnt != null:
			var tw: float = fnt.get_string_size(_craft_action.text, HORIZONTAL_ALIGNMENT_LEFT,
				-1, UiKit.fs(22, _s)).x
			_craft_action.size.x = maxf(150.0 * _s, tw + 44.0 * _s)
			_craft_action.position.x = craft_in_w_of_box() - _craft_action.size.x + 30.0 * _s
	if _craft_icons != null:
		_craft_icons.set("recipe", _craft_recipe)
		_craft_icons.queue_redraw()


## 浮层自己的输入：按左键或右键都把它关掉。
##
## 用 `accept_event()` 而不是 `get_viewport().set_input_as_handled()`：这是
## 控件自己的 gui_input 回调，`accept_event()` 才是「这一下归我了」的正确说法，
## 它同时也让这次点击不再往上传给格盘的拖拽逻辑。
## 浮层按钮：合成 / 升阶。
##
## 两个动作都**只调后端**，规则与文案都在 C++ 那边。
## 点完把浮层关掉 —— 动作已生效，浮层里的数字都过期了。
func _on_craft_action() -> void:
	var src := _craft_src
	var idx := _craft_index
	var info := _craft_recipe
	if info.is_empty():
		return
	if src == "bag":
		if idx < 0 or idx >= _stash.size():
			return
		var it: Dictionary = _stash[idx]
		var bag_i := int(it.get("bag_index", -1))
		if String(_craft_kind) == "alt" and not _craft_alt_id.is_empty():
			var rid := _craft_alt_id
			_hide_craft()
			_do_alt_craft(rid, -1, bag_i)
			return
		if String(_craft_kind) == "merge":
			# 合成需要"另一瓶同款同品级"的 bag_index —— 由后端在 recipe 里给了
			# 目标 id，但索引得我们自己找：找袋里**不是自己**的第一件同款。
			var other := _find_merge_partner(bag_i)
			if other < 0:
				toast("袋里没有可一起合成的同款药水", MtPalette.DIM)
				return
			_hide_craft()
			_do_merge(bag_i, -1, other)
			return
		if String(_craft_kind) == "upgrade":
			# ⚠️ 第一百八十改：从 `_craft_need_item_id` 读（后端顶层字段）。
			#   原来读 `_craft_recipe.get("need_item_id")` —— recipe 里没这个键，
			#   永远得 -1 → 弹「袋里没有对应材料」→ 材料齐了也升不了。
			var mat := _find_material_bag(_craft_need_item_id)
			if mat < 0:
				toast("袋里没有对应材料", MtPalette.DIM)
				return
			_hide_craft()
			_do_upgrade(mat, -1, bag_i)
			return
	elif src == "page":
		if idx < 0 or idx >= _placements.size():
			return
		var book_i := int((_placements[idx] as Dictionary).get("index", -1))
		if String(_craft_kind) == "alt" and not _craft_alt_id.is_empty():
			var rid2 := _craft_alt_id
			_hide_craft()
			_do_alt_craft(rid2, book_i, -1)
			return
		# ★ 第七十四改：**书页上的药水也要能合成**。
		if String(_craft_kind) == "merge":
			# 另一瓶从袋里找（同款同品级、不是书页上这件）。
			var p_pl: Dictionary = _placements[idx]
			var partner := _find_merge_partner_for_book(p_pl)
			if partner < 0:
				toast("袋里没有可一起合成的同款药水", MtPalette.DIM)
				return
			_hide_craft()
			# ⚠️ 参数顺序：`merge_book_item(bag_a, book_b, bag_c)`。
			#   书页上这瓶走 `book_index_b`，伙伴走 `bag_index_c`。
			# ⚠️ C++ 的 `merge_book_item(bag_a, book_b, bag_c)` 要求
			#   **A 必须在背包里**（`bag_index_a >= 0` 是第一步硬检查）。
			#   所以这里把**袋里那瓶当 A**、书页上那瓶当 B —— 反过来会直接
			#   被 "目标位置没有东西" 拒掉（实测 NO_CHANGE）。
			_do_merge(partner, book_i, -1)
			return
		if String(_craft_kind) == "upgrade":
			var mat2 := _find_material_bag(_craft_need_item_id)
			if mat2 < 0:
				toast("袋里没有对应材料", MtPalette.DIM)
				return
			_hide_craft()
			_do_upgrade(mat2, book_i, -1)
			return


## 袋里能与「书页上这件」合成的另一瓶（同款、同品级）。
##
## 书页上的条目用 `id`（书页 id 空间）与 `grade`；袋里用 `item_id`。
## 两者要换到同一空间比较 —— 用 C++ 已经给过的 `is_potion` + 数量筛选后再比 id 太绕，
## 这里直接用书页件的 `item_id`（`placements` 里没有该字段时退回按 id 反查）。
func _find_merge_partner_for_book(pl: Dictionary) -> int:
	# ★ 第七十六改：**不再靠 item_id 比对**。
	#
	#   书页上的条目在 `placements` 里 `id` 是**书页 id 空间**（红药水=7），
	#   袋里是 **item id 空间**（红药水=1）。原来拿 `pl.get("item_id")`
	#   反推时用 `it.get("id") == want_book` 跨了两个空间，永远不相等 ⇒
	#   返回 -1 ⇒ toast「袋里没有可一起合成的同款药水」。
	#
	#   现在只按「是药水 + 品级相同」找第一件；**是否同款由 C++ 判**
	#   （`merge_book_item` 里有 `item_b != item_a` 的硬检查），
	#   界面这层不做规则复制。
	var want_grade := int(pl.get("grade", 0))
	for si in range(_stash.size()):
		var it2: Dictionary = _stash[si]
		if not bool(it2.get("is_potion", false)):
			continue
		if int(it2.get("grade", -1)) != want_grade:
			continue
		return int(it2.get("bag_index", -1))
	return -1


## 袋里能与 `bag_index` 合成的另一瓶（同款、同品级、不是自己）。
func _find_merge_partner(bag_index: int) -> int:
	# ★ 第七十六改：**一格 count>=2 时，同 `bag_index` 的另一瓶是合法伙伴**。
	#
	#   原来这里 `if bag_index 相同: continue` —— 而一格 count=2 摊开的两张卡
	#   共享同一个 `bag_index`，于是"跳过自己"把另一瓶也跳掉了
	#   ⇒ 提示「袋里没有可一起合成的同款药水」⇒ 用户看到"点合成没反应"。
	#   用户截图里的袋子里正是**一格两瓶**。
	var src := {}
	for si in range(_stash.size()):
		var it: Dictionary = _stash[si]
		if int(it.get("bag_index", -1)) == bag_index:
			src = it
			break
	if src.is_empty():
		return -1
	var want_item := int(src.get("item_id", -2))
	var want_grade := int(src.get("grade", -1))
	# 同 bag_index 且 count>=2 ⇒ 另一瓶就在同一格里，直接用它。
	if int(src.get("count", 1)) >= 2:
		return bag_index
	for si in range(_stash.size()):
		var it2: Dictionary = _stash[si]
		if int(it2.get("bag_index", -1)) == bag_index:
			continue
		if int(it2.get("item_id", -1)) != want_item:
			continue
		if int(it2.get("grade", 0)) != want_grade:
			continue
		return int(it2.get("bag_index", -1))
	return -1


## 袋里第一件 `item_id` 匹配的材料。
func _find_material_bag(item_id: int) -> int:
	if item_id < 0:
		return -1
	for si in range(_stash.size()):
		if int((_stash[si] as Dictionary).get("item_id", -1)) == item_id:
			return int((_stash[si] as Dictionary).get("bag_index", -1))
	return -1


## 合成/升阶浮层当前是否显示（第一百七十八改）。
##
## 为什么需要这个：浮层从右栏挪到屏幕中央后，**落在棋盘区域上方**。
## `main.gd` 的 `_input` 会优先拦截棋盘上的点击（拿去攻击/寻路），
## 于是「合成 / 升阶」按钮永远收不到点击 —— 实测 2-l-4/5/6 三条合并断言全红。
## 把浮层算进「有面板开着」，主输入就会放行，事件才能正常落到按钮上。
func is_craft_open() -> bool:
	return _craft_box != null and _craft_box.visible


## 视口宽度（画布逻辑像素）。用于弹框这类「按屏幕比例定尺寸」的元素。
func _viewport_w() -> float:
	var v: Vector2 = get_viewport_rect().size
	return v.x if v.x > 0.0 else 2400.0


## `_craft_box` 的内宽（按钮要靠右定位）。
func craft_in_w_of_box() -> float:
	if _craft_box == null:
		return 0.0
	return _craft_box.size.x - 60.0 * _s


## 把合成/升阶浮层摆到**屏幕正中央**（第一百七十八改）。
##
## 用户要求：「这个升级弹框放到游戏中间来」。
##
## `_craft_box` 是 `book_panel` 的子节点，坐标相对本面板；
## 而本面板的全局位置是 `position`（Main 给的是画布坐标）。
## 所以「屏幕中心」在本地坐标里 = 视口中心 - 本面板 position。
##
## ⚠️ 必须用 `get_viewport_rect().size` 拿视口尺寸（画布逻辑像素），
##   不能用 `size` / `get_global_rect()` —— 在带 stretch 的视口下
##   两者不是同一套坐标，直接相减会偏一截（项目里多次踩过）。
func _place_craft_center() -> void:
	if _craft_box == null:
		return
	var vp: Vector2 = get_viewport_rect().size
	# 本面板在画布坐标系里的原点
	var origin: Vector2 = position
	# 浮层在本地坐标系里的居中位置
	var local_center: Vector2 = vp * 0.5 - origin
	_craft_box.position = Vector2(
		round(local_center.x - _craft_box.size.x * 0.5),
		round(local_center.y - _craft_box.size.y * 0.5))


func _on_craft_input(event: InputEvent) -> void:
	if not (event is InputEventMouseButton):
		return
	var mb := event as InputEventMouseButton
	if not mb.pressed:
		return
	if mb.button_index != MOUSE_BUTTON_LEFT and mb.button_index != MOUSE_BUTTON_RIGHT:
		return
	_hide_craft()
	accept_event()


# ================================================================ 动作

func _api() -> Object:
	return api_ref


## 书页网格的自绘控件。
##
## ⚠️ 不能在外层 Control 上接 `draw` 信号来画 —— `draw_rect` / `draw_string`
## 这类方法只在 `_draw()` 回调里可用，在信号回调里调用会直接抛错。
## 所以这里派生一个最小子类，只把绘制转发回来。
## 图标配方行：`[X ×2]  =  [Z]` 或 `[剑] + [材料]  =  [绿剑]`。
##
## 数据全部来自 C++ 的 `recipe`：
##   inputs: Array[ {item_id, name, sprite, grade, grade_color, grade_name, count} ]
##   output: 同上一条
##   symbol: "=" 能做 / "…" 材料不够
##
## 本类**不判断**任何事 —— 连"能不能做"都只是读 `symbol`。
## 缺 `recipe` 时整行不画（`_craft_body` 的文字说明还在，不会变成空白浮层）。
class RecipeView:
	extends Control
	var host: Control = null
	var recipe: Dictionary = {}

	# 重做后的配方行：78px 大图标 + 清楚的运算符，放在 96px 高的行里。
	const ICON := 78.0
	const GAP := 14.0
	const OPS := 26.0

	func _draw() -> void:
		if recipe.is_empty():
			return
		var ins: Array = recipe.get("inputs", []) if recipe.get("inputs") is Array else []
		var out: Dictionary = recipe.get("output", {}) if recipe.get("output") is Dictionary else {}
		if ins.is_empty() or out.is_empty():
			return
		var f: Font = get_theme_default_font()
		var sc: float = host._s if host != null else 1.0
		var ic: float = ICON * sc
		var gap: float = GAP * sc
		var ops: float = OPS * sc
		# ★ 第七十四改：**结果在左、材料在右** —— `Z = X + Y`。
		#
		#   用户两次强调：「左边是合成后的道具，右边是合成所需的道具」。
		#   之前按 `X + Y = Z` 画（数学式读法），左右反了。
		var y: float = (size.y - ic) * 0.5
		var x: float = 0.0
		# ① 结果
		_draw_icon(out, x, y, ic, sc, f)
		x += ic + gap * 0.6
		# ② 等号 / 省略号
		_draw_op(f, x, y, ic, ops, String(recipe.get("symbol", "=")), sc)
		x += ops + gap * 0.6
		# ③ 材料（多个之间用 +）
		var first := true
		for it in ins:
			if not first:
				_draw_op(f, x, y, ic, ops, "+", sc)
				x += ops + gap
			first = false
			_draw_icon(it, x, y, ic, sc, f)
			x += ic + gap

	func _draw_op(f: Font, x: float, y: float, ic: float, ops: float, txt: String, sc: float) -> void:
		var fsz: int = int(24.0 * sc)
		var w: float = f.get_string_size(txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fsz).x
		draw_string(f, Vector2(x + (ops - w) * 0.5, y + ic * 0.5 + float(fsz) * 0.36),
			txt, HORIZONTAL_ALIGNMENT_LEFT, -1, fsz, Color(0.62, 0.86, 0.90, 0.95))

	func _draw_icon(it: Dictionary, x: float, y: float, ic: float, sc: float, f: Font) -> void:
		var r := Rect2(x, y, ic, ic)
		var sprite := String(it.get("sprite", ""))
		var tex: Texture2D = (host.call("_item_texture", it) as Texture2D) \
			if host != null else SpriteLib.tex(sprite)
		# 底：半透明深色格子，让图标在任何页色上都立得住
		draw_rect(r, Color(0.03, 0.09, 0.12, 0.85), true)
		if tex != null:
			draw_texture_rect(tex, r.grow(-2.0 * sc), false)
		else:
			var c: Color = FALLBACK_COLORS.get(int(it.get("item_id", 0)), Color(0.4, 0.5, 0.6))
			draw_rect(r.grow(-2.0 * sc), Color(c.r, c.g, c.b, 0.75), true)
		# 品级框：白色（grade<=1）不画，和书页上一致
		var grade := int(it.get("grade", 0))
		if grade > 1:
			var gc := Color.html(String(it.get("grade_color", ""))) \
				if not String(it.get("grade_color", "")).is_empty() else MtPalette.ACCENT
			draw_rect(r, gc, false, 2.0 * sc)
		else:
			draw_rect(r, Color(0.20, 0.38, 0.44, 0.9), false, 1.0 * sc)
		# 数量：>1 才画
		var cnt := int(it.get("count", 1))
		if cnt > 1:
			var t := "×%d" % cnt
			var fsz: int = int(11.0 * sc)
			var tw: float = f.get_string_size(t, HORIZONTAL_ALIGNMENT_LEFT, -1, fsz).x
			draw_rect(Rect2(r.position.x + ic - tw - 3.0 * sc,
				r.position.y + ic - float(fsz) - 2.0 * sc, tw + 3.0 * sc, float(fsz) + 2.0 * sc),
				Color(0.03, 0.09, 0.12, 0.92), true)
			draw_string(f, Vector2(r.position.x + ic - tw - 1.5 * sc,
				r.position.y + ic - 3.0 * sc), t, HORIZONTAL_ALIGNMENT_LEFT, -1, fsz,
				Color(1.0, 0.92, 0.62, 0.98))


class PageView extends Control:
	var host: Object = null

	func _draw() -> void:
		if host != null:
			host.draw_page(self)


## 袋子里一件道具的**命中载体**。
##
## ★ 第六十改：这里原来直接用 `Panel`，为了"只显示道具本身"把样式盒设成
##   `StyleBoxEmpty` —— 而 `Panel` 的命中测试是**按样式盒**算的，
##   空样式盒 ⇒ `has_point()` 恒 false ⇒ 卡片一次都收不到 `gui_input`
##   ⇒ 任何拖动都不行（用户报的「不能自由拖拽」的真根因）。
##
##   `Control` 的命中测试是**纯矩形**（默认 `_has_point` 只看 size），
##   与样式盒无关。所以换成它，并且什么都不画 —— 内容全是子节点。
class BagCard extends Control:
	func _draw() -> void:
		pass


## 道具袋的自绘控件（同 PageView 的理由）。
class BagView extends Control:
	var host: Object = null

	func _draw() -> void:
		if host != null:
			host.draw_bag(self)


## 拖拽影子里「按书页真实形状逐格画」的展示层（第六十二轮，同 PageView 的理由）。
##
## 只画形状，不接收鼠标（IGNORE），尺寸由 `_drag_ghost` 的包围盒撑着
## （锚点 PRESET_FULL_RECT）。没有 cells_rel 时什么都不画 —— 那种情况下
## `_drag_ghost` 自己的 Panel 样式就是完整的矩形影子。
class GhostShapeView extends Control:
	var host: Object = null

	func _draw() -> void:
		if host != null:
			host.draw_ghost_cells(self)


func _rotate_drag_item() -> void:
	if _drag.is_empty():
		return
	var kind := String(_drag.get("kind", ""))
	if kind == "stash" or kind == "page":
		var new_rot := (int(_drag.get("rot", 0)) + 1) % 4
		_drag["rot"] = new_rot
		var old_w := int(_drag.get("w", 1))
		var old_h := int(_drag.get("h", 1))
		_drag["w"] = old_h
		_drag["h"] = old_w
		var gn: Vector2 = _drag.get("grab_n", Vector2(0.5, 0.5))
		_drag["grab_n"] = Vector2(clampf(1.0 - gn.y, 0.0, 0.999), clampf(gn.x, 0.0, 0.999))
		_drag_moved = true
		_update_drag()
	elif kind == "pagebody":
		var pg_i := int(_drag.get("index", -1))
		_cancel_drag()
		if pg_i >= 0 and pg_i < _pages.size():
			_do_rotate_page(int(_pages[pg_i].get("index", pg_i)))


func _do_place(book_id: int, cell: Vector2i, item_name: String, rot: int = 0) -> void:
	var api := _api()
	if api == null:
		return
	var r: Dictionary = api.place_book_item(book_id, cell.x, cell.y, rot)
	_report(r, "已摆上：%s" % item_name)


func _do_move(index: int, cell: Vector2i, rot: int = -1) -> void:
	var api := _api()
	if api == null:
		return
	var r: Dictionary = api.move_book_item(index, cell.x, cell.y, rot)
	_report(r, "已移动")


func _do_remove(index: int) -> void:
	var api := _api()
	if api == null:
		return
	if _report(api.remove_book_item(index), "已放回袋子"):
		_hover = -1


# ---- 书页本体（第六十轮）-----------------------------------------------------

func _do_place_page(shape: int, rot: int, cell: Vector2i) -> void:
	var api := _api()
	if api == null:
		return
	var r: Dictionary = api.place_book_page(shape, rot, cell.x, cell.y)
	_report(r, "已铺上一张书页")


func _do_move_page(index: int, cell: Vector2i) -> void:
	var api := _api()
	if api == null:
		return
	_report(api.move_book_page(index, cell.x, cell.y), "书页已挪动")


## ★ 第六十一轮：消耗升阶材料把一件武器升一级。
##
## 三个下标必须同时送，因为材料在袋子里、目标可能在书页上也可能在袋子里 ——
## C++ 那边也是一个接口。`book_index >= 0` 表示升书页上第 index 件，
## 否则升背包第 `bag_index` 格。能不能升（品级对不对、是不是武器、是不是已经满级）
## 全在 C++ 判，这里不复制一份规则。
func _do_alt_craft(recipe_id: String, book_index: int, bag_index: int) -> void:
	var api := _api()
	if api == null:
		return
	var r: Dictionary = api.craft_alt_recipe(recipe_id, book_index, bag_index)
	var ok_msg := "融合升阶成功"
	if recipe_id == "brew_elixir":
		ok_msg = "调和出深海灵药"
	elif recipe_id == "refine_mat":
		ok_msg = "材料提纯成功"
	elif recipe_id == "gem_heart":
		ok_msg = "凝聚出潮汐之心"
	elif recipe_id == "catalyst_forge":
		ok_msg = "淬炼升阶成功"
	_report(r, ok_msg)


func _do_upgrade(material_index: int, book_index: int, bag_index: int) -> void:
	var api := _api()
	if api == null:
		return
	if material_index < 0:
		return
	var r: Dictionary = api.upgrade_book_item(material_index, book_index, bag_index)
	_report(r, "升阶成功")


## ★ 第六十二轮：把两瓶同款同品级的药水合成一瓶。
##
## 三个下标与 `_do_upgrade` 同构：`bag_index_a` 永远是**背包**里被拖起来的那瓶
## （不是 stash 下标！两者不是一回事，混用会合成掉另一瓶），
## 目标 b 用 `book_index_b >= 0` 表示书页上第几件（此时 `bag_index_c` 传 -1），
## 否则用 `bag_index_c` 表示背包第几格。
##
## 能不能合（是不是药水、同不同种、品级是否相同、是不是已经红级）全在 C++ 判，
## 这里不复制一份规则 —— 复制出来的那份一定会和 C++ 慢慢走偏，而且不报错。
func _do_merge(bag_index_a: int, book_index_b: int, bag_index_c: int) -> void:
	var api := _api()
	if api == null:
		return
	if bag_index_a < 0:
		return
	# 老 DLL 没有这个方法时不要假装成功 —— 说一句，玩家才知道是版本问题。
	if not bool(api.call("has_merge")):
		toast("这个版本的 C++ 还不支持药水合成", MtPalette.DIM)
		return
	_report(api.merge_book_item(bag_index_a, book_index_b, bag_index_c), "合成成功")


func _do_rotate_page(index: int) -> void:
	var api := _api()
	if api == null:
		return
	# 转不动是常态（方页转过来还是方页）。C++ 会在 reason 里说清楚，
	# 由 `_report()` 原样 toast —— 这里不自己编文案。
	_report(api.rotate_book_page(index), "书页已旋转")


func _do_remove_page(index: int) -> void:
	var api := _api()
	if api == null:
		return
	if _report(api.remove_book_page(index), "书页已收进袋子"):
		_hover_page = -1


## 统一处理 C++ 的 ActionResult：成功就 toast + 刷新，失败就把 reason 原样显示。
## **不在这里判断「为什么失败」** —— 原因只有 C++ 知道（见文件头铁律）。
func _report(r: Dictionary, ok_text: String) -> bool:
	var t := String(r.get("type", "none"))
	var data: Dictionary = r.get("data", {}) if typeof(r.get("data", {})) == TYPE_DICTIONARY else {}
	# 第六十轮：书页本体也有四个成功类型，走同一条路径。
	# 第六十二轮：药水合成加了 `book_merged`。
	# 忘了加进来的后果很具体：动作其实成功了，但界面不刷新、不 toast，
	# 玩家会以为「拖了半天没反应」再拖一次。
	if t == "book_placed" or t == "book_moved" or t == "book_removed" or t == "book_used" \
			or t == "book_page_placed" or t == "book_page_moved" \
			or t == "book_page_rotated" or t == "book_page_removed" \
			or t == "book_upgraded" or t == "book_merged":
		toast(ok_text, MtPalette.SAFE)
		action_done.emit(t, true, ok_text)
		refresh(_api().get_book_info())
		return true
	# 合成的失败暂时也归在 `book_fail`；顺手认一下 `book_merge_fail`，
	# 免得哪天 C++ 拆出独立类型时，失败变成「静默刷新、什么都不说」。
	if t == "book_fail" or t == "book_merge_fail":
		# ★ 第三十八改：`reason` 在**顶层**，不在 `data` 里。
		#
		#   C++ 的 `make_result()` / `page_fail()` 都是 `d["reason"] = ...`，
		#   而这里原来只读 `data.get("reason")` —— 恒为空，于是所有失败
		#   都退化成兜底文案「操作失败」。
		#
		#   后果很具体：玩家把道具拖到**没铺书页的格子**上，C++ 明明回了
		#   「这里没有书页」（该去铺一张页），界面却说「操作失败」（什么都没说清）。
		#   用户报的「拖不动」有一半是这句模糊提示造成的 —— 他以为功能坏了。
		var reason := String(r.get("reason", ""))
		if reason.is_empty():
			reason = String(data.get("reason", ""))
		if reason.is_empty():
			var logs: Array = r.get("log", [])
			if not logs.is_empty():
				reason = String(logs.back())
		if reason.is_empty():
			reason = "操作失败"
		toast(reason, MtPalette.DANGER)
		action_done.emit(t, false, reason)
		refresh(_api().get_book_info())
		return false
	# 契约外的返回：不崩，刷新一次
	refresh(_api().get_book_info())
	return false


# ================================================================ 键盘

## 只收 Delete / R。**不再收 Esc / B / Tab / K** —— 本面板不是模态的，
## 那些键归 main.gd 统一处理（以前它要负责「关掉自己」，现在没有「关」这个动作）。
func _unhandled_input(event: InputEvent) -> void:
	if not (event is InputEventKey):
		return
	var k := event as InputEventKey
	if not k.pressed or k.echo:
		return
	if k.keycode == KEY_DELETE and _hover >= 0:
		_do_remove(_hover)
		get_viewport().set_input_as_handled()
		return
	if k.keycode == KEY_R:
		# ★ 第六十二轮：「把鼠标移到那张页上按 R」= 顺时针转 90°。
		#
		# 和右键的分工：右键要求**瞄准空白页格**（点在已摆好的道具上会被
		# `_placement_at(cell) >= 0` 提前 return），R 只要求「鼠标停在这张页
		# 覆盖的任意一格上」—— 页上摆满东西时 R 仍然能用（能不能转由 C++ 说）。
		#
		# ★ 第六十三轮：优先级**反过来**了 —— 先拿鼠标停在的那一格反查页主，
		#   查不到才退回 `_hover_page`。以前是「先信 `_hover_page`」，
		#   而那个值在页被挪走/数据刷新之后会停在旧下标上，指向另一张页甚至越界，
		#   于是玩家把鼠标放在这张页上按 R，转的是别处（或者干脆被提示劝退）。
		#   `_hover_cell` 是「鼠标在哪一格」的直接记录，比缓存的页下标可靠。
		var pgi := -1
		if _hover_cell.x >= 0:
			pgi = _page_owner(_hover_cell.x, _hover_cell.y)
		if pgi < 0:
			pgi = _hover_page
		if pgi < 0 or pgi >= _pages.size():
			toast("把鼠标移到要旋转的书页上再按 R", MtPalette.DIM)
			get_viewport().set_input_as_handled()
			return
		_do_rotate_page(int(_pages[pgi].get("index", pgi)))
		get_viewport().set_input_as_handled()
