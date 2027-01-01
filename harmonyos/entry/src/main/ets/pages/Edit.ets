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
import { Pt, detectCorners, warpPerspective, rotate90, enhance, binarize } from '../core/imageproc';
import {
  loadPixelMap, pixelMapToRgba, rgbaToPixelMap, savePixelMapJpeg,
  writeBytes, readBytes, importUriToJpegFile
} from '../core/imageio';
import { recognizeFile, ocrSummary } from '../core/ocr';
import { SigPoint, SignatureImage, rasterizeSignature, compositeSignature } from '../core/signature';
import { SealImage, prepareSeal, compositeSeal } from '../core/seal';
import { PdfBuilder } from '../core/pdfwriter';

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

  private async opEnhance(): Promise<void> {
    if (this.rgbaCache === null) {
      return;
    }
    this.busy = true;
    try {
      await this.pushUndo();
      const e = enhance(this.rgbaCache, this.imgW, this.imgH);
      await this.afterEdit(e, this.imgW, this.imgH);
      promptAction.showToast({ message: '增强完成' });
    } catch (e) {
    }
    this.busy = false;
    this.refreshTick++;
    this.redrawLater();
  }

  private async opBinarize(): Promise<void> {
    if (this.rgbaCache === null) {
      return;
    }
    this.busy = true;
    try {
      await this.pushUndo();
      const b = binarize(this.rgbaCache, this.imgW, this.imgH);
      await this.afterEdit(b, this.imgW, this.imgH);
      promptAction.showToast({ message: '已转为黑白' });
    } catch (e) {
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
      promptAction.showToast({ message: '拍照失败' });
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
  private onPreviewClick(x: number, y: number): void {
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
    ctx.strokeStyle = '#4C9EFF';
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
      ctx.fillStyle = i === this.dragIndex ? '#4C9EFF' : '#FFFFFF';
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
      .fontColor(Color.White)
      .backgroundColor('#334257')
      .height(36)
      .padding({ left: 12, right: 12 })
      .onClick(() => {
        action();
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
              .fontColor(Color.White)
              .maxLines(1)
              .textOverflow({ overflow: TextOverflow.Ellipsis })
            Text('第 ' + (this.cur + 1) + '/' + this.pageFiles.length + ' 页 · ' +
              this.imgW + '×' + this.imgH)
              .fontSize(10)
              .fontColor('#D8E4F8')
          }
          .alignItems(HorizontalAlign.Start)
          .layoutWeight(1)
          .onClick(() => {
            this.editTitle();
          })

          Select(this.catOptions())
            .selected(this.catIndex())
            .value(this.category)
            .fontColor(Color.White)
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
            .backgroundColor('#1E62D8')
            .height(34)
            .margin({ left: 8 })
            .onClick(() => {
              this.opSave();
            })
          Button('PDF')
            .fontSize(13)
            .fontColor(Color.White)
            .backgroundColor('#E5484D')
            .height(34)
            .margin({ left: 6 })
            .onClick(() => {
              this.opExportPdf();
            })
        }
        .width('100%')
        .height(56)
        .padding({ left: 12, right: 12 })
        .backgroundColor('#2F7CF6')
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
                  color: i === this.cur ? '#4C9EFF' : '#5A6B80' })
                .onClick(() => {
                  this.opSwitchPage(i);
                })
            }, (f: string, i: number) => f + '_' + i + '_' + this.refreshTick)
          }
        }
        .scrollable(ScrollDirection.Horizontal)
        .width('100%')
        .padding({ left: 12, right: 12, top: 8, bottom: 8 })
        .backgroundColor('#222A38')

        // 主预览区
        Stack() {
          if (this.pm !== null) {
            Column() {
              Image(this.pm)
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
                  .backgroundColor(i === this.dragIndex ? '#4C9EFF' : '#FFFFFF')
                  .border({ width: 2, color: '#2F7CF6' })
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
                .color('#4C9EFF')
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
                .backgroundColor('#CC2F7CF6')
            }
            .width('100%')
            .justifyContent(FlexAlign.Center)
            .position({ x: 0, y: 10 })
          }
        }
        .layoutWeight(1)
        .backgroundColor('#1C2230')
        .onAreaChange((_old: Area, now: Area) => {
          const w = now.width as number;
          const h = now.height as number;
          this.previewW = w;
          this.previewH = h;
        })
        .onClick((e: ClickEvent) => {
          this.onPreviewClick(e.x, e.y);
        })
      }
      .width('100%')
      .height('100%')

      // 底部工具条
      Column() {
        Scroll() {
          Row({ space: 8 }) {
            this.toolBtn('自动四角', () => {
              this.opDetect();
            })
            this.toolBtn('拉正', () => {
              this.opWarp();
            })
            this.toolBtn('左转', () => {
              this.opRotate(3);
            })
            this.toolBtn('右转', () => {
              this.opRotate(1);
            })
            this.toolBtn('增强', () => {
              this.opEnhance();
            })
            this.toolBtn('黑白', () => {
              this.opBinarize();
            })
            this.toolBtn('撤销', () => {
              this.opUndo();
            })
            this.toolBtn('删页', () => {
              this.opDelete();
            })
            this.toolBtn('拍照加页', () => {
              this.opCameraAdd();
            })
            this.toolBtn('相册加页', () => {
              this.opAddPage();
            })
            this.toolBtn('识别文字', () => {
              this.opOcr();
            })
            this.toolBtn(this.hasPendingSig ? '取消签名' : '签名', () => {
              this.opSignature();
            })
            this.toolBtn(this.hasPendingSeal ? '取消印章' : '印章', () => {
              this.opSeal();
            })
            this.toolBtn('存图片', () => {
              this.opExportImages();
            })
          }
        }
        .scrollable(ScrollDirection.Horizontal)
        .padding({ left: 12, right: 12, top: 8, bottom: 8 })
      }
      .width('100%')
      .backgroundColor('#222A38')
      .alignItems(HorizontalAlign.Start)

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
              .backgroundColor('#2F7CF6')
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
    .backgroundColor('#1C2230')
    .alignContent(Alignment.Bottom)
  }
}
