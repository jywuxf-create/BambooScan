import 'dart:io';

import 'package:flutter/services.dart';
import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';

/// 本地文字识别（端侧离线，支持中英文）：
/// - Android：Google ML Kit 中文模型
/// - iOS：系统 Vision 框架（zh-Hans）
class LocalOcr {
  static const MethodChannel _iosChannel = MethodChannel('riyao/ocr');
  static TextRecognizer? _recognizer;

  static TextRecognizer get _recognizerInstance =>
      _recognizer ??= TextRecognizer(script: TextRecognitionScript.chinese);

  /// 识别 JPEG 字节中的文字，失败返回空串
  static Future<String> recognizeJpeg(Uint8List jpeg) async {
    final dir = Directory.systemTemp.createTempSync('riyao_ocr_');
    final file = File('${dir.path}/page.jpg');
    try {
      await file.writeAsBytes(jpeg, flush: true);
      if (Platform.isIOS) {
        final text =
            await _iosChannel.invokeMethod<String>('recognize', {'path': file.path});
        return text ?? '';
      }
      final input = InputImage.fromFilePath(file.path);
      final result = await _recognizerInstance.processImage(input);
      return result.text;
    } catch (_) {
      return '';
    } finally {
      try {
        if (file.existsSync()) file.deleteSync();
        if (dir.existsSync()) dir.deleteSync(recursive: true);
      } catch (_) {}
    }
  }

  /// 压成单行摘要用于提示
  static String summary(String text, int maxLen) {
    final one = text.replaceAll(RegExp(r'\s+'), ' ').trim();
    if (one.length <= maxLen) return one;
    return '${one.substring(0, maxLen)}…';
  }
}
