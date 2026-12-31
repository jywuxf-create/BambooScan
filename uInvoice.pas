unit uInvoice;

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, Forms, Controls, Graphics, StdCtrls, ExtCtrls, CheckLst,
  Spin, fpimage, uPageModel, uArchive;

const
  { 发票排版版面模式（对应 Bill Print Tool 的 4 种打印模式） }
  invSingle = 0;      // 单张发票打印（A4 单页排版）
  invDupTwo = 1;      // 单张发票重复打印两张（上下排版）
  invPairTwo = 2;     // 两张不同发票合并打印（上下排版）
  invAutoGrid = 3;    // 多张发票自动排版（每页 APerPage 张）

  InvDpiPdf = 200;    // 另存 PDF 时的合成分辨率（A4 → 200 DPI）

{ 打开发票 / 票据打印与归档窗口。
  AArchiveRoot 为归档库根目录（归档到「发票」分类、从归档库添加发票）；
  AOutputDir 为另存 PDF 的默认目录；
  APreloadFiles 为打开时预先载入的文件（可为空）。
  返回 True 表示窗口期间有新归档的发票，调用方应刷新归档库。 }
function ShowInvoiceTool(AOwner: TComponent; const AArchiveRoot, AOutputDir: string;
  const APreloadFiles: TStringArray): Boolean;

{ 纯逻辑入口：把多个发票 / 票据文件按同一版面规则合成为 A4 PDF（供自检与复用）。
  AMode 取 invSingle / invDupTwo / invPairTwo / invAutoGrid；APerPage 为自动排版每页张数。 }
function BuildInvoicePdf(const AFiles: TStringArray; AMode, APerPage: Integer;
  const AOutPdf: string; out AError: string): Boolean;

implementation

uses
  Math, Dialogs, Printers, LCLType, IntfGraphics, uLoaders, uExporter, uFlatButton;

type
  TInvRef = record
    ItemIdx: Integer;
    PageIdx: Integer;
  end;
  TInvRefArray = array of TInvRef;

  TInvCell = record
    RefIdx: Integer;
    L, T, R, B: Double;   // 页面归一化坐标（0..1）
  end;
  TInvCellArray = array of TInvCell;

  { 一张待打印 / 待归档的发票来源文件（PDF 或图片，可多页） }
  TInvoiceItem = class
  public
    Path: string;
    Title: string;
    Doc: TScanDocument;
    Angle: Integer;        // 逆时针旋转角度：0 / 90 / 180 / 270
    Included: Boolean;     // 列表中是否勾选
    FromArchive: Boolean;  // 来源是归档库（无需再次归档）
    ArchiveId: string;
    constructor Create;
    destructor Destroy; override;
    function DisplayTitle: string;
  end;

const
  InvMarginX = 0.028;
  InvMarginY = 0.024;
  InvGap = 0.012;

{ ==================== 版面与合成（纯逻辑） ==================== }

function InvPages(ARefCount, AMode, APerPage: Integer): Integer;
begin
  if ARefCount <= 0 then Exit(0);
  case AMode of
    invSingle, invDupTwo: Result := ARefCount;
    invPairTwo: Result := (ARefCount + 1) div 2;
    invAutoGrid:
      begin
        if APerPage < 1 then APerPage := 1;
        if APerPage > 9 then APerPage := 9;
        Result := (ARefCount + APerPage - 1) div APerPage;
      end;
  else
    Result := ARefCount;
  end;
end;

procedure InvGridDims(APerPage: Integer; out ACols, ARows: Integer);
begin
  if APerPage < 1 then APerPage := 1;
  if APerPage > 9 then APerPage := 9;
  case APerPage of
    1: begin ACols := 1; ARows := 1; end;
    2: begin ACols := 1; ARows := 2; end;
    3: begin ACols := 1; ARows := 3; end;
    4: begin ACols := 2; ARows := 2; end;
    5, 6: begin ACols := 2; ARows := 3; end;
    7, 8: begin ACols := 2; ARows := 4; end;
  else
    begin ACols := 3; ARows := (APerPage + 2) div 3; end;
  end;
end;

procedure InvBuildCells(APage, ARefCount, AMode, APerPage: Integer;
  out ACells: TInvCellArray);
var
  CL, CT, CR, CB, MidY, GapV, GW, GH: Double;
  Cols, Rows, K, Idx, Col, Row, A: Integer;

  procedure AddCell(ARefIdx: Integer; AL, AT, AR, AB: Double);
  begin
    SetLength(ACells, Length(ACells) + 1);
    with ACells[High(ACells)] do
    begin
      RefIdx := ARefIdx;
      L := AL; T := AT; R := AR; B := AB;
    end;
  end;

begin
  SetLength(ACells, 0);
  if (ARefCount <= 0) or (APage < 0) or (APage >= InvPages(ARefCount, AMode, APerPage)) then Exit;
  CL := InvMarginX;
  CR := 1 - InvMarginX;
  CT := InvMarginY;
  CB := 1 - InvMarginY;
  MidY := (CT + CB) / 2;
  GapV := InvGap / 2;
  case AMode of
    invSingle:
      AddCell(APage, CL, CT, CR, CB);
    invDupTwo:
      begin
        AddCell(APage, CL, CT, CR, MidY - GapV);
        AddCell(APage, CL, MidY + GapV, CR, CB);
      end;
    invPairTwo:
      begin
        A := APage * 2;
        if A < ARefCount then
          AddCell(A, CL, CT, CR, MidY - GapV);
        if A + 1 < ARefCount then
          AddCell(A + 1, CL, MidY + GapV, CR, CB);
      end;
    invAutoGrid:
      begin
        InvGridDims(APerPage, Cols, Rows);
        GW := (CR - CL - (Cols - 1) * InvGap) / Cols;
        GH := (CB - CT - (Rows - 1) * InvGap) / Rows;
        for K := 0 to APerPage - 1 do
        begin
          Idx := APage * APerPage + K;
          if Idx >= ARefCount then Break;
          Col := K mod Cols;
          Row := K div Cols;
          AddCell(Idx,
            CL + Col * (GW + InvGap), CT + Row * (GH + InvGap),
            CL + Col * (GW + InvGap) + GW, CT + Row * (GH + InvGap) + GH);
        end;
      end;
  else
    AddCell(APage, CL, CT, CR, CB);
  end;
end;

{ 逆时针旋转 0/90/180/270 度，返回新图像（角度为 0 或失败返回 nil） }
function InvRotate(AImage: TFPCustomImage; AAngle: Integer): TFPMemoryImage;
var
  W, H, X, Y: Integer;
begin
  Result := nil;
  if AImage = nil then Exit;
  AAngle := ((AAngle mod 360) + 360) mod 360;
  if AAngle = 0 then Exit;
  W := AImage.Width;
  H := AImage.Height;
  if (W <= 0) or (H <= 0) then Exit;
  try
    if AAngle = 180 then
    begin
      Result := TFPMemoryImage.Create(W, H);
      for Y := 0 to H - 1 do
        for X := 0 to W - 1 do
          Result.Colors[X, Y] := AImage.Colors[W - 1 - X, H - 1 - Y];
    end
    else if AAngle = 90 then
    begin
      Result := TFPMemoryImage.Create(H, W);
      for Y := 0 to W - 1 do
        for X := 0 to H - 1 do
          Result.Colors[X, Y] := AImage.Colors[W - 1 - Y, X];
    end
    else if AAngle = 270 then
    begin
      Result := TFPMemoryImage.Create(H, W);
      for Y := 0 to W - 1 do
        for X := 0 to H - 1 do
          Result.Colors[X, Y] := AImage.Colors[Y, H - 1 - X];
    end;
  except
    FreeAndNil(Result);
  end;
end;

function InvImageToBitmap(AImage: TFPCustomImage; AGray: Boolean): TBitmap;
var
  Intf: TLazIntfImage;
  X, Y: Integer;
  C, G: TFPColor;
  R, Gr, B, Lum: Integer;
