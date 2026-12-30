# -*- coding: utf-8 -*-
"""make_music.py —— 《深海魔塔》扩展配乐（纯标准库程序化合成，可复现）。

新增 8 首：
  bgm_title.wav    标题/主菜单：宽广、神秘，像在深海入口等待
  bgm_shop.wav     商店：明亮温暖，八音盒/拨弦的市集感
  bgm_battle.wav   普通战斗：128 BPM，紧凑但不压过 Boss
  bgm_coral.wav    第二章 珊瑚回廊：D 大调，流动明亮
  bgm_wreck.wav    第三章 沉船墓场：慢速小调，回声与长余响
  bgm_rift.wav     第四章 深渊裂谷：96 BPM，低音脉冲与暗色固定音型
  bgm_whale.wav    第五章 鲸骨王庭：极慢、空灵、鲸歌滑音
  bgm_throne.wav   第六章 海皇王座：庄重、有压迫感的行进口

全部为 22050Hz 单声道 16bit；循环曲用 fold_tail + 环形混响做到首尾无缝。
单独生成：python tools/art/make_music.py
（make_audio.py 也会在生成原有音效/BGM 后调用这里的 TRACKS。）
"""

import math
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import synth_core as S
from synth_core import Buf, RATE, chord, glide, hz, hzs, noise, tone

OUT = os.path.join(os.path.dirname(os.path.dirname(os.path.dirname(
    os.path.abspath(__file__)))), "assets", "audio")
TAIL = 6.0


def drone(buf, t0, dur, freq, amp, breathe_hz=0.07, layers=3, detunes=(0.0, 5.0, -7.0)):
    """持续低音；频率整数周期化，保证循环点相位连续（与 make_audio.py 同算法）。"""
    if freq <= 0.0 or amp <= 0.0:
        return
    dur_s = int(dur * RATE)
    cycles = max(1, int(round(freq * dur)))
    f = cycles / dur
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


def _finish(out_path, buf, dur, peak=0.86, cutoff=4800.0, rev=(0.085, 0.42, 0.30, 3)):
    S.fold_tail(buf, int(dur * RATE))
    if cutoff is not None:
        S.lowpass(buf, cutoff, passes=1)
    S.ring_reverb(buf, delay_s=rev[0], decay=rev[1], wet=rev[2], taps=rev[3])
    S.soft_clip(buf, 1.12)
    return S.write_wav(out_path, buf, peak=peak), dur


def _pad_bars(buf, bars, bar, chords, amp=0.085, **kw):
    for b in range(bars):
        notes = chords[b % len(chords)]
        chord(buf, b * bar, bar * 0.94, hzs(notes), amp, kind="soft",
              attack=0.45, decay=0.85, sustain=0.68, release=1.4, **kw)


