unit uPdfium;

{$mode objfpc}{$H+}

interface

uses
  SysUtils, fpimage, uPageModel;

{ PDF 渲染后端：动态加载 pdfium.dll，把多页 PDF 渲染为 TFPMemoryImage。
  查找顺序：exe 同目录 -> NAPS2 -> PDFgear -> PATH }
const
  FPDF_ERR_PASSWORD = 4;

function IsPdfiumAvailable: Boolean;
function LoadPdfDocument(const AFileName: string; ADoc: TScanDocument;
  out AError: string; ARenderDpi: Double = 200): Boolean;
{ 支持加密 PDF：密码为空时若检测到需要密码，ANeedPassword 返回 True }
function LoadPdfDocumentEx(const AFileName, APassword: string; ADoc: TScanDocument;
  out AError: string; out ANeedPassword: Boolean; ARenderDpi: Double = 200): Boolean;

implementation

uses
  dynlibs, Math;

function ClampI(V, Lo, Hi: Integer): Integer; inline;
begin
  if V < Lo then Result := Lo
  else if V > Hi then Result := Hi
  else Result := V;
end;

const
  FPDF_ANNOT     = $01;
  FPDF_LCD_TEXT  = $02;
  FPDF_GRAYSCALE = $08;
  MaxRenderSide  = 4000;

type
  TFPDF_InitLibrary = procedure; stdcall;
  TFPDF_InitLibraryWithConfig = procedure(Config: Pointer); stdcall;
  TFPDF_DestroyLibrary = procedure; stdcall;
  TFPDF_LoadDocument = function(Path, Password: PAnsiChar): Pointer; stdcall;
  TFPDF_GetLastError = function: LongWord; stdcall;
  TFPDF_CloseDocument = procedure(Doc: Pointer); stdcall;
  TFPDF_GetPageCount = function(Doc: Pointer): Integer; stdcall;
  TFPDF_LoadPage = function(Doc: Pointer; Index: Integer): Pointer; stdcall;
  TFPDF_ClosePage = procedure(Page: Pointer); stdcall;
  TFPDF_GetPageWidthF = function(Page: Pointer): Single; stdcall;
  TFPDF_GetPageHeightF = function(Page: Pointer): Single; stdcall;
  TFPDF_GetPageWidth = function(Page: Pointer): Double; stdcall;
  TFPDF_GetPageHeight = function(Page: Pointer): Double; stdcall;
  TFPDFBitmap_Create = function(Width, Height, Alpha: Integer): Pointer; stdcall;
  TFPDFBitmap_Destroy = procedure(Bitmap: Pointer); stdcall;
  TFPDFBitmap_FillRect = procedure(Bitmap: Pointer; Left, Top, Width, Height: Integer;
    Color: LongWord); stdcall;
  TFPDF_RenderPageBitmap = procedure(Bitmap, Page: Pointer; StartX, StartY,
    SizeX, SizeY, Rotate, Flags: Integer); stdcall;
  TFPDFBitmap_GetBuffer = function(Bitmap: Pointer): PByte; stdcall;
  TFPDFBitmap_GetStride = function(Bitmap: Pointer): Integer; stdcall;

var
  FPDFCfg: array[0..15] of Integer;
  FLib: TLibHandle = NilHandle;
  fpInitLibrary: TFPDF_InitLibrary = nil;
  fpInitWithConfig: TFPDF_InitLibraryWithConfig = nil;
  fpDestroyLibrary: TFPDF_DestroyLibrary = nil;
  fpLoadDocument: TFPDF_LoadDocument = nil;
  fpGetLastError: TFPDF_GetLastError = nil;
  fpCloseDocument: TFPDF_CloseDocument = nil;
  fpGetPageCount: TFPDF_GetPageCount = nil;
  fpLoadPage: TFPDF_LoadPage = nil;
  fpClosePage: TFPDF_ClosePage = nil;
  fpGetPageWidthF: TFPDF_GetPageWidthF = nil;
  fpGetPageHeightF: TFPDF_GetPageHeightF = nil;
  fpGetPageWidth: TFPDF_GetPageWidth = nil;
  fpGetPageHeight: TFPDF_GetPageHeight = nil;
  fpBitmapCreate: TFPDFBitmap_Create = nil;
  fpBitmapDestroy: TFPDFBitmap_Destroy = nil;
  fpBitmapFillRect: TFPDFBitmap_FillRect = nil;
  fpRenderPageBitmap: TFPDF_RenderPageBitmap = nil;
  fpBitmapGetBuffer: TFPDFBitmap_GetBuffer = nil;
  fpBitmapGetStride: TFPDFBitmap_GetStride = nil;

function PdfiumLibFile: string;
begin
  {$IFDEF WINDOWS}
  Result := 'pdfium.dll';
  {$ELSE}
    {$IFDEF DARWIN}
    Result := 'libpdfium.dylib';
    {$ELSE}
    Result := 'libpdfium.so';
    {$ENDIF}
  {$ENDIF}
