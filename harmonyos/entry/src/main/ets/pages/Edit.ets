/**
 * 编辑页：四角拖拽透视拉正、旋转、增强、多页管理、保存归档、导出 PDF。
 */
import { router, promptAction } from '@kit.ArkUI';
import { image } from '@kit.ImageKit';
import { fileIo as fs, picker } from '@kit.CoreFileKit';
import { photoAccessHelper } from '@kit.MediaLibraryKit';
import { camera, cameraPicker } from '@kit.CameraKit';
import { store, suggestCategory, suggestTitleFromOcr } from '../core/archive';
import { EditParams } from '../core/edit_params';
import { Pt, detectCorners, warpPerspective, rotate90, enhance, binarize,
  grayscaleRgba, soften, brighten, estimateSkewAngle, deskew, dewarpFlat,
  removeBackgroundEdges, removeShadow, autoFixPage, ProcResult,
  drawAnnoLine, drawAnnoRect, drawAnnoEllipse, drawAnnoFreehand } from '../core/imageproc';
import {
  loadPixelMap, pixelMapToRgba, rgbaToPixelMap, savePixelMapJpeg,
  writeBytes, readBytes, importUriToJpegFile
} from '../core/imageio';
import { recognizeFile, ocrSummary } from '../core/ocr';
import { SigPoint, SignatureImage, rasterizeSignature, compositeSignature } from '../core/signature';
import { SealImage, prepareSeal, compositeSeal } from '../core/seal';
import { PdfBuilder } from '../core/pdfwriter';

const MAIN_YELLOW = '#FFB300';
const DARK_YELLOW = '#E09E00';
const TEXT_MAIN = '#2B2F36';
const TEXT_SUB = '#8A93A0';

interface StartPt {
  x: number;
  y: number;
}

@Entry
@Component
struct Edit {
  @State pageFiles: string[] = [];
  @State title: string = '';
  @State category: string = '其他';
  @State docId: string | null = null;
  @State ocrText: string = '';
  @State cur: number = 0;
  @State pm: image.PixelMap | null = null;
  @State imgW: number = 1;
  @State imgH: number = 1;
  @State corners: Pt[] = [];
  @State showCorners: boolean = false;
  @State busy: boolean = false;
  @State tmpDir: string = '';
  @State refreshTick: number = 0;
  @State previewW: number = 0;
  @State previewH: number = 0;
  @State showSigPad: boolean = false;
  @State hasPendingSig: boolean = false;
  @State hasPendingSeal: boolean = false;
  @State sealAllPages: boolean = false;
  @State filterName: string = '原图';
  @State shadowStrength: number = 0;
  @State compareOn: boolean = false;
  @State annoMode: string = '';
  @State annoColor: number = 1;
  @State annoWidth: number = 4;
  @State showAnnoBar: boolean = false;
  @State annoTick: number = 0;
  @State showTextDialog: boolean = false;
  @State annoTextInput: string = '';
  private originals: Map<number, Uint8Array> = new Map();
  private comparePm: image.PixelMap | null = null;
  private annoText: string = '';
  private annoPts: Pt[] = [];
  private annoReady: boolean = false;
  private annoSettings: RenderingContextSettings = new RenderingContextSettings(true);
  private annoCtx: CanvasRenderingContext2D = new CanvasRenderingContext2D(this.annoSettings);

  private pendingSig: SignatureImage | null = null;
  private pendingSeal: SealImage | null = null;
  private sigStrokes: SigPoint[][] = [];
  private sigDrawing: boolean = false;
  private sigReady: boolean = false;
  private sigPadW: number = 1;
  private sigPadH: number = 1;
  private sigLastX: number = 0;
  private sigLastY: number = 0;
  private sigSettings: RenderingContextSettings = new RenderingContextSettings(true);
  private sigCtx: CanvasRenderingContext2D = new CanvasRenderingContext2D(this.sigSettings);

  private rgbaCache: Uint8Array | null = null;
  private undoStacks: Map<number, Uint8Array[]> = new Map();
  private dragIndex: number = -1;
  private dragStart: StartPt = { x: 0, y: 0 };
  private canvasReady: boolean = false;
  private settings: RenderingContextSettings = new RenderingContextSettings(true);
  private ctx: CanvasRenderingContext2D = new CanvasRenderingContext2D(this.settings);

  aboutToAppear(): void {
    const p = router.getParams() as EditParams;
    this.pageFiles = p.pageFiles.slice();
    this.title = p.title;
    this.category = p.category;
    this.docId = p.docId;
    this.ocrText = p.text;
    const ctx = getContext(this);
    this.tmpDir = ctx.filesDir + '/tmp';
    if (!fs.accessSync(this.tmpDir)) {
      fs.mkdirSync(this.tmpDir, true);
    }
    this.loadPage();
  }

  private catColor(cat: string): string {
    if (cat === '合同') {
      return '#2F7CF6';
    } else if (cat === '发票') {
      return '#E5A00D';
    } else if (cat === '证明') {
      return '#1CAA70';
    } else if (cat === '证件') {
      return '#8B5CF6';
    }
    return '#6B7A8F';
  }

  private async loadPage(): Promise<void> {
    if (this.cur < 0 || this.cur >= this.pageFiles.length) {
      return;
    }
    this.busy = true;
    this.showCorners = false;
    this.corners = [];
    try {
      const pm = await loadPixelMap(this.pageFiles[this.cur]);
      const r = await pixelMapToRgba(pm);
      this.rgbaCache = r.rgba;
      if (!this.originals.has(this.cur)) {
        this.originals.set(this.cur, r.rgba.slice());
      }
      this.imgW = r.width;
      this.imgH = r.height;
      const old = this.pm;
      this.pm = pm;
      if (old !== null) {
        old.release();
      }
    } catch (e) {
      promptAction.showToast({ message: '页面加载失败' });
    }
    this.busy = false;
    this.refreshTick++;
    this.redrawLater();
  }

  private stackOf(i: number): Uint8Array[] {
    let st = this.undoStacks.get(i);
    if (st === undefined) {
      st = [];
      this.undoStacks.set(i, st);
    }
    return st;
  }

  private pushUndoAt(i: number, path: string): void {
    if (i < 0 || i >= this.pageFiles.length) {
      return;
    }
    try {
      const st = this.stackOf(i);
      st.push(readBytes(path));
      if (st.length > 8) {
        st.shift();
      }
    } catch (e) {
    }
  }

  private async pushUndo(): Promise<void> {
    if (this.cur < 0 || this.cur >= this.pageFiles.length) {
      return;
    }
    this.pushUndoAt(this.cur, this.pageFiles[this.cur]);
  }

  private async afterEdit(rgba: Uint8Array, w: number, h: number): Promise<void> {
    const pm = await rgbaToPixelMap(rgba, w, h);
    await savePixelMapJpeg(pm, this.pageFiles[this.cur], 88);
    this.rgbaCache = rgba;
    this.imgW = w;
    this.imgH = h;
    const old = this.pm;
    this.pm = pm;
    if (old !== null) {
      old.release();
    }
    this.refreshTick++;
  }

