# -*- coding: utf-8 -*-
"""第三十五改：散放幅度收一收，别让图标溢出袋子。

## 现象（`_bag_zoom.png`）

散放/歪斜生效了（两瓶红药水各自独立、都歪着），但：

1. **最左一列溢出到袋子外面** —— 图标整体向左超出 `_bag_area` 左沿；
2. 旋转之后外接矩形变大，靠边的图标角会压到面板边框上。

## 原因

`_rebuild_bag()` 里槽位 `ox` 是按 `grid_w` 居中算的，而 `jitter` 又在
**两个方向**上加了 `±0.20 × isz`。左列 `col_i=0` 时基准 x 就是 `ox`，
再减 0.20 格 = 直接出界。旋转 `±0.12 rad` 还会把角再推出去 `0.5·isz·sin(7°) ≈ 0.06格`。

## 改法

1. 抖动幅度 0.20 → **0.11**（视觉上仍然"随手放的"，但不出格）；
2. **限幅**：算完之后把位置夹进 `[area.left + pad, area.right - pad - isz]`，
   pad = 3*s。这样即使以后调大抖动也不会溢出；
3. 旋转 0.12 → **0.085 rad（≈5°）**；
4. 行距略大于列距（`BAG_ROW_EXTRA`）：桌子上的东西是往四周摊开的，
   等距方阵仍然会读出"格子"。
"""
import io

P = "scripts/ui/book_panel.gd"
s = io.open(P, encoding="utf-8").read()

# ---------------------------------------------------------------- 幅度
s = s.replace(
    u"const BAG_JITTER := 0.20        ## 位移幅度（×图标边长）",
    u"const BAG_JITTER := 0.11        ## 位移幅度（×图标边长）。0.20 时最左列会出袋子", 1)
s = s.replace(
    u"const BAG_TILT := 0.12          ## 最大旋转（弧度，≈7°）",
    u"const BAG_TILT := 0.085         ## 最大旋转（弧度，≈5°）\n"
    u"## 行距比列距多出来的部分（×gap）。桌上的东西是往四周摊开的，\n"
    u"## 等距方阵仍然会读出「格子」。\n"
    u"const BAG_ROW_EXTRA := 0.55", 1)

# ---------------------------------------------------------------- 行距 + 限幅
old = u"""		var col_i: int = i % BAG_COLS
		var row_i: int = floori(float(i) / float(BAG_COLS))
		var base := Vector2(ox + float(col_i) * (isz + gap),
			oy + float(row_i) * (isz + gap))
		# 桌面式抖动：按 bag_index + 第几件 定种子，同一件每次都在同一位置。
		var seedv: int = bag_i * 97 + i * 31
		var jx: float = _jitter(seedv, 1) * BAG_JITTER * isz
		var jy: float = _jitter(seedv, 2) * BAG_JITTER * isz
		card.position = base + Vector2(jx, jy)
		card.pivot_offset = Vector2(isz, isz) * 0.5
		card.rotation = _jitter(seedv, 3) * BAG_TILT"""
new = u"""		var col_i: int = i % BAG_COLS
		var row_i: int = floori(float(i) / float(BAG_COLS))
		# ★ 第三十五改：行距略大于列距。等距方阵即使加了抖动，整体轮廓仍然读作"格子"。
		var row_step: float = (isz + gap) * (1.0 + BAG_ROW_EXTRA)
		var base := Vector2(ox + float(col_i) * (isz + gap),
			oy + float(row_i) * row_step)
		# 桌面式抖动：按 bag_index + 第几件 定种子，同一件每次都在同一位置。
		var seedv: int = bag_i * 97 + i * 31
		var jx: float = _jitter(seedv, 1) * BAG_JITTER * isz
		var jy: float = _jitter(seedv, 2) * BAG_JITTER * isz
		var p := base + Vector2(jx, jy)
		# ★ 第三十五改：**限幅**在袋子区域内。左列 `col_i=0` 时基准 x 就是 `ox`，
		#   再减 0.20 格就出界了（实测最左那件溢出到面板外）。
		#   旋转会把外接矩形再撑大一点，所以留 pad。
		var pad: float = 3.0 * _s
		p.x = clampf(p.x, _bag_area.position.x + pad,
			_bag_area.position.x + _bag_area.size.x - isz - pad)
		p.y = clampf(p.y, _bag_area.position.y + pad,
			_bag_area.position.y + _bag_area.size.y - isz - pad)
		card.position = p
		card.pivot_offset = Vector2(isz, isz) * 0.5
		card.rotation = _jitter(seedv, 3) * BAG_TILT"""
assert old in s, "BUILD"
s = s.replace(old, new, 1)

io.open(P, "w", encoding="utf-8", newline="").write(s)
print("PATCH_BAG_TUNE_OK")
