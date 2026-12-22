extends SceneTree

## 验证：6 章 58 关的结构 + BOSS 门禁（第六十六轮）。
##
## 跑法：
##   Godot --headless --path . --script res://tools/verify_levels58.gd
##
## 判据分三层：
##   A. 静态：关卡数、章节边界、「章-关」标签
##   B. 逐关结构：楼梯 / 门 / 怪物 / 出口 / BOSS 数量与品级
##   C. BOSS 门禁：BOSS 活着时楼梯上锁；BOSS 死后解锁；双 BOSS 要两只都死；
##      读档后门禁仍然成立（门禁是**扫格子**得出的，不是记标志）
##
## 最后一行固定为 LEVELS58_RESULT=PASS / FAIL。

const TILE_EMPTY := 0
const TILE_WALL := 1
const TILE_STAIRS_UP := 2
const TILE_STAIRS_DOWN := 3
const TILE_DOOR_YELLOW := 4
const TILE_DOOR_BLUE := 5
const TILE_DOOR_RED := 6
const TILE_MONSTER := 15
const TILE_SHOP := 17
const TILE_EXIT := 20

## 章号 -> 本章关卡数（与 game_data.h 的 chapter_table() 一致）。
const CHAPTERS := [[1, 5], [2, 10], [3, 12], [4, 15], [5, 10], [6, 6]]

## 扁平关卡号 -> 该关 BOSS 数。用户口径：BOSS **按章**投放。
##   1-5 关底；2-3/2-7 小 + 2-10 关底；3-3/3-7/3-10 小 + 3-12 关底；
##   4-3/4-7/4-11/4-14 小 + 4-15 关底（**双 BOSS**）；
##   5-3/5-6/5-9 小 + 5-10 关底；6-1~6-5 每关一个，6-6 最终 BOSS。
const BOSS_LEVELS := {
	5: 1,
	8: 1, 12: 1, 15: 1,
	18: 1, 22: 1, 25: 1, 27: 1,
	30: 1, 34: 1, 38: 1, 41: 1, 42: 2,
	45: 1, 48: 1, 51: 1, 52: 1,
	53: 1, 54: 1, 55: 1, 56: 1, 57: 1, 58: 1,
}

## 关底 BOSS（kind=2）与最终 BOSS（kind=3）所在的关卡。
## 第六章的 6-1~6-5 是「每关一个守关 BOSS」，品级按关底算（kind=2）。
const CHAPTER_END_LEVELS := [5, 15, 27, 42, 52, 53, 54, 55, 56, 57]
const FINAL_LEVEL := 58

## 有商店的关（gen.js 的 SHOP_LEVELS）。
const SHOP_LEVELS := [3, 9, 15, 21, 27, 33, 39, 45, 51, 57]

const GRANT := "res://_lv58_grant.json"

var _pass := 0
var _fail := 0
var _fail_lines: Array[String] = []


func _init() -> void:
	print("=== 6 章 58 关结构自测 ===")
	if not ClassDB.class_exists("MagicGame"):
		print("FAIL  MagicGame 未注册（GDExtension 未加载）")
		print("LEVELS58_RESULT=FAIL")
		quit(1)
		return

	_test_static()
	_test_structure()
	_test_boss_gate()
	_test_dual_boss()
	_test_save_version()

	print("")
	print("--- 汇总: %d PASS / %d FAIL ---" % [_pass, _fail])
	for line in _fail_lines:
		print("   失败项: ", line)
	print("LEVELS58_RESULT=", "PASS" if _fail == 0 else "FAIL")
	quit(0 if _fail == 0 else 1)


# ---------------------------------------------------------------------------
#  断言小工具
# ---------------------------------------------------------------------------
func _check(cond: bool, what: String) -> bool:
	if cond:
		_pass += 1
	else:
		_fail += 1
		_fail_lines.append(what)
		print("FAIL  ", what)
	return cond


func _new_game() -> Object:
	return ClassDB.instantiate("MagicGame")