  private async opDetect(): Promise<void> {
    if (this.rgbaCache === null) {
      return;
    }
    const c = detectCorners(this.rgbaCache, this.imgW, this.imgH);
    if (c === null) {
      this.corners = this.defaultCorners();
      this.showCorners = true;
      promptAction.showToast({ message: '未检测到纸张边缘，已给默认四角，请手动调整' });
    } else {
      const n0: Pt = { x: c[0].x / this.imgW, y: c[0].y / this.imgH };
      const n1: Pt = { x: c[1].x / this.imgW, y: c[1].y / this.imgH };
      const n2: Pt = { x: c[2].x / this.imgW, y: c[2].y / this.imgH };
      const n3: Pt = { x: c[3].x / this.imgW, y: c[3].y / this.imgH };
      this.corners = [n0, n1, n2, n3];
      this.showCorners = true;
    }
    this.refreshTick++;
    this.redrawLater();
  }

  private defaultCorners(): Pt[] {
    const a: Pt = { x: 0.02, y: 0.02 };
    const b: Pt = { x: 0.98, y: 0.02 };
    const c: Pt = { x: 0.98, y: 0.98 };
    const d: Pt = { x: 0.02, y: 0.98 };
    return [a, b, c, d];
  }

  private async opWarp(): Promise<void> {
    if (this.rgbaCache === null || this.corners.length !== 4) {
      return;
    }
    const px: Pt[] = [];
    for (const c of this.corners) {
      const p: Pt = { x: c.x * this.imgW, y: c.y * this.imgH };
      px.push(p);
    }
    const dist = (a: Pt, b: Pt): number => {
      return Math.sqrt((a.x - b.x) * (a.x - b.x) + (a.y - b.y) * (a.y - b.y));
    };
    let outW = Math.round((dist(px[0], px[1]) + dist(px[3], px[2])) / 2);
    let outH = Math.round((dist(px[0], px[3]) + dist(px[1], px[2])) / 2);
    outW = Math.max(64, Math.min(5000, outW));
    outH = Math.max(64, Math.min(5000, outH));
    this.busy = true;
    try {
      await this.pushUndo();
      const r = warpPerspective(this.rgbaCache, this.imgW, this.imgH, px, outW, outH);
      await this.afterEdit(r.rgba, r.width, r.height);
      this.corners = [];
      this.showCorners = false;
      promptAction.showToast({ message: '透视拉正完成' });
    } catch (e) {
      promptAction.showToast({ message: '拉正失败' });
    }
    this.busy = false;
    this.refreshTick++;
    this.redrawLater();
  }

  private async opRotate(times: number): Promise<void> {
    if (this.rgbaCache === null) {
      return;
    }
    this.busy = true;
    try {
      await this.pushUndo();
      const r = rotate90(this.rgbaCache, this.imgW, this.imgH, times);
      await this.afterEdit(r.rgba, r.width, r.height);
    } catch (e) {
    }
    this.busy = false;
    this.refreshTick++;
    this.redrawLater();
  }

  /** 竹子扫描滤镜：原图 / 增强 / 柔和 / 增亮 / 灰度 / 黑白 */
  private async opFilter(name: string): Promise<void> {
    if (this.rgbaCache === null) {
      return;
    }
    this.filterName = name;
    if (name === '原图') {
      const orig = this.originals.get(this.cur);
      if (orig === undefined) {
        return;
      }
      await this.pushUndo();
      writeBytes(this.pageFiles[this.cur], orig);
      await this.loadPage();
      return;
    }
    this.busy = true;
    try {
      await this.pushUndo();
      let out: Uint8Array;
      if (name === '增强') {
        out = enhance(this.rgbaCache, this.imgW, this.imgH);
      } else if (name === '柔和') {
        out = soften(this.rgbaCache, this.imgW, this.imgH);
      } else if (name === '增亮') {
        out = brighten(this.rgbaCache, this.imgW, this.imgH);
      } else if (name === '灰度') {
        out = grayscaleRgba(this.rgbaCache, this.imgW, this.imgH);
      } else {
        out = binarize(this.rgbaCache, this.imgW, this.imgH);
      }
      await this.afterEdit(out, this.imgW, this.imgH);
      promptAction.showToast({ message: name + '完成' });
    } catch (e) {
    }
    this.busy = false;
    this.refreshTick++;
    this.redrawLater();
  }

  /** 校直当前页：行投影估计倾斜角并旋转回水平（桌面同款） */
  private async opDeskew(): Promise<void> {
    if (this.rgbaCache === null) {
      return;
    }
    this.busy = true;
    try {
      const angle = estimateSkewAngle(this.rgbaCache, this.imgW, this.imgH);
      if (Math.abs(angle) < 0.3) {
        promptAction.showToast({ message: '页面已接近水平，无需校直' });
      } else {
        await this.pushUndo();
        const out = deskew(this.rgbaCache, this.imgW, this.imgH, angle);
        await this.afterEdit(out, this.imgW, this.imgH);
        promptAction.showToast({ message: '已校直 ' + angle.toFixed(1) + '°' });
      }
    } catch (e) {
      promptAction.showToast({ message: '校直失败' });
    }
    this.busy = false;
    this.refreshTick++;
    this.redrawLater();
  }

  /** 纸张展平：条带行剖面互相关消除文字行弯曲（桌面同款） */
  private async opDewarp(): Promise<void> {
    if (this.rgbaCache === null) {
      return;
    }
    this.busy = true;
    try {
      await this.pushUndo();
      const out = dewarpFlat(this.rgbaCache, this.imgW, this.imgH);
      await this.afterEdit(out, this.imgW, this.imgH);
      promptAction.showToast({ message: '已完成纸张展平' });
    } catch (e) {
      promptAction.showToast({ message: '展平失败' });
    }
    this.busy = false;
    this.refreshTick++;
    this.redrawLater();
  }

  /** 去四边背景：检测纸张四角，纸外填白（桌面同款） */
  private async opRemoveBg(): Promise<void> {
    if (this.rgbaCache === null) {
      return;
    }
    this.busy = true;
    try {
      const out = removeBackgroundEdges(this.rgbaCache, this.imgW, this.imgH);
      if (out === null) {
        promptAction.showToast({ message: '未检测到纸张边缘，无法去背景' });
      } else {
        await this.pushUndo();
        await this.afterEdit(out, this.imgW, this.imgH);
        promptAction.showToast({ message: '已去除四边背景' });
      }
    } catch (e) {
      promptAction.showToast({ message: '去背景失败' });
    }
    this.busy = false;
    this.refreshTick++;
    this.redrawLater();
  }

  /** 一键处理：检测四角 → 拉正 → 校直 → 增强（桌面同款） */
  private async opAutoFix(): Promise<void> {
    if (this.rgbaCache === null) {
      return;
    }
    this.busy = true;
    try {
      const r: ProcResult | null = autoFixPage(this.rgbaCache, this.imgW, this.imgH);
      if (r === null) {
        promptAction.showToast({ message: '未检测到纸张边缘，一键处理失败' });
      } else {
        await this.pushUndo();
        await this.afterEdit(r.rgba, r.w, r.h);
        this.corners = [];
        this.showCorners = false;
        promptAction.showToast({ message: '一键处理完成：拉正+校直+增强' });
      }
    } catch (e) {
      promptAction.showToast({ message: '一键处理失败：' + JSON.stringify(e) });
    }
    this.busy = false;
    this.refreshTick++;
    this.redrawLater();
  }

  /** 去阴影：关/轻/中/强（桌面同款） */
  private async opShadow(strength: number): Promise<void> {
    if (this.rgbaCache === null) {
      return;
    }
    this.busy = true;
    try {
      await this.pushUndo();
      const out = removeShadow(this.rgbaCache, this.imgW, this.imgH, strength);
      await this.afterEdit(out, this.imgW, this.imgH);
      this.shadowStrength = strength;
      promptAction.showToast({
        message: strength === 0 ? '已关闭去阴影'
          : '去阴影强度：' + (strength >= 55 ? '强' : strength >= 30 ? '中' : '轻')
      });
    } catch (e) {
      promptAction.showToast({ message: '去阴影失败' });
    }
    this.busy = false;
    this.refreshTick++;
    this.redrawLater();
  }

