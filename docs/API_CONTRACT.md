# MagicTower — C++ / GDScript 接口契约（权威文档）

> **这是唯一的接口真相。** C++ 侧按此实现，GDScript 侧按此调用。
> 任何一方想改接口，**必须先改本文件并通知 Lead**，不得单方面修改签名。

---

## 0. 职责边界

| 层 | 技术 | 职责 | 目录 |
|---|---|---|---|
| 逻辑层 | C++ (GDExtension) | 全部游戏规则：地图、移动、战斗、道具、门、商店、存读档。**逻辑层的判定是唯一权威** | `src/` |
| 表现层 | GDScript + 场景 | 渲染、输入、动画、UI 面板、音效。**不得复制粘贴任何游戏规则** | `scripts/`, `scenes/` |

**铁律**：表现层只能「问 C++ 发生了什么，然后把结果演出来」。
GDScript 里**禁止**出现 `if monster.def < player.atk` 这类规则计算。所有规则判定必须调用 C++。

---

## 1. 棋盘常量

| 常量 | 值 |
|---|---|
| 网格宽 `MAP_W` | 11 |
| 网格高 `MAP_H` | 11 |
| 单格像素 `TILE_SIZE` | 96 |
| 棋盘像素尺寸 | 1056 × 1056 |

窗口 **2400×1350**（`project.godot` 的 `window/size/viewport_width/height`）。
精灵一律 96×96。

布局情况以 `scripts/main.tscn` 与 `scripts/main.gd` 里的实际布局为准 ——
第六十轮把右侧 HUD 拆成「道具袋 + 书页盘」之后，第一版文档里那套
「窗口 960×720 / 棋盘左上角 (24,96) / 右栏 x=576~936」早已不成立。
改界面布局前先读 `main.gd` 的 `_layout()` 与 `main.tscn` 的锚点，不要相信任何写死的坐标。

---

## 2. Tile 枚举（C++ `TileType`，GDScript 用整数比较）

```cpp
enum TileType {
    TILE_EMPTY        = 0,   // 空地（可通行）
    TILE_WALL         = 1,   // 墙（不可通行）
    TILE_STAIRS_UP    = 2,   // 上楼（踏上即切换楼层）
    TILE_STAIRS_DOWN  = 3,   // 下楼
    TILE_DOOR_YELLOW  = 4,   // 黄门（消耗黄钥匙）
    TILE_DOOR_BLUE    = 5,   // 蓝门（消耗蓝钥匙）
    TILE_DOOR_RED     = 6,   // 红门（消耗红钥匙）
    TILE_KEY_YELLOW   = 7,
    TILE_KEY_BLUE     = 8,
    TILE_KEY_RED      = 9,
    TILE_POTION_RED   = 10,  // 红药水：回 HP
    TILE_POTION_BLUE  = 11,  // 蓝药水：+ MaxHP
    TILE_GEM_RED      = 12,  // 红宝石：+ ATK
    TILE_GEM_BLUE     = 13,  // 蓝宝石：+ DEF
    TILE_GOLD         = 14,  // 金币
    TILE_MONSTER      = 15,  // 怪物（具体品种见 tile 的 monster_id）
    TILE_NPC          = 16,  // NPC（对话）
    TILE_SHOP         = 17,  // 商店
    TILE_SWORD        = 18,  // 大剑：大幅 + ATK
    TILE_SHIELD       = 19,  // 大盾：大幅 + DEF
    TILE_EXIT         = 20,  // 通关点
};
```

---

## 3. `MagicGame` 公共 API