begin
  Result := TBitmap.Create;
  try
    Result.SetSize(AImage.Width, AImage.Height);
    Intf := Result.CreateIntfImage;
    try
      if not AGray then
      begin
        for Y := 0 to AImage.Height - 1 do
          for X := 0 to AImage.Width - 1 do
            Intf.Colors[X, Y] := AImage.Colors[X, Y];
      end
      else
      begin
        for Y := 0 to AImage.Height - 1 do
          for X := 0 to AImage.Width - 1 do
          begin
            C := AImage.Colors[X, Y];
            R := C.red shr 8;
            Gr := C.green shr 8;
            B := C.blue shr 8;
            Lum := (R * 77 + Gr * 150 + B * 29) shr 8;
            if Lum < 0 then Lum := 0;
            if Lum > 255 then Lum := 255;
            G.red := Lum * 257;
            G.green := Lum * 257;
            G.blue := Lum * 257;
            G.alpha := alphaOpaque;
            Intf.Colors[X, Y] := G;
          end;
      end;
      Result.LoadFromIntfImage(Intf);
    finally
      Intf.Free;
    end;
  except
    FreeAndNil(Result);
  end;
end;

function InvBitmapToFpcImage(ABitmap: TBitmap): TFPMemoryImage;
var
  Intf: TLazIntfImage;
  X, Y: Integer;
begin
  Result := TFPMemoryImage.Create(ABitmap.Width, ABitmap.Height);
  Intf := ABitmap.CreateIntfImage;
  try
    for Y := 0 to ABitmap.Height - 1 do
      for X := 0 to ABitmap.Width - 1 do
        Result.Colors[X, Y] := Intf.Colors[X, Y];
  finally
    Intf.Free;
  end;
end;

procedure InvDrawRef(ACanvas: TCanvas; AItems: TList; const ARefs: TInvRefArray;
  ARefIdx: Integer; const ARect: TRect; AGray: Boolean);
var
  Item: TInvoiceItem;
  Src, Rot: TFPCustomImage;
  Bmp: TBitmap;
  PageIdx, W, H, DW, DH: Integer;
  Scale: Double;
  Dst: TRect;
begin
  if (ACanvas = nil) or (AItems = nil) then Exit;
  if (ARefIdx < 0) or (ARefIdx >= Length(ARefs)) then Exit;
  if (ARect.Right <= ARect.Left) or (ARect.Bottom <= ARect.Top) then Exit;
  if (ARefs[ARefIdx].ItemIdx < 0) or (ARefs[ARefIdx].ItemIdx >= AItems.Count) then Exit;
  Item := TInvoiceItem(AItems[ARefs[ARefIdx].ItemIdx]);
  if Item.Doc = nil then Exit;
  PageIdx := ARefs[ARefIdx].PageIdx;
  if (PageIdx < 0) or (PageIdx >= Item.Doc.PageCount) then Exit;
  Src := Item.Doc[PageIdx].Corrected;
  if Src = nil then Src := Item.Doc[PageIdx].Image;
  if Src = nil then Exit;
  Rot := nil;
  try
    if (Item.Angle mod 360) <> 0 then
    begin
      Rot := InvRotate(Src, Item.Angle);
      if Rot <> nil then Src := Rot;
    end;
    W := Src.Width;
    H := Src.Height;
    if (W <= 0) or (H <= 0) then Exit;
    Scale := Min((ARect.Right - ARect.Left) / W, (ARect.Bottom - ARect.Top) / H);
    if Scale <= 0 then Exit;
    DW := Max(1, Round(W * Scale));
    DH := Max(1, Round(H * Scale));
    Dst.Left := ARect.Left + ((ARect.Right - ARect.Left) - DW) div 2;
    Dst.Top := ARect.Top + ((ARect.Bottom - ARect.Top) - DH) div 2;
    Dst.Right := Dst.Left + DW;
    Dst.Bottom := Dst.Top + DH;
    Bmp := InvImageToBitmap(Src, AGray);
    if Bmp = nil then Exit;
    try
      ACanvas.StretchDraw(Dst, Bmp);
    finally
      Bmp.Free;
    end;
  finally
    Rot.Free;
  end;
end;

function InvComposePage(AItems: TList; const ARefs: TInvRefArray; APage, AMode,
  APerPage, ADpi: Integer; AGray: Boolean): TBitmap;
var
  W, H, I: Integer;
  Cells: TInvCellArray;
  R: TRect;
begin
  Result := nil;
  if APage < 0 then Exit;
  if APage >= InvPages(Length(ARefs), AMode, APerPage) then Exit;
  if ADpi < 72 then ADpi := 150;
  W := Round(8.2677 * ADpi);
  H := Round(11.6929 * ADpi);
  if (W < 16) or (H < 16) then Exit;
  Result := TBitmap.Create;
  try
    Result.SetSize(W, H);
    Result.Canvas.Brush.Style := bsSolid;
    Result.Canvas.Brush.Color := clWhite;
    Result.Canvas.FillRect(Rect(0, 0, W, H));
    InvBuildCells(APage, Length(ARefs), AMode, APerPage, Cells);
    for I := 0 to High(Cells) do
    begin
      R.Left := Round(Cells[I].L * W);
      R.Top := Round(Cells[I].T * H);
      R.Right := Round(Cells[I].R * W);
      R.Bottom := Round(Cells[I].B * H);
      InvDrawRef(Result.Canvas, AItems, ARefs, Cells[I].RefIdx, R, AGray);
    end;
  except
    FreeAndNil(Result);
  end;
end;

procedure InvDrawPageToCanvas(ACanvas: TCanvas; APageW, APageH, APageIdx,
  ARefCount, AMode, APerPage: Integer; AItems: TList; const ARefs: TInvRefArray;
  AGray: Boolean);
var
  Cells: TInvCellArray;
  I: Integer;
  R: TRect;
begin
  if (ACanvas = nil) or (APageW <= 0) or (APageH <= 0) then Exit;
  InvBuildCells(APageIdx, ARefCount, AMode, APerPage, Cells);
  for I := 0 to High(Cells) do
  begin
    R.Left := Round(Cells[I].L * APageW);
    R.Top := Round(Cells[I].T * APageH);
    R.Right := Round(Cells[I].R * APageW);
    R.Bottom := Round(Cells[I].B * APageH);
    InvDrawRef(ACanvas, AItems, ARefs, Cells[I].RefIdx, R, AGray);
  end;
end;

{ ==================== 发票条目 ==================== }

constructor TInvoiceItem.Create;
begin
  inherited Create;
  Doc := nil;
  Angle := 0;
  Included := True;
  FromArchive := False;
  ArchiveId := '';
end;

destructor TInvoiceItem.Destroy;
begin
  Doc.Free;
  inherited Destroy;
end;

function TInvoiceItem.DisplayTitle: string;
begin
  Result := Title;
  if (Doc <> nil) and (Doc.PageCount > 1) then
    Result := Result + Format('（%d 页）', [Doc.PageCount]);
  if (Angle mod 360) <> 0 then
    Result := Result + Format('  ·%d°', [Angle mod 360]);
  if FromArchive then
    Result := Result + '  [归档]';
end;

{ ==================== 对话框界面 ==================== }

