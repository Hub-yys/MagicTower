# -*- coding: utf-8 -*-
"""第二十一改：环「刚出现时是看不见的」——包络写错了。

## 铁证

`_draw_shock()` 里 `env = sin(PI * k) * SHOCK_ALPHA`。k 从 0 走到 1，
所以 **k=0（环刚出现）和 k=1（环收回）时 env 都是 0**。

我们 cyc0 的实测径向剖面（2400 宽截图，圆心 1194,706）：

    r=56  mean(79,165,81)   r=59  mean(66,140,84)   r=62  mean(65,135,86)

参考 a026（同一时刻）的剖面：

    r=59  mean(97,149,78)   r=65  mean(100,151,84)  r=71  mean(103,155,84)
    r=77  mean(105,161,83)  r=80  mean(104,161,80)  r=83  mean(97,144,81)

参考的环从 r=59 一直铺到 r=83（**24px 宽**），全程 mean G 144~161；
我们只有 r=56~62 一条（6px），且 G 只有 135~165 就掉下去 —— 因为外圈的
高斯尾巴 alpha 只有 0.03，压到地砖上根本看不出来。

## 三处改

1. **包络**：`sin(πk)` → `1 - 0.25k`。环一出现就是最亮，收回时才略淡。
   参考三帧峰值 G：a026 237 → a027 222 → a028 212，本来就是"略降"而不是"过零"。
2. **线宽**：`SHOCK_WIDTH 7.0 → 11.0`（node-local）。24 screen px ÷ 1.116 ≈ 21.5
   总宽 ⇒ 半宽 10.7。
3. **颜色**：`(150,255,90)` → `(160,235,120)`。参考环芯实测 (157,222,130)，
   不是本体那种饱和绿，也不是纯白 —— G 明显低于 255。
"""
import io

P = "scripts/ui/click_marker.gd"
s = io.open(P, encoding="utf-8").read()

old = u"""	var k := clampf(_shock_phase() / SHOCK_FRAC, 0.0, 1.0)
	var env: float = sin(PI * k) * SHOCK_ALPHA
	if env <= 0.01:
		return"""
new = u"""	var k := clampf(_shock_phase() / SHOCK_FRAC, 0.0, 1.0)
	# ★ 环**一出现就是最亮**，收回时才略淡。
	#
	#   原来写的是 `sin(PI * k)`，k=0 与 k=1 两端都是 0 —— 于是环在它最该被看见的
	#   那一帧（刚出现、最大）alpha 恰好是 0，整个生命周期里只有中段隐约可见。
	#   实测证据：我们的径向剖面在 r=56~62 一带 G 只有 135~165 就掉下去，
	#   而参考 a026 从 r=59 铺到 r=83、全程 144~161。
	#   参考三帧峰值 G 是 237 → 222 → 212，本来就是"略降"，不是"过零"。
	var env: float = SHOCK_ALPHA * (1.0 - 0.25 * k)
	if env <= 0.01:
		return"""
assert old in s, "ENV"
s = s.replace(old, new, 1)

s = s.replace(u"const SHOCK_WIDTH := 7.0",
              u"const SHOCK_WIDTH := 11.0", 1)
s = s.replace(
    u"const SHOCK_COLOR := Color(0.5882, 1.0, 0.3529)   ## = (150,255,90) 饱和绿（参考峰 180,255,133）",
    u"const SHOCK_COLOR := Color(0.6275, 0.9216, 0.4706)   ## = (160,235,120) 参考环芯实测 (157,222,130)", 1)

# 宽度注释同步
s = s.replace(
    u"## 环带的**半**宽（node-local）。径向剖面实测 FWHM 10~16，取半宽 6。",
    u"## 环带的**半**宽（node-local）。参考 a026 的环从 r=59 铺到 r=83（24 screen px），\n"
    u"## ÷view_scale 1.116 ≈ 21.5 总宽 ⇒ 半宽 10.7。高斯剖面的尾巴也在这之内。", 1)

io.open(P, "w", encoding="utf-8", newline="").write(s)
print("PATCH_SHOCK4_OK")
