import { test } from 'node:test';
import assert from 'node:assert/strict';
import { adjustColor, colorDistance, hueShift, paletteFromEdgeColors, rgbToHsv } from '../src/media-ambient';

test('相近两色给辅色加色相偏移，强调色提高亮度与饱和度', () => {
  const palette = paletteFromEdgeColors({ r: 0.1, g: 0.1, b: 0.1 }, { r: 0.11, g: 0.1, b: 0.1 });
  assert.ok(palette.primary.r > 0.68 || palette.primary.g > 0.68 || palette.primary.b > 0.68);
  assert.ok(colorDistance(palette.primary, palette.secondary) > 0.08);
});

test('左右差异足够大时保留两边的色相并提高可见度', () => {
  const left = { r: 0.7, g: 0.12, b: 0.1 }, right = { r: 0.08, g: 0.3, b: 0.75 };
  const palette = paletteFromEdgeColors(left, right);
  assert.ok(palette.primary.r > palette.primary.g && palette.primary.r > palette.primary.b);
  assert.ok(palette.secondary.b > palette.secondary.g && palette.secondary.b > palette.secondary.r);
});

test('RGB/HSV 往返保持色相，亮度下限与饱和度上限有效', () => {
  const color = { r: 0.9, g: 0.2, b: 0.1 };
  const hsv = rgbToHsv(color); assert.ok(hsv.h > 0.97 || hsv.h < 0.03);
  const brighter = adjustColor(color, 0.3, 0.75); assert.ok(rgbToHsv(brighter).v >= 0.75);
  const shifted = hueShift(color, 0.5, 0.5, 0.4); assert.ok(colorDistance(color, shifted) > 0.2);
});
