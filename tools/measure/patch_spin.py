# -*- coding: utf-8 -*-
"""第二十六改：拼装时碎片要**转着飞进来**。

## 证据

`docs/cursor_click_timeline.png` 下排 vs 上排，第 0 帧：
- 参考 f0 的四支箭全是**斜的**（中央那支向左歪约 25°，右下刀更明显），
  f3 才摆正 —— 它是「转着飞进来、最后对齐」。
- 我们是正的，只是小一号、往外挪了一点。所以第一帧的"动感"完全不同。

## 改法

`_piece_xform()` 的 ① 段加一项绕**自身质心**的旋转：
`angle = ASSEMBLE_SPIN[i] * (1 - ease(p))`，p 是这一块的拼装进度。
四块给不同的起始角（参考里它们不是同向转的：中央偏左、右下偏右、
左上偏右、底部几乎不转）。

⚠️ 必须绕**质心**转，不能绕原点 —— 绕原点会让碎片在屏幕上划一个大圆弧，
那是"公转"不是"自转"，叠加径向推开之后会飞出格子。
"""
import io

P = "scripts/ui/click_marker.gd"
s = io.open(P, encoding="utf-8").read()

# ---- 常量
old = u"""const ASSEMBLE_DELAY := [0.00, 0.16, 0.30, 0.22]"""
new = u"""const ASSEMBLE_DELAY := [0.00, 0.16, 0.30, 0.22]
## 拼装时每块碎片**起始旋转角**（弧度，0 = 不转）。
##
## 参考 f0（`docs/cursor_click_timeline.png` 上排第 1 格）四支箭全是斜的，
## f3 才摆正 —— 它们是转着飞进来的。角度按参考 f0 的相对朝向粗估：
## 中央箭向左歪、右下刀逆时针、左上刀顺时针、底部几乎不转。
## ⚠️ 旋转必须绕**自身质心**；绕原点会变成公转，碎片直接飞出格子。
const ASSEMBLE_SPIN := [-0.42, 0.55, -0.48, 0.12]"""
assert old in s, "DELAY"
s = s.replace(old, new, 1)

# ---- 变换本体
old_x = u"""	# ① 拼装期的「弹入 + 推开」（只在最初 0.07 秒有意义）
	if absf(sc - 1.0) > 0.0001 or absf(off) > 0.0001:
		var c := Vector2.ZERO
		for p in poly:
			c += p
		c /= float(maxi(1, poly.size()))
		var dir := (c - CONVERGE)
		if dir.length() < 0.001:
			dir = Vector2(0, -1)
		dir = dir.normalized()
		var shift := dir * off
		var tmp := PackedVector2Array()
		for p in pts:
			tmp.append((p - c) * sc + c + shift)
		out = tmp"""
new_x = u"""	# ① 拼装期的「弹入 + 自转 + 推开」（只在最初 0.07 秒有意义）
	var spin := 0.0
	var pp := _piece_progress(i)
	if pp < 1.0 and i >= 0 and i < ASSEMBLE_SPIN.size():
		spin = float(ASSEMBLE_SPIN[i]) * (1.0 - _ease_out_back(pp))
	if absf(sc - 1.0) > 0.0001 or absf(off) > 0.0001 or absf(spin) > 0.0005:
		var c := Vector2.ZERO
		for p in poly:
			c += p
		c /= float(maxi(1, poly.size()))
		var dir := (c - CONVERGE)
		if dir.length() < 0.001:
			dir = Vector2(0, -1)
		dir = dir.normalized()
		var shift := dir * off
		# 绕**质心**转：先平移到质心原点、转、再平移回去。
		var rot := Transform2D(spin, Vector2.ZERO)
		var tmp := PackedVector2Array()
		for p in pts:
			var local: Vector2 = (p - c) * sc
			local = rot * local
			tmp.append(local + c + shift)
		out = tmp"""
assert old_x in s, "XFORM"
s = s.replace(old_x, new_x, 1)

io.open(P, "w", encoding="utf-8", newline="").write(s)
print("PATCH_SPIN_OK")