type
  TInvoiceForm = class(TForm)
  private
    FRoot, FOutDir: string;
    FItems: TList;
    FRefs: TInvRefArray;
    FArchiveDocs: TArchiveDocArray;
    FMode, FPerPage, FPageIdx, FPageCount: Integer;
    FReady, FPreviewDirty, FArchivedAny: Boolean;
    FPreviewBmp: TBitmap;
    { 控件 }
    FList: TCheckListBox;
    FRadMode: array[0..3] of TRadioButton;
    FSpinPer, FSpinCopies: TSpinEdit;
    FRadColor, FRadGray: TRadioButton;
    FPrinterCombo: TComboBox;
    FPreviewBox: TPaintBox;
    FPageLabel, FInfoLabel, FStatusLabel: TLabel;
    FBtnPrev, FBtnNext, FBtnPrint, FBtnPdf, FBtnArchive, FBtnClose: TFlatButton;
    FBtnAdd, FBtnFromArchive, FBtnRemove, FBtnClear, FBtnUp, FBtnDown: TFlatButton;
    FBtnRotL, FBtnRotR, FBtnRotReset: TFlatButton;
    procedure BuildUI;
    procedure RefreshPrinters;
    procedure SetMsg(const S: string);
    procedure RebuildList(ASelected: Integer);
    procedure RebuildRefs;
    procedure UpdateState(AKeepPage: Boolean = False);
    procedure UpdateNav;
    procedure InvalidatePreview(AResetPage: Boolean = False);
    procedure SetControlsEnabled;
    function AddItemFile(const AFileName: string; AFromArchive: Boolean;
      AArchiveId: string; AQuiet: Boolean; out AErr: string): Boolean;
    function FocusedItemIndex: Integer;
    procedure ModeChanged(Sender: TObject);
    procedure ListCheckClick(Sender: TObject);
    procedure BtnAddClick(Sender: TObject);
    procedure BtnFromArchiveClick(Sender: TObject);
    procedure BtnRemoveClick(Sender: TObject);
    procedure BtnClearClick(Sender: TObject);
    procedure BtnUpClick(Sender: TObject);
    procedure BtnDownClick(Sender: TObject);
    procedure BtnRotLClick(Sender: TObject);
    procedure BtnRotRClick(Sender: TObject);
    procedure BtnRotResetClick(Sender: TObject);
    procedure RotateFocused(ADelta: Integer);
    procedure BtnPrevClick(Sender: TObject);
    procedure BtnNextClick(Sender: TObject);
    procedure BtnPrintClick(Sender: TObject);
    procedure BtnPdfClick(Sender: TObject);
    procedure BtnArchiveClick(Sender: TObject);
    procedure BtnCloseClick(Sender: TObject);
    procedure PreviewPaint(Sender: TObject);
    procedure PreviewWheel(Sender: TObject; Shift: TShiftState; WheelDelta: Integer;
      MousePos: TPoint; var Handled: Boolean);
    procedure FormKeyDown(Sender: TObject; var Key: Word; Shift: TShiftState);
    procedure DoPrint;
    procedure DoSavePdf;
    procedure DoArchiveSelected;
    procedure DoAddFromArchive;
    procedure DoAddFiles;
  public
    constructor CreateNew(AOwner: TComponent; Num: Integer = 0); override;
    destructor Destroy; override;
    procedure Build(AOwnerForm: TComponent; const ARoot, AOutDir: string);
  end;

function MakeLabel(AParent: TWinControl; X, Y, W, H: Integer; const AText: string;
  ABold: Boolean = False; AMuted: Boolean = False): TLabel;
begin
  Result := TLabel.Create(AParent);
  Result.Parent := AParent;
  Result.AutoSize := False;
  Result.WordWrap := False;
  Result.SetBounds(X, Y, W, H);
  Result.Caption := AText;
  Result.Font.Name := 'Microsoft YaHei UI';
  Result.Font.Height := -13;
  if ABold then Result.Font.Style := [fsBold] else Result.Font.Style := [];
  if AMuted then Result.Font.Color := UIMuted
  else Result.Font.Color := UIText;
end;

function MakeFlat(AParent: TWinControl; X, Y, W, H: Integer;
  const ACaption: string; APrimary: Boolean = False;
  AAccent: TColor = UIAccent; AAccentHot: TColor = UIAccentHot;
  ADanger: Boolean = False): TFlatButton;
begin
  Result := TFlatButton.Create(AParent);
  Result.Parent := AParent;
  Result.SetBounds(X, Y, W, H);
  Result.Caption := ACaption;
  StyleFlatButton(Result, APrimary, AAccent, AAccentHot, ADanger);
  Result.Radius := 8;
  Result.FontHeight := -13;
  if H <= 28 then Result.FontHeight := -12;
end;

function MakeGroup(AParent: TWinControl; X, Y, W, H: Integer;
  const ACaption: string): TGroupBox;
begin
  Result := TGroupBox.Create(AParent);
  Result.Parent := AParent;
  Result.SetBounds(X, Y, W, H);
  Result.Caption := ' ' + ACaption + ' ';
  Result.Font.Name := 'Microsoft YaHei UI';
  Result.Font.Height := -13;
  Result.Font.Style := [fsBold];
  Result.Font.Color := UIText;
end;

function MakeRadio(AParent: TWinControl; X, Y, W: Integer;
  const ACaption: string): TRadioButton;
begin
  Result := TRadioButton.Create(AParent);
  Result.Parent := AParent;
  Result.SetBounds(X, Y, W, 22);
  Result.Caption := ACaption;
  Result.Font.Name := 'Microsoft YaHei UI';
  Result.Font.Height := -13;
  Result.Font.Color := UIText;
end;

constructor TInvoiceForm.CreateNew(AOwner: TComponent; Num: Integer);
begin
  inherited CreateNew(AOwner, Num);
  FItems := TList.Create;
  FPreviewBmp := nil;
  FMode := invDupTwo;
  FPerPage := 2;
  FPageIdx := 0;
  FPageCount := 0;
  FReady := False;
  FPreviewDirty := True;
  FArchivedAny := False;
end;

destructor TInvoiceForm.Destroy;
var
  I: Integer;
begin
  for I := 0 to FItems.Count - 1 do
    TObject(FItems[I]).Free;
  FItems.Free;
  FPreviewBmp.Free;
  inherited Destroy;
end;

procedure TInvoiceForm.Build(AOwnerForm: TComponent; const ARoot, AOutDir: string);
begin
  FRoot := ExcludeTrailingPathDelimiter(Trim(ARoot));
  FOutDir := ExcludeTrailingPathDelimiter(Trim(AOutDir));
  if FOutDir = '' then
    FOutDir := IncludeTrailingPathDelimiter(ExtractFilePath(ParamStr(0)));
  if FRoot <> '' then
    FArchiveDocs := LoadArchiveDocs(FRoot);
  BuildUI;
  RefreshPrinters;
end;

procedure TInvoiceForm.BuildUI;
var
  G: TGroupBox;
  L: TLabel;
  X: Integer;
