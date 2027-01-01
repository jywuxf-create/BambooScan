unit uMainForm;

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, Forms, Controls, Graphics, Dialogs, StdCtrls, ExtCtrls,
  ComCtrls, Menus, fpimage, Math, uGeometry, uPageModel, uLoaders,
  uCorrector, uDewarp, uBatch, uExporter, uArchive, uPhoneServer, uCamera,
  uOCR, uDocEdit, uSettings, uSeal, uSealCore, uFlatButton, uEnhance;

type
  TViewPage = (pvHome, pvWork);

  { 图标按钮：ilTop 圆角图标块+居中文字 / ilTile 图标格 / ilPill 胶囊 / ilNav 横向导航与操作按钮 }
  TIconKind = (ikHome, ikWork, ikPrint, ikPhone, ikBatch, ikImport, ikArchive,
    ikSettings, ikOCR, ikText, ikShape, ikSeal, ikSign, ikScan, ikAutoFix,
    ikDetect, ikStraighten, ikPerspective, ikDewarp, ikRot90, ikRot180,
    ikCompare, ikReset, ikBg, ikPdf, ikImage, ikExport, ikEdit);
  TIconLayout = (ilTop, ilTile, ilPill, ilNav);

  TIconButton = class(TPaintBox)
  private
    FIcon: TIconKind;
    FCaption: string;
    FActive: Boolean;
    FHover: Boolean;
    FLayout: TIconLayout;
    FBackColor: TColor;
    FTileColor: TColor;
    FIconColor: TColor;
    FHotTileColor: TColor;
    FActiveTileColor: TColor;
    FActiveIconColor: TColor;
    FOutline: Boolean;
    procedure SetCaption(const AValue: string);
    procedure SetActive(AValue: Boolean);
    procedure DoPaint(Sender: TObject);
    procedure DoMouseEnter(Sender: TObject);
    procedure DoMouseLeave(Sender: TObject);
    procedure DrawGlyph(C: TCanvas; R: TRect; AColor: TColor; AThick: Integer);
    procedure DrawGlyphGdi(C: TCanvas; R: TRect; AColor: TColor; AThick: Integer);
    {$IFDEF MSWINDOWS}
    procedure DrawGlyphGdiplus(C: TCanvas; R: TRect; AColor: TColor; AThick: Integer);
    {$ENDIF}
  public
    constructor Create(AOwner: TComponent); override;
    property Icon: TIconKind read FIcon write FIcon;
    property Caption: string read FCaption write SetCaption;
    property Active: Boolean read FActive write SetActive;
    property Layout: TIconLayout read FLayout write FLayout;
    property BackColor: TColor read FBackColor write FBackColor;
    property TileColor: TColor read FTileColor write FTileColor;
    property IconColor: TColor read FIconColor write FIconColor;
    property HotTileColor: TColor read FHotTileColor write FHotTileColor;
    property ActiveTileColor: TColor read FActiveTileColor write FActiveTileColor;
    property ActiveIconColor: TColor read FActiveIconColor write FActiveIconColor;
    property Outline: Boolean read FOutline write FOutline;
  end;

  { TMainForm : 归档库首页 + 单页/批量工作台 }
  TMainForm = class(TForm)
    ArchiveBox: TPaintBox;
    ArchiveScroll: TScrollBox;
    BottomPanel: TPanel;
    BtnArchDelete: TFlatButton;
    BtnArchFolder: TFlatButton;
    BtnArchMove: TFlatButton;
    BtnArchOpen: TFlatButton;
    BtnChangeRoot: TFlatButton;
    BtnNewCat: TFlatButton;
    BtnZoomFit: TFlatButton;
    BtnZoomIn: TFlatButton;
    BtnZoomOut: TFlatButton;
    CatList: TListBox;
    CenterBar: TPanel;
    CenterHost: TPanel;
    HomeHeader: TPanel;
    HomeMain: TPanel;
    HomeSidebar: TPanel;
    HomeSideBottom: TPanel;
    HomeSideHead: TPanel;
    LabelCatTitle: TLabel;
    LabelDocInfo: TLabel;
    LabelHomeSub: TLabel;
    LabelHomeTitle: TLabel;
    LabelPages: TLabel;
    LabelRoot: TLabel;
    LeftPanel: TPanel;
    MainMenu: TMainMenu;
    MenuItemAbout: TMenuItem;
    MenuItemExit: TMenuItem;
    MenuItemExport: TMenuItem;
    MenuItemImportFolder: TMenuItem;
    MenuItemOpen: TMenuItem;
    MenuItem1: TMenuItem;
    MenuFile: TMenuItem;
    PageHead: TPanel;
    PageHome: TPanel;
    PageList: TListBox;
    PageWork: TPanel;
    PreviewBox: TPaintBox;
    PreviewScroll: TScrollBox;
    ProgressBar: TProgressBar;
    StatusBar: TStatusBar;
    TopPanel: TPanel;
    procedure BtnAutoDetectClick(Sender: TObject);
    procedure BtnAutoFixClick(Sender: TObject);
    procedure BtnBatchClick(Sender: TObject);
    procedure BtnCompareClick(Sender: TObject);
    procedure BtnDewarpClick(Sender: TObject);
    procedure BtnExportClick(Sender: TObject);
    procedure BtnOpenClick(Sender: TObject);
    procedure BtnPerspectiveClick(Sender: TObject);
    procedure BtnRemoveBgClick(Sender: TObject);
    procedure BtnResetClick(Sender: TObject);
    procedure BtnRotate180Click(Sender: TObject);
    procedure BtnRotate90Click(Sender: TObject);
    procedure BtnSaveImageClick(Sender: TObject);
    procedure BtnSavePdfClick(Sender: TObject);
    procedure BtnStraightenClick(Sender: TObject);
    procedure BtnZoomFitClick(Sender: TObject);
    procedure BtnZoomInClick(Sender: TObject);
    procedure BtnZoomOutClick(Sender: TObject);
    procedure FormDropFiles(Sender: TObject; const FileNames: array of string);
    procedure WorkFormDropFiles(Sender: TObject; const FileNames: array of string);
    procedure DropFilesToArchive(APaths: TStringList);
    procedure MenuItemAboutClick(Sender: TObject);
    procedure MenuItemExitClick(Sender: TObject);
    procedure PageListClick(Sender: TObject);
    procedure PreviewBoxMouseDown(Sender: TObject; Button: TMouseButton;
      Shift: TShiftState; X, Y: Integer);
    procedure PreviewBoxMouseWheel(Sender: TObject; Shift: TShiftState;
      WheelDelta: Integer; MousePos: TPoint; var Handled: Boolean);
    procedure PreviewBoxPaint(Sender: TObject);
    procedure BtnImportFolderClick(Sender: TObject);
    procedure BtnPhoneClick(Sender: TObject);
    procedure CopyPhoneUrlClick(Sender: TObject);
    procedure PhoneTimerTimer(Sender: TObject);
    procedure NavHomeClick(Sender: TObject);
    procedure NavWorkClick(Sender: TObject);
    procedure BtnSaveArchiveClick(Sender: TObject);
    procedure CatListClick(Sender: TObject);
    procedure BtnNewCatClick(Sender: TObject);
    procedure BtnChangeRootClick(Sender: TObject);
    procedure BtnArchOpenClick(Sender: TObject);
    procedure BtnArchMoveClick(Sender: TObject);
    procedure BtnArchDeleteClick(Sender: TObject);
    procedure BtnArchFolderClick(Sender: TObject);
    procedure ArchiveScrollResize(Sender: TObject);
    procedure ArchiveBoxPaint(Sender: TObject);
    procedure ArchiveBoxMouseDown(Sender: TObject; Button: TMouseButton;
      Shift: TShiftState; X, Y: Integer);
    procedure ArchiveBoxMouseMove(Sender: TObject; Shift: TShiftState;
      X, Y: Integer);
    procedure ArchiveBoxDblClick(Sender: TObject);
    procedure CatListDrawItem(Control: TWinControl; Index: Integer; Rect: TRect;
      State: TOwnerDrawState);
    procedure PageListDrawItem(Control: TWinControl; Index: Integer; Rect: TRect;
      State: TOwnerDrawState);
    procedure CatListMouseMove(Sender: TObject; Shift: TShiftState;
      X, Y: Integer);
    procedure CatListMouseLeave(Sender: TObject);
    procedure PageListMouseMove(Sender: TObject; Shift: TShiftState;
      X, Y: Integer);
    procedure PageListMouseLeave(Sender: TObject);
    procedure LogoBoxPaint(Sender: TObject);
  private
    FDoc: TScanDocument;
    FSettings: TCorrectionSettings;
    FConfig: TAppConfig;
    FPreviewBmp: TBitmap;
    FPreviewScale: Double;
    FDisplayImg, FCompareImg: TFPCustomImage;
    FCompareMode: Boolean;
    FZoom: Double;
    FCurrentPageIndex: Integer;
    FCurrentView: TViewPage;
    { 归档库状态 }
    FRoot: string;
    FCats: TStringArray;
    FSidebarCats: TStringArray;
    FSidebarCounts: array of Integer;
    FCatHover: Integer;
    FPageHover: Integer;
    FArchiveDocs: TArchiveDocArray;
    FFilteredIdx: array of Integer;
    FThumbs: array of TBitmap;
    FThumbIds: TStringList;
    FSelectedCat: string;
    FSelArchIdx: Integer;
    FHoverCard: Integer;
    FDocMenu: TPopupMenu;
    FEmptyBtnR: TRect;
    FEmptyHover: Boolean;
    FFromArchive: Boolean;
    { 动态创建的图标按钮 }
    FLogoBox: TPaintBox;
    FBtnInvoice: TFlatButton;
    FBtnNavHome, FBtnNavWork, FBtnTopOpen, FBtnTopBatch, FBtnTopArchive,
    FBtnTopPhone, FBtnTopSettings: TIconButton;
    FBtnTopPrint: TIconButton;
    { 一键处理、OCR / 批注 / 划线 / 印章按钮 }
    FBtnQuickFix: TIconButton;
    FBtnWOCR, FBtnWEdit, FBtnWSeal, FBtnWSign: TIconButton;
    { 画布定点（批注 / 公章 / 签字） }
    FPickMode: Integer;
    FPickBtn: TIconButton;
    { 工作台弹窗：把 PageWork 整体搬入可缩放窗口 }
    FWorkForm: TForm;
    FWorkStatus: TStatusBar;
    FWorkStrip: TPanel;
    { 图像滤镜与手动去阴影（轻量不激进：不自动套用去阴影） }
    FEnhanceBtns: array[TEnhanceFilter] of TFlatButton;
    FShadowBtns: array[0..3] of TFlatButton;
    FActiveFilter: TEnhanceFilter;
    FShadowStrength: Integer;
    FEnhanceBase, FEnhanceBaseSrc: TFPCustomImage;
    FEnhanceBasePage: TScanPage;
    { 手机扫描联动 }
    FPhoneServer: TPhoneServer;
    FPhoneTimer: TTimer;
    FPhoneDlg: TForm;
    FPhoneDlgUrl: TEdit;
    FPhoneDlgStatus: TLabel;
    FPhoneUrl: string;
    FPhoneOtherUrls: string;
    FPhoneUploadSeq: Integer;
    { 多端输入：电脑摄像头 / 蓝牙接收文件夹 }
    FCameraForm: TCameraForm;
    FInputDlgCamInfo: TLabel;
    FInputDlgCamBtn: TFlatButton;
    FInputDlgBtPath: TEdit;
    FInputDlgBtStatus: TLabel;
    FInputDlgChkNewDoc: TCheckBox;
    FBtTimer: TTimer;
    FBtDir: string;
    FBtDone: TStringList;
    FBtSeen: TStringList;
    FBtImported: Integer;
    FBtBusy: Boolean;
    { OCR 智能识别 / 批注 / 印章 }
    FPrefillTitle, FPrefillCat: string;
    FLastOcrSummary: string;
    FLastOcrTable: TSimpleTable;
    FOcrDlg: TForm;
    FArcDlgEdtTitle: TEdit;
    FArcDlgCmbCat: TComboBox;
    FArcDlgLblInfo: TLabel;
    procedure AutoRotateDoc(ADoc: TScanDocument);
    procedure RefreshPageList;
    procedure RebuildPreview;
    procedure SetPreviewZoom(ANewZoom: Double);
    procedure ShowFPCImage(AImg: TFPCustomImage; const S: string);
    procedure ShowCompare(P: TScanPage);
    procedure ShowCurrentPage;
    procedure SetStatus(const S: string);
    procedure BatchProgress(Sender: TObject; APageIndex, APageCount: Integer;
      const AFileName: string);
    procedure DoSavePdf(const AFileName: string);
    procedure DoSaveCurrentImage(const AFileName: string);
    procedure ReadSettings;
    function CurrentPageImage(P: TScanPage): TFPCustomImage;
    function RefinePage(AP: TScanPage; out AAngle, ASag: Double): Boolean;
    function EnsureEnhanceBase(AP: TScanPage): TFPCustomImage;
    procedure ApplyEnhanceUI(AFilter: TEnhanceFilter; AShadow: Integer);
    procedure RefreshEnhanceUI;
    procedure BtnEnhanceFilterClick(Sender: TObject);
    procedure BtnShadowClick(Sender: TObject);
    { 界面与归档 }
    procedure ApplyTheme;
    procedure BuildHomeButtons;
    procedure BuildDynamicButtons;
    function NewFlatButton(AParent: TWinControl; const ACaption: string;
      ALeft, ATop, AWidth, AHeight: Integer; ABase, AHot, ATextColor: TColor;
      ABold, ARightAnchored, AOutline: Boolean): TFlatButton;
    function NewIconButton(AParent: TWinControl; AIcon: TIconKind;
      const ACaption: string; ALeft, ATop, AWidth, AHeight: Integer;
      ALayout: TIconLayout; ABack, ATile, AIconColor, AHotTile, AActiveTile,
      AActiveIcon: TColor; ARightAnchored: Boolean = False): TIconButton;
    procedure BtnSettingsClick(Sender: TObject);
    procedure SettingsToolAction(AAction: TDocToolAction);
    procedure ShowView(AView: TViewPage);
    procedure UpdateNavState;
    procedure RefreshArchive;
    procedure RefreshThumbs;
    procedure BuildSidebar;
    procedure RefreshArchiveGrid;
    procedure LayoutArchiveBox;
    procedure UpdateArchiveButtons;
    function ArchiveCols: Integer;
    function ArchiveCardRect(AIndex, ACols: Integer): TRect;
    function ArchiveCardAt(X, Y: Integer): Integer;
    procedure OpenPaths(APaths: TStrings);
    procedure AutoOpenCommandLine(AData: PtrInt);
    function LoadWithPassword(const APath: string; ADoc: TScanDocument;
      out AErr: string): Boolean;
    procedure OcrSuggestForArchive(out ATitle, ACat, AInfo: string);
    procedure PhoneNewDocClick(Sender: TObject);
    procedure HandleUnhandledException(Sender: TObject; E: Exception);
    procedure OpenArchivedDoc(AIndex: Integer);
    { 归档右键菜单：转存格式与发送（微信/QQ/钉钉/剪贴板） }
    procedure ShowDocContextMenu(const AScreenPos: TPoint);
    procedure MenuOpenDocClick(Sender: TObject);
    procedure MenuExportFormatClick(Sender: TObject);
    procedure MenuSendToClick(Sender: TObject);
    procedure MenuOpenFolderClick(Sender: TObject);
    function BuildExportPages(AExt: string; const ADir: string): Integer;
    function ExportArchivedPdfCopy(out AOutPath: string): Boolean;
    function CopyFilesToClipboard(const AFiles: TStringArray): Boolean;
    function FindAppExe(const AAppName: string): string;
    procedure SendDocToApp(const AAppName: string);
    function DefaultDocTitle: string;
    function AutoFixPage(AP: TScanPage; const ABase: TCorrectionSettings;
      out ASag: Double): Boolean;
    function AskArchiveInfo(const ARoot, ADefaultTitle,
      ADefaultCat: string; const ACats: TStringArray;
      out ATitle, ACat: string; const AOcrInfo: string): Boolean;
    procedure ArchiveOcrBtnClick(Sender: TObject);
    procedure DoSaveArchive;
    function FindPhonePageFile: string;
    procedure EnsurePhoneDialog;
    procedure ProcessPendingPhoneUploads;
    procedure ClosePhoneDlgClick(Sender: TObject);
    procedure PhoneDlgCloseEvent(Sender: TObject; var CloseAction: TCloseAction);
    procedure AutoStartPhone(AData: PtrInt);
    procedure AutoStartCamera(AData: PtrInt);
    function AppendExternalImage(const AFileName: string; out AErr: string): Boolean;
    procedure AfterExternalImport(AAdded: Integer);
    procedure UpdateInputDlgStatus;
    procedure BtnOpenCameraClick(Sender: TObject);
    procedure CameraCaptureHandler(Sender: TObject; const AFileName: string);
    procedure InitBluetoothWatch;
    procedure SetBluetoothDir(const ADir: string; ASave: Boolean);
    procedure BtTimerTimer(Sender: TObject);
    procedure BtChooseDirClick(Sender: TObject);
    procedure BtOpenDirClick(Sender: TObject);
    procedure BtnOCRClick(Sender: TObject);
    procedure BtnSealClick(Sender: TObject);
    procedure BtnSignClick(Sender: TObject);
    procedure DoStampDialog(AKind: TStampKind; AHasPos: Boolean = False;
      AInitX: Double = 0; AInitY: Double = 0);
    procedure BeginCanvasPick(AMode: Integer; ABtn: TIconButton);
    procedure CancelCanvasPick;
    procedure HandleCanvasPick(AMode, AX, AY: Integer);
    procedure ApplyTextMark(P: TScanPage; AHasPoint: Boolean; AX, AY: Integer);
    procedure WorkFormKeyDown(Sender: TObject; var Key: Word; Shift: TShiftState);
    procedure ApplyStampOptions(const AOpts: TStampOptions; AKind: TStampKind;
      AExportPdf: Boolean);
    function StampGetPage(AIndex: Integer): TFPCustomImage;
    procedure BuildWorkForm;
    procedure WorkStripResize(Sender: TObject);
    procedure ShowWorkForm;
    procedure HideWorkForm;
    procedure BringWorkFormFront(AData: PtrInt);
    procedure WorkFormClose(Sender: TObject; var CloseAction: TCloseAction);
    procedure BtnEditClick(Sender: TObject);
    procedure ShowOcrResultDialog(const ARes: TOcrResult; const AAna: TOcrAnalysis);
    procedure OcrArchiveClick(Sender: TObject);
    procedure OcrExportExcelClick(Sender: TObject);
    procedure OcrExportWordClick(Sender: TObject);
    procedure OcrCloseClick(Sender: TObject);
    procedure OcrDlgCloseEvent(Sender: TObject; var CloseAction: TCloseAction);
    procedure BtnPrintClick(Sender: TObject);
    procedure BtnInvoiceClick(Sender: TObject);
    function EnsureCorrectedForEdit(P: TScanPage): TFPCustomImage;
  public
    constructor Create(TheOwner: TComponent); override;
    destructor Destroy; override;
  end;

var
  MainForm: TMainForm;

implementation

{$R *.lfm}

uses
  IntfGraphics, uPdfium, LCLIntf, LCLType, Clipbrd, fpreadpng, IniFiles,
  StrUtils, Printers, PrintersDlgs, uInvoice, Registry, FileUtil;

{ Windows API 直调声明（避免引入整个 Windows 单元遮蔽 Types.Point 等标识符） }
{$IFDEF MSWINDOWS}
const
  SW_SHOWNORMAL = 1;

function _ShellExecuteW(hWnd: LongInt; Operation, FileName, Parameters,
  Directory: PWideChar; ShowCmd: LongInt): LongInt; stdcall;
  external 'shell32' name 'ShellExecuteW';
{$ENDIF}

const
  HandleRadius = 8;
  { 主题配色（TColor 为 BGR 顺序） }
  ColBg = TColor($00F9F5F3);          // RGB(243,245,249) 页面背景
  ColAccent = TColor($00F67C2F);      // RGB(47,124,246) 主色蓝
  ColAccentHot = TColor($00DC661E);   // 悬停深蓝
  ColGreen = TColor($0070AA1C);       // RGB(28,170,112) 归档绿
  ColGreenHot = TColor($005E9114);    // 悬停深绿
  ColText = TColor($0037291F);        // RGB(31,41,55)
  ColMuted = TColor($00877569);       // RGB(105,117,135)
  ColBorder = TColor($00EEE8E4);      // RGB(228,232,238)
  ColNavHot = TColor($00F7F0EC);      // RGB(236,240,247)
  ColSelBg = TColor($00FFF3E5);       // RGB(229,243,255) 选中卡片底色
  ColThumbBg = TColor($00F9F5F3);
  { 归档卡片网格 }
  CardW = 184;
  CardH = 246;
  CardGap = 16;
  CardPad = 2;

procedure AppendAppLog(const AText: string);
var
  FS: TFileStream;
  Line: string;
begin
  try
    Line := FormatDateTime('yyyy-mm-dd hh:nn:ss', Now) + ' ' + AText + LineEnding;
    FS := TFileStream.Create(IncludeTrailingPathDelimiter(ExtractFilePath(ParamStr(0))) +
      'PageStraighten.log', fmOpenWrite or fmCreate);
    try
      FS.Seek(0, soEnd);
      if Length(Line) > 0 then FS.WriteBuffer(Line[1], Length(Line));
    finally
      FS.Free;
    end;
  except
    { 日志失败不影响主流程 }
  end;
end;

function DefaultBluetoothDir: string; forward;

{ TIconButton }

{$IFDEF MSWINDOWS}
type
  TGpReal = Single;
  TGpPointF = record
    X, Y: TGpReal;
  end;
  TGdiplusStartupInput = record
    GdiplusVersion: LongWord;
    DebugEventCallback: Pointer;
    SuppressBackgroundThread: LongBool;
    SuppressExternalCodecs: LongBool;
  end;

const
  GDIP_OK = 0;
  GDIP_SMOOTHING_ANTIALIAS = 4;
  GDIP_PIXEL_OFFSET_HIGH_QUALITY = 4;
  GDIP_LINE_CAP_ROUND = 2;
  GDIP_LINE_JOIN_ROUND = 2;
  GDIP_FILL_ALTERNATE = 0;
  GDIP_UNIT_PIXEL = 2;

function GdiplusStartup(out AToken: PtrUInt; const AInput: TGdiplusStartupInput;
  AOutput: Pointer): Integer; stdcall; external 'gdiplus.dll' name 'GdiplusStartup';
procedure GdiplusShutdown(AToken: PtrUInt); stdcall; external 'gdiplus.dll' name 'GdiplusShutdown';
function GdipCreateFromHDC(AHDC: THandle; out AGraphics: Pointer): Integer; stdcall;
  external 'gdiplus.dll' name 'GdipCreateFromHDC';
function GdipDeleteGraphics(AGraphics: Pointer): Integer; stdcall;
  external 'gdiplus.dll' name 'GdipDeleteGraphics';
function GdipSetSmoothingMode(AGraphics: Pointer; AMode: Integer): Integer; stdcall;
  external 'gdiplus.dll' name 'GdipSetSmoothingMode';
function GdipSetPixelOffsetMode(AGraphics: Pointer; AMode: Integer): Integer; stdcall;
  external 'gdiplus.dll' name 'GdipSetPixelOffsetMode';
function GdipCreatePen1(AColor: LongWord; AWidth: TGpReal; AUnit: Integer;
  out APen: Pointer): Integer; stdcall; external 'gdiplus.dll' name 'GdipCreatePen1';
function GdipDeletePen(APen: Pointer): Integer; stdcall;
  external 'gdiplus.dll' name 'GdipDeletePen';
function GdipSetPenStartCap(APen: Pointer; ACap: Integer): Integer; stdcall;
  external 'gdiplus.dll' name 'GdipSetPenStartCap';
function GdipSetPenEndCap(APen: Pointer; ACap: Integer): Integer; stdcall;
  external 'gdiplus.dll' name 'GdipSetPenEndCap';
function GdipSetPenLineJoin(APen: Pointer; AJoin: Integer): Integer; stdcall;
  external 'gdiplus.dll' name 'GdipSetPenLineJoin';
function GdipDrawLine(AGraphics, APen: Pointer; AX1, AY1, AX2, AY2: TGpReal): Integer; stdcall;
  external 'gdiplus.dll' name 'GdipDrawLine';
function GdipDrawRectangle(AGraphics, APen: Pointer; AX, AY, AW, AH: TGpReal): Integer; stdcall;
  external 'gdiplus.dll' name 'GdipDrawRectangle';
function GdipDrawEllipse(AGraphics, APen: Pointer; AX, AY, AW, AH: TGpReal): Integer; stdcall;
  external 'gdiplus.dll' name 'GdipDrawEllipse';
function GdipDrawArc(AGraphics, APen: Pointer; AX, AY, AW, AH,
  AStartAngle, ASweepAngle: TGpReal): Integer; stdcall;
  external 'gdiplus.dll' name 'GdipDrawArc';
function GdipCreateSolidFill(AColor: LongWord; out ABrush: Pointer): Integer; stdcall;
  external 'gdiplus.dll' name 'GdipCreateSolidFill';
function GdipDeleteBrush(ABrush: Pointer): Integer; stdcall;
  external 'gdiplus.dll' name 'GdipDeleteBrush';
function GdipFillEllipse(AGraphics, ABrush: Pointer; AX, AY, AW, AH: TGpReal): Integer; stdcall;
  external 'gdiplus.dll' name 'GdipFillEllipse';
function GdipFillPolygon(AGraphics, ABrush: Pointer; const APoints: TGpPointF;
  ACount, AFillMode: Integer): Integer; stdcall;
  external 'gdiplus.dll' name 'GdipFillPolygon';
function GdipCreatePath(AFillMode: Integer; out APath: Pointer): Integer; stdcall;
  external 'gdiplus.dll' name 'GdipCreatePath';
function GdipDeletePath(APath: Pointer): Integer; stdcall;
  external 'gdiplus.dll' name 'GdipDeletePath';
function GdipAddPathArc(APath: Pointer; AX, AY, AW, AH,
  AStartAngle, ASweepAngle: TGpReal): Integer; stdcall;
  external 'gdiplus.dll' name 'GdipAddPathArc';
function GdipClosePathFigure(APath: Pointer): Integer; stdcall;
  external 'gdiplus.dll' name 'GdipClosePathFigure';
function GdipDrawPath(AGraphics, APen, APath: Pointer): Integer; stdcall;
  external 'gdiplus.dll' name 'GdipDrawPath';

{$IFDEF MSWINDOWS}
const
  IMAGE_ICON = 1;
  LR_DEFAULTCOLOR = $0000;
  DI_NORMAL = $0003;
function WinLoadImage(AInstance: PtrUInt; AName: PChar; AType: LongWord;
  ACX, ACY: Integer; AFlags: LongWord): PtrUInt; stdcall;
  external 'user32.dll' name 'LoadImageA';
function WinDrawIconEx(ADC: PtrUInt; AX, AY: Integer; AIcon: PtrUInt;
  ACX, ACY: Integer; AStep: LongWord; ABrush: PtrUInt; AFlags: LongWord): LongInt; stdcall;
  external 'user32.dll' name 'DrawIconEx';
function WinDestroyIcon(AIcon: PtrUInt): LongInt; stdcall;
  external 'user32.dll' name 'DestroyIcon';
{$ENDIF}

var
  GdiplusToken: PtrUInt = 0;
  GdiplusInitialized: Boolean = False;

function EnsureGdiplus: Boolean;
var
  Input: TGdiplusStartupInput;
begin
  if GdiplusInitialized then Exit(GdiplusToken <> 0);
  GdiplusInitialized := True;
  FillChar(Input, SizeOf(Input), 0);
  Input.GdiplusVersion := 1;
  Result := GdiplusStartup(GdiplusToken, Input, nil) = GDIP_OK;
  if not Result then GdiplusToken := 0;
end;

function UiColorToArgb(AColor: TColor): LongWord;
var
  RGB: LongWord;
begin
  RGB := LongWord(ColorToRGB(AColor));
  Result := $FF000000 or ((RGB and $FF0000) shr 16) or (RGB and $00FF00) or
    ((RGB and $0000FF) shl 16);
end;
{$ENDIF}

constructor TIconButton.Create(AOwner: TComponent);
begin
  inherited Create(AOwner);
  FIcon := ikScan;
  FCaption := '';
  FActive := False;
  FHover := False;
  FLayout := ilTop;
  FBackColor := clWhite;
  FTileColor := RGBToColor(241, 245, 250);
  FIconColor := RGBToColor(31, 41, 55);
  FHotTileColor := RGBToColor(229, 237, 250);
  FActiveTileColor := TColor($00F67C2F);
  FActiveIconColor := clWhite;
  FOutline := False;
  Cursor := crHandPoint;
  OnPaint := @DoPaint;
  OnMouseEnter := @DoMouseEnter;
  OnMouseLeave := @DoMouseLeave;
end;

procedure TIconButton.SetCaption(const AValue: string);
begin
  if FCaption = AValue then Exit;
  FCaption := AValue;
  Invalidate;
end;

procedure TIconButton.SetActive(AValue: Boolean);
begin
  if FActive = AValue then Exit;
  FActive := AValue;
  Invalidate;
end;

procedure TIconButton.DoMouseEnter(Sender: TObject);
begin
  FHover := True;
  Invalidate;
end;

procedure TIconButton.DoMouseLeave(Sender: TObject);
begin
  FHover := False;
  Invalidate;
end;

procedure TIconButton.DrawGlyphGdi(C: TCanvas; R: TRect; AColor: TColor; AThick: Integer);
var
  I: Integer;
  Ang, Rad: Double;
  S: Integer;

  function GX(v: Double): Integer; inline;
  begin
    Result := R.Left + Round((R.Right - R.Left) * v / 24);
  end;
  function GY(v: Double): Integer; inline;
  begin
    Result := R.Top + Round((R.Bottom - R.Top) * v / 24);
  end;
  procedure Ln(x1, y1, x2, y2: Double);
  begin
    C.MoveTo(GX(x1), GY(y1));
    C.LineTo(GX(x2), GY(y2));
  end;
  procedure Box(x1, y1, x2, y2: Double);
  begin
    C.Rectangle(GX(x1), GY(y1), GX(x2), GY(y2));
  end;
  procedure Dot(x, y, r: Double);
  begin
    C.Brush.Style := bsSolid;
    C.Brush.Color := AColor;
    C.Ellipse(GX(x - r), GY(y - r), GX(x + r) + 1, GY(y + r) + 1);
    C.Brush.Style := bsClear;
  end;
  procedure Sparkle(ACx, ACy, AR, ARi: Double);
  var
    K: Integer;
    A, Rad: Double;
    Pts: array[0..7] of TPoint;
  begin
    for K := 0 to 7 do
    begin
      A := -Pi / 2 + K * Pi / 4;
      if (K and 1) = 0 then Rad := AR else Rad := ARi;
      Pts[K] := Point(GX(ACx + Rad * Cos(A)), GY(ACy + Rad * Sin(A)));
    end;
    C.Pen.Style := psClear;
    C.Brush.Style := bsSolid;
    C.Brush.Color := AColor;
    C.Polygon(Pts);
    C.Brush.Style := bsClear;
    C.Pen.Style := psSolid;
  end;
  procedure Arc(ACx, ACy, ARad, A0, A1: Double; AArrow: Boolean = True);
  var
    K, N: Integer;
    A, Px, Py, Qx, Qy, Tx, Ty, Hx, Hy, C30, S30: Double;
  begin
    N := 14;
    Qx := 0; Qy := 0;
    for K := 0 to N do
    begin
      A := (A0 + (A1 - A0) * K / N) * Pi / 180;
      Px := ACx + ARad * Cos(A);
      Py := ACy + ARad * Sin(A);
      if K = 0 then C.MoveTo(GX(Px), GY(Py)) else C.LineTo(GX(Px), GY(Py));
      if K = N - 1 then
      begin
        Qx := Px;
        Qy := Py;
      end;
    end;
    if AArrow then
    begin
      A := A1 * Pi / 180;
      Px := ACx + ARad * Cos(A);
      Py := ACy + ARad * Sin(A);
      Tx := Px - Qx;
      Ty := Py - Qy;
      if (Abs(Tx) + Abs(Ty)) > 1e-6 then
      begin
        C30 := Cos(Pi / 7);
        S30 := Sin(Pi / 7);
        Hx := Tx * C30 - Ty * S30;
        Hy := Tx * S30 + Ty * C30;
        Ln(Px, Py, Px - Hx * 2.4, Py - Hy * 2.4);
        Hx := Tx * C30 + Ty * S30;
        Hy := -Tx * S30 + Ty * C30;
        Ln(Px, Py, Px - Hx * 2.4, Py - Hy * 2.4);
      end;
    end;
  end;