# ================================================================ 标题
def build_title(out_path):
    bpm = 60.0
    beat = 60.0 / bpm
    bar = 4.0 * beat
    bars = 8
    dur = bars * bar
    buf = Buf(int((dur + TAIL) * RATE))
    chords = [
        ["D3", "F3", "A3"], ["Bb2", "D3", "F3"], ["F3", "A3", "C4"],
        ["C3", "G3", "D4"], ["G2", "Bb2", "D3"], ["D3", "F3", "A3"],
        ["Bb2", "D3", "F3"], ["A2", "C#3", "E3"],
    ]
    drone(buf, 0.0, dur, hz("D2"), 0.19, breathe_hz=0.05, layers=3)
    _pad_bars(buf, bars, bar, chords, 0.095)
    # 标题动机：下行的疑问句，中间留两拍呼吸。
    melody = [
        (0, 2.0, "A4"), (2, 1.0, "D5"), (3, 1.0, "C5"),
        (4, 2.0, "A4"), (6, 2.0, "F4"),
        (8, 1.5, "G4"), (9.5, 0.5, "A4"), (10, 1.0, "C5"), (11, 1.0, "A4"),
        (16, 2.0, "D5"), (18, 1.0, "C5"), (19, 1.0, "A4"),
        (20, 2.0, "F4"), (22, 1.0, "G4"), (23, 1.0, "A4"),
        (24, 1.5, "Bb4"), (25.5, 0.5, "A4"), (26, 1.0, "G4"), (27, 1.0, "F4"),
        (28, 3.0, "E4"),
    ]
    for b_off, beats, note in melody:
        tone(buf, b_off * beat, beats * beat * 0.92, hz(note), 0.14, kind="reed",
             attack=0.12, decay=0.42, sustain=0.74, release=1.2)
    bells = ["D6", "A5", "F6", "C6", "A5", "D6", "C6", "A5"]
    for i in range(16):
        t0 = i * 2.0 * beat
        tone(buf, t0, 0.32, hz(bells[i % len(bells)]), 0.060,
             kind="bell", attack=0.008, decay=0.20, sustain=0.26, release=1.5)
    for t0, f0, f1, amp in [(-0.8, "A3", "D4", 0.062),
                            (dur * 0.42, "D4", "A3", 0.054),
                            (dur * 0.74, "F4", "C4", 0.050)]:
        glide(buf, t0, 2.8, hz(f0), hz(f1), amp, kind="soft",
              attack=0.8, release=2.0, curve=1.6)
    for i in range(6):
        noise(buf, i * (dur / 6.0), dur / 6.0 * 0.9, 0.018,
              cutoff=1000.0, attack=1.0, release=1.5, seed=9100 + i)
    return _finish(out_path, buf, dur, cutoff=4300.0, rev=(0.088, 0.45, 0.34, 4))


# ================================================================ 商店
def build_shop(out_path):
    bpm = 84.0
    beat = 60.0 / bpm
    bar = 4.0 * beat
    bars = 8
    dur = bars * bar
    buf = Buf(int((dur + TAIL) * RATE))
    roots = ["G2", "E2", "C2", "D2", "G2", "E2", "A2", "D2"]
    chords = [
        ["G3", "B3", "D4"], ["E3", "G3", "B3"], ["C3", "E3", "G3"], ["D3", "F#3", "A3"],
        ["G3", "B3", "D4"], ["E3", "G3", "B3"], ["A3", "C4", "E4"], ["D3", "F#3", "A3"],
    ]
    arps = [
        ["G5", "B5", "D6", "B5", "G5", "D5", "B5", "D6"],
        ["E5", "G5", "B5", "G5", "E5", "B4", "G5", "B5"],
        ["C5", "E5", "G5", "E5", "C5", "G4", "E5", "G5"],
        ["D5", "F#5", "A5", "F#5", "D5", "A4", "F#5", "A5"],
        ["G5", "B5", "D6", "B5", "G5", "D5", "B5", "D6"],
        ["E5", "G5", "B5", "G5", "E5", "B4", "G5", "B5"],
        ["A5", "C6", "E6", "C6", "A5", "E5", "C6", "E6"],
        ["D5", "F#5", "A5", "F#5", "D5", "A4", "F#5", "A5"],
    ]
    drone(buf, 0.0, dur, hz("G2"), 0.075, breathe_hz=0.12, layers=2)
    _pad_bars(buf, bars, bar, chords, 0.065)
    for b in range(bars):
        t_bar = b * bar
        # 轻快但不催促的八音盒琶音
        for k, note in enumerate(arps[b]):
            tone(buf, t_bar + k * beat * 0.5, 0.23, hz(note), 0.056, kind="bell",
                 attack=0.004, decay=0.12, sustain=0.25, release=0.75)
        # 拨弦低音 + 每拍小鼓点般的 sub
        for k in range(4):
            t0 = t_bar + k * beat
            tone(buf, t0, 0.22, hz(roots[b]), 0.072, kind="pluck",
                 attack=0.008, decay=0.10, sustain=0.30, release=0.22)
            if k % 2 == 1:
                tone(buf, t0, 0.08, hz("G1"), 0.085, kind="sub",
                     attack=0.003, decay=0.06, sustain=0.25, release=0.10)
    # 后半段一条温和的木管旋律
    mel = [(16, 1.5, "D5"), (17.5, 0.5, "E5"), (18, 1.0, "D5"), (19, 1.0, "B4"),
           (20, 1.5, "C5"), (21.5, 0.5, "D5"), (22, 1.0, "E5"), (23, 1.0, "G5"),
           (24, 1.0, "E5"), (25, 1.0, "C5"), (26, 1.0, "D5"), (27, 1.0, "E5"),
           (28, 2.0, "D5"), (30, 1.0, "B4"), (31, 1.0, "D5")]
    for b_off, beats, note in mel:
        tone(buf, b_off * beat, beats * beat * 0.85, hz(note), 0.095, kind="reed",
             attack=0.08, decay=0.28, sustain=0.70, release=0.65)
    for i in range(8):
        noise(buf, i * (dur / 8.0), dur / 8.0 * 0.85, 0.012,
              cutoff=1500.0, attack=0.7, release=1.0, seed=9300 + i)
    return _finish(out_path, buf, dur, cutoff=6800.0, rev=(0.071, 0.34, 0.24, 3))


