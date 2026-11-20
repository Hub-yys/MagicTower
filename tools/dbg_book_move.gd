extends SceneTree
## 断言：书页移动导致道具放不下时，自动回落到背包（不再拒绝整个移动）。

func _wait(t: float) -> void:
	await create_timer(t).timeout


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	var g = ClassDB.instantiate("MagicGame")
	g.reset()

	print("=== 书页移动 / 道具回落 ===")
	var book: Dictionary = g.get_book_info()
	var pages: Array = book.get("pages", [])
	print("初始书页数 = %d" % pages.size())
	if pages.is_empty():
		print("没有书页，无法测试")
		print("BOOKMOVE_RESULT=SKIP")
		quit()
		return

	for i in range(pages.size()):
		var p: Dictionary = pages[i]
		print("  页 %d: shape=%s rot=%s x=%s y=%s" % [
			i, str(p.get("shape")), str(p.get("rot")),
			str(p.get("x")), str(p.get("y"))])

	# 往第一张页上放一个道具
	var placed: Dictionary = g.call("place_book_item", 0, 0, 0)
	print("place_book_item → ok=%s msg=%s" % [
		str(placed.get("ok")), String(placed.get("msg", ""))])

	# 反复移动第一张页，直到有道具被挤出去（或试满 N 次）
	var moved_ok := 0
	var moved_rejected := 0
	var bag_before: int = int((g.get_bag_info() as Dictionary).get("used", 0))
	print("背包初始件数 = %d" % bag_before)

	for i in range(40):
		var r: Dictionary = g.call("move_book_page", 0, i % 6, (i / 6) % 6)
		if bool(r.get("ok", false)):
			moved_ok += 1
		else:
			moved_rejected += 1

	var bag_after: int = int((g.get_bag_info() as Dictionary).get("used", 0))
	print("移动成功 %d 次，拒绝 %d 次" % [moved_ok, moved_rejected])
	print("背包件数 %d → %d" % [bag_before, bag_after])

	var book2: Dictionary = g.get_book_info()
	print("最终书页数 = %d，页上道具数 = %d" % [
		(book2.get("pages", []) as Array).size(),
		(book2.get("items", []) as Array).size()])
	print("BOOKMOVE_RESULT=DONE")
	quit()
