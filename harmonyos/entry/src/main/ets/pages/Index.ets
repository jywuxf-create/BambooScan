/**
 * 归档库首页：分类 + 文档卡片网格 + 新建扫描。
 */
import { router, promptAction } from '@kit.ArkUI';
import { photoAccessHelper } from '@kit.MediaLibraryKit';
import { camera, cameraPicker } from '@kit.CameraKit';
import { fileIo as fs } from '@kit.CoreFileKit';
import { store, CATEGORIES, suggestCategory, suggestTitleFromOcr } from '../core/archive';
import { importUriToJpegFile } from '../core/imageio';
import { recognizeFile } from '../core/ocr';
import { EditParams } from '../core/edit_params';

interface DocCardState {
  id: string;
  title: string;
  category: string;
  cover: string;
  pages: number;
  date: string;
}

@Entry
@Component
struct Index {
  @State selectedCat: string = '全部文档';
  @State keyword: string = '';
  @State refreshTick: number = 0;
  @State tmpDir: string = '';

  aboutToAppear(): void {
    const ctx = getContext(this);
    store.init(ctx.filesDir);
    this.tmpDir = ctx.filesDir + '/tmp';
    if (!fs.accessSync(this.tmpDir)) {
      fs.mkdirSync(this.tmpDir, true);
    }
  }

  /** 从编辑页返回时刷新归档库列表 */
  onPageShow(): void {
    this.refreshTick++;
  }

  private cards(): DocCardState[] {
    const out: DocCardState[] = [];
    const kw = this.keyword.trim().toLowerCase();
    for (const d of store.docs) {
      if (this.selectedCat !== '全部文档' && d.category !== this.selectedCat) {
        continue;
      }
      if (kw.length > 0 && !d.title.toLowerCase().includes(kw) &&
        !d.text.toLowerCase().includes(kw)) {
        continue;
      }
      const c: DocCardState = {
        id: d.id,
        title: d.title,
        category: d.category,
        cover: d.pages.length > 0 ? 'file://' + d.pages[0].file : '',
        pages: d.pages.length,
        date: d.createdAt.substring(0, 10)
      };
      out.push(c);
    }
    return out;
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

  private stamp(): string {
    const d = new Date();
    const p = (n: number): string => n < 10 ? '0' + n : '' + n;
    return p(d.getMonth() + 1) + p(d.getDate()) + '_' + p(d.getHours()) + p(d.getMinutes());
  }

  private async newScan(): Promise<void> {
    const picker = new photoAccessHelper.PhotoViewPicker();
    const opts: photoAccessHelper.PhotoSelectOptions = {
      MIMEType: photoAccessHelper.PhotoViewMIMETypes.IMAGE_TYPE,
      maxSelectNumber: 20
    };
    const result = await picker.select(opts);
    if (result.photoUris.length === 0) {
      return;
    }
    promptAction.showToast({ message: '正在导入 ' + result.photoUris.length + ' 张图片…' });
    const files: string[] = [];
    for (let i = 0; i < result.photoUris.length; i++) {
      const dest = this.tmpDir + '/scan_' + Date.now().toString() + '_' + i + '.jpg';
      try {
        await importUriToJpegFile(result.photoUris[i], dest);
        files.push(dest);
      } catch (e) {
        console.error('导入失败: ' + JSON.stringify(e));
      }
    }
    if (files.length === 0) {
      promptAction.showToast({ message: '没有可导入的图片' });
      return;
    }
    await this.openNewDoc(files);
  }

  /** 系统相机拍照（cameraPicker 无需应用申请相机权限） */
  private async cameraScan(): Promise<void> {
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
      await this.openNewDoc([dest]);
    } catch (e) {
      console.error('拍照失败: ' + JSON.stringify(e));
      promptAction.showToast({ message: '拍照失败' });
    }
  }

  /** 新建文档：先对第一页做本地 OCR，用识别文本建议标题与分类 */
  private async openNewDoc(files: string[]): Promise<void> {
    const defaultTitle = '扫描_' + this.stamp();
    promptAction.showToast({ message: '正在识别文字…' });
    const text = await recognizeFile(files[0]);
    const title = suggestTitleFromOcr(text, defaultTitle);
    const category = text.length > 0 ? suggestCategory(text) : suggestCategory(title);
    const params: EditParams = {
      pageFiles: files, title: title,
      category: category, docId: null, text: text.trim()
    };
    router.pushUrl({ url: 'pages/Edit', params: params });
    this.refreshTick++;
  }

  private openDoc(id: string): void {
    for (const d of store.docs) {
      if (d.id === id) {
        const files: string[] = [];
        for (const p of d.pages) {
          files.push(p.file);
        }
        const params: EditParams = {
          pageFiles: files, title: d.title,
          category: d.category, docId: d.id, text: d.text
        };
        router.pushUrl({ url: 'pages/Edit', params: params });
        return;
      }
    }
  }