begin
  Caption := '发票 / 票据打印与归档 — PageStraighten';
  BorderStyle := bsDialog;
  Position := poMainFormCenter;
  ClientWidth := 1180;
  ClientHeight := 780;
  Color := UIBg;
  Font.Name := 'Microsoft YaHei UI';
  Font.Height := -13;
  KeyPreview := True;
  OnKeyDown := @FormKeyDown;

  { ---------- 左：文件列表 ---------- }
  G := MakeGroup(Self, 12, 10, 356, 462, '发票 / 票据文件（可勾选多个，按列表顺序排版）');
  FList := TCheckListBox.Create(G);
  FList.Parent := G;
  FList.SetBounds(14, 24, 328, 330);
  FList.Font.Name := 'Microsoft YaHei UI';
  FList.Font.Height := -13;
  FList.ItemHeight := 24;
  FList.IntegralHeight := False;
  FList.OnClickCheck := @ListCheckClick;

  FBtnAdd := MakeFlat(G, 14, 362, 104, 30, '添加文件…');
  FBtnAdd.OnClick := @BtnAddClick;
  FBtnFromArchive := MakeFlat(G, 126, 362, 132, 30, '从归档库添加发票…');
  FBtnFromArchive.OnClick := @BtnFromArchiveClick;
  FBtnClear := MakeFlat(G, 266, 362, 76, 30, '清空', False, UIAccent, UIAccentHot, True);
  FBtnClear.OnClick := @BtnClearClick;

  FBtnRemove := MakeFlat(G, 14, 400, 100, 30, '移除所选');
  FBtnRemove.OnClick := @BtnRemoveClick;
  FBtnUp := MakeFlat(G, 122, 400, 100, 30, '▲ 上移');
  FBtnUp.OnClick := @BtnUpClick;
  FBtnDown := MakeFlat(G, 230, 400, 112, 30, '▼ 下移');
  FBtnDown.OnClick := @BtnDownClick;

  { ---------- 左：旋转 ---------- }
  G := MakeGroup(Self, 12, 480, 356, 84, '旋转所选发票');
  FBtnRotL := MakeFlat(G, 14, 26, 104, 30, '↺ 左转 90°');
  FBtnRotL.OnClick := @BtnRotLClick;
  FBtnRotR := MakeFlat(G, 126, 26, 104, 30, '↻ 右转 90°');
  FBtnRotR.OnClick := @BtnRotRClick;
  FBtnRotReset := MakeFlat(G, 238, 26, 104, 30, '重置旋转');
  FBtnRotReset.OnClick := @BtnRotResetClick;

  { ---------- 左：打印模式 ---------- }
  G := MakeGroup(Self, 12, 572, 356, 196, '打印模式（A4 纵向）');
  FRadMode[0] := MakeRadio(G, 14, 24, 328, '单张发票打印（A4 单页排版）');
  FRadMode[1] := MakeRadio(G, 14, 50, 328, '单张发票重复打印两张（上下排版）');
  FRadMode[2] := MakeRadio(G, 14, 76, 328, '两张不同发票合并打印（上下排版）');
  FRadMode[3] := MakeRadio(G, 14, 102, 220, '多张发票自动排版：每页');
  FSpinPer := TSpinEdit.Create(G);
  FSpinPer.Parent := G;
  FSpinPer.SetBounds(236, 99, 52, 26);
  FSpinPer.MinValue := 1;
  FSpinPer.MaxValue := 9;
  FSpinPer.Value := 2;
  FSpinPer.Font.Name := 'Microsoft YaHei UI';
  FSpinPer.Font.Height := -13;
  MakeLabel(G, 294, 102, 40, 22, '张');
  MakeLabel(G, 14, 138, 328, 20,
    '提示：多张发票可选用「两张合并」或「自动排版」。', False, True);

  { ---------- 右：预览 ---------- }
  L := MakeLabel(Self, 380, 14, 400, 20, '打印预览（A4 纵向 · 自动缩放居中）', True);
  FInfoLabel := MakeLabel(Self, 760, 16, 408, 18, '未选择发票', False, True);
  FInfoLabel.Alignment := taRightJustify;

  FPreviewBox := TPaintBox.Create(Self);
  FPreviewBox.Parent := Self;
  FPreviewBox.SetBounds(380, 40, 788, 454);
  FPreviewBox.OnPaint := @PreviewPaint;
  FPreviewBox.OnMouseWheel := @PreviewWheel;

  FBtnPrev := MakeFlat(Self, 380, 506, 104, 30, '▲ 上一页');
  FBtnPrev.OnClick := @BtnPrevClick;
  FPageLabel := MakeLabel(Self, 492, 511, 564, 22, '预览打印：暂无内容', True, False);
  FPageLabel.Alignment := taCenter;
  FBtnNext := MakeFlat(Self, 1064, 506, 104, 30, '▼ 下一页');
  FBtnNext.OnClick := @BtnNextClick;

  { ---------- 右：打印设置 ---------- }
  G := MakeGroup(Self, 380, 546, 788, 86, '打印设置');
  MakeLabel(G, 14, 28, 46, 22, '打印机');
  FPrinterCombo := TComboBox.Create(G);
  FPrinterCombo.Parent := G;
  FPrinterCombo.Style := csDropDownList;
  FPrinterCombo.SetBounds(64, 24, 268, 26);
  FPrinterCombo.Font.Name := 'Microsoft YaHei UI';
  FPrinterCombo.Font.Height := -13;

  MakeLabel(G, 344, 28, 40, 22, '颜色');
  FRadColor := MakeRadio(G, 386, 26, 64, '彩色');
  FRadGray := MakeRadio(G, 452, 26, 64, '黑白');
  FRadColor.Checked := True;

  MakeLabel(G, 526, 28, 40, 22, '份数');
  FSpinCopies := TSpinEdit.Create(G);
  FSpinCopies.Parent := G;
  FSpinCopies.SetBounds(568, 24, 56, 26);
  FSpinCopies.MinValue := 1;
  FSpinCopies.MaxValue := 99;
  FSpinCopies.Value := 1;
  FSpinCopies.Font.Name := 'Microsoft YaHei UI';
  FSpinCopies.Font.Height := -13;
  MakeLabel(G, 636, 28, 142, 22, 'A4 · 自动缩放居中', False, True);

  { ---------- 右：操作按钮 ---------- }
  FBtnArchive := MakeFlat(Self, 380, 646, 148, 38, '归档所选发票',
    False, UIGreen, UIGreenHot);
  FBtnArchive.OnClick := @BtnArchiveClick;
  FBtnPdf := MakeFlat(Self, 540, 646, 132, 38, '另存 PDF…');
  FBtnPdf.OnClick := @BtnPdfClick;
  FBtnPrint := MakeFlat(Self, 684, 646, 148, 38, '打印', True);
  FBtnPrint.OnClick := @BtnPrintClick;
  FBtnClose := MakeFlat(Self, 1060, 646, 108, 38, '关闭');
  FBtnClose.Cancel := True;
  FBtnClose.ModalResult := mrCancel;
  FBtnClose.OnClick := @BtnCloseClick;

  FStatusLabel := MakeLabel(Self, 380, 696, 788, 60,
    '提示：添加发票（可多选），勾选要打印/归档的项目，选择打印模式后预览；点「打印」发送到打印机，或「另存 PDF」保存合版 PDF。', False, True);
  FStatusLabel.WordWrap := True;

  for X := 0 to 3 do
  begin
    FRadMode[X].Tag := X;
    FRadMode[X].OnChange := @ModeChanged;
  end;
  FRadMode[FMode].Checked := True;
  FSpinPer.OnChange := @ModeChanged;
  FPreviewDirty := True;
  FReady := True;
  SetControlsEnabled;
end;

procedure TInvoiceForm.RefreshPrinters;
var
  I: Integer;
begin
  if FPrinterCombo = nil then Exit;
  FPrinterCombo.Items.Clear;
  try
    for I := 0 to Printer.Printers.Count - 1 do
      FPrinterCombo.Items.Add(Printer.Printers[I]);
    if FPrinterCombo.Items.Count > 0 then
    begin
      if (Printer.PrinterIndex >= 0) and (Printer.PrinterIndex < FPrinterCombo.Items.Count) then
        FPrinterCombo.ItemIndex := Printer.PrinterIndex
      else
        FPrinterCombo.ItemIndex := 0;
      FPrinterCombo.Enabled := True;
    end
    else
    begin
      FPrinterCombo.Items.Add('（未检测到打印机）');
      FPrinterCombo.ItemIndex := 0;
      FPrinterCombo.Enabled := False;
    end;
  except
    on E: Exception do
    begin
      FPrinterCombo.Items.Add('（打印机列表不可用）');
      FPrinterCombo.ItemIndex := 0;
      FPrinterCombo.Enabled := False;
    end;
  end;
end;

procedure TInvoiceForm.SetMsg(const S: string);
begin
  if FStatusLabel <> nil then
    FStatusLabel.Caption := S;
end;

procedure TInvoiceForm.RebuildList(ASelected: Integer);
var
  I: Integer;
  Item: TInvoiceItem;
begin
  if FList = nil then Exit;
  FList.Items.BeginUpdate;
  try
    FList.Items.Clear;
    for I := 0 to FItems.Count - 1 do
    begin
      Item := TInvoiceItem(FItems[I]);
      FList.Items.Add(Item.DisplayTitle);
      FList.Checked[I] := Item.Included;
    end;
    if (ASelected >= 0) and (ASelected < FItems.Count) then
      FList.ItemIndex := ASelected
    else
      FList.ItemIndex := -1;
  finally
    FList.Items.EndUpdate;
  end;
end;

function TInvoiceForm.FocusedItemIndex: Integer;
begin
  Result := -1;
  if FList = nil then Exit;
  if (FList.ItemIndex >= 0) and (FList.ItemIndex < FItems.Count) then
    Result := FList.ItemIndex;
end;

procedure TInvoiceForm.RebuildRefs;
var
  I, J: Integer;
  Item: TInvoiceItem;
begin
  SetLength(FRefs, 0);
  for I := 0 to FItems.Count - 1 do
  begin
    Item := TInvoiceItem(FItems[I]);
    if not Item.Included then Continue;
    if (Item.Doc = nil) or (Item.Doc.PageCount <= 0) then Continue;
    for J := 0 to Item.Doc.PageCount - 1 do
    begin
      SetLength(FRefs, Length(FRefs) + 1);
      FRefs[High(FRefs)].ItemIdx := I;
      FRefs[High(FRefs)].PageIdx := J;
    end;
  end;
end;

procedure TInvoiceForm.SetControlsEnabled;
var
  HasItems, HasData: Boolean;
begin
  HasItems := FItems.Count > 0;
  HasData := FPageCount > 0;
  if FBtnRemove <> nil then FBtnRemove.Enabled := HasItems;
  if FBtnClear <> nil then FBtnClear.Enabled := HasItems;
  if FBtnUp <> nil then FBtnUp.Enabled := HasItems;
  if FBtnDown <> nil then FBtnDown.Enabled := HasItems;
  if FBtnRotL <> nil then FBtnRotL.Enabled := HasItems;
  if FBtnRotR <> nil then FBtnRotR.Enabled := HasItems;
  if FBtnRotReset <> nil then FBtnRotReset.Enabled := HasItems;
  if FBtnArchive <> nil then FBtnArchive.Enabled := FItems.Count > 0;
  if FBtnPdf <> nil then FBtnPdf.Enabled := HasData;
  if FBtnPrint <> nil then FBtnPrint.Enabled := HasData;
  if FBtnPrev <> nil then FBtnPrev.Enabled := FPageCount > 1;
  if FBtnNext <> nil then FBtnNext.Enabled := FPageCount > 1;
