extends RefCounted

## GameApi —— 表现层访问 C++ 逻辑层的**唯一入口**。
##
## 铁律（契约 §0）：
##   表现层只能「问 C++ 发生了什么，然后把结果演出来」。
##   本文件不做任何游戏规则计算，只负责：
##     1. 安全地实例化 MagicGame；
##     2. 对每个契约方法做「存在性 + 返回类型」校验并按契约 §8 规范化返回值；
##     3. C++ 尚未实现 / 方法缺失 / 抛错时，给出可被 UI 展示的明确错误，
##        而不是让 GDScript 崩溃。
##
## C++ 层此刻可能还没实现完。本类必须做到「C++ 一就绪就能跑」：
## 只要 C++ 按契约暴露方法，这里零改动即可工作。
##
## 用法：
##   const GameApi = preload("res://scripts/core/game_api.gd")
##   var api = GameApi.new()
##   if not api.available: 显示错误画面
##
## 契约对应关系见每段注释（§3 公共 API / §4 stats / §5 tile / §6 monster /
## §7 shop / §8 ActionResult / §9 sprite）。

const CLASS_NAME := "MagicGame"

# ---- 状态 ----
var available: bool = false          ## C++ 类是否可实例化
var game: Object = null              ## MagicGame 实例（不可用时为 null）
var last_error: String = ""          ## 最近一次失败原因（中文，可直接显示）
var missing_methods: PackedStringArray = PackedStringArray()  ## 缺失的契约方法

# ---- 契约常量（§1）----
const MAP_W := 11
const MAP_H := 11
const TILE_SIZE := 96

# ---- 契约 §3 要求实现的全部方法 ----
const REQUIRED_METHODS := [
	"reset", "reset_to_floor",
	"get_map_width", "get_map_height", "get_tile_size", "get_max_floor",
	"get_floor", "get_player_pos", "get_player_facing", "get_stats",
	"get_tile_info", "get_monster_info", "get_shop_info", "get_log",
	"is_game_over", "is_victory",
	"try_move", "interact", "buy_shop_item", "refresh_shop", "use_selected_item",
	"face_to",
	"save_game", "load_game", "has_save",
	# 背包（docs/BAG_SPEC.md §2）
	"get_bag_info", "use_item", "drop_item", "use_all_items",
	# 书页（docs/BOOK_SPEC.md §6）——「背包乱斗」式的格子盘
	"get_book_info", "place_book_item", "move_book_item",
	"remove_book_item", "use_book_tool",
]

# ---- 契约 §8 的合法 ActionResult type ----
const ACTION_TYPES := [
	"none", "move", "blocked", "combat", "combat_lose", "pickup", "door",
	"door_locked", "stairs", "npc", "shop_open", "shop_buy", "shop_fail",
	"shop_refresh",
	"level_up", "victory", "game_over",
	# 背包（docs/BAG_SPEC.md §3）
	# ⚠️ "bag_dropped" 是 Lead 后续补进契约的（BAG_SPEC §3 最初漏了这一项）：
	# drop_item(index) 成功时返回 type="bag_dropped"，data={item_id,count,slot}，
	# count 是**丢弃后该槽的剩余堆叠数**（0 表示槽已移除并前移）。
	# 漏进这个白名单会被 normalize_action() 改写成 "none"，
	# 于是丢弃明明成功了、UI 却当作无事发生。
	"bag_moved", "bag_full", "bag_used", "bag_dropped", "bag_fail",
	# ★ 第九十一改：宝箱与暗墙（第八十六~九十改新增的地块）。
	#
	#   ⚠️ 这个坑**第二次**发生了：C++ 明明返回 type="chest"，
	#   白名单没有 → 被改写成 "none" → UI 当作无事发生（实测 gold/keys 全没变）。
	#   和第六十四轮 bag_dropped 是同一类故障。
	#   **凡是 C++ 新增 action type，必须同步这里**，否则表现层静默吞掉。
	"chest", "secret_wall",
	# 六章机关：珊瑚开关、潮汐开关、拆除骨碑。
	"mechanism",
	# 书页（docs/BOOK_SPEC.md §6）
	# ⚠️ 这五个 type 必须在这里，否则 normalize_action() 会把它们改写成 "none" ——
	# 表现层看到的就是「摆上书页的操作成功了，但界面毫无反应」。
	# 第四十八轮在背包上踩过同一个坑，这次提前写进白名单。
	"book_placed", "book_moved", "book_removed", "book_used", "book_fail",
	# 书页本体（第六十轮）、武器升阶（第六十一轮）。
	# 同一个坑又踩了一次的机会在这里掐掉：这四个 book_page_* 与
	# book_upgraded 漏掉的话，页能拖、武器能升级，界面却一片安静。
	"book_page_placed", "book_page_moved", "book_page_rotated", "book_page_removed",
	"book_upgraded",
	# 重复道具合成（第六十二轮）。
	# ⚠️ 这个坑历史上踩过三次（第四十八轮背包、第六十轮书页、第六十一轮升阶）：
	#   漏进白名单 ⇒ normalize_action() 把它改写成 "none" ⇒ C++ 真的合成了，
	#   界面却一片安静，玩家以为没成功。新增任何 C++ 动作类型都必须先想这一步。
	"book_merged",
	# 2.0 即时动作战斗桥接（Phase 1）
	"rt_damage", "rt_heal", "rt_kill", "boss_locked",
]