```cpp
namespace godot {

class MagicGame : public RefCounted {
    GDCLASS(MagicGame, RefCounted)
public:
    // ---- 生命周期 ----
    void reset();                       // 重置为全新一局（回到 1 层，初始属性）
    void reset_to_floor(int floor);     // 调试用：直接跳到某层

    // ---- 静态信息 ----
    int get_map_width() const;          // 11
    int get_map_height() const;         // 11
    int get_tile_size() const;          // 48
    int get_max_floor() const;          // 10

    // ---- 状态查询 ----
    int  get_floor() const;                              // 当前楼层 1..10
    Vector2i get_player_pos() const;                     // 玩家格子坐标
    Vector2i get_player_facing() const;                  // 朝向（用于 sprite 翻转/动画）
    Dictionary get_stats() const;                        // 见 §4
    Dictionary get_tile_info(int x, int y) const;        // 见 §5
    Dictionary get_monster_info(int x, int y) const;     // 见 §6（非怪物返回空字典）
    Dictionary get_shop_info() const;                    // 见 §7
    Array get_log() const;                               // 最近的日志（String 数组，最多 50 条）
    bool is_game_over() const;                           // HP<=0
    bool is_victory() const;                             // 已通关

    // ---- 动作（全部返回 ActionResult，见 §8）----
    Dictionary try_move(int dx, int dy);     // 朝 (dx,dy) 走一格并结算；dx/dy ∈ {-1,0,1}
    Dictionary interact();                   // 与面前格子交互（NPC 对话 / 商店 / 无则空）
    Dictionary buy_shop_item(int index);     // 商店购买，index 见 §7
    Dictionary use_selected_item(int index); // 兼容旧接口，等价于 use_item(index)（见 docs/BAG_SPEC.md）

    // ---- 背包（详细契约见 docs/BAG_SPEC.md）----
    Dictionary get_bag_info() const;         // {cap, count, items:[{index,id,count,name,sprite,desc,usable,usable_reason}]}
    Dictionary use_item(int index);          // 使用背包第 index 格；成功 bag_used，失败 bag_fail
    Dictionary drop_item(int index);         // 丢弃背包第 index 格；成功 bag_dropped
    Dictionary use_all_items();              // 依次使用所有可用道具，返回 {used, kept}

    // ---- 逐回合战斗（表现层"挥剑连砍"用，见 §8.1）----
    Dictionary begin_combat();               // 与相邻怪物开战（不结算）
    Dictionary combat_strike();              // 出一刀：我方一击 + 敌方反击
    Dictionary end_combat();                 // 收尾：怪物死则清格并走进去
    bool is_in_combat() const;
    Dictionary get_combat_state() const;

    // ---- 书页盘（详细契约见 docs/BOOK_SPEC.md）----
    Dictionary get_book_info() const;                       // {pages, placements, stash, atk_bonus, ...}
    Dictionary place_book_item(int bag_index, int x, int y);
    Dictionary remove_book_item(int index);
    Dictionary place_book_page(int shape, int x, int y);     // 第六十轮：书页本身是俄罗斯方块
    Dictionary move_book_page(int index, int x, int y);
    Dictionary rotate_book_page(int index);
    Dictionary remove_book_page(int index);
    Dictionary upgrade_book_item(int material_index, int book_index, int bag_index);
    //   ↑ 第六十一轮：武器升阶。book_index >= 0 升书页上第几件；
    //     book_index < 0 时升背包第 bag_index 格。材料最后才扣，不许跳级。
    Dictionary merge_book_item(int bag_index_a, int book_index_b, int bag_index_c);
    //   ↑ 第六十二轮：两瓶同款同品级药水 → 一瓶高一品级（重复合成）。
    //     bag_index_a = 袋里被消耗的那瓶；目标在书页上 → book_index_b >= 0（忽略第三个）；
    //     目标在袋里 → book_index_b < 0、看 bag_index_c。成功 type = book_merged。
    Dictionary use_book_tool(int index);                     // 回城卷轴等非开火件

    // ---- 只读查询：这件东西怎么升阶 / 怎么合成（第六十三轮）----
    Dictionary get_craft_info(int book_index, int bag_index);  // 见 §3.1
    //   ↑ 参数约定同 upgrade_book_item：
    //     book_index >= 0 → 看书页上第 book_index 件（bag_index 被忽略）
    //     book_index <  0 → 看背包第 bag_index 格
    //   ★ 这是查询不是动作：不改状态、不产生日志、也**不返回 ActionResult**，
    //     所以它的 kind/title/lines 都不进 ACTION_TYPES 白名单。
    //     老 DLL 没有这个方法时，转发层 has_craft_info() 返回 false。

    // ---- 存读档 ----
    bool save_game(const String &path);
    bool load_game(const String &path);
    bool has_save(const String &path) const;
};
}
```

**朝向约定**：`get_player_facing()` 返回 `Vector2i(0,1)`=朝下、`(0,-1)`=朝上、`(-1,0)`=朝左、`(1,0)`=朝右。
表现层据此外加 `flip_h`。

