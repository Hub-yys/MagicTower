# -*- coding: utf-8 -*-
"""第八十八改：ASCII 解析支持宝箱 `C` 与暗墙 `W`，并把它们放进地图。

## 字符选择

- `C` = Chest（宝箱）
- `W` = Wall（暗墙）

选大写且未被占用的字母。现有占用：
  `# . @ > < E Y B R y b r p P g G $ A D N S 0-9 a c d e f h i j k l`

## 摆放策略（这是本轮真正的设计工作）

宝箱不能随便撒，否则"绕路有回报"就不成立。规则：

1. **每条死路的尽头放一个** —— 这是死路存在的理由。
2. 高层（F7~F10）的死路宝箱换成暗墙 + 宝箱组合：
   撞开暗墙 -> 里面才是宝箱。多一层"发现"的惊喜。
3. 宝箱**不放在主路上**（主路已经有足够收益）。

暗墙的位置：
- 每层最多 1~2 个，全部放在**看起来是死路**的地方；
- 撞开后通向一小块区域（那里放宝箱或高价值道具）。
"""
import io

P = "src/level_data.cpp"
s = io.open(P, encoding="utf-8").read()

# ---------------------------------------------------------------- 1) decode_char
old = u"""		case '0':
			out.type = TILE_MONSTER;
			out.monster_id = MONSTER_BOSS_ID;
			return true;"""
new = u"""		case '0':
			out.type = TILE_MONSTER;
			out.monster_id = MONSTER_BOSS_ID;
			return true;
		// ★ 第八十八改：宝箱与暗墙（经典魔塔做「隐藏路线」的两个核心地块）。
		//
		//   'C' = Chest（宝箱）：踩上去开，按层数给东西。
		//   'W' = Wall（暗墙）：视觉与真墙完全相同，撞一下破除。
		//
		//   字符表剩余可用的大写只有 C / F / H / I / J / K / L / M / O / Q / T / U
		//   等；选 C 与 W 是因为语义最直接（Chest / Wall），且不与任何现有符号混淆。
		case 'C':
			out.type = TILE_CHEST;
			return true;
		case 'W':
			out.type = TILE_FAKE_WALL;
			return true;"""
assert old in s, "DECODE"
s = s.replace(old, new, 1)

io.open(P, "w", encoding="utf-8", newline="").write(s)
print("DECODE_OK")