  build() {
    Column() {
      // 顶栏
      Row() {
        Text('竹子扫描')
          .fontSize(19)
          .fontWeight(FontWeight.Bold)
          .fontColor(Color.White)
      }
      .width('100%')
      .height(56)
      .padding({ left: 16, right: 16 })
      .backgroundColor('#2F7CF6')
      .alignItems(VerticalAlign.Center)

      // 搜索框（按标题或 OCR 文本过滤）
      TextInput({ placeholder: '搜索标题或文档内容', text: this.keyword })
        .height(40)
        .fontSize(14)
        .backgroundColor(Color.White)
        .borderRadius(20)
        .padding({ left: 16, right: 16 })
        .margin({ left: 12, right: 12, top: 10 })
        .onChange((v: string) => {
          this.keyword = v;
          this.refreshTick++;
        })

      // 分类栏
      Scroll() {
        Row({ space: 8 }) {
          ForEach(['全部文档'].concat(CATEGORIES), (cat: string) => {
            Text(cat)
              .fontSize(14)
              .padding({ left: 14, right: 14, top: 6, bottom: 6 })
              .borderRadius(16)
              .backgroundColor(this.selectedCat === cat ? '#2F7CF6' : '#F0F3F8')
              .fontColor(this.selectedCat === cat ? Color.White : '#1F2937')
              .onClick(() => {
                this.selectedCat = cat;
                this.refreshTick++;
              })
          }, (cat: string) => cat)
        }
      }
      .scrollable(ScrollDirection.Horizontal)
      .width('100%')
      .padding({ left: 12, right: 12, top: 10, bottom: 10 })

      // 卡片网格
      Stack() {
        if (this.cards().length === 0) {
          Column() {
            Text('📄')
              .fontSize(48)
            Text(this.keyword.trim().length > 0 ? '没有匹配的文档' : '暂无文档，点下方「拍照扫描」开始')
              .fontSize(14)
              .fontColor('#6B7A8F')
              .margin({ top: 12 })
          }
          .width('100%')
          .justifyContent(FlexAlign.Center)
        } else {
          Grid() {
            ForEach(this.cards(), (c: DocCardState) => {
              GridItem() {
                Column() {
                  Image(c.cover)
                    .width('100%')
                    .layoutWeight(1)
                    .objectFit(ImageFit.Cover)
                    .borderRadius({ topLeft: 12, topRight: 12 })
                  Column() {
                    Text(c.title)
                      .fontSize(13)
                      .fontWeight(FontWeight.Medium)
                      .maxLines(1)
                      .textOverflow({ overflow: TextOverflow.Ellipsis })
                    Row() {
                      Text(c.category)
                        .fontSize(10)
                        .fontColor(this.catColor(c.category))
                        .padding({ left: 6, right: 6, top: 1, bottom: 1 })
                        .borderRadius(4)
                        .backgroundColor(this.catColor(c.category) + '1F')
                      Blank()
                      Text(c.pages + '页 · ' + c.date)
                        .fontSize(10)
                        .fontColor('#6B7A8F')
                    }
                    .width('100%')
                    .margin({ top: 4 })
                  }
                  .padding(8)
                }
                .borderRadius(12)
                .backgroundColor(Color.White)
                .shadow({ radius: 2, color: '1A000000', offsetY: 1 })
                .onClick(() => {
                  this.openDoc(c.id);
                })
                .gesture(LongPressGesture().onAction(() => {
                  this.docMenu(c);
                }))
              }
            }, (c: DocCardState) => c.id + '_' + this.refreshTick)
          }
          .columnsTemplate('1fr 1fr')
          .columnsGap(12)
          .rowsGap(12)
          .padding(12)
          .scrollBar(BarState.Auto)
        }
      }
      .layoutWeight(1)

      // 底部操作：拍照扫描 / 相册导入
      Row({ space: 12 }) {
        Button('拍照扫描')
          .fontSize(16)
          .fontColor(Color.White)
          .backgroundColor('#2F7CF6')
          .height(48)
          .borderRadius(24)
          .layoutWeight(1)
          .onClick(() => {
            this.cameraScan();
          })
        Button('相册导入')
          .fontSize(16)
          .fontColor('#2F7CF6')
          .backgroundColor('#E3EDFF')
          .height(48)
          .borderRadius(24)
          .layoutWeight(1)
          .onClick(() => {
            this.newScan();
          })
      }
      .width('100%')
      .padding({ left: 16, right: 16, top: 8, bottom: 16 })
    }
    .width('100%')
    .height('100%')
    .backgroundColor('#F3F5F9')
  }

  private docMenu(c: DocCardState): void {
    AlertDialog.show({
      title: '文档操作',
      message: c.title,
      primaryButton: {
        value: '删除',
        fontColor: '#E5484D',
        action: () => {
          store.deleteDoc(c.id);
          this.refreshTick++;
        }
      },
      secondaryButton: {
        value: '关闭',
        action: () => {
        }
      }
    });
  }
}