**品级相关的返回字段**（第六十一轮）：`get_book_info()` 的 `placements[]` 与 `stash[]`
每一项都带 `grade`（1..6）、`grade_name`（白/绿/蓝/紫/金/红）、`grade_color`（`"#4ade80"` 这样的 hex），
`get_bag_info()` 的 `items[]` 同理。
**`atk_bonus` / `def_bonus` / `cooldown` 报的是「按品级算好之后」的值**，表现层不要再乘一次品级系数。
顶层另有 `"grade_system": true` —— 老 DLL 没有这个键（也没有 above 三个字段），
表现层据此决定画不画品级边框，而不是靠版本号猜。

**合成/升阶相关的三个标志位**（第六十二轮）：`get_bag_info()` 的 `items[]`、
`get_book_info()` 的 `placements[]` 与 `stash[]` **三处都**带

| 字段 | 含义 | 特例 |
|---|---|---|
| `is_potion` | 是不是红/蓝药水（`item_mergeable()`） | 深海灵药、深海炸弹 = `false` |
| `can_merge` | **这一次手势现在能不能合**（药水且未到红级） | 红级药水 = `false` |
| `can_upgrade` | 属不属于**可升阶类别**（`book_upgradable()` = 武器 ∪ 重盾） | 红级装备**仍是** `true`；真升不了由「已经是最高品级」兜底 |

⚠️ **`can_upgrade` 与 `is_weapon` 不是一回事**：珊瑚重盾（`BOOK_SHIELD`）
`can_upgrade = true` 而 `is_weapon = false`（`book_is_weapon()` 刻意没把 SHIELD 算进去，
它还被 `bag_add()` 的归一化和 `is_weapon` 字段用着）。
表现层若拿 `is_weapon` 当升阶判据，材料拖到重盾上会被**界面自己拦掉**，
玩家永远升不了防具，而且**没有任何报错**。
判据同理不许在 GDScript 里手写 `item_id == 1 || item_id == 2` —— 一律读 C++ 给的这三个字段。

### 3.2 `get_codex_info()`

游戏图鉴（第六十五轮，用户 m08021）。**纯只读快照，与当前存档无关** ——
图鉴不随进层变化。

```gdscript
{
  "monsters": [{id, name, sprite, hp, atk, def, gold, exp, is_boss}],   # 10 条
  "items":    [{id, name, sprite, desc, usable_in_combat,
                usable_out_of_combat, passive, is_material}],           # 15 条
  "books":    [{id, name, sprite, desc, w, h, is_weapon, can_upgrade}], # 12 条
  "grades":   [{grade, name, color, atk_pct, cd_delta,
                pierce, lifesteal_pct}],                                # 6 档
  "keys":     [{id, name, desc}]                                        # 3 种
}
```

⚠️ **为什么整张表由 C++ 吐**：图鉴上的每个数字（怪物 hp/atk/def、道具效果、
书页格数）都是**规则数据**，只存在于 C++ 的表里。表现层若自己维护一份
「图鉴表」，它一定会在某次调数值之后和真表分叉 —— 那正是玩家最快发现
「图鉴是骗人的」的路径。

`grades` 之所以给四个维度（`atk_pct` / `cd_delta` / `pierce` /
`lifesteal_pct`）而不是只给颜色：图鉴要能回答「紫和金差在哪」。

老 DLL 没有这个方法时 `GameApi.has_codex()` 返回 false，菜单显示
「这个版本的 C++ 还没有图鉴接口」而不是空列表。

---

### 3.1 `get_craft_info(book_index, bag_index)`（第六十三轮）

**为什么是「C++ 拼文字」而不是「C++ 给数据、界面拼文字」**：升阶/合成的规则本身
在 C++（`book_upgradable()` / `item_mergeable()` / `upgrade_material_for_grade()`），
界面复述一遍必然有一天跟规则走散，而且走散时**没有任何报错** ——
第六十二轮把 `is_weapon` 当升阶判据写错层，就是这个毛病的第一次发作
（详见 `docs/FIXES.md` 第六十二轮第五节）。所以这一轮把「说什么」也放进 C++。

