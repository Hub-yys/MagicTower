# 书页（Book Page）契约 —— 背包乱斗式装备系统

> 替代原 `docs/BAG_SPEC.md` 的“扁平 12 格清单”设计。
> 玩家原话（m20518）：「我说的背包不是这个意思，是加上背包乱斗那个机制，书页上可以放置各种武器、道具，战斗时自动使用这个武器、道具」

## 0. 一句话定义

**书页 = 一张 N×M 的格子盘。武器/道具占据若干格，玩家把它们摆上去；战斗时每件道具按自己的冷却自动开火，玩家只负责摆和升级，不负责点。**

与旧背包的三个本质差别：

| | 旧背包（要废弃） | 书页（本契约） |
|---|---|---|
| 空间 | 12 个格子，每格装一堆同样的东西 | N×M 网格，**形状占格**，塞不下就是塞不下 |
| 时机 | 玩家在面板里点「使用」 | 战斗中**自动**按冷却触发 |
| 策略 | 带什么 | **怎么摆**（放得下才有位置，先放谁后放谁） |

## 1. 已确认的四个设计决策（用户 m20563 回答）

| 问题 | 用户选择 | 含义 |
|---|---|---|
| 格子形状 | **多格形状** | 剑 1×3、盾 2×2、药水 1×1，形状本身是资源 |
| 摆放有无意义 | **不要相邻加成，放得下就行** | 不做邻接规则；位置唯一的约束是「不能重叠、不能越界」 |
| 战斗模型 | **逐回合自动开火** | 每件道具有冷却；每回合轮到的自动触发；结算必须**确定性**（可存档、可回归测试） |
| 旧道具 | **全部改成书页道具** | 红/蓝药水、宝石、大剑、大盾、炸弹、潮汐之心、回城卷轴全部变成可摆放物件 |

## 2. 数据结构（`src/book_data.h`，新建）

```cpp
namespace mt {

// ---- 物件编号（数值冻结，存档与 GDScript 按这些数字走）----
// ★ 第六十一轮：武器（剑/匕/矛）的数值**不再是固定值**，由「品级」现算：
//   攻 = grade_atk_bonus(base, grade)，白级 100% → 红级 400%；见 §4.5「品级系统」。
//   下面注释里的「攻+50 / +15 / +35」是**白级**（grade=1）的基准值 base。
enum BookItemId {
    BOOK_NONE        = 0,
    BOOK_SWORD       = 1,   // 深海大剑      1×3  base攻+50  冷却 3  开火件（伤害随品级成长）
    BOOK_SHIELD      = 2,   // 珊瑚重盾      2×2  防+40(base) 冷却 —  常驻；防御**随品级** 40→56→160（第六十二轮）
    BOOK_DAGGER      = 3,   // 淬毒短匕      1×2  base攻+15  冷却 2  开火件（伤害随品级成长）
    BOOK_SPEAR       = 4,   // 骨刺长矛      1×3  base攻+35  冷却 4  开火件；紫级以上破防
    BOOK_GEM_ATK     = 5,   // 攻击宝珠      1×1  攻 +8%(≥10) 冷却 —  常驻（与攻击宝石同一条公式）
    BOOK_GEM_DEF     = 6,   // 防御宝珠      1×1  防 +2%(≥5)  冷却 —  常驻（与防御宝石同一条公式）
    BOOK_POTION_RED  = 7,   // 红药水        1×1  —      冷却 5  开火：回 10% 生命上限（至少 300），消耗 1 层
    BOOK_POTION_BLUE = 8,   // 蓝药水        1×1  —      冷却 6  开火：生命上限 +6%（至少 100）
    BOOK_ELIXIR      = 9,   // 深海灵药      1×2  —      冷却 12 开火：回满 HP，消耗
    BOOK_BOMB        = 10,  // 深海炸弹      2×2  —      冷却 8  开火：怪物掉 25% 满血（至少 400，可击杀）
    BOOK_TIDE_HEART  = 11,  // 潮汐之心      2×2  —      冷却 —  被动：致死时消耗「耐久」复活，HP 回满
    BOOK_SCROLL_TP   = 12,  // 回城卷轴      1×1  —      冷却 —  非战斗物件，点击使用
    BOOK_MAX         = 13
};

constexpr int BOOK_W = 6;      // 书页宽（格）
constexpr int BOOK_H = 5;      // 书页高（格）
constexpr int BOOK_CELLS = BOOK_W * BOOK_H;

struct BookItemDef {
    const char *name;        // 中文名
    const char *sprite;      // res://assets/sprites/<sprite>.png
    const char *desc;
    int w, h;                // 占格尺寸（1..BOOK_W / 1..BOOK_H）
    int atk_bonus;           // 常驻攻击加成
    int def_bonus;           // 常驻防御加成
    int cooldown;            // 0 = 非常驻非开火（被动/工具），>0 = 每 N 回合开火一次
    int durability;          // 初始耐久（0 = 无限），每开火一次 -1
};

// 书页上的一件已摆放物件。
// origin 是左上角格坐标；同一本书里所有物件的 origin 互不重叠。
struct BookPlacement {
    int id = BOOK_NONE;
    int x = 0;          // 左上角列
    int y = 0;          // 左上角行
    int cooldown_left = 0;   // 剩余冷却回合（0 = 下回合可开火）
    int durability_left = 0; // 剩余耐久（0 = 已耗尽，但仍在书页上）
    int grade = 0;           // ★ 第六十一轮：品级 1..6（1=白，0=未标定）
};
```

**`grade` 是「这一件」的属性，不是物件类型的属性**：同一把大剑，书页上这件是绿级、
袋子里那件是白级，各自独立；`remove_book_item()` 时品级跟着回袋子。
**数值/冷却/特效全部由 `grade` 现算，不把算好的结果写回**（写回就会在品级公式
调整后变成两份互相矛盾的真相）。

**为什么用「左上角 + 尺寸」而不是存整张占格表**：存档只需 4 个 int/件；碰撞检测由 `id → def.w/h` 推出；挪动时改两个数即可。整张表是派生数据，存了就要维护同步。

## 3. 搬动与放置规则

- `place_item(index_or_item_id, x, y)`：检查 ① 边界 ② 与已有物件**矩形不重叠**。失败返回 `book_fail` + `reason`。
- `move_item(index, x, y)`：同 place，但忽略自己当前占位。
- `remove_item(index)`：从书页拿回「未摆放区」（不是丢弃）。
- **道具本身不做旋转**（用户要的是"放得下就行"，旋转会增加一半的交互成本而策略收益很小）。
  注意区分：**书页本体**是可以旋转的（第六十轮 m02755，见 §3.1 末尾的 ⚠️ 与 §7）。
- 空间不够时放置失败，物件留在未摆放区，不丢失。

### 3.1 书页形状表与唯一的几何闸门 `book_fits()`

