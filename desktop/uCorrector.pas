unit uCorrector;

{$mode objfpc}{$H+}

interface

uses
  fpimage, uGeometry, uPageModel;

type
  TCorrectionMode = (cmDeskew, cmPerspective, cmBoth);

  TCorrectionSettings = record
    Mode: TCorrectionMode;      // 旋转校直 / 透视拉正 / 两者
    ManualAngle: Double;        // 手动指定倾斜角（度），0 = 自动估算
    MarginPx: Integer;          // 输出白边（像素）
    AutoCrop: Boolean;          // 矫正后自动裁掉多余边缘
    TargetWidth: Integer;       // 0 = 保持原尺寸
    FillWhite: Boolean;         // 空白区域填白
    RemoveBackground: Boolean;  // 四边去背景（清除扫描台/黑边/阴影）
    AutoRotate: Boolean;        // 自动纠正 90°/270° 横置页面
    DeskewEnabled: Boolean;     // 是否执行旋转校直（去倾斜）；False 时保持原有角度
  end;

function DefaultCorrectionSettings: TCorrectionSettings;

{ 公共图像辅助函数（供 uDewarp 等模块复用） }
function GrayByte(const C: TFPColor): Byte;
function ComputeInkThreshold(AImage: TFPCustomImage): Byte;
function SampleBilinear(AImage: TFPCustomImage; X, Y: Double;
  AFillWhite: Boolean): TFPColor;
{ 按墨迹包围盒裁白边；发生裁剪时 ACropped 为新图像，由调用方释放 }
function CropWhiteMargin(AImage: TFPCustomImage; AThreshold: Byte;
  AMargin: Integer; out ACropped: TFPCustomImage): Boolean;

{ 自动估算扫描倾斜角（度，顺时针为正）。基于 Otsu 二值化 + 旋转投影方差最大化 }
function EstimateSkewAngle(AImage: TFPCustomImage; out AngleDeg: Double): Boolean;

{ 对图像执行旋转校直（去倾斜），返回新图像，由调用方释放。
  AngleDeg 为内容顺时针倾斜角；函数将其逆时针旋转回来，可自动裁边。 }
function DeskewImage(AImage: TFPCustomImage; AngleDeg: Double;
  const ASettings: TCorrectionSettings): TFPCustomImage;

{ 自动检测页面需要顺时针旋转的 90° 倍数：0 / 1 / 2 / 3 }
function DetectQuarterTurn(AImage: TFPCustomImage; out QuarterTurns: Integer): Boolean;

{ 完整转正检测：先判 90°/270°，转正后再判 180° 倒置，返回总顺时针 90° 倍数 }
function DetectPageTurn(AImage: TFPCustomImage; out QuarterTurns: Integer): Boolean;

{ 按顺时针 90° 倍数旋转图像，返回新图像，由调用方释放 }
function RotateImage90(AImage: TFPCustomImage; QuarterTurns: Integer): TFPMemoryImage;

{ 四边去背景：把页面四边形之外的扫描台/黑边置白，并向内清除连续暗背景带。
  保持原画布尺寸，不裁掉页内原有空白；返回新图像，由调用方释放；失败返回 nil。 }
function RemoveBorderBackground(AImage: TFPCustomImage; const Q: TQuad;
  const ASettings: TCorrectionSettings): TFPCustomImage;

{ 自动检测页面四角（内容包络直线拟合；失败时回退墨迹包围盒） }
function AutoDetectQuad(AImage: TFPCustomImage; out Q: TQuad): Boolean;

{ 透视拉正：将源四边形 SrcQ 映射到矩形目标（自动确定输出尺寸），
  采用单应矩阵反向映射 + 双线性插值；返回新图像，由调用方释放 }
function PerspectiveImage(AImage: TFPCustomImage; const SrcQ: TQuad;
  const ASettings: TCorrectionSettings): TFPCustomImage;

function IsQuadConvex(const Q: TQuad): Boolean;

{ 对单页执行校直/矫正；成功时 AResult 为新创建的图像，由调用方释放 }
function CorrectPage(APage: TScanPage; const ASettings: TCorrectionSettings;
  out AResult: TFPCustomImage): Boolean;

{ 对单张图像执行校直/矫正（不依赖 TScanPage）：AutoRotate 触发转正时把新图写入 AImage，
  原图不释放、由调用方接管；AQuad 在转正后会重新检测；ASkewAngle 返回实测倾角；
  成功时 AResult 为新创建的图像，由调用方释放 }
function CorrectImage(var AImage: TFPCustomImage; var AQuad: TQuad;
  out ASkewAngle: Double; const ASettings: TCorrectionSettings;
  out AResult: TFPCustomImage): Boolean;

implementation

uses
  Math, SysUtils;

type
  TPixelPt = record X, Y: Integer; end;
  TPointArray = array of TPixelPt;

function ClampI(V, Lo, Hi: Integer): Integer; inline;
begin
  if V < Lo then Result := Lo
  else if V > Hi then Result := Hi
  else Result := V;
end;

function DefaultCorrectionSettings: TCorrectionSettings;
begin
  Result.Mode := cmDeskew;
  Result.ManualAngle := 0;
  Result.MarginPx := 0;
  Result.AutoCrop := False;
  Result.TargetWidth := 0;
  Result.FillWhite := True;
  Result.RemoveBackground := True;
  Result.AutoRotate := True;
  Result.DeskewEnabled := True;
end;

function GrayByte(const C: TFPColor): Byte;
begin
  Result := Byte((C.Red * 77 + C.Green * 150 + C.Blue * 29) shr 16);
end;

{ Otsu 全局阈值，返回 0..255 的灰度阈值 }
function ComputeInkThreshold(AImage: TFPCustomImage): Byte;
var
  Hist: array[0..255] of Int64;
  Total, Sum, SumB, WB, WF: Int64;
  X, Y, StepX, StepY, L: Integer;
  T: Integer;
  MeanB, MeanF, Between: Double;
  BestVar, BestMeanB, BestMeanF: Double;
  BestT: Integer;
  C: TFPColor;
begin
  Result := 200;
  if (AImage = nil) or (AImage.Width <= 0) or (AImage.Height <= 0) then
    Exit;
  FillChar(Hist, SizeOf(Hist), 0);
  StepX := Max(1, AImage.Width div 500);
  StepY := Max(1, AImage.Height div 500);
  Total := 0;
  Sum := 0;
  Y := 0;
  while Y < AImage.Height do
  begin
    X := 0;
    while X < AImage.Width do
    begin
      L := GrayByte(AImage.Colors[X, Y]);
      Inc(Hist[L]);
      Inc(Total);
      Inc(Sum, L);
      Inc(X, StepX);
    end;
    Inc(Y, StepY);
  end;
  if Total = 0 then
    Exit;

  BestVar := -1;
  BestT := 200;
  BestMeanB := 0;
  BestMeanF := 255;
  SumB := 0;
  WB := 0;
  for T := 0 to 255 do
  begin
    Inc(WB, Hist[T]);
    if WB = 0 then
      Continue;
    WF := Total - WB;
    if WF = 0 then
      Break;
    Inc(SumB, Hist[T] * T);
    MeanB := SumB / WB;
    MeanF := (Sum - SumB) / WF;
    Between := WB * WF * Sqr(MeanB - MeanF);
    if Between > BestVar then
    begin
      BestVar := Between;
      BestT := T;
      BestMeanB := MeanB;
      BestMeanF := MeanF;
    end;
  end;
  // 两类均值中点可避免离散/二值图像中方差平台导致阈值偏向端点
  Result := Byte(ClampI(Round((BestMeanB + BestMeanF) / 2), 1, 250));
end;

function EstimateSkewAngle(AImage: TFPCustomImage; out AngleDeg: Double): Boolean;
const
  MaxAngle = 15.0;
  CoarseStep = 0.25;
  FineStep = 0.05;
var
  Threshold: Byte;
  StepX, W, H, X, Y, Cx, Cy, Rows, I, N, R: Integer;
  Pts: TPointArray;
  Hist: array of Int64;
  A, BestA, SinA, CosA: Double;
  Score, BestScore: Int64;
  Ry: Integer;
