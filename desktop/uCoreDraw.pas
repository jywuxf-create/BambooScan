unit uCoreDraw;

{$mode objfpc}{$H+}

{ 核心绘制原语（不依赖 LCL）：
  - 文字测量/绘制：Windows 下用 GDI 渲染到离屏 DIB 再按暗度提取抗锯齿覆盖率，
    与原先 TBitmap.Canvas 文字的观感一致；非 Windows 下经 uCoreTextFt 用
    FreeType 渲染（需 libfreetype 与中文字体，找不到时不可用）。
    定义 CORE_TEXT_FREETYPE 可强制使用 FreeType 路径（用于跨平台验证）。
  - 圆环、五角星：纯像素算法，全平台可用。 }

{$IFDEF WINDOWS}
  {$IFNDEF CORE_TEXT_FREETYPE}
    {$DEFINE CORE_TEXT_GDI}
  {$ENDIF}
{$ENDIF}

interface

uses
  fpimage;

const
  CORE_FONT_NAME = 'Microsoft YaHei UI';

type
  TCorePoint = record
    X, Y: Double;
  end;

  { 单行文字的灰度覆盖率掩码（0..255），含 4 像素边缘 }
  TCoreMask = record
    W, H: Integer;
    Data: array of Byte;
  end;

const
  CORE_TEXT_PAD = 4;

{ 当前平台是否支持核心文字绘制 }
function CoreDrawAvailable: Boolean;

{ 生成单行文字抗锯齿覆盖率掩码；平台无可用文字渲染时返回 False }
function CoreTextMask(const AText: string; AFontSize: Integer; ABold: Boolean;
  out AMask: TCoreMask): Boolean;

{ 测量单行文字尺寸（像素）；AFontSize 为字高（正数），ABold 加粗 }
procedure CoreTextMeasure(const AText: string; AFontSize: Integer; ABold: Boolean;
  out AWidth, AHeight: Integer);

{ 在目标图像上以颜色 (ARed,AGreen,ABlue) 绘制单行抗锯齿文字，(X,Y) 为文字块左上角 }
function CoreDrawText(AImage: TFPMemoryImage; X, Y: Integer; const AText: string;
  AFontSize: Integer; ABold: Boolean; ARed, AGreen, ABlue: Byte): Boolean;

{ 绘制抗锯齿圆环（圆心 CX,CY，半径 R 为中径，线宽 AThickness） }
procedure CoreDrawRing(AImage: TFPMemoryImage; CX, CY, R, AThickness: Double;
  ARed, AGreen, ABlue: Byte);

{ 绘制填充正五角星（外/内半径，顶点朝上） }
procedure CoreDrawStar(AImage: TFPMemoryImage; CX, CY, OuterR, InnerR: Double;
  ARed, AGreen, ABlue: Byte);

{ 标注颜色表：0 黑 / 1 红 / 2 蓝 / 3 绿 / 4 橙（其余按黑） }
procedure CoreColorFromIdx(AIdx: Integer; out ARed, AGreen, ABlue: Byte);

{ 抗锯齿直线（线宽 AThickness，圆头） }
procedure CoreDrawLine(AImage: TFPMemoryImage; X1, Y1, X2, Y2, AThickness: Double;
  ARed, AGreen, ABlue: Byte);

{ 抗锯齿箭头（主干 + 两条夹角 0.45 的箭头翼） }
procedure CoreDrawArrow(AImage: TFPMemoryImage; X1, Y1, X2, Y2, AThickness: Double;
  ARed, AGreen, ABlue: Byte);

{ 抗锯齿矩形边框（左上/右下坐标） }
procedure CoreDrawRectOutline(AImage: TFPMemoryImage; X1, Y1, X2, Y2: Double;
  AThickness: Double; ARed, AGreen, ABlue: Byte);

{ 抗锯齿椭圆边框（外接框左上/右下坐标） }
procedure CoreDrawEllipseOutline(AImage: TFPMemoryImage; X1, Y1, X2, Y2: Double;
  AThickness: Double; ARed, AGreen, ABlue: Byte);

implementation