# ================================================================ 普通战斗
def build_battle(out_path):
    bpm = 128.0
    beat = 60.0 / bpm
    bar = 4.0 * beat
    bars = 8
    dur = bars * bar
    buf = Buf(int((dur + TAIL) * RATE))
    roots = ["D2", "D2", "Bb1", "Bb1", "D2", "D2", "G2", "A2"]
    chords = [
        ["D3", "F3", "A3"], ["D3", "F3", "A3"], ["Bb2", "D3", "F3"], ["Bb2", "D3", "F3"],
        ["D3", "F3", "A3"], ["D3", "F3", "A3"], ["G2", "Bb2", "D3"], ["A2", "C#3", "E3"],
    ]
    drone(buf, 0.0, dur, hz("D2"), 0.15, breathe_hz=0.42, layers=2, detunes=(0.0, 8.0))
    _pad_bars(buf, bars, bar, chords, 0.066)
    ost = ["D4", "F4", "A4", "F4", "D4", "Bb3", "G3", "Bb3"]
    step = beat * 0.5
    for b in range(bars):
        t_bar = b * bar
        for k in range(8):
            t0 = t_bar + k * step
            if k % 2 == 0:
                # 低音拨弦；每拍落一个短促低频脉冲，形成可感知的行进
                tone(buf, t0, step * 0.82, hz(roots[b]), 0.105, kind="pluck",
                     attack=0.004, decay=0.10, sustain=0.28, release=0.16)
            if k % 4 == 0 or k == 3:
                tone(buf, t0, 0.07, hz("D1"), 0.12, kind="sub",
                     attack=0.002, decay=0.055, sustain=0.22, release=0.09)
            n = ost[(b * 8 + k) % len(ost)]
            tone(buf, t0, step * 0.78, hz(n), 0.052, kind="pluck",
                 attack=0.004, decay=0.065, sustain=0.24, release=0.13)
        # 每小节后半拍的高音亮片，像甲片碰撞
        for k in (1, 5):
            noise(buf, t_bar + k * beat, 0.035, 0.032, cutoff=5200.0,
                  attack=0.002, release=0.045, seed=9500 + b * 7 + k)
    # 短促的战斗号角动机（仅 8 小节中的后四小节出现）
    motif = ["A4", "D5", "C5", "A4", "F4", "G4", "A4", "C5"]
    for b in range(4, 8):
        for k in range(2):
            note = motif[(b - 4) * 2 + k]
            tone(buf, b * bar + k * beat * 2.0, beat * 1.35, hz(note), 0.095,
                 kind="reed", attack=0.035, decay=0.18, sustain=0.68, release=0.30)
    return _finish(out_path, buf, dur, cutoff=6200.0, rev=(0.058, 0.36, 0.23, 3))