begin
  AngleDeg := 0;
  if (AImage = nil) or (AImage.Width < 32) or (AImage.Height < 32) then
    Exit(False);

  W := AImage.Width;
  H := AImage.Height;
  Threshold := ComputeInkThreshold(AImage);
  // Y 方向不降采样：避免未旋转角度因粗网格产生虚假行峰
  StepX := Max(1, W div 400);
  Cx := W div 2;
  Cy := H div 2;
  Rows := H + Abs(W) + 8;

  SetLength(Pts, 0);
  N := 0;
  for Y := 0 to H - 1 do
  begin
    X := 0;
    while X < W do
    begin
      if GrayByte(AImage.Colors[X, Y]) < Threshold then
      begin
        if N >= Length(Pts) then
          SetLength(Pts, Max(1024, Length(Pts) * 2));
        Pts[N].X := X;
        Pts[N].Y := Y;
        Inc(N);
      end;
      Inc(X, StepX);
    end;
  end;
  SetLength(Pts, N);
  if N < 20 then
    Exit(False);

  SetLength(Hist, Rows);
  BestScore := -1;
  BestA := 0;

  for I := 0 to Round(2 * MaxAngle / CoarseStep) do
  begin
    A := -MaxAngle + I * CoarseStep;
    SinA := Sin(DegToRad(A));
    CosA := Cos(DegToRad(A));
    FillChar(Hist[0], SizeOf(Int64) * Rows, 0);
    for R := 0 to N - 1 do
    begin
      // 将墨点按逆时针旋转 A 度投影到行直方图；最优 A 即内容顺时针倾斜角
      Ry := Round(-(Pts[R].X - Cx) * SinA + (Pts[R].Y - Cy) * CosA) + (Rows div 2);
      if (Ry >= 0) and (Ry < Rows) then
        Inc(Hist[Ry]);
    end;
    Score := 0;
    for R := 0 to Rows - 1 do
      Score := Score + Hist[R] * Hist[R];
    if Score > BestScore then
    begin
      BestScore := Score;
      BestA := A;
    end;
  end;

  // 在粗搜索最优值附近细化
  for I := -5 to 5 do
  begin
    A := BestA + I * FineStep;
    if Abs(A) > MaxAngle then
      Continue;
    SinA := Sin(DegToRad(A));
    CosA := Cos(DegToRad(A));
    FillChar(Hist[0], SizeOf(Int64) * Rows, 0);
    for R := 0 to N - 1 do
    begin
      Ry := Round(-(Pts[R].X - Cx) * SinA + (Pts[R].Y - Cy) * CosA) + (Rows div 2);
      if (Ry >= 0) and (Ry < Rows) then
        Inc(Hist[Ry]);
    end;
    Score := 0;
    for R := 0 to Rows - 1 do
      Score := Score + Hist[R] * Hist[R];
    if Score > BestScore then
    begin
      BestScore := Score;
      BestA := A;
    end;
  end;

  AngleDeg := BestA;
  Result := True;
end;

function LerpChannel(A, B: Word; T: Double): Word;
begin
  Result := Word(ClampI(Round(A + (B - A) * T), 0, 65535));
end;

function SampleBilinear(AImage: TFPCustomImage; X, Y: Double;
  AFillWhite: Boolean): TFPColor;
var
  W, H, X0, Y0, X1, Y1: Integer;
  Fx, Fy: Double;
  C00, C10, C01, C11: TFPColor;
  Fill: TFPColor;
begin
  Fill := colWhite;
  if not AFillWhite then
    Fill := colBlack;
  W := AImage.Width;
  H := AImage.Height;
  if (X < 0) or (Y < 0) or (X > W - 1) or (Y > H - 1) then
    Exit(Fill);

  X0 := Floor(X);
  Y0 := Floor(Y);
  X1 := Min(X0 + 1, W - 1);
  Y1 := Min(Y0 + 1, H - 1);
  Fx := X - X0;
  Fy := Y - Y0;
  if (X0 < 0) or (Y0 < 0) or (X0 >= W) or (Y0 >= H) then
    Exit(Fill);

  C00 := AImage.Colors[X0, Y0];
  C10 := AImage.Colors[X1, Y0];
  C01 := AImage.Colors[X0, Y1];
  C11 := AImage.Colors[X1, Y1];
  Result.Red := LerpChannel(LerpChannel(C00.Red, C10.Red, Fx),
                            LerpChannel(C01.Red, C11.Red, Fx), Fy);
  Result.Green := LerpChannel(LerpChannel(C00.Green, C10.Green, Fx),
                              LerpChannel(C01.Green, C11.Green, Fx), Fy);
  Result.Blue := LerpChannel(LerpChannel(C00.Blue, C10.Blue, Fx),
                             LerpChannel(C01.Blue, C11.Blue, Fx), Fy);
  Result.Alpha := 65535;
end;

function CropWhiteMargin(AImage: TFPCustomImage; AThreshold: Byte;
  AMargin: Integer; out ACropped: TFPCustomImage): Boolean;
var
  W, H, X, Y: Integer;
  MinX, MinY, MaxX, MaxY: Integer;
  CropX, CropY, CropW, CropH, Margin: Integer;
begin
  ACropped := nil;
  Result := False;
  if (AImage = nil) or (AImage.Width <= 0) or (AImage.Height <= 0) then
    Exit;
  W := AImage.Width;
  H := AImage.Height;
  MinX := W; MinY := H; MaxX := -1; MaxY := -1;
  for Y := 0 to H - 1 do
    for X := 0 to W - 1 do
      if GrayByte(AImage.Colors[X, Y]) < AThreshold then
      begin
        if X < MinX then MinX := X;
        if X > MaxX then MaxX := X;
        if Y < MinY then MinY := Y;
        if Y > MaxY then MaxY := Y;
      end;
  if (MaxX < MinX) or (MaxY < MinY) then
    Exit;
  Margin := Max(0, AMargin);
  CropX := Max(0, MinX - Margin);
  CropY := Max(0, MinY - Margin);
  CropW := Min(W, MaxX + 1 + Margin) - CropX;
  CropH := Min(H, MaxY + 1 + Margin) - CropY;
  if (CropW <= 0) or (CropH <= 0) or ((CropW = W) and (CropH = H)) then
    Exit;
  ACropped := TFPMemoryImage.Create(CropW, CropH);
  for Y := 0 to CropH - 1 do
    for X := 0 to CropW - 1 do
      ACropped.Colors[X, Y] := AImage.Colors[X + CropX, Y + CropY];
  Result := True;
end;

function DeskewImage(AImage: TFPCustomImage; AngleDeg: Double;
  const ASettings: TCorrectionSettings): TFPCustomImage;
var
  W, H, NW, NH, X, Y: Integer;
  Rad, CosA, SinA, Cx, Cy, NCx, NCy, Sx, Sy: Double;
  C: TFPColor;
  Threshold: Byte;
  Cropped: TFPCustomImage;
begin
  if (AImage = nil) or (AImage.Width <= 0) or (AImage.Height <= 0) then
    Exit(nil);

  W := AImage.Width;
  H := AImage.Height;
  Rad := DegToRad(AngleDeg);
  CosA := Cos(Rad);
  SinA := Sin(Rad);
  NW := Max(1, Round(Abs(W * CosA) + Abs(H * SinA)));
  NH := Max(1, Round(Abs(W * SinA) + Abs(H * CosA)));
  Cx := W / 2;
  Cy := H / 2;
  NCx := NW / 2;
  NCy := NH / 2;
  Threshold := ComputeInkThreshold(AImage);

  Result := TFPMemoryImage.Create(NW, NH);
  for Y := 0 to NH - 1 do
    for X := 0 to NW - 1 do
    begin
      // 反向映射：目标水平线 -> 源图中倾斜 AngleDeg 的线
      Sx := Cx + (X - NCx) * CosA - (Y - NCy) * SinA;
      Sy := Cy + (X - NCx) * SinA + (Y - NCy) * CosA;
      Result.Colors[X, Y] := SampleBilinear(AImage, Sx, Sy, ASettings.FillWhite);
    end;

  if ASettings.AutoCrop and
     CropWhiteMargin(Result, Threshold, ASettings.MarginPx, Cropped) then
  begin
    Result.Free;
    Result := Cropped;
  end;
end;

function Cross2(const O, A, B: TPointF): Double; inline;
begin
  Result := (A.X - O.X) * (B.Y - O.Y) - (A.Y - O.Y) * (B.X - O.X);
end;

function IsQuadConvex(const Q: TQuad): Boolean;
var
  C1, C2, C3, C4: Double;
begin
  C1 := Cross2(Q.TL, Q.TR, Q.BR);
  C2 := Cross2(Q.TR, Q.BR, Q.BL);
  C3 := Cross2(Q.BR, Q.BL, Q.TL);
  C4 := Cross2(Q.BL, Q.TL, Q.TR);
  Result := ((C1 > 1) and (C2 > 1) and (C3 > 1) and (C4 > 1)) or
            ((C1 < -1) and (C2 < -1) and (C3 < -1) and (C4 < -1));
end;

function QuadEdgeLen(const A, B: TPointF): Double; inline;
begin
  Result := Sqrt(Sqr(A.X - B.X) + Sqr(A.Y - B.Y));
end;

function PerspectiveImage(AImage: TFPCustomImage; const SrcQ: TQuad;
  const ASettings: TCorrectionSettings): TFPCustomImage;
