# -*- coding: utf-8 -*-
"""第八十五改：给「页上有东西也能移动」补**三种操作**的断言。

## 用户

截图圈出「这张书页上还摆着东西，先挪走」，红字：
**「书页有东西，一样可以移动」**

第八十一/八十二/八十三改分别解决了：
- 移动 → 页和道具一起平移
- 收走 → 道具退回背包
- 旋转 → 落在新形状外的退回背包

`verify_book_pages.gd` 只有「收走」那一条（第六十四改补的）。
移动和旋转**没有断言** —— 而它们各有独立的失败模式：

| 操作 | 失败会怎样 |
|---|---|
| 移动 | 页动了、道具留在原地 → 悬空（非法状态） |
| 旋转 | 页转了、道具落在页外 → 悬空 |

两条都必须钉住。
"""
import io

P = "tools/verify_book_pages.gd"
s = io.open(P, encoding="utf-8").read()

anchor = u"""	# ================= 第三段：存档往返 ================="""
add = u"""	# ★ 第八十五改：**移动**书页时，页上的道具要跟着一起平移。
	#
	#   原来移动直接被拒（"先挪走"）；现在改成带着道具走。
	#   失败模式：页动了、道具留在原地 → 道具悬空（非法状态）。
	_write_doc(GRANT, {
		"pages": [{"shape": 4, "rot": 0, "x": 0, "y": 0}],   # 长页 4×1
		"book": [{"id": 7, "x": 0, "y": 0, "grade": 1}],      # 红药水在页上
	})
	_api.load_game(GRANT)
	var mv_before: Array = _api.get_book_info().get("placements", [])
	var mv_y0 := int((mv_before[0] as Dictionary).get("y", -99)) if mv_before.size() > 0 else -99
	var rmv: Dictionary = _api.move_book_page(0, 0, 2)
	_ok(bool(rmv.get("ok", false)), "页上有道具**也能移动页** [%s]"
		% String(rmv.get("reason", "")))
	var mv_after: Array = _api.get_book_info().get("placements", [])
	var mv_y1 := int((mv_after[0] as Dictionary).get("y", -99)) if mv_after.size() > 0 else -99
	_ok(mv_after.size() == 1 and mv_y1 == mv_y0 + 2,
		"道具**跟着页一起平移**（y %d -> %d，不是留在原地）" % [mv_y0, mv_y1])

	# ★ 第八十五改：**旋转**书页时，落在新形状外的道具退回背包。
	_write_doc(GRANT, {
		"pages": [{"shape": 4, "rot": 0, "x": 0, "y": 0}],
		# 两件：一件在页首（转 90° 后仍覆盖），一件在页尾第 4 格（转后落空）
		"book": [{"id": 7, "x": 0, "y": 0, "grade": 1},
			{"id": 7, "x": 3, "y": 0, "grade": 1}],
	})
	_api.load_game(GRANT)
	var rot_before: Dictionary = _api.get_book_info()
	var rb_n: int = (rot_before.get("placements", []) as Array).size()
	var rb_s: int = (rot_before.get("stash", []) as Array).size()
	var rrot: Dictionary = _api.rotate_book_page(0)
	_ok(bool(rrot.get("ok", false)), "页上有道具**也能旋转页** [%s]"
		% String(rrot.get("reason", "")))
	var rot_after: Dictionary = _api.get_book_info()
	var ra_n: int = (rot_after.get("placements", []) as Array).size()
	var ra_s: int = (rot_after.get("stash", []) as Array).size()
	# 转 90° 后 4×1 变 1×4，页尾那件落空 → 退回背包
	_ok(ra_n < rb_n and ra_s > rb_s,
		"落在新形状外的道具**退回背包**（页上 %d -> %d，袋子 %d -> %d）"
			% [rb_n, ra_n, rb_s, ra_s])
	# 关键：总数守恒，不能丢件
	_ok(ra_n + ra_s == rb_n + rb_s, "旋转不丢件（页上+袋子总数守恒）")

	# ================= 第三段：存档往返 ================="""
assert anchor in s, "ANCHOR"
s = s.replace(anchor, add, 1)

io.open(P, "w", encoding="utf-8", newline="").write(s)
print("PATCH_MOVEROT_PROBE_OK")