九种书页形状（`src/book_data.h` 的 `page_table()`，下标即 `BookPageShapeId`）。
表中宽高是 `rot = 0` 的**包围盒**，格数才是真实占用：

| `shape` | 枚举 | 中文名 | 格数 | `rot=0` 包围盒 | 旋转 90° 后包围盒 |
|---:|---|---|---:|---|---|
| 0 | `PAGE_NONE` | 空 | 0 | 1×1 | — |
| 1 | `PAGE_LINE2` | 短页 | 2 | 2×1 | 1×2 |
| 2 | `PAGE_LINE3` | 长条页 | 3 | 3×1 | 1×3 |
| 3 | `PAGE_ANGLE3` | 折角页 | 3 | 2×2 | 2×2（形状变了，包围盒不变） |
| 4 | `PAGE_LINE4` | 长页 | 4 | 4×1 | 1×4 |
| 5 | `PAGE_BLOCK4` | 方页 | 4 | 2×2 | 2×2（**四次都一样 ⇒ `page_rot_changes()` 为 false**） |
| 6 | `PAGE_TEE4` | T 形页 | 4 | 3×2 | 2×3 |
| 7 | `PAGE_ELL4` | L 形页 | 4 | 2×3 | 3×2 |
| 8 | `PAGE_ESS4` | S 形页 | 4 | 3×2 | 2×3 |

**契约**：任何形状 × 任何 `rot` 的包围盒都必须**整块**落在 `6×5` 内。
`mt::book_fits(x, y, w, h)`（`src/book_data.h:37`）就是这件事的**唯一职责点**
（`x >= 0 && y >= 0 && x + w <= BOOK_W && y + h <= BOOK_H`）——
它没有第二个副本，也不许有；下面四条路径全部共用这一个闸门：

1. **摆放道具** —— `place_book_item()`（`src/magic_game.cpp:2839`）→ `book_cell_blocked()`
   （定义 `:2219`，内部的 `book_fits()` 在 `:2220`）。
   越界后再调一次 `book_fits()` 只为**分辨失败原因**：「超出书页范围」还是「这里没有书页」（`:2910`）。
2. **移动道具** —— `move_book_item()`（`:2949`）→ 同上 `book_cell_blocked()`，
   失败原因同样靠 `book_fits()` 分辨（`:2960`）。
3. **铺页 / 移页 / 转页** —— `book_page_ok()`（`:2314`）先判包围盒、再逐格判占用；
   `place_book_page()`（`:2463`）与 `move_book_page()`（`:2504`）借它分辨
   「超出书页范围」还是「这里已经有一张书页了」。
4. **读档** —— `load_game()` 逐条校验 `book` 数组时直接调 `book_fits()`（`:4041`），
   越界条目**静默跳过**，不把整个存档判成坏档。

⚠️ **「摆得下」和「转得动」不是同一个判定**：旋转后包围盒会变（3×1 → 1×3、2×3 → 3×2），
摆下时放得下，转完可能放不下 —— 这正是 R 键 / 右键被拒的最常见原因（见 §7 的 R 键那段）。

## 4. 战斗模型（逐回合自动开火）

### 4.1 结算必须确定性

不能用真实时间做冷却（存档/回归测试都无法复现）。**用「回合数」做冷却**。

### 4.2 一次战斗的流程

```
begin_combat()   -> 冻结怪物 AI，计算入场属性，回合计数 = 0
combat_strike()  -> 推进一个回合，返回本回合每件道具的开火记录
end_combat()     -> 收尾：怪物死亡写回格子、结算经验金币、解冻 AI
```

每个回合依次做：

1. `round += 1`
2. **我方阶段**：先算常驻加成（`atk_total = m_atk + Σ atk_bonus`），
   然后遍历书页上所有 `cooldown > 0` 且 `cooldown_left == 0` 的物件，按 `(y, x)` 顺序开火：
   - 伤害类：`dealt += ...`
   - 治疗类：`hp = min(max_hp, hp + heal)`
   - 消耗类：`durability_left -= 1`，减到 0 就停止再开火（物件**不消失**，留在书页上作纪念/占位）
   - 开火后 `cooldown_left = cooldown`
3. **怪物阶段**：如果怪物还活着，`hp -= max(0, m.atk - def_total)`
4. 所有 `cooldown_left > 0` 的物件 `-= 1`

胜负判定：怪物 HP ≤ 0 ⇒ `killed`；我方 HP ≤ 0 ⇒ `combat_lose`（潮汐之心在此刻尝试救）。

### 4.3 与旧公式的关系

旧的「一击定胜负」（`resolve_combat_hp`）**保留**，用于：
- `tools/check_def_vs_atk.gd` 的静态校验（它需要「不考虑书页」的裸数值对比）
- `begin_combat` 里的「能不能打」预判（避免进战斗才发现打不过）

但真正的伤害结算走逐回合。

### 4.4 数值口径

`resolve_combat_hp` 的旧语义是「我方先手，怪物还手 rounds-1 次」。
逐回合实现必须**复现同样的比值**，否则难度曲线和 29 套回归全部失效。

**关键不变式**：无书页（或书页为空）时，逐回合结算的最终掉血必须等于
`md * (ceil(hp / pd) - 1)`。写进 `tools/verify_book.gd` 的第一条断言。

### 4.5 品级系统（第六十一轮，用户 m04097 需求 2）

> 白级（`GRADE_WHITE = 1`）的倍率刻意取 **100%**，这样「全白装」的初始状态与
> 第六十轮标定的难度曲线**逐格相同** —— 引入品级不改任何既有数值，只提供上涨空间。

**六档品级**（`enum BookGrade`，`src/book_data.h`）：

| 值 | 枚举 | `grade_name()` | `grade_atk_pct()` | `grade_cd_delta()` | `grade_has_pierce()` | `grade_lifesteal_pct()` | `grade_color()` |
|---:|---|---|---:|---:|:--:|---:|---|
| 0 | `GRADE_NONE` | 无 | 0 | — | — | — | `#7f8c8d` |
| 1 | `GRADE_WHITE` | 白 | 100% | 0 | ✗ | 0 | `#e6e9ec` |
| 2 | `GRADE_GREEN` | 绿 | 140% | 0 | ✗ | 0 | `#4ade80` |
| 3 | `GRADE_BLUE` | 蓝 | 190% | 0 | ✗ | 0 | `#60a5fa` |
| 4 | `GRADE_PURPLE` | 紫 | 250% | −1 | ✓ | 0 | `#c084fc` |
| 5 | `GRADE_GOLD` | 金 | 320% | −2 | ✓ | 20% | `#fbbf24` |
| 6 | `GRADE_RED` | 红 | 400% | −2 | ✓ | 30% | `#f87171` |

**品级同时决定三件事**：