```gdscript
# 返回字典（字段名冻结）
{
    "ok": bool,               # 查到了这件东西才算 true
    "reason": String,         # ok=false 时的一句人话，如「这件东西不在了」
    "kind": String,           # "upgrade" | "merge" | "material" | "none"
    "name": String,
    "grade": int,             # 0 = 不带品级
    "grade_name": String,
    "grade_color": String,    # #RRGGBB
    "capped": bool,           # 已到红级
    "next_grade": int,        # capped 时等于当前品级
    "next_grade_name": String,
    "need_item_id": int,      # 需要什么；不需要时 -1
    "need_item_name": String,
    "need_count": int,        # 升阶恒 1；合成 2（摆在书页上时 1）
    "have_count": int,        # 袋里已有几个
    "missing": int,           # 还差几个；ready 时 0
    "ready": bool,            # 现在够不够
    "title": String,          # ★ 一行标题
    "lines": Array[String],   # ★ 2~4 行正文
    # 实现另外还回 on_book / book_index / bag_index / target_grade（仅 material），
    # 头注释没列；写文档与探针以实现为准。
}
```

- **★ 表现层只许显示 `title` 与 `lines`。** 结构化字段是给探针和将来别的界面用的，
  **不是**让 UI 拿去二次判断的原料。能不能升、升到哪一级、要哪颗材料、够不够，
  一个字都不许在 GDScript 里重算。
- **`kind` 四值的判据**（全部在 `src/magic_game.cpp` 的 `get_craft_info()` 里）：

  | `kind` | 判据 | 覆盖对象 |
  |---|---|---|
  | `material` | `mt::is_upgrade_material(item_id)` | 5 种升阶材料（`ITEM_UP_*`） |
  | `upgrade` | `mt::book_upgradable(book_id)` | 三把武器 + 珊瑚重盾 |
  | `merge` | `mt::item_mergeable(item_id)` | 红药水 / 蓝药水 |
  | `none` | 其余 | 宝石 / 大剑 / 炸弹 / 灵药 / 回城卷轴（`ok` 仍为 `true`） |

  `ok=false` 时 `kind` 固定 `"none"`、`lines` 是**空数组**，但 `title` 仍然填那句原因 ——
  界面拿到就有一行可显示文字，不用自己分支。
- **只读**：不改任何游戏状态，并且**故意不调 `clear_action_logs()`**
  —— 玩家右键点一下只是想看看，不该把刚做完那步的提示冲掉。
  `tools/verify_craft.gd` 第 13 段专门守这条。
- **越界**（`book_index` 超出件数 / `bag_index` 越界或那格为空）：
  返回 `ok=false` + `title="这件东西不在了"`，**不抛错、不崩、不静默**。
- **不带 type、不走 `normalize_action()`**：`scripts/core/game_api.gd` 里的
  `get_craft_info()` 走的是 `_call_dict()`，**不需要**进 `ACTION_TYPES`
  白名单（白名单校验的是 `ActionResult.type`，这个查询根本没有 type）。
  这与「新增 type 必须进 `ACTION_TYPES`」那条规矩**不冲突** —— 那条只管动作。

---

## 4. `get_stats()` 返回字典

```gdscript
{
    "hp": 1000,
    "max_hp": 1000,
    "atk": 10,
    "def": 10,
    "gold": 0,
    "exp": 0,
    "level": 1,
    "exp_next": 20,      # 升到下一级所需经验
    "key_yellow": 1,
    "key_blue": 0,
    "key_red": 0,
    "floor": 1,
}
```

---

## 5. `get_tile_info(x, y)` 返回字典

```gdscript
{
    "type": 15,              # TileType 整数
    "walkable": false,       # 是否可直接走上去（不含战斗/开门结算）
    "sprite": "slime",       # 精灵资源名，表现层据此选图（见 §9 精灵名表）
    "monster_id": -1,        # 仅 TILE_MONSTER 有效，否则 -1
    "name": "史莱姆",        # 显示名
}
```
越界坐标：返回 `{"type": 1, "walkable": false, "sprite": "wall", "monster_id": -1, "name": "墙"}`。

---

## 6. `get_monster_info(x, y)` 返回字典

```gdscript
{
    "id": 3,
    "name": "骷髅兵",
    "hp": 220,
    "atk": 45,
    "def": 12,
    "gold": 20,
    "exp": 18,
    "sprite": "skeleton",
    # 预测（给玩家参考，经典魔塔会显示）：
    "can_defeat": true,        # 我方能否击杀
    "damage_taken": 140,       # 击杀后我方会掉多少 HP
    "safe": false,             # damage_taken == 0
}
```
非怪物格返回 `{}`。

---

## 7. 商店

