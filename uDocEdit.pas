unit uDocEdit;

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, Forms, fpimage;

{ 在页面上直接叠加文字批注（纯文字，AColorIdx：0 黑 / 1 红 / 2 蓝 / 3 绿 / 4 橙），返回新图像由调用方释放 }
function AddTextMark(AImage: TFPCustomImage; const AText: string;
  AFontSize, APosIdx, AColorIdx: Integer; out AOut: TFPMemoryImage;
  out AError: string): Boolean;

{ 在页面指定像素位置（AAnchorX / AAnchorY 为文字块左上角）添加文字批注 }
function AddTextMarkAt(AImage: TFPCustomImage; const AText: string;
  AFontSize, AAnchorX, AAnchorY, AColorIdx: Integer; out AOut: TFPMemoryImage;
  out AError: string): Boolean;

{ 在页面上叠加热敏红章（双圆环 + 五角星 + 单位名称 + 印章文字） }
function AddSealMark(AImage: TFPCustomImage; const AOrgName, ASealText: string;
  ARadiusPct, APosIdx: Integer; out AOut: TFPMemoryImage; out AError: string): Boolean;

function PromptTextMark(AOwner: TComponent; out AText: string;
  out AFontSize, APosIdx, AColorIdx: Integer;
  AHasPoint: Boolean = False; APickX: Integer = 0; APickY: Integer = 0): Boolean;
function PromptSealMark(AOwner: TComponent; out AOrgName, ASealText: string;
  out ARadiusPct, APosIdx: Integer): Boolean;

{ 生成一枚只含红章的白底 PNG 图片（供「加盖公章」导入印章图片使用） }
function GenerateTextSealPng(const AOrgName, ASealText, AOutFile: string;
  out AError: string): Boolean;

{ 交互式图形/划线标注编辑器：像图片编辑一样，在页面上任意位置放置文字（可选颜色/字号），
  拖动画直线、箭头、矩形、椭圆、自由线（可选颜色/线宽），支持撤销/清空；
  应用后返回新图像由调用方释放，取消或未添加任何标注时返回 False }
function EditPageMarks(AOwner: TComponent; AImage: TFPCustomImage;
  out AOut: TFPMemoryImage; out AError: string): Boolean;

implementation

uses
  Math, IntfGraphics, Graphics, Controls, ExtCtrls, StdCtrls, Dialogs,
  uExporter, uFlatButton;

function FPCImageToBitmap(AImage: TFPCustomImage): TBitmap;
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

function BitmapToFPCImage(ABmp: TBitmap): TFPMemoryImage;
var
  X, Y: Integer;
  Intf: TLazIntfImage;
  Col: TFPColor;
begin
  Result := TFPMemoryImage.Create(ABmp.Width, ABmp.Height);
  Intf := ABmp.CreateIntfImage;
  try
    for Y := 0 to ABmp.Height - 1 do
      for X := 0 to ABmp.Width - 1 do
      begin
        Col := Intf.Colors[X, Y];
        Result.Colors[X, Y] := Col;
      end;
  finally
    Intf.Free;
  end;
end;

function AddTextMarkImpl(AImage: TFPCustomImage; const AText: string;
  AFontSize, APosIdx, AColorIdx: Integer; AUseAnchor: Boolean;
  AAnchorX, AAnchorY: Integer; out AOut: TFPMemoryImage;
  out AError: string): Boolean;
var
  Bmp: TBitmap;
  W, H, MarginX, MarginY, BoxW, BoxH, X0, Y0, I, MaxW, TW, TH, LineH, Off: Integer;
  Lines: TStringList;
  TextColor: TColor;
