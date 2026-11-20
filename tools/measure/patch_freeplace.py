# -*- coding: utf-8 -*-
"""第六十二改：袋子内**自由摆放** —— 拖到哪，就落在哪。

## 用户连着三轮的原话

1. 「道具袋子的道具不是一排一排的整齐排列着，是像放在桌子上一样可以**随意的放着**」
2. 「还是不能在道具袋里任何拖动」
3. 「还是无法在道具袋拖拽道具？这个要改多少轮？这么难实现吗？」

## 我一直做错了什么

前几轮做的是「拖 A 到 B 上 → 把 A 插到 B 的位置」（list move / 重排）。
实测复现（3 瓶红药水，拖第 3 瓶往下移）：

```
step0 over='bag' in_bag_hit=true 提示='放回原处'
step2 over='bag' in_bag_hit=true 提示='拖到书页上放下「红药水」'   ← 自相矛盾
松手后 order=[0, 1, 2]   NO_MOVE
```

`over` 明明是 `bag`，但 `_drop_bag = -1`（指针没压在**任何卡片**上）——
于是什么都不发生。而"拖到空白处"恰恰是玩家最自然的动作：
**桌面上把东西往空处一放，它就停在那儿。**

我把它做成了"格子重排"，用户要的是**自由位置**。

## 改法：给每件道具记一个**自由位置**

```
_bag_pos: Dictionary   bag_index -> Vector2（袋子局部坐标，归一化 0..1）
```

- 拖动松手在**袋子内**（不管压没压在别的卡上）→ 把该 `bag_index` 的目标位置
  设成松手点（换算成归一化坐标），并把它提到绘制顺序末尾（压在最上面）；
- 位置存**归一化**值：面板会缩放（`_s` 变化），绝对像素会错位；
- 未记录过位置的，仍按原来的"桌面散放"算法算初始位置；
- **不进存档**（纯视觉偏好，重开回默认）——用户要的是"能挪"，不是"记住"。
- 位置要**限幅**在袋子内，别让道具被拖到看不见的地方。

这样"拖到哪就落在哪"，与"像放在桌子上一样随意放"完全一致。
"""
import io

P = "scripts/ui/book_panel.gd"
s = io.open(P, encoding="utf-8").read()

# ---------------------------------------------------------------- 1) 成员
old = u"""var _bag_order: Array = []"""
new = u"""var _bag_order: Array = []
## 每件道具的**自由摆放位置**：`bag_index -> Vector2(0..1, 0..1)`（袋子局部归一化）。
##
## ★ 第六十二改。前三轮做的是"拖到另一张卡上 → 重排列表"，
##   而用户要的是**桌面上随意放**：拖到空处，东西就停在那儿。
##   实测"拖到空白"时 `_drop_bag = -1`、什么都不发生 —— 玩家读作"拖不动"。
##
##   存归一化坐标：面板会缩放（`_s` 变化），绝对像素会错位。
##   不进存档（纯视觉偏好，重开回默认）。
var _bag_pos: Dictionary = {}
## 绘制顺序（bag_index 列表），后画的在上。拖动松手时把该件提到末尾。
var _bag_z: Array = []"""
assert old in s, "MEMBER"
s = s.replace(old, new, 1)

# ---------------------------------------------------------------- 2) 布局：优先用 _bag_pos
old_layout = u"""		var seedv: int = bag_i * 97 + i * 31
		var jx: float = _jitter(seedv, 1) * BAG_JITTER * isz
		var jy: float = _jitter(seedv, 2) * BAG_JITTER * isz
		var p := base + Vector2(jx, jy)"""
new_layout = u"""		var seedv: int = bag_i * 97 + i * 31
		var jx: float = _jitter(seedv, 1) * BAG_JITTER * isz
		var jy: float = _jitter(seedv, 2) * BAG_JITTER * isz
		var p := base + Vector2(jx, jy)
		# ★ 第六十二改：用户拖过的位置优先。
		#   `_bag_pos` 存的是**归一化**坐标（0..1），乘回袋子区域即绝对位置，
		#   左下角对齐（道具的左上角 = 那个点），这样"拖到哪就落在哪"。
		if _bag_pos.has(bag_i):
			var np: Vector2 = _bag_pos[bag_i]
			p = _bag_area.position + Vector2(np.x * _bag_area.size.x, np.y * _bag_area.size.y)"""
