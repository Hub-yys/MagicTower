#!/bin/bash
# 全部回归一次跑完。
#
# ⚠️ 为什么失败了要重跑一次：Godot 在 headless 下偶发被 Windows 提前终止
# （`rc=127` 或日志只写了几行就断），重跑同一条命令就正常。这类偶发不是回归问题，
# 但**只有重跑仍失败**才是真失败 —— 所以下面的 RETRY 逻辑打印 `(retry)` 标记，
# 一旦看到这个标记说明第一次是被系统杀掉的，不是验证真的没过。
cd "/d/GitHub Project/MagicTower" || exit 1
GODOT="D:/Godot/Godot_v4.7.2-stable_win64_console.exe"
P="D:/GitHub Project/MagicTower"

# `user://` 落到 %APPDATA% 下。受限环境里它可能不可写，探针于是因为「存档写不进」
# 而假红 —— 那时看起来像产品坏了，其实是环境。指到项目内的可写目录就干净了。
export APPDATA="${APPDATA_OVERRIDE:-$P/_regression_appdata}"
mkdir -p "$APPDATA" 2>/dev/null
# 2.0 起主游戏默认切到实时大房间（arena_2d）；下列 legacy 套件验证旧格子版
# 的规则与界面契约，必须显式让 main.gd 保留 legacy board。实时版另有 v2 套件。
export MT_LEGACY_BOARD=1
MARKERS="SELFTEST_RESULT|AUTOPLAY_RESULT|LEVELS58_RESULT|DIFFICULTY_VERDICT|DEFATK_VERDICT|IDLE_ANIM_RESULT|PATROL_RESULT|GHOSTFIX_RESULT|UIREPRO_RESULT|DOORLOCKED_RESULT|FEATURES_RESULT|COMBAT_RESULT|COMBAT_EDGE_RESULT|FLOORSYNC_RESULT|MONSTER_AI_RESULT|SMOOTH_RESULT|REALMOVE_RESULT|LAG_RESULT|HOLDCAD_RESULT|CURSOR_RESULT|BAG_RESULT|SHOPNPC_RESULT|AUDIO_RESULT|MUSICSCENES_RESULT|MAPPLAY_RESULT|BOOK_RESULT|BOOKUI_RESULT|BOOKPAGES_RESULT|GRADES_RESULT|MERGE_RESULT|CRAFT_RESULT|CORNER_RESULT|MONSTERVIEW_RESULT|ITEMSOURCES_RESULT|UIPOLISH_RESULT|CHAPTERMECH_RESULT|V2REALTIME_RESULT|V2FATE_RESULT|V2ENDINGS_RESULT|V2BOSSPHASE_RESULT|V2AI_RESULT|V2STORY_RESULT|V2ALTARGOLD_RESULT|V2MULTIROOM_RESULT|V2SIGILAWAKEN_RESULT|MENU_RESULT"
# 第六十二轮：加 verify_merge（重复道具合成 + 防具升阶）。
# 它和 verify_grades 是两条线：GRADES 管武器品级，MERGE 管「2 件同款同品级
# 合成上一级」与「珊瑚重盾能被升阶材料升级」。分开是因为前者改的是品级倍率，
# 后者改的是「哪些东西带品级」——两组判据混在一套里，红的时候分不清是哪边。
#
# 第六十四轮：加 verify_move_corner（拐弯不许斜着跨格，用户 m07491）。
# 它和 verify_move_smooth / verify_move_real / verify_move_lag 是四种不同的毛病：
#   SMOOTH 管「单帧瞬移」、REALMOVE 管「真按键走位」、LAG 管「松手滑行」，
#   CORNER 管「两次相邻移动被画成一条对角线、绕过拐角格」。
# 前三个的判据都只看「单帧位移多大」，斜线恰好是**每帧都很小**，
# 所以它们永远抓不到 —— 这也是这条斜线能活到现在的原因。
ORDER="selftest autoplay verify_levels58 check_difficulty check_def_vs_atk verify_anim verify_patrol verify_ghost_fix verify_wall verify_door_locked verify_features verify_combat verify_combat_edge verify_floor_sync verify_monster_ai verify_move_smooth verify_move_real verify_move_lag verify_hold_cadence verify_move_corner verify_cursor verify_bag verify_shop_npc verify_audio verify_music_scenes verify_map_playability verify_book verify_book_pages verify_book_ui verify_grades verify_merge verify_craft verify_monster_view verify_item_sources verify_ui_polish verify_chapter_mechanics verify_v2_realtime verify_v2_fate_doors verify_v2_endings verify_v2_boss_phase verify_v2_ai_archetypes verify_v2_story verify_v2_altar_gold verify_v2_multiroom verify_v2_sigil_awaken verify_menu"

