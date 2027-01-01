import 'dart:math' as math;
import 'dart:typed_data';

/// 手写签名相关：笔画栅格化成透明底签名图，再叠加到页面 RGBA 上。

/// 归一化笔画点（按手写板宽度归一化，x/y ∈ 0..1）
class SigPoint {
  final double x;
  final double y;
  const SigPoint(this.x, this.y);
}

/// 透明底签名图（straight alpha，墨色 31/41/55）
class SignatureImage {
  final int width;
  final int height;
  final Uint8List rgba;
  const SignatureImage(this.width, this.height, this.rgba);
}

const int _inkR = 31;
const int _inkG = 41;
const int _inkB = 55;

/// 把一个圆刷印到 alpha 掩码上
void _stampDisc(Uint8List mask, int w, int h, double cx, double cy, double r) {
  final x0 = math.max(0, (cx - r - 1).floor());
  final x1 = math.min(w - 1, (cx + r + 1).ceil());
  final y0 = math.max(0, (cy - r - 1).floor());
  final y1 = math.min(h - 1, (cy + r + 1).ceil());
  for (var y = y0; y <= y1; y++) {
    for (var x = x0; x <= x1; x++) {
      final dx = x + 0.5 - cx;
      final dy = y + 0.5 - cy;
      final d = math.sqrt(dx * dx + dy * dy);
      int a = 0;
      if (d <= r) {
        a = 255;
      } else if (d <= r + 1) {
        a = ((r + 1 - d) * 255).round();
      }
      final i = y * w + x;
      if (a > mask[i]) mask[i] = a;
    }
  }
}

/// 把手写笔画栅格化成签名图，自动裁掉四周空白
SignatureImage? rasterizeSignature(
  List<List<SigPoint>> strokes, {
  int size = 600,
  double brush = 0.0075,
}) {
  final mask = Uint8List(size * size);
  final r = math.max(2.0, brush * size);
  for (final stroke in strokes) {
    if (stroke.isEmpty) continue;
    if (stroke.length == 1) {
      _stampDisc(mask, size, size, stroke[0].x * size, stroke[0].y * size, r);
      continue;
    }
    for (var i = 1; i < stroke.length; i++) {
      final x0 = stroke[i - 1].x * size;
      final y0 = stroke[i - 1].y * size;
      final x1 = stroke[i].x * size;
      final y1 = stroke[i].y * size;
      final len = math.sqrt((x1 - x0) * (x1 - x0) + (y1 - y0) * (y1 - y0));
      final steps = math.max(1, (len / math.max(1.0, r * 0.4)).ceil());
      for (var s = 0; s <= steps; s++) {
        final t = s / steps;
        _stampDisc(mask, size, size, x0 + (x1 - x0) * t, y0 + (y1 - y0) * t, r);
      }
    }
  }
  // 求非空外接框
  var minX = size, minY = size, maxX = -1, maxY = -1;
  for (var y = 0; y < size; y++) {
    final row = y * size;
    for (var x = 0; x < size; x++) {
      if (mask[row + x] > 0) {
        if (x < minX) minX = x;
        if (x > maxX) maxX = x;
        if (y < minY) minY = y;
        if (y > maxY) maxY = y;
      }
    }
  }
  if (maxX < 0) return null;
  const pad = 3;
  minX = math.max(0, minX - pad);
  minY = math.max(0, minY - pad);
  maxX = math.min(size - 1, maxX + pad);
  maxY = math.min(size - 1, maxY + pad);
  final cw = maxX - minX + 1;
  final ch = maxY - minY + 1;
  final rgba = Uint8List(cw * ch * 4);
  for (var y = 0; y < ch; y++) {
    for (var x = 0; x < cw; x++) {
      final a = mask[(y + minY) * size + (x + minX)];
      if (a == 0) continue;
      final di = (y * cw + x) * 4;
      rgba[di] = _inkR;
      rgba[di + 1] = _inkG;
      rgba[di + 2] = _inkB;
      rgba[di + 3] = a;
    }
  }
  return SignatureImage(cw, ch, rgba);
}

/// 把签名叠加到页面 RGBA 上；cx/cy 为签名中心在页面上的归一化位置，
/// widthFrac 为签名宽度占页面宽度的比例。返回新缓冲（不修改输入）。
Uint8List compositeSignature(
  Uint8List page,
  int pw,
  int ph,
  SignatureImage sig,
  double cx,
  double cy, {
  double widthFrac = 0.34,
}) {
  final out = Uint8List.fromList(page);
  final targetW = math.max(24, (pw * widthFrac).round());
  final targetH = math.max(12, (targetW * sig.height / sig.width).round());
  final left = (cx * pw - targetW / 2).round();
  final top = (cy * ph - targetH / 2).round();
  for (var y = 0; y < targetH; y++) {
    final dy = top + y;
    if (dy < 0 || dy >= ph) continue;
    final sy = ((y + 0.5) * sig.height / targetH).floor().clamp(0, sig.height - 1);
    for (var x = 0; x < targetW; x++) {
      final dx = left + x;
      if (dx < 0 || dx >= pw) continue;
      final sx = ((x + 0.5) * sig.width / targetW).floor().clamp(0, sig.width - 1);
      final sa = sig.rgba[(sy * sig.width + sx) * 4 + 3];
      if (sa == 0) continue;
      final a = sa / 255.0;
      final di = (dy * pw + dx) * 4;
      out[di] = (_inkR * a + out[di] * (1 - a)).round();
      out[di + 1] = (_inkG * a + out[di + 1] * (1 - a)).round();
      out[di + 2] = (_inkB * a + out[di + 2] * (1 - a)).round();
    }
  }
  return out;
}
