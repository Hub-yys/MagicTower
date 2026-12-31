extends SceneTree

## 回归：所有书页道具既有商店来源，也有地图来源。
##
## 商店侧：商品池新增 淬毒短匕/骨刺长矛/深海炸弹/潮汐之心/回城卷轴，
## 旧有的红蓝药水、攻防宝石、大剑、重盾、灵药也继续在池里。买下后进背包、
## 可在书页上摆放（匕首与长矛以前没有 ItemId，连背包都进不去）。
## 地图侧：新增 23..28 六种可拾取格（前 6 层各放一件），踩上去进背包。
##
## 跑法：APPDATA=<可写目录> Godot --headless --path . --script res://tools/verify_item_sources.gd

const SAVE := "user://verify_item_sources.json"
var g: Object
var fails := 0
var checks := 0

func _initialize() -> void:
	_run.call_deferred()

func _ok(cond: bool, msg: String) -> void:
	checks += 1
	print(("  PASS  " if cond else "  FAIL  ") + msg)
	if not cond:
		fails += 1

func _pages_full() -> Array:
	var out: Array = []
	for y in range(5):
		out.append({"shape": 4, "rot": 0, "x": 0, "y": y})
		out.append({"shape": 1, "rot": 0, "x": 4, "y": y})
	return out

func _find_type(floor_no: int, want: int) -> Vector2i:
	g.reset_to_floor(floor_no)
	for y in range(g.get_map_height()):
		for x in range(g.get_map_width()):
			if int(g.get_tile_info(x, y).get("type", -1)) == want:
				return Vector2i(x, y)
	return Vector2i(-1, -1)

func _bfs(start: Vector2i, goal: Vector2i) -> Array:
	var q: Array = [start]
	var prev := {start: start}
	while not q.is_empty():
		var cur: Vector2i = q.pop_front()
		if cur == goal:
			break
		for d in [Vector2i(0, 1), Vector2i(1, 0), Vector2i(0, -1), Vector2i(-1, 0)]:
			var n: Vector2i = cur + d
			if prev.has(n) or n.x < 0 or n.y < 0 or n.x >= g.get_map_width() or n.y >= g.get_map_height():
				continue
			if n != goal and not bool(g.get_tile_info(n.x, n.y).get("walkable", false)):
				continue
			prev[n] = cur
			q.append(n)
	var path: Array = []
	if not prev.has(goal):
		return path
	var at := goal
	while at != start:
		path.push_front(at)
		at = prev[at]
	return path

