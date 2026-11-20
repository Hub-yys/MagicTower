# -*- coding: utf-8 -*-
"""第五十二改：把「合成」做成右键浮层里的一个**按钮**。

## 为什么要有这一步

第五十一改把「拖到一起 = 合成」删掉了（那是"拖不动"的真凶），
但第六十二轮的功能不能丢。入口改成：

    右键点药水 → 浮层显示 [红药水×2] = [绿红药水] → 点「合成」

浮层本来就是"这件东西能怎么升/怎么合"的地方（第六十三轮），
把动作也放在这里，比"拖到一起"更明确，也不会误触。

## 什么时候显示按钮

由后端 `recipe` 决定，界面不自己判：

- `recipe.symbol == "="` ⇒ 材料够了，按钮可用；
- `recipe.symbol == "…"` ⇒ 不够，按钮灰掉并显示还差几件（正文本来说了）；
- 没有 `recipe`（宝石等）⇒ 不显示按钮。

⚠️ 点按钮时仍然走 `_do_merge()` —— `merge_book_item()` 会**再判一次**，
   界面这层只是"看起来能不能点"。规则不在界面复制。
"""
import io

P = "scripts/ui/book_panel.gd"
s = io.open(P, encoding="utf-8").read()

# ---------------------------------------------------------------- 1) 成员
old = u"""var _craft_icons: Control = null
var _craft_recipe: Dictionary = {}"""
new = u"""var _craft_icons: Control = null
var _craft_recipe: Dictionary = {}
## 右键浮层里的「合成」按钮（第五十二改）。
##
## 拖拽已经不负责合成了（第五十一改），这里是唯一的入口。
## 显示/可用与否全部读后端 `recipe`，界面不自己判"能不能合"。
var _craft_action: Button = null
## 当前浮层对应的 `kind`（merge / upgrade / material / none）。
## 由 `_show_craft()` 从后端写进来，按钮回调按它分流。
var _craft_kind := ""
"""
assert old in s, "MEMBER"
s = s.replace(old, new, 1)

# ---------------------------------------------------------------- 2) 清空时置 null
old_c = u"""	_craft_icons = null
	_craft_recipe = {}"""
if old_c in s:
    s = s.replace(old_c, u"""	_craft_icons = null
	_craft_recipe = {}
	_craft_action = null""", 1)
else:
    # 找不到就追加到 _craft_title = null 附近
    s = s.replace(u"""	_craft_title = null""", u"""	_craft_action = null
	_craft_title = null""", 1)

# ---------------------------------------------------------------- 3) 构建按钮
old_b = u"""	_craft_icons = icons_c
	_craft_box.add_child(icons_c)"""
new_b = u"""	_craft_icons = icons_c
	_craft_box.add_child(icons_c)

	# ★ 第五十二改：「合成」按钮。位置在图标行右侧，不挤占正文。
	var act := Button.new()
	act.text = "合成"
	act.visible = false
	act.position = Vector2(craft_in_w - 64.0 * _s, 30.0 * _s)
	act.size = Vector2(64.0 * _s, 26.0 * _s)
	act.add_theme_font_size_override("font_size", UiKit.fs(12, _s))
	act.pressed.connect(_on_craft_action)
	_craft_action = act
	_craft_box.add_child(act)"""
assert old_b in s, "BUILD"
s = s.replace(old_b, new_b, 1)

# ---------------------------------------------------------------- 4) 显示时决定按钮状态
old_show = u"""	# ★ 图标配方：原样交给 RecipeView，界面不做任何判断。
	_craft_recipe = info.get("recipe", {}) if info.get("recipe") is Dictionary else {}"""
