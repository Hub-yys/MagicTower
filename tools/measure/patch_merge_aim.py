# -*- coding: utf-8 -*-
"""第四十九改 · 需求 1：药水「合成」与「换位置」按**落点精度**分流。

## 用户第三次报「不能自由拖拽」的真正原因

`tools/dbg_bag_free.gd`（两瓶红药水，拖第 1 瓶到第 2 瓶上）：

```
按下后 drag={ ... "is_potion": true, "can_merge": true ... }
移动后 over=bag drop_bag=1
松手后 order=[0]          ← 只剩一瓶！两瓶被**合掉**了
```

不是拖不动 —— 是**每次拖动都被当成合成消耗掉了**。用户看到的是
"拖一下就没了"，自然会描述成"不能拖拽"。

而合成本身是用户明确要的功能（第六十二轮 m05990 第 3 条：
「重复的道具应该能合成 / 升级」→ 2 件同款同品级 → 1 件高一级）。不能删。

## 分流：看落点**离目标图标中心多远**

- 落在目标图标的**中心区**（内圈 55%）→ 合成
- 落在目标的**边缘**、或袋子空白处 → 换位置 / 不动

这和「拖到另一件身上才合成」的直觉一致（想合成时人会瞄准），
而"想挪个位置"时通常随手一拖 —— 落点偏外，走重排。

⚠️ 判据仍然只在**表现层**决定"手势是哪一种"，
   **能不能合**一律由 C++ `merge_book_item()` 判（同种、同品级、未封顶）。
   这里只是把"用户这一下想干什么"读出来。
"""
import io

P = "scripts/ui/book_panel.gd"
s = io.open(P, encoding="utf-8").read()

# ---------------------------------------------------------------- 1) 常量
old = u"""const BAG_INSET := 0.12"""
new = u"""const BAG_INSET := 0.12
## 药水「合成」的落点半径（相对目标图标半边长）。
##
## ★ 第四十九改：用户第三次报「不能自由拖拽」，真因是**每次拖动都被当成合成**
##   消耗掉了 —— 两瓶红药水一拖就变一瓶，看起来就是"拖一下就没了"。
##   合成是用户要的功能（第六十二轮 m05990 第 3 条），不能删；但它必须
##   只在**瞄准**时触发。落在中心区（0.55 半边长 ≈ 图标内圈）才合成，
##   落在外圈或空白处 → 走重排/不动。
const BAG_MERGE_RADIUS := 0.55"""
assert old in s, "CONST"
s = s.replace(old, new, 1)

# ---------------------------------------------------------------- 2) 合成分支加落点精度判据
old_bag_merge = u"""			elif over == "bag" and drop_bag >= 0 and drop_bag < _stash.size():
				# 拖回自己身上（源图标 == 目标图标）直接作罢：
				# 否则手一抖就把两瓶药水合掉一瓶。C++ 也会拦（"不能拿自己和自己合成"），
				# 这里先挡一道是为了少一次往返、也避免误弹失败提示。
				if drop_bag != int(d.get("index", -1)):
					var ti: Dictionary = _stash[drop_bag]
					if bool(ti.get("is_potion", false)):
						tgt_bag = int(ti.get("bag_index", -1))
					else:
						blocked = true"""
new_bag_merge = u"""			elif over == "bag" and drop_bag >= 0 and drop_bag < _bag_icons.size():
				# ★ 第四十九改：三个条件都满足才算"想合成"。
				#   ① 落的不是自己那张卡（手抖别把两瓶合掉）
				#   ② 落点离目标卡**中心**够近（瞄准了才合，随手拖 = 换位置）
				#   ③ 目标确实是药水
				#   原来只有 ①③，于是"随手拖到另一瓶上面"就被当成合成，
				#   两瓶变一瓶 —— 用户读作"拖一下就没了"。
				if drop_bag != int(d.get("index", -1)) and _drop_aims_at_icon(drop_bag):
					var dsi := _stash_index_of(drop_bag)
					if dsi >= 0 and dsi < _stash.size():
						var ti: Dictionary = _stash[dsi]
						if bool(ti.get("is_potion", false)):
							tgt_bag = int(ti.get("bag_index", -1))
						else:
							blocked = true"""
assert old_bag_merge in s, "MERGE"
s = s.replace(old_bag_merge, new_bag_merge, 1)

# ---------------------------------------------------------------- 3) 落点精度辅助
old_helper = u"""## 第 `icon_idx` 张图标指向后端的哪个 `bag_index`。"""
new_helper = u"""## 落点是否**瞄准**了第 `icon_idx` 张图标的中心区。
##
## 用于区分「合成」与「换位置」：合成要瞄准（落在图标内圈），
## 换位置随手一拖（落在外圈）也算数。判据只在表现层用，
## **能不能合**仍然全部由 C++ 判。
func _drop_aims_at_icon(icon_idx: int) -> bool:
	if icon_idx < 0 or icon_idx >= _bag_icons.size():
		return false
	var card: Control = _bag_icons[icon_idx]
	if card == null or not is_instance_valid(card):
		return false
	# `_pointer` 是面板坐标；卡片位置也要换成面板坐标（卡片挂在 `_box` 下）。
	var center: Vector2 = _box.position + card.position + card.size * 0.5
	var half: float = maxf(1.0, minf(card.size.x, card.size.y) * 0.5)
	var r: float = BAG_MERGE_RADIUS * half
	return _pointer.distance_to(center) <= r


## 第 `icon_idx` 张图标指向后端的哪个 `bag_index`。"""
assert old_helper in s, "HELPER"
s = s.replace(old_helper, new_helper, 1)

io.open(P, "w", encoding="utf-8", newline="").write(s)
print("PATCH_MERGE_AIM_OK")
