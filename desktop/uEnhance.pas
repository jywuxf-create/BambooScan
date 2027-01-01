unit uEnhance;

{$mode objfpc}{$H+}

{ 布丁式文档图像增强：去阴影（背景估计 + 除法归一化 + 中值去噪）
  与五档命名滤镜（原图 / 柔和 / 增强 / 增亮 / 灰度 / 黑白）。
  仅依赖 FPC fpimage，不依赖 LCL，可供桌面版与共享核心库复用。 }

interface

uses
  fpimage;

type
  TEnhanceFilter = (
    efOriginal,   // 原图
    efSoft,       // 柔和
    efEnhanced,   // 增强
    efBrighten,   // 增亮
    efGray,       // 灰度
    efMono        // 黑白（Sauvola 自适应二值化）
  );

{ 独立「去阴影」修复：AStrength 0..100（布丁修复工具箱的去阴影） }
function RemoveShadow(AImage: TFPCustomImage; AStrength: Integer = 70): TFPMemoryImage;

{ 命名预设滤镜；AShadowStrength > 0 时先执行去阴影 }
function ApplyEnhanceFilter(AImage: TFPCustomImage; AFilter: TEnhanceFilter;
  AShadowStrength: Integer = 0): TFPMemoryImage;

implementation

uses
  Math, SysUtils;

function ClampI(V, Lo, Hi: Integer): Integer; inline;
begin
  if V < Lo then Result := Lo
  else if V > Hi then Result := Hi
  else Result := V;
end;

function ClampB(V: Integer): Byte;
begin
  if V < 0 then Result := 0
  else if V > 255 then Result := 255
  else Result := Byte(V);
end;

function GrayOf(const C: TFPColor): Integer; inline;
begin
  Result := (C.Red * 77 + C.Green * 150 + C.Blue * 29) shr 16;
end;

function MakeColor(R, G, B: Integer): TFPColor; inline;
begin
  Result := FPColor(Word(ClampB(R)) * 257, Word(ClampB(G)) * 257, Word(ClampB(B)) * 257);
end;

function CloneImage(AImage: TFPCustomImage): TFPMemoryImage;
var
  X, Y: Integer;
begin
  Result := TFPMemoryImage.Create(AImage.Width, AImage.Height);
  for Y := 0 to AImage.Height - 1 do
    for X := 0 to AImage.Width - 1 do
      Result.Colors[X, Y] := AImage.Colors[X, Y];
end;

{ 一维滑动最大值（形态学膨胀），核半径 AR }
procedure MaxFilter1D(const Src: array of Byte; var Dst: array of Byte;
  N, R: Integer; Horizontal: Boolean; Stride: Integer);
var
  I, J, Base, Pos, StartIdx, EndIdx: Integer;
  Best: Byte;
begin
  for I := 0 to N - 1 do
  begin
    if Horizontal then Base := I else Base := I * Stride;
    StartIdx := Max(0, I - R);
    EndIdx := Min(N - 1, I + R);
    Best := 0;
    for J := StartIdx to EndIdx do
    begin
      if Horizontal then Pos := Base + (J - I) else Pos := Base + (J - I) * Stride;
      if Src[Pos] > Best then Best := Src[Pos];
    end;
    Dst[Base] := Best;
  end;
end;

{ 一维滑动最小值（形态学腐蚀） }
procedure MinFilter1D(const Src: array of Byte; var Dst: array of Byte;
  N, R: Integer; Horizontal: Boolean; Stride: Integer);
var
  I, J, Base, Pos, StartIdx, EndIdx: Integer;
  Best: Byte;
begin
  for I := 0 to N - 1 do
  begin
    if Horizontal then Base := I else Base := I * Stride;
    StartIdx := Max(0, I - R);
    EndIdx := Min(N - 1, I + R);
    Best := 255;
    for J := StartIdx to EndIdx do
    begin
      if Horizontal then Pos := Base + (J - I) else Pos := Base + (J - I) * Stride;
      if Src[Pos] < Best then Best := Src[Pos];
    end;
    Dst[Base] := Best;
  end;
end;

{ 3x3 中值滤波（去椒盐噪声） }
procedure Median3x3(var Buf: array of Byte; GW, GH: Integer);
var
  Tmp: array of Byte;
  X, Y, K, N: Integer;
  V: array[0..8] of Byte;
  I, J: Integer;
  Swap: Byte;
