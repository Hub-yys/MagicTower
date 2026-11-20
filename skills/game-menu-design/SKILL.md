---
name: game-menu-design
description: >
  游戏主菜单/暂停菜单的版式规范（GameMenuDesign）：无框居中、logo+标题一行、菜单项悬浮放大、
  设置项含语言/窗口模式/音量、动态主题背景。当要把一个游戏的菜单页做出来、重做菜单版式、
  或要求"菜单要居中 / 别加框 / logo 跟主题走 / 背景要动"时加载。主题（配色、logo、背景动效）
  **全部可替换**：有主题资源就用主题的，没有就降级到内置默认视觉，结构与交互不变。
  不用于游戏内 HUD、血条、战斗界面、设置项的持久化实现、窗口外层尺寸（那是 design-golden-ui）。
whenToUse: 用户说"做游戏菜单/主菜单/开始界面/暂停菜单/设置页"，或反馈"菜单没居中/别弄个框/
  logo 不对/背景太死板/按钮没反馈"，或新游戏要从零搭一套菜单骨架时。
---

# GameMenuDesign —— 无框居中的游戏菜单

菜单是玩家看到的第一个界面。它要解决的不是"画得好看"，而是三件很具体的事：

1. **版式稳** —— 内容作为一个整体居中，切页不跳、返回不漂；
2. **主题活** —— 配色/logo/背景动效跟着当前游戏的世界观走，而不是写死一套；
3. **反馈明确** —— 鼠标移到哪个菜单项，玩家立刻知道。

本 skill 把这三件事固化成结构与断言。**主题是变量，结构是常量。**

---

## 0. 一句话模型

> **一块居中的内容流，没有卡片框。**
> 第一行是 logo + 游戏名，下面是菜单项，返回也是一项。
> 背景是一层会动的主题画面。
> 换游戏只换配色/logo/背景三样东西。

```
                    ┌──────────────────────┐
   动态主题背景 ───▶│  [logo]  游戏名       │  ← 标题行（仅主菜单）
   （可降级为静态）  │  ──────────────      │
                    │     开始游戏          │  ← 菜单项，悬浮放大
                    │     设置              │
                    │     退出游戏          │
                    │     返回              │  ← 返回也在流里，不钉底部
                    └──────────────────────┘
                         整块在屏幕中居中
```

**没有 Panel/卡片框。** 用户对这个的最直接反馈是：「游戏菜单为什么要单独弄一个框，应该直接显示在界面」。

---

## 1. 铁律（违反即为设计错误）

| # | 规则 | 为什么 |
|---|---|---|
| 1 | **内容整体上下左右居中**，不是"卡片居中" | 卡片居中会让切页时的空白/偏心变成结构性问题 |
| 2 | **第一行必须是 logo + 游戏名** | 这是"这是一个游戏"的唯一标识；纯文字标题在深色背景上太弱 |
| 3 | **不加卡片框** | 框会把菜单从背景里"抠出来"，破坏沉浸 |
| 4 | **返回也是内容流中的一项** | 钉在底部会让"间距怎么这么大"永远修不好 |
| 5 | **菜单项悬浮时字号高亮 + 放大一点** | 放大用 `scale`，**不改 `font_size`** |
| 6 | **切换页面不得引起整体跳动** | 重建时容器尺寸归零再恢复 = 抖一下 |
| 7 | **所有控件按"自然宽度"排列，不强制拉伸** | 拉满的下拉框/滑块显松散，且和窄行对不齐 |

---

## 2. 结构（与主题无关，照抄即可）

### 2.1 节点树

```
MenuPanel (Control, 覆盖全屏)
 ├ Backdrop      ← 主题背景层（§5，可降级）
 ├ Scrim         ← 半透明遮罩 ColorRect，alpha ≈ 0.48
 └ RootBox       ← VBoxContainer，**整块居中**
    ├ TitleRow   ← HBoxContainer：Logo(TextureRect) + TextCol(VBox: Name, Subtitle?)
    ├ Body       ← VBoxContainer：菜单项 / 设置项
    └ Back       ← Button（flat），子页才有
```

### 2.2 居中的唯一写法

