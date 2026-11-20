extends SceneTree
## 穷举：L 形页每个可放格，旋转后道具是否掉出、是否回落背包。

func _p(m: String) -> void:
	print(m)


func _one(g, gid: int, cell: Vector2i) -> Dictionary:
	# 重新铺页 + 放道具，返回 {placed, fell, landed}
	return {}


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	for cell in [Vector2i(0, 0), Vector2i(0, 1), Vector2i(1, 1), Vector2i(2, 0)]:
		var g = ClassDB.instantiate("MagicGame")
		g.reset()

		# 注入金币买道具
		var grant := "res://_bm5.json"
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

		# 清空 + 铺 L 形
		var bk: Dictionary = g.get_book_info()
		for i in range((bk.get("pages", []) as Array).size() - 1, -1, -1):
			g.call("remove_book_page", i)
		g.call("place_book_page", 3, 0, 0, 0)

		# 蓝药水 id=8（1×1）
		var pr: Dictionary = g.call("place_book_item", 8, cell.x, cell.y)
		if not bool(pr.get("ok", false)):
			_p("cell (%d,%d) 放不上：%s" % [
				cell.x, cell.y, String(pr.get("reason", ""))])
			continue

		var on1: int = ((g.get_book_info() as Dictionary).get("placements", []) as Array).size()
		var bag1: int = int((g.get_bag_info() as Dictionary).get("count", 0))

		var rt: Dictionary = g.call("rotate_book_page", 0)
		if not bool(rt.get("ok", false)):
			_p("cell (%d,%d) 旋转失败：%s" % [
				cell.x, cell.y, String(rt.get("reason", ""))])
			continue

		var on2: int = ((g.get_book_info() as Dictionary).get("placements", []) as Array).size()
		var bag2: int = int((g.get_bag_info() as Dictionary).get("count", 0))
		_p("cell (%d,%d): 旋转后 页上 %d→%d  背包 %d→%d  %s" % [
			cell.x, cell.y, on1, on2, bag1, bag2,
			"★ 掉出并回落" if (on2 < on1 and bag2 > bag1) else
			("掉出但没回落 **丢件**" if on2 < on1 else "仍留在页上")])

	quit()