end;

procedure TInvoiceForm.UpdateNav;
begin
  if FPageLabel <> nil then
  begin
    if FPageCount <= 0 then
      FPageLabel.Caption := '预览打印：暂无内容'
    else
      FPageLabel.Caption := Format('预览打印：第 %d / %d 页', [FPageIdx + 1, FPageCount]);
  end;
  if FInfoLabel <> nil then
  begin
    if Length(FRefs) <= 0 then
      FInfoLabel.Caption := '未选择发票'
    else
      FInfoLabel.Caption := Format('共 %d 张发票 / 票据 · 输出 %d 页',
        [Length(FRefs), FPageCount]);
  end;
  SetControlsEnabled;
end;

procedure TInvoiceForm.InvalidatePreview(AResetPage: Boolean);
begin
  if AResetPage then FPageIdx := 0;
  FPreviewDirty := True;
  if FPreviewBox <> nil then FPreviewBox.Invalidate;
end;

procedure TInvoiceForm.UpdateState(AKeepPage: Boolean);
begin
  if not FReady then Exit;
  RebuildRefs;
  FMode := invDupTwo;
  if FRadMode[0].Checked then FMode := invSingle;
  if FRadMode[1].Checked then FMode := invDupTwo;
  if FRadMode[2].Checked then FMode := invPairTwo;
  if FRadMode[3].Checked then FMode := invAutoGrid;
  FPerPage := 2;
  if FSpinPer <> nil then FPerPage := FSpinPer.Value;
  if (FSpinPer <> nil) then FSpinPer.Enabled := FMode = invAutoGrid;
  FPageCount := InvPages(Length(FRefs), FMode, FPerPage);
  if not AKeepPage then FPageIdx := 0;
  if FPageIdx >= FPageCount then FPageIdx := Max(0, FPageCount - 1);
  if FPageIdx < 0 then FPageIdx := 0;
  FPreviewDirty := True;
  UpdateNav;
  if FPreviewBox <> nil then FPreviewBox.Invalidate;
end;

procedure TInvoiceForm.ModeChanged(Sender: TObject);
begin
  if not FReady then Exit;
  UpdateState(False);
end;

procedure TInvoiceForm.ListCheckClick(Sender: TObject);
var
  I: Integer;
  Item: TInvoiceItem;
begin
  if not FReady then Exit;
  for I := 0 to FItems.Count - 1 do
    if I < FList.Items.Count then
    begin
      Item := TInvoiceItem(FItems[I]);
      Item.Included := FList.Checked[I];
    end;
  UpdateState(True);
  if Length(FRefs) = 0 then
    SetMsg('当前没有勾选任何发票：请勾选要打印 / 归档的项目。');
end;

function TInvoiceForm.AddItemFile(const AFileName: string; AFromArchive: Boolean;
  AArchiveId: string; AQuiet: Boolean; out AErr: string): Boolean;
var
  Full: string;
  Item: TInvoiceItem;
  I: Integer;
begin
  Result := False;
  AErr := '';
  Full := ExpandFileName(AFileName);
  if not FileExists(Full) then
  begin
    AErr := '文件不存在：' + AFileName;
    Exit;
  end;
  for I := 0 to FItems.Count - 1 do
    if SameText(TInvoiceItem(FItems[I]).Path, Full) then
    begin
      if not AQuiet then
        SetMsg('该文件已在列表中：' + ExtractFileName(Full));
      Result := True;
      Exit;
    end;
  Item := TInvoiceItem.Create;
  try
    Item.Doc := TScanDocument.Create;
    if not LoadDocument(Full, Item.Doc, AErr) then
    begin
      Item.Free;
      Exit;
    end;
    if Item.Doc.PageCount <= 0 then
    begin
      AErr := '文件中没有可用页面';
      Item.Free;
      Exit;
    end;
    Item.Path := Full;
    Item.Title := Trim(ChangeFileExt(ExtractFileName(Full), ''));
    if Item.Title = '' then Item.Title := '发票';
    Item.Angle := 0;
    Item.Included := True;
    Item.FromArchive := AFromArchive;
    Item.ArchiveId := AArchiveId;
    if (not Item.FromArchive) and (FRoot <> '') then
      for I := 0 to High(FArchiveDocs) do
        if SameText(ExpandFileName(ArchiveDocPdfPath(FRoot, FArchiveDocs[I])), Full) then
        begin
          Item.FromArchive := True;
          Item.ArchiveId := FArchiveDocs[I].Id;
          Break;
        end;
    FItems.Add(Item);
    Result := True;
  except
    on E: Exception do
    begin
      AErr := E.Message;
      Item.Free;
    end;
  end;
end;

procedure TInvoiceForm.DoAddFiles;
var
  Dlg: TOpenDialog;
  I, Added, Failed: Integer;
  Err, FirstErr: string;
  BmpCursor: TCursor;
begin
  Dlg := TOpenDialog.Create(Self);
  try
    Dlg.Title := '选择发票 / 票据文件（可多选）';
    Dlg.Options := [ofAllowMultiSelect, ofFileMustExist, ofHideReadOnly];
    Dlg.Filter := '发票 / 票据文件 (*.pdf;*.jpg;*.jpeg;*.png;*.bmp;*.tif;*.tiff)|*.pdf;*.jpg;*.jpeg;*.png;*.bmp;*.tif;*.tiff|所有文件 (*.*)|*.*';
    Dlg.FilterIndex := 1;
    if not Dlg.Execute then Exit;
    Added := 0;
    Failed := 0;
    FirstErr := '';
    BmpCursor := Screen.Cursor;
    Screen.Cursor := crHourGlass;
    try
      for I := 0 to Dlg.Files.Count - 1 do
      begin
        SetMsg(Format('正在读取 %d/%d：%s…', [I + 1, Dlg.Files.Count, ExtractFileName(Dlg.Files[I])]));
        Application.ProcessMessages;
        if AddItemFile(Dlg.Files[I], False, '', True, Err) then
        begin
          Inc(Added);
        end
        else
        begin
          Inc(Failed);
          if FirstErr = '' then FirstErr := ExtractFileName(Dlg.Files[I]) + '：' + Err;
        end;
      end;
    finally
      Screen.Cursor := BmpCursor;
    end;
    RebuildList(FItems.Count - 1);
    UpdateState(True);
    if Failed > 0 then
    begin
      SetMsg(Format('已添加 %d 个文件，%d 个读取失败（%s）', [Added, Failed, FirstErr]));
      if Added = 0 then
        ShowMessage('读取失败：' + FirstErr);
    end
    else if Added > 0 then
      SetMsg(Format('已添加 %d 个文件，共 %d 页；勾选并选择打印模式后即可预览。', [Added, Length(FRefs)]))
    else
      SetMsg('未添加文件（可能已在列表中）');
  finally
    Dlg.Free;
  end;
end;

function PickArchiveInvoices(AOwner: TComponent; const ARoot: string): TArchiveDocArray;
var
  Docs, Filtered: TArchiveDocArray;
  I, N: Integer;
  Dlg: TForm;
  Lst: TCheckListBox;
  Lbl: TLabel;
  BtnOk, BtnCancel: TFlatButton;