1. **数值** — `grade_atk_bonus(base, g) = (base * grade_atk_pct(g) + 50) / 100`（四舍五入）。
   例：大剑 base 50，白级 50、绿级 70（`50×140%`）、红级 200（`50×400%`）。
   `pct <= 0` 直接返回 0 —— 这正是**品级绝不能留 0** 的原因。
   这张表名字叫 `atk`，语义其实是「**装备主属性倍率**」：
   **第六十二轮起防御也走它**，珊瑚重盾白 40 → 绿 56（`40×140%`）→ 红 160（`40×400%`），
   `stats.def` 从 50 → 66 → 170（基础 10）。实现见 `book_piece_def_of()` 里的
   `grade_scaled_amount(d.def_bonus, grade)`。
   （宝石类不走这张表：攻击/防御宝珠仍按 `gem_atk_gain()` / `gem_def_gain()` 现算。）
2. **冷却** — `grade_cooldown(base_cd, g) = base_cd + grade_cd_delta(g)`，**下限 1**。
   下限是因为 `cooldown == 0` 的语义是「常驻件」，冷却被减到 0 会让一把剑凭空变成常驻。
   `base_cd <= 0` 的常驻件**不吃缩减**（直接返回 0）。
3. **特效** — 紫级起 `grade_has_pierce()` 为真：开火时**无视怪物防御**
   （实测只有对塔主 `def = 220` 看得出差别，杂兵 `def` 恒 0）；
   金级起 `grade_lifesteal_pct()` 让该件开火时按伤害的 20%（红 30%）回血。

**升阶规则**（`upgrade_book_item(material_index, book_index, bag_index)`）：

- 消耗**专属材料**，物品本身**不消耗**：淬潮石(`ITEM_UP_GREEN`=11)→绿、
  凝露珠(12)→蓝、深渊紫晶(13)→紫、鎏金珊瑚(14)→金、炽血珊瑚(15)→红。
- **不许跳级**：`want_grade != 当前品级 + 1` 直接拒绝，`reason = "材料与下一品级不匹配"`。
  红级封顶（「已经是最高品级」）。
- **武器和防具都能升阶**（第六十二轮扩的）：判据是 `book_upgradable(book_id)` =
  `book_is_weapon()`（剑/匕/矛）`|| book_id == BOOK_SHIELD`。
  ⚠️ **`book_is_weapon()` 一字未动** —— 它还被 `bag_add()` 的归一化和 `get_book_info()`
  的 `is_weapon` 字段用着，把 SHIELD 塞进去会连带改掉那两处的语义。
  所以「能不能升阶」与「是不是武器」是**两个不同的问题**：珊瑚重盾
  `can_upgrade = true` 而 `is_weapon = false`。表现层必须读 `can_upgrade`，读 `is_weapon` 会把
  材料拖到重盾上**在界面层自己拦掉**，玩家永远升不了防具，而且**没有任何报错**。
  宝石、药水不是可升阶类别（`reason = "只有武器可以升阶"`）。
- **材料在失败路径上一颗都不扣** —— 三段校验全部通过后才 `count -= 1`。
- 材料**也不能摆上书页**（`can_place` 恒 false），拖到空白格只会 toast
  「升阶材料要拖到**武器或防具**上」。

**材料来源**：

- **击杀掉落**：`m_kills` 每满 **3** 只（`kKillPerDrop`）掉一颗，种类按当前层
  （`material_for_floor()`）：F1-2 淬潮石、F3-4 凝露珠、F5-6 深渊紫晶、F7-8 鎏金珊瑚、F9+ 炽血珊瑚。
  袋子满时**不掉**（不卡玩家、也不 push 提示）。
- **商店**：`shop_pool()` 池下标 14..18，价格 45 / 90 / 170 / 300 / 520 金。

**交互**：把袋子里的材料**拖到武器上**（书页上的武器或袋子里的武器都行）即升阶。
`book_panel.gd` 的 `_on_drop()` 里材料**必须先于「摆放」分流** —— 否则材料会被当普通道具
去找空位，而它的 `can_place` 恒 false，玩家只会得到「放不下」。

**UI**：书页上的武器画一圈**品级色描边**（`grade_color`）、袋子图标用品级色边框、
副标题前缀 `[绿]`。**不给贴图换色** —— 贴图是玩家认东西的唯一凭据，
染成绿/红就变成另一件东西了。

**现有 API 与品级的关系**：

- `book_piece_atk_of(book_id, grade)` / `book_piece_def_of(book_id, grade)` 就是「现算」的入口：
  武器走 `grade_atk_bonus(base, grade)`；**攻击/防御宝珠走 `gem_atk_gain(gem_atk_base())` /
  `gem_def_gain(gem_def_base())`** —— 与 `apply_item_effect()` 吃宝石时**同一个函数**，
  否则会出现「摆上书页比直接吃掉还少」的不一致。⚠️ **珊瑚重盾不属于上面两类** ——
  它走的是 `grade_scaled_amount(d.def_bonus, grade)`（第六十二轮起防御也随品级），
  白 40 → 绿 56 → 红 160；**不要说它「固定 `SHIELD_DEF`」**，那是第六十一轮的说法，已作废。
- `get_book_info()` 的每个 placement 输出 `grade` / `grade_name` / `grade_color` /
  已算好的 `atk_bonus` / `cooldown` / `pierce` / `lifesteal_pct`，表现层不需要自己算。
- `place_book_item()` 从袋子里取货时，若同 id 有多件，取 **grade 最高**的那件摆上。
- 升阶成功返回的 `type` 是 **`book_upgraded`**，必须出现在 `game_api.gd` 的 `ACTION_TYPES` 里。
- **老存档兼容**：读档 `ed.get("grade", mt::GRADE_WHITE)` —— 缺 `grade` 时给**白级 1**，
  绝不能留 0（`grade_atk_pct(0) = 0` ⇒ 加成一夕归零）。

### 4.6 宝石比例的基准是「扣掉宝石贡献之后的基础属性」

**这是第六十一轮最容易踩错的一条**：攻击/防御宝石改成按比例后，
比例的基准**不是**当前属性，而是 `gem_atk_base() = m_atk - m_gem_atk_gain` /
`gem_def_base() = m_def - m_gem_def_gain`（`src/magic_game.h`）。

按整条属性算的话，20 颗宝石会**复利**成 `1.08^20 ≈ 4.7` 倍：
实测把 F10 的攻击推到 **956**、防御推到 **526**，怪物完全打不动人。
扣掉宝石累计贡献之后，第 N 颗宝石的收益始终只作用在「非宝石部分」上，不会自我喂养。

副作用（要认）：这也意味着**宝石的收益不随先前吃掉的宝石变大**，
连吃 20 颗的总收益接近线性而不是指数 —— 这是刻意的。

### 4.7 重复道具合成（第六十二轮，用户 m05990 需求 3）

