# -*- coding: utf-8 -*-
"""第六十七改：`_bag_pos` 必须按**存档内容**失效，不能只按 bag_index 存活。

## 实测

2-h 用例拖过药水（记下 `_bag_pos[0]`、`[1]`），2-k 换了一份**不同**的存档，
但 bag_index 同样是 0/1 —— `_sync_bag_order()` 只清"不存在"的，
于是旧位置原封不动套到新道具上：

```
2-k-dbg 拖前 bag_index=0 pos=(141.77, 23.85)    ← 这是 2-h 留下的位置
拖完之后 pos 还是它（因为 _bag_pos[0] 早就有值，而且就是同一个点）
```

## 改法

给 `_bag_pos` 配一个**内容指纹**：`_bag_sig` = 所有 `(bag_index, item_id, grade)`
拼成的串。指纹变了就说明"这一袋东西换了"，清空所有位置记录。

⚠️ 只清"不存在"的做法在有多个用例/多次读档时会串味；
   指纹才是"这一袋是不是同一袋"的正确判据。
"""
import io

P = "scripts/ui/book_panel.gd"
s = io.open(P, encoding="utf-8").read()

# 1) 成员
old = u"""var _bag_z: Array = []"""
new = u"""var _bag_z: Array = []
## 袋子内容的**指纹**：变了就说明"这一袋东西换了"，自由位置全部作废。
##
## ★ 第六十七改：原来只按 bag_index 存活来清 `_bag_pos`，而两份**不同**的存档
##   往往用同样的 0/1/2 下标 —— 旧位置会直接套到新道具上（实测串味）。
var _bag_sig := ""\n"""
if old in s:
    s = s.replace(old, new, 1)
else:
    s = s.replace(u"""var _bag_pos: Dictionary = {}""",
                  u"""var _bag_pos: Dictionary = {}
var _bag_sig := \"\"""", 1)

# 2) sync 里做指纹校验
old_sync = u"""	var alive := {}
	for bi2 in kept:
		alive[int(bi2)] = true"""
new_sync = u"""	# ★ 第六十七改：先看**这一袋是不是同一袋**。
	#   两份不同存档常用同样的 0/1/2 下标，只判"存在"会串味。
	var sig_parts: Array = []
	for si3 in range(_stash.size()):
		var it3: Dictionary = _stash[si3]
		sig_parts.append("%d:%d:%d" % [int(it3.get("bag_index", si3)),
			int(it3.get("item_id", -1)), int(it3.get("grade", 0))])
	sig_parts.sort()
	var sig := ",".join(sig_parts)
	if sig != _bag_sig:
		_bag_sig = sig
		_bag_pos.clear()
		_bag_z.clear()

	var alive := {}
	for bi2 in kept:
		alive[int(bi2)] = true"""
assert old_sync in s, "SYNC"
s = s.replace(old_sync, new_sync, 1)

io.open(P, "w", encoding="utf-8", newline="").write(s)
print("PATCH_BAGSIG_OK")