begin
  SetLength(Tmp, Length(Buf));
  for Y := 0 to GH - 1 do
    for X := 0 to GW - 1 do
    begin
      N := 0;
      for J := -1 to 1 do
        for I := -1 to 1 do
        begin
          K := ClampI(X + I, 0, GW - 1) + ClampI(Y + J, 0, GH - 1) * GW;
          V[N] := Buf[K];
          Inc(N);
        end;
      for I := 0 to 7 do
        for J := I + 1 to 8 do
          if V[J] < V[I] then
          begin
            Swap := V[I]; V[I] := V[J]; V[J] := Swap;
          end;
      Tmp[X + Y * GW] := V[4];
    end;
  Move(Tmp[0], Buf[0], Length(Buf));
end;

function RemoveShadow(AImage: TFPCustomImage; AStrength: Integer): TFPMemoryImage;
var
  W, H, D, GW, GH, I, X, Y, SX, SY, SXR, SYR, KR: Integer;
  Small, Tmp, Closed: array of Byte;
  Hist: array[0..255] of Int64;
  PaperLuma, Total, Acc, Target, BL, BR, FX, FY: Double;
  B00, B10, B01, B11, BgV, Ratio, T: Double;
  C: TFPColor;
  R8, G8, B8: Integer;
begin
  Result := CloneImage(AImage);
  AStrength := ClampI(AStrength, 0, 100);
  if (AStrength <= 0) or (AImage = nil) or (AImage.Width < 16) or (AImage.Height < 16) then
    Exit;

  W := AImage.Width;
  H := AImage.Height;
  // 缩放到 ≤400px 的工作网格，形态学核约 31px（按画幅缩放）
  D := Max(1, Min(W, H) div 400);
  GW := Max(8, (W + D - 1) div D);
  GH := Max(8, (H + D - 1) div D);
  SetLength(Small, GW * GH);
  SetLength(Tmp, GW * GH);
  SetLength(Closed, GW * GH);
  FillChar(Hist, SizeOf(Hist), 0);

  for Y := 0 to GH - 1 do
    for X := 0 to GW - 1 do
    begin
      SX := Min(W - 1, X * D + D div 2);
      SY := Min(H - 1, Y * D + D div 2);
      Small[X + Y * GW] := Byte(GrayOf(AImage.Colors[SX, SY]));
      Inc(Hist[Small[X + Y * GW]]);
    end;

  // 纸面亮度取 90 分位（避免被深色桌面拉低）
  Total := GW * GH;
  Acc := 0;
  PaperLuma := 245;
  for I := 0 to 255 do
  begin
    Acc := Acc + Hist[I];
    if Acc >= Total * 0.90 then
    begin
      PaperLuma := I;
      Break;
    end;
  end;
  PaperLuma := Max(170, PaperLuma);

  // 形态学闭运算（先膨胀后腐蚀）估计缓慢变化的光照背景
  KR := Max(2, Round(31 / D / 2));
  MaxFilter1D(Small, Tmp, GW, KR, True, 1);
  MaxFilter1D(Tmp, Closed, GH, KR, False, GW);
  MaxFilter1D(Closed, Tmp, GW, KR, True, 1);
  MaxFilter1D(Tmp, Small, GH, KR, False, GW);
  Median3x3(Small, GW, GH);

  // 光照已均匀时不强行归一化，避免引入噪点与光晕（布丁「不激进」原则）
  BL := 255;
  BR := 0;
  for I := 0 to GW * GH - 1 do
  begin
    if Small[I] < BL then BL := Small[I];
    if Small[I] > BR then BR := Small[I];
  end;
  if BR - BL < 18 then Exit;

  T := AStrength / 100;
  Target := PaperLuma;
  for Y := 0 to H - 1 do
  begin
    FY := Y / D - 0.5;
    SY := ClampI(Floor(FY), 0, GH - 1);
    SYR := ClampI(SY + 1, 0, GH - 1);
    FY := Min(1.0, Max(0.0, FY - SY));
    for X := 0 to W - 1 do
    begin
      FX := X / D - 0.5;
      SX := ClampI(Floor(FX), 0, GW - 1);
      SXR := ClampI(SX + 1, 0, GW - 1);
      FX := Min(1.0, Max(0.0, FX - SX));
      B00 := Small[SX + SY * GW];
      B10 := Small[SXR + SY * GW];
      B01 := Small[SX + SYR * GW];
      B11 := Small[SXR + SYR * GW];
      BL := B00 * (1 - FX) + B10 * FX;
      BR := B01 * (1 - FX) + B11 * FX;
      BgV := Max(40, BL * (1 - FY) + BR * FY);
      if BgV < Target then
      begin
        // 只提亮阴影区，不压暗原本明亮的区域；单像素增益上限随强度平滑收敛
        Ratio := Min(1 + 1.6 * T, Target / BgV);
        Ratio := 1 + (Ratio - 1) * T;
      end
      else
        Ratio := 1;
      if Abs(Ratio - 1) > 0.002 then
      begin
        C := AImage.Colors[X, Y];
        R8 := C.Red shr 8;
        G8 := C.Green shr 8;
        B8 := C.Blue shr 8;
        Result.Colors[X, Y] := MakeColor(
          Round(R8 * Ratio), Round(G8 * Ratio), Round(B8 * Ratio));
      end;
    end;
  end;