用户的原话被截断了三次才说清，最后定案：**「同款同品级的两件 → 合成一件高一级」**。
一句话区分两条升级路线：

| 路线 | 吃什么 | 管哪些 | 入口 |
|---|---|---|---|
| **组合合成**（第六十一轮） | 5 种专属升阶材料 `ITEM_UP_*` | 武器 + 防具（第六十二轮扩到防具） | `upgrade_book_item()` |
| **重复合成**（第六十二轮） | **另一件自己** | **只有红药水 / 蓝药水** | `merge_book_item()` |

- **只有红药水、蓝药水**走重复合成：`item_mergeable(ITEM_POTION_RED || ITEM_POTION_BLUE)`。
  **深海灵药、深海炸弹刻意不在列** —— 它们是耐久型工具，凭空涨级会让后期数值失控。
- 规则：`grade_next(ga)`，红级封顶（`grade_capped()`）；两件必须**同 id 且同品级**。
- **效果随品级放大**：`grade_scaled_amount(base, g)` = `grade_atk_bonus(base, g)`。
  实测白级红药水回 **300**、绿级回 **420**（`300×140%`）。
  战斗中的一个开火分支（`combat_strike()`）与直接喝掉（`apply_item_effect()`）**都乘**这个倍率，
  否则「摆上书页比直接喝亏」。
- **六种拒绝文案**（原文，改文案请同步 `merge_book_item()` 与本节）：
  `只有红药水/蓝药水可以合成` / `目标位置没有东西` / `不能拿自己和自己合成` /
  `不是同一种药水，不能合成` / `品级不同，不能合成` / `已经是最高品级`。
- **`merge_book_item(bag_index_a, book_index_b, bag_index_c)` 三个下标**：
  `bag_index_a` 是袋子里**被消耗**的那瓶（起点永远在袋子这侧）；
  `book_index_b >= 0` 表示目标在书页上（此时 `bag_index_c` 忽略）；
  `book_index_b < 0` 表示目标在袋子里、看 `bag_index_c`。
  落账时如果被消耗那格归零被删、且 `bag_index_a < bag_index_c`，会**把 `bag_index_c` 前移 1**
  （背包是紧凑数组，删前面一格后面全部前移）。
- 成功 `type = book_merged`，**必须进 `ACTION_TYPES`**（`scripts/core/game_api.gd:81`）。
- `can_merge` 是「这一次手势现在能不能成」的**提示位，不是闸门**：
  能不能合一律由 C++ 判，UI 只是拿它决定要不要变灰。
  红级药水 `can_merge = false`（合成手势没有中间反馈，界面要前置禁用）；
  而红级**装备** `can_upgrade` 仍是 `true`（升阶有 toast 反馈，靠 C++ 兜底）。

## 5. 存档

`save_game` / `load_game` 追加：

```
book.w / book.h
book.placements: [ {id, x, y, cooldown_left, durability_left, grade}, ... ]
book.stash:      [ {id, count, grade}, ... ]      # 未摆放区的物件（可堆叠同类）
```

> **第六十一轮**：`placements` 与 `stash` 的条目都多一个 `grade`（1..6，非武器 0）。
> 缺 `grade` 的旧存档读进来一律当**白级 1**（武器）/ 0（非武器）。
> 堆叠判据从「`id` 相同」变成「`id` 与 `grade` 都相同」（`bag_find_stackable()`）。
>
> **第六十二轮**：**红蓝药水也带 `grade`**（来自重复合成），所以 `stash` 里可能出现
> `{"id": 1, "count": 1, "grade": 2}`（绿级红药水）。归一化判据是 `item_gradeable()`
> （武器 ∪ 防具 ∪ 红蓝药水），不是 `book_is_weapon()`。

**必须向后兼容**：没有 `book` 键的旧存档读进来时，书页为空、未摆放区为空，游戏照常能玩。

## 6. GDScript 侧 API（`scripts/core/game_api.gd`）

```gdscript
get_book_info() -> Dictionary
# {
#   "w": int, "h": int,
#   "placements": [ {index, id, name, sprite, x, y, w, h, cooldown, cooldown_left,
#                    durability_left, grade, grade_name, grade_color,
#                    atk_bonus, pierce, lifesteal_pct, is_weapon,
#                    is_potion, can_merge, can_upgrade} ],
#   "stash": [ {id, name, sprite, count, w, h, grade, grade_name, grade_color,
#               is_weapon, is_material, bag_index,
#               is_potion, can_merge, can_upgrade} ],
#   "atk_bonus": int, "def_bonus": int,
#   "free_cells": int,        # 剩余空格数（UI 显示用）
#   "grade_system": true,     # ★ 第六十一轮：表现层据此判断 C++ 侧是否支持品级
# }
#
# ★ 标了 grade 的那几个字段是第六十一轮加的；atk_bonus / cooldown 送的是
#   **按品级现算之后**的值，表现层不再自己套 grade_atk_pct。
# ★ `is_potion` / `can_merge` / `can_upgrade` 是第六十二轮加的，三个语义不同：
#   is_potion   = 是不是红/蓝药水（`item_mergeable()`；灵药、炸弹都不是）
#   can_merge   = 这一次手势现在能不能合（药水且未到红级；红级药水 = false）
#   can_upgrade = 属不属于可升阶类别（`book_upgradable()` = 武器 ∪ 重盾；
#                 红级装备**也是 true**，真升不了由「已经是最高品级」兜底出 toast）
#   ⚠️ can_upgrade ≠ is_weapon：珊瑚重盾 can_upgrade=true 而 is_weapon=false。

place_book_item(item_id, x, y) -> ActionResult   # type: book_placed / book_fail
move_book_item(index, x, y) -> ActionResult      # type: book_moved / book_fail
remove_book_item(index) -> ActionResult          # type: book_removed
use_book_tool(index) -> ActionResult             # 回城卷轴这类非战斗物件
upgrade_book_item(material_index, book_index, bag_index) -> ActionResult
#   ★ 第六十一轮新增。三个下标必须同时送（材料在袋子里，目标可能在书页上也可能在袋子里）。
#   成功 type = book_upgraded，失败 type = book_fail + reason（中文）。
#   目标在书页上时 book_index >= 0、bag_index = -1；目标在袋子里时 book_index = -1。
merge_book_item(bag_index_a, book_index_b, bag_index_c) -> ActionResult
#   ★ 第六十二轮新增：两瓶同款同品级药水 → 一瓶高一品级。
#   bag_index_a = 袋子里**被消耗**的那瓶；目标在书页上 → book_index_b >= 0（忽略 bag_index_c）；
#   目标在袋子里 → book_index_b = -1、看 bag_index_c。成功 type = book_merged。
#   data = {item_id, grade, grade_name, grade_color, book_index, bag_index, book, bag}
#   六种失败 reason（原文，改文案请同步这里）：
#     "只有红药水/蓝药水可以合成" / "目标位置没有东西" / "不能拿自己和自己合成"
#     "不是同一种药水，不能合成" / "品级不同，不能合成" / "已经是最高品级"

has_craft_info() -> bool
#   ★ 第六十三轮新增：C++ 侧有没有 get_craft_info()。老 DLL 没有时返回 false，
#   UI 据此给一句人话而不是抛 null 调用。
get_craft_info(book_index: int, bag_index: int) -> Dictionary
#   ★ 第六十三轮新增：只读查询「这件东西怎么升阶 / 怎么合成」。
#   **不走 normalize_action()、不需要进 ACTION_TYPES 白名单** —— 它没有 type，
#   走的是 _call_dict()。available 为假或后端没有这个方法时返回空字典 {}。
#   参数约定与 upgrade_book_item 相同：
#     book_index >= 0 → 看书页上第 book_index 件（bag_index 被忽略）
#     book_index <  0 → 看袋子第 bag_index 格
#   返回字段见 §6.1。
```