`get_shop_info()`：
```gdscript
{
    "open": true,         # 玩家是否正站在商店界面（interact 触发后为 true）
    "refresh_cost": 20,   # 刷新一次的花费
    "columns": 5,
    "rows": 2,
    "items": [
        # 即时类：买完立刻改属性，不进袋子。amount 就是它加减的数量。
        {"index":0, "name":"黄钥匙", "desc":"黄钥匙 +1（立刻到手，不进袋子）",
         "cost":20, "kind":"key_yellow", "amount":1, "into_bag":false},
        # 物品类：买完进袋子，效果要摆上书页才生效。amount/kind 不表示效果。
        {"index":1, "name":"红药水", "desc":"进袋子。摆上书页后每 5 回合回 10% 生命上限（至少 300）",
         "cost":25, "kind":"hp", "amount":300, "into_bag":true},
        # 升阶材料：进袋子、不能吃，只能拖到武器上升品级。amount 恒为 0。
        {"index":2, "name":"淬潮石", "desc":"进袋子。升阶材料：把一件武器升到绿色品级",
         "cost":45, "kind":"atk", "amount":0, "into_bag":true},
    ]
}
```
`buy_shop_item(index)` 成功返回 `{"ok":true,"type":"shop_buy", ...}`，金币不足 `{"ok":false,"type":"shop_fail","log":["金币不足"]}`。

**补充约定（已确认）**：
- `items` **固定 10 项**（5 列 × 2 行），`index` 取 `0..9`；越界返回 `{"ok":false,"type":"shop_fail"}`。第六十一轮之前文档写「固定 5 项」，是 `SHOP_OFFER_COUNT` 从 5 改成 10 之后没跟着改的过期描述。
- **`into_bag` 是判断「买完到底发生了什么」的唯一依据**（第六十一轮新增）：
  - `into_bag == true` ⇒ 商品进袋子。`kind` / `amount` 是历史字段，**不表示效果**，`amount` 为 0 属正常。要看效果得看 `get_bag_info()` 里那件道具的 `desc`。
  - `into_bag == false` ⇒ 即时类商品，`amount` 就是它加减的数量，必然 > 0。
  - 表现层**不要**用「desc 里有没有『进袋子』」去猜，也不要按 `kind` 反推 —— 那是规则，必须由 C++ 说。
- `interact()` 在面前格不是 NPC / 商店时，返回 `{"ok":false,"type":"none"}`。

---

## 8. ActionResult 字典（**动作返回的统一结构**）

所有动作返回同一形状，表现层按 `type` 分支演出：

```gdscript
{
    "ok": true,                 # 动作是否产生了状态变化
    "type": "move",             # 见下表
    "log": ["获得了黄钥匙 ×1"],  # 本次新增日志（中文，可直接显示）
    "stats": { ... },           # 动作完成后的最新 stats（同 §4），省一次调用
    # --- 以下按 type 附加 ---
}
```

### type 取值

| type | 含义 | 附加字段 |
|---|---|---|
| `"none"` | 无动作（撞墙/无效） | — |
| `"move"` | 正常移动 | `from` `to` (`Vector2i`) |
| `"blocked"` | 撞墙 | — |
| `"combat"` | 与怪物战斗并获胜 | `damage_taken`(int) `monster`(dict,同§6) `killed`(bool) `exp_gain` `gold_gain` |
| `"combat_lose"` | 战斗会导致死亡（**不执行**，主角不动，血量不变） | `monster`(dict) `damage_taken`(int) |
| `"pickup"` | 拾取「即时资源」道具（钥匙 / 金币） | `item`(String 精灵名) `amount`(int) |
| `"bag_moved"` | 消耗品/装备收进背包（拾取成功） | `item_id`(int) `count`(int) `slot`(int) |
| `"bag_full"` | 背包已满，拾取失败，**格子保留、玩家不移动** | `item_id`(int) |
| `"bag_used"` | 使用道具成功 | `item_id`(int) `count`(int) `slot`(int) |
| `"bag_dropped"` | 丢弃道具成功 | `item_id`(int) `count`(int) `slot`(int) |
| `"bag_fail"` | 道具不可用 | `reason`(String) `item_id`(int) |
| `"door"` | 开门 | `door`(String: "yellow"/"blue"/"red") |
| `"door_locked"` | 缺钥匙，开门失败 | `door`(String) |
| `"stairs"` | 上下楼 | `dir`("up"/"down") `from_floor` `to_floor` |
| `"npc"` | 触发 NPC 对话 | `text`(String) |
| `"shop_open"` | 打开商店 | `shop`(dict, 同 §7) |
| `"shop_buy"` | 购买成功 | `index` `item_name` |
| `"shop_fail"` | 购买失败（金币不足 / 背包已满） | `index` `reason`(String，可选) |
| `"level_up"` | 升级（可与其他 type 共存时只作为 log，不单独返回） | — |
| `"book_placed"` | 道具摆上书页成功 | 见 `docs/BOOK_SPEC.md` |
| `"book_fail"` | 书页操作失败（放不下 / 不许跳级 / 不是同种药水…） | `reason`(String) |
| `"book_upgraded"` | **第六十一轮**：材料升阶成功 | `grade`(int) `book`(dict) `bag`(dict) |
| `"book_merged"` | **第六十二轮**：重复合成成功（两瓶同款同品级药水 → 一瓶高一级） | `item_id` `grade` `grade_name` `grade_color` `book_index` `bag_index` `book`(dict) `bag`(dict) |
| `"victory"` | 踏上 EXIT 通关 | — |
| `"game_over"` | HP 归零 | — |