begin
  S := Min(R.Right - R.Left, R.Bottom - R.Top);
  C.Pen.Style := psSolid;
  C.Pen.Mode := pmCopy;
  C.Pen.Color := AColor;
  C.Pen.Width := Max(2, AThick);
  C.Pen.JoinStyle := pjsMiter;
  C.Brush.Style := bsClear;
  case FIcon of
    ikHome:
      begin
        Ln(3, 11, 12, 3);
        Ln(12, 3, 21, 11);
        Ln(5.5, 9.5, 5.5, 20);
        Ln(5.5, 20, 18.5, 20);
        Ln(18.5, 20, 18.5, 9.5);
        Box(10, 14, 14, 20);
      end;
    ikWork:
      begin
        Box(5, 3, 19, 21);
        Ln(8, 8, 16, 8);
        Ln(8, 12, 16, 12);
        Ln(8, 16, 13, 16);
      end;
    ikPrint:
      begin
        Box(8, 3, 16, 9);
        Box(3, 9, 21, 16);
        Box(6, 16, 18, 21);
        Dot(17, 12, 0.9);
      end;
    ikPhone:
      begin
        Box(7, 2, 17, 22);
        Dot(12, 6, 1.2);
        Ln(10, 19, 14, 19);
      end;
    ikBatch:
      begin
        Box(3, 3, 10, 10);
        Box(14, 3, 21, 10);
        Box(3, 14, 10, 21);
        Box(14, 14, 21, 21);
      end;
    ikImport:
      begin
        Ln(12, 3, 12, 14);
        Ln(8, 10, 12, 14);
        Ln(12, 14, 16, 10);
        Ln(4, 15, 4, 20);
        Ln(4, 20, 20, 20);
        Ln(20, 20, 20, 15);
      end;
    ikArchive:
      begin
        Ln(4, 8, 20, 8);
        Ln(5, 8, 6, 20);
        Ln(6, 20, 18, 20);
        Ln(18, 20, 19, 8);
        Ln(8, 8, 8, 4);
        Ln(8, 4, 16, 4);
        Ln(16, 4, 16, 8);
        Ln(9, 14, 11.5, 16.5);
        Ln(11.5, 16.5, 15.5, 11);
      end;
    ikSettings:
      begin
        C.Ellipse(GX(5), GY(5), GX(19) + 1, GY(19) + 1);
        C.Ellipse(GX(9.5), GY(9.5), GX(14.5) + 1, GY(14.5) + 1);
        for I := 0 to 7 do
        begin
          Ang := I * Pi / 4;
          Ln(12 + 7 * Cos(Ang), 12 + 7 * Sin(Ang),
            12 + 10.2 * Cos(Ang), 12 + 10.2 * Sin(Ang));
        end;
      end;
    ikOCR:
      begin
        Ln(3, 8, 3, 3);
        Ln(3, 3, 8, 3);
        Ln(16, 3, 21, 3);
        Ln(21, 3, 21, 8);
        Ln(21, 16, 21, 21);
        Ln(21, 21, 16, 21);
        Ln(8, 21, 3, 21);
        Ln(3, 21, 3, 16);
        Ln(8, 9, 16, 9);
        Ln(8, 12, 16, 12);
        Ln(8, 15, 13, 15);
      end;
    ikText:
      begin
        Ln(4, 5, 20, 5);
        Ln(12, 5, 12, 20);
        Ln(8, 20, 16, 20);
      end;
    ikShape:
      begin
        Box(4, 4, 14, 14);
        C.Ellipse(GX(9), GY(9), GX(20) + 1, GY(20) + 1);
      end;
    ikEdit:
      begin
        { 编辑：纸张 + 铅笔 + 文字行，写字与画图合一 }
        Ln(3, 4, 13, 4);
        Ln(3, 4, 3, 20);
        Ln(3, 20, 12, 20);
        Ln(6, 9, 11, 9);
        Ln(6, 13, 9, 13);
        Ln(11, 18, 19, 10);
        Ln(19, 10, 21, 8);
        Ln(21, 8, 19, 6);
        Ln(19, 6, 17, 8);
        Ln(11, 18, 14, 19);
      end;
    ikSeal:
      begin
        C.Ellipse(GX(3), GY(3), GX(21) + 1, GY(21) + 1);
        for I := 0 to 10 do
        begin
          Ang := -Pi / 2 + I * Pi / 5;
          if (I mod 2) = 0 then Rad := 5.2 else Rad := 2.2;
          if I = 0 then
            C.MoveTo(GX(12 + Rad * Cos(Ang)), GY(12.4 + Rad * Sin(Ang)))
          else
            C.LineTo(GX(12 + Rad * Cos(Ang)), GY(12.4 + Rad * Sin(Ang)));
        end;
      end;
    ikSign:
      begin
        { 手写签字：斜握的笔 + 底部签名曲线 }
        Ln(6, 15, 15, 6);
        Ln(15, 6, 18, 4);
        Ln(18, 4, 20, 6);
        Ln(20, 6, 16, 13);
        Ln(6, 15, 16, 13);
        Ln(4, 18, 9, 16);
        Ln(9, 16, 13, 20);
        Ln(13, 20, 21, 18);
      end;
    ikScan:
      begin
        C.Ellipse(GX(3), GY(3), GX(21) + 1, GY(21) + 1);
        Ln(8, 12, 11, 15);
        Ln(11, 15, 16, 9);
      end;
    ikAutoFix:
      begin
        { 一键处理：星芒（大四角星 + 小星 + 光点） }
        Sparkle(15.5, 8, 6.2, 2.0);
        Sparkle(5.5, 5.5, 3.0, 1.0);
        Dot(6.5, 18, 1.3);
        Dot(18.5, 18.5, 1.2);
      end;
    ikDetect:
      begin
        { 自动检测：取景框四角 + 中心放大镜 }
        Ln(3, 8, 3, 3); Ln(3, 3, 8, 3);
        Ln(16, 3, 21, 3); Ln(21, 3, 21, 8);
        Ln(21, 16, 21, 21); Ln(21, 21, 16, 21);
        Ln(8, 21, 3, 21); Ln(3, 21, 3, 16);
        C.Ellipse(GX(9), GY(8), GX(16) + 1, GY(15) + 1);
        Ln(15, 14, 18, 17);
      end;
    ikStraighten:
      begin
        { 校直：倾斜行 + 拉平基线 }
        Ln(4, 6, 15, 12);
        Ln(7, 3, 18, 9);
        Ln(4, 19, 20, 19);
        Ln(16, 16, 20, 19);
        Ln(20, 19, 16, 22);
      end;
    ikPerspective:
      begin
        { 透视拉正：梯形四角 }
        Ln(7, 4, 17, 4);
        Ln(7, 4, 3, 20);
        Ln(17, 4, 21, 20);
        Ln(3, 20, 21, 20);
        Dot(7, 4, 1.4); Dot(17, 4, 1.4);
        Dot(3, 20, 1.4); Dot(21, 20, 1.4);
      end;
    ikDewarp:
      begin
        { 纸张展平：波浪文字行 + 水平基线 }
        Ln(3, 7, 6, 11); Ln(6, 11, 9, 4); Ln(9, 4, 12, 10);
        Ln(12, 10, 15, 4); Ln(15, 4, 18, 11); Ln(18, 11, 21, 7);
        Ln(3, 18, 21, 18);
      end;
    ikRot90:
      begin
        Arc(12, 12, 7, 200, 445);
      end;
    ikRot180:
      begin
        Arc(12, 12, 7, 190, 330);
        Arc(12, 12, 7, 10, 150);
      end;
    ikCompare:
      begin
        { 前后对比：左右分栏 }
        Box(3, 5, 21, 19);
        Ln(12, 5, 12, 19);
        Ln(5, 10, 10, 10); Ln(5, 13, 10, 13); Ln(5, 16, 8, 16);
        Ln(14, 10, 19, 10); Ln(14, 13, 19, 13); Ln(16, 16, 19, 16);
      end;
    ikReset:
      begin
        { 重置本页：逆时针回转箭头 }
        Arc(12, 13, 6.5, 250, -55);
      end;
    ikBg:
      begin
        { 去四边背景：四角取景框 + 内框 }
        Ln(3, 8, 3, 3); Ln(3, 3, 8, 3);
        Ln(16, 3, 21, 3); Ln(21, 3, 21, 8);
        Ln(21, 16, 21, 21); Ln(21, 21, 16, 21);
        Ln(8, 21, 3, 21); Ln(3, 21, 3, 16);
        Box(7, 7, 17, 17);
      end;
    ikPdf:
      begin
        { 保存 PDF：折角文档 }
        Ln(6, 3, 14, 3); Ln(14, 3, 19, 8); Ln(19, 8, 19, 21);
        Ln(19, 21, 6, 21); Ln(6, 21, 6, 3);
        Ln(14, 3, 14, 8); Ln(14, 8, 19, 8);
        Ln(9, 13, 16, 13); Ln(9, 17, 16, 17);
      end;
    ikImage:
      begin
        { 保存当前页：图片画框 }
        Box(3, 5, 21, 19);
        Dot(8, 9.5, 1.3);
        Ln(4, 17, 9, 12); Ln(9, 12, 14, 16);
        Ln(14, 16, 17, 13); Ln(17, 13, 20, 16);
      end;
    ikExport:
      begin
        { 另存为：托盘 + 向上箭头 }
        Ln(4, 13, 4, 20); Ln(4, 20, 20, 20); Ln(20, 20, 20, 13);
        Ln(12, 15, 12, 4);
        Ln(8, 8, 12, 4); Ln(12, 4, 16, 8);
      end;
  end;
  C.Brush.Style := bsClear;
  C.Pen.Style := psSolid;
end;


procedure TIconButton.DrawGlyphGdiplus(C: TCanvas; R: TRect; AColor: TColor; AThick: Integer);
var
  G, Pen, Brush, Path: Pointer;
  Scale, Ox, Oy: Double;
  I, K: Integer;
  Ang, Rad: Double;

  function GX(v: Double): TGpReal; inline;
  begin
    Result := Ox + v * Scale;
  end;
  function GY(v: Double): TGpReal; inline;
  begin
    Result := Oy + v * Scale;
  end;
  procedure Ln(x1, y1, x2, y2: Double);
  begin
    GdipDrawLine(G, Pen, GX(x1), GY(y1), GX(x2), GY(y2));
  end;
  procedure Poly(const Pts: array of Double; AClosed, AFill: Boolean);
  var
    FPts: array of TGpPointF;
    N, J: Integer;
  begin
    N := Length(Pts) div 2;
    if N < 2 then Exit;
    SetLength(FPts, N);
    for J := 0 to N - 1 do
    begin
      FPts[J].X := GX(Pts[J * 2]);
      FPts[J].Y := GY(Pts[J * 2 + 1]);
    end;
    if AFill then
      GdipFillPolygon(G, Brush, FPts[0], N, GDIP_FILL_ALTERNATE)
    else
    begin
      for J := 0 to N - 2 do
        GdipDrawLine(G, Pen, FPts[J].X, FPts[J].Y, FPts[J + 1].X, FPts[J + 1].Y);
      if AClosed then
        GdipDrawLine(G, Pen, FPts[N - 1].X, FPts[N - 1].Y, FPts[0].X, FPts[0].Y);
    end;
  end;
  procedure RoundBox(x1, y1, x2, y2, ARad: Double);
  var
    RR: Double;
  begin
    if GdipCreatePath(GDIP_FILL_ALTERNATE, Path) <> GDIP_OK then Exit;
    try
      RR := Min(ARad, Min(x2 - x1, y2 - y1) / 2);
      GdipAddPathArc(Path, GX(x2 - 2 * RR), GY(y1), 2 * RR * Scale, 2 * RR * Scale, 270, 90);
      GdipAddPathArc(Path, GX(x2 - 2 * RR), GY(y2 - 2 * RR), 2 * RR * Scale, 2 * RR * Scale, 0, 90);
      GdipAddPathArc(Path, GX(x1), GY(y2 - 2 * RR), 2 * RR * Scale, 2 * RR * Scale, 90, 90);
      GdipAddPathArc(Path, GX(x1), GY(y1), 2 * RR * Scale, 2 * RR * Scale, 180, 90);
      GdipClosePathFigure(Path);
      GdipDrawPath(G, Pen, Path);
    finally
      GdipDeletePath(Path);
      Path := nil;
    end;
  end;
  procedure Box(x1, y1, x2, y2: Double);
  begin
    RoundBox(x1, y1, x2, y2, 1.6);
  end;
  procedure Ellipse(x1, y1, x2, y2: Double);
  begin
    GdipDrawEllipse(G, Pen, GX(x1), GY(y1), (x2 - x1) * Scale, (y2 - y1) * Scale);
  end;
  procedure Dot(x, y, r: Double);
  begin
    GdipFillEllipse(G, Brush, GX(x - r), GY(y - r), 2 * r * Scale, 2 * r * Scale);
  end;
  procedure Sparkle(ACx, ACy, AR, ARi: Double);
  var
    FPts: array[0..7] of TGpPointF;
    K: Integer;
    A, R: Double;
  begin
    for K := 0 to 7 do
    begin
      A := -Pi / 2 + K * Pi / 4;
      if (K and 1) = 0 then R := AR else R := ARi;
      FPts[K].X := GX(ACx + R * Cos(A));
      FPts[K].Y := GY(ACy + R * Sin(A));
    end;
    GdipFillPolygon(G, Brush, FPts[0], 8, GDIP_FILL_ALTERNATE);
  end;
  procedure Arc(ACx, ACy, ARad, A0, A1: Double; AArrow: Boolean = True);
  var
    A, Px, Py, Tx, Ty, H1x, H1y, H2x, H2y: Double;
  begin
    GdipDrawArc(G, Pen, GX(ACx - ARad), GY(ACy - ARad),
      2 * ARad * Scale, 2 * ARad * Scale, A0, A1 - A0);
    if AArrow then
    begin
      A := A1 * Pi / 180;
      Px := ACx + ARad * Cos(A);
      Py := ACy + ARad * Sin(A);
      Tx := -Sin(A);
      Ty := Cos(A);
      if A1 < A0 then
      begin
        Tx := -Tx;
        Ty := -Ty;
      end;
      H1x := Tx * Cos(5 * Pi / 6) - Ty * Sin(5 * Pi / 6);
      H1y := Tx * Sin(5 * Pi / 6) + Ty * Cos(5 * Pi / 6);
      H2x := Tx * Cos(-5 * Pi / 6) - Ty * Sin(-5 * Pi / 6);
      H2y := Tx * Sin(-5 * Pi / 6) + Ty * Cos(-5 * Pi / 6);
      Ln(Px, Py, Px + H1x * 2.8, Py + H1y * 2.8);
      Ln(Px, Py, Px + H2x * 2.8, Py + H2y * 2.8);
    end;
  end;
  procedure Brackets;
  begin
    Poly([3, 8, 3, 3, 8, 3], False, False);
    Poly([16, 3, 21, 3, 21, 8], False, False);
    Poly([21, 16, 21, 21, 16, 21], False, False);
    Poly([8, 21, 3, 21, 3, 16], False, False);
  end;

var
  Argb: LongWord;
  Gear: array of Double;
begin
  Scale := Min((R.Right - R.Left) / 24, (R.Bottom - R.Top) / 24);
  Ox := R.Left + ((R.Right - R.Left) - 24 * Scale) / 2;
  Oy := R.Top + ((R.Bottom - R.Top) - 24 * Scale) / 2;
  Argb := UiColorToArgb(AColor);
  G := nil;
  Pen := nil;
  Brush := nil;
  Path := nil;
  if GdipCreateFromHDC(C.Handle, G) <> GDIP_OK then Exit;
  try
    GdipSetSmoothingMode(G, GDIP_SMOOTHING_ANTIALIAS);
    GdipSetPixelOffsetMode(G, GDIP_PIXEL_OFFSET_HIGH_QUALITY);
    if GdipCreatePen1(Argb, Max(1.35, AThick * Scale * 1.05), GDIP_UNIT_PIXEL, Pen) <> GDIP_OK then Exit;
    GdipSetPenStartCap(Pen, GDIP_LINE_CAP_ROUND);
    GdipSetPenEndCap(Pen, GDIP_LINE_CAP_ROUND);
    GdipSetPenLineJoin(Pen, GDIP_LINE_JOIN_ROUND);
    if GdipCreateSolidFill(Argb, Brush) <> GDIP_OK then Exit;

    case FIcon of
      ikHome:
        begin
          Poly([3.2, 11.2, 12, 3.8, 20.8, 11.2], False, False);
          RoundBox(5.4, 10, 18.6, 20.4, 1.5);
          RoundBox(10, 14.6, 14, 20.4, 0.7);
        end;
      ikWork:
        begin
          RoundBox(4.5, 2.8, 19.5, 21.2, 2);
          Ln(8, 8, 16, 8);
          Ln(8, 12, 16, 12);
          Ln(8, 16, 13, 16);
        end;
      ikPrint:
        begin
          RoundBox(7.5, 3, 16.5, 9, 1.2);
          RoundBox(3, 8.5, 21, 16.5, 2);
          RoundBox(6, 15, 18, 21, 1.5);
          Dot(17.2, 12.2, 0.95);
        end;
      ikPhone:
        begin
          RoundBox(7, 2.5, 17, 21.5, 2.4);
          Ln(10.4, 5.2, 13.6, 5.2);
          Ln(10.4, 19, 13.6, 19);
        end;
      ikBatch:
        begin
          RoundBox(3.2, 3.2, 10.4, 10.4, 1.6);
          RoundBox(13.6, 3.2, 20.8, 10.4, 1.6);
          RoundBox(3.2, 13.6, 10.4, 20.8, 1.6);
          RoundBox(13.6, 13.6, 20.8, 20.8, 1.6);
        end;
      ikImport:
        begin
          Ln(12, 3.5, 12, 14.5);
          Poly([8.2, 10.7, 12, 14.5, 15.8, 10.7], False, False);
          Poly([4, 15.5, 4, 20, 20, 20, 20, 15.5], False, False);
        end;
      ikArchive:
        begin
          RoundBox(3.5, 7.5, 20.5, 20.5, 1.8);
          Ln(3.5, 7.5, 20.5, 7.5);
          Poly([8.5, 7.5, 8.5, 4.2, 15.5, 4.2, 15.5, 7.5], False, False);
          Poly([8.8, 14.2, 11.2, 16.6, 15.6, 11.8], False, False);
        end;
      ikSettings:
        begin
          SetLength(Gear, 64);
          for I := 0 to 31 do
          begin
            Ang := -Pi / 2 + I * Pi / 16;
            case I mod 4 of
              0: Rad := 9.6;
              1: Rad := 9.2;
              2: Rad := 7.1;
            else
              Rad := 6.9;
            end;
            Gear[I * 2] := 12 + Rad * Cos(Ang);
            Gear[I * 2 + 1] := 12 + Rad * Sin(Ang);
          end;
          Poly(Gear, True, False);
          Ellipse(9.1, 9.1, 14.9, 14.9);
        end;
      ikOCR:
        begin
          Brackets;
          Ln(8, 9, 16, 9);
          Ln(8, 12.5, 16, 12.5);
          Ln(8, 16, 13, 16);
        end;
      ikText:
        begin
          Ln(4.5, 5, 19.5, 5);
          Ln(12, 5, 12, 20);
          Ln(8.5, 20, 15.5, 20);
        end;
      ikShape:
        begin
          RoundBox(3.5, 3.5, 14.5, 14.5, 1.5);
          Ellipse(9, 9, 20.5, 20.5);
        end;
      ikEdit:
        begin
          Ln(3.5, 4, 13, 4);
          Ln(3.5, 4, 3.5, 20);
          Ln(3.5, 20, 12, 20);
          Ln(6, 9, 11, 9);
          Ln(6, 13, 9, 13);
          Poly([11, 18, 19.2, 9.8, 21.2, 7.8, 19.2, 5.8, 17.2, 7.8], True, False);
          Ln(11, 18, 14, 19);
        end;
      ikSeal:
        begin
          Ellipse(2.8, 2.8, 21.2, 21.2);
          Ellipse(5.6, 5.6, 18.4, 18.4);
          SetLength(Gear, 22);
          for I := 0 to 10 do
          begin
            Ang := -Pi / 2 + I * Pi / 5;
            if (I mod 2) = 0 then Rad := 4.6 else Rad := 1.9;
            Gear[I * 2] := 12 + Rad * Cos(Ang);
            Gear[I * 2 + 1] := 12.2 + Rad * Sin(Ang);
          end;
          Poly(Gear, True, False);
        end;
      ikSign:
        begin
          Poly([6, 15, 15, 6, 19.8, 4.2, 20.5, 6.6, 16, 13, 6, 15], True, False);
          Poly([3.8, 18.6, 7.4, 17.4, 10.4, 20.2, 13.6, 15.8, 17.2, 18.8, 20.6, 16.4],
            False, False);
        end;
      ikScan:
        begin
          Ellipse(3, 3, 21, 21);
          Poly([8, 12, 11, 15, 16.2, 9], False, False);
        end;
      ikAutoFix:
        begin
          Sparkle(15.5, 8.5, 6.2, 2.1);
          Sparkle(5.8, 5.8, 3, 1.1);
          Dot(6.5, 18, 1.25);
          Dot(18.5, 18.5, 1.1);
        end;
      ikDetect:
        begin
          Brackets;
          Ellipse(8.8, 8, 15.8, 15);
          Ln(15, 14.2, 18.4, 17.6);
        end;
      ikStraighten:
        begin
          Poly([3.6, 6.6, 9, 9.8, 14.4, 13], False, False);
          Poly([7, 3.4, 12.4, 6.6, 17.8, 9.8], False, False);
          Ln(4, 19.2, 20, 19.2);
          Poly([16.2, 16.2, 20, 19.2, 16.2, 22], False, False);
        end;
      ikPerspective:
        begin
          Poly([7, 4, 17, 4, 21, 20, 3, 20], True, False);
          Dot(7, 4, 1.3);
          Dot(17, 4, 1.3);
          Dot(21, 20, 1.3);
          Dot(3, 20, 1.3);
        end;
      ikDewarp:
        begin
          SetLength(Gear, 34);
          for I := 0 to 16 do
          begin
            Gear[I * 2] := 3 + I * 18 / 16;
            Gear[I * 2 + 1] := 8.5 + 3.6 * Sin(I * 2 * Pi / 5.4);
          end;
          Poly(Gear, False, False);
          Ln(3, 18.5, 21, 18.5);
        end;
      ikRot90:
        Arc(12, 12, 7, 200, 445, True);
      ikRot180:
        begin
          Arc(12, 12, 7, 190, 330, True);
          Arc(12, 12, 7, 10, 150, True);
        end;
      ikCompare:
        begin
          RoundBox(3, 5, 21, 19, 1.6);
          Ln(12, 5, 12, 19);
          Ln(5.2, 10, 10, 10);
          Ln(5.2, 13.5, 10, 13.5);
          Ln(5.2, 16.5, 8.2, 16.5);
          Ln(14, 10, 18.8, 10);
          Ln(14, 13.5, 18.8, 13.5);
          Ln(16, 16.5, 18.8, 16.5);
        end;
      ikReset:
        Arc(12, 13, 6.5, 250, -55, True);
      ikBg:
        begin
          Brackets;
          RoundBox(7, 7, 17, 17, 1.3);
        end;
      ikPdf:
        begin
          Poly([6, 3, 14, 3, 19, 8, 19, 21, 6, 21], True, False);
          Poly([14, 3, 14, 8, 19, 8], False, False);
          Ln(9, 13, 16, 13);
          Ln(9, 17, 16, 17);
        end;
      ikImage:
        begin
          RoundBox(3, 5, 21, 19, 1.6);
          Dot(8, 9.5, 1.25);
          Poly([4.2, 17.5, 9, 12.2, 14, 16.2, 17, 13.2, 19.8, 16], False, False);
        end;
      ikExport:
        begin
          Poly([4, 13, 4, 20, 20, 20, 20, 13], False, False);
          Ln(12, 15, 12, 4);
          Poly([8, 8, 12, 4, 16, 8], False, False);
        end;
    end;
  finally
    if Brush <> nil then GdipDeleteBrush(Brush);
    if Pen <> nil then GdipDeletePen(Pen);
    if G <> nil then GdipDeleteGraphics(G);
  end;
end;

procedure TIconButton.DrawGlyph(C: TCanvas; R: TRect; AColor: TColor; AThick: Integer);
begin
  {$IFDEF MSWINDOWS}
  if (R.Right > R.Left) and (R.Bottom > R.Top) and EnsureGdiplus then
  begin
    DrawGlyphGdiplus(C, R, AColor, AThick);
    Exit;
  end;
  {$ENDIF}
  DrawGlyphGdi(C, R, AColor, AThick);
end;

procedure TIconButton.DoPaint(Sender: TObject);
var
  TileR, GlyphR, PillR: TRect;
  T, TX, TY, TW, TH, CX, GSize, StartX, TotalW: Integer;
  TileBG, GlyphCol, CapCol: TColor;
begin
  Canvas.Brush.Style := bsSolid;
  Canvas.Brush.Color := FBackColor;
  Canvas.FillRect(ClientRect);
  Canvas.Font.Name := 'Microsoft YaHei UI';

  if FLayout = ilPill then
  begin
    PillR := Rect(1, 2, Width - 1, Height - 2);
    if FHover then TileBG := FHotTileColor else TileBG := FTileColor;
    Canvas.Pen.Style := psClear;
    Canvas.Brush.Color := TileBG;
    Canvas.RoundRect(PillR, 18, 18);
    GSize := Min(24, Height - 12);
    GlyphR := Rect(14, (Height - GSize) div 2, 14 + GSize, (Height - GSize) div 2 + GSize);
    DrawGlyph(Canvas, GlyphR, FActiveIconColor, 2);
    Canvas.Brush.Style := bsClear;
    Canvas.Font.Height := -14;
    Canvas.Font.Style := [fsBold];
    Canvas.Font.Color := FActiveIconColor;
    TW := Canvas.TextWidth(FCaption);
    TH := Canvas.TextHeight('国Ag');
    Canvas.TextOut(14 + GSize + 10 + (Width - (14 + GSize + 10) - 12 - TW) div 2,
      (Height - TH) div 2, FCaption);
    Exit;
  end;

  if FLayout = ilNav then
  begin
    { 顶栏横向导航 / 操作按钮：图标 + 文字一行，选中或主按钮为实心圆角块 }
    if FActive then
    begin
      if FHover then TileBG := FHotTileColor else TileBG := FActiveTileColor;
      GlyphCol := FActiveIconColor;
      CapCol := FActiveIconColor;
    end
    else
    begin
      if FHover then TileBG := FHotTileColor else TileBG := FTileColor;
      if FHover then
      begin
        GlyphCol := FActiveTileColor;
        CapCol := FActiveTileColor;
      end
      else
      begin
        GlyphCol := FIconColor;
        CapCol := FIconColor;
      end;
    end;
    PillR := Rect(0, 0, Width, Height);
    Canvas.Brush.Style := bsSolid;
    Canvas.Brush.Color := TileBG;
    if FOutline and not FActive then
    begin
      Canvas.Pen.Style := psSolid;
      Canvas.Pen.Color := ColBorder;
      Canvas.Pen.Width := 1;
    end
    else
      Canvas.Pen.Style := psClear;
    Canvas.RoundRect(PillR, 20, 20);
    GSize := 18;
    Canvas.Font.Height := -13;
    if FActive then Canvas.Font.Style := [fsBold] else Canvas.Font.Style := [];
    TW := Canvas.TextWidth(FCaption);
    TH := Canvas.TextHeight('国');
    TotalW := GSize + 6 + TW;
    StartX := (Width - TotalW) div 2;
    GlyphR := Rect(StartX, (Height - GSize) div 2, StartX + GSize,
      (Height - GSize) div 2 + GSize);
    DrawGlyph(Canvas, GlyphR, GlyphCol, 2);
    Canvas.Brush.Style := bsClear;
    Canvas.Pen.Style := psClear;
    Canvas.Font.Color := CapCol;
    Canvas.TextOut(StartX + GSize + 6, (Height - TH) div 2, FCaption);
    Exit;
  end;

  if FLayout = ilTile then
  begin
    T := 42;
    TX := (Width - T) div 2;
    TY := 2;
    TileR := Rect(TX, TY, TX + T, TY + T);
    if FHover then
    begin
      TileBG := FHotTileColor;
      GlyphCol := FIconColor;
      CapCol := FIconColor;
    end
    else
    begin
      TileBG := FTileColor;
      GlyphCol := FIconColor;
      CapCol := ColText;
    end;
    Canvas.Pen.Style := psClear;
    Canvas.Brush.Style := bsSolid;
    Canvas.Brush.Color := TileBG;
    Canvas.RoundRect(TileR, 24, 24);
    GlyphR := Rect(TX + 9, TY + 9, TX + T - 9, TY + T - 9);
    DrawGlyph(Canvas, GlyphR, GlyphCol, 2);
    Canvas.Brush.Style := bsClear;
    Canvas.Font.Height := -11;
    Canvas.Font.Style := [];
    Canvas.Font.Color := CapCol;
    TW := Canvas.TextWidth(FCaption);
    Canvas.TextOut((Width - TW) div 2, 46, FCaption);
    Exit;
  end;

  { 工具条：图标块 + 下方文字 }
  T := 30;
  TX := (Width - T) div 2;
  TY := 3;
  TileR := Rect(TX, TY, TX + T, TY + T);
  if FActive then
  begin
    if FHover then
    begin
      TileBG := FHotTileColor;
      CapCol := FHotTileColor;
    end
    else
    begin
      TileBG := FActiveTileColor;
      CapCol := FActiveTileColor;
    end;
    GlyphCol := FActiveIconColor;
  end
  else if FHover then
  begin
    TileBG := FHotTileColor;
    GlyphCol := FActiveTileColor;
    CapCol := FActiveTileColor;
  end
  else
  begin
    TileBG := FTileColor;
    GlyphCol := FIconColor;
    CapCol := FIconColor;
  end;
  Canvas.Pen.Style := psClear;
  Canvas.Brush.Style := bsSolid;
  Canvas.Brush.Color := TileBG;
  Canvas.RoundRect(TileR, 20, 20);
  GlyphR := Rect(TX + 6, TY + 6, TX + T - 6, TY + T - 6);
  DrawGlyph(Canvas, GlyphR, GlyphCol, 2);
  Canvas.Brush.Style := bsClear;
  Canvas.Font.Height := -10;
  if FActive then Canvas.Font.Style := [fsBold] else Canvas.Font.Style := [];
  Canvas.Font.Color := CapCol;
  TW := Canvas.TextWidth(FCaption);
  Canvas.TextOut((Width - TW) div 2, 36, FCaption);
end;

{ 单元格内截断文字并追加省略号 }
function FitText(ACanvas: TCanvas; const S: string; AMaxW: Integer): string;
begin
  Result := S;
  if AMaxW <= 0 then Exit('');
  while (Length(Result) > 0) and (ACanvas.TextWidth(Result + '…') > AMaxW) do
  begin
    repeat
      Delete(Result, Length(Result), 1);
    until (Result = '') or ((Ord(Result[Length(Result)]) and $C0) <> $80);
  end;
  if Result <> S then Result := Result + '…';
end;

function NewDlgButton(AOwner: TComponent; AParent: TWinControl;
  X, Y, W, H: Integer; const ACaption: string; APrimary: Boolean = False;
  ADanger: Boolean = False): TFlatButton;
begin
  Result := TFlatButton.Create(AOwner);
  Result.Parent := AParent;
  Result.SetBounds(X, Y, W, H);
  Result.Caption := ACaption;
  StyleFlatButton(Result, APrimary, UIAccent, UIAccentHot, ADanger);
  Result.Radius := 6;
  if H <= 24 then Result.FontHeight := -11
  else if H <= 30 then Result.FontHeight := -12
  else Result.FontHeight := -13;
end;

function CategoryColor(const ACat: string): TColor;
begin
  if SameText(ACat, '证明') then Result := RGBToColor(47, 124, 246)
  else if SameText(ACat, '合同') then Result := RGBToColor(28, 160, 110)
  else if SameText(ACat, '发票') then Result := RGBToColor(235, 140, 40)
  else if SameText(ACat, '证件') then Result := RGBToColor(140, 90, 220)
  else Result := RGBToColor(112, 122, 138);
end;

