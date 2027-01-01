unit pagecore_api;

{ PageStraighten 共享核心库（C ABI）

  把 desktop\ 下与 LCL 无关的算法单元（uGeometry / uPageModel / uCorrector /
  uDewarp / uLoaders / uPdfium / uExporter / uBatch）封装为稳定 C 接口，
  供 Lazarus / C++ / Qt / Flutter / ArkTS 调用。头文件见 pagecore.h。

  约定：
  - 字符串一律 UTF-8，以 PAnsiChar 传入/传出；库内分配的字符串用 pc_free 释放；
  - 图像/文档/展平模型为不透明句柄，分别用 pc_image_free / pc_doc_free /
    pc_dewarp_free 释放；由文档页取出的图像句柄为借用（不拥有像素），
    只在文档存活期间有效；
  - 结构体（设置、四角、批处理选项）一律以只读指针传入，nil 表示用默认值；
  - 所有函数返回 1 成功 / 0 失败，并以 out 参数 AErr 给出错误信息。 }

{$mode objfpc}{$H+}

interface

uses
  SysUtils, Classes, fpimage, uEnhance;

const
  PC_IMAGE_FORMAT_RGB24  = 0;  // R,G,B 每像素 3 字节
  PC_IMAGE_FORMAT_BGRA32 = 1;  // B,G,R,A 每像素 4 字节

  { 布丁式命名滤镜预设 }
  PC_ENHANCE_ORIGINAL  = 0;
  PC_ENHANCE_SOFT      = 1;
  PC_ENHANCE_ENHANCED  = 2;
  PC_ENHANCE_BRIGHTEN  = 3;
  PC_ENHANCE_GRAY      = 4;
  PC_ENHANCE_MONO      = 5;

type
  TPcCorrectionSettings = record
    Mode: Integer;            // 0=旋转校直 1=透视拉正 2=两者
    ManualAngle: Double;      // 手动倾斜角（度），0=自动估算
    MarginPx: Integer;        // 输出白边像素
    AutoCrop: Integer;        // 0/1 矫正后自动裁掉多余边缘
    TargetWidth: Integer;     // 0=保持原尺寸
    FillWhite: Integer;       // 0/1 空白区域填白
    RemoveBackground: Integer;// 0/1 四边去背景
    AutoRotate: Integer;      // 0/1 自动转正 90/180/270
    DeskewEnabled: Integer;   // 0/1 是否执行旋转校直
  end;
  PPcCorrectionSettings = ^TPcCorrectionSettings;

  TPcDewarpSettings = record
    Strength: Double;         // 0..1 形变强度（1=完全拉直）
    AutoCrop: Integer;        // 0/1
    MarginPx: Integer;
    FillWhite: Integer;       // 0/1
  end;
  PPcDewarpSettings = ^TPcDewarpSettings;

  { 页面四角，顺序：左上、右上、右下、左下，每点先 x 后 y }
  TPcQuad = record
    Pts: array[0..7] of Double;
  end;
  PPcQuad = ^TPcQuad;

  { 整数像素点（自由线标注折线点） }
  TPcPoint = record
    X, Y: Integer;
  end;
  PPcPoint = ^TPcPoint;

  TPcBatchOptions = record
    InputPath: PAnsiChar;              // PDF 文件 / 图片文件 / 图片目录
    OutputDir: PAnsiChar;              // 输出目录
    FilePrefix: PAnsiChar;             // 输出文件名前缀（可为 nil）
    Settings: TPcCorrectionSettings;
    EnableDewarp: Integer;             // 0/1
    MergeToPdf: Integer;               // 0/1 合并输出单份 PDF
    ThreadCount: Integer;              // 工作线程数（<=1 为单线程）
  end;
  PPcBatchOptions = ^TPcBatchOptions;

  { 印章 / 签字叠加选项：字段顺序与类型须与 pagecore.h 的 PcStampOptions 一致。
    PageMode: 0=不加 1=全部页 2=首页不加 3=尾页不加 4=仅首页 5=仅尾页 6=自定义
    RideMode: 0=不加 1=全部页 2=奇数页 3=偶数页 4=自定义
    RideEdge: 0=上 1=下 2=左 3=右
    SignDateEnabled / SignDateText 属界面签字日期合成，核心渲染不消费 }
  TPcStampOptions = record
    ImagePath: PAnsiChar;
    SizeMM: Double;
    RotationDeg: Double;
    OpacityPct: Integer;
    WhiteTransparent: Integer;
    RandomJitter: Integer;
    PageMode: Integer;
    CenterX: Double;
    CenterY: Double;
    PageRange: PAnsiChar;
    RideMode: Integer;
    RideEdge: Integer;
    RidePosPct: Integer;
    MaxSplits: Integer;
    SignDateEnabled: Integer;
    SignDateText: PAnsiChar;
  end;
  PPcStampOptions = ^TPcStampOptions;

  { 进度回调：在工作线程中直接触发（不做 Synchronize），宿主自行投递到 UI 线程；
    AFileName 只在回调期间有效 }
  TPcProgressCallback = procedure(AUser: Pointer; APageIndex, APageCount: Integer;
    AFileName: PAnsiChar); cdecl;

{ ---- 运行时 ---- }
function pc_version: PAnsiChar; cdecl;
function pc_init: Integer; cdecl;
procedure pc_shutdown; cdecl;
procedure pc_free(AP: Pointer); cdecl;

{ ---- 图像 ---- }
function pc_image_load_file(APath: PAnsiChar; out AImg: Pointer;
  out AErr: PAnsiChar): Integer; cdecl;
function pc_image_from_buffer(AData: PByte; AW, AH, AStride, AFormat: Integer;
  out AImg: Pointer; out AErr: PAnsiChar): Integer; cdecl;
function pc_image_info(AImg: Pointer; out AW, AH, AFormat: Integer): Integer; cdecl;
function pc_image_to_buffer(AImg: Pointer; ABuf: PByte; ABufSize, AStride,
  AFormat: Integer): Integer; cdecl;
function pc_image_width(AImg: Pointer): Integer; cdecl;
function pc_image_height(AImg: Pointer): Integer; cdecl;
procedure pc_image_free(AImg: Pointer); cdecl;

{ ---- 文档（PDF / 图片 / 图片目录） ---- }
function pc_doc_load(APath, APassword: PAnsiChar; out ADoc: Pointer;
  out ANeedPassword: Integer; out AErr: PAnsiChar): Integer; cdecl;
function pc_doc_page_count(ADoc: Pointer): Integer; cdecl;
function pc_doc_get_page(ADoc: Pointer; AIndex: Integer; out AImg: Pointer): Integer; cdecl;
procedure pc_doc_free(ADoc: Pointer); cdecl;

{ ---- 几何 ---- }
function pc_default_quad(AWidth, AHeight, AMargin: Integer; out AQuad: TPcQuad): Integer; cdecl;
function pc_quad_skew_angle(APQuad: PPcQuad): Double; cdecl;

{ ---- 校正 ---- }
function pc_detect_page_turn(AImg: Pointer; out AQuarterTurns: Integer): Integer; cdecl;
function pc_estimate_skew(AImg: Pointer; out AAngleDeg: Double): Integer; cdecl;
function pc_rotate90(AImg: Pointer; AQuarterTurns: Integer; out AOut: Pointer;
  out AErr: PAnsiChar): Integer; cdecl;
function pc_auto_detect_quad(AImg: Pointer; out AQuad: TPcQuad): Integer; cdecl;
function pc_deskew(AImg: Pointer; AAngleDeg: Double; ASettings: PPcCorrectionSettings;
  out AOut: Pointer; out AErr: PAnsiChar): Integer; cdecl;
function pc_perspective(AImg: Pointer; APQuad: PPcQuad; ASettings: PPcCorrectionSettings;
  out AOut: Pointer; out AErr: PAnsiChar): Integer; cdecl;
function pc_remove_background(AImg: Pointer; APQuad: PPcQuad;
  ASettings: PPcCorrectionSettings; out AOut: Pointer; out AErr: PAnsiChar): Integer; cdecl;
{ 组合一步校正：自动转正 -> 去背景/透视/旋转校直。APQuad 为 nil 时用整幅画布四角；
  AOutQuad/AOutAngle 返回实际使用的四角与实测倾角 }
function pc_correct_image(AImg: Pointer; APQuad: PPcQuad; ASettings: PPcCorrectionSettings;
  out AOut: Pointer; out AOutQuad: TPcQuad; out AAngleDeg: Double;
  out AErr: PAnsiChar): Integer; cdecl;

{ ---- 纸张展平 ---- }
function pc_dewarp_estimate(AImg: Pointer; out AModel: Pointer;
  out AErr: PAnsiChar): Integer; cdecl;
function pc_dewarp_apply(AImg, AModel: Pointer; ASettings: PPcDewarpSettings;
  out AOut: Pointer; out AErr: PAnsiChar): Integer; cdecl;
procedure pc_dewarp_free(AModel: Pointer); cdecl;

{ ---- 导出 / 批处理 ---- }
function pc_export_image(AImg: Pointer; AOutPath: PAnsiChar;
  out AErr: PAnsiChar): Integer; cdecl;
function pc_export_pdf(AImgs: PPointer; ACount: Integer; AOutPath: PAnsiChar;
  ADpi: Double; out AErr: PAnsiChar): Integer; cdecl;
function pc_batch_run(AOptions: PPcBatchOptions; ACallback: TPcProgressCallback;
  AUser: Pointer; out AErr: PAnsiChar): Integer; cdecl;

{ ---- OCR / 表格 ----
  OCR 结果 JSON：{"ok":true,"text":..,"words":[{"text","left","top","width",
  "height","conf","line"}],"analysis":{"docType","category","contractNo",
  "title","summary"},"table":{"colCount":n,"rows":[[..],..]}} }
