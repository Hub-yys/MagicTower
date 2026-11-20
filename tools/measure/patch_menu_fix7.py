"""回退错误的改法：Control 坐标系就是 viewport 尺寸（2400×1350），不能改成窗口尺寸。

## 我上一版错在哪

为了让卡片"居中"，我把 `menu.size` 从 `(2400,1350)` 改成了 `(2099,1181)`：

```gdscript
if disp != size:
    size = disp        # ← 错
    _scrim.size = disp
```

但 Godot 的 `stretch mode = canvas_items` + `aspect = keep` 意味着**所有 Control
都活在 2400×1350 的逻辑坐标系里**，系统再把它整体缩放到 2099×1181 的窗口。
把 `size` 改成 2099 等于"在一个 2400 宽的画布上只画到 2099" ——
右侧 301 逻辑像素没有遮罩，缩放后就是截图里那块露出来的区域。

## 正确的做法

**坐标系保持 2400×1350，一切按它算。** 卡片居中自然就对：
`card.position.x = (2400 - card.size.x) / 2`。

那我之前看到的"偏右"是怎么回事？

`card.pos.x = 648`、`card.size.x = 1104` → 中心 = 1200 = 2400/2 ✓ **本来就是居中的**。

截图看起来偏右，是因为**截图本身**是 2099 宽的窗口画面，
而卡片在 2400 逻辑坐标系里居中后，经过 `keep` 缩放……应该也是居中的。

真正的原因：`_s = 1.5`（按 2400 算的 UI 缩放），
而 `_menu_item_width()` 用 `_viewport_size()` 拿到了 **2099**（窗口尺寸），
于是按钮宽度按 2099 算、位置按 2400 算 —— **两套基准混用**，这才是偏移来源。

## 修法

1. `size` 保持 viewport 逻辑尺寸（2400×1350），**不改成窗口尺寸**
2. `_viewport_size()` 也返回 viewport 逻辑尺寸（与 `size` 一致）
3. `_scrim.size = size`（逻辑尺寸）
4. `card.position = (size - card.size) * 0.5`（逻辑尺寸居中）
"""
import io

P = "scripts/ui/menu_panel.gd"
s = io.open(P, encoding="utf-8").read()

# ① 去掉 _display_size 的错误使用，回到逻辑坐标系
s = s.replace(
'''	# ★ 用**实际显示尺寸**做居中基准（见 `_display_size()` 的说明）
	var disp := _display_size()
	if disp != size:
		# 面板自身尺寸与显示尺寸不一致时，把自己也铺满显示区
		size = disp
	# ★ 遮罩**必须**跟着显示区走。
	#   只改 size 不改 _scrim 的话，右侧和底部会露出游戏画面
	#   （实测 2099 宽的窗口里，遮罩还停在 2400 的旧值上、只盖住一部分）。
	_scrim.position = Vector2.ZERO
	_scrim.size = disp

	# 卡片宽度：夹在 [420, 860]，取显示宽的 46%
	var w: float = clampf(disp.x * 0.46, 420.0 * _s, 860.0 * _s)
	var avail_h: float = minf(disp.y * 0.88, 940.0 * _s)''',
'''	# ★ 坐标系就是 **viewport 逻辑尺寸**（`project.godot` 的 2400×1350）。
	#
	#   不要改成窗口尺寸 —— `stretch mode = canvas_items` 会把整个逻辑画布
	#   等比缩放到窗口，把 Control 的 size 改小只会让画面**只覆盖一部分**
	#   （实测右侧露出 301 逻辑像素的游戏画面）。
	#
	#   `apply_rect()` 已经保证 `size == rect.size == viewport 尺寸`。
	var disp := size

	# 卡片宽度：夹在 [420, 860]，取逻辑宽的 46%
	var w: float = clampf(disp.x * 0.46, 420.0 * _s, 860.0 * _s)
	var avail_h: float = minf(disp.y * 0.88, 940.0 * _s)''', 1)

# ② 遮罩跟着逻辑尺寸
s = s.replace(
'''	_card.size = Vector2(w, h)
	# ★ 上下左右居中（相对**显示区**，不是 viewport 的逻辑尺寸）
	_card.position = (disp - _card.size) * 0.5''',
'''	_card.size = Vector2(w, h)
	# ★ 上下左右居中（逻辑坐标系里居中，缩放后自然也是居中）
	_card.position = (disp - _card.size) * 0.5

	# 遮罩铺满整个逻辑画布
	_scrim.position = Vector2.ZERO
	_scrim.size = disp''', 1)

# ③ _viewport_size 统一返回逻辑尺寸
s = s.replace(
'''func _viewport_size() -> Vector2:
	var p := get_parent()
	while p != null:
		if p is Control:
			return (p as Control).size
		p = p.get_parent()
	return Vector2(1600, 900)''',
'''## 视口逻辑尺寸（`project.godot` 的 2400×1350）。
##
## ⚠️ 不要返回窗口尺寸：`stretch mode = canvas_items` 下，
##    Control 的坐标系是**逻辑画布**，不是窗口像素。两套基准混用会让
##    "按 A 算宽度、按 B 算位置"，菜单就偏了（用户两次报「偏右」）。
func _viewport_size() -> Vector2:
	if size.x > 0 and size.y > 0:
		return size
	var vp := get_viewport()
	if vp != null:
		return vp.get_visible_rect().size
	return Vector2(2400, 1350)''', 1)

io.open(P, "w", encoding="utf-8", newline="").write(s)
print("reverted to logical coordinate system")
