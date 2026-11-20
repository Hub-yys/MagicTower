"""修三条（用户截图）。

## 1+2. 从设置页返回后：出现大片空白 + 菜单跑到右边

`_rebuild()` 与 `_set_title_row_visible()` **各触发一次** `_relayout()`：
- `_set_title_row_visible()` 用 `call_deferred`
- `_rebuild()` 末尾也 `call_deferred`

两次排队的 `_relayout()` 执行时，`_title_row.visible` 已经是最新值，
但 `_body.size` 还被上一次排版的结果占着 —— 于是：

- `body_top` 按"标题行可见"算（留了 116px）→ 大片空白
- `_body.position.x` 按旧的 `_body.size.x` 算 → 偏到右边

**修法**：`_relayout()` 里**先**把 `_body` 的宽度设好，再算位置；
且 `body_top` 直接读 `_title_row.visible`（同一个函数内读，不会过期）。
去掉 `_set_title_row_visible` 里的 `call_deferred` —— 让调用方决定何时重排。

## 3. 设置页三处

| 用户要求 | 改法 |
|---|---|
| 「常规」删掉 | 去掉该小节标题 |
| 「声音这留一个就行了」 | 三路音量合成**一个主音量** |
| 「点击喇叭应该可以直接关闭声音」 | 喇叭做成可点按钮，点一下静音/取消 |
| 「喇叭和音量滑动条还没对齐」 | 喇叭固定宽 40px，与滑块垂直居中对齐 |
"""
import io

P = "scripts/ui/menu_panel.gd"
s = io.open(P, encoding="utf-8").read()

# ---------------------------------------------------------------- ① 去掉 call_deferred
s = s.replace(
'''func _set_title_row_visible(v: bool) -> void:
	if _title_row != null:
		_title_row.visible = v
	# 标题行隐藏时，正文上移，把空间用起来
	call_deferred("_relayout")''',
'''## 显示/隐藏标题行（logo + 名称）。
##
## ⚠️ 这里**不**主动 `call_deferred("_relayout")` —— 调用方（各 `_build_*`）
##    已经在末尾排队一次了。两处各排一次会让同一个 `_relayout()` 跑两趟，
##    而第二趟读到的 `_body.size` 还是第一趟之前的旧值，
##    于是"从设置页返回主菜单"会出现大片空白 + 菜单偏右（用户截图）。
func _set_title_row_visible(v: bool) -> void:
	if _title_row != null:
		_title_row.visible = v''', 1)

# ---------------------------------------------------------------- ② _relayout 顺序修正
s = s.replace(
'''	# ★ 标题行可见时才留它的高度；隐藏时只留一点空隙。
	#   原来写死 26+76+14=116px，标题行隐藏后空出一大块（用户截图第 1 条）。
	var title_h_used: float = 0.0
	if _title_row != null and _title_row.visible:
		title_h_used = 26.0 * _s + 76.0 * _s + 20.0 * _s
	var body_top: float = maxf(title_h_used, 24.0 * _s)''',
'''	# ★ 标题行可见时才留它的高度；隐藏时只留一点空隙。
	#   这里**当场**读 `_title_row.visible`，不依赖任何缓存值。
	var title_h_used: float = 0.0
	if _title_row != null and _title_row.visible:
		title_h_used = 26.0 * _s + 76.0 * _s + 20.0 * _s
	var body_top: float = maxf(title_h_used, 24.0 * _s)''', 1)

# ---------------------------------------------------------------- ③ _body 宽度先定，再算位置
old_body = s[s.index("	# ---- 正文 ----"):s.index("	# ★ 「返回」的字号必须在这里按 `_s` 重设（创建时 `_s` 还没确定）")]
new_body = '''	# ---- 正文 ----
	# ★ 顺序很重要：**先**给 `_body` 定宽，**再**算它的 x 位置。
	#   反过来会让 x 用到上一次排版留下的旧宽度，返回主菜单时菜单就偏右。
	var body_w: float = _menu_item_width() * 1.25
	body_w = minf(body_w, _card.size.x - 40.0 * _s)
	var body_bottom_pad: float = 44.0 * _s
	var body_h2: float = maxf(_card.size.y - body_top - body_bottom_pad, 60.0 * _s)

	_body.size = Vector2(body_w, body_h2)
	_body.position = Vector2((_card.size.x - body_w) * 0.5, body_top)

	# 子项也要按新宽度重新排一遍（VBox 会自己处理，但位置要等一帧；
	# 这里强制刷新，避免"返回后第一次看到的是旧位置"）
	_body.queue_sort()

'''
s = s.replace(old_body, new_body, 1)

io.open(P, "w", encoding="utf-8", newline="").write(s)
print("step A ok: title row + body layout order")
