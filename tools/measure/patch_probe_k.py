# -*- coding: utf-8 -*-
"""把 verify_cursor.gd 的 K3 / K5 / K9 三条改成**实测口径**。

三条都是第十八改之前写的（那时 `SHOCK_ALPHA=0`，环从来没被画出来过），
它们守的是"环不存在时的假设"，现在必须跟着事实走：

## K3 「拼装进行中不出冲击波」→ 改成「环从点击那一刻就出现」
原来的依据：参考 f04~f07 全在拼装，第一次环在 f08。
79 帧全时间轴重测（`docs/RING_MEASURED.md`）：**点击（f0）的同一帧环就在**，
而且 f0 的环还是最大的（84px）。拼装（四支碎片飞入）和环是**同时开始**的，
不是先后关系。原来那条断言守着的是一个从未发生过的顺序。

## K5 「环半径递减」→ 保留，但采样窗口要跟着新起点走
采样起点原来是 `POP_DUR + ASSEMBLE_PERIOD`（= 0.125），现在环从 `POP_DUR` 开始，
晚取 0.07s 就把整个存活窗口跳过去了（只剩 2 个采样点）。

## K9 「环只是一段弧」→ 改成「完整一圈」
原来量出"只有 140°"，是因为**用窗口中心当圆心**；环心偏 (10,25)，
半径一偏大半圈就落到容差带外。用拟合圆心后覆盖是 **36/36、36/36、36/36**。
"""
import io

P = "tools/verify_cursor.gd"
s = io.open(P, encoding="utf-8").read()

# ---------------------------------------------------------------- K3
old_k3 = u"""	# K3：拼装期**不许**出环。参考里 f04~f07 全在拼装，第一次环在 f08。
	#
	# ⚠️ 采样点不能随手取一个 0.10 —— 那时标记还在 `POP_DUR` 的弹入里，
	#   `assemble_phase()` 本来就是 0（还没开始拼），断言「0 < assemble < 1」
	#   会假红。正确做法是**扫一遍时间轴**，凡落在「拼装真在进行」的采样点
	#   都必须没有环。
	var wpos: Vector2 = board.global_position + board.cell_center_px(
		board.player_cell()) * float(board.view_scale)
	marker.show_at(wpos, float(board.view_scale))
	var old_t := float(marker.get("_t"))
	var mid_count := 0
	var mid_bad := 0
	var t := 0.02
	while t < 0.62:
		marker.set("_t", t)
		marker.call("_apply_transform")
		var ap: float = float(marker.call("assemble_phase"))
		if ap > 0.001 and ap < 0.999:
			mid_count += 1
			if bool(marker.call("shock_active")):
				mid_bad += 1
		t += 0.02
	_ok(mid_count >= 3 and mid_bad == 0,
		"K3 拼装进行中不出冲击波（扫过的拼装采样点里没有任何一次 shock_active）",
		"拼装采样点=%d 其中有环=%d" % [mid_count, mid_bad])"""
new_k3 = u"""	# K3：环**从点击那一刻就出现**，不是等拼装跑完。
	#
	# ★ 第十八改改写了这条。原来写的是「拼装中不许出环」，依据是
	#   「参考 f04~f07 全在拼装，第一次环在 f08」—— 而那是**只在 a029~a033
	#   附近扫过一眼**得出的顺序。79 帧全时间轴（`tools/measure/lifecycle.py`）
	#   的真实顺序是：点击的同一帧（f0）环就在，而且 f0 的环是三个脉冲里最大的
	#   （84px）。碎片飞入和环展开是**同时**发生的两件事，没有先后。
	#   `SHOCK_ALPHA` 那时是 0（环根本没画），所以这条断言从来没被真实数据考验过。
	var wpos: Vector2 = board.global_position + board.cell_center_px(
		board.player_cell()) * float(board.view_scale)
	marker.show_at(wpos, float(board.view_scale))
	var old_t := float(marker.get("_t"))
	# 点击瞬间（`POP_DUR` 之后一点点）就必须有环
	marker.set("_t", pop_dur0 + 0.004)
	marker.call("_apply_transform")
	var ring_at_click := bool(marker.call("shock_active"))
	var r_at_click := float(marker.call("shock_radius"))
	# 而拼装**还在进行**：这一帧的 assemble_phase 应该 < 1
	var ap_at_click := float(marker.call("assemble_phase"))
	_ok(ring_at_click and ap_at_click < 0.999,
		"K3 环与拼装**同时**开始（点击瞬间就有环，此时拼装尚未结束）",
		"shock_active=%s r=%.1f assemble_phase=%.3f"
			% [str(ring_at_click), r_at_click, ap_at_click])"""
assert old_k3 in s, "K3"
s = s.replace(old_k3, new_k3, 1)

# pop_dur0 需要在用之前定义 —— 它现在在 K5 里才读，挪到 K1 前面
old_k1 = u"""	# K1：冲击波周期来自实测 8 帧 @30fps ≈ 0.267s。给一个能容错的区间，"""
new_k1 = u"""	# ⚠️ `POP_DUR` 必须**在 K3 之前**读出来：K3 现在要按「点击瞬间」取采样点，
	#   而原来是 K5 才读。常量在源码里的位置不重要，读的顺序很重要。
	var pop_dur0 := _source_float("POP_DUR")
	if pop_dur0 < 0.0:
		pop_dur0 = 0.055

	# K1：冲击波周期来自实测 8 帧 @30fps ≈ 0.267s。给一个能容错的区间，"""
