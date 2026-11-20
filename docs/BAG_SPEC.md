# 背包系统契约（BAG_SPEC）

> 本文件是**冻结契约**。C++ 逻辑层、GDScript 表现层、回归测试三方按此实现，
> 任何一方不得单方面改动字段名 / 枚举值 / 语义。
> 需求来源：用户 m16576 第 3 条「增加背包玩法」。

> ⚠️ **第六十轮（用户 m02503）起，本文档描述的「背包面板」已不存在。**
> 用户原话：「背包已经不存在了，删掉，之前你理解错了我的意图」。
>
> - `scripts/ui/bag_panel.gd` 整文件已删除，`scenes/main.tscn` 里的 `Overlays/BagPanel` 节点
>   与 `B` / `Tab` / `J` 三个开关入口一并移除。
> - **数据层完全没有变**：`src/bag_data.h`、`m_bag`、`get_bag_info()`、`use_item()` /
>   `drop_item()` / `use_all_items()` 全部保留，测试也照旧在跑。
> - 改动只在**表现层**：袋里的东西现在显示在右栏书页面板下方的**一个道具袋**里
>   （`scripts/ui/book_panel.gd`），图标可以拖到格盘上摆放 ——
>   书页的「未摆放区」本来就是 `m_bag`（一套账原则），所以这不是两套数据。
>
> 因此：**§1~§6（数据 / API / 结算 / 存档）仍然有效**，是权威契约；
> **§7.1 / §7.2 已作废**（它们描述的是被删掉的那个面板）；
> **§8 仍然有效**（`verify_bag.gd` 还在跑，只是面板相关段换成了
> `_t15_instant_bag_refresh()`），断言数 64 → 46。**§9 的文件归属表已过期**。

> ⚠️ **第六十一轮（用户 m04097）又加了两样东西，本文件已同步：**
> 1. **道具效果从固定值改成「按比例 + 下限」**（§1 的道具表、§2 的 sample 已改）：
>    红药水 10% 生命上限、蓝药水 +6% 上限、攻击宝石 +8%、防御宝石 **+2%**、炸弹削 25% 满血；
>    下限就是改革前的固定值，所以前期手感不变。**具体百分比见 `src/game_data.h` 的 `*_PCT`**。
> 2. **武器品级系统**：`ItemId` 追加 11..15 五种升阶材料（`ITEM_MAX` 11 → 16），
>    袋子格位多一个 `grade` 字段（§1 枚举、§6 存档已改）。品级本身是**书页/武器**的概念，
>    完整规则见 `docs/BOOK_SPEC.md` 的「品级系统」一节。

> ⚠️ **第六十二轮（用户 m05990 需求 3）再扩一次「谁带品级」，本文件已同步：**
> 1. **红蓝药水也带 `grade`** —— 来源是**重复道具合成**（2 件同款同品级 → 1 件高一级）。
>    所以 `BagSlot::grade` 的适用范围从「武器」扩到 **武器 / 防具 / 红蓝药水**，
>    归一化判据是 `item_gradeable()`（`src/book_data.h`），**不是 `book_is_weapon()`**。
> 2. **防具（珊瑚重盾）也能吃升阶材料**：`book_upgradable()` = 武器 ∪ 重盾。
> 3. 三个出口（`get_bag_info()` 的 items、`get_book_info()` 的 stash 与 placements）
>    各多三个字段：`is_potion` / `can_merge` / `can_upgrade`，语义见 §2。
> 4. 动作类型再多第六个：`book_merged`（§3）。

> ⚠️ **第六十三轮（用户 m06766 需求 2）加了一个只读查询，本文件已同步：**
> 1. **`get_craft_info(book_index, bag_index)`**（§2）：问「这件东西怎么升阶 / 怎么合成」，
>    一次返回拼好的 `title` + `lines`（字段表见 `docs/BOOK_SPEC.md` §6.1）。
>    它**不是动作**、不带 `type`、不进 `ACTION_TYPES`，也刻意不调 `clear_action_logs()`。
> 2. **`src/bag_data.h` 补上了 `upgrade_material_for_grade()`**（`:147`），它是
>    `upgrade_material_target_grade()`（`:120`）的反函数 —— 两张表必须成对，见 §1 的 ⚠️。

---

## 0. 设计目标

旧版的「踩到就生效」把所有决策都替玩家做了：药水到手立刻喝、宝石立刻吃掉。
玩家唯一的选择是「走哪条路」，而数值一旦宽裕就变成平推。

背包把这部分决策**还给玩家**：

1. **进包而不是立刻用** —— 药水 / 宝石 / 装备踩上去先进背包。
2. **有容量** —— `BAG_CAP = 12` 格、同类堆叠上限 `BAG_STACK_MAX = 9`。满了就捡不起来，
   逼玩家做「丢哪个」的取舍。
