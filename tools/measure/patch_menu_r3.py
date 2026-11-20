"""清掉 `_card` 残留引用。"""
import io
import re

P = "scripts/ui/menu_panel.gd"
s = io.open(P, encoding="utf-8").read()

# open() 里的 _card.visible
s = s.replace("	_card.visible = true", "	_root_box.visible = true", 1)

# _menu_item_width 里的 _card.size.x
s = s.replace(
'''	var card_w: float = 1104.0
	if _card != null and _card.size.x > 0:
		card_w = _card.size.x''',
'''	var card_w: float = 1104.0
	if _view_w > 0:
		card_w = _view_w''', 1)

# 图鉴里的宽度引用
s = s.replace("(_card.size.x - 100.0 * _s) * 0.52", "(_codex_w()) * 0.52")
s = s.replace("(_card.size.x - 100.0 * _s) * 0.44", "(_codex_w()) * 0.44")
s = s.replace("(_card.size.x - 100.0 * _s) * 0.52 - 16.0 * _s", "(_codex_w()) * 0.52 - 16.0 * _s")

# 加 _view_w 字段 + _codex_w 辅助
s = s.replace("var _root_box: VBoxContainer",
              "var _root_box: VBoxContainer\n## 当前视图宽（`_relayout` 里记录，供子项算宽度用）\nvar _view_w: float = 0.0")

s = s.replace('''func _relayout() -> void:
	if _root_box == null:
		return

	var disp := size''',
'''## 图鉴两栏的可用宽度。
func _codex_w() -> float:
	return maxf(_view_w - 100.0, 400.0)


func _relayout() -> void:
	if _root_box == null:
		return

	var disp := size
	_view_w = disp.x''')

io.open(P, "w", encoding="utf-8", newline="").write(s)
print("cleaned _card refs")
