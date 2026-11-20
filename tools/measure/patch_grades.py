# -*- coding: utf-8 -*-
"""第五十八改：`verify_grades.gd` 的「白剑有白级边框」改成新语义。

## 为什么会红

```
FAIL 白剑图标边框是白级色 #e6e9ec
```

它读袋子里图标的 `panel` 样式盒 `border_color`。而第五十/五十三改之后：

- 卡片**不挂样式盒**了（`StyleBoxEmpty`）—— 用户要求「只显示道具本身」；
- 白品级**不画**边框（`_grade_col()` 判据从 `g < 1` 改成 `g <= 1`，
  因为 `BookGrade` 的白级是 **1** 不是 0）。

所以"白剑有白色边框"这条**故意**不再成立。

## 改成守什么

白级不画框、**高品级才画** —— 这才是现在的契约。断言改成：

1. 白级（grade=1）：袋子里**没有**任何品级描边（找 `_grade_col` 的返回值）；
2. 绿级（grade=2）：`_grade_col()` 返回的确实是非透明的绿色系；
3. 卡片不再有可见的 panel 底色（`StyleBoxEmpty`）—— 守住"只显示道具本身"。

⚠️ 不去查像素：headless 取不到画面。查数据层（`_grade_col` 的返回值
   和卡片的样式盒类型），那是画面的唯一来源。
"""
import io

P = "tools/verify_grades.gd"
s = io.open(P, encoding="utf-8").read()

old = u"""	var found_border := false
	for c in icons:
		if c == null:
			continue
		var sb: StyleBox = c.get_theme_stylebox("panel")
		if sb is StyleBoxFlat:
			var bc: Color = (sb as StyleBoxFlat).border_color
			# 白级色 #e6e9ec ≈ (0.90, 0.91, 0.92)：三通道都很亮，
			# 而图标底色 / 默认描边都是暗色。**别断言成绿色** —— 那是假红。
			if bc.r > 0.8 and bc.g > 0.8 and bc.b > 0.8 and bc.a > 0.5:
				found_border = true
	_ok(found_border, "白剑图标边框是白级色 #e6e9ec")"""

new = u"""	# ★ 第五十八改：这条断言从"白级有白边框"改成**新契约**。
	#
	#   第五十改（用户：「只显示道具本身，不需要道具周围的填充」）去掉了卡片的
	#   样式盒；第五十三改又发现 `_grade_col()` 的判据写错 —— `BookGrade` 的白级
	#   是 **1**、不是 0，于是原来 `< 1` 把白级也放过去，画出一圈**白框**。
	#   现在白级**不画**框，高品级才画。
	#
	#   所以旧断言（白剑必须有白边框）是**故意**不再成立的，必须跟着改。
	var any_panel_bg := false
	for c in icons:
		if c == null:
			continue
		var sb: StyleBox = c.get_theme_stylebox("panel")
		if sb is StyleBoxFlat:
			any_panel_bg = true
	_ok(not any_panel_bg,
		"袋里图标没有可见的卡片底色（「只显示道具本身」）",
		"有 StyleBoxFlat 的卡片数 > 0")
	# 白级不画笔级框：直接查唯一来源 `_grade_col()`。
	var white_col: Color = _book.call("_grade_col", {"grade": 1, "grade_color": "#e6e9ec"})
	_ok(white_col.a < 0.01,
		"白级（grade=1）**不画**品级框",
		"alpha=%.3f" % white_col.a)
	# 绿级要画，而且必须是绿色系（R 明显小于 G）。
	var green_col: Color = _book.call("_grade_col", {"grade": 2, "grade_color": "#4ade80"})
	_ok(green_col.a > 0.5 and green_col.g > green_col.r + 0.2,
		"绿级（grade=2）画绿色系描边",
		"rgba=(%.2f,%.2f,%.2f,%.2f)" % [green_col.r, green_col.g, green_col.b, green_col.a])
"""
assert old in s, "GRADES"
s = s.replace(old, new, 1)

io.open(P, "w", encoding="utf-8", newline="").write(s)
print("PATCH_GRADES_OK")
