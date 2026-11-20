"""按用户五条反馈重做菜单。

## 用户五条

1. **「为什么点进去一个菜单后，这个间距变得这么大了？」**
   → 标题行隐藏后留下的空白没有被消掉，因为 `_relayout` 用了"卡片里塞内容"的模型。

2. **「所有的返回也是内容，需要放在一起」「这个排版也要上下左右居中」**
   → 「返回」被钉在卡片底部（`card.size.y - 46`），不在内容流里；
     整页内容没有作为**一个整体**在卡片/屏幕里居中。

3. **「设置」标题上的框去掉**
   → 那是 `_title_row` 的残留（logo + 名称）没隐藏干净。

4. **「图鉴应该显示的是图片，而不是文字」**
   → 图鉴列表用的是纯文字 Label，没画 sprite。

5. **「游戏菜单为什么要单独弄一个框，应该直接显示在界面」**
   → `_card` 是个 `Panel`，画了一个大边框。去掉它。

## 重做后的模型

**不再有卡片。** 一切都在一个**居中的 VBox** 里：

```
        [logo] 深海魔塔             ← 标题行（ROOT 才有）
        ─────────────────
            开始游戏                ← 菜单项
            载入游戏
            ...
            返回                    ← 返回也在内容流里（子页才有）
```

`_root_box`（VBox）在屏幕上**上下左右居中**：
```
_root_box.position = (viewport - _root_box.size) * 0.5
```
高度按内容收，所以"点进子页后间距变大"自然消失。

图鉴列表改成 **图标 + 名称/数值**，`TextureRect` 用 `get_codex_info()` 里的 `sprite`。
"""
import io

P = "scripts/ui/menu_panel.gd"
s = io.open(P, encoding="utf-8").read()

# ================================================================ ① _ready：去掉卡片，用居中 VBox
old_ready_start = s.index("	_scrim = UiKit.make_scrim(")
old_ready_end = s.index("## 视口尺寸变化时由 main.gd 转发")
new_ready = '''	_scrim = UiKit.make_scrim(get_viewport_rect().size, 0.82)
	_scrim.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_scrim)

	# ★ 不再用 Panel 卡片 —— 菜单直接显示在界面上（用户第 5 条）。
	#   所有内容放进一个 **屏幕居中的 VBox**，高度按内容收。
	_root_box = VBoxContainer.new()
	_root_box.alignment = BoxContainer.ALIGNMENT_CENTER
	_root_box.add_theme_constant_override("separation", int(14 * _s))
	add_child(_root_box)

	# ---------------- 标题行：logo + 名称（需求 2）----------------
	_title_row = HBoxContainer.new()
	_title_row.alignment = BoxContainer.ALIGNMENT_CENTER
	_title_row.add_theme_constant_override("separation", int(16 * _s))
	_root_box.add_child(_title_row)

	_logo = TextureRect.new()
	_logo.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	_logo.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	_logo.custom_minimum_size = Vector2(64, 64)
	var logo_path := "res://assets/branding/logo_128.png"
	if ResourceLoader.exists(logo_path):
		_logo.texture = load(logo_path)
	_title_row.add_child(_logo)

	var text_col := VBoxContainer.new()
	text_col.alignment = BoxContainer.ALIGNMENT_CENTER
	text_col.add_theme_constant_override("separation", 2)
	text_col.name = "TextCol"
	_title_row.add_child(text_col)

	_title = UiKit.make_label("深 海 魔 塔", UiKit.fs(34, 1.0), MtPalette.ACCENT)
	text_col.add_child(_title)

	_subtitle = UiKit.make_label("", UiKit.fs(13, 1.0), MtPalette.DIM)
	text_col.add_child(_subtitle)

	# ---------------- 正文 ----------------
	_body = VBoxContainer.new()
	_body.add_theme_constant_override("separation", int(6 * _s))
	_body.alignment = BoxContainer.ALIGNMENT_CENTER
	_body.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	_root_box.add_child(_body)

	# ---------------- 返回（**在内容流里**，用户第 2 条）----------------
	_hint = Button.new()
	(_hint as Button).text = ""
	(_hint as Button).flat = true
	(_hint as Button).focus_mode = Control.FOCUS_NONE
	(_hint as Button).add_theme_font_size_override("font_size", UiKit.fs(17, 1.0))
	(_hint as Button).add_theme_color_override("font_color", MtPalette.DIM)
	(_hint as Button).add_theme_color_override("font_hover_color", MtPalette.ACCENT)
	(_hint as Button).add_theme_color_override("font_pressed_color", MtPalette.ACCENT)
	(_hint as Button).pressed.connect(_on_back_pressed)
	_root_box.add_child(_hint)


'''
s = s[:old_ready_start] + new_ready + s[old_ready_end:]

# ================================================================ ② 字段：加 _root_box
s = s.replace("var _card: Panel", "var _root_box: VBoxContainer", 1)
s = s.replace("var _card := ", "var _root_box := ", 1)
# 兜底：如果原文是 `var _card: Panel`
if "var _card" in s:
    s = s.replace("var _card: Panel", "var _root_box: VBoxContainer")

io.open(P, "w", encoding="utf-8", newline="").write(s)
print("step 1: no card, centered VBox")