function pc_ocr_find(out AExe, ATessData: PAnsiChar; out AErr: PAnsiChar): Integer; cdecl;
{ 设置 OCR 引擎查找的基准目录（tesseract / tessdata 所在）；nil 或空串恢复默认（宿主程序目录） }
procedure pc_ocr_set_search_dir(ADir: PAnsiChar); cdecl;
{ APsm 为 nil/空/"auto" 时自动在 psm 6 与 psm 3 间择优，否则按指定 psm 执行 }
function pc_ocr_image(AImg: Pointer; APsm: PAnsiChar; out AJson: PAnsiChar;
  out AErr: PAnsiChar): Integer; cdecl;
{ 仅分析文本：返回 {"docType","category","contractNo","title","summary"} }
function pc_ocr_analyze(AText: PAnsiChar; out AJson: PAnsiChar): Integer; cdecl;
{ 导出 OCR 结果 JSON 中的 table：AFormat 0=.xlsx 1=.docx }
function pc_table_export(AOcrJson: PAnsiChar; AOutPath, ATitle: PAnsiChar;
  AFormat: Integer; out AErr: PAnsiChar): Integer; cdecl;

{ ---- 归档 ----
  归档条目 JSON：{"id","title","category","file","thumb","source","pageCount",
  "version","savedDate","archivedAt"} }
function pc_archive_default_root(out ARoot: PAnsiChar): Integer; cdecl;
function pc_archive_categories(ARoot: PAnsiChar; out AJson: PAnsiChar;
  out AErr: PAnsiChar): Integer; cdecl;
function pc_archive_suggest(ARoot, ANameOrPath: PAnsiChar; out ACategory: PAnsiChar;
  out AErr: PAnsiChar): Integer; cdecl;
function pc_archive_list(ARoot: PAnsiChar; out AJson: PAnsiChar;
  out AErr: PAnsiChar): Integer; cdecl;
function pc_archive_add(ARoot, ATitle, ACategory, ASourceName: PAnsiChar;
  AImgs: PPointer; ACount: Integer; out AJson: PAnsiChar;
  out AErr: PAnsiChar): Integer; cdecl;
function pc_archive_delete(ARoot, AId: PAnsiChar; out AErr: PAnsiChar): Integer; cdecl;
function pc_archive_move(ARoot, AId, ANewCategory: PAnsiChar; out AJson: PAnsiChar;
  out AErr: PAnsiChar): Integer; cdecl;
function pc_make_thumbnail(AImg: Pointer; AMaxW, AMaxH: Integer; out AOut: Pointer;
  out AErr: PAnsiChar): Integer; cdecl;

{ ---- 印章 / 骑缝章 / 签字（纯像素叠加，文字日期合成为界面功能） ---- }
procedure pc_stamp_default_options(AKind: Integer; out AOpts: TPcStampOptions); cdecl;
function pc_stamp_load_master(AImagePath: PAnsiChar; AWhiteTransparent: Integer;
  out AMaster: Pointer; out AErr: PAnsiChar): Integer; cdecl;
procedure pc_stamp_free_master(AMaster: Pointer); cdecl;
function pc_stamp_page_has(APageIndex, APageTotal: Integer; AOpts: PPcStampOptions): Integer; cdecl;
{ 该页无需盖章时返回 1 且 AOut = nil；出错返回 0 并写 AErr }
function pc_stamp_render_page(AImg: Pointer; APageIndex, APageTotal: Integer;
  AMaster: Pointer; AOpts: PPcStampOptions; out AOut: Pointer;
  out AErr: PAnsiChar): Integer; cdecl;

{ ---- 批注 / 文字印章 / 签字日期 ---- }
{ 是否支持核心文字渲染（当前 Windows 为 1，其他平台为 0） }
function pc_text_render_available: Integer; cdecl;
{ 文字批注：APosIdx 0=右下 1=左下 2=右上 3=左上 4=居中，
  AColorIdx 0=黑 1=红 2=蓝 3=绿 4=橙；成功返回新图像句柄 }
function pc_text_mark(AImg: Pointer; AText: PAnsiChar; AFontSize, APosIdx,
  AColorIdx: Integer; out AOut: Pointer; out AErr: PAnsiChar): Integer; cdecl;
{ 文字批注：以 (AAnchorX, AAnchorY) 为文字块左上角 }
function pc_text_mark_at(AImg: Pointer; AText: PAnsiChar; AFontSize,
  AAnchorX, AAnchorY, AColorIdx: Integer; out AOut: Pointer;
  out AErr: PAnsiChar): Integer; cdecl;
{ 热敏红章（双圆环 + 五角星 + 单位名称 + 印章文字）：ARadiusPct 5..35，
  APosIdx 0=右下 1=左下 2=右上 3=左上 4=居中 }
function pc_seal_mark(AImg: Pointer; AOrgName, ASealText: PAnsiChar;
  ARadiusPct, APosIdx: Integer; out AOut: Pointer; out AErr: PAnsiChar): Integer; cdecl;
{ 生成一枚只含红章的白底 PNG（640×640） }
function pc_text_seal_png(AOrgName, ASealText, AOutFile: PAnsiChar;
  out AErr: PAnsiChar): Integer; cdecl;
{ 在签字母版下方合成日期文字（颜色取自笔迹），输出新母版句柄，用 pc_stamp_free_master 释放 }
function pc_stamp_compose_date(AMaster: Pointer; ADateText: PAnsiChar;
  out AOutMaster: Pointer; out AErr: PAnsiChar): Integer; cdecl;

{ ---- 发票排版 ---- }
{ 把 AFiles 中的发票/票据文件合成为 A4 PDF。
  AMode: 0=单张 1=重复两张 2=两张拼版 3=自动多格（每页 APerPage 张，1..9） }
function pc_invoice_build_pdf(AFiles: PPAnsiChar; AFileCount, AMode,
  APerPage: Integer; AOutPdf: PAnsiChar; out AErr: PAnsiChar): Integer; cdecl;

{ ---- 图形/划线标注 ---- }
{ AColorIdx：0 黑 / 1 红 / 2 蓝 / 3 绿 / 4 橙；坐标单位为页面像素 }
{ 直线（AArrow=1 时带箭头），线宽 ALineWidth >= 1 }
function pc_mark_line(AImg: Pointer; AX1, AY1, AX2, AY2, ALineWidth, AColorIdx,
  AArrow: Integer; out AOut: Pointer; out AErr: PAnsiChar): Integer; cdecl;
{ 矩形边框（左上/右下坐标） }
function pc_mark_rect(AImg: Pointer; AX1, AY1, AX2, AY2, ALineWidth,
  AColorIdx: Integer; out AOut: Pointer; out AErr: PAnsiChar): Integer; cdecl;
{ 椭圆边框（外接框左上/右下坐标） }
function pc_mark_ellipse(AImg: Pointer; AX1, AY1, AX2, AY2, ALineWidth,
  AColorIdx: Integer; out AOut: Pointer; out AErr: PAnsiChar): Integer; cdecl;
{ 自由线（折线，至少 2 个点） }
function pc_mark_freehand(AImg: Pointer; APoints: PPcPoint; APointCount,
  ALineWidth, AColorIdx: Integer; out AOut: Pointer; out AErr: PAnsiChar): Integer; cdecl;

{ ---- 内置资源 ---- }
{ 赞助二维码图像（优先程序目录 sponsor_qr.png/jpg，否则内置） }
function pc_sponsor_qr(out AImg: Pointer; out AErr: PAnsiChar): Integer; cdecl;

{ ---- 图像增强（布丁式去阴影与命名滤镜） ---- }
function pc_remove_shadow(AImg: Pointer; AStrength: Integer;
  out AOut: Pointer; out AErr: PAnsiChar): Integer; cdecl;
function pc_enhance_filter(AImg: Pointer; AFilter, AShadowStrength: Integer;
  out AOut: Pointer; out AErr: PAnsiChar): Integer; cdecl;

implementation

uses
  uGeometry, uPageModel, uCorrector, uDewarp, uLoaders, uPdfium, uExporter, uBatch,
  uOCR, uArchive, uSealCore, uDocEditCore, uCoreDraw, uInvoiceCore, uSponsorQr,
  fpjson, jsonparser;

type
  TPcImage = class
  public
    Img: TFPCustomImage;
    Owned: Boolean;
    constructor Create(AImg: TFPCustomImage; AOwned: Boolean);
  end;

  TPcDocument = class
  public
    Doc: TScanDocument;
    constructor Create;
    destructor Destroy; override;
  end;

  TPcDewarpModel = class
  public
    Coeffs: TCurveCoeffs;
  end;

  TPcStampMaster = class
  public
    Master: TStampRaster;
    destructor Destroy; override;
  end;

  TPcBatchBridge = class
  public
    Cb: TPcProgressCallback;
    User: Pointer;
    procedure OnProgress(Sender: TObject; APageIndex, APageCount: Integer;
      const AFileName: string);
  end;

constructor TPcImage.Create(AImg: TFPCustomImage; AOwned: Boolean);
begin
  inherited Create;
  Img := AImg;
  Owned := AOwned;
end;

constructor TPcDocument.Create;
begin
  inherited Create;
  Doc := TScanDocument.Create;
end;

destructor TPcDocument.Destroy;
begin
  Doc.Free;
  inherited Destroy;
end;

procedure TPcBatchBridge.OnProgress(Sender: TObject; APageIndex, APageCount: Integer;
  const AFileName: string);
begin
  if Assigned(Cb) then
    Cb(User, APageIndex, APageCount, PAnsiChar(AFileName));
end;

destructor TPcStampMaster.Destroy;
begin
  FreeStampRaster(Master);
  inherited Destroy;
end;

procedure SetStr(out AOut: PAnsiChar; const AValue: string);
var
  Len: Integer;
begin
  Len := Length(AValue);
  AOut := PAnsiChar(GetMem(Len + 1));
  if Len > 0 then
    Move(AValue[1], AOut^, Len);
  AOut[Len] := #0;
end;

function PcToStr(AP: PAnsiChar): string;
begin
  if AP = nil then
    Result := ''
  else
    Result := AP;