3. **能当场用** —— 战斗中（逐回合战斗）可以使用药水，这是背包最有价值的时刻。
4. **有语境限制** —— 传送卷轴战斗中不能用；炸弹必须面前有怪。

**难度侧必须配套**：背包让玩家可以把药水屯到关键战斗，等价于变强。
难度重做时以「药水屯到快死才喝」为最有利玩家模型来标定，否则又会平推。

---

## 1. C++ 数据结构（`src/bag_data.h`，新建）

```cpp
namespace mt {

enum ItemId {
    ITEM_NONE        = 0,
    ITEM_POTION_RED  = 1,   // 红药水
    ITEM_POTION_BLUE = 2,   // 蓝药水
    ITEM_ELIXIR      = 3,   // 深海灵药
    ITEM_GEM_ATK     = 4,   // 攻击宝石
    ITEM_GEM_DEF     = 5,   // 防御宝石
    ITEM_SWORD       = 6,   // 大剑
    ITEM_SHIELD      = 7,   // 大盾
    ITEM_BOMB        = 8,   // 深海炸弹
    ITEM_REVIVE      = 9,   // 潮汐之心
    ITEM_SCROLL_TP   = 10,  // 回城卷轴
    // ---- 以下 5 项为第六十一轮追加（武器升阶材料），追加在尾部以保旧存档 1..10 含义不变 ----
    ITEM_UP_GREEN    = 11,  // 淬潮石  → 武器升到绿级
    ITEM_UP_BLUE     = 12,  // 凝露珠  → 蓝级
    ITEM_UP_PURPLE   = 13,  // 深渊紫晶 → 紫级
    ITEM_UP_GOLD     = 14,  // 鎏金珊瑚 → 金级
    ITEM_UP_RED      = 15,  // 炽血珊瑚 → 红级
    ITEM_MAX         = 16   // 第六十一轮：11 → 16
};

constexpr int BAG_CAP       = 12;
constexpr int BAG_STACK_MAX = 9;

struct ItemDef {
    const char *name;                    // 中文名
    const char *sprite;                  // res://assets/sprites/<sprite>.png
    const char *desc;                    // 一句话说明（面板详情用）
    bool usable_in_combat;               // 逐回合战斗中能否使用
    bool usable_out_of_combat;           // 平时能否使用
    bool passive;                        // 被动生效（不主动使用）
};

inline const ItemDef &item_def(int id);      // 越界返回 ITEM_NONE 的定义
inline bool item_id_valid(int id);
}
```

| id | 名称 | sprite | 效果 | 战斗中用 | 平时用 | 被动 |
|----|------|--------|------|:--:|:--:|:--:|
| 1 | 红药水 | `potion_red` | 回复**生命上限的 10%**（下限 300，满血不可用） | ✓ | ✓ | |
| 2 | 蓝药水 | `potion_blue` | **生命上限 +6%**（下限 100），当前 HP 同加 | ✓ | ✓ | |
| 3 | 深海灵药 | `elixir` | HP 回满（满血不可用） | ✓ | ✓ | |
| 4 | 攻击宝石 | `gem_red` | **攻击 +8%**（下限 10） | ✓ | ✓ | |
| 5 | 防御宝石 | `gem_blue` | **防御 +2%**（下限 5） | ✓ | ✓ | |
| 6 | 大剑 | `sword` | ATK +50 | ✓ | ✓ | |
| 7 | 大盾 | `shield` | DEF +40 | ✓ | ✓ | |
| 8 | 深海炸弹 | `bomb` | 对**面前相邻**怪物削去**满血的 25%**（下限 400）、不触发还手 | ✓ | ✓ | |
| 9 | 潮汐之心 | `revive` | 致死时自动消耗、HP 回满并获得 1 回合无敌（不占主动使用） | | | ✓ |
| 10 | 回城卷轴 | `scroll_tp` | 传送回本层落点（出生格） | ✗ | ✓ | |
| 11 | 淬潮石 | `gem_up_green` | 升阶材料：把一件**武器或防具**升到**绿**级 | ✗ | ✗ | |
| 12 | 凝露珠 | `gem_up_blue` | 升阶材料：把一件**武器或防具**升到**蓝**级 | ✗ | ✗ | |
| 13 | 深渊紫晶 | `gem_up_purple` | 升阶材料：把一件**武器或防具**升到**紫**级 | ✗ | ✗ | |
| 14 | 鎏金珊瑚 | `gem_up_gold` | 升阶材料：把一件**武器或防具**升到**金**级 | ✗ | ✗ | |
| 15 | 炽血珊瑚 | `gem_up_red` | 升阶材料：把一件**武器或防具**升到**红**级 | ✗ | ✗ | |

