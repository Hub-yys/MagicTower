# -*- coding: utf-8 -*-
"""第三十六改：袋子散放的**坐标基准**要留出抖动余量。

## 现象（`_bag_zoom.png` 第三次）

最左一列（剑、宝石）仍然贴着袋子外沿被切掉一半。限幅写对了方向，
但**基准本身就贴着边**：

```gdscript
var grid_w := isz * BAG_COLS + gap * (BAG_COLS - 1)
var ox := _bag_area.position.x + (_bag_area.size.x - grid_w) * 0.5
```

`_bag_isz` 是「4 列刚好排满宽度」算出来的（`by_w = (_inner_w - gap*3)/4`），
所以 `grid_w ≈ _inner_w`，`ox ≈ _bag_area.position.x + 0` ——
第 0 列的基准 x **恰好等于袋子左沿**。再叠 `-0.11格` 的抖动就出界了。

而 `_bag_area` 又是从 `_box` 原点起算的（`_bag_view.position = _bag_area.position`），
所以"贴边"在视觉上就是"被面板边框切掉"。

## 改法

1. 基准横向**内缩** `BAG_INSET`（×图标边长，取 0.10），左右各让一格；
   这样第 0 列和最右列都有抖动余量；
2. `_bag_isz` 相应按「留出两侧内缩」重算，不然图标会互相压；
3. 行方向也内缩，最上一行不要贴着标签栏。

内缩之后 4 列仍然排得下 —— `by_w` 会小约 5%，图标整体小一号，这是必要的代价。
"""
import io

P = "scripts/ui/book_panel.gd"
s = io.open(P, encoding="utf-8").read()

# ---------------------------------------------------------------- 常量
old = u"""## 行距比列距多出来的部分（×gap）。桌上的东西是往四周摊开的，
## 等距方阵仍然会读出「格子」。
const BAG_ROW_EXTRA := 0.55"""
new = u"""## 行距比列距多出来的部分（×gap）。桌上的东西是往四周摊开的，
## 等距方阵仍然会读出「格子」。
const BAG_ROW_EXTRA := 0.55
## 散放区域相对袋子**四边各留多少**（×图标边长）。
##
## ★ 第三十六改：`_bag_isz` 是按"4 列刚好排满宽度"算的，
##   所以第 0 列的基准 x **恰好等于袋子左沿** —— 再叠抖动就出界被切。
##   内缩 0.10 之后左右都有余量，4 列仍然排得下（图标整体小一号）。
const BAG_INSET := 0.12"""
assert old in s, "CONST"
s = s.replace(old, new, 1)

# ---------------------------------------------------------------- 尺寸按内缩重算
old_size = u"""	var by_w: float = (_inner_w - gap * float(BAG_COLS - 1)) / float(BAG_COLS)
	var by_h: float = (bag_h - pad_v - gap * float(BAG_ROWS - 1)) / float(BAG_ROWS)
	_bag_isz = maxf(18.0 * _s, minf(by_w, by_h))"""
new_size = u"""	# ★ 第三十六改：先按"两侧各留 BAG_INSET 个图标宽"算可用宽度，
	#   再分 4 列 —— 这样基准 x 不会压在袋子边上。
	var inset_guess: float = 0.0
	var by_w: float = (_inner_w - gap * float(BAG_COLS - 1)) / float(BAG_COLS)
	# 内缩量依赖图标边长，边长又依赖内缩：用两步收敛（第二遍已经足够精确）。
	for _it in range(2):
		inset_guess = BAG_INSET * by_w
		by_w = (_inner_w - 2.0 * inset_guess - gap * float(BAG_COLS - 1)) / float(BAG_COLS)
	var by_h: float = (bag_h - pad_v - gap * float(BAG_ROWS - 1)) / float(BAG_ROWS)
	_bag_isz = maxf(18.0 * _s, minf(by_w, by_h))"""
assert old_size in s, "SIZE"
s = s.replace(old_size, new_size, 1)

# ---------------------------------------------------------------- 基准加内缩
old_ox = u"""	var grid_w: float = isz * float(BAG_COLS) + gap * float(BAG_COLS - 1)
	var ox: float = _bag_area.position.x + (_bag_area.size.x - grid_w) * 0.5"""
new_ox = u"""	var grid_w: float = isz * float(BAG_COLS) + gap * float(BAG_COLS - 1)
	# ★ 第三十六改：基准从"居中"改成"居中后再内缩"。
	#   居中时第 0 列的 x 恰好压在袋子左沿（grid_w ≈ _inner_w），抖动一出界就切图。
	var inset: float = BAG_INSET * isz
	var ox: float = _bag_area.position.x + (_bag_area.size.x - grid_w) * 0.5 + inset * 0.5"""
assert old_ox in s, "OX"
s = s.replace(old_ox, new_ox, 1)

# ---------------------------------------------------------------- 顶部也内缩
s = s.replace(
    u"""	var oy: float = _bag_area.position.y + 5.0 * _s""",
    u"""	var oy: float = _bag_area.position.y + 5.0 * _s + BAG_INSET * isz * 0.4""", 1)

io.open(P, "w", encoding="utf-8", newline="").write(s)
print("PATCH_BAG_INSET_OK")