### 6.1 `get_craft_info()` 的返回契约（第六十三轮）

```gdscript
# {
#   "ok": bool,              # 查到了这件东西才算 true；越界/空位 = false
#   "reason": String,        # ok=false 时的人话（如「这件东西不在了」）
#   "kind": String,          # "upgrade" | "merge" | "material" | "none"
#   "name": String,          # 这件东西的名字（书页视角优先）
#   "grade": int,            # 0 = 不带品级
#   "grade_name": String,    # "白"/"绿"/…；不带品级时为空
#   "grade_color": String,   # #RRGGBB，品级色（浮层标题用它上色）
#   "capped": bool,          # 已到红级
#   "next_grade": int,       # 下一品级；capped 时等于当前品级
#   "next_grade_name": String,
#   "need_item_id": int,     # 需要什么：升阶材料 id / 同款药水 id；不需要时 -1
#   "need_item_name": String,
#   "need_count": int,       # 需要几个（升阶恒 1；合成 2，摆在书页上时 1）
#   "have_count": int,       # 袋里已有几个
#   "missing": int,          # 还差几个（ready 时 0）
#   "ready": bool,           # 现在够不够
#   "title": String,         # ★ 一行标题
#   "lines": Array[String],  # ★ 2~4 行正文
#   # 实现另外还回这几个，头注释没列、写文档以实现为准：
#   "on_book": bool, "book_index": int, "bag_index": int,
#   "target_grade": int,     # 只有 kind=="material" 有：这颗材料能把装备升到第几级
# }
```

- **★ 表现层只许显示 `title` 与 `lines`。** 上面那些结构化字段是给探针和将来别的
  界面用的，**不是**让 UI 拿去做二次判断的原料：能不能升、升到哪一级、要哪颗材料、
  够不够 —— 一个字都不许在 GDScript 里重算。理由：规则本身在 C++，界面复述一遍
  就会跟规则走散，而且**没有任何报错**（第六十二轮 `is_weapon` 写错层就是第一次发作，
  参见 `docs/FIXES.md` 第六十二轮第五节）。要改文案就改 `MagicGame::get_craft_info()`
  （`src/magic_game.cpp`），别在面板里拼。
- **`kind` 四值的语义**（判据全部在 `src/magic_game.cpp` 的 `get_craft_info()` 里）：

  | `kind` | 判据 | 含义 |
  |---|---|---|
  | `material` | `mt::is_upgrade_material(item_id)` | 升阶材料自身：告诉玩家它能升到第几级、吃掉没用 |
  | `upgrade` | `mt::book_upgradable(book_id)`（三把武器 + 珊瑚重盾） | 装备：下一级要哪颗材料、袋里够不够 |
  | `merge` | `mt::item_mergeable(item_id)`（红/蓝药水） | 药水：还要几瓶同款同品级 |
  | `none` | 其余（宝石 / 大剑 / 炸弹 / 灵药 / 卷轴） | 没有品级成长 |

  `kind` 是**分支名不是优先级**：一件东西只会落进一段。`ok=false` 时 `kind` 固定为
  `"none"`（走 `craft_info_none()`），且 `title` 仍然是那句原因 —— 界面拿到就有一行
  可显示文字，不用自己分支。
- **只读保证，写进契约**：`get_craft_info()` **不改任何游戏状态**，并且**故意不调
  `clear_action_logs()`** —— 右键点一下不该把人刚做完那步的提示冲掉。探针
  `verify_craft.gd` 第 13 段专门断言这件事（连查两次不改 `atk` / `max_hp`、
  不产生日志、不改品级、不消耗材料）。
- **越界行为**：`book_index` 超出现有书页件数、`bag_index` 越界或那格为空时，
  返回 `ok=false` + `kind="none"` + `title="这件东西不在了"`（`lines` 是空数组）。
  **不抛错、不崩、不静默**。
- 品级名 / 品级色 / 材料表全部来自 C++ 那一份（`grade_name()` / `grade_color()` /
  `upgrade_material_for_grade()`），表现层不另建一份颜色或文案表。

**ActionResult 的 `type` 必须同时加进 `scripts/core/game_api.gd` 的 `ACTION_TYPES`**，否则 `normalize_action()` 会改写成 `"none"`——操作成功但界面无反应（这是第 3 个需求踩过的坑）。注意 `get_craft_info()` **不在此列**：它是查询、没有 `type`。

## 7. UI（`scripts/ui/book_panel.gd`）

> **本节已按现状重写（第五十六轮 / 五十八轮 / 六十轮 / 六十一轮 / 六十二轮）**。
> 第五十六轮起它**不再是模态弹窗**，而是**常驻右栏的上/下两块**；
> 第五十八轮起下半从 12 行槽位列表变成**一个道具袋**（全拖拽）。

- **上半**：书页（`BOOK_W × BOOK_H = 6×5`）的格盘，画格线；已摆放物件画成跨格矩形 +
  图标 + 冷却/耐久角标；标题行带「N / M 格」与常驻加成。
- **下半**：一个 **4 列 × 3 行**（= `BAG_CAP` 12）的**道具袋**，所有未摆放道具的图标都在里面
  （固定 4×3 而不是按件数自适应，是为了让图标尺寸恒定、拖拽手感不随件数变化）。
- **拖拽**：袋子 → 格盘 = 摆放；格盘内拖动 = 移动；格盘 → 袋子 = 收回。
  书页**本体**也能拖动、右键可旋转（第六十轮 m02755「真俄罗斯方块形状（带旋转）」）。