uses
  SysUtils, Math
  {$IFDEF CORE_TEXT_GDI}, Windows{$ENDIF}
  {$IFNDEF CORE_TEXT_GDI}, uCoreTextFt{$ENDIF};

function DMin(A, B: Double): Double; inline;
begin
  if A < B then Result := A else Result := B;
end;

function DMax(A, B: Double): Double; inline;
begin
  if A > B then Result := A else Result := B;
end;

procedure BlendPixel(AImage: TFPMemoryImage; X, Y: Integer; ARed, AGreen, ABlue: Byte;
  AAlpha: Byte);
var
  C: TFPColor;
  R8, G8, B8: Integer;
begin
  if (AImage = nil) or (X < 0) or (Y < 0) or (X >= AImage.Width) or (Y >= AImage.Height) or
     (AAlpha = 0) then
    Exit;
  C := AImage.Colors[X, Y];
  R8 := C.Red shr 8;
  G8 := C.Green shr 8;
  B8 := C.Blue shr 8;
  R8 := (R8 * (255 - AAlpha) + ARed * AAlpha + 127) div 255;
  G8 := (G8 * (255 - AAlpha) + AGreen * AAlpha + 127) div 255;
  B8 := (B8 * (255 - AAlpha) + ABlue * AAlpha + 127) div 255;
  C.Red := Word(R8) * 257;
  C.Green := Word(G8) * 257;
  C.Blue := Word(B8) * 257;
  C.Alpha := 65535;
  AImage.Colors[X, Y] := C;
end;

procedure CoreDrawRing(AImage: TFPMemoryImage; CX, CY, R, AThickness: Double;
  ARed, AGreen, ABlue: Byte);
var
  X, Y, X0, X1, Y0, Y1: Integer;
  Dist, Inner, Outer, Lo, Hi, Cov: Double;
begin
  if (AImage = nil) or (R <= 0) or (AThickness <= 0) then
    Exit;
  Inner := R - AThickness / 2;
  Outer := R + AThickness / 2;
  X0 := Max(0, Floor(CX - Outer - 1));
  X1 := Min(AImage.Width - 1, Ceil(CX + Outer + 1));
  Y0 := Max(0, Floor(CY - Outer - 1));
  Y1 := Min(AImage.Height - 1, Ceil(CY + Outer + 1));
  for Y := Y0 to Y1 do
    for X := X0 to X1 do
    begin
      Dist := Sqrt(Sqr(X + 0.5 - CX) + Sqr(Y + 0.5 - CY));
      Lo := DMax(Inner, Dist - 0.5);
      Hi := DMin(Outer, Dist + 0.5);
      if Hi <= Lo then
        Continue;
      Cov := Hi - Lo;
      if Cov > 1 then
        Cov := 1;
      BlendPixel(AImage, X, Y, ARed, AGreen, ABlue, Byte(Round(255 * Cov)));
    end;
end;

procedure CoreDrawStar(AImage: TFPMemoryImage; CX, CY, OuterR, InnerR: Double;
  ARed, AGreen, ABlue: Byte);
var
  Pts: array[0..9] of TCorePoint;
  I, X, Y, X0, X1, Y0, Y1, SX, SY, Hit: Integer;
  Ang, MinX, MaxX, MinY, MaxY, Alpha, PX, PY: Double;
  function InTri(AX, AY, BX, BY, CXp, CYp, APX, APY: Double): Boolean; inline;
  var
    D1, D2, D3: Double;
  begin
    D1 := (BX - AX) * (APY - AY) - (BY - AY) * (APX - AX);
    D2 := (CXp - BX) * (APY - BY) - (CYp - BY) * (APX - BX);
    D3 := (AX - CXp) * (APY - CYp) - (AY - CYp) * (APX - CXp);
    Result := not (((D1 < 0) or (D2 < 0) or (D3 < 0)) and
                   ((D1 > 0) or (D2 > 0) or (D3 > 0)));
  end;
  function InStar(APX, APY: Double): Boolean;
  var
    K: Integer;
  begin
    Result := False;
    for K := 0 to 9 do
      if InTri(CX, CY, Pts[K].X, Pts[K].Y, Pts[(K + 1) mod 10].X,
        Pts[(K + 1) mod 10].Y, APX, APY) then
      begin
        Result := True;
        Exit;
      end;
  end;
