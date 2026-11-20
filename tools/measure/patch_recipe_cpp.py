# -*- coding: utf-8 -*-
"""第二十九改 · 需求 2：右键合成用**图标配方**显示 —— `Z = X + Y + X`

## 用户原话
「右键道具合成 类似 Z = X + Y + X 这样，X Y Z X 代表的是道具的图标」

## 为什么规则要住在 C++

现在 `get_craft_info()` 已经返回 `title` + `lines`（纯文字）。玩家看到的是：

    红药水 → 【绿】
    当前：白品级
    两瓶同款同品级合成一瓶，效果升一级。
    袋里共 2 瓶 —— 够了，两瓶拖到一起就能合。

这需要读懂句子才知道"要两个什么、得到什么"。用户要的是一眼能看懂：
**左两瓶红药水 + 等号 + 右一瓶绿红药水**，道具本身用图标表示。

关键约束（延续第六十二轮那条铁律）：**哪个 id、要几个、得什么品级 —— 一个字都不许在 GDScript 里判**。
界面只负责"把后端给的 (sprite, grade, count) 画成图标排一行"。

## 新增字段 `recipe`

```json
recipe: {
  "inputs":  [ {"item_id":1,"name":"红药水","sprite":"potion_red","grade":1,"count":2} ],
  "output":  {"item_id":1,"name":"红药水","sprite":"potion_red","grade":2,"count":1},
  "symbol":  "="        // "=" 合成 / "→" 升阶（材料够）/ "…" 材料不够
}
```

- 升阶（武器/防具 + 材料）：`inputs` 是**两件** —— 装备本身 ×1 + 材料 ×1，
  这正是「剑 + 淬潮石 = 绿剑」。原来的文字版只说"材料 ×1"，玩家看不出等式形状。
- 合成（两瓶药水）：`inputs` 是同类 `count=2`。
- 都不能做时 `recipe` 缺省（`{}`），界面退回纯文字。
"""
import io

P = "src/magic_game.cpp"
s = io.open(P, encoding="utf-8").read()

# ---------------------------------------------------------------- 辅助：造一件图标描述
old_none = u"""static Dictionary craft_info_none(const String &reason) {"""
new_none = u"""// 造一个「图标配方」里的一件：`recipe_part(item_id, grade, count)`。
//
// ★ 为什么把 sprite/name 也一起塞进去，而不是让界面拿 item_id 自己去查：
//   第六十二轮的铁律是「规则住在这里」—— 名字和贴图也是规则的一部分
//   （改名、换图、某个 id 将来指向别的东西，界面不该跟着改）。
//   界面只认 recipe 里的这几项，别的字段一概不读。
static Dictionary recipe_part(int item_id, int grade, int count) {
	Dictionary d;
	d["item_id"] = item_id;
	d["grade"] = grade;
	d["count"] = count;
	const mt::ItemDef &def = mt::item_def(item_id);
	d["name"] = zh(def.name);
	d["sprite"] = String::utf8(def.sprite);
	d["grade_name"] = zh(mt::grade_name(grade));
	d["grade_color"] = String::utf8(mt::grade_color(grade));
	return d;
}

static Dictionary craft_info_none(const String &reason) {"""
assert old_none in s, "NONE"
s = s.replace(old_none, new_none, 1)

# ---------------------------------------------------------------- 默认字段
old_def = u"""	d["title"] = reason;
	d["lines"] = Array();
	return d;
}"""
new_def = u"""	d["title"] = reason;
	d["lines"] = Array();
	d["recipe"] = Dictionary();
	return d;
}"""
assert old_def in s, "DEFAULT_RECIPE"
s = s.replace(old_def, new_def, 1)

# 主流程里的默认值也补一个
old_main = u"""	d["ready"] = false;

	// ---- 1. 升阶材料本身：告诉它能升到哪一级"""
new_main = u"""	d["ready"] = false;
	d["recipe"] = Dictionary();

	// ---- 1. 升阶材料本身：告诉它能升到哪一级"""
assert old_main in s, "MAIN_RECIPE"
s = s.replace(old_main, new_main, 1)

# ---------------------------------------------------------------- 升阶：剑 + 材料 = 高级剑
old_up = u"""		d["lines"] = lines;
		return d;
	}

	// ---- 3. 红/蓝药水：两瓶同款同品级合一瓶，升一级"""
new_up = u"""		d["lines"] = lines;
		// ★ 第二十九改：图标配方 `X + Y = Z`。
		//   升阶是**两件不同**的东西相加：装备本身 ×1 + 材料 ×1。
		//   原来的文字只说「材料：淬潮石 ×1（袋中 1）」，玩家看不出这是个等式。
		if (need != mt::ITEM_NONE) {
			Dictionary rec;
			Array ins;
			ins.push_back(recipe_part(item_id, grade, 1));
			ins.push_back(recipe_part(need, 0, 1));
			rec["inputs"] = ins;
			rec["output"] = recipe_part(item_id, next, 1);
			rec["symbol"] = ready ? String::utf8("=") : String::utf8("…");
			d["recipe"] = rec;
		}
		return d;
	}

	// ---- 3. 红/蓝药水：两瓶同款同品级合一瓶，升一级"""
assert old_up in s, "UPGRADE_RECIPE"
s = s.replace(old_up, new_up, 1)

# ---------------------------------------------------------------- 合成：2 瓶 = 1 瓶高级
old_mg = u"""		d["lines"] = lines;
		return d;
	}

	// ---- 4. 其余（宝石、大剑、炸弹、灵药、卷轴…）：说明它既不能升也不能合"""
new_mg = u"""		d["lines"] = lines;
		// ★ 第二十九改：合成是**同款两瓶**相加。
		//   输入画成「同一瓶 ×2」（不是画两遍，避免面板宽度被撑爆），
		//   数量由 `count` 表达；输出是高一品级的同一瓶。
		{
			Dictionary rec;
			Array ins;
			ins.push_back(recipe_part(item_id, grade, need));
			rec["inputs"] = ins;
			rec["output"] = recipe_part(item_id, next, 1);
			rec["symbol"] = ready ? String::utf8("=") : String::utf8("…");
			d["recipe"] = rec;
		}
		return d;
	}

	// ---- 4. 其余（宝石、大剑、炸弹、灵药、卷轴…）：说明它既不能升也不能合"""
assert old_mg in s, "MERGE_RECIPE"
s = s.replace(old_mg, new_mg, 1)

io.open(P, "w", encoding="utf-8", newline="").write(s)
print("CPP_RECIPE_OK")