# ================================================================ 生命周期

func _init() -> void:
	_probe()


func _probe() -> void:
	if not ClassDB.class_exists(CLASS_NAME):
		available = false
		last_error = "未找到 C++ 类 `%s`：GDExtension 未加载或未注册。\n请先执行 build.bat 构建扩展，并确认 bin/ 下有 DLL。" % CLASS_NAME
		return

	if not ClassDB.can_instantiate(CLASS_NAME):
		available = false
		last_error = "C++ 类 `%s` 已注册但无法实例化（can_instantiate 为 false）。" % CLASS_NAME
		return

	var inst: Object = ClassDB.instantiate(CLASS_NAME)
	if inst == null:
		available = false
		last_error = "`ClassDB.instantiate(\"%s\")` 返回 null。" % CLASS_NAME
		return

	game = inst
	available = true

	# 记录缺失方法，供错误画面与自检报告使用
	missing_methods = PackedStringArray()
	for m in REQUIRED_METHODS:
		if not game.has_method(m):
			missing_methods.append(m)
	if not missing_methods.is_empty():
		last_error = "C++ 层缺少契约方法：" + ", ".join(missing_methods)


## 重试探测（用户点「重试」时调用）。
func retry() -> void:
	game = null
	available = false
	last_error = ""
	missing_methods = PackedStringArray()
	_probe()


## 是否所有契约方法都齐备（齐备才认为 C++ 真正就绪）。
func is_contract_complete() -> bool:
	return available and missing_methods.is_empty()


# ================================================================ 安全调用层

func _call(method: String, args: Array = [], fallback: Variant = null) -> Variant:
	if not available or game == null:
		return fallback
	if not game.has_method(method):
		return fallback
	return game.callv(method, args)


func _call_int(method: String, args: Array = [], fallback: int = 0) -> int:
	var v: Variant = _call(method, args, fallback)
	if typeof(v) == TYPE_INT or typeof(v) == TYPE_FLOAT:
		return int(v)
	return fallback


func _call_bool(method: String, args: Array = [], fallback: bool = false) -> bool:
	var v: Variant = _call(method, args, fallback)
	if typeof(v) == TYPE_BOOL:
		return v
	return fallback


func _call_dict(method: String, args: Array = []) -> Dictionary:
	var v: Variant = _call(method, args, null)
	if typeof(v) == TYPE_DICTIONARY:
		return v
	return {}


func _call_vec2i(method: String, args: Array = [], fallback: Vector2i = Vector2i.ZERO) -> Vector2i:
	var v: Variant = _call(method, args, fallback)
	if typeof(v) == TYPE_VECTOR2I:
		return v
	if typeof(v) == TYPE_VECTOR2:
		var v2: Vector2 = v
		return Vector2i(int(v2.x), int(v2.y))
	return fallback


func _call_string(method: String, args: Array = [], fallback: String = "") -> String:
	var v: Variant = _call(method, args, fallback)
	if typeof(v) == TYPE_STRING or typeof(v) == TYPE_STRING_NAME:
		return String(v)
	return fallback


# ================================================================ §3 生命周期

func reset() -> void:
	_call("reset")


func reset_to_floor(floor_num: int) -> void:
	_call("reset_to_floor", [floor_num])


# ================================================================ §3 静态信息

func get_map_width() -> int:
	return _call_int("get_map_width", [], MAP_W)


func get_map_height() -> int:
	return _call_int("get_map_height", [], MAP_H)


func get_tile_size() -> int:
	return _call_int("get_tile_size", [], TILE_SIZE)


func get_max_floor() -> int:
	return _call_int("get_max_floor", [], 10)


# ================================================================ §3 状态查询

func get_floor() -> int:
	return _call_int("get_floor", [], 1)


## 当前关的「章-关」标签（如 "2-3"）。C++ 没实现时退回按楼层号拼一个。
func get_level_label() -> String:
	return _call_string("get_level_label", [], "1-1")


func get_level_label_of(level: int) -> String:
	return _call_string("get_level_label_of", [level], "1-1")


## 当前章名（如「珊瑚回廊」）。
func get_chapter_name() -> String:
	return _call_string("get_chapter_name", [], "")


func get_chapter_name_of(level: int) -> String:
	return _call_string("get_chapter_name_of", [level], "")


## 本关结构信息：{bosses:[…], has_boss, cleared}。BOSS 门禁与 BGM 都读它。
func get_level_info() -> Dictionary:
	return _call_dict("get_level_info")


## 当前楼层机关状态（珊瑚开关 / 潮位 / 骨碑）。旧核心库没有该接口时返回空字典。
func get_mechanism_info() -> Dictionary:
	if not available or game == null or not game.has_method("get_mechanism_info"):
		return {}
	return _call_dict("get_mechanism_info")


func get_player_pos() -> Vector2i:
	return _call_vec2i("get_player_pos", [], Vector2i.ZERO)


func get_player_facing() -> Vector2i:
	return _call_vec2i("get_player_facing", [], Vector2i(0, 1))


