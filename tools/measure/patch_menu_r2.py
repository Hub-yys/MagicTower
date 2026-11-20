"""重写 `_relayout` / `_layout_pass`：整块内容在屏幕上居中，无卡片。"""
import io

P = "scripts/ui/menu_panel.gd"
s = io.open(P, encoding="utf-8").read()

start = s.index("## 排版入口。**连续跑两遍**：")
end = s.index("## 显示/隐藏标题行（logo + 名称）。")
new = '''## 排版：把 `_root_box` 作为一个**整体**在屏幕上下左右居中。
##
## ★ 为什么不再需要"跑两遍 / 读最小尺寸"那套补丁：
##   没有卡片了，`_root_box` 的高度由内容自然决定，
##   我们只做 `position = (viewport - size) * 0.5`。
##   VBox 自己的 `get_combined_minimum_size()` 在容器排序后是准的，
##   而 `_relayout` 是在 `_rebuild` 之后（下一帧）调用的，读到的是最终值。
func _relayout() -> void:
	if _root_box == null:
		return

	var disp := size
	_scrim.position = Vector2.ZERO
	_scrim.size = disp

	# 让 VBox 按内容收窄（宽度取统一值，高度由内容决定）
	var w := _menu_item_width()
	_root_box.custom_minimum_size = Vector2(w, 0)
	_root_box.size = Vector2(w, 0)      # 先清零高度，强制重新算

	# 强制容器排序一次，拿到真实高度
	_root_box.queue_sort()
	var h := _root_box.get_combined_minimum_size().y

	# ★ 整体居中
	_root_box.size = Vector2(w, h)
	_root_box.position = Vector2((disp.x - w) * 0.5, (disp.y - h) * 0.5)

	# 子项字号随 _s
	_title.add_theme_font_size_override("font_size", UiKit.fs(34, _s))
	_subtitle.add_theme_font_size_override("font_size", UiKit.fs(13, _s))
	_hint.add_theme_font_size_override("font_size", UiKit.fs(17, _s))
	if _logo != null:
		_logo.custom_minimum_size = Vector2(72.0 * _s, 72.0 * _s)


'''
s = s[:start] + new + s[end:]

io.open(P, "w", encoding="utf-8", newline="").write(s)
print("relayout rewritten")