var
  H, InvH: TMatrix3x3;
  DstQ: TQuad;
  SrcPt: TPointF;
  W, Hgt, X, Y: Integer;
  Threshold: Byte;
  Cropped: TFPCustomImage;
begin
  Result := nil;
  if (AImage = nil) or not IsQuadConvex(SrcQ) then
    Exit;
  W := Max(16, Round((QuadEdgeLen(SrcQ.TL, SrcQ.TR) +
                      QuadEdgeLen(SrcQ.BL, SrcQ.BR)) / 2));
  Hgt := Max(16, Round((QuadEdgeLen(SrcQ.TL, SrcQ.BL) +
                        QuadEdgeLen(SrcQ.TR, SrcQ.BR)) / 2));
  DstQ := DefaultQuad(W, Hgt, Max(0, ASettings.MarginPx));
  if not ComputeHomography(SrcQ, DstQ, H) or
     not InvertMatrix3x3(H, InvH) then
    Exit;

  Threshold := ComputeInkThreshold(AImage);
  Result := TFPMemoryImage.Create(W, Hgt);
  for Y := 0 to Hgt - 1 do
    for X := 0 to W - 1 do
    begin
      // DstQ 坐标以 (0,0) 为原点，故直接取 (X,Y) 反算源点
      SrcPt := ApplyHomography(InvH, MakePoint(X, Y));
      Result.Colors[X, Y] := SampleBilinear(AImage, SrcPt.X, SrcPt.Y,
        ASettings.FillWhite);
    end;

  if ASettings.AutoCrop and
     CropWhiteMargin(Result, Threshold, ASettings.MarginPx, Cropped) then
  begin
    Result.Free;
    Result := Cropped;
  end;
end;

type
  TMask = array of Byte;
  TDoubleArr = array of Double;
  TLineFit = record
    Valid: Boolean;
    K, B: Double;      // 上/下边：Y = K*X + B；左/右边：X = K*Y + B
    InlierCount, PointCount: Integer;
    AvgErr, Score: Double;
  end;

function MedianDouble(var Vals: TDoubleArr; Count: Integer): Double;
var
  I, J: Integer;
  Tmp: Double;
begin
  if Count <= 0 then Exit(0);
  for I := 1 to Count - 1 do
  begin
    Tmp := Vals[I];
    J := I - 1;
    while (J >= 0) and (Vals[J] > Tmp) do
    begin
      Vals[J + 1] := Vals[J];
      Dec(J);
    end;
    Vals[J + 1] := Tmp;
  end;
  if Odd(Count) then Result := Vals[Count div 2]
  else Result := (Vals[Count div 2 - 1] + Vals[Count div 2]) / 2;
end;

{ 裁剪最小二乘直线拟合：先用三点斜率中位数初始化，再反复剔除离群点 }
function FitRobustLine(const Xs, Ys: TDoubleArr; out L: TLineFit): Boolean;
var
  N, I, Iter, KeepN: Integer;
  I1, I2, I3: Integer;
  S1, S2, S3: Double;
  Slopes, Resid, KeepX, KeepY: TDoubleArr;
  Sx, Sy, Sxx, Sxy, Den, K, B, Med, Tol, Avg: Double;
begin
  FillChar(L, SizeOf(L), 0);
  N := Length(Xs);
  if (N < 8) or (N <> Length(Ys)) then
    Exit(False);

  I1 := N div 4; I2 := N div 2; I3 := 3 * N div 4;
  S1 := (Ys[I2] - Ys[I1]) / (Xs[I2] - Xs[I1]);
  S2 := (Ys[I3] - Ys[I2]) / (Xs[I3] - Xs[I2]);
  S3 := (Ys[I3] - Ys[I1]) / (Xs[I3] - Xs[I1]);
  SetLength(Slopes, 3);
  Slopes[0] := S1; Slopes[1] := S2; Slopes[2] := S3;
  K := MedianDouble(Slopes, 3);
  SetLength(Resid, N);
  for I := 0 to N - 1 do
    Resid[I] := Ys[I] - K * Xs[I];
  B := MedianDouble(Resid, N);

  SetLength(KeepX, N);
  SetLength(KeepY, N);
  for Iter := 1 to 4 do
  begin
    for I := 0 to N - 1 do
      Resid[I] := Abs(Ys[I] - (K * Xs[I] + B));
    Med := MedianDouble(Resid, N);
    Tol := Max(2.5 * Med, 2.0);
    KeepN := 0;
    for I := 0 to N - 1 do
      if Resid[I] <= Tol then
      begin
        KeepX[KeepN] := Xs[I];
        KeepY[KeepN] := Ys[I];
        Inc(KeepN);
      end;
    if KeepN < 8 then
      Exit(False);
    Sx := 0; Sy := 0; Sxx := 0; Sxy := 0;
    for I := 0 to KeepN - 1 do
    begin
      Sx := Sx + KeepX[I];
      Sy := Sy + KeepY[I];
      Sxx := Sxx + KeepX[I] * KeepX[I];
      Sxy := Sxy + KeepX[I] * KeepY[I];
    end;
    Den := KeepN * Sxx - Sx * Sx;
    if Abs(Den) < 1E-6 then
      Exit(False);
    K := (KeepN * Sxy - Sx * Sy) / Den;
    B := (Sy - K * Sx) / KeepN;
  end;

  for I := 0 to N - 1 do
    Resid[I] := Abs(Ys[I] - (K * Xs[I] + B));
  Tol := Max(2.5 * MedianDouble(Resid, N), 2.0);
  Avg := 0;
  KeepN := 0;
  for I := 0 to N - 1 do
    if Resid[I] <= Tol then
    begin
      Inc(KeepN);
      Avg := Avg + Resid[I];
    end;
  if KeepN < 8 then
    Exit(False);
  Avg := Avg / KeepN;
  L.Valid := True;
  L.K := K;
  L.B := B;
  L.InlierCount := KeepN;
  L.PointCount := N;
  L.AvgErr := Avg;
  L.Score := (KeepN / N) / (1 + Avg);
  Result := True;
end;

function QuadFromBorderLines(const Top, Bottom, Left, Right: TLineFit;
  RW, RH, FullW, FullH: Integer; out Q: TQuad): Boolean;
var
  Den, X, Y, Cx, Cy, Expand: Double;
  TL, TR, BR, BL: TPointF;
  Area, W, H: Double;
begin
  Result := False;
  Q := DefaultQuad(0, 0, 0);
  if not (Top.Valid and Bottom.Valid and Left.Valid and Right.Valid) then
    Exit;
  // 页面倾角通常在 ±30° 内，排除把竖边误当横边的情况
  if (Abs(Top.K) > 0.6) or (Abs(Bottom.K) > 0.6) or
     (Abs(Left.K) > 0.6) or (Abs(Right.K) > 0.6) then
    Exit;

  Den := 1 - Left.K * Top.K;
  if Abs(Den) < 0.05 then Exit;
  X := (Left.K * Top.B + Left.B) / Den;
  TL := MakePoint(X, Top.K * X + Top.B);

  Den := 1 - Right.K * Top.K;
  if Abs(Den) < 0.05 then Exit;
  X := (Right.K * Top.B + Right.B) / Den;
  TR := MakePoint(X, Top.K * X + Top.B);

  Den := 1 - Right.K * Bottom.K;
  if Abs(Den) < 0.05 then Exit;
  X := (Right.K * Bottom.B + Right.B) / Den;
  BR := MakePoint(X, Bottom.K * X + Bottom.B);

  Den := 1 - Left.K * Bottom.K;
  if Abs(Den) < 0.05 then Exit;
  X := (Left.K * Bottom.B + Left.B) / Den;
  BL := MakePoint(X, Bottom.K * X + Bottom.B);

  // 由工作网格坐标还原到原图坐标，并向外留 2% 白边
  W := FullW / RW;
  H := FullH / RH;
  TL := MakePoint(TL.X * W, TL.Y * H);
  TR := MakePoint(TR.X * W, TR.Y * H);
  BR := MakePoint(BR.X * W, BR.Y * H);
  BL := MakePoint(BL.X * W, BL.Y * H);
  Cx := (TL.X + TR.X + BR.X + BL.X) / 4;
  Cy := (TL.Y + TR.Y + BR.Y + BL.Y) / 4;
  // 紧贴检测边线，避免主动带入扫描台背景
  Expand := 1.0;
  TL := MakePoint(EnsureRange(Cx + (TL.X - Cx) * Expand, 0, FullW),
                  EnsureRange(Cy + (TL.Y - Cy) * Expand, 0, FullH));
  TR := MakePoint(EnsureRange(Cx + (TR.X - Cx) * Expand, 0, FullW),
                  EnsureRange(Cy + (TR.Y - Cy) * Expand, 0, FullH));
  BR := MakePoint(EnsureRange(Cx + (BR.X - Cx) * Expand, 0, FullW),
                  EnsureRange(Cy + (BR.Y - Cy) * Expand, 0, FullH));
  BL := MakePoint(EnsureRange(Cx + (BL.X - Cx) * Expand, 0, FullW),
                  EnsureRange(Cy + (BL.Y - Cy) * Expand, 0, FullH));

  Q.TL := TL; Q.TR := TR; Q.BR := BR; Q.BL := BL;
  if not IsQuadConvex(Q) then
    Exit;
  Area := Abs(Cross2(TL, TR, BR)) + Abs(Cross2(TL, BR, BL));
  if Area < 0.10 * FullW * FullH then
    Exit;
  Result := True;
