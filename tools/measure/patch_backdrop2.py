"""调亮菜单背景：光柱更清透、水母更亮、背景不死黑。

## 实测问题

截图里整体偏灰暗：
- 光柱颜色 (0.659,0.941,0.969) 但 alpha 只有 0.05~0.13，**太淡**；
- 背景渐变顶 0.055 → 底 0.024，几乎一样黑；
- 水母 alpha 0.30~0.72 但被 scrim 0.62 又压了一层。
"""
import io

P = "scripts/ui/menu_backdrop.gd"
s = io.open(P, encoding="utf-8").read()

# ① 背景渐变提亮（顶部更亮，营造"上层海水"）
s = s.replace(
'const C_BG_TOP := Color(0.055, 0.145, 0.188)      # 浅一点的深海',
'const C_BG_TOP := Color(0.086, 0.220, 0.278)      # 浅一点的深海（提亮）')
s = s.replace(
'const C_BG_BOT := Color(0.024, 0.070, 0.102)      # 更深的底',
'const C_BG_BOT := Color(0.031, 0.094, 0.129)      # 更深的底（提亮）')

# ② 光柱更亮更宽
s = s.replace('"alpha": randf_range(0.05, 0.13),',
              '"alpha": randf_range(0.10, 0.22),')

# ③ 水母整体提亮
s = s.replace('"alpha": lerpf(0.30, 0.72, 1.0 - depth),',
              '"alpha": lerpf(0.45, 0.90, 1.0 - depth),')

# ④ 浮游光点更亮
s = s.replace('col.a = 0.55 * tw', 'col.a = 0.85 * tw')

# ⑤ 气泡更亮
s = s.replace('"alpha": randf_range(0.18, 0.55),',
              '"alpha": randf_range(0.28, 0.70),')

# ⑥ 水波纹更明显
s = s.replace('"alpha": randf_range(0.03, 0.07),',
              '"alpha": randf_range(0.06, 0.13),')

io.open(P, "w", encoding="utf-8", newline="").write(s)
print("backdrop brightened")

# ⑦ scrim 再降一点，让背景透出来
P2 = "scripts/ui/menu_panel.gd"
s2 = io.open(P2, encoding="utf-8").read()
s2 = s2.replace(
'''	_scrim = UiKit.make_scrim(get_viewport_rect().size, 0.62)''',
'''	# ★ 0.62 → 0.48：背景动效要能透出来，同时游戏画面仍被压暗。
	_scrim = UiKit.make_scrim(get_viewport_rect().size, 0.48)''')
io.open(P2, "w", encoding="utf-8", newline="").write(s2)
print("scrim 0.48")