assert old_layout in s, "LAYOUT"
s = s.replace(old_layout, new_layout, 1)

# ---------------------------------------------------------------- 3) 松手在袋子内 → 记位置
old_fin = u"""		if over == "bag":
			# ⚠️⚠️ 这里**必须**用 `drop_bag`（`_cancel_drag()` 之前存的局部副本），
			#   不能读成员 `_drop_bag` —— 它已经被 `_cancel_drag()` 清成 -1。
			#   本文件同一段注释下面，这个坑踩了三次（第六十三轮材料升阶、
			#   药水合成，以及这次的袋子重排）。
			#   **`_cancel_drag()` 之后一律不许读成员变量。**
			var src_bag := int(d.get("bag_index", -1))
			var dst_icon := drop_bag
			if dst_icon >= 0 and dst_icon < _bag_icons.size():
				var dst_bag := _stash_index_of_bag(dst_icon)
				# 拖回自己（同一 bag_index）不作处理：等于没动。
				if src_bag >= 0 and dst_bag >= 0 and src_bag != dst_bag:
					_reorder_bag(src_bag, dst_bag)
			return"""
new_fin = u"""		if over == "bag":
			# ★ 第六十二改：**自由摆放** —— 拖到袋子里的任何地方，就落在那里。
			#
			#   前三轮做的是"拖到另一张卡上 → 重排列表"，而玩家最自然的动作是
			#   "往空处一放"。实测那时 `drop_bag = -1`，什么都不发生，
			#   用户连着三轮报"拖不动"。
			#
			#   ⚠️ `drop_bag` 是 `_cancel_drag()` **之前**存的局部副本；
			#      这里不再需要它 —— 位置用 `_pointer`（松手点）算。
			var src_bag := int(d.get("bag_index", -1))
			if src_bag >= 0:
				_drop_bag_at_pointer(src_bag)
			return"""
assert old_fin in s, "FINISH"
s = s.replace(old_fin, new_fin, 1)

# ---------------------------------------------------------------- 4) 落位函数
old_reorder = u"""## 把 `src_bag` 这一件挪到 `dst_bag` 那一件所在的位置（list move 语义）。"""
new_reorder = u"""## 把 `bag_index` 这一件放到**当前指针**处（自由摆放）。
##
## 指针是面板坐标，先换算成袋子局部再归一化。位置会被**限幅**在袋子内 ——
## 否则可以把道具拖到看不见的地方，再也拿不回来。
func _drop_bag_at_pointer(bag_index: int) -> void:
	var local: Vector2 = _pointer - _box.position - _bag_area.position
	var isz: float = _bag_isz
	if isz <= 1.0 or _bag_area.size.x <= 1.0 or _bag_area.size.y <= 1.0:
		return
	# 以道具**左上角**为准（`card.position` 是左上角），限制在区域里
	var max_x: float = maxf(0.0, _bag_area.size.x - isz)
	var max_y: float = maxf(0.0, _bag_area.size.y - isz)
	local.x = clampf(local.x - isz * 0.5, 0.0, max_x)
	local.y = clampf(local.y - isz * 0.5, 0.0, max_y)
	_bag_pos[bag_index] = Vector2(local.x / _bag_area.size.x, local.y / _bag_area.size.y)
	# 拖过的东西压在最上面：桌面上"刚放下的那张"总在最前
	_bag_z.erase(bag_index)
	_bag_z.append(bag_index)
	_rebuild_bag()
	_refresh_detail()


## 把 `src_bag` 这一件挪到 `dst_bag` 那一件所在的位置（list move 语义）。"""
assert old_reorder in s, "REORDER"
s = s.replace(old_reorder, new_reorder, 1)

io.open(P, "w", encoding="utf-8", newline="").write(s)
print("PATCH_FREEPLACE_OK")
