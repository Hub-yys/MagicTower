# -*- coding: utf-8 -*-
"""make_audio.py —— 程序化生成《深海魔塔》全部音乐与音效。

为什么程序化：
  项目里所有美术资产都是代码生成的（`tools/art/make_*.py`），音乐同理。
  本机没有 ffmpeg / sox / lame，也没有 numpy —— 只有 Python 3.11 的
  `wave` / `struct` / `math` + 标准库 `array`。所以合成引擎自己写在
  `tools/art/synth_core.py`。

产物（`assets/audio/`）：
  bgm_tower.wav     主循环 BGM（F1~F9），58.18s，无缝循环
  bgm_boss.wav      BOSS BGM（F10 塔主），20.87s，无缝循环
  bgm_victory.wav   通关，8.0s，不循环
  bgm_gameover.wav  失败，10.0s，不循环
  sfx_*.wav         16 个音效

复现性：
  噪声用固定种子 LCG，同一个音符序列每次生成**逐字节相同**。
  `tools/verify_audio.gd` 会校验时长/峰值/循环点连续性；如果生成结果漂移，
  那些断言会立刻变红。

用法：
  cd MagicTower && py -u tools/art/make_audio.py
"""

import math
import os
import sys
import time
import wave

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import synth_core as S
from synth_core import Buf, RATE, chord, glide, hz, hzs, noise, tone
from make_music import TRACKS as MORE_BGM

OUT = os.path.join(os.path.dirname(os.path.dirname(os.path.dirname(
    os.path.abspath(__file__)))), "assets", "audio")

# 生成时预留的尾巴长度（秒）。长音符的释放段 + 混响尾会越界，
# 混完后 fold_tail 折回开头，循环点因此连续。
TAIL = 6.0


# ================================================================ 主循环 BGM

# 调性：D 小调（Dorian 味）。和声走向 8 小节循环两遍 = 16 小节。
# 声部走得很近，避免和弦跳动造成的"扯"感。
CHORDS = [
    ("Dm",    ["D3", "F3", "A3"],  "D2"),
    ("Bb",    ["D3", "F3", "Bb3"], "Bb1"),
    ("F",     ["C3", "F3", "A3"],  "F2"),
    ("Csus2", ["C3", "G3", "D4"],  "C2"),
    ("Dm",    ["D3", "F3", "A3"],  "D2"),
    ("Gm",    ["D3", "G3", "Bb3"], "G2"),
    ("Bb",    ["D3", "F3", "Bb3"], "Bb1"),
    ("A",     ["C#3", "E3", "A3"], "A2"),
]

# 主旋律只在小节 9~16 出现（前 8 小节留白，让氛围先铺开）。
# 五声音阶 D-E-F-A-C —— 怎么弹都不脏。
MELODY = [
    # (小节内起始拍, 时值拍, 音名)
    (0.0, 2.0, "A4"), (2.0, 2.0, "C5"),                  # 第 9 小节
    (0.0, 2.0, "D5"), (2.0, 1.0, "C5"), (3.0, 1.0, "A4"),  # 第 10 小节
    (0.0, 2.0, "C5"), (2.0, 2.0, "A4"),                  # 第 11 小节
    (0.0, 2.0, "F4"), (2.0, 2.0, "A4"),                  # 第 12 小节
    (0.0, 3.0, "D5"), (3.0, 1.0, "C5"),                  # 第 13 小节
    (0.0, 2.0, "A4"), (2.0, 2.0, "C5"),                  # 第 14 小节
    (0.0, 2.0, "D5"), (2.0, 2.0, "F5"),                  # 第 15 小节
    (0.0, 2.0, "E5"), (2.0, 2.0, "D5"),                  # 第 16 小节
]
MELODY_START_BAR = 8

# 钟琴琶音：每 3 拍一个音，在五声音阶里循环。
BELL_NOTES = ["A5", "D6", "C6", "F5", "A5", "C6", "D6", "C6"]


