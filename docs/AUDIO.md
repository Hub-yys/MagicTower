# 音频（AUDIO）

深海魔塔的音乐与音效**全部由 Python 程序化合成**，和项目里所有美术资产一致 ——
没有任何下载的外部素材，也没有任何二进制文件是"手工准备"的。
所有声音都能从两行 Python 重新生成，产物是 26 个 16bit 单声道 WAV
（12 首 BGM + 14 个音效）。

---

## 1. 为什么是程序化合成

| 约束 | 后果 |
| --- | --- |
| 无网络 | 不能下载素材库 |
| `ffmpeg` / `oggenc` / `sox` / `lame` 全部不可用 | 不能转码，只能直接产 WAV |
| Python 无 numpy / scipy | 只能用 `math` + `array` + `wave` 手写 DSP |
| 项目全部美术都是代码生成的 | 音频也应该能重建，不该是一堆孤儿二进制 |

于是：

```
tools/art/synth_core.py   纯 Python 合成引擎（约 380 行）
tools/art/make_audio.py   原有四首 BGM + 14 个音效的"乐谱"
tools/art/make_music.py   扩展八首配乐：标题/商店/普通战斗/后五章探索
assets/audio/*.wav        产物（26 个，共约 15234 KB）
```

重新生成：

```bash
cd MagicTower
py -u tools/art/make_audio.py          # 全量重建（含扩展八首），末行打印 AUDIO_GEN=OK
# 或只重建扩展八首：
# py -u tools/art/make_music.py        # 末行打印 MUSIC_GEN=OK
export APPDATA="D:\AI WorkSpace\DeepseekSpace\_tmp_appdata"
"D:/Godot 4.7/Godot_v4.7.2-stable_win64_console.exe" --headless --editor --path . --quit
```

⚠️ **必须重新导入**。新增 WAV 后不跑 `--editor --quit`，`ResourceLoader.exists()`
返回 false，`load()` 直接报 `No loader found for resource`，
而这段错误在游戏里表现为"静音"，看起来像音频代码写错了。

---

## 2. 规格

| 项 | 值 | 理由 |
| --- | --- | --- |
| 采样率 | 22050 Hz | 最高谐波约 5.6kHz，奈奎斯特余量足够；比 44.1k 省一半体积 |
| 位深 | 16bit | CD 级，够用 |
| 声道 | 单声道 | BGM 用立体声要写两倍数据，收益几乎为零 |
| 导入压缩 | QOA（`compress/mode=2`） | Godot 默认；**注意这会让 `AudioStreamWAV.data` 不再是 PCM** |
| 峰值 | 0.70 ~ 0.86 | 留头，避免 `soft_clip` 之后仍削顶 |

---

## 3. 曲目

### BGM（12 首）

| key | 文件 | 时长 | 循环 | 用途 |
| --- | --- | --- | --- | --- |
| `title` | `bgm_title.wav` | 32.00s | ✅ | 标题 / 主菜单（D 小调，60 BPM，宽广大气） |
| `tower` | `bgm_tower.wav` | 58.18s | ✅ | 第一章 潮汐浅层探索 |
| `coral` | `bgm_coral.wav` | 36.00s | ✅ | 第二章 珊瑚回廊（D 大调，80 BPM，流动明亮） |
| `wreck` | `bgm_wreck.wav` | 32.00s | ✅ | 第三章 沉船墓场（A 小调，60 BPM，慢、回声重） |
| `rift` | `bgm_rift.wav` | 30.00s | ✅ | 第四章 深渊裂谷（96 BPM，低音脉冲 + 暗色固定音型） |
| `whale` | `bgm_whale.wav` | 40.00s | ✅ | 第五章 鲸骨王庭（48 BPM，极慢、空灵鲸歌） |
| `throne` | `bgm_throne.wav` | 32.00s | ✅ | 第六章 海皇王座（90 BPM，庄重行进 + 仪式钟琴） |
| `battle` | `bgm_battle.wav` | 15.00s | ✅ | 普通怪实时交战期间（128 BPM，紧凑不压过 Boss） |
| `shop` | `bgm_shop.wav` | 22.857s | ✅ | 商店打开期间（G 大调，钟琴/拨弦的温暖市集感） |
| `boss` | `bgm_boss.wav` | 20.87s | ✅ | 与 Boss 怪实际交战时（三全音，92 BPM） |
| `victory` | `bgm_victory.wav` | 14.00s | ❌ | 通关 |
| `gameover` | `bgm_gameover.wav` | 16.00s | ❌ | 失败 |

**场景切换规则（main.gd `_sync_bgm`）**：标题锁定 `title`；商店打开时 `shop`；
实际交战期间普通怪 `battle`、Boss 怪 `boss`；其余探索状态按 C++ 
`get_level_info()["chapter"]` 选六章主题。Boss 所在楼层在未交战时播放本章探索曲，
交战才切 `boss`，战斗/死亡结算后释放回探索，结局由 `victory`/`gameover` 锁定。