end;

function EnsurePdfium: Boolean;
var
  Path: string;
begin
  if (FLib <> NilHandle) and (fpLoadDocument <> nil) then
    Exit(True);

  Path := ExtractFilePath(ParamStr(0)) + PdfiumLibFile;
  {$IFDEF WINDOWS}
  if not FileExists(Path) then
    Path := 'D:\Program Files\NAPS2\lib\_win64\pdfium.dll';
  if not FileExists(Path) then
    Path := 'D:\Program Files\PDFgear\pdfium.dll';
  {$ENDIF}
  if not FileExists(Path) then
    Path := PdfiumLibFile;
  FLib := LoadLibrary(Path);
  if FLib = NilHandle then
    Exit(False);

  fpInitLibrary := TFPDF_InitLibrary(GetProcAddress(FLib, 'FPDF_InitLibrary'));
  fpInitWithConfig := TFPDF_InitLibraryWithConfig(GetProcAddress(FLib, 'FPDF_InitLibraryWithConfig'));
  fpDestroyLibrary := TFPDF_DestroyLibrary(GetProcAddress(FLib, 'FPDF_DestroyLibrary'));
  fpLoadDocument := TFPDF_LoadDocument(GetProcAddress(FLib, 'FPDF_LoadDocument'));
  fpGetLastError := TFPDF_GetLastError(GetProcAddress(FLib, 'FPDF_GetLastError'));
  fpCloseDocument := TFPDF_CloseDocument(GetProcAddress(FLib, 'FPDF_CloseDocument'));
  fpGetPageCount := TFPDF_GetPageCount(GetProcAddress(FLib, 'FPDF_GetPageCount'));
  fpLoadPage := TFPDF_LoadPage(GetProcAddress(FLib, 'FPDF_LoadPage'));
  fpClosePage := TFPDF_ClosePage(GetProcAddress(FLib, 'FPDF_ClosePage'));
  fpGetPageWidthF := TFPDF_GetPageWidthF(GetProcAddress(FLib, 'FPDF_GetPageWidthF'));
  fpGetPageHeightF := TFPDF_GetPageHeightF(GetProcAddress(FLib, 'FPDF_GetPageHeightF'));
  fpGetPageWidth := TFPDF_GetPageWidth(GetProcAddress(FLib, 'FPDF_GetPageWidth'));
  fpGetPageHeight := TFPDF_GetPageHeight(GetProcAddress(FLib, 'FPDF_GetPageHeight'));
  fpBitmapCreate := TFPDFBitmap_Create(GetProcAddress(FLib, 'FPDFBitmap_Create'));
  fpBitmapDestroy := TFPDFBitmap_Destroy(GetProcAddress(FLib, 'FPDFBitmap_Destroy'));
  fpBitmapFillRect := TFPDFBitmap_FillRect(GetProcAddress(FLib, 'FPDFBitmap_FillRect'));
  fpRenderPageBitmap := TFPDF_RenderPageBitmap(GetProcAddress(FLib, 'FPDF_RenderPageBitmap'));
  fpBitmapGetBuffer := TFPDFBitmap_GetBuffer(GetProcAddress(FLib, 'FPDFBitmap_GetBuffer'));
  fpBitmapGetStride := TFPDFBitmap_GetStride(GetProcAddress(FLib, 'FPDFBitmap_GetStride'));

  // 兼容新旧 PDFium：InitLibrary / *F 取尺寸为可选导出
  if (fpLoadDocument = nil) or (fpCloseDocument = nil) or (fpGetPageCount = nil) or
     (fpLoadPage = nil) or (fpClosePage = nil) or (fpBitmapCreate = nil) or
     (fpBitmapDestroy = nil) or (fpBitmapFillRect = nil) or
     (fpRenderPageBitmap = nil) or (fpBitmapGetBuffer = nil) or
     (fpBitmapGetStride = nil) or
     ((fpGetPageWidthF = nil) and (fpGetPageWidth = nil)) or
     ((fpGetPageHeightF = nil) and (fpGetPageHeight = nil)) then
  begin
    FreeLibrary(FLib);
    FLib := NilHandle;
    Exit(False);
  end;
  if Assigned(fpInitLibrary) then
    fpInitLibrary()
  else if Assigned(fpInitWithConfig) then
  begin
    // FPDF_LIBRARY_CONFIG.version = 2, 其余字段为零
    FillChar(FPDFCfg, SizeOf(FPDFCfg), 0);
    FPDFCfg[0] := 2;
    fpInitWithConfig(@FPDFCfg[0]);
  end;
  Result := True;
end;

function IsPdfiumAvailable: Boolean;
begin
  Result := EnsurePdfium;
end;

