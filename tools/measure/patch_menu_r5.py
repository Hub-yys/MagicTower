"""修 `_root_box` 的居中：用**实际 size** 而不是期望宽度算位置。

## 现象

设置页整体偏到右下 —— `_root_box.position = (disp - w) * 0.5`，
但 VBox 的实际 `size.x` 可能比传入的 `w` 大（子项更宽），
于是按 `w` 算的位置 + 实际的宽度 = 偏右。

## 修法

1. 只设 `custom_minimum_size`，**不设 `size`**（由 VBox 自己算）
2. 位置在 `resized` 信号里按**实际 size** 重算，或者
   每帧/每次 rebuild 后读一次真实 size
3. 最稳：把 `_root_box` 的锚点设成"水平居中"，用 offset 控制
"""
import io

P = "scripts/ui/menu_panel.gd"
s = io.open(P, encoding="utf-8").read()

old = '''	# 让 VBox 按内容收窄（宽度取统一值，高度由内容决定）
	var w := _menu_item_width()
	_root_box.custom_minimum_size = Vector2(w, 0)
	_root_box.size = Vector2(w, 0)      # 先清零高度，强制重新算

	# 强制容器排序一次，拿到真实高度
	_root_box.queue_sort()
	var h := _root_box.get_combined_minimum_size().y

	# ★ 整体居中
	_root_box.size = Vector2(w, h)
	_root_box.position = Vector2((disp.x - w) * 0.5, (disp.y - h) * 0.5)'''

new = '''	# 让 VBox 按内容收（只设最小宽度，**不设 size** —— VBox 会自己算）
	var w := _menu_item_width()
	_root_box.custom_minimum_size = Vector2(w, 0)
	_root_box.queue_sort()

	# ★ 用**实际**最小尺寸居中，而不是传入的期望宽度。
	#   子项可能比 `w` 宽（例如标题行 logo+文字），
	#   按 `w` 算位置、按实际宽度绘制 → 整体偏右（实测偏 500px+）。
	var real := _root_box.get_combined_minimum_size()
	var rw: float = maxf(real.x, w)
	var rh: float = real.y

	_root_box.size = Vector2(rw, rh)
	_root_box.position = Vector2((disp.x - rw) * 0.5, (disp.y - rh) * 0.5)'''

assert old in s, "ANCHOR"
s = s.replace(old, new, 1)

io.open(P, "w", encoding="utf-8", newline="").write(s)
print("centered by real size")
