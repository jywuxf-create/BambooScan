import 'dart:typed_data';
import 'package:image/image.dart' as img;

/// JPEG 解码为 RGBA 像素（返回 [rgba, width, height]）
class DecodedImage {
  final Uint8List rgba;
  final int width, height;
  DecodedImage(this.rgba, this.width, this.height);
}

DecodedImage decodeToRgba(Uint8List bytes) {
  final im = img.decodeImage(bytes);
  if (im == null) throw const FormatException('无法解码图片');
  final rgba = im.getBytes(order: img.ChannelOrder.rgba);
  return DecodedImage(rgba, im.width, im.height);
}

/// RGBA 编码为 JPEG
Uint8List encodeJpegRgba(Uint8List rgba, int w, int h, {int quality = 88}) {
  final im = img.Image.fromBytes(
      width: w, height: h, bytes: rgba.buffer,
      numChannels: 4, order: img.ChannelOrder.rgba);
  return Uint8List.fromList(img.encodeJpg(im, quality: quality));
}

/// 生成等比缩略图 JPEG（宽度不超过 thumbW）
Uint8List makeThumbnailJpeg(Uint8List rgba, int w, int h, {int thumbW = 260}) {
  final scale = thumbW / w;
  final tw = thumbW, th = (h * scale).round().clamp(1, 4000);
  final out = Uint8List(tw * th * 4);
  for (var y = 0; y < th; y++) {
    final sy = (y / scale).floor().clamp(0, h - 1);
    for (var x = 0; x < tw; x++) {
      final sx = (x / scale).floor().clamp(0, w - 1);
      final s = (sy * w + sx) * 4, d = (y * tw + x) * 4;
      out[d] = rgba[s]; out[d + 1] = rgba[s + 1];
      out[d + 2] = rgba[s + 2]; out[d + 3] = 255;
    }
  }
  return encodeJpegRgba(out, tw, th, quality: 78);
}