end;

function BytesPerPixel(AFormat: Integer): Integer;
begin
  if AFormat = PC_IMAGE_FORMAT_BGRA32 then
    Result := 4
  else if AFormat = PC_IMAGE_FORMAT_RGB24 then
    Result := 3
  else
    Result := 0;
end;

function QuadToPc(const Q: TQuad): TPcQuad;
begin
  Result.Pts[0] := Q.TL.X; Result.Pts[1] := Q.TL.Y;
  Result.Pts[2] := Q.TR.X; Result.Pts[3] := Q.TR.Y;
  Result.Pts[4] := Q.BR.X; Result.Pts[5] := Q.BR.Y;
  Result.Pts[6] := Q.BL.X; Result.Pts[7] := Q.BL.Y;
end;

function PcToQuad(const P: TPcQuad): TQuad;
begin
  Result.TL := MakePoint(P.Pts[0], P.Pts[1]);
  Result.TR := MakePoint(P.Pts[2], P.Pts[3]);
  Result.BR := MakePoint(P.Pts[4], P.Pts[5]);
  Result.BL := MakePoint(P.Pts[6], P.Pts[7]);
end;

function PcToCorrection(const S: PPcCorrectionSettings): TCorrectionSettings;
begin
  if S = nil then
    Exit(DefaultCorrectionSettings);
  Result.Mode := TCorrectionMode(S^.Mode);
  if (S^.Mode < 0) or (S^.Mode > 2) then
    Result.Mode := cmDeskew;
  Result.ManualAngle := S^.ManualAngle;
  Result.MarginPx := S^.MarginPx;
  Result.AutoCrop := S^.AutoCrop <> 0;
  Result.TargetWidth := S^.TargetWidth;
  Result.FillWhite := S^.FillWhite <> 0;
  Result.RemoveBackground := S^.RemoveBackground <> 0;
  Result.AutoRotate := S^.AutoRotate <> 0;
  Result.DeskewEnabled := S^.DeskewEnabled <> 0;
end;

function PcToDewarp(const S: PPcDewarpSettings): TDewarpSettings;
begin
  if S = nil then
    Exit(DefaultDewarpSettings);
  Result.Strength := S^.Strength;
  Result.AutoCrop := S^.AutoCrop <> 0;
  Result.MarginPx := S^.MarginPx;
  Result.FillWhite := S^.FillWhite <> 0;
end;

function BuildImageFromBuffer(AData: PByte; AW, AH, AStride, AFormat: Integer): TFPMemoryImage;
var
  X, Y, Bpp: Integer;
  Src: PByte;
  C: TFPColor;
begin
  Result := nil;
  Bpp := BytesPerPixel(AFormat);
  if (AData = nil) or (AW <= 0) or (AH <= 0) or (Bpp = 0) or (AStride < AW * Bpp) then
    Exit;
  Result := TFPMemoryImage.Create(AW, AH);
  for Y := 0 to AH - 1 do
  begin
    Src := AData + PtrInt(Y) * AStride;
    for X := 0 to AW - 1 do
    begin
      if Bpp = 3 then
      begin
        C.Red := Word(Src[0]) * 257;
        C.Green := Word(Src[1]) * 257;
        C.Blue := Word(Src[2]) * 257;
        C.Alpha := 65535;
      end
      else
      begin
        C.Blue := Word(Src[0]) * 257;
        C.Green := Word(Src[1]) * 257;
        C.Red := Word(Src[2]) * 257;
        C.Alpha := Word(Src[3]) * 257;
      end;
      Result.Colors[X, Y] := C;
      Inc(Src, Bpp);
    end;
  end;
end;

function WriteImageToBuffer(AImage: TFPCustomImage; ADst: PByte; AStride,
  AFormat: Integer): Boolean;
var
  X, Y, Bpp: Integer;
  Dst: PByte;
  C: TFPColor;
begin
  Result := False;
  Bpp := BytesPerPixel(AFormat);
  if (AImage = nil) or (ADst = nil) or (Bpp = 0) or (AStride < AImage.Width * Bpp) then
    Exit;
  for Y := 0 to AImage.Height - 1 do
  begin
    Dst := ADst + PtrInt(Y) * AStride;
    for X := 0 to AImage.Width - 1 do
    begin
      C := AImage.Colors[X, Y];
      if Bpp = 3 then
      begin
        Dst[0] := C.Red shr 8;
        Dst[1] := C.Green shr 8;
        Dst[2] := C.Blue shr 8;
      end
      else
      begin
        Dst[0] := C.Blue shr 8;
        Dst[1] := C.Green shr 8;
        Dst[2] := C.Red shr 8;
        Dst[3] := C.Alpha shr 8;
      end;
      Inc(Dst, Bpp);
    end;
  end;
  Result := True;
end;

function ImgOf(AP: Pointer): TFPCustomImage; inline;
begin
  if AP = nil then
    Result := nil
  else
    Result := TPcImage(AP).Img;
end;

{ ---- 运行时 ---- }

function pc_version: PAnsiChar; cdecl;
begin
  Result := '1.0.0';
end;

function pc_init: Integer; cdecl;
begin
  Result := 1;
end;

procedure pc_shutdown; cdecl;
begin
  // 目前无可显式释放的全局资源：PDFium 在 finalization 释放
end;

procedure pc_free(AP: Pointer); cdecl;
begin
  if AP <> nil then
    FreeMem(AP);
end;

{ ---- 图像 ---- }

function pc_image_load_file(APath: PAnsiChar; out AImg: Pointer;
  out AErr: PAnsiChar): Integer; cdecl;
var
  Img: TFPCustomImage;
  E: string;
begin
  AImg := nil;
  AErr := nil;
  Result := 0;
  try
    if APath = nil then
    begin
      SetStr(AErr, '路径为空');
      Exit;
    end;
    Img := nil;
    if not LoadImageFile(PcToStr(APath), Img, E) then
    begin
      SetStr(AErr, E);
      Exit;
    end;
    AImg := TPcImage.Create(Img, True);
    Result := 1;
  except
    on Ex: Exception do
    begin
      SetStr(AErr, Ex.Message);
      AImg := nil;
    end;
  end;
end;

function pc_image_from_buffer(AData: PByte; AW, AH, AStride, AFormat: Integer;
  out AImg: Pointer; out AErr: PAnsiChar): Integer; cdecl;
var
  Img: TFPMemoryImage;
begin
  AImg := nil;
  AErr := nil;
  Result := 0;
  try
    if BytesPerPixel(AFormat) = 0 then
    begin
      SetStr(AErr, '未知像素格式');
      Exit;
    end;
    if (AData = nil) or (AW <= 0) or (AH <= 0) then
    begin
      SetStr(AErr, '缓冲区或尺寸无效');
      Exit;
    end;
    if AStride < AW * BytesPerPixel(AFormat) then
    begin
      SetStr(AErr, '行跨度小于图像宽度所需字节数');
      Exit;
    end;
    Img := BuildImageFromBuffer(AData, AW, AH, AStride, AFormat);
    if Img = nil then
    begin
      SetStr(AErr, '创建图像失败');
      Exit;
    end;
    AImg := TPcImage.Create(Img, True);
    Result := 1;
  except
    on Ex: Exception do
    begin
      SetStr(AErr, Ex.Message);
      AImg := nil;
    end;
  end;
end;

function pc_image_info(AImg: Pointer; out AW, AH, AFormat: Integer): Integer; cdecl;
var
  Img: TFPCustomImage;
begin
  AW := 0;
  AH := 0;
  AFormat := PC_IMAGE_FORMAT_BGRA32;
  Img := ImgOf(AImg);
  if Img = nil then
    Exit(0);
  AW := Img.Width;
  AH := Img.Height;
  Result := 1;
end;

function pc_image_to_buffer(AImg: Pointer; ABuf: PByte; ABufSize, AStride,
  AFormat: Integer): Integer; cdecl;
var
  Img: TFPCustomImage;
  Bpp: Integer;
begin
  Result := 0;
  Img := ImgOf(AImg);
  Bpp := BytesPerPixel(AFormat);
  if (Img = nil) or (ABuf = nil) or (Bpp = 0) then
    Exit;
  if (AStride < Img.Width * Bpp) or (ABufSize < AStride * Img.Height) then
    Exit;
  if WriteImageToBuffer(Img, ABuf, AStride, AFormat) then
    Result := 1;
end;

function pc_image_width(AImg: Pointer): Integer; cdecl;
var
  Img: TFPCustomImage;
begin
  Img := ImgOf(AImg);
  if Img = nil then
    Result := 0
  else
    Result := Img.Width;
end;

function pc_image_height(AImg: Pointer): Integer; cdecl;
var
  Img: TFPCustomImage;
begin
  Img := ImgOf(AImg);
  if Img = nil then
    Result := 0
  else
    Result := Img.Height;
end;

procedure pc_image_free(AImg: Pointer); cdecl;
var
  PC: TPcImage;
begin
  if AImg = nil then
    Exit;
  PC := TPcImage(AImg);
  if PC.Owned then
    PC.Img.Free;
  PC.Free;
end;

{ ---- 文档 ---- }

function pc_doc_load(APath, APassword: PAnsiChar; out ADoc: Pointer;
  out ANeedPassword: Integer; out AErr: PAnsiChar): Integer; cdecl;
var
  D: TPcDocument;
  E: string;
  Need: Boolean;
begin
  ADoc := nil;
  ANeedPassword := 0;
  AErr := nil;
  Result := 0;
  try
    if APath = nil then
    begin
      SetStr(AErr, '路径为空');
      Exit;
    end;
    D := TPcDocument.Create;
    try
      if not LoadDocumentEx(PcToStr(APath), PcToStr(APassword), D.Doc, E, Need) then
      begin
        if Need then
          ANeedPassword := 1;
        SetStr(AErr, E);
        D.Free;
        Exit;
      end;
    except
      D.Free;
      raise;
    end;
    ADoc := D;
    Result := 1;
  except
    on Ex: Exception do
    begin
      SetStr(AErr, Ex.Message);
      ADoc := nil;
    end;
  end;