new_show = u"""	# ★ 图标配方：原样交给 RecipeView，界面不做任何判断。
	_craft_recipe = info.get("recipe", {}) if info.get("recipe") is Dictionary else {}
	_craft_kind = String(info.get("kind", ""))
	# ★ 第五十二改：按钮只读后端给的 kind / symbol，不自己推断。
	if _craft_action != null:
		var rk := String(info.get("kind", ""))
		var rsym := String(_craft_recipe.get("symbol", "")) if not _craft_recipe.is_empty() else ""
		if rk == "merge":
			_craft_action.visible = true
			_craft_action.disabled = (rsym != "=")
			_craft_action.text = "合成" if rsym == "=" else "材料不足"
		elif rk == "upgrade":
			_craft_action.visible = true
			_craft_action.disabled = (rsym != "=")
			_craft_action.text = "升阶" if rsym == "=" else "材料不足"
		else:
			_craft_action.visible = false
		# 按钮靠右，宽度随文字变长要重算，否则「材料不足」会被截断
		var fnt: Font = _craft_action.get_theme_default_font()
		if fnt != null:
			var tw: float = fnt.get_string_size(_craft_action.text, HORIZONTAL_ALIGNMENT_LEFT,
				-1, UiKit.fs(12, _s)).x
			_craft_action.size.x = maxf(64.0 * _s, tw + 20.0 * _s)
			_craft_action.position.x = craft_in_w_of_box() - _craft_action.size.x - 8.0 * _s"""
assert old_show in s, "SHOW"
s = s.replace(old_show, new_show, 1)

# ---------------------------------------------------------------- 5) 点击回调 + 宽度辅助
old_on = u"""func _on_craft_input(event: InputEvent) -> void:"""
new_on = u"""## 浮层按钮：合成 / 升阶。
##
## 两个动作都**只调后端**，规则与文案都在 C++ 那边。
## 点完把浮层关掉 —— 动作已生效，浮层里的数字都过期了。
func _on_craft_action() -> void:
	var src := _craft_src
	var idx := _craft_index
	var info := _craft_recipe
	if info.is_empty():
		return
	if src == "bag":
		if idx < 0 or idx >= _stash.size():
			return
		var it: Dictionary = _stash[idx]
		var bag_i := int(it.get("bag_index", -1))
		if String(_craft_kind) == "merge":
			# 合成需要"另一瓶同款同品级"的 bag_index —— 由后端在 recipe 里给了
			# 目标 id，但索引得我们自己找：找袋里**不是自己**的第一件同款。
			var other := _find_merge_partner(bag_i)
			if other < 0:
				toast("袋里没有可一起合成的同款药水", MtPalette.DIM)
				return
			_hide_craft()
			_do_merge(bag_i, -1, other)
			return
		if String(_craft_kind) == "upgrade":
			var mat := _find_material_bag(int(info.get("need_item_id", -1)))
			if mat < 0:
				toast("袋里没有对应材料", MtPalette.DIM)
				return
			_hide_craft()
			_do_upgrade(mat, -1, bag_i)
			return
	elif src == "page":
		if idx < 0 or idx >= _placements.size():
			return
		var book_i := int((_placements[idx] as Dictionary).get("index", -1))
		if String(_craft_kind) == "upgrade":
			var mat2 := _find_material_bag(int(info.get("need_item_id", -1)))
			if mat2 < 0:
				toast("袋里没有对应材料", MtPalette.DIM)
				return
			_hide_craft()
			_do_upgrade(mat2, book_i, -1)
			return


## 袋里能与 `bag_index` 合成的另一瓶（同款、同品级、不是自己）。
func _find_merge_partner(bag_index: int) -> int:
	var src := {}
	for si in range(_stash.size()):
		var it: Dictionary = _stash[si]
		if int(it.get("bag_index", -1)) == bag_index:
			src = it
			break
	if src.is_empty():
		return -1
	for si in range(_stash.size()):
		var it: Dictionary = _stash[si]
		if int(it.get("bag_index", -1)) == bag_index:
			continue
		if int(it.get("item_id", -1)) != int(src.get("item_id", -2)):
			continue
		if int(it.get("grade", 0)) != int(src.get("grade", -1)):
			continue
		return int(it.get("bag_index", -1))
	return -1


## 袋里第一件 `item_id` 匹配的材料。
func _find_material_bag(item_id: int) -> int:
	if item_id < 0:
		return -1
	for si in range(_stash.size()):
		if int((_stash[si] as Dictionary).get("item_id", -1)) == item_id:
			return int((_stash[si] as Dictionary).get("bag_index", -1))
	return -1


## `_craft_box` 的内宽（按钮要靠右定位）。
func craft_in_w_of_box() -> float:
	if _craft_box == null:
		return 0.0
	return _craft_box.size.x - 16.0 * _s


func _on_craft_input(event: InputEvent) -> void:"""
assert old_on in s, "ONCRAFT"
s = s.replace(old_on, new_on, 1)

io.open(P, "w", encoding="utf-8", newline="").write(s)
print("PATCH_CRAFT_BUTTON_OK")