begin
  if (AImage = nil) or (OuterR <= 0) then
    Exit;
  MinX := 1e9; MaxX := -1e9; MinY := 1e9; MaxY := -1e9;
  for I := 0 to 9 do
  begin
    Ang := -Pi / 2 + I * Pi / 5;
    if (I mod 2) = 0 then
    begin
      Pts[I].X := CX + OuterR * Cos(Ang);
      Pts[I].Y := CY + OuterR * Sin(Ang);
    end
    else
    begin
      Pts[I].X := CX + InnerR * Cos(Ang);
      Pts[I].Y := CY + InnerR * Sin(Ang);
    end;
    MinX := DMin(MinX, Pts[I].X);
    MaxX := DMax(MaxX, Pts[I].X);
    MinY := DMin(MinY, Pts[I].Y);
    MaxY := DMax(MaxY, Pts[I].Y);
  end;
  X0 := Max(0, Floor(MinX));
  X1 := Min(AImage.Width - 1, Ceil(MaxX));
  Y0 := Max(0, Floor(MinY));
  Y1 := Min(AImage.Height - 1, Ceil(MaxY));
  for Y := Y0 to Y1 do
    for X := X0 to X1 do
    begin
      Hit := 0;
      for SY := 0 to 1 do
        for SX := 0 to 1 do
        begin
          PX := X + (SX + 0.5) / 2;
          PY := Y + (SY + 0.5) / 2;
          if (PX >= MinX) and (PX <= MaxX) and (PY >= MinY) and (PY <= MaxY) then
            if InStar(PX, PY) then
              Inc(Hit);
        end;
      if Hit > 0 then
      begin
        Alpha := Hit / 4 * 255;
        BlendPixel(AImage, X, Y, ARed, AGreen, ABlue, Byte(Round(Alpha)));
      end;
    end;
end;

procedure CoreColorFromIdx(AIdx: Integer; out ARed, AGreen, ABlue: Byte);
begin
  case AIdx of
    1: begin ARed := 200; AGreen := 30;  ABlue := 30;  end;
    2: begin ARed := 24;  AGreen := 78;  ABlue := 190; end;
    3: begin ARed := 20;  AGreen := 150; ABlue := 60;  end;
    4: begin ARed := 230; AGreen := 120; ABlue := 20;  end;
  else
    begin ARed := 20; AGreen := 20; ABlue := 20; end;
  end;
end;

procedure CoreDrawLine(AImage: TFPMemoryImage; X1, Y1, X2, Y2, AThickness: Double;
  ARed, AGreen, ABlue: Byte);
var
  X, Y, X0, X1i, Y0, Y1i: Integer;
  Half, DX, DY, Len2, PX, PY, T, CX, CY, Dist, Cov: Double;
begin
  if (AImage = nil) or (AThickness <= 0) then
    Exit;
  Half := AThickness / 2;
  X0 := Max(0, Floor(DMin(X1, X2) - Half - 1));
  X1i := Min(AImage.Width - 1, Ceil(DMax(X1, X2) + Half + 1));
  Y0 := Max(0, Floor(DMin(Y1, Y2) - Half - 1));
  Y1i := Min(AImage.Height - 1, Ceil(DMax(Y1, Y2) + Half + 1));
  DX := X2 - X1;
  DY := Y2 - Y1;
  Len2 := DX * DX + DY * DY;
  for Y := Y0 to Y1i do
    for X := X0 to X1i do
    begin
      PX := X + 0.5;
      PY := Y + 0.5;
      if Len2 <= 1e-9 then
        T := 0
      else
      begin
        T := ((PX - X1) * DX + (PY - Y1) * DY) / Len2;
        if T < 0 then T := 0;
        if T > 1 then T := 1;
      end;
      CX := X1 + T * DX;
      CY := Y1 + T * DY;
      Dist := Sqrt(Sqr(PX - CX) + Sqr(PY - CY));
      Cov := Half + 0.5 - Dist;
      if Cov <= 0 then
        Continue;
      if Cov > 1 then
        Cov := 1;
      BlendPixel(AImage, X, Y, ARed, AGreen, ABlue, Byte(Round(255 * Cov)));
    end;