> **1 / 2 / 4 / 5 / 8 是「按比例 + 下限」（第六十一轮，用户 m04097 需求 1）**：
> 效果 = `max(比例 × 基准, 旧固定值)`，**下限就是改革前的固定值**，所以前期与旧版逐格相同，
> 只有比例算出来更大时才生效。具体百分比见 `src/game_data.h` 的 `POTION_RED_HEAL_PCT` /
> `POTION_BLUE_MAXHP_PCT` / `GEM_RED_ATK_PCT` / `GEM_BLUE_DEF_PCT` / `BOMB_DMG_PCT`，
> 下限见紧挨着的 `POTION_RED_HEAL` / `POTION_BLUE_MAXHP` / `GEM_RED_ATK` / `GEM_BLUE_DEF` /
> `ITEM_BOMB_DAMAGE`（这五个常量现在只剩「下限」这一个作用）。
> **防御宝石为什么只有 2%**：`敌伤害 = 敌攻 − 我防` 是绝对减伤，比例成长是乘法的，
> 两者叠加后期就是「怪物打不动人」；`check_difficulty` 扫过 6% / 3% / 2%，只有 2 能过判据。
>
> 炸弹仍**不走 `pd` 公式**（否则后期 `atk` 一高又变成秒杀），而现在它也不是固定值了：
> 削的是怪物**满血**的 25%、下限 `ITEM_BOMB_DAMAGE = 400`。
> 但 `out_gold` / `out_exp` 仍按满血给，见下方 §4 注。

> **11–15 是第六十一轮新增的升阶材料**（`upgrade_material_target_grade()`：11→2、12→3、
> 13→4、14→5、15→6）：只能拖到**武器或防具**上（第六十二轮把珊瑚重盾也纳入，
> 判据是 `book_upgradable()` —— **不是** `book_is_weapon()`），`usable_*` 与 `passive` 全为 `false`，
> 也不能摆上书页。详见 `docs/BOOK_SPEC.md` 的「品级系统」一节。
>
> ⚠️ **`upgrade_material_target_grade()` 与 `upgrade_material_for_grade()` 必须成对存在**
> （第六十三轮补上后者，两个都在 `src/bag_data.h`）：
>
> | 函数 | 方向 | 表 |
> |---|---|---|
> | `upgrade_material_target_grade(item_id)`（`:120`） | 材料 → 品级 | 11→2、12→3、13→4、14→5、15→6；不是材料返回 **0** |
> | `upgrade_material_for_grade(grade)`（`:147`） | 品级 → 材料 | 2→11、3→12、4→13、5→14、6→15；白级 1 与越界返回 **`ITEM_NONE`** |
>
> 前者是「这颗材料能把装备升到第几级」（答玩家「这玩意儿干嘛用的」），
> 后者是「要升到这一级得用哪颗材料」（答玩家「还差什么」）。**任何一边漏改**，
> 就会出现「界面说需要淬潮石、拖过去却提示材料与下一品级不匹配」这种自相矛盾 ——
> 而这两句话分别由 `upgrade_book_item()` 与 `get_craft_info()` 输出，中间隔着一次界面刷新。
> 白级（1）是初始品级、不需要材料，所以 `for_grade(1)` 返回 `ITEM_NONE`。
> 两个函数的注释里都写了「反函数」这条约束，改表时一起改。
>
> 另外，`bag_data.h` 这一侧只写**数字**不写枚举（它不能 `include` `book_data.h`，会成环），
> 所以这两张表**没有任何编译期约束**把它们钉在一起 —— 同步靠人，改表时请把两个函数
> 连注释一起看。

---

## 2. C++ 公共 API（`MagicGame`，全部进 `REQUIRED_METHODS`）

```cpp
// 背包全量状态（面板渲染用）
Dictionary get_bag_info() const;

// 使用背包里第 index 格。返回 ActionResult（见 §3）
Dictionary use_item(int index);

// 丢弃背包里第 index 格 1 个。返回 ActionResult
Dictionary drop_item(int index);

// 把背包里所有「当前用得上」的道具依次用掉（供 autoplay / 难度基线用）。
// 返回 {"used": int, "kept": int}
Dictionary use_all_items();

// 只读查询：这件东西怎么升阶 / 怎么合成（第六十三轮）。
// book_index >= 0 → 看书页第 book_index 件（bag_index 忽略）；
// book_index <  0 → 看袋子第 bag_index 格。
// 不改任何状态，也故意不调 clear_action_logs()。字段表见 BOOK_SPEC §6.1。
Dictionary get_craft_info(int book_index, int bag_index);
```

> **`get_craft_info()` 的 `bag_index` 是「背包槽位」，不是堆叠里的第几件。**
> 也就是说它是 `get_bag_info()["items"][i]["index"]` 那个值（与 `use_item(index)` /
> `drop_item(index)` 同一个口径），**不是** `items` 数组的下标 —— 背包是紧凑数组，
> 两者通常相等，但删过中间一格之后就不一定了。
> 传越界下标或那一格为空时返回 `ok = false` + `title = "这件东西不在了"`，
> **不抛错也不静默**；界面拿到 title 就有一行可显示的文字。
>
> 还有一条**只读**约束：`get_craft_info()` 不消耗材料、不改品级、不产生日志。
> 玩家右键点一下只是想看看，不该把刚做完那步的提示冲掉（`clear_action_logs()`
> 是给「真的做了点什么」的动作准备的）。`tools/verify_craft.gd` 第 13 段专门守这条。