func _scan(g: Object) -> Dictionary:
	## 扫当前层的 11×11，返回各类格子的坐标与计数。
	var out := {
		"up": [], "down": [], "doors": [], "monsters": [], "shops": [], "exits": [],
	}
	for y in range(11):
		for x in range(11):
			var t := int(g.get_tile_info(x, y).get("type", -1))
			match t:
				TILE_STAIRS_UP:
					out["up"].append(Vector2i(x, y))
				TILE_STAIRS_DOWN:
					out["down"].append(Vector2i(x, y))
				TILE_DOOR_YELLOW, TILE_DOOR_BLUE, TILE_DOOR_RED:
					out["doors"].append(Vector2i(x, y))
				TILE_MONSTER:
					out["monsters"].append(Vector2i(x, y))
				TILE_SHOP:
					out["shops"].append(Vector2i(x, y))
				TILE_EXIT:
					out["exits"].append(Vector2i(x, y))
	return out


func _boss_cells(g: Object) -> Array:
	## 当前层所有 BOSS 的坐标（靠 monster_info 的 is_boss，不认 id）。
	var cells: Array = []
	for y in range(11):
		for x in range(11):
			var info: Dictionary = g.get_monster_info(x, y)
			if info.is_empty():
				continue
			if bool(info.get("is_boss", false)):
				cells.append(Vector2i(x, y))
	return cells


func _free_neighbor(g: Object, target: Vector2i) -> Vector2i:
	## target 旁边一个能站人的空地（不是墙、不是怪、不是门）。
	for d in [Vector2i(0, 1), Vector2i(0, -1), Vector2i(-1, 0), Vector2i(1, 0)]:
		var n: Vector2i = target + d
		if n.x < 0 or n.y < 0 or n.x >= 11 or n.y >= 11:
			continue
		var t := int(g.get_tile_info(n.x, n.y).get("type", -1))
		if t == TILE_EMPTY:
			return n
	return Vector2i(-1, -1)


func _stand_spot(g: Object, target: Vector2i) -> Dictionary:
	## 找一个能站到 target 旁边的位置。
	##
	## 生成器故意把 BOSS 摆在楼梯/出口的**唯一通路**上，所以楼梯旁边常常
	## 只有 BOSS 格和墙 —— 探针不能「站在怪身上」。这里先找现成的空地，
	## 找不到就退而求其次找一格墙，用存档的 grid 覆盖把它打开。
	var free := _free_neighbor(g, target)
	if free.x >= 0:
		return {"pos": free, "open": false}
	for d in [Vector2i(0, 1), Vector2i(0, -1), Vector2i(-1, 0), Vector2i(1, 0)]:
		var n: Vector2i = target + d
		if n.x < 0 or n.y < 0 or n.x >= 11 or n.y >= 11:
			continue
		if int(g.get_tile_info(n.x, n.y).get("type", -1)) == TILE_WALL:
			return {"pos": n, "open": true}
	return {"pos": Vector2i(-1, -1), "open": false}


func _open_entry(floor_no: int, pos: Vector2i) -> Dictionary:
	return {"f": floor_no, "x": pos.x, "y": pos.y, "t": TILE_EMPTY, "m": -1}


func _grant(floor_no: int, pos: Vector2i, grid: Array = []) -> bool:
	## 写一份 v2 存档并读进去 —— 探针改不了属性，只能走这条路。
	var abs_path := ProjectSettings.globalize_path(GRANT)
	var doc := {
		"version": 2, "floor": floor_no, "level_label": "",
		"px": pos.x, "py": pos.y, "fx": 0, "fy": -1,
		"hp": 999999, "max_hp": 999999, "atk": 999999, "def": 999999,
		"gem_atk_gain": 0, "gem_def_gain": 0, "potion_maxhp_gain": 0,
		"gold": 0, "exp": 0, "level": 1,
		"key_yellow": 9, "key_blue": 9, "key_red": 9,
		"victory": false, "kills": 0,
		"grid": grid, "bag": [],
		"pages": [
			{"shape": 5, "rot": 0, "x": 1, "y": 1},
			{"shape": 3, "rot": 0, "x": 4, "y": 1},
		],
	}
	var f := FileAccess.open(abs_path, FileAccess.WRITE)
	if f == null:
		print("FAIL  写不出探针存档：", abs_path)
		_fail += 1
		return false
	f.store_string(JSON.stringify(doc))
	f.close()
	return true