## §4 get_stats()，缺失键用契约初始值兜底。
func get_stats() -> Dictionary:
	var raw := _call_dict("get_stats")
	return normalize_stats(raw)


## §5 get_tile_info(x, y)。
func get_tile_info(x: int, y: int) -> Dictionary:
	var raw := _call_dict("get_tile_info", [x, y])
	return normalize_tile(raw)


## §6 get_monster_info(x, y)，非怪物返回 {}。
func get_monster_info(x: int, y: int) -> Dictionary:
	var raw := _call_dict("get_monster_info", [x, y])
	return normalize_monster(raw)


## §7 get_shop_info()。
func get_shop_info() -> Dictionary:
	var raw := _call_dict("get_shop_info")
	return normalize_shop(raw)


## §3 get_log()，String 数组。
func get_log() -> Array:
	var v: Variant = _call("get_log", [], [])
	if typeof(v) == TYPE_ARRAY or typeof(v) == TYPE_PACKED_STRING_ARRAY:
		var out: Array = []
		for line in v:
			out.append(String(line))
		return out
	return []


func is_game_over() -> bool:
	return _call_bool("is_game_over", [], false)


func is_victory() -> bool:
	return _call_bool("is_victory", [], false)


# ================================================================ 逐回合战斗
#   C++ 提供：begin_combat / combat_strike / end_combat /
#             is_in_combat / get_combat_state
#   这些是"挥剑一刀一刀砍"的支撑：每刀由 C++ 按标准公式结算，
#   表现层只负责把每刀结果演出来，不做任何战斗运算。

func has_turn_combat() -> bool:
	return available and game != null and game.has_method("begin_combat") \
		and game.has_method("combat_strike") and game.has_method("end_combat")


func is_in_combat() -> bool:
	return _call_bool("is_in_combat", [], false)


## 只改朝向，不移动玩家。鼠标点怪物时先调它，再 begin_combat()，
## 否则 C++ 会按「上一次键盘移动留下的朝向」先打面前那只怪（见 C++ 注释）。
func face_to(dx: int, dy: int) -> Dictionary:
	if not available or game == null or not game.has_method("face_to"):
		return {}
	return _call_dict("face_to", [dx, dy])


func begin_combat() -> Dictionary:
	return _call_dict("begin_combat")


func combat_strike() -> Dictionary:
	return _call_dict("combat_strike")


func end_combat() -> Dictionary:
	return _call_dict("end_combat")


func get_combat_state() -> Dictionary:
	return _call_dict("get_combat_state")


# ---- 实时战斗（第一百七十二改）----
# 表现层每帧调 combat_tick(delta) 推进，C++ 按 1/speed 的节奏结算出手。
func has_realtime_combat() -> bool:
	return available and game != null and game.has_method("combat_tick")


## 推进 delta 秒，返回这一帧内发生的所有出手事件（可能是空数组）。
func combat_tick(delta: float) -> Array:
	if not available or game == null or not game.has_method("combat_tick"):
		return []
	var r: Variant = game.call("combat_tick", delta)
	return r if r is Array else []


## 命中率（0..1）。attacker_is_player=true 表示算「玩家打怪」的命中率。
func get_hit_chance(attacker_is_player: bool) -> float:
	if not available or game == null or not game.has_method("hit_chance"):
		return 0.95
	var r: Variant = game.call("hit_chance", attacker_is_player)
	return float(r) if r is float else 0.95


func get_combat_stats() -> Dictionary:
	return _call_dict("combat_stats")


# ================================================================ 怪物 AI

func has_monster_ai() -> bool:
	return available and game != null and game.has_method("monster_turn")


func set_monster_ai_enabled(enabled: bool) -> void:
	if available and game != null and game.has_method("set_monster_ai_enabled"):
		game.call("set_monster_ai_enabled", enabled)


func is_monster_ai_enabled() -> bool:
	return _call_bool("is_monster_ai_enabled", [], false)


## 推进一个怪物回合。返回 {events: Array, game_over: bool}。
func monster_turn() -> Dictionary:
	return _call_dict("monster_turn")


# ================================================================ §3 动作

## 朝 (dx, dy) 走一格并结算。返回规范化后的 ActionResult（§8）。
func try_move(dx: int, dy: int) -> Dictionary:
	var raw := _call_dict("try_move", [dx, dy])
	return normalize_action(raw)


## 与面前格子交互。返回规范化后的 ActionResult（§8）。
func interact() -> Dictionary:
	var raw := _call_dict("interact")
	return normalize_action(raw)


## 商店购买。返回规范化后的 ActionResult（§8）。
func buy_shop_item(index: int) -> Dictionary:
	var raw := _call_dict("buy_shop_item", [index])
	return normalize_action(raw)


## 花金币刷新商店货架。返回规范化后的 ActionResult（§8）。
## 成功时 type == "shop_refresh"，结果里带新的 shop 字典。
func refresh_shop() -> Dictionary:
	var raw := _call_dict("refresh_shop")
	return normalize_action(raw)


