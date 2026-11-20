extends RefCounted

## 极简双语表（简体中文 / English）。
##
## 为什么不使用 Godot 的 `TranslationServer`：
##   · 只用两种语言、词条不到 40 条，`TranslationServer` 需要维护 `.translation`
##     资源 + `project.godot` 的 locale 列表，还得在打包时把资源带上；
##   · 菜单是**唯一**需要双语的界面（游戏内文案全是中文，暂时不做双语），
##     为它引入整套本地化系统属于过度设计。
##
## 所以这里就是一张字典 + 一个当前语言变量。新增词条只需在 `STRINGS` 里加一行。
##
## 持久化：当前语言写进 `user://settings.cfg`，下次启动沿用。

const LANG_ZH := "zh"
const LANG_EN := "en"

## 语言 -> 该语言的显示名（下拉列表里用**本语言**写自己，这是通行做法：
## 中文界面里英文选项显示 "English"，英文界面里中文选项显示 "简体中文"）
const LANG_NAMES := {
	LANG_ZH: "简体中文",
	LANG_EN: "English",
}

const CFG_PATH := "user://settings.cfg"
const CFG_SECTION := "ui"

## 词条表。key 是稳定的标识，值是两个语言的文本。
## ⚠️ 键名用英文，值里的中文不要带标点差异（中英文标点不通用）。
const STRINGS := {
	# ---- 标题 / 主菜单 ----
	"game_title":        {"zh": "深海魔塔", "en": "Deep Sea Tower"},
	"game_subtitle":     {"zh": "从第 1 层开始，一路打到塔顶", "en": "Climb from floor 1 to the top"},
	"menu_start":        {"zh": "开始游戏", "en": "New Game"},
	"menu_continue":     {"zh": "继续游戏", "en": "Continue"},
	"menu_restart":      {"zh": "重新开始", "en": "Restart"},
	"menu_save":         {"zh": "保存游戏", "en": "Save Game"},
	"menu_load":         {"zh": "载入游戏", "en": "Load Game"},
	"menu_codex":        {"zh": "游戏图鉴", "en": "Codex"},
	"menu_settings":     {"zh": "设置", "en": "Settings"},
	"menu_quit":         {"zh": "退出游戏", "en": "Quit"},
	"menu_back":         {"zh": "返回", "en": "Back"},
	"paused":            {"zh": "暂  停", "en": "PAUSED"},
	"paused_hint":       {"zh": "进度只在内存里，关掉游戏不留档", "en": "Progress is in memory only"},

	# ---- 设置 ----
	"settings_title":    {"zh": "设  置", "en": "SETTINGS"},
	"set_language":      {"zh": "语言", "en": "Language"},
	"set_window_mode":   {"zh": "窗口模式", "en": "Window Mode"},
	"mode_windowed":     {"zh": "窗口", "en": "Windowed"},
	"mode_fullscreen":   {"zh": "全屏", "en": "Fullscreen"},
	"set_volume":        {"zh": "音量", "en": "Volume"},
	"set_music":         {"zh": "音乐", "en": "Music"},
	"set_sfx":           {"zh": "音效", "en": "Sound Effects"},
	"set_mute":          {"zh": "静音", "en": "Mute"},
	"set_section_general": {"zh": "常规", "en": "General"},
	"set_section_audio":   {"zh": "声音", "en": "Audio"},

	# ---- 载入 / 保存 ----
	"slots_title_load":  {"zh": "载 入 游 戏", "en": "LOAD GAME"},
	"slots_title_save":  {"zh": "保 存 游 戏", "en": "SAVE GAME"},
	"slot_empty":        {"zh": "空存档", "en": "Empty"},
	"slot_label":        {"zh": "存档 %d", "en": "Slot %d"},

	# ---- 图鉴 ----
	"codex_title":       {"zh": "游 戏 图 鉴", "en": "CODEX"},
}

static var _lang: String = LANG_ZH


## 取当前语言。
static func lang() -> String:
	return _lang


## 设置语言（只接受 `LANG_NAMES` 里的值）。
static func set_lang(code: String) -> void:
	if LANG_NAMES.has(code):
		_lang = code


## 翻译一个 key。找不到就原样返回 key —— 这样漏翻会在界面上直接暴露，
## 不会静默显示空白。
static func t(key: String) -> String:
	var row: Variant = STRINGS.get(key)
	if typeof(row) != TYPE_DICTIONARY:
		return key
	return String((row as Dictionary).get(_lang, key))


## 带一个整数参数的翻译（目前只有存档槽用）。
static func tf(key: String, n: int) -> String:
	return t(key) % n


## 语言列表（顺序即下拉列表顺序，默认项排第一）。
static func lang_options() -> Array:
	return [LANG_ZH, LANG_EN]


static func lang_display(code: String) -> String:
	return String(LANG_NAMES.get(code, code))


# ---------------------------------------------------------------- 持久化
## 从 `user://settings.cfg` 读语言。文件不存在时保持默认（简体中文）。
static func load_lang() -> void:
	var cfg := ConfigFile.new()
	if cfg.load(CFG_PATH) != OK:
		return
	var v := String(cfg.get_value(CFG_SECTION, "language", LANG_ZH))
	set_lang(v)


static func save_lang() -> void:
	var cfg := ConfigFile.new()
	# 先读进来再改一个键，避免覆盖掉别处写的设置（窗口模式等）
	cfg.load(CFG_PATH)
	cfg.set_value(CFG_SECTION, "language", _lang)
	cfg.save(CFG_PATH)