# ================================================================ 第二章 珊瑚
def build_coral(out_path):
    bpm = 80.0
    beat = 60.0 / bpm
    bar = 4.0 * beat
    bars = 12
    dur = bars * bar
    buf = Buf(int((dur + TAIL) * RATE))
    chords = [
        ["D3", "F#3", "A3"], ["G3", "B3", "D4"], ["B2", "D3", "F#3"], ["A2", "C#3", "E3"],
    ]
    roots = ["D2", "G2", "B1", "A1"]
    arp_sets = [
        ["D5", "F#5", "A5", "D6", "A5", "F#5", "A5", "F#5"],
        ["G5", "B5", "D6", "G5", "D6", "B5", "G5", "D5"],
        ["B4", "D5", "F#5", "B5", "F#5", "D5", "F#5", "B4"],
        ["A4", "C#5", "E5", "A5", "E5", "C#5", "E5", "A4"],
    ]
    drone(buf, 0.0, dur, hz("D2"), 0.085, breathe_hz=0.09, layers=2)
    _pad_bars(buf, bars, bar, chords, 0.082)
    for b in range(bars):
        t_bar = b * bar
        ci = b % 4
        chord(buf, t_bar, bar * 0.9, hzs(chords[ci]), 0.045, kind="soft",
              attack=0.25, decay=0.45, sustain=0.72, release=0.7)
        tone(buf, t_bar, bar * 0.55, hz(roots[ci]), 0.09, kind="sub",
             attack=0.18, decay=0.45, sustain=0.55, release=0.7)
        for k, note in enumerate(arp_sets[ci]):
            t0 = t_bar + k * beat * 0.5
            amp = 0.060 * (0.72 + 0.28 * math.sin(S.TAU * (b * 8 + k) / 13.0))
            tone(buf, t0, 0.26, hz(note), amp, kind="bell",
                 attack=0.005, decay=0.14, sustain=0.28, release=1.05)
        # 第三人声和声：二、四小节用长音轻托
        if b % 2 == 1:
            note = ["A4", "B4", "F#4", "E4"][ci]
            tone(buf, t_bar + beat * 0.5, beat * 2.6, hz(note), 0.060, kind="reed",
                 attack=0.22, decay=0.5, sustain=0.68, release=1.0)
    melody = [
        (8, 2.0, "F#5"), (10, 1.0, "E5"), (11, 1.0, "D5"),
        (12, 2.0, "B4"), (14, 2.0, "D5"),
        (16, 1.5, "F#5"), (17.5, 0.5, "G5"), (18, 2.0, "A5"),
        (20, 2.0, "E5"), (22, 1.0, "D5"), (23, 1.0, "C#5"),
        (24, 2.0, "D5"), (26, 2.0, "F#5"),
        (28, 1.5, "B4"), (29.5, 0.5, "D5"), (30, 2.0, "G5"),
        (32, 2.0, "A5"), (34, 1.0, "F#5"), (35, 1.0, "E5"),
        (36, 1.0, "D5"), (37, 1.0, "E5"), (38, 2.0, "F#5"),
        (40, 3.0, "D5"),
    ]
    for b_off, beats, note in melody:
        tone(buf, b_off * beat, beats * beat * 0.92, hz(note), 0.11, kind="reed",
             attack=0.095, decay=0.28, sustain=0.74, release=0.8)
    for t0, f0, f1 in [(2.0, "A4", "D5"), (dur * 0.38, "D5", "F#5"),
                       (dur * 0.7, "B4", "E5")]:
        glide(buf, t0, 1.9, hz(f0), hz(f1), 0.035, kind="bell",
              attack=0.3, release=1.2, curve=1.4)
    for i in range(8):
        noise(buf, i * (dur / 8.0), dur / 8.0, 0.022, cutoff=2600.0,
              attack=0.7, release=1.2, seed=9700 + i)
    return _finish(out_path, buf, dur, cutoff=7200.0, rev=(0.095, 0.36, 0.29, 3))


