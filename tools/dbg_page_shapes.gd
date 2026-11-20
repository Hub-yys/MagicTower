extends SceneTree
## 列出所有书页 shape 的实际尺寸 + 每格是否可放。

func _p(m: String) -> void:
	print(m)


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	for sh in range(1, 8):
		var g = ClassDB.instantiate("MagicGame")
		g.reset()
		# 清空所有页
		var bk: Dictionary = g.get_book_info()
		var n: int = (bk.get("pages", []) as Array).size()
		for i in range(n - 1, -1, -1):
			g.call("remove_book_page", i)

		var r: Dictionary = g.call("place_book_page", sh, 0, 0, 0)
		if not bool(r.get("ok", false)):
			_p("shape %d → 铺不上：%s" % [sh, String(r.get("reason", ""))])
			continue
		var pages: Array = (g.get_book_info() as Dictionary).get("pages", [])
		var d: Dictionary = pages[0]
		var mask := int(d.get("mask", 0))
		_p("shape %d → w=%s h=%s mask=0x%04x" % [
			sh, str(d.get("w")), str(d.get("h")), mask])

		# 探测哪些格真的能放
		var cells: Array = []
		for y in range(3):
			for x in range(4):
				var pr: Dictionary = g.call("place_book_item", 1, x, y)
				if bool(pr.get("ok", false)):
					cells.append("(%d,%d)" % [x, y])
					g.call("remove_book_item", 0)
		if not cells.is_empty():
			_p("        可放格: %s" % str(cells))
	quit()
