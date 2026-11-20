"""统一 body 与子项的宽度来源 —— 这是"偏右 48~62px"的真因。

## 数据

```
root_first   body.size.x = 575   子项中心 = 1199.5   ✓
settings     body.size.x = 687   子项中心 = 1256.0   ✗ 偏 56
root_after   body.size.x = 575   子项中心 = 1199.5   ✓
```

## 根因

宽度有**两个来源**，互相打架：

1. `_relayout()` 里：`body_w = min(_menu_item_width()*1.25, card.size.x - 40)`
   → 1104-40 = **1064**，所以 body 应该是 1064？不，实测 575。

2. `_combo_row()` / `_volume_row()` 里：`custom_minimum_size.x = _menu_item_width()*1.25`
   → ROOT 页的 `_button()` 用 `_menu_item_width()`（460）

VBox 的 `size.x` 取**所有子项最小尺寸的最大值**。ROOT 页最宽的子项是按钮 460
（加上 VBox 的 separation 不影响 x），但实测 575 —— 说明 `_menu_item_width()`
在 ROOT 和 SETTINGS 两次调用时**返回了不同的值**。

`_menu_item_width()` 调 `_viewport_size()` 返回 `size`。而 `size` 在
`apply_rect()` 里被设成 2400 —— 两次调用应该一样。

**除非** `_relayout()` 在第一遍 `_layout_pass()` 里改了 `size`（旧代码有
`if disp != size: size = disp` 的残留）。

## 修法（根本）

**只留一个宽度来源**：`_body` 的宽 = 卡片宽 - 左右边距，
所有子项统一 `size_flags_horizontal = SHRINK_CENTER` 且
**不设 `custom_minimum_size.x` 超过 body 宽**。

具体：
- `_menu_item_width()` 改成"body 可用宽"，不再和卡片宽各自为政
- 所有子项的 `custom_minimum_size.x` 夹到 `min(想要, body_w)`
"""
import io

P = "scripts/ui/menu_panel.gd"
s = io.open(P, encoding="utf-8").read()

# ① 记录 body 实际宽度，供子项参考
s = s.replace(
'''## 菜单项宽度：视口宽的 26%，夹在 [280, 460] 之间。
## 用视口比例而不是卡片宽度，避免上面说的循环依赖。
func _menu_item_width() -> float:
	var vp := _viewport_size()
	return clampf(vp.x * 0.26, 280.0, 460.0)''',
'''## 菜单项宽度 —— **唯一宽度来源**。
##
## 所有子项（按钮 / 下拉行 / 音量行 / 小节标题）的 `custom_minimum_size.x`
## 都从它来，**不允许各自算**。之前 `_combo_row` 用 `*1.25`、`_button` 用 `*1.0`，
## 导致 VBox 的 `size.x` 在两页之间变化（575 ↔ 687），
## 而 `body.position.x` 是按"上一个值"算的 —— 于是切页后菜单整体偏右 48~62px
## （用户连报两次「怎么又跑到右边来了」）。
func _menu_item_width() -> float:
	# 卡片宽 - 左右各 44 逻辑像素的边距；夹一个上下限防极端分辨率
	var card_w: float = 1104.0
	if _card != null and _card.size.x > 0:
		card_w = _card.size.x
	var avail: float = card_w - 88.0 * _s
	return clampf(avail, 280.0, 620.0 * _s)''', 1)

# ② 下拉行/音量行不再乘 1.25（直接用统一的宽）
s = s.replace(
'''	row.custom_minimum_size = Vector2(
		(COMBO_LABEL_W + COMBO_FIELD_W + 18.0) * _s, 46.0 * _s)''',
'''	# ★ 宽度夹到统一值，超了就用统一值
	var row_w: float = minf((COMBO_LABEL_W + COMBO_FIELD_W + 18.0) * _s,
		_menu_item_width())
	row.custom_minimum_size = Vector2(row_w, 46.0 * _s)''', 1)

s = s.replace(
'''	row.custom_minimum_size = Vector2(
		(42.0 + 340.0 + 56.0 + 20.0) * _s, 46.0 * _s)''',
'''	var row_w2: float = minf((42.0 + 340.0 + 56.0 + 20.0) * _s,
		_menu_item_width())
	row.custom_minimum_size = Vector2(row_w2, 46.0 * _s)''', 1)

# ③ body 宽度 = 统一宽度（不再 *1.25）
s = s.replace(
'''	var body_w: float = _menu_item_width() * 1.25
	body_w = minf(body_w, _card.size.x - 40.0 * _s)''',
'''	# ★ body 宽度 == 统一宽度。两者必须**完全相同**，
	#   否则 VBox 的 size 和子项的 custom_minimum_size 打架，居中会偏。
	var body_w: float = _menu_item_width()''', 1)

# ④ 页面标题 / 分隔线也用统一宽度
s = s.replace(
'''	head.custom_minimum_size = Vector2(_menu_item_width() * 1.25, 44.0 * _s)
	_body.add_child(head)
	_body.add_child(UiKit.make_separator(
		_menu_item_width() * 1.25, MtPalette.BORDER))

	# ---------------- 语言 ----------------''',
'''	head.custom_minimum_size = Vector2(_menu_item_width(), 44.0 * _s)
	_body.add_child(head)
	_body.add_child(UiKit.make_separator(
		_menu_item_width(), MtPalette.BORDER))

	# ---------------- 语言 ----------------''', 1)

s = s.replace(
'''	head.custom_minimum_size = Vector2(_menu_item_width() * 1.25, 44.0 * _s)
	_body.add_child(head)
	_body.add_child(UiKit.make_separator(
		_menu_item_width() * 1.25, MtPalette.BORDER))

	if _codex.is_empty():''',
'''	head.custom_minimum_size = Vector2(_menu_item_width(), 44.0 * _s)
	_body.add_child(head)
	_body.add_child(UiKit.make_separator(
		_menu_item_width(), MtPalette.BORDER))

	if _codex.is_empty():''', 1)

s = s.replace(
'''	lb.custom_minimum_size = Vector2(_menu_item_width(), 26.0 * _s)''',
'''	lb.custom_minimum_size = Vector2(_menu_item_width(), 26.0 * _s)''', 1)

io.open(P, "w", encoding="utf-8", newline="").write(s)
print("unified width source")