end;

function pc_doc_page_count(ADoc: Pointer): Integer; cdecl;
var
  D: TPcDocument;
begin
  if ADoc = nil then
    Exit(0);
  D := TPcDocument(ADoc);
  if D.Doc = nil then
    Result := 0
  else
    Result := D.Doc.PageCount;
end;

function pc_doc_get_page(ADoc: Pointer; AIndex: Integer; out AImg: Pointer): Integer; cdecl;
var
  D: TPcDocument;
  Img: TFPCustomImage;
begin
  AImg := nil;
  Result := 0;
  if ADoc = nil then
    Exit;
  D := TPcDocument(ADoc);
  if (AIndex < 0) or (AIndex >= D.Doc.PageCount) then
    Exit;
  Img := D.Doc.Page[AIndex].Image;
  if Img = nil then
    Exit;
  AImg := TPcImage.Create(Img, False);  // 借用：像素归文档所有
  Result := 1;
end;

procedure pc_doc_free(ADoc: Pointer); cdecl;
begin
  if ADoc <> nil then
    TPcDocument(ADoc).Free;
end;

{ ---- 几何 ---- }

function pc_default_quad(AWidth, AHeight, AMargin: Integer; out AQuad: TPcQuad): Integer; cdecl;
begin
  AQuad := QuadToPc(DefaultQuad(AWidth, AHeight, AMargin));
  Result := 1;
end;

function pc_quad_skew_angle(APQuad: PPcQuad): Double; cdecl;
begin
  if APQuad = nil then
    Result := 0
  else
    Result := QuadSkewAngle(PcToQuad(APQuad^));
end;

{ ---- 校正 ---- }

function pc_detect_page_turn(AImg: Pointer; out AQuarterTurns: Integer): Integer; cdecl;
var
  Img: TFPCustomImage;
begin
  AQuarterTurns := 0;
  Result := 0;
  Img := ImgOf(AImg);
  if Img = nil then
    Exit;
  try
    if DetectPageTurn(Img, AQuarterTurns) then
      Result := 1;
  except
    Result := 0;
  end;
end;

function pc_estimate_skew(AImg: Pointer; out AAngleDeg: Double): Integer; cdecl;
var
  Img: TFPCustomImage;
begin
  AAngleDeg := 0;
  Result := 0;
  Img := ImgOf(AImg);
  if Img = nil then
    Exit;
  try
    if EstimateSkewAngle(Img, AAngleDeg) then
      Result := 1;
  except
    Result := 0;
  end;
end;

function pc_rotate90(AImg: Pointer; AQuarterTurns: Integer; out AOut: Pointer;
  out AErr: PAnsiChar): Integer; cdecl;
var
  Img: TFPCustomImage;
  Rot: TFPMemoryImage;
begin
  AOut := nil;
  AErr := nil;
  Result := 0;
  Img := ImgOf(AImg);
  if Img = nil then
  begin
    SetStr(AErr, '无效图像句柄');
    Exit;
  end;
  try
    Rot := RotateImage90(Img, AQuarterTurns);
    if Rot = nil then
    begin
      SetStr(AErr, '旋转角度无效');
      Exit;
    end;
    AOut := TPcImage.Create(Rot, True);
    Result := 1;
  except
    on Ex: Exception do
    begin
      SetStr(AErr, Ex.Message);
      AOut := nil;
    end;
  end;
end;

function pc_auto_detect_quad(AImg: Pointer; out AQuad: TPcQuad): Integer; cdecl;
var
  Img: TFPCustomImage;
  Q: TQuad;
begin
  FillChar(AQuad, SizeOf(AQuad), 0);
  Result := 0;
  Img := ImgOf(AImg);
  if Img = nil then
    Exit;
  try
    if AutoDetectQuad(Img, Q) then
    begin
      AQuad := QuadToPc(Q);
      Result := 1;
    end;
  except
    Result := 0;
  end;
end;

function pc_deskew(AImg: Pointer; AAngleDeg: Double; ASettings: PPcCorrectionSettings;
  out AOut: Pointer; out AErr: PAnsiChar): Integer; cdecl;
var
  Img, Res: TFPCustomImage;
begin
  AOut := nil;
  AErr := nil;
  Result := 0;
  Img := ImgOf(AImg);
  if Img = nil then
  begin
    SetStr(AErr, '无效图像句柄');
    Exit;
  end;
  try
    Res := DeskewImage(Img, AAngleDeg, PcToCorrection(ASettings));
    if Res = nil then
    begin
      SetStr(AErr, '旋转校直失败');
      Exit;
    end;
    AOut := TPcImage.Create(Res, True);
    Result := 1;
  except
    on Ex: Exception do
    begin
      SetStr(AErr, Ex.Message);
      AOut := nil;
    end;
  end;
end;

function pc_perspective(AImg: Pointer; APQuad: PPcQuad; ASettings: PPcCorrectionSettings;
  out AOut: Pointer; out AErr: PAnsiChar): Integer; cdecl;
var
  Img, Res: TFPCustomImage;
  Q: TQuad;
begin
  AOut := nil;
  AErr := nil;
  Result := 0;
  Img := ImgOf(AImg);
  if Img = nil then
  begin
    SetStr(AErr, '无效图像句柄');
    Exit;
  end;
  if APQuad = nil then
  begin
    SetStr(AErr, '缺少四角坐标');
    Exit;
  end;
  try
    Q := PcToQuad(APQuad^);
    Res := PerspectiveImage(Img, Q, PcToCorrection(ASettings));
    if Res = nil then
    begin
      SetStr(AErr, '透视拉正失败');
      Exit;
    end;
    AOut := TPcImage.Create(Res, True);
    Result := 1;
  except
    on Ex: Exception do
    begin
      SetStr(AErr, Ex.Message);
      AOut := nil;
    end;
  end;
end;

function pc_remove_background(AImg: Pointer; APQuad: PPcQuad;
  ASettings: PPcCorrectionSettings; out AOut: Pointer; out AErr: PAnsiChar): Integer; cdecl;
var
  Img, Res: TFPCustomImage;
  Q: TQuad;
  S: TCorrectionSettings;
begin
  AOut := nil;
  AErr := nil;
  Result := 0;
  Img := ImgOf(AImg);
  if Img = nil then
  begin
    SetStr(AErr, '无效图像句柄');
    Exit;
  end;
  try
    S := PcToCorrection(ASettings);
    if APQuad <> nil then
      Q := PcToQuad(APQuad^)
    else
      Q := DefaultQuad(Img.Width, Img.Height, 0);
    Res := RemoveBorderBackground(Img, Q, S);
    if Res = nil then
    begin
      SetStr(AErr, '去背景失败');
      Exit;
    end;
    AOut := TPcImage.Create(Res, True);
    Result := 1;
  except
    on Ex: Exception do
    begin
      SetStr(AErr, Ex.Message);
      AOut := nil;
    end;
  end;
end;

function pc_correct_image(AImg: Pointer; APQuad: PPcQuad; ASettings: PPcCorrectionSettings;
  out AOut: Pointer; out AOutQuad: TPcQuad; out AAngleDeg: Double;
  out AErr: PAnsiChar): Integer; cdecl;
var
  PC: TPcImage;
  S: TCorrectionSettings;
  Q: TQuad;
  ImgVar, Res: TFPCustomImage;
  Angle: Double;
begin
  AOut := nil;
  AErr := nil;
  FillChar(AOutQuad, SizeOf(AOutQuad), 0);
  AAngleDeg := 0;
  Result := 0;
  PC := TPcImage(AImg);
  if (PC = nil) or (PC.Img = nil) then
  begin
    SetStr(AErr, '无效图像句柄');
    Exit;
  end;
  try
    S := PcToCorrection(ASettings);
    if APQuad <> nil then
      Q := PcToQuad(APQuad^)
    else
      Q := DefaultQuad(PC.Img.Width, PC.Img.Height, 0);
    ImgVar := PC.Img;  // 若转正会改片段变量，不触碰 PC.Img
    Res := nil;
    try
      if not CorrectImage(ImgVar, Q, Angle, S, Res) or (Res = nil) then
      begin
        if ImgVar <> PC.Img then
          ImgVar.Free;
        SetStr(AErr, '校正失败');
        Exit;
      end;
    except
      if ImgVar <> PC.Img then
        ImgVar.Free;
      raise;
    end;
    if ImgVar <> PC.Img then
      ImgVar.Free;
    AOutQuad := QuadToPc(Q);
    AAngleDeg := Angle;
    AOut := TPcImage.Create(Res, True);
    Result := 1;
  except
    on Ex: Exception do
    begin
      SetStr(AErr, Ex.Message);
      AOut := nil;
    end;
  end;
end;

{ ---- 纸张展平 ---- }

function pc_dewarp_estimate(AImg: Pointer; out AModel: Pointer;
  out AErr: PAnsiChar): Integer; cdecl;
var
  Img: TFPCustomImage;
  M: TPcDewarpModel;
begin
  AModel := nil;
  AErr := nil;
  Result := 0;
  Img := ImgOf(AImg);
  if Img = nil then
  begin
    SetStr(AErr, '无效图像句柄');
    Exit;
  end;
  try
    M := TPcDewarpModel.Create;
    try
      if not EstimatePageCurvature(Img, M.Coeffs) then
      begin
        M.Free;
        SetStr(AErr, '未能检测到页面弯曲');
        Exit;
      end;
    except
      M.Free;
      raise;
    end;
    AModel := M;
    Result := 1;
  except
    on Ex: Exception do
    begin
      SetStr(AErr, Ex.Message);
      AModel := nil;
    end;
  end;
end;

function pc_dewarp_apply(AImg, AModel: Pointer; ASettings: PPcDewarpSettings;
  out AOut: Pointer; out AErr: PAnsiChar): Integer; cdecl;
