/**
 * 封面柔光：对齐 macOS 1.5.0 的 AlbumArtworkColorExtractor。
 *
 * 只取封面左右各 10% 的边缘条求平均，避免大面积黑白背景把颜色拉灰。
 * 两色过近时给辅色加色相偏移；强调色提高饱和度与最低亮度。
 */

export interface PaletteRGB { r: number; g: number; b: number }
export interface AmbientPalette { primary: PaletteRGB; secondary: PaletteRGB }

const clamp = (value: number, min = 0, max = 1): number => Math.min(max, Math.max(min, value));

export function rgbToHsv({ r, g, b }: PaletteRGB): { h: number; s: number; v: number } {
  const max = Math.max(r, g, b), min = Math.min(r, g, b), delta = max - min;
  let h = 0;
  if (delta > 0) {
    if (max === r) h = ((g - b) / delta) % 6;
    else if (max === g) h = (b - r) / delta + 2;
    else h = (r - g) / delta + 4;
    h /= 6;
    if (h < 0) h += 1;
  }
  return { h, s: max === 0 ? 0 : delta / max, v: max };
}

export function hsvToRgb(h: number, s: number, v: number): PaletteRGB {
  const hue = (h % 1 + 1) % 1, sat = clamp(s), val = clamp(v);
  const chroma = val * sat, x = chroma * (1 - Math.abs((hue * 6) % 2 - 1)), m = val - chroma;
  let r = 0, g = 0, b = 0;
  if (hue < 1 / 6) [r, g, b] = [chroma, x, 0];
  else if (hue < 2 / 6) [r, g, b] = [x, chroma, 0];
  else if (hue < 3 / 6) [r, g, b] = [0, chroma, x];
  else if (hue < 4 / 6) [r, g, b] = [0, x, chroma];
  else if (hue < 5 / 6) [r, g, b] = [x, 0, chroma];
  else [r, g, b] = [chroma, 0, x];
  return { r: clamp(r + m), g: clamp(g + m), b: clamp(b + m) };
}

export function adjustColor(color: PaletteRGB, saturationBoost: number, minimumBrightness: number): PaletteRGB {
  const hsv = rgbToHsv(color);
  return hsvToRgb(hsv.h, clamp(hsv.s + saturationBoost), Math.max(hsv.v, minimumBrightness));
}

export function hueShift(color: PaletteRGB, offset: number, minimumSaturation: number, minimumBrightness: number): PaletteRGB {
  const hsv = rgbToHsv(color);
  return hsvToRgb(hsv.h + offset, Math.max(hsv.s, minimumSaturation), Math.max(hsv.v, minimumBrightness));
}

export function colorDistance(a: PaletteRGB, b: PaletteRGB): number {
  return Math.sqrt((a.r - b.r) ** 2 + (a.g - b.g) ** 2 + (a.b - b.b) ** 2);
}

/** 输入两条边缘条的平均色，输出与 mac 相同的两色配色。 */
export function paletteFromEdgeColors(left: PaletteRGB, right: PaletteRGB): AmbientPalette {
  const distinct = colorDistance(left, right) < 0.05
    ? { primary: left, secondary: hueShift(right, 0.12, 0.25, 0.5) }
    : { primary: left, secondary: right };
  return {
    primary: adjustColor(distinct.primary, 0.30, 0.75),
    secondary: adjustColor(distinct.secondary, 0.30, 0.55),
  };
}

export function averageRgba(pixels: ArrayLike<number>, offset = 0): PaletteRGB | null {
  const count = Math.floor((pixels.length - offset) / 4);
  if (count <= 0) return null;
  let r = 0, g = 0, b = 0;
  for (let index = 0; index < count; index += 1) {
    const at = offset + index * 4;
    r += pixels[at]; g += pixels[at + 1]; b += pixels[at + 2];
  }
  return { r: r / count / 255, g: g / count / 255, b: b / count / 255 };
}

/** 从已解码图片提取配色；非 data/blob 图片或画布不可用时返回 null。 */
export function extractAmbientPalette(image: CanvasImageSource & { naturalWidth?: number; naturalHeight?: number; width?: number; height?: number }): AmbientPalette | null {
  const width = Math.max(1, Math.min(96, Math.round(image.naturalWidth || image.width || 0)));
  const height = Math.max(1, Math.min(96, Math.round(image.naturalHeight || image.height || 0)));
  if (!width || !height) return null;
  const canvas = document.createElement('canvas');
  canvas.width = width; canvas.height = height;
  const context = canvas.getContext('2d', { willReadFrequently: true });
  if (!context) return null;
  try {
    context.drawImage(image, 0, 0, width, height);
    const strip = Math.max(1, Math.floor(width * 0.10));
    const left = context.getImageData(0, 0, strip, height);
    const right = context.getImageData(width - strip, 0, width - (width - strip), height);
    const leftColor = averageRgba(left.data), rightColor = averageRgba(right.data);
    return leftColor && rightColor ? paletteFromEdgeColors(leftColor, rightColor) : null;
  } catch {
    return null;
  }
}

export const paletteCss = (palette: AmbientPalette): { primary: string; secondary: string } => ({
  primary: `${Math.round(palette.primary.r * 255)} ${Math.round(palette.primary.g * 255)} ${Math.round(palette.primary.b * 255)}`,
  secondary: `${Math.round(palette.secondary.r * 255)} ${Math.round(palette.secondary.g * 255)} ${Math.round(palette.secondary.b * 255)}`,
});
