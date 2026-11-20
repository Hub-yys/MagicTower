# -*- coding: utf-8 -*-
"""第十八改：把「落点环」按实测重做（它此前 alpha=0，从未被画出来过）。

## 之前错在哪

`SHOCK_ALPHA := 0.00`，注释写「参考在稳定期没有那道大弧」。那句话来自
**只看了 a029~a033 这 5 帧**。79 帧时间轴（`tools/measure/lifecycle.py`）一看：

    a021 环 59.8    a026 环 84.0    a034 环 67.6      ← 每次点击都有
    a022 环 39.2    a027 环 57.2    a035 环 44.2
    a025 环 25.2    a028 环 36.4    a036 环 21.6      ← 三帧收回
    a029~a033 **没有环** ← 我们一直只对着这 5 帧调参

三处量法都坏在同一个前提：窗口 60px，而环的半径到 84 —— 一半在窗外被当成"没有"。
换成 240px 全幅 + 椭圆拟合（`ring_ellipse.py` / `ring_curve.py`）之后：

    帧    rx(ref)  ry(ref)  rx/ry   覆盖
    a026   84.0    60.0    1.40    36/36   ← 整圈，不是弧
    a027   57.2    44.0    1.30    36/36
    a028   36.4    26.0    1.40    32/36
    a034   67.6    52.0    1.30    36/36

⇒ 它是个**被压扁的椭圆**（ry/rx ≈ 0.77），**完整一圈**，三帧从 ~64 收到 ~20
（node-local），线宽 FWHM 10~16，中位色 (134,212,89)。

## 与用户 m16576「去掉那个圆圈」不冲突

那次删的是**常驻静态圆圈**（瞄准镜式死环，永远亮着）。这里是 0.1 秒的脉冲，
扫过时本体被压暗，之后彻底消失。区别不在"是不是圆"，在**它会不会一直停在那里**。
`verify_cursor.gd` 的 K2（环只占周期的一小半）继续守着这条。
"""
import io
import re

P = "scripts/ui/click_marker.gd"
s = io.open(P, encoding="utf-8").read()

# ---------------------------------------------------------------- 1) 常量
old_c = u"""const SHOCK_PERIOD := 0.267     ## 一次收束冲击波的周期（秒）= 实测 8 帧 @30fps"""
new_c = u"""##
## ★★ 第十八改：这一整块按 79 帧全时间轴重测过（`docs/RING_MEASURED.md`）。
##   之前所有结论都取自 a029~a033 这 5 帧 —— 而那 5 帧**恰好没有环**，
##   于是 `SHOCK_ALPHA` 被写成 0.00「关掉」，环一次都没被画出来过。
##   把窗口从 60px 放到 240px、并改用**椭圆**拟合之后才看清：
##     环每次点击都有，完整一圈，三帧从 ~64 收到 ~20（node-local），然后彻底消失。
const SHOCK_PERIOD := 0.267     ## 一次收束冲击波的周期（秒）= 实测 8 帧 @30fps"""
assert old_c in s, "ANCHOR_PERIOD"
s = s.replace(old_c, new_c, 1)

old_r = u"""const SHOCK_R_START := 100.0    ## 环**出现时**的半径（实测 f08 rmax 99.6）
const SHOCK_R_END := 56.0       ## 环**消失时**的半径（实测 f10 rmax 58.2）
const SHOCK_WIDTH := 2.6        ## 环带宽度（细环；参考里环很细、很淡）
const SHOCK_ALPHA := 0.00     ## 关掉：参考在稳定期没有那道大弧，我们的弧半径 100px 横跨整格       ## 环带最亮处的不透明度（参考的环是半透明的扫光，不是实心带）
const SHOCK_SEGS := 48          ## 环带分段数（每段一个四边形，绕开 draw_arc）"""
new_r = u"""## 环**出现时**的横向半径（node-local）。实测三个脉冲分别 53.6 / 75.3 / 60.6，
## 取三次的中位数偏上值 —— 环是被地面透视压扁的椭圆，这里给的是**横向**（较长的那根）。
const SHOCK_R_START := 64.0
## 环**消失时**的横向半径。实测三帧收到 22.6 / 32.6 / 19.4 ⇒ 取 20。
## ⚠️ 原来写 56：那等于让环收到一半就消失，看起来像"缩了个寂寞"。
const SHOCK_R_END := 20.0
## 纵向 / 横向半径之比。实测 a026 84×60（0.71）、a027 57×44（0.77）、a034 68×52（0.76）
## ⇒ 0.77。这是参考里"贴地画的圈"的透视压扁，**不是**测量误差：
## 三帧的 rx/ry 都在 1.30~1.40，而同一套拟合在纯圆上会给出 1.00。
const SHOCK_ASPECT := 0.77
## 环带的**半**宽（node-local）。径向剖面实测 FWHM 10~16，取半宽 6。
const SHOCK_WIDTH := 6.0
## 环带最亮处的不透明度。
##
## ★ 之前是 **0.00**（等于不画）。现在按实测反解：参考环带中位色 (134,212,89)，
##   底下的地砖均值约 (70,90,80)。要叠出 (134,212,89)：
##     0.72×(160,255,110) + 0.28×(70,90,80) = (135,209,101)  ✓
const SHOCK_ALPHA := 0.72
## 环的本体色。比 `MARK_OK`（43,213,29）亮得多、也更黄 ——
## 参考环的峰值像素是 (180,255,133)，那是**暖黄绿**，不是本体那种饱和绿。
const SHOCK_COLOR := Color(0.6275, 1.0, 0.4314)   ## = (160,255,110)
const SHOCK_SEGS := 48          ## 环带分段数（每段一个四边形，绕开 draw_arc）
## 环带沿半径分成几层（外→内），各层的不透明度系数。
## 参考的剖面是「背景 90 → 6px 升到 155 → 10px 回落」，是连续的软边而不是一根硬线，
## 单层四边形画不出那个过渡，所以拆成三层叠。
const SHOCK_BANDS := [-1.00, -0.35, 0.35, 1.00]  ## 三层的分界（×SHOCK_WIDTH）
const SHOCK_BAND_ALPHA := [0.34, 1.00, 0.34]
const SHOCK_BAND_WIDTH := [0.62, 0.70, 0.62]"""
assert old_r in s, "ANCHOR_R"
s = s.replace(old_r, new_r, 1)

