/**
 * 极简多页 PDF 生成器：直接拼装 PDF 对象结构，
 * 页面图像以 JPEG（DCTDecode）嵌入，DeviceRGB，无需第三方库。
 */

interface PdfPage {
  jpeg: Uint8Array;
  width: number;
  height: number;
}

function asciiBytes(s: string): Uint8Array {
  const out = new Uint8Array(s.length);
  for (let i = 0; i < s.length; i++) {
    out[i] = s.charCodeAt(i) & 0xFF;
  }
  return out;
}

function concatBytes(parts: Uint8Array[], total: number): Uint8Array {
  const out = new Uint8Array(total);
  let pos = 0;
  for (let i = 0; i < parts.length; i++) {
    out.set(parts[i], pos);
    pos += parts[i].length;
  }
  return out;
}

export class PdfBuilder {
  private pages: PdfPage[] = [];

  addPage(jpeg: Uint8Array, width: number, height: number): void {
    const p: PdfPage = { jpeg: jpeg, width: width, height: height };
    this.pages.push(p);
  }

  /** 页面像素按 72/96 DPI 换算为 PDF 点 */
  build(): Uint8Array {
    const parts: Uint8Array[] = [];
    let total = 0;
    let offset = 0;
    const offsets: number[] = [];
    const push = (b: Uint8Array): void => {
      parts.push(b);
      total += b.length;
      offset += b.length;
    };
    const pushStr = (s: string): void => {
      push(asciiBytes(s));
    };

    const dpi = 72.0 / 96.0;
    const n = this.pages.length;
    // 对象编号：1=Catalog 2=Pages；每页 3 个对象：Page / Image / Contents
    const objNum = (i: number, kind: number): number => {
      return 3 + i * 3 + kind;
    };

    pushStr('%PDF-1.5\n%\xE2\xE3\xCF\xD3\n');

    offsets[1] = offset;
    pushStr('1 0 obj\n<< /Type /Catalog /Pages 2 0 R >>\nendobj\n');

    offsets[2] = offset;
    let kids = '';
    for (let i = 0; i < n; i++) {
      kids += objNum(i, 0) + ' 0 R' + (i < n - 1 ? ' ' : '');
    }
    pushStr('2 0 obj\n<< /Type /Pages /Kids [' + kids + '] /Count ' + n + ' >>\nendobj\n');

    for (let i = 0; i < n; i++) {
      const pg = this.pages[i];
      const w = (pg.width * dpi).toFixed(2);
      const h = (pg.height * dpi).toFixed(2);
      const pageNum = objNum(i, 0);
      const imgNum = objNum(i, 1);
      const ctnNum = objNum(i, 2);

      offsets[pageNum] = offset;
      pushStr(pageNum + ' 0 obj\n<< /Type /Page /Parent 2 0 R /MediaBox [0 0 ' + w + ' ' + h +
        '] /Resources << /XObject << /Im' + i + ' ' + imgNum + ' 0 R >> >> /Contents ' +
        ctnNum + ' 0 R >>\nendobj\n');

      offsets[imgNum] = offset;
      pushStr(imgNum + ' 0 obj\n<< /Type /XObject /Subtype /Image /Width ' + pg.width +
        ' /Height ' + pg.height + ' /ColorSpace /DeviceRGB /BitsPerComponent 8 ' +
        '/Filter /DCTDecode /Length ' + pg.jpeg.length + ' >>\nstream\n');
      push(pg.jpeg);
      pushStr('\nendstream\nendobj\n');

      const content = 'q\n' + w + ' 0 0 ' + h + ' 0 0 cm\n/Im' + i + ' Do\nQ\n';
      offsets[ctnNum] = offset;
      pushStr(ctnNum + ' 0 obj\n<< /Length ' + content.length + ' >>\nstream\n' +
        content + 'endstream\nendobj\n');
    }

    const xrefPos = offset;
    const count = 3 + n * 3;
    pushStr('xref\n0 ' + count + '\n0000000000 65535 f \n');
    for (let i = 1; i < count; i++) {
      pushStr(offsets[i].toString().padStart(10, '0') + ' 00000 n \n');
    }
    pushStr('trailer\n<< /Size ' + count + ' /Root 1 0 R >>\nstartxref\n' + xrefPos +
      '\n%%EOF\n');

    return concatBytes(parts, total);
  }
}