### `get_bag_info()` 返回结构（字段名冻结）

```gdscript
{
    "cap": 12,              # 容量
    "count": 3,             # 已占用格数（不是物品总件数）
    "items": [              # 只含非空格，按 index 升序
        {
            "index": 0,         # 槽位下标 0..cap-1
            "id": 1,            # ItemId
            "count": 2,         # 堆叠数量 1..9
            "grade": 0,         # 第六十一轮：品级（1..6，1=白）
                                #   第六十二轮：武器/防具/红蓝药水都带；其余恒 0
            "grade_name": "",   # 品级中文名（"白"/"绿"…，不带品级的为空）
            "grade_color": "",  # 品级色（"#4ade80" 等，不带品级的为空）
            "name": "红药水",
            "sprite": "potion_red",
            "desc": "回复 10% 生命上限（至少 300）",
            "usable": true,     # 当前是否可用（已综合血量/战斗状态/语境）
            "usable_reason": "", # usable 为 false 时的中文原因，如 "体力已满"
            "is_weapon": false,      # 第六十二轮：是不是三种武器（剑/匕/矛）
            "can_upgrade": false,    # 第六十二轮：属不属于可升阶类别（武器 ∪ 重盾）
            "is_potion": false,      # 第六十二轮：是不是红/蓝药水
            "can_merge": false,      # 第六十二轮：现在这一次手势能不能合成
        },
    ],
}
```

> **第六十二轮的三个新字段语义刻意不同，不要当成同义词**（判据一律由 C++ 给，
> 表现层不许自己写 `item_id == 1 || item_id == 2`）：
>
> | 字段 | 回答的问题 | 特例 |
> |---|---|---|
> | `is_weapon` | 是不是**武器**（`book_is_weapon()`：剑 / 匕 / 矛） | 珊瑚重盾 = **false** |
> | `can_upgrade` | 属不属于**可升阶类别**（`book_upgradable()` = 武器 ∪ 重盾） | 珊瑚重盾 = **true**；红级装备**也是 true**（真升不了由「已经是最高品级」兜底出 toast） |
> | `is_potion` | 是不是红/蓝药水（`item_mergeable()`） | 深海灵药、深海炸弹 = false |
> | `can_merge` | **这一次手势现在能不能成** | 红级药水 = **false**（合成手势没有中间反馈，界面要前置禁用） |
>
> 要点：**`can_upgrade` 与 `is_weapon` 不是一回事** —— 拿 `is_weapon` 当升阶判据，
> 会把「材料拖到重盾上」在界面层自己拦掉，玩家永远升不了防具，而且**没有任何报错**。

### 行为规则

1. **容量**：`count` 达到 `cap` 且没有可堆叠的同类槽 → 拾取失败、格子保留（同旧版满血喝药水的语义）。
2. **堆叠**：同 `id` **且同 `grade`** 且 `count < BAG_STACK_MAX` 的槽优先合并；否则占新格；满了再失败。
   （第六十一轮起判据从「`id` 相同」变成「`id` 与 `grade` 都相同」，见 `bag_find_stackable()` ——
   否则一把绿剑和一把白剑会叠成一格，品级就丢了。**第六十二轮药水也带品级**，
   同理白药水和绿药水不能叠：堆叠判据是 `id` + `grade` 两个键。）
3. **`usable` 判定**（`usable_reason` 同步给出原因）：
   - 被动道具（`ITEM_REVIVE`）→ `usable = false`，`usable_reason = "被动生效"`；
   - 红药水 / 灵药在满血时 → `usable = false`，`usable_reason = "体力已满"`；
   - 回城卷轴在逐回合战斗中 → `usable = false`，`usable_reason = "战斗中无法使用"`；
   - 炸弹在面前没有相邻怪物时 → `usable = false`，`usable_reason = "面前没有怪物"`；
   - 其余 → `usable = true`。
4. **使用成功**后 `count -= 1`，归零则**删掉该槽并把后面的槽前移**（背包保持紧凑，不留空洞）。
5. **`use_item` 失败**（`usable == false` 或 index 越界）返回 `{"ok": false, "type": "bag_fail"}`，
   并在 `data["reason"]` 给出与 `usable_reason` 相同的中文原因。
   （C++ 侧该字段放在 ActionResult 顶层，由 `normalize_action()` 归一化到 `data`，见 §3 末注。）

---

## 3. ActionResult 扩展（契约 §8）

`type` 新增五个取值，加入 `game_api.gd` 的 `ACTION_TYPES`：