> **注意**：升级不单独占一个 type，它作为 `"combat"` / `"pickup"` 的附注写进 `log`。
> **`"level_up"` 永远不会作为顶层 `type` 返回**（保留在取值表里只是为了完整性）。
> 表现层若想播升级动画，比对前后 `stats.level` 是否变大即可。
>
> **背包相关 type 的完整契约见 [`docs/BAG_SPEC.md`](BAG_SPEC.md)**（道具表、容量与堆叠、
> 拾取/使用/丢弃语义、商店联动、存档格式、`usable` / `usable_reason` 判定规则）。
> 其中 `"bag_full"` 的 `ok` 为 `false`（玩家没有移动、格子没有消耗），
> 其余四个 `bag_*` 的 `ok` 均为 `true`。
>
> **`get_craft_info()`（第六十三轮）不在上表里，也不该在。** 它是**只读查询**、
> 返回的不是 ActionResult、根本没有 `type` 字段，所以既不走 `normalize_action()`、
> 也不需要进 `ACTION_TYPES`。这条与「新增 type 必须进白名单」**不冲突**：
> 那条规矩管的是「动作」，查询不产生动作。见 §3.1。

### ⚠ 位置信息必须在调用 C++ **之前**取好
`ActionResult` 里的 `from` / `to` 是**事件发生的位置**。表现层若要播放
"消失动画 / 格子刷新 / 伤害飘字"，**必须用动作发起前算好的格子**，
不能用「当前玩家格 + 当前朝向」事后反推 —— 因为 C++ 在
`combat`（击杀后玩家会走进怪物格）、`door`（开门后走进去）、`pickup`（走进去）
等情形下**已经把玩家位置改了**，事后反推会指到错误的格子上。

推荐做法（`scripts/main.gd` 的实现）：
```gdscript
# 调 C++ 之前先记下来
var from_cell := board.player_cell()
var target_cell := from_cell + dir
var r := api.try_move(dir.x, dir.y)
# 把 ctx 一起传给演出层
_perform(r, {"from": from_cell, "target": target_cell})
```


---

## 8.1 逐回合战斗（新增）

**存在意义**：表现层要"挥剑持续砍"，而不是一次撞完。但战斗规则必须仍在 C++。

流程：
```gdscript
var b = api.begin_combat()          # type: "combat_begin" | "combat_lose" | "none"
if b.type == "combat_begin":
    while true:
        var st = api.combat_strike() # 每刀结算一次
        # st: my_damage / enemy_damage / monster_hp / monster_max_hp / killed / rounds
        播挥剑动画 + 掉血数字
        if st.killed: break
    var fin = api.end_combat()       # type: "combat"（清格 + 走进去）| "game_over" | "none"
```

**字段**

| 接口 | 返回 |
|---|---|
| `begin_combat()` | `combat_begin` + `monster` `monster_hp` `monster_max_hp`；打不过则 `combat_lose` + `monster` `damage_taken`（预测值） |
| `combat_strike()` | `combat_strike` + `monster_hp` `monster_max_hp` `my_damage` `enemy_damage` `killed` `rounds` `damage_dealt` `damage_taken` `hp` |
| `end_combat()` | `combat` + `damage_taken` `monster` `killed` `exp_gain` `gold_gain` `levels_gained` `rounds` `from` `to` |