  /** 重置本页：恢复进入编辑器时的原图 */
  private async opReset(): Promise<void> {
    const orig = this.originals.get(this.cur);
    if (orig === undefined) {
      return;
    }
    await this.pushUndo();
    writeBytes(this.pageFiles[this.cur], orig);
    await this.loadPage();
    promptAction.showToast({ message: '本页已重置为原图' });
  }

  /** 前后对比：切换显示原图 */
  private async opCompare(): Promise<void> {
    if (this.compareOn) {
      this.compareOn = false;
      if (this.comparePm !== null) {
        this.comparePm.release();
        this.comparePm = null;
      }
      return;
    }
    const orig = this.originals.get(this.cur);
    if (orig === undefined) {
      return;
    }
    try {
      const pm = await rgbaToPixelMap(orig, this.imgW, this.imgH);
      this.comparePm = pm;
      this.compareOn = true;
    } catch (e) {
      promptAction.showToast({ message: '对比加载失败' });
    }
    this.refreshTick++;
  }

  /** 保存当前页：仅导出正在编辑的页 */
  private async opExportCurrentPage(): Promise<void> {
    this.busy = true;
    try {
      const ctx = getContext(this);
      const dir = ctx.filesDir + '/exports';
      if (!fs.accessSync(dir)) {
        fs.mkdirSync(dir, true);
      }
      const name = this.safeFileName(this.title) + '_第' + (this.cur + 1) + '页.jpg';
      fs.copyFileSync(this.pageFiles[this.cur], dir + '/' + name);
      let saved = false;
      try {
        const docPicker = new picker.DocumentViewPicker(ctx);
        const opts: picker.DocumentSaveOptions = { newFileNames: [name] };
        const uris = await docPicker.save(opts);
        if (uris.length > 0) {
          const bytes = readBytes(this.pageFiles[this.cur]);
          const f = fs.openSync(uris[0],
            fs.OpenMode.READ_WRITE | fs.OpenMode.TRUNC);
          fs.writeSync(f.fd, bytes.buffer);
          fs.closeSync(f.fd);
          saved = true;
        }
      } catch (e) {
        console.error('保存当前页失败: ' + JSON.stringify(e));
      }
      promptAction.showToast({
        message: saved ? '已保存当前页：' + name : '已导出当前页到：' + dir
      });
    } catch (e) {
      promptAction.showToast({ message: '导出失败：' + JSON.stringify(e) });
    }
    this.busy = false;
    this.refreshTick++;
  }

  /** 把拖动的批注图形栅格化到页面 */
  private async commitAnnoShape(): Promise<void> {
    if (this.rgbaCache === null || this.annoPts.length < 2) {
      this.annoPts = [];
      return;
    }
    this.busy = true;
    try {
      await this.pushUndo();
      const out = this.rgbaCache.slice();
      const a = this.annoPts[0];
      const b = this.annoPts[this.annoPts.length - 1];
      if (this.annoMode === 'pen') {
        drawAnnoFreehand(out, this.imgW, this.imgH, this.annoPts,
          this.annoColor, this.annoWidth);
      } else if (this.annoMode === 'line' || this.annoMode === 'arrow') {
        drawAnnoLine(out, this.imgW, this.imgH,
          Math.round(a.x), Math.round(a.y), Math.round(b.x), Math.round(b.y),
          this.annoColor, this.annoWidth, this.annoMode === 'arrow');
      } else if (this.annoMode === 'rect') {
        drawAnnoRect(out, this.imgW, this.imgH,
          Math.round(a.x), Math.round(a.y), Math.round(b.x), Math.round(b.y),
          this.annoColor, this.annoWidth);
      } else if (this.annoMode === 'ellipse') {
        drawAnnoEllipse(out, this.imgW, this.imgH,
          Math.round(a.x), Math.round(a.y), Math.round(b.x), Math.round(b.y),
          this.annoColor, this.annoWidth);
      } else {
        this.annoPts = [];
        return;
      }
      await this.afterEdit(out, this.imgW, this.imgH);
    } catch (e) {
      promptAction.showToast({ message: '批注失败：' + JSON.stringify(e) });
    }
    this.annoPts = [];
    this.busy = false;
    this.refreshTick++;
    this.redrawLater();
  }

  /** 批注写字：隐藏 Canvas 渲染文字（系统字体，支持中文）后合成到页面 */
  private async placeAnnoText(ix: number, iy: number): Promise<void> {
    if (this.rgbaCache === null || !this.annoReady || this.annoText.length === 0) {
      return;
    }
    this.busy = true;
    try {
      await this.pushUndo();
      const fontSize = Math.max(18, Math.min(120, Math.round(this.imgH * 0.028)));
      const colors: string[] = ['#000000', '#D52D2D', '#2563EB', '#168A4F', '#F08A1E'];
      const ctx = this.annoCtx;
      ctx.clearRect(0, 0, 900, 300);
      ctx.font = fontSize + 'px sans-serif';
      ctx.fillStyle = colors[Math.max(0, Math.min(4, this.annoColor))];
      ctx.fillText(this.annoText, 10, fontSize + 12);
      const tw = Math.min(880, Math.ceil(ctx.measureText(this.annoText).width) + 20);
      const th = Math.min(300, Math.ceil(fontSize * 1.6) + 16);
      const data = ctx.getImageData(10, 0, tw, th);
      const src = data.data;
      const out = this.rgbaCache.slice();
      const ox = Math.max(0, Math.min(this.imgW - tw, Math.round(ix - tw / 2)));
      const oy = Math.max(0, Math.min(this.imgH - th, Math.round(iy - th / 2)));
      for (let y = 0; y < th; y++) {
        for (let x = 0; x < tw; x++) {
          const t = (y * tw + x) * 4;
          const alpha = src[t + 3] / 255.0;
          if (alpha <= 0) {
            continue;
          }
          const o = ((oy + y) * this.imgW + (ox + x)) * 4;
          for (let c = 0; c < 3; c++) {
            out[o + c] = Math.round(src[t + c] * alpha + out[o + c] * (1 - alpha));
          }
        }
      }
      await this.afterEdit(out, this.imgW, this.imgH);
      promptAction.showToast({ message: '已添加批注文字' });
    } catch (e) {
      promptAction.showToast({ message: '写字失败：' + JSON.stringify(e) });
    }
    this.busy = false;
    this.refreshTick++;
    this.redrawLater();
  }

  private async opUndo(): Promise<void> {
    const st = this.undoStacks.get(this.cur);
    const bytes = st === undefined ? undefined : st.pop();
    if (bytes === undefined) {
      return;
    }
    writeBytes(this.pageFiles[this.cur], bytes);
    await this.loadPage();
  }

  private opDelete(): void {
    if (this.pageFiles.length <= 1) {
      promptAction.showToast({ message: '至少保留一页' });
      return;
    }
    this.pageFiles.splice(this.cur, 1);
    if (this.cur >= this.pageFiles.length) {
      this.cur = this.pageFiles.length - 1;
    }
    this.loadPage();
  }