end;

{ 对一种极性（暗内容或亮纸面）求包络四边形，并返回置信分数 }
function TryMaskQuad(const Mask: TMask; RW, RH, FullW, FullH: Integer;
  Coverage: Double; out Q: TQuad; out Score: Double): Boolean;
var
  X, Y, R, SX, SY, LCount, RCount, TrimX, TrimY, Band, Lo, Hi: Integer;
  RowMin, RowMax: array of Integer;
  TX, TY, BX, BY, LY, LX, RY, RX: TDoubleArr;
  Top, Bottom, Left, Right: TLineFit;
begin
  Result := False;
  Score := 0;
  SX := 0; SY := 0; LCount := 0; RCount := 0;
  Q := DefaultQuad(0, 0, 0);
  if Coverage < 0.02 then Exit;

  SetLength(TX, RW); SetLength(TY, RW);
  SetLength(BX, RW); SetLength(BY, RW);
  SetLength(LY, RH); SetLength(LX, RH);
  SetLength(RY, RH); SetLength(RX, RH);
  SX := 0; SY := 0;
  for X := 0 to RW - 1 do
  begin
    Y := 0;
    while (Y < RH) and (Mask[Y * RW + X] = 0) do Inc(Y);
    if Y < RH then
    begin
      TX[SX] := X; TY[SX] := Y; Inc(SX);
      Y := RH - 1;
      while (Y >= 0) and (Mask[Y * RW + X] = 0) do Dec(Y);
      BX[SY] := X; BY[SY] := Y; Inc(SY);
    end;
  end;
  // 逐行最左/最右墨迹；文字行倾斜会使单行两端断续，故再做竖向窗口聚合
  SetLength(RowMin, RH);
  SetLength(RowMax, RH);
  for Y := 0 to RH - 1 do
  begin
    RowMin[Y] := RW;
    RowMax[Y] := -1;
    for X := 0 to RW - 1 do
      if Mask[Y * RW + X] = 1 then
      begin
        if X < RowMin[Y] then RowMin[Y] := X;
        if X > RowMax[Y] then RowMax[Y] := X;
      end;
  end;
  Band := Max(2, RH div 60);
  for Y := 0 to RH - 1 do
  begin
    Lo := Max(0, Y - Band);
    Hi := Min(RH - 1, Y + Band);
    X := RW;
    for R := Lo to Hi do
      if RowMin[R] < X then X := RowMin[R];
    if X < RW then
    begin
      LY[LCount] := Y; LX[LCount] := X; Inc(LCount);
      X := -1;
      for R := Lo to Hi do
        if RowMax[R] > X then X := RowMax[R];
      RY[RCount] := Y; RX[RCount] := X; Inc(RCount);
    end;
  end;
  if (SX < 16) or (SY < 16) or (LCount < 16) or (RCount < 16) then Exit;
  // 去掉首尾斜边附近的列/行，避免梯形角部弯折污染直线拟合
  TrimX := Max(2, SX div 12);
  TrimY := Max(2, LCount div 12);
  if not FitRobustLine(Copy(TX, TrimX, SX - 2 * TrimX),
                       Copy(TY, TrimX, SX - 2 * TrimX), Top) then Exit;
  if not FitRobustLine(Copy(BX, TrimX, SY - 2 * TrimX),
                       Copy(BY, TrimX, SY - 2 * TrimX), Bottom) then Exit;
  // 左右边以 Y 为自变量、X 为因变量
  if not FitRobustLine(Copy(LY, TrimY, LCount - 2 * TrimY),
                       Copy(LX, TrimY, LCount - 2 * TrimY), Left) then Exit;
  if not FitRobustLine(Copy(RY, TrimY, RCount - 2 * TrimY),
                       Copy(RX, TrimY, RCount - 2 * TrimY), Right) then Exit;
  if not QuadFromBorderLines(Top, Bottom, Left, Right,
      RW, RH, FullW, FullH, Q) then Exit;

  Score := Top.Score + Bottom.Score + Left.Score + Right.Score;
  // 紧贴图像边框的“边”没有真实灰度跳变，通常是补集掩膜，需重罚
  if Top.K * (RW / 2) + Top.B < 3 then Score := Score * 0.05;
  if Bottom.K * (RW / 2) + Bottom.B > RH - 4 then Score := Score * 0.05;
  if Left.K * (RH / 2) + Left.B < 3 then Score := Score * 0.05;
  if Right.K * (RH / 2) + Right.B > RW - 4 then Score := Score * 0.05;
  if Coverage > 0.90 then
    Score := Score * 0.5
  else if Coverage < 0.05 then
    Score := Score * (Coverage / 0.05);
  Result := True;
end;

function PercentileByte(var V: array of Byte; N, Pct: Integer): Double;
var
  I, J: Integer;
  T: Byte;
begin
  if N <= 0 then Exit(0);
  for I := 1 to N - 1 do
  begin
    T := V[I];
    J := I - 1;
    while (J >= 0) and (V[J] > T) do
    begin
      V[J + 1] := V[J];
      Dec(J);
    end;
    V[J + 1] := T;
  end;
  Result := V[ClampI(N * Pct div 100, 0, N - 1)];
end;

function MedianByte(var V: array of Byte; N: Integer): Double;
var
  I, J: Integer;
  T: Byte;
begin
  if N <= 0 then Exit(0);
  for I := 1 to N - 1 do
  begin
    T := V[I];
    J := I - 1;
    while (J >= 0) and (V[J] > T) do
    begin
      V[J + 1] := V[J];
      Dec(J);
    end;
    V[J + 1] := T;
  end;
  if Odd(N) then Result := V[N div 2]
  else Result := (V[N div 2 - 1] + V[N div 2]) / 2;
end;

function LineXAtY(const A, B: TPointF; Y: Double; out X: Double): Boolean;
var
  T: Double;
begin
  Result := False;
  if Abs(B.Y - A.Y) < 1E-6 then Exit;
  T := (Y - A.Y) / (B.Y - A.Y);
  if (T >= -1E-6) and (T <= 1 + 1E-6) then
  begin
    X := A.X + (B.X - A.X) * T;
    Result := True;
  end;
end;

function LineYAtX(const A, B: TPointF; X: Double; out Y: Double): Boolean;
var
  T: Double;
begin
  Result := False;
  if Abs(B.X - A.X) < 1E-6 then Exit;
  T := (X - A.X) / (B.X - A.X);
  if (T >= -1E-6) and (T <= 1 + 1E-6) then
  begin
    Y := A.Y + (B.Y - A.Y) * T;
    Result := True;
  end;
end;

{ 判断靠近页面边缘的像素是否属于应清除的背景：
  暗色、暖色/黄色盖边，以及紧贴外缘的浅中性灰扫描边带（如 240 灰边）。 }
function IsWarmEdgePixel(const C: TFPColor): Boolean;
var
  R8, G8, B8: Integer;
begin
  R8 := C.Red shr 8;
  G8 := C.Green shr 8;
  B8 := C.Blue shr 8;
  // 强橙黄盖边，或偏白的淡黄/米黄边带（如 253,246,196）
  Result := ((R8 > 110) and (R8 > G8 + 20) and (R8 > B8 + 35)) or
            ((R8 > 150) and (G8 > 140) and (R8 > B8 + 28) and (G8 > B8 + 22));
end;

function IsEdgeBgPixel(const C: TFPColor; Tol: Double; Depth: Integer): Boolean;
var
  R8, G8, B8, Gy: Integer;
begin
  R8 := C.Red shr 8;
  G8 := C.Green shr 8;
  B8 := C.Blue shr 8;
  Gy := GrayByte(C);
  Result := (Gy < Tol) or IsWarmEdgePixel(C);
  if (not Result) and (Depth <= 12) and (Gy >= 225) and (Gy <= 246) and
     (Abs(R8 - G8) <= 8) and (Abs(G8 - B8) <= 8) then
    Result := True;
end;

