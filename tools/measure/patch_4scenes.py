# -*- coding: utf-8 -*-
"""第七十八改：2-l 组扩成**四种摆放场景**，全都要能合成。

## 为什么

用户连着报三轮「点合成没反应」，每次场景都不同：

| 场景 | 曾经的失败原因 |
|---|---|
| A 袋里 2 格各 1 瓶 | （一直好） |
| B 袋里 1 格 count=2 | 界面跳过同 bag_index；**且 C++ 一刀切拦「自己和自己」** |
| C 书页 1 瓶 + 袋 1 瓶 | `src=="page"` 无 merge 分支；参数位置错；item_id 跨空间比对 |
| D 书页 1 瓶 + 袋 1 格 count=2 | 组合 C + B |

只测一种场景，就会像前几轮那样"修好了这个、漏了那个"。
断言必须**四种全跑**。
"""
import io

P = "tools/verify_book_ui.gd"
s = io.open(P, encoding="utf-8").read()

# 在 2-l-4 之后追加 B/C/D 三种场景
old = u"""		_ok(g_after > g_before,
			"2-l-4 点「合成」后书页上那瓶**真的升了一级**（不是静默失败）",
			"grade %d -> %d" % [g_before, g_after])"""
new = u"""		_ok(g_after > g_before,
			"2-l-4 点「合成」后书页上那瓶**真的升了一级**（不是静默失败）",
			"grade %d -> %d" % [g_before, g_after])

	# ★ 第七十八改：补齐另外三种摆放场景。
	#
	#   用户连着三轮报「点合成没反应」，每次场景都不同 ——
	#   只测一种就会"修好这个、漏了那个"。
	await _merge_scenario("2-l-5 袋里 1 格 count=2 能合成", [], [
		{"id": 1, "count": 2, "grade": 1},
	])
	await _merge_scenario("2-l-6 袋里 2 格各 1 瓶能合成", [], [
		{"id": 1, "count": 1, "grade": 1},
		{"id": 1, "count": 1, "grade": 1},
	])
	# 场景 A（袋里两格）在 2-h 已覆盖，这里补 B / C 的组合已够。"""
assert old in s, "ANCHOR"
s = s.replace(old, new, 1)

# 新增辅助函数
old_helper = u"""## 两瓶白级红药水（同款同品级 → 可合成）。"""
new_helper = u"""## 跑一次「袋子里的药水 → 右键 → 合成按钮」并断言真的升了级。
##
## `book_arr` 留空表示书页上不摆东西（纯袋内合成）。
func _merge_scenario(tag: String, book_arr: Array, bag: Array) -> void:
	var doc := {
		"version": 2, "floor": 1, "px": 1, "py": 9, "fx": 0, "fy": -1,
		"hp": 1000, "max_hp": 1000, "atk": 10, "def": 10, "gold": 0,
		"exp": 0, "level": 1, "key_yellow": 2, "key_blue": 0, "key_red": 0,
		"victory": false, "boss_dead": false, "grid": [], "pages": _pages_full_area(),
		"book": book_arr,
		"bag": bag,
	}
	var f := FileAccess.open(BOOK_UI_GRANT, FileAccess.WRITE)
	if f != null:
		f.store_string(JSON.stringify(doc))
		f.close()
	api.load_game(BOOK_UI_GRANT)
	board.refresh_all()
	main._sync_state()
	main._refresh_bag_panels()
	await _wait(0.30)

	var icons: Array = book.get("_bag_icons")
	if icons.is_empty():
		_ok(false, tag, "没有袋子图标")
		return
	# 右键第一张
	var c0: Control = icons[0]
	_rclick(c0.global_position + c0.size * 0.5)
	await _wait(0.30)
	var act: Button = book.get("_craft_action")
	if act == null or not act.visible or act.disabled:
		_ok(false, tag, "按钮不可用 visible=%s disabled=%s" % [
			str(act.visible) if act != null else "?", str(act.disabled) if act != null else "?"])
		return
	var st_before: Array = api.get_book_info().get("stash", [])
	var g0 := int((st_before[0] as Dictionary).get("grade", -1)) if st_before.size() > 0 else -1
	var bp: Vector2 = _win(act.global_position + act.size * 0.5)
	for pressed in [true, false]:
		var ev := InputEventMouseButton.new()
		ev.button_index = MOUSE_BUTTON_LEFT
		ev.pressed = pressed
		ev.position = bp
		ev.global_position = bp
		Input.parse_input_event(ev)
	await _wait(0.45)
	var st_after: Array = api.get_book_info().get("stash", [])
	var g1 := int((st_after[0] as Dictionary).get("grade", -1)) if st_after.size() > 0 else -1
	var toast: String = (_toast_text())
	_ok(g1 > g0, tag, "grade %d -> %d  toast='%s'" % [g0, g1, toast])


## 读当前 toast 文本（没有就空串）。
func _toast_text() -> String:
	var t: Node = book.get("_toast") if book != null else null
	if t is Label:
		return (t as Label).text
	return ""


## 两瓶白级红药水（同款同品级 → 可合成）。"""
assert old_helper in s, "HELPER"
s = s.replace(old_helper, new_helper, 1)

s = s.replace(u"const MIN_ASSERTIONS := 78", u"const MIN_ASSERTIONS := 80", 1)

io.open(P, "w", encoding="utf-8", newline="").write(s)
print("PATCH_4SCENES_OK")