def drone(buf, t0, dur, freq, amp, breathe_hz=0.07, layers=3, detunes=(0.0, 5.0, -7.0)):
    """持续低音 drone（带缓慢幅度呼吸 + 微失谐叠层）。

    **频率被微调成整数周期**：`cycles = round(freq*dur)`，`f = cycles/dur`。
    否则循环点处相位不连续，会产生"噗"的一声。改动量 <0.01Hz，听不出来。
    """
    if freq <= 0.0 or amp <= 0.0:
        return
    dur_s = int(dur * RATE)
    cycles = max(1, int(round(freq * dur)))
    f = cycles / dur                      # ← 整数周期化
    start = int(t0 * RATE)
    total = min(dur_s, buf.n - start)
    if total <= 0:
        return
    d = buf.d
    incs = [S.TAU * f * (2.0 ** (c / 1200.0)) / RATE for c in detunes[:layers]]
    ph = [0.0] * len(incs)
    k = 1.0 / len(incs)
    for i in range(total):
        v = 0.0
        for j in range(len(incs)):
            v += math.sin(ph[j])
            ph[j] += incs[j]
        br = 0.72 + 0.28 * math.sin(S.TAU * breathe_hz * i / RATE)
        d[start + i] += v * k * br * amp


def build_tower(out_path):
    """主循环 BGM —— 深海古塔，安静、幽深、有一点光。"""
    bpm = 66.0
    beat = 60.0 / bpm
    bar = 4.0 * beat
    bars = 16
    dur = bars * bar
    buf = Buf(int((dur + TAIL) * RATE))

    # ---- 1) 踏板低音 D2 贯穿全曲（深海的"底"）
    drone(buf, 0.0, dur, hz("D2"), 0.20, breathe_hz=0.055, layers=3)

    # ---- 2) 铺底和弦（pad）：每小节一个，慢起慢收
    for b in range(bars):
        name, notes, root = CHORDS[b % len(CHORDS)]
        t0 = b * bar
        chord(buf, t0, bar * 0.95, hzs(notes), 0.115, kind="soft",
              attack=0.55, decay=0.9, sustain=0.70, release=1.7)
        # 和弦根音低八度轻轻点一下，给和声落点
        tone(buf, t0, bar * 0.6, hz(root) * 0.5, 0.085, kind="sub",
             attack=0.35, decay=0.7, sustain=0.55, release=1.1)

    # ---- 3) 钟琴琶音：稀疏、高、带长余响
    step = 3.0 * beat
    n_bells = int(dur / step)
    for i in range(n_bells):
        t0 = i * step
        # 幅度缓慢起伏，避免机械感
        amp = 0.082 * (0.62 + 0.38 * math.sin(S.TAU * i / 11.0))
        note = BELL_NOTES[i % len(BELL_NOTES)]
        tone(buf, t0, 0.30, hz(note), amp, kind="bell",
             attack=0.006, decay=0.22, sustain=0.26, release=1.5)

    # ---- 4) 主旋律（第 9 小节进入）
    for beat_off, beats, note in MELODY:
        t0 = (MELODY_START_BAR * bar) + beat_off * beat
        tone(buf, t0, beats * beat * 0.92, hz(note), 0.135, kind="reed",
             attack=0.16, decay=0.5, sustain=0.74, release=1.25)

    # ---- 5) 鲸歌滑音：3 次，很远、很慢
    for t0, f0, f1, amp in [(-1.0, "A3", "D4", 0.070),
                            (dur * 0.38, "D4", "A3", 0.062),
                            (dur * 0.72, "F4", "C4", 0.066)]:
        glide(buf, t0, 2.6, hz(f0), hz(f1), amp, kind="soft",
              attack=0.7, release=1.9, curve=1.6)

    # ---- 6) 水声底噪：极轻，像海流
    for i in range(9):
        noise(buf, i * (dur / 9.0), dur / 9.0 * 0.9, 0.020,
              cutoff=1100.0, attack=0.9, release=1.4, seed=7717 + i)

    S.fold_tail(buf, int(dur * RATE))
    S.lowpass(buf, 4200.0, passes=1)      # 压成"水下"质感
    S.ring_reverb(buf, delay_s=0.081, decay=0.46, wet=0.36, taps=4)
    S.soft_clip(buf, 1.12)
    return S.write_wav(out_path, buf, peak=0.86), dur