{ 淡黄/米黄/淡褐纸边或扫描盖边色（不含中性灰） }
function IsWarmRimPixel(const C: TFPColor): Boolean;
var
  R8, G8, B8: Integer;
begin
  R8 := C.Red shr 8;
  G8 := C.Green shr 8;
  B8 := C.Blue shr 8;
  Result := IsWarmEdgePixel(C) or
            ((R8 > 140) and (G8 > 130) and (R8 > B8 + 10) and (G8 > B8 + 8));
end;

{ 紧贴画布外缘的浅色残留：淡黄/米黄纸边、淡褐/浅灰扫描边带（如 195,189,171 或 240 灰） }
function IsRimTintPixel(const C: TFPColor): Boolean;
var
  R8, G8, B8, Gy: Integer;
begin
  R8 := C.Red shr 8;
  G8 := C.Green shr 8;
  B8 := C.Blue shr 8;
  Gy := GrayByte(C);
  Result := IsWarmRimPixel(C) or
            ((Gy >= 226) and (Gy <= 247) and
             (Abs(R8 - G8) <= 8) and (Abs(G8 - B8) <= 8));
end;

{ 沿一条边逐深度统计暗/暖色/浅灰背景占比，清除连续贴近边缘的斜黑线、扫描仪盖边与彩色边带。
  只从边缘向内连续延伸，遇到干净纸面即停，因此不会吃掉页内留白或正文。 }
function MeasureEdgeStrip(AImage: TFPCustomImage; const A, B: TPointF;
  Nx, Ny, Band: Integer; Tol: Double): Integer;
const
  Samples = 64;
var
  D, I, X, Y, Cnt, MaxD: Integer;
  T, Frac: Double;
  SeenBad: Boolean;
begin
  Result := 0;
  MaxD := -1;
  SeenBad := False;
  for D := 0 to Band - 1 do
  begin
    Cnt := 0;
    for I := 0 to Samples - 1 do
    begin
      T := (I + 0.5) / Samples;
      X := Round(A.X + (B.X - A.X) * T + Nx * D);
      Y := Round(A.Y + (B.Y - A.Y) * T + Ny * D);
      if (X >= 0) and (X < AImage.Width) and
         (Y >= 0) and (Y < AImage.Height) then
      begin
        if IsEdgeBgPixel(AImage.Colors[X, Y], Tol, D) then Inc(Cnt);
      end;
    end;
    Frac := Cnt / Samples;
    if (Frac >= 0.32) or ((D <= 2) and (Frac >= 0.22)) then
    begin
      SeenBad := True;
      MaxD := D;
    end
    else if (SeenBad and (Frac < 0.18)) or
            ((not SeenBad) and (D > 3) and (Frac < 0.22)) then
      Break;
  end;
  if MaxD < 0 then Exit;
  Result := MaxD + 2;
end;

{ 清除只覆盖部分边长的彩色/暗色边带（例如仅顶部右半段的黄色扫描盖边）。
  沿边逐采样点求连续坏像素深度，仅对足够长的连续区段局部置白，避免误伤页面内容。 }
procedure CleanPartialEdgeStrip(AImage: TFPCustomImage; const A, B: TPointF;
  Nx, Ny, Band: Integer; Tol: Double);
const
  Samples = 128;
var
  Depth: array[0..Samples - 1] of Integer;
  Warm: array[0..Samples - 1] of Boolean;
  I, D, RunStart, RunLen, RunMaxD, K, X, Y, Rim, DeepRim, MaxD, SegLen, Sub, Steps: Integer;
  T: Double;
  C: TFPColor;
  Bad, IsWarm: Boolean;
begin
  SegLen := Max(1, Ceil(Sqrt(Sqr(B.X - A.X) + Sqr(B.Y - A.Y)) / Samples));
  for I := 0 to Samples - 1 do
  begin
    Depth[I] := 0;
    Warm[I] := False;
    for D := 0 to Band - 1 do
    begin
      X := Round(A.X + (B.X - A.X) * ((I + 0.5) / Samples) + Nx * D);
      Y := Round(A.Y + (B.Y - A.Y) * ((I + 0.5) / Samples) + Ny * D);
      if (X < 0) or (X >= AImage.Width) or (Y < 0) or (Y >= AImage.Height) then
        Break;
      C := AImage.Colors[X, Y];
      IsWarm := IsWarmEdgePixel(C);
      Bad := IsEdgeBgPixel(C, Tol, D);
      if Bad then
      begin
        Depth[I] := D + 1;
        if D = 0 then Warm[I] := IsWarm;
      end
      else if D >= 2 then Break;
    end;
  end;
  I := 0;
  while I < Samples do
  begin
    if (Depth[I] < 2) and not ((Depth[I] = 1) and Warm[I]) then
    begin
      Inc(I);
      Continue;
    end;
    RunStart := I;
    RunLen := 0;
    RunMaxD := 0;
    while (I < Samples) and
          ((Depth[I] >= 2) or ((Depth[I] = 1) and Warm[I])) do
    begin
      Inc(RunLen);
      if Depth[I] > RunMaxD then RunMaxD := Depth[I];
      Inc(I);
    end;
    if (RunLen >= 10) or ((RunMaxD = 1) and (RunLen >= 20)) then
      for K := RunStart to RunStart + RunLen - 1 do
        for Sub := 0 to SegLen - 1 do
        begin
          T := (K + (Sub + 0.5) / SegLen) / Samples;
          for D := 0 to Min(Band, Max(2, RunMaxD + 2)) - 1 do
          begin
            X := Round(A.X + (B.X - A.X) * T + Nx * D);
            Y := Round(A.Y + (B.Y - A.Y) * T + Ny * D);
            if (X >= 0) and (X < AImage.Width) and
               (Y >= 0) and (Y < AImage.Height) then
              AImage.Colors[X, Y] := colWhite;
          end;
        end;
  end;

  // 外缘浅色/泛黄细线可能不连续，且不一定贴在最外侧像素（例如距边 3..25px），
  // 最外 8px 内清除淡黄/浅灰残留，更深处只清除淡黄/淡褐纸边色，避免误伤正文表格线
  Rim := Min(Band, 8);
  DeepRim := Min(Band, Max(12, Round(Min(AImage.Width, AImage.Height) * 0.02)));
  if (Rim <= 0) or (DeepRim <= 0) then Exit;
  Steps := Max(1, Round(Sqrt(Sqr(B.X - A.X) + Sqr(B.Y - A.Y))));
  for I := 0 to Steps - 1 do
  begin
    T := (I + 0.5) / Steps;
    MaxD := 0;
    for D := 0 to DeepRim - 1 do
    begin
      X := Round(A.X + (B.X - A.X) * T + Nx * D);
      Y := Round(A.Y + (B.Y - A.Y) * T + Ny * D);
      if (X < 0) or (X >= AImage.Width) or (Y < 0) or (Y >= AImage.Height) then
        Continue;
      if (D < Rim) and IsRimTintPixel(AImage.Colors[X, Y]) then
        MaxD := D + 1
      else if (D >= Rim) and IsWarmRimPixel(AImage.Colors[X, Y]) then
        MaxD := D + 1;
    end;
    if MaxD > 0 then
      for D := 0 to Min(Band, MaxD + 1) - 1 do
      begin
        X := Round(A.X + (B.X - A.X) * T + Nx * D);
        Y := Round(A.Y + (B.Y - A.Y) * T + Ny * D);
        if (X >= 0) and (X < AImage.Width) and
           (Y >= 0) and (Y < AImage.Height) then
          AImage.Colors[X, Y] := colWhite;
      end;
  end;
end;

function RemoveBorderBackground(AImage: TFPCustomImage; const Q: TQuad;
  const ASettings: TCorrectionSettings): TFPCustomImage;
var
  W, H, Band, I, J, X, Y, N, X1, X2, Y1, Y2: Integer;
  BgVals, PaperVals: array of Byte;
  BgLevel, PaperLevel, Contrast, Tol, T, Off: Double;
  XL, XR, YT, YB, Tmp: Double;
  ShrinkT, ShrinkB, ShrinkL, ShrinkR: Integer;
  Edges: TPointFArray;
