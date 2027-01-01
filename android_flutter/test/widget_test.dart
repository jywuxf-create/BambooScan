import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';

import 'package:page_straighten/core/perspective.dart';
import 'package:page_straighten/core/seal.dart';
import 'package:page_straighten/core/signature.dart';

void main() {
  test('solveHomography 是恒等变换（单位四角）', () {
    final src = [Pt(0, 0), Pt(100, 0), Pt(100, 100), Pt(0, 100)];
    final dst = [Pt(0, 0), Pt(100, 0), Pt(100, 100), Pt(0, 100)];
    final h = solveHomography(dst, src);
    final p = h.apply(50, 50);
    expect(p.x, closeTo(50, 1e-6));
    expect(p.y, closeTo(50, 1e-6));
  });

  test('透视映射：把四边形拉正后角点可逆映射', () {
    // 源四边形（略倾斜）
    final quad = [Pt(10, 8), Pt(90, 12), Pt(86, 92), Pt(6, 88)];
    final dst = [Pt(0, 0), Pt(100, 0), Pt(100, 100), Pt(0, 100)];
    final h = solveHomography(dst, quad);
    final back = h.apply(50, 50);
    final inv = h.invert();
    final p = inv.apply(back.x, back.y);
    expect(p.x, closeTo(50, 1e-6));
    expect(p.y, closeTo(50, 1e-6));
  });

  test('rotate90 尺寸与像素交换', () {
    // 2x1 白红两像素
    final rgba = Uint8List.fromList([255,255,255,255, 255,0,0,255]);
    final out = rotate90(rgba, 2, 1);
    // 1x2：顶 = 原 (0,0) 白像素，底 = 原 (1,0) 红像素
    expect(out.length, 2 * 1 * 4);
    expect(out[0], 255); // R
    expect(out[1], 255); // G
    expect(out[2], 255); // B
    expect(out[4], 255); // R
    expect(out[5], 0);   // G
    expect(out[6], 0);   // B
  });

  test('手写签名栅格化并叠加到页面', () {
    final strokes = [
      [const SigPoint(0.2, 0.2), const SigPoint(0.8, 0.2)],
    ];
    final sig = rasterizeSignature(strokes);
    expect(sig, isNotNull);
    expect(sig!.width, greaterThan(sig.height));
    final page = Uint8List(200 * 200 * 4);
    for (var i = 0; i < page.length; i++) {
      page[i] = 255;
    }
    final out = compositeSignature(page, 200, 200, sig, 0.5, 0.5);
    var dark = 0;
    for (var i = 0; i < out.length; i += 4) {
      if (out[i] < 100) dark++;
    }
    expect(dark, greaterThan(0));
    expect(page[0], 255);
  });

  test('印章白底转透明、裁剪并叠加到页面', () {    // 10x10 白底，中间 2x2 红色方块
    final src = Uint8List(10 * 10 * 4);
    for (var i = 0; i < 100; i++) {
      final k = i * 4;
      final x = i % 10, y = i ~/ 10;
      if (x >= 4 && x <= 5 && y >= 4 && y <= 5) {
        src[k] = 220; src[k + 1] = 30; src[k + 2] = 30;
      } else {
        src[k] = 250; src[k + 1] = 250; src[k + 2] = 250;
      }
      src[k + 3] = 255;
    }
    final seal = prepareSeal(src, 10, 10);
    expect(seal, isNotNull);
    // 2x2 方块 + 每边 2px padding = 6x6
    expect(seal!.width, 6);
    expect(seal.height, 6);
    final page = Uint8List(100 * 100 * 4);
    for (var i = 0; i < page.length; i++) {
      page[i] = 255;
    }
    final out = compositeSeal(page, 100, 100, seal, 0.5, 0.5);
    var reddish = 0;
    for (var i = 0; i < out.length; i += 4) {
      if (out[i] > 150 && out[i + 1] < 150) reddish++;
    }
    expect(reddish, greaterThan(0));
  });

  test('binarize 二值化为纯黑白像素', () {
    final rgba = Uint8List.fromList([
      60, 60, 60, 255, 60, 60, 60, 255,
      230, 230, 230, 255, 230, 230, 230, 255,
    ]);
    final out = binarize(rgba, 4, 1);
    expect(out[0], 0);
    expect(out[4], 0);
    expect(out[8], 255);
    expect(out[12], 255);
    expect(out[3], 255);
  });
}