end;

procedure CoreDrawArrow(AImage: TFPMemoryImage; X1, Y1, X2, Y2, AThickness: Double;
  ARed, AGreen, ABlue: Byte);
var
  ALen, Ang: Double;
begin
  if AImage = nil then Exit;
  if AThickness <= 0 then AThickness := 1;
  CoreDrawLine(AImage, X1, Y1, X2, Y2, AThickness, ARed, AGreen, ABlue);
  ALen := DMax(12, AThickness * 4);
  Ang := ArcTan2(Y1 - Y2, X1 - X2);
  CoreDrawLine(AImage, X2, Y2, X2 + ALen * Cos(Ang + 0.45),
    Y2 + ALen * Sin(Ang + 0.45), AThickness, ARed, AGreen, ABlue);
  CoreDrawLine(AImage, X2, Y2, X2 + ALen * Cos(Ang - 0.45),
    Y2 + ALen * Sin(Ang - 0.45), AThickness, ARed, AGreen, ABlue);
end;

procedure CoreDrawRectOutline(AImage: TFPMemoryImage; X1, Y1, X2, Y2: Double;
  AThickness: Double; ARed, AGreen, ABlue: Byte);
begin
  if AImage = nil then Exit;
  CoreDrawLine(AImage, X1, Y1, X2, Y1, AThickness, ARed, AGreen, ABlue);
  CoreDrawLine(AImage, X2, Y1, X2, Y2, AThickness, ARed, AGreen, ABlue);
  CoreDrawLine(AImage, X2, Y2, X1, Y2, AThickness, ARed, AGreen, ABlue);
  CoreDrawLine(AImage, X1, Y2, X1, Y1, AThickness, ARed, AGreen, ABlue);
end;

procedure CoreDrawEllipseOutline(AImage: TFPMemoryImage; X1, Y1, X2, Y2: Double;
  AThickness: Double; ARed, AGreen, ABlue: Byte);
var
  X, Y, X0, X1i, Y0, Y1i: Integer;
  CX, CY, RX, RY, Half, PX, PY, NX, NY, Rho, Grad, Dist, Cov: Double;
begin
  if (AImage = nil) or (AThickness <= 0) then
    Exit;
  CX := (X1 + X2) / 2;
  CY := (Y1 + Y2) / 2;
  RX := Abs(X2 - X1) / 2;
  RY := Abs(Y2 - Y1) / 2;
  if (RX < 0.5) or (RY < 0.5) then
    Exit;
  Half := AThickness / 2;
  X0 := Max(0, Floor(CX - RX - Half - 1));
  X1i := Min(AImage.Width - 1, Ceil(CX + RX + Half + 1));
  Y0 := Max(0, Floor(CY - RY - Half - 1));
  Y1i := Min(AImage.Height - 1, Ceil(CY + RY + Half + 1));
  for Y := Y0 to Y1i do
    for X := X0 to X1i do
    begin
      PX := X + 0.5;
      PY := Y + 0.5;
      NX := (PX - CX) / RX;
      NY := (PY - CY) / RY;
      Rho := Sqrt(NX * NX + NY * NY);
      if Rho < 1e-6 then
        Dist := DMin(RX, RY)
      else
      begin
        Grad := Sqrt(Sqr(NX / RX) + Sqr(NY / RY)) / Rho;
        if Grad < 1e-9 then
          Dist := DMin(RX, RY)
        else
          Dist := Abs(Rho - 1) / Grad;
      end;
      Cov := Half + 0.5 - Dist;
      if Cov <= 0 then
        Continue;
      if Cov > 1 then
        Cov := 1;
      BlendPixel(AImage, X, Y, ARed, AGreen, ABlue, Byte(Round(255 * Cov)));
    end;
end;

{$IFDEF CORE_TEXT_GDI}

function MakeFont(AFontSize: Integer; ABold: Boolean): HFONT;
var
  Weight: Integer;