function MakeFPColor(R, G, B: Byte): TFPColor; inline;
begin
  Result.Red := Word(R) * 257;
  Result.Green := Word(G) * 257;
  Result.Blue := Word(B) * 257;
  Result.Alpha := 65535;
end;

function LoadPdfDocument(const AFileName: string; ADoc: TScanDocument;
  out AError: string; ARenderDpi: Double): Boolean;
var
  NeedPwd: Boolean;
begin
  Result := LoadPdfDocumentEx(AFileName, '', ADoc, AError, NeedPwd, ARenderDpi);
end;

function LoadPdfDocumentEx(const AFileName, APassword: string; ADoc: TScanDocument;
  out AError: string; out ANeedPassword: Boolean; ARenderDpi: Double): Boolean;
var
  Doc, Page, Bmp: Pointer;
  OldMask: TFPUExceptionMask;
  Count, I, W, H, Stride, Row, Col: Integer;
  PW, PH, Scale: Single;
  Buf, P: PByte;
  Img: TFPMemoryImage;
  NewPage: TScanPage;
  PwdPtr: PAnsiChar;
  EncPwd: AnsiString;
  LastErr: LongWord;
begin
  AError := '';
  ANeedPassword := False;
  if not EnsurePdfium then
  begin
    AError := '未找到可用的 pdfium 动态库（请放到程序同目录）';
    Exit(False);
  end;
  EncPwd := UTF8Encode(APassword);
  if Length(EncPwd) > 0 then PwdPtr := PAnsiChar(EncPwd) else PwdPtr := nil;
  // PDFium 内部使用未屏蔽的浮点运算，屏蔽 FPC 默认开启的 FPU 异常
  OldMask := SetExceptionMask([exInvalidOp, exDenormalized, exZeroDivide,
                               exOverflow, exUnderflow, exPrecision]);
  Doc := fpLoadDocument(PAnsiChar(UTF8Encode(AFileName)), PwdPtr);
  if Doc = nil then
  begin
    LastErr := 0;
    if Assigned(fpGetLastError) then LastErr := fpGetLastError();
    SetExceptionMask(OldMask);
    if LastErr = FPDF_ERR_PASSWORD then
    begin
      ANeedPassword := True;
      if APassword = '' then
        AError := 'PDF 已加密，需要输入打开密码'
      else
        AError := 'PDF 打开密码错误';
    end
    else
      AError := 'PDF 打开失败（文件已损坏或格式不受支持）';
    Exit(False);
  end;
  try
    Count := fpGetPageCount(Doc);
    if Count <= 0 then
    begin
      AError := 'PDF 不包含任何页面';
      Exit(False);
    end;
    Scale := ARenderDpi / 72.0;
    for I := 0 to Count - 1 do
    begin
      Page := fpLoadPage(Doc, I);
      if Page = nil then
      begin
        AError := Format('第 %d 页加载失败', [I + 1]);
        Exit(False);
      end;
      try
        if Assigned(fpGetPageWidthF) then
          PW := fpGetPageWidthF(Page)
        else
          PW := fpGetPageWidth(Page);
        if Assigned(fpGetPageHeightF) then
          PH := fpGetPageHeightF(Page)
        else
          PH := fpGetPageHeight(Page);
        W := ClampI(Round(PW * Scale), 1, MaxRenderSide);
        H := ClampI(Round(PH * Scale), 1, MaxRenderSide);
        Bmp := fpBitmapCreate(W, H, 0);
        if Bmp = nil then
        begin
          AError := 'PDF 渲染缓冲创建失败';
          Exit(False);
        end;
        try
          fpBitmapFillRect(Bmp, 0, 0, W, H, $FFFFFFFF);
          fpRenderPageBitmap(Bmp, Page, 0, 0, W, H, 0, 0);
          Buf := fpBitmapGetBuffer(Bmp);
          Stride := fpBitmapGetStride(Bmp);
          Img := TFPMemoryImage.Create(W, H);
          for Row := 0 to H - 1 do
          begin
            P := Buf + Row * Stride;
            for Col := 0 to W - 1 do
            begin
              Img.Colors[Col, Row] := MakeFPColor(P[2], P[1], P[0]); // BGRA -> RGB
              Inc(P, 4);
            end;
          end;
          NewPage := TScanPage.Create;
          NewPage.Image := Img;
          NewPage.SourceName := Format('%s#%d', [AFileName, I + 1]);
          ADoc.AddPage(NewPage);
        finally
          fpBitmapDestroy(Bmp);
        end;
      finally
        fpClosePage(Page);
      end;
    end;
    Result := True;
  finally
    fpCloseDocument(Doc);
    SetExceptionMask(OldMask);
  end;
end;

initialization

finalization
  if (FLib <> NilHandle) and Assigned(fpDestroyLibrary) then
    fpDestroyLibrary();
  if FLib <> NilHandle then
    FreeLibrary(FLib);

end.