begin
  Result := nil;
  if (AImage = nil) or (AImage.Width < 16) or (AImage.Height < 16) then
    Exit;
  if not IsQuadConvex(Q) then
    Exit;
  W := AImage.Width;
  H := AImage.Height;
  Edges := QuadToArray(Q);

  // 背景亮度：取四边形外侧窄带采样中位数
  Off := Max(2.0, Min(W, H) * 0.015);
  SetLength(BgVals, 4 * 32);
  N := 0;
  for I := 0 to 3 do
    for J := 0 to 31 do
    begin
      T := (J + 0.5) / 32;
      case I of
        0: begin X := Round(Edges[0].X + (Edges[1].X - Edges[0].X) * T);
                 Y := Round(Edges[0].Y + (Edges[1].Y - Edges[0].Y) * T - Off); end;
        1: begin X := Round(Edges[1].X + (Edges[2].X - Edges[1].X) * T + Off);
                 Y := Round(Edges[1].Y + (Edges[2].Y - Edges[1].Y) * T); end;
        2: begin X := Round(Edges[2].X + (Edges[3].X - Edges[2].X) * T);
                 Y := Round(Edges[2].Y + (Edges[3].Y - Edges[2].Y) * T + Off); end;
      else
             X := Round(Edges[3].X + (Edges[0].X - Edges[3].X) * T - Off);
             Y := Round(Edges[3].Y + (Edges[0].Y - Edges[3].Y) * T);
      end;
      if (X >= 0) and (X < W) and (Y >= 0) and (Y < H) then
      begin
        BgVals[N] := GrayByte(AImage.Colors[X, Y]);
        Inc(N);
      end;
    end;
  BgLevel := MedianByte(BgVals, N);

  // 纸面亮度：取四边形中心区域的高分位（85%）
  XL := Min(Min(Q.TL.X, Q.TR.X), Min(Q.BL.X, Q.BR.X));
  XR := Max(Max(Q.TL.X, Q.TR.X), Max(Q.BL.X, Q.BR.X));
  YT := Min(Min(Q.TL.Y, Q.TR.Y), Min(Q.BL.Y, Q.BR.Y));
  YB := Max(Max(Q.TL.Y, Q.TR.Y), Max(Q.BL.Y, Q.BR.Y));
  X1 := Round(XL + (XR - XL) * 0.3);
  X2 := Round(XL + (XR - XL) * 0.7);
  Y1 := Round(YT + (YB - YT) * 0.3);
  Y2 := Round(YT + (YB - YT) * 0.7);
  SetLength(PaperVals, Max(1, (X2 - X1 + 1) div 2) * Max(1, (Y2 - Y1 + 1) div 2));
  N := 0;
  Y := Y1;
  while Y <= Y2 do
  begin
    X := X1;
    while X <= X2 do
    begin
      if (X >= 0) and (X < W) and (Y >= 0) and (Y < H) and (N < Length(PaperVals)) then
      begin
        PaperVals[N] := GrayByte(AImage.Colors[X, Y]);
        Inc(N);
      end;
      Inc(X, 2);
    end;
    Inc(Y, 2);
  end;
  if N > 0 then PaperLevel := PercentileByte(PaperVals, N, 85)
  else PaperLevel := 255;
  Contrast := PaperLevel - BgLevel;

  // 即使背景与纸面同为白色，也要清除贴近四边的细黑线/扫描仪盖边/阴影带
  ShrinkT := 0; ShrinkB := 0; ShrinkL := 0; ShrinkR := 0;
  Band := Max(3, Round(Min(W, H) * 0.05));
  Tol := Min(PaperLevel - 45, 200);
  if (Contrast >= 10) or (PaperLevel > 120) then
  begin
    ShrinkT := MeasureEdgeStrip(AImage, Q.TL, Q.TR, 0, 1, Band, Tol);
    ShrinkB := MeasureEdgeStrip(AImage, Q.BL, Q.BR, 0, -1, Band, Tol);
    ShrinkL := MeasureEdgeStrip(AImage, Q.TL, Q.BL, 1, 0, Band, Tol);
    ShrinkR := MeasureEdgeStrip(AImage, Q.TR, Q.BR, -1, 0, Band, Tol);
  end;

  Result := TFPMemoryImage.Create(W, H);
  // 第一遍：四边形外侧与左右边带置白
  for Y := 0 to H - 1 do
  begin
    XL := W; XR := -1;
    for I := 0 to 3 do
      if LineXAtY(Edges[I], Edges[(I + 1) and 3], Y, Tmp) then
      begin
        if Tmp < XL then XL := Tmp;
        if Tmp > XR then XR := Tmp;
      end;
    if XR < XL then
    begin
      for X := 0 to W - 1 do
        Result.Colors[X, Y] := colWhite;
      Continue;
    end;
    for X := 0 to W - 1 do
      if (X < XL + ShrinkL) or (X > XR - ShrinkR) then
        Result.Colors[X, Y] := colWhite
      else
        Result.Colors[X, Y] := AImage.Colors[X, Y];
  end;
  // 第二遍：上下边带置白
  if (ShrinkT > 0) or (ShrinkB > 0) then
    for X := 0 to W - 1 do
    begin
      YT := H; YB := -1;
      for I := 0 to 3 do
        if LineYAtX(Edges[I], Edges[(I + 1) and 3], X, Tmp) then
        begin
          if Tmp < YT then YT := Tmp;
          if Tmp > YB then YB := Tmp;
        end;
      if YB < YT then
      begin
        for Y := 0 to H - 1 do
          Result.Colors[X, Y] := colWhite;
        Continue;
      end;
      for Y := 0 to H - 1 do
        if (Y < YT + ShrinkT) or (Y > YB - ShrinkB) then
          Result.Colors[X, Y] := colWhite;
    end;

  // 第三遍：局部清除只占部分边长的黄色/暗色残留边带
  if (Contrast >= 10) or (PaperLevel > 120) then
  begin
    Band := Max(3, Round(Min(W, H) * 0.03));
    CleanPartialEdgeStrip(Result, Q.TL, Q.TR, 0, 1, Band, Tol);
    CleanPartialEdgeStrip(Result, Q.BL, Q.BR, 0, -1, Band, Tol);
    CleanPartialEdgeStrip(Result, Q.TL, Q.BL, 1, 0, Band, Tol);
    CleanPartialEdgeStrip(Result, Q.TR, Q.BR, -1, 0, Band, Tol);
  end;

  // 不按墨迹裁白边：保留纸张自身的页边距与上部空白
end;

{ 从四条边向内寻找贯通的纸张边线/阴影带；找不到则使用整幅画布，
  绝不按文字包络裁边，避免裁掉页眉、表格列和原有空白。 }
function AutoDetectQuad(AImage: TFPCustomImage; out Q: TQuad): Boolean;
var
  W, H, RW, RH, X, Y, D, MaxD, Cnt, Range: Integer;
  Scale, Frac: Double;
  LineThr: Byte;
  TopD, BotD, LeftD, RightD, X1, X2, Y1, Y2: Integer;
  Mask: TMask;
begin
  Q := DefaultQuad(0, 0, 0);
  if (AImage = nil) or (AImage.Width < 16) or (AImage.Height < 16) then
    Exit(False);
  W := AImage.Width;
  H := AImage.Height;
  Scale := Max(W / 600.0, H / 800.0);
  if Scale < 1 then Scale := 1;
  RW := Max(16, Round(W / Scale));
  RH := Max(16, Round(H / Scale));
  LineThr := Min(210, Max(130, ComputeInkThreshold(AImage)));
  SetLength(Mask, RW * RH);
  for Y := 0 to RH - 1 do
    for X := 0 to RW - 1 do
    begin
      Range := GrayByte(AImage.Colors[Min(W - 1, Round(X * Scale)),
                                      Min(H - 1, Round(Y * Scale))]);
      if Range < LineThr then Mask[Y * RW + X] := 1
      else Mask[Y * RW + X] := 0;
    end;

  TopD := 0;
  MaxD := Min(RH div 10, 80);
  for D := 0 to MaxD - 1 do
  begin
    Cnt := 0;
    for X := 0 to RW - 1 do Cnt := Cnt + Mask[D * RW + X];
    Frac := Cnt / RW;
    if Frac > 0.55 then TopD := D + 1 else Break;
  end;
  BotD := 0;
  for D := 0 to MaxD - 1 do
  begin
    Cnt := 0;
    for X := 0 to RW - 1 do Cnt := Cnt + Mask[(RH - 1 - D) * RW + X];
    Frac := Cnt / RW;
    if Frac > 0.55 then BotD := D + 1 else Break;
  end;
  LeftD := 0;
  MaxD := Min(RW div 10, 80);
  for D := 0 to MaxD - 1 do
  begin
    Cnt := 0;
    for Y := 0 to RH - 1 do Cnt := Cnt + Mask[Y * RW + D];
    Frac := Cnt / RH;
    if Frac > 0.55 then LeftD := D + 1 else Break;
  end;
  RightD := 0;
  for D := 0 to MaxD - 1 do
  begin
    Cnt := 0;
    for Y := 0 to RH - 1 do Cnt := Cnt + Mask[Y * RW + (RW - 1 - D)];
    Frac := Cnt / RH;
    if Frac > 0.55 then RightD := D + 1 else Break;
  end;

  // 边线外留 2px，使暗边落在四边形之外被清除
  X1 := EnsureRange(Round(LeftD * Scale) + 2, 0, W);
  X2 := EnsureRange(W - Round(RightD * Scale) - 2, 0, W);
  Y1 := EnsureRange(Round(TopD * Scale) + 2, 0, H);
  Y2 := EnsureRange(H - Round(BotD * Scale) - 2, 0, H);
  if X2 - X1 < W div 2 then begin X1 := 0; X2 := W; end;
  if Y2 - Y1 < H div 2 then begin Y1 := 0; Y2 := H; end;

  Q.TL := MakePoint(X1, Y1);
  Q.TR := MakePoint(X2, Y1);
  Q.BR := MakePoint(X2, Y2);
  Q.BL := MakePoint(X1, Y2);
  Result := True;
