/**
 * 归档库首页（竹子扫描风格）：首页 tab（功能卡 + 最近文档）/ 文档 tab（搜索 + 分类 + 网格）
 * 底部三键导航：首页 / 中央黄色相机 / 文档。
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

interface FeatureItem {
  icon: string;
  title: string;
  subtitle: string;
  color: string;
  action: number; // 0 拍照扫描 1 拍照+文字提取 2 相册导入 3 即将上线
}

const MAIN_YELLOW = '#FFB300';
const DARK_YELLOW = '#F5A400';
const BG_GRAY = '#F5F6F8';
const TEXT_MAIN = '#2B2F36';
const TEXT_SUB = '#8A93A0';

@Entry
@Component
struct Index {
  @State curTab: number = 0;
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
      return '#F5A400';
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
        promptAction.showToast({ message: '第 ' + (i + 1) + ' 张导入失败：' + JSON.stringify(e) });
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
      promptAction.showToast({ message: '拍照失败：' + JSON.stringify(e) });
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

  private onFeature(item: FeatureItem): void {
    if (item.action === 0) {
      this.cameraScan();
    } else if (item.action === 1) {
      this.cameraScan();
    } else if (item.action === 2) {
      this.newScan();
    } else {
      promptAction.showToast({ message: item.title + '即将上线' });
    }
  }

  private featuresRow1(): FeatureItem[] {
    return [
      { icon: '📄', title: '文档扫描', subtitle: '文档、发票、合同', color: MAIN_YELLOW, action: 0 },
      { icon: '🔤', title: '文字提取', subtitle: '书刊、截图提取文字', color: '#4C9EFF', action: 1 }
    ];
  }

  private featuresRow2(): FeatureItem[] {
    return [
      { icon: '🪪', title: '证件扫描', subtitle: '证件、户口本电子版', color: '#1CAA70', action: 3 },
      { icon: '📊', title: '表格识别', subtitle: '清单、课表转 Excel', color: '#9B6BF3', action: 3 }
    ];
  }

  @Builder
  featureCard(item: FeatureItem) {
    Column() {
      Text(item.icon)
        .fontSize(24)
        .width(42)
        .height(42)
        .textAlign(TextAlign.Center)
        .backgroundColor(item.color + '24')
        .borderRadius(12)
      Text(item.title)
        .fontSize(15)
        .fontWeight(FontWeight.Medium)
        .fontColor(TEXT_MAIN)
        .margin({ top: 10 })
      Text(item.subtitle)
        .fontSize(11)
        .fontColor(TEXT_SUB)
        .maxLines(1)
        .margin({ top: 2 })
    }
    .alignItems(HorizontalAlign.Start)
    .padding(14)
    .borderRadius(16)
    .backgroundColor(Color.White)
    .shadow({ radius: 10, color: '1E5B6472', offsetX: 3, offsetY: 3 })
    .layoutWeight(1)
    .onClick(() => {
      this.onFeature(item);
    })
  }

  @Builder
  docCard(c: DocCardState) {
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
          .fontColor('#1F2937')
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

  /** 首页 tab：标题 + 四大功能格 + 最近文档 */
  @Builder
  homeView() {
    Scroll() {
      Column() {
        Row() {
          Text('竹子扫描')
            .fontSize(24)
            .fontWeight(FontWeight.Bold)
            .fontColor(TEXT_MAIN)
          Blank()
          Row() {
            Text('🖼').fontSize(14)
            Text('相册导入')
              .fontSize(12)
              .fontColor('#5A6472')
              .margin({ left: 4 })
          }
          .padding({ left: 12, right: 12, top: 7, bottom: 7 })
          .borderRadius(18)
          .backgroundColor(Color.White)
          .shadow({ radius: 8, color: '14218A00', offsetY: 2 })
          .onClick(() => {
            this.newScan();
          })
        }
        .width('100%')

        Text('让文档井井有条')
          .fontSize(13)
          .fontColor(TEXT_SUB)
          .width('100%')
          .margin({ top: 2, bottom: 14 })

        Row({ space: 12 }) {
          ForEach(this.featuresRow1(), (item: FeatureItem) => {
            this.featureCard(item)
          }, (item: FeatureItem) => item.title)
        }
        .width('100%')

        Row({ space: 12 }) {
          ForEach(this.featuresRow2(), (item: FeatureItem) => {
            this.featureCard(item)
          }, (item: FeatureItem) => item.title)
        }
        .width('100%')
        .margin({ top: 12 })

        Row() {
          Text('最近文档')
            .fontSize(16)
            .fontWeight(FontWeight.Medium)
            .fontColor(TEXT_MAIN)
          Blank()
          Text('全部 >')
            .fontSize(12)
            .fontColor(TEXT_SUB)
            .onClick(() => {
              this.curTab = 1;
            })
        }
        .width('100%')
        .margin({ top: 22, bottom: 10 })

        if (this.cards().length === 0) {
          Column() {
            Text('📄').fontSize(44)
            Text('暂无文档，点下方黄色相机开始扫描')
              .fontSize(13)
              .fontColor(TEXT_SUB)
              .margin({ top: 10 })
          }
          .width('100%')
          .padding({ top: 24, bottom: 32 })
        } else {
          Scroll() {
            Row({ space: 12 }) {
              ForEach(this.cards().slice(0, 6), (c: DocCardState) => {
                Column() {
                  this.docCard(c)
                }
                .width(118)
                .height(160)
              }, (c: DocCardState) => c.id + '_' + this.refreshTick)
            }
          }
          .scrollable(ScrollDirection.Horizontal)
          .width('100%')
        }
      }
      .padding({ left: 16, right: 16, top: 18, bottom: 16 })
    }
    .scrollable(ScrollDirection.Vertical)
    .align(Alignment.Top)
    .width('100%')
    .height('100%')
    .scrollBar(BarState.Off)
  }

  /** 文档 tab：搜索 + 分类 + 网格 */
  @Builder
  docsView() {
    Column() {
      Text('全部文档（' + this.cards().length + '）')
        .fontSize(20)
        .fontWeight(FontWeight.Bold)
        .fontColor(TEXT_MAIN)
        .width('100%')
        .padding({ left: 16, top: 14 })

      // 搜索框（按标题或 OCR 文本过滤）
      TextInput({ placeholder: '搜索标题或文档内容', text: this.keyword })
        .height(40)
        .fontSize(14)
        .backgroundColor(Color.White)
        .borderRadius(20)
        .padding({ left: 16, right: 16 })
        .margin({ left: 12, right: 12, top: 12 })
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
              .backgroundColor(this.selectedCat === cat ? MAIN_YELLOW : '#F0F3F8')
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
            Text(this.keyword.trim().length > 0 ? '没有匹配的文档' : '暂无文档，点下方黄色相机开始扫描')
              .fontSize(14)
              .fontColor(TEXT_SUB)
              .margin({ top: 12 })
          }
          .width('100%')
          .justifyContent(FlexAlign.Center)
        } else {
          Grid() {
            ForEach(this.cards(), (c: DocCardState) => {
              GridItem() {
                this.docCard(c)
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
    }
    .width('100%')
    .height('100%')
  }

  @Builder
  barHome() {
    Column() {
      Text('🏠').fontSize(22).opacity(this.curTab === 0 ? 1 : 0.5)
      Text('首页')
        .fontSize(10)
        .fontColor(this.curTab === 0 ? DARK_YELLOW : '#9AA6B6')
        .fontWeight(this.curTab === 0 ? FontWeight.Medium : FontWeight.Normal)
    }
    .width('100%')
    .justifyContent(FlexAlign.Center)
  }

  @Builder
  barDocs() {
    Column() {
      Text('📁').fontSize(22).opacity(this.curTab === 1 ? 1 : 0.5)
      Text('文档')
        .fontSize(10)
        .fontColor(this.curTab === 1 ? DARK_YELLOW : '#9AA6B6')
        .fontWeight(this.curTab === 1 ? FontWeight.Medium : FontWeight.Normal)
    }
    .width('100%')
    .justifyContent(FlexAlign.Center)
  }

  build() {
    Stack({ alignContent: Alignment.Bottom }) {
      Tabs({
        barPosition: BarPosition.End,
        index: this.curTab
      }) {
        TabContent() {
          this.homeView()
        }
        .backgroundColor(BG_GRAY)
        .tabBar(this.barHome())

        TabContent() {
          this.docsView()
        }
        .backgroundColor(BG_GRAY)
        .tabBar(this.barDocs())
      }
      .barHeight(64)
      .backgroundColor(Color.White)
      .width('100%')
      .height('100%')
      .onChange((i: number) => {
        this.curTab = i;
        this.refreshTick++;
      })

      // 中央黄色相机主按钮（悬浮于底栏中缝）
      Column() {
        Text('📷')
          .fontSize(24)
          .fontColor(Color.White)
      }
      .width(54)
      .height(54)
      .justifyContent(FlexAlign.Center)
      .borderRadius(27)
      .linearGradient({ angle: 135, colors: [['#FFC53D', 0], ['#F5A400', 1]] })
      .shadow({ radius: 10, color: '73FFB300', offsetY: 3 })
      .margin({ bottom: 20 })
      .onClick(() => {
        this.cameraScan();
      })
    }
    .width('100%')
    .height('100%')
    .backgroundColor(BG_GRAY)
  }

  private docMenu(c: DocCardState): void {
    AlertDialog.show({
      title: '文档操作',
      message: c.title,
      primaryButton: {
        value: '打开编辑',
        fontColor: DARK_YELLOW,
        action: () => {
          this.openDoc(c.id);
        }
      },
      secondaryButton: {
        value: '删除',
        fontColor: '#E5484D',
        action: () => {
          store.deleteDoc(c.id);
          this.refreshTick++;
        }
      }
    });
  }
}
