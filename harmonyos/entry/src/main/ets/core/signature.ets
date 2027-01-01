/**
 * 手写签名：把归一化笔画栅格化成透明底签名图，再叠加到页面 RGBA 上。
 */

export interface SigPoint {
  x: number;
  y: number;
}

export interface SignatureImage {
  width: number;
  height: number;
  rgba: Uint8Array;
}

const INK_R: number = 31;
const INK_G: number = 41;
const INK_B: number = 55;

/** 把一个圆刷印到 alpha 掩码上（边缘 1px 抗锯齿） */
function stampDisc(mask: Uint8Array, w: number, h: number, cx: number,
  cy: number, r: number): void {
  const x0 = Math.max(0, Math.floor(cx - r - 1));
  const x1 = Math.min(w - 1, Math.ceil(cx + r + 1));
  const y0 = Math.max(0, Math.floor(cy - r - 1));
  const y1 = Math.min(h - 1, Math.ceil(cy + r + 1));
  for (let y = y0; y <= y1; y++) {
    for (let x = x0; x <= x1; x++) {
      const dx = x + 0.5 - cx;
      const dy = y + 0.5 - cy;
      const d = Math.sqrt(dx * dx + dy * dy);
      let a = 0;
      if (d <= r) {
        a = 255;
      } else if (d <= r + 1) {
        a = Math.round((r + 1 - d) * 255);
      }
      const i = y * w + x;
      if (a > mask[i]) {
        mask[i] = a;
      }
    }
  }
}

/** 把手写笔画栅格化为签名图，自动裁掉四周空白；空笔画返回 null */
export function rasterizeSignature(strokes: SigPoint[][], size: number,
  brush: number): SignatureImage | null {
  const mask = new Uint8Array(size * size);
  const r = Math.max(2, brush * size);
  for (const stroke of strokes) {
    if (stroke.length === 0) {
      continue;
    }
    if (stroke.length === 1) {
      stampDisc(mask, size, size, stroke[0].x * size, stroke[0].y * size, r);
      continue;
    }
    for (let i = 1; i < stroke.length; i++) {
      const x0 = stroke[i - 1].x * size;
      const y0 = stroke[i - 1].y * size;
      const x1 = stroke[i].x * size;
      const y1 = stroke[i].y * size;
      const len = Math.sqrt((x1 - x0) * (x1 - x0) + (y1 - y0) * (y1 - y0));
      const stepPx = Math.max(1, r * 0.4);
      const steps = Math.max(1, Math.ceil(len / stepPx));
      for (let s = 0; s <= steps; s++) {
        const t = s / steps;
        stampDisc(mask, size, size, x0 + (x1 - x0) * t, y0 + (y1 - y0) * t, r);
      }
    }
  }
  let minX = size;
  let minY = size;
  let maxX = -1;
  let maxY = -1;
  for (let y = 0; y < size; y++) {
    const row = y * size;
    for (let x = 0; x < size; x++) {
      if (mask[row + x] > 0) {
        if (x < minX) {
          minX = x;
        }
        if (x > maxX) {
          maxX = x;
        }
        if (y < minY) {
          minY = y;
        }
        if (y > maxY) {
          maxY = y;
        }
      }
    }
  }
  if (maxX < 0) {
    return null;
  }
  const pad = 3;
  minX = Math.max(0, minX - pad);
  minY = Math.max(0, minY - pad);
  maxX = Math.min(size - 1, maxX + pad);
  maxY = Math.min(size - 1, maxY + pad);
  const cw = maxX - minX + 1;
  const ch = maxY - minY + 1;
  const rgba = new Uint8Array(cw * ch * 4);
  for (let y = 0; y < ch; y++) {
    for (let x = 0; x < cw; x++) {
      const a = mask[(y + minY) * size + (x + minX)];
      if (a === 0) {
        continue;
      }
      const di = (y * cw + x) * 4;
      rgba[di] = INK_R;
      rgba[di + 1] = INK_G;
      rgba[di + 2] = INK_B;
      rgba[di + 3] = a;
    }
  }
  const img: SignatureImage = { width: cw, height: ch, rgba: rgba };
  return img;
}

/** 把签名叠加到页面 RGBA 上；cx/cy 为签名中心归一化位置，widthFrac 为签名宽度占比 */
export function compositeSignature(page: Uint8Array, pw: number, ph: number,
  sig: SignatureImage, cx: number, cy: number, widthFrac: number): Uint8Array {
  const out = new Uint8Array(page.length);
  out.set(page);
  const targetW = Math.max(24, Math.round(pw * widthFrac));
  const targetH = Math.max(12, Math.round(targetW * sig.height / sig.width));
  const left = Math.round(cx * pw - targetW / 2);
  const top = Math.round(cy * ph - targetH / 2);
  for (let y = 0; y < targetH; y++) {
    const dy = top + y;
    if (dy < 0 || dy >= ph) {
      continue;
    }
    const sy = Math.min(sig.height - 1,
      Math.floor((y + 0.5) * sig.height / targetH));
    for (let x = 0; x < targetW; x++) {
      const dx = left + x;
      if (dx < 0 || dx >= pw) {
        continue;
      }
      const sx = Math.min(sig.width - 1,
        Math.floor((x + 0.5) * sig.width / targetW));
      const sa = sig.rgba[(sy * sig.width + sx) * 4 + 3];
      if (sa === 0) {
        continue;
      }
      const a = sa / 255.0;
      const di = (dy * pw + dx) * 4;
      out[di] = Math.round(INK_R * a + out[di] * (1 - a));
      out[di + 1] = Math.round(INK_G * a + out[di + 1] * (1 - a));
      out[di + 2] = Math.round(INK_B * a + out[di + 2] * (1 - a));
    }
  }
  return out;
}
