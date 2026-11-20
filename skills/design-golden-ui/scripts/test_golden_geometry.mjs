#!/usr/bin/env node
/**
 * DesignGoldenUI 自测（Node）：比例、取整、居中、任务栏、DPI、非法输入。
 *
 *   node scripts/test_golden_geometry.mjs
 */

import { check, compute, fitAspect, goldenGameGeometry, roundHalfUp } from './golden_geometry.mjs';

const failures = [];

function eq(actual, expected, label) {
  if (actual !== expected) {
    failures.push(`${label}: got ${JSON.stringify(actual)}, want ${JSON.stringify(expected)}`);
    console.log(`FAIL ${label}: got ${actual}, want ${expected}`);
  } else {
    console.log(`ok   ${label} = ${actual}`);
  }
}

function referenceCases() {
  const cases = [
    [1920, 1080, 40, 1574, 905],
    [2560, 1440, 48, 2099, 1211],
    [1366, 768, 40, 1120, 633],
    [3840, 2160, 40, 3149, 1844],
    [1920, 1200, 40, 1574, 1009],
    [2880, 1800, 40, 2362, 1531],
    [3440, 1440, 48, 2821, 1211],
  ];
  for (const [sw, sh, tb, wantW, wantH] of cases) {
    const g = check(compute(sw, sh, tb));
    eq(g.width, wantW, `width ${sw}x${sh}`);
    eq(g.height, wantH, `height ${sw}x${sh} tb=${tb}`);
  }
}

function rounding() {
  eq(roundHalfUp(904.5), 905, 'roundHalfUp(.5) 进位');
  eq(roundHalfUp(904.4999), 904, 'roundHalfUp(.4999) 舍去');
  eq(roundHalfUp(2.5), 3, 'roundHalfUp(2.5) 不是银行家舍入');
}

function taskbarVariants() {
  const a = compute(1920, 1080, 0);
  const b = compute(1920, 1080, 48);
  eq(a.width, b.width, '任务栏不影响宽度');
  eq(b.height, roundHalfUp((1080 - 48) * 0.87), '任务栏 48 的高度');
  if (!(b.height < a.height)) failures.push('任务栏变厚时高度应变矮');
}

function centering() {
  for (const [sw, sh, tb] of [[1920, 1080, 40], [2560, 1440, 48], [1366, 768, 40], [3840, 2160, 96]]) {
    const g = check(compute(sw, sh, tb));
    const left = g.x;
    const right = sw - (g.x + g.width);
    if (Math.abs(left - right) > 1) failures.push(`${sw}x${sh} 左右留白不等 ${left}/${right}`);
    const top = g.y;
    const bottom = g.availableHeight - (g.y + g.height);
    if (Math.abs(top - bottom) > 1) failures.push(`${sw}x${sh} 上下留白不等 ${top}/${bottom}`);
  }
}

function ratioSweep() {
  for (let sw = 800; sw <= 4000; sw += 7) {
    for (let sh = 600; sh <= 2400; sh += 11) {
      for (const tb of [0, 24, 40, 48, 60, 96]) {
        if (sh - tb <= 240) continue;
        const g = compute(sw, sh, tb);
        if (Math.abs(g.width / sw - 0.82) > 0.001) failures.push(`width drift ${sw}x${sh}`);
        if (Math.abs(g.height / (sh - tb) - 0.87) > 0.001) failures.push(`height drift ${sw}x${sh} tb=${tb}`);
        check(g);
      }
    }
  }
}

function highDpi() {
  const logical = compute(Math.trunc(3840 / 2), Math.trunc(2160 / 2), Math.trunc(80 / 2));
  const native = compute(1920, 1080, 40);
  eq(logical.width, native.width, '200% 缩放宽度不变');
  eq(logical.height, native.height, '200% 缩放高度不变');
}

function invalidInput() {
  for (const [args, label] of [[[0, 1080, 40], '屏幕宽 0'], [[1920, 40, 40], '任务栏高过屏幕']]) {
    try {
      compute(...args);
      failures.push(`未拒绝非法输入：${label}`);
    } catch {
      console.log(`ok   拒绝非法输入：${label}`);
    }
  }
}

function gameShrink() {
  const g = goldenGameGeometry({ screenW: 1920, screenH: 1080, taskbar: 40, aspect: 16 / 9, fit: 'shrink' });
  check(g);
  eq(g.width, 1574, '16:9 shrink 宽');
  eq(g.height, 885, '16:9 shrink 高');
  eq(g.x, 173, '16:9 shrink x');
  eq(g.y, 78, '16:9 shrink y');
}

function gameLetterbox() {
  const g = goldenGameGeometry({ screenW: 1920, screenH: 1080, taskbar: 40, aspect: 4 / 3, fit: 'letterbox' });
  check(g);
  eq(g.width, 1574, 'letterbox 窗口宽');
  eq(g.height, 905, 'letterbox 窗口高');
  eq(g.content.width, 1207, '画面宽');
  eq(g.content.height, 905, '画面高');
  if (!g.game.pillarboxed) failures.push('4:3 应判为 pillarbox');
}

function gameAspectSweep() {
  for (const [sw, sh, tb] of [[1920, 1080, 40], [2560, 1440, 48], [1366, 768, 40], [3440, 1440, 48]]) {
    for (const ar of [16 / 9, 1.6, 21 / 9, 32 / 9, 4 / 3, 1.25, 1.0]) {
      for (const fit of ['shrink', 'letterbox']) {
        const g = goldenGameGeometry({ screenW: sw, screenH: sh, taskbar: tb, aspect: ar, fit });
        check(g);
        if (Math.abs(g.content.width - ar * g.content.height) > 1.5) {
          failures.push(`AR drift ${sw}x${sh} ${ar.toFixed(3)} ${fit}`);
        }
        const base = compute(sw, sh, tb);
        if (g.content.width > base.width + 1 || g.content.height > base.height + 1) {
          failures.push(`content out of golden box ${sw}x${sh} ${ar.toFixed(3)} ${fit}`);
        }
      }
    }
  }
}

function fitAspectPure() {
  const f = fitAspect(1574, 905, 16 / 9, 'shrink');
  eq(f.content.width, 1574, 'fitAspect 宽');
  eq(f.content.height, 885, 'fitAspect 高');
  eq(f.bars.top, 10, '上下黑边');
  try {
    fitAspect(100, 100, 0, 'shrink');
    failures.push('未拒绝 aspect<=0');
  } catch {
    console.log('ok   拒绝 aspect<=0');
  }
}


for (const [name, fn] of Object.entries({
  referenceCases, rounding, taskbarVariants, centering, ratioSweep, highDpi, invalidInput,
  gameShrink, gameLetterbox, gameAspectSweep, fitAspectPure,
})) {
  console.log(`\n== ${name} ==`);
  fn();
}

console.log();
if (failures.length) {
  console.log(`${failures.length} 项失败：`);
  failures.forEach((f) => console.log(' -', f));
  process.exit(1);
}
console.log('全部通过：公式、取整、居中、任务栏、DPI、非法输入、游戏宽高比适配');
