# -*- coding: utf-8 -*-
"""第六十九改：加一条「摊开的多张卡不许重叠」断言。

## 为什么

用户报「拖红色药瓶放下后只剩一瓶」「拖攻击宝石结果变蓝」——
两个现象**同一个根因**：`_bag_pos` 用 `bag_index` 当键，
而一格 `count=N` 会摊成 N 张卡、各占一个位置。

实测（攻击宝石×2 + 红药水×2 + 防御宝石×1，拖其中一张宝石）：

```
卡片[0] bag_index=0 -> 攻击宝珠  pos=(333.4144, 161.9925)
卡片[1] bag_index=0 -> 攻击宝珠  pos=(333.4144, 161.9925)   ← 完全重叠
```

- "少了一瓶" = 两张叠在一起，只看得见上面那张；
- "宝石变蓝" = 叠在下面的是蓝色防御宝石，拖动时露了出来。

## 断言

**摊开的多张卡，任意两张的中心距离必须 > 图标边长的一半。**
这条与具体实现无关 —— 不管用什么键，重叠就是错的。
"""
import io

P = "tools/verify_book_ui.gd"
s = io.open(P, encoding="utf-8").read()

old = u"""	# 收尾：把袋子清空（后续用例不依赖它）"""
new = u"""	# ★ 第六十九改：**同格摊开的多张卡不许重叠**。
	#
	#   用户两条报告（「拖完只剩一瓶」「宝石变蓝」）是同一个根因：
	#   `_bag_pos` 用 `bag_index` 当键，一格 count=N 摊成 N 张卡却共用一个位置
	#   ⇒ 两张叠在一起。断言不看实现，只看"任意两张卡不能几乎重合"。
	await _grant([], 1)
	var dup := {
		"version": 1, "floor": 1, "px": 1, "py": 9, "fx": 0, "fy": -1,
		"hp": 1000, "max_hp": 1000, "atk": 10, "def": 10, "gold": 0,
		"exp": 0, "level": 1, "key_yellow": 2, "key_blue": 0, "key_red": 0,
		"victory": false, "boss_dead": false, "grid": [], "pages": [],
		"bag": [
			{"id": 4, "count": 2, "grade": 1},   # 攻击宝石 ×2 → 摊 2 张
			{"id": 1, "count": 2, "grade": 1},   # 红药水 ×2   → 摊 2 张
			{"id": 5, "count": 1, "grade": 1},   # 防御宝石
		],
	}
	var df := FileAccess.open(BOOK_UI_GRANT, FileAccess.WRITE)
	if df != null:
		df.store_string(JSON.stringify(dup))
		df.close()
	api.load_game(BOOK_UI_GRANT)
	board.refresh_all()
	main._sync_state()
	main._refresh_bag_panels()
	await _wait(0.30)

	var dup_icons: Array = book.get("_bag_icons")
	var dup_sz: float = book.get("_bag_isz")
	var min_d := dup_sz * 0.5
	var worst := 1.0e20
	var worst_pair := ""
	for a in range(dup_icons.size()):
		for b in range(a + 1, dup_icons.size()):
			var pa: Vector2 = (dup_icons[a] as Control).position
			var pb: Vector2 = (dup_icons[b] as Control).position
			var d := pa.distance_to(pb)
			if d < worst:
				worst = d
				worst_pair = "#%d vs #%d" % [a, b]
	_ok(dup_icons.size() >= 4, "2-k-6 摊开成多张卡（≥4 张）", "%d 张" % dup_icons.size())
	_ok(worst >= min_d,
		"2-k-7 任意两张卡**不重叠**（中心距 ≥ 半边长）—— 「少一瓶/宝石变色」的根因",
		"最近一对 %s 距离 %.1f，要求 ≥ %.1f（图标 %.1f）"
			% [worst_pair, worst, min_d, dup_sz])

	# 收尾：把袋子清空（后续用例不依赖它）"""
assert old in s, "ANCHOR"
s = s.replace(old, new, 1)

s = s.replace(u"const MIN_ASSERTIONS := 72", u"const MIN_ASSERTIONS := 74", 1)

io.open(P, "w", encoding="utf-8", newline="").write(s)
print("PATCH_NODUP_OK")
