extends RefCounted

## 表现层配色表（纯外观，不含任何游戏规则）。
##
## 缺图容错：当 assets/sprites/<name>.png 不存在时，BoardView 用本表中的
## 颜色与字形绘制占位块，因此美术资源与代码完全解耦。
##
## 用法：`const MtPalette = preload("res://scripts/core/mt_palette.gd")`

# ---------------------------------------------------------------- 界面配色
# 深海奇幻风（见 docs/ART_STYLE_DEEPSEA.md）
const BG := Color(0.039, 0.102, 0.141)          # #0a1a24 窗口底色（深海最暗）
const PANEL := Color(0.055, 0.145, 0.188)       # #0e2530 面板
const PANEL_2 := Color(0.090, 0.239, 0.290)     # #173d4a 面板高亮层
const PANEL_GLASS := Color(0.043, 0.118, 0.161, 0.92)   # 深海半透磨砂面板
const PANEL_CARD := Color(0.067, 0.173, 0.224, 0.92)    # 卡片/浮起层
const PANEL_WELL := Color(0.025, 0.075, 0.106, 0.92)    # 凹槽/立绘底
const PANEL_ROW := Color(0.036, 0.102, 0.142, 0.62)     # 属性行柔底
const BORDER := Color(0.176, 0.420, 0.478)      # #2d6b7a 边框
const BORDER_SOFT := Color(0.220, 0.500, 0.570, 0.58)   # 柔和细描边
const RIM_GLOW := Color(0.540, 0.910, 0.875, 0.36)      # 顶部海光微高光
const SHADOW := Color(0.008, 0.028, 0.045, 0.58)        # 深海投影
const TEXT := Color(0.878, 0.957, 0.969)        # #e0f4f7 主文字
const DIM := Color(0.561, 0.702, 0.741)         # #8fb3bd 次要文字
const ACCENT := Color(0.498, 0.875, 0.816)      # #7fdfd0 强调（海光青）
const HP := Color(1.0, 0.365, 0.424)            # #ff5d6c
const HP_LOW := Color(1.0, 0.365, 0.424)        # #ff5d6c
const ATK_COLOR := Color(1.0, 0.659, 0.302)     # #ffa84d
const DEF_COLOR := Color(0.353, 0.663, 1.0)     # #5aa9ff
const GOLD := Color(1.0, 0.82, 0.4)             # #ffd166
const EXP_COLOR := Color(0.62, 0.89, 0.416)     # #9ee36a
const DANGER := Color(1.0, 0.365, 0.424)        # #ff5d6c
const SAFE := Color(0.345, 0.839, 0.553)        # #58d68d

# ---------------------------------------------------------------- 鼠标指示器
# 用户要求（m16333）：「参考这个鼠标点击地面移动效果，但是我不要蓝色，要绿色」。
# 参考视频 BV1CSEQ6vEMT 里的落点是**饱和蓝**，这里把色相整体转到绿，
# 但保留参考图的**明度关系**：主色饱和偏深、三角填充接近白、外描边压得更深。
# ⚠️ 别用 ACCENT(#7fdfd0)：它是青色，G 只比 B 高 0.059，肉眼读起来仍然是「蓝绿」。
const MARK_OK := Color(0.173, 0.835, 0.114)     # #2bd41d 落点主体绿（实测参考帧「基础绿」均值 (44,213,29)）
const MARK_TIP := Color(0.780, 1.0, 0.855)      # #c7ffda 三角填充（接近白，略偏绿）
# 深海专属
const DEEP := Color(0.039, 0.102, 0.141)        # #0a1a24
const WATER := Color(0.086, 0.239, 0.290)       # #163d4a
const LIGHT_SHAFT := Color(0.659, 0.941, 0.969) # #a8f0f7 光柱

