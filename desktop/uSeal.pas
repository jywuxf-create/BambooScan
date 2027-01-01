unit uSeal;

{$mode objfpc}{$H+}

{ 公章 / 骑缝章 / 手工签字：
  - 参考 PDFQFZ（PDF 加盖骑缝章小工具）：导入印章图片，设置印章尺寸(mm)、旋转、不透明度、
    白色背景自动透明、随机参数、每页公章范围（全都不加/所有页/首页不加/尾页不加/自定义页码）、
    骑缝章（不加/全部页/单页奇数页/双页偶数页/自定义页码）与位置（上/下/左/右 + 百分比）、
    最大分割数，右侧页面预览可单击定位，应用后直接写入文档页面图像，可继续保存 PDF / 归档；
  - 「手工签字」与盖章同样实现：可导入手写签字图片，或在「手写签名」签名板上用鼠标手写，
    再按相同参数（尺寸、旋转、不透明度、页面范围、预览单击定位）盖到文档页面上。 }

interface


uses
  Classes, SysUtils, Controls, Forms, ExtCtrls, StdCtrls, fpimage, uPageModel,
  uFlatButton, uSealCore;

type
  TStampKind = uSealCore.TStampKind;
  TSealPageMode = uSealCore.TSealPageMode;
  TSealRideMode = uSealCore.TSealRideMode;
  TSealEdge = uSealCore.TSealEdge;
  TStampOptions = uSealCore.TStampOptions;
  TStampApplyAction = uSealCore.TStampApplyAction;
  TSealPixel = uSealCore.TSealPixel;
  TStampRaster = uSealCore.TStampRaster;
  TStampGetPageImage = uSealCore.TStampGetPageImage;

{ 在签字栅格下方合成日期文字（颜色取自签字笔迹），返回新栅格（由调用方释放）；
  日期为空或栅格无效时返回 nil }
function ComposeSignatureDate(AMaster: TStampRaster;
  const ADateText: string): TStampRaster;

{ 弹出「加盖公章（PDFQFZ 骑缝章）」或「手工签字」窗口。
  APageCount/APageIndex 为文档页数与起始预览页（0 起），AGetPage 用于取任意页图像。
  点击应用到文档 / 应用并导出 PDF 时返回 True 并给出选项与动作；取消返回 False。 }
function ShowStampDialog(AOwner: TComponent; AKind: TStampKind;
  APageCount, APageIndex: Integer; AGetPage: TStampGetPageImage;
  out AOptions: TStampOptions; out AAction: TStampApplyAction;
  AHasPos: Boolean = False; AInitX: Double = 0; AInitY: Double = 0): Boolean;

{ 弹出「手写签名板」，确认后返回保存的透明底 PNG 路径 }
function RunSignaturePad(AOwner: TComponent; out AFileName: string): Boolean;

implementation

uses
  Math, Graphics, IntfGraphics, Dialogs, IniFiles, LCLType, StrUtils,
  uLoaders, uExporter, uDocEdit;