```gdscript
func relayout() -> void:
    # 1) 收窄到统一宽度（不是撑满！）
    root_box.custom_minimum_size = Vector2(item_width, 0)
    root_box.queue_sort()

    # 2) ★ 用**实际**最小尺寸居中，不是传入的期望宽度
    var real := root_box.get_combined_minimum_size()
    root_box.size = Vector2(maxf(real.x, item_width), real.y)
    root_box.position = (viewport - root_box.size) * 0.5
```

> ⚠️ **这一条踩过四次坑。** 用"期望宽度"算位置、用"实际宽度"绘制 → 整体偏右 48~141px。
> 因为 VBox 的宽度取**最宽子项**，子项各自设了不同宽度时，期望值和实际值必然不一致。

### 2.3 `item_width` 必须只有一个来源

```gdscript
func item_width() -> float:
    var card_w := view_w            # 视口逻辑宽
    return clampf(card_w - 88.0 * s, 280.0, 620.0 * s)
```

**所有子项**（按钮 / 下拉行 / 音量行 / 页面标题 / 分隔线）的
`custom_minimum_size.x` 都从它来，**不允许各自算乘系数**。

> ⚠️ 曾经 `_button` 用 `*1.0`、`_combo_row` 用 `*1.25`，导致两页的 `Body.size.x`
> 在 575 ↔ 687 之间来回变，切页后菜单偏 56px。

---

## 3. 菜单项：悬浮反馈

### 3.1 用 `scale` 而不是 `font_size`

```gdscript
const HOVER_SCALE := 1.08      # 8%：看得出变大，又不让间距显得忽大忽小
const ANIM_TIME := 0.12

func _on_enter() -> void:
    _animate_to(HOVER_SCALE, theme.accent)   # 放大 + 变强调色

func _on_exit() -> void:
    _animate_to(1.0, theme.text)
```

改 `font_size` 会触发重新排版：长文本换行、短文本重算行高，**整个菜单跟着抖**。
`scale` 只影响绘制，不动布局。

### 3.2 `pivot_offset` 必须先设

```gdscript
func _ready() -> void:
    resized.connect(func(): pivot_offset = size * 0.5)
    pivot_offset = size * 0.5       # 否则会从左上角"长出去"
```

### 3.3 颜色要靠自己记

`add_theme_color_override` 写进去的值**读不回来**，Tween 需要起点：

```gdscript
var _current_color: Color
func _set_color(c: Color) -> void:
    _current_color = c
    add_theme_color_override("font_color", c)   # 连同 hover/pressed/focus 一起写
```

### 3.4 菜单按钮去掉默认外观

```gdscript
b.add_theme_stylebox_override("normal",  flat_style(Color(0,0,0,0)))
b.add_theme_stylebox_override("hover",   flat_style(Color(0,0,0,0)))
b.add_theme_stylebox_override("pressed", flat_style(Color(0,0,0,0)))
b.add_theme_stylebox_override("disabled", flat_style(Color(0,0,0,0)))
```

透明底 + 无边框，让**文字本身**成为视觉主体（和 logo 一起构成居中排版）。

---

## 4. 设置页

### 4.1 必含三项

| 项 | 控件 | 默认值 |
|---|---|---|
| **语言** | `OptionButton` 下拉 | 简体中文（若支持双语） |
| **窗口模式** | `OptionButton` 下拉：窗口 / 全屏 | 窗口 |
| **音量** | 喇叭按钮 + `HSlider` + 百分比 | 100% |

用户对设置页的明确要求：**「设置至少有语言设置、窗口模式设置、声音设置」**。

### 4.2 版式

```
      语言        [简体中文 ▾]        ← 标签左对齐 130px + 下拉 260px
      窗口模式    [窗口     ▾]
   ◁))  ──────●──────  100%          ← 喇叭可点静音
                返回
```

**三行等宽**（≈404 逻辑像素），不拉满。用户原话：「没必要强制拉开，保持这样就行」。

### 4.3 三个必须做的交互

| 交互 | 要求 |
|---|---|
| 拖滑块 | **右侧百分比数字实时跟着变** |
| 点喇叭 | 切静音：**滑块归零 + 数字变 0%**；再点恢复到静音前音量 |
| 切语言 | 整页文案立刻切换，并持久化到 `user://settings.cfg` |