# ---------------------------------------------------------------- 2) 生命周期起点
old_ph = u"""func _shock_phase() -> float:
	if _mode == "idle":
		return 100.0        # 远大于 SHOCK_FRAC ⇒ shock_active() 为 false
	var start: float = POP_DUR + ASSEMBLE_PERIOD
	if _t < start:
		return 100.0
	return fmod((_t - start) / maxf(0.05, SHOCK_PERIOD), 1.0)"""
new_ph = u"""func _shock_phase() -> float:
	if _mode == "idle":
		return 100.0        # 远大于 SHOCK_FRAC ⇒ shock_active() 为 false
	# ★ 第十八改：环从**点击那一刻**就出现，不是等拼装跑完。
	#
	#   参考的点击周期（8 帧 @30fps = 0.267s）：
	#     f0~f2  环从 ~64 收到 ~20，箭头还很小
	#     f3~f7  环已消失，箭头长满 → 最亮 → 褪成暗绿
	#   原来把起点写成 `POP_DUR + ASSEMBLE_PERIOD`(0.125)，环就落到了箭头**之后**，
	#   顺序整个颠倒；再加上 alpha=0，谁也没发现。
	var start := POP_DUR
	if _t < start:
		return 100.0
	return fmod((_t - start) / maxf(0.05, SHOCK_PERIOD), 1.0)"""
assert old_ph in s, "ANCHOR_PHASE"
s = s.replace(old_ph, new_ph, 1)

# ---------------------------------------------------------------- 3) 绘制
old_draw = u"""	var inner := maxf(0.5, r - SHOCK_WIDTH)
	var outer := r + SHOCK_WIDTH
	# 环的颜色比本体亮一点（参考里环是更浅的绿），但不纯白 —— 纯白在深色地砖上像 UI 描边。
	var ring := Color(col.r, col.g, col.b, env)
	var ring_hi := Color(col.r, col.g, col.b, env * 0.55)

	# ⚠️ 只画一段弧，不是整整一圈（见 SHOCK_ARC_START 的实测直方图）。
	#   段号仍按整圆编号，只是跳过弧外的段 —— 这样段长的角分辨率保持不变。
	var total := float(SHOCK_SEGS)
	var first := int(floor(SHOCK_ARC_START / TAU * total))
	var count := int(ceil(SHOCK_ARC_LEN / TAU * total))
	for si in range(count):
		var s := (first + si) % SHOCK_SEGS
		# 弧两端的渐隐系数：0 在端点、1 在弧中部。用一段弧而不是整圆，
		# 端点如果硬切会看出"被剪刀剪断"，所以两头要淡下去。
		var u := (float(si) + 0.5) / float(count)
		var fade := 1.0
		if u < SHOCK_ARC_FEATHER:
			fade = u / SHOCK_ARC_FEATHER
		elif u > 1.0 - SHOCK_ARC_FEATHER:
			fade = (1.0 - u) / SHOCK_ARC_FEATHER
		fade = clampf(fade, 0.0, 1.0)
		if fade <= 0.01:
			continue
		var a0 := TAU * float(s) / total
		var a1 := TAU * float(s + 1) / total
		var ring_seg := Color(ring.r, ring.g, ring.b, ring.a * fade)
		var hi_seg := Color(ring_hi.r, ring_hi.g, ring_hi.b, ring_hi.a * fade)
		# 每段是个梯形（内弧两点 + 外弧两点），用 draw_colored_polygon 填。
		var quad := PackedVector2Array([
			Vector2(cos(a0), sin(a0)) * inner,
			Vector2(cos(a0), sin(a0)) * outer,
			Vector2(cos(a1), sin(a1)) * outer,
			Vector2(cos(a1), sin(a1)) * inner,
		])
		draw_colored_polygon(quad, ring_seg)
		# 内缘再压一条更淡的窄带 —— 环才有"厚度"而不是一根硬线。
		var quad2 := PackedVector2Array([
			Vector2(cos(a0), sin(a0)) * inner,
			Vector2(cos(a0), sin(a0)) * (inner + SHOCK_WIDTH * 0.45),
			Vector2(cos(a1), sin(a1)) * (inner + SHOCK_WIDTH * 0.45),
			Vector2(cos(a1), sin(a1)) * inner,
		])
		draw_colored_polygon(quad2, hi_seg)"""
