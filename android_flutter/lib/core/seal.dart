import 'dart:math' as math;
import 'dart:typed_data';

/// 印章/图片盖章：白底转透明、自动裁剪，再双线性缩放到页面并叠加。

class SealImage {
  final int width;
  final int height;
  final Uint8List rgba; // straight alpha
  const SealImage(this.width, this.height, this.rgba);
}

/// 把白底图片转成透明底印章并裁掉四周空白；全白返回 null
SealImage? prepareSeal(Uint8List src, int w, int h) {
  if (w <= 0 || h <= 0) return null;
  final alpha = Uint8List(w * h);
  var minX = w, minY = h, maxX = -1, maxY = -1;
  for (var y = 0; y < h; y++) {
    final row = y * w;
    for (var x = 0; x < w; x++) {
      final i = row + x;
      final r = src[i * 4], g = src[i * 4 + 1], b = src[i * 4 + 2];
      final lum = (r * 299 + g * 587 + b * 114) ~/ 1000;
      var a = ((255 - lum) * 1.5).round();
      if (a > 255) a = 255;
      if (a < 12) {
        a = 0;
      } else {
        if (x < minX) minX = x;
        if (x > maxX) maxX = x;
        if (y < minY) minY = y;
        if (y > maxY) maxY = y;
      }
      alpha[i] = a;
    }
  }
  if (maxX < 0) return null;
  const pad = 2;
  minX = math.max(0, minX - pad);
  minY = math.max(0, minY - pad);
  maxX = math.min(w - 1, maxX + pad);
  maxY = math.min(h - 1, maxY + pad);
  final cw = maxX - minX + 1;
  final ch = maxY - minY + 1;
  // 过大的印章限制到 1200px 内，避免后续渲染过重
  const limit = 1200;
  final scale = math.min(1.0, limit / math.max(cw, ch));
  final ow = math.max(1, (cw * scale).round());
  final oh = math.max(1, (ch * scale).round());
  final out = Uint8List(ow * oh * 4);
  for (var y = 0; y < oh; y++) {
    final sy = (y / scale).floor().clamp(0, ch - 1);
    for (var x = 0; x < ow; x++) {
      final sx = (x / scale).floor().clamp(0, cw - 1);
      final si = (sy + minY) * w + (sx + minX);
      final a = alpha[si];
      if (a == 0) continue;
      final di = (y * ow + x) * 4;
      out[di] = src[si * 4];
      out[di + 1] = src[si * 4 + 1];
      out[di + 2] = src[si * 4 + 2];
      out[di + 3] = a;
    }
  }
  return SealImage(ow, oh, out);
}

/// 把印章叠加到页面 RGBA 上；cx/cy 为印章中心归一化位置，widthFrac 为宽度占页面比例
Uint8List compositeSeal(
  Uint8List page,
  int pw,
  int ph,
  SealImage seal,
  double cx,
  double cy, {
  double widthFrac = 0.28,
}) {
  final out = Uint8List.fromList(page);
  final targetW = math.max(16, (pw * widthFrac).round());
  final targetH = math.max(16, (targetW * seal.height / seal.width).round());
  final left = (cx * pw - targetW / 2).round();
  final top = (cy * ph - targetH / 2).round();
  for (var y = 0; y < targetH; y++) {
    final dy = top + y;
    if (dy < 0 || dy >= ph) continue;
    final fy = (y + 0.5) * seal.height / targetH - 0.5;
    final y0 = fy.floor().clamp(0, seal.height - 1);
    final y1 = math.min(seal.height - 1, y0 + 1);
    final wy = (fy - y0).clamp(0.0, 1.0);
    for (var x = 0; x < targetW; x++) {
      final dx = left + x;
      if (dx < 0 || dx >= pw) continue;
      final fx = (x + 0.5) * seal.width / targetW - 0.5;
      final x0 = fx.floor().clamp(0, seal.width - 1);
      final x1 = math.min(seal.width - 1, x0 + 1);
      final wx = (fx - x0).clamp(0.0, 1.0);
      final i00 = (y0 * seal.width + x0) * 4;
      final i10 = (y0 * seal.width + x1) * 4;
      final i01 = (y1 * seal.width + x0) * 4;
      final i11 = (y1 * seal.width + x1) * 4;
      final w00 = (1 - wx) * (1 - wy);
      final w10 = wx * (1 - wy);
      final w01 = (1 - wx) * wy;
      final w11 = wx * wy;
      final sa = seal.rgba[i00 + 3] * w00 +
          seal.rgba[i10 + 3] * w10 +
          seal.rgba[i01 + 3] * w01 +
          seal.rgba[i11 + 3] * w11;
      if (sa < 2) continue;
      final sr = seal.rgba[i00] * w00 +
          seal.rgba[i10] * w10 +
          seal.rgba[i01] * w01 +
          seal.rgba[i11] * w11;
      final sg = seal.rgba[i00 + 1] * w00 +
          seal.rgba[i10 + 1] * w10 +
          seal.rgba[i01 + 1] * w01 +
          seal.rgba[i11 + 1] * w11;
      final sb = seal.rgba[i00 + 2] * w00 +
          seal.rgba[i10 + 2] * w10 +
          seal.rgba[i01 + 2] * w01 +
          seal.rgba[i11 + 2] * w11;
      final a = (sa / 255.0).clamp(0.0, 1.0);
      final di = (dy * pw + dx) * 4;
      out[di] = (sr * a + out[di] * (1 - a)).round().clamp(0, 255);
      out[di + 1] = (sg * a + out[di + 1] * (1 - a)).round().clamp(0, 255);
      out[di + 2] = (sb * a + out[di + 2] * (1 - a)).round().clamp(0, 255);
    }
  }
  return out;
}