> ⚠️ 静音时**不要调 `rebuild()`**。清空并重建 `Body` 会让容器尺寸瞬间归零再恢复，
> 整页跳一下（用户：「整个窗口还跟着变了」）。只改图标和滑块值即可。

### 4.4 滑块与喇叭对齐

喇叭做成 `42×42` 的**方形 Button**（不是 Label），滑块 `size_flags_vertical = SHRINK_CENTER`，
两者在同一 `HBoxContainer` 里自然对齐。

> ⚠️ 用 Label 当喇叭图标时，Label 和 HSlider 的基线不同，视觉上是歪的。

### 4.5 下拉框样式

Godot 默认 `OptionButton` 是浅灰底 + 深字，嵌在深色面板里非常扎眼，箭头还紧贴右边缘。
必须整套覆盖：

```gdscript
sb.bg_color = theme.panel_2
sb.set_corner_radius_all(8)
sb.border_width_* = 1
sb.border_color = theme.border
sb.content_margin_right = pad + 16    # ★ 给右侧箭头留位置
ob.add_theme_stylebox_override("normal", sb)      # hover / pressed / focus 同理
ob.get_popup().add_theme_stylebox_override("panel", pop)
```

---

## 5. 主题适配：**有则用，没有则降级**

这是本 skill 最重要的一节。**结构不变，三样东西可替换。**

### 5.1 四个主题槽

| 槽 | 有主题资源时 | 没有时（默认） |
|---|---|---|
| **配色** | 读项目的调色板模块 | 内置深色中性方案（§5.3） |
| **Logo** | `assets/branding/logo_128.png` | 不显示 logo，标题行只留文字；或画一个几何徽记 |
| **背景动效** | 按主题写专门图层（§5.4） | 静态垂直渐变 + 很少的漂浮点 |

### 5.2 探测与降级的写法

```gdscript
# 配色：有调色板模块就用，否则用内置默认
var theme := _load_theme_or_default()

# Logo：资源存在才加载，不存在就不加这个节点
if ResourceLoader.exists(LOGO_PATH):
    logo.texture = load(LOGO_PATH)
else:
    logo.visible = false          # 标题行自动变成纯文字
```

**降级不能改变结构**：logo 缺失时标题行仍在、仍居中，只是少了一个元素。

### 5.3 内置默认配色（无主题时）

```gdscript
const DEFAULT_THEME := {
    "bg_top":   Color(0.086, 0.220, 0.278),
    "bg_bot":   Color(0.031, 0.094, 0.129),
    "panel":    Color(0.055, 0.145, 0.188),
    "panel_2":  Color(0.090, 0.239, 0.290),
    "border":   Color(0.176, 0.420, 0.478),
    "text":     Color(0.878, 0.957, 0.969),
    "dim":      Color(0.561, 0.702, 0.741),
    "accent":   Color(0.498, 0.875, 0.816),
}
```

这套是中性深蓝，不绑定任何具体题材。**换了主题就直接覆盖这八个值。**

### 5.4 动态背景：按主题写，但遵守同一套约束

**必须满足**：

| 约束 | 值 | 理由 |
|---|---|---|
| 层级 | Backdrop 在 Scrim **之下** | 先铺背景再压暗，游戏画面仍隐约可见 |
| 遮罩 alpha | 0.45 ~ 0.55 | 高了背景看不见，低了文字读不清 |
| 主循环 | 只改 `_t` 与粒子位置，`queue_redraw()` | 不碰任何游戏状态 |
| 元素数量 | 水母类 5~10、气泡 20~40、光点 40~80 | 再多就是负担，再少显得空 |
| 循环 | 粒子出屏后从对侧回绕 | 否则几十秒后画面会空掉 |

**按主题选元素**（示例，不是清单）：

| 题材 | 背景元素 |
|---|---|
| 深海 | 水母漂浮、光柱斜射、气泡上浮、水波纹 |
| 太空 | 星云缓慢旋、星点闪烁、流星偶发 |
| 森林 | 萤火虫漂移、光束穿叶、落叶飘落 |
| 炼狱 | 余烬上升、岩浆脉动光、热浪扭曲 |

**降级版**（没有主题动效需求时）：静态垂直渐变 + 稀疏漂浮点，仍然 `queue_redraw` 但只动点位。

---

## 6. 双语

