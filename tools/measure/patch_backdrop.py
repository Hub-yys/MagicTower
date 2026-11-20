"""菜单前置动态背景：把 MenuBackdrop 挂到菜单里，作为 `_scrim` 之下的一层。

## 层级

```
MenuPanel
 ├ MenuBackdrop   ← 动态深海背景（新增）
 ├ _scrim         ← 半透明遮罩（把游戏画面压暗，同时露出背景）
 └ _root_box      ← 内容
```

## 遮罩 alpha

原来 0.82 会把下面的东西全压死。改成 **0.62**：
游戏棋盘还能隐约看见（营造"浮在游戏之上"的层次），
同时菜单背景的动效足够清楚。
"""
import io

P = "scripts/ui/menu_panel.gd"
s = io.open(P, encoding="utf-8").read()

# ① preload
s = s.replace(
'const SpriteLib = preload("res://scripts/core/sprite_lib.gd")',
'const SpriteLib = preload("res://scripts/core/sprite_lib.gd")\n'
'const MenuBackdrop = preload("res://scripts/ui/menu_backdrop.gd")', 1)

# ② _ready 里在 scrim 之前插背景
s = s.replace(
'''	_scrim = UiKit.make_scrim(get_viewport_rect().size, 0.82)
	_scrim.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_scrim)''',
'''	# ★ 动态深海背景（用户「背景能加一个符合主题的动态图片吗」）。
	#   放在 scrim **之下** —— 先铺背景，再盖半透明遮罩，
	#   游戏画面被压暗但仍隐约可见，背景动效清楚。
	_bg = MenuBackdrop.new()
	_bg.name = "MenuBackdrop"
	add_child(_bg)

	_scrim = UiKit.make_scrim(get_viewport_rect().size, 0.62)
	_scrim.mouse_filter = Control.MOUSE_FILTER_STOP
	add_child(_scrim)''', 1)

# ③ 字段
s = s.replace("var _root_box: VBoxContainer",
              "var _bg: Node2D\nvar _root_box: VBoxContainer", 1)

# ④ relayout 里同步背景尺寸
s = s.replace(
'''	var disp := size
	_view_w = disp.x
	_scrim.position = Vector2.ZERO
	_scrim.size = disp''',
'''	var disp := size
	_view_w = disp.x
	_scrim.position = Vector2.ZERO
	_scrim.size = disp
	if _bg != null and _bg.has_method("apply_size"):
		_bg.call("apply_size", disp)''', 1)

io.open(P, "w", encoding="utf-8", newline="").write(s)
print("menu backdrop mounted")