end;

{ 盒模糊（用于钝化掩模锐化） }
procedure BoxBlurGray(const Src: array of Integer; var Dst: array of Integer;
  W, H, R: Integer);
var
  Tmp: array of Integer;
  X, Y, I, FromX, ToX, Sum, Count, FromY, ToY: Integer;
begin
  SetLength(Tmp, W * H);
  for Y := 0 to H - 1 do
  begin
    Sum := 0;
    Count := 0;
    for X := 0 to Min(W - 1, R) do
    begin
      Inc(Sum, Src[X + Y * W]);
      Inc(Count);
    end;
    for X := 0 to W - 1 do
    begin
      Tmp[X + Y * W] := Sum div Max(1, Count);
      FromX := X - R;
      ToX := X + R + 1;
      if (FromX >= 0) and (ToX < W) then
      begin
        Dec(Sum, Src[FromX + Y * W]);
        Inc(Sum, Src[ToX + Y * W]);
      end
      else
      begin
        Sum := 0;
        Count := 0;
        for I := Max(0, FromX) to Min(W - 1, ToX) do
        begin
          Inc(Sum, Src[I + Y * W]);
          Inc(Count);
        end;
      end;
    end;
  end;
  for X := 0 to W - 1 do
  begin
    Sum := 0;
    Count := 0;
    for Y := 0 to Min(H - 1, R) do
    begin
      Inc(Sum, Tmp[X + Y * W]);
      Inc(Count);
    end;
    for Y := 0 to H - 1 do
    begin
      Dst[X + Y * W] := Sum div Max(1, Count);
      FromY := Y - R;
      ToY := Y + R + 1;
      if (FromY >= 0) and (ToY < H) then
      begin
        Dec(Sum, Tmp[X + FromY * W]);
        Inc(Sum, Tmp[X + ToY * W]);
      end
      else
      begin
        Sum := 0;
        Count := 0;
        for I := Max(0, FromY) to Min(H - 1, ToY) do
        begin
          Inc(Sum, Tmp[X + I * W]);
          Inc(Count);
        end;
      end;
    end;
  end;
end;

{ 对比度 / 亮度 / 可选钝化掩模锐化；AContrast 1.0 为不变，ASharpAmount 0 为不锐化 }
procedure AdjustTone(var Img: TFPMemoryImage; AContrast, AGamma, ASharpAmount: Double;
  ASharpRadius, ASharpThreshold: Integer);
var
  W, H, X, Y: Integer;
  Gray, Blur: array of Integer;
  C: TFPColor;
  R8, G8, B8, Delta: Integer;
  GammaLut: array[0..255] of Byte;
  I: Integer;
begin
  W := Img.Width;
  H := Img.Height;
  for I := 0 to 255 do
    GammaLut[I] := ClampB(Round(255 * Power(I / 255, AGamma)));
  if ASharpAmount > 0 then
  begin
    SetLength(Gray, W * H);
    SetLength(Blur, W * H);
    for Y := 0 to H - 1 do
      for X := 0 to W - 1 do
        Gray[X + Y * W] := GrayOf(Img.Colors[X, Y]);
    BoxBlurGray(Gray, Blur, W, H, Max(1, ASharpRadius));
  end;
  for Y := 0 to H - 1 do
    for X := 0 to W - 1 do
    begin
      C := Img.Colors[X, Y];
      R8 := GammaLut[C.Red shr 8];
      G8 := GammaLut[C.Green shr 8];
      B8 := GammaLut[C.Blue shr 8];
      R8 := ClampB(Round((R8 - 128) * AContrast + 128));
      G8 := ClampB(Round((G8 - 128) * AContrast + 128));
      B8 := ClampB(Round((B8 - 128) * AContrast + 128));
      if ASharpAmount > 0 then
      begin
        Delta := Gray[X + Y * W] - Blur[X + Y * W];
        if Abs(Delta) >= ASharpThreshold then
        begin
          Delta := Round(Delta * ASharpAmount);
          R8 := ClampB(R8 + Delta);
          G8 := ClampB(G8 + Delta);
          B8 := ClampB(B8 + Delta);
        end;
      end;
      Img.Colors[X, Y] := MakeColor(R8, G8, B8);
    end;