assert old_k1 in s, "K1ANCHOR"
s = s.replace(old_k1, new_k1, 1)

# ---------------------------------------------------------------- K5
old_k5 = u"""	var pop_dur := _source_float("POP_DUR")
	var asm_period := _source_float("ASSEMBLE_PERIOD")
	if pop_dur < 0.0 or asm_period < 0.0:
		pop_dur = 0.055
		asm_period = 0.070
	var assemble_end: float = pop_dur + asm_period   # 环第一次出现的时间
	var first_shock: float = assemble_end"""
new_k5 = u"""	var pop_dur := pop_dur0
	# ★ 第十八改：环的起点是 `POP_DUR`（点击瞬间），不是 `POP_DUR + ASSEMBLE_PERIOD`。
	#   沿用旧起点会把整个存活窗口（0.10s）跳过去，采样只剩两点。
	var first_shock: float = pop_dur"""
assert old_k5 in s, "K5"
s = s.replace(old_k5, new_k5, 1)

# ---------------------------------------------------------------- K9
old_k9 = u"""	# K9：**环是一段弧，不是整整一圈**。
	# 这条是「跟视频对比」逼出来的：我一开始画的是均匀完整圆环，玩家看到的
	# 就是"一个 UI 圆圈" —— 正是用户 m16576 要求删掉的东西。
	# 把参考冲击波帧按 24 个角度桶统计，直方图
	# [0,1,0,0,0,0,0,0,10,78,93,71,55,67,92,114,52,0,0,0,0,0,0,0] ——
	# **只有第 8~16 桶有像素**，约 120°~140°，其余 240° 是空的（cv=1.445）。
	var arc_frac := arc_len / TAU if arc_len > 0.0 else 1.0
	_ok(arc_len > 0.0 and arc_frac > 0.15 and arc_frac < 0.70,
		"K9 冲击环只是一段弧（弧长占整圈 0.15~0.70，整圈就成了 UI 圆圈）",
		"SHOCK_ARC_LEN=%.2f 占整圈 %.2f（实测可见段约 150°~165°，参考 135°~165°）"
			% [arc_len, arc_frac])"""
new_k9 = u"""	# K9：环是**完整一圈**（椭圆），不是一段弧。
	#
	# ★ 第十八改改写了这条。原来写的是「只是一段弧（0.15~0.70 圈）」，
	#   依据是一个"只有第 8~16 桶有像素"的角度直方图 —— 而那个直方图
	#   **是用窗口中心当圆心的**。环心实测偏 (10,25)，半径一偏，大半圈
	#   就落到容差带外面，统计出来自然"只有 140°"。
	#   换成拟合圆心后（`tools/measure/ring_hough.py`），a026/a027/a034 的
	#   角度覆盖是 **36/36、36/36、36/36** —— 完整一圈。
	#
	#   「完整一圈」与用户 m16576「去掉那个圆圈」不冲突：那次删的是**常驻**
	#   静态圆圈（瞄准镜式死环，永远亮着）；这里是 0.1 秒的脉冲，
	#   扫过时本体略微压暗，之后彻底消失。区别不在形状，在**它会不会一直停在那里**。
	#   K2（环只占周期一小半 < 0.5）守的正是这一点，仍然有效。
	var arc_frac := arc_len / TAU if arc_len > 0.0 else 1.0
	_ok(arc_len > 0.0 and arc_frac > 0.92,
		"K9 冲击环是完整一圈的椭圆（弧长 ≥0.92 圈；实测覆盖 36/36 扇区）",
		"SHOCK_ARC_LEN=%.2f 占整圈 %.2f" % [arc_len, arc_frac])

	# K10：环是**椭圆**，不是正圆 —— 参考三帧 rx/ry 分别 1.29/1.30/1.30，
	# 因为它是贴地画的圈，被透视压扁了。画成正圆会立刻显得"不是一个世界的东西"。
	var aspect := _source_float("SHOCK_ASPECT")
	_ok(aspect > 0.60 and aspect < 0.90,
		"K10 环是透视压扁的椭圆（SHOCK_ASPECT 在 0.60~0.90）",
		"SHOCK_ASPECT=%.2f（参考 1/1.30 ≈ 0.77）" % aspect)

	# K11：环必须**真的可见**。`SHOCK_ALPHA` 曾经是 0.00 并被注释成
	# 「参考在稳定期没有那道大弧」—— 于是环一次都没被画出来过，而所有形状探针照样全绿。
	# 这条钉住"它至少得画得出来"。
	var shock_alpha := _source_float("SHOCK_ALPHA")
	_ok(shock_alpha > 0.20,
		"K11 环有可见的不透明度（SHOCK_ALPHA > 0.20，=0 等于从不画它）",
		"SHOCK_ALPHA=%.2f" % shock_alpha)"""
assert old_k9 in s, "K9"
s = s.replace(old_k9, new_k9, 1)

# MIN_ASSERTIONS: 95 → 97（新增 K10/K11）
s = s.replace(u"const MIN_ASSERTIONS := 95", u"const MIN_ASSERTIONS := 97", 1)

io.open(P, "w", encoding="utf-8", newline="").write(s)
print("PROBE_PATCH_OK")
