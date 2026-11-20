# -*- coding: utf-8 -*-
"""第四十一改：**袋子内拖动换位置**（用户：「还是不能拖动换位置」）。

## 铁证

`tools/dbg_bag_reorder.gd`（拖剑到袋子另一处）：

```
移动后 over=bag drop_bag=-1 提示='拖到书页上放下「深海大剑」'
拖后：位置变了的卡片数 = 0 / 4
REORDER_RESULT=NO_MOVE
```

## 两个断点

**① `_finish_drag()` 根本没有 `over == "bag"` 的分支**

`kind == "stash"` 那段只处理三件事：材料升阶、药水合成、`over == "page"` 摆放。
其余情况**无条件 `return`** —— 所以从袋子拖到袋子另一处 = 什么都不做。

**② `_drag_hint()` 不认识 `bag`**

它只判 `_drop_cell.x < 0` 就返回「拖到书页上放下 XX」，
而袋子里的落点 `_drop_cell` 恒为 -1 ⇒ 拖到袋子上也显示"拖到书页上"。
玩家看到这句会以为"袋子不能放"，于是根本没试。

## 改法

**袋子内重排需要"位置"这个概念，而 `_stash` 的顺序由后端决定（bag_index）**。
不能改后端顺序 —— 那会让存档/背包语义漂移。所以：

- 表现层维护一个 `_bag_order: Array[int]`（`bag_index` 的显示顺序），
  `_rebuild_bag()` 按它排；默认就是 `bag_index` 升序。
- 拖 A 到 B 上 → 在 `_bag_order` 里把 A 挪到 B 的位置（list move）。
- **不进存档**：这是纯视觉偏好，重开游戏回到默认顺序即可
  （用户要的是"能挪"，不是"要记住"）。

⚠️ 摊开的副本（一格 count=N → N 张卡）共享同一个 `bag_index`：
   重排时把**同 bag_index 的一组**整体移动，不能只挪其中一张 ——
   否则第 2、3 瓶会跟第 1 瓶分家，看起来像"挪走了一瓶但另外两瓶留在原地"。
"""
import io

P = "scripts/ui/book_panel.gd"
s = io.open(P, encoding="utf-8").read()

# ---------------------------------------------------------------- 1) 成员
old_m = u"""var _bag_icons: Array = []"""
new_m = u"""var _bag_icons: Array = []
## 袋子里的**显示顺序**（`bag_index` 的排列）。
##
## ★ 第四十一改：用户要「袋子内拖动换位置」。`_stash` 的顺序由后端
##   `bag_index` 决定，改它会牵动存档与背包语义 —— 所以这里单独维护一份
##   纯表现层的顺序。默认 = 升序（与后端一致）；拖拽重排只改这一份，
##   **不进存档**（重开游戏回默认顺序，用户要的是"能挪"）。
var _bag_order: Array = []"""
assert old_m in s, "MEMBER"
s = s.replace(old_m, new_m, 1)

# ---------------------------------------------------------------- 2) 摊开时按 _bag_order 排
old_iter = u"""	var slots: Array = []      ## 每一项: [bag_index, stash_index]
	for si in range(_stash.size()):
		var c := maxi(1, int((_stash[si] as Dictionary).get("count", 1)))
		for _k in range(c):
			slots.append([int((_stash[si] as Dictionary).get("bag_index", si)), si])"""
new_iter = u"""	# ★ 第四十一改：按 `_bag_order` 排（默认 = bag_index 升序，与后端一致）。
	#   顺序失效（新增/移除了道具）时重建一份默认顺序。
	_sync_bag_order()
	var by_bag := {}
	for si0 in range(_stash.size()):
		var bi0 := int((_stash[si0] as Dictionary).get("bag_index", si0))
		by_bag[bi0] = si0
	var slots: Array = []      ## 每一项: [bag_index, stash_index]
	for bi in _bag_order:
		if not by_bag.has(bi):
			continue
		var si0: int = int(by_bag[bi])
		var c := maxi(1, int((_stash[si0] as Dictionary).get("count", 1)))
		for _k in range(c):
			slots.append([int(bi), si0])"""
assert old_iter in s, "ITER"
s = s.replace(old_iter, new_iter, 1)

# ---------------------------------------------------------------- 3) 顺序同步 + 重排
old_jit = u"""## 确定性伪随机：同一个种子 + 同一个通道永远给同一个 [-1,1] 值。"""
new_jit = u"""## 保证 `_bag_order` 与当前 `_stash` 一一对应（多退少补，保持已有相对顺序）。
##
## 新增的道具按 bag_index 升序**追加**到末尾 —— 而不是插到最前，
## 否则每捡一件东西，整袋东西都会重排一次，玩家刚记住的位置又变了。
func _sync_bag_order() -> void:
	var present: Array = []
	for si in range(_stash.size()):
		present.append(int((_stash[si] as Dictionary).get("bag_index", si)))
	# 去掉已经不存在的
	var kept: Array = []
	for bi in _bag_order:
		if present.has(bi) and not kept.has(bi):
			kept.append(bi)
	# 追加新出现的（升序）
	var extra: Array = []
	for bi in present:
		if not kept.has(bi) and not extra.has(bi):
			extra.append(bi)
	extra.sort()
	kept.append_array(extra)
	_bag_order = kept


## 把 `src_bag` 这一件挪到 `dst_bag` 那一件所在的位置（list move 语义）。
##
## ⚠️ 同一 `bag_index` 可能有**多张卡**（一格 count=N 摊开）。它们必须
##   整体保持相邻 —— 这里操作的是 bag_index 级别的顺序，天然满足。
func _reorder_bag(src_bag: int, dst_bag: int) -> bool:
	_sync_bag_order()
	var a := _bag_order.find(src_bag)
	var b := _bag_order.find(dst_bag)
	if a < 0 or b < 0 or a == b:
		return false
	_bag_order.remove_at(a)
	# remove 之后若 a < b，目标位置前移了一位
	if a < b:
		b -= 1
	_bag_order.insert(b, src_bag)
	_rebuild_bag()
	_refresh_detail()
	return true


## 确定性伪随机：同一个种子 + 同一个通道永远给同一个 [-1,1] 值。"""
assert old_jit in s, "JIT"
s = s.replace(old_jit, new_jit, 1)

io.open(P, "w", encoding="utf-8", newline="").write(s)
print("PATCH_REORDER_CORE_OK")
