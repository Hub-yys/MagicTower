extends RefCounted

## InputSetup —— 运行时输入映射注册（幂等）。
##
## 为什么在运行时做：
##   Godot 内置的 `ui_left/ui_right/ui_up/ui_down` 默认**只含方向键**，不含 WASD。
##   契约要求「方向键 / WASD 移动」，而 project.godot 由 Lead 维护，
##   因此这里在运行时补齐 WASD，做到「不依赖 project.godot 改动也能玩」。
##
##   若 Lead 之后在 project.godot 里正式加了映射，本文件不会覆盖已有设置
##   （只在动作不存在时才创建），两者可共存。
##
## 动作名：mt_left / mt_right / mt_up / mt_down / mt_confirm / mt_cancel
## 每个动作都同时包含方向键与 WASD，统一由 main.gd 读取。

const ACTIONS := {
	"mt_left": [KEY_LEFT, KEY_A],
	"mt_right": [KEY_RIGHT, KEY_D],
	"mt_up": [KEY_UP, KEY_W],
	"mt_down": [KEY_DOWN, KEY_S],
	"mt_confirm": [KEY_ENTER, KEY_KP_ENTER, KEY_SPACE],
	"mt_cancel": [KEY_ESCAPE],
}


## 注册全部移动/确认动作（已存在则跳过，不破坏 Lead 的配置）。
static func ensure_actions() -> void:
	for action_name in ACTIONS.keys():
		if not InputMap.has_action(action_name):
			InputMap.add_action(action_name)

		for keycode in ACTIONS[action_name]:
			var ev := InputEventKey.new()
			ev.physical_keycode = keycode
			if not _has_key_event(action_name, keycode):
				InputMap.action_add_event(action_name, ev)


## 该动作是否已经绑定了这个物理键。
static func _has_key_event(action_name: String, keycode: int) -> bool:
	for ev in InputMap.action_get_events(action_name):
		if ev is InputEventKey and (ev as InputEventKey).physical_keycode == keycode:
			return true
	return false


## 返回本帧的移动方向（-1/0/1），无输入为 Vector2i.ZERO。
## 注意：这里只读输入状态，与游戏规则无关。
static func read_direction() -> Vector2i:
	var dir := Vector2i.ZERO
	if Input.is_action_pressed("mt_left"):
		dir.x -= 1
	if Input.is_action_pressed("mt_right"):
		dir.x += 1
	if Input.is_action_pressed("mt_up"):
		dir.y -= 1
	if Input.is_action_pressed("mt_down"):
		dir.y += 1
	# 同时按左右/上下时抵消为 0
	return dir