只做双语时**不要引入整套本地化系统**。一张字典 + 一个当前语言变量足够：

```gdscript
const STRINGS := {
    "menu_start": {"zh": "开始游戏", "en": "New Game"},
    "menu_quit":  {"zh": "退出游戏", "en": "Quit"},
}

static func t(key: String) -> String:
    var row = STRINGS.get(key)
    if typeof(row) != TYPE_DICTIONARY:
        return key              # ★ 漏翻直接暴露 key，不静默显示空白
    return String(row.get(_lang, key))
```

持久化写 `user://settings.cfg`。**语言选项用本语言写自己**（中文界面里英文项显示 "English"）。

---

## 7. 自检清单（交付前逐条跑）

用探针断言，**不要靠眼睛看截图**。

### 7.1 居中（必须量像素）

```python
# 扫描截图里所有非背景像素的左右边界
bright = (r + g + b) > 150
xs = np.where(bright)[1]
print("内容中心 - 图中心 = %+.1f px" % ((xs.min() + xs.max()) / 2 - w / 2))
```

| 检查 | 通过标准 |
|---|---|
| 内容整体居中 | 偏差 ≤ 2px |
| 每一行居中 | 每行偏差 ≤ 2px |
| 切页后与首次一致 | 逐项 `is_equal_approx` |

### 7.2 交互

| 检查 | 方法 |
|---|---|
| 悬浮放大 | 发 `mouse_entered` → 等 0.4s → 断言 `scale.x > 1.01` |
| 悬浮变色 | 断言 `font_color` 接近 accent |
| 移出复位 | 发 `mouse_exited` → 断言 `scale.x < 1.01` |
| 滑块数字联动 | 设 `slider.value = 0.35` → 断言标签是 `"35%"` |
| 静音归零 | 点喇叭 → 断言 `slider.value == 0` 且标签 `"0%"` |
| 静音不重建 | 断言控件**实例未变**（重建会换实例） |
| 取消静音恢复 | 再点 → 断言回到静音前的值 |

### 7.3 结构

| 检查 | 通过标准 |
|---|---|
| 无卡片框 | 节点树里没有 `Panel` 包住内容 |
| 返回在流里 | `Back` 是 `RootBox` 的子节点，不是按 `size.y - 46` 定位 |
| logo 存在或已降级 | `logo.texture != null` 或 `logo.visible == false` |
| 菜单项只有已确认的 | 未确认的功能不预先放进菜单 |

---

## 8. 常见坑（都是真实踩过的）

| 现象 | 根因 | 修法 |
|---|---|---|
| 菜单整体偏右 48~141px | 用"期望宽度"算位置、"实际宽度"绘制 | 用 `get_combined_minimum_size()` 居中 |
| 切页后间距变大 | 卡片固定高度，标题行隐藏后空白没消 | 去掉卡片，整块按内容收 |
| 返回按钮点了没反应 | 用的是 `Label`（`mouse_filter = IGNORE`） | 换成 `Button` 并接信号 |
| 点静音整页跳一下 | 回调里调了 `rebuild()` | 只改图标和值，不重建 |
| 数字不跟滑块动 | 标签只在创建时算了一次 | 把更新接进 `value_changed` |
| logo 不显示 | PNG 没有 `.import`，`load()` 返回 null | 跑一次 `godot --headless --path . --import` |
| 换了贴图不生效 | `.godot/imported/` 有缓存 | 删缓存再 `--import` |
| 下拉框看着别扭 | Godot 默认浅灰样式 + 箭头贴边 | 整套 stylebox 覆盖，`content_margin_right` 留 16px |
| 悬浮时菜单抖 | 改了 `font_size` | 改用 `scale` |
| 截图看着偏、坐标却是 0 | 透明底按钮没有视觉参照 | **信断言，不信眼睛** |

---

## 9. 落地顺序

1. 读项目现有调色板 / logo / 精灵库，确认四个主题槽的可用性
2. 建节点树（§2.1），先不做主题，用默认配色跑通
3. 写 `relayout()`（§2.2），跑居中断言
4. 加菜单项 + 悬浮效果（§3），跑交互断言
5. 加设置页（§4），跑数字联动/静音断言
6. 接主题：配色 → logo → 背景动效，每接一样跑一次断言
7. 全绿后再调视觉细节