begin
  SetLength(Result, 0);
  Docs := LoadArchiveDocs(ARoot);
  SetLength(Filtered, 0);
  for I := 0 to High(Docs) do
    if SameText(Docs[I].Category, '发票') then
    begin
      SetLength(Filtered, Length(Filtered) + 1);
      Filtered[High(Filtered)] := Docs[I];
    end;
  if Length(Filtered) = 0 then
  begin
    ShowMessage('归档库的「发票」分类中还没有文档。' + LineEnding +
      '可在工作台「保存并归档」时把分类选为「发票」，或在本窗口添加文件后点「归档所选发票」。');
    Exit;
  end;
  Dlg := TForm.CreateNew(AOwner);
  try
    if (AOwner <> nil) and (AOwner is TForm) then Dlg.Font.Assign(TForm(AOwner).Font);
    Dlg.Caption := '从归档库选择发票（可多选）';
    Dlg.BorderStyle := bsDialog;
    Dlg.Position := poOwnerFormCenter;
    Dlg.ClientWidth := 520;
    Dlg.ClientHeight := 460;
    Dlg.Color := clWhite;

    Lbl := MakeLabel(Dlg, 16, 14, 488, 20, '勾选要加入打印列表的发票文档：');
    Lst := TCheckListBox.Create(Dlg);
    Lst.Parent := Dlg;
    Lst.SetBounds(16, 40, 488, 350);
    Lst.Font.Name := 'Microsoft YaHei UI';
    Lst.Font.Height := -13;
    Lst.ItemHeight := 24;
    Lst.IntegralHeight := False;
    for I := 0 to High(Filtered) do
    begin
      Lst.Items.Add(Format('%s（v%d · %s · %d 页）',
        [Filtered[I].Title, Filtered[I].Version, Filtered[I].SavedDate, Filtered[I].PageCount]));
      Lst.Checked[I] := True;
    end;

    BtnOk := MakeFlat(Dlg, 328, 408, 88, 34, '确定', True);
    BtnOk.Default := True;
    BtnOk.ModalResult := mrOk;
    BtnCancel := MakeFlat(Dlg, 424, 408, 80, 34, '取消');
    BtnCancel.Cancel := True;
    BtnCancel.ModalResult := mrCancel;

    if Dlg.ShowModal <> mrOk then Exit;
    N := 0;
    for I := 0 to Lst.Items.Count - 1 do
      if Lst.Checked[I] and (I <= High(Filtered)) then
      begin
        SetLength(Result, N + 1);
        Result[N] := Filtered[I];
        Inc(N);
      end;
  finally
    Dlg.Free;
  end;
end;

procedure TInvoiceForm.DoAddFromArchive;
var
  Docs: TArchiveDocArray;
  I, Added, Failed: Integer;
  Err, FirstErr, FullPath: string;
  BmpCursor: TCursor;
begin
  if Trim(FRoot) = '' then
  begin
    SetMsg('未设置归档位置');
    Exit;
  end;
  Docs := PickArchiveInvoices(Self, FRoot);
  if Length(Docs) = 0 then Exit;
  Added := 0;
  Failed := 0;
  FirstErr := '';
  BmpCursor := Screen.Cursor;
  Screen.Cursor := crHourGlass;
  try
    for I := 0 to High(Docs) do
    begin
      SetMsg(Format('正在读取归档发票 %d/%d：%s…', [I + 1, Length(Docs), Docs[I].Title]));
      Application.ProcessMessages;
      FullPath := ArchiveDocPdfPath(FRoot, Docs[I]);
      if AddItemFile(FullPath, True, Docs[I].Id, True, Err) then
        Inc(Added)
      else
      begin
        Inc(Failed);
        if FirstErr = '' then FirstErr := Docs[I].Title + '：' + Err;
      end;
    end;
  finally
    Screen.Cursor := BmpCursor;
  end;
  RebuildList(FItems.Count - 1);
  UpdateState(True);
  if Failed > 0 then
    SetMsg(Format('已从归档库添加 %d 份发票，%d 份读取失败（%s）', [Added, Failed, FirstErr]))
  else
    SetMsg(Format('已从归档库添加 %d 份发票；可多选后合并打印。', [Added]));
end;

procedure TInvoiceForm.BtnAddClick(Sender: TObject);
begin
  DoAddFiles;
end;

procedure TInvoiceForm.BtnFromArchiveClick(Sender: TObject);
begin
  DoAddFromArchive;
end;

procedure TInvoiceForm.BtnRemoveClick(Sender: TObject);
var
  Idx: Integer;
  Item: TInvoiceItem;
begin
  Idx := FocusedItemIndex;
  if Idx < 0 then
  begin
    SetMsg('请先在列表中选中要移除的发票');
    Exit;
  end;
  Item := TInvoiceItem(FItems[Idx]);
  FItems.Delete(Idx);
  Item.Free;
  if Idx >= FItems.Count then Idx := FItems.Count - 1;
  RebuildList(Idx);
  UpdateState(True);
  SetMsg('已移除所选发票');
end;

procedure TInvoiceForm.BtnClearClick(Sender: TObject);
var
  I: Integer;
begin
  if FItems.Count = 0 then Exit;
  if MessageDlg('清空列表', '确定清空已添加的全部发票吗？', mtConfirmation,
    [mbYes, mbNo], 0) <> mrYes then Exit;
  for I := 0 to FItems.Count - 1 do
    TObject(FItems[I]).Free;
  FItems.Clear;
  RebuildList(-1);
  UpdateState(True);
  SetMsg('已清空列表');
end;

procedure TInvoiceForm.BtnUpClick(Sender: TObject);
var
  Idx: Integer;
  Tmp: Pointer;
begin
  Idx := FocusedItemIndex;
  if Idx <= 0 then
  begin
    SetMsg('请选中要上移的发票（已在首位则无需上移）');
    Exit;
  end;
  Tmp := FItems[Idx - 1];
  FItems[Idx - 1] := FItems[Idx];
  FItems[Idx] := Tmp;
  RebuildList(Idx - 1);
  UpdateState(True);
  SetMsg('已上移所选发票（打印顺序同步调整）');
end;

procedure TInvoiceForm.BtnDownClick(Sender: TObject);
var
  Idx: Integer;
  Tmp: Pointer;
begin
  Idx := FocusedItemIndex;
  if (Idx < 0) or (Idx >= FItems.Count - 1) then
  begin
    SetMsg('请选中要下移的发票（已在末位则无需下移）');
    Exit;
  end;
  Tmp := FItems[Idx + 1];
  FItems[Idx + 1] := FItems[Idx];
  FItems[Idx] := Tmp;
  RebuildList(Idx + 1);
  UpdateState(True);
  SetMsg('已下移所选发票（打印顺序同步调整）');
end;

procedure TInvoiceForm.RotateFocused(ADelta: Integer);
var
  Idx: Integer;
  Item: TInvoiceItem;
begin
  Idx := FocusedItemIndex;
  if Idx < 0 then
  begin
    SetMsg('请先在列表中选择要旋转的发票');
    Exit;
  end;
  Item := TInvoiceItem(FItems[Idx]);
  Item.Angle := ((Item.Angle + ADelta) mod 360 + 360) mod 360;
  RebuildList(Idx);
  UpdateState(True);
  if Item.Angle = 0 then
    SetMsg('已重置所选发票的方向')
  else
    SetMsg(Format('已将「%s」旋转到 %d°（逆时针）', [Item.Title, Item.Angle]));
end;

procedure TInvoiceForm.BtnRotLClick(Sender: TObject);
begin
  RotateFocused(90);
end;

procedure TInvoiceForm.BtnRotRClick(Sender: TObject);
begin
  RotateFocused(270);
end;

procedure TInvoiceForm.BtnRotResetClick(Sender: TObject);
var
  Idx: Integer;
  Item: TInvoiceItem;
begin
  Idx := FocusedItemIndex;
  if Idx < 0 then
  begin
    SetMsg('请先在列表中选择要重置旋转的发票');
    Exit;
  end;
  Item := TInvoiceItem(FItems[Idx]);
  Item.Angle := 0;
  RebuildList(Idx);
  UpdateState(True);
  SetMsg('已重置所选发票的旋转角度');
end;

procedure TInvoiceForm.BtnPrevClick(Sender: TObject);
begin
  if FPageIdx > 0 then
  begin
    Dec(FPageIdx);
    FPreviewDirty := True;
    UpdateNav;
    if FPreviewBox <> nil then FPreviewBox.Invalidate;
  end;
end;

procedure TInvoiceForm.BtnNextClick(Sender: TObject);
begin
  if FPageIdx < FPageCount - 1 then
  begin
    Inc(FPageIdx);
    FPreviewDirty := True;
    UpdateNav;
    if FPreviewBox <> nil then FPreviewBox.Invalidate;
  end;
end;

procedure TInvoiceForm.PreviewWheel(Sender: TObject; Shift: TShiftState;
  WheelDelta: Integer; MousePos: TPoint; var Handled: Boolean);
begin
  if FPageCount <= 1 then Exit;
  if WheelDelta > 0 then
  begin
    if FPageIdx > 0 then Dec(FPageIdx) else Exit;
  end
  else
  begin
    if FPageIdx < FPageCount - 1 then Inc(FPageIdx) else Exit;
  end;
  Handled := True;
  FPreviewDirty := True;
  UpdateNav;
  if FPreviewBox <> nil then FPreviewBox.Invalidate;