var
  Img, Res: TFPCustomImage;
  M: TPcDewarpModel;
begin
  AOut := nil;
  AErr := nil;
  Result := 0;
  Img := ImgOf(AImg);
  if Img = nil then
  begin
    SetStr(AErr, '无效图像句柄');
    Exit;
  end;
  if AModel = nil then
  begin
    SetStr(AErr, '无效展平模型');
    Exit;
  end;
  try
    M := TPcDewarpModel(AModel);
    Res := DewarpImage(Img, M.Coeffs, PcToDewarp(ASettings));
    if Res = nil then
    begin
      SetStr(AErr, '展平失败');
      Exit;
    end;
    AOut := TPcImage.Create(Res, True);
    Result := 1;
  except
    on Ex: Exception do
    begin
      SetStr(AErr, Ex.Message);
      AOut := nil;
    end;
  end;
end;

procedure pc_dewarp_free(AModel: Pointer); cdecl;
begin
  if AModel <> nil then
    TPcDewarpModel(AModel).Free;
end;

{ ---- 导出 / 批处理 ---- }

function pc_export_image(AImg: Pointer; AOutPath: PAnsiChar;
  out AErr: PAnsiChar): Integer; cdecl;
var
  Img: TFPCustomImage;
  E: string;
begin
  AErr := nil;
  Result := 0;
  Img := ImgOf(AImg);
  if Img = nil then
  begin
    SetStr(AErr, '无效图像句柄');
    Exit;
  end;
  if AOutPath = nil then
  begin
    SetStr(AErr, '输出路径为空');
    Exit;
  end;
  try
    if not SaveImageAsFile(Img, PcToStr(AOutPath), E) then
    begin
      SetStr(AErr, E);
      Exit;
    end;
    Result := 1;
  except
    on Ex: Exception do
      SetStr(AErr, Ex.Message);
  end;
end;

function pc_export_pdf(AImgs: PPointer; ACount: Integer; AOutPath: PAnsiChar;
  ADpi: Double; out AErr: PAnsiChar): Integer; cdecl;
var
  Doc: TScanDocument;
  I: Integer;
  Page: TScanPage;
  PC: TPcImage;
  E: string;
begin
  AErr := nil;
  Result := 0;
  if (AImgs = nil) or (ACount <= 0) then
  begin
    SetStr(AErr, '没有可导出的页面');
    Exit;
  end;
  if AOutPath = nil then
  begin
    SetStr(AErr, '输出路径为空');
    Exit;
  end;
  Doc := TScanDocument.Create;
  try
    try
      for I := 0 to ACount - 1 do
      begin
        PC := TPcImage(AImgs[I]);
        if (PC = nil) or (PC.Img = nil) then
        begin
          SetStr(AErr, Format('第 %d 页图像句柄无效', [I + 1]));
          Exit;
        end;
        Page := TScanPage.Create;
        Page.Corrected := PC.Img;   // 借用，释放文档前摘除
        Doc.AddPage(Page);
      end;
      if not SaveDocumentAsPdf(Doc, PcToStr(AOutPath), E, ADpi) then
      begin
        SetStr(AErr, E);
        Exit;
      end;
      Result := 1;
    finally
      // 摘掉借用引用，避免文档释放调用方图像
      for I := 0 to Doc.PageCount - 1 do
        Doc[I].Corrected := nil;
    end;
  finally
    Doc.Free;
  end;
end;

function pc_batch_run(AOptions: PPcBatchOptions; ACallback: TPcProgressCallback;
  AUser: Pointer; out AErr: PAnsiChar): Integer; cdecl;
var
  Opts: TBatchOptions;
  Bridge: TPcBatchBridge;
  OnProg: TBatchProgressEvent;
  E: string;
begin
  AErr := nil;
  Result := 0;
  if AOptions = nil then
  begin
    SetStr(AErr, '批处理选项为空');
    Exit;
  end;
  try
    Opts.InputPath := PcToStr(AOptions^.InputPath);
    Opts.OutputDir := PcToStr(AOptions^.OutputDir);
    Opts.FilePrefix := PcToStr(AOptions^.FilePrefix);
    Opts.Settings := PcToCorrection(@AOptions^.Settings);
    Opts.EnableDewarp := AOptions^.EnableDewarp <> 0;
    Opts.MergeToPdf := AOptions^.MergeToPdf <> 0;
    Opts.ThreadCount := AOptions^.ThreadCount;
    Opts.DirectProgress := Assigned(ACallback);
    if Assigned(ACallback) then
    begin
      Bridge := TPcBatchBridge.Create;
      try
        Bridge.Cb := ACallback;
        Bridge.User := AUser;
        OnProg := @Bridge.OnProgress;
        if RunBatch(Opts, OnProg, E) then
          Result := 1
        else
          SetStr(AErr, E);
      finally
        Bridge.Free;
      end;
    end
    else if RunBatch(Opts, nil, E) then
      Result := 1
    else
      SetStr(AErr, E);
  except
    on Ex: Exception do
      SetStr(AErr, Ex.Message);
  end;
end;

{ ---- 内部：JSON 构造 ---- }

function OcrResultToJson(const ARes: TOcrResult; const AAn: TOcrAnalysis;
  const ATbl: TSimpleTable): string;
var
  Obj, WObj, AObj, TObj: TJSONObject;
  WArr, RArr, RowArr, RowsArr: TJSONArray;
  I, J: Integer;
begin
  Obj := TJSONObject.Create;
  try
    Obj.Add('ok', True);
    Obj.Add('text', ARes.Text);

    WArr := TJSONArray.Create;
    Obj.Add('words', WArr);
    for I := 0 to High(ARes.Words) do
    begin
      WObj := TJSONObject.Create;
      WObj.Add('text', ARes.Words[I].Text);
      WObj.Add('left', ARes.Words[I].Left);
      WObj.Add('top', ARes.Words[I].Top);
      WObj.Add('width', ARes.Words[I].Width);
      WObj.Add('height', ARes.Words[I].Height);
      WObj.Add('conf', ARes.Words[I].Conf);
      WObj.Add('line', ARes.Words[I].LineKey);
      WArr.Add(WObj);
    end;

    AObj := TJSONObject.Create;
    Obj.Add('analysis', AObj);
    AObj.Add('docType', AAn.DocType);
    AObj.Add('category', AAn.Category);
    AObj.Add('contractNo', AAn.ContractNo);
    AObj.Add('title', AAn.Title);
    AObj.Add('summary', AAn.Summary);

    TObj := TJSONObject.Create;
    Obj.Add('table', TObj);
    TObj.Add('colCount', ATbl.ColCount);
    RowsArr := TJSONArray.Create;
    TObj.Add('rows', RowsArr);
    for I := 0 to High(ATbl.Rows) do
    begin
      RowArr := TJSONArray.Create;
      for J := 0 to High(ATbl.Rows[I]) do
        RowArr.Add(ATbl.Rows[I][J]);
      RowsArr.Add(RowArr);
    end;

    Result := Obj.AsJSON;
  finally
    Obj.Free;
  end;
end;

function AnalysisToJson(const AAn: TOcrAnalysis): string;
var
  Obj: TJSONObject;
begin
  Obj := TJSONObject.Create;
  try
    Obj.Add('docType', AAn.DocType);
    Obj.Add('category', AAn.Category);
    Obj.Add('contractNo', AAn.ContractNo);
    Obj.Add('title', AAn.Title);
    Obj.Add('summary', AAn.Summary);
    Result := Obj.AsJSON;
  finally
    Obj.Free;
  end;
end;

function ArchiveEntryToJson(const E: TArchiveDoc): string;
var
  Obj: TJSONObject;
begin
  Obj := TJSONObject.Create;
  try
    Obj.Add('id', E.Id);
    Obj.Add('title', E.Title);
    Obj.Add('category', E.Category);
    Obj.Add('file', E.RelFile);
    Obj.Add('thumb', E.RelThumb);
    Obj.Add('source', E.SourceName);
    Obj.Add('pageCount', E.PageCount);
    Obj.Add('version', E.Version);
    Obj.Add('savedDate', E.SavedDate);
    Obj.Add('archivedAt', FormatDateTime('yyyy-mm-dd hh:nn:ss', E.ArchivedAt));
    Result := Obj.AsJSON;
  finally
    Obj.Free;
  end;
end;

function ArchiveDocsToJson(const ADocs: TArchiveDocArray): string;
var
  Arr: TJSONArray;
  Item: TJSONData;
  I: Integer;
begin
  Arr := TJSONArray.Create;
  try
    for I := 0 to High(ADocs) do
    begin
      Item := GetJSON(ArchiveEntryToJson(ADocs[I]), True);
      if Item <> nil then
        Arr.Add(Item);
    end;
    Result := Arr.AsJSON;
  finally
    Arr.Free;
  end;
end;

function StringsToJson(const AStrings: TStringArray): string;
var
  Arr: TJSONArray;
  I: Integer;
begin
  Arr := TJSONArray.Create;
  try
    for I := 0 to High(AStrings) do
      Arr.Add(AStrings[I]);
    Result := Arr.AsJSON;
  finally
    Arr.Free;
  end;
end;

function JsonToTable(const AJson: string; out ATable: TSimpleTable): Boolean;
var
  Data, Tbl, Rows: TJSONData;
  O: TJSONObject;
  Arr, RowArr: TJSONArray;
  I, J: Integer;
begin
  Result := False;
  ATable.ColCount := 0;
  SetLength(ATable.Rows, 0);
  try
    Data := GetJSON(AJson, True);
  except
    Exit;
  end;
  if Data = nil then
    Exit;
  try
    if not (Data is TJSONObject) then
      Exit;
    Tbl := TJSONObject(Data).Find('table');
    if not (Tbl is TJSONObject) then
      Exit;
    O := TJSONObject(Tbl);
    if O.Find('colCount') <> nil then
      ATable.ColCount := O.Find('colCount').AsInteger;
    Rows := O.Find('rows');
    if not (Rows is TJSONArray) then
      Exit;
    Arr := TJSONArray(Rows);
    SetLength(ATable.Rows, Arr.Count);
    for I := 0 to Arr.Count - 1 do
    begin
      if not (Arr[I] is TJSONArray) then
        Exit;
      RowArr := TJSONArray(Arr[I]);
      SetLength(ATable.Rows[I], RowArr.Count);
      for J := 0 to RowArr.Count - 1 do
        ATable.Rows[I][J] := RowArr[J].AsString;
    end;
    Result := True;
  finally
    Data.Free;
  end;