end;

{ 判断正立/横置排版页面是否 180° 倒置：
  1) 右下红色印章倒置后出现在左上；2) 无印章时，页内墨迹明显压在下半且上下留白都很小。 }
function IsUpsideDown(AImage: TFPCustomImage): Boolean;
var
  W, H, Stp, X, Y, RedTL, RedOther, TopInk, BotInk, FirstY, LastY, RowInk: Integer;
  BorderSum, BorderN, BorderLuma, PaperThr, X0, Y0, ColN, RowN: Integer;
  DarkBg, InPaper: Boolean;
  ColPaper, RowPaper: array of Integer;
  Thr: Byte;
  C: TFPColor;
  R8, G8, B8: Integer;
begin
  Result := False;
  W := AImage.Width;
  H := AImage.Height;
  Stp := Max(1, W div 300);
  Thr := ComputeInkThreshold(AImage);

  // 深色桌面/暗背景时，Otsu 会把背景当成墨迹，导致误判 180° 倒置。
  // 先估算四边亮度，若明显偏暗，则只在「邻近亮纸区域」内统计墨迹。
  BorderSum := 0;
  BorderN := 0;
  Y := 0;
  while Y < H do
  begin
    if (Y < Max(1, H div 25)) or (Y >= H - Max(1, H div 25)) then
    begin
      X := 0;
      while X < W do
      begin
        Inc(BorderSum, GrayByte(AImage.Colors[X, Y]));
        Inc(BorderN);
        Inc(X, Stp);
      end;
    end;
    Inc(Y, Max(1, H div 25));
  end;
  BorderLuma := BorderSum div Max(1, BorderN);
  DarkBg := BorderLuma < 195;
  PaperThr := Max(180, BorderLuma + 45);
  if DarkBg then
  begin
    ColN := (W + Stp - 1) div Stp;
    RowN := H;
    SetLength(ColPaper, ColN);
    SetLength(RowPaper, RowN);
    for X := 0 to ColN - 1 do ColPaper[X] := 0;
    for Y := 0 to RowN - 1 do RowPaper[Y] := 0;
    for Y := 0 to H - 1 do
    begin
      X := 0;
      while X < W do
      begin
        if GrayByte(AImage.Colors[X, Y]) >= PaperThr then
        begin
          Inc(RowPaper[Y]);
          Inc(ColPaper[X div Stp]);
        end;
        Inc(X, Stp);
      end;
    end;
  end;

  RedTL := 0;
  RedOther := 0;
  TopInk := 0;
  BotInk := 0;
  FirstY := -1;
  LastY := -1;
  for Y := 0 to H - 1 do
  begin
    RowInk := 0;
    X := 0;
    X0 := 0;
    while X < W do
    begin
      C := AImage.Colors[X, Y];
      InPaper := (not DarkBg) or ((RowPaper[Y] >= 3) and (ColPaper[X0] >= 3));
      if InPaper and (GrayByte(C) < Thr) then
      begin
        Inc(RowInk);
        if Y < H div 8 then Inc(TopInk);
        if Y >= H - H div 8 then Inc(BotInk);
      end;
      R8 := C.Red shr 8;
      G8 := C.Green shr 8;
      B8 := C.Blue shr 8;
      if InPaper and (R8 > 120) and (R8 > G8 + 55) and (R8 > B8 + 55) then
      begin
        if (X < W div 2) and (Y < H div 2) then Inc(RedTL)
        else Inc(RedOther);
      end;
      Inc(X, Stp);
      Inc(X0);
    end;
    if RowInk >= 2 then
    begin
      if FirstY < 0 then FirstY := Y;
      LastY := Y;
    end;
  end;
  if (RedTL >= 120) and (RedTL >= RedOther * 3) then
    Exit(True);
  if (BotInk > TopInk * 2.5) and (BotInk >= 400) and
     (FirstY >= 0) and (FirstY < H * 0.15) and
     ((H - 1 - LastY) < H * 0.15) then
    Exit(True);
end;

function DetectQuarterTurn(AImage: TFPCustomImage; out QuarterTurns: Integer): Boolean;
var
  W, H, RW, RH, Step, X, Y, Y0, X0, I, K, Total, Total2: Integer;
  Thr: Byte;
  RowCnt, ColCnt: array of Integer;
  Ink, Skip: array of Boolean;
  C: TFPColor;
  R8, G8, B8: Integer;
  S0, S90, CwTopMass, CwBotMass, CwWsum: Int64;
  RedCwBR, RedCcwBR: Integer;
  Score0, Score90, CyCw, Diff: Double;
  MinVRun, MinHRun, MarginX, MarginY: Integer;
  IsRed: Boolean;
begin
  QuarterTurns := 0;
  if (AImage = nil) or (AImage.Width < 32) or (AImage.Height < 32) then
    Exit(False);
  W := AImage.Width;
  H := AImage.Height;
  Step := Max(1, Max(W div 260, H div 360));
  RW := Max(16, (W + Step - 1) div Step);
  RH := Max(16, (H + Step - 1) div Step);
  MarginX := Max(2, RW div 10);
  MarginY := Max(2, RH div 10);
  Thr := ComputeInkThreshold(AImage);
  SetLength(Ink, RW * RH);
  SetLength(Skip, RW * RH);
  for I := 0 to RW * RH - 1 do
  begin
    Ink[I] := False;
    Skip[I] := False;
  end;
  Total := 0;
  RedCwBR := 0;
  RedCcwBR := 0;
  for Y := 0 to RH - 1 do
    for X := 0 to RW - 1 do
    begin
      C := AImage.Colors[Min(W - 1, X * Step), Min(H - 1, Y * Step)];
      // 严格饱和红：红色印章通常盖在文档右下角
      R8 := C.Red shr 8;
      G8 := C.Green shr 8;
      B8 := C.Blue shr 8;
      IsRed := (R8 > 120) and (R8 > G8 + 55) and (R8 > B8 + 55);
      // 红章像素不参与正文投影（否则大块红印/骑缝章会干扰文字方向判断）
      if (not IsRed) and (GrayByte(C) < Thr) then
      begin
        Ink[Y * RW + X] := True;
        Inc(Total);
      end;
      if IsRed then
      begin
        // 忽略紧贴页边的红色（如骑缝章切片），只把页内角落的红章作为方向线索
        if (X >= MarginX) and (X < RW - MarginX) and
           (Y >= MarginY) and (Y < RH - MarginY) then
        begin
          if (X >= RW div 2) and (Y < RH div 2) then Inc(RedCwBR);
          if (X < RW div 2) and (Y >= RH div 2) then Inc(RedCcwBR);
        end;
      end;
    end;
  if Total < 100 then
    Exit(False);

  // 剔除长直线（表格边框/贯通横线）：正立页的竖线与横置页的横线都会形成
  // 很强的投影峰，掩盖真正的文字排版方向；去掉后按剩余文字笔画的方向判断。
  MinVRun := Max(10, Round(RH * 0.04));
  MinHRun := Max(10, Round(RW * 0.05));
  for X := 0 to RW - 1 do
  begin
    Y := 0;
    while Y < RH do
    begin
      if not Ink[Y * RW + X] then
      begin
        Inc(Y);
        Continue;
      end;
      Y0 := Y;
      while (Y < RH) and Ink[Y * RW + X] do Inc(Y);
      if Y - Y0 >= MinVRun then
        for K := Y0 to Y - 1 do Skip[K * RW + X] := True;
    end;
  end;
  for Y := 0 to RH - 1 do
  begin
    X := 0;
    while X < RW do
    begin
      if not Ink[Y * RW + X] then
      begin
        Inc(X);
        Continue;
      end;
      X0 := X;
      while (X < RW) and Ink[Y * RW + X] do Inc(X);
      if X - X0 >= MinHRun then
        for K := X0 to X - 1 do Skip[Y * RW + K] := True;
    end;
  end;
  SetLength(RowCnt, RH);
  SetLength(ColCnt, RW);
  for Y := 0 to RH - 1 do RowCnt[Y] := 0;
  for X := 0 to RW - 1 do ColCnt[X] := 0;
  Total2 := 0;
  for Y := 0 to RH - 1 do
    for X := 0 to RW - 1 do
      if Ink[Y * RW + X] and not Skip[Y * RW + X] then
      begin
        Inc(RowCnt[Y]);
        Inc(ColCnt[X]);
        Inc(Total2);
      end;
  if Total2 < 80 then
  begin
    // 几乎全是线框的页面：退回原始投影
    Total2 := 0;
    for Y := 0 to RH - 1 do RowCnt[Y] := 0;
    for X := 0 to RW - 1 do ColCnt[X] := 0;
    for Y := 0 to RH - 1 do
      for X := 0 to RW - 1 do
        if Ink[Y * RW + X] then
        begin
          Inc(RowCnt[Y]);
          Inc(ColCnt[X]);
          Inc(Total2);
        end;
    if Total2 < 1 then Total2 := 1;
  end;

  S0 := 0;
  for Y := 0 to RH - 1 do S0 := S0 + Int64(RowCnt[Y]) * RowCnt[Y];
  S90 := 0;
  for X := 0 to RW - 1 do S90 := S90 + Int64(ColCnt[X]) * ColCnt[X];
  Score0 := S0 / Total2;
  Score90 := S90 / Total2;
  // 正立或 180° 倒置页：文字行投影集中度不低于列投影
  if Score90 <= Score0 * 1.20 then
  begin
    if IsUpsideDown(AImage) then QuarterTurns := 2;
    Exit(True);
  end;

  // 虚拟顺时针 90°：新行 y = 原列 x，故新图墨迹垂直重心与中段墨量可直接由列投影得出
  CwWsum := 0;
  CwTopMass := 0;
  CwBotMass := 0;
  for X := 0 to RW - 1 do
  begin
    Inc(CwWsum, Int64(ColCnt[X]) * X);
    if (X >= RW div 10) and (X < RW * 3 div 10) then Inc(CwTopMass, ColCnt[X]);
    if (X >= RW * 7 div 10) and (X < RW * 9 div 10) then Inc(CwBotMass, ColCnt[X]);
  end;
  CyCw := CwWsum / (Total * RW);
  Diff := Double(CwBotMass - CwTopMass) / Total;

  // 判据按可靠度排序：红色印章右下 > 内容集中在上半（下方留白） > 表格/正文下密上疏
  if (RedCwBR + RedCcwBR >= 12) and
     (Abs(RedCwBR - RedCcwBR) >= Max(8, (RedCwBR + RedCcwBR) div 6)) then
  begin
    if RedCcwBR > RedCwBR then QuarterTurns := 3
    else QuarterTurns := 1;
  end
  else if Abs(CyCw - 0.5) >= 0.14 then
  begin
    if CyCw < 0.5 then QuarterTurns := 1
    else QuarterTurns := 3;
  end
  else
  begin
    // 正确朝上时，正文/表格下中段通常比页眉区更密；Diff 为顺时针视图的“下减上”
    if Diff < -0.004 then QuarterTurns := 3
    else QuarterTurns := 1;
  end;
  Result := True;
