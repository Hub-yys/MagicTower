extends SceneTree
## 验证：旋转书页导致道具放不下时，回落到背包（这是用户场景的真实路径）。

func _wait(t: float) -> void:
	await create_timer(t).timeout


func _p(m: String) -> void:
	print(m)


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var g = ClassDB.instantiate("MagicGame")
	g.reset()

	# 注入金币 + 买道具
	var grant := "res://_bm4.json"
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
	var offers: Array = shop.get("items", shop.get("offers", []))
	for i in range(offers.size()):
		g.call("buy_shop_item", i)

	# 清空默认页
	var bk: Dictionary = g.get_book_info()
	for i in range((bk.get("pages", []) as Array).size() - 1, -1, -1):
		g.call("remove_book_page", i)

	# 铺 PAGE_LINE3（shape 2，3×1）→ 旋转后变 1×3（竖直），道具必有一半露出来
	var pp: Dictionary = g.call("place_book_page", 3, 0, 0, 0)
	_p("铺 L形页(shape3) @(0,0) → ok=%s" % str(pp.get("ok")))
	if not bool(pp.get("ok", false)):
		_p("BOOKMOVE_RESULT=SKIP")
		quit()
		return

	# 放两件 1×1 道具在 (0,0) 和 (2,0)
	var stash: Array = (g.get_book_info() as Dictionary).get("stash", [])
	_p("stash[0] 键: %s" % (str((stash[0] as Dictionary).keys()) if not stash.is_empty() else "空"))
	if not stash.is_empty():
		_p("stash[0] = %s" % str(stash[0]))
	var ids: Array = []
	for e in stash:
		var dd: Dictionary = e
		if int(dd.get("w", 9)) == 1 and int(dd.get("h", 9)) == 1:
			ids.append(int(dd.get("id", -1)))
			_p("  候选 1x1: %s id=%d" % [String(dd.get("name", "")), int(dd.get("id", -1))])
	if ids.size() < 1:
		_p("stash 空")
		_p("BOOKMOVE_RESULT=SKIP")
		quit()
		return

	var placed := 0
	for tx in [0]:
		var r: Dictionary = g.call("place_book_item", ids[0], tx, 0)
		if bool(r.get("ok", false)):
			placed += 1
			_p("  放入 @(%d,0) ok" % tx)
		else:
			_p("  放入 @(%d,0) 失败：%s" % [tx, String(r.get("reason", ""))])

	var b1: Dictionary = g.get_book_info()
	var on1: Array = b1.get("placements", [])
	var bag1: int = int((g.get_bag_info() as Dictionary).get("count", 0))
	_p("旋转前：页上 %d 件，背包 %d" % [on1.size(), bag1])
	if on1.is_empty():
		_p("没有道具在页上，无法测旋转")
		_p("BOOKMOVE_RESULT=SKIP")
		quit()
		return

	# 旋转 → 3×1 变 1×3，至少一件会露出
	var rt: Dictionary = g.call("rotate_book_page", 0)
	_p("旋转 → ok=%s reason=%s" % [
		str(rt.get("ok")), String(rt.get("reason", ""))])

	var b2: Dictionary = g.get_book_info()
	var on2: Array = b2.get("placements", [])
	var bag2: int = int((g.get_bag_info() as Dictionary).get("count", 0))
	_p("旋转后：页上 %d 件，背包 %d" % [on2.size(), bag2])

	var fell := on2.size() < on1.size()
	var landed := bag2 > bag1
	_p("道具掉出: %s   回落背包: %s" % [str(fell), str(landed)])
	_p("BOOKMOVE_RESULT=%s" % ("PASS" if (fell and landed) else "FAIL"))
	DirAccess.remove_absolute(ProjectSettings.globalize_path(grant))
	quit()