func _kill_adjacent(g: Object) -> bool:
	## 把身边那只怪打完（逐回合接口，和 selftest 一致）。
	var beg: Dictionary = g.begin_combat()
	if String(beg.get("type", "")) != "combat_begin":
		return false
	for i in range(400):
		var st: Dictionary = g.combat_strike()
		if String(st.get("type", "")) != "combat_strike":
			break
		if bool(st.get("killed", false)):
			break
	g.end_combat()
	return true


# ---------------------------------------------------------------------------
#  A. 静态
# ---------------------------------------------------------------------------
func _test_static() -> void:
	var g := _new_game()
	_check(int(g.get_max_floor()) == 58, "MAX_FLOOR = 58（实际 %d）" % int(g.get_max_floor()))

	# 章节边界：1-1..1-5 / 2-1..2-10 / … / 6-1..6-6
	var expect_first := [1, 6, 16, 28, 43, 53]
	var expect_last := [5, 15, 27, 42, 52, 58]
	for i in range(6):
		var ch: int = CHAPTERS[i][0]
		var cnt: int = CHAPTERS[i][1]
		_check(String(g.get_level_label_of(expect_first[i])) == "%d-1" % ch,
				"第 %d 关标签 = %d-1（实际 %s）" % [expect_first[i], ch,
				String(g.get_level_label_of(expect_first[i]))])
		_check(String(g.get_level_label_of(expect_last[i])) == "%d-%d" % [ch, cnt],
				"第 %d 关标签 = %d-%d（实际 %s）" % [expect_last[i], ch, cnt,
				String(g.get_level_label_of(expect_last[i]))])
		_check(String(g.get_chapter_name_of(expect_first[i])) != "",
				"第 %d 关有章名" % expect_first[i])
	_check(String(g.get_level_label_of(58)) == "6-6", "末关标签 = 6-6")
	_check(String(g.get_chapter_name_of(58)) == String(g.get_chapter_name_of(53)),
			"6-1 与 6-6 同章")