| type | 含义 |
|------|------|
| `bag_moved` | 道具进入背包（拾取成功）。`data = {"item_id":int, "count":int, "slot":int}` |
| `bag_full`  | 背包满了，拾取失败、格子保留。`data = {"item_id":int}` |
| `bag_used`  | 道具使用成功。`data = {"item_id":int, "count":int, "slot":int}` |
| `bag_fail`  | 道具不可用。`data = {"reason":String, "item_id":int}` |
| `bag_dropped` | 道具丢弃成功。`data = {"item_id":int, "count":int, "slot":int}` |

> **第六十一轮又加了第六个 type：`book_upgraded`**（材料 → 武器升阶成功），
> `data = {"grade":int, "book":..., "bag":...}`。它同样必须出现在
> `scripts/core/game_api.gd` 的 `ACTION_TYPES` 里（当前在 :76），否则会被
> `normalize_action()` 改写成 `"none"` —— 表现成「升级成功了但界面毫无反应」。
>
> **第六十二轮再加第七个：`book_merged`**（两瓶同款同品级药水 → 一件高一级），
> `data = {"item_id":int, "grade":int, "grade_name":String, "grade_color":String,
> "book_index":int, "bag_index":int, "book":dict, "bag":dict}`。
> 同样必须进 `ACTION_TYPES`（当前 `scripts/core/game_api.gd:81`）——
> 漏了的话 C++ 真的把两瓶合了，界面却一片安静。**这个坑历史上踩过三次**
> （第四十八轮背包、第六十轮书页、第六十一轮升阶）。

> 注意：`bag_full` **不是**失败动作 —— 玩家没有移动、格子没有消耗，表现层要原地提示。
> `ok` 字段语义：`bag_full` 为 `false`，其余四个为 `true`。
>
> **`bag_dropped` 为什么单独一个 type，不并进 `bag_used`**：
> 表现层要按 type 决定演出（用道具要闪光效、丢道具只要一声轻响 + 卡片飞走），
> 而 `game_api.gd` 的 `normalize_action()` 是按 type 白名单做校验的。
> 把两者合成一个 type、靠 `data["dropped"]` 区分，就等于让类型分类信号降级成
> 「必须读 data 才知道是什么」，白名单那一层也就失效了。
> **新增 type 必须同时加进 `scripts/core/game_api.gd` 的 `ACTION_TYPES`**，
> 否则会被 `normalize_action()` 改写成 `"none"` —— 表现成「操作成功了但界面毫无反应」，
> 这是本项目最容易漏、也最难查的一类接线 bug。
>
> **`data` 的位置：两种形状都合法。**
> 上表写的是 `data = {...}` 子字典；**C++ 实现把 `item_id` / `count` / `slot` / `reason`
> 直接放在 ActionResult 顶层**（与 `ok`、`type`、`log`、`stats` 同级）。
> `game_api.gd` 的 `normalize_action()` 负责把这四个键归一化到 `data` 子字典，
> 因此**表现层一律只读 `data`**，两种返回形状都能正确工作。
> 新增 `bag_*` 字段时沿用这条约定：C++ 放顶层、`normalize_action()` 搬进 `data`，
> 不要在 C++ 里手写 `data` 子字典（会让 `log`/`stats` 之外的字段出现两套写法）。

---

## 4. 地图拾取的语义变更

`apply_pickup()` 对以下格子改为「进背包」而不是「立刻生效」：

| 格子 | 旧行为 | 新行为 |
|------|--------|--------|
| `p` 红药水 | 立刻 +300 HP | 进包 `ITEM_POTION_RED` |
| `P` 蓝药水 | 立刻 +100 maxHP | 进包 `ITEM_POTION_BLUE` |
| `g` 红宝石 | 立刻 ATK+10 | 进包 `ITEM_GEM_ATK` |
| `G` 蓝宝石 | 立刻 DEF+8 | 进包 `ITEM_GEM_DEF` |
| `A` 大剑 | 立刻 ATK+50 | 进包 `ITEM_SWORD` |
| `D` 大盾 | 立刻 DEF+40 | 进包 `ITEM_SHIELD` |

> 「旧行为」一列是**历史记录**（第一轮改背包时的样子），里面的 `+8` 是当时的
> `GEM_BLUE_DEF`。现在这两个值都只剩「下限」作用，实际效果按比例算 —— 见 §1 道具表。

**保持不变**：`y/b/r` 钥匙（计数器）、`$` 金币（计数器）。
理由：钥匙和金币是「即时资源」，进背包只会让 UI 多一堆格子而没有决策价值。

格子上的怪物残血（炸弹打的）写回 `Cell::monster_hp`，`monster_dict()` 的
`hp` 字段返回剩余血量，`max_hp` 返回表里的原始血量。