**不变量（必须保持）**：用 `begin/strike*/end` 打完一整场，
最终 `hp` / `gold` / `exp` / `level` 必须与「直接用 `try_move` 撞进去」的结果**完全一致**。
`tools/verify_combat_edge.gd` 会校验这一点。

**朝向处理**：`begin_combat()` 会在玩家四向相邻格里找怪物（不只看朝向），
找到就把 C++ 的 `m_fx/m_fy` 同步过去 —— 这样鼠标点怪物也能开战。

**⚠ 攻击入口唯一**：`try_move()` 撞到怪物时**不会开战**，只返回
`{"type":"blocked","blocked_by":"monster"}`。要打怪必须显式走
`begin_combat → combat_strike* → end_combat`。
这样「走到怪物旁边」是安全的，不会误触发战斗。

---

## 8.2 怪物 AI（新增）

| 接口 | 说明 |
|---|---|
| `monster_turn()` | 推进一个怪物回合，本层所有怪物各行动一次 |
| `set_monster_ai_enabled(enabled)` | 开关 AI（测试时隔离变量用） |
| `is_monster_ai_enabled()` | 查询 |

`monster_turn()` 返回：
```gdscript
{
  "events": [
     # 攻击玩家
     {"kind":"attack", "monster_id":0, "sprite":"slime", "name":"史莱姆",
      "x":2, "y":5, "damage":10},
     # 游走
     {"kind":"move", "monster_id":1, "sprite":"bat", "name":"蝙蝠",
      "from_x":5, "from_y":5, "x":5, "y":6, "ate":true},
  ],
  "game_over": false,
  "log": ["史莱姆攻击了你，损失 10 HP"],
}
```

**行为规则（全部在 C++，表现层不得复制）**：
- 与玩家四向相邻 → 主动攻击（`敌攻 - 我防`，最低 0），不移动
- 否则沿**固定巡逻路线**走一格：每个怪物有一个确定方向（解析楼层时按坐标+楼层算出），
  走到头/撞墙就调头。**怪物不追玩家**，行为可预测
- 只能进空地或道具格；墙/门/楼梯/出口/怪物/玩家格不可进
- 塔主不巡逻
- 怪物剩余 HP 与巡逻状态随移动搬迁（`Cell.monster_hp / patrol_dir / patrol_back`）
- 完全确定性：同局面同结果，可复现可测试

**触发时机**：**由表现层按自己的定时器驱动**（`main.gd` 的 `MONSTER_TICK = 0.85s`），
不是跟随玩家动作。玩家不操作时怪物照样巡逻/攻击。

---

## 9. 精灵资源名表（表现层据 `sprite` 字段加载）

**地形 / 物件**
`floor` `wall` `stairs_up` `stairs_down` `door_yellow` `door_blue` `door_red`
`key_yellow` `key_blue` `key_red` `potion_red` `potion_blue` `gem_red` `gem_blue`
`gold` `sword` `shield` `npc` `shop` `exit`

**书页道具（第六十轮起，书页盘上的摆放件）**
`dagger` `spear` `elixir` `bomb` `revive` `scroll_tp`

**武器升阶材料（第六十一轮，进袋子、拖到武器上升品级）**
`gem_up_green` `gem_up_blue` `gem_up_purple` `gem_up_gold` `gem_up_red`
（颜色对齐 `src/book_data.h` 的 `grade_color()`，玩家看到晶簇是绿的、品级边框也是绿的）

**怪物**
`slime` `bat` `skeleton` `zombie` `orc` `golem` `wraith` `knight` `dragon` `boss`

**玩家**
`player`（3 张：`player_down` / `player_up` / `player_side`；`side` 一律朝右绘制，
朝左时由表现层用 `flip_h` 镜像 —— 不需要 `player_side_left` 之类的第四张）

美术交付到 `assets/sprites/<name>.png`。
**全部美术都是程序化生成的**（`tools/art/*.py`，用 `py tools/art/xxx.py` 重跑），
没有外部素材。新增素材后必须跑一次 `--headless --path . --import` 让 Godot 生成
`.import`，否则 `SpriteLib.tex()` 拿不到纹理、界面会静默退回纯色块降级。

---

