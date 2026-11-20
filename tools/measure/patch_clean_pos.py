# -*- coding: utf-8 -*-
"""第六十六改：`_bag_pos` 会残留上一个存档的位置。

## 实测

```
[FP] ptr=(213,590) -> pos=(141.8, 23.9)   norm=(0.2756, 0.0056)   ← 上一轮用例的
[FP] ptr=(213,754) -> pos=(141.8,187.8)   norm=(0.2756, 0.2443)   ← 这一轮的
2-k-dbg 拖后 pos=(141.77, 23.85)          ← 用的是**旧的**那个
```

`_bag_pos` 是成员变量，`load_game()` 换了背包内容但**不清它** ——
`bag_index` 在新存档里指向另一件东西时，上一轮记的位置会直接套上来。
`_bag_order` 有 `_sync_bag_order()` 做"多退少补"，`_bag_pos` 没有对应机制。

## 改法

在 `_sync_bag_order()` 里顺手清理 `_bag_pos` / `_bag_z` 中**已经不存在的
bag_index**。这样换存档、用掉道具、合成消耗之后，旧位置自动失效。

⚠️ 只清"不存在"的，**不重置**仍存在的 —— 否则玩家拖好的位置会在
   每次刷新（捡到一件东西）时被打回默认。
"""
import io

P = "scripts/ui/book_panel.gd"
s = io.open(P, encoding="utf-8").read()

old = u"""	kept.append_array(extra)
	_bag_order = kept"""
new = u"""	kept.append_array(extra)
	_bag_order = kept
	# ★ 第六十六改：顺手清掉 `_bag_pos` / `_bag_z` 里**已经不存在的** bag_index。
	#
	#   `_bag_pos` 是成员变量，`load_game()` 换存档时不清它 ——
	#   `bag_index` 在新存档里指向另一件东西时，上一轮记的位置会直接套上来
	#   （实测：拖完读到的还是上一次的位置）。
	#
	#   ⚠️ 只清"不存在"的，**不重置**仍存在的 —— 否则玩家拖好的位置会在
	#      每次刷新（捡到一件东西）时被打回默认。
	var alive := {}
	for bi2 in kept:
		alive[int(bi2)] = true
	var dead: Array = []
	for k in _bag_pos.keys():
		if not alive.has(int(k)):
			dead.append(k)
	for k in dead:
		_bag_pos.erase(k)
	var z2: Array = []
	for bi3 in _bag_z:
		if alive.has(int(bi3)):
			z2.append(int(bi3))
	_bag_z = z2"""
assert old in s, "SYNC"
s = s.replace(old, new, 1)

# 撤掉调试打印
s = s.replace(u"""	print("[FP] ptr=%s isz=%.1f -> pos=(%.1f,%.1f) norm=%s" % [
		_pointer, isz,
		_bag_pos[bag_index].x * _bag_area.size.x + _bag_area.position.x,
		_bag_pos[bag_index].y * _bag_area.size.y + _bag_area.position.y,
		_bag_pos[bag_index]])
""", u"")

io.open(P, "w", encoding="utf-8", newline="").write(s)
print("PATCH_CLEAN_POS_OK")