> **炸弹必须真的降低后续战斗代价，否则它就是个骗人的道具。**
> 旧的 `resolve_combat(int, int&, int&, int&) const` 只看 `monster_table()` 里的满血值，
> 所以光把残血写进格子、战斗结算仍按满血算，玩家扔完炸弹会发现打起来一模一样。
> 因此需要**新增**（不是修改）`resolve_combat_hp(mid, cur_hp, ...)`，让 `fight_at()` /
> `begin_combat()` 用格子里的残血算 `rounds`。
> 三条约束：
> 1. `resolve_combat()` 的签名与语义**一个字都不能改** —— 它是 `API_CONTRACT.md`
>    冻结的契约，`tools/check_def_vs_atk.gd` 直接调它做「零伤害层」判定。
> 2. `cur_hp <= 0` 必须当作「满血」处理（与 `Cell::monster_hp` 的 0 语义对齐），
>    否则会变成「0 回合秒杀」。
> 3. 残血怪的 `out_gold` / `out_exp` **按满血值给**，不按比例削减 —— 否则玩家会
>    拿炸弹把怪炸到残血再补刀，用炸弹换金币，变成刷钱工具。
>    炸弹的真正收益是**少掉血**，不是多拿钱。

---

## 5. 商店联动

`shop_pool()` 里的商品分两类（池子共 **19 条**，第六十一轮 14 → 19）：

- **物品类**（红药水 / 蓝药水 / 攻击宝石 / 防御宝石 / 深海大剑 / 珊瑚重盾 /
  深海灵药 / 利刃打磨 / 甲壳硬化 / **淬潮石 / 凝露珠 / 深渊紫晶 / 鎏金珊瑚 / 炽血珊瑚**）
  → **买下后进背包**；
- **即时类**（黄/蓝/红钥匙、深海珍珠 `+2+2`、塔灵祝福 `+300 maxHP`）→ 保持立刻生效。

进包类商品买的其实是：红药水→`ITEM_POTION_RED`、蓝药水→`ITEM_POTION_BLUE`、
深海灵药→`ITEM_ELIXIR`、深海大剑→`ITEM_SWORD`、珊瑚重盾→`ITEM_SHIELD`、
攻击宝石/利刃打磨→`ITEM_GEM_ATK`、防御宝石/甲壳硬化→`ITEM_GEM_DEF`、
**淬潮石→`ITEM_UP_GREEN`、凝露珠→`ITEM_UP_BLUE`、深渊紫晶→`ITEM_UP_PURPLE`、
鎏金珊瑚→`ITEM_UP_GOLD`、炽血珊瑚→`ITEM_UP_RED`**（池下标 14..18，见 `shop_pool_item_id()`）。
**背包满时购买失败**，返回 `{"ok": false, "type": "shop_fail"}`，`data["reason"] = "背包已满"`，不扣金币。
（C++ 侧该字段放在 ActionResult 顶层，由 `normalize_action()` 归一化到 `data`，见 §3 末注。）

---

## 6. 存档

`save_game` / `load_game` 的 JSON root 新增两个字段：

```json
"bag": [ {"id": 1, "count": 2}, {"id": 6, "count": 1, "grade": 2} ],
"grid": [ ... 已有 ... ]
```

`bag` 是**紧凑数组**（省略空格），读档时按顺序重新展开；`count` 超过
`BAG_STACK_MAX` 或 `id` 非法时**跳过该条**（容错，不报错）。
旧存档（无 `bag` 字段）必须能正常读，等价于空背包。

> **第六十一轮：武器条目多一个 `grade`**（`1`=白 … `6`=红；非武器恒 `0`、可省略）。
> 读档用 `ed.get("grade", mt::GRADE_WHITE)` —— **老存档缺 `grade` 时默认白级 1，
> 不能留 0**：`grade_atk_pct(0)` 返回 0，`grade_atk_bonus()` 跟着返回 0，
> 一把大剑的加成一夕归零。堆叠判据也随之变成「`id` 与 `grade` 都相同」。
>
> **第六十二轮：药水也会带 `grade`**（来自重复合成 —— 两瓶同款同品级合成一瓶高一级）。
> 归一化判据是 `item_gradeable()`（武器 ∪ 防具 ∪ 红蓝药水），不是 `book_is_weapon()`；
> 所以 `bag` 里出现 `{"id": 1, "count": 1, "grade": 2}`（绿级红药水）是合法的。
> 药水效果随品级放大（白级回 300，绿级回 420 = 300×140%）。

---

## 7. 表现层（GDScript）

> **本节（§7.1 / §7.2）已于第六十轮作废 —— 保留原文作为历史记录，不要再按它实现。**
> 现在的表现层是 `scripts/ui/book_panel.gd` 下半部分的**道具袋**：
> 一个 4 列的图标区，袋 ↔ 格盘全拖拽，悬停详情写在标题下的副标题行。
> 具体交互见 `README.md` 的「道具袋」小节与 `docs/FIXES.md` 第六十轮。
>
> **第六十三轮又加了一个入口：袋子里的图标可以右键问「这件怎么升 / 怎么合」** ——
> `_on_bag_icon_input()`（`scripts/ui/book_panel.gd:1239`）的右键分支排在左键之前，
> 因为以前这个回调只认左键（右键在 `button_index != LEFT` 处就被 return 掉了）。
> 弹出的是同一个 `_craft_box` 浮层，文字全部来自 C++ 的 `get_craft_info()` ——
> 表现层只排版，不判规则。浮层本身归 `docs/BOOK_SPEC.md` §7 管，本节只记「袋子图标也有右键」。

