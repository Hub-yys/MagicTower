# -*- coding: utf-8 -*-
"""第七十九改：`verify_merge.gd` 第 5 段守着**错误的规则**。

## 原文

```gdscript
print("=== 5. 自己拖自己：不能凭空涨级 ===")
# 同一格时「同 id 同品级」本来会通过，然后扣一件升一级 ——
# 净效果是「白 ×2 → 绿 ×1」，凭空涨级。C++ 必须先拦住。
doc["bag"] = [{"id": I_POTION_RED, "count": 2, "grade": 1}]
var m5 = _api.merge_book_item(0, -1, 0)
_ok(type == "book_fail", "自己合自己被拒", ...)
```

## 为什么这条是错的

那行注释把结果写成了「白 ×**2** → 绿 ×1」，然后说"凭空涨级"。
但合成本来就该**消耗 2 瓶得到 1 瓶**：

- 白 ×2（数量 2）→ 绿 ×1（数量 1）  ← 正确，2 瓶换 1 瓶高级
- 白 ×1（数量 1）→ 绿 ×1            ← **这才是**凭空涨级

所以闸门该拦的是 **`count <= 1`**，不是"同格就拦"。

用户实际玩的时候，捡到第二瓶会自动堆叠成 `count=2` ——
一刀切拦"同格"等于**最常见的合成场景永远不可用**（实测 B 场景：
提示「不能拿自己和自己合成」，用户读作"点合成没反应"）。

## 改法

第 5 段改成两条：`count=1` 必须拒（真·自己合自己）、
`count=2` 必须成功（正常的 2 换 1）。
"""
import io

P = "tools/verify_merge.gd"
s = io.open(P, encoding="utf-8").read()

old = u"""	print("=== 5. 自己拖自己：不能凭空涨级 ===")
	# 同一格时「同 id 同品级」本来会通过，然后扣一件升一级 —— 净效果是
	# 「白 ×2 → 绿 ×1」，凭空涨级。C++ 必须先拦住。
	doc["bag"] = [{"id": I_POTION_RED, "count": 2, "grade": 1}]
	_grant(doc)
	var m5: Dictionary = _api.merge_book_item(0, -1, 0)
	_ok(String(m5.get("type", "")) == "book_fail", "自己合自己被拒",
		String(m5.get("type", "")))"""

new = u"""	print("=== 5. 同格合成：count=1 拒、count>=2 允许 ===")
	# ★ 第七十九改：这段原来守着**错误的规则**。
	#
	#   原注释写「净效果是白 ×2 → 绿 ×1，凭空涨级」—— 但合成本来就该
	#   **消耗 2 瓶得到 1 瓶**。真正会凭空涨级的是 **count=1**：
	#     count=1 → 扣一件变 0、又升一级 = 白 ×1 → 绿 ×1（白送）。
	#
	#   而玩家捡到第二瓶会自动堆叠成 count=2，那是最常见的合法场景；
	#   一刀切拦"同格"等于让它永远不可用（实测提示「不能拿自己和自己合成」，
	#   用户读作"点合成没反应"）。
	#
	#   5a：count=1 → 必须拒
	doc["bag"] = [{"id": I_POTION_RED, "count": 1, "grade": 1}]
	_grant(doc)
	var m5a: Dictionary = _api.merge_book_item(0, -1, 0)
	_ok(String(m5a.get("type", "")) == "book_fail", "5a count=1 同格合成被拒（真·凭空涨级）",
		String(m5a.get("type", "")))
	# 5b：count=2 → 必须成功，且 2 瓶变 1 瓶绿
	doc["bag"] = [{"id": I_POTION_RED, "count": 2, "grade": 1}]
	_grant(doc)
	var m5b: Dictionary = _api.merge_book_item(0, -1, 0)
	_ok(String(m5b.get("type", "")) == "book_merged", "5b count=2 同格合成**成功**（2 瓶换 1 瓶绿）",
		String(m5b.get("type", "")))
	var bag5: Array = _api.get_bag_info().get("items", [])
	var g5 := int((bag5[0] as Dictionary).get("grade", -1)) if bag5.size() > 0 else -1
	var c5 := int((bag5[0] as Dictionary).get("count", -1)) if bag5.size() > 0 else -1
	_ok(g5 == 2 and c5 == 1, "5c 合成后是「绿 ×1」（2 瓶消耗掉 1 瓶）",
		"grade=%d count=%d" % [g5, c5])"""
assert old in s, "ANCHOR"
s = s.replace(old, new, 1)

io.open(P, "w", encoding="utf-8", newline="").write(s)
print("PATCH_MERGEPROBE_OK")