end;

procedure TInvoiceForm.PreviewPaint(Sender: TObject);
var
  Box: TPaintBox;
  C: TCanvas;
  AvailW, AvailH, PW, PH, PX, PY, TW, TH: Integer;
  Scale: Double;
  R: TRect;
  TxtHint: string;
begin
  if not (Sender is TPaintBox) then Exit;
  Box := TPaintBox(Sender);
  C := Box.Canvas;
  C.Brush.Style := bsSolid;
  C.Brush.Color := RGBToColor(233, 238, 245);
  C.Pen.Style := psClear;
  C.FillRect(Box.ClientRect);
  C.Brush.Style := bsClear;

  if (Length(FRefs) <= 0) or (FPageCount <= 0) then
  begin
    C.Font.Name := 'Microsoft YaHei UI';
    C.Font.Height := -14;
    C.Font.Color := RGBToColor(110, 122, 140);
    TxtHint := '请点击左侧「添加文件…」或「从归档库添加发票…」';
    TW := C.TextWidth(TxtHint);
    C.TextOut((Box.Width - TW) div 2, Box.Height div 2 - 12, TxtHint);
    TxtHint := '勾选多张发票后可选择合并打印、每页多张自动排版';
    TW := C.TextWidth(TxtHint);
    C.TextOut((Box.Width - TW) div 2, Box.Height div 2 + 14, TxtHint);
    Exit;
  end;

  if FPreviewDirty or (FPreviewBmp = nil) then
  begin
    FPreviewBmp.Free;
    FPreviewBmp := nil;
    FPreviewDirty := False;
    FPreviewBmp := InvComposePage(FItems, FRefs, FPageIdx, FMode, FPerPage, 150, False);
  end;
  if FPreviewBmp = nil then
  begin
    C.Font.Name := 'Microsoft YaHei UI';
    C.Font.Height := -13;
    C.Font.Color := UIAccent;
    TxtHint := '预览生成失败，请检查所选文件或重新添加。';
    C.TextOut((Box.Width - C.TextWidth(TxtHint)) div 2, Box.Height div 2, TxtHint);
    Exit;
  end;

  AvailW := Max(40, Box.Width - 32);
  AvailH := Max(40, Box.Height - 20);
  Scale := Min(AvailW / FPreviewBmp.Width, AvailH / FPreviewBmp.Height);
  PW := Max(1, Round(FPreviewBmp.Width * Scale));
  PH := Max(1, Round(FPreviewBmp.Height * Scale));
  PX := (Box.Width - PW) div 2;
  PY := (Box.Height - PH) div 2;
  R := Rect(PX, PY, PX + PW, PY + PH);

  { 柔和投影 + 白纸与细边框 }
  C.Brush.Style := bsSolid;
  C.Pen.Style := psClear;
  C.Brush.Color := RGBToColor(208, 216, 228);
  R.Offset(4, 5);
  C.FillRect(R);
  R.Offset(-4, -5);
  C.Brush.Color := clWhite;
  C.FillRect(R);
  C.Brush.Style := bsClear;
  C.StretchDraw(R, FPreviewBmp);
  C.Pen.Style := psSolid;
  C.Pen.Color := RGBToColor(196, 204, 216);
  C.Pen.Width := 1;
  C.Brush.Style := bsClear;
  C.Rectangle(R.Left - 1, R.Top - 1, R.Right + 1, R.Bottom + 1);
end;

procedure TInvoiceForm.FormKeyDown(Sender: TObject; var Key: Word;
  Shift: TShiftState);
begin
  if Key = VK_ESCAPE then
  begin
    Key := 0;
    ModalResult := mrCancel;
  end;
end;

procedure TInvoiceForm.DoPrint;
var
  Pg, CopyIdx, Pages, Copies: Integer;
  First: Boolean;
  ErrMsg: string;
begin
  Pages := FPageCount;
  if Pages <= 0 then
  begin
    SetMsg('请先添加并勾选要打印的发票');
    Exit;
  end;
  try
    if FPrinterCombo.Enabled and (FPrinterCombo.ItemIndex >= 0) and
       (FPrinterCombo.ItemIndex < Printer.Printers.Count) then
      Printer.PrinterIndex := FPrinterCombo.ItemIndex;
  except
    on E: Exception do
    begin
      SetMsg('选择打印机失败：' + E.Message);
      Exit;
    end;
  end;
  Copies := FSpinCopies.Value;
  if Copies < 1 then Copies := 1;
  if Copies > 99 then Copies := 99;
  ErrMsg := '';
  First := True;
  Cursor := crHourGlass;
  Screen.Cursor := crHourGlass;
  SetMsg(Format('正在发送打印：共 %d 页 × %d 份…', [Pages, Copies]));
  Application.ProcessMessages;
  try
    try
      Printer.Title := 'PageStraighten 发票 / 票据打印';
      Printer.BeginDoc;
      try
        for CopyIdx := 1 to Copies do
          for Pg := 0 to Pages - 1 do
          begin
            if not First then Printer.NewPage;
            First := False;
            InvDrawPageToCanvas(Printer.Canvas, Printer.PageWidth, Printer.PageHeight,
              Pg, Length(FRefs), FMode, FPerPage, FItems, FRefs, FRadGray.Checked);
            SetMsg(Format('正在打印：第 %d 页（第 %d/%d 份）…', [Pg + 1, CopyIdx, Copies]));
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
  finally
    Cursor := crDefault;
    Screen.Cursor := crDefault;
  end;
  if ErrMsg <> '' then
  begin
    SetMsg('打印失败：' + ErrMsg);
    ShowMessage('打印失败：' + ErrMsg);
  end
  else
  begin
    SetMsg(Format('已发送打印任务：%d 页 × %d 份', [Pages, Copies]));
    ShowMessage(Format('已发送打印任务：%d 页 × %d 份', [Pages, Copies]));
  end;
end;

procedure TInvoiceForm.DoSavePdf;
var
  Dlg: TSaveDialog;
  FileName, Err: string;
  Pg, OutPages: Integer;
  Bmp: TBitmap;
  Page: TScanPage;
  Doc: TScanDocument;
begin
  if (FPageCount <= 0) or (Length(FRefs) <= 0) then
  begin
    SetMsg('请先添加并勾选要导出 PDF 的发票');
    Exit;
  end;
  try
    if (FOutDir <> '') and not DirectoryExists(FOutDir) then
      ForceDirectories(FOutDir);
  except
  end;
  if (FOutDir = '') or not DirectoryExists(FOutDir) then
    FOutDir := IncludeTrailingPathDelimiter(ExtractFilePath(ParamStr(0)));
  Dlg := TSaveDialog.Create(Self);
  try
    Dlg.Title := '另存为合版 PDF';
    Dlg.Filter := 'PDF 文件 (*.pdf)|*.pdf';
    Dlg.DefaultExt := 'pdf';
    Dlg.Options := [ofOverwritePrompt, ofHideReadOnly];
    Dlg.FileName := IncludeTrailingPathDelimiter(FOutDir) + '发票打印_' +
      FormatDateTime('yyyymmdd_hhnnss', Now) + '.pdf';
    if not Dlg.Execute then Exit;
    FileName := Trim(Dlg.FileName);
  finally
    Dlg.Free;
  end;
  if FileName = '' then Exit;
  if ExtractFileExt(FileName) = '' then FileName := FileName + '.pdf';

  Doc := TScanDocument.Create;
  OutPages := 0;
  Err := '';
  Cursor := crHourGlass;
  Screen.Cursor := crHourGlass;
  try
    try
      SetMsg(Format('正在生成 PDF：共 %d 页（%d DPI）…', [FPageCount, InvDpiPdf]));
      Application.ProcessMessages;
      for Pg := 0 to FPageCount - 1 do
      begin
        Bmp := InvComposePage(FItems, FRefs, Pg, FMode, FPerPage, InvDpiPdf, FRadGray.Checked);
        if Bmp = nil then Continue;
        try
          Page := TScanPage.Create;
          Page.Image := InvBitmapToFpcImage(Bmp);
          Doc.AddPage(Page);
        finally
          Bmp.Free;
        end;
        Inc(OutPages);
        SetMsg(Format('正在生成 PDF：第 %d / %d 页…', [Pg + 1, FPageCount]));
        Application.ProcessMessages;
      end;
      if OutPages = 0 then
      begin
        Err := '没有可用于生成 PDF 的页面';
      end
      else if not SaveDocumentAsPdf(Doc, FileName, Err, InvDpiPdf) then
      begin
        if Err = '' then Err := '保存失败';
      end;
    except
      on E: Exception do
        Err := E.Message;
    end;
  finally
    Doc.Free;
    Cursor := crDefault;
    Screen.Cursor := crDefault;
  end;
  if Err <> '' then
  begin
    SetMsg('生成 PDF 失败：' + Err);
    ShowMessage('生成 PDF 失败：' + Err);
  end
  else
  begin
    SetMsg(Format('已另存为 PDF：%s（%d 页 A4）', [FileName, OutPages]));
    ShowMessage('已另存为 PDF：' + FileName + LineEnding +
      Format('共 %d 页（A4 纵向 200 DPI）', [OutPages]));
  end;