end;

{ ---- OCR ---- }

function pc_ocr_find(out AExe, ATessData: PAnsiChar; out AErr: PAnsiChar): Integer; cdecl;
var
  E, T: string;
begin
  AExe := nil;
  ATessData := nil;
  AErr := nil;
  Result := 0;
  try
    if FindTesseract(E, T) then
    begin
      SetStr(AExe, E);
      SetStr(ATessData, T);
      Result := 1;
    end
    else
      SetStr(AErr, '未找到 OCR 引擎 tesseract（请把 tesseract.exe 放到程序目录或 tessdata 一并提供）');
  except
    on Ex: Exception do
      SetStr(AErr, Ex.Message);
  end;
end;

procedure pc_ocr_set_search_dir(ADir: PAnsiChar); cdecl;
begin
  SetTesseractSearchDir(PcToStr(ADir));
end;

function pc_ocr_image(AImg: Pointer; APsm: PAnsiChar; out AJson: PAnsiChar;
  out AErr: PAnsiChar): Integer; cdecl;
var
  Img: TFPCustomImage;
  Res: TOcrResult;
  An: TOcrAnalysis;
  Tbl: TSimpleTable;
  Psm: string;
  Ok: Boolean;
begin
  AJson := nil;
  AErr := nil;
  Result := 0;
  Img := ImgOf(AImg);
  if Img = nil then
  begin
    SetStr(AErr, '无效图像句柄');
    Exit;
  end;
  try
    Psm := Trim(PcToStr(APsm));
    if (Psm = '') or SameText(Psm, 'auto') then
      Ok := OcrImage(Img, Res)
    else
      Ok := OcrImagePsm(Img, Psm, Res);
    if not Ok then
    begin
      if Res.Error <> '' then
        SetStr(AErr, Res.Error)
      else
        SetStr(AErr, 'OCR 识别失败');
      Exit;
    end;
    An := AnalyzeOcrText(Res.Text);
    Tbl := BuildTable(Res.Words);
    SetStr(AJson, OcrResultToJson(Res, An, Tbl));
    Result := 1;
  except
    on Ex: Exception do
    begin
      SetStr(AErr, Ex.Message);
      AJson := nil;
    end;
  end;
end;

function pc_ocr_analyze(AText: PAnsiChar; out AJson: PAnsiChar): Integer; cdecl;
begin
  AJson := nil;
  Result := 0;
  try
    SetStr(AJson, AnalysisToJson(AnalyzeOcrText(PcToStr(AText))));
    Result := 1;
  except
    Result := 0;
  end;
end;

function pc_table_export(AOcrJson: PAnsiChar; AOutPath, ATitle: PAnsiChar;
  AFormat: Integer; out AErr: PAnsiChar): Integer; cdecl;
var
  Tbl: TSimpleTable;
  E: string;
begin
  AErr := nil;
  Result := 0;
  if AOcrJson = nil then
  begin
    SetStr(AErr, 'OCR 结果 JSON 为空');
    Exit;
  end;
  if AOutPath = nil then
  begin
    SetStr(AErr, '输出路径为空');
    Exit;
  end;
  try
    if not JsonToTable(PcToStr(AOcrJson), Tbl) then
    begin
      SetStr(AErr, 'OCR 结果 JSON 中没有可导出的表格');
      Exit;
    end;
    if AFormat = 1 then
    begin
      if ExportTableDocx(Tbl, PcToStr(AOutPath), PcToStr(ATitle), E) then
        Result := 1
      else
        SetStr(AErr, E);
    end
    else if AFormat = 0 then
    begin
      if ExportTableXlsx(Tbl, PcToStr(AOutPath), PcToStr(ATitle), E) then
        Result := 1
      else
        SetStr(AErr, E);
    end
    else
      SetStr(AErr, '未知导出格式（0=xlsx 1=docx）');
  except
    on Ex: Exception do
      SetStr(AErr, Ex.Message);
  end;
end;

{ ---- 归档 ---- }

function pc_archive_default_root(out ARoot: PAnsiChar): Integer; cdecl;
begin
  ARoot := nil;
  Result := 0;
  try
    SetStr(ARoot, DefaultArchiveRoot);
    Result := 1;
  except
    Result := 0;
  end;
end;

function pc_archive_categories(ARoot: PAnsiChar; out AJson: PAnsiChar;
  out AErr: PAnsiChar): Integer; cdecl;
begin
  AJson := nil;
  AErr := nil;
  Result := 0;
  try
    SetStr(AJson, StringsToJson(ListCategories(PcToStr(ARoot))));
    Result := 1;
  except
    on Ex: Exception do
    begin
      SetStr(AErr, Ex.Message);
      AJson := nil;
    end;
  end;
end;

function pc_archive_suggest(ARoot, ANameOrPath: PAnsiChar; out ACategory: PAnsiChar;
  out AErr: PAnsiChar): Integer; cdecl;
begin
  ACategory := nil;
  AErr := nil;
  Result := 0;
  try
    SetStr(ACategory, SuggestCategory(PcToStr(ANameOrPath),
      ListCategories(PcToStr(ARoot))));
    Result := 1;
  except
    on Ex: Exception do
    begin
      SetStr(AErr, Ex.Message);
      ACategory := nil;
    end;
  end;
end;

function pc_archive_list(ARoot: PAnsiChar; out AJson: PAnsiChar;
  out AErr: PAnsiChar): Integer; cdecl;
begin
  AJson := nil;
  AErr := nil;
  Result := 0;
  try
    SetStr(AJson, ArchiveDocsToJson(LoadArchiveDocs(PcToStr(ARoot))));
    Result := 1;
  except
    on Ex: Exception do
    begin
      SetStr(AErr, Ex.Message);
      AJson := nil;
    end;
  end;
end;

function pc_archive_add(ARoot, ATitle, ACategory, ASourceName: PAnsiChar;
  AImgs: PPointer; ACount: Integer; out AJson: PAnsiChar;
  out AErr: PAnsiChar): Integer; cdecl;
var
  Doc: TScanDocument;
  Page: TScanPage;
  PC: TPcImage;
  I: Integer;
  E: string;
  Entry: TArchiveDoc;
  Ok: Boolean;
begin
  AJson := nil;
  AErr := nil;
  Result := 0;
  if (AImgs = nil) or (ACount <= 0) then
  begin
    SetStr(AErr, '没有可归档的页面');
    Exit;
  end;
  Doc := TScanDocument.Create;
  try
    Ok := False;
    try
      for I := 0 to ACount - 1 do
      begin
        PC := TPcImage(AImgs[I]);
        if (PC = nil) or (PC.Img = nil) then
        begin
          SetStr(AErr, Format('第 %d 页图像句柄无效', [I + 1]));
          Exit;
        end;
        Page := TScanPage.Create;
        Page.Corrected := PC.Img;  // 借用，释放文档前摘除
        Doc.AddPage(Page);
      end;
      Ok := AddArchiveDoc(PcToStr(ARoot), PcToStr(ATitle), PcToStr(ACategory),
        PcToStr(ASourceName), Doc, Entry, E);
      if not Ok then
        SetStr(AErr, E);
    finally
      for I := 0 to Doc.PageCount - 1 do
        Doc[I].Corrected := nil;
    end;
    if Ok then
    begin
      SetStr(AJson, ArchiveEntryToJson(Entry));
      Result := 1;
    end;
  except
    on Ex: Exception do
    begin
      SetStr(AErr, Ex.Message);
      AJson := nil;
    end;
  end;
  Doc.Free;
end;

function FindArchiveDocById(const AId: string; out AEntry: TArchiveDoc;
  const ADocs: TArchiveDocArray): Boolean;
var
  I: Integer;
begin
  Result := False;
  for I := 0 to High(ADocs) do
    if ADocs[I].Id = AId then
    begin
      AEntry := ADocs[I];
      Result := True;
      Exit;
    end;
end;

function pc_archive_delete(ARoot, AId: PAnsiChar; out AErr: PAnsiChar): Integer; cdecl;
var
  Root: string;
  Docs: TArchiveDocArray;
  Entry: TArchiveDoc;
  E: string;
begin
  AErr := nil;
  Result := 0;
  try
    Root := PcToStr(ARoot);
    Docs := LoadArchiveDocs(Root);
    if not FindArchiveDocById(PcToStr(AId), Entry, Docs) then
    begin
      SetStr(AErr, '未找到该归档条目');
      Exit;
    end;
    if not DeleteArchiveDoc(Root, Entry, E) then
    begin
      SetStr(AErr, E);
      Exit;
    end;
    Result := 1;
  except
    on Ex: Exception do
      SetStr(AErr, Ex.Message);
  end;
end;

function pc_archive_move(ARoot, AId, ANewCategory: PAnsiChar; out AJson: PAnsiChar;
  out AErr: PAnsiChar): Integer; cdecl;
var
  Root: string;
  Docs: TArchiveDocArray;
  Entry, NewEntry: TArchiveDoc;
  E: string;
begin
  AJson := nil;
  AErr := nil;
  Result := 0;
  try
    Root := PcToStr(ARoot);
    Docs := LoadArchiveDocs(Root);
    if not FindArchiveDocById(PcToStr(AId), Entry, Docs) then
    begin
      SetStr(AErr, '未找到该归档条目');
      Exit;
    end;
    if not MoveArchiveDoc(Root, Entry, PcToStr(ANewCategory), NewEntry, E) then
    begin
      SetStr(AErr, E);
      Exit;
    end;
    SetStr(AJson, ArchiveEntryToJson(NewEntry));
    Result := 1;
  except
    on Ex: Exception do
    begin
      SetStr(AErr, Ex.Message);
      AJson := nil;
    end;
  end;