begin
  Result := False;
  AOut := nil;
  AError := '';
  if (AImage = nil) or (AImage.Width <= 0) or (AImage.Height <= 0) then
  begin
    AError := '没有可批注的页面图像';
    Exit;
  end;
  if Trim(AText) = '' then
  begin
    AError := '批注内容为空';
    Exit;
  end;
  if AFontSize < 8 then AFontSize := 8;
  if AFontSize > 160 then AFontSize := 160;
  W := AImage.Width;
  H := AImage.Height;
  Bmp := nil;
  Lines := TStringList.Create;
  try
    try
      Bmp := FPCImageToBitmap(AImage);
      Lines.Text := StringReplace(StringReplace(AText, #13#10, #10, [rfReplaceAll]),
        #13, #10, [rfReplaceAll]);
      Bmp.Canvas.Font.Name := 'Microsoft YaHei UI';
      Bmp.Canvas.Font.Height := -AFontSize;
      Bmp.Canvas.Font.Style := [];
      Bmp.Canvas.Font.Quality := fqAntialiased;
      { 测量批注文字块 }
      MaxW := 0;
      TH := 0;
      for I := 0 to Lines.Count - 1 do
      begin
        TW := Bmp.Canvas.TextWidth(Lines[I]);
        if TW > MaxW then MaxW := TW;
        TH := Bmp.Canvas.TextHeight('国');
      end;
      LineH := Max(AFontSize + 6, TH + 8);
      BoxW := Max(1, MaxW);
      BoxH := LineH * Max(1, Lines.Count);
      MarginX := Max(16, W div 24);
      MarginY := Max(16, H div 24);
      if AUseAnchor then
      begin
        X0 := AAnchorX;
        Y0 := AAnchorY;
      end
      else
      begin
        case APosIdx of
          1, 3: X0 := MarginX;
          4: X0 := (W - BoxW) div 2;
        else
          X0 := W - MarginX - BoxW; { 0 右下 / 2 右上 }
        end;
        case APosIdx of
          2, 3: Y0 := MarginY;
          4: Y0 := (H - BoxH) div 2;
        else
          Y0 := H - MarginY - BoxH; { 0 右下 / 1 左下 }
        end;
      end;
      if X0 < 4 then X0 := 4;
      if Y0 < 4 then Y0 := 4;
      if X0 + BoxW > W - 4 then X0 := Max(4, W - 4 - BoxW);
      if Y0 + BoxH > H - 4 then Y0 := Max(4, H - 4 - BoxH);

      case AColorIdx of
        1: TextColor := RGBToColor(200, 30, 30);
        2: TextColor := RGBToColor(24, 78, 190);
        3: TextColor := RGBToColor(20, 150, 60);
        4: TextColor := RGBToColor(230, 120, 20);
      else
        TextColor := RGBToColor(20, 20, 20);
      end;

      { 纯文字直接绘制到页面：先画白色描边，再画正文，保证在深色底纹上也可读 }
      Bmp.Canvas.Brush.Style := bsClear;
      Bmp.Canvas.Font.Name := 'Microsoft YaHei UI';
      Bmp.Canvas.Font.Height := -AFontSize;
      Bmp.Canvas.Font.Style := [];
      Bmp.Canvas.Font.Quality := fqAntialiased;
      Off := Max(1, AFontSize div 14);
      Bmp.Canvas.Font.Color := clWhite;
      for I := 0 to Lines.Count - 1 do
      begin
        Bmp.Canvas.TextOut(X0 - Off, Y0 + I * LineH, Lines[I]);
        Bmp.Canvas.TextOut(X0 + Off, Y0 + I * LineH, Lines[I]);
        Bmp.Canvas.TextOut(X0, Y0 + I * LineH - Off, Lines[I]);
        Bmp.Canvas.TextOut(X0, Y0 + I * LineH + Off, Lines[I]);
      end;
      Bmp.Canvas.Font.Color := TextColor;
      for I := 0 to Lines.Count - 1 do
        Bmp.Canvas.TextOut(X0, Y0 + I * LineH, Lines[I]);

      AOut := BitmapToFPCImage(Bmp);
      Result := True;
    except
      on E: Exception do
      begin
        AError := '添加批注失败：' + E.Message;
        FreeAndNil(AOut);
        Result := False;
      end;
    end;
  finally
    Lines.Free;
    Bmp.Free;
  end;
end;

function AddTextMark(AImage: TFPCustomImage; const AText: string;
  AFontSize, APosIdx, AColorIdx: Integer; out AOut: TFPMemoryImage;
  out AError: string): Boolean;
begin
  Result := AddTextMarkImpl(AImage, AText, AFontSize, APosIdx, AColorIdx,
    False, 0, 0, AOut, AError);
end;

function AddTextMarkAt(AImage: TFPCustomImage; const AText: string;
  AFontSize, AAnchorX, AAnchorY, AColorIdx: Integer; out AOut: TFPMemoryImage;
  out AError: string): Boolean;
begin
  Result := AddTextMarkImpl(AImage, AText, AFontSize, 0, AColorIdx,
    True, AAnchorX, AAnchorY, AOut, AError);
end;

procedure DrawFittedCentered(C: TCanvas; const S: string; CX, CY, MaxW,
  StartSize: Integer; Bold: Boolean; AColor: TColor);
var
  Sz, TW, TH: Integer;
begin
  if Trim(S) = '' then Exit;
  Sz := Max(8, StartSize);
  repeat
    C.Font.Name := 'Microsoft YaHei UI';
    C.Font.Height := -Sz;
    C.Font.Quality := fqAntialiased;
    if Bold then C.Font.Style := [fsBold] else C.Font.Style := [];
    TW := C.TextWidth(S);
    if TW <= MaxW then Break;
    Dec(Sz);
  until Sz <= 8;
  TH := C.TextHeight('国');
  C.Font.Color := AColor;
  C.Brush.Style := bsClear;
  C.TextOut(CX - TW div 2, CY - TH div 2, S);
end;

function AddSealMark(AImage: TFPCustomImage; const AOrgName, ASealText: string;
  ARadiusPct, APosIdx: Integer; out AOut: TFPMemoryImage; out AError: string): Boolean;
var
  Bmp: TBitmap;
  W, H, R, CX, CY, I: Integer;
  Pts: array[0..9] of TPoint;
  Ang, OuterR, InnerR: Double;
  Red: TColor;
begin
  Result := False;
  AOut := nil;
  AError := '';
  if (AImage = nil) or (AImage.Width <= 0) or (AImage.Height <= 0) then
  begin
    AError := '没有可盖章的页面图像';
    Exit;
  end;
  if ARadiusPct < 5 then ARadiusPct := 5;
  if ARadiusPct > 35 then ARadiusPct := 35;
  W := AImage.Width;
  H := AImage.Height;
  R := Round(Min(W, H) * ARadiusPct / 100.0);
  R := Max(24, R);
  if R > Min(W, H) div 2 - 4 then R := Max(24, Min(W, H) div 2 - 4);
  case APosIdx of
    1: begin CX := Round(W * 0.20); CY := Round(H * 0.80); end;
    2: begin CX := Round(W * 0.80); CY := Round(H * 0.20); end;
    3: begin CX := Round(W * 0.20); CY := Round(H * 0.20); end;
    4: begin CX := Round(W * 0.50); CY := Round(H * 0.50); end;
  else
    begin CX := Round(W * 0.80); CY := Round(H * 0.80); end;
  end;
  CX := Max(R + 4, Min(W - R - 4, CX));
  CY := Max(R + 4, Min(H - R - 4, CY));

  Bmp := nil;
  try
    try
      Bmp := FPCImageToBitmap(AImage);
      Red := RGBToColor(205, 30, 30);

      { 外圆环 + 内细圆环 }
      Bmp.Canvas.Brush.Style := bsClear;
      Bmp.Canvas.Pen.Style := psSolid;
      Bmp.Canvas.Pen.Color := Red;
      Bmp.Canvas.Pen.Width := Max(3, Round(R * 0.055));
      Bmp.Canvas.Ellipse(CX - R, CY - R, CX + R, CY + R);
      Bmp.Canvas.Pen.Width := Max(1, Round(R * 0.015));
      Bmp.Canvas.Ellipse(CX - Round(R * 0.86), CY - Round(R * 0.86),
        CX + Round(R * 0.86), CY + Round(R * 0.86));

      { 五角星 }
      OuterR := R * 0.26;
      InnerR := R * 0.11;
      for I := 0 to 9 do
      begin
        Ang := -Pi / 2 + I * Pi / 5;
        if (I mod 2) = 0 then
        begin
          Pts[I].X := CX + Round(OuterR * Cos(Ang));
          Pts[I].Y := (CY - Round(R * 0.04)) + Round(OuterR * Sin(Ang));
        end
        else
        begin
          Pts[I].X := CX + Round(InnerR * Cos(Ang));
          Pts[I].Y := (CY - Round(R * 0.04)) + Round(InnerR * Sin(Ang));
        end;
      end;
      Bmp.Canvas.Brush.Style := bsSolid;
      Bmp.Canvas.Brush.Color := Red;
      Bmp.Canvas.Pen.Style := psSolid;
      Bmp.Canvas.Pen.Color := Red;
      Bmp.Canvas.Pen.Width := 1;
      Bmp.Canvas.Polygon(Pts);

      { 单位名称（环内上方）与印章文字（环内下方） }
      DrawFittedCentered(Bmp.Canvas, Trim(AOrgName), CX, CY - Round(R * 0.50),
        Round(R * 1.50), Max(8, Round(R * 0.30)), False, Red);
      DrawFittedCentered(Bmp.Canvas, Trim(ASealText), CX, CY + Round(R * 0.46),
        Round(R * 1.55), Max(9, Round(R * 0.33)), True, Red);

      AOut := BitmapToFPCImage(Bmp);
      Result := True;
    except
      on E: Exception do
      begin
        AError := '盖章失败：' + E.Message;
        FreeAndNil(AOut);
        Result := False;
      end;
    end;
  finally
    Bmp.Free;
  end;
end;

function GenerateTextSealPng(const AOrgName, ASealText, AOutFile: string;
  out AError: string): Boolean;
var
  Base, Marked: TFPMemoryImage;
  X, Y: Integer;
begin
  Result := False;
  AError := '';
  Base := TFPMemoryImage.Create(640, 640);
  Marked := nil;
  try
    for Y := 0 to Base.Height - 1 do
      for X := 0 to Base.Width - 1 do
        Base.Colors[X, Y] := FPColor(65535, 65535, 65535, 65535);
    if not AddSealMark(Base, AOrgName, ASealText, 45, 4, Marked, AError) then Exit;
    try
      Result := SaveImageAsFile(Marked, AOutFile, AError);
    finally
      Marked.Free;
    end;
  finally
    Base.Free;
  end;
end;

function PromptTextMark(AOwner: TComponent; out AText: string;
  out AFontSize, APosIdx, AColorIdx: Integer;
  AHasPoint: Boolean; APickX, APickY: Integer): Boolean;
var
  Dlg: TForm;
  L: TLabel;
  Memo: TMemo;
  EdtSize: TEdit;
  CmbPos, CmbColor: TComboBox;
  BtnOk, BtnCancel: TFlatButton;
begin
  Result := False;
  AText := '';
  AFontSize := 28;
  APosIdx := 0;
  AColorIdx := 1;
  Dlg := TForm.CreateNew(AOwner);
  try
    if AOwner is TForm then Dlg.Font.Assign(TForm(AOwner).Font);
    Dlg.Caption := '添加批注';
    Dlg.BorderStyle := bsDialog;
    Dlg.Position := poOwnerFormCenter;
    Dlg.ClientWidth := 440;
    Dlg.ClientHeight := 236;

    L := TLabel.Create(Dlg);
    L.Parent := Dlg;
    L.SetBounds(16, 14, 380, 18);
    if AHasPoint then
      L.Caption := Format('批注内容（将绘制在页面点选位置 X=%d, Y=%d）', [APickX, APickY])
    else
      L.Caption := '批注内容（可多行，文字会直接写进页面并随 PDF 保存）';

    Memo := TMemo.Create(Dlg);
    Memo.Parent := Dlg;
    Memo.SetBounds(16, 36, 408, 88);
    Memo.ScrollBars := ssVertical;

    L := TLabel.Create(Dlg);
    L.Parent := Dlg;
    L.SetBounds(16, 138, 80, 18);
    L.Caption := '字号（像素）';

    EdtSize := TEdit.Create(Dlg);
    EdtSize.Parent := Dlg;
    EdtSize.SetBounds(16, 158, 64, 26);
    EdtSize.Text := '28';

    L := TLabel.Create(Dlg);
    L.Parent := Dlg;
    L.SetBounds(110, 138, 150, 18);
    if AHasPoint then
      L.Caption := '位置：画布点选处'
    else
      L.Caption := '位置';

    CmbPos := TComboBox.Create(Dlg);
    CmbPos.Parent := Dlg;
    CmbPos.Style := csDropDownList;
    CmbPos.SetBounds(110, 158, 150, 26);
    CmbPos.Items.Add('右下角');
    CmbPos.Items.Add('左下角');
    CmbPos.Items.Add('右上角');
    CmbPos.Items.Add('左上角');
    CmbPos.Items.Add('居中');
    CmbPos.ItemIndex := 0;
    CmbPos.Visible := not AHasPoint;

    L := TLabel.Create(Dlg);
    L.Parent := Dlg;
    L.SetBounds(286, 138, 60, 18);
    L.Caption := '颜色';

    CmbColor := TComboBox.Create(Dlg);
    CmbColor.Parent := Dlg;
    CmbColor.Style := csDropDownList;
    CmbColor.SetBounds(286, 158, 100, 26);
    CmbColor.Items.Add('黑色');
    CmbColor.Items.Add('红色');
    CmbColor.Items.Add('蓝色');
    CmbColor.Items.Add('绿色');
    CmbColor.Items.Add('橙色');
    CmbColor.ItemIndex := 1;

    BtnOk := TFlatButton.Create(Dlg);
    BtnOk.Parent := Dlg;
    BtnOk.SetBounds(252, 190, 84, 32);
    BtnOk.Caption := '确定';
    BtnOk.Radius := 6;
    BtnOk.FontHeight := -13;
    StyleFlatButton(BtnOk, True);
    BtnOk.Default := True;
    BtnOk.ModalResult := mrOk;

    BtnCancel := TFlatButton.Create(Dlg);
    BtnCancel.Parent := Dlg;
    BtnCancel.SetBounds(344, 190, 80, 32);
    BtnCancel.Caption := '取消';
    BtnCancel.Radius := 6;
    BtnCancel.FontHeight := -13;
    StyleFlatButton(BtnCancel, False);
    BtnCancel.Cancel := True;
    BtnCancel.ModalResult := mrCancel;

    Dlg.ActiveControl := Memo;
    Dlg.ShowModal;
    if Dlg.ModalResult <> mrOk then Exit;
    AText := Trim(Memo.Text);
    if AText = '' then Exit;
    AFontSize := StrToIntDef(Trim(EdtSize.Text), 28);
    if AFontSize < 8 then AFontSize := 8;
    if AFontSize > 160 then AFontSize := 160;
    APosIdx := Max(0, CmbPos.ItemIndex);
    AColorIdx := Max(0, CmbColor.ItemIndex);
    Result := True;
  finally
    Dlg.Free;
  end;
end;

function PromptSealMark(AOwner: TComponent; out AOrgName, ASealText: string;
  out ARadiusPct, APosIdx: Integer): Boolean;
var
  Dlg: TForm;
  L: TLabel;
  EdtOrg, EdtSeal, EdtRadius: TEdit;
  CmbPos: TComboBox;
  BtnOk, BtnCancel: TButton;
begin
  Result := False;
  AOrgName := '';
  ASealText := '合同专用章';
  ARadiusPct := 16;
  APosIdx := 0;
  Dlg := TForm.CreateNew(AOwner);
  try
    if AOwner is TForm then Dlg.Font.Assign(TForm(AOwner).Font);
    Dlg.Caption := '加盖印章（电子红章）';
    Dlg.BorderStyle := bsDialog;
    Dlg.Position := poOwnerFormCenter;
    Dlg.ClientWidth := 460;
    Dlg.ClientHeight := 304;

    L := TLabel.Create(Dlg);
    L.Parent := Dlg;
    L.SetBounds(16, 14, 380, 18);
    L.Caption := '单位 / 公司名称（环内上方，可留空），会直接绘制到当前页面';

    EdtOrg := TEdit.Create(Dlg);
    EdtOrg.Parent := Dlg;
    EdtOrg.SetBounds(16, 36, 428, 26);
    EdtOrg.Text := '';

    L := TLabel.Create(Dlg);
    L.Parent := Dlg;
    L.SetBounds(16, 78, 300, 18);
    L.Caption := '印章文字（如：合同专用章 / 公章 / 财务专用章）';

    EdtSeal := TEdit.Create(Dlg);
    EdtSeal.Parent := Dlg;
    EdtSeal.SetBounds(16, 100, 428, 26);
    EdtSeal.Text := '合同专用章';

    L := TLabel.Create(Dlg);
    L.Parent := Dlg;
    L.SetBounds(16, 144, 200, 18);
    L.Caption := '印章大小（占页面短边 %）';

    EdtRadius := TEdit.Create(Dlg);
    EdtRadius.Parent := Dlg;
    EdtRadius.SetBounds(16, 166, 70, 26);
    EdtRadius.Text := '16';

    L := TLabel.Create(Dlg);
    L.Parent := Dlg;
    L.SetBounds(120, 144, 60, 18);
    L.Caption := '位置';

    CmbPos := TComboBox.Create(Dlg);
    CmbPos.Parent := Dlg;
    CmbPos.Style := csDropDownList;
    CmbPos.SetBounds(120, 166, 150, 26);
    CmbPos.Items.Add('右下角');
    CmbPos.Items.Add('左下角');
    CmbPos.Items.Add('右上角');
    CmbPos.Items.Add('左上角');
    CmbPos.Items.Add('居中');
    CmbPos.ItemIndex := 0;

    BtnOk := TButton.Create(Dlg);
    BtnOk.Parent := Dlg;
    BtnOk.SetBounds(256, 254, 84, 32);
    BtnOk.Caption := '盖章';
    BtnOk.Default := True;
    BtnOk.ModalResult := mrOk;

    BtnCancel := TButton.Create(Dlg);
    BtnCancel.Parent := Dlg;
    BtnCancel.SetBounds(348, 254, 80, 32);
    BtnCancel.Caption := '取消';
    BtnCancel.Cancel := True;
    BtnCancel.ModalResult := mrCancel;

    Dlg.ActiveControl := EdtOrg;
    Dlg.ShowModal;
    if Dlg.ModalResult <> mrOk then Exit;
    AOrgName := Trim(EdtOrg.Text);
    ASealText := Trim(EdtSeal.Text);
    if ASealText = '' then ASealText := '合同专用章';
    ARadiusPct := StrToIntDef(Trim(EdtRadius.Text), 16);
    if ARadiusPct < 5 then ARadiusPct := 5;
    if ARadiusPct > 35 then ARadiusPct := 35;
    APosIdx := Max(0, CmbPos.ItemIndex);
    Result := True;
  finally
    Dlg.Free;
  end;
end;

{ ==================== 图形 / 划线标注编辑器 ==================== }

type
  TMarkKind = (mkText, mkLine, mkArrow, mkRect, mkEllipse, mkFree);

  TMarkItem = record
    Kind: TMarkKind;
    X1, Y1, X2, Y2: Integer;
    Text: string;
    FontSize: Integer;
    LineColor: TColor;
    LineWidth: Integer;
    Points: array of TPoint;
  end;

const
  MarkToolCaps: array[TMarkKind] of string =
    ('文字', '直线', '箭头', '矩形', '椭圆', '自由线');
  MarkColorCaps: array[0..4] of string =
    ('黑色', '红色', '蓝色', '绿色', '橙色');

function MarkColorValue(AIdx: Integer): TColor;
begin
  case AIdx of
    0: Result := RGBToColor(20, 20, 20);
    1: Result := RGBToColor(200, 30, 30);
    2: Result := RGBToColor(24, 78, 190);
    3: Result := RGBToColor(20, 150, 60);
    4: Result := RGBToColor(230, 120, 20);
  else
    Result := RGBToColor(200, 30, 30);
  end;
end;

type
  TMarkEditorForm = class(TForm)
  private
    FBaseBmp, FWorkBmp: TBitmap;
    FImgW, FImgH: Integer;
    FPaint: TPaintBox;
    FBtnTools: array[TMarkKind] of TButton;
    FEdtSize, FEdtWidth, FEdtText: TEdit;
    FCmbColor: TComboBox;
    FBtnUndo, FBtnClear, FBtnOk, FBtnCancel: TButton;
    FLblHint: TLabel;
    FMarkCount: Integer;
    FMarks: array of TMarkItem;
    FTool: TMarkKind;
    FDragging: Boolean;
    FDragStart, FDragCur: TPoint;
    FFreePts: array of TPoint;
    FFreeCount: Integer;
    FScale: Double;
    FOffX, FOffY: Integer;
    procedure PaintBoxPaint(Sender: TObject);
    procedure PaintBoxMouseDown(Sender: TObject; Button: TMouseButton;
      Shift: TShiftState; X, Y: Integer);
    procedure PaintBoxMouseMove(Sender: TObject; Shift: TShiftState;
      X, Y: Integer);
    procedure PaintBoxMouseUp(Sender: TObject; Button: TMouseButton;
      Shift: TShiftState; X, Y: Integer);
    procedure ToolBtnClick(Sender: TObject);
    procedure UndoClick(Sender: TObject);
    procedure ClearClick(Sender: TObject);
    procedure OkClick(Sender: TObject);
    procedure BuildUI;
    procedure InitFromImage(AImage: TFPCustomImage);
    function CurrentColor: TColor;
    function CurrentFontSize: Integer;
    function CurrentWidth: Integer;
    procedure UpdateToolButtons;
    procedure RedrawWork;
    procedure DrawOneMark(C: TCanvas; const M: TMarkItem);
    procedure CommitMark(const M: TMarkItem);
    function PaintToImg(X, Y: Integer): TPoint;
  public
    destructor Destroy; override;
  end;

destructor TMarkEditorForm.Destroy;
begin
  FBaseBmp.Free;
  FWorkBmp.Free;
  SetLength(FMarks, 0);
  inherited Destroy;
end;

function TMarkEditorForm.CurrentColor: TColor;
begin
  if FCmbColor = nil then
    Result := RGBToColor(200, 30, 30)
  else
    Result := MarkColorValue(Max(0, FCmbColor.ItemIndex));
end;

function TMarkEditorForm.CurrentFontSize: Integer;
begin
  Result := StrToIntDef(Trim(FEdtSize.Text), 28);
  if Result < 8 then Result := 8;
  if Result > 200 then Result := 200;
end;

function TMarkEditorForm.CurrentWidth: Integer;
begin
  Result := StrToIntDef(Trim(FEdtWidth.Text), 4);
  if Result < 1 then Result := 1;
  if Result > 30 then Result := 30;
end;

procedure TMarkEditorForm.BuildUI;
var
  L: TLabel;
  I: TMarkKind;
  K: Integer;
begin
  Caption := '图形 / 划线标注 — 直接在页面上添加文字、图形与线条';
  BorderStyle := bsSizeable;
  BorderIcons := [biSystemMenu, biMinimize, biMaximize];
  Position := poOwnerFormCenter;
  Constraints.MinWidth := 960;
  Constraints.MinHeight := 640;
  ClientWidth := 1200;
  ClientHeight := 840;
  Color := clWhite;

  { 第一行：工具按钮 + 颜色 + 字号 + 线宽 }
  L := TLabel.Create(Self);
  L.Parent := Self;
  L.SetBounds(12, 18, 32, 18);
  L.Caption := '工具';
  for I := Low(TMarkKind) to High(TMarkKind) do
  begin
    FBtnTools[I] := TButton.Create(Self);
    FBtnTools[I].Parent := Self;
    FBtnTools[I].SetBounds(48 + Ord(I) * 70, 10, 66, 28);
    FBtnTools[I].Caption := MarkToolCaps[I];
    FBtnTools[I].Tag := Ord(I);
    FBtnTools[I].OnClick := @ToolBtnClick;
  end;

  L := TLabel.Create(Self);
  L.Parent := Self;
  L.SetBounds(478, 18, 32, 18);
  L.Caption := '颜色';
  FCmbColor := TComboBox.Create(Self);
  FCmbColor.Parent := Self;
  FCmbColor.Style := csDropDownList;
  FCmbColor.SetBounds(514, 11, 90, 26);
  for K := 0 to 4 do
    FCmbColor.Items.Add(MarkColorCaps[K]);
  FCmbColor.ItemIndex := 1;

  L := TLabel.Create(Self);
  L.Parent := Self;
  L.SetBounds(618, 18, 52, 18);
  L.Caption := '字号';
  FEdtSize := TEdit.Create(Self);
  FEdtSize.Parent := Self;
  FEdtSize.SetBounds(656, 12, 48, 26);
  FEdtSize.Text := '28';

  L := TLabel.Create(Self);
  L.Parent := Self;
  L.SetBounds(716, 18, 32, 18);
  L.Caption := '线宽';
  FEdtWidth := TEdit.Create(Self);
  FEdtWidth.Parent := Self;
  FEdtWidth.SetBounds(752, 12, 46, 26);
  FEdtWidth.Text := '4';

  { 第二行：文字内容 + 撤销 / 清空 }
  L := TLabel.Create(Self);
  L.Parent := Self;
  L.SetBounds(12, 54, 60, 18);
  L.Caption := '文字内容';
  FEdtText := TEdit.Create(Self);
  FEdtText.Parent := Self;
  FEdtText.SetBounds(78, 48, 906, 26);
  FEdtText.Anchors := [akTop, akLeft, akRight];
  FEdtText.Text := '';

  FBtnUndo := TButton.Create(Self);
  FBtnUndo.Parent := Self;
  FBtnUndo.SetBounds(998, 46, 90, 28);
  FBtnUndo.Anchors := [akTop, akRight];
  FBtnUndo.Caption := '撤销上一步';
  FBtnUndo.OnClick := @UndoClick;

  FBtnClear := TButton.Create(Self);
  FBtnClear.Parent := Self;
  FBtnClear.SetBounds(1098, 46, 90, 28);
  FBtnClear.Anchors := [akTop, akRight];
  FBtnClear.Caption := '清空标注';
  FBtnClear.OnClick := @ClearClick;

  { 预览画布（随窗口拉伸 / 最大化自动铺满剩余空间） }
  FPaint := TPaintBox.Create(Self);
  FPaint.Parent := Self;
  FPaint.SetBounds(12, 88, 1176, 702);
  FPaint.Anchors := [akTop, akLeft, akRight, akBottom];
  FPaint.OnPaint := @PaintBoxPaint;
  FPaint.OnMouseDown := @PaintBoxMouseDown;
  FPaint.OnMouseMove := @PaintBoxMouseMove;
  FPaint.OnMouseUp := @PaintBoxMouseUp;

  FLblHint := TLabel.Create(Self);
  FLblHint.Parent := Self;
  FLblHint.SetBounds(14, 794, 940, 20);
  FLblHint.Anchors := [akLeft, akBottom];
  FLblHint.Caption := '';

  FBtnOk := TButton.Create(Self);
  FBtnOk.Parent := Self;
  FBtnOk.SetBounds(1080, 788, 108, 32);
  FBtnOk.Anchors := [akRight, akBottom];
  FBtnOk.Caption := '应用到页面';
  FBtnOk.OnClick := @OkClick;

  FBtnCancel := TButton.Create(Self);
  FBtnCancel.Parent := Self;
  FBtnCancel.SetBounds(986, 788, 84, 32);
  FBtnCancel.Anchors := [akRight, akBottom];
  FBtnCancel.Caption := '取消';
  FBtnCancel.Cancel := True;
  FBtnCancel.ModalResult := mrCancel;
end;

procedure TMarkEditorForm.UpdateToolButtons;
var
  I: TMarkKind;
begin
  for I := Low(TMarkKind) to High(TMarkKind) do
    if FBtnTools[I] <> nil then
      if I = FTool then
        FBtnTools[I].Font.Style := [fsBold]
      else
        FBtnTools[I].Font.Style := [];
  if FLblHint <> nil then
  begin
    case FTool of
      mkText:
        FLblHint.Caption := '文字：先在“文字内容”输入文字，再在页面上单击放置（颜色/字号可调）；可连续添加多处文字。';
      mkLine:
        FLblHint.Caption := '直线：在页面上按住鼠标拖动绘制（颜色/线宽可调），可用来划线、下划线。';
      mkArrow:
        FLblHint.Caption := '箭头：在页面上按住鼠标从起点拖到终点（颜色/线宽可调）。';
      mkRect:
        FLblHint.Caption := '矩形：在页面上按住鼠标拖动绘制矩形框（颜色/线宽可调）。';
      mkEllipse:
        FLblHint.Caption := '椭圆/圆：在页面上按住鼠标拖动绘制（颜色/线宽可调）。';
      mkFree:
        FLblHint.Caption := '自由线：在页面上按住鼠标手绘划线（颜色/线宽可调）。';
    end;
  end;
end;

procedure TMarkEditorForm.InitFromImage(AImage: TFPCustomImage);
begin
  FImgW := AImage.Width;
  FImgH := AImage.Height;
  FBaseBmp := FPCImageToBitmap(AImage);
  FWorkBmp := TBitmap.Create;
  FWorkBmp.SetSize(FImgW, FImgH);
  FWorkBmp.Canvas.CopyRect(Rect(0, 0, FImgW, FImgH),
    FBaseBmp.Canvas, Rect(0, 0, FImgW, FImgH));
  FMarkCount := 0;
  FTool := mkText;
  FDragging := False;
  FFreeCount := 0;
  FScale := 0;
  BuildUI;
  UpdateToolButtons;
end;

procedure TMarkEditorForm.RedrawWork;
var
  I: Integer;
begin
  if FWorkBmp = nil then Exit;
  FWorkBmp.Canvas.Brush.Style := bsSolid;
  FWorkBmp.Canvas.Brush.Color := clWhite;
  FWorkBmp.Canvas.FillRect(Rect(0, 0, FImgW, FImgH));
  FWorkBmp.Canvas.Draw(0, 0, FBaseBmp);
  for I := 0 to FMarkCount - 1 do
    DrawOneMark(FWorkBmp.Canvas, FMarks[I]);
  if FPaint <> nil then
    FPaint.Invalidate;
end;

procedure TMarkEditorForm.DrawOneMark(C: TCanvas; const M: TMarkItem);
var
  Lines: TStringList;
  I, Off, LX, LY, LineH, TH, ALen, X1, Y1, X2, Y2: Integer;
  Ang: Double;
begin
  C.Pen.Style := psSolid;
  C.Pen.Mode := pmCopy;
  C.Pen.Color := M.LineColor;
  C.Pen.Width := Max(1, M.LineWidth);
  C.Brush.Style := bsClear;

  case M.Kind of
    mkText:
      begin
        Lines := TStringList.Create;
        try
          Lines.Text := StringReplace(StringReplace(M.Text, #13#10, #10,
            [rfReplaceAll]), #13, #10, [rfReplaceAll]);
          C.Brush.Style := bsClear;
          C.Font.Name := 'Microsoft YaHei UI';
          C.Font.Height := -M.FontSize;
          C.Font.Style := [];
          C.Font.Quality := fqAntialiased;
          TH := C.TextHeight('国');
          LineH := Max(M.FontSize + 6, TH + 8);
          Off := Max(1, M.FontSize div 14);
          LX := M.X1;
          LY := M.Y1;
          if LX < 2 then LX := 2;
          if LY < 2 then LY := 2;
          if LX > FImgW - 8 then LX := FImgW - 8;
          if LY > FImgH - 8 then LY := FImgH - 8;
          { 白色细描边 + 彩色正文，保证在深色底纹上也清晰 }
          C.Font.Color := clWhite;
          for I := 0 to Lines.Count - 1 do
          begin
            C.TextOut(LX - Off, LY + I * LineH, Lines[I]);
            C.TextOut(LX + Off, LY + I * LineH, Lines[I]);
            C.TextOut(LX, LY + I * LineH - Off, Lines[I]);
            C.TextOut(LX, LY + I * LineH + Off, Lines[I]);
          end;
          C.Font.Color := M.LineColor;
          for I := 0 to Lines.Count - 1 do
            C.TextOut(LX, LY + I * LineH, Lines[I]);
        finally
          Lines.Free;
        end;
      end;
    mkLine:
      begin
        C.MoveTo(M.X1, M.Y1);
        C.LineTo(M.X2, M.Y2);
      end;
    mkArrow:
      begin
        C.MoveTo(M.X1, M.Y1);
        C.LineTo(M.X2, M.Y2);
        ALen := Max(12, M.LineWidth * 4);
        Ang := ArcTan2(M.Y1 - M.Y2, M.X1 - M.X2);
        C.MoveTo(M.X2, M.Y2);
        C.LineTo(M.X2 + Round(ALen * Cos(Ang + 0.45)),
          M.Y2 + Round(ALen * Sin(Ang + 0.45)));
        C.MoveTo(M.X2, M.Y2);
        C.LineTo(M.X2 + Round(ALen * Cos(Ang - 0.45)),
          M.Y2 + Round(ALen * Sin(Ang - 0.45)));
      end;
    mkRect, mkEllipse:
      begin
        X1 := Min(M.X1, M.X2);
        Y1 := Min(M.Y1, M.Y2);
        X2 := Max(M.X1, M.X2);
        Y2 := Max(M.Y1, M.Y2);
        C.Brush.Style := bsClear;
        if M.Kind = mkRect then
          C.Rectangle(X1, Y1, X2 + 1, Y2 + 1)
        else
          C.Ellipse(X1, Y1, X2 + 1, Y2 + 1);
      end;
    mkFree:
      begin
        if Length(M.Points) >= 2 then
        begin
          C.MoveTo(M.Points[0].X, M.Points[0].Y);
          for I := 1 to High(M.Points) do
            C.LineTo(M.Points[I].X, M.Points[I].Y);
        end;
      end;
  end;
end;

procedure TMarkEditorForm.CommitMark(const M: TMarkItem);
begin
  if FMarkCount >= Length(FMarks) then
    SetLength(FMarks, FMarkCount + 16);
  FMarks[FMarkCount] := M;
  Inc(FMarkCount);
  RedrawWork;
end;

procedure TMarkEditorForm.PaintBoxPaint(Sender: TObject);
var
  DW, DH: Integer;
  Dest: TRect;
  PM: TMarkItem;
  I: Integer;
begin
  if (FWorkBmp = nil) or (FImgW <= 0) or (FImgH <= 0) then Exit;
  DW := FPaint.ClientWidth;
  DH := FPaint.ClientHeight;
  if (DW <= 0) or (DH <= 0) then Exit;
  if (DW / FImgW) < (DH / FImgH) then
    FScale := DW / FImgW
  else
    FScale := DH / FImgH;
  if FScale <= 0 then FScale := 1;
  DW := Round(FImgW * FScale);
  DH := Round(FImgH * FScale);
  FOffX := (FPaint.ClientWidth - DW) div 2;
  FOffY := (FPaint.ClientHeight - DH) div 2;
  Dest := Rect(FOffX, FOffY, FOffX + DW, FOffY + DH);
  FPaint.Canvas.Brush.Style := bsSolid;
  FPaint.Canvas.Brush.Color := TColor($00E6E2DE);
  FPaint.Canvas.FillRect(FPaint.ClientRect);
  FPaint.Canvas.StretchDraw(Dest, FWorkBmp);

  if FDragging then
  begin
    PM.Kind := FTool;
    PM.Text := '';
    PM.FontSize := CurrentFontSize;
    PM.LineColor := CurrentColor;
    PM.LineWidth := Max(1, Round(CurrentWidth * FScale));
    PM.X1 := FOffX + Round(FDragStart.X * FScale);
    PM.Y1 := FOffY + Round(FDragStart.Y * FScale);
    PM.X2 := FOffX + Round(FDragCur.X * FScale);
    PM.Y2 := FOffY + Round(FDragCur.Y * FScale);
    SetLength(PM.Points, 0);
    if FTool = mkFree then
    begin
      SetLength(PM.Points, FFreeCount);
      for I := 0 to FFreeCount - 1 do
      begin
        PM.Points[I].X := FOffX + Round(FFreePts[I].X * FScale);
        PM.Points[I].Y := FOffY + Round(FFreePts[I].Y * FScale);
      end;
    end;
    DrawOneMark(FPaint.Canvas, PM);
  end;
end;

function TMarkEditorForm.PaintToImg(X, Y: Integer): TPoint;
begin
  if FScale <= 0 then PaintBoxPaint(nil);
  if FScale <= 0 then FScale := 1;
  Result.X := Round((X - FOffX) / FScale);
  Result.Y := Round((Y - FOffY) / FScale);
  if Result.X < 0 then Result.X := 0;
  if Result.X > FImgW - 1 then Result.X := FImgW - 1;
  if Result.Y < 0 then Result.Y := 0;
  if Result.Y > FImgH - 1 then Result.Y := FImgH - 1;
end;

procedure TMarkEditorForm.PaintBoxMouseDown(Sender: TObject;
  Button: TMouseButton; Shift: TShiftState; X, Y: Integer);
var
  IP: TPoint;
  M: TMarkItem;
begin
  if Button <> mbLeft then Exit;
  IP := PaintToImg(X, Y);
  if FTool = mkText then
  begin
    if Trim(FEdtText.Text) = '' then
    begin
      FLblHint.Caption := '请先在“文字内容”框输入文字，再在页面上单击放置';
      Exit;
    end;
    M.Kind := mkText;
    M.X1 := IP.X;
    M.Y1 := IP.Y;
    M.X2 := IP.X;
    M.Y2 := IP.Y;
    M.Text := Trim(FEdtText.Text);
    M.FontSize := CurrentFontSize;
    M.LineColor := CurrentColor;
    M.LineWidth := CurrentWidth;
    SetLength(M.Points, 0);
    CommitMark(M);
    FLblHint.Caption := Format('已添加文字（%dpx），可继续添加或点“应用到页面”', [M.FontSize]);
  end
  else
  begin
    FDragging := True;
    FDragStart := IP;
    FDragCur := IP;
    if FTool = mkFree then
    begin
      SetLength(FFreePts, 4096);
      FFreePts[0] := IP;
      FFreeCount := 1;
    end;
    FPaint.Invalidate;
  end;
end;

procedure TMarkEditorForm.PaintBoxMouseMove(Sender: TObject;
  Shift: TShiftState; X, Y: Integer);
var
  IP: TPoint;
begin
  if not FDragging then Exit;
  IP := PaintToImg(X, Y);
  FDragCur := IP;
  if FTool = mkFree then
  begin
    if (FFreeCount = 0) or
       (Abs(IP.X - FFreePts[FFreeCount - 1].X) >= 2) or
       (Abs(IP.Y - FFreePts[FFreeCount - 1].Y) >= 2) then
    begin
      if FFreeCount >= Length(FFreePts) then
        SetLength(FFreePts, FFreeCount * 2);
      if FFreeCount > 0 then
      begin
        FFreePts[FFreeCount] := IP;
        Inc(FFreeCount);
      end;
    end;
  end;
  FPaint.Invalidate;
end;

procedure TMarkEditorForm.PaintBoxMouseUp(Sender: TObject;
  Button: TMouseButton; Shift: TShiftState; X, Y: Integer);
var
  IP: TPoint;
  M: TMarkItem;
begin
  if Button <> mbLeft then Exit;
  if not FDragging then Exit;
  FDragging := False;
  IP := PaintToImg(X, Y);
  FDragCur := IP;
  if FTool = mkFree then
  begin
    if FFreeCount >= 2 then
    begin
      M.Kind := mkFree;
      M.X1 := FFreePts[0].X;
      M.Y1 := FFreePts[0].Y;
      M.X2 := FFreePts[FFreeCount - 1].X;
      M.Y2 := FFreePts[FFreeCount - 1].Y;
      M.Text := '';
      M.FontSize := 0;
      M.LineColor := CurrentColor;
      M.LineWidth := CurrentWidth;
      M.Points := Copy(FFreePts, 0, FFreeCount);
      CommitMark(M);
      FLblHint.Caption := Format('已添加自由线（%d 个点），可继续绘制或点“应用到页面”',
        [FFreeCount]);
    end;
  end
  else
  begin
    if (Abs(IP.X - FDragStart.X) >= 4) or (Abs(IP.Y - FDragStart.Y) >= 4) then
    begin
      M.Kind := FTool;
      M.X1 := FDragStart.X;
      M.Y1 := FDragStart.Y;
      M.X2 := IP.X;
      M.Y2 := IP.Y;
      M.Text := '';
      M.FontSize := 0;
      M.LineColor := CurrentColor;
      M.LineWidth := CurrentWidth;
      SetLength(M.Points, 0);
      CommitMark(M);
      FLblHint.Caption := Format('已添加%s，可继续绘制或点“应用到页面”',
        [MarkToolCaps[FTool]]);
    end;
  end;
  FFreeCount := 0;
  FPaint.Invalidate;
end;

procedure TMarkEditorForm.ToolBtnClick(Sender: TObject);
begin
  FTool := TMarkKind(TButton(Sender).Tag);
  UpdateToolButtons;
end;

procedure TMarkEditorForm.UndoClick(Sender: TObject);
begin
  if FMarkCount > 0 then
  begin
    Dec(FMarkCount);
    RedrawWork;
  end;
end;

procedure TMarkEditorForm.ClearClick(Sender: TObject);
begin
  if FMarkCount > 0 then
  begin
    FMarkCount := 0;
    RedrawWork;
  end;
end;

procedure TMarkEditorForm.OkClick(Sender: TObject);
begin
  if FMarkCount = 0 then
    ModalResult := mrCancel
  else
    ModalResult := mrOk;
end;

function EditPageMarks(AOwner: TComponent; AImage: TFPCustomImage;
  out AOut: TFPMemoryImage; out AError: string): Boolean;
var
  F: TMarkEditorForm;
begin
  Result := False;
  AOut := nil;
  AError := '';
  if (AImage = nil) or (AImage.Width <= 0) or (AImage.Height <= 0) then
  begin
    AError := '没有可标注的页面图像';
    Exit;
  end;
  F := nil;
  try
    try
      F := TMarkEditorForm.CreateNew(AOwner);
      if AOwner is TForm then
        F.Font.Assign(TForm(AOwner).Font);
      F.InitFromImage(AImage);
      if F.ShowModal <> mrOk then Exit;
      AOut := BitmapToFPCImage(F.FWorkBmp);
      Result := True;
    except
      on E: Exception do
      begin
        AError := '图形标注失败：' + E.Message;
        FreeAndNil(AOut);
        Result := False;
      end;
    end;
  finally
    F.Free;
  end;
end;

end.