def build_boss(out_path):
    """BOSS BGM —— 塔主，紧张但不吵。"""
    bpm = 92.0
    beat = 60.0 / bpm
    bar = 4.0 * beat
    bars = 8
    dur = bars * bar
    buf = Buf(int((dur + TAIL) * RATE))

    # 低音踏板 + 三全音（D + G#）= 最直接的"不安"
    drone(buf, 0.0, dur, hz("D2"), 0.20, breathe_hz=0.30, layers=2, detunes=(0.0, 9.0))
    drone(buf, 0.0, dur, hz("G#1"), 0.055, breathe_hz=0.19, layers=2)

    # 八分音符拨弦固定音型
    ost = ["D4", "F4", "A4", "F4", "D4", "Bb3", "G3", "Bb3"]
    rhy = 0.5 * beat
    n = int(dur / rhy)
    for i in range(n):
        t0 = i * rhy
        b = int(t0 / bar) % bars
        root = ["D3", "D3", "Bb2", "Bb2", "D3", "D3", "G2", "A2"][b]
        tone(buf, t0, rhy * 0.85, hz(root), 0.098, kind="pluck",
             attack=0.005, decay=0.09, sustain=0.30, release=0.16)
        if i % 2 == 0:
            note = ost[(i // 2) % len(ost)]
            tone(buf, t0, rhy * 0.8, hz(note), 0.055, kind="pluck",
                 attack=0.004, decay=0.07, sustain=0.24, release=0.12)

    # 低沉长和弦，每两小节换一次
    for b in range(0, bars, 2):
        t0 = b * bar
        tones = CHORDS[(b // 2) % 2][1]
        chord(buf, t0, bar * 1.6, hzs(tones), 0.078, kind="soft",
              attack=0.6, decay=1.1, sustain=0.72, release=1.8)

    # 稀疏警钟
    for i in range(6):
        t0 = i * (dur / 6.0) + 0.4
        tone(buf, t0, 0.22, hz("D6"), 0.048, kind="bell",
             attack=0.004, decay=0.16, sustain=0.20, release=0.9)

    S.fold_tail(buf, int(dur * RATE))
    S.lowpass(buf, 5600.0, passes=1)
    S.ring_reverb(buf, delay_s=0.061, decay=0.40, wet=0.28, taps=3)
    S.soft_clip(buf, 1.15)
    return S.write_wav(out_path, buf, peak=0.86), dur


def build_victory(out_path):
    """通关 —— D 大调上行，明亮但不轻浮。"""
    dur = 8.0
    buf = Buf(int((dur + TAIL) * RATE))
    hz_d = hz("D3")

    # 主和弦铺底
    chord(buf, 0.0, 6.6, hzs(["D3", "F#3", "A3"]), 0.13, kind="soft",
          attack=0.25, decay=1.2, sustain=0.72, release=2.2)
    tone(buf, 0.0, 5.0, hz_d * 0.5, 0.10, kind="sub",
         attack=0.2, decay=1.0, sustain=0.6, release=1.5)

    # 上行琶音
    arp = ["D4", "F#4", "A4", "D5", "F#5", "A5"]
    for i, note in enumerate(arp):
        tone(buf, 0.30 + i * 0.28, 0.22, hz(note), 0.115, kind="bell",
             attack=0.004, decay=0.18, sustain=0.30, release=1.4)

    # 收尾大三和弦
    chord(buf, 2.50, 3.6, hzs(["D4", "F#4", "A4", "D5"]), 0.145, kind="bell",
          attack=0.02, decay=0.9, sustain=0.42, release=2.6)
    chord(buf, 2.50, 3.6, hzs(["D3", "A3"]), 0.075, kind="soft",
          attack=0.2, decay=1.0, sustain=0.6, release=2.6)

    S.lowpass(buf, 6800.0, passes=1)
    S.ring_reverb(buf, delay_s=0.093, decay=0.44, wet=0.30, taps=3)
    S.soft_clip(buf, 1.10)
    return S.write_wav(out_path, buf, peak=0.84), dur


def build_gameover(out_path):
    """失败 —— 缓慢下行，沉到海底。"""
    dur = 10.0
    buf = Buf(int((dur + TAIL) * RATE))

    chord(buf, 0.0, 6.0, hzs(["D3", "F3", "A3"]), 0.115, kind="soft",
          attack=0.5, decay=1.4, sustain=0.68, release=3.0)
    tone(buf, 0.0, 7.0, hz("D2"), 0.10, kind="sub",
         attack=0.4, decay=1.5, sustain=0.55, release=2.5)

    # 下行三音
    for i, note in enumerate(["D5", "A4", "F4"]):
        tone(buf, 0.6 + i * 1.5, 1.1, hz(note), 0.095, kind="bell",
             attack=0.01, decay=0.6, sustain=0.34, release=1.9)

    # 最后落到小三和弦，很轻
    chord(buf, 5.4, 3.6, hzs(["D3", "F3", "A3"]), 0.085, kind="soft",
          attack=0.6, decay=1.2, sustain=0.6, release=3.0)

    S.lowpass(buf, 3000.0, passes=1)
    S.ring_reverb(buf, delay_s=0.11, decay=0.5, wet=0.34, taps=3)
    S.soft_clip(buf, 1.10)
    return S.write_wav(out_path, buf, peak=0.80), dur


# ================================================================ 音效

def _sfx(dur, fn, peak=0.82, cutoff=None, rev=None):
    buf = Buf(int((dur + 0.35) * RATE))
    fn(buf)
    S.fold_tail(buf, int(dur * RATE))
    if cutoff:
        S.lowpass(buf, cutoff, passes=1)
    if rev:
        S.ring_reverb(buf, delay_s=rev[0], decay=0.34, wet=0.18, taps=2)
    S.soft_clip(buf, 1.05)
    return S.write_wav, buf, peak


def sfx_step(out):
    def f(buf):
        noise(buf, 0.0, 0.055, 0.30, cutoff=1500.0, attack=0.004, release=0.07, seed=21)
        tone(buf, 0.0, 0.03, hz("A1"), 0.10, kind="sub", attack=0.002, release=0.05)
    w, buf, peak = _sfx(0.11, f, cutoff=2600.0)
    return w(out, buf, peak=peak), 0.11


def sfx_blocked(out):
    def f(buf):
        tone(buf, 0.0, 0.05, hz("D1"), 0.42, kind="sub", attack=0.002, decay=0.05,
             sustain=0.2, release=0.10)
        noise(buf, 0.0, 0.045, 0.24, cutoff=700.0, attack=0.002, release=0.06, seed=33)
    w, buf, peak = _sfx(0.15, f, cutoff=1400.0)
    return w(out, buf, peak=peak), 0.15


def sfx_hit(out):
    def f(buf):
        noise(buf, 0.0, 0.055, 0.34, cutoff=4200.0, attack=0.001, release=0.05, seed=44)
        tone(buf, 0.0, 0.06, hz("D5"), 0.16, kind="pluck", attack=0.001, release=0.09)
        tone(buf, 0.0, 0.07, hz("A2"), 0.20, kind="sub", attack=0.001, release=0.10)
    w, buf, peak = _sfx(0.17, f, peak=0.88)
    return w(out, buf, peak=peak), 0.17


def sfx_kill(out):
    def f(buf):
        noise(buf, 0.0, 0.10, 0.28, cutoff=3200.0, attack=0.001, release=0.14, seed=55)
        for i, note in enumerate(["D5", "A4", "F4", "D4"]):
            tone(buf, i * 0.055, 0.10, hz(note), 0.16, kind="bell",
                 attack=0.002, decay=0.09, sustain=0.24, release=0.22)
        tone(buf, 0.0, 0.12, hz("D2"), 0.16, kind="sub", attack=0.002, release=0.20)
    w, buf, peak = _sfx(0.42, f, peak=0.86)
    return w(out, buf, peak=peak), 0.42


def sfx_hurt(out):
    def f(buf):
        noise(buf, 0.0, 0.08, 0.24, cutoff=1800.0, attack=0.002, release=0.12, seed=66)
        # 小二度摩擦 —— 不协和感
        tone(buf, 0.0, 0.14, hz("C4"), 0.15, kind="reed", attack=0.003, release=0.18)
        tone(buf, 0.0, 0.14, hz("C#4"), 0.12, kind="reed", attack=0.003, release=0.18)
        tone(buf, 0.0, 0.10, hz("D2"), 0.14, kind="sub", attack=0.002, release=0.16)
    w, buf, peak = _sfx(0.30, f, peak=0.86)
    return w(out, buf, peak=peak), 0.30


def sfx_pickup(out):
    def f(buf):
        tone(buf, 0.0, 0.05, hz("A5"), 0.20, kind="bell",
             attack=0.002, decay=0.05, sustain=0.30, release=0.16)
        tone(buf, 0.055, 0.06, hz("E6"), 0.16, kind="bell",
             attack=0.002, decay=0.06, sustain=0.30, release=0.22)
    w, buf, peak = _sfx(0.30, f, peak=0.84)
    return w(out, buf, peak=peak), 0.30


def sfx_door(out):
    def f(buf):
        noise(buf, 0.0, 0.16, 0.20, cutoff=900.0, attack=0.02, release=0.20, seed=77)
        tone(buf, 0.0, 0.16, hz("A2"), 0.16, kind="soft", attack=0.01, release=0.22)
        tone(buf, 0.10, 0.14, hz("D3"), 0.12, kind="soft", attack=0.01, release=0.22)
    w, buf, peak = _sfx(0.42, f, cutoff=3200.0)
    return w(out, buf, peak=peak), 0.42


def sfx_locked(out):
    def f(buf):
        # 两声闷响 —— "打不开"
        for k in range(2):
            t0 = k * 0.11
            tone(buf, t0, 0.045, hz("F2"), 0.26, kind="sub",
                 attack=0.002, decay=0.04, sustain=0.2, release=0.07)
            noise(buf, t0, 0.04, 0.16, cutoff=650.0, attack=0.002, release=0.06,
                  seed=88 + k)
    w, buf, peak = _sfx(0.30, f, peak=0.80, cutoff=1500.0)
    return w(out, buf, peak=peak), 0.30


def sfx_stairs(out):
    def f(buf):
        glide(buf, 0.0, 0.30, hz("D4"), hz("A5"), 0.16, kind="soft",
              attack=0.05, release=0.35, curve=1.5)
        for i, note in enumerate(["A5", "D6", "F#6"]):
            tone(buf, 0.10 + i * 0.09, 0.10, hz(note), 0.10, kind="bell",
                 attack=0.003, decay=0.09, sustain=0.28, release=0.45)
    w, buf, peak = _sfx(0.62, f, peak=0.82)
    return w(out, buf, peak=peak), 0.62


def sfx_levelup(out):
    def f(buf):
        arp = ["D5", "F5", "A5", "D6"]
        for i, note in enumerate(arp):
            tone(buf, i * 0.075, 0.09, hz(note), 0.16, kind="bell",
                 attack=0.002, decay=0.07, sustain=0.32, release=0.40)
        chord(buf, 0.30, 0.32, hzs(["D5", "A5", "D6"]), 0.10, kind="bell",
              attack=0.01, decay=0.20, sustain=0.32, release=0.55)
    w, buf, peak = _sfx(0.80, f, peak=0.84)
    return w(out, buf, peak=peak), 0.80


def sfx_npc(out):
    def f(buf):
        tone(buf, 0.0, 0.045, hz("E5"), 0.20, kind="bell",
             attack=0.002, decay=0.04, sustain=0.32, release=0.14)
    w, buf, peak = _sfx(0.24, f, peak=0.76)
    return w(out, buf, peak=peak), 0.24


def sfx_shop(out):
    def f(buf):
        for i, note in enumerate(["D6", "A5", "D6"]):
            tone(buf, i * 0.07, 0.05, hz(note), 0.16, kind="bell",
                 attack=0.002, decay=0.05, sustain=0.30, release=0.26)
    w, buf, peak = _sfx(0.34, f, peak=0.78)
    return w(out, buf, peak=peak), 0.34


def sfx_bagfull(out):
    def f(buf):
        for k in range(2):
            t0 = k * 0.09
            tone(buf, t0, 0.05, hz("Bb2"), 0.22, kind="reed",
                 attack=0.003, decay=0.05, sustain=0.28, release=0.09)
    w, buf, peak = _sfx(0.28, f, peak=0.74, cutoff=2200.0)
    return w(out, buf, peak=peak), 0.28


def sfx_combat_lose(out):
    def f(buf):
        tone(buf, 0.0, 0.10, hz("D3"), 0.18, kind="sub",
             attack=0.004, decay=0.08, sustain=0.3, release=0.18)
        tone(buf, 0.0, 0.10, hz("Ab2"), 0.14, kind="reed",
             attack=0.004, decay=0.08, sustain=0.3, release=0.18)
    w, buf, peak = _sfx(0.34, f, peak=0.76, cutoff=2400.0)
    return w(out, buf, peak=peak), 0.34


SFX = [
    ("sfx_step", sfx_step),
    ("sfx_blocked", sfx_blocked),
    ("sfx_hit", sfx_hit),
    ("sfx_kill", sfx_kill),
    ("sfx_hurt", sfx_hurt),
    ("sfx_pickup", sfx_pickup),
    ("sfx_door", sfx_door),
    ("sfx_locked", sfx_locked),
    ("sfx_stairs", sfx_stairs),
    ("sfx_levelup", sfx_levelup),
    ("sfx_npc", sfx_npc),
    ("sfx_shop", sfx_shop),
    ("sfx_bagfull", sfx_bagfull),
    ("sfx_combat_lose", sfx_combat_lose),
]


# ================================================================ 入口

def wav_info(path):
    with wave.open(path, "rb") as w:
        n = w.getnframes()
        return n / float(w.getframerate()), n


def main():
    if not os.path.isdir(OUT):
        os.makedirs(OUT)

    t_all = time.time()
    rows = []

    all_bgm = [("bgm_tower", build_tower), ("bgm_boss", build_boss),
               ("bgm_victory", build_victory), ("bgm_gameover", build_gameover)]
    all_bgm.extend(MORE_BGM)
    for name, fn in all_bgm:
        t = time.time()
        (size, peak, rms), dur = fn(os.path.join(OUT, name + ".wav"))
        real_dur, n = wav_info(os.path.join(OUT, name + ".wav"))
        rows.append((name + ".wav", real_dur, size, peak, rms, time.time() - t))
        print("  %-16s %6.2fs  %8d B  peak=%.3f rms=%.3f  (%.1fs)" %
              (name + ".wav", real_dur, size, peak, rms, time.time() - t))

    for name, fn in SFX:
        t = time.time()
        (size, peak, rms), dur = fn(os.path.join(OUT, name + ".wav"))
        real_dur, n = wav_info(os.path.join(OUT, name + ".wav"))
        rows.append((name + ".wav", real_dur, size, peak, rms, time.time() - t))
        print("  %-16s %6.2fs  %8d B  peak=%.3f rms=%.3f  (%.1fs)" %
              (name + ".wav", real_dur, size, peak, rms, time.time() - t))

    total = sum(r[2] for r in rows)
    print()
    print("共 %d 个文件，%.1f KB，总耗时 %.1f 秒" % (len(rows), total / 1024.0,
                                                time.time() - t_all))
    print("AUDIO_GEN=OK")


if __name__ == "__main__":
    main()
