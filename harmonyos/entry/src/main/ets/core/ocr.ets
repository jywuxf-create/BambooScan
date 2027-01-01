/**
 * 本地文字识别（CoreVisionKit textRecognition，端侧离线，支持中英文）。
 */
import { textRecognition } from '@kit.CoreVisionKit';
import { image } from '@kit.ImageKit';
import { loadPixelMap } from './imageio';

let ready: boolean = false;

/** 识别图片文件中的文字，失败返回空串 */
export async function recognizeFile(path: string): Promise<string> {
  let pm: image.PixelMap | null = null;
  try {
    if (!ready) {
      ready = await textRecognition.init();
    }
    pm = await loadPixelMap(path);
    const info = await pm.getImageInfo();
    const maxSide = Math.max(info.size.width, info.size.height);
    if (maxSide > 2000) {
      const k = 2000 / maxSide;
      await pm.scale(k, k);
    }
    const vision: textRecognition.VisionInfo = { pixelMap: pm };
    const cfg: textRecognition.TextRecognitionConfiguration = {
      isDirectionDetectionSupported: true
    };
    const res = await textRecognition.recognizeText(vision, cfg);
    return res.value;
  } catch (e) {
    console.error('OCR 识别失败: ' + JSON.stringify(e));
    return '';
  } finally {
    if (pm !== null) {
      pm.release();
    }
  }
}

/** 把 OCR 文本压成单行摘要（用于提示） */
export function ocrSummary(text: string, maxLen: number): string {
  const one = text.replace(/\s+/g, ' ').trim();
  if (one.length <= maxLen) {
    return one;
  }
  return one.substring(0, maxLen) + '…';
}