# ================================================================ 第三章 沉船
def build_wreck(out_path):
    bpm = 60.0
    beat = 1.0
    bar = 4.0
    bars = 8
    dur = 32.0
    buf = Buf(int((dur + TAIL) * RATE))
    chords = [
        ["A2", "C3", "E3"], ["F2", "A2", "C3"], ["C3", "E3", "G3"], ["G2", "B2", "D3"],
        ["D3", "F3", "A3"], ["A2", "C3", "E3"], ["F2", "A2", "C3"], ["E2", "G#2", "B2"],
    ]
    drone(buf, 0.0, dur, hz("A1"), 0.23, breathe_hz=0.035, layers=3, detunes=(0.0, 6.0, -8.0))
    _pad_bars(buf, bars, bar, chords, 0.105)
    # 缓慢下行的钟琴动机，像雾里一声声钟
    for b, note in enumerate(["E5", "D5", "C5", "B4", "A4", "G4", "F4", "E4"]):
        t0 = b * bar + 0.0
        tone(buf, t0, 0.42, hz(note), 0.115, kind="bell",
             attack=0.008, decay=0.36, sustain=0.24, release=2.4)
        tone(buf, t0 + beat * 2.0, 0.32, hz(note) * 0.5, 0.050, kind="soft",
             attack=0.3, decay=0.7, sustain=0.55, release=1.8)
    # 低音木管叹息句
    mel = [(4, 2.5, "E4"), (6.5, 1.0, "D4"), (8, 2.0, "C4"), (12, 2.0, "B3"),
           (16, 2.5, "A3"), (20, 2.0, "F4"), (24, 2.0, "E4"), (28, 2.5, "C4")]
    for b_off, beats, note in mel:
        tone(buf, b_off * beat, beats, hz(note), 0.085, kind="reed",
             attack=0.35, decay=0.55, sustain=0.63, release=1.5)
    # 船板摩擦：偶发低频噪声 + 下坠滑音
    for i, t0 in enumerate([1.4, 9.0, 17.3, 25.1]):
        noise(buf, t0, 0.55, 0.046, cutoff=620.0, attack=0.06, release=0.6,
              seed=9900 + i * 13)
        glide(buf, t0 + 0.25, 1.4, hz("G3"), hz("D3"), 0.040, kind="soft",
              attack=0.25, release=0.9, curve=1.3)
    for i in range(6):
        noise(buf, i * (dur / 6.0), dur / 6.0 * 0.92, 0.022, cutoff=900.0,
              attack=1.0, release=1.4, seed=9950 + i)
    return _finish(out_path, buf, dur, cutoff=3050.0, rev=(0.109, 0.48, 0.37, 4))


