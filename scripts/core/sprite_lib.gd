extends RefCounted

## 精灵加载器（缓存 + 缺图容错）。
##
## 契约 §9：美术交付到 `assets/sprites/<name>.png`。
## - 只有确认文件存在才加载，缺图绝不报错、绝不崩溃；
## - 缺图时调用方（BoardView）退回 MtPalette 的纯色占位块；
## - 同时兼容「已由编辑器导入」与「刚被 art 同事写入、尚未导入」的 PNG，
##   这样美术资源一落地就能显示，不必等一次编辑器扫描。
##
## 用法：`const SpriteLib = preload("res://scripts/core/sprite_lib.gd")`

const SPRITE_DIR := "res://assets/sprites/"

static var _cache: Dictionary = {}
static var _can_load_image := true
static var _probed := false

# 精灵名 -> 备选名（降级链）
const ALIASES := {
	"player": ["player", "player_down"],
	"player_down": ["player_down", "player"],
	"player_up": ["player_up", "player"],
	"player_side": ["player_side", "player"],
	"stairs_up": ["stairs_up", "stairs"],
	"stairs_down": ["stairs_down", "stairs"],
	"door_yellow": ["door_yellow", "door"],
	"door_blue": ["door_blue", "door"],
	"door_red": ["door_red", "door"],
}


## 取一张精灵，缺失返回 null。
static func tex(sprite_name: String) -> Texture2D:
	if sprite_name.is_empty():
		return null
	if _cache.has(sprite_name):
		return _cache[sprite_name]

	var result: Texture2D = null
	for candidate in _candidates(sprite_name):
		result = _load_one(candidate)
		if result != null:
			break

	_cache[sprite_name] = result
	return result


## 依次尝试多个精灵名，返回第一个存在的（显式降级链）。
static func first_available(sprite_names: Array) -> Texture2D:
	for n in sprite_names:
		var t := tex(String(n))
		if t != null:
			return t
	return null


## 是否存在某张精灵图。
static func has_sprite(sprite_name: String) -> bool:
	return tex(sprite_name) != null


## 清空缓存（美术资源热更新 / 重载时用）。
static func clear_cache() -> void:
	_cache.clear()


# ------------------------------------------------------------------ 内部实现

static func _candidates(sprite_name: String) -> Array:
	var out: Array = [sprite_name]
	var alias: Array = ALIASES.get(sprite_name, [])
	for a in alias:
		if not out.has(a):
			out.append(a)
	# 再退一步：去掉方向后缀，例如 player_side -> player
	var idx := sprite_name.rfind("_")
	if idx > 0:
		var short := sprite_name.substr(0, idx)
		if not out.has(short):
			out.append(short)
	return out


static func _load_one(sprite_name: String) -> Texture2D:
	var path := SPRITE_DIR + sprite_name + ".png"

	# 1) 已导入资源（正常发布路径）
	if ResourceLoader.exists(path):
		var res: Resource = ResourceLoader.load(path)
		if res is Texture2D:
			return res

	# 2) 尚未导入的 PNG：直接读图，保证美术资源即刻可见
	if FileAccess.file_exists(path):
		return _load_image_direct(path)

	return null


static func _load_image_direct(path: String) -> Texture2D:
	if not _probed:
		_probed = true
		_can_load_image = ClassDB.class_has_method("Image", "load_from_file")
	if not _can_load_image:
		return null
	var img: Image = Image.load_from_file(path)
	if img == null or img.is_empty():
		return null
	return ImageTexture.create_from_image(img)