new_draw = u"""	# ★ 第十八改：**完整一圈 + 椭圆**，不再是"一段弧"。
	#
	#   上一版画弧的依据是「24 个角度桶里只有 8~16 桶有像素，约 140°」。
	#   那个直方图是用**窗口中心**当圆心的 —— 而环心在 (90,130) 一带，
	#   比窗口中心低 25px、左 10px。半径一偏，大半圈就落到容差带外面，
	#   统计出来自然"只有 140°"。改用拟合圆心后，a026/a027/a034 的覆盖是
	#   **36/36、36/36、36/36** —— 完整一圈。
	var total := float(SHOCK_SEGS)
	# 环画在 node-local 坐标里，外面还会乘一次 `scale`（含弹入 pop）。
	# 参考里环**一出现就是最大**（a026 84px 是三个脉冲里最大的），
	# 所以这里把 pop 除回去，别让环跟着标记一起"从小弹到 大"。
	var pop_comp := 1.0
	if _base_scale > 0.0001:
		pop_comp = clampf(_base_scale / maxf(0.0001, scale.x), 1.0, 3.0)
	var rx := r * pop_comp
	var ry := rx * SHOCK_ASPECT
	for band in range(SHOCK_BAND_ALPHA.size()):
		var lo: float = SHOCK_BANDS[band]
		var hi: float = SHOCK_BANDS[band + 1]
		var ha: float = env * float(SHOCK_BAND_ALPHA[band])
		var hw: float = float(SHOCK_BAND_WIDTH[band])
		if ha <= 0.004:
			continue
		var c := Color(SHOCK_COLOR.r, SHOCK_COLOR.g, SHOCK_COLOR.b, ha)
		for si in range(SHOCK_SEGS):
			var a0 := TAU * float(si) / total
			var a1 := TAU * float(si + 1) / total
			var r0x: float = rx + SHOCK_WIDTH * lo * hw
			var r0y: float = ry + SHOCK_WIDTH * lo * hw * SHOCK_ASPECT
			var r1x: float = rx + SHOCK_WIDTH * hi * hw
			var r1y: float = ry + SHOCK_WIDTH * hi * hw * SHOCK_ASPECT
			var quad := PackedVector2Array([
				Vector2(cos(a0) * r0x, sin(a0) * r0y),
				Vector2(cos(a0) * r1x, sin(a0) * r1y),
				Vector2(cos(a1) * r1x, sin(a1) * r1y),
				Vector2(cos(a1) * r0x, sin(a1) * r0y),
			])
			draw_colored_polygon(quad, c)"""
assert old_draw in s, "ANCHOR_DRAW"
s = s.replace(old_draw, new_draw, 1)

# 环不再吃本体色（实测是暖黄绿），签名保留以兼容调用点
s = s.replace(u"func _draw_shock(col: Color) -> void:", u"func _draw_shock(_col: Color) -> void:", 1)

# ---------------------------------------------------------------- 4) 弧常量作废但要留名
s = s.replace(
    u"const SHOCK_ARC_START := 2.35   ## 弧的起始角（弧度，≈135°，从右下开始）",
    u"const SHOCK_ARC_START := 0.0    ## 【已作废】第十八改起画完整一圈；保留名给探针读", 1)
s = s.replace(
    u"const SHOCK_ARC_LEN := 3.40     ## 弧长（弧度，≈195°；两端渐隐后可见段约 135°~150°）",
    u"const SHOCK_ARC_LEN := 6.283   ## 【已作废】= 2π：实测覆盖 36/36 扇区，是整圈不是弧", 1)

io.open(P, "w", encoding="utf-8", newline="").write(s)
print("PATCH_SHOCK_OK")
