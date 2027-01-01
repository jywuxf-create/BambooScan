unit uDocEditCore;

{$mode objfpc}{$H+}

{ 文档批注/印章图像叠加的核心实现（不依赖 LCL）：
  - 文字批注（右下/左下/右上/左上/居中/锚点定位，白描边 + 正文）
  - 热敏红章（双圆环 + 五角星 + 单位名称 + 印章文字）
  - 生成白底印章 PNG
  绘制原语见 uCoreDraw。 }

interface

uses
  fpimage;

type
  { 图形/划线标注种类（与桌面标注编辑器一致） }
  TCoreMarkKind = (cmkText, cmkLine, cmkArrow, cmkRect, cmkEllipse, cmkFree);

  TCoreMarkPoint = record
    X, Y: Integer;
  end;

  TCoreMark = record
    Kind: TCoreMarkKind;
    X1, Y1, X2, Y2: Integer;
    Text: string;
    FontSize: Integer;
    Red, Green, Blue: Byte;
    LineWidth: Integer;
    Points: array of TCoreMarkPoint;
  end;
  TCoreMarkArray = array of TCoreMark;

{ 在页面上按顺序叠加任意文字/直线/箭头/矩形/椭圆/自由线标注，返回新图像由调用方释放 }
function CoreApplyMarks(AImage: TFPCustomImage; const AMarks: TCoreMarkArray;
  out AOut: TFPMemoryImage; out AError: string): Boolean;

{ 在页面上直接叠加文字批注（纯文字，AColorIdx：0 黑 / 1 红 / 2 蓝 / 3 绿 / 4 橙），返回新图像由调用方释放 }
function CoreAddTextMark(AImage: TFPCustomImage; const AText: string;
  AFontSize, APosIdx, AColorIdx: Integer; out AOut: TFPMemoryImage;
  out AError: string): Boolean;

{ 在页面指定像素位置（文字块左上角）添加文字批注 }
function CoreAddTextMarkAt(AImage: TFPCustomImage; const AText: string;
  AFontSize, AAnchorX, AAnchorY, AColorIdx: Integer; out AOut: TFPMemoryImage;
  out AError: string): Boolean;

{ 在页面上叠加热敏红章（双圆环 + 五角星 + 单位名称 + 印章文字） }
function CoreAddSealMark(AImage: TFPCustomImage; const AOrgName, ASealText: string;
  ARadiusPct, APosIdx: Integer; out AOut: TFPMemoryImage; out AError: string): Boolean;

{ 生成一枚只含红章的白底 PNG 图片 }
function CoreGenerateTextSealPng(const AOrgName, ASealText, AOutFile: string;
  out AError: string): Boolean;

implementation

uses
  SysUtils, Classes, Math, uCoreDraw, uExporter;

function CloneToMemory(AImage: TFPCustomImage): TFPMemoryImage;
var
  X, Y: Integer;
begin
  Result := TFPMemoryImage.Create(AImage.Width, AImage.Height);
  for Y := 0 to AImage.Height - 1 do
    for X := 0 to AImage.Width - 1 do
      Result.Colors[X, Y] := AImage.Colors[X, Y];
end;

function AddTextMarkImpl(AImage: TFPCustomImage; const AText: string;
  AFontSize, APosIdx, AColorIdx: Integer; AUseAnchor: Boolean;
  AAnchorX, AAnchorY: Integer; out AOut: TFPMemoryImage;
  out AError: string): Boolean;
