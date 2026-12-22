extends SceneTree
## 穷举「点合成没反应」的**所有**场景。
##
## 之前只测了「书页 1 瓶 + 袋 1 瓶」和「袋里 2 个格各 1 瓶」，
## 但用户实际可能是**一格 count=2**（摊开成两张卡、`bag_index` 相同）。
## 那种情况下 `_find_merge_partner(bag_i)` 会跳过所有同 bag_index 的，
## 于是永远找不到伙伴 → 提示"袋里没有可一起合成的同款药水" → 看起来没反应。
##
## 四种场景全跑：
##   A. 袋里 2 个格，各 1 瓶
##   B. 袋里 1 个格，count=2
##   C. 书页 1 瓶 + 袋 1 瓶
##   D. 书页 1 瓶 + 袋 1 格 count=2

const GRANT := "res://_dbg_allmerge_grant.json"

var _main: Node = null
var _book: Control = null
var _vp: Viewport = null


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
	_book = _main.get_node_or_null("BookPanel")
	_vp = root.get_viewport()

	await _case("A 袋里 2 格各 1 瓶", [
		{"id": 1, "count": 1, "grade": 1},
		{"id": 1, "count": 1, "grade": 1},
	], [])
	await _case("B 袋里 1 格 count=2", [
		{"id": 1, "count": 2, "grade": 1},
	], [])
	await _case("C 书页 1 瓶 + 袋 1 瓶", [
		{"id": 1, "count": 1, "grade": 1},
	], [{"id": 7, "x": 0, "y": 0, "grade": 1}])
	await _case("D 书页 1 瓶 + 袋 1 格 count=2", [
		{"id": 1, "count": 2, "grade": 1},
	], [{"id": 7, "x": 0, "y": 0, "grade": 1}])

	print("ALL_RESULT=DONE")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(GRANT))
	quit()


func _case(tag: String, bag: Array, book_arr: Array) -> void:
	print("\n===== %s =====" % tag)
	var doc := {
		"version": 2, "floor": 1, "px": 1, "py": 9, "fx": 0, "fy": -1,
		"hp": 1000, "max_hp": 1000, "atk": 10, "def": 10, "gold": 0,
		"exp": 0, "level": 1, "key_yellow": 2, "key_blue": 0, "key_red": 0,
		"victory": false, "boss_dead": false, "grid": [],
		"pages": _pages(),
		"book": book_arr,
		"bag": bag,
	}
	var f := FileAccess.open(GRANT, FileAccess.WRITE)
	f.store_string(JSON.stringify(doc))
	f.close()
	_main._api.load_game(GRANT)
	_main.get_node("Board").refresh_all()
	_main._sync_state()
	_main._refresh_bag_panels()
	await _wait(0.4)

	var info: Dictionary = _main._api.get_book_info()
	var pls: Array = info.get("placements", [])
	var st: Array = info.get("stash", [])
	print("  摆件 %d / 袋子 %d 格 / 图标 %d 张" % [pls.size(), st.size(),
		(_book.get("_bag_icons") as Array).size()])

	# 有书页摆件就点书页那件，否则点袋子第一张
	var target_is_page := pls.size() > 0
	var hover_vp: Vector2
	if target_is_page:
		var p_view: Control = _book.get("_page")
		var p_rect: Rect2 = _book.get("_page_rect")
		var cpx: float = _book.call("_cell_px")
		hover_vp = p_view.global_position + p_rect.position + Vector2(cpx * 0.5, cpx * 0.5)
	else:
		var cards: Array = _book.get("_bag_icons")
		if cards.is_empty():
			print("  没有卡片，跳过")
			return
		hover_vp = (cards[0] as Control).global_position + (cards[0] as Control).size * 0.5

	_rclick(hover_vp)
	await _wait(0.35)
	var box: Control = _book.get("_craft_box")
	var act: Button = _book.get("_craft_action")
	print("  浮层 visible=%s kind='%s' 按钮 visible=%s disabled=%s" % [
		str(box.visible) if box != null else "?", String(_book.get("_craft_kind")),
		str(act.visible) if act != null else "?", str(act.disabled) if act != null else "?"])

	if act == null or not act.visible or act.disabled:
		print("  >>> 按钮不可用，这就是「没反应」")
		return

	var g_before := _grade_of(pls, st, target_is_page)
	var bp: Vector2 = act.global_position + act.size * 0.5
	var w := _vp.get_final_transform() * bp
	for pressed in [true, false]:
		var ev := InputEventMouseButton.new()
		ev.button_index = MOUSE_BUTTON_LEFT
		ev.pressed = pressed
		ev.position = w
		ev.global_position = w
		Input.parse_input_event(ev)
	await _wait(0.45)

	var info2: Dictionary = _main._api.get_book_info()
	var g_after := _grade_of(info2.get("placements", []), info2.get("stash", []), target_is_page)
	var toast: String = (_book.get("_toast") as Label).text if _book.get("_toast") != null else ""
	print("  grade %d -> %d   toast='%s'  => %s" % [g_before, g_after, toast,
		"成功" if g_after > g_before else "**没反应**"])


func _grade_of(pls: Array, st: Array, on_page: bool) -> int:
	var arr: Array = pls if on_page else st
	if arr.is_empty():
		return -1
	return int((arr[0] as Dictionary).get("grade", -1))


func _pages() -> Array:
	var out: Array = []
	for y in range(3):
		out.append({"shape": 4, "rot": 0, "x": 0, "y": y})
		out.append({"shape": 1, "rot": 0, "x": 4, "y": y})
	return out


func _rclick(pos: Vector2) -> void:
	var w := _vp.get_final_transform() * pos
	for pressed in [true, false]:
		var e := InputEventMouseButton.new()
		e.button_index = MOUSE_BUTTON_RIGHT
		e.pressed = pressed
		e.position = w
		e.global_position = w
		Input.parse_input_event(e)