- **R 键旋转**（第六十二轮 m05990 需求 1）：把鼠标**悬停的那张书页**顺时针转 90°。
  与右键的**分工**很重要：右键要求瞄准**空白页格**（点在已摆好的道具上会被提前 `return`），
  而 R 只要求鼠标停在**这张页覆盖的任意一格**上 —— 页上摆满东西时 R 仍然能用。
  取页顺序（**第六十三轮反转**）：先用 `_hover_cell` 反查 `_page_owner(_hover_cell.x, _hover_cell.y)`，
  查不到才退回缓存的 `_hover_page`；两者都拿不到时
  toast「把鼠标移到要旋转的书页上再按 R」。
  C++ 的 `rotate_book_page()` 本来就是顺时针（`page_rotate_mask` 是 `(x,y) → (h-1-y, x)`），
  第六十二轮没动 C++，只是把入口补全并改了顶栏/副标题文案（「·　右键/R 旋转」）。

  ⚠️ **优先级为什么必须反过来**（第六十三轮修的真 bug，用户 m06766 需求 1）：
  `_hover_cell` / `_hover` / `_hover_page` 三个值是**缓存**，只在格盘的 motion 事件里更新；
  而**拖书页本体**期间 `_input()` 接管了所有 motion 并 `set_input_as_handled()`，
  格盘收不到事件，`_apply_info()` 只在越界时清缓存、`_on_page_mouse_exit()` 也不清
  `_hover_page` —— 于是挪完页之后 `_hover_page` 停在旧下标上，R 转的是**鼠标没停的那张页**，
  下标越界时又变成「被提示劝退」。旧代码优先信 `_hover_page`，所以这条路一直走错。
  现在的做法是建立并守住一条**不变式**：

  ```
  只要 _pointer 有效：
    _hover_cell == _cell_at(_pointer - _page.position)
    _hover_page == _page_owner(_hover_cell.x, _hover_cell.y)    ← 无条件
    _hover      == _placement_at(_hover_cell)
  ```

  落实成三处：① 新增 `_resync_hover_from_pointer()` 按 `_pointer` 无条件重算三值，
  由 `_apply_info()`（数据刷新）与 `_finish_drag()`（松手，在 `_cancel_drag()` **之后**）调用；
  ② `_on_page_input()` 的 motion 分支里 `_page_owner` 改成**无条件**算
  （以前只在没命中道具时算，导致「鼠标在道具上」时 `_hover_page` 停在**上一个**值；
  副标题「悬停道具时显示道具信息」的分支判断留在 `_refresh_detail()` 里）；
  ③ `_on_page_mouse_exit()` 的清除条件加上 `or _hover_page != -1`，三值一起清。
  `_hover_cell` 是「鼠标在哪一格」的直接记录，比缓存的页下标可靠。

  ⚠️ **R 键「没反应」多半不是键坏了，而是转过来会撞别的页或越界**：
  `rotate_book_page()` 先用 `book_page_ok(shape, next_rot, x, y, index)` 逐格判占用
  （逐格而不是包围盒 —— L 形页的凹角可以塞进另一张页的凸角），
  不通过就返回 `book_fail` +「转过来就装不下了」，**页保持原样不动**。
  原因只在 toast 里，一闪而过很容易被读成「R 没绑上」。
  实测布局：长条页 3×1 在 (0,0)、L 形页 2×3 在 (0,2)，长条页转 90° 后要占
  (0,0)(0,1)(0,2)，正好被 L 形页挡住 ⇒ 拒绝。
  另外两种拒绝原因也由 C++ 给：「这张书页转过来还是原样」（方页 / 短页 180°）、
  「这张书页上还摆着东西，先挪走」（`any_item_on_page`）。

  正向实测（真实窗口）：悬停 3×1 长条页 → 副标题「长条页　3 格　·　右键/R 旋转」→
  按 R → `pages[0]` 从 `3×1 rot=0` 变 `1×3 rot=1`，其余页不动。
- **拖拽影子按真实形状画**（第六十二轮需求 2）：3 格的折角页（`shape=3`、`cells=3`、
  包围盒 2×2）以前拖起来是个 2×2 四方块，因为 `_drag_ghost` 是 `Panel`、
  `_update_drag()` 只按包围盒设 `size`。现在新增内部类 `GhostShapeView extends Control`
  （`_draw()` → `host.draw_ghost_cells(this)`）按 `cells_rel` 逐格画；
  **有异形格时必须把 `_drag_ghost` 的 Panel 样式盒设成全透明**，
  否则折角页**缺的那格仍被矩形底涂满**，看上去还是方块。
  ⚠️ `_drag_ghost.size/position` 的语义**一个字都没动** —— 那是「松手落在哪」，
  探针按它断言吸附精度。
- 悬停 → 标题下的副标题行显示详情；`Delete` 拿回鼠标下面那件（键盘兜底，等价于拖回袋子）。
- **右键查看合成 / 升阶信息**（第六十三轮 m06766 需求 2）：
  书页上或袋子里的道具**右键**一下，面板副标题下方展开一块浮层，
  写「要哪颗材料、袋里有几颗、还差几颗」。
  - **位置**：副标题下方的浮层（`_craft_box`，高 `96 * _s`、`z_index = 60`
    —— 盖住格盘与袋子，但压在拖拽影子 200 之下）。
    **不挤动任何常驻布局**：`_page` / `_box` / `_page_rect` 的参数一个都没改
    （面板是绝对定位，一块「点一下才出现」的提示没有理由去重排常驻区域）。
  - **触发点两个**：
    ① 书页盘上右键命中**已摆好的道具** → `_show_craft("page", hit)`。
       这一支**必须排在「右键点空白页格 = 旋转」前面** —— 两者都是右键，
       靠「按在哪里」区分：按在道具上问信息，按在页的空白格上转页。
    ② 道具袋图标右键 → `_show_craft("bag", idx)`（`_on_bag_icon_input()` 原来只收左键，
       右键分支现在排在最前，之后才是左键拖拽）。
  - **toggle**：同一件再右键一次 = 收起。浮层盖在格盘上，总得有办法关掉它，
    「再点一下同一个地方」是最不需要学的关法。
  - **关闭时机**：① 开始拖拽（`_begin_drag()` 开头 `_hide_craft()`，
    否则浮层会挡住落点预览）；② 目标不在了（`_apply_info()` 里
    `_craft_target_alive()` 为假时 —— 只在「下标越界」时关，
    **数据刷新本身不关**，否则每 0.85 秒的怪物回合都会把玩家正在看的信息冲掉）；
    ③ 点浮层本身（左键或右键，`_on_craft_input()` 用 `accept_event()`
    —— 控件自己 `gui_input` 里「这一下归我了」的正确说法，顺带让这次点击不再
    穿到格盘变成「拖起那件装备」）；④ 鼠标移出格盘**不关**
    （`_on_page_mouse_exit()` 只清悬停三值）。
  - **下标要翻两层**：`_craft_index` 存的是 `_placements` / `_stash` 的**面板下标**，
    传给 C++ 之前必须翻成后端下标（`_placements[i].index` 才是 `m_book` 下标、
    `_stash[i].bag_index` 才是背包槽位）—— 中间那件被拿掉之后，直接传数组下标会查错东西。
  - **内容零判断**：`_show_craft()` 只做 `_craft_title.text = info["title"]`、
    `_craft_body.text = "\n".join(info["lines"])`、标题色取 `info["grade_color"]`。
    能不能升、升到哪一级、够不够，一个字都不在这里判（见 §6.1 的「只许显示 title / lines」）。
  - 后端缺接口时给一句人话（`api.has_method("get_craft_info")` 为假 → toast
    「这个版本的 C++ 还不支持查看合成信息」），不抛 null 调用。