end;

procedure TInvoiceForm.DoArchiveSelected;
var
  I, Archived, Skipped, Failed, CheckedCount: Integer;
  Item: TInvoiceItem;
  Entry: TArchiveDoc;
  Err, FirstErr, Msg: string;
  Cur: TCursor;
begin
  if Trim(FRoot) = '' then
  begin
    SetMsg('未设置归档位置，无法归档发票');
    Exit;
  end;
  CheckedCount := 0;
  for I := 0 to FItems.Count - 1 do
    if TInvoiceItem(FItems[I]).Included then Inc(CheckedCount);
  if CheckedCount = 0 then
  begin
    SetMsg('请先勾选要归档的发票');
    Exit;
  end;
  Archived := 0;
  Skipped := 0;
  Failed := 0;
  FirstErr := '';
  Cur := Screen.Cursor;
  Screen.Cursor := crHourGlass;
  try
    try
      for I := 0 to FItems.Count - 1 do
      begin
        Item := TInvoiceItem(FItems[I]);
        if not Item.Included then Continue;
        if Item.FromArchive then
        begin
          Inc(Skipped);
          Continue;
        end;
        SetMsg(Format('正在归档发票（%d/%d）：%s…', [I + 1, FItems.Count, Item.Title]));
        Application.ProcessMessages;
        if AddArchiveDoc(FRoot, Item.Title, '发票', ExtractFileName(Item.Path),
          Item.Doc, Entry, Err) then
        begin
          Item.FromArchive := True;
          Item.ArchiveId := Entry.Id;
          Inc(Archived);
          FArchivedAny := True;
        end
        else
        begin
          Inc(Failed);
          if FirstErr = '' then FirstErr := Err;
        end;
      end;
    except
      on E: Exception do
      begin
        Inc(Failed);
        if FirstErr = '' then FirstErr := E.Message;
      end;
    end;
  finally
    Screen.Cursor := Cur;
  end;
  if FArchivedAny and (FRoot <> '') then
    FArchiveDocs := LoadArchiveDocs(FRoot);
  RebuildList(FList.ItemIndex);
  UpdateState(True);
  Msg := Format('发票归档完成：新归档 %d 份，已在归档库 %d 份，失败 %d 份',
    [Archived, Skipped, Failed]);
  if Failed > 0 then
    Msg := Msg + LineEnding + '首个错误：' + FirstErr;
  SetMsg(Msg);
  ShowMessage(Msg);
end;

procedure TInvoiceForm.BtnPrintClick(Sender: TObject);
begin
  DoPrint;
end;

procedure TInvoiceForm.BtnPdfClick(Sender: TObject);
begin
  DoSavePdf;
end;

procedure TInvoiceForm.BtnArchiveClick(Sender: TObject);
begin
  DoArchiveSelected;
end;

procedure TInvoiceForm.BtnCloseClick(Sender: TObject);
begin
  ModalResult := mrCancel;
end;

{ ==================== 对外入口 ==================== }

function ShowInvoiceTool(AOwner: TComponent; const AArchiveRoot, AOutputDir: string;
  const APreloadFiles: TStringArray): Boolean;
var
  F: TInvoiceForm;
  I: Integer;
  Err: string;
  Cur: TCursor;
begin
  Result := False;
  F := TInvoiceForm.CreateNew(AOwner);
  try
    F.Build(AOwner, AArchiveRoot, AOutputDir);
    if Length(APreloadFiles) > 0 then
    begin
      Cur := Screen.Cursor;
      Screen.Cursor := crHourGlass;
      try
        for I := 0 to High(APreloadFiles) do
        begin
          F.AddItemFile(APreloadFiles[I], False, '', True, Err);
          Application.ProcessMessages;
        end;
      finally
        Screen.Cursor := Cur;
      end;
    end;
    F.RebuildList(F.FItems.Count - 1);
    F.UpdateState;
    if Length(F.FRefs) > 0 then
      F.SetMsg(Format('已载入 %d 页发票；选择打印模式后可预览、打印或另存 PDF。',
        [Length(F.FRefs)]));
    F.ShowModal;
    Result := F.FArchivedAny;
  finally
    F.Free;
  end;
end;

function BuildInvoicePdf(const AFiles: TStringArray; AMode, APerPage: Integer;
  const AOutPdf: string; out AError: string): Boolean;
var
  Items: TList;
  Refs: TInvRefArray;
  I, J, Pg, Pages, OkCount: Integer;
  Item: TInvoiceItem;
  Doc: TScanDocument;
  PageIdx: TScanPage;
  Bmp: TBitmap;
  Err, FirstErr: string;
begin
  Result := False;
  AError := '';
  Items := TList.Create;
  try
    FirstErr := '';
    for I := 0 to High(AFiles) do
    begin
      Err := '';
      if not FileExists(AFiles[I]) then
        Err := '文件不存在：' + AFiles[I]
      else
      begin
        Item := TInvoiceItem.Create;
        try
          Item.Doc := TScanDocument.Create;
          if LoadDocument(AFiles[I], Item.Doc, Err) and (Item.Doc.PageCount > 0) then
          begin
            Item.Path := ExpandFileName(AFiles[I]);
            Item.Title := ChangeFileExt(ExtractFileName(Item.Path), '');
            Item.Angle := 0;
            Item.Included := True;
            Item.FromArchive := False;
            Items.Add(Item);
            Item := nil;
          end
          else if Err = '' then
            Err := '文件中没有可用页面';
        finally
          Item.Free;
        end;
      end;
      if (Err <> '') and (FirstErr = '') then
        FirstErr := Err;
    end;
    if Items.Count = 0 then
    begin
      AError := FirstErr;
      if AError = '' then AError := '没有可用的发票文件';
      Exit;
    end;
    SetLength(Refs, 0);
    for I := 0 to Items.Count - 1 do
    begin
      Item := TInvoiceItem(Items[I]);
      if Item.Doc = nil then Continue;
      for J := 0 to Item.Doc.PageCount - 1 do
      begin
        SetLength(Refs, Length(Refs) + 1);
        Refs[High(Refs)].ItemIdx := I;
        Refs[High(Refs)].PageIdx := J;
      end;
    end;
    Pages := InvPages(Length(Refs), AMode, APerPage);
    if Pages <= 0 then
    begin
      AError := '没有可排版的发票页面';
      Exit;
    end;
    Doc := TScanDocument.Create;
    try
      try
        OkCount := 0;
        for Pg := 0 to Pages - 1 do
        begin
          Bmp := InvComposePage(Items, Refs, Pg, AMode, APerPage, InvDpiPdf, False);
          if Bmp = nil then Continue;
          try
            PageIdx := TScanPage.Create;
            PageIdx.Image := InvBitmapToFpcImage(Bmp);
            Doc.AddPage(PageIdx);
            Inc(OkCount);
          finally
            Bmp.Free;
          end;
        end;
        if OkCount = 0 then
          AError := '版面合成失败'
        else if not SaveDocumentAsPdf(Doc, AOutPdf, Err, InvDpiPdf) then
        begin
          if Err = '' then Err := 'PDF 保存失败';
          AError := Err;
        end
        else
        begin
          if FirstErr <> '' then AError := FirstErr;
          Result := True;
        end;
      except
        on E: Exception do
          AError := E.Message;
      end;
    finally
      Doc.Free;
    end;
  finally
    for I := 0 to Items.Count - 1 do
      TObject(Items[I]).Free;
    Items.Free;
  end;
end;

end.