# ---------------------------------------------------------------------------
#  B. 逐关结构
# ---------------------------------------------------------------------------
func _test_structure() -> void:
	var g := _new_game()
	g.set_monster_ai_enabled(false)

	for f in range(1, 59):
		g.reset_to_floor(f)
		var s := _scan(g)
		var tag := "L%d(%s)" % [f, String(g.get_level_label())]

		# 楼梯：1 层没有下楼（那是出生点），末层没有上楼。
		if f < 58:
			_check(s["up"].size() == 1, "%s 有且只有 1 个上楼梯（实际 %d）" % [tag, s["up"].size()])
		else:
			_check(s["up"].size() == 0, "%s 没有上楼梯（末层）" % tag)
		if f > 1:
			_check(s["down"].size() == 1, "%s 有且只有 1 个下楼梯（实际 %d）" % [tag, s["down"].size()])
		else:
			_check(s["down"].size() == 0, "%s 没有下楼梯（首层）" % tag)

		_check(s["doors"].size() >= 1, "%s 至少 1 扇门（实际 %d）" % [tag, s["doors"].size()])
		_check(s["monsters"].size() >= 1, "%s 至少 1 只怪（实际 %d）" % [tag, s["monsters"].size()])

		# 出口只属于末层。
		if f == 58:
			_check(s["exits"].size() == 1, "%s 有且只有 1 个出口（实际 %d）" % [tag, s["exits"].size()])
		else:
			_check(s["exits"].size() == 0, "%s 没有出口（实际 %d）" % [tag, s["exits"].size()])

		# 商店只在指定关。
		var want_shop: bool = SHOP_LEVELS.has(f)
		_check((s["shops"].size() == 1) == want_shop,
				"%s 商店数量符合预期（期望 %s，实际 %d）" % [tag, want_shop, s["shops"].size()])

		# BOSS 数量与品级。
		var info: Dictionary = g.get_level_info()
		var bosses: Array = info.get("bosses", [])
		var want_n: int = int(BOSS_LEVELS.get(f, 0))
		_check(bosses.size() == want_n,
				"%s BOSS 数 = %d（实际 %d）" % [tag, want_n, bosses.size()])
		_check(_boss_cells(g).size() == want_n,
				"%s 地图上的 BOSS 格 = %d（实际 %d）" % [tag, want_n, _boss_cells(g).size()])
		_check(bool(info.get("has_boss", false)) == (want_n > 0),
				"%s has_boss 与地图一致" % tag)
		_check(bool(info.get("cleared", false)) == (want_n == 0),
				"%s 初始 cleared 只在无 BOSS 时为真" % tag)
		for b in bosses:
			var kind := int(b.get("kind", 0))
			var want_kind := 1
			if f == FINAL_LEVEL:
				want_kind = 3
			elif CHAPTER_END_LEVELS.has(f):
				want_kind = 2
			_check(kind == want_kind,
					"%s BOSS「%s」品级 = %d（实际 %d）" % [tag, String(b.get("name", "")), want_kind, kind])


# ---------------------------------------------------------------------------
#  C. BOSS 门禁
# ---------------------------------------------------------------------------
func _test_boss_gate() -> void:
	var g := _new_game()
	g.set_monster_ai_enabled(false)
	var f := 5
	g.reset_to_floor(f)
	var s := _scan(g)
	var up: Vector2i = s["up"][0]
	var spot := _stand_spot(g, up)
	var stand: Vector2i = spot["pos"]
	if not _check(stand.x >= 0, "L5 上楼梯旁边找得到站位"):
		return
	var stand_grid: Array = []
	if bool(spot["open"]):
		stand_grid.append(_open_entry(f, stand))

	# ① BOSS 活着：踩楼梯被拒
	_check(_grant(f, stand, stand_grid), "写探针存档（L5，站楼梯旁）")
	_check(g.load_game(GRANT), "读回探针存档")
	_check(int(g.get_floor()) == f, "读档后仍在 L5")
	var r: Dictionary = g.try_move(up.x - stand.x, up.y - stand.y)
	_check(String(r.get("type", "")) == "boss_locked",
			"BOSS 活着时踩上楼梯被拒（实际 %s）" % String(r.get("type", "")))
	_check(int(g.get_floor()) == f, "被拒后楼层不变")

	# ② 把 BOSS 打死
	g.reset_to_floor(f)
	var boss: Vector2i = _boss_cells(g)[0]
	var near_boss := _free_neighbor(g, boss)
	if not _check(near_boss.x >= 0, "L5 BOSS 旁边有能站人的空地"):
		return
	_check(_grant(f, near_boss), "写探针存档（L5，站 BOSS 旁）")
	_check(g.load_game(GRANT), "读回探针存档")
	_check(_kill_adjacent(g), "打死 L5 的 BOSS")
	_check(int(g.get_level_info().get("bosses", []).size()) == 1, "BOSS 槽位还在（只是死了）")
	_check(bool(g.get_level_info().get("cleared", false)), "打死 BOSS 后 cleared = true")

	# ③ 读档后门禁仍然成立 —— 门禁是扫格子得出的，存档里把 BOSS 格清成空地即可
	g.reset_to_floor(f)
	var cleared_grid := stand_grid.duplicate()
	cleared_grid.append(_open_entry(f, boss))
	_check(_grant(f, stand, cleared_grid), "写探针存档（L5，BOSS 格已清）")
	_check(g.load_game(GRANT), "读回探针存档")
	_check(bool(g.get_level_info().get("cleared", false)), "读档后 cleared = true（扫格子）")
	var r2: Dictionary = g.try_move(up.x - stand.x, up.y - stand.y)
	_check(String(r2.get("type", "")) == "stairs",
			"BOSS 死后楼梯解锁（实际 %s）" % String(r2.get("type", "")))
	_check(int(g.get_floor()) == f + 1, "上到了 L6（实际 %d）" % int(g.get_floor()))