end;

function pc_make_thumbnail(AImg: Pointer; AMaxW, AMaxH: Integer; out AOut: Pointer;
  out AErr: PAnsiChar): Integer; cdecl;
var
  Img: TFPCustomImage;
  Thumb: TFPMemoryImage;
begin
  AOut := nil;
  AErr := nil;
  Result := 0;
  Img := ImgOf(AImg);
  if Img = nil then
  begin
    SetStr(AErr, '无效图像句柄');
    Exit;
  end;
  if (AMaxW <= 0) or (AMaxH <= 0) then
  begin
    SetStr(AErr, '缩略图尺寸无效');
    Exit;
  end;
  try
    Thumb := MakeThumbnail(Img, AMaxW, AMaxH);
    if Thumb = nil then
    begin
      SetStr(AErr, '生成缩略图失败');
      Exit;
    end;
    AOut := TPcImage.Create(Thumb, True);
    Result := 1;
  except
    on Ex: Exception do
    begin
      SetStr(AErr, Ex.Message);
      AOut := nil;
    end;
  end;
end;

{ ---- 印章 / 骑缝章 / 签字 ---- }

function PcToStampOptions(AP: PPcStampOptions): TStampOptions;
begin
  if AP = nil then
    Exit(DefaultStampOptions(skSeal));
  Result.ImagePath := PcToStr(AP^.ImagePath);
  Result.SizeMM := AP^.SizeMM;
  Result.RotationDeg := AP^.RotationDeg;
  Result.OpacityPct := AP^.OpacityPct;
  Result.WhiteTransparent := AP^.WhiteTransparent <> 0;
  Result.RandomJitter := AP^.RandomJitter <> 0;
  if (AP^.PageMode < Ord(Low(TSealPageMode))) or (AP^.PageMode > Ord(High(TSealPageMode))) then
    Result.PageMode := spmAll
  else
    Result.PageMode := TSealPageMode(AP^.PageMode);
  Result.CenterX := AP^.CenterX;
  Result.CenterY := AP^.CenterY;
  Result.PageRange := PcToStr(AP^.PageRange);
  if (AP^.RideMode < Ord(Low(TSealRideMode))) or (AP^.RideMode > Ord(High(TSealRideMode))) then
    Result.RideMode := srmNone
  else
    Result.RideMode := TSealRideMode(AP^.RideMode);
  if (AP^.RideEdge < Ord(Low(TSealEdge))) or (AP^.RideEdge > Ord(High(TSealEdge))) then
    Result.RideEdge := seRight
  else
    Result.RideEdge := TSealEdge(AP^.RideEdge);
  Result.RidePosPct := AP^.RidePosPct;
  Result.MaxSplits := AP^.MaxSplits;
  Result.SignDateEnabled := AP^.SignDateEnabled <> 0;
  Result.SignDateText := PcToStr(AP^.SignDateText);
end;

procedure PcFromStampOptions(const AOpts: TStampOptions; out AOut: TPcStampOptions);
begin
  FillChar(AOut, SizeOf(AOut), 0);
  AOut.SizeMM := AOpts.SizeMM;
  AOut.RotationDeg := AOpts.RotationDeg;
  AOut.OpacityPct := AOpts.OpacityPct;
  if AOpts.WhiteTransparent then AOut.WhiteTransparent := 1;
  if AOpts.RandomJitter then AOut.RandomJitter := 1;
  AOut.PageMode := Ord(AOpts.PageMode);
  AOut.CenterX := AOpts.CenterX;
  AOut.CenterY := AOpts.CenterY;
  AOut.RideMode := Ord(AOpts.RideMode);
  AOut.RideEdge := Ord(AOpts.RideEdge);
  AOut.RidePosPct := AOpts.RidePosPct;
  AOut.MaxSplits := AOpts.MaxSplits;
  if AOpts.SignDateEnabled then AOut.SignDateEnabled := 1;
end;

procedure pc_stamp_default_options(AKind: Integer; out AOpts: TPcStampOptions); cdecl;
var
  K: TStampKind;
begin
  if AKind = Ord(skSign) then
    K := skSign
  else
    K := skSeal;
  PcFromStampOptions(DefaultStampOptions(K), AOpts);
end;

function pc_stamp_load_master(AImagePath: PAnsiChar; AWhiteTransparent: Integer;
  out AMaster: Pointer; out AErr: PAnsiChar): Integer; cdecl;
var
  M: TPcStampMaster;
  Raster: TStampRaster;
  E: string;
begin
  AMaster := nil;
  AErr := nil;
  Result := 0;
  if AImagePath = nil then
  begin
    SetStr(AErr, '印章图片路径为空');
    Exit;
  end;
  try
    Raster := nil;
    if not LoadStampMaster(PcToStr(AImagePath), AWhiteTransparent <> 0, Raster, E) then
    begin
      SetStr(AErr, E);
      Exit;
    end;
    M := TPcStampMaster.Create;
    M.Master := Raster;
    AMaster := M;
    Result := 1;
  except
    on Ex: Exception do
    begin
      SetStr(AErr, Ex.Message);
      AMaster := nil;
    end;
  end;
end;

procedure pc_stamp_free_master(AMaster: Pointer); cdecl;
begin
  if AMaster <> nil then
    TPcStampMaster(AMaster).Free;
end;

function pc_stamp_page_has(APageIndex, APageTotal: Integer; AOpts: PPcStampOptions): Integer; cdecl;
begin
  Result := 0;
  try
    if PageHasStamp(APageIndex, APageTotal, PcToStampOptions(AOpts)) then
      Result := 1;
  except
    Result := 0;
  end;
end;

function pc_stamp_render_page(AImg: Pointer; APageIndex, APageTotal: Integer;
  AMaster: Pointer; AOpts: PPcStampOptions; out AOut: Pointer;
  out AErr: PAnsiChar): Integer; cdecl;
var
  Img: TFPCustomImage;
  M: TPcStampMaster;
  Opts: TStampOptions;
  Res: TFPMemoryImage;
begin
  AOut := nil;
  AErr := nil;
  Result := 0;
  Img := ImgOf(AImg);
  if Img = nil then
  begin
    SetStr(AErr, '无效图像句柄');
    Exit;
  end;
  if (AMaster = nil) or (TPcStampMaster(AMaster).Master = nil) then
  begin
    SetStr(AErr, '无效印章母版');
    Exit;
  end;
  try
    M := TPcStampMaster(AMaster);
    Opts := PcToStampOptions(AOpts);
    Res := nil;
    try
      if not RenderPageWithStamp(Img, APageIndex, APageTotal, M.Master, Opts, Res) then
      begin
        AOut := nil;   // 该页无需盖章
        Result := 1;
        Exit;
      end;
    except
      Res.Free;
      raise;
    end;
    AOut := TPcImage.Create(Res, True);
    Result := 1;
  except
    on Ex: Exception do
    begin
      SetStr(AErr, Ex.Message);
      AOut := nil;
    end;
  end;
end;

function pc_text_render_available: Integer; cdecl;
begin
  if CoreDrawAvailable then
    Result := 1
  else
    Result := 0;
end;

function pc_text_mark(AImg: Pointer; AText: PAnsiChar; AFontSize, APosIdx,
  AColorIdx: Integer; out AOut: Pointer; out AErr: PAnsiChar): Integer; cdecl;
var
  Img: TFPCustomImage;
  Res: TFPMemoryImage;
  E: string;
begin
  AOut := nil;
  AErr := nil;
  Result := 0;
  Img := ImgOf(AImg);
  if Img = nil then
  begin
    SetStr(AErr, '无效图像句柄');
    Exit;
  end;
  try
    Res := nil;
    if not CoreAddTextMark(Img, PcToStr(AText), AFontSize, APosIdx, AColorIdx,
      Res, E) then
    begin
      SetStr(AErr, E);
      Exit;
    end;
    AOut := TPcImage.Create(Res, True);
    Result := 1;
  except
    on Ex: Exception do
    begin
      SetStr(AErr, Ex.Message);
      AOut := nil;
    end;
  end;
end;

function pc_text_mark_at(AImg: Pointer; AText: PAnsiChar; AFontSize,
  AAnchorX, AAnchorY, AColorIdx: Integer; out AOut: Pointer;
  out AErr: PAnsiChar): Integer; cdecl;
var
  Img: TFPCustomImage;
  Res: TFPMemoryImage;
  E: string;
begin
  AOut := nil;
  AErr := nil;
  Result := 0;
  Img := ImgOf(AImg);
  if Img = nil then
  begin
    SetStr(AErr, '无效图像句柄');
    Exit;
  end;
  try
    Res := nil;
    if not CoreAddTextMarkAt(Img, PcToStr(AText), AFontSize, AAnchorX, AAnchorY,
      AColorIdx, Res, E) then
    begin
      SetStr(AErr, E);
      Exit;
    end;
    AOut := TPcImage.Create(Res, True);
    Result := 1;
  except
    on Ex: Exception do
    begin
      SetStr(AErr, Ex.Message);
      AOut := nil;
    end;
  end;
end;

function pc_seal_mark(AImg: Pointer; AOrgName, ASealText: PAnsiChar;
  ARadiusPct, APosIdx: Integer; out AOut: Pointer; out AErr: PAnsiChar): Integer; cdecl;
var
  Img: TFPCustomImage;
  Res: TFPMemoryImage;
  E: string;
begin
  AOut := nil;
  AErr := nil;
  Result := 0;
  Img := ImgOf(AImg);
  if Img = nil then
  begin
    SetStr(AErr, '无效图像句柄');
    Exit;
  end;
  try
    Res := nil;
    if not CoreAddSealMark(Img, PcToStr(AOrgName), PcToStr(ASealText),
      ARadiusPct, APosIdx, Res, E) then
    begin
      SetStr(AErr, E);
      Exit;
    end;
    AOut := TPcImage.Create(Res, True);
    Result := 1;
  except
    on Ex: Exception do
    begin
      SetStr(AErr, Ex.Message);
      AOut := nil;
    end;
  end;