## §3 预留接口，契约说明当前恒返回 {"ok":false,"type":"none"}。
##
## ⚠️ 背包实装后（docs/BAG_SPEC.md §2 末条）C++ 把它改成转调 use_item(index)，
## 所以现在拿到的可能是 "bag_fail"（空背包时 index 0 越界）。
## 这里只做形状规范化，语义判断仍归 C++。
func use_selected_item(index: int) -> Dictionary:
	var raw := _call_dict("use_selected_item", [index])
	return normalize_action(raw)


# ================================================================ 背包（docs/BAG_SPEC.md）
#   铁律：usable / usable_reason 由 C++ 判定，本层只透传。
#   表现层**绝不**自己算「满血能不能喝药」「战斗里能不能用卷轴」。

## §2 get_bag_info()，按 BAG_SPEC §2 的冻结结构规范化。
## C++ 未实现时返回空背包（cap=12, count=0, items=[]），UI 显示「背包是空的」而不是崩溃。
func get_bag_info() -> Dictionary:
	var raw := _call_dict("get_bag_info")
	return normalize_bag(raw)


## §2 use_item(index)。返回规范化 ActionResult（§8，type 属于 bag_* 那组）。
func use_item(index: int) -> Dictionary:
	var raw := _call_dict("use_item", [index])
	return normalize_action(raw)


## §2 drop_item(index)。返回规范化 ActionResult。
func drop_item(index: int) -> Dictionary:
	var raw := _call_dict("drop_item", [index])
	return normalize_action(raw)


## §2 use_all_items()。返回 {"used": int, "kept": int}。
## C++ 未实现时返回 used=0/kept=0（而不是 null），调用方不必判空。
func use_all_items() -> Dictionary:
	var raw := _call_dict("use_all_items")
	return {
		"used": int(raw.get("used", 0)),
		"kept": int(raw.get("kept", 0)),
	}


# ---------------------------------------------------------------- 书页（BOOK_SPEC §6）

## §6 get_book_info()。返回书页 dict：
## {w, h, cells, used_cells, free_cells, atk_bonus, def_bonus,
##  placements[], stash[], pages[], page_grid, page_count, page_cells}
##
## placements 与 stash 的差别只在「摆没摆上书页」——它们背后是同一份数据
## （见 magic_game.h 的「一套账」注释），所以 stash 就是背包里还没摆上去的那些。
##
## 第六十轮（用户 m02503 需求 4）加了书页这几项：
##   pages      —— 已铺在 6×5 区域上的书页，每项
##                 {index, shape, rot, x, y, w, h, cells, name, cells_rel}
##                 cells_rel 是旋转后每一格的相对坐标 [[gx,gy],…]，免得 UI 再实现一遍位图旋转
##   page_grid  —— 6×5 每格归属哪张页（-1 = 没有页），供 UI 上色
##   page_count —— 已铺页数
##   page_cells —— **真正可用的格数**（不是 cells=30），玩家关心的就是这个数
func get_book_info() -> Dictionary:
	var raw := _call_dict("get_book_info")
	if raw.is_empty():
		return {"w": 0, "h": 0, "cells": 0, "used_cells": 0, "free_cells": 0,
			"atk_bonus": 0, "def_bonus": 0, "placements": [], "stash": [],
			"pages": [], "page_grid": [], "page_count": 0, "page_cells": 0,
			"grade_system": false}
	# 第六十一轮：品级能力探测。老 DLL 的 book_dict() 不带 grade 字段，
	# 面板据此决定「不画品级边框、不接升阶手势」，而不是画一圈灰色的「白」。
	var has_grade := false
	if raw.has("placements") and raw["placements"] is Array:
		for p in raw["placements"]:
			if p is Dictionary and (p as Dictionary).has("grade"):
				has_grade = true
				break
	if not has_grade and raw.has("stash") and raw["stash"] is Array:
		for s in raw["stash"]:
			if s is Dictionary and (s as Dictionary).has("grade"):
				has_grade = true
				break
	raw["grade_system"] = has_grade
	return raw


## §6 place_book_item(item_id, x, y)。**item_id 是 BookItemId，不是旧 ItemId。**
##
## ⚠️ 两套枚举在 4/5/6/7 上数值重叠而含义完全不同（ItemId 4=攻击宝珠、
##    BookItemId 4=骨刺长矛），C++ 侧只接受书页 id。要放「背包里的某件东西」
##    时，从 get_book_info() 的 stash 条目里取它的 id（那里 id 和 item_id 都有）。
func place_book_item(item_id: int, x: int, y: int, rot: int = 0) -> Dictionary:
	var r := ((rot % 4) + 4) % 4
	if r != 0 and available and game != null and game.has_method("place_book_item_rot"):
		return normalize_action(_call_dict("place_book_item_rot", [item_id, x, y, r]))
	var raw := _call_dict("place_book_item", [item_id, x, y])
	return normalize_action(raw)


## §6 move_book_item(index, x, y[, rot])。index 是 placements 数组下标，不是格坐标。
func move_book_item(index: int, x: int, y: int, rot: int = -1) -> Dictionary:
	if rot >= 0 and available and game != null and game.has_method("move_book_item_rot"):
		return normalize_action(_call_dict("move_book_item_rot", [index, x, y, ((rot % 4) + 4) % 4]))
	var raw := _call_dict("move_book_item", [index, x, y])
	return normalize_action(raw)


