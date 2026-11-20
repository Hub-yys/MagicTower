extends Node2D

## 开发期辅助节点：在棋盘上画一个指定朝向的玩家精灵，用于肉眼验证
## 「下/上/左/右」四种朝向与 flip_h 是否正确。
## 仅被 scripts/_preview.gd 使用，不参与游戏运行。

const SpriteLib = preload("res://scripts/core/sprite_lib.gd")

var facing: Vector2i = Vector2i(0, 1)
var label_text: String = ""


func _draw() -> void:
	var sprite_name := "player_down"
	var flip := false
	if facing.y < 0:
		sprite_name = "player_up"
	elif facing.x != 0:
		sprite_name = "player_side"
		flip = facing.x < 0

	var tex := SpriteLib.tex(sprite_name)
	var rect := Rect2(Vector2(5, 5), Vector2(38, 38))

	if tex != null:
		if flip:
			draw_set_transform(Vector2(24, 24), 0.0, Vector2(-1, 1))
			draw_texture_rect(tex, Rect2(Vector2(-19, -19), Vector2(38, 38)), false)
			draw_set_transform(Vector2.ZERO, 0.0, Vector2.ONE)
		else:
			draw_texture_rect(tex, rect, false)
	else:
		draw_rect(rect, Color(0.24, 0.52, 0.9))

	var font := ThemeDB.fallback_font
	draw_string(font, Vector2(0, 2), label_text,
		HORIZONTAL_ALIGNMENT_CENTER, 48, 11, Color(1, 0.82, 0.4))