### 7.1 ~~新面板 `scripts/ui/bag_panel.gd`~~（已删除）

照 `scripts/ui/shop_panel.gd` 的结构写（它是卡片式面板范本）：

- 节点类型 `Control`，挂在 `scenes/main.tscn` 的 `Overlays` 下，节点名 `BagPanel`。
- 尺寸 `PANEL_W = 1180`、`PANEL_H = 780`（与商店一致，居中），`COLS = 4`、`ROWS = 3`
  （正好 12 格 = `BAG_CAP`），网格右侧是详情区。
- 信号：
  ```gdscript
  signal item_used(index: int)
  signal item_dropped(index: int)
  signal closed()
  ```
- 对外方法：`open_with(info: Dictionary) -> void`、`refresh(info: Dictionary) -> void`、
  `is_open() -> bool`、`close() -> void`。
- 每张卡片：图标（`SpriteLib.tex(sprite)`，缺图用 `MtPalette` 纯色块 + 名字首字）、
  名称、`×count` 角标；`usable == false` 的卡片整体压暗到 `modulate.a = 0.45`。
- 鼠标悬停 → 右侧详情（名称 / 说明 / 可用性 / `usable_reason`）；
  左键点击卡片 → 发 `item_used(index)`；右键点击卡片 → 发 `item_dropped(index)`。
- 键盘：`Esc` / `B` / `Tab` → `closed`；`←→↑↓` 移动选中；`Enter` 使用；`Delete` 丢弃。
- 空背包时中央显示「背包是空的」。
- 底部提示行：「左键使用 / 右键丢弃 / Esc 关闭」。

### 7.2 ~~`scripts/main.gd` 接线~~（已作废，`_bag` 引用已全部移除）

- 新增 `_bag` 引用（`$Overlays/BagPanel`）。
- `B` 键 / `Tab` 键切换开关；仅在「没有其他面板打开」时允许开。
- **面板互斥**：所有现存 `_shop.is_open() or _dialogue.is_open()` 判定（8 处，
  约在 413/475/582/856/985/998/1022/1041 行）都要加上 `or _bag.is_open()`。
- 打开时调 `_bag.open_with(_api.get_bag_info())`；每次动作后 `refresh`。
- 表现层**不得自己判断可用性**，一律读 `usable` / `usable_reason`。
- 顶部提示串改为：`方向键/WASD 移动    回车/空格 交互    B 背包    Esc 关闭`。

### 7.3 精灵

新增 4 张待画（其余复用现有）：`elixir`（深海灵药）、`bomb`（深海炸弹）、
`revive`（潮汐之心）、`scroll_tp`（回城卷轴）。
**第六十一轮再新增 5 张升阶材料**：`gem_up_green` / `gem_up_blue` / `gem_up_purple` /
`gem_up_gold` / `gem_up_red`（`shop_pool()` 与 `item_table()` 都用这几个 sprite 名）。
**缺图必须优雅降级**（`SpriteLib` 已支持返回 `null`），不得因缺图报错 ——
**第六十二轮现状：这 9 张（`elixir`/`bomb`/`revive`/`scroll_tp` + 5 张 `gem_up_*`）
连同 `book_table()` 用的 `dagger` / `spear` 都已经画好了**，
`assets/sprites/` 现有 45 张位图（41 张 96×96 + 3 张 256×256 主角 + 1 张 512×512 肖像）。
降级路径仍然保留：将来新增表项没配图时照样走纯色块 + 名字首字，不报错。

---

## 8. 回归

新增 `tools/verify_bag.gd`（第 20 套，**46 项断言**），末尾打印 `BAG_RESULT=PASS/FAIL`。
必须覆盖：

1. 初始背包为空（`count == 0`、`cap == 12`）。
2. 踩红药水 → 进包不进血（`hp` 不变、`count + 1`、`type == "bag_moved"`）。
3. 用红药水 → `hp` 增加、槽位消失、`type == "bag_used"`。
4. 满血用红药水 → `ok == false`、`type == "bag_fail"`、`reason == "体力已满"`。
5. 堆叠：连续捡 3 个红药水 → 1 个槽 `count == 3`（不是 3 个槽）。
6. 容量：塞满 12 格后再捡 → `type == "bag_full"`，且**格子仍在**（再捡一次还能触发）。
7. 丢弃 → `count` 减 1、`type == "bag_dropped"`；丢到 0 时槽位被移除且后面槽位前移。
8. 战斗中药水可用（`is_in_combat()` 为真时 `usable == true`）。
9. 战斗外回城卷轴可用、战斗中不可用（`usable_reason == "战斗中无法使用"`）。〔见下方①〕
10. 炸弹：面前有怪时可用并扣怪物血、无怪时 `usable == false`。〔见下方①〕
11. 被动道具 `ITEM_REVIVE` 的 `usable == false`。〔见下方①〕
12. 存档：存 → 改背包 → 读 → 背包还原（`id`/`count` 逐项比对）。
13. 旧存档兼容：写一份不含 `bag` 字段的 JSON → 读档成功、背包为空。
14. `use_all_items()` 能一次用光可用的、保留不可用的（满血药水留下）。