begin
  if ABold then
    Weight := FW_BOLD
  else
    Weight := FW_NORMAL;
  Result := CreateFontW(-AFontSize, 0, 0, 0, Weight, 0, 0, 0, DEFAULT_CHARSET,
    OUT_TT_PRECIS, CLIP_DEFAULT_PRECIS, ANTIALIASED_QUALITY,
    DEFAULT_PITCH or FF_DONTCARE, PWideChar(WideString(CORE_FONT_NAME)));
end;

function CoreDrawAvailable: Boolean;
begin
  Result := True;
end;

procedure CoreTextMeasure(const AText: string; AFontSize: Integer; ABold: Boolean;
  out AWidth, AHeight: Integer);
var
  DC: HDC;
  Font: HFONT;
  OldFont: HGDIOBJ;
  U: UnicodeString;
  Size: TSize;
begin
  AWidth := 0;
  AHeight := Max(1, AFontSize);
  if Trim(AText) = '' then
    Exit;
  DC := CreateCompatibleDC(0);
  if DC = 0 then
    Exit;
  Font := MakeFont(Max(1, AFontSize), ABold);
  if Font = 0 then
  begin
    DeleteDC(DC);
    Exit;
  end;
  OldFont := SelectObject(DC, Font);
  U := UTF8Decode(AText);
  if GetTextExtentPoint32W(DC, PWideChar(U), Length(U), Size) then
  begin
    AWidth := Size.cx;
    AHeight := Size.cy;
  end;
  if (AWidth = 0) or (Trim(AText) = '') then
  begin
    U := UTF8Decode('国');
    if GetTextExtentPoint32W(DC, PWideChar(U), Length(U), Size) then
      AHeight := Size.cy;
  end;
  SelectObject(DC, OldFont);
  DeleteObject(Font);
  DeleteDC(DC);
end;

function CoreTextMask(const AText: string; AFontSize: Integer; ABold: Boolean;
  out AMask: TCoreMask): Boolean;
var
  DC: HDC;
  Font: HFONT;
  OldFont: HGDIOBJ;
  Bmp: HBITMAP;
  OldBmp: HGDIOBJ;
  Bits, P: PByte;
  Bmi: BITMAPINFO;
  U: UnicodeString;
  Size: TSize;
  W, H, XX, YY, Gray, Alpha, Pad: Integer;
  B8, G8, R8: Byte;
begin
  Result := False;
  AMask.W := 0;
  AMask.H := 0;
  SetLength(AMask.Data, 0);
  if Trim(AText) = '' then
    Exit;
  AFontSize := Max(1, AFontSize);
  U := UTF8Decode(AText);
  DC := CreateCompatibleDC(0);
  if DC = 0 then
    Exit;
  Font := MakeFont(AFontSize, ABold);
  if Font = 0 then
  begin
    DeleteDC(DC);
    Exit;
  end;
  OldFont := SelectObject(DC, Font);
  if not GetTextExtentPoint32W(DC, PWideChar(U), Length(U), Size) then
  begin
    Size.cx := AFontSize;
    Size.cy := AFontSize;
  end;
  Pad := CORE_TEXT_PAD;
  W := Max(1, Size.cx + Pad * 2);
  H := Max(1, Size.cy + Pad * 2);
  FillChar(Bmi, SizeOf(Bmi), 0);
  Bmi.bmiHeader.biSize := SizeOf(BITMAPINFOHEADER);
  Bmi.bmiHeader.biWidth := W;
  Bmi.bmiHeader.biHeight := -H;   // top-down
  Bmi.bmiHeader.biPlanes := 1;
  Bmi.bmiHeader.biBitCount := 32;
  Bmi.bmiHeader.biCompression := BI_RGB;
  P := nil;
  Bmp := CreateDIBSection(DC, Bmi, DIB_RGB_COLORS, P, 0, 0);
  if (Bmp = 0) or (P = nil) then
  begin
    SelectObject(DC, OldFont);
    DeleteObject(Font);
    DeleteDC(DC);
    Exit;
  end;
  OldBmp := SelectObject(DC, Bmp);
  FillChar(P^, W * H * 4, $FF);
  SetBkMode(DC, TRANSPARENT);
  SetTextColor(DC, RGB(0, 0, 0));
  TextOutW(DC, Pad, Pad, PWideChar(U), Length(U));
  AMask.W := W;
  AMask.H := H;
  SetLength(AMask.Data, W * H);
  Bits := P;
  for YY := 0 to H - 1 do
    for XX := 0 to W - 1 do
    begin
      B8 := Bits[0];
      G8 := Bits[1];
      R8 := Bits[2];
      Gray := (R8 * 77 + G8 * 150 + B8 * 29) div 256;
      Alpha := 0;
      if Gray < 250 then
      begin
        Alpha := 255 - Gray;
        if Alpha < 32 then
          Alpha := 0
        else
          Alpha := Min(255, Alpha * 3 div 2);
      end;
      AMask.Data[YY * W + XX] := Byte(Alpha);
      Inc(Bits, 4);
    end;
  SelectObject(DC, OldBmp);
  DeleteObject(Bmp);
  SelectObject(DC, OldFont);
  DeleteObject(Font);
  DeleteDC(DC);
  Result := True;