{ OCR 文本首行摘录，用作归档对话框中“识别内容”提示 }
function OcrExcerpt(const AText: string; AMax: Integer): string;
begin
  Result := Trim(AText);
  Result := StringReplace(Result, #13#10, ' ', [rfReplaceAll]);
  Result := StringReplace(Result, #10, ' ', [rfReplaceAll]);
  Result := StringReplace(Result, #13, ' ', [rfReplaceAll]);
  Result := StringReplace(Result, #9, ' ', [rfReplaceAll]);
  Result := Trim(Result);
  while Pos('  ', Result) > 0 do
    Result := StringReplace(Result, '  ', ' ', [rfReplaceAll]);
  if Length(Result) > AMax then Result := Copy(Result, 1, AMax) + '…';
end;

{ 弹出“保存并归档”对话框：标题 + 目标分类（可输入新分类）；OCR 识别为可选按钮，不阻塞打开 }
function TMainForm.AskArchiveInfo(const ARoot, ADefaultTitle,
  ADefaultCat: string; const ACats: TStringArray;
  out ATitle, ACat: string; const AOcrInfo: string): Boolean;
var
  Dlg: TForm;
  LblTitle, LblCat, LblRoot, LblInfo: TLabel;
  EdtTitle: TEdit;
  CmbCat: TComboBox;
  BtnOk, BtnCancel, BtnOcr: TFlatButton;
  I: Integer;
begin
  Result := False;
  ATitle := '';
  ACat := '';
  Dlg := TForm.CreateNew(Self);
  try
    Dlg.Font.Assign(Font);
    Dlg.Caption := '保存并归档';
    Dlg.BorderStyle := bsDialog;
    Dlg.Position := poOwnerFormCenter;
    Dlg.ClientWidth := 448;
    Dlg.ClientHeight := 292;

    LblTitle := TLabel.Create(Dlg);
    LblTitle.Parent := Dlg;
    LblTitle.SetBounds(20, 16, 300, 18);
    LblTitle.Caption := '文档标题（作为归档文件名）';

    EdtTitle := TEdit.Create(Dlg);
    EdtTitle.Parent := Dlg;
    EdtTitle.SetBounds(20, 40, 408, 28);
    EdtTitle.Text := ADefaultTitle;

    LblCat := TLabel.Create(Dlg);
    LblCat.Parent := Dlg;
    LblCat.SetBounds(20, 78, 380, 18);
    LblCat.Caption := '归档分类（可下拉选择，或直接输入新分类名）';

    CmbCat := TComboBox.Create(Dlg);
    CmbCat.Parent := Dlg;
    CmbCat.Style := csDropDown;
    CmbCat.SetBounds(20, 102, 408, 28);
    for I := 0 to High(ACats) do CmbCat.Items.Add(ACats[I]);
    CmbCat.Text := ADefaultCat;

    LblInfo := TLabel.Create(Dlg);
    LblInfo.Parent := Dlg;
    LblInfo.SetBounds(20, 138, 408, 56);
    LblInfo.AutoSize := False;
    LblInfo.WordWrap := True;
    LblInfo.Font.Color := RGBToColor(28, 110, 70);
    LblInfo.Caption := AOcrInfo;

    BtnOcr := NewDlgButton(Dlg, Dlg, 20, 204, 132, 32, 'OCR 智能识别');
    FArcDlgEdtTitle := EdtTitle;
    FArcDlgCmbCat := CmbCat;
    FArcDlgLblInfo := LblInfo;
    BtnOcr.OnClick := @ArchiveOcrBtnClick;

    BtnOk := NewDlgButton(Dlg, Dlg, 256, 204, 84, 32, '归档', True);
    BtnOk.Default := True;
    BtnOk.ModalResult := mrOk;

    BtnCancel := NewDlgButton(Dlg, Dlg, 348, 204, 80, 32, '取消');
    BtnCancel.Cancel := True;
    BtnCancel.ModalResult := mrCancel;

    LblRoot := TLabel.Create(Dlg);
    LblRoot.Parent := Dlg;
    LblRoot.SetBounds(20, 246, 408, 32);
    LblRoot.AutoSize := False;
    LblRoot.WordWrap := True;
    LblRoot.Font.Height := -11;
    LblRoot.Font.Color := ColMuted;
    LblRoot.Caption := '归档位置：' + IncludeTrailingPathDelimiter(ARoot);

    try
      Dlg.ActiveControl := EdtTitle;
      Dlg.ShowModal;
      if Dlg.ModalResult <> mrOk then Exit;
      ATitle := Trim(EdtTitle.Text);
      if ATitle = '' then ATitle := ADefaultTitle;
      ACat := SanitizeCategoryName(CmbCat.Text);
      Result := True;
    finally
      FArcDlgEdtTitle := nil;
      FArcDlgCmbCat := nil;
      FArcDlgLblInfo := nil;
    end;
  finally
    Dlg.Free;
  end;
end;

procedure TMainForm.ArchiveOcrBtnClick(Sender: TObject);
var
  T, C, Info: string;
begin
  if (FArcDlgEdtTitle = nil) or (FDoc.PageCount = 0) then Exit;
  Screen.Cursor := crHourGlass;
  try
    OcrSuggestForArchive(T, C, Info);
  finally
    Screen.Cursor := crDefault;
  end;
  if T <> '' then FArcDlgEdtTitle.Text := T;
  if C <> '' then FArcDlgCmbCat.Text := C;
  if FArcDlgLblInfo <> nil then FArcDlgLblInfo.Caption := Info;
end;

procedure TMainForm.OcrSuggestForArchive(out ATitle, ACat, AInfo: string);
var
  PIdx: Integer;
  P: TScanPage;
  Img: TFPCustomImage;
  Res: TOcrResult;
  Ana: TOcrAnalysis;
  Excerpt: string;
begin
  ATitle := '';
  ACat := '';
  AInfo := '';
  if FDoc.PageCount = 0 then
  begin
    AInfo := '当前没有可识别的页面。';
    Exit;
  end;
  PIdx := PageList.ItemIndex;
  if (PIdx < 0) or (PIdx >= FDoc.PageCount) then PIdx := 0;
  P := FDoc[PIdx];
  Img := P.Corrected;
  if Img = nil then Img := P.Image;
  if Img = nil then
  begin
    AInfo := '当前页没有可识别的图像。';
    Exit;
  end;
  SetStatus(Format('正在 OCR 识别第 %d/%d 页，用于智能填写保存文件名…',
    [PIdx + 1, FDoc.PageCount]));
  Application.ProcessMessages;
  if OcrImage(Img, Res) and (Trim(Res.Text) <> '') then
  begin
    Ana := AnalyzeOcrText(Res.Text);
    ATitle := Ana.Title;
    ACat := Ana.Category;
    Excerpt := OcrExcerpt(Res.Text, 32);
    AInfo := Format('OCR 已识别（第 %d 页）：%s', [PIdx + 1, Ana.Summary]);
    if Excerpt <> '' then
      AInfo := AInfo + LineEnding + '内容摘录：' + Excerpt;
    AInfo := AInfo + LineEnding +
      '已据此预填标题与分类，可直接改成你想要的文件名。';
  end
  else if Res.Error <> '' then
    AInfo := '未能自动 OCR：' + Res.Error + LineEnding + '请直接填写你想要的文件名。'
  else
    AInfo := '未从当前页识别到文字，请直接填写你想要的文件名。';
end;

{ 选择目标分类（用于已有文档移动分类） }
function AskCategoryDialog(AOwner: TComponent; const ACaption: string;
  const ACats: TStringArray; const ACurrent: string): string;
var
  Dlg: TForm;
  Lbl: TLabel;
  List: TListBox;
  BtnOk, BtnCancel: TFlatButton;
  I: Integer;
begin
  Result := '';
  Dlg := TForm.CreateNew(AOwner);
  try
    if AOwner is TForm then Dlg.Font.Assign(TForm(AOwner).Font);
    Dlg.Caption := ACaption;
    Dlg.BorderStyle := bsDialog;
    Dlg.Position := poOwnerFormCenter;
    Dlg.ClientWidth := 340;
    Dlg.ClientHeight := 340;

    Lbl := TLabel.Create(Dlg);
    Lbl.Parent := Dlg;
    Lbl.SetBounds(16, 14, 300, 18);
    Lbl.Caption := '选择目标分类：';

    List := TListBox.Create(Dlg);
    List.Parent := Dlg;
    List.SetBounds(16, 40, 308, 236);
    List.ItemHeight := 28;
    for I := 0 to High(ACats) do
    begin
      List.Items.Add(ACats[I]);
      if SameText(ACats[I], ACurrent) then List.ItemIndex := I;
    end;

    BtnOk := NewDlgButton(Dlg, Dlg, 160, 292, 80, 32, '确定', True);
    BtnOk.Default := True;
    BtnOk.ModalResult := mrOk;

    BtnCancel := NewDlgButton(Dlg, Dlg, 246, 292, 80, 32, '取消');
    BtnCancel.Cancel := True;
    BtnCancel.ModalResult := mrCancel;

    Dlg.ShowModal;
    if Dlg.ModalResult <> mrOk then Exit;
    if (List.ItemIndex >= 0) and (List.ItemIndex <= High(ACats)) then
      Result := ACats[List.ItemIndex];
  finally
    Dlg.Free;
  end;
end;

{ 从归档库读取封面缩略图 PNG 并转为 TBitmap }
function LoadThumbBitmap(const AFile: string): TBitmap;
var
  FImg: TFPMemoryImage;
  Reader: TFPReaderPNG;
  Stream: TFileStream;
  Intf: TLazIntfImage;
  X, Y: Integer;
begin
  Result := nil;
  if not FileExists(AFile) then Exit;
  FImg := TFPMemoryImage.Create(0, 0);
  Reader := TFPReaderPNG.Create;
  Stream := nil;
  try
    try
      Stream := TFileStream.Create(AFile, fmOpenRead or fmShareDenyWrite);
      FImg.LoadFromStream(Stream, Reader);
    except
      Exit;
    end;
    if (FImg.Width <= 0) or (FImg.Height <= 0) then Exit;
    Result := TBitmap.Create;
    Result.SetSize(FImg.Width, FImg.Height);
    Intf := Result.CreateIntfImage;
    try
      for Y := 0 to FImg.Height - 1 do
        for X := 0 to FImg.Width - 1 do
          Intf.Colors[X, Y] := FImg.Colors[X, Y];
      Result.LoadFromIntfImage(Intf);
    finally
      Intf.Free;
    end;
  finally
    Stream.Free;
    Reader.Free;
    FImg.Free;
  end;
end;

{ TMainForm }

constructor TMainForm.Create(TheOwner: TComponent);
var
  I: Integer;
begin
  inherited Create(TheOwner);
  if Application.OnException = nil then
    Application.OnException := @HandleUnhandledException;
  FDoc := TScanDocument.Create;
  FSettings := DefaultCorrectionSettings;
  FPreviewBmp := TBitmap.Create;
  FPreviewScale := 1;
  FDisplayImg := nil;
  FCompareImg := nil;
  FCompareMode := False;
  FZoom := 1;
  FPickMode := 0;
  FPickBtn := nil;
  FCurrentPageIndex := -1;
  FCurrentView := pvHome;
  FWorkForm := nil;
  FWorkStatus := nil;
  FRoot := '';
  FSelectedCat := '';
  FSelArchIdx := -1;
  FHoverCard := -1;
  FEmptyHover := False;
  FillChar(FEmptyBtnR, SizeOf(FEmptyBtnR), 0);
  FCatHover := -1;
  FPageHover := -1;
  SetLength(FSidebarCounts, 0);
  FFromArchive := False;
  FThumbIds := TStringList.Create;
  FThumbIds.CaseSensitive := False;
  FThumbIds.Sorted := False;
  FPhoneDlg := nil;
  FPhoneDlgUrl := nil;
  FPhoneDlgStatus := nil;
  FPhoneUrl := '';
  FPhoneOtherUrls := '';
  FPhoneUploadSeq := 0;
  FPhoneServer := TPhoneServer.Create;
  FPhoneTimer := TTimer.Create(Self);
  FPhoneTimer.Enabled := False;
  FPhoneTimer.Interval := 800;
  FPhoneTimer.OnTimer := @PhoneTimerTimer;
  FCameraForm := nil;
  FPrefillTitle := '';
  FPrefillCat := '';
  FLastOcrSummary := '';
  FOcrDlg := nil;
  SetLength(FLastOcrTable.Rows, 0);
  FLastOcrTable.ColCount := 0;
  FInputDlgCamInfo := nil;
  FInputDlgCamBtn := nil;
  FInputDlgBtPath := nil;
  FInputDlgBtStatus := nil;
  FBtDir := '';
  FBtImported := 0;
  FBtBusy := False;
  FBtDone := TStringList.Create;
  FBtDone.CaseSensitive := False;
  FBtSeen := TStringList.Create;
  FBtTimer := TTimer.Create(Self);
  FBtTimer.Enabled := False;
  FBtTimer.Interval := 1200;
  FBtTimer.OnTimer := @BtTimerTimer;

  { 读取配置（settings.ini / input.ini）并同步到界面默认值 }
  FConfig := LoadAppConfig;
  Constraints.MinWidth := 1140;
  Constraints.MinHeight := 680;
  FSettings := DefaultCorrectionSettings;
  FSettings.AutoCrop := FConfig.OneKeyAutoCrop;
  FSettings.RemoveBackground := FConfig.OneKeyRemoveBg;
  if FConfig.OutputDir = '' then
    FConfig.OutputDir := IncludeTrailingPathDelimiter(ExtractFilePath(ParamStr(0))) + 'output';
  if FConfig.CameraCaptureDir = '' then
    FConfig.CameraCaptureDir := IncludeTrailingPathDelimiter(ExtractFilePath(ParamStr(0))) + 'camera_captures';
  if FConfig.BluetoothDir = '' then
    FConfig.BluetoothDir := DefaultBluetoothDir;
  if (FConfig.CorrectionMode < 0) or (FConfig.CorrectionMode > 2) then
    FConfig.CorrectionMode := 0;
  FSettings.Mode := TCorrectionMode(FConfig.CorrectionMode);

  ApplyTheme;
  BuildHomeButtons;
  BuildDynamicButtons;
  ShowView(pvHome);
  { 命令行传入的文档延迟到主窗口显示后再打开，错误提示不会阻塞启动 }
  for I := 1 to ParamCount do
    if (ParamStr(I) <> '') and (Copy(ParamStr(I), 1, 2) <> '--') then
    begin
      Application.QueueAsyncCall(@AutoOpenCommandLine, 0);
      Break;
    end;
  { 命令行 --phone 可直接启动手机扫描联动服务并打开联动窗口；--camera 直接打开摄像头拍照 }
  for I := 1 to ParamCount do
  begin
    if SameText(ParamStr(I), '--phone') then
      Application.QueueAsyncCall(@AutoStartPhone, 0)
    else if SameText(ParamStr(I), '--camera') then
      Application.QueueAsyncCall(@AutoStartCamera, 0);
  end;
  InitBluetoothWatch;
end;

procedure TMainForm.HandleUnhandledException(Sender: TObject; E: Exception);
begin
  AppendAppLog('未处理异常: ' + E.ClassName + ': ' + E.Message);
  Application.ShowException(E);
end;

procedure TMainForm.AutoOpenCommandLine(AData: PtrInt);
var
  SL: TStringList;
  I: Integer;
begin
  SL := TStringList.Create;
  try
    for I := 1 to ParamCount do
      if (ParamStr(I) <> '') and (Copy(ParamStr(I), 1, 2) <> '--') then
        SL.Add(ParamStr(I));
    if SL.Count > 0 then
      OpenPaths(SL);
  finally
    SL.Free;
  end;
end;

procedure TMainForm.AutoStartPhone(AData: PtrInt);
begin
  if (FPhoneServer <> nil) and not FPhoneServer.Active then
    BtnPhoneClick(nil);
end;

procedure TMainForm.AutoStartCamera(AData: PtrInt);
begin
  BtnOpenCameraClick(nil);
end;

destructor TMainForm.Destroy;
var
  I: Integer;
begin
  FEnhanceBase.Free;
  FEnhanceBase := nil;
  FEnhanceBaseSrc := nil;
  FEnhanceBasePage := nil;
  FWorkStatus := nil;
  if FWorkForm <> nil then
  begin
    if PageWork.Parent = FWorkForm then
    begin
      PageWork.Visible := False;
      PageWork.Parent := Self;
    end;
    FreeAndNil(FWorkForm);
  end;
  if FBtTimer <> nil then
  begin
    FBtTimer.Enabled := False;
    FBtTimer.OnTimer := nil;
    FreeAndNil(FBtTimer);
  end;
  if FCameraForm <> nil then
    FreeAndNil(FCameraForm);
  if FBtDone <> nil then
    FreeAndNil(FBtDone);
  if FBtSeen <> nil then
    FreeAndNil(FBtSeen);
  if FPhoneTimer <> nil then
  begin
    FPhoneTimer.Enabled := False;
    FPhoneTimer.OnTimer := nil;
    FreeAndNil(FPhoneTimer);
  end;
  if FPhoneServer <> nil then
  begin
    FPhoneServer.Stop;
    FreeAndNil(FPhoneServer);
  end;
  if FPhoneDlg <> nil then
    FreeAndNil(FPhoneDlg);
  if FOcrDlg <> nil then
    FreeAndNil(FOcrDlg);
  if FThumbIds <> nil then
  begin
    for I := 0 to FThumbIds.Count - 1 do
      FThumbIds.Objects[I].Free;
    FThumbIds.Free;
  end;
  FPreviewBmp.Free;
  FDoc.Free;
  inherited Destroy;
end;

procedure TMainForm.ApplyTheme;
begin
  Color := ColBg;
  TopPanel.Color := clWhite;
  PageHome.Color := ColBg;
  PageWork.Color := ColBg;
  HomeSidebar.Color := clWhite;
  HomeSideHead.Color := clWhite;
  HomeSideBottom.Color := clWhite;
  HomeMain.Color := ColBg;
  HomeHeader.Color := ColBg;
  ArchiveScroll.Color := ColBg;
  ArchiveScroll.BorderStyle := bsNone;
  CatList.Color := clWhite;
  LeftPanel.Color := clWhite;
  PageHead.Color := clWhite;
  PageList.Color := clWhite;
  CenterHost.Color := ColBg;
  CenterBar.Color := ColBg;
  PreviewScroll.BorderStyle := bsNone;
  PreviewScroll.Color := RGBToColor(226, 231, 239);
  BottomPanel.Color := ColBg;

  LabelHomeTitle.Font.Color := ColText;
  LabelHomeTitle.Font.Height := -20;
  LabelCatTitle.Font.Color := ColText;
  LabelPages.Font.Color := ColText;
  LabelDocInfo.Font.Color := ColMuted;
  LabelDocInfo.Font.Height := -12;
  LabelDocInfo.Alignment := taRightJustify;
  StatusBar.Color := clWhite;

  LabelHomeSub.ParentFont := False;
  LabelHomeSub.Font.Height := -12;
  LabelHomeSub.Font.Color := ColMuted;
  LabelRoot.ParentFont := False;
  LabelRoot.Font.Height := -12;
  LabelRoot.Font.Color := ColMuted;

  CatList.Font.Height := -14;
  CatList.ItemHeight := 40;
  PageList.Font.Height := -14;
  PageList.ItemHeight := 42;
end;

function TMainForm.NewFlatButton(AParent: TWinControl; const ACaption: string;
  ALeft, ATop, AWidth, AHeight: Integer; ABase, AHot, ATextColor: TColor;
  ABold, ARightAnchored, AOutline: Boolean): TFlatButton;
begin
  Result := TFlatButton.Create(Self);
  Result.Parent := AParent;
  Result.Caption := ACaption;
  Result.Width := AWidth;
  Result.Height := AHeight;
  Result.Top := ATop;
  Result.Left := ALeft;
  Result.BaseColor := ABase;
  Result.HotColor := AHot;
  Result.TextColor := ATextColor;
  Result.Bold := ABold;
  Result.Outline := AOutline;
  Result.Radius := 8;
  if ARightAnchored then
    Result.Anchors := [akTop, akRight];
end;

function TMainForm.NewIconButton(AParent: TWinControl; AIcon: TIconKind;
  const ACaption: string; ALeft, ATop, AWidth, AHeight: Integer;
  ALayout: TIconLayout; ABack, ATile, AIconColor, AHotTile, AActiveTile,
  AActiveIcon: TColor; ARightAnchored: Boolean): TIconButton;
begin
  Result := TIconButton.Create(Self);
  Result.Parent := AParent;
  Result.Icon := AIcon;
  Result.Caption := ACaption;
  Result.Layout := ALayout;
  Result.BackColor := ABack;
  Result.TileColor := ATile;
  Result.IconColor := AIconColor;
  Result.HotTileColor := AHotTile;
  Result.ActiveTileColor := AActiveTile;
  Result.ActiveIconColor := AActiveIcon;
  Result.Width := AWidth;
  Result.Height := AHeight;
  Result.Top := ATop;
  Result.Left := ALeft;
  if ARightAnchored then
    Result.Anchors := [akTop, akRight];
end;

procedure TMainForm.BuildHomeButtons;
var
  D: TPanel;
begin
  { 顶栏品牌标识 }
  FLogoBox := TPaintBox.Create(Self);
  FLogoBox.Parent := TopPanel;
  FLogoBox.SetBounds(18, 14, 36, 36);
  FLogoBox.Anchors := [akTop, akLeft];
  FLogoBox.OnPaint := @LogoBoxPaint;

  { 细分割线：顶栏底部、侧栏右侧、首页头部底部 }
  D := TPanel.Create(Self);
  D.Parent := TopPanel;
  D.Align := alBottom;
  D.Height := 1;
  D.BevelOuter := bvNone;
  D.Color := ColBorder;
  D.ParentColor := False;
  D.Caption := '';

  D := TPanel.Create(Self);
  D.Parent := HomeSidebar;
  D.Align := alRight;
  D.Width := 1;
  D.BevelOuter := bvNone;
  D.Color := ColBorder;
  D.ParentColor := False;
  D.Caption := '';

  D := TPanel.Create(Self);
  D.Parent := HomeHeader;
  D.Align := alBottom;
  D.Height := 1;
  D.BevelOuter := bvNone;
  D.Color := ColBorder;
  D.ParentColor := False;
  D.Caption := '';

  { 侧栏底部：新建分类（主色）与更改归档位置（描边） }
  BtnNewCat := NewFlatButton(HomeSideBottom, '＋ 新建分类', 12, 6, 172, 34,
    ColAccent, ColAccentHot, clWhite, True, False, False);
  BtnNewCat.OnClick := @BtnNewCatClick;
  BtnChangeRoot := NewFlatButton(HomeSideBottom, '更改归档位置…', 12, 46, 172, 32,
    clWhite, ColNavHot, ColText, False, False, True);
  BtnChangeRoot.OnClick := @BtnChangeRootClick;
  LabelRoot.SetBounds(12, 86, 172, 54);
  LabelRoot.AutoSize := False;

  { 首页头部操作按钮（右侧锚定） }
  BtnArchOpen := NewFlatButton(HomeHeader, '打开编辑', 728, 16, 88, 32,
    ColAccent, ColAccentHot, clWhite, True, True, False);
  BtnArchOpen.OnClick := @BtnArchOpenClick;
  BtnArchMove := NewFlatButton(HomeHeader, '移动分类…', 824, 16, 92, 32,
    clWhite, ColNavHot, ColText, False, True, True);
  BtnArchMove.OnClick := @BtnArchMoveClick;
  BtnArchDelete := NewFlatButton(HomeHeader, '删除', 924, 16, 64, 32,
    clWhite, RGBToColor(253, 236, 236), RGBToColor(217, 58, 58), False, True, True);
  BtnArchDelete.OnClick := @BtnArchDeleteClick;
  BtnArchFolder := NewFlatButton(HomeHeader, '打开文件夹', 996, 16, 92, 32,
    clWhite, ColNavHot, ColText, False, True, True);
  BtnArchFolder.OnClick := @BtnArchFolderClick;

  { 发票 / 票据归档与多张合并打印入口 }
  FBtnInvoice := NewFlatButton(HomeHeader, '发票打印 / 归档', 588, 16, 132, 32,
    clWhite, ColNavHot, ColAccent, True, True, True);
  FBtnInvoice.OnClick := @BtnInvoiceClick;

  { 缩放按钮（工作台弹窗打开时移入弹窗工具条） }
  BtnZoomOut := NewFlatButton(CenterBar, '−', 976, 13, 30, 26,
    clWhite, ColNavHot, ColText, True, True, True);
  BtnZoomOut.Radius := 6;
  BtnZoomOut.OnClick := @BtnZoomOutClick;
  BtnZoomFit := NewFlatButton(CenterBar, '适应', 1012, 13, 54, 26,
    clWhite, ColNavHot, ColText, False, True, True);
  BtnZoomFit.Radius := 6;
  BtnZoomFit.OnClick := @BtnZoomFitClick;
  BtnZoomIn := NewFlatButton(CenterBar, '+', 1072, 13, 30, 26,
    clWhite, ColNavHot, ColText, True, True, True);
  BtnZoomIn.Radius := 6;
  BtnZoomIn.OnClick := @BtnZoomInClick;

  CatList.OnMouseMove := @CatListMouseMove;
  CatList.OnMouseLeave := @CatListMouseLeave;
  PageList.OnMouseMove := @PageListMouseMove;
  PageList.OnMouseLeave := @PageListMouseLeave;
end;

procedure TMainForm.LogoBoxPaint(Sender: TObject);
{$IFDEF MSWINDOWS}
var
  HIcon: PtrUInt;
begin
  if FLogoBox = nil then Exit;
  FLogoBox.Canvas.Brush.Style := bsSolid;
  FLogoBox.Canvas.Brush.Color := TopPanel.Color;
  FLogoBox.Canvas.Pen.Style := psClear;
  FLogoBox.Canvas.FillRect(FLogoBox.ClientRect);
  { 直接使用程序内嵌的紫竹应用图标，保证顶栏与 exe/任务栏完全一致 }
  HIcon := WinLoadImage(PtrUInt(HInstance), 'MAINICON', IMAGE_ICON, 36, 36, LR_DEFAULTCOLOR);
  if HIcon <> 0 then
  begin
    WinDrawIconEx(PtrUInt(FLogoBox.Canvas.Handle), 0, 0, HIcon, 36, 36, 0, 0, DI_NORMAL);
    WinDestroyIcon(HIcon);
  end;
end;
{$ELSE}
begin
  if FLogoBox = nil then Exit;
  FLogoBox.Canvas.Brush.Style := bsSolid;
  FLogoBox.Canvas.Brush.Color := TopPanel.Color;
  FLogoBox.Canvas.Pen.Style := psClear;
  FLogoBox.Canvas.FillRect(FLogoBox.ClientRect);
end;
{$ENDIF}

procedure TMainForm.BuildDynamicButtons;
var
  R, X: Integer;
begin
  { 顶栏导航：横向胶囊式标签 }
  FBtnNavHome := NewIconButton(TopPanel, ikHome, '归档库', 68, 12, 92, 40,
    ilNav, clWhite, clWhite, ColText, ColNavHot, ColAccent, clWhite);
  FBtnNavHome.OnClick := @NavHomeClick;
  FBtnNavWork := NewIconButton(TopPanel, ikWork, '工作台', 168, 12, 96, 40,
    ilNav, clWhite, clWhite, ColText, ColNavHot, ColAccent, clWhite);
  FBtnNavWork.OnClick := @NavWorkClick;

  { 顶部右侧操作区（随窗口宽度右对齐）：次按钮白底描边，主按钮实心 }
  R := TopPanel.ClientWidth;
  X := R - 16;
  Dec(X, 112);
  FBtnTopArchive := NewIconButton(TopPanel, ikArchive, '保存并归档', X, 12, 112, 40,
    ilNav, clWhite, clWhite, clWhite, ColGreenHot, ColGreen, clWhite, True);
  FBtnTopArchive.Active := True;
  FBtnTopArchive.OnClick := @BtnSaveArchiveClick;

  Dec(X, 8 + 112);
  FBtnTopOpen := NewIconButton(TopPanel, ikImport, '导入扫描件', X, 12, 112, 40,
    ilNav, clWhite, clWhite, clWhite, ColAccentHot, ColAccent, clWhite, True);
  FBtnTopOpen.Active := True;
  FBtnTopOpen.OnClick := @BtnOpenClick;

  Dec(X, 8 + 96);
  FBtnTopBatch := NewIconButton(TopPanel, ikBatch, '批量处理', X, 12, 96, 40,
    ilNav, clWhite, clWhite, ColText, ColNavHot, ColAccent, clWhite, True);
  FBtnTopBatch.Outline := True;
  FBtnTopBatch.OnClick := @BtnBatchClick;

  Dec(X, 8 + 96);
  FBtnTopPhone := NewIconButton(TopPanel, ikPhone, '多端输入', X, 12, 96, 40,
    ilNav, clWhite, clWhite, ColText, ColNavHot, ColAccent, clWhite, True);
  FBtnTopPhone.Outline := True;
  FBtnTopPhone.OnClick := @BtnPhoneClick;

  Dec(X, 8 + 76);
  FBtnTopSettings := NewIconButton(TopPanel, ikSettings, '设置', X, 12, 76, 40,
    ilNav, clWhite, clWhite, ColText, ColNavHot, ColAccent, clWhite, True);
  FBtnTopSettings.Outline := True;
  FBtnTopSettings.OnClick := @BtnSettingsClick;

  Dec(X, 8 + 76);
  FBtnTopPrint := NewIconButton(TopPanel, ikPrint, '打印', X, 12, 76, 40,
    ilNav, clWhite, clWhite, ColText, ColNavHot, ColAccent, clWhite, True);
  FBtnTopPrint.Outline := True;
  FBtnTopPrint.OnClick := @BtnPrintClick;

  { 一键处理当前页（按设置中心「一键处理方式」自动执行）：金色实心图标按钮，位于第一行校直/矫正组末尾 }
  FBtnQuickFix := NewIconButton(CenterBar, ikAutoFix, '一键处理', 618, 4, 60, 50,
    ilTop, clWhite, RGBToColor(238, 146, 20), clWhite, RGBToColor(206, 118, 8),
    RGBToColor(238, 146, 20), clWhite, False);
  FBtnQuickFix.Active := True;
  FBtnQuickFix.OnClick := @BtnAutoFixClick;

  { 画布上方：OCR 与智能处理快捷图标按钮（与设置中心「文档工具箱」同一功能） }
  FBtnWOCR := NewIconButton(CenterBar, ikOCR, 'OCR识别', 280, 1, 58, 50,
    ilTop, ColBg, RGBToColor(232, 241, 255), RGBToColor(47, 124, 246),
    RGBToColor(214, 230, 255), RGBToColor(47, 124, 246), clWhite, True);
  FBtnWOCR.OnClick := @BtnOCRClick;
  FBtnWEdit := NewIconButton(CenterBar, ikEdit, '编辑', 342, 1, 58, 50,
    ilTop, ColBg, RGBToColor(255, 243, 230), RGBToColor(230, 121, 30),
    RGBToColor(255, 228, 204), RGBToColor(230, 121, 30), clWhite, True);
  FBtnWEdit.OnClick := @BtnEditClick;
  FBtnWSeal := NewIconButton(CenterBar, ikSeal, '加盖公章', 466, 1, 58, 50,
    ilTop, ColBg, RGBToColor(253, 236, 236), RGBToColor(217, 58, 58),
    RGBToColor(250, 214, 214), RGBToColor(217, 58, 58), clWhite, True);
  FBtnWSeal.OnClick := @BtnSealClick;
  FBtnWSign := NewIconButton(CenterBar, ikSign, '手工签字', 528, 1, 58, 50,
    ilTop, ColBg, RGBToColor(236, 240, 252), RGBToColor(63, 81, 181),
    RGBToColor(220, 227, 248), RGBToColor(63, 81, 181), clWhite, True);
  FBtnWSign.OnClick := @BtnSignClick;
end;

procedure TMainForm.UpdateNavState;
begin
  FBtnNavHome.Active := FCurrentView = pvHome;
  FBtnNavWork.Active := FCurrentView = pvWork;
end;

procedure TMainForm.ShowView(AView: TViewPage);
begin
  if AView = pvWork then
  begin
    ShowWorkForm;
    Exit;
  end;
  HideWorkForm;
  FCurrentView := pvHome;
  PageHome.Visible := True;
  PageWork.Visible := False;
  UpdateNavState;
  if True then
  begin
    FSelectedCat := '';
    FSelArchIdx := -1;
    FHoverCard := -1;
    RefreshArchive;
    if Length(FFilteredIdx) > 0 then
    begin
      FSelArchIdx := FFilteredIdx[0];
      UpdateArchiveButtons;
      ArchiveBox.Invalidate;
    end;
    SetStatus(Format('归档库：%s　共 %d 份文档', [FRoot, Length(FArchiveDocs)]));
  end;
end;

procedure TMainForm.WorkStripResize(Sender: TObject);
var
  W: Integer;
begin
  if FWorkStrip = nil then Exit;
  W := FWorkStrip.ClientWidth;
  if W <= 0 then Exit;
  { 单行工具条：左侧按钮固定排列，右侧缩放按钮随窗口右对齐 }
  BtnZoomOut.Anchors := [];
  BtnZoomOut.SetBounds(W - 110, 15, 26, 26);
  BtnZoomFit.Anchors := [];
  BtnZoomFit.SetBounds(BtnZoomOut.Left + 30, 15, 44, 26);
  BtnZoomIn.Anchors := [];
  BtnZoomIn.SetBounds(BtnZoomFit.Left + 48, 15, 26, 26);
  { 文档信息位于按钮行下方右侧，避免与按钮重叠 }
  LabelDocInfo.AutoSize := False;
  LabelDocInfo.Width := 300;
  LabelDocInfo.Height := 18;
  LabelDocInfo.Top := 102;
  LabelDocInfo.Left := W - 10 - 300;
  LabelDocInfo.Visible := LabelDocInfo.Left >= 8;
  { 编辑/盖章组按钮固定在单行内（防止右锚点随窗口缩放漂移） }
  if FBtnWOCR <> nil then
  begin
    FBtnWOCR.SetBounds(898, 6, 46, 50);
    FBtnWEdit.SetBounds(946, 6, 44, 50);
    FBtnWSeal.SetBounds(992, 6, 44, 50);
    FBtnWSign.SetBounds(1038, 6, 44, 50);
    FBtnQuickFix.SetBounds(491, 6, 44, 50);
  end;
end;

procedure TMainForm.BuildWorkForm;
var
  Strip: TPanel;
  L: TLabel;
  Sep: TPanel;
  TBlue, TGreen, TOrange, TIndigo, TSlate, TRed, TPurple, TTeal: TColor;
  HBlue, HGreen, HOrange, HIndigo, HSlate, HRed, HPurple, HTeal: TColor;
  IBlue, IGreen, IOrange, IIndigo, ISlate, IRed, IPurple, ITeal: TColor;
  AGold, AGoldHot: TColor;
  procedure AddIconBtn(const ACaption: string; AIcon: TIconKind;
    AX, AY, AW: Integer; ATile, AIconCol, AHot: TColor;
    AHandler: TNotifyEvent; AActive: Boolean = False);
  var
    B: TIconButton;
  begin
    B := TIconButton.Create(Self);
    B.Parent := Strip;
    B.Icon := AIcon;
    B.Caption := ACaption;
    B.Layout := ilTop;
    B.SetBounds(AX, AY, AW, 50);
    B.BackColor := clWhite;
    B.TileColor := ATile;
    if AActive then
    begin
      B.IconColor := clWhite;
      B.HotTileColor := AHot;
      B.ActiveTileColor := ATile;
      B.ActiveIconColor := clWhite;
    end
    else
    begin
      B.IconColor := AIconCol;
      B.HotTileColor := AHot;
      B.ActiveTileColor := AIconCol;
      B.ActiveIconColor := clWhite;
    end;
    B.Active := AActive;
    B.OnClick := AHandler;
  end;
  procedure MoveToStrip(C: TControl; AX, AY, AW, AH: Integer);
  begin
    C.Anchors := [];
    C.Parent := Strip;
    C.Anchors := [];
    C.SetBounds(AX, AY, AW, AH);
  end;
  procedure AddChip(const ACaption: string; ATag, AX, AW: Integer;
    AHandler: TNotifyEvent; out ABtn: TFlatButton);
  var
    B: TFlatButton;
  begin
    B := TFlatButton.Create(Self);
    B.Parent := Strip;
    B.SetBounds(AX, 62, AW, 28);
    B.Caption := ACaption;
    B.FontHeight := -11;
    B.Bold := False;
    B.Outline := True;
    B.BaseColor := clWhite;
    B.HotColor := RGBToColor(232, 241, 255);
    B.TextColor := ColText;
    B.Tag := ATag;
    B.OnClick := AHandler;
    ABtn := B;
  end;
begin
  TBlue := RGBToColor(232, 241, 255);   HBlue := RGBToColor(214, 230, 255);
  IBlue := RGBToColor(47, 124, 246);
  TGreen := RGBToColor(231, 247, 239);  HGreen := RGBToColor(209, 240, 224);
  IGreen := RGBToColor(28, 158, 104);
  TOrange := RGBToColor(255, 243, 230); HOrange := RGBToColor(255, 228, 204);
  IOrange := RGBToColor(230, 121, 30);
  TIndigo := RGBToColor(236, 240, 252); HIndigo := RGBToColor(220, 227, 248);
  IIndigo := RGBToColor(63, 81, 181);
  TSlate := RGBToColor(240, 244, 250);  HSlate := RGBToColor(224, 231, 240);
  ISlate := RGBToColor(71, 85, 105);
  TRed := RGBToColor(253, 236, 236);    HRed := RGBToColor(250, 214, 214);
  IRed := RGBToColor(217, 58, 58);
  TPurple := RGBToColor(243, 236, 252); HPurple := RGBToColor(231, 220, 250);
  IPurple := RGBToColor(124, 58, 237);
  TTeal := RGBToColor(230, 247, 248);   HTeal := RGBToColor(204, 236, 238);
  ITeal := RGBToColor(13, 148, 136);
  AGold := RGBToColor(238, 146, 20);    AGoldHot := RGBToColor(206, 118, 8);

  FWorkForm := TForm.CreateNew(Self);
  FWorkForm.Caption := '工作台 — 校直 / 矫正 / 编辑 / 盖章签字';
  FWorkForm.BorderStyle := bsSizeable;
  FWorkForm.BorderIcons := [biSystemMenu, biMinimize, biMaximize];
  FWorkForm.Position := poMainFormCenter;
  FWorkForm.ClientWidth := 1300;
  FWorkForm.ClientHeight := 852;
  FWorkForm.Constraints.MinWidth := 1240;
  FWorkForm.Constraints.MinHeight := 620;
  FWorkForm.Color := ColBg;
  FWorkForm.Font.Name := 'Microsoft YaHei UI';
  FWorkForm.Font.Height := -13;
  FWorkForm.KeyPreview := True;
  FWorkForm.OnKeyDown := @WorkFormKeyDown;
  FWorkForm.OnClose := @WorkFormClose;
  FWorkForm.AllowDropFiles := True;
  FWorkForm.OnDropFiles := @WorkFormDropFiles;

  FWorkStatus := TStatusBar.Create(FWorkForm);
  FWorkStatus.Parent := FWorkForm;
  FWorkStatus.Align := alBottom;
  FWorkStatus.SimplePanel := True;
  FWorkStatus.Color := clWhite;
  FWorkStatus.ParentColor := False;
  FWorkStatus.SimpleText := '工作台：校直、矫正、编辑、盖章与签字';

  { 统一工具条：单行图标按钮（校直/矫正 + 保存 + 编辑/盖章，缩放按钮靠右） }
  Strip := TPanel.Create(FWorkForm);
  Strip.Parent := FWorkForm;
  Strip.Align := alTop;
  Strip.Height := 128;
  Strip.BevelOuter := bvNone;
  Strip.Color := clWhite;
  Strip.ParentColor := False;
  FWorkStrip := Strip;
  Strip.OnResize := @WorkStripResize;

  { 工具条底部细线与分组竖线 }
  Sep := TPanel.Create(Strip);
  Sep.Parent := Strip;
  Sep.Align := alBottom;
  Sep.Height := 1;
  Sep.BevelOuter := bvNone;
  Sep.Color := ColBorder;
  Sep.ParentColor := False;
  Sep.Caption := '';

  Sep := TPanel.Create(Strip);
  Sep.Parent := Strip;
  Sep.Anchors := [];
  Sep.SetBounds(591, 10, 1, 42);
  Sep.BevelOuter := bvNone;
  Sep.Color := ColBorder;
  Sep.ParentColor := False;
  Sep.Caption := '';

  Sep := TPanel.Create(Strip);
  Sep.Parent := Strip;
  Sep.Anchors := [];
  Sep.SetBounds(836, 10, 1, 42);
  Sep.BevelOuter := bvNone;
  Sep.Color := ColBorder;
  Sep.ParentColor := False;
  Sep.Caption := '';

  { 单行工具条：校直/矫正 + 保存 + 编辑/盖章 全部在同一行，缩放按钮右侧锚定 }
  L := TLabel.Create(Strip);
  L.Parent := Strip;
  L.SetBounds(6, 22, 50, 18);
  L.Caption := '校直/矫正';
  L.Font.Style := [fsBold];
  L.Font.Height := -11;
  L.Font.Color := ColText;
  AddIconBtn('自动检测', ikDetect, 59, 6, 44, TBlue, IBlue, HBlue, @BtnAutoDetectClick);
  AddIconBtn('校直当前页', ikStraighten, 105, 6, 54, TGreen, IGreen, HGreen, @BtnStraightenClick);
  AddIconBtn('透视拉正', ikPerspective, 161, 6, 44, TOrange, IOrange, HOrange, @BtnPerspectiveClick);
  AddIconBtn('纸张展平', ikDewarp, 207, 6, 44, TIndigo, IIndigo, HIndigo, @BtnDewarpClick);
  AddIconBtn('旋转90°', ikRot90, 253, 6, 40, TSlate, ISlate, HSlate, @BtnRotate90Click);
  AddIconBtn('旋转180°', ikRot180, 295, 6, 46, TSlate, ISlate, HSlate, @BtnRotate180Click);
  AddIconBtn('前后对比', ikCompare, 343, 6, 44, TPurple, IPurple, HPurple, @BtnCompareClick);
  AddIconBtn('重置本页', ikReset, 389, 6, 44, TRed, IRed, HRed, @BtnResetClick);
  AddIconBtn('去四边背景', ikBg, 435, 6, 54, TTeal, ITeal, HTeal, @BtnRemoveBgClick);
  AddIconBtn('一键处理', ikAutoFix, 491, 6, 44, AGold, clWhite, AGoldHot,
    @BtnAutoFixClick, True);

  L := TLabel.Create(Strip);
  L.Parent := Strip;
  L.SetBounds(600, 22, 24, 18);
  L.Caption := '保存';
  L.Font.Style := [fsBold];
  L.Font.Height := -11;
  L.Font.Color := ColText;
  AddIconBtn('保存并归档', ikArchive, 626, 6, 54, ColGreen, clWhite, ColGreenHot,
    @BtnSaveArchiveClick, True);
  AddIconBtn('保存 PDF', ikPdf, 682, 6, 46, TRed, IRed, HRed, @BtnSavePdfClick);
  AddIconBtn('保存当前页', ikImage, 730, 6, 54, TGreen, IGreen, HGreen, @BtnSaveImageClick);
  AddIconBtn('另存为…', ikExport, 786, 6, 42, TIndigo, IIndigo, HIndigo, @BtnExportClick);

  L := TLabel.Create(Strip);
  L.Parent := Strip;
  L.SetBounds(845, 22, 50, 18);
  L.Caption := '编辑/盖章';
  L.Font.Style := [fsBold];
  L.Font.Height := -11;
  L.Font.Color := ColText;
  MoveToStrip(FBtnWOCR, 898, 6, 46, 50);
  MoveToStrip(FBtnWEdit, 946, 6, 44, 50);
  MoveToStrip(FBtnWSeal, 992, 6, 44, 50);
  MoveToStrip(FBtnWSign, 1038, 6, 44, 50);
  MoveToStrip(FBtnQuickFix, 491, 6, 44, 50);
  { 第二行：命名图像滤镜 + 手动去阴影（轻量修复原则，默认关闭去阴影） }
  L := TLabel.Create(Strip);
  L.Parent := Strip;
  L.SetBounds(6, 68, 62, 18);
  L.Caption := '图像滤镜';
  L.Font.Style := [fsBold];
  L.Font.Height := -11;
  L.Font.Color := ColText;
  AddChip('原图', Ord(efOriginal), 72, 52, @BtnEnhanceFilterClick, FEnhanceBtns[efOriginal]);
  AddChip('柔和', Ord(efSoft), 128, 52, @BtnEnhanceFilterClick, FEnhanceBtns[efSoft]);
  AddChip('增强', Ord(efEnhanced), 184, 52, @BtnEnhanceFilterClick, FEnhanceBtns[efEnhanced]);
  AddChip('增亮', Ord(efBrighten), 240, 52, @BtnEnhanceFilterClick, FEnhanceBtns[efBrighten]);
  AddChip('灰度', Ord(efGray), 296, 52, @BtnEnhanceFilterClick, FEnhanceBtns[efGray]);
  AddChip('黑白', Ord(efMono), 352, 52, @BtnEnhanceFilterClick, FEnhanceBtns[efMono]);

  Sep := TPanel.Create(Strip);
  Sep.Parent := Strip;
  Sep.Anchors := [];
  Sep.SetBounds(414, 62, 1, 28);
  Sep.BevelOuter := bvNone;
  Sep.Color := ColBorder;
  Sep.ParentColor := False;
  Sep.Caption := '';

  L := TLabel.Create(Strip);
  L.Parent := Strip;
  L.SetBounds(424, 68, 46, 18);
  L.Caption := '去阴影';
  L.Font.Style := [fsBold];
  L.Font.Height := -11;
  L.Font.Color := ColText;
  AddChip('关', 0, 474, 40, @BtnShadowClick, FShadowBtns[0]);
  AddChip('轻', 15, 518, 40, @BtnShadowClick, FShadowBtns[1]);
  AddChip('中', 30, 562, 40, @BtnShadowClick, FShadowBtns[2]);
  AddChip('强', 55, 606, 40, @BtnShadowClick, FShadowBtns[3]);

  L := TLabel.Create(Strip);
  L.Parent := Strip;
  L.SetBounds(660, 68, 420, 18);
  L.Caption := '滤镜手动切换，去阴影按需轻度修复，不自动叠加';
  L.Font.Height := -10;
  L.Font.Color := RGBToColor(105, 117, 135);

  FActiveFilter := efOriginal;
  FShadowStrength := 0;
  RefreshEnhanceUI;

  MoveToStrip(LabelDocInfo, 990, 102, 300, 18);
  LabelDocInfo.AutoSize := False;
  MoveToStrip(BtnZoomOut, 1190, 15, 26, 26);
  MoveToStrip(BtnZoomFit, 1220, 15, 44, 26);
  MoveToStrip(BtnZoomIn, 1268, 15, 26, 26);
  { 原画布上方 CenterBar 清空隐藏，画布直接顶到页签下方 }
  CenterBar.Visible := False;
  WorkStripResize(nil);
end;

procedure TMainForm.ShowWorkForm;
begin
  if FWorkForm = nil then BuildWorkForm;
  if PageWork.Parent <> FWorkForm then
  begin
    PageWork.Visible := False;
    PageWork.Align := alNone;
    PageWork.Parent := FWorkForm;
    PageWork.Align := alClient;
  end;
  PageWork.Visible := True;
  FCurrentView := pvWork;
  UpdateNavState;
  FWorkForm.Show;
  if FWorkForm.WindowState = wsMinimized then FWorkForm.WindowState := wsNormal;
  WorkStripResize(nil);
  FWorkForm.BringToFront;
  Application.QueueAsyncCall(@BringWorkFormFront, 0);
  if (FDoc.PageCount > 0) and (PageList.ItemIndex >= 0) then
    ShowCurrentPage;
end;

procedure TMainForm.BringWorkFormFront(AData: PtrInt);
begin
  if (FWorkForm <> nil) and FWorkForm.Visible then
  begin
    FWorkForm.Show;
    FWorkForm.BringToFront;
    FWorkForm.SetFocus;
  end;
end;

procedure TMainForm.HideWorkForm;
begin
  if FWorkForm = nil then Exit;
  CancelCanvasPick;
  if PageWork.Parent = FWorkForm then
  begin
    PageWork.Visible := False;
    PageWork.Align := alNone;
    PageWork.Parent := Self;
    PageWork.Left := 0;
    PageWork.Top := 56;
    PageWork.Align := alClient;
    PageWork.Visible := False;
  end;
  if FWorkForm.Visible then FWorkForm.Hide;
  FCurrentView := pvHome;
  UpdateNavState;
end;

procedure TMainForm.WorkFormClose(Sender: TObject; var CloseAction: TCloseAction);
begin
  CloseAction := caHide;
  HideWorkForm;
end;

procedure TMainForm.NavHomeClick(Sender: TObject);
begin
  ShowView(pvHome);
end;

procedure TMainForm.NavWorkClick(Sender: TObject);
begin
  ShowView(pvWork);
end;

{ ========== 归档库 ========== }

procedure TMainForm.RefreshArchive;
begin
  FRoot := LoadArchiveRoot;
  FCats := ListCategories(FRoot);
  FArchiveDocs := LoadArchiveDocs(FRoot);
  if (FSelArchIdx < 0) or (FSelArchIdx > High(FArchiveDocs)) then
    FSelArchIdx := -1;
  RefreshThumbs;
  BuildSidebar;
  RefreshArchiveGrid;
  LabelRoot.Caption := '归档目录：' + FRoot;
  LabelRoot.Hint := FRoot;
end;

procedure TMainForm.RefreshThumbs;
var
  I, K: Integer;
  Bmp: TBitmap;
  DocId: string;

  function IdPresent(const AId: string): Boolean;
  var
    J: Integer;
  begin
    for J := 0 to High(FArchiveDocs) do
      if FArchiveDocs[J].Id = AId then Exit(True);
    Result := False;
  end;

begin
  { 清理已删除文档的缓存 }
  for I := FThumbIds.Count - 1 downto 0 do
    if not IdPresent(FThumbIds[I]) then
    begin
      FThumbIds.Objects[I].Free;
      FThumbIds.Delete(I);
    end;
  SetLength(FThumbs, Length(FArchiveDocs));
  for I := 0 to High(FArchiveDocs) do
  begin
    DocId := FArchiveDocs[I].Id;
    K := FThumbIds.IndexOf(DocId);
    if K >= 0 then
      FThumbs[I] := TBitmap(FThumbIds.Objects[K])
    else
    begin
      Bmp := LoadThumbBitmap(ArchiveDocThumbPath(FRoot, FArchiveDocs[I]));
      FThumbIds.AddObject(DocId, Bmp);
      FThumbs[I] := Bmp;
    end;
  end;
end;

procedure TMainForm.BuildSidebar;
var
  I, J, C, Total, SelIdx: Integer;
  Counts: array of Integer;
  Cat: string;
  procedure AddSideCat(const AName: string);
  begin
    SetLength(FSidebarCats, Length(FSidebarCats) + 1);
    FSidebarCats[High(FSidebarCats)] := AName;
  end;
begin
  SetLength(Counts, Length(FCats));
  for I := 0 to High(Counts) do Counts[I] := 0;
  Total := Length(FArchiveDocs);
  for I := 0 to Total - 1 do
  begin
    C := -1;
    for J := 0 to High(FCats) do
      if SameText(FCats[J], FArchiveDocs[I].Category) then
      begin
        C := J;
        Break;
      end;
    if C >= 0 then Inc(Counts[C]);
  end;

  CatList.Items.BeginUpdate;
  try
    CatList.Items.Clear;
    SetLength(FSidebarCats, 0);
    SetLength(FSidebarCounts, Length(FCats) + 1);
    FSidebarCounts[0] := Total;
    CatList.Items.Add('全部');
    AddSideCat('');
    for I := 0 to High(FCats) do
    begin
      FSidebarCounts[I + 1] := Counts[I];
      CatList.Items.Add(FCats[I]);
      AddSideCat(FCats[I]);
    end;
  finally
    CatList.Items.EndUpdate;
  end;
  FCatHover := -1;

  SelIdx := 0;
  for I := 0 to High(FSidebarCats) do
    if (FSidebarCats[I] <> '') and SameText(FSidebarCats[I], FSelectedCat) then
    begin
      SelIdx := I;
      Break;
    end;
  Cat := FSelectedCat;
  if SelIdx = 0 then FSelectedCat := ''
  else FSelectedCat := Cat;
  CatList.ItemIndex := SelIdx;
end;

procedure TMainForm.RefreshArchiveGrid;
var
  I: Integer;
begin
  SetLength(FFilteredIdx, 0);
  for I := 0 to High(FArchiveDocs) do
    if (FSelectedCat = '') or SameText(FArchiveDocs[I].Category, FSelectedCat) then
    begin
      SetLength(FFilteredIdx, Length(FFilteredIdx) + 1);
      FFilteredIdx[High(FFilteredIdx)] := I;
    end;
  if FSelArchIdx >= 0 then
  begin
    I := 0;
    while (I <= High(FFilteredIdx)) and (FFilteredIdx[I] <> FSelArchIdx) do Inc(I);
    if I > High(FFilteredIdx) then FSelArchIdx := -1;
  end;
  if FSelectedCat = '' then
    LabelHomeTitle.Caption := Format('全部文档（%d）', [Length(FFilteredIdx)])
  else
    LabelHomeTitle.Caption := Format('%s（%d）', [FSelectedCat, Length(FFilteredIdx)]);
  UpdateArchiveButtons;
  LayoutArchiveBox;
end;

procedure TMainForm.LayoutArchiveBox;
var
  Cols, Rows: Integer;
  W: Integer;
begin
  W := ArchiveBox.Width;
  if W < 200 then W := ArchiveScroll.ClientWidth - 24;
  if W < 200 then W := 800;
  Cols := Max(1, W div (CardW + CardGap));
  Rows := (Length(FFilteredIdx) + Cols - 1) div Cols;
  if Rows < 1 then Rows := 1;
  if Length(FFilteredIdx) = 0 then
    ArchiveBox.Height := Max(440, ArchiveScroll.ClientHeight - 24)
  else
    ArchiveBox.Height := Max(320, CardPad * 2 + Rows * (CardH + CardGap));
  ArchiveBox.Invalidate;
end;

procedure TMainForm.ArchiveScrollResize(Sender: TObject);
begin
  LayoutArchiveBox;
end;

function TMainForm.ArchiveCols: Integer;
var
  W: Integer;
begin
  W := ArchiveBox.Width;
  if W < 200 then W := ArchiveScroll.ClientWidth - 24;
  if W < 200 then W := 800;
  Result := Max(1, W div (CardW + CardGap));
end;

function TMainForm.ArchiveCardRect(AIndex, ACols: Integer): TRect;
var
  Col, Row: Integer;
begin
  Col := AIndex mod ACols;
  Row := AIndex div ACols;
  Result.Left := CardPad + Col * (CardW + CardGap);
  Result.Top := CardPad + Row * (CardH + CardGap);
  Result.Right := Result.Left + CardW;
  Result.Bottom := Result.Top + CardH;
end;

function TMainForm.ArchiveCardAt(X, Y: Integer): Integer;
var
  K, Cols: Integer;
  R: TRect;
begin
  Result := -1;
  Cols := ArchiveCols;
  for K := 0 to High(FFilteredIdx) do
  begin
    R := ArchiveCardRect(K, Cols);
    if (X >= R.Left) and (X < R.Right) and (Y >= R.Top) and (Y < R.Bottom) then
      Exit(K);
  end;
end;

procedure TMainForm.UpdateArchiveButtons;
var
  HasSel: Boolean;
begin
  HasSel := (FSelArchIdx >= 0) and (FSelArchIdx <= High(FArchiveDocs));
  BtnArchOpen.Enabled := HasSel;
  BtnArchMove.Enabled := HasSel;
  BtnArchDelete.Enabled := HasSel;
  BtnArchFolder.Enabled := HasSel;
end;

procedure TMainForm.ArchiveBoxPaint(Sender: TObject);
var
  K, DocIdx, Cols, SX, SY, DW, DH: Integer;
  Doc: TArchiveDoc;
  R, TR, DestR, ChipR, CardR, ShadowR, BadgeR, BtnR: TRect;
  Bmp: TBitmap;
  Sel, Hov: Boolean;
  ChipW, CW, CH, CX, CardTop: Integer;
  Scale, AvailW, AvailH: Double;
  S1, S2, S3: string;
  C: TCanvas;
  IdxX, IY: Integer;
  BtnBg: TColor;
begin
  C := ArchiveBox.Canvas;
  C.Brush.Style := bsSolid;
  C.Brush.Color := ColBg;
  C.Pen.Style := psClear;
  C.FillRect(ArchiveBox.ClientRect);

  if Length(FFilteredIdx) = 0 then
  begin
    { 空状态：居中白色引导卡片 + 插图 + 可点击主按钮 }
    CW := Min(620, Max(360, ArchiveBox.Width - 32));
    CH := 332;
    CX := ArchiveBox.Width div 2;
    CardTop := Max(18, (ArchiveBox.Height - CH) div 2);
    CardR := Rect(CX - CW div 2, CardTop, CX - CW div 2 + CW, CardTop + CH);
    ShadowR := Rect(CardR.Left, CardR.Top + 4, CardR.Right, CardR.Bottom + 4);
    C.Brush.Color := RGBToColor(232, 236, 242);
    C.Pen.Style := psClear;
    C.RoundRect(ShadowR, 24, 24);
    C.Brush.Color := clWhite;
    C.Pen.Style := psSolid;
    C.Pen.Color := ColBorder;
    C.Pen.Width := 1;
    C.RoundRect(CardR, 24, 24);

    { 顶部圆形插图：导入箭头 }
    C.Pen.Style := psClear;
    C.Brush.Style := bsSolid;
    C.Brush.Color := RGBToColor(232, 241, 255);
    C.Ellipse(CX - 38, CardTop + 30, CX + 38, CardTop + 106);
    C.Pen.Style := psSolid;
    C.Pen.Color := ColAccent;
    C.Pen.Width := 3;
    C.Pen.JoinStyle := pjsRound;
    C.Brush.Style := bsClear;
    IY := CardTop + 68;
    C.MoveTo(CX, IY - 17); C.LineTo(CX, IY + 3);
    C.MoveTo(CX - 10, IY - 7); C.LineTo(CX, IY + 3); C.LineTo(CX + 10, IY - 7);
    C.MoveTo(CX - 16, IY + 9); C.LineTo(CX - 16, IY + 16);
    C.LineTo(CX + 16, IY + 16); C.LineTo(CX + 16, IY + 9);

    { 文案 }
    C.Brush.Style := bsClear;
    C.Font.Name := 'Microsoft YaHei UI';
    if FSelectedCat = '' then
    begin
      S1 := '归档库还是空的';
      S2 := '把 PDF / 图片直接拖到窗口，即可自动校正并归类存档';
      S3 := '点「导入 PDF / 图片」进入工作台精修，再点右上角「保存并归档」';
    end
    else
    begin
      S1 := '「' + FSelectedCat + '」分类下还没有文档';
      S2 := '导入并归档后，文档会自动出现在对应分类里';
      S3 := '也可以选中其他已归档文档，用「移动分类」调整归属';
    end;
    C.Font.Style := [fsBold];
    C.Font.Height := -18;
    C.Font.Color := ColText;
    C.TextOut(CX - C.TextWidth(S1) div 2, CardTop + 118, S1);
    C.Font.Style := [];
    C.Font.Height := -12;
    C.Font.Color := ColMuted;
    S2 := FitText(C, S2, CW - 48);
    C.TextOut(CX - C.TextWidth(S2) div 2, CardTop + 152, S2);
    S3 := FitText(C, S3, CW - 48);
    C.TextOut(CX - C.TextWidth(S3) div 2, CardTop + 176, S3);

    { 主按钮 }
    BtnR := Rect(CX - 88, CardTop + 214, CX + 88, CardTop + 256);
    FEmptyBtnR := BtnR;
    if FEmptyHover then BtnBg := ColAccentHot else BtnBg := ColAccent;
    C.Brush.Style := bsSolid;
    C.Brush.Color := BtnBg;
    C.Pen.Style := psClear;
    C.RoundRect(BtnR, 28, 28);
    C.Brush.Style := bsClear;
    C.Font.Style := [fsBold];
    C.Font.Height := -14;
    C.Font.Color := clWhite;
    S1 := '导入 PDF / 图片';
    C.TextOut(CX - C.TextWidth(S1) div 2,
      BtnR.Top + (BtnR.Bottom - BtnR.Top - C.TextHeight('国')) div 2, S1);

    C.Font.Style := [];
    C.Font.Height := -11;
    C.Font.Color := RGBToColor(148, 163, 184);
    S1 := '支持 PDF 与常见图片格式（JPG / PNG / BMP 等）';
    C.TextOut(CX - C.TextWidth(S1) div 2, CardTop + 274, S1);
    C.Pen.Style := psSolid;
    Exit;
  end;

  Cols := ArchiveCols;
  for K := 0 to High(FFilteredIdx) do
  begin
    DocIdx := FFilteredIdx[K];
    if (DocIdx < 0) or (DocIdx > High(FArchiveDocs)) then Continue;
    Doc := FArchiveDocs[DocIdx];
    R := ArchiveCardRect(K, Cols);
    Sel := DocIdx = FSelArchIdx;
    Hov := K = FHoverCard;

    { 卡片阴影 }
    ShadowR := Rect(R.Left, R.Top + 3, R.Right, R.Bottom + 3);
    C.Pen.Style := psClear;
    C.Brush.Style := bsSolid;
    if Sel then C.Brush.Color := RGBToColor(214, 228, 252)
    else if Hov then C.Brush.Color := RGBToColor(222, 230, 242)
    else C.Brush.Color := RGBToColor(232, 236, 242);
    C.RoundRect(ShadowR, 24, 24);

    { 卡片底 }
    if Sel then C.Brush.Color := ColSelBg
    else C.Brush.Color := clWhite;
    C.Pen.Style := psSolid;
    if Sel then
    begin
      C.Pen.Color := ColAccent;
      C.Pen.Width := 2;
    end
    else if Hov then
    begin
      C.Pen.Color := RGBToColor(180, 205, 245);
      C.Pen.Width := 1;
    end
    else
    begin
      C.Pen.Color := ColBorder;
      C.Pen.Width := 1;
    end;
    C.RoundRect(R, 24, 24);

    { 封面区域 }
    TR := Rect(R.Left + 12, R.Top + 12, R.Right - 12, R.Top + 154);
    C.Pen.Style := psClear;
    C.Brush.Style := bsSolid;
    if Sel then C.Brush.Color := RGBToColor(234, 244, 255)
    else C.Brush.Color := RGBToColor(243, 246, 251);
    C.RoundRect(TR, 16, 16);

    Bmp := nil;
    if DocIdx <= High(FThumbs) then Bmp := FThumbs[DocIdx];
    if (Bmp <> nil) and (Bmp.Width > 0) and (Bmp.Height > 0) then
    begin
      AvailW := TR.Right - TR.Left - 16;
      AvailH := TR.Bottom - TR.Top - 12;
      Scale := Min(AvailW / Bmp.Width, AvailH / Bmp.Height);
      if Scale <= 0 then Scale := 0.01;
      DW := Max(1, Round(Bmp.Width * Scale));
      DH := Max(1, Round(Bmp.Height * Scale));
      SX := TR.Left + (TR.Right - TR.Left - DW) div 2;
      SY := TR.Top + (TR.Bottom - TR.Top - DH) div 2;
      DestR := Rect(SX, SY, SX + DW, SY + DH);
      C.Brush.Color := clWhite;
      C.FillRect(DestR);
      C.CopyMode := cmSrcCopy;
      C.StretchDraw(DestR, Bmp);
      C.Pen.Style := psSolid;
      C.Pen.Color := RGBToColor(226, 232, 240);
      C.Pen.Width := 1;
      C.Brush.Style := bsClear;
      C.Rectangle(DestR);
    end
    else
    begin
      C.Brush.Style := bsClear;
      C.Font.Name := 'Microsoft YaHei UI';
      C.Font.Height := -13;
      C.Font.Style := [];
      C.Font.Color := ColMuted;
      S1 := 'PDF';
      C.TextOut(TR.Left + (TR.Right - TR.Left - C.TextWidth(S1)) div 2,
        TR.Top + (TR.Bottom - TR.Top - C.TextHeight(S1)) div 2, S1);
    end;

    { 选中标记 }
    if Sel then
    begin
      BadgeR := Rect(R.Right - 34, R.Top + 18, R.Right - 14, R.Top + 38);
      C.Brush.Style := bsSolid;
      C.Brush.Color := ColAccent;
      C.Pen.Style := psSolid;
      C.Pen.Color := clWhite;
      C.Pen.Width := 2;
      C.Ellipse(BadgeR);
      C.Brush.Style := bsClear;
      C.Pen.Style := psSolid;
      C.Pen.Color := clWhite;
      C.Pen.Width := 2;
      C.Pen.JoinStyle := pjsRound;
      C.MoveTo(BadgeR.Left + 5, BadgeR.Top + 10);
      C.LineTo(BadgeR.Left + 9, BadgeR.Top + 14);
      C.LineTo(BadgeR.Left + 15, BadgeR.Top + 7);
    end;

    { 标题 }
    C.Brush.Style := bsClear;
    C.Font.Name := 'Microsoft YaHei UI';
    C.Font.Height := -14;
    C.Font.Style := [fsBold];
    C.Font.Color := ColText;
    S1 := FitText(C, Doc.Title, R.Right - R.Left - 24);
    C.TextOut(R.Left + 12, R.Top + 164, S1);

    { 分类标签 }
    C.Font.Height := -12;
    C.Font.Style := [fsBold];
    S1 := FitText(C, Doc.Category, R.Right - R.Left - 40);
    ChipW := C.TextWidth(S1) + 18;
    ChipR := Rect(R.Left + 12, R.Top + 190, R.Left + 12 + ChipW, R.Top + 190 + 22);
    C.Brush.Style := bsSolid;
    C.Brush.Color := CategoryColor(Doc.Category);
    C.Pen.Style := psClear;
    C.RoundRect(ChipR, 22, 22);
    C.Brush.Style := bsClear;
    C.Font.Color := clWhite;
    C.TextOut(ChipR.Left + 9,
      ChipR.Top + (22 - C.TextHeight('国')) div 2, S1);

    { 页数与归档日期 }
    C.Font.Height := -11;
    C.Font.Style := [];
    C.Font.Color := ColMuted;
    S1 := Format('v%d · %d 页 · %s', [Doc.Version, Doc.PageCount, Doc.SavedDate]);
    IdxX := R.Right - 12 - C.TextWidth(S1);
    if IdxX < R.Left + 12 + ChipW + 4 then
      S1 := Format('v%d · %d页', [Doc.Version, Doc.PageCount]);
    C.TextOut(R.Left + 12, R.Top + 219, FitText(C, S1, R.Right - R.Left - 24));
  end;
end;

procedure TMainForm.ArchiveBoxMouseDown(Sender: TObject; Button: TMouseButton;
  Shift: TShiftState; X, Y: Integer);
var
  K: Integer;
begin
  if Button = mbRight then
  begin
    // 右键：选中卡片并弹出「转存格式 / 发送」菜单
    if Length(FFilteredIdx) = 0 then Exit;
    K := ArchiveCardAt(X, Y);
    if K < 0 then Exit;
    FSelArchIdx := FFilteredIdx[K];
    UpdateArchiveButtons;
    ArchiveBox.Invalidate;
    ShowDocContextMenu(ArchiveBox.ClientToScreen(Point(X, Y)));
    Exit;
  end;
  if Button <> mbLeft then Exit;
  if Length(FFilteredIdx) = 0 then
  begin
    if PtInRect(FEmptyBtnR, Point(X, Y)) then
      BtnOpenClick(nil);
    Exit;
  end;
  K := ArchiveCardAt(X, Y);
  if K >= 0 then
    FSelArchIdx := FFilteredIdx[K]
  else
    FSelArchIdx := -1;
  UpdateArchiveButtons;
  ArchiveBox.Invalidate;
end;

procedure TMainForm.ArchiveBoxMouseMove(Sender: TObject; Shift: TShiftState;
  X, Y: Integer);
var
  K: Integer;
  HovNow: Boolean;
begin
  if Length(FFilteredIdx) = 0 then
  begin
    HovNow := PtInRect(FEmptyBtnR, Point(X, Y));
    if HovNow <> FEmptyHover then
    begin
      FEmptyHover := HovNow;
      if HovNow then ArchiveBox.Cursor := crHandPoint
      else ArchiveBox.Cursor := crDefault;
      ArchiveBox.Invalidate;
    end;
    Exit;
  end;
  K := ArchiveCardAt(X, Y);
  if K <> FHoverCard then
  begin
    FHoverCard := K;
    if K >= 0 then ArchiveBox.Cursor := crHandPoint
    else ArchiveBox.Cursor := crDefault;
    ArchiveBox.Invalidate;
  end;
end;

procedure TMainForm.ArchiveBoxDblClick(Sender: TObject);
var
  K: Integer;
begin
  K := ArchiveCardAt(Mouse.CursorPos.X - ArchiveBox.ClientToScreen(Point(0, 0)).X,
    Mouse.CursorPos.Y - ArchiveBox.ClientToScreen(Point(0, 0)).Y);
  if K >= 0 then
  begin
    FSelArchIdx := FFilteredIdx[K];
    UpdateArchiveButtons;
    OpenArchivedDoc(FSelArchIdx);
  end;
end;

procedure TMainForm.CatListDrawItem(Control: TWinControl; Index: Integer;
  Rect: TRect; State: TOwnerDrawState);
var
  C: TCanvas;
  R, PillR: TRect;
  S: string;
  Sel, Hov: Boolean;
  Count, PW, IX, IY: Integer;
  IconCol, PillBg, PillTxt: TColor;
begin
  C := CatList.Canvas;
  C.Brush.Style := bsSolid;
  C.Brush.Color := clWhite;
  C.Pen.Style := psClear;
  C.FillRect(Rect);
  if (Index < 0) or (Index >= CatList.Items.Count) then Exit;
  Sel := Index = CatList.ItemIndex;
  Hov := (Index = FCatHover) and not Sel;
  R := Rect;
  R.Left := R.Left + 6;
  R.Right := R.Right - 6;
  R.Top := R.Top + 3;
  R.Bottom := R.Bottom - 3;
  if Sel then
  begin
    C.Brush.Color := RGBToColor(232, 241, 255);
    C.Pen.Style := psClear;
    C.RoundRect(R, 14, 14);
  end
  else if Hov then
  begin
    C.Brush.Color := ColNavHot;
    C.Pen.Style := psClear;
    C.RoundRect(R, 14, 14);
  end;

  { 右侧数量徽标 }
  if Index <= High(FSidebarCounts) then Count := FSidebarCounts[Index]
  else Count := 0;
  S := IntToStr(Count);
  C.Font.Name := 'Microsoft YaHei UI';
  C.Font.Height := -12;
  C.Font.Style := [fsBold];
  PW := C.TextWidth(S) + 16;
  if PW < 28 then PW := 28;
  PillR.Right := R.Right - 6;
  PillR.Left := PillR.Right - PW;
  PillR.Top := (R.Top + R.Bottom - 20) div 2;
  PillR.Bottom := PillR.Top + 20;
  if Sel then
  begin
    PillBg := ColAccent;
    PillTxt := clWhite;
  end
  else
  begin
    PillBg := RGBToColor(241, 244, 249);
    PillTxt := ColMuted;
  end;
  C.Brush.Style := bsSolid;
  C.Brush.Color := PillBg;
  C.Pen.Style := psClear;
  C.RoundRect(PillR, 20, 20);
  C.Brush.Style := bsClear;
  C.Font.Color := PillTxt;
  C.TextOut(PillR.Left + (PW - C.TextWidth(S)) div 2,
    PillR.Top + (20 - C.TextHeight('国')) div 2, S);

  { 左侧文件夹图标 }
  if Sel then IconCol := ColAccent
  else if (Index > 0) and (Index <= High(FSidebarCats)) then
    IconCol := CategoryColor(FSidebarCats[Index])
  else
    IconCol := RGBToColor(71, 85, 105);
  IX := R.Left + 12;
  IY := (R.Top + R.Bottom - 15) div 2;
  C.Pen.Style := psSolid;
  C.Pen.Color := IconCol;
  C.Pen.Width := 2;
  C.Pen.JoinStyle := pjsRound;
  C.Brush.Style := bsClear;
  C.MoveTo(IX, IY + 4);
  C.LineTo(IX, IY + 1);
  C.LineTo(IX + 6, IY + 1);
  C.LineTo(IX + 8, IY + 4);
  C.LineTo(IX + 17, IY + 4);
  C.LineTo(IX + 17, IY + 15);
  C.LineTo(IX, IY + 15);
  C.LineTo(IX, IY + 4);

  { 分类名称 }
  C.Pen.Style := psClear;
  C.Brush.Style := bsClear;
  C.Font.Assign(CatList.Font);
  C.Font.Height := -14;
  if Sel then
  begin
    C.Font.Style := [fsBold];
    C.Font.Color := ColAccent;
  end
  else
  begin
    C.Font.Style := [];
    C.Font.Color := ColText;
  end;
  S := FitText(C, CatList.Items[Index], PillR.Left - 8 - (R.Left + 36));
  C.TextOut(R.Left + 36,
    Rect.Top + (Rect.Bottom - Rect.Top - C.TextHeight('国')) div 2, S);
end;

procedure TMainForm.PageListDrawItem(Control: TWinControl; Index: Integer;
  Rect: TRect; State: TOwnerDrawState);
var
  C: TCanvas;
  R, BR: TRect;
  S: string;
  Sel, Hov: Boolean;
  BadgeBg, BadgeTxt: TColor;
begin
  C := PageList.Canvas;
  C.Brush.Style := bsSolid;
  C.Brush.Color := clWhite;
  C.Pen.Style := psClear;
  C.FillRect(Rect);
  if (Index < 0) or (Index >= PageList.Items.Count) then Exit;
  Sel := Index = PageList.ItemIndex;
  Hov := (Index = FPageHover) and not Sel;
  R := Rect;
  R.Left := R.Left + 4;
  R.Right := R.Right - 4;
  R.Top := R.Top + 3;
  R.Bottom := R.Bottom - 3;
  if Sel then
  begin
    C.Brush.Color := RGBToColor(232, 241, 255);
    C.Pen.Style := psClear;
    C.RoundRect(R, 14, 14);
  end
  else if Hov then
  begin
    C.Brush.Color := ColNavHot;
    C.Pen.Style := psClear;
    C.RoundRect(R, 14, 14);
  end;

  { 左侧页码徽标 }
  BR.Left := R.Left + 8;
  BR.Top := (R.Top + R.Bottom - 24) div 2;
  BR.Right := BR.Left + 24;
  BR.Bottom := BR.Top + 24;
  if Sel then
  begin
    BadgeBg := ColAccent;
    BadgeTxt := clWhite;
  end
  else
  begin
    BadgeBg := RGBToColor(232, 237, 245);
    BadgeTxt := RGBToColor(71, 85, 105);
  end;
  C.Brush.Style := bsSolid;
  C.Brush.Color := BadgeBg;
  C.Pen.Style := psClear;
  C.RoundRect(BR, 14, 14);
  C.Brush.Style := bsClear;
  C.Font.Name := 'Microsoft YaHei UI';
  C.Font.Height := -11;
  C.Font.Style := [fsBold];
  C.Font.Color := BadgeTxt;
  S := IntToStr(Index + 1);
  if C.TextWidth(S) > 20 then
  begin
    C.Font.Height := -9;
    if C.TextWidth(S) > 20 then S := '…';
  end;
  C.TextOut(BR.Left + (24 - C.TextWidth(S)) div 2,
    BR.Top + (24 - C.TextHeight('国')) div 2, S);

  { 页面名称 }
  C.Pen.Style := psClear;
  C.Brush.Style := bsClear;
  C.Font.Assign(PageList.Font);
  C.Font.Height := -13;
  if Sel then
  begin
    C.Font.Style := [fsBold];
    C.Font.Color := ColAccent;
  end
  else
  begin
    C.Font.Style := [];
    C.Font.Color := ColText;
  end;
  S := FitText(C, PageList.Items[Index], R.Right - 8 - (R.Left + 40));
  C.TextOut(R.Left + 40,
    Rect.Top + (Rect.Bottom - Rect.Top - C.TextHeight('国')) div 2, S);
end;

procedure TMainForm.CatListMouseMove(Sender: TObject; Shift: TShiftState;
  X, Y: Integer);
var
  Idx: Integer;
begin
  Idx := CatList.ItemAtPos(Point(X, Y), True);
  if Idx <> FCatHover then
  begin
    FCatHover := Idx;
    CatList.Invalidate;
  end;
end;

procedure TMainForm.CatListMouseLeave(Sender: TObject);
begin
  if FCatHover <> -1 then
  begin
    FCatHover := -1;
    CatList.Invalidate;
  end;
end;

procedure TMainForm.PageListMouseMove(Sender: TObject; Shift: TShiftState;
  X, Y: Integer);
var
  Idx: Integer;
begin
  Idx := PageList.ItemAtPos(Point(X, Y), True);
  if Idx <> FPageHover then
  begin
    FPageHover := Idx;
    PageList.Invalidate;
  end;
end;

procedure TMainForm.PageListMouseLeave(Sender: TObject);
begin
  if FPageHover <> -1 then
  begin
    FPageHover := -1;
    PageList.Invalidate;
  end;
end;

procedure TMainForm.CatListClick(Sender: TObject);
begin
  if (CatList.ItemIndex < 0) or (CatList.ItemIndex > High(FSidebarCats)) then Exit;
  FSelectedCat := FSidebarCats[CatList.ItemIndex];
  FSelArchIdx := -1;
  FHoverCard := -1;
  RefreshArchiveGrid;
  if Length(FFilteredIdx) > 0 then
  begin
    FSelArchIdx := FFilteredIdx[0];
    UpdateArchiveButtons;
    ArchiveBox.Invalidate;
  end;
  SetStatus('当前分类：' + LabelHomeTitle.Caption);
end;

procedure TMainForm.BtnNewCatClick(Sender: TObject);
var
  S: string;
begin
  S := '';
  if not InputQuery('新建分类', '输入新的分类名称：', S) then Exit;
  S := SanitizeCategoryName(S);
  if Trim(S) = '' then Exit;
  if not EnsureCategory(FRoot, S) then
  begin
    ShowMessage('无法创建分类文件夹：' + S);
    Exit;
  end;
  FSelectedCat := S;
  FSelArchIdx := -1;
  RefreshArchive;
  SetStatus('已新建分类：' + S);
end;

procedure TMainForm.BtnChangeRootClick(Sender: TObject);
var
  Dlg: TSelectDirectoryDialog;
begin
  Dlg := TSelectDirectoryDialog.Create(Self);
  try
    Dlg.Title := '选择归档根目录';
    if not Dlg.Execute then Exit;
    SaveArchiveRoot(Dlg.FileName);
  finally
    Dlg.Free;
  end;
  FSelectedCat := '';
  FSelArchIdx := -1;
  RefreshArchive;
  SetStatus('归档位置已更改为：' + FRoot);
end;

procedure TMainForm.BtnArchOpenClick(Sender: TObject);
begin
  OpenArchivedDoc(FSelArchIdx);
end;

procedure TMainForm.BtnArchMoveClick(Sender: TObject);
var
  Doc, Entry: TArchiveDoc;
  NewCat, Err: string;
begin
  if (FSelArchIdx < 0) or (FSelArchIdx > High(FArchiveDocs)) then Exit;
  Doc := FArchiveDocs[FSelArchIdx];
  NewCat := AskCategoryDialog(Self, '移动分类', FCats, Doc.Category);
  if NewCat = '' then Exit;
  if SameText(NewCat, Doc.Category) then Exit;
  if MoveArchiveDoc(FRoot, Doc, NewCat, Entry, Err) then
  begin
    SetStatus(Format('已移动「%s」到分类：%s', [Doc.Title, NewCat]));
    FSelArchIdx := -1;
    RefreshArchive;
    if Length(FFilteredIdx) > 0 then
    begin
      FSelArchIdx := FFilteredIdx[0];
      UpdateArchiveButtons;
      ArchiveBox.Invalidate;
    end;
  end
  else
    ShowMessage('移动失败：' + Err);
end;

procedure TMainForm.BtnArchDeleteClick(Sender: TObject);
var
  Doc: TArchiveDoc;
  Err: string;
begin
  if (FSelArchIdx < 0) or (FSelArchIdx > High(FArchiveDocs)) then Exit;
  Doc := FArchiveDocs[FSelArchIdx];
  if MessageDlg('删除归档文档',
    Format('确定删除「%s」吗？' + LineEnding + 'PDF 文件与封面缩略图将从「%s」文件夹中移除。',
      [Doc.Title, Doc.Category]), mtConfirmation, [mbYes, mbNo], 0) <> mrYes then
    Exit;
  if DeleteArchiveDoc(FRoot, Doc, Err) then
  begin
    SetStatus(Format('已删除归档文档：%s', [Doc.Title]));
    FSelArchIdx := -1;
    RefreshArchive;
    if Length(FFilteredIdx) > 0 then
    begin
      FSelArchIdx := FFilteredIdx[0];
      UpdateArchiveButtons;
      ArchiveBox.Invalidate;
    end;
  end
  else
    ShowMessage('删除失败：' + Err);
end;

procedure TMainForm.BtnArchFolderClick(Sender: TObject);
var
  Doc: TArchiveDoc;
  Dir: string;
begin
  if (FSelArchIdx < 0) or (FSelArchIdx > High(FArchiveDocs)) then Exit;
  Doc := FArchiveDocs[FSelArchIdx];
  Dir := IncludeTrailingPathDelimiter(FRoot) + Doc.Category;
  if not DirectoryExists(Dir) then ForceDirectories(Dir);
  OpenDocument(Dir);
end;

procedure TMainForm.OpenArchivedDoc(AIndex: Integer);
var
  Path, Err: string;
begin
  if (AIndex < 0) or (AIndex > High(FArchiveDocs)) then Exit;
  FPrefillTitle := '';
  FPrefillCat := '';
  FLastOcrSummary := '';
  Path := ArchiveDocPdfPath(FRoot, FArchiveDocs[AIndex]);
  if not LoadDocument(Path, FDoc, Err) then
  begin
    ShowMessage('打开归档文档失败：' + Err);
    Exit;
  end;
  FFromArchive := True;
  RefreshPageList;
  FCompareMode := False;
  ShowView(pvWork);
  ShowCurrentPage;
  SetStatus(Format('已打开归档文档「%s」（%d 页），可继续微调后再次归档',
    [FArchiveDocs[AIndex].Title, FDoc.PageCount]));
end;

{ ========== 归档右键菜单：转存格式 / 发送 ========== }

type
  TDropFilesRec = packed record
    pFiles: DWORD;
    pt: TPoint;
    fNC: LongBool;
    fWide: LongBool;
  end;

const
  ClipFmtHDrop = 15; // CF_HDROP

procedure TMainForm.ShowDocContextMenu(const AScreenPos: TPoint);
var
  M, Sub, SubSend: TMenuItem;

  procedure AddItem(AParent: TMenuItem; const ACaption: string; AHandler: TNotifyEvent);
  var
    It: TMenuItem;
  begin
    It := TMenuItem.Create(FDocMenu);
    It.Caption := ACaption;
    It.OnClick := AHandler;
    AParent.Add(It);
  end;

begin
  if (FSelArchIdx < 0) or (FSelArchIdx > High(FArchiveDocs)) then Exit;
  if FDocMenu = nil then
    FDocMenu := TPopupMenu.Create(Self);
  FDocMenu.Items.Clear;

  M := TMenuItem.Create(FDocMenu);
  M.Caption := '打开文档';
  M.OnClick := @MenuOpenDocClick;
  FDocMenu.Items.Add(M);

  Sub := TMenuItem.Create(FDocMenu);
  Sub.Caption := '转存格式为…';
  AddItem(Sub, 'JPG 图片（逐页导出）', @MenuExportFormatClick);
  AddItem(Sub, 'PNG 图片（逐页导出）', @MenuExportFormatClick);
  AddItem(Sub, 'BMP 图片（逐页导出）', @MenuExportFormatClick);
  AddItem(Sub, 'PDF 文档（另存副本）', @MenuExportFormatClick);
  FDocMenu.Items.Add(Sub);

  SubSend := TMenuItem.Create(FDocMenu);
  SubSend.Caption := '发送到…';
  AddItem(SubSend, '微信', @MenuSendToClick);
  AddItem(SubSend, 'QQ', @MenuSendToClick);
  AddItem(SubSend, '钉钉', @MenuSendToClick);
  AddItem(SubSend, '复制文件（在聊天窗口 Ctrl+V 粘贴）', @MenuSendToClick);
  FDocMenu.Items.Add(SubSend);

  AddItem(FDocMenu.Items, '打开所在文件夹', @MenuOpenFolderClick);
  AddItem(FDocMenu.Items, '-', nil);
  AddItem(FDocMenu.Items, '移动分类…', @BtnArchMoveClick);
  AddItem(FDocMenu.Items, '删除归档', @BtnArchDeleteClick);

  FDocMenu.Popup(AScreenPos.X, AScreenPos.Y);
end;

procedure TMainForm.MenuOpenDocClick(Sender: TObject);
begin
  OpenArchivedDoc(FSelArchIdx);
end;

function TMainForm.BuildExportPages(AExt: string; const ADir: string): Integer;
var
  Doc: TArchiveDoc;
  Path, Err: string;
  Tmp: TScanDocument;
  I, Saved: Integer;
  Img: TFPCustomImage;
  Base: string;
begin
  Result := 0;
  if (FSelArchIdx < 0) or (FSelArchIdx > High(FArchiveDocs)) then Exit;
  Doc := FArchiveDocs[FSelArchIdx];
  Path := ArchiveDocPdfPath(FRoot, Doc);
  if not FileExists(Path) then
  begin
    ShowMessage('未找到归档 PDF 文件：' + Path);
    Exit;
  end;
  Tmp := TScanDocument.Create;
  try
    if not LoadDocument(Path, Tmp, Err) then
    begin
      ShowMessage('读取归档文档失败：' + Err);
      Exit;
    end;
    Base := SanitizeFilePart(Doc.Title);
    if Base = '' then Base := 'scan';
    Saved := 0;
    for I := 0 to Tmp.PageCount - 1 do
    begin
      Img := Tmp.Page[I].Image;
      if Img = nil then Continue;
      if SaveImageAsFile(Img, IncludeTrailingPathDelimiter(ADir) +
        Base + '_p' + IntToStr(I + 1) + AExt, Err) then
        Inc(Saved)
      else
        ShowMessage('第 ' + IntToStr(I + 1) + ' 页导出失败：' + Err);
    end;
    Result := Saved;
  finally
    Tmp.Free;
  end;
end;

function TMainForm.ExportArchivedPdfCopy(out AOutPath: string): Boolean;
var
  Doc: TArchiveDoc;
  Src: string;
  Dlg: TSaveDialog;
begin
  Result := False;
  AOutPath := '';
  if (FSelArchIdx < 0) or (FSelArchIdx > High(FArchiveDocs)) then Exit;
  Doc := FArchiveDocs[FSelArchIdx];
  Src := ArchiveDocPdfPath(FRoot, Doc);
  if not FileExists(Src) then
  begin
    ShowMessage('未找到归档 PDF 文件：' + Src);
    Exit;
  end;
  Dlg := TSaveDialog.Create(Self);
  try
    Dlg.Title := '转存 PDF 副本';
    Dlg.InitialDir := GetUserDir;
    Dlg.FileName := SanitizeFilePart(Doc.Title) + '.pdf';
    Dlg.Filter := 'PDF 文档 (*.pdf)|*.pdf';
    if not Dlg.Execute then Exit;
    try
      CopyFile(Src, Dlg.FileName, [cffOverwriteFile]);
      AOutPath := Dlg.FileName;
      Result := True;
    except
      on E: Exception do
        ShowMessage('转存失败：' + E.Message);
    end;
  finally
    Dlg.Free;
  end;
end;

procedure TMainForm.MenuExportFormatClick(Sender: TObject);
var
  S, Ext, Dir: string;
  Dlg: TSelectDirectoryDialog;
  N: Integer;
begin
  if (FSelArchIdx < 0) or (FSelArchIdx > High(FArchiveDocs)) then Exit;
  S := (Sender as TMenuItem).Caption;
  SetStatus('正在转存：' + S + '…');
  Application.ProcessMessages;
  if Pos('PDF', S) > 0 then
  begin
    if ExportArchivedPdfCopy(Dir) then
    begin
      SetStatus('已转存 PDF：' + Dir);
      ShowMessage('已转存 PDF 到：' + LineEnding + Dir);
    end
    else
      SetStatus('已取消转存');
    Exit;
  end;
  if Pos('JPG', S) > 0 then Ext := '.jpg'
  else if Pos('PNG', S) > 0 then Ext := '.png'
  else Ext := '.bmp';
  Dlg := TSelectDirectoryDialog.Create(Self);
  try
    Dlg.Title := '选择保存目录（逐页导出为 ' + UpperCase(Copy(Ext, 2, 10)) + '）';
    if not Dlg.Execute then
    begin
      SetStatus('已取消转存');
      Exit;
    end;
    Dir := Dlg.FileName;
  finally
    Dlg.Free;
  end;
  N := BuildExportPages(Ext, Dir);
  if N > 0 then
  begin
    SetStatus(Format('已转存 %d 页为 %s 到：%s', [N, UpperCase(Copy(Ext, 2, 10)), Dir]));
    ShowMessage(Format('已转存 %d 页为 %s 到：' + LineEnding + '%s', [N, UpperCase(Copy(Ext, 2, 10)), Dir]));
  end
  else
    ShowMessage('转存失败：没有可导出的页面');
end;

function TMainForm.CopyFilesToClipboard(const AFiles: TStringArray): Boolean;
var
  WBuf: WideString;
  DropRec: TDropFilesRec;
  Buf: array of Byte;
  I, Sz: Integer;
begin
  Result := False;
  if Length(AFiles) = 0 then Exit;
  WBuf := '';
  for I := 0 to High(AFiles) do
    WBuf := WBuf + UTF8Decode(AFiles[I]) + #0;
  WBuf := WBuf + #0;
  Sz := SizeOf(TDropFilesRec) + Length(WBuf) * SizeOf(WideChar);
  SetLength(Buf, Sz);
  FillChar(Buf[0], Sz, 0);
  DropRec.pFiles := SizeOf(TDropFilesRec);
  DropRec.pt := Point(0, 0);
  DropRec.fNC := False;
  DropRec.fWide := True;
  Move(DropRec, Buf[0], SizeOf(TDropFilesRec));
  Move(WBuf[1], Buf[SizeOf(TDropFilesRec)], Length(WBuf) * SizeOf(WideChar));
  Clipboard.Open;
  try
    Clipboard.Clear;
    if Clipboard.AddFormat(ClipFmtHDrop, Buf[0], Sz) then
      Result := True;
  finally
    Clipboard.Close;
  end;
end;

function TMainForm.FindAppExe(const AAppName: string): string;
var
  Reg: TRegistry;
  Candidates: TStringArray;
  I: Integer;

  function TryRegStr(const AKey, AValue: string): string;
  begin
    Result := '';
    Reg := TRegistry.Create(KEY_READ);
    try
      Reg.RootKey := HKEY_CURRENT_USER;
      if Reg.OpenKeyReadOnly(AKey) and Reg.ValueExists(AValue) then
        Result := IncludeTrailingPathDelimiter(Trim(Reg.ReadString(AValue)));
    finally
      Reg.Free;
    end;
  end;

  function FirstExisting(const APaths: TStringArray): string;
  var
    J: Integer;
  begin
    Result := '';
    for J := 0 to High(APaths) do
      if FileExists(APaths[J]) then
        Exit(APaths[J]);
  end;

begin
  Result := '';
  if AAppName = '微信' then
  begin
    SetLength(Candidates, 2);
    Candidates[0] := TryRegStr('Software\Tencent\WeChat', 'InstallPath') + 'WeChat.exe';
    Candidates[1] := TryRegStr('Software\Tencent\Weixin', 'InstallPath') + 'Weixin.exe';
    Result := FirstExisting(Candidates);
    if Result = '' then
    begin
      SetLength(Candidates, 4);
      Candidates[0] := 'C:\Program Files\Tencent\WeChat\WeChat.exe';
      Candidates[1] := 'C:\Program Files\Tencent\Weixin\Weixin.exe';
      Candidates[2] := 'C:\Program Files (x86)\Tencent\WeChat\WeChat.exe';
      Candidates[3] := 'D:\Program Files\Tencent\WeChat\WeChat.exe';
      Result := FirstExisting(Candidates);
    end;
  end
  else if AAppName = 'QQ' then
  begin
    SetLength(Candidates, 3);
    Candidates[0] := TryRegStr('Software\Tencent\QQ2009', 'Install') + 'QQ.exe';
    Candidates[1] := 'C:\Program Files\Tencent\QQNT\QQ.exe';
    Candidates[2] := 'C:\Program Files\Tencent\QQ\Bin\QQ.exe';
    Result := FirstExisting(Candidates);
  end
  else if AAppName = '钉钉' then
  begin
    SetLength(Candidates, 4);
    Candidates[0] := 'C:\Program Files\DingTalk\main\main.exe';
    Candidates[1] := 'C:\Program Files (x86)\DingTalk\main\main.exe';
    Candidates[2] := 'C:\Program Files\DingTalk\DingTalk.exe';
    Candidates[3] := 'D:\Program Files\DingTalk\main\main.exe';
    Result := FirstExisting(Candidates);
  end;
end;

procedure TMainForm.SendDocToApp(const AAppName: string);
var
  Doc: TArchiveDoc;
  PdfPath, Exe: string;
begin
  if (FSelArchIdx < 0) or (FSelArchIdx > High(FArchiveDocs)) then Exit;
  Doc := FArchiveDocs[FSelArchIdx];
  PdfPath := ArchiveDocPdfPath(FRoot, Doc);
  if not FileExists(PdfPath) then
  begin
    ShowMessage('未找到归档 PDF 文件：' + PdfPath);
    Exit;
  end;
  if not CopyFilesToClipboard([PdfPath]) then
  begin
    ShowMessage('文件复制到剪贴板失败');
    Exit;
  end;
  if AAppName = 'clipboard' then
  begin
    SetStatus('已复制「' + Doc.Title + '」，在微信/QQ 聊天窗口按 Ctrl+V 粘贴发送');
    ShowMessage('已复制到剪贴板：' + LineEnding + PdfPath + LineEnding + LineEnding +
      '在微信 / QQ 的聊天窗口按 Ctrl+V 粘贴后点击发送即可。');
    Exit;
  end;
  Exe := FindAppExe(AAppName);
  if Exe <> '' then
  begin
    {$IFDEF MSWINDOWS}
    _ShellExecuteW(0, 'open', PWideChar(WideString(Exe)), nil, nil, SW_SHOWNORMAL);
    {$ENDIF}
    SetStatus(Format('已复制「%s」并打开%s，在聊天窗口按 Ctrl+V 粘贴发送',
      [Doc.Title, AAppName]));
    ShowMessage(Format('已复制文件并打开%s。%s在聊天窗口按 Ctrl+V 粘贴后发送即可。',
      [AAppName, LineEnding]));
  end
  else
  begin
    SetStatus(Format('未检测到 %s，文件已复制到剪贴板', [AAppName]));
    ShowMessage(Format('未检测到本机安装的 %s。%s文件已复制到剪贴板，打开聊天窗口按 Ctrl+V 粘贴即可发送。',
      [AAppName, LineEnding]));
  end;
end;

procedure TMainForm.MenuSendToClick(Sender: TObject);
var
  S: string;
begin
  if (FSelArchIdx < 0) or (FSelArchIdx > High(FArchiveDocs)) then Exit;
  S := (Sender as TMenuItem).Caption;
  if Pos('微信', S) > 0 then
    SendDocToApp('微信')
  else if Pos('QQ', S) > 0 then
    SendDocToApp('QQ')
  else if Pos('钉钉', S) > 0 then
    SendDocToApp('钉钉')
  else
    SendDocToApp('clipboard');
end;

procedure TMainForm.MenuOpenFolderClick(Sender: TObject);
begin
  BtnArchFolderClick(Sender);
end;

{ ========== 文档导入 ========== }

function TMainForm.LoadWithPassword(const APath: string; ADoc: TScanDocument;
  out AErr: string): Boolean;
var
  NeedPwd: Boolean;
  Pwd: string;
  Tries: Integer;
begin
  Result := LoadDocumentEx(APath, '', ADoc, AErr, NeedPwd);
  if Result or not NeedPwd then Exit;
  Tries := 0;
  while NeedPwd and (Tries < 3) do
  begin
    Pwd := '';
    if not InputQuery('需要密码', '该 PDF 已加密，请输入打开密码：', Pwd) then
    begin
      AErr := '已取消输入密码';
      Exit(False);
    end;
    Inc(Tries);
    Result := LoadDocumentEx(APath, Pwd, ADoc, AErr, NeedPwd);
    if Result then Exit;
  end;
end;

procedure TMainForm.OpenPaths(APaths: TStrings);
var
  I, J: Integer;
  Path, Err, Pwd: string;
  Tmp: TScanDocument;
  Img: TFPCustomImage;
  P: TScanPage;
  Ok, NeedPwd: Boolean;
  Tries: Integer;
begin
  if (APaths = nil) or (APaths.Count = 0) then Exit;
  FPrefillTitle := '';
  FPrefillCat := '';
  FLastOcrSummary := '';
  if APaths.Count = 1 then
  begin
    Path := APaths[0];
    if not (FileExists(Path) or DirectoryExists(Path)) then
    begin
      SetStatus('文件不存在：' + Path);
      AppendAppLog('OpenPaths: 文件不存在 ' + Path);
      ShowMessage('文件不存在：' + Path);
      Exit;
    end;
    if not IsSupportedInput(Path) then
    begin
      SetStatus('不支持的文件：' + ExtractFileName(Path));
      ShowMessage('不支持的文件类型：' + ExtractFileName(Path));
      Exit;
    end;
    if LoadWithPassword(Path, FDoc, Err) then
    begin
      FFromArchive := False;
      AutoRotateDoc(FDoc);
      RefreshPageList;
      FCompareMode := False;
      ShowView(pvWork);
      ShowCurrentPage;
      SetStatus(Format('已导入 %d 页：%s', [FDoc.PageCount,
        ExtractFileName(ExcludeTrailingPathDelimiter(Path))]));
    end
    else
    begin
      AppendAppLog('OpenPaths 失败: ' + Path + ' -> ' + Err);
      ShowMessage('打开失败：' + Err);
    end;
    Exit;
  end;

  { 多个文件：按顺序合并为一个多页文档 }
  FDoc.Clear;
  Tmp := TScanDocument.Create;
  try
    for I := 0 to APaths.Count - 1 do
    begin
      Path := APaths[I];
      if DirectoryExists(Path) then Continue;
      if SameText(ExtractFileExt(Path), '.pdf') then
      begin
        Ok := LoadPdfDocumentEx(Path, '', Tmp, Err, NeedPwd);
        Tries := 0;
        while (not Ok) and NeedPwd and (Tries < 3) do
        begin
          Pwd := '';
          if not InputQuery('需要密码', '该 PDF 已加密，请输入打开密码：' + ExtractFileName(Path), Pwd) then
            Break;
          Inc(Tries);
          Ok := LoadPdfDocumentEx(Path, Pwd, Tmp, Err, NeedPwd);
        end;
        if Ok then
        begin
          for J := 0 to Tmp.PageCount - 1 do
            FDoc.AddPage(Tmp[J]);
          Tmp.Pages.Clear; // 页面对象所有权转给 FDoc，不释放
        end;
      end
      else if IsSupportedImage(Path) then
      begin
        Img := nil;
        if LoadImageFile(Path, Img, Err) then
        begin
          P := TScanPage.Create;
          try
            P.Image := Img;
            P.SourceName := Path;
            FDoc.AddPage(P);
          except
            P.Free;
          end;
        end;
      end;
    end;
  finally
    Tmp.Free;
  end;
  if FDoc.PageCount > 0 then
  begin
    FFromArchive := False;
    AutoRotateDoc(FDoc);
    FDoc.Kind := dkImages;
    FDoc.SourcePath := ExtractFilePath(APaths[0]);
    RefreshPageList;
    FCompareMode := False;
    ShowView(pvWork);
    ShowCurrentPage;
    SetStatus(Format('已导入 %d 个文件，共 %d 页', [APaths.Count, FDoc.PageCount]));
  end
  else
    SetStatus('导入的文件中没有可打开的图片或 PDF');
end;

procedure TMainForm.FormDropFiles(Sender: TObject; const FileNames: array of string);
var
  SL: TStringList;
  I: Integer;
begin
  if Length(FileNames) = 0 then Exit;
  SL := TStringList.Create;
  try
    for I := 0 to High(FileNames) do SL.Add(FileNames[I]);
    { 归档库拖入：自动校正并直接归类存档；工作台仍走导入校直流程 }
    if FCurrentView = pvHome then
      DropFilesToArchive(SL)
    else
      OpenPaths(SL);
  finally
    SL.Free;
  end;
end;

procedure TMainForm.WorkFormDropFiles(Sender: TObject; const FileNames: array of string);
var
  SL: TStringList;
  I: Integer;
begin
  if Length(FileNames) = 0 then Exit;
  SL := TStringList.Create;
  try
    for I := 0 to High(FileNames) do SL.Add(FileNames[I]);
    OpenPaths(SL);
  finally
    SL.Free;
  end;
end;

procedure TMainForm.DropFilesToArchive(APaths: TStringList);
var
  Doc, Tmp: TScanDocument;
  I, J, Done, Fail, Tries: Integer;
  Path, Err, Title, Cat, Src, Pwd: string;
  NeedPwd, Ok: Boolean;
  Img: TFPCustomImage;
  P: TScanPage;
  Sag: Double;
  Cats: TStringArray;
  E: TArchiveDoc;
  Found: Boolean;
begin
  ReadSettings;
  Doc := TScanDocument.Create;
  Tmp := TScanDocument.Create;
  try
    for I := 0 to APaths.Count - 1 do
    begin
      Path := APaths[I];
      if DirectoryExists(Path) then Continue;
      if SameText(ExtractFileExt(Path), '.pdf') then
      begin
        Ok := LoadPdfDocumentEx(Path, '', Tmp, Err, NeedPwd);
        Tries := 0;
        while (not Ok) and NeedPwd and (Tries < 3) do
        begin
          Pwd := '';
          if not InputQuery('需要密码', '该 PDF 已加密，请输入打开密码：' + ExtractFileName(Path), Pwd) then
            Break;
          Inc(Tries);
          Ok := LoadPdfDocumentEx(Path, Pwd, Tmp, Err, NeedPwd);
        end;
        if Ok then
        begin
          for J := 0 to Tmp.PageCount - 1 do
            Doc.AddPage(Tmp[J]);
          Tmp.Pages.Clear; // 页面对象所有权转给 Doc，不释放
        end
        else
          AppendAppLog('拖入归档失败 ' + Path + ': ' + Err);
      end
      else if IsSupportedImage(Path) then
      begin
        Img := nil;
        if LoadImageFile(Path, Img, Err) then
        begin
          P := TScanPage.Create;
          try
            P.Image := Img;
            P.SourceName := Path;
            Doc.AddPage(P);
          except
            P.Free;
          end;
        end
        else
          AppendAppLog('拖入归档失败 ' + Path + ': ' + Err);
      end;
    end;

    if Doc.PageCount = 0 then
    begin
      ShowMessage('拖入的文件中没有可归档的 PDF 或图片');
      SetStatus('拖入归档：没有可归档的文件');
      Exit;
    end;

    { 自动校正后再归档，保证封面缩略图与 PDF 均为校正结果 }
    ProgressBar.Max := Doc.PageCount;
    ProgressBar.Position := 0;
    Done := 0;
    Fail := 0;
    for I := 0 to Doc.PageCount - 1 do
    begin
      ProgressBar.Position := I;
      SetStatus(Format('拖入归档：正在自动校正第 %d/%d 页…', [I + 1, Doc.PageCount]));
      Application.ProcessMessages;
      if AutoFixPage(Doc[I], FSettings, Sag) then Inc(Done)
      else Inc(Fail);
    end;
    ProgressBar.Position := Doc.PageCount;

    Title := ChangeFileExt(ExtractFileName(APaths[0]), '');
    if Trim(Title) = '' then Title := '扫描文档';
    Src := ExtractFileName(ExcludeTrailingPathDelimiter(ExtractFilePath(APaths[0])));
    Cats := ListCategories(FRoot);
    Found := False;
    if FSelectedCat <> '' then
      for I := 0 to High(Cats) do
        if SameText(Cats[I], FSelectedCat) then
        begin
          Found := True;
          Break;
        end;
    if Found then
      Cat := FSelectedCat
    else
      Cat := SuggestCategory(Src + ' ' + Title, Cats);

    if not AddArchiveDoc(FRoot, Title, Cat, Src, Doc, E, Err) then
    begin
      ShowMessage('拖入归档失败：' + Err);
      SetStatus('拖入归档失败：' + Err);
      Exit;
    end;

    FSelectedCat := '';
    FSelArchIdx := -1;
    RefreshArchive;
    for I := 0 to High(FArchiveDocs) do
      if FArchiveDocs[I].Id = E.Id then
      begin
        FSelArchIdx := I;
        Break;
      end;
    UpdateArchiveButtons;
    ArchiveBox.Invalidate;
    SetStatus(Format('已拖入归档：%s（%s · v%d · %d 页）',
      [E.Title, E.Category, E.Version, E.PageCount]));
  finally
    Tmp.Free;
    Doc.Free;
  end;
end;

procedure TMainForm.BtnOpenClick(Sender: TObject);
var
  Dlg: TOpenDialog;
begin
  Dlg := TOpenDialog.Create(Self);
  try
    Dlg.Filter := '扫描文档|*.pdf;*.jpg;*.jpeg;*.png;*.bmp;*.tif;*.tiff;*.gif|' +
      'PDF 文件|*.pdf|图片文件|*.jpg;*.jpeg;*.png;*.bmp;*.tif;*.tiff;*.gif|所有文件|*.*';
    Dlg.Options := [ofFileMustExist, ofAllowMultiSelect];
    if not Dlg.Execute then Exit;
    OpenPaths(Dlg.Files);
  finally
    Dlg.Free;
  end;
end;

procedure TMainForm.BtnImportFolderClick(Sender: TObject);
var
  Dlg: TSelectDirectoryDialog;
  SL: TStringList;
begin
  Dlg := TSelectDirectoryDialog.Create(Self);
  try
    Dlg.Title := '选择包含扫描图片的文件夹';
    if not Dlg.Execute then Exit;
    SL := TStringList.Create;
    try
      SL.Add(Dlg.FileName);
      OpenPaths(SL);
    finally
      SL.Free;
    end;
  finally
    Dlg.Free;
  end;
end;

function TMainForm.DefaultDocTitle: string;
var
  S, SN: string;
begin
  Result := '';
  S := ExcludeTrailingPathDelimiter(Trim(FDoc.SourcePath));
  if (FDoc.PageCount > 0) then
  begin
    SN := Trim(FDoc[0].SourceName);
    if (SN <> '') and FileExists(SN) and
       not SameText(ExtractFileExt(SN), '.pdf') then
      S := SN; // 首张图片文件名
  end;
  if S <> '' then
  begin
    if DirectoryExists(S) then
      Result := ExtractFileName(ExcludeTrailingPathDelimiter(S))
    else
      Result := ChangeFileExt(ExtractFileName(S), '');
  end;
  if Trim(Result) = '' then Result := '扫描文档';
end;

procedure TMainForm.DoSaveArchive;
var
  Cats: TStringArray;
  DefTitle, DefCat, Title, Cat, Err, Src: string;
  OcrInfo, OcrTitle, OcrCat: string;
  PIdx: Integer;
  E: TArchiveDoc;
  I, Done, Fail: Integer;
  Sag: Double;
begin
  if FDoc.PageCount = 0 then
  begin
    ShowMessage('请先导入扫描文档：点击右上角「导入扫描件」，或把 PDF / 图片拖到窗口');
    Exit;
  end;
  ReadSettings;

  { 自动校正尚未处理的页面（从归档库打开的文件本身已是校正结果，不再重复处理） }
  Done := 0;
  Fail := 0;
  ProgressBar.Max := FDoc.PageCount;
  ProgressBar.Position := 0;
  if not FFromArchive then
    for I := 0 to FDoc.PageCount - 1 do
    begin
      if FDoc[I].Corrected = nil then
      begin
        ProgressBar.Position := I;
        SetStatus(Format('正在自动校正第 %d/%d 页…', [I + 1, FDoc.PageCount]));
        Application.ProcessMessages;
        if AutoFixPage(FDoc[I], FSettings, Sag) then Inc(Done)
        else Inc(Fail);
      end;
    end;
  ProgressBar.Position := FDoc.PageCount;
  if (Done > 0) or (Fail > 0) then
  begin
    FCompareMode := False;
    ShowCurrentPage;
    SetStatus(Format('自动校正完成：成功 %d 页，失败 %d 页', [Done, Fail]));
  end;

  Cats := ListCategories(FRoot);
  DefTitle := DefaultDocTitle;
  DefCat := SuggestCategory(ExtractFileName(ExcludeTrailingPathDelimiter(FDoc.SourcePath)) +
    ' ' + DefTitle, Cats);
  { 打开保存对话框时不再强制同步 OCR（大文档会卡住界面）；需要时在对话框内点「OCR 智能识别」 }
  OcrInfo := '';
  OcrTitle := '';
  OcrCat := '';
  if (FPrefillTitle <> '') or (FLastOcrSummary <> '') then
  begin
    OcrTitle := FPrefillTitle;
    OcrCat := FPrefillCat;
    if FLastOcrSummary <> '' then
    begin
      PIdx := PageList.ItemIndex;
      if (PIdx < 0) or (PIdx >= FDoc.PageCount) then PIdx := 0;
      OcrInfo := Format('OCR 已识别（第 %d 页）：%s', [PIdx + 1, FLastOcrSummary]) + LineEnding +
        '已据此预填标题与分类，可直接改成你想要的文件名。';
    end;
  end;
  if OcrInfo = '' then
    OcrInfo := '可直接填写文档标题与归档分类；需要自动提取时点击「OCR 智能识别」。';
  if OcrTitle <> '' then DefTitle := OcrTitle;
  if OcrCat <> '' then DefCat := OcrCat;
  if not AskArchiveInfo(FRoot, DefTitle, DefCat, Cats, Title, Cat, OcrInfo) then
  begin
    SetStatus('已取消归档');
    Exit;
  end;

  Src := ExcludeTrailingPathDelimiter(Trim(FDoc.SourcePath));
  if Src <> '' then Src := ExtractFileName(Src);
  if not AddArchiveDoc(FRoot, Title, Cat, Src, FDoc, E, Err) then
  begin
    ShowMessage('归档失败：' + Err);
    SetStatus('归档失败：' + Err);
    Exit;
  end;
  FPrefillTitle := '';
  FPrefillCat := '';
  FLastOcrSummary := '';

  ShowMessage('已归档到：' + IncludeTrailingPathDelimiter(FRoot) + E.RelFile + LineEnding +
    Format('版本 v%d · 归档日期 %s · 共 %d 页', [E.Version, E.SavedDate, E.PageCount]) +
    IfThen(SameText(Cat, '发票'),
      LineEnding + '发票已归档：可在归档库点「发票打印 / 归档」选择多张发票合并打印。', ''));
  FSelectedCat := '';
  FSelArchIdx := -1;
  ShowView(pvHome);
  SetStatus(Format('已归档：%s（v%d · %s · %d 页）',
    [E.RelFile, E.Version, E.SavedDate, E.PageCount]));
end;

procedure TMainForm.BtnSaveArchiveClick(Sender: TObject);
begin
  DoSaveArchive;
end;

{ ========== 手机扫描联动 ========== }

const
  PhoneListenPort = 8790;

function TMainForm.FindPhonePageFile: string;
var
  ExeDir: string;
  I: Integer;
  Candidates: array[0..4] of string;
begin
  ExeDir := IncludeTrailingPathDelimiter(ExtractFilePath(ParamStr(0)));
  Candidates[0] := ExeDir + 'mobile' + PathDelim + 'index.html';
  Candidates[1] := ExeDir + '..' + PathDelim + 'mobile' + PathDelim + 'index.html';
  Candidates[2] := ExeDir + '..' + PathDelim + '..' + PathDelim + 'mobile' + PathDelim + 'index.html';
  Candidates[3] := ExeDir + '..' + PathDelim + '..' + PathDelim + '..' + PathDelim + 'mobile' + PathDelim + 'index.html';
  Candidates[4] := ExeDir + '..' + PathDelim + '..' + PathDelim + '..' + PathDelim + '..' + PathDelim + 'mobile' + PathDelim + 'index.html';
  for I := 0 to High(Candidates) do
    if FileExists(Candidates[I]) then
      Exit(ExpandFileName(Candidates[I]));
  Result := ExpandFileName(Candidates[0]);
end;

procedure TMainForm.EnsurePhoneDialog;
var
  Dlg: TForm;
  L: TLabel;
  BtnCopy, BtnClose, BtnBtChoose, BtnBtOpen: TFlatButton;
begin
  if FPhoneDlg <> nil then Exit;
  Dlg := TForm.CreateNew(Self);
  FPhoneDlg := Dlg;
  Dlg.Caption := '多端输入';
  Dlg.BorderStyle := bsDialog;
  Dlg.Position := poMainFormCenter;
  Dlg.Color := clWhite;
  Dlg.Font.Name := 'Microsoft YaHei UI';
  Dlg.Font.Height := -14;
  Dlg.ClientWidth := 540;
  Dlg.ClientHeight := 604;
  Dlg.OnClose := @PhoneDlgCloseEvent;

  L := TLabel.Create(Dlg);
  L.Parent := Dlg;
  L.AutoSize := False;
  L.SetBounds(22, 14, 496, 28);
  L.Font.Height := -16;
  L.Font.Style := [fsBold];
  L.Font.Color := ColText;
  L.Caption := '多端输入：电脑摄像头 / 手机 Wi‑Fi / 蓝牙';

  { ① 电脑摄像头 }
  L := TLabel.Create(Dlg);
  L.Parent := Dlg;
  L.AutoSize := False;
  L.SetBounds(22, 50, 496, 22);
  L.Font.Height := -13;
  L.Font.Style := [fsBold];
  L.Font.Color := ColText;
  L.Caption := '① 电脑摄像头（本机内置 / USB 摄像头）';

  FInputDlgCamInfo := TLabel.Create(Dlg);
  FInputDlgCamInfo.Parent := Dlg;
  FInputDlgCamInfo.AutoSize := False;
  FInputDlgCamInfo.SetBounds(22, 73, 352, 24);
  FInputDlgCamInfo.Font.Height := -12;
  FInputDlgCamInfo.Font.Color := ColMuted;
  FInputDlgCamInfo.Caption := '正在检测摄像头…';

  FInputDlgCamBtn := NewDlgButton(Dlg, Dlg, 384, 68, 134, 30, '打开摄像头…', True);
  FInputDlgCamBtn.OnClick := @BtnOpenCameraClick;

  { ② 手机 / 平板 Wi‑Fi }
  L := TLabel.Create(Dlg);
  L.Parent := Dlg;
  L.AutoSize := False;
  L.SetBounds(22, 112, 496, 22);
  L.Font.Height := -13;
  L.Font.Style := [fsBold];
  L.Font.Color := ColText;
  L.Caption := '② 手机 / 平板（同一 Wi‑Fi，浏览器拍照上传）';

  FPhoneDlgUrl := TEdit.Create(Dlg);
  FPhoneDlgUrl.Parent := Dlg;
  FPhoneDlgUrl.SetBounds(22, 138, 356, 28);
  FPhoneDlgUrl.ReadOnly := True;
  FPhoneDlgUrl.Color := ColBg;
  FPhoneDlgUrl.Font.Height := -14;
  FPhoneDlgUrl.Text := FPhoneUrl;

  BtnCopy := NewDlgButton(Dlg, Dlg, 386, 137, 112, 30, '复制地址');
  BtnCopy.OnClick := @CopyPhoneUrlClick;

  L := TLabel.Create(Dlg);
  L.Parent := Dlg;
  L.AutoSize := False;
  L.WordWrap := True;
  L.SetBounds(22, 170, 496, 20);
  L.Font.Height := -12;
  L.Font.Color := ColMuted;
  L.Caption := FPhoneOtherUrls;

  FPhoneDlgStatus := TLabel.Create(Dlg);
  FPhoneDlgStatus.Parent := Dlg;
  FPhoneDlgStatus.AutoSize := False;
  FPhoneDlgStatus.SetBounds(22, 192, 496, 22);
  FPhoneDlgStatus.Font.Height := -13;
  FPhoneDlgStatus.Font.Style := [fsBold];
  FPhoneDlgStatus.Font.Color := ColGreen;
  FPhoneDlgStatus.Caption := '服务运行中　·　等待手机上传…';

  { ③ 蓝牙接收 }
  L := TLabel.Create(Dlg);
  L.Parent := Dlg;
  L.AutoSize := False;
  L.SetBounds(22, 226, 496, 22);
  L.Font.Height := -13;
  L.Font.Style := [fsBold];
  L.Font.Color := ColText;
  L.Caption := '③ 蓝牙接收（手机「分享 → 蓝牙」发送到电脑）';

  FInputDlgBtPath := TEdit.Create(Dlg);
  FInputDlgBtPath.Parent := Dlg;
  FInputDlgBtPath.SetBounds(22, 252, 330, 28);
  FInputDlgBtPath.ReadOnly := True;
  FInputDlgBtPath.Color := ColBg;
  FInputDlgBtPath.Font.Height := -12;
  FInputDlgBtPath.Text := FBtDir;

  BtnBtChoose := NewDlgButton(Dlg, Dlg, 358, 251, 96, 30, '选择文件夹…');
  BtnBtChoose.OnClick := @BtChooseDirClick;

  BtnBtOpen := NewDlgButton(Dlg, Dlg, 460, 251, 58, 30, '打开');
  BtnBtOpen.OnClick := @BtOpenDirClick;

  FInputDlgBtStatus := TLabel.Create(Dlg);
  FInputDlgBtStatus.Parent := Dlg;
  FInputDlgBtStatus.AutoSize := False;
  FInputDlgBtStatus.SetBounds(22, 288, 496, 22);
  FInputDlgBtStatus.Font.Height := -13;
  FInputDlgBtStatus.Font.Style := [fsBold];
  FInputDlgBtStatus.Font.Color := ColGreen;
  FInputDlgBtStatus.Caption := '蓝牙监视中　·　已自动导入 0 张';

  FInputDlgChkNewDoc := TCheckBox.Create(Dlg);
  FInputDlgChkNewDoc.Parent := Dlg;
  FInputDlgChkNewDoc.SetBounds(22, 322, 496, 22);
  FInputDlgChkNewDoc.Font.Name := 'Microsoft YaHei UI';
  FInputDlgChkNewDoc.Font.Height := -12;
  FInputDlgChkNewDoc.Caption := '手机上传的图片作为新文档导入（不追加到当前文档）';
  FInputDlgChkNewDoc.Checked := FConfig.PhoneNewDoc;
  FInputDlgChkNewDoc.OnClick := @PhoneNewDocClick;

  L := TLabel.Create(Dlg);
  L.Parent := Dlg;
  L.AutoSize := False;
  L.WordWrap := True;
  L.SetBounds(22, 352, 496, 184);
  L.Font.Height := -12;
  L.Font.Color := ColMuted;
  L.Caption :=
    '摄像头：点击「打开摄像头…」，在摄像头窗口点「拍照并导入工作台」，每次拍摄都会自动加入当前文档并完成转正、透视拉正与纸张展平，可连续拍摄多页。' + LineEnding +
    '手机 Wi‑Fi：手机和电脑连接同一个 Wi‑Fi / 局域网，手机浏览器打开上面的地址，拍照或选图后发送到电脑，即自动导入并校正。' + LineEnding +
    '蓝牙：在 Windows「设置 → 蓝牙和设备 → 通过蓝牙发送或接收文件」点「接收文件」，手机用「分享 → 蓝牙」选择本电脑发送；收到的图片会自动导入。若实际接收位置不同，请点「选择文件夹…」指向该目录（默认监视「文档\Bluetooth Exchange Folder」）。' + LineEnding +
    '提示：关闭本窗口不影响手机上传与蓝牙监听；若手机打不开网页，请在 Windows 防火墙中允许本程序访问「专用网络」。';

  BtnClose := NewDlgButton(Dlg, Dlg, 428, 556, 90, 32, '关闭');
  BtnClose.Cancel := True;
  BtnClose.OnClick := @ClosePhoneDlgClick;

  UpdateInputDlgStatus;
end;

procedure TMainForm.BtnPhoneClick(Sender: TObject);
var
  Err, PageFile, UploadDir: string;
  Addrs: TPhoneAddrArray;
  I: Integer;
begin
  if FPhoneServer = nil then Exit;
  if not FPhoneServer.Active then
  begin
    PageFile := FindPhonePageFile;
    UploadDir := IncludeTrailingPathDelimiter(ExtractFilePath(ParamStr(0))) + 'phone_uploads';
    if not FPhoneServer.Start(PhoneListenPort, PageFile, UploadDir, Err) then
    begin
      SetStatus('手机扫描服务启动失败：' + Err);
      ShowMessage('手机扫描服务启动失败：' + Err + LineEnding +
        '请关闭占用该端口的程序后重试。');
      Exit;
    end;
    Addrs := FPhoneServer.LanAddresses;
    FPhoneUrl := '';
    FPhoneOtherUrls := '';
    if Length(Addrs) > 0 then
      FPhoneUrl := FPhoneServer.URLForHost(Addrs[0]);
    for I := 1 to High(Addrs) do
    begin
      if FPhoneOtherUrls <> '' then FPhoneOtherUrls := FPhoneOtherUrls + '　';
      FPhoneOtherUrls := FPhoneOtherUrls + FPhoneServer.URLForHost(Addrs[I]);
    end;
    if FPhoneUrl = '' then
    begin
      FPhoneUrl := FPhoneServer.URLForHost('127.0.0.1');
      FPhoneOtherUrls := '未检测到局域网地址，请检查电脑是否已连接 Wi-Fi 或网线。';
    end
    else if FPhoneOtherUrls <> '' then
      FPhoneOtherUrls := '其他可用地址：' + FPhoneOtherUrls;
    FPhoneTimer.Enabled := True;
  end;
  EnsurePhoneDialog;
  if FPhoneDlgUrl <> nil then FPhoneDlgUrl.Text := FPhoneUrl;
  UpdateInputDlgStatus;
  if FPhoneDlgStatus <> nil then
    FPhoneDlgStatus.Caption := Format('服务运行中　·　已接收 %d 张　·　等待手机上传…',
      [FPhoneServer.ReceivedCount]);
  FPhoneDlg.Show;
  FPhoneDlg.BringToFront;
  SetStatus('多端输入已就绪：摄像头可直接拍照；手机浏览器打开 ' + FPhoneUrl);
end;

procedure TMainForm.CopyPhoneUrlClick(Sender: TObject);
begin
  if FPhoneUrl = '' then Exit;
  Clipboard.AsText := FPhoneUrl;
  if FPhoneDlgStatus <> nil then
    FPhoneDlgStatus.Caption := '已复制地址：' + FPhoneUrl;
  SetStatus('已复制手机扫描地址：' + FPhoneUrl);
end;

procedure TMainForm.ClosePhoneDlgClick(Sender: TObject);
begin
  if FPhoneDlg <> nil then FPhoneDlg.Hide;
end;

procedure TMainForm.PhoneDlgCloseEvent(Sender: TObject; var CloseAction: TCloseAction);
begin
  CloseAction := caHide;
end;

procedure TMainForm.PhoneTimerTimer(Sender: TObject);
begin
  if (FPhoneServer = nil) or not FPhoneServer.Active then Exit;
  ProcessPendingPhoneUploads;
  if (FPhoneDlg <> nil) and FPhoneDlg.Visible and (FPhoneDlgStatus <> nil) then
    FPhoneDlgStatus.Caption := Format('服务运行中　·　已接收 %d 张　·　等待手机上传…',
      [FPhoneServer.ReceivedCount]);
end;

{ 把一个外部来源（手机上传 / 摄像头拍摄 / 蓝牙接收）的图片追加到当前文档并自动校正 }
function TMainForm.AppendExternalImage(const AFileName: string;
  out AErr: string): Boolean;
var
  Img: TFPCustomImage;
  P: TScanPage;
  Q: TQuad;
  Turn: Integer;
  Sag: Double;
begin
  Result := False;
  AErr := '';
  Img := nil;
  if not LoadImageFile(AFileName, Img, AErr) then Exit;
  if FDoc.PageCount = 0 then
  begin
    FDoc.Clear;
    FDoc.Kind := dkImages;
    FDoc.SourcePath := AFileName;
    FFromArchive := False;
  end;
  P := TScanPage.Create;
  P.Image := Img;
  P.SourceName := AFileName;
  FDoc.AddPage(P);
  { 仅对刚导入的图片自动转正 }
  if DetectPageTurn(P.Image, Turn) and (Turn <> 0) then
  begin
    P.Image := RotateImage90(P.Image, Turn);
    if AutoDetectQuad(P.Image, Q) then
      P.Quad := Q;
  end;
  { 自动透视 / 去倾斜 + 纸张展平 }
  AutoFixPage(P, FSettings, Sag);
  Result := True;
end;

procedure TMainForm.AfterExternalImport(AAdded: Integer);
begin
  if AAdded <= 0 then Exit;
  FCompareMode := False;
  RefreshPageList;
  PageList.ItemIndex := FDoc.PageCount - 1;
  ShowView(pvWork);
  ShowCurrentPage;
end;

procedure TMainForm.ProcessPendingPhoneUploads;
var
  Ups: TPhoneUploadArray;
  I, Added: Integer;
  Err: string;
begin
  if FPhoneServer = nil then Exit;
  Ups := FPhoneServer.TakeUploads;
  if Length(Ups) = 0 then Exit;
  ReadSettings;
  if FConfig.PhoneNewDoc and (FDoc.PageCount > 0) then
  begin
    case MessageDlg('当前已打开文档（' + IntToStr(FDoc.PageCount) + ' 页）。' + LineEnding +
      '手机上传的图片要新建文档吗？' + LineEnding +
      '是：清空当前文档并新建；否：追加到当前文档；取消：暂不导入。',
      mtConfirmation, [mbYes, mbNo, mbCancel], 0) of
      mrYes:
        begin
          FDoc.Clear;
          FFromArchive := False;
          FPrefillTitle := '';
          FPrefillCat := '';
          FLastOcrSummary := '';
          SetLength(FLastOcrTable.Rows, 0);
          FLastOcrTable.ColCount := 0;
        end;
      mrNo: ;
    else
      begin
        for I := 0 to High(Ups) do
          FPhoneServer.EnqueueUpload(Ups[I]);
        Exit;
      end;
    end;
  end;
  Added := 0;
  for I := 0 to High(Ups) do
  begin
    if AppendExternalImage(Ups[I].FilePath, Err) then
      Inc(Added)
    else
      SetStatus('手机上传的图片无法打开：' + ExtractFileName(Ups[I].FilePath) +
        '（' + Err + '）');
  end;
  if Added = 0 then Exit;
  AfterExternalImport(Added);
  Inc(FPhoneUploadSeq, Added);
  SetStatus(Format('已接收手机扫描 %d 张并自动校正（当前共 %d 页），可继续微调后保存归档',
    [Added, FDoc.PageCount]));
end;

{ ========== 多端输入：电脑摄像头 / 蓝牙接收 ========== }

procedure TMainForm.PhoneNewDocClick(Sender: TObject);
begin
  ReadSettings;
  if FInputDlgChkNewDoc <> nil then
    FConfig.PhoneNewDoc := FInputDlgChkNewDoc.Checked;
  SaveAppConfig(FConfig);
  if FConfig.PhoneNewDoc then
    SetStatus('手机上传已设为：新建文档（当前已有文档时上传前会先确认）')
  else
    SetStatus('手机上传已设为：追加到当前文档');
end;

procedure TMainForm.UpdateInputDlgStatus;
var
  Devs: TCameraDeviceArray;
begin
  if FInputDlgCamInfo <> nil then
  begin
    Devs := EnumerateCameras;
    if Length(Devs) = 0 then
      FInputDlgCamInfo.Caption := '未检测到本机摄像头（可外接 USB 摄像头，或用手机拍照）'
    else if Length(Devs) = 1 then
      FInputDlgCamInfo.Caption := '检测到摄像头：' + Devs[0].Name
    else
      FInputDlgCamInfo.Caption := Format('检测到 %d 个摄像头：%s', [Length(Devs), Devs[0].Name]);
  end;
  if FInputDlgBtPath <> nil then
    FInputDlgBtPath.Text := FBtDir;
  if FInputDlgBtStatus <> nil then
    if (FBtTimer <> nil) and FBtTimer.Enabled then
      FInputDlgBtStatus.Caption := Format('蓝牙监视中　·　已自动导入 %d 张', [FBtImported])
    else
      FInputDlgBtStatus.Caption := Format('蓝牙自动导入已关闭（可在「设置中心」启用）　·　已导入 %d 张', [FBtImported]);
end;

procedure TMainForm.BtnOpenCameraClick(Sender: TObject);
begin
  if FCameraForm = nil then
  begin
    FCameraForm := TCameraForm.CreateNew(Self);
    FCameraForm.OnCapture := @CameraCaptureHandler;
  end;
  FCameraForm.CaptureDir := FConfig.CameraCaptureDir;
  FCameraForm.PreferredDevice := FConfig.CameraDevice;
  FCameraForm.Show;
  FCameraForm.BringToFront;
end;

procedure TMainForm.CameraCaptureHandler(Sender: TObject; const AFileName: string);
var
  Err: string;
begin
  ReadSettings;
  if AppendExternalImage(AFileName, Err) then
  begin
    AfterExternalImport(1);
    if FCameraForm <> nil then
      FCameraForm.SetStatusText(Format('已拍摄并自动校正（当前文档共 %d 页），可继续拍摄下一张，或点击「关闭」回工作台微调。',
        [FDoc.PageCount]));
    SetStatus(Format('摄像头拍摄已导入并自动校正（当前共 %d 页），可继续微调后保存归档',
      [FDoc.PageCount]));
  end
  else
  begin
    if FCameraForm <> nil then
      FCameraForm.SetStatusText('拍摄的图片无法打开：' + Err);
    SetStatus('摄像头拍摄的图片无法打开：' + Err);
  end;
end;

function DefaultBluetoothDir: string;
var
  Docs: string;
  I: Integer;
  Candidates: array[0..2] of string;
  C: string;
begin
  Docs := IncludeTrailingPathDelimiter(GetEnvironmentVariable('USERPROFILE')) + 'Documents';
  Candidates[0] := Docs + PathDelim + 'Bluetooth Exchange Folder';
  Candidates[1] := Docs + PathDelim + 'Bluetooth';
  Candidates[2] := Docs + PathDelim + '蓝牙交换文件夹';
  for I := 0 to High(Candidates) do
    if DirectoryExists(Candidates[I]) then
      Exit(Candidates[I]);
  C := Candidates[0];
  try
    if not DirectoryExists(C) then
      ForceDirectories(C);
  except
    C := '';
  end;
  if (C = '') or not DirectoryExists(C) then
  begin
    C := IncludeTrailingPathDelimiter(ExtractFilePath(ParamStr(0))) + 'bluetooth_inbox';
    try
      if not DirectoryExists(C) then
        ForceDirectories(C);
    except
    end;
  end;
  Result := C;
end;

procedure TMainForm.InitBluetoothWatch;
begin
  if FConfig.BluetoothDir = '' then
    FConfig.BluetoothDir := DefaultBluetoothDir;
  SetBluetoothDir(FConfig.BluetoothDir, False);
  if FBtTimer <> nil then
    FBtTimer.Enabled := FConfig.BluetoothEnabled;
end;

procedure TMainForm.SetBluetoothDir(const ADir: string; ASave: Boolean);
var
  SR: TSearchRec;
  D, IniPath: string;
  Ini: TIniFile;
begin
  D := Trim(ADir);
  if D = '' then Exit;
  D := ExcludeTrailingPathDelimiter(ExpandFileName(D));
  try
    if not DirectoryExists(D) then
      ForceDirectories(D);
  except
    { 目录无法创建时仍保留路径，方便用户重新选择 }
  end;
  FBtDir := D;
  FBtDone.Clear;
  FBtSeen.Clear;
  if DirectoryExists(FBtDir) then
  begin
    if FindFirst(IncludeTrailingPathDelimiter(FBtDir) + '*', faAnyFile, SR) = 0 then
    try
      repeat
        if (SR.Attr and faDirectory) <> 0 then Continue;
        if IsSupportedImage(SR.Name) then
          FBtDone.Add(IncludeTrailingPathDelimiter(FBtDir) + SR.Name);
      until FindNext(SR) <> 0;
    finally
      FindClose(SR);
    end;
  end;
  if ASave then
  begin
    IniPath := IncludeTrailingPathDelimiter(ExtractFilePath(ParamStr(0))) + 'input.ini';
    try
      Ini := TIniFile.Create(IniPath);
      try
        Ini.WriteString('bluetooth', 'Dir', FBtDir);
      finally
        Ini.Free;
      end;
    except
    end;
    SetStatus('蓝牙 / 文件夹接收目录已设为：' + FBtDir + '（之后新出现的图片会自动导入）');
  end;
  UpdateInputDlgStatus;
end;

procedure TMainForm.BtTimerTimer(Sender: TObject);
var
  SR: TSearchRec;
  Path, SizeStr, Err: string;
  Added: Integer;
begin
  if FBtBusy or (FBtDir = '') or not DirectoryExists(FBtDir) then Exit;
  FBtBusy := True;
  Added := 0;
  try
    if FindFirst(IncludeTrailingPathDelimiter(FBtDir) + '*', faAnyFile, SR) = 0 then
    try
      repeat
        if (SR.Attr and faDirectory) <> 0 then Continue;
        if not IsSupportedImage(SR.Name) then Continue;
        Path := IncludeTrailingPathDelimiter(FBtDir) + SR.Name;
        if FBtDone.IndexOf(Path) >= 0 then Continue;
        SizeStr := IntToStr(SR.Size);
        if (SR.Size <= 0) or (FBtSeen.Values[Path] <> SizeStr) then
        begin
          { 首次发现或文件仍在复制：记录大小，等下一次扫描确认稳定后再导入 }
          FBtSeen.Values[Path] := SizeStr;
          Continue;
        end;
        ReadSettings;
        if AppendExternalImage(Path, Err) then
          Inc(Added)
        else
          SetStatus('蓝牙文件夹中的图片无法打开：' + SR.Name + '（' + Err + '）');
        FBtDone.Add(Path);
      until FindNext(SR) <> 0;
    finally
      FindClose(SR);
    end;
    if Added > 0 then
    begin
      AfterExternalImport(Added);
      Inc(FBtImported, Added);
      UpdateInputDlgStatus;
      SetStatus(Format('已接收蓝牙 / 文件夹传入的 %d 张图片并自动校正（当前共 %d 页），可继续微调后保存归档',
        [Added, FDoc.PageCount]));
    end;
  finally
    FBtBusy := False;
  end;
end;

procedure TMainForm.BtChooseDirClick(Sender: TObject);
var
  Dlg: TSelectDirectoryDialog;
begin
  Dlg := TSelectDirectoryDialog.Create(Self);
  try
    Dlg.Title := '选择蓝牙 / 手机传图接收文件夹';
    if DirectoryExists(FBtDir) then
      Dlg.InitialDir := FBtDir;
    if Dlg.Execute then
      SetBluetoothDir(Dlg.FileName, True);
  finally
    Dlg.Free;
  end;
end;

procedure TMainForm.BtOpenDirClick(Sender: TObject);
begin
  if FBtDir = '' then Exit;
  try
    if not DirectoryExists(FBtDir) then
      ForceDirectories(FBtDir);
  except
  end;
  if DirectoryExists(FBtDir) then
    OpenDocument(FBtDir);
end;

{ ========== 原工作台逻辑 ========== }

procedure TMainForm.SetStatus(const S: string);
begin
  StatusBar.SimpleText := S;
  if FWorkStatus <> nil then FWorkStatus.SimpleText := S;
end;

procedure TMainForm.ReadSettings;
begin
  { 校正选项统一来自「设置中心」配置 }
  FSettings.Mode := TCorrectionMode(FConfig.CorrectionMode);
  FSettings.AutoCrop := FConfig.OneKeyAutoCrop;
  FSettings.RemoveBackground := FConfig.OneKeyRemoveBg;
  FSettings.ManualAngle := 0;
end;

function TMainForm.CurrentPageImage(P: TScanPage): TFPCustomImage;
begin
  if P = nil then Exit(nil);
  if Assigned(P.Corrected) then Result := P.Corrected
  else Result := P.Image;
end;

{ 缓存滤镜前的页面底图：重复切换滤镜不会累积调色，几何校正后自动重新取底图 }
function TMainForm.EnsureEnhanceBase(AP: TScanPage): TFPCustomImage;
var
  Cur: TFPCustomImage;
  X, Y: Integer;
begin
  Cur := CurrentPageImage(AP);
  if Cur = nil then Exit(nil);
  if (FEnhanceBase <> nil) and (FEnhanceBasePage = AP) and
     (FEnhanceBaseSrc = Cur) and (FEnhanceBase.Width = Cur.Width) and
     (FEnhanceBase.Height = Cur.Height) then
    Exit(FEnhanceBase);
  FreeAndNil(FEnhanceBase);
  FEnhanceBase := TFPMemoryImage.Create(Cur.Width, Cur.Height);
  for Y := 0 to Cur.Height - 1 do
    for X := 0 to Cur.Width - 1 do
      FEnhanceBase.Colors[X, Y] := Cur.Colors[X, Y];
  FEnhanceBasePage := AP;
  FEnhanceBaseSrc := Cur;
  Result := FEnhanceBase;
end;

procedure TMainForm.RefreshEnhanceUI;
var
  F: TEnhanceFilter;
  I, S: Integer;
begin
  for F := Low(TEnhanceFilter) to High(TEnhanceFilter) do
    if FEnhanceBtns[F] <> nil then
    begin
      if F = FActiveFilter then
      begin
        FEnhanceBtns[F].BaseColor := RGBToColor(47, 124, 246);
        FEnhanceBtns[F].HotColor := RGBToColor(30, 100, 210);
        FEnhanceBtns[F].TextColor := clWhite;
        FEnhanceBtns[F].Bold := True;
      end
      else
      begin
        FEnhanceBtns[F].BaseColor := clWhite;
        FEnhanceBtns[F].HotColor := RGBToColor(232, 241, 255);
        FEnhanceBtns[F].TextColor := ColText;
        FEnhanceBtns[F].Bold := False;
      end;
    end;
  for I := 0 to 3 do
  begin
    if FShadowBtns[I] <> nil then
    begin
      S := FShadowBtns[I].Tag;
      if S = FShadowStrength then
      begin
        FShadowBtns[I].BaseColor := RGBToColor(28, 158, 104);
        FShadowBtns[I].HotColor := RGBToColor(20, 132, 86);
        FShadowBtns[I].TextColor := clWhite;
        FShadowBtns[I].Bold := True;
      end
      else
      begin
        FShadowBtns[I].BaseColor := clWhite;
        FShadowBtns[I].HotColor := RGBToColor(231, 247, 239);
        FShadowBtns[I].TextColor := ColText;
        FShadowBtns[I].Bold := False;
      end;
    end;
  end;
end;

procedure TMainForm.ApplyEnhanceUI(AFilter: TEnhanceFilter; AShadow: Integer);
const
  FilterNames: array[TEnhanceFilter] of string =
    ('原图', '柔和', '增强', '增亮', '灰度', '黑白');
var
  P: TScanPage;
  Base, Img: TFPCustomImage;
  Desc: string;
begin
  if (PageList.ItemIndex < 0) or (PageList.ItemIndex >= FDoc.PageCount) then
  begin
    ShowMessage('请先打开 PDF、图片或图片文件夹');
    Exit;
  end;
  CancelCanvasPick;
  P := FDoc[PageList.ItemIndex];
  Base := EnsureEnhanceBase(P);
  if Base = nil then Exit;
  try
    Img := ApplyEnhanceFilter(Base, AFilter, AShadow);
    if Img = nil then Exit;
    P.Corrected.Free;
    P.Corrected := Img;
    FEnhanceBaseSrc := Img;
    FActiveFilter := AFilter;
    FShadowStrength := AShadow;
    RefreshEnhanceUI;
    FCompareMode := False;
    if AShadow > 0 then
      Desc := Format('去阴影 %d%% + %s滤镜：%dx%d（可随时切换其他档位，不会叠加调色）',
        [AShadow, FilterNames[AFilter], Img.Width, Img.Height])
    else
      Desc := Format('图像滤镜「%s」：%dx%d（可随时切换其他档位，不会叠加调色）',
        [FilterNames[AFilter], Img.Width, Img.Height]);
    ShowFPCImage(Img, Desc);
  except
    on E: Exception do
    begin
      SetStatus('滤镜处理失败：' + E.Message);
      ShowMessage('滤镜处理失败：' + E.Message);
    end;
  end;
end;

procedure TMainForm.BtnEnhanceFilterClick(Sender: TObject);
begin
  ApplyEnhanceUI(TEnhanceFilter(TFlatButton(Sender).Tag), FShadowStrength);
end;

procedure TMainForm.BtnShadowClick(Sender: TObject);
begin
  ApplyEnhanceUI(FActiveFilter, TFlatButton(Sender).Tag);
end;

function TMainForm.RefinePage(AP: TScanPage; out AAngle, ASag: Double): Boolean;
const
  MinAngle = 0.06;
var
  S: TCorrectionSettings;
  DW: TDewarpSettings;
  C: TCurveCoeffs;
  Angle, Sag: Double;
  Base, NewImg: TFPCustomImage;
  Owned, DidChange: Boolean;
begin
  Result := False;
  AAngle := 0;
  ASag := 0;
  if (AP = nil) or (AP.Image = nil) then Exit;
  ReadSettings;
  S := FSettings;
  S.ManualAngle := 0;
  S.DeskewEnabled := True;
  DW := DefaultDewarpSettings;
  DW.AutoCrop := S.AutoCrop;
  DW.MarginPx := S.MarginPx;
  Base := CurrentPageImage(AP);
  Owned := False;
  try
    { 1) 在当前结果上再次估算并校正残余倾斜 }
    if EstimateSkewAngle(Base, Angle) and (Abs(Angle) >= MinAngle) and
       (Abs(Angle) <= 12.0) then
    begin
      NewImg := DeskewImage(Base, Angle, S);
      if NewImg <> nil then
      begin
        if Owned then Base.Free;
        Base := NewImg;
        Owned := True;
        AAngle := AAngle + Angle;
      end;
    end;
    { 2) 残余弯曲 / 竖线倾斜再展平一次 }
    if EstimatePageCurvature(Base, C) then
    begin
      Sag := Abs(C.A) * Sqr(Base.Width / 2);
      DidChange := False;
      NewImg := DewarpImage(Base, C, DW);
      if NewImg <> nil then
      begin
        if Owned then Base.Free;
        Base := NewImg;
        Owned := True;
        ASag := Max(ASag, Sag);
        DidChange := True;
      end;
      { 3) 展平可能带来轻微旋转，再校一次残余倾斜 }
      if DidChange and EstimateSkewAngle(Base, Angle) and
         (Abs(Angle) >= MinAngle) and (Abs(Angle) <= 12.0) then
      begin
        NewImg := DeskewImage(Base, Angle, S);
        if NewImg <> nil then
        begin
          if Owned then Base.Free;
          Base := NewImg;
          Owned := True;
          AAngle := AAngle + Angle;
        end;
      end;
    end;
    if Owned then
    begin
      AP.Corrected.Free;
      AP.Corrected := Base;
      Owned := False;
      Result := True;
    end;
  finally
    if Owned and (Base <> nil) then
      Base.Free;
  end;
end;

procedure TMainForm.BeginCanvasPick(AMode: Integer; ABtn: TIconButton);
begin
  CancelCanvasPick;
  FPickMode := AMode;
  FPickBtn := ABtn;
  if ABtn <> nil then ABtn.Active := True;
  if PageWork.Visible then PreviewBox.Cursor := crCross;
  case AMode of
    1: SetStatus('请在页面上单击要放置批注的位置（右键或 Esc 取消）');
    2: SetStatus('请在页面上单击要放置公章的位置（右键或 Esc 取消）');
    3: SetStatus('请在页面上单击要放置签字的位置（右键或 Esc 取消）');
  end;
end;

procedure TMainForm.CancelCanvasPick;
begin
  FPickMode := 0;
  if FPickBtn <> nil then
  begin
    FPickBtn.Active := False;
    FPickBtn := nil;
  end;
  PreviewBox.Cursor := crDefault;
end;

procedure TMainForm.WorkFormKeyDown(Sender: TObject; var Key: Word;
  Shift: TShiftState);
begin
  if (Key = VK_ESCAPE) and (FPickMode <> 0) then
  begin
    CancelCanvasPick;
    SetStatus('已取消定点');
    Key := 0;
  end;
end;

procedure TMainForm.PreviewBoxMouseDown(Sender: TObject; Button: TMouseButton;
  Shift: TShiftState; X, Y: Integer);
var
  Mode, IX, IY: Integer;
begin
  if FPickMode = 0 then Exit;
  if Button = mbRight then
  begin
    CancelCanvasPick;
    SetStatus('已取消定点');
    Exit;
  end;
  if Button <> mbLeft then Exit;
  if (FDisplayImg = nil) or (FDisplayImg.Width <= 0) or
     (FDisplayImg.Height <= 0) or (FPreviewScale <= 0) then
    Exit;
  IX := EnsureRange(Round(X / FPreviewScale), 0, FDisplayImg.Width - 1);
  IY := EnsureRange(Round(Y / FPreviewScale), 0, FDisplayImg.Height - 1);
  Mode := FPickMode;
  CancelCanvasPick;
  HandleCanvasPick(Mode, IX, IY);
end;

procedure TMainForm.ApplyTextMark(P: TScanPage; AHasPoint: Boolean; AX, AY: Integer);
var
  Src: TFPCustomImage;
  NewImg: TFPMemoryImage;
  Old: TFPCustomImage;
  Txt, Err: string;
  Size, PosIdx, ColorIdx: Integer;
begin
  if not PromptTextMark(Self, Txt, Size, PosIdx, ColorIdx, AHasPoint, AX, AY) then
  begin
    SetStatus('已取消添加批注');
    Exit;
  end;
  Src := EnsureCorrectedForEdit(P);
  if Src = nil then
  begin
    ShowMessage('当前页没有可批注的图像');
    Exit;
  end;
  SetStatus('正在添加批注…');
  Application.ProcessMessages;
  NewImg := nil;
  if AHasPoint then
  begin
    if not AddTextMarkAt(Src, Txt, Size, AX, AY, ColorIdx, NewImg, Err) then
    begin
      ShowMessage('添加批注失败：' + Err);
      SetStatus('添加批注失败');
      Exit;
    end;
  end
  else if not AddTextMark(Src, Txt, Size, PosIdx, ColorIdx, NewImg, Err) then
  begin
    ShowMessage('添加批注失败：' + Err);
    SetStatus('添加批注失败');
    Exit;
  end;
  Old := P.Corrected;
  P.Corrected := NewImg;
  if (Old <> nil) and (Old <> P.Image) then
    Old.Free;
  FCompareMode := False;
  ShowCurrentPage;
  SetStatus('已添加批注，可继续编辑或点击「保存并归档」');
end;

procedure TMainForm.HandleCanvasPick(AMode, AX, AY: Integer);
var
  Idx, W, H: Integer;
  P: TScanPage;
  Src: TFPCustomImage;
  PctX, PctY: Double;
begin
  Idx := PageList.ItemIndex;
  if (Idx < 0) or (Idx >= FDoc.PageCount) then Exit;
  P := FDoc[Idx];
  Src := CurrentPageImage(P);
  if Src = nil then Exit;
  case AMode of
    1:
      ApplyTextMark(P, True, AX, AY);
    2, 3:
      begin
        W := Src.Width;
        H := Src.Height;
        if (W <= 0) or (H <= 0) then Exit;
        PctX := EnsureRange((AX + 0.5) / W, 0.02, 0.98);
        PctY := EnsureRange((AY + 0.5) / H, 0.02, 0.98);
        if AMode = 2 then
          DoStampDialog(skSeal, True, PctX, PctY)
        else
          DoStampDialog(skSign, True, PctX, PctY);
      end;
  end;
end;

{ 校正相关按钮（均在当前结果上继续处理，可重复点击精修） }

procedure TMainForm.AutoRotateDoc(ADoc: TScanDocument);
var
  I, Turn: Integer;
  Q: TQuad;
begin
  for I := 0 to ADoc.PageCount - 1 do
    if DetectPageTurn(ADoc[I].Image, Turn) and (Turn <> 0) then
    begin
      ADoc[I].Image := RotateImage90(ADoc[I].Image, Turn);
      if AutoDetectQuad(ADoc[I].Image, Q) then
        ADoc[I].Quad := Q;
    end;
end;

procedure TMainForm.RefreshPageList;
var
  I: Integer;
  N: string;
begin
  PageList.Clear;
  for I := 0 to FDoc.PageCount - 1 do
  begin
    N := ExtractFileName(FDoc[I].SourceName);
    if N <> '' then
      PageList.Items.Add(N)
    else
      PageList.Items.Add(Format('第 %d 页', [I + 1]));
  end;
  if FDoc.PageCount > 0 then
  begin
    PageList.ItemIndex := 0;
    LabelPages.Caption := Format('页面列表（%d）', [FDoc.PageCount]);
  end
  else
  begin
    LabelPages.Caption := '页面列表';
    FPreviewBmp.Clear;
    PreviewBox.Invalidate;
    LabelDocInfo.Caption := '未打开文档：请导入 PDF / 图片';
  end;
  FPageHover := -1;
  FCurrentPageIndex := -1;
end;

procedure TMainForm.RebuildPreview;
var
  IntfImg: TLazIntfImage;
  X, Y, PW, PH, Gap: Integer;
  Scale: Double;
  Red: TFPColor;
begin
  if (FDisplayImg = nil) or (FDisplayImg.Width <= 0) or
     (FDisplayImg.Height <= 0) then
  begin
    FPreviewBmp.SetSize(0, 0);
    PreviewBox.Invalidate;
    Exit;
  end;
  if FCompareMode and (FCompareImg <> nil) then
    Scale := Min(1.0, Min(1560.0 / (FDisplayImg.Width * 2 + 8),
                          1560.0 / FDisplayImg.Height))
  else
    Scale := Min(1.0, Min(1580.0 / FDisplayImg.Width,
                          1580.0 / FDisplayImg.Height));
  Scale := Scale * FZoom;
  PW := Max(1, Round(FDisplayImg.Width * Scale));
  PH := Max(1, Round(FDisplayImg.Height * Scale));
  if PW > 3200 then
  begin
    PH := Max(1, Round(PH * 3200.0 / PW));
    PW := 3200;
  end;
  if PH > 3200 then
  begin
    PW := Max(1, Round(PW * 3200.0 / PH));
    PH := 3200;
  end;
  FPreviewScale := PW / FDisplayImg.Width;
  Gap := 8;
  if FCompareMode and (FCompareImg <> nil) then
    FPreviewBmp.SetSize(PW * 2 + Gap, PH)
  else
    FPreviewBmp.SetSize(PW, PH);

  IntfImg := nil;
  try
    IntfImg := FPreviewBmp.CreateIntfImage;
    for Y := 0 to IntfImg.Height - 1 do
      for X := 0 to IntfImg.Width - 1 do
        IntfImg.Colors[X, Y] := colWhite;
    for Y := 0 to PH - 1 do
      for X := 0 to PW - 1 do
        IntfImg.Colors[X, Y] := SampleBilinear(FDisplayImg,
          (X + 0.5) / FPreviewScale - 0.5,
          (Y + 0.5) / FPreviewScale - 0.5, True);
    if FCompareMode and (FCompareImg <> nil) then
    begin
      for Y := 0 to PH - 1 do
        for X := 0 to PW - 1 do
          IntfImg.Colors[PW + Gap + X, Y] := SampleBilinear(FCompareImg,
            (X + 0.5) / FPreviewScale - 0.5,
            (Y + 0.5) / FPreviewScale - 0.5, True);
      Red.Red := 65535; Red.Green := 0; Red.Blue := 0; Red.Alpha := 65535;
      for Y := 0 to PH - 1 do
        IntfImg.Colors[PW + Gap div 2, Y] := Red;
    end;
    FPreviewBmp.LoadFromIntfImage(IntfImg);
  finally
    IntfImg.Free;
  end;
  PreviewBox.SetBounds(8, 8, FPreviewBmp.Width, FPreviewBmp.Height);
  PreviewBox.Invalidate;
end;

procedure TMainForm.SetPreviewZoom(ANewZoom: Double);
begin
  FZoom := EnsureRange(ANewZoom, 0.25, 3.0);
  RebuildPreview;
  SetStatus(Format('预览缩放 %.0f%%', [FZoom * 100]));
end;

procedure TMainForm.ShowFPCImage(AImg: TFPCustomImage; const S: string);
begin
  FDisplayImg := AImg;
  FCompareImg := nil;
  FCompareMode := False;
  FZoom := 1;
  RebuildPreview;
  SetStatus(S);
end;

procedure TMainForm.ShowCompare(P: TScanPage);
begin
  FDisplayImg := P.Image;
  FCompareImg := P.Corrected;
  FCompareMode := True;
  FZoom := 1;
  RebuildPreview;
  SetStatus(Format('前后对比：左 = 原图，右 = 矫正结果（倾角 %.2f°）',
    [P.SkewAngle]));
end;

procedure TMainForm.ShowCurrentPage;
var
  P: TScanPage;
  Idx: Integer;
  N: string;
begin
  Idx := PageList.ItemIndex;
  if (Idx < 0) or (Idx >= FDoc.PageCount) then
    Exit;
  CancelCanvasPick;
  P := FDoc[Idx];
  if Idx <> FCurrentPageIndex then
  begin
    FCurrentPageIndex := Idx;
  end;
  N := ExtractFileName(ExcludeTrailingPathDelimiter(FDoc.SourcePath));
  if N = '' then N := '扫描文档';
  LabelDocInfo.Caption := Format('%s　·　第 %d/%d 页', [N, Idx + 1, FDoc.PageCount]);
  if FCompareMode and Assigned(P.Corrected) then
  begin
    ShowCompare(P);
    Exit;
  end;
  FCompareMode := False;
  if Assigned(P.Corrected) then
  begin
    ShowFPCImage(P.Corrected, Format('第 %d/%d 页（已矫正，倾角 %.2f°）%dx%d',
      [Idx + 1, FDoc.PageCount, P.SkewAngle,
       P.Corrected.Width, P.Corrected.Height]));
    Exit;
  end;
  ShowFPCImage(P.Image, Format('第 %d/%d 页  %dx%d',
    [Idx + 1, FDoc.PageCount, P.Image.Width, P.Image.Height]));
end;

procedure TMainForm.PreviewBoxPaint(Sender: TObject);
begin
  if FPreviewBmp.Width > 0 then
  begin
    PreviewBox.Canvas.Draw(0, 0, FPreviewBmp);
    PreviewBox.Canvas.Pen.Style := psSolid;
    PreviewBox.Canvas.Pen.Color := RGBToColor(214, 220, 230);
    PreviewBox.Canvas.Pen.Width := 1;
    PreviewBox.Canvas.Brush.Style := bsClear;
    PreviewBox.Canvas.Rectangle(0, 0, PreviewBox.Width, PreviewBox.Height);
    PreviewBox.Canvas.Brush.Style := bsSolid;
  end
  else
  begin
    PreviewBox.Canvas.Brush.Style := bsSolid;
    PreviewBox.Canvas.Brush.Color := clWhite;
    PreviewBox.Canvas.Pen.Style := psClear;
    PreviewBox.Canvas.FillRect(PreviewBox.ClientRect);
    PreviewBox.Canvas.Brush.Style := bsClear;
    PreviewBox.Canvas.Font.Name := 'Microsoft YaHei UI';
    PreviewBox.Canvas.Font.Style := [fsBold];
    PreviewBox.Canvas.Font.Height := -14;
    PreviewBox.Canvas.Font.Color := ColMuted;
    PreviewBox.Canvas.TextOut(
      (PreviewBox.Width - PreviewBox.Canvas.TextWidth('尚未打开文档')) div 2,
      PreviewBox.Height div 2 - 22, '尚未打开文档');
    PreviewBox.Canvas.Font.Style := [];
    PreviewBox.Canvas.Font.Height := -11;
    PreviewBox.Canvas.TextOut(
      (PreviewBox.Width - PreviewBox.Canvas.TextWidth('请点击「导入扫描件」或拖入文件')) div 2,
      PreviewBox.Height div 2 + 4, '请点击「导入扫描件」或拖入文件');
  end;
end;

procedure TMainForm.PageListClick(Sender: TObject);
begin
  ShowCurrentPage;
end;

procedure TMainForm.BtnAutoDetectClick(Sender: TObject);
var
  P: TScanPage;
  Angle: Double;
  Q: TQuad;
  Base: TFPCustomImage;
begin
  if (PageList.ItemIndex < 0) or (PageList.ItemIndex >= FDoc.PageCount) then
    Exit;
  CancelCanvasPick;
  P := FDoc[PageList.ItemIndex];
  Base := CurrentPageImage(P);
  if EstimateSkewAngle(Base, Angle) then
  begin
    P.SkewAngle := Angle;
    if Assigned(P.Corrected) then
      SetStatus(Format('自动检测到残余倾斜角 %.2f°（点「校直当前页」或再次点「一键处理」按该角度继续校正）', [Angle]))
    else
      SetStatus(Format('自动检测到倾斜角 %.2f°（点「校直当前页」将自动按该角度去倾斜）', [Angle]));
  end
  else
  begin
    SetStatus('未检测到足够的文字/边缘，倾斜角按 0° 处理');
  end;
  if (not Assigned(P.Corrected)) and AutoDetectQuad(P.Image, Q) then
  begin
    P.Quad := Q;
    P.IsUserEdited := False;
  end;
  PreviewBox.Invalidate;
end;

procedure TMainForm.BtnResetClick(Sender: TObject);
var
  P: TScanPage;
begin
  if (PageList.ItemIndex < 0) or (PageList.ItemIndex >= FDoc.PageCount) then
    Exit;
  CancelCanvasPick;
  P := FDoc[PageList.ItemIndex];
  P.ResetQuad(0);
  P.Corrected.Free;
  P.Corrected := nil;
  FCompareMode := False;
  ShowCurrentPage;
  SetStatus('已重置为原始图像（清除矫正结果）');
end;

procedure TMainForm.BtnStraightenClick(Sender: TObject);
var
  P: TScanPage;
  S: TCorrectionSettings;
  Img: TFPCustomImage;
  Angle: Double;
begin
  if (PageList.ItemIndex < 0) or (PageList.ItemIndex >= FDoc.PageCount) then
    Exit;
  CancelCanvasPick;
  ReadSettings;
  S := FSettings;
  S.Mode := cmDeskew;
  S.DeskewEnabled := True;
  S.ManualAngle := 0;
  P := FDoc[PageList.ItemIndex];
  if Assigned(P.Corrected) then
  begin
    if not EstimateSkewAngle(P.Corrected, Angle) then
    begin
      SetStatus('未检测到足够的文字/边缘，无法估算残余倾斜角');
      Exit;
    end;
    if Abs(Angle) < 0.06 then
    begin
      SetStatus(Format('当前结果已基本平直（残余倾斜 %.2f°）；可尝试「纸张展平」或「透视拉正」', [Angle]));
      Exit;
    end;
    Img := DeskewImage(P.Corrected, Angle, S);
    if Img = nil then
    begin
      ShowMessage('校直失败');
      Exit;
    end;
    P.Corrected.Free;
    P.Corrected := Img;
    FCompareMode := False;
    ShowFPCImage(Img, Format('二次校直完成：在结果上继续去倾斜 %.2f°，%dx%d',
      [Angle, Img.Width, Img.Height]));
    Exit;
  end;
  if CorrectPage(P, S, Img) then
  begin
    P.Corrected.Free;
    P.Corrected := Img;
    FCompareMode := False;
    ShowFPCImage(Img, Format('校直完成：倾角 %.2f°，结果 %dx%d',
      [P.SkewAngle, Img.Width, Img.Height]));
  end
  else
    ShowMessage('校直失败');
end;

procedure TMainForm.BtnPerspectiveClick(Sender: TObject);
var
  P: TScanPage;
  S: TCorrectionSettings;
  Img: TFPCustomImage;
  Q: TQuad;
begin
  if (PageList.ItemIndex < 0) or (PageList.ItemIndex >= FDoc.PageCount) then
    Exit;
  CancelCanvasPick;
  ReadSettings;
  S := FSettings;
  S.Mode := cmPerspective;
  P := FDoc[PageList.ItemIndex];
  if Assigned(P.Corrected) then
  begin
    if not AutoDetectQuad(P.Corrected, Q) then
    begin
      ShowMessage('当前结果中未检测到可继续拉正的页面四边');
      Exit;
    end;
    Img := PerspectiveImage(P.Corrected, Q, S);
    if Img = nil then
    begin
      ShowMessage('透视拉正失败');
      Exit;
    end;
    P.Corrected.Free;
    P.Corrected := Img;
    FCompareMode := False;
    ShowFPCImage(Img, Format('二次透视拉正完成：%dx%d', [Img.Width, Img.Height]));
    Exit;
  end;
  if CorrectPage(P, S, Img) then
  begin
    P.Corrected.Free;
    P.Corrected := Img;
    FCompareMode := False;
    ShowFPCImage(Img, Format('透视拉正完成：%dx%d', [Img.Width, Img.Height]));
  end
  else
    ShowMessage('四角无效，请重置本页后再试');
end;

procedure TMainForm.BtnRemoveBgClick(Sender: TObject);
var
  P: TScanPage;
  Q: TQuad;
  S: TCorrectionSettings;
  Img, Base: TFPCustomImage;
begin
  if (PageList.ItemIndex < 0) or (PageList.ItemIndex >= FDoc.PageCount) then
    Exit;
  CancelCanvasPick;
  ReadSettings;
  S := FSettings;
  P := FDoc[PageList.ItemIndex];
  Base := CurrentPageImage(P);
  if Assigned(P.Corrected) then
  begin
    if not AutoDetectQuad(Base, Q) then
    begin
      ShowMessage('当前结果中未检测到可去背景的页面四边');
      Exit;
    end;
  end
  else
  begin
    Q := P.Quad;
    if not IsQuadConvex(Q) then
    begin
      if not AutoDetectQuad(P.Image, Q) then
      begin
        ShowMessage('未能检测到页面四边');
        Exit;
      end;
      P.Quad := Q;
    end;
  end;
  Img := RemoveBorderBackground(Base, Q, S);
  if Img = nil then
  begin
    ShowMessage('四边去背景失败');
    Exit;
  end;
  P.Corrected.Free;
  P.Corrected := Img;
  FCompareMode := False;
  ShowCurrentPage;
  SetStatus(Format('四边去背景完成：%dx%d（可在「设置中心 → 文档工具箱」中前后对比或保存）',
    [Img.Width, Img.Height]));
end;

procedure TMainForm.BtnRotate180Click(Sender: TObject);
var
  P: TScanPage;
  Q: TQuad;
begin
  if (PageList.ItemIndex < 0) or (PageList.ItemIndex >= FDoc.PageCount) then
    Exit;
  P := FDoc[PageList.ItemIndex];
  P.Image := RotateImage90(P.Image, 2);
  if AutoDetectQuad(P.Image, Q) then
    P.Quad := Q;
  P.Corrected.Free;
  P.Corrected := nil;
  P.SkewAngle := 0;
  FCompareMode := False;
  ShowCurrentPage;
  SetStatus('已将当前页旋转 180°');
end;

procedure TMainForm.BtnRotate90Click(Sender: TObject);
var
  P: TScanPage;
  Q: TQuad;
begin
  if (PageList.ItemIndex < 0) or (PageList.ItemIndex >= FDoc.PageCount) then
    Exit;
  P := FDoc[PageList.ItemIndex];
  P.Image := RotateImage90(P.Image, 1);
  if AutoDetectQuad(P.Image, Q) then
    P.Quad := Q;
  P.Corrected.Free;
  P.Corrected := nil;
  P.SkewAngle := 0;
  FCompareMode := False;
  ShowCurrentPage;
  SetStatus('已将当前页顺时针旋转 90°；可再次点击继续旋转');
end;

procedure TMainForm.BtnDewarpClick(Sender: TObject);
var
  P: TScanPage;
  C: TCurveCoeffs;
  S: TDewarpSettings;
  Img, Base: TFPCustomImage;
  Sag: Double;
begin
  if (PageList.ItemIndex < 0) or (PageList.ItemIndex >= FDoc.PageCount) then
    Exit;
  CancelCanvasPick;
  P := FDoc[PageList.ItemIndex];
  Base := CurrentPageImage(P);
  if not EstimatePageCurvature(Base, C) then
  begin
    ShowMessage('未检测到明显的纸张弯曲，无需展平');
    Exit;
  end;
  S := DefaultDewarpSettings;
  S.AutoCrop := FConfig.OneKeyAutoCrop;
  Sag := Abs(C.A) * Sqr(Base.Width / 2);
  Img := DewarpImage(Base, C, S);
  if Img = nil then
  begin
    ShowMessage('纸张展平失败');
    Exit;
  end;
  P.Corrected.Free;
  P.Corrected := Img;
  FCompareMode := False;
  ShowFPCImage(Img, Format('纸张展平：边缘弯曲约 %.1f px，可信度 %.0f%%，结果 %dx%d',
    [Sag, C.Confidence * 100, Img.Width, Img.Height]));
end;

procedure TMainForm.BatchProgress(Sender: TObject; APageIndex,
  APageCount: Integer; const AFileName: string);
begin
  ProgressBar.Max := APageCount;
  ProgressBar.Position := APageIndex;
  SetStatus(Format('批处理 %d/%d：%s', [APageIndex, APageCount,
    ExtractFileName(AFileName)]));
  Application.ProcessMessages;
end;

procedure TMainForm.BtnBatchClick(Sender: TObject);
var
  Opts: TBatchOptions;
  Err: string;
  DirDlg: TSelectDirectoryDialog;
begin
  ReadSettings;
  Opts.Settings := FSettings;
  Opts.Settings.Mode := cmDeskew;
  Opts.EnableDewarp := True;
  Opts.MergeToPdf := FConfig.MergePdf;
  Opts.ThreadCount := Max(1, FConfig.ThreadCount);
  Opts.OutputDir := FConfig.OutputDir;
  Opts.FilePrefix := 'page_';
  if FDoc.PageCount = 0 then
  begin
    DirDlg := TSelectDirectoryDialog.Create(Self);
    try
      if not DirDlg.Execute then
        Exit;
      Opts.InputPath := DirDlg.FileName;
    finally
      DirDlg.Free;
    end;
  end
  else
    Opts.InputPath := FDoc.SourcePath;

  ProgressBar.Position := 0;
  if RunBatch(Opts, @BatchProgress, Err) then
    ShowMessage('批量处理完成，输出目录：' + Opts.OutputDir)
  else
    ShowMessage('批量处理失败：' + Err);
  SetStatus('批处理结束');
end;

procedure TMainForm.DoSavePdf(const AFileName: string);
var
  Err: string;
begin
  if SaveDocumentAsPdf(FDoc, AFileName, Err) then
  begin
    SetStatus(Format('已保存 %d 页 PDF：%s', [FDoc.PageCount, AFileName]));
    ShowMessage(Format('已保存 %d 页 PDF：%s', [FDoc.PageCount, AFileName]));
  end
  else
    ShowMessage(Err);
end;

procedure TMainForm.DoSaveCurrentImage(const AFileName: string);
var
  P: TScanPage;
  Err: string;
  Img: TFPCustomImage;
begin
  P := FDoc[Max(0, PageList.ItemIndex)];
  Img := P.Corrected;
  if Img = nil then Img := P.Image;
  if SaveImageAsFile(Img, AFileName, Err) then
  begin
    SetStatus('已保存当前页图片：' + AFileName);
    ShowMessage('已保存当前页图片：' + AFileName);
  end
  else
    ShowMessage(Err);
end;

procedure TMainForm.BtnSavePdfClick(Sender: TObject);
var
  Dlg: TSaveDialog;
  BaseName: string;
begin
  if FDoc.PageCount = 0 then
  begin
    ShowMessage('请先打开 PDF、图片或图片文件夹');
    Exit;
  end;
  BaseName := ChangeFileExt(ExtractFileName(FDoc.SourcePath), '');
  if BaseName = '' then BaseName := 'document';
  Dlg := TSaveDialog.Create(Self);
  try
    Dlg.Filter := '多页 PDF|*.pdf';
    Dlg.DefaultExt := 'pdf';
    Dlg.FileName := BaseName + '_corrected.pdf';
    if Dlg.Execute then
      DoSavePdf(Dlg.FileName);
  finally
    Dlg.Free;
  end;
end;

procedure TMainForm.BtnSaveImageClick(Sender: TObject);
var
  Dlg: TSaveDialog;
begin
  if (PageList.ItemIndex < 0) or (PageList.ItemIndex >= FDoc.PageCount) then
  begin
    ShowMessage('请先打开文档并选择一页');
    Exit;
  end;
  Dlg := TSaveDialog.Create(Self);
  try
    Dlg.Filter := 'PNG|*.png|JPEG|*.jpg|BMP|*.bmp|TIFF|*.tif';
    Dlg.DefaultExt := 'png';
    Dlg.FileName := Format('page_%d.png', [PageList.ItemIndex + 1]);
    if Dlg.Execute then
      DoSaveCurrentImage(Dlg.FileName);
  finally
    Dlg.Free;
  end;
end;

procedure TMainForm.BtnExportClick(Sender: TObject);
var
  Dlg: TSaveDialog;
  BaseName: string;
begin
  if FDoc.PageCount = 0 then
  begin
    ShowMessage('请先导入扫描文档');
    Exit;
  end;
  BaseName := ChangeFileExt(ExtractFileName(FDoc.SourcePath), '');
  if BaseName = '' then BaseName := 'document';
  Dlg := TSaveDialog.Create(Self);
  try
    Dlg.Filter := '多页 PDF|*.pdf|PNG（当前页）|*.png|JPEG（当前页）|*.jpg|BMP（当前页）|*.bmp|TIFF（当前页）|*.tif';
    Dlg.DefaultExt := 'pdf';
    Dlg.FileName := BaseName + '_corrected.pdf';
    if not Dlg.Execute then
      Exit;
    if SameText(ExtractFileExt(Dlg.FileName), '.pdf') then
      DoSavePdf(Dlg.FileName)
    else
      DoSaveCurrentImage(Dlg.FileName);
  finally
    Dlg.Free;
  end;
end;

function TMainForm.AutoFixPage(AP: TScanPage; const ABase: TCorrectionSettings;
  out ASag: Double): Boolean;
var
  S: TCorrectionSettings;
  DW: TDewarpSettings;
  C: TCurveCoeffs;
  Q: TQuad;
  Img, FinalImg, NewImg: TFPCustomImage;
  ResAngle: Double;
begin
  Result := False;
  ASag := 0;
  if (AP = nil) or (AP.Image = nil) then Exit;
  S := ABase;
  S.Mode := TCorrectionMode(FConfig.CorrectionMode);
  // 倾斜角须在可能发生的 90° 转正之后估算，交由 CorrectPage 内部完成
  S.ManualAngle := 0;
  { 一键处理方式由「设置中心」配置 }
  S.AutoRotate := FConfig.OneKeyAutoRotate;
  S.DeskewEnabled := FConfig.OneKeyDeskew;
  S.RemoveBackground := ABase.RemoveBackground;
  S.AutoCrop := ABase.AutoCrop;
  if FConfig.OneKeyAutoQuad then
    if AutoDetectQuad(AP.Image, Q) then
      AP.Quad := Q;
  if not CorrectPage(AP, S, Img) then Exit;
  FinalImg := Img;
  if FConfig.OneKeyDewarp and EstimatePageCurvature(Img, C) then
  begin
    DW := DefaultDewarpSettings;
    DW.AutoCrop := S.AutoCrop;
    DW.MarginPx := S.MarginPx;
    FinalImg := DewarpImage(Img, C, DW);
    Img.Free;
    if FinalImg = nil then Exit;
    ASag := Abs(C.A) * Sqr(AP.Image.Width / 2);
    { 展平后再次估算并校正残余倾斜，避免展平重采样带来轻微旋转 }
    if EstimateSkewAngle(FinalImg, ResAngle) and
       (Abs(ResAngle) >= 0.08) and (Abs(ResAngle) <= 8.0) then
    begin
      S.Mode := cmDeskew;
      S.DeskewEnabled := True;
      S.ManualAngle := 0;
      NewImg := DeskewImage(FinalImg, ResAngle, S);
      if NewImg <> nil then
      begin
        FinalImg.Free;
        FinalImg := NewImg;
        AP.SkewAngle := AP.SkewAngle + ResAngle;
      end;
    end;
  end;
  AP.Corrected.Free;
  AP.Corrected := FinalImg;
  Result := True;
end;

procedure TMainForm.BtnAutoFixClick(Sender: TObject);
var
  I, Total, DidChange: Integer;
  P: TScanPage;
  Sag, A2, S2: Double;
begin
  if FDoc.PageCount = 0 then
  begin
    ShowMessage('请先打开 PDF、图片或图片文件夹');
    Exit;
  end;
  CancelCanvasPick;
  ReadSettings;
  Total := 0;
  DidChange := 0;
  ProgressBar.Max := FDoc.PageCount;
  ProgressBar.Position := 0;
  Self.Cursor := crHourGlass;
  try
    try
      for I := 0 to FDoc.PageCount - 1 do
      begin
        P := FDoc[I];
        if P.Image = nil then Continue;
        Inc(Total);
        SetStatus(Format('一键处理 %d/%d：正在处理第 %d 页…', [I + 1, FDoc.PageCount, I + 1]));
        ProgressBar.Position := I + 1;
        Application.ProcessMessages;
        if Assigned(P.Corrected) then
        begin
          { 已有处理结果：在当前结果上继续二次精修 }
          if RefinePage(P, A2, S2) then Inc(DidChange);
        end
        else
        begin
          if AutoFixPage(P, FSettings, Sag) then Inc(DidChange);
        end;
      end;
    finally
      Self.Cursor := crDefault;
      ProgressBar.Position := 0;
    end;
  except
    on E: Exception do
    begin
      Self.Cursor := crDefault;
      SetStatus('一键处理失败：' + E.Message);
      ShowMessage('一键处理失败：' + E.Message);
      Exit;
    end;
  end;
  FCompareMode := False;
  ShowCurrentPage;
  if DidChange = 0 then
    SetStatus(Format('一键处理：共 %d 页，均已在当前结果上处理且无明显残余倾斜', [Total]))
  else
    SetStatus(Format('一键处理完成：共处理 %d 页（本次修正 %d 页，对所有页面生效）；效果不满意可再次点「一键处理」或单独点「校直当前页」「透视拉正」「纸张展平」',
      [Total, DidChange]));
end;

procedure TMainForm.BtnCompareClick(Sender: TObject);
var
  P: TScanPage;
begin
  if (PageList.ItemIndex < 0) or (PageList.ItemIndex >= FDoc.PageCount) then
    Exit;
  P := FDoc[PageList.ItemIndex];
  if P.Corrected = nil then
  begin
    SetStatus('当前页尚无矫正结果，请先执行校直 / 透视拉正 / 纸张展平 / 一键校正');
    Exit;
  end;
  if FCompareMode then
  begin
    FCompareMode := False;
    ShowCurrentPage;
  end
  else
    ShowCompare(P);
end;

procedure TMainForm.BtnZoomInClick(Sender: TObject);
begin
  SetPreviewZoom(FZoom * 1.25);
end;

procedure TMainForm.BtnZoomOutClick(Sender: TObject);
begin
  SetPreviewZoom(FZoom / 1.25);
end;

procedure TMainForm.BtnZoomFitClick(Sender: TObject);
begin
  SetPreviewZoom(1);
end;

procedure TMainForm.PreviewBoxMouseWheel(Sender: TObject; Shift: TShiftState;
  WheelDelta: Integer; MousePos: TPoint; var Handled: Boolean);
begin
  if WheelDelta > 0 then
    SetPreviewZoom(FZoom * 1.15)
  else if WheelDelta < 0 then
    SetPreviewZoom(FZoom / 1.15);
  Handled := True;
end;

procedure TMainForm.MenuItemExitClick(Sender: TObject);
begin
  Close;
end;

procedure TMainForm.MenuItemAboutClick(Sender: TObject);
begin
  ShowMessage(AppName + ' 扫描文档归档与校直矫正工具' + LineEnding +
    '软件版本：v' + AppVersion + LineEnding +
    '作者：' + AppAuthor + '　QQ：' + AppQQ + LineEnding +
    '邮箱：' + AppEmail + LineEnding +
    '归档库位置：' + FRoot + LineEnding +
    'Lazarus 4.8 / Free Pascal 3.2.2' + LineEnding +
    '赞助二维码与版本信息可在「设置 → 关于」查看。');
end;

procedure TMainForm.BtnInvoiceClick(Sender: TObject);
var
  Pre: TStringArray;
  Archived: Boolean;
begin
  SetLength(Pre, 0);
  if (FSelArchIdx >= 0) and (FSelArchIdx <= High(FArchiveDocs)) and
     SameText(FArchiveDocs[FSelArchIdx].Category, '发票') then
  begin
    SetLength(Pre, 1);
    Pre[0] := ArchiveDocPdfPath(FRoot, FArchiveDocs[FSelArchIdx]);
  end;
  Archived := ShowInvoiceTool(Self, FRoot, FConfig.OutputDir, Pre);
  ShowView(pvHome);
  if Archived then
  begin
    RefreshArchive;
    SetStatus('发票已归档到「发票」分类，归档库已刷新');
  end
  else
    SetStatus(Format('归档库：%s　共 %d 份文档', [FRoot, Length(FArchiveDocs)]));
end;

{ ========== 文档打印 ========== }

function PageImageToBitmap(AImage: TFPCustomImage): TBitmap;
var
  X, Y: Integer;
  Intf: TLazIntfImage;
begin
  Result := TBitmap.Create;
  Result.SetSize(AImage.Width, AImage.Height);
  Intf := Result.CreateIntfImage;
  try
    for Y := 0 to AImage.Height - 1 do
      for X := 0 to AImage.Width - 1 do
        Intf.Colors[X, Y] := AImage.Colors[X, Y];
    Result.LoadFromIntfImage(Intf);
  finally
    Intf.Free;
  end;
end;

procedure TMainForm.BtnPrintClick(Sender: TObject);
var
  Dlg: TPrintDialog;
  I, PageFrom, PageTo, MW, MH, PW, PH, DW, DH, OffX, OffY, Printed: Integer;
  P: TScanPage;
  Img: TFPCustomImage;
  Bmp: TBitmap;
  Sc: Double;
  First: Boolean;
  ErrMsg: string;
begin
  if FDoc.PageCount = 0 then
  begin
    if (FSelArchIdx >= 0) and (FSelArchIdx <= High(FArchiveDocs)) then
      OpenArchivedDoc(FSelArchIdx)
    else
    begin
      ShowMessage('请先导入或打开要打印的文档（也可在归档库选中卡片后直接点打印）');
      Exit;
    end;
  end;
  if FDoc.PageCount = 0 then Exit;

  PageFrom := 1;
  PageTo := FDoc.PageCount;
  Dlg := TPrintDialog.Create(Self);
  try
    Dlg.Title := '打印文档';
    Dlg.Options := [poPageNums];
    Dlg.MinPage := 1;
    Dlg.MaxPage := FDoc.PageCount;
    Dlg.FromPage := 1;
    Dlg.ToPage := FDoc.PageCount;
    Dlg.PrintRange := prAllPages;
    if not Dlg.Execute then
    begin
      SetStatus('已取消打印');
      Exit;
    end;
    if Dlg.PrintRange = prPageNums then
    begin
      PageFrom := Max(1, Dlg.FromPage);
      PageTo := Min(FDoc.PageCount, Dlg.ToPage);
      if PageTo < PageFrom then PageTo := PageFrom;
    end;
  finally
    Dlg.Free;
  end;

  SetStatus(Format('正在准备打印第 %d-%d 页…', [PageFrom, PageTo]));
  Application.ProcessMessages;
  ErrMsg := '';
  Printed := 0;
  First := True;
  try
    Printer.Title := '竹子扫描 扫描文档';
    Printer.BeginDoc;
    try
      for I := PageFrom - 1 to PageTo - 1 do
      begin
        P := FDoc[I];
        Img := P.Corrected;
        if Img = nil then Img := P.Image;
        if Img = nil then Continue;
        if not First then
          Printer.NewPage;
        First := False;
        { 可打印区域：四周留 4% 页边距，等比缩放居中 }
        MW := Max(10, Round(Printer.PageWidth * 0.04));
        MH := Max(10, Round(Printer.PageHeight * 0.04));
        PW := Max(1, Printer.PageWidth - 2 * MW);
        PH := Max(1, Printer.PageHeight - 2 * MH);
        Sc := Min(PW / Img.Width, PH / Img.Height);
        DW := Round(Img.Width * Sc);
        DH := Round(Img.Height * Sc);
        OffX := MW + (PW - DW) div 2;
        OffY := MH + (PH - DH) div 2;
        Bmp := PageImageToBitmap(Img);
        try
          Printer.Canvas.StretchDraw(Rect(OffX, OffY, OffX + DW, OffY + DH), Bmp);
        finally
          Bmp.Free;
        end;
        Inc(Printed);
        SetStatus(Format('正在打印第 %d 页（共 %d 页）…', [I + 1, PageTo]));
        Application.ProcessMessages;
      end;
      Printer.EndDoc;
    except
      on E: Exception do
      begin
        ErrMsg := E.Message;
        try
          Printer.Abort;
        except
        end;
      end;
    end;
  except
    on E: Exception do
      ErrMsg := E.Message;
  end;
  if ErrMsg <> '' then
  begin
    SetStatus('打印失败：' + ErrMsg);
    ShowMessage('打印失败：' + ErrMsg);
  end
  else if Printed = 0 then
  begin
    SetStatus('没有可打印的页面');
    ShowMessage('没有可打印的页面');
  end
  else
  begin
    SetStatus(Format('已发送到打印机：%d 页', [Printed]));
    ShowMessage(Format('已发送打印任务：%d 页', [Printed]));
  end;
end;

{ ========== OCR 智能整理 / 批注 / 印章 ========== }

function TMainForm.EnsureCorrectedForEdit(P: TScanPage): TFPCustomImage;
var
  Sag: Double;
begin
  if (P.Corrected = nil) and (not FFromArchive) then
  begin
    ReadSettings;
    SetStatus('正在自动校正当前页…');
    Application.ProcessMessages;
    if AutoFixPage(P, FSettings, Sag) then
    begin
      FCompareMode := False;
      ShowCurrentPage;
    end;
  end;
  Result := P.Corrected;
  if Result = nil then Result := P.Image;
end;

function SafeFileBase(const S: string): string;
var
  I: Integer;
  Ch: Char;
begin
  Result := '';
  for I := 1 to Length(S) do
  begin
    Ch := S[I];
    if Ch in ['\', '/', ':', '*', '?', '"', '<', '>', '|', #13, #10, #9] then
      Result := Result + '_'
    else
      Result := Result + Ch;
  end;
  Result := Trim(Result);
  if Result = '' then Result := '扫描文档';
end;

procedure TMainForm.ShowOcrResultDialog(const ARes: TOcrResult;
  const AAna: TOcrAnalysis);
var
  Dlg: TForm;
  L: TLabel;
  Memo: TMemo;
  BtnArchive, BtnXlsx, BtnDocx, BtnClose: TFlatButton;
  I, C: Integer;
  Line: string;
  HasTable: Boolean;
begin
  if FOcrDlg <> nil then
    FreeAndNil(FOcrDlg);
  Dlg := TForm.CreateNew(Self);
  FOcrDlg := Dlg;
  Dlg.Caption := 'OCR 识别结果';
  Dlg.BorderStyle := bsDialog;
  Dlg.Position := poMainFormCenter;
  Dlg.Color := clWhite;
  Dlg.Font.Name := 'Microsoft YaHei UI';
  Dlg.Font.Height := -14;
  Dlg.ClientWidth := 720;
  Dlg.ClientHeight := 580;
  Dlg.OnClose := @OcrDlgCloseEvent;

  L := TLabel.Create(Dlg);
  L.Parent := Dlg;
  L.SetBounds(16, 12, 688, 46);
  L.AutoSize := False;
  L.WordWrap := True;
  L.Font.Style := [fsBold];
  L.Caption := AAna.Summary + LineEnding +
    Format('识别到 %d 个字词，还原表格 %d 行 × %d 列（%d 个单元格）。归档标题将预填为：%s',
      [Length(ARes.Words), Length(FLastOcrTable.Rows), FLastOcrTable.ColCount,
       TableCellCount(FLastOcrTable),
       IfThen(AAna.Title <> '', AAna.Title, '（未识别到合同号，使用默认标题）')]);

  Memo := TMemo.Create(Dlg);
  Memo.Parent := Dlg;
  Memo.SetBounds(16, 64, 688, 448);
  Memo.ReadOnly := True;
  Memo.ScrollBars := ssBoth;
  Memo.WordWrap := False;
  Memo.Font.Name := 'Microsoft YaHei UI';
  Memo.Font.Height := -13;

  HasTable := Length(FLastOcrTable.Rows) > 0;
  if HasTable then
  begin
    Memo.Lines.Add('【表格预览】');
    for I := 0 to High(FLastOcrTable.Rows) do
    begin
      if I >= 80 then
      begin
        Memo.Lines.Add('…（其余 ' + IntToStr(Length(FLastOcrTable.Rows) - 80) + ' 行略）');
        Break;
      end;
      Line := '';
      for C := 0 to High(FLastOcrTable.Rows[I]) do
      begin
        if C > 0 then Line := Line + ' | ';
        Line := Line + FLastOcrTable.Rows[I][C];
      end;
      Memo.Lines.Add(Line);
    end;
    Memo.Lines.Add('');
  end;
  Memo.Lines.Add('【识别文本】');
  Memo.Lines.Add(ARes.Text);

  BtnArchive := NewDlgButton(Dlg, Dlg, 16, 528, 190, 34, '以合同号保存并归档', True);
  StyleFlatButton(BtnArchive, True, ColGreen, ColGreenHot);
  BtnArchive.OnClick := @OcrArchiveClick;

  BtnXlsx := NewDlgButton(Dlg, Dlg, 216, 528, 160, 34, '导出表格为 Excel…');
  BtnXlsx.Enabled := HasTable;
  BtnXlsx.OnClick := @OcrExportExcelClick;

  BtnDocx := NewDlgButton(Dlg, Dlg, 386, 528, 160, 34, '导出表格为 Word…');
  BtnDocx.Enabled := HasTable;
  BtnDocx.OnClick := @OcrExportWordClick;

  BtnClose := NewDlgButton(Dlg, Dlg, 604, 528, 100, 34, '关闭');
  BtnClose.Cancel := True;
  BtnClose.OnClick := @OcrCloseClick;

  Dlg.Show;
end;

procedure TMainForm.OcrDlgCloseEvent(Sender: TObject; var CloseAction: TCloseAction);
begin
  CloseAction := caHide;
end;

procedure TMainForm.OcrCloseClick(Sender: TObject);
begin
  if FOcrDlg <> nil then
    FOcrDlg.Hide;
end;

procedure TMainForm.BtnOCRClick(Sender: TObject);
var
  P: TScanPage;
  Img: TFPCustomImage;
  Res: TOcrResult;
  Ana: TOcrAnalysis;
begin
  if (FDoc.PageCount = 0) or (PageList.ItemIndex < 0) or
     (PageList.ItemIndex >= FDoc.PageCount) then
  begin
    ShowMessage('请先导入扫描文档，再执行 OCR 识别');
    Exit;
  end;
  P := FDoc[PageList.ItemIndex];
  Img := EnsureCorrectedForEdit(P);
  if Img = nil then
  begin
    ShowMessage('当前页没有可识别的图像');
    Exit;
  end;
  Self.Cursor := crHourGlass;
  FPrefillTitle := '';
  FPrefillCat := '';
  FLastOcrSummary := '';
  try
    SetStatus('正在 OCR 识别（Tesseract 中文+英文，首次加载语言包稍慢）…');
    Application.ProcessMessages;
    if not OcrImage(Img, Res) then
    begin
      SetStatus('OCR 识别失败');
      ShowMessage('OCR 识别失败：' + Res.Error);
      Exit;
    end;
  finally
    Self.Cursor := crDefault;
  end;
  if Trim(Res.Text) = '' then
  begin
    SetStatus('OCR 未识别到文字');
    ShowMessage('未识别到文字：请确认页面清晰、方向正确，或先做「一键校正」后再试');
    Exit;
  end;
  Ana := AnalyzeOcrText(Res.Text);
  FLastOcrTable := BuildTable(Res.Words);
  FPrefillTitle := Ana.Title;
  FPrefillCat := Ana.Category;
  FLastOcrSummary := Ana.Summary;
  ShowOcrResultDialog(Res, Ana);
  SetStatus(Format('OCR 完成：类型「%s」，合同号/编号「%s」，表格 %d 行 × %d 列',
    [Ana.DocType, IfThen(Ana.ContractNo <> '', Ana.ContractNo, '未识别到'),
     Length(FLastOcrTable.Rows), FLastOcrTable.ColCount]));
end;

procedure TMainForm.OcrArchiveClick(Sender: TObject);
begin
  if FOcrDlg <> nil then
    FOcrDlg.Hide;
  DoSaveArchive;
end;

procedure TMainForm.OcrExportExcelClick(Sender: TObject);
var
  SD: TSaveDialog;
  Title, Def, Err: string;
begin
  if Length(FLastOcrTable.Rows) = 0 then
  begin
    ShowMessage('没有可导出的表格内容，请先执行 OCR 识别');
    Exit;
  end;
  Title := FPrefillTitle;
  if Title = '' then Title := DefaultDocTitle;
  SD := TSaveDialog.Create(Self);
  try
    SD.Title := '导出表格为 Excel';
    SD.Filter := 'Excel 工作簿 (*.xlsx)|*.xlsx';
    SD.DefaultExt := 'xlsx';
    Def := Trim(FConfig.OutputDir);
    if Def <> '' then ForceDirectories(Def);
    if (Def <> '') and DirectoryExists(Def) then
      SD.InitialDir := Def;
    SD.FileName := SafeFileBase(Title) + '_OCR表格.xlsx';
    if not SD.Execute then Exit;
    Def := SD.FileName;
  finally
    SD.Free;
  end;
  if not ExportTableXlsx(FLastOcrTable, Def, Title + ' · OCR识别表格', Err) then
  begin
    ShowMessage('导出失败：' + Err);
    SetStatus('导出 Excel 失败：' + Err);
    Exit;
  end;
  SetStatus('已导出 Excel：' + Def);
  ShowMessage('已导出 Excel：' + LineEnding + Def);
end;

procedure TMainForm.OcrExportWordClick(Sender: TObject);
var
  SD: TSaveDialog;
  Title, Def, Err: string;
begin
  if Length(FLastOcrTable.Rows) = 0 then
  begin
    ShowMessage('没有可导出的表格内容，请先执行 OCR 识别');
    Exit;
  end;
  Title := FPrefillTitle;
  if Title = '' then Title := DefaultDocTitle;
  SD := TSaveDialog.Create(Self);
  try
    SD.Title := '导出表格为 Word';
    SD.Filter := 'Word 文档 (*.docx)|*.docx';
    SD.DefaultExt := 'docx';
    Def := Trim(FConfig.OutputDir);
    if Def <> '' then ForceDirectories(Def);
    if (Def <> '') and DirectoryExists(Def) then
      SD.InitialDir := Def;
    SD.FileName := SafeFileBase(Title) + '_OCR表格.docx';
    if not SD.Execute then Exit;
    Def := SD.FileName;
  finally
    SD.Free;
  end;
  if not ExportTableDocx(FLastOcrTable, Def, Title + ' · OCR识别表格', Err) then
  begin
    ShowMessage('导出失败：' + Err);
    SetStatus('导出 Word 失败：' + Err);
    Exit;
  end;
  SetStatus('已导出 Word：' + Def);
  ShowMessage('已导出 Word：' + LineEnding + Def);
end;

function TMainForm.StampGetPage(AIndex: Integer): TFPCustomImage;
var
  P: TScanPage;
begin
  Result := nil;
  if (AIndex < 0) or (AIndex >= FDoc.PageCount) then Exit;
  P := FDoc[AIndex];
  Result := P.Corrected;
  if Result = nil then Result := P.Image;
end;

procedure TMainForm.DoStampDialog(AKind: TStampKind; AHasPos: Boolean;
  AInitX: Double; AInitY: Double);
var
  Idx: Integer;
  Opts: TStampOptions;
  Act: TStampApplyAction;
  DlgOwner: TComponent;
begin
  if FDoc.PageCount = 0 then
  begin
    ShowMessage('请先导入扫描文档，再' + IfThen(AKind = skSeal, '加盖公章', '手写签字'));
    Exit;
  end;
  Idx := PageList.ItemIndex;
  if (Idx < 0) or (Idx >= FDoc.PageCount) then Idx := 0;
  if (FWorkForm <> nil) and FWorkForm.Visible then DlgOwner := FWorkForm else DlgOwner := Self;
  if not ShowStampDialog(DlgOwner, AKind, FDoc.PageCount, Idx, @StampGetPage,
    Opts, Act, AHasPos, AInitX, AInitY) then
  begin
    SetStatus('已取消' + IfThen(AKind = skSeal, '加盖公章', '手写签字'));
    Exit;
  end;
  ApplyStampOptions(Opts, AKind, Act = taaApplyExport);
end;

procedure TMainForm.ApplyStampOptions(const AOpts: TStampOptions; AKind: TStampKind;
  AExportPdf: Boolean);
var
  Master, Comb: TStampRaster;
  Err, BaseName, OutFile: string;
  I, Applied: Integer;
  P: TScanPage;
  Base: TFPCustomImage;
  OutImg: TFPMemoryImage;
  Old: TFPCustomImage;
  SD: TSaveDialog;
  Noun: string;
begin
  Noun := IfThen(AKind = skSeal, '公章', '签字');
  Master := nil;
  if not LoadStampMaster(AOpts.ImagePath, AOpts.WhiteTransparent, Master, Err) then
  begin
    ShowMessage('读取' + IfThen(AKind = skSeal, '印章', '签字') + '图片失败：' + Err);
    Exit;
  end;
  if (AKind = skSign) and AOpts.SignDateEnabled and (Trim(AOpts.SignDateText) <> '') then
  begin
    Comb := ComposeSignatureDate(Master, AOpts.SignDateText);
    if Comb <> nil then
    begin
      Master.Free;
      Master := Comb;
    end;
  end;
  Applied := 0;
  Self.Cursor := crHourGlass;
  try
    try
      for I := 0 to FDoc.PageCount - 1 do
      begin
        if not PageHasStamp(I, FDoc.PageCount, AOpts) then Continue;
        P := FDoc[I];
        SetStatus(Format('正在为第 %d/%d 页%s…', [I + 1, FDoc.PageCount,
          IfThen(AKind = skSeal, '加盖公章', '添加签字')]));
        Application.ProcessMessages;
        Base := EnsureCorrectedForEdit(P);
        if Base = nil then Continue;
        OutImg := nil;
        if not RenderPageWithStamp(Base, I, FDoc.PageCount, Master, AOpts, OutImg) then Continue;
        Old := P.Corrected;
        P.Corrected := OutImg;
        if (Old <> nil) and (Old <> P.Image) then Old.Free;
        Inc(Applied);
      end;
    finally
      Self.Cursor := crDefault;
      Master.Free;
    end;
  except
    on E: Exception do
    begin
      ShowMessage('应用' + Noun + '失败：' + E.Message);
      SetStatus('应用' + Noun + '失败：' + E.Message);
      Exit;
    end;
  end;
  if Applied = 0 then
  begin
    ShowMessage('没有页面需要' + IfThen(AKind = skSeal, '加盖公章', '添加签字') +
      '：请检查页面范围 / 骑缝章设置（单页文档不加骑缝章）');
    SetStatus('未应用' + Noun);
    Exit;
  end;
  FCompareMode := False;
  ShowCurrentPage;
  if AExportPdf then
  begin
    SD := TSaveDialog.Create(Self);
    try
      SD.Title := '导出' + IfThen(AKind = skSeal, '盖章', '签字') + '后的 PDF';
      SD.Filter := '多页 PDF|*.pdf';
      SD.DefaultExt := 'pdf';
      BaseName := ChangeFileExt(ExtractFileName(FDoc.SourcePath), '');
      if BaseName = '' then BaseName := 'document';
      OutFile := Trim(FConfig.OutputDir);
      if OutFile <> '' then
      begin
        ForceDirectories(OutFile);
        if DirectoryExists(OutFile) then SD.InitialDir := OutFile;
      end;
      SD.FileName := BaseName + IfThen(AKind = skSeal, '_已盖章.pdf', '_已签字.pdf');
      if not SD.Execute then
      begin
        SetStatus(Format('已%s %d 页（未导出 PDF）',
          [IfThen(AKind = skSeal, '盖章', '签字'), Applied]));
        Exit;
      end;
      OutFile := SD.FileName;
    finally
      SD.Free;
    end;
    DoSavePdf(OutFile);
  end
  else
    SetStatus(Format('已对 %d 页%s%s，可继续编辑，或点击「保存并归档」/「保存 PDF」保存结果',
      [Applied, IfThen(AKind = skSeal, '加盖公章', '添加签字'),
       '（' + ExtractFileName(AOpts.ImagePath) + '）']));
end;

procedure TMainForm.BtnSealClick(Sender: TObject);
var
  P: TScanPage;
begin
  if (FDoc.PageCount > 0) and (FWorkForm <> nil) and FWorkForm.Visible and
     (PageList.ItemIndex >= 0) and (Screen.ActiveCustomForm = FWorkForm) then
  begin
    if FPickMode = 2 then
    begin
      CancelCanvasPick;
      SetStatus('已取消公章定点');
      Exit;
    end;
    P := FDoc[PageList.ItemIndex];
    if EnsureCorrectedForEdit(P) = nil then
    begin
      ShowMessage('当前页没有可盖章的图像');
      Exit;
    end;
    ShowCurrentPage;
    BeginCanvasPick(2, FBtnWSeal);
    Exit;
  end;
  CancelCanvasPick;
  DoStampDialog(skSeal);
end;

procedure TMainForm.BtnSignClick(Sender: TObject);
var
  P: TScanPage;
begin
  if (FDoc.PageCount > 0) and (FWorkForm <> nil) and FWorkForm.Visible and
     (PageList.ItemIndex >= 0) and (Screen.ActiveCustomForm = FWorkForm) then
  begin
    if FPickMode = 3 then
    begin
      CancelCanvasPick;
      SetStatus('已取消签字定点');
      Exit;
    end;
    P := FDoc[PageList.ItemIndex];
    if EnsureCorrectedForEdit(P) = nil then
    begin
      ShowMessage('当前页没有可签字的图像');
      Exit;
    end;
    ShowCurrentPage;
    BeginCanvasPick(3, FBtnWSign);
    Exit;
  end;
  CancelCanvasPick;
  DoStampDialog(skSign);
end;

procedure TMainForm.BtnEditClick(Sender: TObject);
var
  P: TScanPage;
  Src: TFPCustomImage;
  NewImg: TFPMemoryImage;
  Old: TFPCustomImage;
  Err: string;
begin
  if (FDoc.PageCount = 0) or (PageList.ItemIndex < 0) or
     (PageList.ItemIndex >= FDoc.PageCount) then
  begin
    ShowMessage('请先导入扫描文档，再编辑页面');
    Exit;
  end;
  CancelCanvasPick;
  P := FDoc[PageList.ItemIndex];
  Src := EnsureCorrectedForEdit(P);
  if Src = nil then
  begin
    ShowMessage('当前页没有可编辑的图像');
    Exit;
  end;
  SetStatus('正在打开页面编辑（写字 / 画图 / 划线）…');
  Application.ProcessMessages;
  NewImg := nil;
  Err := '';
  if not EditPageMarks(Self, Src, NewImg, Err) then
  begin
    if Err <> '' then
    begin
      ShowMessage('编辑失败：' + Err);
      SetStatus('编辑失败');
    end
    else
      SetStatus('已取消页面编辑');
    Exit;
  end;
  Old := P.Corrected;
  P.Corrected := NewImg;
  if (Old <> nil) and (Old <> P.Image) then
    Old.Free;
  FCompareMode := False;
  ShowCurrentPage;
  SetStatus('已应用页面编辑（文字 / 图形 / 划线），可继续编辑或点击「保存并归档」');
end;

{ ========== 设置中心 ========== }

procedure TMainForm.SettingsToolAction(AAction: TDocToolAction);
begin
  { 设置中心「文档工具箱」回调：对主窗口当前页执行原右侧面板的操作 }
  case AAction of
    dtAutoDetect: BtnAutoDetectClick(nil);
    dtStraighten: BtnStraightenClick(nil);
    dtPerspective: BtnPerspectiveClick(nil);
    dtDewarp: BtnDewarpClick(nil);
    dtAutoFix: BtnAutoFixClick(nil);
    dtRemoveBg: BtnRemoveBgClick(nil);
    dtRotate90: BtnRotate90Click(nil);
    dtRotate180: BtnRotate180Click(nil);
    dtCompare: BtnCompareClick(nil);
    dtReset: BtnResetClick(nil);
    dtSaveArchive: BtnSaveArchiveClick(nil);
    dtSavePdf: BtnSavePdfClick(nil);
    dtSaveImage: BtnSaveImageClick(nil);
    dtExport: BtnExportClick(nil);
    dtOCR: BtnOCRClick(nil);
    dtAnnot: BtnEditClick(nil);
    dtShape: BtnEditClick(nil);
    dtSeal: BtnSealClick(nil);
    dtSign: BtnSignClick(nil);
  end;
  Application.ProcessMessages;
end;

procedure TMainForm.BtnSettingsClick(Sender: TObject);
var
  Cfg: TAppConfig;
  OldArch, NewArch: string;
begin
  Cfg := FConfig;
  Cfg.ArchiveDir := FRoot;
  Cfg.BluetoothDir := FBtDir;
  if FBtTimer <> nil then
    Cfg.BluetoothEnabled := FBtTimer.Enabled;
  if not ShowSettingsCenter(Self, Cfg, @SettingsToolAction) then
  begin
    SetStatus('已取消设置中心');
    Exit;
  end;
  FConfig := Cfg;
  SaveAppConfig(FConfig);
  FSettings.Mode := TCorrectionMode(FConfig.CorrectionMode);
  FSettings.AutoCrop := FConfig.OneKeyAutoCrop;
  FSettings.RemoveBackground := FConfig.OneKeyRemoveBg;
  try
    if not DirectoryExists(FConfig.OutputDir) then
      ForceDirectories(FConfig.OutputDir);
    if not DirectoryExists(FConfig.CameraCaptureDir) then
      ForceDirectories(FConfig.CameraCaptureDir);
  except
  end;
  SetBluetoothDir(FConfig.BluetoothDir, True);
  if FBtTimer <> nil then
    FBtTimer.Enabled := FConfig.BluetoothEnabled;
  UpdateInputDlgStatus;
  if FCameraForm <> nil then
  begin
    FCameraForm.CaptureDir := FConfig.CameraCaptureDir;
    FCameraForm.PreferredDevice := FConfig.CameraDevice;
  end;
  OldArch := ExcludeTrailingPathDelimiter(ExpandFileName(FRoot));
  NewArch := ExcludeTrailingPathDelimiter(ExpandFileName(FConfig.ArchiveDir));
  if not SameText(OldArch, NewArch) then
  begin
    SaveArchiveRoot(FConfig.ArchiveDir);
    FSelectedCat := '';
    FSelArchIdx := -1;
    RefreshArchive;
    SetStatus('设置已保存：归档位置已更名为 ' + FRoot + '；输出目录 ' + FConfig.OutputDir);
  end
  else
    SetStatus('设置已保存：输出目录 ' + FConfig.OutputDir + '；默认摄像头 #' +
      IntToStr(FConfig.CameraDevice + 1) + '；一键处理方式已更新');
end;

finalization
  {$IFDEF MSWINDOWS}
  if GdiplusToken <> 0 then GdiplusShutdown(GdiplusToken);
  {$ENDIF}

end.
