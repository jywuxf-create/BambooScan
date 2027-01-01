/**
 * 归档库数据层（对应桌面版 uArchive）：图片存文件、元数据存 library.json。
 */
import { fileIo as fs } from '@kit.CoreFileKit';

export interface PageMeta {
  file: string;
}

export interface DocMeta {
  id: string;
  title: string;
  category: string;
  createdAt: string;
  pages: PageMeta[];
  text: string;
}

export const CATEGORIES: string[] = ['其他', '合同', '发票', '证明', '证件'];

/** 按标题/文件名关键词建议分类（与桌面版一致） */
export function suggestCategory(name: string): string {
  const n = name.toLowerCase();
  const any = (keys: string[]): boolean => {
    for (const k of keys) {
      if (n.includes(k)) {
        return true;
      }
    }
    return false;
  };
  if (any(['发票', '增值税', '收据', '票据', 'invoice', 'fapiao'])) {
    return '发票';
  }
  if (any(['身份证', '证件', '执照', '护照', '户口', '许可证', '资格证', '证书', 'idcard'])) {
    return '证件';
  }
  if (any(['合同', '协议', '订单', '订货', '采购', 'contract'])) {
    return '合同';
  }
  if (any(['证明', '在职', '收入', '户籍', '居住', '结婚', '出生', 'certificate', 'cert'])) {
    return '证明';
  }
  return '其他';
}

/** 从 OCR 文本里挑一个像标题的短行；没有合适行则返回 fallback */
export function suggestTitleFromOcr(text: string, fallback: string): string {
  const lines = text.split('\n');
  const keys: string[] = ['发票', '合同', '协议', '证明', '证书', '身份证', '营业执照',
    '收据', '订单', '通行证', '许可证', '驾驶证', '行驶证'];
  for (const raw of lines) {
    const line = raw.replace(/\s+/g, ' ').trim();
    if (line.length < 4 || line.length > 24) {
      continue;
    }
    for (const k of keys) {
      if (line.includes(k)) {
        return line;
      }
    }
  }
  for (const raw of lines) {
    const line = raw.trim();
    if (line.length >= 4 && line.length <= 14) {
      let cjk = 0;
      for (let i = 0; i < line.length; i++) {
        if (line.charCodeAt(i) >= 0x4E00) {
          cjk++;
        }
      }
      if (cjk >= 2) {
        return line;
      }
    }
  }
  return fallback;
}

interface DocMetaStored {
  id: string;
  title: string;
  category: string;
  createdAt: string;
  pages: PageMeta[];
  text?: string;
}

interface LibraryFile {
  docs: DocMetaStored[];
}

export class ArchiveStore {
  docs: DocMeta[] = [];
  private rootDir: string = '';

  init(filesDir: string): void {
    this.rootDir = filesDir + '/archive';
    if (!fs.accessSync(this.rootDir)) {
      fs.mkdirSync(this.rootDir, true);
    }
    this.load();
  }

  get root(): string {
    return this.rootDir;
  }

  private metaPath(): string {
    return this.rootDir + '/library.json';
  }

  private load(): void {
    this.docs = [];
    if (!fs.accessSync(this.metaPath())) {
      return;
    }
    try {
      const text = fs.readTextSync(this.metaPath(), { encoding: 'utf-8' });
      const data = JSON.parse(text) as LibraryFile;
      const kept: DocMeta[] = [];
      for (const m of data.docs) {
        const pages: PageMeta[] = [];
        for (const p of m.pages) {
          const f = this.rootDir + '/' + m.id + '/' + p.file;
          if (fs.accessSync(f)) {
            const pm: PageMeta = { file: f };
            pages.push(pm);
          }
        }
        if (pages.length > 0) {
          const doc: DocMeta = {
            id: m.id, title: m.title, category: m.category,
            createdAt: m.createdAt, pages: pages,
            text: m.text !== undefined ? m.text : ''
          };
          kept.push(doc);
        }
      }
      kept.sort((a, b) => b.createdAt.localeCompare(a.createdAt));
      this.docs = kept;
    } catch (e) {
      console.error('library.json 读取失败: ' + JSON.stringify(e));
    }
  }

  private save(): void {
    const lib: LibraryFile = { docs: [] };
    for (const d of this.docs) {
      const pages: PageMeta[] = [];
      for (let i = 0; i < d.pages.length; i++) {
        const pm: PageMeta = { file: 'page_' + i + '.jpg' };
        pages.push(pm);
      }
      const m: DocMetaStored = {
        id: d.id, title: d.title, category: d.category,
        createdAt: d.createdAt, pages: pages, text: d.text
      };
      lib.docs.push(m);
    }
    const f = fs.openSync(this.metaPath(),
      fs.OpenMode.READ_WRITE | fs.OpenMode.CREATE | fs.OpenMode.TRUNC);
    fs.writeSync(f.fd, JSON.stringify(lib));
    fs.closeSync(f.fd);
  }

  private newId(): string {
    return 'doc_' + Date.now().toString();
  }

  /** 保存（新建或更新）：把页面文件写入 <id>/page_i.jpg，text 为 OCR 文本 */
  saveDoc(title: string, category: string, createdAt: string,
    pageFiles: string[], existingId: string | null, text: string): DocMeta {
    const id = existingId !== null ? existingId : this.newId();
    const docDir = this.rootDir + '/' + id;
    // 先把页面文件暂存（编辑已归档文档时，源文件就在 docDir 里，rmdir 前必须移出）
    const staging = this.rootDir + '/.staging_' + Date.now().toString();
    if (!fs.accessSync(staging)) {
      fs.mkdirSync(staging, true);
    }
    for (let i = 0; i < pageFiles.length; i++) {
      fs.copyFileSync(pageFiles[i], staging + '/p_' + i + '.jpg');
    }
    if (fs.accessSync(docDir)) {
      fs.rmdirSync(docDir);
    }
    fs.mkdirSync(docDir, true);
    for (let i = 0; i < pageFiles.length; i++) {
      const target = docDir + '/page_' + i + '.jpg';
      fs.copyFileSync(staging + '/p_' + i + '.jpg', target);
      if (existingId === null) {
        // 新建文档：清理 tmp 里的源文件
        try {
          fs.unlinkSync(pageFiles[i]);
        } catch (e) {
        }
      }
    }
    fs.rmdirSync(staging);
    let doc: DocMeta | null = null;
    for (const d of this.docs) {
      if (d.id === id) {
        doc = d;
      }
    }
    if (doc === null) {
      const m: DocMeta = {
        id: id, title: title, category: category,
        createdAt: createdAt, pages: [], text: text
      };
      doc = m;
      this.docs.unshift(doc);
    }
    doc.title = title;
    doc.category = category;
    doc.text = text;
    const pages: PageMeta[] = [];
    for (let i = 0; i < pageFiles.length; i++) {
      const pm: PageMeta = { file: docDir + '/page_' + i + '.jpg' };
      pages.push(pm);
    }
    doc.pages = pages;
    this.save();
    return doc;
  }

  deleteDoc(id: string): void {
    const docDir = this.rootDir + '/' + id;
    if (fs.accessSync(docDir)) {
      fs.rmdirSync(docDir);
    }
    this.docs = this.docs.filter((d) => d.id !== id);
    this.save();
  }

  moveDoc(id: string, category: string): void {
    for (const d of this.docs) {
      if (d.id === id) {
        d.category = category;
      }
    }
    this.save();
  }
}

export const store = new ArchiveStore();