  private async opAddPage(): Promise<void> {
    const picker = new photoAccessHelper.PhotoViewPicker();
    const opts: photoAccessHelper.PhotoSelectOptions = {
      MIMEType: photoAccessHelper.PhotoViewMIMETypes.IMAGE_TYPE,
      maxSelectNumber: 20
    };
    const result = await picker.select(opts);
    if (result.photoUris.length === 0) {
      return;
    }
    this.busy = true;
    for (let i = 0; i < result.photoUris.length; i++) {
      const dest = this.tmpDir + '/scan_' + Date.now().toString() + '_' + i + '.jpg';
      try {
        await importUriToJpegFile(result.photoUris[i], dest);
        this.pageFiles.splice(this.cur + 1 + i, 0, dest);
      } catch (e) {
        console.error('加页导入失败: ' + JSON.stringify(e));
        promptAction.showToast({ message: '第 ' + (i + 1) + ' 张导入失败：' + JSON.stringify(e) });
      }
    }
    this.cur = this.cur + 1;
    this.busy = false;
    await this.loadPage();
  }

  /** 拍照加页 */
  private async opCameraAdd(): Promise<void> {
    try {
      const profile: cameraPicker.PickerProfile = {
        cameraPosition: camera.CameraPosition.CAMERA_POSITION_BACK
      };
      const res = await cameraPicker.pick(getContext(this),
        [cameraPicker.PickerMediaType.PHOTO], profile);
      if (res.resultCode !== 0 || res.resultUri.length === 0) {
        return;
      }
      const dest = this.tmpDir + '/scan_' + Date.now().toString() + '.jpg';
      await importUriToJpegFile(res.resultUri, dest);
      this.pageFiles.splice(this.cur + 1, 0, dest);
      this.cur = this.cur + 1;
      await this.loadPage();
    } catch (e) {
      console.error('拍照加页失败: ' + JSON.stringify(e));
      promptAction.showToast({ message: '拍照失败：' + JSON.stringify(e) });
    }
  }

  /** 本地 OCR：识别当前页文字，建议标题与分类 */
  private async opOcr(): Promise<void> {
    if (this.cur < 0 || this.cur >= this.pageFiles.length) {
      return;
    }
    this.busy = true;
    try {
      const text = await recognizeFile(this.pageFiles[this.cur]);
      if (text.trim().length === 0) {
        promptAction.showToast({ message: '未识别到文字' });
      } else {
        const trimmed = text.trim();
        if (this.ocrText.length === 0) {
          this.ocrText = trimmed;
        } else if (!this.ocrText.includes(trimmed)) {
          this.ocrText = this.ocrText + '\n' + trimmed;
        }
        if (this.title.length === 0 || this.title.startsWith('扫描_')) {
          this.title = suggestTitleFromOcr(text, this.title);
        }
        const cat = suggestCategory(text);
        if (cat !== '其他') {
          this.category = cat;
        }
        promptAction.showToast({ message: '识别：' + ocrSummary(text, 30) });
        this.refreshTick++;
      }
    } catch (e) {
      promptAction.showToast({ message: '识别失败' });
    }
    this.busy = false;
  }

  /** 手写签名入口：有待放置签名时取消，否则打开手写板 */
  private opSignature(): void {
    if (this.hasPendingSig) {
      this.pendingSig = null;
      this.hasPendingSig = false;
      promptAction.showToast({ message: '已取消签名' });
      return;
    }
    this.pendingSeal = null;
    this.hasPendingSeal = false;
    this.sigStrokes = [];
    this.showSigPad = true;
  }

  private clearSigPad(): void {
    this.sigStrokes = [];
    this.sigDrawing = false;
    this.sigCtx.clearRect(0, 0, this.sigPadW, this.sigPadH);
  }

  private drawSigLine(x0: number, y0: number, x1: number, y1: number): void {
    const ctx = this.sigCtx;
    ctx.strokeStyle = '#1F2937';
    ctx.lineWidth = 5;
    ctx.lineCap = 'round';
    ctx.lineJoin = 'round';
    ctx.beginPath();
    ctx.moveTo(x0, y0);
    ctx.lineTo(x1, y1);
    ctx.stroke();
  }

  private onSigTouch(e: TouchEvent): void {
    if (!this.sigReady || e.touches.length === 0) {
      return;
    }
    const t = e.touches[0];
    // 归一化统一除以手写板宽度，保持笔画纵横比例
    const nx = Math.max(0, Math.min(1, t.x / this.sigPadW));
    const ny = Math.max(0, Math.min(1, t.y / this.sigPadW));
    if (e.type === TouchType.Down) {
      const p: SigPoint = { x: nx, y: ny };
      this.sigStrokes.push([p]);
      this.sigDrawing = true;
      this.sigLastX = t.x;
      this.sigLastY = t.y;
    } else if (e.type === TouchType.Move && this.sigDrawing) {
      if (this.sigStrokes.length === 0) {
        return;
      }
      const p: SigPoint = { x: nx, y: ny };
      this.sigStrokes[this.sigStrokes.length - 1].push(p);
      this.drawSigLine(this.sigLastX, this.sigLastY, t.x, t.y);
      this.sigLastX = t.x;
      this.sigLastY = t.y;
    } else if (e.type === TouchType.Up || e.type === TouchType.Cancel) {
      this.sigDrawing = false;
    }
  }

  private confirmSig(): void {
    if (this.sigStrokes.length === 0) {
      promptAction.showToast({ message: '请先手写签名' });
      return;
    }
    const sig = rasterizeSignature(this.sigStrokes, 600, 0.0075);
    if (sig === null) {
      promptAction.showToast({ message: '签名内容为空' });
      return;
    }
    this.pendingSig = sig;
    this.hasPendingSig = true;
    this.showSigPad = false;
    promptAction.showToast({ message: '点击页面放置签名' });
  }

  /** 印章入口：相册选图 → 去白底 → 选择当前页/全部页 → 点击页面放置 */
  private async opSeal(): Promise<void> {
    if (this.hasPendingSeal) {
      this.pendingSeal = null;
      this.hasPendingSeal = false;
      promptAction.showToast({ message: '已取消印章' });
      return;
    }
    try {
      const p = new photoAccessHelper.PhotoViewPicker();
      const opts: photoAccessHelper.PhotoSelectOptions = {
        MIMEType: photoAccessHelper.PhotoViewMIMETypes.IMAGE_TYPE,
        maxSelectNumber: 1
      };
      const result = await p.select(opts);
      if (result.photoUris.length === 0) {
        return;
      }
      this.busy = true;
      const tmp = this.tmpDir + '/seal_' + Date.now().toString() + '.jpg';
      await importUriToJpegFile(result.photoUris[0], tmp);
      const pm = await loadPixelMap(tmp);
      const r = await pixelMapToRgba(pm);
      pm.release();
      const seal = prepareSeal(r.rgba, r.width, r.height);
      try {
        fs.unlinkSync(tmp);
      } catch (e) {
      }
      this.busy = false;
      this.refreshTick++;
      if (seal === null) {
        promptAction.showToast({ message: '未在图片中检测到印章内容' });
        return;
      }
      const pages = this.pageFiles.length;
      AlertDialog.show({
        title: '印章作用范围',
        message: '选择把印章盖在哪几页（每页同一位置）',
        primaryButton: {
          value: '仅当前页',
          action: () => {
            this.setPendingSeal(seal, false);
          }
        },
        secondaryButton: {
          value: '全部 ' + pages + ' 页',
          action: () => {
            this.setPendingSeal(seal, true);
          }
        }
      });
    } catch (e) {
      this.busy = false;
      this.refreshTick++;
      promptAction.showToast({ message: '加载印章图片失败' });
    }
  }