var
  W, H, MarginX, MarginY, BoxW, BoxH, X0, Y0, I, MaxW, TW, TH, DW, LineH, Off: Integer;
  Lines: TStringList;
  InkR, InkG, InkB: Byte;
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
  if not CoreDrawAvailable then
  begin
    AError := '当前平台暂不支持文字渲染';
    Exit;
  end;
  if AFontSize < 8 then AFontSize := 8;
  if AFontSize > 160 then AFontSize := 160;
  W := AImage.Width;
  H := AImage.Height;
  Lines := TStringList.Create;
  try
    try
      Lines.Text := StringReplace(StringReplace(AText, #13#10, #10, [rfReplaceAll]),
        #13, #10, [rfReplaceAll]);
      { 测量批注文字块 }
      MaxW := 0;
      TH := 0;
      for I := 0 to Lines.Count - 1 do
      begin
        CoreTextMeasure(Lines[I], AFontSize, False, TW, DW);
        if TW > MaxW then MaxW := TW;
        CoreTextMeasure('国', AFontSize, False, DW, TH);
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

      CoreColorFromIdx(AColorIdx, InkR, InkG, InkB);

      AOut := CloneToMemory(AImage);
      try
        { 纯文字直接绘制到页面：先画白色描边，再画正文，保证在深色底纹上也可读 }
        Off := Max(1, AFontSize div 14);
        for I := 0 to Lines.Count - 1 do
        begin
          CoreDrawText(AOut, X0 - Off, Y0 + I * LineH, Lines[I], AFontSize, False, 255, 255, 255);
          CoreDrawText(AOut, X0 + Off, Y0 + I * LineH, Lines[I], AFontSize, False, 255, 255, 255);
          CoreDrawText(AOut, X0, Y0 + I * LineH - Off, Lines[I], AFontSize, False, 255, 255, 255);
          CoreDrawText(AOut, X0, Y0 + I * LineH + Off, Lines[I], AFontSize, False, 255, 255, 255);
        end;
        for I := 0 to Lines.Count - 1 do
          CoreDrawText(AOut, X0, Y0 + I * LineH, Lines[I], AFontSize, False, InkR, InkG, InkB);
        Result := True;
      except
        on E: Exception do
        begin
          AError := '添加批注失败：' + E.Message;
          FreeAndNil(AOut);
          Result := False;
        end;
      end;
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
  end;
end;

procedure DrawMarkOnImage(AImage: TFPMemoryImage; const M: TCoreMark);
var
  Lines: TStringList;
  I, Off, LX, LY, LineH, TH, TW: Integer;
  X1, Y1, X2, Y2: Integer;
begin
  if AImage = nil then Exit;
  case M.Kind of
    cmkText:
      begin
        Lines := TStringList.Create;
        try
          Lines.Text := StringReplace(StringReplace(M.Text, #13#10, #10,
            [rfReplaceAll]), #13, #10, [rfReplaceAll]);
          CoreTextMeasure('国', M.FontSize, False, TW, TH);
          LineH := Max(M.FontSize + 6, TH + 8);
          Off := Max(1, M.FontSize div 14);
          LX := M.X1;
          LY := M.Y1;
          if LX < 2 then LX := 2;
          if LY < 2 then LY := 2;
          if LX > AImage.Width - 8 then LX := AImage.Width - 8;
          if LY > AImage.Height - 8 then LY := AImage.Height - 8;
          { 白色细描边 + 彩色正文，保证在深色底纹上也清晰 }
          for I := 0 to Lines.Count - 1 do
          begin
            CoreDrawText(AImage, LX - Off, LY + I * LineH, Lines[I], M.FontSize, False, 255, 255, 255);
            CoreDrawText(AImage, LX + Off, LY + I * LineH, Lines[I], M.FontSize, False, 255, 255, 255);
            CoreDrawText(AImage, LX, LY + I * LineH - Off, Lines[I], M.FontSize, False, 255, 255, 255);
            CoreDrawText(AImage, LX, LY + I * LineH + Off, Lines[I], M.FontSize, False, 255, 255, 255);
          end;
          for I := 0 to Lines.Count - 1 do
            CoreDrawText(AImage, LX, LY + I * LineH, Lines[I], M.FontSize, False,
              M.Red, M.Green, M.Blue);
        finally
          Lines.Free;
        end;
      end;
    cmkLine:
      CoreDrawLine(AImage, M.X1, M.Y1, M.X2, M.Y2, Max(1, M.LineWidth),
        M.Red, M.Green, M.Blue);
    cmkArrow:
      CoreDrawArrow(AImage, M.X1, M.Y1, M.X2, M.Y2, Max(1, M.LineWidth),
        M.Red, M.Green, M.Blue);
    cmkRect:
      begin
        X1 := Min(M.X1, M.X2);
        Y1 := Min(M.Y1, M.Y2);
        X2 := Max(M.X1, M.X2);
        Y2 := Max(M.Y1, M.Y2);
        CoreDrawRectOutline(AImage, X1, Y1, X2 + 1, Y2 + 1, Max(1, M.LineWidth),
          M.Red, M.Green, M.Blue);
      end;
    cmkEllipse:
      begin
        X1 := Min(M.X1, M.X2);
        Y1 := Min(M.Y1, M.Y2);
        X2 := Max(M.X1, M.X2);
        Y2 := Max(M.Y1, M.Y2);
        CoreDrawEllipseOutline(AImage, X1, Y1, X2 + 1, Y2 + 1, Max(1, M.LineWidth),
          M.Red, M.Green, M.Blue);
      end;
    cmkFree:
      for I := 1 to High(M.Points) do
        CoreDrawLine(AImage, M.Points[I - 1].X, M.Points[I - 1].Y,
          M.Points[I].X, M.Points[I].Y, Max(1, M.LineWidth),
          M.Red, M.Green, M.Blue);
  end;
end;

function CoreApplyMarks(AImage: TFPCustomImage; const AMarks: TCoreMarkArray;
  out AOut: TFPMemoryImage; out AError: string): Boolean;
var
  I: Integer;
  NeedText: Boolean;
begin
  Result := False;
  AOut := nil;
  AError := '';
  if (AImage = nil) or (AImage.Width <= 0) or (AImage.Height <= 0) then
  begin
    AError := '没有可标注的页面图像';
    Exit;
  end;
  if Length(AMarks) = 0 then
  begin
    AError := '没有标注内容';
    Exit;
  end;
  NeedText := False;
  for I := 0 to High(AMarks) do
    if AMarks[I].Kind = cmkText then
      NeedText := True;
  if NeedText and not CoreDrawAvailable then
  begin
    AError := '当前平台暂不支持文字渲染';
    Exit;
  end;
  try
    AOut := CloneToMemory(AImage);
    try
      for I := 0 to High(AMarks) do
        DrawMarkOnImage(AOut, AMarks[I]);
      Result := True;
    except
      on E: Exception do
      begin
        AError := '图形标注失败：' + E.Message;
        FreeAndNil(AOut);
        Result := False;
      end;
    end;
  except
    on E: Exception do
    begin
      AError := '图形标注失败：' + E.Message;
      FreeAndNil(AOut);
      Result := False;
    end;
  end;
end;

function CoreAddTextMark(AImage: TFPCustomImage; const AText: string;
  AFontSize, APosIdx, AColorIdx: Integer; out AOut: TFPMemoryImage;
  out AError: string): Boolean;
begin
  Result := AddTextMarkImpl(AImage, AText, AFontSize, APosIdx, AColorIdx,
    False, 0, 0, AOut, AError);
end;

function CoreAddTextMarkAt(AImage: TFPCustomImage; const AText: string;
  AFontSize, AAnchorX, AAnchorY, AColorIdx: Integer; out AOut: TFPMemoryImage;
  out AError: string): Boolean;
begin
  Result := AddTextMarkImpl(AImage, AText, AFontSize, 0, AColorIdx,
    True, AAnchorX, AAnchorY, AOut, AError);
end;

procedure DrawFittedCentered(AImage: TFPMemoryImage; const S: string;
  CX, CY, MaxW, StartSize: Integer; Bold: Boolean; ARed, AGreen, ABlue: Byte);
var
  Sz, TW, TH, DW: Integer;
begin
  if Trim(S) = '' then Exit;
  Sz := Max(8, StartSize);
  repeat
    CoreTextMeasure(S, Sz, Bold, TW, DW);
    if TW <= MaxW then Break;
    Dec(Sz);
  until Sz <= 8;
  CoreTextMeasure('国', Sz, Bold, DW, TH);
  CoreDrawText(AImage, CX - TW div 2, CY - TH div 2, S, Sz, Bold, ARed, AGreen, ABlue);
end;

function CoreAddSealMark(AImage: TFPCustomImage; const AOrgName, ASealText: string;
  ARadiusPct, APosIdx: Integer; out AOut: TFPMemoryImage; out AError: string): Boolean;
const
  SEAL_R = 205;
  SEAL_G = 30;
  SEAL_B = 30;
var
  W, H, R, CX, CY: Integer;
begin
  Result := False;
  AOut := nil;
  AError := '';
  if (AImage = nil) or (AImage.Width <= 0) or (AImage.Height <= 0) then
  begin
    AError := '没有可盖章的页面图像';
    Exit;
  end;
  if not CoreDrawAvailable then
  begin
    AError := '当前平台暂不支持文字渲染';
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

  try
    AOut := CloneToMemory(AImage);

    { 外圆环 + 内细圆环 }
    CoreDrawRing(AOut, CX, CY, R, Max(3, Round(R * 0.055)), SEAL_R, SEAL_G, SEAL_B);
    CoreDrawRing(AOut, CX, CY, R * 0.86, Max(1, Round(R * 0.015)), SEAL_R, SEAL_G, SEAL_B);

    { 五角星 }
    CoreDrawStar(AOut, CX, CY - Round(R * 0.04), R * 0.26, R * 0.11,
      SEAL_R, SEAL_G, SEAL_B);

    { 单位名称（环内上方）与印章文字（环内下方） }
    DrawFittedCentered(AOut, Trim(AOrgName), CX, CY - Round(R * 0.50),
      Round(R * 1.50), Max(8, Round(R * 0.30)), False, SEAL_R, SEAL_G, SEAL_B);
    DrawFittedCentered(AOut, Trim(ASealText), CX, CY + Round(R * 0.46),
      Round(R * 1.55), Max(9, Round(R * 0.33)), True, SEAL_R, SEAL_G, SEAL_B);
    Result := True;
  except
    on E: Exception do
    begin
      AError := '盖章失败：' + E.Message;
      FreeAndNil(AOut);
      Result := False;
    end;
  end;
end;

function CoreGenerateTextSealPng(const AOrgName, ASealText, AOutFile: string;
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
    if not CoreAddSealMark(Base, AOrgName, ASealText, 45, 4, Marked, AError) then Exit;
    try
      Result := SaveImageAsFile(Marked, AOutFile, AError);
    finally
      Marked.Free;
    end;
  finally
    Base.Free;
  end;
end;

end.