## §6 remove_book_item(index)。拿下来的物件回背包（背包满则拒绝）。
func remove_book_item(index: int) -> Dictionary:
	var raw := _call_dict("remove_book_item", [index])
	return normalize_action(raw)


## §6 use_book_tool(index)。书页上的非战斗工具（目前只有回城卷轴）。
func use_book_tool(index: int) -> Dictionary:
	var raw := _call_dict("use_book_tool", [index])
	return normalize_action(raw)


# ---- 书页本身（第六十轮，用户 m02503 需求 4）--------------------------------
#
# 书页是一层**容器**：6×5 区域里铺着若干张俄罗斯方块形状的页，
# 只有被某张页覆盖的格子才能摆道具（允许一件道具跨两张页，只要每格都有页）。
#
# 下面的 index 都是 `get_book_info().pages` 数组的下标，不是格坐标。

## 铺一张书页。shape 是 BookPageShapeId（1=短页2格 2=长条页3格 3=折角页3格
## 4=长页4格 5=方页4格 6=T形页 7=L形页 8=S形页），rot 是顺时针旋转 0..3。
func place_book_page(shape: int, rot: int, x: int, y: int) -> Dictionary:
	var raw := _call_dict("place_book_page", [shape, rot, x, y])
	return normalize_action(raw)


## 挪一张已铺的书页。页上还摆着东西时会被拒（reason「这张书页上还摆着东西，先挪走」）。
func move_book_page(index: int, x: int, y: int) -> Dictionary:
	var raw := _call_dict("move_book_page", [index, x, y])
	return normalize_action(raw)


## 把一张已铺的书页顺时针转 90°。转了形状不变会被拒（reason「这张书页转过来还是原样」）。
func rotate_book_page(index: int) -> Dictionary:
	var raw := _call_dict("rotate_book_page", [index])
	return normalize_action(raw)


## 收起一张已铺的书页。页上还摆着东西时会被拒。
func remove_book_page(index: int) -> Dictionary:
	var raw := _call_dict("remove_book_page", [index])
	return normalize_action(raw)


## C++ 是否已实现书页五件套（写法对齐 has_bag()：直接问 game 有没有这些方法，
## 不引一个 _has() 辅助函数 —— 本文件里根本没有那个函数）。
func has_book() -> bool:
	if not available or game == null:
		return false
	return game.has_method("get_book_info") and game.has_method("place_book_item") 		and game.has_method("move_book_item") and game.has_method("remove_book_item")


## C++ 是否已实现「书页本身是道具」这一层（第六十轮，用户 m02503 需求 4）。
##
## 单独问一次，是为了让表现层能优雅降级：没有这层时格盘就是普通 30 格棋盘，
## 界面不该画出一堆空白页，也不该接受拖书页。
func has_book_pages() -> bool:
	if not available or game == null:
		return false
	return game.has_method("place_book_page") and game.has_method("move_book_page") \
		and game.has_method("rotate_book_page") and game.has_method("remove_book_page")


## C++ 是否已实现武器升阶（第六十一轮）。UI 靠它决定要不要给武器画品级边框、
## 要不要接受「材料拖到武器上」这个手势 —— 老 DLL 上这些操作会静默无效。
func has_grades() -> bool:
	if not available or game == null:
		return false
	return game.has_method("upgrade_book_item")


## 用背包里第 material_index 格的材料，升级一件武器。
##
## 目标定位有两个下标（第六十一轮）：
##   * book_index >= 0 → 升书页上第 book_index 件（placements 数组下标）
##   * book_index <  0 → 升背包里第 bag_index 格
## 两个都传，是因为「这把剑现在在哪」是界面状态，不是玩家要表达的意思。
##
## 返回：成功 `book_upgraded`（grade/grade_name/grade_color/book/bag/…），
## 失败 `book_fail` + reason（不是升阶材料 / 只有武器可以升阶 /
## 已经是最高品级 / 材料与下一品级不匹配）。
func upgrade_book_item(material_index: int, book_index: int, bag_index: int) -> Dictionary:
	var raw := _call_dict("upgrade_book_item", [material_index, book_index, bag_index])
	return normalize_action(raw)


## C++ 是否已实现重复道具合成（第六十二轮）。
func has_merge() -> bool:
	if not available or game == null:
		return false
	return game.has_method("merge_book_item")


## 把两件同款同品级的药水合成一件高一级的（第六十二轮，用户 m05990 第 3 条）。
##
## 目标定位与 upgrade_book_item() 同构：
##   * book_index_b >= 0 → 目标是书页上第 book_index_b 件（此时忽略 bag_index_c）
##   * book_index_b <  0 → 目标是背包里第 bag_index_c 格
## `bag_index_a` 永远是背包里被消耗掉的那一件。
##
## 成功 `book_merged`（grade/grade_name/grade_color/book_index/bag_index/book/bag），
## 失败 `book_fail` + reason（只有红药水/蓝药水可以合成 / 目标位置没有东西 /
## 不能拿自己和自己合成 / 不是同一种药水，不能合成 / 品级不同，不能合成 /
## 已经是最高品级）。
func merge_book_item(bag_index_a: int, book_index_b: int, bag_index_c: int) -> Dictionary:
	var raw := _call_dict("merge_book_item", [bag_index_a, book_index_b, bag_index_c])
	return normalize_action(raw)