  private setPendingSeal(seal: SealImage, all: boolean): void {
    this.pendingSig = null;
    this.hasPendingSig = false;
    this.pendingSeal = seal;
    this.hasPendingSeal = true;
    this.sealAllPages = all;
    promptAction.showToast({ message: '点击页面放置印章' });
  }

  /** 点击预览区放置签名或印章 */
  /** 手势/点击坐标 → 页面像素坐标 */
  private imgPtFromEvent(e: GestureEvent): Pt {
    const lx = e.fingerList.length > 0 ? e.fingerList[0].localX : 0;
    const ly = e.fingerList.length > 0 ? e.fingerList[0].localY : 0;
    const dw = this.dispW();
    const dh = this.dispH();
    const left = (this.previewW - dw) / 2;
    const top = (this.previewH - dh) / 2;
    const x = Math.max(0, Math.min(this.imgW - 1, (lx - left) / this.dispScale()));
    const y = Math.max(0, Math.min(this.imgH - 1, (ly - top) / this.dispScale()));
    const p: Pt = { x: x, y: y };
    return p;
  }

  private onPreviewClick(x: number, y: number): void {
    // 批注写字：点选放置
    if (this.annoMode === 'text' && !this.busy && this.rgbaCache !== null &&
      !this.hasPendingSig && !this.hasPendingSeal) {
      const dw = this.dispW();
      const dh = this.dispH();
      const left = (this.previewW - dw) / 2;
      const top = (this.previewH - dh) / 2;
      const ix = Math.max(0, Math.min(this.imgW - 1, (x - left) / this.dispScale()));
      const iy = Math.max(0, Math.min(this.imgH - 1, (y - top) / this.dispScale()));
      this.placeAnnoText(ix, iy);
      return;
    }
    const seal = this.pendingSeal;
    const sig = this.pendingSig;
    if ((seal === null && sig === null) || this.busy || this.rgbaCache === null) {
      return;
    }
    const dw = this.dispW();
    const dh = this.dispH();
    const left = (this.previewW - dw) / 2;
    const top = (this.previewH - dh) / 2;
    const cx = Math.max(0, Math.min(1, (x - left) / dw));
    const cy = Math.max(0, Math.min(1, (y - top) / dh));
    if (seal !== null) {
      this.placeSeal(seal, cx, cy);
    } else if (sig !== null) {
      this.placeSignature(sig, cx, cy);
    }
  }

  private async placeSeal(seal: SealImage, cx: number, cy: number): Promise<void> {
    const baseRgba = this.rgbaCache;
    if (baseRgba === null) {
      return;
    }
    const all = this.sealAllPages;
    this.busy = true;
    try {
      if (all) {
        const total = this.pageFiles.length;
        for (let i = 0; i < total; i++) {
          this.pushUndoAt(i, this.pageFiles[i]);
          let rgba: Uint8Array;
          let w = 0;
          let h = 0;
          if (i === this.cur) {
            rgba = baseRgba;
            w = this.imgW;
            h = this.imgH;
          } else {
            const pm = await loadPixelMap(this.pageFiles[i]);
            const r = await pixelMapToRgba(pm);
            pm.release();
            rgba = r.rgba;
            w = r.width;
            h = r.height;
          }
          const out = compositeSeal(rgba, w, h, seal, cx, cy, 0.28);
          const outPm = await rgbaToPixelMap(out, w, h);
          await savePixelMapJpeg(outPm, this.pageFiles[i], 88);
          outPm.release();
        }
        this.pendingSeal = null;
        this.hasPendingSeal = false;
        promptAction.showToast({ message: '已为全部 ' + total + ' 页盖章' });
        this.busy = false;
        await this.loadPage();
        return;
      }
      await this.pushUndo();
      const out = compositeSeal(baseRgba, this.imgW, this.imgH,
        seal, cx, cy, 0.28);
      await this.afterEdit(out, this.imgW, this.imgH);
      this.pendingSeal = null;
      this.hasPendingSeal = false;
      promptAction.showToast({ message: '已添加印章' });
    } catch (e) {
      promptAction.showToast({ message: '盖章失败' });
    }
    this.busy = false;
    this.refreshTick++;
    this.redrawLater();
  }

  private async placeSignature(sig: SignatureImage, cx: number, cy: number): Promise<void> {
    if (this.rgbaCache === null) {
      return;
    }
    this.busy = true;
    try {
      await this.pushUndo();
      const out = compositeSignature(this.rgbaCache, this.imgW, this.imgH,
        sig, cx, cy, 0.34);
      await this.afterEdit(out, this.imgW, this.imgH);
      this.pendingSig = null;
      this.hasPendingSig = false;
      promptAction.showToast({ message: '已添加签名' });
    } catch (e) {
      promptAction.showToast({ message: '签名失败' });
    }
    this.busy = false;
    this.refreshTick++;
    this.redrawLater();
  }

  private opSwitchPage(i: number): void {
    if (i < 0 || i >= this.pageFiles.length || i === this.cur) {
      return;
    }
    this.cur = i;
    this.compareOn = false;
    this.filterName = '原图';
    this.shadowStrength = 0;
    if (this.comparePm !== null) {
      this.comparePm.release();
      this.comparePm = null;
    }
    this.loadPage();
  }

  private async opSave(): Promise<void> {
    this.busy = true;
    try {
      const iso = new Date().toISOString();
      store.saveDoc(this.title, this.category, iso, this.pageFiles, this.docId,
        this.ocrText);
      promptAction.showToast({ message: '已保存归档：' + this.title });
    } catch (e) {
      promptAction.showToast({ message: '保存失败' });
    }
    this.busy = false;
    this.refreshTick++;
  }