# ---------------------------------------------------------------- 棋盘配色
const FLOOR := Color(0.086, 0.239, 0.290)       # #163d4a 地面
const FLOOR_ALT := Color(0.122, 0.333, 0.400)   # #1f5566 棋盘格
const GRID := Color(0.659, 0.941, 0.969, 0.055) # 海光网格线
const BOARD_BORDER := Color(0.176, 0.420, 0.478, 1.0)

# ------------------------------------------- 各 tile 类型的占位色（缺图时用）
# 深海色系：冷色为主，红/黄作强调，和整体基调一致
const TILE_COLORS := {
	0: Color(0.086, 0.239, 0.290),   # 空地（水色）
	1: Color(0.176, 0.361, 0.400),   # 墙（礁石）
	2: Color(0.659, 0.941, 0.969),   # 上楼（上浮光柱）
	3: Color(0.180, 0.353, 0.541),   # 下楼（下沉暗流）
	4: Color(1.000, 0.820, 0.400),   # 黄门
	5: Color(0.353, 0.663, 1.000),   # 蓝门
	6: Color(1.000, 0.365, 0.424),   # 红门
	7: Color(1.000, 0.820, 0.400),   # 黄钥匙
	8: Color(0.353, 0.663, 1.000),   # 蓝钥匙
	9: Color(1.000, 0.365, 0.424),   # 红钥匙
	10: Color(1.000, 0.420, 0.478),  # 红药水
	11: Color(0.400, 0.651, 1.000),  # 蓝药水
	12: Color(1.000, 0.478, 0.400),  # 红宝石
	13: Color(0.400, 0.702, 1.000),  # 蓝宝石
	14: Color(1.000, 0.820, 0.400),  # 金币
	15: Color(0.396, 0.302, 0.620),  # 怪物（深海紫）
	16: Color(0.498, 0.757, 0.741),  # NPC（老海龟）
	17: Color(0.435, 0.780, 0.678),  # 商店（珊瑚摊）
	18: Color(0.859, 0.949, 0.941),  # 剑（鱼骨）
	19: Color(0.686, 0.812, 0.780),  # 盾（龟甲）
	20: Color(0.659, 0.941, 0.969),  # 通关点（光之漩涡）
}

# ------------------------------------------- 各 tile 类型的占位字形（缺图时用）
const TILE_GLYPHS := {
	1: "墙",
	2: "上",
	3: "下",
	4: "黄",
	5: "蓝",
	6: "红",
	7: "钥",
	8: "钥",
	9: "钥",
	10: "药",
	11: "药",
	12: "攻",
	13: "防",
	14: "金",
	15: "怪",
	16: "话",
	17: "店",
	18: "剑",
	19: "盾",
	20: "出",
}

# ------------------------------------- 精灵名 -> 纯色占位兜底（sprite 字段优先）
const SPRITE_FALLBACK_TYPE := {
	"floor": 0, "wall": 1, "stairs_up": 2, "stairs_down": 3,
	"door_yellow": 4, "door_blue": 5, "door_red": 6,
	"key_yellow": 7, "key_blue": 8, "key_red": 9,
	"potion_red": 10, "potion_blue": 11, "gem_red": 12, "gem_blue": 13,
	"gold": 14, "sword": 18, "shield": 19, "npc": 16, "shop": 17, "exit": 20,
}


## 取某 tile 类型的占位底色。
static func tile_color(type_id: int) -> Color:
	return TILE_COLORS.get(type_id, Color(0.3, 0.3, 0.3))


## 取某 tile 类型的占位字形。
static func tile_glyph(type_id: int) -> String:
	return String(TILE_GLYPHS.get(type_id, ""))


## 按 HP 比例给出血条颜色（纯外观）。
static func hp_color(ratio: float) -> Color:
	if ratio <= 0.25:
		return HP_LOW
	if ratio <= 0.6:
		return Color(0.95, 0.6, 0.28)
	return Color(0.42, 0.83, 0.5)


## 半透明化，用于阴影/底纹。
static func alpha(c: Color, a: float) -> Color:
	return Color(c.r, c.g, c.b, a)
