"""修「返回太小」+ 卡片底部大片空白。

## 返回太小

`_hint` 创建时用的是 `UiKit.fs(16, 1.0)` —— 传死 `1.0` 当缩放。
实际 `_s` 是 1.5，所以 `fs(16, 1.5) = 24`，但标签一直是 16 号。
`_s` 在 `apply_rect()` 里才确定，创建时还不知道。

**修法**：在 `_relayout()` 里按 `_s` 重设 `_hint` 的字号。

## 卡片底部大片空白

图鉴页只有 10 行列表，而卡片高度被夹到 `size.y * 0.88`（=1038px），
列表下面空了 500px。

**修法**：卡片高度按 `_body` 实测内容高度收，不用视口比例；
只在内容超过可用高度时才滚动/夹取。
"""
import io

P = "scripts/ui/menu_panel.gd"
s = io.open(P, encoding="utf-8").read()

# ① 返回按钮字号随 _s 重设
s = s.replace(
'''	_hint.position = Vector2(0.0, _card.size.y - 44.0 * _s)
	_hint.size = Vector2(_card.size.x, 26.0 * _s)''',
'''	# ★ 「返回」的字号必须在这里按 `_s` 重设。
	#   创建时用的是 `UiKit.fs(16, 1.0)`（那时 `_s` 还没确定），
	#   而实际 `_s` 是 1.5 —— 不重设的话它永远是 16 号小字（用户截图第 4 条）。
	_hint.add_theme_font_size_override("font_size", UiKit.fs(16, _s))
	_hint.position = Vector2(0.0, _card.size.y - 46.0 * _s)
	_hint.size = Vector2(_card.size.x, 28.0 * _s)''', 1)

# ② 卡片高度按内容收
s = s.replace(
'''	var want_h: float = title_h + 28.0 * _s + maxf(body_h, 60.0 * _s) + 48.0 * _s
	var h: float = clampf(want_h, 340.0 * _s, avail_h)''',
'''	# ★ 卡片高度 = 标题区 + 正文实测高度 + 底部返回条。
	#   原来 `want_h` 里的 `title_h` 是写死的 96，且 `maxf(body_h,60)` 会给空页
	#   留 60px 下限 —— 图鉴只有 10 行时，卡片仍被夹到 `avail_h`，底部空一大片。
	var title_used: float = 0.0
	if _title_row != null and _title_row.visible:
		title_used = 26.0 * _s + 76.0 * _s + 20.0 * _s
	else:
		title_used = 24.0 * _s
	var want_h: float = title_used + body_h + 62.0 * _s
	var h: float = clampf(want_h, 280.0 * _s, avail_h)''', 1)

# ③ 去掉 title_h 变量（避免未使用告警）
s = s.replace(
'''	# 高度按内容收（标题行 + 正文 + 提示）
	var title_h: float = 96.0 * _s
	var body_h: float = 0.0''',
'''	# 高度按内容收（标题行 + 正文 + 提示）
	var body_h: float = 0.0''', 1)

io.open(P, "w", encoding="utf-8", newline="").write(s)
print("fixed: hint font + card height by content")
