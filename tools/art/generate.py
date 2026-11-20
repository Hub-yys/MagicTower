# -*- coding: utf-8 -*-
"""绘制全部精灵并写入 assets/sprites/。

用法：
    py generate.py            # 全量生成
    py generate.py --only terrain    # 只生成某一组（terrain/monster/player）
"""

from __future__ import annotations

import argparse
import os
import sys
import traceback

HERE = os.path.dirname(os.path.abspath(__file__))
sys.path.insert(0, HERE)

import core  # noqa: E402

APP_ROOT = os.path.abspath(os.path.join(HERE, "..", ".."))
OUT_DIR = os.path.join(APP_ROOT, "assets", "sprites")

# 契约 §9 全量清单
REQUIRED = [
    # 地形 / 物件
    "floor", "wall", "stairs_up", "stairs_down",
    "door_yellow", "door_blue", "door_red",
    "key_yellow", "key_blue", "key_red",
    "potion_red", "potion_blue", "gem_red", "gem_blue",
    "gold", "sword", "shield", "npc", "shop", "exit",
    # 怪物
    "slime", "bat", "skeleton", "zombie", "orc",
    "golem", "wraith", "knight", "dragon", "boss",
    # 玩家
    "player_down", "player_up", "player_side",
]


def collect():
    """把各模块的 build_all() 汇总成 {name: image}。"""
    import terrain
    import items
    import monsters
    import player

    out = {}
    out.update(terrain.build_all())
    out.update(items.build_all())
    out.update(monsters.build_all())
    out.update(player.build_all())
    return out


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--only", default=None,
                    choices=["terrain", "items", "monsters", "player"])
    args = ap.parse_args()

    images = collect()
    if args.only:
        mod = {"terrain": terrain_names, "items": items_names,
               "monsters": monster_names, "player": player_names}[args.only]()
        images = {k: v for k, v in images.items() if k in mod}

    os.makedirs(OUT_DIR, exist_ok=True)
    print("writing to", OUT_DIR)
    written = []
    for name in sorted(images):
        img = images[name]
        assert img.size == (core.SIZE, core.SIZE), "%s wrong size %s" % (name, img.size)
        assert img.mode == "RGBA", "%s wrong mode %s" % (name, img.mode)
        core.save(img, name, OUT_DIR)
        written.append(name)
        print("  %-14s ok" % name)

    missing = [n for n in REQUIRED if n not in images]
    if missing:
        print("\n!! MISSING %d: %s" % (len(missing), ", ".join(missing)))
        return 1
    extra = [n for n in images if n not in REQUIRED]
    if extra:
        print("\n!! EXTRA (not in contract): %s" % ", ".join(extra))
    print("\n%d sprites written, contract satisfied." % len(written))
    return 0


def terrain_names():
    import terrain
    return set(terrain.build_all().keys())


def items_names():
    import items
    return set(items.build_all().keys())


def monster_names():
    import monsters
    return set(monsters.build_all().keys())


def player_names():
    import player
    return set(player.build_all().keys())


if __name__ == "__main__":
    sys.exit(main())