func _test_dual_boss() -> void:
	var g := _new_game()
	g.set_monster_ai_enabled(false)
	var f := 42
	g.reset_to_floor(f)
	var cells := _boss_cells(g)
	if not _check(cells.size() == 2, "4-15 是双 BOSS（实际 %d）" % cells.size()):
		return

	# 先清掉一只：门禁必须仍然上锁
	var near := Vector2i(-1, -1)
	for c in cells:
		near = _free_neighbor(g, c)
		if near.x >= 0:
			break
	if not _check(near.x >= 0, "4-15 有一只 BOSS 旁边能站人"):
		return
	_check(_grant(f, near), "写探针存档（4-15，站第一只 BOSS 旁）")
	_check(g.load_game(GRANT), "读回探针存档")
	_check(_kill_adjacent(g), "打死 4-15 的第一只 BOSS")
	var info: Dictionary = g.get_level_info()
	_check(not bool(info.get("cleared", false)), "只死一只时 cleared 仍为 false")
	var alive := 0
	for b in info.get("bosses", []):
		if bool(b.get("alive", false)):
			alive += 1
	_check(alive == 1, "还剩 1 只 BOSS 活着（实际 %d）" % alive)

	# 两只都清掉：解锁
	g.reset_to_floor(f)
	var s := _scan(g)
	var up: Vector2i = s["up"][0]
	var spot := _stand_spot(g, up)
	var stand: Vector2i = spot["pos"]
	if not _check(stand.x >= 0, "4-15 上楼梯旁边找得到站位"):
		return
	var grid := [_open_entry(f, cells[0]), _open_entry(f, cells[1])]
	if bool(spot["open"]):
		grid.append(_open_entry(f, stand))
	_check(_grant(f, stand, grid), "写探针存档（4-15，两只 BOSS 都已清）")
	_check(g.load_game(GRANT), "读回探针存档")
	_check(bool(g.get_level_info().get("cleared", false)), "两只都死后 cleared = true")
	var r: Dictionary = g.try_move(up.x - stand.x, up.y - stand.y)
	_check(String(r.get("type", "")) == "stairs",
			"双 BOSS 全灭后楼梯解锁（实际 %s）" % String(r.get("type", "")))


# ---------------------------------------------------------------------------
#  D. 存档版本
# ---------------------------------------------------------------------------
func _test_save_version() -> void:
	var g := _new_game()
	var abs_path := ProjectSettings.globalize_path(GRANT)
	var f := FileAccess.open(abs_path, FileAccess.WRITE)
	if not _check(f != null, "写得出 v1 存档"):
		return
	# 10 关时代的老存档：楼层号、怪物表、BOSS 门禁全对不上，必须被拒。
	f.store_string(JSON.stringify({"version": 1, "floor": 7, "px": 1, "py": 1,
			"hp": 1000, "max_hp": 1000, "atk": 10, "def": 10, "gold": 0,
			"exp": 0, "level": 1, "key_yellow": 1, "key_blue": 0, "key_red": 0,
			"victory": false, "boss_dead": false, "grid": [], "bag": [], "pages": []}))
	f.close()
	_check(not g.load_game(GRANT), "v1 老存档被拒绝")
	_check(int(g.get_floor()) == 1, "拒绝后仍是新局的第 1 关")
	DirAccess.remove_absolute(abs_path)