**主循环**：Dm 调，66 BPM，16 小节。三个声部叠加 ——
低音 drone（`D2`，带 0.055Hz 的"呼吸"颤音）、
琶音钟琴（`bell` 音色）、
第 9 小节才进入的 reed 主旋律（五声音阶 D-E-F-A-C，避免导音造成"要结束了"的错觉）。
另有 3 次鲸歌滑音（`glide`，相位累积实现，不是 `sin(inc*i)`）和 9 段轻噪声做"水流"。

**塔主曲**：92 BPM，比主循环快 26%。`D2` drone 上叠 `G#1` ——
D 与 G# 是三全音，这是刻意制造的"不对劲"。八分音符拨弦固定音型不断重复，
6 次 `D6` 警钟。

### 音效（14 个）

| key | 时长 | 触发点 |
| --- | --- | --- |
| `sfx_step` | 0.11s | 每走一格（最小间隔 0.09s，±6% 随机音高） |
| `sfx_blocked` | 0.15s | 撞墙 / 撞怪 |
| `sfx_hit` | 0.17s | 战斗命中一刀 |
| `sfx_kill` | 0.42s | 怪物被砍死 |
| `sfx_hurt` | 0.30s | 玩家受伤（小二度 C4 + C#4，不协和 = 疼痛） |
| `sfx_pickup` | 0.30s | 拾取即时道具 |
| `sfx_door` | 0.42s | 开门 |
| `sfx_locked` | 0.30s | 没钥匙 / 刷新金币不足 |
| `sfx_stairs` | 0.62s | 上下楼 |
| `sfx_levelup` | 0.80s | 升级 |
| `sfx_npc` | 0.24s | 和村民说话 |
| `sfx_shop` | 0.34s | 打开商店 / 购买成功 |
| `sfx_bagfull` | 0.28s | 背包满 |
| `sfx_combat_lose` | 0.34s | 打不过（逃跑） |

---

## 4. 无缝循环是怎么做到的

这段值得单独写，因为**循环点有"噗"的一声**是程序化音频最容易翻车的地方，
而且它不在任何一根波形图上看得出来。

循环曲必须满足「最后一个采样的下一个采样 == 第一个采样」。做法有三层：

1. **尾巴折叠**：`fold_tail(buf, length)` 把超过循环长度的部分加回开头。
   最后一个音符的余响不会在循环点被切断，而是从曲子开头继续响。
2. **环形混响**：`ring_reverb()` 的回声用 `(i + delay) % n` 绕回。
   所以最长的尾音也会正确地回到开头，而不是被静默丢弃。
3. **drone 整数周期化**：drone 是贯穿全曲的连续正弦，如果它的周期数和曲子长度
   不成整数倍，循环点两边的相位就对不上 —— 一个持续的低音会在每次循环时"跳"一下。
   ```python
   cycles = round(freq * dur)      # 取整
   f = cycles / dur                # 反算频率
   ```
   频率改动 < 0.01Hz，人耳完全听不出来；但相位从此严丝合缝。

导出时再叠 3ms 的微淡入淡出，压掉 16bit 量化的台阶。

---

## 5. 运行时

`scripts/core/audio_manager.gd`（约 400 行，`extends Node`）。

### 为什么不用 autoload

`project.godot` 里没有 autoload 段。加一个 autoload 会让**所有** headless 探针
都多一个常驻节点 —— 而项目有 22 套回归、20 套跑 headless。
所以改成 `main.gd` 在 `_ready()` 里 `add_child(AudioManager.new())`：
真实游戏有声音，21 套逻辑探针一行都不用改。

### 为什么运行时设 loop_mode 而不改 `.import`

`.import` 是 Godot 生成的，下次导入可能被覆盖。
运行时赋值只有一个真相源 —— `BGM` 表里 `loop = true` 的那两首。

```gdscript
w.loop_mode = AudioStreamWAV.LOOP_FORWARD
w.loop_begin = 0
w.loop_end = maxi(1, int(w.get_length() * float(w.mix_rate)) - 1)  # 采样帧，不是秒
```

### 关键 API

```gdscript
play_bgm(key, fade := 0.55)       # 同一首正在播时直接返回（不重头开始）
stop_bgm(fade := 0.4)
explore_bgm_for_chapter(chapter)  # 1..6 -> tower/coral/wreck/rift/whale/throne
bgm_for_floor(floor_no, has_boss := false) -> String  # 保留的兼容映射，has_boss=true -> boss
play_sfx(key, pitch := 1.0, db_offset := 0.0)
set_music_gain(v) / set_sfx_gain(v) / set_enabled(on)
```

### 静音（M 键）

按 **M** 静音 / 取消静音。

**静音不停播，只压到 -80dB。** 理由：如果静音时 `stop_bgm()`，
播放位置就归零了，取消静音会从头开始 —— 玩家按两次 M，曲子被硬生生打断重来。
他要的是"先别吵"，不是"换一首"。让 BGM 继续走、只是听不见，
取消静音时接的就是当前这一小节。

音效则相反：静音时直接不播（音效没有"位置"可保留，播了只会白占 8 路 voice）。

---

## 6. 回归验证（第 22 套）