## 10. 数值与内容规格

### 初始状态
`hp 1000 / max_hp 1000 / atk 10 / def 10 / gold 0 / exp 0 / level 1 / 黄钥匙 1`

### 战斗公式（**经典魔塔**，必须在 C++ 实现）
```
我方每回合伤害  pd = atk - m.def
敌每回合伤害    md = max(0, m.atk - def)
若 pd <= 0  → 无法击杀（can_defeat=false）
回合数          n  = ceil(m.hp / pd)
我方总损血      loss = md * (n - 1)      # 我方先手
若 hp - loss <= 0 → 无法战胜（combat_lose，不执行）
胜利后：hp -= loss; gold += m.gold; exp += m.exp
```

### 升级曲线
`exp_next(level) = 20 + (level-1) * 15`。升级时：`max_hp += 100; hp += 20; atk += 2; def += 2; level += 1`。
可连续升级（while exp >= exp_next）。

> **`hp += 20` 不是回满，这是刻意的。**
> 回满会把每一级的战斗损耗全部抹平，关卡难度完全体现不出来
> （实测：回满时从第 3 层起每层清完都是 100% 血量）。
> 调整这个值会直接改变整塔难度，改前请跑 `tools/check_difficulty.gd`。

### 楼层内容
共 **10 层**。每层 11×11。第 10 层放 `boss`，击败后 `exit` 出现/可进入。
每层必须有：楼梯（下楼/上楼）、若干怪物、若干道具、至少 1 扇需要钥匙的门。
数值曲线：1 层轻松 → 10 层紧张但可通关（**必须实际跑通验证可通关**）。

怪物品种与基础数值（**实际值以 `src/game_data.h` 的 `monster_table()` 为准**）：

| sprite | 显示名 | hp | atk | def | gold | exp |
|---|---|---|---|---|---|---|
| slime | 水母 | 70 | 70 | 0 | 1 | 4 |
| bat | 蝠鲼 | 320 | 92 | 0 | 3 | 8 |
| skeleton | 骨鱼 | 312 | 223 | 0 | 8 | 14 |
| zombie | 鹅颈藤壶 | 784 | 207 | 0 | 12 | 22 |
| orc | 龙虾 | 2616 | 202 | 0 | 20 | 32 |
| golem | 寄居蟹 | 1100 | 261 | 0 | 35 | 44 |
| wraith | 幽灵鱼 | 1002 | 411 | 0 | 40 | 58 |
| knight | 螃蟹 | 1672 | 389 | 0 | 60 | 74 |
| dragon | 鲨鱼 | 1350 | 526 | 0 | 100 | 92 |
| boss | 深海鮟鱇 | 2500 | 450 | 220 | 300 | 500 |

> ⚠️ **`sprite` 字段是贴图槽位名，不是怪物品种。** 显示名与形象早已全部换成深海生物，
> 但槽位名从第一版沿用至今（`assets/sprites/slime.png` 画的是一只水母）。
> 不要按 sprite 名字推断形象。
>
> ⚠️ **id0~id8 的 def 全是 0，这是刻意的**，不是漏填：def≠0 会让
> `(怪物 atk - 玩家 def)` 被抹成 0，实测旧表 41 场里 20 场零伤害 —— 就是玩家说的「一路平推」。
> 改之前先读 `src/game_data.h` 里那一大段注释和 `tools/check_difficulty.gd`。
>
> ⚠️ **每层只用一档怪**：F1,F2→id0 / F3→id1 / … / F9,F10→id8；ASCII 地图里的
> 数字字符映射是 `c - '1'`（`'0'` 是塔主）。参见 `src/level_data.cpp` 的 `decode_char`。
>
> ⚠️ id9 塔主数值被 `tools/selftest.gd` 硬锁（hp 2500 / atk 450 / def 220），不要改。

---

## 11. 文件归属（避免并行写冲突）

| 目录/文件 | 归属 |
|---|---|
| `src/register_types.*`、`CMakeLists.txt`、`CMakePresets.json`、`build.bat`、`clean.bat`、`.idea/`、`docs/`、`project.godot` | **Lead** |
| `src/` 下除 `register_types.*` 以外的**全部** .h/.cpp（含 `magic_game.h`） | **cpp-core** |
| `scenes/`、`scripts/` | **godot-ui** |
| `assets/`、`tools/` | **art** |

**不得跨范围写文件。**
