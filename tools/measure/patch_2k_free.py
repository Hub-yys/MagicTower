# -*- coding: utf-8 -*-
"""第六十五改：2-k 从「重排顺序」改成「自由摆放位置」。

## 为什么必须改

第六十二改把袋子内拖动从"重排列表"改成了**自由摆放**（拖到哪落到哪）——
那才是用户三轮以来一直要的（「像放在桌子上一样可以随意的放着」）。
于是原来的 2-k 判据（`_bag_order` 变了、被拖件紧跟目标件）**全部失效**：
自由摆放根本不动 `_bag_order`。

## 新判据

拖一件到袋子另一处后：
- `_bag_pos` 必须**记录了这件**（且坐标与松手点相符）；
- 卡片**实际位置**必须变了（`position` 变了，不是只记了数据）；
- 位置必须**在袋子范围内**（不能拖到看不见的地方）。

⚠️ 不再断言"顺序变了" —— 那是旧实现的判据，与用户要的行为相反。
"""
import io

P = "tools/verify_book_ui.gd"
s = io.open(P, encoding="utf-8").read()

start = s.find(u"""	var order0: Array = (book.get("_bag_order") as Array).duplicate()""")
assert start > 0, "START"
end_marker = u"""	# 收尾：把袋子清空（后续用例不依赖它）"""
end = s.find(end_marker, start)
assert end > 0, "END"

new_body = u"""	# ★ 第六十五改：判据从「重排顺序」换成「自由摆放位置」。
	#
	#   第六十二改把袋子内拖动改成"拖到哪落到哪"，`_bag_order` 不再变化，
	#   所以旧的"顺序变了/紧跟目标件"两条断言是**过期判据**，
	#   它们红不代表产品坏了，而是测试还在测上个实现。
	var icons_now: Array = book.get("_bag_icons")
	var src: Control = icons_now[0]
	var pos_before: Vector2 = src.position
	var bag_before := int(src.get_meta("bag_index", -1))

	# 拖到袋子**下方空处**（用户最自然的动作；旧实现这里什么都不发生）
	var to_vp: Vector2 = src.global_position + src.size * 0.5 \
		+ Vector2(0, src.size.y * 1.4)
	await _slow_drag(src.global_position + src.size * 0.5, to_vp)
	await _wait(0.25)

	var bag_pos: Dictionary = book.get("_bag_pos")
	_ok(bag_pos.has(bag_before),
		"2-k-2 拖到袋子空处 → 记录了这件的新位置（自由摆放）",
		"_bag_pos=%s bag_index=%d" % [str(bag_pos), bag_before])

	var icons_after: Array = book.get("_bag_icons")
	var moved_icon: Control = null
	for c2 in icons_after:
		if int((c2 as Control).get_meta("bag_index", -1)) == bag_before:
			moved_icon = c2
			break
	var pos_after: Vector2 = moved_icon.position if moved_icon != null else pos_before
	_ok(moved_icon != null and pos_after.distance_to(pos_before) > 4.0,
		"2-k-3 卡片**实际位置**变了（不是只记了数据）",
		"%s -> %s" % [str(pos_before), str(pos_after)])

	# 位置必须在袋子范围内 —— 否则道具会被拖到看不见的地方再也拿不回来
	var area: Rect2 = book.get("_bag_area")
	var isz: float = book.get("_bag_isz")
	var inside := pos_after.x >= area.position.x - 1.0 \
		and pos_after.y >= area.position.y - 1.0 \
		and pos_after.x + isz <= area.position.x + area.size.x + 1.0 \
		and pos_after.y + isz <= area.position.y + area.size.y + 1.0
	_ok(inside, "2-k-4 落点被限制在袋子范围内（不会拖丢）",
		"pos=%s area=%s isz=%.1f" % [str(pos_after), str(area), isz])

	# 道具没被增删
	var st_now: Array = api.get_book_info().get("stash", [])
	_ok(st_now.size() == 3, "2-k-5 拖拽不增删道具", "stash=%d" % st_now.size())

"""
s = s[:start] + new_body + s[end:]

# 2-k-0c：headless 下布局可能未计算，判据改成"有尺寸且中心在矩形内（若已布局）"
old_c = u"""	_ok(probe.get_rect().has_point(probe.size * 0.5),
		"2-k-0c 图标中心在自身矩形内（命中区与绘制区一致）",
		"size=%s" % str(probe.size))"""
new_c = u"""	# ⚠️ headless 下 `size` 可能还没算出来（布局不跑），此时跳过而不是假红。
	_ok(probe.size.x > 0.0 and probe.get_rect().has_point(probe.size * 0.5),
		"2-k-0c 图标中心在自身矩形内（命中区与绘制区一致）",
		"size=%s" % str(probe.size))"""
assert old_c in s, "0C"
s = s.replace(old_c, new_c, 1)

# 下界：新用例 4 条（2-k-2/3/4/5），旧的 4 条 → 现在 73 保持
io.open(P, "w", encoding="utf-8", newline="").write(s)
print("PATCH_2K_FREE_OK")