`tools/verify_audio.gd`（**329 项断言**）验证资源、PCM、循环、播放和接线；
`tools/verify_music_scenes.gd`（**18 项断言**）验证标题/六章/商店/战斗/Boss/结局/重开的 BGM 状态。

```
A. 载入       26 个资源全部 ResourceLoader.exists() == true
B. 格式       RIFF/WAVE 合法、PCM、单声道、22050、16bit
C. 电平       峰值 0.70~0.99、RMS >= 0.04
D. 首尾       循环曲：首尾差 <= 本曲峰值 * 2%；非循环曲/音效：首尾淡到静音
E. loop_mode  循环曲 == LOOP_FORWARD，单次曲 == LOOP_DISABLED
F/G. 播放     playing == true、位置真的在推进、重复播不重置
H. 并发       8 路池能同时响 5 个
I. 降级       缺失资源不崩、不刷屏
J. 反例自检   三条（见下）
K. 接线       main.gd 里 14 个音效 + 标题/商店/战斗/Boss/章节/结局切曲全部真的写了
```

### 为什么 B/C/D 要直接读源 WAV 字节

导入设置是 `compress/mode=2`（QOA 有损压缩），所以 `load()` 拿到的
`AudioStreamWAV.data` 是 **QOA 码流，不是 PCM 采样**。想在样本级验首尾连续，
只能绕过引擎回源文件解 RIFF。

### D 组的基准是"本曲峰值"，不是满量程也不是内部最大斜率

我先后用错过两种基准，都记在代码注释里：

1. **相对满量程 2%** —— 一个 -40dB 的安静长音里，满量程 2% 的台阶
   听上去比曲子本身还响。判据必须跟着曲子自己的响度走。
2. **相对内部最大相邻差** —— 一条**完全连续**的正弦会被判成有缝：
   正弦过零点的正常步进就是它的最大斜率，首尾差恰好等于一格正常步进，
   这恰恰证明它是连续的。用内部斜率做基准会惩罚"本来波形就陡峭"的曲子。

最终用「本曲峰值 × 2%」：既跟随响度，又不被波形陡峭度误导。

### J 组反例自检

```
自检①  响度正常的曲子首尾断层（首尾 16384 > 限 327）        → 必须抓到
自检②  安静曲子（峰值仅 2000）里 100 的台阶（> 限 40）      → 必须抓到
自检③  首尾连续的正弦（首尾 150 <= 限 160）                 → 必须放过
```

② 专门守"基准必须是本曲峰值，不能是满量程"；
③ 专门守"不能把好的判成坏的"—— 我用错基准时就是在这里翻车的。

### 断言总数下界 `MIN_ASSERTIONS = 223`

存在的理由是一个真实事故：`_playback()` 内部有 `await`，但调用处忘了写 `await`，
于是协程被静默丢弃 —— 函数里 5 条断言一条都没跑，汇总打印
`216 PASS / 0 FAIL`、`AUDIO_RESULT=PASS`，一切看起来完美。

**断言变少和断言变红是两种故障，前者不会自己冒出来。**
所以钉一个下界：新增断言时必须同步抬高它，忘记抬就报一点红；
哪天协程又被悄悄丢了，这个数字会先塌下来。

---

## 7. 修改音频的步骤

```bash
# 1. 改乐谱（原有四首/音效在 make_audio.py；扩展八首在 make_music.py）
# 2. 重新生成
py -u tools/art/make_audio.py

# 3. 重新导入（否则引擎看不到新文件）
export APPDATA="D:\AI WorkSpace\DeepseekSpace\_tmp_appdata"
"D:/Godot 4.7/Godot_v4.7.2-stable_win64_console.exe" --headless --editor --path . --quit

# 4. 改时长时要同步改 verify_audio.gd 的 EXPECT_DUR（否则时长断言会红）
# 5. 验证
"D:/Godot 4.7/Godot_v4.7.2-stable_win64_console.exe" --headless --path . \
  --script res://tools/verify_audio.gd
```

新增音效时还要：
- `audio_manager.gd` 的 `SFX` 数组里加 key；
- `main.gd` 里真的调用 `_sfx("sfx_xxx")`（否则 K 组接线断言会红）；
- 抬高 `MIN_ASSERTIONS`。

---

## 8. 已知限制

- **纯合成的声音没有"真实录音"的质感**。这是约束下的必然结果（无网络、无素材库、
  无采样器），不是没做好。低音 drone + 钟琴 + 鲸歌的组合听起来是"深海古塔"，
  但它的音色是电子合成的，不是真的长笛或大提琴。
- **没有 3D 定位、没有动态混音、没有总线压缩**。只有一条 `Master` 总线，
  音乐固定 -8dB、音效固定 -5dB。对 2D 格子游戏够用，但不是专业音频管线的水平。
- **没有音乐音量 / 音效音量的分离开关**。`set_music_gain()` / `set_sfx_gain()`
  已经存在且能工作，但没有 UI 挂上去，也没有快捷键。加设置面板时直接调这两个即可。
- **headless 下 AudioServer driver 是 `Dummy`**。播放位置仍然会推进
  （实测 20 帧推进 0.19s），所以回归能验播放行为，但**听不到声音** ——
  音色好不好听只能人工窗口模式确认。