- **不实现**旋转物件（页可转）、相邻加成、自动整理。
- 键盘：`B` / `Tab` 开关由 `main.gd` 处理；`is_open()` **恒返回 false**
  （改成常驻右栏后它永远「开着」，返回 true 会把键盘移动永久锁死）。
- **第六十一轮加的三处视觉**：书页上的武器画品级色描边（`grade_color`）、
  袋子图标用品级色边框、副标题前缀 `[绿]`；道具摆上书页后**画真精灵**（`SpriteLib.tex`），
  纯色块只做 22% 透明度的衬托底，缺图才退回纯色块 + 名字。

## 8. 验收

| 探针 | 套 | 断言下界 | 管什么 |
|---|---:|---:|---|
| `tools/verify_book.gd` | 第 24 套 | `MIN_ASSERTIONS := 75` | 数值契约：等价性 / 形状 / 占位 / 冷却 / 耐久 / 自动开火 / 确定性 / 旧存档 |
| `tools/verify_book_pages.gd` | 第 25 套 | `MIN_ASSERTIONS := 33` | 书页**容器**本身：铺 / 挪 / 转 / 收、覆盖判定、`pages` 存档往返 |
| `tools/verify_book_ui.gd` | 第 26 套 | `MIN_ASSERTIONS := 70` | UI 交互：只走真实输入事件（`root.push_input`），袋子↔书页双向拖拽、R 键旋转（2-g）、药水合成（2-h）、**挪完书页按 R 还能转（2-i）**、**右键问合成信息（2-j）** |
| `tools/verify_grades.gd` | 第 27 套 | `MIN_ASSERTIONS := 37` | **第六十一轮新增**：品级系统（见 §4.5 末尾的清单）；第六十二轮加第 14 段「防具也能吃升阶材料」，断言 37 → **41** |
| `tools/verify_merge.gd` | 第 28 套 | `MIN_ASSERTIONS := 52` | **第六十二轮新增**：重复合成（7 段）+ 防具升阶（4 段）+ 三出口标志位（1 段）+ 存档/老存档（3 段），共 75 项断言 |
| `tools/verify_craft.gd` | 第 29 套 | `MIN_ASSERTIONS := 48` | **第六十三轮新增**：`get_craft_info()` 的**规则层**（13 段 / 56 项断言）。纯裸 `MagicGame`，不加载 `main.tscn` |

`verify_book.gd` 必须覆盖：
1. **等价性**：书页为空时，逐回合战斗的掉血 == 旧公式 `md*(rounds-1)`（容差 0）。
2. **形状**：`place_book_item` 在越界/重叠时返回 `book_fail`，且书页内容不变。
3. **多格占位**：放一个 2×2 后，其覆盖的 4 个格都不可再放。
4. **冷却**：`cooldown=3` 的物件在 2 回合内只开火 1 次（第 1 回合开火、第 2/3 回合冷却）。
5. **耐久**：`durability=1` 的药水开火一次后再也不触发。
6. **自动开火**：剑在战斗第 1 回合就贡献伤害（不需要玩家点任何东西）。
7. **确定性**：同一份存档 + 同一串操作，两次战斗结果逐字段相同。
8. **旧存档兼容**：无 `book` 键的存档能读、书页为空、能正常进战斗。
9. **反例自检**：故意让书页为空却期望「有额外伤害」⇒ 必须判红。

`verify_grades.gd` 必须覆盖（第六十一轮）：
1. 白装基线：`grade=1`、`atk_bonus=50`、`cooldown=3`。
2. 淬潮石把白剑升绿：`book_upgraded`、`grade=2`、`atk_bonus=70`（`50×140%`）、材料被消耗。
3. 红材料跳级被拒：`book_fail`，`reason` 含「材料与下一品级不匹配」。
4. 非武器不能升阶。
5. 取下仍是绿（`remove_book_item` 后袋里那格 `grade=2`）。
6. 存档往返仍绿。
7. **老存档兼容：条目没有 `grade` 键 → 读档后必须是 1**（不能是 0）。
8. 掉落：连打 9 只怪恰好掉 3 颗材料（`m_kills % kKillPerDrop == 0`）。
9. `get_book_info().grade_system == true`；副标题格式 `[绿]　·　深海大剑 1×3　·　攻击 +70（开火）　·　冷却 3 回合`。
10. **（第六十二轮第 14 段）防具也能吃升阶材料**：珊瑚重盾 `can_upgrade == true` 而
    `is_weapon == false`，吃淬潮石后 `def_bonus` 40 → **56**（`40×140%`），`stats.def` 50 → 66；
    红材料跳到红级后 `def_bonus` → **160**、`stats.def` → 170。

`verify_merge.gd` 必须覆盖（第六十二轮）：
1. 两瓶白级红药水 → 一瓶绿级：件数 2 → 1、`grade` 1 → 2、`type == book_merged`。
2. 六种拒绝文案各一条（不许跳级 / 不同种 / 不同品级 / 自己合自己 / 位置空 / 红级封顶）。
3. 红级药水 `can_merge == false`；深海灵药 / 深海炸弹 `is_potion == false`。
4. 三个出口（`bag_dict()` / `book_dict()` 的 stash 与 placements）字段一致，
   且 `stash.bag_index == bag_dict.index`。
5. 药水效果随品级：白级回 300、绿级回 420。
6. 存档往返：合成后的品级能存能读；老存档缺 `grade` 的药水读成白级 1。
7. 防具升阶 4 段（见 `verify_grades.gd` 第 10 条，两套都覆盖一遍）。

`verify_craft.gd` 必须覆盖（第六十三轮，13 段 / 56 项断言）：

1. **升阶材料自身**：`kind == "material"`、`target_grade` 对得上
   （淬潮石 → 2，`upgrade_material_target_grade()` 那张表）、`have_count` 数得对、
   标题里出现材料名、正文提到品级。
2. **白剑 + 袋里没材料**：`kind == "upgrade"`、`need_item_id == ITEM_UP_GREEN`、
   `need_count == 1`、`have_count == 0`、`missing == 1`、`ready == false`、
   `next_grade == 2`，正文里有「还差」。