end;

function pc_text_seal_png(AOrgName, ASealText, AOutFile: PAnsiChar;
  out AErr: PAnsiChar): Integer; cdecl;
var
  E: string;
begin
  AErr := nil;
  Result := 0;
  try
    if CoreGenerateTextSealPng(PcToStr(AOrgName), PcToStr(ASealText),
      PcToStr(AOutFile), E) then
      Result := 1
    else
      SetStr(AErr, E);
  except
    on Ex: Exception do
    begin
      SetStr(AErr, Ex.Message);
      Result := 0;
    end;
  end;
end;

function pc_stamp_compose_date(AMaster: Pointer; ADateText: PAnsiChar;
  out AOutMaster: Pointer; out AErr: PAnsiChar): Integer; cdecl;
var
  Res: TStampRaster;
  OutObj: TPcStampMaster;
begin
  AOutMaster := nil;
  AErr := nil;
  Result := 0;
  if (AMaster = nil) or (TPcStampMaster(AMaster).Master = nil) then
  begin
    SetStr(AErr, '无效印章母版');
    Exit;
  end;
  try
    Res := ComposeSignatureDateCore(TPcStampMaster(AMaster).Master, PcToStr(ADateText));
    if Res = nil then
    begin
      SetStr(AErr, '合成签字日期失败（日期为空、母版无效或平台不支持文字渲染）');
      Exit;
    end;
    OutObj := TPcStampMaster.Create;
    OutObj.Master := Res;
    AOutMaster := OutObj;
    Result := 1;
  except
    on Ex: Exception do
    begin
      SetStr(AErr, Ex.Message);
      AOutMaster := nil;
    end;
  end;
end;

function pc_invoice_build_pdf(AFiles: PPAnsiChar; AFileCount, AMode,
  APerPage: Integer; AOutPdf: PAnsiChar; out AErr: PAnsiChar): Integer; cdecl;
var
  Files: array of string;
  P: PPAnsiChar;
  I: Integer;
  E: string;
begin
  AErr := nil;
  Result := 0;
  if (AFiles = nil) or (AFileCount <= 0) then
  begin
    SetStr(AErr, '发票文件列表为空');
    Exit;
  end;
  try
    SetLength(Files, AFileCount);
    P := AFiles;
    for I := 0 to AFileCount - 1 do
    begin
      Files[I] := PcToStr(P^);
      Inc(P);
    end;
    if BuildInvoicePdfCore(Files, AMode, APerPage, PcToStr(AOutPdf), E) then
      Result := 1
    else
      SetStr(AErr, E);
  except
    on Ex: Exception do
    begin
      SetStr(AErr, Ex.Message);
      Result := 0;
    end;
  end;
end;

{ ---- 图形/划线标注 ---- }

function ApplyMarkOut(AImg: Pointer; const AMark: TCoreMark;
  out AOut: Pointer; out AErr: PAnsiChar): Integer;
var
  Img: TFPCustomImage;
  Res: TFPMemoryImage;
  Marks: TCoreMarkArray;
  E: string;
begin
  AOut := nil;
  AErr := nil;
  Result := 0;
  Img := ImgOf(AImg);
  if Img = nil then
  begin
    SetStr(AErr, '无效图像句柄');
    Exit;
  end;
  try
    SetLength(Marks, 1);
    Marks[0] := AMark;
    Res := nil;
    if not CoreApplyMarks(Img, Marks, Res, E) then
    begin
      SetStr(AErr, E);
      Exit;
    end;
    AOut := TPcImage.Create(Res, True);
    Result := 1;
  except
    on Ex: Exception do
    begin
      SetStr(AErr, Ex.Message);
      AOut := nil;
    end;
  end;
end;

function pc_mark_line(AImg: Pointer; AX1, AY1, AX2, AY2, ALineWidth, AColorIdx,
  AArrow: Integer; out AOut: Pointer; out AErr: PAnsiChar): Integer; cdecl;
var
  M: TCoreMark;
begin
  if AArrow <> 0 then
    M.Kind := cmkArrow
  else
    M.Kind := cmkLine;
  M.X1 := AX1;
  M.Y1 := AY1;
  M.X2 := AX2;
  M.Y2 := AY2;
  M.Text := '';
  M.FontSize := 0;
  M.LineWidth := ALineWidth;
  CoreColorFromIdx(AColorIdx, M.Red, M.Green, M.Blue);
  SetLength(M.Points, 0);
  Result := ApplyMarkOut(AImg, M, AOut, AErr);
end;

function pc_mark_rect(AImg: Pointer; AX1, AY1, AX2, AY2, ALineWidth,
  AColorIdx: Integer; out AOut: Pointer; out AErr: PAnsiChar): Integer; cdecl;
var
  M: TCoreMark;
begin
  M.Kind := cmkRect;
  M.X1 := AX1;
  M.Y1 := AY1;
  M.X2 := AX2;
  M.Y2 := AY2;
  M.Text := '';
  M.FontSize := 0;
  M.LineWidth := ALineWidth;
  CoreColorFromIdx(AColorIdx, M.Red, M.Green, M.Blue);
  SetLength(M.Points, 0);
  Result := ApplyMarkOut(AImg, M, AOut, AErr);
end;

function pc_mark_ellipse(AImg: Pointer; AX1, AY1, AX2, AY2, ALineWidth,
  AColorIdx: Integer; out AOut: Pointer; out AErr: PAnsiChar): Integer; cdecl;
var
  M: TCoreMark;
begin
  M.Kind := cmkEllipse;
  M.X1 := AX1;
  M.Y1 := AY1;
  M.X2 := AX2;
  M.Y2 := AY2;
  M.Text := '';
  M.FontSize := 0;
  M.LineWidth := ALineWidth;
  CoreColorFromIdx(AColorIdx, M.Red, M.Green, M.Blue);
  SetLength(M.Points, 0);
  Result := ApplyMarkOut(AImg, M, AOut, AErr);
end;

function pc_mark_freehand(AImg: Pointer; APoints: PPcPoint; APointCount,
  ALineWidth, AColorIdx: Integer; out AOut: Pointer; out AErr: PAnsiChar): Integer; cdecl;
var
  M: TCoreMark;
  I: Integer;
  P: PPcPoint;
begin
  if (APoints = nil) or (APointCount < 2) then
  begin
    AOut := nil;
    SetStr(AErr, '自由线至少需要 2 个点');
    Result := 0;
    Exit;
  end;
  M.Kind := cmkFree;
  M.X1 := 0;
  M.Y1 := 0;
  M.X2 := 0;
  M.Y2 := 0;
  M.Text := '';
  M.FontSize := 0;
  M.LineWidth := ALineWidth;
  CoreColorFromIdx(AColorIdx, M.Red, M.Green, M.Blue);
  SetLength(M.Points, APointCount);
  P := APoints;
  for I := 0 to APointCount - 1 do
  begin
    M.Points[I].X := P^.X;
    M.Points[I].Y := P^.Y;
    Inc(P);
  end;
  M.X1 := M.Points[0].X;
  M.Y1 := M.Points[0].Y;
  M.X2 := M.Points[APointCount - 1].X;
  M.Y2 := M.Points[APointCount - 1].Y;
  Result := ApplyMarkOut(AImg, M, AOut, AErr);
end;

function pc_sponsor_qr(out AImg: Pointer; out AErr: PAnsiChar): Integer; cdecl;
var
  Img: TFPCustomImage;
begin
  AImg := nil;
  AErr := nil;
  Result := 0;
  try
    Img := nil;
    if not LoadSponsorQr(Img) or (Img = nil) then
    begin
      SetStr(AErr, '无法加载赞助二维码');
      Exit;
    end;
    AImg := TPcImage.Create(Img, True);
    Result := 1;
  except
    on Ex: Exception do
    begin
      SetStr(AErr, Ex.Message);
      AImg := nil;
    end;
  end;
end;

function pc_remove_shadow(AImg: Pointer; AStrength: Integer;
  out AOut: Pointer; out AErr: PAnsiChar): Integer; cdecl;
var
  Img: TFPCustomImage;
begin
  AOut := nil;
  AErr := nil;
  Result := 0;
  Img := ImgOf(AImg);
  if Img = nil then
  begin
    SetStr(AErr, '无效图像句柄');
    Exit;
  end;
  try
    AOut := TPcImage.Create(RemoveShadow(Img, AStrength), True);
    Result := 1;
  except
    on Ex: Exception do
    begin
      SetStr(AErr, Ex.Message);
      AOut := nil;
    end;
  end;
end;

function pc_enhance_filter(AImg: Pointer; AFilter, AShadowStrength: Integer;
  out AOut: Pointer; out AErr: PAnsiChar): Integer; cdecl;
var
  Img: TFPCustomImage;
  Kind: TEnhanceFilter;
begin
  AOut := nil;
  AErr := nil;
  Result := 0;
  Img := ImgOf(AImg);
  if Img = nil then
  begin
    SetStr(AErr, '无效图像句柄');
    Exit;
  end;
  if (AFilter < PC_ENHANCE_ORIGINAL) or (AFilter > PC_ENHANCE_MONO) then
  begin
    SetStr(AErr, '滤镜类型无效');
    Exit;
  end;
  Kind := TEnhanceFilter(AFilter);
  try
    AOut := TPcImage.Create(ApplyEnhanceFilter(Img, Kind, AShadowStrength), True);
    Result := 1;
  except
    on Ex: Exception do
    begin
      SetStr(AErr, Ex.Message);
      AOut := nil;
    end;
  end;
end;

initialization
  SetMultiByteConversionCodePage(CP_UTF8);
  SetMultiByteRTLFileSystemCodePage(CP_UTF8);

end.