  private safeFileName(name: string): string {
    return name.replace(/[\\/:*?"<>|]/g, '_');
  }

  private async opExportPdf(): Promise<void> {
    this.busy = true;
    try {
      const pdf = new PdfBuilder();
      for (let i = 0; i < this.pageFiles.length; i++) {
        const jpeg = readBytes(this.pageFiles[i]);
        const src = image.createImageSource(this.pageFiles[i]);
        const info = await src.getImageInfo();
        src.release();
        pdf.addPage(jpeg, info.size.width, info.size.height);
      }
      const bytes = pdf.build();
      const ctx = getContext(this);
      const dir = ctx.filesDir + '/exports';
      if (!fs.accessSync(dir)) {
        fs.mkdirSync(dir, true);
      }
      const stamp = new Date().toISOString().replace(/[:T]/g, '-').substring(0, 19);
      const fileName = this.safeFileName(this.title) + '_' + stamp + '.pdf';
      const path = dir + '/' + fileName;
      writeBytes(path, bytes);
      // 让用户选择保存位置（文件管理/下载目录等）
      let saved = '';
      try {
        const docPicker = new picker.DocumentViewPicker(ctx);
        const opts: picker.DocumentSaveOptions = { newFileNames: [fileName] };
        const uris = await docPicker.save(opts);
        if (uris.length > 0) {
          const f = fs.openSync(uris[0],
            fs.OpenMode.READ_WRITE | fs.OpenMode.TRUNC);
          fs.writeSync(f.fd, bytes.buffer);
          fs.closeSync(f.fd);
          saved = uris[0];
        }
      } catch (e) {
        console.error('另存 PDF 失败: ' + JSON.stringify(e));
      }
      promptAction.showToast({ message: '已导出 PDF：' + (saved.length > 0 ? saved : path) });
    } catch (e) {
      promptAction.showToast({ message: '导出失败：' + JSON.stringify(e) });
    }
    this.busy = false;
    this.refreshTick++;
  }

  /** 导出每页为 JPEG 图片（另存到用户选择的位置，同时在沙箱保留副本） */
  private async opExportImages(): Promise<void> {
    this.busy = true;
    try {
      const ctx = getContext(this);
      const dir = ctx.filesDir + '/exports';
      if (!fs.accessSync(dir)) {
        fs.mkdirSync(dir, true);
      }
      const names: string[] = [];
      const base = this.safeFileName(this.title);
      for (let i = 0; i < this.pageFiles.length; i++) {
        const name = base + '_p' + (i + 1) + '.jpg';
        names.push(name);
        fs.copyFileSync(this.pageFiles[i], dir + '/' + name);
      }
      let saved = 0;
      try {
        const docPicker = new picker.DocumentViewPicker(ctx);
        const opts: picker.DocumentSaveOptions = { newFileNames: names };
        const uris = await docPicker.save(opts);
        const n = Math.min(uris.length, names.length);
        for (let i = 0; i < n; i++) {
          const bytes = readBytes(this.pageFiles[i]);
          const f = fs.openSync(uris[i],
            fs.OpenMode.READ_WRITE | fs.OpenMode.TRUNC);
          fs.writeSync(f.fd, bytes.buffer);
          fs.closeSync(f.fd);
          saved++;
        }
      } catch (e) {
        console.error('另存图片失败: ' + JSON.stringify(e));
      }
      promptAction.showToast({
        message: saved > 0 ? '已保存 ' + saved + ' 张图片' : '已导出图片到：' + dir
      });
    } catch (e) {
      promptAction.showToast({ message: '导出图片失败：' + JSON.stringify(e) });
    }
    this.busy = false;
    this.refreshTick++;
  }

  private askAnnoText(): void {
    this.annoTextInput = this.annoText;
    this.showTextDialog = true;
  }

  private editTitle(): void {
    AlertDialog.show({
      title: '修改标题',
      message: '当前标题：' + this.title,
      primaryButton: {
        value: '关闭', action: () => {
        }
      },
      secondaryButton: {
        value: '按标题建议分类', action: () => {
          this.category = suggestCategory(this.title);
          this.refreshTick++;
        }
      }
    });
  }

  private catOptions(): SelectOption[] {
    const arr: SelectOption[] = [];
    for (const c of ['其他', '合同', '发票', '证明', '证件']) {
      const o: SelectOption = { value: c };
      arr.push(o);
    }
    return arr;
  }

  private catIndex(): number {
    const cats: string[] = ['其他', '合同', '发票', '证明', '证件'];
    const i = cats.indexOf(this.category);
    return i >= 0 ? i : 0;
  }

  private redrawLater(): void {
    setTimeout(() => {
      if (this.canvasReady) {
        this.drawQuad();
      }
    }, 30);
  }

  private drawQuad(): void {
    const ctx = this.ctx;
    ctx.clearRect(0, 0, this.dispW(), this.dispH());
    if (!this.showCorners || this.corners.length !== 4) {
      return;
    }
    const w = this.dispW();
    const h = this.dispH();
    ctx.strokeStyle = '#FFB300';
    ctx.lineWidth = 2;
    ctx.beginPath();
    ctx.moveTo(this.corners[0].x * w, this.corners[0].y * h);
    for (let i = 1; i < 5; i++) {
      const c = this.corners[i % 4];
      ctx.lineTo(c.x * w, c.y * h);
    }
    ctx.stroke();
    for (let i = 0; i < 4; i++) {
      const c = this.corners[i];
      ctx.fillStyle = i === this.dragIndex ? '#FFB300' : '#FFFFFF';
      ctx.beginPath();
      ctx.arc(c.x * w, c.y * h, i === this.dragIndex ? 11 : 8, 0, Math.PI * 2);
      ctx.fill();
      ctx.stroke();
    }
  }

  private dispW(): number {
    return Math.max(1, Math.round(this.imgW * this.dispScale()));
  }

  private dispH(): number {
    return Math.max(1, Math.round(this.imgH * this.dispScale()));
  }

  private dispScale(): number {
    return Math.min(1, 360 / this.imgW, 560 / this.imgH);
  }

  @Builder
  toolBtn(label: string, action: () => void) {
    Button(label)
      .fontSize(13)
      .fontColor('#3A414B')
      .backgroundColor('#F2F4F7')
      .height(36)
      .padding({ left: 12, right: 12 })
      .onClick(() => {
        action();
      })
  }

  /** 竹子扫描滤镜 chip：选中黄底白字 */
  @Builder
  filterChip(name: string) {
    Text(name)
      .fontSize(13)
      .fontColor(this.filterName === name ? Color.White : '#3A414B')
      .fontWeight(this.filterName === name ? FontWeight.Medium : FontWeight.Normal)
      .padding({ left: 14, right: 14, top: 6, bottom: 6 })
      .borderRadius(16)
      .backgroundColor(this.filterName === name ? MAIN_YELLOW : '#F2F4F7')
      .onClick(() => {
        this.opFilter(name);
      })
  }

  /** 去阴影 chip：关/轻/中/强 */
  @Builder
  shadowChip(strength: number, label: string) {
    Text(label)
      .fontSize(13)
      .fontColor(this.shadowStrength === strength ? Color.White : '#3A414B')
      .padding({ left: 12, right: 12, top: 6, bottom: 6 })
      .borderRadius(16)
      .backgroundColor(this.shadowStrength === strength ? TEXT_MAIN : '#F2F4F7')
      .onClick(() => {
        this.opShadow(strength);
      })
  }

  /** 批注模式 chip */
  @Builder
  annoChip(mode: string, label: string) {
    Text(label)
      .fontSize(13)
      .fontColor(this.annoMode === mode ? Color.White : '#3A414B')
      .fontWeight(this.annoMode === mode ? FontWeight.Medium : FontWeight.Normal)
      .padding({ left: 12, right: 12, top: 6, bottom: 6 })
      .borderRadius(16)
      .backgroundColor(this.annoMode === mode ? MAIN_YELLOW : '#F2F4F7')
      .onClick(() => {
        this.annoPts = [];
        if (mode === 'text') {
          this.askAnnoText();
        } else {
          this.annoMode = mode;
        }
        this.refreshTick++;
      })
  }

  build() {
    Stack() {
      Column() {
        // 顶栏
        Row() {
          Column() {
            Text(this.title)
              .fontSize(16)
              .fontWeight(FontWeight.Bold)
              .fontColor(TEXT_MAIN)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
            Text('第 ' + (this.cur + 1) + '/' + this.pageFiles.length + ' 页 · ' +
              this.imgW + '×' + this.imgH)
              .fontSize(10)
              .fontColor(TEXT_SUB)
          }
          .alignItems(HorizontalAlign.Start)
          .layoutWeight(1)
          .onClick(() => {
            this.editTitle();
          })

          Select(this.catOptions())
            .selected(this.catIndex())
            .value(this.category)
            .fontColor(TEXT_MAIN)
            .font({ size: 13 })
            .height(34)
            .margin({ left: 8 })
            .onSelect((index: number, text: string) => {
              this.category = text;
              this.refreshTick++;
            })
          Button('保存归档')
            .fontSize(13)
            .fontColor(Color.White)
            .backgroundColor(MAIN_YELLOW)
            .height(34)
            .margin({ left: 8 })
            .onClick(() => {
              this.opSave();
            })
          Button('PDF')
            .fontSize(13)
            .fontColor('#E5484D')
            .backgroundColor('#FDECEC')
            .height(34)
            .margin({ left: 6 })
            .onClick(() => {
              this.opExportPdf();
            })
        }
        .width('100%')
        .height(56)
        .padding({ left: 12, right: 12 })
        .backgroundColor(Color.White)
        .alignItems(VerticalAlign.Center)

        // 页面缩略图条
        Scroll() {
          Row({ space: 8 }) {
            ForEach(this.pageFiles, (f: string, i: number) => {
              Image('file://' + f)
                .height(56)
                .width(44)
                .objectFit(ImageFit.Cover)
                .borderRadius(6)
                .border({ width: i === this.cur ? 2 : 1,
                  color: i === this.cur ? '#FFB300' : '#5A6B80' })
                .onClick(() => {
                  this.opSwitchPage(i);
                })
            }, (f: string, i: number) => f + '_' + i + '_' + this.refreshTick)
          }
        }
        .scrollable(ScrollDirection.Horizontal)
        .width('100%')
        .padding({ left: 12, right: 12, top: 8, bottom: 8 })
        .backgroundColor('#14171C')

        // 主预览区
        Stack() {
          if (this.pm !== null) {
            Column() {
              Image(this.compareOn && this.comparePm !== null ? this.comparePm : this.pm)
                .width(this.dispW())
                .height(this.dispH())
            }
            .width('100%')
            .justifyContent(FlexAlign.Center)

            if (this.showCorners) {
              Canvas(this.ctx)
                .width(this.dispW())
                .height(this.dispH())
                .onReady(() => {
                  this.canvasReady = true;
                  this.drawQuad();
                })

              ForEach(this.corners, (c: Pt, i: number) => {
                Column()
                  .width(28)
                  .height(28)
                  .borderRadius(14)
                  .backgroundColor(i === this.dragIndex ? '#FFB300' : '#FFFFFF')
                  .border({ width: 2, color: '#E09E00' })
                  .position({
                    x: (this.previewW - this.dispW()) / 2 + c.x * this.dispW() - 14,
                    y: (this.previewH - this.dispH()) / 2 + c.y * this.dispH() - 14
                  })
                  .gesture(PanGesture()
                    .onActionStart(() => {
                      this.dragIndex = i;
                      this.dragStart = { x: c.x, y: c.y };
                      this.refreshTick++;
                    })
                    .onActionUpdate((e: GestureEvent) => {
                      if (this.dragIndex !== i) {
                        return;
                      }
                      const nx = Math.max(0, Math.min(1,
                        this.dragStart.x + e.offsetX / this.dispW()));
                      const ny = Math.max(0, Math.min(1,
                        this.dragStart.y + e.offsetY / this.dispH()));
                      const nc: Pt = { x: nx, y: ny };
                      this.corners[i] = nc;
                      this.refreshTick++;
                      this.redrawLater();
                    })
                    .onActionEnd(() => {
                      this.dragIndex = -1;
                      this.refreshTick++;
                      this.redrawLater();
                    }))
              }, (c: Pt, i: number) => 'corner' + i + '_' + this.refreshTick)
            }
          }
          if (this.busy) {
            Column() {
              LoadingProgress()
                .width(48)
                .height(48)
                .color('#FFB300')
            }
            .width('100%')
            .height('100%')
            .justifyContent(FlexAlign.Center)
          }
          if (this.hasPendingSig || this.hasPendingSeal) {
            Row() {
              Text(this.hasPendingSeal
                ? (this.sealAllPages
                    ? '点击页面放置印章到全部 ' + this.pageFiles.length + ' 页（再点「印章」取消）'
                    : '点击页面放置印章（再点「印章」取消）')
                : '点击页面放置签名（再点「签名」取消）')
                .fontSize(12)
                .fontColor(Color.White)
                .padding({ left: 12, right: 12, top: 6, bottom: 6 })
                .borderRadius(16)
                .backgroundColor('#CCFFB300')
            }
            .width('100%')
            .justifyContent(FlexAlign.Center)
            .position({ x: 0, y: 10 })
          }
          if (this.annoMode !== '' && !this.hasPendingSig && !this.hasPendingSeal) {
            Row() {
              Text(this.annoMode === 'text'
                ? '点击页面放置批注文字'
                : '在页面拖动绘制批注（再点「批注」退出）')
                .fontSize(12)
                .fontColor(Color.White)
                .padding({ left: 12, right: 12, top: 6, bottom: 6 })
                .borderRadius(16)
                .backgroundColor('#CCFFB300')
            }
            .width('100%')
            .justifyContent(FlexAlign.Center)
            .position({ x: 0, y: 44 })
          }
        }
        .layoutWeight(1)
        .backgroundColor('#14171C')
        .onAreaChange((_old: Area, now: Area) => {
          const w = now.width as number;
          const h = now.height as number;
          this.previewW = w;
          this.previewH = h;
        })
        .onClick((e: ClickEvent) => {
          this.onPreviewClick(e.x, e.y);
        })
        .gesture(PanGesture()
          .onActionStart((e: GestureEvent) => {
            if (this.annoMode === '' || this.annoMode === 'text' ||
              this.hasPendingSig || this.hasPendingSeal) {
              return;
            }
            const p = this.imgPtFromEvent(e);
            if (this.annoMode === 'pen') {
              this.annoPts = [p];
            } else {
              this.annoPts = [p, p];
            }
          })
          .onActionUpdate((e: GestureEvent) => {
            if (this.annoMode === '' || this.annoMode === 'text' ||
              this.annoPts.length === 0) {
              return;
            }
            if (this.annoMode === 'pen') {
              this.annoPts.push(this.imgPtFromEvent(e));
            } else {
              this.annoPts[1] = this.imgPtFromEvent(e);
            }
          })
          .onActionEnd(() => {
            if (this.annoMode !== '' && this.annoMode !== 'text' &&
              this.annoPts.length >= 2) {
              this.commitAnnoShape();
            }
          }))
      }
      .width('100%')
      .height('100%')

      // 底部工具区（白色圆角）：滤镜+去阴影行 / 批注条 / 矫正行 / 编辑保存行（桌面工作台同款）
      Column() {
        // 第一行：图像滤镜 + 去阴影
        Scroll() {
          Row({ space: 6 }) {
            this.filterChip('原图')
            this.filterChip('增强')
            this.filterChip('柔和')
            this.filterChip('增亮')
            this.filterChip('灰度')
            this.filterChip('黑白')
            Divider().vertical(true).height(20).color('#E2E6EC').margin({ left: 2, right: 2 })
            Text('去阴影')
              .fontSize(12)
              .fontColor(TEXT_SUB)
              .fontWeight(FontWeight.Medium)
            this.shadowChip(0, '关')
            this.shadowChip(15, '轻')
            this.shadowChip(30, '中')
            this.shadowChip(55, '强')
          }
        }
        .scrollable(ScrollDirection.Horizontal)
        .width('100%')
        .padding({ left: 12, right: 12, top: 8 })

        // 批注条（点「批注」后显示）
        if (this.showAnnoBar) {
          Scroll() {
            Row({ space: 6 }) {
              this.annoChip('text', '写字')
              this.annoChip('pen', '画笔')
              this.annoChip('line', '直线')
              this.annoChip('arrow', '箭头')
              this.annoChip('rect', '矩形')
              this.annoChip('ellipse', '椭圆')
              Divider().vertical(true).height(20).color('#E2E6EC').margin({ left: 2, right: 2 })
              ForEach(['#000000', '#D52D2D', '#2563EB', '#168A4F', '#F08A1E'],
                (c: string, ci: number) => {
                  Column()
                    .width(24)
                    .height(24)
                    .borderRadius(12)
                    .backgroundColor(c)
                    .border({ width: this.annoColor === ci ? 3 : 1,
                      color: this.annoColor === ci ? TEXT_MAIN : Color.White })
                    .onClick(() => {
                      this.annoColor = ci;
                      this.annoTick++;
                    })
                }, (c: string, ci: number) => c + '_' + this.annoTick)
              Text('线宽 ' + this.annoWidth)
                .fontSize(11)
                .fontColor(TEXT_SUB)
                .width(64)
              Slider({ value: this.annoWidth, min: 2, max: 16, step: 1 })
                .width(110)
                .trackColor('#E2E6EC')
                .selectedColor(MAIN_YELLOW)
                .onChange((v: number) => {
                  this.annoWidth = Math.round(v);
                  this.annoTick++;
                })
            }
          }
          .scrollable(ScrollDirection.Horizontal)
          .width('100%')
          .padding({ left: 12, right: 12, top: 6 })
        }

        // 第二行：校直/矫正 + 对比 + 重置 + 页管理
        Scroll() {
          Row({ space: 8 }) {
            this.toolBtn('自动检测', () => {
              this.opDetect();
            })
            this.toolBtn('校直', () => {
              this.opDeskew();
            })
            this.toolBtn('展平', () => {
              this.opDewarp();
            })
            this.toolBtn('拉正', () => {
              this.opWarp();
            })
            this.toolBtn('90°', () => {
              this.opRotate(3);
            })
            this.toolBtn('180°', () => {
              this.opRotate(2);
            })
            this.toolBtn('去背景', () => {
              this.opRemoveBg();
            })
            this.toolBtn('一键处理', () => {
              this.opAutoFix();
            })
            this.toolBtn(this.compareOn ? '退出对比' : '前后对比', () => {
              this.opCompare();
            })
            this.toolBtn('重置本页', () => {
              this.opReset();
            })
            this.toolBtn('撤销', () => {
              this.opUndo();
            })
            this.toolBtn('删页', () => {
              this.opDelete();
            })
          }
        }
        .scrollable(ScrollDirection.Horizontal)
        .width('100%')
        .padding({ left: 12, right: 12, top: 6 })

        // 第三行：编辑/盖章 + 保存
        Scroll() {
          Row({ space: 8 }) {
            this.toolBtn('识别文字', () => {
              this.opOcr();
            })
            this.toolBtn(this.showAnnoBar ? '退出批注' : '批注', () => {
              this.showAnnoBar = !this.showAnnoBar;
              if (!this.showAnnoBar) {
                this.annoMode = '';
              }
              this.refreshTick++;
            })
            this.toolBtn(this.hasPendingSig ? '取消签名' : '签字', () => {
              this.opSignature();
            })
            this.toolBtn(this.hasPendingSeal ? '取消印章' : '盖章', () => {
              this.opSeal();
            })
            this.toolBtn('拍照加页', () => {
              this.opCameraAdd();
            })
            this.toolBtn('相册加页', () => {
              this.opAddPage();
            })
            this.toolBtn('保存PDF', () => {
              this.opExportPdf();
            })
            this.toolBtn('保存当前页', () => {
              this.opExportCurrentPage();
            })
            this.toolBtn('导出图片', () => {
              this.opExportImages();
            })
          }
        }
        .scrollable(ScrollDirection.Horizontal)
        .padding({ left: 12, right: 12, top: 6, bottom: 8 })
      }
      .width('100%')
      .backgroundColor(Color.White)
      .borderRadius({ topLeft: 16, topRight: 16 })
      .alignItems(HorizontalAlign.Start)

      // 批注文字渲染用隐藏画布（系统字体，支持中文）
      Canvas(this.annoCtx)
        .width(900)
        .height(300)
        .onReady(() => {
          this.annoReady = true;
        })
        .position({ x: -1000, y: -400 })

      // 批注文字输入浮层
      if (this.showTextDialog) {
        Column() {
          Column() {
            Text('批注文字')
              .fontSize(16)
              .fontWeight(FontWeight.Bold)
              .fontColor(TEXT_MAIN)
            TextInput({ placeholder: '输入要写到页面上的文字', text: this.annoTextInput })
              .height(44)
              .fontSize(15)
              .margin({ top: 12 })
              .onChange((v: string) => {
                this.annoTextInput = v;
              })
            Row({ space: 12 }) {
              Button('取消')
                .fontColor(TEXT_MAIN)
                .backgroundColor('#F2F4F7')
                .layoutWeight(1)
                .height(42)
                .onClick(() => {
                  this.showTextDialog = false;
                })
              Button('确定')
                .fontColor(Color.White)
                .backgroundColor(MAIN_YELLOW)
                .layoutWeight(1)
                .height(42)
                .onClick(() => {
                  this.annoText = this.annoTextInput.trim();
                  this.showTextDialog = false;
                  if (this.annoText.length > 0) {
                    this.annoMode = 'text';
                  }
                  this.refreshTick++;
                })
            }
            .width('100%')
            .margin({ top: 14 })
          }
          .padding(20)
          .borderRadius(16)
          .backgroundColor(Color.White)
          .width('84%')
        }
        .width('100%')
        .height('100%')
        .backgroundColor('#80000000')
        .justifyContent(FlexAlign.Center)
        .alignItems(HorizontalAlign.Center)
      }

      // 手写签名板浮层
      if (this.showSigPad) {
        Column() {
          Text('手写签名')
            .fontSize(16)
            .fontWeight(FontWeight.Bold)
            .fontColor(Color.White)
            .margin({ top: 24, bottom: 4 })
          Text('在白色区域用手指书写')
            .fontSize(12)
            .fontColor('#C9D4E5')
            .margin({ bottom: 12 })
          Canvas(this.sigCtx)
            .width('92%')
            .height(320)
            .backgroundColor(Color.White)
            .borderRadius(12)
            .onReady(() => {
              this.sigReady = true;
              this.clearSigPad();
            })
            .onAreaChange((_o: Area, n: Area) => {
              this.sigPadW = Math.max(1, n.width as number);
              this.sigPadH = Math.max(1, n.height as number);
            })
            .onTouch((e: TouchEvent) => {
              this.onSigTouch(e);
            })
          Row({ space: 12 }) {
            Button('清除')
              .fontColor(Color.White)
              .backgroundColor('#334257')
              .layoutWeight(1)
              .height(44)
              .onClick(() => {
                this.clearSigPad();
              })
            Button('取消')
              .fontColor(Color.White)
              .backgroundColor('#5A6B80')
              .layoutWeight(1)
              .height(44)
              .onClick(() => {
                this.showSigPad = false;
              })
            Button('确定')
              .fontColor(Color.White)
              .backgroundColor(MAIN_YELLOW)
              .layoutWeight(1)
              .height(44)
              .onClick(() => {
                this.confirmSig();
              })
          }
          .width('92%')
          .margin({ top: 12, bottom: 24 })
        }
        .width('100%')
        .height('100%')
        .backgroundColor('#F0000000')
        .justifyContent(FlexAlign.Center)
        .alignItems(HorizontalAlign.Center)
      }
    }
    .width('100%')
    .height('100%')
    .backgroundColor('#14171C')
    .alignContent(Alignment.Bottom)
  }
}
