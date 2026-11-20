extends SceneTree
## 验证「书页有东西，一样可以移动」的三种操作：
##   A. 移动页 —— 页和道具一起平移
##   B. 旋转页 —— 落在新形状外的道具退回背包
##   C. 收走页 —— 页上的道具退回背包

const GRANT := "res://_dbg_pagecarry_grant.json"

var _main: Node = null


func _wait(t: float) -> void:
	await create_timer(t).timeout


func _initialize() -> void:
	_run.call_deferred()


func _run() -> void:
	_main = load("res://scenes/main.tscn").instantiate()
	root.add_child(_main)
	await _wait(1.5)
	(_main.get("_api") as Object).call("set_monster_ai_enabled", false)
	var menu: Node = _main.get_node_or_null("Overlays/MenuPanel")
	if menu != null:
		menu.call("close")
	_main.call("_set_title_screen", false)
	await _wait(0.3)
	var api: Object = _main.get("_api")

	# ---------- A. 移动 ----------
	print("\n===== A 移动（页上有一瓶药水） =====")
	_load(api, [
		{"shape": 4, "rot": 0, "x": 0, "y": 0},   # 长页 4×1
	], [{"id": 7, "x": 0, "y": 0, "grade": 1}], [])
	var m: Dictionary = api.move_book_page(0, 0, 2)
	print("A 移动 ok=%s type=%s reason=%s" % [str(m.get("ok")), String(m.get("type", "")),
		String(m.get("reason", ""))])
	var after_a: Dictionary = api.get_book_info()
	var pa: Array = after_a.get("placements", [])
	print("A 移动后 placements=%d" % pa.size())
	if pa.size() > 0:
		print("A   道具位置 x=%d y=%d（原来 x=0）" % [
			int((pa[0] as Dictionary).get("x", -1)), int((pa[0] as Dictionary).get("y", -1))])

	# ---------- B. 旋转 ----------
	print("\n===== B 旋转（长页 4×1 上摆两件，转到 1×4 会有落空） =====")
	_load(api, [
		{"shape": 4, "rot": 0, "x": 0, "y": 0},
	], [{"id": 7, "x": 0, "y": 0, "grade": 1}, {"id": 7, "x": 3, "y": 0, "grade": 1}], [])
	var before_b: Dictionary = api.get_book_info()
	print("B 转前 placements=%d stash=%d" % [
		(before_b.get("placements", []) as Array).size(),
		(before_b.get("stash", []) as Array).size()])
	var r: Dictionary = api.rotate_book_page(0)
	print("B 旋转 ok=%s type=%s reason=%s" % [str(r.get("ok")), String(r.get("type", "")),
		String(r.get("reason", ""))])
	var after_b: Dictionary = api.get_book_info()
	print("B 转后 placements=%d stash=%d" % [
		(after_b.get("placements", []) as Array).size(),
		(after_b.get("stash", []) as Array).size()])

	# ---------- C. 收走 ----------
	print("\n===== C 收走（页上有一瓶药水） =====")
	_load(api, [
		{"shape": 4, "rot": 0, "x": 0, "y": 0},
	], [{"id": 7, "x": 0, "y": 0, "grade": 1}], [])
	var before_c: Dictionary = api.get_book_info()
	print("C 收前 pages=%d placements=%d stash=%d" % [
		(before_c.get("pages", []) as Array).size(),
		(before_c.get("placements", []) as Array).size(),
		(before_c.get("stash", []) as Array).size()])
	var rm: Dictionary = api.remove_book_page(0)
	print("C 收走 ok=%s type=%s reason=%s" % [str(rm.get("ok")), String(rm.get("type", "")),
		String(rm.get("reason", ""))])
	var after_c: Dictionary = api.get_book_info()
	print("C 收后 pages=%d placements=%d stash=%d" % [
		(after_c.get("pages", []) as Array).size(),
		(after_c.get("placements", []) as Array).size(),
		(after_c.get("stash", []) as Array).size()])
	print("PAGECARRY_RESULT=DONE")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(GRANT))
	quit()


func _load(api: Object, pages: Array, book: Array, bag: Array) -> void:
	var doc := {
		"version": 1, "floor": 1, "px": 1, "py": 9, "fx": 0, "fy": -1,
		"hp": 1000, "max_hp": 1000, "atk": 10, "def": 10, "gold": 0,
		"exp": 0, "level": 1, "key_yellow": 2, "key_blue": 0, "key_red": 0,
		"victory": false, "boss_dead": false, "grid": [],
		"pages": pages, "book": book, "bag": bag,
	}
	var f := FileAccess.open(GRANT, FileAccess.WRITE)
	f.store_string(JSON.stringify(doc))
	f.close()
	api.load_game(GRANT)
	_main.get_node("Board").refresh_all()
	_main._sync_state()
	_main._refresh_bag_panels()