end;

{ Sauvola 局部自适应二值化：窗口随页高缩放，默认约 31px，k=0.18 }
procedure SauvolaBinarize(var Img: TFPMemoryImage);
var
  W, H, Win, Half, X, Y, G: Integer;
  SumI, SumI2: array of Int64;
  S1, S2, Area, Mean, Std, Thr: Double;
  V: Byte;
begin
  W := Img.Width;
  H := Img.Height;
  Win := ClampI(Round(H / 30), 15, 61);
  if (Win and 1) = 0 then Inc(Win);
  Half := Win div 2;
  SetLength(SumI, (W + 1) * (H + 1));
  SetLength(SumI2, (W + 1) * (H + 1));
  FillChar(SumI[0], Length(SumI) * SizeOf(Int64), 0);
  FillChar(SumI2[0], Length(SumI2) * SizeOf(Int64), 0);
  for Y := 0 to H - 1 do
    for X := 0 to W - 1 do
    begin
      G := GrayOf(Img.Colors[X, Y]);
      SumI[(X + 1) + (Y + 1) * (W + 1)] :=
        SumI[X + (Y + 1) * (W + 1)] + SumI[(X + 1) + Y * (W + 1)] -
        SumI[X + Y * (W + 1)] + G;
      SumI2[(X + 1) + (Y + 1) * (W + 1)] :=
        SumI2[X + (Y + 1) * (W + 1)] + SumI2[(X + 1) + Y * (W + 1)] -
        SumI2[X + Y * (W + 1)] + Int64(G) * G;
    end;
  for Y := 0 to H - 1 do
    for X := 0 to W - 1 do
    begin
      S1 := SumI[Min(W, X + Half + 1) + Min(H, Y + Half + 1) * (W + 1)]
          - SumI[Max(0, X - Half) + Min(H, Y + Half + 1) * (W + 1)]
          - SumI[Min(W, X + Half + 1) + Max(0, Y - Half) * (W + 1)]
          + SumI[Max(0, X - Half) + Max(0, Y - Half) * (W + 1)];
      S2 := SumI2[Min(W, X + Half + 1) + Min(H, Y + Half + 1) * (W + 1)]
          - SumI2[Max(0, X - Half) + Min(H, Y + Half + 1) * (W + 1)]
          - SumI2[Min(W, X + Half + 1) + Max(0, Y - Half) * (W + 1)]
          + SumI2[Max(0, X - Half) + Max(0, Y - Half) * (W + 1)];
      Area := (Min(W, X + Half + 1) - Max(0, X - Half)) *
              (Min(H, Y + Half + 1) - Max(0, Y - Half));
      Mean := S1 / Max(1, Area);
      Std := Sqrt(Max(0, S2 / Max(1, Area) - Mean * Mean));
      Thr := Mean * (1 + 0.18 * (Std / 128 - 1));
      G := GrayOf(Img.Colors[X, Y]);
      if G < Thr then V := 0 else V := 255;
      Img.Colors[X, Y] := MakeColor(V, V, V);
    end;
end;

function ApplyEnhanceFilter(AImage: TFPCustomImage; AFilter: TEnhanceFilter;
  AShadowStrength: Integer): TFPMemoryImage;
var
  X, Y, G: Integer;
begin
  if AImage = nil then Exit(nil);
  if AShadowStrength > 0 then
    Result := RemoveShadow(AImage, AShadowStrength)
  else
    Result := CloneImage(AImage);
  case AFilter of
    efSoft:
      AdjustTone(Result, 1.05, 1.0, 0.12, 1, 14);
    efEnhanced:
      AdjustTone(Result, 1.12, 0.98, 0.28, 1, 14);
    efBrighten:
      AdjustTone(Result, 1.03, 0.82, 0.10, 1, 14);
    efGray:
      begin
        for Y := 0 to Result.Height - 1 do
          for X := 0 to Result.Width - 1 do
          begin
            G := ClampB(Round((GrayOf(Result.Colors[X, Y]) - 128) * 1.12 + 128));
            Result.Colors[X, Y] := MakeColor(G, G, G);
          end;
      end;
    efMono:
      SauvolaBinarize(Result);
  end;
end;

end.
