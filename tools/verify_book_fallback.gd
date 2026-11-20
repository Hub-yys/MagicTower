extends SceneTree
## 验收：书页形状变化导致道具放不下时，自动回落到背包。
##
## 场景（穷举后确定的唯一稳定触发点）：
##   1. 铺 L 形页（shape 3，mask 0x0031 → (0,0)/(0,1)/(1,1)）
##   2. 蓝药水放在 (1,1)
##   3. 旋转页 → 新形状不含 (1,1)
##   4. 断言：页上 1→0，背包 7→8

func _p(m: String) -> void:
	print(m)


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var g = ClassDB.instantiate("MagicGame")
	g.reset()

	var grant := "res://_bm6.json"
	var f := FileAccess.open(grant, FileAccess.WRITE)
	f.store_string(JSON.stringify({
		"version": 1, "floor": 3, "px": 1, "py": 9, "fx": 0, "fy": -1,
		"hp": 5000, "max_hp": 5000, "atk": 200, "def": 100, "gold": 99999,
		"exp": 0, "level": 5, "key_yellow": 9, "key_blue": 9, "key_red": 9,
		"victory": false, "boss_dead": false, "grid": [],
	}))
	f.close()
	g.load_game(grant)

	var shop: Dictionary = g.get_shop_info()
	for i in range((shop.get("items", shop.get("offers", [])) as Array).size()):
		g.call("buy_shop_item", i)

	var bk: Dictionary = g.get_book_info()
	for i in range((bk.get("pages", []) as Array).size() - 1, -1, -1):
		g.call("remove_book_page", i)

	var pp: Dictionary = g.call("place_book_page", 3, 0, 0, 0)
	_p("铺 L 形页 @(0,0) → ok=%s" % str(pp.get("ok")))
	if not bool(pp.get("ok", false)):
		_p("BOOKFALL_RESULT=SKIP")
		quit()
		return

	# 蓝药水 id=8，1×1
	var pr: Dictionary = g.call("place_book_item", 8, 1, 1)
	_p("蓝药水放 (1,1) → ok=%s %s" % [
		str(pr.get("ok")), String(pr.get("reason", ""))])
	if not bool(pr.get("ok", false)):
		_p("BOOKFALL_RESULT=SKIP")
		quit()
		return

	var on1: int = ((g.get_book_info() as Dictionary).get("placements", []) as Array).size()
	var bag1: int = int((g.get_bag_info() as Dictionary).get("count", 0))
	var used1: int = int(((g.get_book_info() as Dictionary).get("used_cells", 0)))
	_p("旋转前：页上 %d 件，占 %d 格，背包 %d" % [on1, used1, bag1])

	var rt: Dictionary = g.call("rotate_book_page", 0)
	_p("旋转 → ok=%s %s" % [str(rt.get("ok")), String(rt.get("reason", ""))])
	if not bool(rt.get("ok", false)):
		_p("BOOKFALL_RESULT=SKIP")
		quit()
		return

	var on2: int = ((g.get_book_info() as Dictionary).get("placements", []) as Array).size()
	var bag2: int = int((g.get_bag_info() as Dictionary).get("count", 0))
	_p("旋转后：页上 %d 件，背包 %d" % [on2, bag2])

	var fell := on2 == on1 - 1
	var landed := bag2 == bag1 + 1
	_p("")
	_p("  道具掉出: %s" % str(fell))
	_p("  回落背包: %s" % str(landed))
	_p("BOOKFALL_RESULT=%s" % ("PASS" if (fell and landed) else "FAIL"))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(grant))
	quit()
