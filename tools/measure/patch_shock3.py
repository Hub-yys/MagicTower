# -*- coding: utf-8 -*-
"""第二十改：环的**带宽 / 辉光 / 饱和度 / 半径**四项按实测重排。

## 现在的样子 vs 参考（并排图 `_ringcmp.png`）

| 项 | 参考 a026/a027 | 我们 cyc0/cyc1 | 差 |
|---|---|---|---|
| 半径（screen px） | 84×0.9375 = **78.8** | 65.7 | 小 17% |
| 线宽 FWHM | 10~18 crop px ≈ 9~16 node | ~6.6（三层硬边界） | 细一半 |
| 亮度剖面 | 背景 90 → 峰 155 → 回落（**连续**） | 硬边三段（0.30/1.00/0.30） | 没有辉光 |
| 颜色 | 峰 (180,255,133)、体 (134,212,89) | 偏黄发白，整体被 alpha 冲淡 | 不饱和 |

## 改法

1. `SHOCK_R_START 64 → 74`、`SHOCK_R_END 20 → 24`（按 84×0.9375÷1.1157 反解）
2. 线宽不再用「三层 + 硬分界」，改成 **按高斯剖面切 N 条窄环带**：
   每条环带的 alpha = `exp(-(2.4·t)²)`，t∈[-1,1]。这样剖面天然是
   背景→缓升→峰→缓降→背景，与实测的径向剖面同形。
3. 颜色换成更饱和的 (150,255,90)，中带 alpha 用满。
"""
import io
import re

P = "scripts/ui/click_marker.gd"
s = io.open(P, encoding="utf-8").read()

# ---- 常量
old = u"""const SHOCK_R_START := 64.0"""
new = u"""const SHOCK_R_START := 74.0"""
assert old in s, "R_START"
s = s.replace(old, new, 1)
s = s.replace(u"const SHOCK_R_END := 20.0", u"const SHOCK_R_END := 24.0", 1)
s = s.replace(
    u"const SHOCK_WIDTH := 6.0",
    u"const SHOCK_WIDTH := 7.0", 1)
s = s.replace(
    u"const SHOCK_COLOR := Color(0.8196, 0.9686, 0.5098)   ## = (209,247,130) 参考环中位/峰之间",
    u"const SHOCK_COLOR := Color(0.5882, 1.0, 0.3529)   ## = (150,255,90) 饱和绿（参考峰 180,255,133）", 1)

# ---- 三层数组 → 高斯剖面参数
old_bands = u"""const SHOCK_BANDS := [-1.00, -0.35, 0.35, 1.00]  ## 三层的分界（×SHOCK_WIDTH）"""
new_bands = u"""## 环带沿半径切几条（高斯剖面按条采样）。
##
## ★ 原来是「三层 + 硬分界（-1.00/-0.35/0.35/1.00，alpha 0.34/1.00/0.34）」，
##   画出来是**一根有硬边的细线**；而参考的径向剖面是连续的
##   「背景 90 → r=42 起升 → r=46~48 峰 157 → r=58 回落 ⇒ 背景」，
##   也就是一条**有辉光的软带**。条数太少就只能是折线，取 9 条（≈1.6px 一条）。
const SHOCK_BANDS_N := 9
## 高斯剖面的陡度：alpha(t) = exp(-(K·t)²)，t∈[-1,1] 是归一化的横向位置。
## K=2.4 ⇒ t=1 处 alpha=exp(-5.8)=0.003（边缘彻底消失），t=0.5 处 0.24。
const SHOCK_GLOW_K := 2.4"""
assert old_bands in s, "BANDS"
s = s.replace(old_bands, new_bands, 1)

old_bw = u"""## 三层的不透明度：**中带 1.00 直接铺色**，两侧软边收边。
##
## ⚠️ 原来三层都是半透明（0.34 / 1.00 / 0.34）且互相叠在同一圈上，
##   中带自己也吃了两次 alpha 混合，整圈被压到 G≈165；参考同位置 209。
##   现在中带 `alpha=1.0` 的 `SHOCK_COLOR` 原样落在屏幕上。
const SHOCK_BAND_ALPHA := [0.30, 1.00, 0.30]
const SHOCK_BAND_WIDTH := [0.55, 0.85, 0.55]"""
new_bw = u""""""
assert old_bw in s, "BANDW"
s = s.replace(old_bw, new_bw, 1)

# ---- 绘制主体
old_draw = u"""	var total := float(SHOCK_SEGS)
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
new_draw = u"""	var total := float(SHOCK_SEGS)
	# 环画在 node-local 坐标里，外面还会乘一次 `scale`（含弹入 pop）。
	# 参考里环**一出现就是最大**（a026 84px 是三个脉冲里最大的），
	# 所以这里把 pop 除回去，别让环跟着标记一起"从小弹到 大"。
	var pop_comp := 1.0
	if _base_scale > 0.0001:
		pop_comp = clampf(_base_scale / maxf(0.0001, scale.x), 1.0, 3.0)
	var rx := r * pop_comp
	var ry := rx * SHOCK_ASPECT
	# ★ 按高斯剖面切成 SHOCK_BANDS_N 条同心环带。
	#
	#   每条的 alpha = env · exp(-(K·t)²)，t 是该条在 [-1,1] 里的中心位置。
	#   逐条叠加后，径向剖面就是「缓升 → 峰 → 缓降」，与参考实测的
	#   「背景 90 → 42 起升 → 46~48 峰 157 → 58 回落」同形。
	#   ⚠️ 不要把相邻两带的 alpha 相加再一次性画 —— 那会把峰顶削平（alpha 被 clamp 到 1）。
	var nb := SHOCK_BANDS_N
	for band in range(nb):
		var t0: float = -1.0 + 2.0 * float(band) / float(nb)
		var t1: float = -1.0 + 2.0 * float(band + 1) / float(nb)
		var tm: float = (t0 + t1) * 0.5
		var a_band: float = env * exp(-pow(SHOCK_GLOW_K * tm, 2.0))
		if a_band <= 0.006:
			continue
		var c := Color(SHOCK_COLOR.r, SHOCK_COLOR.g, SHOCK_COLOR.b, clampf(a_band, 0.0, 1.0))
		var r0x: float = rx + SHOCK_WIDTH * t0
		var r0y: float = ry + SHOCK_WIDTH * t0 * SHOCK_ASPECT
		var r1x: float = rx + SHOCK_WIDTH * t1
		var r1y: float = ry + SHOCK_WIDTH * t1 * SHOCK_ASPECT
		for si in range(SHOCK_SEGS):
			var a0 := TAU * float(si) / total
			var a1 := TAU * float(si + 1) / total
			var quad := PackedVector2Array([
				Vector2(cos(a0) * r0x, sin(a0) * r0y),
				Vector2(cos(a0) * r1x, sin(a0) * r1y),
				Vector2(cos(a1) * r1x, sin(a1) * r1y),
				Vector2(cos(a1) * r0x, sin(a1) * r0y),
			])
			draw_colored_polygon(quad, c)"""
assert old_draw in s, "DRAW"
s = s.replace(old_draw, new_draw, 1)

io.open(P, "w", encoding="utf-8", newline="").write(s)
print("PATCH_SHOCK3_OK")