end;

function DetectPageTurn(AImage: TFPCustomImage; out QuarterTurns: Integer): Boolean;
var
  T1, T2: Integer;
  Rot: TFPMemoryImage;
begin
  QuarterTurns := 0;
  if not DetectQuarterTurn(AImage, T1) then
    Exit(False);
  if (T1 = 1) or (T1 = 3) then
  begin
    Rot := RotateImage90(AImage, T1);
    try
      T2 := 0;
      if DetectQuarterTurn(Rot, T2) then
        T1 := (T1 + T2) and 3;
    finally
      Rot.Free;
    end;
  end;
  QuarterTurns := T1;
  Result := True;
end;

function RotateImage90(AImage: TFPCustomImage; QuarterTurns: Integer): TFPMemoryImage;
var
  W, H, X, Y: Integer;
begin
  if AImage = nil then Exit(nil);
  W := AImage.Width;
  H := AImage.Height;
  case QuarterTurns mod 4 of
    1:
      begin
        Result := TFPMemoryImage.Create(H, W);
        for Y := 0 to W - 1 do
          for X := 0 to H - 1 do
            Result.Colors[X, Y] := AImage.Colors[Y, H - 1 - X];
      end;
    2:
      begin
        Result := TFPMemoryImage.Create(W, H);
        for Y := 0 to H - 1 do
          for X := 0 to W - 1 do
            Result.Colors[X, Y] := AImage.Colors[W - 1 - X, H - 1 - Y];
      end;
    3:
      begin
        Result := TFPMemoryImage.Create(H, W);
        for Y := 0 to W - 1 do
          for X := 0 to H - 1 do
            Result.Colors[X, Y] := AImage.Colors[W - 1 - Y, X];
      end;
  else
    Result := nil;
  end;
end;

function CorrectImage(var AImage: TFPCustomImage; var AQuad: TQuad;
  out ASkewAngle: Double; const ASettings: TCorrectionSettings;
  out AResult: TFPCustomImage): Boolean;
var
  Angle: Double;
  Q: TQuad;
  Turn, W, H, Band: Integer;
  Tol: Double;
  Clean, SrcImg, Rotated: TFPCustomImage;
  Owned: Boolean;
begin
  AResult := nil;
  ASkewAngle := 0;
  if AImage = nil then
    Exit(False);

  if ASettings.AutoRotate and DetectPageTurn(AImage, Turn) and
     (Turn <> 0) then
  begin
    Rotated := RotateImage90(AImage, Turn);
    if Rotated <> nil then
    begin
      AImage := Rotated;  // 原图不释放，由调用方接管
      if AutoDetectQuad(AImage, Q) then
        AQuad := Q;
    end;
  end;

  Q := AQuad;
  SrcImg := AImage;
  Clean := nil;
  Owned := False;
  if ASettings.RemoveBackground and IsQuadConvex(Q) then
  begin
    Clean := RemoveBorderBackground(AImage, Q, ASettings);
    if Clean <> nil then
    begin
      SrcImg := Clean;
      Owned := True;
    end;
  end;
  try
    if ASettings.Mode in [cmPerspective, cmBoth] then
    begin
      AResult := PerspectiveImage(SrcImg, Q, ASettings);
      if AResult <> nil then
        Exit(True);
    end;

    if not ASettings.DeskewEnabled then
    begin
      ASkewAngle := 0;
      AResult := DeskewImage(SrcImg, 0, ASettings);
      Result := AResult <> nil;
    end
    else
    begin
      if Abs(ASettings.ManualAngle) > 1E-6 then
        Angle := ASettings.ManualAngle
      else if not EstimateSkewAngle(SrcImg, Angle) then
        Angle := 0;
      ASkewAngle := Angle;
      AResult := DeskewImage(SrcImg, Angle, ASettings);
      Result := AResult <> nil;
      // 旋转校直后画布边缘重新对齐，再次清理最外缘残留的淡黄/浅灰扫描边带
      if Result and ASettings.RemoveBackground then
      begin
        W := AResult.Width;
        H := AResult.Height;
        Band := Max(3, Round(Min(W, H) * 0.03));
        Tol := 200;
        CleanPartialEdgeStrip(AResult, MakePoint(0, 0), MakePoint(W - 1, 0), 0, 1, Band, Tol);
        CleanPartialEdgeStrip(AResult, MakePoint(0, H - 1), MakePoint(W - 1, H - 1), 0, -1, Band, Tol);
        CleanPartialEdgeStrip(AResult, MakePoint(0, 0), MakePoint(0, H - 1), 1, 0, Band, Tol);
        CleanPartialEdgeStrip(AResult, MakePoint(W - 1, 0), MakePoint(W - 1, H - 1), -1, 0, Band, Tol);
      end;
    end;
  finally
    if Owned then
      Clean.Free;
  end;
end;

function CorrectPage(APage: TScanPage; const ASettings: TCorrectionSettings;
  out AResult: TFPCustomImage): Boolean;
var
  Img: TFPCustomImage;
  Q: TQuad;
  Turn: Integer;
  Cfg: TCorrectionSettings;
  Angle: Double;
begin
  AResult := nil;
  if (APage = nil) or (APage.Image = nil) then
    Exit(False);

  if ASettings.AutoRotate and DetectPageTurn(APage.Image, Turn) and
     (Turn <> 0) then
  begin
    APage.Image := RotateImage90(APage.Image, Turn);
    if AutoDetectQuad(APage.Image, Q) then
      APage.Quad := Q;
  end;

  Img := APage.Image;
  Q := APage.Quad;
  Cfg := ASettings;
  Cfg.AutoRotate := False;  // 转正已在上面完成
  Result := CorrectImage(Img, Q, Angle, Cfg, AResult);
  APage.SkewAngle := Angle;
end;

end.
