# -*- coding: utf-8 -*-
"""第二十二改：环的剖面从「高斯」改成「平台 + 陡边」。

## 现在的差距（并排图 `_ringcmp.png` 下排 vs 上排）

半径已经对上了（参考 a026 环心 71 ref px × 0.9375 = 66.6 our px，实测我们 68）。
差的是**糊**：我们的环是一条又宽又软的光晕，参考是「一圈比较实的亮带 + 薄薄一层外辉」。

数值上也看得见：我们 r=55..79 全是 G≈175~195 的一片（宽 24px 都在半亮以上），
参考 r=59..83 里，只有 r=62..74 那段是亮芯（G 153~161），两端迅速掉到 130 以下。

⇒ 高斯（`exp(-(K·t)²)`）在中心是尖峰、两侧拖尾太长。
改成 `exp(-(K·t)^4)`：中心一段接近 1（平台），到 |t|>0.6 才陡降，
正是「实心带 + 薄辉光」的形状。
"""
import io

P = "scripts/ui/click_marker.gd"
s = io.open(P, encoding="utf-8").read()

old = u"""## 高斯剖面的陡度：alpha(t) = exp(-(K·t)²)，t∈[-1,1] 是归一化的横向位置。
## K=2.4 ⇒ t=1 处 alpha=exp(-5.8)=0.003（边缘彻底消失），t=0.5 处 0.24。
const SHOCK_GLOW_K := 2.4"""
new = u"""## 环带剖面：alpha(t) = exp(-(K·t)^4)，t∈[-1,1] 是归一化的横向位置。
##
## ★ 原来是 `exp(-(K·t)²)`（高斯）。高斯在中心是尖峰、两侧拖尾极长，
##   画出来是「一条又宽又软的光晕」；而参考是**实心带 + 薄辉光**：
##   实测 a026 在 r=62..74 一段 G 稳定在 153~161，两端才迅速掉到 130 以下。
##   四次幂给出平台（|t|<0.6 时 alpha>0.66）+ 陡边（|t|=0.9 时 0.09），正是那个形状。
## K=1.7 ⇒ t=0.6 处 0.71、t=0.8 处 0.12、t=1.0 处 0.001。
const SHOCK_GLOW_K := 1.7"""
assert old in s, "K"
s = s.replace(old, new, 1)

old2 = u"""		var a_band: float = env * exp(-pow(SHOCK_GLOW_K * tm, 2.0))"""
new2 = u"""		var a_band: float = env * exp(-pow(SHOCK_GLOW_K * tm, 4.0))"""
assert old2 in s, "POW"
s = s.replace(old2, new2, 1)

s = s.replace(u"const SHOCK_WIDTH := 11.0", u"const SHOCK_WIDTH := 10.0", 1)
s = s.replace(
    u"const SHOCK_BANDS_N := 9",
    u"const SHOCK_BANDS_N := 11", 1)

io.open(P, "w", encoding="utf-8", newline="").write(s)
print("PATCH_SHOCK5_OK")