{ 统一风格的对话框扁平按钮 }
function DialogBtn(AOwner: TComponent; AParent: TWinControl;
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

function DotFS: TFormatSettings;
begin
  Result := DefaultFormatSettings;
  Result.DecimalSeparator := '.';
  Result.ThousandSeparator := #0;
end;

function FloatToDotStr(AValue: Double): string;
begin
  Result := FloatToStrF(AValue, ffGeneral, 8, 0, DotFS);
end;

function TryParseFloatDot(const S: string; out AValue: Double): Boolean;
var
  T: string;
begin
  T := StringReplace(Trim(S), ',', '.', [rfReplaceAll]);
  Result := TryStrToFloat(T, AValue, DotFS);
end;

function ParseFloatDef(const S: string; ADef: Double): Double;
begin
  if not TryParseFloatDot(S, Result) then Result := ADef;
end;

function StrippedPath(const S: string): string;
begin
  Result := Trim(S);
end;

function ExeDirPath: string;
begin
  Result := IncludeTrailingPathDelimiter(ExtractFilePath(ParamStr(0)));
end;

{ ---------- 默认参数 ---------- }

{ ---------- 位图转换 ---------- }

function RasterImageToBitmap(AImage: TFPCustomImage): TBitmap;
var
  Intf: TLazIntfImage;
  X, Y: Integer;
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

function BitmapToRasterImage(ABmp: TBitmap): TFPMemoryImage;
var
  Intf: TLazIntfImage;
  X, Y: Integer;
begin
  Result := TFPMemoryImage.Create(ABmp.Width, ABmp.Height);
  Intf := ABmp.CreateIntfImage;
  try
    for Y := 0 to ABmp.Height - 1 do
      for X := 0 to ABmp.Width - 1 do
        Result.Colors[X, Y] := Intf.Colors[X, Y];
  finally
    Intf.Free;
  end;
end;

function ComposeSignatureDate(AMaster: TStampRaster;
  const ADateText: string): TStampRaster;
begin
  Result := ComposeSignatureDateCore(AMaster, ADateText);
end;

{ ========== 手写签名板 ========== }

type
  TSignPadForm = class(TForm)
  private
    FPaint: TPaintBox;
    FCmbColor, FCmbWidth: TComboBox;
    FLblTip: TLabel;
    FStrokes: array of array of TPoint;
    FCur: Integer;
    FOutFile: string;
    function PenColorIdx: Integer;
    function PenWidthPx: Integer;
    procedure DoPaint(Sender: TObject);
    procedure DoMouseDown(Sender: TObject; Button: TMouseButton;
      Shift: TShiftState; X, Y: Integer);
    procedure DoMouseMove(Sender: TObject; Shift: TShiftState; X, Y: Integer);
    procedure DoMouseUp(Sender: TObject; Button: TMouseButton;
      Shift: TShiftState; X, Y: Integer);
    procedure UndoClick(Sender: TObject);
    procedure ClearClick(Sender: TObject);
    procedure OkClick(Sender: TObject);
  public
    constructor Create(AOwner: TComponent); override;
    property OutFile: string read FOutFile;
  end;

constructor TSignPadForm.Create(AOwner: TComponent);
var
  L: TLabel;
  B: TFlatButton;
begin
  inherited CreateNew(AOwner);
  Caption := '手写签名板';
  BorderStyle := bsDialog;
  Position := poOwnerFormCenter;
  ClientWidth := 760;
  ClientHeight := 450;
  Font.Name := 'Microsoft YaHei UI';
  Font.Height := -13;

  L := TLabel.Create(Self);
  L.Parent := Self;
  L.SetBounds(16, 14, 728, 20);
  L.Caption := '请在下方白色区域按住鼠标左键手写签名，签好后点「使用此签名」';

  FPaint := TPaintBox.Create(Self);
  FPaint.Parent := Self;
  FPaint.SetBounds(16, 42, 728, 320);
  FPaint.OnPaint := @DoPaint;
  FPaint.OnMouseDown := @DoMouseDown;
  FPaint.OnMouseMove := @DoMouseMove;
  FPaint.OnMouseUp := @DoMouseUp;

  L := TLabel.Create(Self);
  L.Parent := Self;
  L.SetBounds(16, 380, 48, 18);
  L.Caption := '颜色';

  FCmbColor := TComboBox.Create(Self);
  FCmbColor.Parent := Self;
  FCmbColor.Style := csDropDownList;
  FCmbColor.SetBounds(68, 376, 90, 26);
  FCmbColor.Items.Add('黑色');
  FCmbColor.Items.Add('蓝色');
  FCmbColor.ItemIndex := 0;
  FCmbColor.OnChange := nil;

  L := TLabel.Create(Self);
  L.Parent := Self;
  L.SetBounds(176, 380, 48, 18);
  L.Caption := '笔迹粗细';

  FCmbWidth := TComboBox.Create(Self);
  FCmbWidth.Parent := Self;
  FCmbWidth.Style := csDropDownList;
  FCmbWidth.SetBounds(236, 376, 90, 26);
  FCmbWidth.Items.Add('细');
  FCmbWidth.Items.Add('中');
  FCmbWidth.Items.Add('粗');
  FCmbWidth.ItemIndex := 1;

  FLblTip := TLabel.Create(Self);
  FLblTip.Parent := Self;
  FLblTip.SetBounds(344, 380, 400, 18);
  FLblTip.Font.Color := RGBToColor(110, 118, 132);
  FLblTip.Caption := '支持多次落笔；可用「撤销一笔」或「清空」重写';

  B := DialogBtn(Self, Self, 16, 408, 96, 30, '撤销一笔');
  B.OnClick := @UndoClick;

  B := DialogBtn(Self, Self, 120, 408, 84, 30, '清空');
  B.OnClick := @ClearClick;

  B := DialogBtn(Self, Self, 544, 408, 96, 30, '取消');
  B.Cancel := True;
  B.ModalResult := mrCancel;

  B := DialogBtn(Self, Self, 650, 408, 94, 30, '使用此签名', True);
  B.Default := True;
  B.OnClick := @OkClick;

  FCur := -1;
end;

function TSignPadForm.PenColorIdx: Integer;
begin
  Result := Max(0, FCmbColor.ItemIndex);
end;

function TSignPadForm.PenWidthPx: Integer;
begin
  case Max(0, FCmbWidth.ItemIndex) of
    0: Result := 2;
    1: Result := 4;
  else
    Result := 7;
  end;
end;

procedure TSignPadForm.DoPaint(Sender: TObject);
var
  C: TCanvas;
  I: Integer;
  Col: TColor;
  W: Integer;
begin
  C := FPaint.Canvas;
  C.Brush.Style := bsSolid;
  C.Brush.Color := clWhite;
  C.FillRect(FPaint.ClientRect);
  if PenColorIdx = 1 then Col := RGBToColor(20, 60, 180) else Col := clBlack;
  W := PenWidthPx;
  C.Pen.Style := psSolid;
  C.Pen.Mode := pmCopy;
  C.Pen.Color := Col;
  C.Pen.Width := W;
  C.Pen.JoinStyle := pjsRound;
  for I := 0 to High(FStrokes) do
  begin
    if Length(FStrokes[I]) = 0 then Continue;
    if Length(FStrokes[I]) = 1 then
    begin
      C.Brush.Style := bsSolid;
      C.Brush.Color := Col;
      C.Pen.Style := psClear;
      C.Ellipse(FStrokes[I][0].X - W div 2, FStrokes[I][0].Y - W div 2,
        FStrokes[I][0].X + W div 2 + 1, FStrokes[I][0].Y + W div 2 + 1);
      C.Pen.Style := psSolid;
      C.Brush.Style := bsClear;
    end
    else
      C.Polyline(FStrokes[I]);
  end;
  C.Pen.Style := psSolid;
  C.Pen.Width := 1;
  C.Pen.Color := RGBToColor(180, 190, 205);
  C.Brush.Style := bsClear;
  C.Rectangle(0, 0, FPaint.ClientWidth, FPaint.ClientHeight);
end;

procedure TSignPadForm.DoMouseDown(Sender: TObject; Button: TMouseButton;
  Shift: TShiftState; X, Y: Integer);
var
  N: Integer;
begin
  if Button <> mbLeft then Exit;
  N := Length(FStrokes);
  SetLength(FStrokes, N + 1);
  SetLength(FStrokes[N], 1);
  FStrokes[N][0] := Point(X, Y);
  FCur := N;
  FPaint.Invalidate;
end;

procedure TSignPadForm.DoMouseMove(Sender: TObject; Shift: TShiftState;
  X, Y: Integer);
var
  N: Integer;
begin
  if (FCur < 0) or (FCur > High(FStrokes)) then Exit;
  if not (ssLeft in Shift) then Exit;
  N := Length(FStrokes[FCur]);
  if (N > 0) and (Abs(FStrokes[FCur][N - 1].X - X) < 1) and
     (Abs(FStrokes[FCur][N - 1].Y - Y) < 1) then Exit;
  SetLength(FStrokes[FCur], N + 1);
  FStrokes[FCur][N] := Point(X, Y);
  FPaint.Invalidate;
end;

procedure TSignPadForm.DoMouseUp(Sender: TObject; Button: TMouseButton;
  Shift: TShiftState; X, Y: Integer);
begin
  if Button = mbLeft then FCur := -1;
end;

procedure TSignPadForm.UndoClick(Sender: TObject);
begin
  if Length(FStrokes) > 0 then
    SetLength(FStrokes, Length(FStrokes) - 1);
  FCur := -1;
  FPaint.Invalidate;
end;

procedure TSignPadForm.ClearClick(Sender: TObject);
begin
  SetLength(FStrokes, 0);
  FCur := -1;
  FPaint.Invalidate;
end;

procedure TSignPadForm.OkClick(Sender: TObject);
var
  Bmp: TBitmap;
  Img: TFPMemoryImage;
  W, H, I, J, PW, K: Integer;
  ScaledPts: array of TPoint;
  Col: TColor;
  Err, Dir: string;
begin
  if Length(FStrokes) = 0 then
  begin
    ShowMessage('请先在白色区域手写签名');
    Exit;
  end;
  W := FPaint.ClientWidth;
  H := FPaint.ClientHeight;
  if (W < 10) or (H < 10) then
  begin
    ShowMessage('签名区域尺寸无效');
    Exit;
  end;
  Bmp := TBitmap.Create;
  try
    Bmp.SetSize(W * 2, H * 2);
    Bmp.Canvas.Brush.Style := bsSolid;
    Bmp.Canvas.Brush.Color := clWhite;
    Bmp.Canvas.FillRect(Rect(0, 0, W * 2, H * 2));
    if PenColorIdx = 1 then Col := RGBToColor(20, 60, 180) else Col := clBlack;
    PW := PenWidthPx * 2;
    Bmp.Canvas.Pen.Style := psSolid;
    Bmp.Canvas.Pen.Mode := pmCopy;
    Bmp.Canvas.Pen.Color := Col;
    Bmp.Canvas.Pen.Width := PW;
    Bmp.Canvas.Pen.JoinStyle := pjsRound;
    for I := 0 to High(FStrokes) do
    begin
      if Length(FStrokes[I]) = 0 then Continue;
      SetLength(ScaledPts, Length(FStrokes[I]));
      for J := 0 to High(FStrokes[I]) do
      begin
        ScaledPts[J].X := FStrokes[I][J].X * 2;
        ScaledPts[J].Y := FStrokes[I][J].Y * 2;
      end;
      if Length(ScaledPts) = 1 then
      begin
        Bmp.Canvas.Brush.Style := bsSolid;
        Bmp.Canvas.Brush.Color := Col;
        Bmp.Canvas.Pen.Style := psClear;
        K := PW div 2 + 1;
        Bmp.Canvas.Ellipse(ScaledPts[0].X - K, ScaledPts[0].Y - K,
          ScaledPts[0].X + K, ScaledPts[0].Y + K);
        Bmp.Canvas.Pen.Style := psSolid;
        Bmp.Canvas.Brush.Style := bsClear;
      end
      else
        Bmp.Canvas.Polyline(ScaledPts);
    end;
    Img := BitmapToRasterImage(Bmp);
    try
      Dir := ExeDirPath + 'signatures';
      ForceDirectories(Dir);
      FOutFile := IncludeTrailingPathDelimiter(Dir) + 'sign_' +
        FormatDateTime('yyyymmdd_hhnnss_zzz', Now) + '.png';
      if not SaveImageAsFile(Img, FOutFile, Err) then
      begin
        ShowMessage('保存手写签名失败：' + Err);
        Exit;
      end;
    finally
      Img.Free;
    end;
  finally
    Bmp.Free;
  end;
  ModalResult := mrOk;
end;

function RunSignaturePad(AOwner: TComponent; out AFileName: string): Boolean;
var
  F: TSignPadForm;
begin
  Result := False;
  AFileName := '';
  F := TSignPadForm.Create(AOwner);
  try
    if F.ShowModal = mrOk then
    begin
      AFileName := F.OutFile;
      Result := AFileName <> '';
    end;
  finally
    F.Free;
  end;
end;

{ ========== 已保存印章库 ========== }

type
  TSealLibEntry = record
    Name: string;
    FileName: string;
  end;
  TSealLibEntries = array of TSealLibEntry;

function SealLibDir: string;
begin
  Result := IncludeTrailingPathDelimiter(ExeDirPath + 'stamps');
end;

function SealLibIniPath: string;
begin
  Result := SealLibDir + 'seals.ini';
end;

procedure LoadSealLibEntries(out AList: TSealLibEntries);
var
  Ini: TIniFile;
  N, I: Integer;
  Nm, Fn: string;
begin
  SetLength(AList, 0);
  if not FileExists(SealLibIniPath) then Exit;
  Ini := TIniFile.Create(SealLibIniPath);
  try
    N := ClampInt(Ini.ReadInteger('seals', 'Count', 0), 0, 500);
    for I := 0 to N - 1 do
    begin
      Nm := Trim(Ini.ReadString('seals', 'Name' + IntToStr(I), ''));
      Fn := Trim(Ini.ReadString('seals', 'File' + IntToStr(I), ''));
      if (Nm <> '') and (Fn <> '') then
      begin
        SetLength(AList, Length(AList) + 1);
        AList[High(AList)].Name := Nm;
        AList[High(AList)].FileName := Fn;
      end;
    end;
  finally
    Ini.Free;
  end;
end;

procedure SaveSealLibEntries(const AList: TSealLibEntries);
var
  Ini: TIniFile;
  I: Integer;
begin
  ForceDirectories(SealLibDir);
  Ini := TIniFile.Create(SealLibIniPath);
  try
    Ini.EraseSection('seals');
    Ini.WriteInteger('seals', 'Count', Length(AList));
    for I := 0 to High(AList) do
    begin
      Ini.WriteString('seals', 'Name' + IntToStr(I), AList[I].Name);
      Ini.WriteString('seals', 'File' + IntToStr(I), AList[I].FileName);
    end;
  finally
    Ini.Free;
  end;
end;

function SealLibEntryPath(const AEntry: TSealLibEntry): string;
begin
  if ExtractFileDir(AEntry.FileName) <> '' then
    Result := AEntry.FileName
  else
    Result := SealLibDir + AEntry.FileName;
end;

function CopyFileBytes(const ASrc, ADst: string): Boolean;
var
  FS, FD: TFileStream;
begin
  Result := False;
  if not FileExists(ASrc) then Exit;
  try
    FS := TFileStream.Create(ASrc, fmOpenRead or fmShareDenyNone);
    try
      FD := TFileStream.Create(ADst, fmCreate);
      try
        FD.CopyFrom(FS, 0);
        Result := True;
      finally
        FD.Free;
      end;
    finally
      FS.Free;
    end;
  except
    Result := False;
  end;
end;

{ ========== 公章 / 手工签字对话框 ========== }

type
  TStampForm = class(TForm)
  private
    FKind: TStampKind;
    FPageCount, FPageIndex: Integer;
    FPageW, FPageH: Integer;
    FGetPage: TStampGetPageImage;
    FMaster: TStampRaster;
    FMasterPath, FMasterLoadedPath, FMasterErr: string;
    FMasterLoadedWhite: Boolean;
    FMasterLoadedDate: string;
    FPreviewBmp: TBitmap;
    FCenterX, FCenterY: Double;
    FAction: TStampApplyAction;
    FOptions: TStampOptions;
    { 控件 }
    FEdtImage, FEdtSize, FEdtRot, FEdtOpacity, FEdtRidePct, FEdtMaxSplit,
      FEdtPages, FEdtSignDate, FEdtPosX, FEdtPosY: TEdit;
    FChkWhite, FChkRandom, FChkSignDate: TCheckBox;
    FCmbPage, FCmbRide, FCmbEdge, FCmbSeal: TComboBox;
    FLblPos, FLblPageInfo, FLblHint, FLblFileName, FLblRidePctPct: TLabel;
    FPaint: TPaintBox;
    FPrevPanel: TPanel;
    FGrpRide: TGroupBox;
    FBtnPrev, FBtnNext, FBtnSealRename, FBtnSealDelete: TFlatButton;
    FPreviewRect: TRect;
    FSealEntries: TSealLibEntries;
    FUpdatingSeal: Boolean;
    procedure BuildUI;
    procedure LoadConfig;
    procedure SaveConfig;
    procedure RefreshSealCombo(ASelect: Integer);
    procedure UpdateSealButtonState;
    procedure SealComboChange(Sender: TObject);
    procedure SaveSealClick(Sender: TObject);
    procedure RenameSealClick(Sender: TObject);
    procedure DeleteSealClick(Sender: TObject);
    function SaveSealToLibrary(const AName, ASourcePath: string): Boolean;
    procedure MaybeSaveSealToLibrary(const ASourcePath, ADefaultName: string);
    function StampNoun: string;
    function PosNoun: string;
    function SyncMaster(AShowError: Boolean): Boolean;
    procedure SetMasterPath(const APath: string);
    procedure UpdatePosLabel;
    procedure UpdateHint(const S: string; AError: Boolean = False);
    procedure PagePosHint;
    procedure RefreshPreview;
    procedure PaintBoxPaint(Sender: TObject);
    procedure PaintBoxMouseDown(Sender: TObject; Button: TMouseButton;
      Shift: TShiftState; X, Y: Integer);
    procedure ParamChanged(Sender: TObject);
    procedure ImageOptionChanged(Sender: TObject);
    procedure PagePrevClick(Sender: TObject);
    procedure PageNextClick(Sender: TObject);
    procedure ImportClick(Sender: TObject);
    procedure GenerateClick(Sender: TObject);
    procedure PadClick(Sender: TObject);
    procedure PresetClick(Sender: TObject);
    procedure PosApplyClick(Sender: TObject);
    procedure ApplyClick(Sender: TObject);
    procedure ExportClick(Sender: TObject);
    procedure BuildOptionsLoose(out AOpts: TStampOptions);
    function ReadStrict(out AOpts: TStampOptions; out AErr: string): Boolean;
  public
    constructor Create(AOwner: TComponent); override;
  end;

constructor TStampForm.Create(AOwner: TComponent);
begin
  inherited CreateNew(AOwner);
end;

function TStampForm.StampNoun: string;
begin
  if FKind = skSeal then Result := '公章' else Result := '签字';
end;

function TStampForm.PosNoun: string;
begin
  if FKind = skSeal then Result := '公章位置' else Result := '签字位置';
end;

function StampIniPathName: string;
begin
  Result := ExeDirPath + 'seal.ini';
end;

procedure TStampForm.BuildUI;
var
  L: TLabel;
  G: TGroupBox;
  B: TFlatButton;
  I, DY: Integer;
  Caps: array[0..4] of string;
  XArr: array[0..4] of Integer;
begin
  BorderStyle := bsDialog;
  Position := poOwnerFormCenter;
  ClientWidth := 1014;
  if FKind = skSeal then DY := 38 else DY := 0;
  ClientHeight := 656 + DY;
  Font.Name := 'Microsoft YaHei UI';
  Font.Height := -13;
  if FKind = skSeal then
    Caption := '加盖公章（PDFQFZ 风格：公章 / 骑缝章）'
  else
    Caption := '手工签字（手写签名 / 导入签字图片）';

  { 第一行：图片文件 }
  FLblFileName := TLabel.Create(Self);
  FLblFileName.Parent := Self;
  FLblFileName.SetBounds(16, 16, 84, 18);
  if FKind = skSeal then FLblFileName.Caption := '印章图片' else FLblFileName.Caption := '签字图片';

  FEdtImage := TEdit.Create(Self);
  FEdtImage.Parent := Self;
  FEdtImage.SetBounds(96, 12, 260, 26);
  FEdtImage.ReadOnly := True;
  FEdtImage.Color := RGBToColor(247, 248, 250);

  B := DialogBtn(Self, Self, 362, 11, 90, 28, '导入图片…');
  B.OnClick := @ImportClick;

  if FKind = skSeal then
  begin
    B := DialogBtn(Self, Self, 460, 11, 108, 28, '生成文字印章…');
    B.OnClick := @GenerateClick;
  end
  else
  begin
    B := DialogBtn(Self, Self, 460, 11, 108, 28, '手写签名…');
    B.OnClick := @PadClick;
  end;

  { 第二行（仅公章）：已保存印章库——多个已导入 / 生成的印章可命名保存并下拉选用 }
  if FKind = skSeal then
  begin
    L := TLabel.Create(Self);
    L.Parent := Self;
    L.SetBounds(16, 49, 80, 18);
    L.Caption := '已保存印章';

    FCmbSeal := TComboBox.Create(Self);
    FCmbSeal.Parent := Self;
    FCmbSeal.Style := csDropDownList;
    FCmbSeal.SetBounds(96, 45, 190, 26);
    FCmbSeal.OnChange := @SealComboChange;

    B := DialogBtn(Self, Self, 292, 44, 100, 28, '保存到印章库…');
    B.OnClick := @SaveSealClick;

    FBtnSealRename := DialogBtn(Self, Self, 398, 44, 72, 28, '重命名…');
    FBtnSealRename.OnClick := @RenameSealClick;

    FBtnSealDelete := DialogBtn(Self, Self, 476, 44, 56, 28, '删除', False, True);
    FBtnSealDelete.OnClick := @DeleteSealClick;
  end;

  { 复选框行 }
  FChkWhite := TCheckBox.Create(Self);
  FChkWhite.Parent := Self;
  FChkWhite.SetBounds(102, 48 + DY, 150, 22);
  FChkWhite.Caption := '白色背景自动透明';
  FChkWhite.OnClick := @ImageOptionChanged;

  FChkRandom := TCheckBox.Create(Self);
  FChkRandom.Parent := Self;
  FChkRandom.SetBounds(262, 48 + DY, 250, 22);
  FChkRandom.Caption := '随机参数（每页位置 ±2%、角度 ±2°）';
  FChkRandom.OnClick := @ParamChanged;

  L := TLabel.Create(Self);
  L.Parent := Self;
  L.SetBounds(102, 70 + DY, 468, 18);
  L.Font.Color := RGBToColor(110, 118, 132);
  if FKind = skSeal then
    L.Caption := '建议用透明底 PNG；白底图可勾选「白色背景自动透明」自动去底'
  else
    L.Caption := '可导入手写签字图片，或点「手写签名…」用鼠标现场手写';

  { 参数组 }
  G := TGroupBox.Create(Self);
  G.Parent := Self;
  G.SetBounds(12, 96 + DY, 552, 92);
  if FKind = skSeal then G.Caption := '印章参数' else G.Caption := '签字参数';

  L := TLabel.Create(G);
  L.Parent := G;
  L.SetBounds(14, 6, 70, 18);
  if FKind = skSeal then L.Caption := '印章尺寸' else L.Caption := '签字尺寸';

  FEdtSize := TEdit.Create(G);
  FEdtSize.Parent := G;
  FEdtSize.SetBounds(86, 2, 52, 26);
  FEdtSize.OnChange := @ParamChanged;

  L := TLabel.Create(G);
  L.Parent := G;
  L.SetBounds(142, 6, 26, 18);
  L.Caption := 'mm';

  L := TLabel.Create(G);
  L.Parent := G;
  L.SetBounds(184, 6, 54, 18);
  L.Caption := '旋转角度';

  FEdtRot := TEdit.Create(G);
  FEdtRot.Parent := G;
  FEdtRot.SetBounds(242, 2, 48, 26);
  FEdtRot.OnChange := @ParamChanged;

  L := TLabel.Create(G);
  L.Parent := G;
  L.SetBounds(294, 6, 18, 18);
  L.Caption := '°';

  L := TLabel.Create(G);
  L.Parent := G;
  L.SetBounds(328, 6, 66, 18);
  L.Caption := '不透明度';

  FEdtOpacity := TEdit.Create(G);
  FEdtOpacity.Parent := G;
  FEdtOpacity.SetBounds(400, 2, 48, 26);
  FEdtOpacity.OnChange := @ParamChanged;

  L := TLabel.Create(G);
  L.Parent := G;
  L.SetBounds(452, 6, 20, 18);
  L.Caption := '%';

  L := TLabel.Create(G);
  L.Parent := G;
  L.SetBounds(14, 40, 76, 18);
  L.Caption := '自定义页码';

  FEdtPages := TEdit.Create(G);
  FEdtPages.Parent := G;
  FEdtPages.SetBounds(96, 36, 190, 26);
  FEdtPages.OnChange := @ParamChanged;

  L := TLabel.Create(G);
  L.Parent := G;
  L.SetBounds(296, 40, 246, 18);
  L.Font.Color := RGBToColor(110, 118, 132);
  L.Caption := '如 1,3-5（供自定义页码使用）';

  { 每页公章 / 签字范围组 }
  G := TGroupBox.Create(Self);
  G.Parent := Self;
  G.SetBounds(12, 196 + DY, 552, 164);
  if FKind = skSeal then G.Caption := '每页公章' else G.Caption := '签字页范围与位置';

  L := TLabel.Create(G);
  L.Parent := G;
  L.SetBounds(14, 8, 84, 18);
  if FKind = skSeal then L.Caption := '公章范围' else L.Caption := '签字页范围';

  FCmbPage := TComboBox.Create(G);
  FCmbPage.Parent := G;
  FCmbPage.Style := csDropDownList;
  FCmbPage.SetBounds(104, 4, 236, 26);
  if FKind = skSeal then
  begin
    FCmbPage.Items.Add('全都不加公章');
    FCmbPage.Items.Add('所有页加公章');
    FCmbPage.Items.Add('首页不加公章');
    FCmbPage.Items.Add('尾页不加公章');
    FCmbPage.Items.Add('自定义页码加公章');
  end
  else
  begin
    FCmbPage.Items.Add('仅最后一页（推荐签字）');
    FCmbPage.Items.Add('仅第一页');
    FCmbPage.Items.Add('所有页');
    FCmbPage.Items.Add('自定义页码');
  end;
  FCmbPage.OnChange := @ParamChanged;

  L := TLabel.Create(G);
  L.Parent := G;
  L.SetBounds(14, 36, 84, 18);
  L.Caption := PosNoun;

  L := TLabel.Create(G);
  L.Parent := G;
  L.SetBounds(104, 36, 32, 18);
  L.Caption := '横向';

  FEdtPosX := TEdit.Create(G);
  FEdtPosX.Parent := G;
  FEdtPosX.SetBounds(140, 32, 48, 26);

  L := TLabel.Create(G);
  L.Parent := G;
  L.SetBounds(190, 36, 16, 18);
  L.Caption := '%';

  L := TLabel.Create(G);
  L.Parent := G;
  L.SetBounds(212, 36, 32, 18);
  L.Caption := '纵向';

  FEdtPosY := TEdit.Create(G);
  FEdtPosY.Parent := G;
  FEdtPosY.SetBounds(248, 32, 48, 26);

  L := TLabel.Create(G);
  L.Parent := G;
  L.SetBounds(298, 36, 16, 18);
  L.Caption := '%';

  B := DialogBtn(G, G, 322, 32, 60, 28, '定位');
  B.OnClick := @PosApplyClick;

  L := TLabel.Create(G);
  L.Parent := G;
  L.SetBounds(390, 36, 152, 18);
  L.Font.Color := RGBToColor(110, 118, 132);
  L.Caption := '输入 0~100 后点定位';

  FLblPos := TLabel.Create(G);
  FLblPos.Parent := G;
  FLblPos.SetBounds(104, 85, 436, 55);
  FLblPos.AutoSize := False;
  FLblPos.WordWrap := True;
  FLblPos.Font.Color := RGBToColor(28, 110, 70);

  Caps[0] := '右下'; Caps[1] := '左下'; Caps[2] := '右上'; Caps[3] := '左上'; Caps[4] := '居中';
  XArr[0] := 104; XArr[1] := 172; XArr[2] := 240; XArr[3] := 308; XArr[4] := 376;
  for I := 0 to 4 do
  begin
    B := DialogBtn(G, G, XArr[I], 62, 62, 21, Caps[I]);
    B.Tag := I;
    B.OnClick := @PresetClick;
  end;

  { 骑缝章组（仅公章）或提示组（签字） }
  if FKind = skSeal then
  begin
    FGrpRide := TGroupBox.Create(Self);
    FGrpRide.Parent := Self;
    FGrpRide.SetBounds(12, 368 + DY, 552, 118);
    FGrpRide.Caption := '骑缝章（跨页分割）';

    L := TLabel.Create(FGrpRide);
    L.Parent := FGrpRide;
    L.SetBounds(14, 8, 70, 18);
    L.Caption := '骑缝类型';

    FCmbRide := TComboBox.Create(FGrpRide);
    FCmbRide.Parent := FGrpRide;
    FCmbRide.Style := csDropDownList;
    FCmbRide.SetBounds(88, 4, 232, 26);
    FCmbRide.Items.Add('不加骑缝章');
    FCmbRide.Items.Add('加盖骑缝章（全部页）');
    FCmbRide.Items.Add('单页骑缝章（奇数页）');
    FCmbRide.Items.Add('双页骑缝章（偶数页）');
    FCmbRide.Items.Add('自定义页码骑缝章');
    FCmbRide.OnChange := @ParamChanged;

    L := TLabel.Create(FGrpRide);
    L.Parent := FGrpRide;
    L.SetBounds(336, 8, 32, 18);
    L.Caption := '位置';

    FCmbEdge := TComboBox.Create(FGrpRide);
    FCmbEdge.Parent := FGrpRide;
    FCmbEdge.Style := csDropDownList;
    FCmbEdge.SetBounds(374, 4, 60, 26);
    FCmbEdge.Items.Add('上');
    FCmbEdge.Items.Add('下');
    FCmbEdge.Items.Add('左');
    FCmbEdge.Items.Add('右');
    FCmbEdge.OnChange := @ParamChanged;

    L := TLabel.Create(FGrpRide);
    L.Parent := FGrpRide;
    L.SetBounds(14, 42, 80, 18);
    L.Caption := '位置百分比';

    FEdtRidePct := TEdit.Create(FGrpRide);
    FEdtRidePct.Parent := FGrpRide;
    FEdtRidePct.SetBounds(100, 38, 44, 26);
    FEdtRidePct.OnChange := @ParamChanged;

    FLblRidePctPct := TLabel.Create(FGrpRide);
    FLblRidePctPct.Parent := FGrpRide;
    FLblRidePctPct.SetBounds(148, 42, 100, 18);
    FLblRidePctPct.Caption := '%（沿边位置）';

    L := TLabel.Create(FGrpRide);
    L.Parent := FGrpRide;
    L.SetBounds(256, 42, 96, 18);
    L.Caption := '最大分割数';

    FEdtMaxSplit := TEdit.Create(FGrpRide);
    FEdtMaxSplit.Parent := FGrpRide;
    FEdtMaxSplit.SetBounds(356, 38, 48, 26);
    FEdtMaxSplit.OnChange := @ParamChanged;

    L := TLabel.Create(FGrpRide);
    L.Parent := FGrpRide;
    L.SetBounds(14, 74, 524, 18);
    L.Font.Color := RGBToColor(110, 118, 132);
    L.Caption := '按页数切分印章盖在每页边沿（左/右看纵向%，上/下看横向%）；单页跳过';
  end
  else
  begin
    FChkSignDate := TCheckBox.Create(Self);
    FChkSignDate.Parent := Self;
    FChkSignDate.SetBounds(14, 370 + DY, 164, 24);
    FChkSignDate.Caption := '同时添加签字日期';
    FChkSignDate.Checked := True;
    FChkSignDate.OnClick := @ParamChanged;

    L := TLabel.Create(Self);
    L.Parent := Self;
    L.SetBounds(184, 374 + DY, 36, 18);
    L.Caption := '日期';

    FEdtSignDate := TEdit.Create(Self);
    FEdtSignDate.Parent := Self;
    FEdtSignDate.SetBounds(222, 370 + DY, 240, 26);
    FEdtSignDate.OnChange := @ParamChanged;

    L := TLabel.Create(Self);
    L.Parent := Self;
    L.SetBounds(468, 374 + DY, 100, 18);
    L.Font.Color := RGBToColor(110, 118, 132);
    L.Caption := '(默认今天，可改)';

    L := TLabel.Create(Self);
    L.Parent := Self;
    L.SetBounds(14, 404 + DY, 548, 84);
    L.AutoSize := False;
    L.WordWrap := True;
    L.Font.Color := RGBToColor(110, 118, 132);
    L.Caption := '手工签字说明：' + LineEnding +
      '· 导入签字图片或点「手写签名…」现场书写；白色背景可自动去底只留笔迹；' + LineEnding +
      '· 勾选「同时添加签字日期」会在签名下方添加同色日期文字（默认今天，可修改）；' + LineEnding +
      '· 默认仅签最后一页，单击右侧预览定位；「应用并导出 PDF…」直接生成签好字的 PDF。';
  end;

  { 提示/错误信息 }
  FLblHint := TLabel.Create(Self);
  FLblHint.Parent := Self;
  FLblHint.SetBounds(14, 492 + DY, 550, 104);
  FLblHint.AutoSize := False;
  FLblHint.WordWrap := True;
  FLblHint.Font.Color := RGBToColor(90, 100, 115);

  { 右侧预览 }
  FPrevPanel := TPanel.Create(Self);
  FPrevPanel.Parent := Self;
  FPrevPanel.SetBounds(580, 12, 416, 560);
  FPrevPanel.BevelOuter := bvLowered;
  FPrevPanel.Color := clWhite;
  FPrevPanel.ParentColor := False;

  FPaint := TPaintBox.Create(FPrevPanel);
  FPaint.Parent := FPrevPanel;
  FPaint.SetBounds(4, 4, 408, 552);
  FPaint.OnPaint := @PaintBoxPaint;
  FPaint.OnMouseDown := @PaintBoxMouseDown;

  FLblPageInfo := TLabel.Create(Self);
  FLblPageInfo.Parent := Self;
  FLblPageInfo.SetBounds(582, 578, 414, 18);
  FLblPageInfo.Font.Color := RGBToColor(90, 100, 115);

  FBtnPrev := DialogBtn(Self, Self, 582, 604, 66, 30, '上一页');
  FBtnPrev.OnClick := @PagePrevClick;

  FBtnNext := DialogBtn(Self, Self, 654, 604, 66, 30, '下一页');
  FBtnNext.OnClick := @PageNextClick;

  { 底部按钮 }
  if FKind = skSeal then
    B := DialogBtn(Self, Self, 16, 606 + DY, 176, 34, '加盖公章到当前文档', True)
  else
    B := DialogBtn(Self, Self, 16, 606 + DY, 176, 34, '手写签字到当前文档', True);
  B.OnClick := @ApplyClick;

  B := DialogBtn(Self, Self, 202, 606 + DY, 160, 34, '应用并导出 PDF…');
  B.OnClick := @ExportClick;

  B := DialogBtn(Self, Self, 900, 606 + DY, 96, 34, '取消');
  B.Cancel := True;
  B.ModalResult := mrCancel;
end;

procedure TStampForm.LoadConfig;
var
  Ini: TIniFile;
  Sec: string;
  Def: TStampOptions;
  V: Double;
  I: Integer;
  Y, M, D: Word;
begin
  Def := DefaultStampOptions(FKind);
  if FKind = skSeal then Sec := 'seal' else Sec := 'sign';
  FMasterPath := '';
  FCenterX := Def.CenterX;
  FCenterY := Def.CenterY;
  FEdtSize.Text := FloatToDotStr(Def.SizeMM);
  FEdtRot.Text := FloatToDotStr(Def.RotationDeg);
  FEdtOpacity.Text := IntToStr(Def.OpacityPct);
  FChkWhite.Checked := Def.WhiteTransparent;
  FChkRandom.Checked := Def.RandomJitter;
  FEdtPages.Text := Def.PageRange;
  if FKind = skSeal then
  begin
    FEdtRidePct.Text := IntToStr(Def.RidePosPct);
    FEdtMaxSplit.Text := IntToStr(Def.MaxSplits);
    FCmbPage.ItemIndex := 1; // 所有页加公章
    FCmbRide.ItemIndex := 0;
    FCmbEdge.ItemIndex := 3; // 右
  end
  else
  begin
    FCmbPage.ItemIndex := 0; // 仅最后一页
    FChkSignDate.Checked := Def.SignDateEnabled;
    DecodeDate(Date, Y, M, D);
    FEdtSignDate.Text := Format('%d年%d月%d日', [Y, M, D]);
  end;
  if not FileExists(StampIniPathName) then Exit;
  Ini := TIniFile.Create(StampIniPathName);
  try
    FMasterPath := Trim(Ini.ReadString(Sec, 'ImagePath', ''));
    V := ParseFloatDef(Ini.ReadString(Sec, 'SizeMM', ''), Def.SizeMM);
    FEdtSize.Text := FloatToDotStr(ClampF(V, 3, 150));
    V := ParseFloatDef(Ini.ReadString(Sec, 'RotationDeg', ''), Def.RotationDeg);
    FEdtRot.Text := FloatToDotStr(V);
    I := StrToIntDef(Ini.ReadString(Sec, 'OpacityPct', ''), Def.OpacityPct);
    FEdtOpacity.Text := IntToStr(ClampInt(I, 1, 100));
    FChkWhite.Checked := Ini.ReadBool(Sec, 'WhiteTransparent', Def.WhiteTransparent);
    FChkRandom.Checked := Ini.ReadBool(Sec, 'RandomJitter', Def.RandomJitter);
    FEdtPages.Text := Ini.ReadString(Sec, 'PageRange', Def.PageRange);
    if FKind = skSeal then
    begin
      FCmbPage.ItemIndex := ClampInt(Ini.ReadInteger(Sec, 'PageIdx', 1), 0, 4);
      FCmbRide.ItemIndex := ClampInt(Ini.ReadInteger(Sec, 'RideIdx', 0), 0, 4);
      FCmbEdge.ItemIndex := ClampInt(Ini.ReadInteger(Sec, 'EdgeIdx', 3), 0, 3);
      I := StrToIntDef(Ini.ReadString(Sec, 'RidePosPct', ''), Def.RidePosPct);
      FEdtRidePct.Text := IntToStr(ClampInt(I, 0, 100));
      I := StrToIntDef(Ini.ReadString(Sec, 'MaxSplits', ''), Def.MaxSplits);
      FEdtMaxSplit.Text := IntToStr(ClampInt(I, 1, 500));
    end
    else
    begin
      FCmbPage.ItemIndex := ClampInt(Ini.ReadInteger(Sec, 'PageIdx', 0), 0, 3);
      FChkSignDate.Checked := Ini.ReadBool(Sec, 'SignDateEnabled', Def.SignDateEnabled);
    end;
    FCenterX := ClampF(ParseFloatDef(Ini.ReadString(Sec, 'CenterX', ''), Def.CenterX), 0, 1);
    FCenterY := ClampF(ParseFloatDef(Ini.ReadString(Sec, 'CenterY', ''), Def.CenterY), 0, 1);
  finally
    Ini.Free;
  end;
end;

procedure TStampForm.BuildOptionsLoose(out AOpts: TStampOptions);
var
  Def: TStampOptions;
begin
  Def := DefaultStampOptions(FKind);
  AOpts := Def;
  AOpts.ImagePath := FMasterPath;
  AOpts.SizeMM := ClampF(ParseFloatDef(FEdtSize.Text, Def.SizeMM), 3, 150);
  AOpts.RotationDeg := ParseFloatDef(FEdtRot.Text, Def.RotationDeg);
  AOpts.OpacityPct := ClampInt(StrToIntDef(Trim(FEdtOpacity.Text), Def.OpacityPct), 1, 100);
  AOpts.WhiteTransparent := FChkWhite.Checked;
  AOpts.RandomJitter := FChkRandom.Checked and (FKind = skSeal);
  AOpts.CenterX := ClampF(FCenterX, 0, 1);
  AOpts.CenterY := ClampF(FCenterY, 0, 1);
  AOpts.PageRange := Trim(FEdtPages.Text);
  if FKind = skSeal then
  begin
    AOpts.PageMode := SealPageModes[ClampInt(FCmbPage.ItemIndex, 0, 4)];
    AOpts.RideMode := RideModes[ClampInt(FCmbRide.ItemIndex, 0, 4)];
    AOpts.RideEdge := RideEdges[ClampInt(FCmbEdge.ItemIndex, 0, 3)];
    AOpts.RidePosPct := ClampInt(StrToIntDef(Trim(FEdtRidePct.Text), Def.RidePosPct), 0, 100);
    AOpts.MaxSplits := ClampInt(StrToIntDef(Trim(FEdtMaxSplit.Text), Def.MaxSplits), 1, 500);
  end
  else
  begin
    AOpts.PageMode := SignPageModes[ClampInt(FCmbPage.ItemIndex, 0, 3)];
    AOpts.SignDateEnabled := (FChkSignDate <> nil) and FChkSignDate.Checked;
    if AOpts.SignDateEnabled and (FEdtSignDate <> nil) then
      AOpts.SignDateText := Trim(FEdtSignDate.Text)
    else
      AOpts.SignDateText := '';
  end;
end;

procedure TStampForm.SaveConfig;
var
  Ini: TIniFile;
  Sec: string;
  Opts: TStampOptions;
begin
  BuildOptionsLoose(Opts);
  if FKind = skSeal then Sec := 'seal' else Sec := 'sign';
  Ini := TIniFile.Create(StampIniPathName);
  try
    Ini.WriteString(Sec, 'ImagePath', FMasterPath);
    Ini.WriteString(Sec, 'SizeMM', FloatToDotStr(Opts.SizeMM));
    Ini.WriteString(Sec, 'RotationDeg', FloatToDotStr(Opts.RotationDeg));
    Ini.WriteString(Sec, 'OpacityPct', IntToStr(Opts.OpacityPct));
    Ini.WriteBool(Sec, 'WhiteTransparent', FChkWhite.Checked);
    Ini.WriteBool(Sec, 'RandomJitter', FChkRandom.Checked);
    Ini.WriteString(Sec, 'PageRange', Trim(FEdtPages.Text));
    if FKind = skSeal then
    begin
      Ini.WriteInteger(Sec, 'PageIdx', FCmbPage.ItemIndex);
      Ini.WriteInteger(Sec, 'RideIdx', FCmbRide.ItemIndex);
      Ini.WriteInteger(Sec, 'EdgeIdx', FCmbEdge.ItemIndex);
      Ini.WriteString(Sec, 'RidePosPct', Trim(FEdtRidePct.Text));
      Ini.WriteString(Sec, 'MaxSplits', Trim(FEdtMaxSplit.Text));
    end
    else
    begin
      Ini.WriteInteger(Sec, 'PageIdx', FCmbPage.ItemIndex);
      Ini.WriteBool(Sec, 'SignDateEnabled', FChkSignDate.Checked);
    end;
    Ini.WriteString(Sec, 'CenterX', FloatToDotStr(FCenterX));
    Ini.WriteString(Sec, 'CenterY', FloatToDotStr(FCenterY));
  finally
    Ini.Free;
  end;
end;

function TStampForm.SyncMaster(AShowError: Boolean): Boolean;
var
  M, Base: TStampRaster;
  Err, DateText: string;
begin
  DateText := '';
  if (FKind = skSign) and (FChkSignDate <> nil) and FChkSignDate.Checked and
     (FEdtSignDate <> nil) then
    DateText := Trim(FEdtSignDate.Text);
  if (FMaster <> nil) and (FMasterLoadedPath = FMasterPath) and
     (FMasterLoadedWhite = FChkWhite.Checked) and
     (FMasterLoadedDate = DateText) then
    Exit(True);
  FreeStampRaster(FMaster);
  FMasterLoadedPath := FMasterPath;
  FMasterLoadedWhite := FChkWhite.Checked;
  FMasterLoadedDate := DateText;
  FMasterErr := '';
  if Trim(FMasterPath) = '' then
  begin
    FMasterErr := '';
    if AShowError then
      ShowMessage('请先导入' + StampNoun + '图片');
    Exit(False);
  end;
  if not FileExists(FMasterPath) then
  begin
    FMasterErr := StampNoun + '图片不存在：' + FMasterPath;
    if AShowError then ShowMessage(FMasterErr);
    Exit(False);
  end;
  Base := nil;
  if not LoadStampMaster(FMasterPath, FChkWhite.Checked, Base, Err) then
  begin
    FMasterErr := '读取' + StampNoun + '图片失败：' + Err;
    if AShowError then ShowMessage(FMasterErr);
    Exit(False);
  end;
  if DateText <> '' then
  begin
    M := ComposeSignatureDate(Base, DateText);
    FreeStampRaster(Base);
    if M = nil then
    begin
      FMasterErr := '生成签字日期失败：' + DateText;
      if AShowError then ShowMessage(FMasterErr);
      Exit(False);
    end;
  end
  else
    M := Base;
  FMaster := M;
  Result := True;
end;

procedure TStampForm.SetMasterPath(const APath: string);
begin
  FMasterPath := Trim(APath);
  FEdtImage.Text := FMasterPath;
  SyncMaster(False);
  RefreshPreview;
end;

function ParsePctValue(const S: string; out V: Double): Boolean;
var
  T: string;
begin
  T := Trim(S);
  if (T <> '') and (T[Length(T)] = '%') then
    T := Trim(Copy(T, 1, Length(T) - 1));
  Result := TryParseFloatDot(T, V) and (V >= 0) and (V <= 100);
end;

function PctStr(A: Double): string;
var
  S: string;
begin
  S := Format('%.1f', [A * 100]);
  if (Length(S) > 2) and (Copy(S, Length(S) - 1, 2) = '.0') then
    SetLength(S, Length(S) - 2);
  Result := S;
end;

procedure TStampForm.UpdatePosLabel;
var
  EdgeText, EdgePos, Line1, Line2: string;
  Pct: Integer;
begin
  if FEdtPosX <> nil then FEdtPosX.Text := PctStr(FCenterX);
  if FEdtPosY <> nil then FEdtPosY.Text := PctStr(FCenterY);
  if FKind = skSeal then
    Line1 := Format('公章中心：横向 %s%% / 纵向 %s%%（单击右侧预览或输入后点定位）',
      [PctStr(FCenterX), PctStr(FCenterY)])
  else
    Line1 := Format('签字位置：横向 %s%% / 纵向 %s%%（单击右侧预览或输入后点定位）',
      [PctStr(FCenterX), PctStr(FCenterY)]);
  if (FPageW > 0) and (FPageH > 0) then
    Line2 := Format('坐标点：X = %d px，Y = %d px（第 %d 页 %d×%d）',
      [Round(FCenterX * FPageW), Round(FCenterY * FPageH),
       FPageIndex + 1, FPageW, FPageH])
  else
    Line2 := '坐标点：请先加载页面预览';
  FLblPos.Caption := Line1 + LineEnding + Line2;
  if (FKind = skSeal) and (FCmbRide.ItemIndex > 0) then
  begin
    Pct := ClampInt(StrToIntDef(Trim(FEdtRidePct.Text), 50), 0, 100);
    case RideEdges[ClampInt(FCmbEdge.ItemIndex, 0, 3)] of
      seTop:
        begin
          EdgeText := '上边（按横向 %）';
          EdgePos := Format('X ≈ %d px', [Round(Pct / 100.0 * FPageW)]);
        end;
      seBottom:
        begin
          EdgeText := '下边（按横向 %）';
          EdgePos := Format('X ≈ %d px', [Round(Pct / 100.0 * FPageW)]);
        end;
      seLeft:
        begin
          EdgeText := '左边（按纵向 %）';
          EdgePos := Format('Y ≈ %d px', [Round(Pct / 100.0 * FPageH)]);
        end;
    else
      begin
        EdgeText := '右边（按纵向 %）';
        EdgePos := Format('Y ≈ %d px', [Round(Pct / 100.0 * FPageH)]);
      end;
    end;
    FLblPos.Caption := FLblPos.Caption + LineEnding + '骑缝章：' + EdgeText +
      '，位置 ' + Trim(FEdtRidePct.Text) + '%（' + EdgePos + '）';
  end;
end;

procedure TStampForm.UpdateHint(const S: string; AError: Boolean);
begin
  if AError then
    FLblHint.Font.Color := RGBToColor(190, 40, 40)
  else
    FLblHint.Font.Color := RGBToColor(90, 100, 115);
  FLblHint.Caption := S;
end;

procedure TStampForm.RefreshPreview;
var
  PageImg: TFPCustomImage;
  Opts: TStampOptions;
  Img: TFPMemoryImage;
  NewBmp: TBitmap;
  PageModeIdx, RideIdx: Integer;
begin
  SyncMaster(False);
  if Assigned(FGetPage) and (FPageIndex >= 0) and (FPageIndex < FPageCount) then
    PageImg := FGetPage(FPageIndex)
  else
    PageImg := nil;
  if PageImg = nil then
  begin
    FPageW := 0;
    FPageH := 0;
    FreeAndNil(FPreviewBmp);
    FPaint.Invalidate;
    FLblPageInfo.Caption := '没有可预览的页面';
    FPaint.Repaint;
    Exit;
  end;
  FPageW := PageImg.Width;
  FPageH := PageImg.Height;
  BuildOptionsLoose(Opts);
  Img := RenderStampPreview(PageImg, FPageIndex, FPageCount, FMaster, Opts, 406, 548);
  if Img = nil then
  begin
    FreeAndNil(FPreviewBmp);
    FLblPageInfo.Caption := Format('第 %d / %d 页', [FPageIndex + 1, FPageCount]);
    FPaint.Repaint;
    Exit;
  end;
  try
    NewBmp := RasterImageToBitmap(Img);
    FreeAndNil(FPreviewBmp);
    FPreviewBmp := NewBmp;
  finally
    Img.Free;
  end;
  PageModeIdx := FCmbPage.ItemIndex;
  if FKind = skSeal then RideIdx := FCmbRide.ItemIndex else RideIdx := 0;
  FLblPageInfo.Caption := Format('第 %d / %d 页', [FPageIndex + 1, FPageCount]);
  if (FKind = skSeal) and (PageModeIdx = 0) and (RideIdx > 0) then
    FLblPageInfo.Caption := FLblPageInfo.Caption + '（仅骑缝章）';
  FPaint.Invalidate;
  UpdatePosLabel;
  if FMaster = nil then
  begin
    if FMasterErr <> '' then
      UpdateHint('预览未加载' + StampNoun + '：' + FMasterErr, True)
    else if FKind = skSeal then
      UpdateHint('提示：导入印章图片后即可在右侧预览查看公章与骑缝章效果。' + LineEnding +
        '「每页公章」可覆盖全部页 / 首页不加 / 尾页不加 / 自定义页码；' + LineEnding +
        '「骑缝章」按页数把整枚印章切成连续条带盖在每页边沿（左/右/上/下，位置百分比、最大分割数），单页文档自动跳过。', False)
    else
      UpdateHint('提示：导入签字图片或点「手写签名…」现场手写，然后在右侧预览上单击设置签字位置。' + LineEnding +
        '勾选「同时添加签字日期」会在签名下方自动添加日期文字（默认今天，可修改）；' + LineEnding +
        '默认仅签在最后一页，点「应用并导出 PDF…」可直接生成签好字的 PDF 文件。', False);
  end
  else if (FMasterErr = '') and (FLblHint.Font.Color = RGBToColor(190, 40, 40)) then
    UpdateHint('', False);
  if (FKind = skSeal) and (PageModeIdx = 0) and (RideIdx = 0) then
    UpdateHint('当前「每页公章」为全都不加公章，且未选择骑缝章：应用前请至少选择一种。', False);
end;

procedure TStampForm.PaintBoxPaint(Sender: TObject);
var
  C: TCanvas;
  FW, FH, DW, DH, DX, DY: Integer;
  Sc: Double;
begin
  C := FPaint.Canvas;
  C.Brush.Style := bsSolid;
  C.Brush.Color := clWhite;
  C.FillRect(FPaint.ClientRect);
  FPreviewRect := Rect(0, 0, 0, 0);
  if (FPreviewBmp = nil) or (FPreviewBmp.Width <= 0) or (FPreviewBmp.Height <= 0) then Exit;
  FW := FPaint.ClientWidth - 12;
  FH := FPaint.ClientHeight - 12;
  if (FW <= 0) or (FH <= 0) then Exit;
  Sc := Min(FW / FPreviewBmp.Width, FH / FPreviewBmp.Height);
  DW := Max(1, Round(FPreviewBmp.Width * Sc));
  DH := Max(1, Round(FPreviewBmp.Height * Sc));
  DX := (FPaint.ClientWidth - DW) div 2;
  DY := (FPaint.ClientHeight - DH) div 2;
  FPreviewRect := Rect(DX, DY, DX + DW, DY + DH);
  C.StretchDraw(FPreviewRect, FPreviewBmp);
  C.Pen.Style := psSolid;
  C.Pen.Color := RGBToColor(210, 214, 222);
  C.Pen.Width := 1;
  C.Brush.Style := bsClear;
  C.Rectangle(FPreviewRect);
end;

procedure TStampForm.PaintBoxMouseDown(Sender: TObject; Button: TMouseButton;
  Shift: TShiftState; X, Y: Integer);
var
  RW, RH: Integer;
  FX, FY: Double;
  PageModeIdx, RideIdx: Integer;
begin
  if Button <> mbLeft then Exit;
  RW := FPreviewRect.Right - FPreviewRect.Left;
  RH := FPreviewRect.Bottom - FPreviewRect.Top;
  if (RW <= 0) or (RH <= 0) then Exit;
  FX := ClampF((X - FPreviewRect.Left) / RW, 0.02, 0.98);
  FY := ClampF((Y - FPreviewRect.Top) / RH, 0.02, 0.98);
  PageModeIdx := FCmbPage.ItemIndex;
  if FKind = skSeal then RideIdx := FCmbRide.ItemIndex else RideIdx := 0;
  if (FKind = skSeal) and (PageModeIdx = 0) and (RideIdx > 0) then
  begin
    case RideEdges[ClampInt(FCmbEdge.ItemIndex, 0, 3)] of
      seTop, seBottom: FEdtRidePct.Text := IntToStr(ClampInt(Round(FX * 100), 0, 100));
    else
      FEdtRidePct.Text := IntToStr(ClampInt(Round(FY * 100), 0, 100));
    end;
  end
  else
  begin
    FCenterX := FX;
    FCenterY := FY;
  end;
  UpdatePosLabel;
  RefreshPreview;
  UpdatePosLabel;
  if (FKind = skSeal) and (PageModeIdx = 0) and (RideIdx > 0) then
    UpdateHint('已按预览单击调整骑缝章位置：' + Trim(FEdtRidePct.Text) + '%', False)
  else if (FPageW > 0) and (FPageH > 0) then
    UpdateHint(Format('已单击定位：横向 %s%% / 纵向 %s%%，坐标点 X = %d px，Y = %d px（第 %d 页 %d×%d）',
      [PctStr(FCenterX), PctStr(FCenterY), Round(FCenterX * FPageW), Round(FCenterY * FPageH),
       FPageIndex + 1, FPageW, FPageH]), False);
end;

procedure TStampForm.ParamChanged(Sender: TObject);
begin
  if not Visible then Exit;
  UpdatePosLabel;
  RefreshPreview;
end;

procedure TStampForm.ImageOptionChanged(Sender: TObject);
begin
  if not Visible then Exit;
  SyncMaster(False);
  RefreshPreview;
end;

procedure TStampForm.PagePrevClick(Sender: TObject);
begin
  if FPageIndex > 0 then Dec(FPageIndex);
  RefreshPreview;
  PagePosHint;
end;

procedure TStampForm.PageNextClick(Sender: TObject);
begin
  if FPageIndex < FPageCount - 1 then Inc(FPageIndex);
  RefreshPreview;
  PagePosHint;
end;

procedure TStampForm.PagePosHint;
begin
  if (FPageW > 0) and (FPageH > 0) and
     ((Pos('已定位到', FLblHint.Caption) = 1) or (Pos('已单击定位', FLblHint.Caption) = 1)) then
    UpdateHint(Format('第 %d / %d 页：横向 %s%% / 纵向 %s%%，坐标点 X = %d px，Y = %d px（%d×%d）',
      [FPageIndex + 1, FPageCount, PctStr(FCenterX), PctStr(FCenterY),
       Round(FCenterX * FPageW), Round(FCenterY * FPageH), FPageW, FPageH]), False);
end;

procedure TStampForm.UpdateSealButtonState;
begin
  if FBtnSealRename <> nil then
    FBtnSealRename.Enabled := (FCmbSeal <> nil) and (FCmbSeal.ItemIndex >= 0);
  if FBtnSealDelete <> nil then
    FBtnSealDelete.Enabled := (FCmbSeal <> nil) and (FCmbSeal.ItemIndex >= 0);
end;

procedure TStampForm.RefreshSealCombo(ASelect: Integer);
var
  I, Sel: Integer;
  P: string;
begin
  if FCmbSeal = nil then Exit;
  LoadSealLibEntries(FSealEntries);
  FUpdatingSeal := True;
  try
    FCmbSeal.Items.BeginUpdate;
    try
      FCmbSeal.Items.Clear;
      for I := 0 to High(FSealEntries) do
        FCmbSeal.Items.Add(FSealEntries[I].Name);
    finally
      FCmbSeal.Items.EndUpdate;
    end;
    if (ASelect >= 0) and (ASelect < Length(FSealEntries)) then
      Sel := ASelect
    else
    begin
      Sel := -1;
      if FMasterPath <> '' then
      begin
        P := ExpandFileName(FMasterPath);
        for I := 0 to High(FSealEntries) do
          if SameText(ExpandFileName(SealLibEntryPath(FSealEntries[I])), P) then
          begin
            Sel := I;
            Break;
          end;
      end;
    end;
    FCmbSeal.ItemIndex := Sel;
  finally
    FUpdatingSeal := False;
  end;
  UpdateSealButtonState;
end;

procedure TStampForm.SealComboChange(Sender: TObject);
var
  Idx: Integer;
  P: string;
begin
  if FUpdatingSeal then Exit;
  UpdateSealButtonState;
  Idx := FCmbSeal.ItemIndex;
  if (Idx < 0) or (Idx >= Length(FSealEntries)) then Exit;
  P := SealLibEntryPath(FSealEntries[Idx]);
  if not FileExists(P) then
  begin
    UpdateHint('已保存印章的图片文件不存在：' + P, True);
    Exit;
  end;
  SetMasterPath(P);
  UpdateHint('已选用已保存印章「' + FSealEntries[Idx].Name + '」：' + ExtractFileName(P) +
    '。可在右侧预览单击调整位置。', False);
end;

function TStampForm.SaveSealToLibrary(const AName, ASourcePath: string): Boolean;
var
  Entries: TSealLibEntries;
  I, Idx, Tap: Integer;
  Nm, Fn, Dir, Dst, Stamp: string;
begin
  Result := False;
  Nm := Trim(AName);
  if Nm = '' then
  begin
    ShowMessage('印章名称不能为空');
    Exit;
  end;
  if (Trim(ASourcePath) = '') or (not FileExists(ASourcePath)) then
  begin
    UpdateHint('当前没有可保存的印章图片', True);
    ShowMessage('请先导入或生成公章图片');
    Exit;
  end;
  LoadSealLibEntries(Entries);
  Idx := -1;
  for I := 0 to High(Entries) do
    if SameText(Entries[I].Name, Nm) then
    begin
      Idx := I;
      Break;
    end;
  if Idx >= 0 then
  begin
    if MessageDlg('已存在同名印章「' + Nm + '」，是否替换为当前公章图片？',
        mtConfirmation, [mbYes, mbNo], 0) <> mrYes then
      Exit;
  end;
  Dir := SealLibDir;
  ForceDirectories(Dir);
  if SameText(ExcludeTrailingPathDelimiter(ExpandFileName(ExtractFileDir(ExpandFileName(ASourcePath)))),
              ExcludeTrailingPathDelimiter(ExpandFileName(Dir))) then
    Fn := ExtractFileName(ASourcePath)
  else
  begin
    Stamp := FormatDateTime('yyyymmdd_hhnnss_zzz', Now);
    Fn := 'seal_lib_' + Stamp + '.png';
    Dst := Dir + Fn;
    Tap := 1;
    while FileExists(Dst) do
    begin
      Inc(Tap);
      Fn := 'seal_lib_' + Stamp + '_' + IntToStr(Tap) + '.png';
      Dst := Dir + Fn;
    end;
    if not CopyFileBytes(ASourcePath, Dst) then
    begin
      UpdateHint('保存印章图片失败：' + Dst, True);
      ShowMessage('保存印章图片失败：无法写入 ' + Dst);
      Exit;
    end;
  end;
  if Idx < 0 then
  begin
    SetLength(Entries, Length(Entries) + 1);
    Idx := High(Entries);
    Entries[Idx].Name := Nm;
  end
  else if (Entries[Idx].FileName <> Fn) and (Entries[Idx].FileName <> '') and
          (ExtractFileDir(Entries[Idx].FileName) = '') and
          (Copy(Entries[Idx].FileName, 1, 9) = 'seal_lib_') then
  begin
    { 同名替换后清理旧的库内副本（避免残留孤儿图片） }
    Tap := 0;
    for I := 0 to High(Entries) do
      if Entries[I].FileName = Entries[Idx].FileName then
        Inc(Tap);
    if Tap <= 1 then
      DeleteFile(SealLibDir + Entries[Idx].FileName);
  end;
  Entries[Idx].FileName := Fn;
  SaveSealLibEntries(Entries);
  RefreshSealCombo(Idx);
  Result := True;
end;

procedure TStampForm.MaybeSaveSealToLibrary(const ASourcePath, ADefaultName: string);
var
  Nm: string;
begin
  if FKind <> skSeal then Exit;
  Nm := Trim(ADefaultName);
  if not InputQuery('保存到印章库',
    '给这枚印章命名并保存到印章库（留空则不保存；下次可在「已保存印章」下拉中直接选用）：', Nm) then
    Exit;
  Nm := Trim(Nm);
  if Nm = '' then Exit;
  if SaveSealToLibrary(Nm, ASourcePath) then
    UpdateHint('已保存印章「' + Nm + '」到印章库（共 ' + IntToStr(Length(FSealEntries)) +
      ' 枚），下次可直接从「已保存印章」下拉选用。', False);
end;

procedure TStampForm.SaveSealClick(Sender: TObject);
var
  Nm: string;
begin
  if Trim(FMasterPath) = '' then
  begin
    ShowMessage('请先导入或生成公章图片');
    Exit;
  end;
  Nm := ChangeFileExt(ExtractFileName(FMasterPath), '');
  if (FCmbSeal <> nil) and (FCmbSeal.ItemIndex >= 0) and
     (FCmbSeal.ItemIndex < Length(FSealEntries)) then
    Nm := FSealEntries[FCmbSeal.ItemIndex].Name;
  if not InputQuery('保存到印章库', '印章名称（便于下次直接选用）：', Nm) then Exit;
  Nm := Trim(Nm);
  if Nm = '' then
  begin
    ShowMessage('印章名称不能为空');
    Exit;
  end;
  if SaveSealToLibrary(Nm, FMasterPath) then
    UpdateHint('已保存印章「' + Nm + '」到印章库（共 ' + IntToStr(Length(FSealEntries)) +
      ' 枚），可在「已保存印章」下拉中直接选用。', False);
end;

procedure TStampForm.RenameSealClick(Sender: TObject);
var
  Entries: TSealLibEntries;
  I, Idx: Integer;
  Nm: string;
begin
  Idx := -1;
  if FCmbSeal <> nil then Idx := FCmbSeal.ItemIndex;
  LoadSealLibEntries(Entries);
  if (Idx < 0) or (Idx >= Length(Entries)) then
  begin
    ShowMessage('请先在「已保存印章」下拉中选择要重命名的印章');
    Exit;
  end;
  Nm := Entries[Idx].Name;
  if not InputQuery('重命名印章', '新的印章名称：', Nm) then Exit;
  Nm := Trim(Nm);
  if Nm = '' then
  begin
    ShowMessage('印章名称不能为空');
    Exit;
  end;
  if SameText(Nm, Entries[Idx].Name) then Exit;
  for I := 0 to High(Entries) do
    if (I <> Idx) and SameText(Entries[I].Name, Nm) then
    begin
      ShowMessage('已存在同名印章「' + Nm + '」，请换一个名称');
      Exit;
    end;
  Entries[Idx].Name := Nm;
  SaveSealLibEntries(Entries);
  RefreshSealCombo(Idx);
  UpdateHint('已将印章重命名为「' + Nm + '」。', False);
end;

procedure TStampForm.DeleteSealClick(Sender: TObject);
var
  Entries: TSealLibEntries;
  I, Idx: Integer;
  Nm: string;
begin
  Idx := -1;
  if FCmbSeal <> nil then Idx := FCmbSeal.ItemIndex;
  LoadSealLibEntries(Entries);
  if (Idx < 0) or (Idx >= Length(Entries)) then
  begin
    ShowMessage('请先在「已保存印章」下拉中选择要删除的印章');
    Exit;
  end;
  Nm := Entries[Idx].Name;
  if MessageDlg('从印章库中删除已保存印章「' + Nm + '」？'#13#10 +
      '（仅移除库记录，当前已加载的印章图片不受影响）',
      mtConfirmation, [mbYes, mbNo], 0) <> mrYes then
    Exit;
  for I := Idx to High(Entries) - 1 do
    Entries[I] := Entries[I + 1];
  SetLength(Entries, Length(Entries) - 1);
  SaveSealLibEntries(Entries);
  RefreshSealCombo(-1);
  UpdateHint('已从印章库删除「' + Nm + '」。', False);
end;

procedure TStampForm.ImportClick(Sender: TObject);
var
  Dlg: TOpenDialog;
begin
  Dlg := TOpenDialog.Create(Self);
  try
    Dlg.Title := '选择' + StampNoun + '图片';
    Dlg.Filter := '图片 (*.png;*.jpg;*.jpeg;*.bmp;*.tif;*.tiff;*.gif)|*.png;*.jpg;*.jpeg;*.bmp;*.tif;*.tiff;*.gif|所有文件 (*.*)|*.*';
    if FMasterPath <> '' then
      Dlg.InitialDir := ExtractFileDir(FMasterPath);
    if not Dlg.Execute then Exit;
    SetMasterPath(Dlg.FileName);
    if FKind = skSeal then RefreshSealCombo(-1);
    UpdateHint('已导入' + StampNoun + '图片：' + ExtractFileName(Dlg.FileName) +
      '。白底图片可勾选「白色背景自动透明」；可在右侧预览单击调整位置。', False);
    MaybeSaveSealToLibrary(Dlg.FileName, ChangeFileExt(ExtractFileName(Dlg.FileName), ''));
  finally
    Dlg.Free;
  end;
end;

procedure TStampForm.GenerateClick(Sender: TObject);
var
  Org, SealTxt, Dir, Png, Err: string;
begin
  Org := '';
  SealTxt := '合同专用章';
  if not InputQuery('生成文字印章', '单位名称（环内上方，可留空）：', Org) then Exit;
  if not InputQuery('生成文字印章', '印章文字（环内下方，如 合同专用章）：', SealTxt) then Exit;
  if Trim(SealTxt) = '' then SealTxt := '合同专用章';
  Dir := ExeDirPath + 'stamps';
  ForceDirectories(Dir);
  Png := IncludeTrailingPathDelimiter(Dir) + 'seal_gen_' +
    FormatDateTime('yyyymmdd_hhnnss_zzz', Now) + '.png';
  if not GenerateTextSealPng(Org, SealTxt, Png, Err) then
  begin
    ShowMessage('生成文字印章失败：' + Err);
    Exit;
  end;
  SetMasterPath(Png);
  if FKind = skSeal then RefreshSealCombo(-1);
  UpdateHint('已生成红色文字印章（' + Trim(SealTxt) + '），可继续调整尺寸、位置或骑缝章参数。', False);
  MaybeSaveSealToLibrary(Png, Trim(SealTxt));
end;

procedure TStampForm.PadClick(Sender: TObject);
var
  Png: string;
begin
  if not RunSignaturePad(Self, Png) then Exit;
  SetMasterPath(Png);
  UpdateHint('已保存手写签名图片：' + ExtractFileName(Png) +
    '，可在右侧预览单击调整签字位置。', False);
end;

procedure TStampForm.PresetClick(Sender: TObject);
begin
  case TFlatButton(Sender).Tag of
    1: begin FCenterX := 0.20; FCenterY := 0.86; end;
    2: begin FCenterX := 0.80; FCenterY := 0.16; end;
    3: begin FCenterX := 0.20; FCenterY := 0.16; end;
    4: begin FCenterX := 0.50; FCenterY := 0.50; end;
  else
    begin FCenterX := 0.80; FCenterY := 0.86; end;
  end;
  UpdatePosLabel;
  RefreshPreview;
  UpdatePosLabel;
end;

procedure TStampForm.PosApplyClick(Sender: TObject);
var
  X, Y: Double;
  Err, Msg: string;
  PX, PY: Integer;
begin
  if not ParsePctValue(FEdtPosX.Text, X) then
  begin
    Err := StampNoun + '横向位置需为 0~100 的数字（百分数，如 30 或 30%）';
    UpdateHint(Err, True);
    ShowMessage(Err);
    UpdatePosLabel;
    Exit;
  end;
  if not ParsePctValue(FEdtPosY.Text, Y) then
  begin
    Err := StampNoun + '纵向位置需为 0~100 的数字（百分数，如 40 或 40%）';
    UpdateHint(Err, True);
    ShowMessage(Err);
    UpdatePosLabel;
    Exit;
  end;
  FCenterX := ClampF(X / 100.0, 0, 1);
  FCenterY := ClampF(Y / 100.0, 0, 1);
  UpdatePosLabel;
  RefreshPreview;
  UpdatePosLabel;
  if (FPageW > 0) and (FPageH > 0) then
  begin
    PX := Round(FCenterX * FPageW);
    PY := Round(FCenterY * FPageH);
    Msg := Format('已定位到 横向 %s%% / 纵向 %s%%，坐标点 X = %d px，Y = %d px（第 %d 页 %d×%d）',
      [PctStr(FCenterX), PctStr(FCenterY), PX, PY, FPageIndex + 1, FPageW, FPageH]);
  end
  else
    Msg := Format('已定位到 横向 %s%% / 纵向 %s%%', [PctStr(FCenterX), PctStr(FCenterY)]);
  if (FKind = skSeal) and (FCmbPage.ItemIndex = 0) and (FCmbRide <> nil) and (FCmbRide.ItemIndex > 0) then
    Msg := Msg + '；当前为仅骑缝章模式，公章中心不显示在预览中';
  UpdateHint(Msg, False);
end;

function TStampForm.ReadStrict(out AOpts: TStampOptions; out AErr: string): Boolean;
var
  SizeV, RotV, PosX, PosY: Double;
  Ov, Rv, Mv: Integer;
  Tmp: TStampOptions;
begin
  Result := False;
  AErr := '';
  AOpts := DefaultStampOptions(FKind);
  if Trim(FMasterPath) = '' then
  begin
    AErr := '请先导入' + StampNoun + '图片';
    Exit;
  end;
  if not FileExists(FMasterPath) then
  begin
    AErr := StampNoun + '图片不存在：' + FMasterPath;
    Exit;
  end;
  if not TryParseFloatDot(FEdtSize.Text, SizeV) or (SizeV < 3) or (SizeV > 150) then
  begin
    AErr := StampNoun + '尺寸需为 3~150 mm 的数字';
    Exit;
  end;
  if not TryParseFloatDot(FEdtRot.Text, RotV) then
  begin
    AErr := '旋转角度需为数字（度）';
    Exit;
  end;
  if (not TryStrToInt(Trim(FEdtOpacity.Text), Ov)) or (Ov < 1) or (Ov > 100) then
  begin
    AErr := '不透明度需为 1~100 的整数';
    Exit;
  end;
  Rv := 50;
  Mv := 20;
  if FKind = skSeal then
  begin
    if (not TryStrToInt(Trim(FEdtRidePct.Text), Rv)) or (Rv < 0) or (Rv > 100) then
    begin
      AErr := '骑缝章位置百分比需为 0~100 的整数';
      Exit;
    end;
    if (not TryStrToInt(Trim(FEdtMaxSplit.Text), Mv)) or (Mv < 1) or (Mv > 500) then
    begin
      AErr := '骑缝章最大分割数需为 1~500 的整数';
      Exit;
    end;
  end;
  if not ParsePctValue(FEdtPosX.Text, PosX) then
  begin
    AErr := StampNoun + '横向位置需为 0~100 的数字（百分数，如 30 或 30%）';
    Exit;
  end;
  if not ParsePctValue(FEdtPosY.Text, PosY) then
  begin
    AErr := StampNoun + '纵向位置需为 0~100 的数字（百分数，如 40 或 40%）';
    Exit;
  end;
  FCenterX := ClampF(PosX / 100.0, 0, 1);
  FCenterY := ClampF(PosY / 100.0, 0, 1);
  BuildOptionsLoose(Tmp);
  Tmp.ImagePath := FMasterPath;
  Tmp.SizeMM := SizeV;
  Tmp.RotationDeg := RotV;
  Tmp.OpacityPct := Ov;
  if FKind = skSign then
  begin
    if Tmp.SignDateEnabled and (Tmp.SignDateText = '') then
    begin
      AErr := '请填写签字日期，或取消勾选「同时添加签字日期」';
      Exit;
    end;
    if Length(Tmp.SignDateText) > 60 then
    begin
      AErr := '签字日期文字过长（最多 60 个字符）';
      Exit;
    end;
  end;
  if FKind = skSeal then
  begin
    Tmp.RidePosPct := Rv;
    Tmp.MaxSplits := Mv;
    if (Tmp.PageMode = spmNone) and (Tmp.RideMode = srmNone) then
    begin
      AErr := '请至少选择「每页公章」或「骑缝章」中的一种';
      Exit;
    end;
    if (Tmp.RideMode = srmCustom) and (Length(ParsePageSpec(Tmp.PageRange, FPageCount)) = 0) then
    begin
      AErr := '骑缝章自定义页码无效（示例：1,3-5）';
      Exit;
    end;
  end;
  if (Tmp.PageMode = spmCustom) and (Length(ParsePageSpec(Tmp.PageRange, FPageCount)) = 0) then
  begin
    AErr := '自定义页码无效（示例：1,3-5）';
    Exit;
  end;
  AOpts := Tmp;
  Result := True;
end;

procedure TStampForm.ApplyClick(Sender: TObject);
var
  Opts: TStampOptions;
  Err: string;
begin
  if not SyncMaster(True) then Exit;
  if not ReadStrict(Opts, Err) then
  begin
    UpdateHint(Err, True);
    ShowMessage(Err);
    Exit;
  end;
  SaveConfig;
  FOptions := Opts;
  FAction := taaApply;
  ModalResult := mrOk;
end;

procedure TStampForm.ExportClick(Sender: TObject);
var
  Opts: TStampOptions;
  Err: string;
begin
  if not SyncMaster(True) then Exit;
  if not ReadStrict(Opts, Err) then
  begin
    UpdateHint(Err, True);
    ShowMessage(Err);
    Exit;
  end;
  SaveConfig;
  FOptions := Opts;
  FAction := taaApplyExport;
  ModalResult := mrOk;
end;

function ShowStampDialog(AOwner: TComponent; AKind: TStampKind;
  APageCount, APageIndex: Integer; AGetPage: TStampGetPageImage;
  out AOptions: TStampOptions; out AAction: TStampApplyAction;
  AHasPos: Boolean; AInitX: Double; AInitY: Double): Boolean;
var
  F: TStampForm;
begin
  Result := False;
  AOptions := DefaultStampOptions(AKind);
  AAction := taaNone;
  if APageCount <= 0 then
  begin
    ShowMessage('请先导入扫描文档，再' + IfThen(AKind = skSeal, '加盖公章', '手写签字'));
    Exit;
  end;
  F := TStampForm.Create(AOwner);
  try
    F.FKind := AKind;
    F.FPageCount := APageCount;
    F.FPageIndex := ClampInt(APageIndex, 0, APageCount - 1);
    F.FGetPage := AGetPage;
    F.FPreviewBmp := nil;
    F.FMaster := nil;
    F.FAction := taaNone;
    F.BuildUI;
    F.LoadConfig;
    if AHasPos then
    begin
      F.FCenterX := ClampF(AInitX, 0.02, 0.98);
      F.FCenterY := ClampF(AInitY, 0.02, 0.98);
    end;
    F.FEdtImage.Text := F.FMasterPath;
    if AKind = skSeal then F.RefreshSealCombo(-1);
    F.UpdatePosLabel;
    F.RefreshPreview;
    if F.ShowModal = mrOk then
    begin
      AOptions := F.FOptions;
      AAction := F.FAction;
      Result := AAction <> taaNone;
    end;
  finally
    F.FMaster.Free;
    F.FPreviewBmp.Free;
    F.Free;
  end;
end;

end.