func _run() -> void:
	g = ClassDB.instantiate("MagicGame")
	g.reset()
	g.set_monster_ai_enabled(false)
	print("=== A. 地图上确实存在新的书页道具格，可走到并拾取进背包 ===")
	var map_specs := [
		[23, "淬毒短匕", "dagger", 16],
		[24, "骨刺长矛", "spear", 17],
		[25, "深海灵药", "elixir", 3],
		[26, "深海炸弹", "bomb", 8],
		[27, "潮汐之心", "revive", 9],
		[28, "回城卷轴", "scroll_tp", 10],
		[29, "攻击宝珠", "gem_red", 4],
		[30, "防御宝珠", "gem_blue", 5],
	]
	for sp in map_specs:
		var want_type := int(sp[0])
		var found_floor := -1
		var found_at := Vector2i(-1, -1)
		for f in range(1, g.get_max_floor() + 1):
			var at := _find_type(f, want_type)
			if at.x >= 0:
				found_floor = f
				found_at = at
				break
		_ok(found_floor > 0, "地图全塔有 %s（tile=%d），首见第 %d 层 %s" % [
			String(sp[1]), want_type, found_floor, str(found_at)])
		if found_floor <= 0:
			continue
		var ti: Dictionary = g.get_tile_info(found_at.x, found_at.y)
		_ok(bool(ti.get("walkable", false)) and String(ti.get("sprite", "")) == String(sp[2]),
			"%s 是可通行的拾取格，贴图=%s" % [String(sp[1]), String(ti.get("sprite", ""))])
		var path := _bfs(g.get_player_pos(), found_at)
		_ok(not path.is_empty(), "第 %d 层从出生点能走到 %s" % [found_floor, String(sp[1])])
		if path.is_empty():
			continue
		var placed := false
		var last_result := ""
		for step in path:
			var d: Vector2i = step - g.get_player_pos()
			var r: Dictionary = g.try_move(d.x, d.y)
			last_result = String(r.get("type", ""))
			if step == found_at:
				placed = last_result == "bag_moved"
		_ok(placed, "踩上 %s 后返回 bag_moved（实际 %s）" % [String(sp[1]), last_result])
		if placed:
			var bag: Array = g.get_bag_info().get("items", [])
			var got := false
			for it in bag:
				# 地图格用书页侧名称（攻击宝珠 / 防御宝珠），进背包后用道具侧
				# 同名宝物（攻击宝石 / 防御宝石）—— 以权威 item_id 为准。
				if int(it.get("id", -1)) == int(sp[3]):
					got = true
			_ok(got, "拾取后背包里有 %s（item_id=%d）" % [String(sp[1]), int(sp[3])])

	print("=== B. 商店可刷出全部书页道具（含新增 5 种），可购买进背包并摆上书页 ===")
	var doc := {
		"version": 2, "floor": 1, "px": 1, "py": 9, "fx": 0, "fy": -1,
		"hp": 1000, "max_hp": 1100, "atk": 44, "def": 29, "gold": 999999,
		"exp": 0, "level": 2, "key_yellow": 9, "key_blue": 9, "key_red": 9,
		"victory": false, "boss_dead": false, "grid": [],
		"pages": _pages_full(), "book": [], "bag": [],
	}
	var f := FileAccess.open(SAVE, FileAccess.WRITE)
	f.store_string(JSON.stringify(doc))
	f.close()
	_ok(bool(g.load_game(SAVE)), "测试存档（金币 999999）载入")
	g.set_monster_ai_enabled(false)
	var all_book_names := [
		"红药水", "蓝药水", "攻击宝石", "防御宝石", "深海大剑", "珊瑚重盾",
		"淬毒短匕", "骨刺长矛", "深海炸弹", "潮汐之心", "回城卷轴", "深海灵药",
	]
	var need_buy := ["淬毒短匕", "骨刺长矛", "深海炸弹", "潮汐之心", "回城卷轴"]
	var seen := {}
	var bought := {}
	var attempts := 0
	var duplicate_batches := 0
	for attempt in range(400):
		attempts = attempt + 1
		var offers: Array = g.get_shop_info().get("items", [])
		var names_this_batch := {}
		for it in offers:
			var nm := String(it.get("name", ""))
			seen[nm] = true
			if names_this_batch.has(nm):
				duplicate_batches += 1
			names_this_batch[nm] = true
			if nm in need_buy and not bought.has(nm):
				_ok(bool(it.get("into_bag", false)), "商店新商品「%s」标记为进背包" % nm)
				var r: Dictionary = g.buy_shop_item(int(it.get("index", -1)))
				_ok(bool(r.get("ok", false)), "购买「%s」成功" % nm)
				if bool(r.get("ok", false)):
					bought[nm] = true
		if bought.size() >= need_buy.size():
			var all_seen := true
			for nm0 in all_book_names:
				if not seen.has(nm0):
					all_seen = false
					break
			if all_seen:
				break
		g.refresh_shop()
	var missing: Array = []
	for nm in all_book_names:
		if not seen.has(nm):
			missing.append(nm)
	_ok(missing.is_empty(), "商品池（反复刷新 %d 次内）能刷出全部 12 种书页道具；缺=%s" % [attempts, str(missing)])
	_ok(bought.size() == need_buy.size(), "新增的 5 种书页道具都能实际买下；已买=%s" % str(bought.keys()))
	_ok(duplicate_batches == 0, "每批货架不重复上架同一件商品（重复批次=%d）" % duplicate_batches)

	var stash: Array = g.get_book_info().get("stash", [])
	var want_place := {
		"淬毒短匕": [3, Vector2i(0, 0)],
		"骨刺长矛": [4, Vector2i(1, 0)],
		"深海炸弹": [10, Vector2i(2, 0)],
		"潮汐之心": [11, Vector2i(4, 0)],
		"回城卷轴": [12, Vector2i(0, 4)],
	}
	for nm in need_buy:
		# 2.0 起枪系重命名为「骨刺三叉戟」；商店/地图旧键仍显示骨刺长矛，
		# 进背包后的权威物品名随 Phase 2 武器库更新。其余名称不变。
		var bag_name: String = "骨刺三叉戟" if nm == "骨刺长矛" else nm
		var has_it := false
		for it in stash:
			if String(it.get("name", "")) == bag_name:
				has_it = true
		_ok(has_it, "买到后进背包：%s" % bag_name)
		if has_it:
			var bid := int(want_place[nm][0])
			var pos: Vector2i = want_place[nm][1]
			var rr: Dictionary = g.place_book_item(bid, pos.x, pos.y)
			_ok(bool(rr.get("ok", false)), "%s 可摆上书页（book_id=%d @ %s）：%s" % [
				nm, bid, str(pos), String(rr.get("reason", rr.get("type", "ok")))])
			# 2.0 Phase2：飞刀系与枪系不能混放。本测试目的是验证「每件都能单独摆上去」，
			# 所以测完首件飞刀后收回，给下一件枪系让出流派锁；跨流派拒绝由专门测试覆盖。
			if bool(rr.get("ok", false)) and nm == "淬毒短匕":
				g.remove_book_item(0)
	DirAccess.remove_absolute(ProjectSettings.globalize_path(SAVE))
	print("ITEMSOURCES_ASSERTIONS=%d" % checks)
	print("ITEMSOURCES_RESULT=", "PASS" if fails == 0 else "FAIL")
	quit(0 if fails == 0 else 1)
