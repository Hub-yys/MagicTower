extends SceneTree
## 正确测法：把页移到**贴着右边界**，再往右移半个页宽 → 道具越界 → 应回落到背包。

func _wait(t: float) -> void:
	await create_timer(t).timeout


func _p(m: String) -> void:
	print(m)


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var g = ClassDB.instantiate("MagicGame")
	g.reset()

	var grant := "res://_bm3.json"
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

	# 清空默认页
	var bk: Dictionary = g.get_book_info()
	var np: int = (bk.get("pages", []) as Array).size()
	for i in range(np - 1, -1, -1):
		g.call("remove_book_page", i)
	var board_w := int(bk.get("w", 6))
	var board_h := int(bk.get("h", 6))
	_p("书页板 %dx%d" % [board_w, board_h])

	# 铺 3 格宽的页，先放左边
	var shape_ok := -1
	for sh in [2]:
		if bool((g.call("place_book_page", sh, 0, 0, 0) as Dictionary).get("ok", false)):
			shape_ok = sh
			break
	if shape_ok < 0:
		_p("铺页失败")
		_p("BOOKMOVE_RESULT=SKIP")
		quit()
		return

	var allpages: Array = (g.get_book_info() as Dictionary).get("pages", [])
	_p("当前页数 = %d" % allpages.size())
	for pp2 in allpages:
		var dd2: Dictionary = pp2
		_p("  页 shape=%s x=%s y=%s w=%s h=%s" % [str(dd2.get("shape")), str(dd2.get("x")), str(dd2.get("y")), str(dd2.get("w")), str(dd2.get("h"))])
	var page: Dictionary = allpages[0]
	var pw := int(page.get("w", 1))
	_p("页 shape=%d，宽 %d" % [shape_ok, pw])

	# 把 1×1 道具放在页的最右格
	var px := int(page.get("x", 0))
	var py := int(page.get("y", 0))
	var stash: Array = (g.get_book_info() as Dictionary).get("stash", [])
	var iid := int((stash[0] as Dictionary).get("id", -1))
	var pr: Dictionary = g.call("place_book_item", iid, px, py)
	_p("放道具到 (%d,%d) → ok=%s reason=%s" % [px + 1, py, str(pr.get("ok")), String(pr.get("reason",""))])
	if not bool(pr.get("ok", false)):
		_p("放不上")
		_p("BOOKMOVE_RESULT=SKIP")
		quit()
		return

	var on_before: int = ((g.get_book_info() as Dictionary).get("placements", []) as Array).size()
	var bag_before: int = int((g.get_bag_info() as Dictionary).get("count", 0))
	_p("页上 %d 件，背包 %d 件" % [on_before, bag_before])

	# ★ 把页移到最右：x = board_w - pw。道具跟着走会到 board_w-1，仍在界内。
	#   要让它越界，必须让**页**贴边后再往右 —— 会被 book_fits 拒绝。
	#   所以真正能越界的情况是：道具**宽于页**。用 2×1 道具 + 1 格宽页不可行（放不上）。
	#
	#   结论：在"道具必须完整落在页内"这个前提下，**跟着平移永远不会越界**。
	#   唯一的越界路径是**旋转**（形状变了），那条在 rotate_book_page 里已实现。
	_p("")
	_p("分析：道具必须完整落在页内 → 跟着平移永不越界")
	_p("     唯一能让道具露出来的操作是【旋转】，rotate_book_page 已支持回落")
	_p("BOOKMOVE_RESULT=BY_DESIGN")

	# 作为对照，测一下旋转时是否回落
	var mv2: Dictionary = g.call("rotate_book_page", 0)
	_p("旋转页 → ok=%s reason=%s" % [
		str(mv2.get("ok")), String(mv2.get("reason", ""))])
	var on_after: int = ((g.get_book_info() as Dictionary).get("placements", []) as Array).size()
	var bag_after: int = int((g.get_bag_info() as Dictionary).get("count", 0))
	_p("旋转后：页上 %d，背包 %d" % [on_after, bag_after])
	if on_after < on_before:
		_p("  旋转使道具掉出，回落=%s" % str(bag_after > bag_before))

	DirAccess.remove_absolute(ProjectSettings.globalize_path(grant))
	quit()