# ================================================================ 第四章 裂谷
def build_rift(out_path):
    bpm = 96.0
    beat = 60.0 / bpm
    bar = 4.0 * beat
    bars = 12
    dur = bars * bar
    buf = Buf(int((dur + TAIL) * RATE))
    roots = ["D2", "D2", "Bb1", "Bb1", "G1", "G1", "A1", "A1", "D2", "D2", "Eb2", "Eb2"]
    chords = [
        ["D3", "F3", "A3"], ["D3", "F3", "A3"], ["Bb2", "D3", "F3"], ["Bb2", "D3", "F3"],
        ["G2", "Bb2", "D3"], ["G2", "Bb2", "D3"], ["A2", "C#3", "E3"], ["A2", "C#3", "E3"],
        ["D3", "F3", "A3"], ["D3", "F3", "A3"], ["Eb3", "G3", "Bb3"], ["Eb3", "G3", "Bb3"],
    ]
    drone(buf, 0.0, dur, hz("D2"), 0.19, breathe_hz=0.24, layers=3, detunes=(0.0, 11.0, -9.0))
    # 不协和的半音踏板：让“深渊”有持续的不安
    drone(buf, 0.0, dur, hz("Eb2"), 0.047, breathe_hz=0.145, layers=2, detunes=(0.0, 4.0))
    for b in range(bars):
        t_bar = b * bar
        chord(buf, t_bar, bar * 0.92, hzs(chords[b]), 0.083, kind="soft",
              attack=0.32, decay=0.62, sustain=0.68, release=1.1)
        # 每拍低音脉冲
        for k in range(4):
            t0 = t_bar + k * beat
            tone(buf, t0, 0.20, hz(roots[b]), 0.11, kind="sub",
                 attack=0.012, decay=0.11, sustain=0.45, release=0.20)
        # 短小的下行拨弦固定音型
        ost = ["D4", "A3", "F4", "Eb4", "D4", "C4", "Bb3", "A3"]
        for k in range(4):
            t0 = t_bar + k * beat + (beat * 0.5 if k == 3 else 0.0)
            note = ost[(b + k) % len(ost)]
            tone(buf, t0, 0.20, hz(note), 0.058, kind="pluck",
                 attack=0.005, decay=0.075, sustain=0.24, release=0.20)
        if b % 2 == 1:
            # 像远处金属回响的稀疏钟声
            tone(buf, t_bar + beat * 2.0, 0.30, hz("A5"), 0.044, kind="bell",
                 attack=0.004, decay=0.22, sustain=0.22, release=1.6)
    # 中后段进入的低音号角
    for b in range(4, 12):
        note = ["D3", "D3", "F3", "F3", "G3", "G3", "A3", "A3"][b - 4]
        tone(buf, b * bar, bar * 0.95, hz(note), 0.085, kind="reed",
             attack=0.18, decay=0.5, sustain=0.68, release=1.0)
    for i in range(9):
        noise(buf, i * (dur / 9.0), dur / 9.0 * 0.9, 0.021, cutoff=700.0,
              attack=0.8, release=1.2, seed=10200 + i)
    return _finish(out_path, buf, dur, cutoff=4800.0, rev=(0.080, 0.44, 0.31, 4))


# ================================================================ 第五章 鲸骨
def build_whale(out_path):
    bpm = 48.0
    beat = 60.0 / bpm
    bar = 4.0 * beat
    bars = 8
    dur = bars * bar
    buf = Buf(int((dur + TAIL) * RATE))
    chords = [
        ["D3", "F#3", "A3", "C#4"], ["D3", "F#3", "A3", "B3"],
        ["B2", "D3", "F#3", "A3"], ["G2", "B2", "D3", "F#3"],
        ["D3", "F#3", "A3", "C#4"], ["A2", "C#3", "E3", "G3"],
        ["B2", "D3", "F#3", "A3"], ["D3", "F#3", "A3", "D4"],
    ]
    drone(buf, 0.0, dur, hz("D2"), 0.21, breathe_hz=0.032, layers=3, detunes=(0.0, 7.0, -6.0))
    _pad_bars(buf, bars, bar, chords, 0.105)
    # 极慢的鲸歌：长滑音比节拍更重要
    whales = [
        (-1.0, "D4", "A4", 0.074), (4.5, "A4", "F#4", 0.064),
        (11.0, "B3", "F#4", 0.068), (18.0, "D4", "C#4", 0.060),
        (25.5, "G3", "D4", 0.066), (32.0, "F#4", "A3", 0.060),
    ]
    for t0, f0, f1, amp in whales:
        glide(buf, t0, 3.2, hz(f0), hz(f1), amp, kind="reed",
              attack=0.8, release=2.2, curve=1.7)
    # 像巨骨共鸣的钟声：极疏，高八度泛音
    for b, note in enumerate(["D6", "A5", "F#6", "E6", "D6", "B5", "A5", "D6"]):
        tone(buf, b * bar + 0.35, 0.5, hz(note), 0.050, kind="bell",
             attack=0.008, decay=0.38, sustain=0.22, release=2.8)
    # 深处缓慢呼吸
    for i in range(8):
        noise(buf, i * (dur / 8.0), dur / 8.0, 0.025, cutoff=650.0,
              attack=1.5, release=1.9, seed=10400 + i)
    return _finish(out_path, buf, dur, cutoff=4700.0, rev=(0.123, 0.52, 0.42, 5))


