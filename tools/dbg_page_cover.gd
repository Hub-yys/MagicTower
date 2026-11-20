extends SceneTree
## 直接验证 page_covers_cell 对刚铺的页返回什么。

func _p(m: String) -> void:
	print(m)


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var g = ClassDB.instantiate("MagicGame")
	g.reset()

	var bk: Dictionary = g.get_book_info()
	_p("初始 pages=%d" % (bk.get("pages", []) as Array).size())
	for i in range((bk.get("pages", []) as Array).size() - 1, -1, -1):
		g.call("remove_book_page", i)

	bk = g.get_book_info()
	_p("清空后 pages=%d" % (bk.get("pages", []) as Array).size())

	var r: Dictionary = g.call("place_book_page", 2, 0, 0, 0)
	_p("place_book_page(2,0,0,0) → ok=%s type=%s index=%s" % [
		str(r.get("ok")), String(r.get("type", "")), str(r.get("index"))])

	bk = g.get_book_info()
	var pages: Array = bk.get("pages", [])
	_p("铺后 pages=%d" % pages.size())
	for p in pages:
		var d: Dictionary = p
		_p("  shape=%s rot=%s x=%s y=%s w=%s h=%s" % [
			str(d.get("shape")), str(d.get("rot")), str(d.get("x")),
			str(d.get("y")), str(d.get("w")), str(d.get("h"))])

	# page_grid 直接看每格属于哪张页
	var grid: Array = bk.get("page_grid", [])
	_p("page_grid 前 2 行：")
	for yy in range(min(2, grid.size())):
		_p("  y=%d: %s" % [yy, str(grid[yy])])

	_p("page_cells=%s cells=%s" % [
		str(bk.get("page_cells")), str(bk.get("cells"))])
	quit()