## C++ 是否已实现「查看怎么升阶 / 怎么合成」（第六十三轮）。
func has_craft_info() -> bool:
	if not available or game == null:
		return false
	return game.has_method("get_craft_info")


## 查一件道具的升阶/合成信息（第六十三轮，用户 m06766 需求 2）。
##
## 定位与 upgrade_book_item() 同构：
##   * book_index >= 0 → 书页上第 book_index 件（忽略 bag_index）
##   * book_index <  0 → 背包里第 bag_index 格
##
## 返回 {ok, reason, kind("upgrade"/"merge"/"material"/"none"), name,
##       grade, grade_name, grade_color, capped, next_grade, next_grade_name,
##       need_item_id, need_item_name, need_count, have_count, missing, ready,
##       title, lines}。
##
## ★ 表现层**只许显示 title 与 lines**。规则（哪种东西能升、升一级要哪颗材料、
##   合成要几瓶）全部住在 C++，界面再推断一遍就会跟规则走散。
##
## 这是只读查询：不改状态、不清日志、不需要 normalize_action 的白名单。
func get_craft_info(book_index: int, bag_index: int) -> Dictionary:
	if not available or game == null:
		return {}
	if not game.has_method("get_craft_info"):
		return {}
	return _call_dict("get_craft_info", [book_index, bag_index])


## 执行多途径合成/淬炼/提纯（dup_fuse / catalyst_forge / brew_elixir / refine_mat / gem_heart）。
func craft_alt_recipe(recipe_id: String, book_index: int, bag_index: int) -> Dictionary:
	if not available or game == null or not game.has_method("craft_alt_recipe"):
		return normalize_action({"type": "book_fail", "reason": "当前核心库不支持此合成途径"})
	return normalize_action(_call_dict("craft_alt_recipe", [recipe_id, book_index, bag_index]))


## C++ 是否已实现游戏图鉴（第六十五轮，用户 m08021 需求 2）。
func has_codex() -> bool:
	if not available or game == null:
		return false
	return game.has_method("get_codex_info")


## 取图鉴快照（第六十五轮）。
##
## 返回 {monsters, items, books, grades, keys} 五张表，**全部是 C++ 表里的原始值**。
## 这是只读查询：不依赖当前存档、不改状态、不需要 normalize_action 白名单。
## 老 DLL 没有这个方法时返回空字典，界面据此显示「这个版本的 C++ 还没有图鉴」。
func get_codex_info() -> Dictionary:
	if not available or game == null:
		return {}
	if not game.has_method("get_codex_info"):
		return {}
	return _call_dict("get_codex_info", [])


## C++ 是否已实现背包四件套（供 UI 决定要不要显示背包入口 / 测试给出明确失败原因）。
func has_bag() -> bool:
	if not available or game == null:
		return false
	return game.has_method("get_bag_info") and game.has_method("use_item") \
		and game.has_method("drop_item")


# ================================================================ §3 存读档

func save_game(path: String) -> bool:
	return _call_bool("save_game", [path], false)


func load_game(path: String) -> bool:
	return _call_bool("load_game", [path], false)


func has_save(path: String) -> bool:
	return _call_bool("has_save", [path], false)


# ================================================================ 规范化（严格按契约 key 名）

## §4：保证 HUD 需要的每个键都存在且类型正确。
func normalize_stats(raw: Dictionary) -> Dictionary:
	return {
		"hp": int(raw.get("hp", 0)),
		"max_hp": int(raw.get("max_hp", 0)),
		"atk": int(raw.get("atk", 0)),
		"def": int(raw.get("def", 0)),
		"gold": int(raw.get("gold", 0)),
		"exp": int(raw.get("exp", 0)),
		"level": int(raw.get("level", 1)),
		"exp_next": int(raw.get("exp_next", 0)),
		"key_yellow": int(raw.get("key_yellow", 0)),
		"key_blue": int(raw.get("key_blue", 0)),
		"key_red": int(raw.get("key_red", 0)),
		"floor": int(raw.get("floor", 1)),
		# 实时战斗三属性（第一百七十二改）
		"speed": float(raw.get("speed", 1.0)),
		"accuracy": int(raw.get("accuracy", 100)),
		"evasion": int(raw.get("evasion", 0)),
	}


## §5：保证 type/sprite/walkable/monster_id/name 存在。
func normalize_tile(raw: Dictionary) -> Dictionary:
	return {
		"type": int(raw.get("type", 0)),
		"walkable": bool(raw.get("walkable", false)),
		"sprite": String(raw.get("sprite", "")),
		"monster_id": int(raw.get("monster_id", -1)),
		"name": String(raw.get("name", "")),
		# 第一百七十二改：棋盘渲染靠它认 BOSS（放大 + 专属贴图 + 王冠）。
		# 白名单不放行的话，表现层永远拿到 false。
		"is_boss": bool(raw.get("is_boss", false)),
		"boss_kind": int(raw.get("boss_kind", 0)),
		# 六章机关：门/机关/潮汐路/骨碑的即时状态；白名单必须放行。
		"mechanism": String(raw.get("mechanism", "")),
		"channel": String(raw.get("channel", "")),
		"active": bool(raw.get("active", false)),
		"open": bool(raw.get("open", false)),
		"passable_when": String(raw.get("passable_when", "")),
		"support": String(raw.get("support", "")),
	}