# ================================================================ 第六章 王座
def build_throne(out_path):
    bpm = 90.0
    beat = 60.0 / bpm
    bar = 4.0 * beat
    bars = 12
    dur = bars * bar
    buf = Buf(int((dur + TAIL) * RATE))
    roots = ["D2", "D2", "Bb1", "Bb1", "G1", "G1", "A1", "A1", "D2", "Bb1", "G1", "A1"]
    chords = [
        ["D3", "F3", "A3", "D4"], ["D3", "F3", "A3", "D4"],
        ["Bb2", "D3", "F3", "Bb3"], ["Bb2", "D3", "F3", "Bb3"],
        ["G2", "Bb2", "D3", "G3"], ["G2", "Bb2", "D3", "G3"],
        ["A2", "C#3", "E3", "A3"], ["A2", "C#3", "E3", "A3"],
        ["D3", "F3", "A3", "D4"], ["Bb2", "D3", "F3", "Bb3"],
        ["G2", "Bb2", "D3", "G3"], ["A2", "C#3", "E3", "G3"],
    ]
    drone(buf, 0.0, dur, hz("D2"), 0.20, breathe_hz=0.16, layers=3, detunes=(0.0, 8.0, -8.0))
    for b in range(bars):
        t_bar = b * bar
        # 王座厅的厚重和声
        chord(buf, t_bar, bar * 0.96, hzs(chords[b]), 0.105, kind="soft",
              attack=0.35, decay=0.7, sustain=0.70, release=1.3)
        # 每拍下行低音拨弦：稳重、有压迫的行进
        for k in range(4):
            tone(buf, t_bar + k * beat, beat * 0.82, hz(roots[b]), 0.11, kind="pluck",
                 attack=0.006, decay=0.12, sustain=0.32, release=0.22)
            if k == 0:
                tone(buf, t_bar, 0.10, hz("D1"), 0.10, kind="sub",
                     attack=0.003, decay=0.08, sustain=0.25, release=0.14)
        # 类似号角的钟琴仪式动机
        fanfare = ["A4", "D5", "F5", "E5", "D5", "Bb4", "A4", "G4"]
        for k in range(4):
            note = fanfare[(b * 2 + k) % len(fanfare)]
            t0 = t_bar + k * beat + (beat * 0.5 if k == 3 else 0.0)
            tone(buf, t0, beat * 0.74, hz(note), 0.074, kind="bell",
                 attack=0.01, decay=0.24, sustain=0.42, release=0.55)
        # 每小节一个长音簧片声部，让中频不只是拨弦
        if b % 2 == 0:
            lead = ["D4", "F4", "Bb3", "D4", "A3", "D4"][b // 2]
            tone(buf, t_bar, bar * 0.90, hz(lead),
                 0.075, kind="reed", attack=0.22, decay=0.5, sustain=0.70, release=1.2)
    for i in range(8):
        noise(buf, i * (dur / 8.0), dur / 8.0 * 0.9, 0.018, cutoff=1100.0,
              attack=0.8, release=1.2, seed=10600 + i)
    return _finish(out_path, buf, dur, cutoff=5600.0, rev=(0.091, 0.42, 0.30, 4))


TRACKS = [
    ("bgm_title", build_title),
    ("bgm_shop", build_shop),
    ("bgm_battle", build_battle),
    ("bgm_coral", build_coral),
    ("bgm_wreck", build_wreck),
    ("bgm_rift", build_rift),
    ("bgm_whale", build_whale),
    ("bgm_throne", build_throne),
]


def main():
    import time
    import wave
    if not os.path.isdir(OUT):
        os.makedirs(OUT)
    total = time.time()
    for name, fn in TRACKS:
        t = time.time()
        (size, peak, rms), dur = fn(os.path.join(OUT, name + ".wav"))
        with wave.open(os.path.join(OUT, name + ".wav"), "rb") as w:
            real_dur = w.getnframes() / float(w.getframerate())
        print("  %-14s %7.3fs %8d B peak=%.3f rms=%.3f (%.1fs)" % (
            name + ".wav", real_dur, size, peak, rms, time.time() - t))
    print("MUSIC_GEN=OK %.1fs" % (time.time() - total))


if __name__ == "__main__":
    main()
