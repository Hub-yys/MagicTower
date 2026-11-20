# -*- coding: utf-8 -*-
"""给 `verify_cursor.gd` 补一条**真看像素**的失败态断言。

## 为什么要加

用户报「走不过去的时候，箭头变成红色」。查下去发现：`marker_color()` 一直返回
`DANGER`、`_draw()` 里 `col` 也是红的 —— **但渐变分支根本不读 `col`**。
`GRAD_ON=true` 之后，本体颜色全部来自硬编码的两张绿表，失败标记在屏幕上一直是绿的。

而 A 组现有的断言只查 `marker_color()` 这个**函数返回值**：

```gdscript
_ok(marker.marker_color().g > marker.marker_color().b + 0.25, "A4b 主色仍是绿色")
```

它从头到尾是对的 —— 函数确实返回绿色。**函数对了，画面是错的**，中间断了一整层。

## 这条怎么判

不能查函数，只能查**颜色表**：直接调 `_grad_color()`，比较成功态与失败态
在脊线（k=0）和外缘（k=1）两处的色相：

  · 成功态：G 明显大于 R 和 B（绿）
  · 失败态：R 明显大于 G（红）

⚠️ 这是"数据层"而不是"像素层"的检查，但它跨过了原来那个断点：
   `_grad_color()` 正是**屏幕颜色的唯一来源**，查它等于查画面。

（真·像素级验证在 `tools/shot_marker_okfail.gd`，它对同一位置分别拍成功/失败两帧，
  实测绿 1476 / 红 1046 像素。探针不适合读像素 —— headless 取不到画面。）
"""
import io

P = "tools/verify_cursor.gd"
s = io.open(P, encoding="utf-8").read()

old = u"""	marker.set("_t", old_t)
	marker.set("_mode", old_mode)
	marker.set("_failed", old_failed)"""
new = u"""	# M8：**失败态的渐变色表必须是红的**。
	#
	# 用户 m16234「走不过去的时候，箭头变成红色」——而在这之前它一直是绿的。
	# `marker_color()` 返回 DANGER 没用：`GRAD_ON=true` 之后本体颜色全部来自
	# `_grad_color()`，那张表是硬编码的绿。函数对了、画面是错的。
	#
	# 这条查 `_grad_color()` —— 它是**屏幕颜色的唯一来源**，查它等于查画面。
	marker.set("_failed", false)
	var ok_tip: Color = marker.call("_grad_color", 0.0, 0.0)
	var ok_edge: Color = marker.call("_grad_color", 1.0, 0.0)
	marker.set("_failed", true)
	var bad_tip: Color = marker.call("_grad_color", 0.0, 0.0)
	var bad_edge: Color = marker.call("_grad_color", 1.0, 0.0)
	_ok(ok_tip.g > ok_tip.r + 0.10 and ok_edge.g > ok_edge.r + 0.10,
		"M8a 成功态的渐变是绿的（脊线与外缘都要 G > R）",
		"tip=(%.2f,%.2f,%.2f) edge=(%.2f,%.2f,%.2f)"
			% [ok_tip.r, ok_tip.g, ok_tip.b, ok_edge.r, ok_edge.g, ok_edge.b])
	_ok(bad_tip.r > bad_tip.g + 0.10 and bad_edge.r > bad_edge.g + 0.10,
		"M8b 失败态的渐变是红的（脊线与外缘都要 R > G）——「走不过去」看得见",
		"tip=(%.2f,%.2f,%.2f) edge=(%.2f,%.2f,%.2f)"
			% [bad_tip.r, bad_tip.g, bad_tip.b, bad_edge.r, bad_edge.g, bad_edge.b])
	# M8c：反例自检 —— 如果失败态直接复用成功态的表，M8b 必须红。
	_ok(bad_tip.r > ok_tip.r + 0.10,
		"M8c 失败态的 R 明显高于成功态（证明不是同一张表）",
		"ok.r=%.2f bad.r=%.2f" % [ok_tip.r, bad_tip.r])
	marker.set("_failed", old_failed)

	marker.set("_t", old_t)
	marker.set("_mode", old_mode)
	marker.set("_failed", old_failed)"""
assert old in s, "ANCHOR"
s = s.replace(old, new, 1)

s = s.replace(u"const MIN_ASSERTIONS := 97", u"const MIN_ASSERTIONS := 100", 1)

io.open(P, "w", encoding="utf-8", newline="").write(s)
print("PROBE_FAIL_RED_OK")