## §6：非怪物返回空字典（保持契约语义：{} 表示「没有怪物」）。
func normalize_monster(raw: Dictionary) -> Dictionary:
	if raw.is_empty():
		return {}
	return {
		"id": int(raw.get("id", -1)),
		"name": String(raw.get("name", "")),
		"hp": int(raw.get("hp", 0)),
		"max_hp": int(raw.get("max_hp", 0)),
		"atk": int(raw.get("atk", 0)),
		"def": int(raw.get("def", 0)),
		"gold": int(raw.get("gold", 0)),
		"exp": int(raw.get("exp", 0)),
		"sprite": String(raw.get("sprite", "")),
		"can_defeat": bool(raw.get("can_defeat", false)),
		"damage_taken": int(raw.get("damage_taken", 0)),
		"safe": bool(raw.get("safe", false)),
		# 实时战斗三属性（第一百七十二改）。
		# ⚠️ 这个白名单会丢弃未列出的字段 —— 新字段不加进来，
		# 上层拿到的就是 null（本轮踩过：C++ 加了字段但这里没加）。
		"is_boss": bool(raw.get("is_boss", false)),
		"boss_kind": int(raw.get("boss_kind", 0)),
		"speed": float(raw.get("speed", 1.0)),
		"accuracy": int(raw.get("accuracy", 100)),
		"evasion": int(raw.get("evasion", 0)),
		"hit_chance_to_hit": float(raw.get("hit_chance_to_hit", 0.95)),
		"hit_chance_to_be_hit": float(raw.get("hit_chance_to_be_hit", 0.95)),
		"buffs": raw.get("buffs", []),
		"buff_mask": int(raw.get("buff_mask", 0)),
		"base_def": int(raw.get("base_def", raw.get("def", 0))),
		"base_speed": float(raw.get("base_speed", raw.get("speed", 1.0))),
	}


## §7：保证 open 与 items 结构完整。
func normalize_shop(raw: Dictionary) -> Dictionary:
	var items_out: Array = []
	var raw_items: Variant = raw.get("items", [])
	if typeof(raw_items) == TYPE_ARRAY:
		for it in raw_items:
			if typeof(it) != TYPE_DICTIONARY:
				continue
			var d: Dictionary = it
			items_out.append({
				"index": int(d.get("index", items_out.size())),
				"sprite": String(d.get("sprite", "")),
				"name": String(d.get("name", "")),
				"desc": String(d.get("desc", "")),
				"cost": int(d.get("cost", 0)),
				"kind": String(d.get("kind", "")),
				"amount": int(d.get("amount", 0)),
			})
	return {
		"open": bool(raw.get("open", false)),
		"refresh_cost": int(raw.get("refresh_cost", 20)),
		"columns": int(raw.get("columns", 5)),
		"rows": int(raw.get("rows", 2)),
		"items": items_out,
	}


## BAG_SPEC §2：保证 cap/count/items 结构完整，items 里每个字段都在。
##
## ⚠️ 两条**不能**自作主张的地方：
##   ① `usable` / `usable_reason` **原样透传** —— 满血能不能喝药是 C++ 判的，
##      这里若加一句 `hp >= max_hp` 就变成了表现层算规则（违反契约 §0）。
##   ② `items` **不做排序也不做过滤** —— 契约说 C++ 按 index 升序、只含非空格，
##      我们照单全收；若 C++ 给了脏数据，宁可显示出问题也不要悄悄"修正"。
##      唯一做的容错是：字段缺失时给类型安全的默认值，避免 UI 拿到 null 崩掉。
func normalize_bag(raw: Dictionary) -> Dictionary:
	var cap := int(raw.get("cap", 12))
	if cap <= 0:
		cap = 12
	var items_out: Array = []
	var raw_items: Variant = raw.get("items", [])
	if typeof(raw_items) == TYPE_ARRAY:
		for it in raw_items:
			if typeof(it) != TYPE_DICTIONARY:
				continue
			var d: Dictionary = it
			items_out.append({
				"index": int(d.get("index", items_out.size())),
				"id": int(d.get("id", 0)),
				"count": int(d.get("count", 0)),
				"name": String(d.get("name", "")),
				"sprite": String(d.get("sprite", "")),
				"desc": String(d.get("desc", "")),
				"usable": bool(d.get("usable", false)),
				"usable_reason": String(d.get("usable_reason", "")),
			})
	# count 以 C++ 给的为准；缺失时才退回 items.size()（两者语义不同：
	# count 是占用格数，items 也只含非空格，所以正常情况下两者相等）。
	var count := int(raw.get("count", items_out.size()))
	return {
		"cap": cap,
		"count": count,
		"items": items_out,
	}