# 日志目录。
#
# ⚠️ 以前写死在 `/tmp`，它在某些受限环境里**不可写**：重定向失败 ⇒ rc=1、
# 日志根本没生成，可脚本接着去 grep **上一次残留的旧日志**，于是把上一次的
# PASS 当成这一次的 PASS，打印「全绿」。第一次跑就撞上过（25 套全 rc=1 却全绿）。
# 现在改成：目录可写才用，并且每套**先删旧日志**、跑完**确认日志存在**。
LOGDIR="${TMPDIR:-/tmp}/magictower_regression"
if ! mkdir -p "$LOGDIR" 2>/dev/null || ! [ -w "$LOGDIR" ]; then
  LOGDIR="$P/_regression_logs"
  mkdir -p "$LOGDIR" || { echo "REGRESSION=FAIL  日志目录不可写（$LOGDIR）"; exit 1; }
fi

run_one() {
  local name="$1"
  local log="$LOGDIR/_rg_$name.log"
  # 先删旧的：留着它，下一次 grep 就会拿上一次的结果冒充这一次的。
  rm -f "$log"
  timeout 300 "$GODOT" --headless --path "$P" --script "res://tools/$name.gd" \
    > "$log" 2>&1
  echo "$?"
}

# 标记值是 PASS / OK 才算绿。
#
# ⚠️ 必须只看 `=` **后面那一段**，不能对整行做 `*PASS*|*OK*` 的子串判断 ——
# 第五十三轮踩过：`BOOK_RESULT=FAIL` 被判成绿，因为 **`BOOK` 里就含 `OK`**
# （B-**OK**-K）；`DEFATK_VERDICT=BROKEN` 同理（BR-**OK**-EN）。
# 于是 24 套回归打印「全绿」而 BOOK 那套实际 FAIL。
# 子串判断用在「标记名恰好包含通过词」的场景上，等于把失败悄悄变成通过。
## 取出标记值（`=` 后面那一段）。没有标记就返回空串。
##
## ★ 这里必须用 grep -oE 抽出 `标记名=值`，再把等号左边剥掉 —— 不能对整行
## 做子串判断。第五十三轮踩过：`BOOK_RESULT=FAIL` 被判成绿，因为 **`BOOK`
## 里就含 `OK`**（B-**OK**-K）；`DEFATK_VERDICT=BROKEN` 同理（BR-**OK**-EN）。
## 于是 24 套回归打印「全绿」而 BOOK 那套实际 FAIL。
## 子串判断用在「标记名恰好包含通过词」的场景上，等于把失败悄悄变成通过。
verdict_of() {
  grep -oE "($MARKERS)[=:][A-Za-z_0-9]+" "$1" | tail -1 | sed 's/^[^=:]*[=:]//'
}

bad=0
for name in $ORDER; do
  log="$LOGDIR/_rg_$name.log"
  rc=$(run_one "$name")
  # 日志都没生成 ⇒ 这一步的结果无从判断，直接判红。
  # 不这么写的话，下面 grep 会读到残留旧日志，把上一次的 PASS 当这一次的。
  if [ ! -f "$log" ]; then
    bad=$((bad + 1))
    echo "== $name (rc=$rc) -> <no log: 重定向失败，无法判定>"
    continue
  fi
  line=$(grep -oE "($MARKERS)[=:][A-Za-z_0-9]+" "$log" | tail -1)
  val=$(verdict_of "$log")
  tag=""
  case "$val" in
    PASS|OK) ;;
    *)
      # 不是 PASS/OK = 没跑完或真失败，重跑一次再判
      rc=$(run_one "$name")
      line=$(grep -oE "($MARKERS)[=:][A-Za-z_0-9]+" "$log" | tail -1)
      val=$(verdict_of "$log")
      tag="  (retry)"
      ;;
  esac
  case "$val" in
    PASS|OK) ;;
    *) bad=$((bad + 1)) ;;
  esac
  echo "== $name (rc=$rc) -> ${line:-<no marker>}$tag"
done

if [ "$bad" -ne 0 ]; then
  echo "REGRESSION=FAIL  ($bad 套未通过)"
  exit 1
fi
echo "REGRESSION=PASS  ($(echo $ORDER | wc -w) 套全绿)"