> **① ⑨⑩⑪ 的现状：降级为「类型白名单检查」，未真验运行时行为。**
> 这三条验证的是**回城卷轴（id=10）/ 深海炸弹（id=8）/ 潮汐之心（id=9）**。
> 当前地图与商店**一件都不产出**这三样，`verify_bag.gd` 拿不到实物，
> 于是 `_slot_of()` 落空、走到 `_type_whitelist_check()` 降级路径：
> 只校验「`BAG_SPEC` 里声明了这个 id 与 sprite、类型名对得上」，
> 并在日志里明确打印 `note ⑨/⑩/⑪ 仅完成类型白名单检查，**未真验**运行时行为`。
> **降级不等于验过** —— 故意把跳过写成 note 而不是 ok，避免伪装成通过。
>
> 这三件道具的运行时行为由 **C++ 侧的一次性探针**覆盖过（炸弹削血 400 且永不击杀、
> `damage_taken` 严格下降、战斗复用残血；卷轴战斗中不可用；潮汐之心致死自动消耗 +
> 1 回合无敌）。**等地图或商店真正产出这三件道具后，`_slot_of()` 会命中，
> 真路径自动接管，`verify_bag.gd` 无需改动**（保持现有 `if slot < 0` 分支结构即可）。
>
> 〔附带〕⑥ 的「塞满 12 格」同属这一类：单层道具数量不足以填满背包时会降级为
> 「结构检查」（只验 `bag_full` 在白名单里、不会被改写成 `none`），日志同样标 `note`。

加进 `tools/regression.sh`：`ORDER` 末尾加 `verify_bag`，`MARKERS` 加 `|BAG_RESULT`。

> **第六十一轮的品级/升阶不在这 14 条里**：`verify_bag.gd` 目前**没有任何**
> `grade` / `ITEM_UP_*` 断言（grep 零命中），`verify_book.gd` 也没有。
> 品级系统由 `tools/verify_grades.gd` 单独覆盖（白装基线、升绿后
> `atk_bonus = 50×140% = 70`、跳级被拒、非武器不能升阶、取下仍绿、存档往返、
> 老存档缺 `grade` → 1、每 3 只怪掉 1 颗材料），末尾打印
> `GRADES_ASSERTIONS=<n>` / `GRADES_RESULT=PASS|FAIL`。
>
> **第六十二轮又多一套 `tools/verify_merge.gd`（第 28 套，75 项，下界 52）**：
> 重复合成（2 件同款同品级药水 → 1 件高一级）+ 防具升阶（珊瑚重盾 40→56→160）+
> 三个出口的 `is_potion`/`can_merge`/`can_upgrade` 一致 + 存档往返。
> 回归总数随之 27 → **28 套**。品级这条线现在由 `verify_grades` + `verify_merge` 两套一起守。
>
> **第六十三轮再加一套 `tools/verify_craft.gd`（第 29 套，56 项，下界 48）** ——
> 它验的是 `get_craft_info()` 的**规则层**，其中第 1 / 2 / 3 / 4 / 5 / 6 / 7 / 8 段
> 都与本文件的 `ITEM_UP_*` 材料有关（材料自身报「升到第几级」、武器与防具各自
> 「还差哪颗」、袋里够不够、红级封顶）。这套探针正是「`upgrade_material_target_grade()`
> 与 `upgrade_material_for_grade()` 必须成对」那条约束的自动化守卫：
> 两表一旦走散，这里会先红。回归总数随之 28 → **29 套**。

---

## 9. 文件归属（第六十轮已过期，见文首提示）

| 文件 | 归属 |
|------|------|
| `src/bag_data.h` | 新建（cpp-core 写） |
| `src/magic_game.h` / `src/magic_game.cpp` | cpp-core |
| `docs/BAG_SPEC.md` | Lead（契约）+ cpp-core（收尾修订） |
| `scripts/ui/bag_panel.gd` | godot-ui |
| `scenes/main.tscn` / `scripts/main.gd` / `scripts/core/game_api.gd` | godot-ui |
| `tools/verify_bag.gd` / `tools/regression.sh` | godot-ui |
| `assets/sprites/{elixir,bomb,revive,scroll_tp}.png` + `tools/art/make_bag_icons.py` | art |