end;

function CoreDrawText(AImage: TFPMemoryImage; X, Y: Integer; const AText: string;
  AFontSize: Integer; ABold: Boolean; ARed, AGreen, ABlue: Byte): Boolean;
var
  Mask: TCoreMask;
  XX, YY, Alpha: Integer;
begin
  Result := False;
  if (AImage = nil) or (Trim(AText) = '') then
    Exit;
  if not CoreTextMask(AText, AFontSize, ABold, Mask) then
    Exit;
  for YY := 0 to Mask.H - 1 do
    for XX := 0 to Mask.W - 1 do
    begin
      Alpha := Mask.Data[YY * Mask.W + XX];
      if Alpha > 0 then
        BlendPixel(AImage, X + XX - CORE_TEXT_PAD, Y + YY - CORE_TEXT_PAD,
          ARed, AGreen, ABlue, Byte(Alpha));
    end;
  Result := True;
end;

{$ELSE}

{ 非 Windows（或定义了 CORE_TEXT_FREETYPE）：通过 FreeType（uCoreTextFt）渲染文字；
  找不到 FreeType 库或中文字体时不可用 }

function CoreDrawAvailable: Boolean;
begin
  Result := FtDrawAvailable;
end;

function CoreTextMask(const AText: string; AFontSize: Integer; ABold: Boolean;
  out AMask: TCoreMask): Boolean;
var
  FM: TFtMask;
  I, V: Integer;
begin
  Result := False;
  AMask.W := 0;
  AMask.H := 0;
  SetLength(AMask.Data, 0);
  if not FtTextMask(AText, AFontSize, ABold, FM) then
    Exit;
  AMask.W := FM.W;
  AMask.H := FM.H;
  SetLength(AMask.Data, Length(FM.Data));
  for I := 0 to High(FM.Data) do
  begin
    V := FM.Data[I];
    if V < 32 then
      V := 0
    else
      V := Min(255, V * 3 div 2);
    AMask.Data[I] := Byte(V);
  end;
  Result := True;
end;

procedure CoreTextMeasure(const AText: string; AFontSize: Integer; ABold: Boolean;
  out AWidth, AHeight: Integer);
begin
  FtTextMeasure(AText, AFontSize, ABold, AWidth, AHeight);
end;

function CoreDrawText(AImage: TFPMemoryImage; X, Y: Integer; const AText: string;
  AFontSize: Integer; ABold: Boolean; ARed, AGreen, ABlue: Byte): Boolean;
var
  Mask: TCoreMask;
  XX, YY, Alpha: Integer;
begin
  Result := False;
  if (AImage = nil) or (Trim(AText) = '') then
    Exit;
  if not CoreTextMask(AText, AFontSize, ABold, Mask) then
    Exit;
  for YY := 0 to Mask.H - 1 do
    for XX := 0 to Mask.W - 1 do
    begin
      Alpha := Mask.Data[YY * Mask.W + XX];
      if Alpha > 0 then
        BlendPixel(AImage, X + XX - CORE_TEXT_PAD, Y + YY - CORE_TEXT_PAD,
          ARed, AGreen, ABlue, Byte(Alpha));
    end;
  Result := True;
end;

{$ENDIF}

end.
