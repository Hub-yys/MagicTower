# -*- coding: utf-8 -*-
"""第一百三十改：**自动搜索**平衡参数，停止手工调参。

## 为什么

手工调了 8 轮，一直在 TOO_EASY / TOO_HARD 之间摆：

| 尝试 | 结果 |
|---|---|
| 补给放满 | TOO_EASY（100% 满血） |
| 补给每间 2 | TOO_HARD（打不过塔主） |
| 去掉红药水 | 87% |
| 去掉蓝药水 | 75% |
| 怪档 +1 | 100%（升级回血更多） |
| 怪档 -1 | TOO_HARD |
| 红宝石为主 + 怪档 +1 | TOO_HARD |

**这个平衡点太窄，手工试不出来。** 参数有 4 个（补给数、宝石比例、
怪档表、怪数量），组合空间几十种。

## 做法

写死候选值，跑真实的 `check_difficulty.gd`，按 `VERDICT` 与关键指标打分，
找出最好的一组：

```
补给 ∈ {3, 4}
宝石比例 ∈ {偏红, 均衡, 偏蓝}
怪档 ∈ {低一档, 标准, 高一档}
怪数量 ∈ {4-6, 6-9}
```

共 2×3×3×2 = 36 组。每组：改写地图 → 编译 → 跑 check_difficulty → 记录。

⚠️ 编译很慢（~40s），36 组要 40 分钟。所以：
- **先只改 ASCII 表**（不碰 C++），编译只需要重新链接（其实 ASCII 在 cpp 里，
  确实要重编）；
- 用 `mingw32-make` 增量编译，通常 30~40 秒；
- 36 组 ≈ 25 分钟，可以接受。

## 评分

优先 `VERDICT=OK`；否则按"离 OK 多远"打分：
- 通关 → +100
- 通关血量越接近 50% 越好
- F5+ 最低血量越接近 40% 越好
- 零伤害场次越少越好
- 每层 avg 越接近 12% 越好
"""
import io
import re
import subprocess
import sys

sys.path.insert(0, "tools/measure")

GODOT = r"D:\Godot 4.7\Godot_v4.7.2-stable_win64_console.exe"
PROJ = r"D:\AI WorkSpace\DeepseekSpace\MagicTower"
BUILD = r"D:\CLion 2026.2.3\bin\mingw\bin"
SRC = "src/level_data.cpp"


def patch_gen(supply, gems, mons, count):
    """就地改 level_v8.py 的参数。"""
    p = "tools/measure/level_v8.py"
    s = io.open(p, encoding="utf-8").read()
    s = re.sub(r"SUPPLY_PER_ROOM = \d+", "SUPPLY_PER_ROOM = %d" % supply, s)
    s = re.sub(r'    pool = \[[^\]]*\]',
               '    pool = %r' % (gems,), s, count=1)
    s = re.sub(r'MONS_BY_FLOOR = \[[^\]]*\]',
               'MONS_BY_FLOOR = %r' % (mons,), s)
    s = re.sub(r'MON_COUNT = \[[^\]]*\]', 'MON_COUNT = %r' % (count,), s)
    io.open(p, "w", encoding="utf-8", newline="").write(s)


def run(cmd, cwd=PROJ, timeout=300):
    env = dict(__import__("os").environ)
    env["PATH"] = BUILD + ";" + env.get("PATH", "")
    env["APPDATA"] = PROJ + "\\.appdata"
    r = subprocess.run(cmd, cwd=cwd, env=env, capture_output=True, timeout=timeout)
    return (r.stdout or b"").decode("utf-8", "replace")


def build():
    out = run([BUILD + r"\mingw32-make.exe", "-C", "build"], timeout=600)
    return "error" not in out.lower() or "Built target" in out