## §8：ActionResult 统一结构。
## 只做「形状规范化」，绝不推导游戏结果——
## 未声明的 type 一律降级为 "none"，附加字段原样透传给演出层。
func normalize_action(raw: Dictionary) -> Dictionary:
	var out: Dictionary = raw.duplicate(true)

	var t := String(out.get("type", "none"))
	if not ACTION_TYPES.has(t):
		t = "none"
	out["type"] = t

	out["ok"] = bool(out.get("ok", false))

	# log：统一成 Array[String]
	var logs: Array = []
	var raw_log: Variant = out.get("log", [])
	if typeof(raw_log) == TYPE_ARRAY:
		for line in raw_log:
			logs.append(String(line))
	elif typeof(raw_log) == TYPE_STRING:
		logs.append(String(raw_log))
	out["log"] = logs

	# stats：动作返回的 stats 若缺失，调用方应自行再取一次（契约 §8 说会带，做兜底）
	if typeof(out.get("stats", null)) == TYPE_DICTIONARY:
		out["stats"] = normalize_stats(out["stats"])
	else:
		out["stats"] = {}

	# ---- 背包动作的附加字段：契约说在 `data` 子字典里，实测 C++ 放在**顶层**。
	# 两边都收：`data` 优先，缺失的键从顶层补齐。演出层只认 `data`，
	# 这样 C++ 无论按哪种写法返回，UI 都不用改。
	# （BAG_SPEC §3：data = {item_id, count, slot} / {reason, item_id}）
	var bag_t := t == "bag_moved" or t == "bag_used" or t == "bag_dropped" \
		or t == "bag_full" or t == "bag_fail"
	if bag_t:
		var d: Dictionary = {}
		var raw_data: Variant = out.get("data", null)
		if typeof(raw_data) == TYPE_DICTIONARY:
			d = (raw_data as Dictionary).duplicate(true)
		for key in ["item_id", "count", "slot", "reason"]:
			if not d.has(key) and out.has(key):
				d[key] = out[key]
		out["data"] = d

	return out


# ================================================================ 2.0 即时动作战斗桥接

func rt_take_damage(raw_dmg: int, source_name: String) -> Dictionary:
	return normalize_action(_call_dict("rt_take_damage", [raw_dmg, source_name]))


func rt_heal(amount: int, max_hp_bonus: int = 0) -> Dictionary:
	return normalize_action(_call_dict("rt_heal", [amount, max_hp_bonus]))


func rt_kill_monster(monster_id: int, cell_x: int = -1, cell_y: int = -1) -> Dictionary:
	return normalize_action(_call_dict("rt_kill_monster", [monster_id, cell_x, cell_y]))


func rt_interact_cell(cell_x: int, cell_y: int) -> Dictionary:
	return normalize_action(_call_dict("rt_interact_cell", [cell_x, cell_y]))


func rt_get_monster_def(monster_id: int) -> Dictionary:
	return _call_dict("rt_get_monster_def", [monster_id])


func rt_grant_item(item_id: int, grade: int = 1) -> Dictionary:
	return normalize_action(_call_dict("rt_grant_item", [item_id, grade]))


func rt_altar_bargain(mode: int = 0) -> Dictionary:
	if not available or game == null or not game.has_method("rt_altar_bargain"):
		return {"ok": false, "type": "none"}
	return _call_dict("rt_altar_bargain", [mode])


## 2.0 Phase3：命运门持久化进度。
func get_fate_progress() -> Dictionary:
	if not available or game == null or not game.has_method("get_fate_progress"):
		return {"clues": 0, "abyss_contract": 0, "used_mask": 0, "used_all": []}
	return _call_dict("get_fate_progress")


func fate_mark_used(floor_no: int, door_id: int) -> Dictionary:
	if not available or game == null or not game.has_method("fate_mark_used"):
		return {}
	return _call_dict("fate_mark_used", [floor_no, door_id])


func fate_add_progress(clue_delta: int, contract_delta: int, clue_chapter: int = 0) -> Dictionary:
	if not available or game == null or not game.has_method("fate_add_progress"):
		return {}
	return _call_dict("fate_add_progress", [clue_delta, contract_delta, clue_chapter])


func get_ending_info() -> Dictionary:
	if available and game != null and game.has_method("get_ending_info"):
		return _call_dict("get_ending_info")
	return {}


func get_chapter_story(chapter: int) -> Dictionary:
	if available and game != null and game.has_method("get_chapter_story"):
		return _call_dict("get_chapter_story", [chapter])
	return {}


func get_memory_fragments() -> Dictionary:
	if available and game != null and game.has_method("get_memory_fragments"):
		return _call_dict("get_memory_fragments")
	return {}


# ================================================================ 调试辅助

## 自检摘要，供 headless 日志与错误画面展示。
func describe() -> String:
	if not available:
		return "GameApi: UNAVAILABLE — " + last_error
	var s := get_stats()
	return "GameApi: OK  floor=%d pos=%s stats(hp=%d/%d atk=%d def=%d gold=%d keys=%d/%d/%d)" % [
		get_floor(), str(get_player_pos()),
		s["hp"], s["max_hp"], s["atk"], s["def"], s["gold"],
		s["key_yellow"], s["key_blue"], s["key_red"],
	]