3. **白剑 + 袋里有材料**：`ready == true`、`missing == 0`、正文里有「够了」。
4. **红剑封顶**：`capped == true`、`next_grade` 停在 6、`need_count == 0`。
5. **珊瑚重盾**：`kind == "upgrade"`、也要 `ITEM_UP_GREEN`（防具与武器走同一条材料表）。
6. **红药水 1 瓶**：`kind == "merge"`、`need_count == 2`、`have_count == 1`、
   `missing == 1`、`need_item_id` 是药水 id 自己。
7. **红药水 2 瓶**：`ready == true`、`next_grade == 2`。
8. **红级药水**：`capped == true`、`need_count == 0`。
9. **攻击宝珠**：`kind == "none"` 但 `ok == true`（查询本身成功，只是没有成长路线）。
   名字走书页表叫「攻击宝珠」、背包表叫「攻击宝石」，探针两种都认 —— 别钉死一种。
10. **书页上查询**（`book_index >= 0`）：`on_book == true`、`book_index` 回填正确、
    `kind == "upgrade"`、`have_count` **真的数了袋里的材料**。
11. **书页上的药水**：`need_count == 1` —— 摆在书页上时它自己不算袋里那几瓶。
12. **三种越界**（`book 99` / `bag 999` / `bag -5`）：`ok == false` 且 `title` 非空。
13. **只读**：连查两次不改 `atk` / `max_hp`、不产生日志、不改品级、不消耗材料。

> 与 `verify_book_ui.gd` 的 2-j **刻意分层**：那套管「右键能不能弹出浮层」，
> 这套管「弹出来的内容对不对」。规则错了不该表现为「界面没弹」，界面没弹也不该
> 盖住规则错 —— 混在一套里，红的时候分不清是哪边坏的。
> 文案断言只查关键片段（「淬潮石」「还差」），不整句对拍：文案会被改，
> 钉死整句会在纯措辞调整时假红；但**数字与判定必须钉死**
> （`need_count` / `have_count` / `missing` / `ready` / `capped`）。

## 9. 迁移：旧背包怎么办

`docs/BAG_SPEC.md` 的 11 个 `ItemId` **全部映射到 `BookItemId`**：

| 旧 | 新 | 说明 |
|---|---|---|
| `ITEM_POTION_RED` | `BOOK_POTION_RED` | 从「点了就喝」变成「冷却 5 自动喝」，回 10% 生命上限（至少 300） |
| `ITEM_POTION_BLUE` | `BOOK_POTION_BLUE` | 同上，冷却 6，上限 +6%（至少 100） |
| `ITEM_ELIXIR` | `BOOK_ELIXIR` | 冷却 12，回满 |
| `ITEM_GEM_ATK` | `BOOK_GEM_ATK` | 常驻，**攻击 +8%（至少 10）** —— 与攻击宝石同一条公式 |
| `ITEM_GEM_DEF` | `BOOK_GEM_DEF` | 常驻，**防御 +2%（至少 5）** —— 与防御宝石同一条公式 |
| `ITEM_SWORD` | `BOOK_SWORD` | 常驻 +50 攻（原语义）→ 改成 1×3 开火件，白级 base 50 |
| `ITEM_SHIELD` | `BOOK_SHIELD` | 常驻防，**防御随品级 40 → 56 → 160**（第六十二轮：纳入可升阶） |
| `ITEM_BOMB` | `BOOK_BOMB` | 冷却 8，削 25% 满血（至少 400，可击杀） |
| `ITEM_REVIVE` | `BOOK_TIDE_HEART` | 被动，耐久 1 |
| `ITEM_SCROLL_TP` | `BOOK_SCROLL_TP` | 非战斗工具 |
| **`ITEM_UP_*`（11..15）** | *无对应* | **第六十一轮新增的升阶材料，不是书页物件**：`can_place` 恒 false，只能拖到**武器或防具**上升阶 |

`tile_to_item_id()` 相应改成返回 `BookItemId`。

## 10. 分阶段落地（每阶段都要能编译 + 跑回归）

| 阶段 | 内容 | 验收 |
|---|---|---|
| **P1** | `src/book_data.h` + 摆放/移除 API + `get_book_info()` + 存档；战斗仍是旧的一击定胜负 | `verify_book` 的 2/3/8 通过；回归不变 |
| **P2** | 逐回合战斗自动开火 + 等价性不变式 | `verify_book` 的 1/4/5/6/7 通过；`check_difficulty` 仍 OK |
| **P3** | UI 重写成 `book_panel.gd`（网格 + 拖拽） | 人工验收 + `verify_book` 全绿 |
| **P4** | 五个自动玩家（`autoplay` / `check_difficulty` / `check_def_vs_atk` / `_p2_victory` / `selftest`）改用书页 API | 全部回归绿 |
| **P5** | 地图道具格改成「捡到进未摆放区」；README / FIXES / AUDIO 同类文档同步 | 全绿 |

> 表格里的「23 套」是**写这份契约时**的套数，现在是 **29 套**
> （P1/P2/P5 早已落地）—— 保留原数字作为历史记录，不再逐格回填。

**P1 之前不许动 `scripts/`**——先把 C++ 契约和 API 定下来，否则 UI 会跟着改五遍。

---

## 11. 版本记录

| 轮次 | 改动 |
|---|---|
| 第五十八~六十轮 | 书页变成真俄罗斯方块（可旋转、可跨页）；右栏常驻；袋子全拖拽 |
| **第六十一轮** | **品级系统**（§4.5）+ **宝石比例基准**（§4.6）+ 道具改「按比例 + 下限」；`BookPlacement`/存档多 `grade`；新增 `upgrade_book_item()` 与 `book_upgraded` 类型；新增 `tools/verify_grades.gd`（第 27 套） |
| **第六十二轮** | **重复合成**（§4.7，`merge_book_item()` + `book_merged`）；**珊瑚重盾纳入可升阶**（防御随品级 40→56→160）；红蓝药水也可带 `grade`（效果乘品级倍率）；三出口新增 `is_potion`/`can_merge`/`can_upgrade`；**R 键旋转悬停页** + **拖拽影子按 `cells_rel` 画异形**（§7）；新增 `tools/verify_merge.gd`（第 28 套），`verify_book_ui` 48→56、`verify_grades` 37→41 |
| **第六十三轮** | **修 R 键悬停缓存 bug**（§7：`_hover_page` 在拖页期间冻结 ⇒ 挪完页按 R 转错页；改为「`_hover_cell` 反查优先」+ 悬停三值不变式 `_resync_hover_from_pointer()`）；**右键查看合成/升阶信息**（§6.1 `get_craft_info()` + §7 浮层，文字全由 C++ 拼 `title`/`lines`）；新增 `tools/verify_craft.gd`（第 29 套 / 56 项 / 下界 48），`verify_book_ui` 56→**70**（新增 2-i、2-j） |