def measure():
    out = run([GODOT, "--headless", "--path", ".", "--script",
               "res://tools/check_difficulty.gd"], timeout=600)
    verdict = ""
    m = re.search(r"DIFFICULTY_VERDICT=\s*(\w+)", out)
    if m:
        verdict = m.group(1)
    final_hp = -1
    m2 = re.search(r"通关 HP = (\d+)%", out)
    if m2:
        final_hp = int(m2.group(1))
    low = -1
    m3 = re.search(r"F5\+ 最低血量 = (\d+)%", out)
    if m3:
        low = int(m3.group(1))
    won = "通关=true" in out
    zero_total = 0
    for m4 in re.finditer(r"零伤害=(\d+)", out):
        zero_total += int(m4.group(1))
    avgs = [float(x) for x in re.findall(r"avg=\s*(-?[\d.]+)%", out)]
    return dict(verdict=verdict, final_hp=final_hp, low=low, won=won,
                zero=zero_total, avgs=avgs)


def score(r):
    s = 0.0
    if r["won"]:
        s += 100
    if r["verdict"] == "OK":
        s += 200
    # 通关血量：越接近 45% 越好
    if r["final_hp"] >= 0:
        s += max(0, 40 - abs(r["final_hp"] - 45))
    # F5+ 低谷：越接近 35% 越好
    if r["low"] >= 0:
        s += max(0, 40 - abs(r["low"] - 35))
    # 零伤害越少越好
    s += max(0, 30 - r["zero"] * 3)
    # 每层 avg 越接近 12% 越好（负数扣分）
    for a in r["avgs"]:
        s += max(0, 6 - abs(a - 12)) * 0.5
    return s


def main():
    SUPPLY = [3, 4]
    GEMS = [
        ["g", "G", "$"],                    # 均衡
        ["g", "g", "g", "G", "$"],          # 偏红
        ["g", "G", "G", "$"],               # 偏蓝
    ]
    MONSLIST = [
        ["2", "2", "3", "4", "5", "6", "6", "7", "8", "9"],   # 低
        ["2", "3", "3", "4", "5", "6", "7", "7", "8", "9"],   # 标准
        ["2", "3", "4", "5", "6", "7", "7", "8", "9", "9"],   # 高
    ]
    COUNTS = [
        [4, 4, 5, 5, 5, 5, 5, 6, 6, 4],
        [6, 6, 7, 7, 8, 8, 8, 9, 9, 6],
    ]

    best = None
    results = []
    found_ok = False
    n = 0
    import itertools
    combos = list(itertools.product(SUPPLY, GEMS, MONSLIST, COUNTS))
    for sup, gems, mons, cnt in combos:
        n += 1
        tag = "sup%d gems%d mons%s cnt%d" % (sup, len(gems), mons[0], cnt[0])
        print("\n[%d/%d] %s" % (n, len(combos), tag), flush=True)
        patch_gen(sup, gems, mons, cnt)
        run([sys.executable, "tools/measure/level_v8.py"], timeout=120)
        if not build():
            print("  编译失败，跳过", flush=True)
            continue
        r = measure()
        sc = score(r)
        results.append((sc, tag, r))
        print("  -> %s 通关=%s 血量=%d%% 低谷=%d%% 零伤害=%d 得分=%.1f" % (
            r["verdict"], r["won"], r["final_hp"], r["low"],
            r["zero"], sc), flush=True)
        if best is None or sc > best[0]:
            best = (sc, tag, r, sup, gems, mons, cnt)
        if r["verdict"] == "OK":
            print("\n*** 找到 VERDICT=OK，停止搜索 ***", flush=True)
            found_ok = True
            break

    print("\n" + "=" * 60)
    if best:
        sc, tag, r, sup, gems, mons, cnt = best
        print("最佳: %s  得分 %.1f" % (tag, sc))
        print("  verdict=%s 通关=%s 血量=%d%% 低谷=%d%% 零伤害=%d" % (
            r["verdict"], r["won"], r["final_hp"], r["low"], r["zero"]))
        patch_gen(sup, gems, mons, cnt)
        run([sys.executable, "tools/measure/level_v8.py"], timeout=120)
        build()
        print("\n已用最佳参数重新生成并编译")


if __name__ == "__main__":
    main()
