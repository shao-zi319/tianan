import { textRecognition } from '@kit.CoreVisionKit';
import { image } from '@kit.ImageKit';
import { operationError, requireThat } from '../domain/Common';

export function localRecognitionAvailable(): boolean {
  return canIUse('SystemCapability.AI.OCR.TextRecognition');
}

// A single page, on demand, into an editable draft. Callers retain the bitmap.
export async function recognizePage(pixels: image.PixelMap): Promise<string> {
  const unavailable = '此设备暂时无法在本机识别文字，请对照原件手动录入。';
  try {
    if (canIUse('SystemCapability.AI.OCR.TextRecognition')) {
      requireThat(await textRecognition.init(), unavailable);
      try {
        const result = await textRecognition.recognizeText({pixelMap: pixels}, {isDirectionDetectionSupported: true});
        const text = result.value.trim();
        requireThat(!!text && !/[\0\uFFFD]/.test(text), '没有识别到清晰文字，可以手工录入。');
        requireThat(text.length <= 32000, '单页识别结果超过 32000 字，请分段手动录入。');
        return text;
      } finally { try { await textRecognition.release(); } catch (_) {} }
    }
    throw new Error();
  } catch (e) { throw operationError(e as Error, unavailable); }
}
