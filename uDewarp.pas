unit uDewarp;

{$mode objfpc}{$H+}

interface

uses
  fpimage, uGeometry;

type
  TRowPoly = array[0..4] of Double;

  { 单条横线实测位移节点（按竖条中点 T=(x-W/2)/(W/2) 升序），
    节点间线性插值、端外保持端值，避免高次多项式在表格边缘（卷边/缺条带处）振荡外推 }
  TRowNodes = record
    Count: Integer;
    T: array[0..23] of Double;
    D: array[0..23] of Double;
  end;

  { 单条竖线的水平位移剖面：保留分条实测节点，节点间线性插值 }
  TColProfile = record
    Count: Integer;
    T: array[0..15] of Double;  // 分条归一化纵坐标 S（升序）
    D: array[0..15] of Double;  // 相对竖线均值的水平位移 dx（源图像素）
  end;

  { 页面弯曲模型：二次拱曲 dy(x) = A*(x-Cx)^2 + B*(x-Cx)，
    以及卷曲纸张的桶形纵向压缩 y' = Cy + (y-Cy)*(1 - K*((W/2)^2-(x-Cx)^2))；
    对带表格横线的页面，按每条横线实测的横向弯曲剖面逐行拟合（UseTable），
    行间线性插值，可还原非对称波浪形/带折痕的纸张弯曲并拉直每条横线。 }
  TCurveCoeffs = record
    A, B: Double;
    Slope: Double;      // 表格横线残差线性斜率（dy/dx），用于消除残余整体倾斜
    K: Double;          // 桶形压缩系数（>0：纸张中部纵向压缩、上下横线反向弯）
    Cy: Double;         // 桶形中心 Y；<=0 时取图像中心
    UseTable: Boolean;  // 使用表格横线逐行位移剖面
    RowCount: Integer;  // 有效横线条数
    RowY: array of Double;      // 各横线中心 Y（升序）
    RowPoly: array of TRowPoly; // 各横线平移剖面 dev(T)=Σ RowPoly[J][i]*T^i，T=(x-W/2)/(W/2)
    RowProf: array of TRowNodes; // 各横线位移节点剖面（去噪后实测点线性插值）
    UseCols: Boolean;   // 使用表格竖线逐列水平位移剖面
    ColCount: Integer;  // 有效竖线条数
    ColX: array of Double;      // 各竖线中心 X（升序，源图坐标）
    ColProf: array of TColProfile; // 各竖线水平位移剖面 dx(S)
    ColCy, ColHalf: Double;     // 竖线剖面的 Y 中心与半高（归一化 S）
    DevXMin, DevXMax: Double;   // 水平位移范围
    DevMin, DevMax: Double; // 位移场在整页范围内的最小/最大纵向位移
    Confidence: Double; // 0..1，弯曲检测可信度
    Valid: Boolean;
  end;

  TDewarpSettings = record
    Strength: Double;   // 0..1，形变强度（1 = 完全拉直）
    AutoCrop: Boolean;
    MarginPx: Integer;
    FillWhite: Boolean;
  end;

function DefaultDewarpSettings: TDewarpSettings;

{ 清零曲线系数（手动指定 A/B 前也应先调用，避免未初始化字段） }
procedure ClearCurveCoeffs(out ACoeffs: TCurveCoeffs);

{ 自动检测文字行弯曲曲线：按竖条行投影互相关求每行位移，再最小二乘二次拟合 }
function EstimatePageCurvature(AImage: TFPCustomImage;
  out Coeffs: TCurveCoeffs): Boolean;

{ 手动控制点拟合二次曲线（至少 3 个点） }
function FitQuadraticCurve(const Pts: array of TPointF; ACenterX: Double;
  out A, B: Double): Boolean;

{ 非线性纸张展平：反向映射 + 双线性重采样，把弯曲的文字行拉成直线。
  返回新图像，由调用方释放。 }
function DewarpImage(AImage: TFPCustomImage; const Coeffs: TCurveCoeffs;
  const ASettings: TDewarpSettings): TFPCustomImage;

implementation

uses
  Math, SysUtils, uCorrector;

function ClampI(V, Lo, Hi: Integer): Integer; inline;
begin
  if V < Lo then Result := Lo
  else if V > Hi then Result := Hi
  else Result := V;
end;

function ClampD(V, Lo, Hi: Double): Double; inline;
begin
  if V < Lo then Result := Lo
  else if V > Hi then Result := Hi
  else Result := V;
end;

function DefaultDewarpSettings: TDewarpSettings;
begin
  Result.Strength := 1.0;
  Result.AutoCrop := True;
  Result.MarginPx := 8;
  Result.FillWhite := True;
end;

procedure ClearCurveCoeffs(out ACoeffs: TCurveCoeffs);
var
  I: Integer;
begin
  ACoeffs.A := 0;
  ACoeffs.B := 0;
  ACoeffs.Slope := 0;
  ACoeffs.K := 0;
  ACoeffs.Cy := 0;
  ACoeffs.UseTable := False;
  ACoeffs.RowCount := 0;
  SetLength(ACoeffs.RowY, 0);
  SetLength(ACoeffs.RowPoly, 0);
  SetLength(ACoeffs.RowProf, 0);
  ACoeffs.UseCols := False;
  ACoeffs.ColCount := 0;
  SetLength(ACoeffs.ColX, 0);
  SetLength(ACoeffs.ColProf, 0);
  ACoeffs.ColCy := 0;
  ACoeffs.ColHalf := 0;
  ACoeffs.DevXMin := 0;
  ACoeffs.DevXMax := 0;
  ACoeffs.DevMin := 0;
  ACoeffs.DevMax := 0;
  ACoeffs.Confidence := 0;
  ACoeffs.Valid := False;
end;

type
  TSolveMatrix = array[0..2, 0..3] of Double;
  TSolveVector = array[0..2] of Double;

function Solve3(const M: TSolveMatrix;
  out X: TSolveVector): Boolean;
var
  A: TSolveMatrix;
  I, J, K, Pivot: Integer;
  Tmp: Double;
begin
  Result := False;
  FillChar(X, SizeOf(X), 0);
  A := M;
  for I := 0 to 2 do
  begin
    Pivot := I;
    for J := I + 1 to 2 do
      if Abs(A[J, I]) > Abs(A[Pivot, I]) then
        Pivot := J;
    if Abs(A[Pivot, I]) < 1E-12 then
      Exit;
    for K := 0 to 3 do
    begin
      Tmp := A[I, K]; A[I, K] := A[Pivot, K]; A[Pivot, K] := Tmp;
    end;
    for J := I + 1 to 2 do
    begin
      Tmp := A[J, I] / A[I, I];
      for K := I to 3 do
        A[J, K] := A[J, K] - Tmp * A[I, K];
    end;
  end;
  for I := 2 downto 0 do
  begin
    Tmp := A[I, 3];
    for J := I + 1 to 2 do
      Tmp := Tmp - A[I, J] * X[J];
    X[I] := Tmp / A[I, I];
  end;
  Result := True;
end;

function FitQuadraticCurve(const Pts: array of TPointF; ACenterX: Double;
  out A, B: Double): Boolean;
var
  M: TSolveMatrix;
  Sol: TSolveVector;
  I: Integer;
  X, Y: Double;
begin
  A := 0; B := 0;
  if Length(Pts) < 3 then
    Exit(False);
  FillChar(M, SizeOf(M), 0);
  for I := 0 to High(Pts) do
  begin
    X := Pts[I].X - ACenterX;
    Y := Pts[I].Y;
    M[0, 0] := M[0, 0] + 1;
    M[0, 1] := M[0, 1] + X;
    M[0, 2] := M[0, 2] + X * X;
    M[0, 3] := M[0, 3] + Y;
    M[1, 2] := M[1, 2] + X * X * X;
    M[1, 3] := M[1, 3] + X * Y;
    M[2, 2] := M[2, 2] + X * X * X * X;
    M[2, 3] := M[2, 3] + X * X * Y;
  end;
  M[1, 0] := M[0, 1]; M[1, 1] := M[0, 2];
  M[2, 0] := M[0, 2]; M[2, 1] := M[1, 2];
  if not Solve3(M, Sol) then
    Exit(False);
  A := Sol[2];
  B := Sol[1];
  Result := True;
end;

{ 卷曲纸张的桶形纵向压缩检测：
  带横线的表格页若中部被纵向压缩，则上半横线中部下弯、下半横线中部上弯；
  上下弯曲相互抵消，故按每条横线去线性倾斜后联合拟合 K：
  dev(x,y) = -K * ((W/2)^2-(x-Cx)^2) * (y-Cy) }
function EstimateBarrelCurvature(AImage: TFPCustomImage; W, H: Integer;
  Threshold: Byte; out Coeffs: TCurveCoeffs): Boolean;
const
  Strips = 20;
var
  RowCnt: array of Integer;
  IsRule: array of Boolean;
  RuleY: array of Double;
  Devs: array of array of Double;
  Slopes: array of Double;
  X, J, S, D, Lo, Hi, Cnt, BestY, BestCnt, NDev, Nslope: Integer;
  StripW: Integer;
  SumY, SumW, Cy, T, Gx, G, Num, Den, Slope, SlopeMed, MeanG, MeanDev, Kb, MaxB: Double;
  Sx, Sxx, Sxy, Sn, R2, SSE, SST, MG, MD, Tmp: Double;
  BarrelOK, SlopeOK: Boolean;
begin
  ClearCurveCoeffs(Coeffs);
  Result := False;
  if (W < 200) or (H < 100) then Exit;
  SetLength(RowCnt, H);
  SetLength(IsRule, H);
  for J := 0 to H - 1 do
  begin
    Cnt := 0;
    for S := 0 to W - 1 do
      if GrayByte(AImage.Colors[S, J]) < Threshold then Inc(Cnt);
    RowCnt[J] := Cnt;
    IsRule[J] := Cnt > W * 0.30;
  end;
  SetLength(RuleY, 0);
  J := 0;
  while J < H do
  begin
    if not IsRule[J] then begin Inc(J); Continue; end;
    SumY := 0; SumW := 0;
    while (J < H) and IsRule[J] do
    begin
      SumY := SumY + J * RowCnt[J];
      SumW := SumW + RowCnt[J];
      Inc(J);
    end;
    if SumW > 0 then
    begin
      SetLength(RuleY, Length(RuleY) + 1);
      RuleY[High(RuleY)] := SumY / SumW;
    end;
  end;
  if Length(RuleY) < 4 then Exit;
  Cy := (RuleY[0] + RuleY[High(RuleY)]) / 2;

  StripW := W div Strips;
  SetLength(Devs, Length(RuleY), Strips);
  for J := 0 to High(RuleY) do
    for S := 0 to Strips - 1 do
    begin
      Lo := Max(0, Round(RuleY[J]) - 8);
      Hi := Min(H - 1, Round(RuleY[J]) + 8);
      BestY := -1; BestCnt := 0;
      for D := Lo to Hi do
      begin
        Cnt := 0;
        for X := S * StripW to Min(W - 1, (S + 1) * StripW - 1) do
          if GrayByte(AImage.Colors[X, D]) < Threshold then Inc(Cnt);
        if Cnt > BestCnt then begin BestCnt := Cnt; BestY := D; end;
      end;
      Devs[J, S] := -1E9;
      if (BestY >= 0) and (BestCnt >= StripW * 0.20) then
      begin
        SumY := 0; SumW := 0;
        for D := Max(Lo, BestY - 2) to Min(Hi, BestY + 2) do
        begin
          Cnt := 0;
          for X := S * StripW to Min(W - 1, (S + 1) * StripW - 1) do
            if GrayByte(AImage.Colors[X, D]) < Threshold then Inc(Cnt);
          if Cnt >= StripW * 0.12 then
          begin
            SumY := SumY + D * Cnt;
            SumW := SumW + Cnt;
          end;
        end;
        if SumW > 0 then Devs[J, S] := SumY / SumW - RuleY[J];
      end;
    end;

  // 每条横线先去除线性倾斜，再按均值中心化联合拟合 K
  Num := 0; Den := 0; NDev := 0; Nslope := 0;
  SetLength(Slopes, 0);
  for J := 0 to High(RuleY) do
  begin
    Sx := 0; MeanDev := 0; Sxx := 0; Sxy := 0; MeanG := 0; Sn := 0;
    for S := 0 to Strips - 1 do
      if Devs[J, S] > -1E8 then
      begin
        T := (S + 0.5) * StripW - W / 2;
        Gx := Sqr(W / 2) - T * T;
        G := -Gx * (RuleY[J] - Cy);
        Sx := Sx + T; Sxx := Sxx + T * T;
        Sxy := Sxy + T * Devs[J, S];
        MeanDev := MeanDev + Devs[J, S];
        MeanG := MeanG + G;
        Sn := Sn + 1;
      end;
    if Sn < 4 then Continue;
    Sx := Sx / Sn; MeanDev := MeanDev / Sn;
    MeanG := MeanG / Sn;
    Slope := (Sn * Sxy - Sx * Sn * MeanDev) / (Sn * Sxx - Sn * Sx * Sx);
    SetLength(Slopes, Nslope + 1);
    Slopes[Nslope] := Slope;
    Inc(Nslope);
    for S := 0 to Strips - 1 do
      if Devs[J, S] > -1E8 then
      begin
        T := (S + 0.5) * StripW - W / 2;
        Gx := Sqr(W / 2) - T * T;
        MG := -Gx * (RuleY[J] - Cy) - MeanG;
        MD := Devs[J, S] - Slope * (T - Sx) - MeanDev;
        Num := Num + MD * MG;
        Den := Den + MG * MG;
        Inc(NDev);
      end;
  end;

  // 各横线残差线性斜率的中位数：消除校直后残留的整体倾斜
  SlopeMed := 0;
  if Nslope > 0 then
  begin
    for J := 0 to Nslope - 2 do
      for S := J + 1 to Nslope - 1 do
        if Slopes[S] < Slopes[J] then
        begin
          Tmp := Slopes[J]; Slopes[J] := Slopes[S]; Slopes[S] := Tmp;
        end;
    SlopeMed := Slopes[Nslope div 2];
  end;
  SlopeOK := Abs(SlopeMed) * (W / 2) >= 1.5;

  BarrelOK := False;
  if (Den > 0) and (NDev >= Strips * 2) then
  begin
    Kb := Num / Den;
    MaxB := Abs(Kb) * Sqr(W / 2);
    if (MaxB >= 0.004) and (MaxB <= 0.30) then
    begin
      // 拟合优度：按去线性倾斜后的离差计算 R²
      SSE := 0; SST := 0;
      for J := 0 to High(RuleY) do
      begin
        Sx := 0; MeanDev := 0; Sxx := 0; Sxy := 0; MeanG := 0; Sn := 0;
        for S := 0 to Strips - 1 do
          if Devs[J, S] > -1E8 then
          begin
            T := (S + 0.5) * StripW - W / 2;
            Gx := Sqr(W / 2) - T * T;
            G := -Gx * (RuleY[J] - Cy);
            Sx := Sx + T; Sxx := Sxx + T * T;
            Sxy := Sxy + T * Devs[J, S];
            MeanDev := MeanDev + Devs[J, S];
            MeanG := MeanG + G;
            Sn := Sn + 1;
          end;
        if Sn < 4 then Continue;
        Sx := Sx / Sn; MeanDev := MeanDev / Sn;
        MeanG := MeanG / Sn;
        Slope := (Sn * Sxy - Sx * Sn * MeanDev) / (Sn * Sxx - Sn * Sx * Sx);
        for S := 0 to Strips - 1 do
          if Devs[J, S] > -1E8 then
          begin
            T := (S + 0.5) * StripW - W / 2;
            Gx := Sqr(W / 2) - T * T;
            MG := -Gx * (RuleY[J] - Cy) - MeanG;
            MD := Devs[J, S] - Slope * (T - Sx) - MeanDev;
            SSE := SSE + Sqr(MD - Kb * MG);
            SST := SST + Sqr(MD);
          end;
      end;
      if SST > 0 then
      begin
        R2 := 1 - SSE / SST;
        BarrelOK := R2 >= 0.45;
      end;
    end;
  end;

  if not (BarrelOK or SlopeOK) then Exit;
  Coeffs.Slope := SlopeMed;
  if BarrelOK then
  begin
    Coeffs.K := Kb;
    Coeffs.Cy := Cy;
    Coeffs.Confidence := ClampD(MaxB / 0.03, 0, 1) * ClampD(R2, 0, 1);
  end
  else
    Coeffs.Confidence := 0.30;
  Coeffs.Valid := True;
  Result := True;
end;

type
  TPolyMatrix = array[0..14, 0..15] of Double;
  TPolyVector = array[0..14] of Double;

function Solve15(var M: TPolyMatrix; out X: TPolyVector): Boolean;
var
  I, J, K, P: Integer;
  Tmp: Double;
begin
  Result := False;
  FillChar(X, SizeOf(X), 0);
  for I := 0 to 14 do
  begin
    P := I;
    for J := I + 1 to 14 do
      if Abs(M[J, I]) > Abs(M[P, I]) then P := J;
    if Abs(M[P, I]) < 1E-12 then Exit;
    if P <> I then
      for K := I to 15 do
      begin
        Tmp := M[I, K]; M[I, K] := M[P, K]; M[P, K] := Tmp;
      end;
    for J := I + 1 to 14 do
    begin
      Tmp := M[J, I] / M[I, I];
      if Tmp <> 0 then
        for K := I to 15 do M[J, K] := M[J, K] - Tmp * M[I, K];
    end;
  end;
  for I := 14 downto 0 do
  begin
    Tmp := M[I, 15];
    for J := I + 1 to 14 do Tmp := Tmp - M[I, J] * X[J];
    X[I] := Tmp / M[I, I];
  end;
  Result := True;
end;

procedure Basis15(T, S: Double; out B: TPolyVector);
var
  I, J: Integer;
  TP, SP: Double;
begin
  SP := 1;
  for J := 0 to 2 do
  begin
    TP := 1;
    for I := 0 to 4 do
    begin
      B[J * 5 + I] := SP * TP;
      TP := TP * T;
    end;
    SP := SP * S;
  end;
end;

function EvalRowPoly(const P: TRowPoly; T: Double): Double;
var
  I: Integer;
  TP: Double;
begin
  Result := 0; TP := 1;
  for I := 0 to 4 do
  begin
    Result := Result + P[I] * TP;
    TP := TP * T;
  end;
end;

{ 实测节点剖面：节点间线性插值，端外保持端值（不向表格外振荡外推） }
function EvalRowNodes(const R: TRowNodes; T: Double): Double;
var
  Lo, Hi, Mid: Integer;
  Wt: Double;
begin
  if R.Count <= 0 then Exit(0);
  if T <= R.T[0] then Exit(R.D[0]);
  if T >= R.T[R.Count - 1] then Exit(R.D[R.Count - 1]);
  Lo := 0; Hi := R.Count - 1;
  while Hi - Lo > 1 do
  begin
    Mid := (Lo + Hi) div 2;
    if R.T[Mid] <= T then Lo := Mid else Hi := Mid;
  end;
  Wt := (T - R.T[Lo]) / (R.T[Hi] - R.T[Lo]);
  Result := (1 - Wt) * R.D[Lo] + Wt * R.D[Hi];
end;

{ 按源图纵向位置 Y 在相邻两条横线的位移剖面间线性插值。
  首末横线之外不做常数外推：位移场在页顶 YTop 收敛到统一值 DevMax、在页底 YBot 收敛到
  统一值 DevMin（保证纸张上下边映射为直线且贴齐画布上下沿）。否则卷曲的页边（如文件夹的
  别针所在的页顶）会连同白边整体平移，边缘不直、内容缩在页面内部。 }
function EvalTableDev(const C: TCurveCoeffs; T, Y, YTop, YBot: Double): Double;
var
  Lo, Hi, Mid: Integer;
  Wt, Y0, Y1, Base: Double;
begin
  Result := 0;
  if C.RowCount <= 0 then Exit;
  if Y <= C.RowY[0] then
  begin
    Base := EvalRowNodes(C.RowProf[0], T);
    // 权重在首条横线的实际源位置（RowY[0]+dev）处达到 1，避免页顶渐变削弱首条横线本身的校正
    if C.RowY[0] + Base > YTop then
      Wt := ClampD((Y - YTop) / Max(1E-6, C.RowY[0] + Base - YTop), 0, 1)
    else
      Wt := 1;
    Exit(C.DevMax + (Base - C.DevMax) * Wt);
  end;
  if Y >= C.RowY[C.RowCount - 1] then
  begin
    Base := EvalRowNodes(C.RowProf[C.RowCount - 1], T);
    if YBot > C.RowY[C.RowCount - 1] + Base then
      Wt := ClampD((YBot - Y) / Max(1E-6, YBot - C.RowY[C.RowCount - 1] - Base), 0, 1)
    else
      Wt := 1;
    Exit(C.DevMin + (Base - C.DevMin) * Wt);
  end;
  Lo := 0; Hi := C.RowCount - 1;
  while Hi - Lo > 1 do
  begin
    Mid := (Lo + Hi) div 2;
    if C.RowY[Mid] <= Y then Lo := Mid else Hi := Mid;
  end;
  Y0 := C.RowY[Lo]; Y1 := C.RowY[Hi];
  Wt := (Y - Y0) / (Y1 - Y0);
  Result := (1 - Wt) * EvalRowNodes(C.RowProf[Lo], T) +
            Wt * EvalRowNodes(C.RowProf[Hi], T);
end;

{ 单条竖线水平位移剖面：按 S 在实测分条节点间线性插值，端外保持端值 }
function EvalColProfile(const P: TColProfile; S: Double): Double;
var
  Lo, Hi, Mid: Integer;
  Wt: Double;
begin
  if P.Count <= 0 then Exit(0);
  if S <= P.T[0] then Exit(P.D[0]);
  if S >= P.T[P.Count - 1] then Exit(P.D[P.Count - 1]);
  Lo := 0; Hi := P.Count - 1;
  while Hi - Lo > 1 do
  begin
    Mid := (Lo + Hi) div 2;
    if P.T[Mid] <= S then Lo := Mid else Hi := Mid;
  end;
  Wt := (S - P.T[Lo]) / (P.T[Hi] - P.T[Lo]);
  Result := (1 - Wt) * P.D[Lo] + Wt * P.D[Hi];
end;

{ 按源图横向位置 Sx 在相邻两条竖线的水平位移剖面间线性插值；S 为归一化纵向坐标 }
function EvalColDev(const C: TCurveCoeffs; Sx, S: Double): Double;
var
  Lo, Hi, Mid: Integer;
  Wt: Double;
begin
  Result := 0;
  if C.ColCount <= 0 then Exit;
  if Sx <= C.ColX[0] then
    Exit(EvalColProfile(C.ColProf[0], S));
  if Sx >= C.ColX[C.ColCount - 1] then
    Exit(EvalColProfile(C.ColProf[C.ColCount - 1], S));
  Lo := 0; Hi := C.ColCount - 1;
  while Hi - Lo > 1 do
  begin
    Mid := (Lo + Hi) div 2;
    if C.ColX[Mid] <= Sx then Lo := Mid else Hi := Mid;
  end;
  Wt := (Sx - C.ColX[Lo]) / (C.ColX[Hi] - C.ColX[Lo]);
  Result := (1 - Wt) * EvalColProfile(C.ColProf[Lo], S) +
            Wt * EvalColProfile(C.ColProf[Hi], S);
end;

type
  TRowMat5 = array[0..4, 0..5] of Double;

function Solve5(var M: TRowMat5; out X: TRowPoly): Boolean;
var
  I, J, K, P: Integer;
  Tmp: Double;
begin
  Result := False;
  FillChar(X, SizeOf(X), 0);
  for I := 0 to 4 do
  begin
    P := I;
    for J := I + 1 to 4 do
      if Abs(M[J, I]) > Abs(M[P, I]) then P := J;
    if Abs(M[P, I]) < 1E-12 then Exit;
    if P <> I then
      for K := I to 5 do
      begin
        Tmp := M[I, K]; M[I, K] := M[P, K]; M[P, K] := Tmp;
      end;
    for J := I + 1 to 4 do
    begin
      Tmp := M[J, I] / M[I, I];
      if Tmp <> 0 then
        for K := I to 5 do M[J, K] := M[J, K] - Tmp * M[I, K];
    end;
  end;
  for I := 4 downto 0 do
  begin
    Tmp := M[I, 5];
    for J := I + 1 to 4 do Tmp := Tmp - M[I, J] * X[J];
    X[I] := Tmp / M[I, I];
  end;
  Result := True;
end;

function FitRowPoly(const PtT, PtD: array of Double; N: Integer;
  out P: TRowPoly): Boolean;
var
  M: TRowMat5;
  I, J, K, Pow: Integer;
  BT, BD, T2, T3, T4: Double;
begin
  FillChar(M, SizeOf(M), 0);
  for K := 0 to N - 1 do
  begin
    BT := PtT[K];
    BD := PtD[K];
    T2 := BT * BT; T3 := T2 * BT; T4 := T2 * T2;
    // 基函数 [1, T, T^2, T^3, T^4]
    M[0, 0] := M[0, 0] + 1;     M[0, 1] := M[0, 1] + BT;   M[0, 2] := M[0, 2] + T2;
    M[0, 3] := M[0, 3] + T3;    M[0, 4] := M[0, 4] + T4;    M[0, 5] := M[0, 5] + BD;
    M[1, 1] := M[1, 1] + T2;    M[1, 2] := M[1, 2] + T3;    M[1, 3] := M[1, 3] + T4;    M[1, 4] := M[1, 4] + T4 * BT;
    M[1, 5] := M[1, 5] + BT * BD;
    M[2, 2] := M[2, 2] + T4;    M[2, 3] := M[2, 3] + T4 * BT; M[2, 4] := M[2, 4] + T4 * T2;
    M[2, 5] := M[2, 5] + T2 * BD;
    M[3, 3] := M[3, 3] + T4 * T2; M[3, 4] := M[3, 4] + T4 * T3;
    M[3, 5] := M[3, 5] + T3 * BD;
    M[4, 4] := M[4, 4] + T4 * T4;
    M[4, 5] := M[4, 5] + T4 * BD;
  end;
  for I := 0 to 4 do
    for J := 0 to I - 1 do
      M[I, J] := M[J, I];
  for I := 0 to 4 do M[I, I] := M[I, I] + 1E-9;
  Result := Solve5(M, P);
end;

function EvalVec15(const CV: TPolyVector; T, S: Double): Double;
var
  I, J: Integer;
  TP, SP: Double;
begin
  Result := 0;
  SP := 1;
  for J := 0 to 2 do
  begin
    TP := 1;
    for I := 0 to 4 do
    begin
      Result := Result + CV[J * 5 + I] * SP * TP;
      TP := TP * T;
    end;
    SP := SP * S;
  end;
end;

function FitTablePoly(const PT, PS, PD, PW: array of Double; N: Integer;
  out CV: TPolyVector): Boolean;
var
  M: TPolyMatrix;
  B: TPolyVector;
  I, J, K: Integer;
  Wt: Double;
begin
  FillChar(M, SizeOf(M), 0);
  for K := 0 to N - 1 do
  begin
    Wt := PW[K];
    if Wt <= 0 then Continue;
    Basis15(PT[K], PS[K], B);
    for I := 0 to 14 do
    begin
      for J := 0 to 14 do M[I, J] := M[I, J] + Wt * B[I] * B[J];
      M[I, 15] := M[I, 15] + Wt * B[I] * PD[K];
    end;
  end;
  for I := 0 to 14 do M[I, I] := M[I, I] + 1E-9;
  Result := Solve15(M, CV);
end;

type
  TColTrack = record
    LastX: Double;
    LastStrip: Integer;
    Hits: Integer;
    Xs: array[0..15] of Double;
    Ts: array[0..15] of Double;
  end;

{ 表格竖线横向位移剖面：在表格纵向范围内分 16 个横条，逐条检测贯通竖线，
  聚类成列线轨迹（允许弯曲竖线相邻横条 10px 内位移），逐线记录各横条实测
  水平位移 dx(S) 并以线性插值成剖面；四次拟合仅用于剔除伪轨迹。
  用于拉直倾斜/弯曲的竖向表格线（如右边界向一侧歪斜），使表格列成矩形。 }
procedure DetectColumnProfiles(AImage: TFPCustomImage; W, H: Integer;
  Threshold: Byte; const RuleY: array of Double; RuleCount: Integer;
  var Coeffs: TCurveCoeffs);
const
  Strips = 16;
var
  Tracks: array of TColTrack;
  CCount: array of Integer;
  YT, YB, YMid, YHalf, PeakX, Tn, Yc: Double;
  Strip, X, Y, XX, X0, XEnd, YLo, YHi, Ht, Tr, BestTrack, N, I, K, Cnt: Integer;
  BestDist, SumX, SumW, Wt: Double;
  ColX: array of Double;
  ColProf: array of TColProfile;
  Prof: TColProfile;
  RT, RD: array of Double;
  P: TRowPoly;
  Dev, XMean, RMS, SSE, D: Double;
  MinDX, MaxDX, SpanX: Double;
begin
  Coeffs.UseCols := False;
  Coeffs.ColCount := 0;
  SetLength(Coeffs.ColX, 0);
  SetLength(Coeffs.ColProf, 0);
  if (RuleCount < 4) or (H < 100) then Exit;
  YT := RuleY[0];
  YB := RuleY[RuleCount - 1];
  if YB - YT < H * 0.12 then Exit;
  YMid := (YT + YB) / 2;
  YHalf := (YB - YT) / 2;
  if YHalf < 1 then Exit;
  SetLength(CCount, W);
  SetLength(Tracks, 0);
  for Strip := 0 to Strips - 1 do
  begin
    YLo := Max(0, Round(YT + (YB - YT) * Strip / Strips) + 2);
    YHi := Min(H - 1, Round(YT + (YB - YT) * (Strip + 1) / Strips) - 2);
    if YHi <= YLo + 4 then Continue;
    Ht := YHi - YLo + 1;
    for X := 0 to W - 1 do CCount[X] := 0;
    for Y := YLo to YHi do
      for X := 0 to W - 1 do
        if GrayByte(AImage.Colors[X, Y]) < Threshold then Inc(CCount[X]);
    Yc := (YLo + YHi) / 2;
    Tn := (Yc - YMid) / YHalf;
    if Tn < -1 then Tn := -1 else if Tn > 1 then Tn := 1;
    X := 1;
    while X < W - 1 do
    begin
      if CCount[X] < Ht * 0.50 then begin Inc(X); Continue; end;
      X0 := X;
      while (X0 > 1) and (CCount[X0 - 1] >= Ht * 0.20) do Dec(X0);
      XEnd := X;
      while (XEnd < W - 2) and (CCount[XEnd + 1] >= Ht * 0.20) do Inc(XEnd);
      SumX := 0; SumW := 0;
      for XX := X0 to XEnd do
      begin
        if CCount[XX] > 0 then
        begin
          SumX := SumX + (XX + 0.5) * CCount[XX];
          SumW := SumW + CCount[XX];
        end;
      end;
      if SumW > 0 then
      begin
        PeakX := SumX / SumW;
        BestTrack := -1;
        BestDist := 10.0;
        for Tr := 0 to High(Tracks) do
          if (Tracks[Tr].Hits < Strips) and (Tracks[Tr].LastStrip <> Strip) then
          begin
            // 弯曲竖线相邻横条位移可达 6~8px：允许 10px 连接，避免轨迹被拆断
            D := Abs(PeakX - Tracks[Tr].LastX);
            if D < BestDist then
            begin
              BestDist := D;
              BestTrack := Tr;
            end;
          end;
        if BestTrack >= 0 then
        begin
          N := Tracks[BestTrack].Hits;
          Tracks[BestTrack].Xs[N] := PeakX;
          Tracks[BestTrack].Ts[N] := Tn;
          Tracks[BestTrack].Hits := N + 1;
          Tracks[BestTrack].LastX := PeakX;
          Tracks[BestTrack].LastStrip := Strip;
        end
        else if Length(Tracks) < 256 then
        begin
          SetLength(Tracks, Length(Tracks) + 1);
          N := High(Tracks);
          Tracks[N].LastX := PeakX;
          Tracks[N].LastStrip := Strip;
          Tracks[N].Hits := 1;
          Tracks[N].Xs[0] := PeakX;
          Tracks[N].Ts[0] := Tn;
        end;
      end;
      X := XEnd + 2;
    end;
  end;

  SetLength(ColX, 0);
  SetLength(ColProf, 0);
  for Tr := 0 to High(Tracks) do
  begin
    if Tracks[Tr].Hits < 10 then Continue;
    Cnt := Tracks[Tr].Hits;
    SetLength(RT, Cnt); SetLength(RD, Cnt);
    XMean := 0;
    for I := 0 to Cnt - 1 do XMean := XMean + Tracks[Tr].Xs[I];
    XMean := XMean / Cnt;
    for I := 0 to Cnt - 1 do
    begin
      RT[I] := Tracks[Tr].Ts[I];
      RD[I] := Tracks[Tr].Xs[I] - XMean;
    end;
    // 按 T 升序（轨迹按横条顺序采集，通常已升序）
    for I := 1 to Cnt - 1 do
    begin
      D := RT[I]; Dev := RD[I]; K := I - 1;
      while (K >= 0) and (RT[K] > D) do
      begin
        RT[K + 1] := RT[K]; RD[K + 1] := RD[K]; Dec(K);
      end;
      RT[K + 1] := D; RD[K + 1] := Dev;
    end;
    // 以四次拟合残差评估轨迹整体平滑度，剔除文字竖笔画等伪轨迹；
    // 位移剖面本身保留分条实测节点，避免多项式在急弯/折痕处过冲
    if not FitRowPoly(RT, RD, Cnt, P) then Continue;
    SSE := 0;
    for I := 0 to Cnt - 1 do
    begin
      Dev := RD[I] - EvalRowPoly(P, RT[I]);
      SSE := SSE + Dev * Dev;
    end;
    RMS := Sqrt(SSE / Cnt);
    if RMS > 2.2 then Continue;
    N := Length(ColX);
    SetLength(ColX, N + 1);
    SetLength(ColProf, N + 1);
    ColX[N] := XMean;
    ColProf[N].Count := Cnt;
    for I := 0 to Cnt - 1 do
    begin
      ColProf[N].T[I] := RT[I];
      ColProf[N].D[I] := RD[I];
    end;
  end;
  if Length(ColX) < 3 then Exit;
  // 按 X 升序排序
  for I := 0 to Length(ColX) - 2 do
    for K := I + 1 to Length(ColX) - 1 do
      if ColX[K] < ColX[I] then
      begin
        D := ColX[I]; ColX[I] := ColX[K]; ColX[K] := D;
        Prof := ColProf[I]; ColProf[I] := ColProf[K]; ColProf[K] := Prof;
      end;
  MinDX := 1E9; MaxDX := -1E9;
  for I := 0 to Length(ColProf) - 1 do
    for K := 0 to ColProf[I].Count - 1 do
    begin
      Dev := ColProf[I].D[K];
      if Dev < MinDX then MinDX := Dev;
      if Dev > MaxDX then MaxDX := Dev;
    end;
  SpanX := MaxDX - MinDX;
  if (SpanX < 1.0) or (SpanX > W * 0.08) then Exit;
  Coeffs.UseCols := True;
  Coeffs.ColCount := Length(ColX);
  Coeffs.ColX := ColX;
  Coeffs.ColProf := ColProf;
  Coeffs.ColCy := YMid;
  Coeffs.ColHalf := YHalf;
  Coeffs.DevXMin := MinDX;
  Coeffs.DevXMax := MaxDX;
end;

{ 在竖条 X0..X1 内寻找位于 YGuess±Win 的横线，返回行内暗像素加权质心 (YFound, XFound)；
  条带内覆盖率不足（横线未经过该处，或只覆盖部分列）时返回 False。 }
function FindRuleRowAt(AImage: TFPCustomImage; W, H: Integer; Threshold: Byte;
  X0, X1, YGuess, Win: Integer; out YFound, XFound: Double): Boolean;
var
  D, Lo, Hi, BestD, BestCnt, Cnt, X: Integer;
  SumY, SumW, SumX, RowX: Double;
begin
  Result := False;
  YFound := YGuess;
  XFound := (X0 + X1) / 2;
  if (X1 < X0) or (W <= 0) or (H <= 0) then Exit;
  if X0 < 0 then X0 := 0;
  if X1 > W - 1 then X1 := W - 1;
  if X1 < X0 then Exit;
  Lo := Max(0, Round(YGuess) - Win);
  Hi := Min(H - 1, Round(YGuess) + Win);
  BestD := -1; BestCnt := 0;
  for D := Lo to Hi do
  begin
    Cnt := 0;
    for X := X0 to X1 do
      if GrayByte(AImage.Colors[X, D]) < Threshold then Inc(Cnt);
    if Cnt > BestCnt then begin BestCnt := Cnt; BestD := D; end;
  end;
  if (BestD < 0) or (BestCnt < (X1 - X0 + 1) * 0.20) then Exit;
  SumY := 0; SumW := 0; SumX := 0;
  for D := Max(Lo, BestD - 2) to Min(Hi, BestD + 2) do
  begin
    Cnt := 0; RowX := 0;
    for X := X0 to X1 do
      if GrayByte(AImage.Colors[X, D]) < Threshold then
      begin
        Inc(Cnt);
        RowX := RowX + X;
      end;
    if Cnt >= (X1 - X0 + 1) * 0.12 then
    begin
      SumY := SumY + D * Cnt; SumW := SumW + Cnt; SumX := SumX + RowX;
    end;
  end;
  if SumW <= 0 then Exit;
  YFound := SumY / SumW;
  // 横线只覆盖条带一部分时（表格左右边缘），有效横坐标是墨迹质心而非条带中点
  XFound := SumX / SumW;
  Result := True;
end;

{ 表格页二维位移场检测：测量每条贯通横线在 20 个竖条中的纵向位移，
  以 T∈[-1,1] 四次、S∈[-1,1] 二次的张量多项式拟合：
  dev(T,S) = Σ c[j,i]*S^j*T^i，T=(x-W/2)/(W/2)，S=(y-Cy)/(H/2)。
  可还原非对称波浪形、带折痕及桶形压缩的纸张弯曲，同时拉直残余倾斜。 }
function EstimateTableDisplacement(AImage: TFPCustomImage; W, H: Integer;
  Threshold: Byte; out Coeffs: TCurveCoeffs): Boolean;
const
  Strips = 20;
var
  RowCnt: array of Integer;
  IsRule: array of Boolean;
  RuleY: array of Double;
  Devs: array of array of Double;
  DevXs: array of array of Double;
  StripHits: array of Integer;
  PT, PS, PD, PW: array of Double;
  RT, RD, RDup: array of Double;
  Gaps: array of Double;
  P: TRowPoly;
  MedGap: Double;
  X, J, S, D, Lo, Hi, Cnt, BestY, BestCnt, N, NIn, NIter, I, K: Integer;
  StripW, RuleCount, RowCount2: Integer;
  SumY, SumW, Cy, Tn, Sn, Resid, MAD, Limit, SSE, SST, MeanD, R2: Double;
  CV: TPolyVector;
  Resids: array of Double;
  TGrid, S0, S1, MinD, MaxD, Span, Dev: Double;
  RowRMS, RowMean, RowSSE, RowSST, RowR2, SumR2, AvgR2: Double;
  TableFirst, TableLast, NTable, StartS, FirstS, LastS: Integer;
  YFound, XFound, LastY, RowsGap: Double;
  Good: Boolean;
begin
  ClearCurveCoeffs(Coeffs);
  Result := False;
  if (W < 200) or (H < 100) then Exit;
  SetLength(RowCnt, H);
  SetLength(IsRule, H);
  for J := 0 to H - 1 do
  begin
    Cnt := 0;
    for S := 0 to W - 1 do
      if GrayByte(AImage.Colors[S, J]) < Threshold then Inc(Cnt);
    RowCnt[J] := Cnt;
    IsRule[J] := Cnt > W * 0.30;
  end;
  SetLength(RuleY, 0);
  J := 0;
  while J < H do
  begin
    if not IsRule[J] then begin Inc(J); Continue; end;
    SumY := 0; SumW := 0;
    while (J < H) and IsRule[J] do
    begin
      SumY := SumY + J * RowCnt[J];
      SumW := SumW + RowCnt[J];
      Inc(J);
    end;
    if SumW > 0 then
    begin
      SetLength(RuleY, Length(RuleY) + 1);
      RuleY[High(RuleY)] := SumY / SumW;
    end;
  end;
  RuleCount := Length(RuleY);
  if RuleCount < 4 then Exit;
  // 合并间距远小于正常行距的重复横线（例如被手写划痕/粗线分裂出的双线）
  begin
    SetLength(Gaps, RuleCount - 1);
    for J := 0 to RuleCount - 2 do Gaps[J] := RuleY[J + 1] - RuleY[J];
    for I := 1 to RuleCount - 2 do
    begin
      SumY := Gaps[I]; K := I - 1;
      while (K >= 0) and (Gaps[K] > SumY) do
      begin
        Gaps[K + 1] := Gaps[K]; Dec(K);
      end;
      Gaps[K + 1] := SumY;
    end;
    MedGap := Gaps[(RuleCount - 1) div 2];
    if MedGap <= 0 then MedGap := 1;
    N := 0;
    for J := 0 to RuleCount - 1 do
      if (N > 0) and (RuleY[J] - RuleY[N - 1] < 0.4 * MedGap) then
        RuleY[N - 1] := (RuleY[N - 1] + RuleY[J]) / 2
      else
      begin
        RuleY[N] := RuleY[J];
        Inc(N);
      end;
    SetLength(RuleY, N);
    RuleCount := N;
  end;
  if RuleCount < 4 then Exit;
  Cy := (RuleY[0] + RuleY[High(RuleY)]) / 2;

  StripW := W div Strips;
  SetLength(Devs, RuleCount, Strips);
  SetLength(DevXs, RuleCount, Strips);
  for J := 0 to RuleCount - 1 do
    for S := 0 to Strips - 1 do
    begin
      Devs[J, S] := -1E9;
      DevXs[J, S] := -1E9;
    end;
  // 逐条横线：从中央竖条向两侧逐条跟踪。强弯横线的两端可偏离行均值十几像素，
  // 固定 ±9px 搜索窗会漏测两端，必须以上一条带实测位置为基准继续跟踪。
  for J := 0 to RuleCount - 1 do
  begin
    StartS := -1;
    for I := 0 to Strips - 1 do
    begin
      S := (Strips div 2 + I) mod Strips;
      if FindRuleRowAt(AImage, W, H, Threshold,
        S * StripW, Min(W - 1, (S + 1) * StripW - 1), Round(RuleY[J]), 12, YFound, XFound) then
      begin
        StartS := S;
        Devs[J, S] := YFound - RuleY[J];
        DevXs[J, S] := XFound;
        LastY := YFound;
        Break;
      end;
    end;
    if StartS < 0 then Continue;
    for S := StartS + 1 to Strips - 1 do
      if FindRuleRowAt(AImage, W, H, Threshold,
        S * StripW, Min(W - 1, (S + 1) * StripW - 1), Round(LastY), 12, YFound, XFound) then
      begin
        Devs[J, S] := YFound - RuleY[J];
        DevXs[J, S] := XFound;
        LastY := YFound;
      end;
    LastY := Devs[J, StartS] + RuleY[J];
    for S := StartS - 1 downto 0 do
      if FindRuleRowAt(AImage, W, H, Threshold,
        S * StripW, Min(W - 1, (S + 1) * StripW - 1), Round(LastY), 12, YFound, XFound) then
      begin
        Devs[J, S] := YFound - RuleY[J];
        DevXs[J, S] := XFound;
        LastY := YFound;
      end;
  end;

  // 表格横向覆盖范围：多数横线都测到的条带
  SetLength(StripHits, Strips);
  for S := 0 to Strips - 1 do
  begin
    StripHits[S] := 0;
    for J := 0 to RuleCount - 1 do
      if Devs[J, S] > -1E8 then Inc(StripHits[S]);
  end;
  TableFirst := -1; TableLast := -1; NTable := 0;
  for S := 0 to Strips - 1 do
    if StripHits[S] * 2 >= RuleCount then
    begin
      if TableFirst < 0 then TableFirst := S;
      TableLast := S;
      Inc(NTable);
    end;

  // 逐条横线拟合横向位移剖面 dev(T)；仅接受贯穿整表的横线
  RowCount2 := 0;
  SumR2 := 0;
  for J := 0 to RuleCount - 1 do
  begin
    N := 0; FirstS := Strips; LastS := -1;
    SetLength(RT, 0); SetLength(RD, 0);
    for S := 0 to Strips - 1 do
      if Devs[J, S] > -1E8 then
      begin
        SetLength(RT, N + 1); SetLength(RD, N + 1);
        if DevXs[J, S] > -1E8 then
          RT[N] := (DevXs[J, S] - W / 2) / (W / 2)
        else
          RT[N] := ((S + 0.5) * StripW - W / 2) / (W / 2);
        RD[N] := Devs[J, S];
        if S < FirstS then FirstS := S;
        if S > LastS then LastS := S;
        Inc(N);
      end;
    // 分栏短横线（只覆盖部分列）不参与全场位移，交给相邻贯通横线插值
    if (N < 8) or (NTable < 4) then Continue;
    if N < Round(NTable * 0.70) then Continue;
    if (FirstS > TableFirst + 1) or (LastS < TableLast - 1) then Continue;
    if not FitRowPoly(RT, RD, N, P) then Continue;

    // 稳健重拟合：只剔除被手写/印章污染而明显偏离的条带，保留正常的弯曲残差
    SetLength(RDup, N);
    for I := 0 to N - 1 do
      RDup[I] := Abs(RD[I] - EvalRowPoly(P, RT[I]));
    for I := 1 to N - 1 do
    begin
      Resid := RDup[I];
      K := I - 1;
      while (K >= 0) and (RDup[K] > Resid) do
      begin
        RDup[K + 1] := RDup[K];
        Dec(K);
      end;
      RDup[K + 1] := Resid;
    end;
    MAD := RDup[N div 2];
    Limit := Max(2.5, 4.0 * MAD);
    NIn := 0;
    for I := 0 to N - 1 do
      if Abs(RD[I] - EvalRowPoly(P, RT[I])) <= Limit then
      begin
        RT[NIn] := RT[I];
        RD[NIn] := RD[I];
        Inc(NIn);
      end;
    if NIn < 8 then Continue;
    if NIn < N then
      if not FitRowPoly(RT, RD, NIn, P) then Continue;

    // 该横线拟合残差
    RowMean := 0;
    for I := 0 to NIn - 1 do RowMean := RowMean + RD[I];
    RowMean := RowMean / NIn;
    RowSSE := 0; RowSST := 0;
    for I := 0 to NIn - 1 do
    begin
      Resid := RD[I] - EvalRowPoly(P, RT[I]);
      RowSSE := RowSSE + Resid * Resid;
      RowSST := RowSST + Sqr(RD[I] - RowMean);
    end;
    RowRMS := Sqrt(RowSSE / NIn);
    // 残差过大的横线（例如穿越手写签名/印章的行）不参与位移场
    if RowRMS > 2.2 then Continue;
    // 实测点整体偏离行投影质心（追踪时串到相邻横线/厚黑带上）：不是该行自己，
    // 例如被折痕阴影加厚的“单位地址”行会被切成多条伪横线并跳到下一行，必须剔除
    RowsGap := 1E9;
    if J > 0 then RowsGap := Min(RowsGap, RuleY[J] - RuleY[J - 1]);
    if J < RuleCount - 1 then RowsGap := Min(RowsGap, RuleY[J + 1] - RuleY[J]);
    if Abs(RowMean) > Min(10.0, Max(4.0, 0.5 * RowsGap)) then Continue;
    if RowSST > 0.01 then RowR2 := 1 - RowSSE / RowSST else RowR2 := 1;
    if RowR2 < 0 then RowR2 := 0;

    SetLength(Coeffs.RowY, RowCount2 + 1);
    SetLength(Coeffs.RowPoly, RowCount2 + 1);
    SetLength(Coeffs.RowProf, RowCount2 + 1);
    Coeffs.RowY[RowCount2] := RuleY[J];
    Coeffs.RowPoly[RowCount2] := P;
    Coeffs.RowProf[RowCount2].Count := NIn;
    for I := 0 to NIn - 1 do
    begin
      Coeffs.RowProf[RowCount2].T[I] := RT[I];
      Coeffs.RowProf[RowCount2].D[I] := RD[I];
    end;
    Inc(RowCount2);
    SumR2 := SumR2 + RowR2;
  end;
  Coeffs.RowCount := RowCount2;
  if RowCount2 < 6 then
  begin
    ClearCurveCoeffs(Coeffs);
    Exit;
  end;
  AvgR2 := SumR2 / RowCount2;

  // 位移场范围与幅度
  MinD := 1E9; MaxD := -1E9;
  for J := 0 to RowCount2 - 1 do
    for K := 0 to 40 do
    begin
      TGrid := -1 + K * 0.05;
      Dev := EvalRowNodes(Coeffs.RowProf[J], TGrid);
      if Dev < MinD then MinD := Dev;
      if Dev > MaxD then MaxD := Dev;
    end;
  Span := MaxD - MinD;
  Good := (AvgR2 >= 0.30) and (Span >= 1.5) and (Span <= H * 0.08);
  if not Good then
  begin
    ClearCurveCoeffs(Coeffs);
    Exit;
  end;

  Coeffs.UseTable := True;
  Coeffs.DevMin := MinD;
  Coeffs.DevMax := MaxD;
  Coeffs.Slope := 0;
  Coeffs.K := 0;
  Coeffs.Cy := Cy;
  Coeffs.A := (Span / 2) / Sqr(W / 2);
  Coeffs.Confidence := ClampD(AvgR2, 0, 1) * ClampD(Span / 6.0, 0, 1);
  DetectColumnProfiles(AImage, W, H, Threshold, RuleY, RuleCount, Coeffs);
  Coeffs.Valid := True;
  Result := True;
end;

{ 针对带贯通横线的表格页：直接测量各表格横线在 20 个竖条中的亚像素弧度，
  取中位数得到纸张弯曲剖面并二次拟合；比整页行投影互相关更能反映表格真实弯曲。 }
function EstimateRuleBow(AImage: TFPCustomImage; W, H: Integer;
  Threshold: Byte; out Coeffs: TCurveCoeffs): Boolean;
const
  Strips = 20;
var
  RowCnt: array of Integer;
  IsRule: array of Boolean;
  RuleY, Devs, Sorted: array of Double;
  Pts: array of TPointF;
  Bow: array[0..Strips - 1] of Double;
  Valid: array[0..Strips - 1] of Boolean;
  X, Y, S, D, J, K, N, Cnt, BestY, BestCnt, Lo, Hi, BaseY: Integer;
  StripW: Integer;
  SumY, SumW, A, B, Sag, R2, SSE, SST, MeanY, Pred, FX, Dev: Double;
begin
  ClearCurveCoeffs(Coeffs);
  Result := False;
  if (W < 200) or (H < 100) then Exit;
  SetLength(RowCnt, H);
  SetLength(IsRule, H);
  for Y := 0 to H - 1 do
  begin
    N := 0;
    for X := 0 to W - 1 do
      if GrayByte(AImage.Colors[X, Y]) < Threshold then Inc(N);
    RowCnt[Y] := N;
    IsRule[Y] := N > W * 0.30;
  end;
  SetLength(RuleY, 0);
  Y := 0;
  while Y < H do
  begin
    if not IsRule[Y] then begin Inc(Y); Continue; end;
    BaseY := Y; SumY := 0; SumW := 0;
    while (Y < H) and IsRule[Y] do
    begin
      SumY := SumY + Y * RowCnt[Y];
      SumW := SumW + RowCnt[Y];
      Inc(Y);
    end;
    if (SumW > 0) and (Y - BaseY <= 8) then
    begin
      SetLength(RuleY, Length(RuleY) + 1);
      RuleY[High(RuleY)] := SumY / SumW;
    end;
  end;
  if Length(RuleY) < 4 then Exit;

  StripW := W div Strips;
  SetLength(Devs, Length(RuleY));
  for S := 0 to Strips - 1 do
  begin
    N := 0;
    for J := 0 to High(RuleY) do
    begin
      BaseY := Round(RuleY[J]);
      Lo := Max(0, BaseY - 7);
      Hi := Min(H - 1, BaseY + 7);
      BestY := -1; BestCnt := 0;
      for D := Lo to Hi do
      begin
        Cnt := 0;
        for X := S * StripW to Min(W - 1, (S + 1) * StripW - 1) do
          if GrayByte(AImage.Colors[X, D]) < Threshold then Inc(Cnt);
        if Cnt > BestCnt then begin BestCnt := Cnt; BestY := D; end;
      end;
      if (BestY >= 0) and (BestCnt >= StripW * 0.20) then
      begin
        SumY := 0; SumW := 0;
        for D := Max(Lo, BestY - 2) to Min(Hi, BestY + 2) do
        begin
          Cnt := 0;
          for X := S * StripW to Min(W - 1, (S + 1) * StripW - 1) do
            if GrayByte(AImage.Colors[X, D]) < Threshold then Inc(Cnt);
          if Cnt >= StripW * 0.12 then
          begin
            SumY := SumY + D * Cnt;
            SumW := SumW + Cnt;
          end;
        end;
        if SumW > 0 then Dev := SumY / SumW - RuleY[J]
        else Dev := BestY - RuleY[J];
        SetLength(Sorted, N + 1);
        Sorted[N] := Dev;
        Inc(N);
      end;
    end;
    if N >= 3 then
    begin
      for J := 0 to N - 2 do
        for K := J + 1 to N - 1 do
          if Sorted[K] < Sorted[J] then
          begin
            Dev := Sorted[J]; Sorted[J] := Sorted[K]; Sorted[K] := Dev;
          end;
      Bow[S] := Sorted[N div 2];
      Valid[S] := True;
    end
    else
    begin
      Bow[S] := 0;
      Valid[S] := False;
    end;
  end;

  SetLength(Pts, 0);
  for S := 0 to Strips - 1 do
    if Valid[S] then
    begin
      SetLength(Pts, Length(Pts) + 1);
      Pts[High(Pts)] := MakePoint((S + 0.5) * StripW, Bow[S]);
    end;
  if Length(Pts) < Strips * 3 div 4 then Exit;
  if not FitQuadraticCurve(Pts, W / 2, A, B) then Exit;
  Sag := Abs(A) * Sqr(W / 2);
  if Sag < 1.8 then Exit;

  MeanY := 0; SumW := 0;
  for J := 0 to High(Pts) do
  begin
    MeanY := MeanY + Pts[J].Y;
    FX := Pts[J].X - W / 2;
    SumW := SumW + FX * FX;
  end;
  MeanY := MeanY / Length(Pts);
  SumW := SumW / Length(Pts);
  Dev := MeanY - A * SumW; // 常数项 C（因 FX 均值近似为 0）
  SSE := 0; SST := 0;
  for J := 0 to High(Pts) do
  begin
    FX := Pts[J].X - W / 2;
    Pred := A * FX * FX + B * FX + Dev;
    SSE := SSE + Sqr(Pts[J].Y - Pred);
    SST := SST + Sqr(Pts[J].Y - MeanY);
  end;
  if SST > 0.5 then R2 := 1 - SSE / SST else R2 := 0;
  if R2 < 0.55 then Exit;

  Coeffs.A := A;
  Coeffs.B := B;
  Coeffs.Confidence := ClampD(Sag / 12.0, 0, 1) * ClampD(R2, 0, 1);
  Coeffs.Valid := True;
  Result := True;
end;

const
  TextStrips = 20;

type
  TTextBand = record
    Y: Double;          // 条带内该文字行的墨迹纵向质心
    Wt: Double;         // 墨迹权重
    YTop, YBot: Integer;
  end;
  TTextBandArray = array of TTextBand;

  TTextTrack = record
    Count: Integer;
    MinStrip, MaxStrip: Integer;
    Ys: array[0..TextStrips - 1] of Double;
    RStrip, LStrip: Integer;
    RY, RPrevY, LY, LPrevY: Double;
  end;
  TTextTrackArray = array of TTextTrack;

  TTextRow = record
    RowY: Double;       // 该行文字参考纵向位置（实测均值）
    T: array[0..TextStrips - 1] of Double;
    D: array[0..TextStrips - 1] of Double;
    Count: Integer;     // 节点数（MinStrip..MaxStrip）
    MinStrip, MaxStrip: Integer;
    RMS, Sag: Double;
  end;
  TTextRowArray = array of TTextRow;

{ 在竖条 X0..X1 内按行投影检测文字行/横线带状区域：
  先用 3 行平滑投影的 30% 分位作为基线扣除竖线与底纹的恒定墨迹，
  再把超过阈值的连续行合并为一条带（允许 ≤2 行间隙），计算加权质心。 }
procedure DetectTextBands(AImage: TFPCustomImage; W, H: Integer;
  Threshold: Byte; X0, X1: Integer; out Bands: TTextBandArray);
var
  Prof, Sm: array of Double;
  Hist: array[0..1023] of Integer;
  X, Y, Y0, YEnd, Gap, N, Acc, Cut, V, K: Integer;
  Base, Thr, SumW, SumY, Wt: Double;
  Row: TTextBand;
begin
  SetLength(Bands, 0);
  if (X1 < X0) or (H <= 0) then Exit;
  SetLength(Prof, H);
  SetLength(Sm, H);
  for Y := 0 to H - 1 do
  begin
    N := 0;
    for X := X0 to X1 do
      if GrayByte(AImage.Colors[X, Y]) < Threshold then Inc(N);
    Prof[Y] := N;
  end;
  for Y := 0 to H - 1 do
  begin
    Wt := 2 * Prof[Y];
    if Y > 0 then Wt := Wt + Prof[Y - 1];
    if Y < H - 1 then Wt := Wt + Prof[Y + 1];
    Sm[Y] := Wt;
  end;
  { 直方图求 30% 分位基线，避免逐条排序的开销 }
  FillChar(Hist, SizeOf(Hist), 0);
  for Y := 0 to H - 1 do
  begin
    V := Round(Sm[Y]);
    if V < 0 then V := 0;
    if V > 1023 then V := 1023;
    Inc(Hist[V]);
  end;
  Cut := Max(1, Round(H * 0.10));
  Acc := 0;
  Base := 0;
  for K := 0 to 1023 do
  begin
    Acc := Acc + Hist[K];
    if Acc >= Cut then
    begin
      Base := K;
      Break;
    end;
  end;
  Thr := Base + Max(2.5, (X1 - X0 + 1) * 0.04);

  Y := 0;
  while Y < H do
  begin
    if Sm[Y] <= Thr then
    begin
      Inc(Y);
      Continue;
    end;
    Y0 := Y;
    YEnd := Y;
    Inc(Y);
    while Y < H do
    begin
      if Sm[Y] > Thr then
      begin
        YEnd := Y;
        Inc(Y);
      end
      else
      begin
        Gap := 0;
        while (Y + Gap < H) and (Sm[Y + Gap] <= Thr) do Inc(Gap);
        if (Gap <= 2) and (Y + Gap < H) then
          Inc(Y, Gap)
        else
          Break;
      end;
    end;
    SumW := 0;
    SumY := 0;
    for K := Y0 to YEnd do
    begin
      Wt := Sm[K] - Base;
      if Wt > 0 then
      begin
        SumW := SumW + Wt;
        SumY := SumY + K * Wt;
      end;
    end;
    if (SumW >= Max(8.0, (X1 - X0 + 1) * 0.5)) and
       (YEnd - Y0 + 1 <= Max(12, Round(H * 0.05))) then
    begin
      Row.Y := SumY / SumW;
      Row.Wt := SumW;
      Row.YTop := Y0;
      Row.YBot := YEnd;
      N := Length(Bands);
      SetLength(Bands, N + 1);
      Bands[N] := Row;
    end;
  end;
end;

{ 逐竖条检测文字行，并从文字最丰富的竖条向两侧逐条跟踪，
  允许跨过 1 个缺失条带继续匹配，得到每行文字在各竖条中的中心位置。 }
procedure TrackTextLines(AImage: TFPCustomImage; W, H: Integer;
  Threshold: Byte; out Tracks: TTextTrackArray; out MedGap: Double);
var
  Bands: array[0..TextStrips - 1] of TTextBandArray;
  Used: array[0..TextStrips - 1] of array of Boolean;
  StripW, S, S0, I, J, N, BestTrack, T, K, X0, X1, Most: Integer;
  Tol, Pred, BestDist, D: Double;
  Gaps: array of Double;
begin
  SetLength(Tracks, 0);
  MedGap := 30;
  StripW := Max(1, W div TextStrips);
  for S := 0 to TextStrips - 1 do
  begin
    X0 := S * StripW;
    X1 := X0 + StripW - 1;
    if S = TextStrips - 1 then X1 := W - 1;
    DetectTextBands(AImage, W, H, Threshold, X0, X1, Bands[S]);
    SetLength(Used[S], Length(Bands[S]));
    for J := 0 to High(Used[S]) do Used[S][J] := False;
  end;

  { 全页相邻文字行距中位数，作为跟踪容差与重复行判据 }
  SetLength(Gaps, 0);
  for S := 0 to TextStrips - 1 do
    for J := 0 to High(Bands[S]) - 1 do
    begin
      D := Bands[S][J + 1].Y - Bands[S][J].Y;
      if D > 3 then
      begin
        N := Length(Gaps);
        SetLength(Gaps, N + 1);
        Gaps[N] := D;
      end;
    end;
  if Length(Gaps) > 0 then
  begin
    for I := 1 to High(Gaps) do
    begin
      D := Gaps[I];
      K := I - 1;
      while (K >= 0) and (Gaps[K] > D) do
      begin
        Gaps[K + 1] := Gaps[K];
        Dec(K);
      end;
      Gaps[K + 1] := D;
    end;
    MedGap := Gaps[Length(Gaps) div 2];
    if MedGap < 6 then MedGap := 6;
  end;
  Tol := ClampD(0.38 * MedGap, 6.0, 13.0);

  S0 := -1;
  Most := 0;
  for S := 0 to TextStrips - 1 do
    if Length(Bands[S]) > Most then
    begin
      Most := Length(Bands[S]);
      S0 := S;
    end;
  if (S0 < 0) or (Most < 2) then Exit;

  { 以条带数最多的竖条为起点创建轨迹 }
  for J := 0 to High(Bands[S0]) do
  begin
    Used[S0][J] := True;
    N := Length(Tracks);
    SetLength(Tracks, N + 1);
    FillChar(Tracks[N], SizeOf(TTextTrack), 0);
    for K := 0 to TextStrips - 1 do Tracks[N].Ys[K] := -1E9;
    Tracks[N].Count := 1;
    Tracks[N].MinStrip := S0;
    Tracks[N].MaxStrip := S0;
    Tracks[N].Ys[S0] := Bands[S0][J].Y;
    Tracks[N].RStrip := S0;
    Tracks[N].RY := Bands[S0][J].Y;
    Tracks[N].RPrevY := Bands[S0][J].Y;
    Tracks[N].LStrip := S0;
    Tracks[N].LY := Bands[S0][J].Y;
    Tracks[N].LPrevY := Bands[S0][J].Y;
  end;

  { 向右跟踪 }
  for S := S0 + 1 to TextStrips - 1 do
    for I := 0 to High(Tracks) do
    begin
      if (Tracks[I].RStrip < S - 2) or (Tracks[I].RStrip >= S) then Continue;
      if Tracks[I].RStrip = S - 1 then
        Pred := Tracks[I].RY + ClampD(Tracks[I].RY - Tracks[I].RPrevY, -5.0, 5.0)
      else
        Pred := Tracks[I].RY;
      BestTrack := -1;
      BestDist := Tol;
      for J := 0 to High(Bands[S]) do
      begin
        if Used[S][J] then Continue;
        D := Abs(Bands[S][J].Y - Pred);
        if D < BestDist then
        begin
          BestDist := D;
          BestTrack := J;
        end;
      end;
      if BestTrack >= 0 then
      begin
        Used[S][BestTrack] := True;
        Tracks[I].RPrevY := Tracks[I].RY;
        Tracks[I].RY := Bands[S][BestTrack].Y;
        Tracks[I].RStrip := S;
        Tracks[I].Ys[S] := Bands[S][BestTrack].Y;
        Inc(Tracks[I].Count);
        if S > Tracks[I].MaxStrip then Tracks[I].MaxStrip := S;
      end;
    end;

  { 向左跟踪 }
  for S := S0 - 1 downto 0 do
    for I := 0 to High(Tracks) do
    begin
      if (Tracks[I].LStrip > S + 2) or (Tracks[I].LStrip <= S) then Continue;
      if Tracks[I].LStrip = S + 1 then
        Pred := Tracks[I].LY + ClampD(Tracks[I].LY - Tracks[I].LPrevY, -5.0, 5.0)
      else
        Pred := Tracks[I].LY;
      BestTrack := -1;
      BestDist := Tol;
      for J := 0 to High(Bands[S]) do
      begin
        if Used[S][J] then Continue;
        D := Abs(Bands[S][J].Y - Pred);
        if D < BestDist then
        begin
          BestDist := D;
          BestTrack := J;
        end;
      end;
      if BestTrack >= 0 then
      begin
        Used[S][BestTrack] := True;
        Tracks[I].LPrevY := Tracks[I].LY;
        Tracks[I].LY := Bands[S][BestTrack].Y;
        Tracks[I].LStrip := S;
        Tracks[I].Ys[S] := Bands[S][BestTrack].Y;
        Inc(Tracks[I].Count);
        if S < Tracks[I].MinStrip then Tracks[I].MinStrip := S;
      end;
    end;
end;

{ 由跟踪到的文字行构建位移剖面：对每行实测中心做四次稳健拟合去噪，
  残差过大或纵向跨度异常的轨迹判为串行/噪声并剔除。 }
function BuildTextRows(AImage: TFPCustomImage; W, H: Integer;
  Threshold: Byte; out Rows: TTextRowArray; out MedGap: Double): Boolean;
type
  TDoubleArr = array of Double;
var
  Tracks: TTextTrackArray;
  StripW, I, J, K, N, S, Cnt: Integer;
  Tt, Dd: TDoubleArr;
  P: TRowPoly;
  MeanY, MinD, MaxD, SSE, RMS, MaxAbs, Resid, FitV, FitMin, FitMax,
  Tc, Span, Tmp, RMS2, Span2: Double;
  Row: TTextRow;
  SwapRow: TTextRow;
begin
  Result := False;
  SetLength(Rows, 0);
  TrackTextLines(AImage, W, H, Threshold, Tracks, MedGap);
  if Length(Tracks) = 0 then Exit;
  StripW := Max(1, W div TextStrips);
  Cnt := 0;
  for I := 0 to High(Tracks) do
  begin
    if Tracks[I].Count < 8 then Continue;
    if Tracks[I].MaxStrip - Tracks[I].MinStrip + 1 < 9 then Continue;
    SetLength(Tt, 0);
    SetLength(Dd, 0);
    MeanY := 0;
    Cnt := 0;
    for S := Tracks[I].MinStrip to Tracks[I].MaxStrip do
      if Tracks[I].Ys[S] > -1E8 then
      begin
        SetLength(Tt, Cnt + 1);
        SetLength(Dd, Cnt + 1);
        Tt[Cnt] := ((S + 0.5) * StripW - W / 2) / (W / 2);
        Dd[Cnt] := Tracks[I].Ys[S];
        MeanY := MeanY + Tracks[I].Ys[S];
        Inc(Cnt);
      end;
    if Cnt < 8 then Continue;
    MeanY := MeanY / Cnt;
    MinD := 1E9; MaxD := -1E9;
    for K := 0 to Cnt - 1 do
    begin
      Dd[K] := Dd[K] - MeanY;
      if Dd[K] < MinD then MinD := Dd[K];
      if Dd[K] > MaxD then MaxD := Dd[K];
    end;
    if (MaxD - MinD) > H * 0.05 then Continue;
    if not FitRowPoly(Tt, Dd, Cnt, P) then Continue;
    SSE := 0; MaxAbs := 0;
    for K := 0 to Cnt - 1 do
    begin
      Resid := Abs(Dd[K] - EvalRowPoly(P, Tt[K]));
      SSE := SSE + Resid * Resid;
      if Resid > MaxAbs then MaxAbs := Resid;
    end;
    RMS := Sqrt(SSE / Cnt);
    if (RMS > 2.4) or (MaxAbs > 6.0) then Continue;
    Row.MinStrip := Tracks[I].MinStrip;
    Row.MaxStrip := Tracks[I].MaxStrip;
    Row.RowY := MeanY;
    Row.Count := Row.MaxStrip - Row.MinStrip + 1;
    FitMin := 1E9; FitMax := -1E9;
    for S := Row.MinStrip to Row.MaxStrip do
    begin
      Tc := ((S + 0.5) * StripW - W / 2) / (W / 2);
      FitV := EvalRowPoly(P, Tc);
      Row.T[S - Row.MinStrip] := Tc;
      Row.D[S - Row.MinStrip] := FitV;
      if FitV < FitMin then FitMin := FitV;
      if FitV > FitMax then FitMax := FitV;
    end;
    Span := FitMax - FitMin;
    if Span > H * 0.05 then Continue;
    Row.RMS := RMS;
    Row.Sag := Span;
    { 几乎笔直的行把拟合残差清零，避免把字形质心噪声注入位移场 }
    if Span < 0.75 then
      for K := 0 to Row.Count - 1 do Row.D[K] := 0;
    N := Length(Rows);
    SetLength(Rows, N + 1);
    Rows[N] := Row;
  end;
  if Length(Rows) = 0 then Exit;

  { 按 RowY 升序排序 }
  for I := 1 to High(Rows) do
  begin
    SwapRow := Rows[I];
    J := I - 1;
    while (J >= 0) and (Rows[J].RowY > SwapRow.RowY) do
    begin
      Rows[J + 1] := Rows[J];
      Dec(J);
    end;
    Rows[J + 1] := SwapRow;
  end;
  { 合并重复行：同一行被拆成两条轨迹时保留残差更小的一条 }
  N := 1;
  for I := 1 to High(Rows) do
  begin
    if Rows[I].RowY - Rows[N - 1].RowY < MedGap * 0.40 then
    begin
      RMS2 := Rows[N - 1].RMS;
      Span2 := Rows[N - 1].Sag;
      if (Rows[I].RMS < RMS2) or
         ((Rows[I].RMS <= RMS2 + 0.3) and (Rows[I].Sag > Span2)) then
        Rows[N - 1] := Rows[I];
    end
    else
    begin
      Rows[N] := Rows[I];
      Inc(N);
    end;
  end;
  SetLength(Rows, N);
  Result := Length(Rows) > 0;
end;

{ 纯文字/弱表格页：用逐行文字中心线构造二维位移场 }
function EstimateTextDisplacement(AImage: TFPCustomImage; W, H: Integer;
  Threshold: Byte; out Coeffs: TCurveCoeffs): Boolean;
var
  Rows: TTextRowArray;
  MedGap, MinD, MaxD, Span, MedSag, Tmp: Double;
  I, J, K, N, Wide, First, Last: Integer;
  Sags: array of Double;
begin
  ClearCurveCoeffs(Coeffs);
  Result := False;
  if not BuildTextRows(AImage, W, H, Threshold, Rows, MedGap) then Exit;
  N := Length(Rows);
  if N < 6 then Exit;
  Wide := 0;
  for I := 0 to N - 1 do
    if Rows[I].MinStrip = 0 then
    begin
      if Rows[I].MaxStrip >= TextStrips - 2 then Inc(Wide);
    end
    else if Rows[I].MaxStrip = TextStrips - 1 then
    begin
      if Rows[I].MinStrip <= 1 then Inc(Wide);
    end;
  // 至少 3 行贯穿页面大部分宽度，确保位移场横向可信
  if Wide < 3 then
  begin
    Wide := 0;
    for I := 0 to N - 1 do
      if Rows[I].MaxStrip - Rows[I].MinStrip + 1 >= TextStrips * 0.6 then
        Inc(Wide);
    if Wide < 3 then Exit;
  end;

  MinD := 1E9; MaxD := -1E9;
  for I := 0 to N - 1 do
    for K := 0 to Rows[I].Count - 1 do
    begin
      if Rows[I].D[K] < MinD then MinD := Rows[I].D[K];
      if Rows[I].D[K] > MaxD then MaxD := Rows[I].D[K];
    end;
  Span := MaxD - MinD;
  if (Span < 2.0) or (Span > H * 0.08) then Exit;

  SetLength(Sags, N);
  for I := 0 to N - 1 do Sags[I] := Rows[I].Sag;
  for I := 1 to N - 1 do
  begin
    Tmp := Sags[I];
    K := I - 1;
    while (K >= 0) and (Sags[K] > Tmp) do
    begin
      Sags[K + 1] := Sags[K];
      Dec(K);
    end;
    Sags[K + 1] := Tmp;
  end;
  MedSag := Sags[N div 2];
  if MedSag < 1.5 then Exit;

  Coeffs.UseTable := True;
  Coeffs.RowCount := N;
  SetLength(Coeffs.RowY, N);
  SetLength(Coeffs.RowPoly, N);
  SetLength(Coeffs.RowProf, N);
  First := 0;
  Last := N - 1;
  for I := 0 to N - 1 do
  begin
    Coeffs.RowY[I] := Rows[I].RowY;
    FillChar(Coeffs.RowPoly[I], SizeOf(TRowPoly), 0);
    Coeffs.RowProf[I].Count := Rows[I].Count;
    for K := 0 to Rows[I].Count - 1 do
    begin
      Coeffs.RowProf[I].T[K] := Rows[I].T[K];
      Coeffs.RowProf[I].D[K] := Rows[I].D[K];
    end;
  end;
  Coeffs.DevMin := MinD;
  Coeffs.DevMax := MaxD;
  Coeffs.Slope := 0;
  Coeffs.K := 0;
  Coeffs.Cy := (Rows[First].RowY + Rows[Last].RowY) / 2;
  Coeffs.A := (Span / 2) / Sqr(W / 2);
  Coeffs.Confidence := ClampD(MedSag / 6.0, 0, 1) *
    ClampD(Span / 4.0, 0, 1);
  Coeffs.Valid := True;
  Result := True;
end;

{ 表格页补强：把表格上下方（标题、抬头、正文段落等）的逐行文字剖面
  并入表格横线位移场，行间插值，避免表格外文字被常量外推留下残余斜/弯。 }
procedure AugmentTableWithText(AImage: TFPCustomImage; W, H: Integer;
  Threshold: Byte; var Coeffs: TCurveCoeffs);
var
  Rows: TTextRowArray;
  MedGap: Double;
  NewCount, I, J, K, OldCount, AddCount, SrcIdx: Integer;
  MinD, MaxD, Dy: Double;
  Keep: array of Boolean;
  NY: array of Double;
  NP: array of TRowNodes;
  Prof: TRowNodes;
  TmpY: Double;
  TmpP: TRowNodes;
begin
  if (not Coeffs.UseTable) or (Coeffs.RowCount <= 0) then Exit;
  if not BuildTextRows(AImage, W, H, Threshold, Rows, MedGap) then Exit;
  OldCount := Coeffs.RowCount;
  SetLength(Keep, Length(Rows));
  AddCount := 0;
  for I := 0 to High(Rows) do
  begin
    Keep[I] := False;
    // 仅要求与已有横线不重合：表格行距较大时，夹在横线之间的正文段落同样需要实测剖面
    Dy := 1E9;
    for J := 0 to OldCount - 1 do
      if Abs(Rows[I].RowY - Coeffs.RowY[J]) < Dy then
        Dy := Abs(Rows[I].RowY - Coeffs.RowY[J]);
    if Dy < Max(8.0, MedGap * 0.45) then Continue;
    Keep[I] := True;
    Inc(AddCount);
  end;
  if AddCount = 0 then Exit;

  NewCount := OldCount + AddCount;
  SetLength(NY, NewCount);
  SetLength(NP, NewCount);
  for I := 0 to OldCount - 1 do
  begin
    NY[I] := Coeffs.RowY[I];
    NP[I] := Coeffs.RowProf[I];
  end;
  SrcIdx := OldCount;
  for I := 0 to High(Rows) do
  begin
    if not Keep[I] then Continue;
    NY[SrcIdx] := Rows[I].RowY;
    Prof.Count := Rows[I].Count;
    for K := 0 to Rows[I].Count - 1 do
    begin
      Prof.T[K] := Rows[I].T[K];
      Prof.D[K] := Rows[I].D[K];
    end;
    NP[SrcIdx] := Prof;
    Inc(SrcIdx);
  end;
  { 按 RowY 升序插入排序 }
  for I := 1 to NewCount - 1 do
  begin
    TmpY := NY[I];
    TmpP := NP[I];
    J := I - 1;
    while (J >= 0) and (NY[J] > TmpY) do
    begin
      NY[J + 1] := NY[J];
      NP[J + 1] := NP[J];
      Dec(J);
    end;
    NY[J + 1] := TmpY;
    NP[J + 1] := TmpP;
  end;
  SetLength(Coeffs.RowY, NewCount);
  SetLength(Coeffs.RowProf, NewCount);
  SetLength(Coeffs.RowPoly, NewCount);
  for I := 0 to NewCount - 1 do
  begin
    Coeffs.RowY[I] := NY[I];
    Coeffs.RowProf[I] := NP[I];
    FillChar(Coeffs.RowPoly[I], SizeOf(TRowPoly), 0);
  end;
  Coeffs.RowCount := NewCount;
  Coeffs.Cy := (Coeffs.RowY[0] + Coeffs.RowY[NewCount - 1]) / 2;
  MinD := 1E9; MaxD := -1E9;
  for I := 0 to NewCount - 1 do
    for K := 0 to Coeffs.RowProf[I].Count - 1 do
    begin
      if Coeffs.RowProf[I].D[K] < MinD then MinD := Coeffs.RowProf[I].D[K];
      if Coeffs.RowProf[I].D[K] > MaxD then MaxD := Coeffs.RowProf[I].D[K];
    end;
  Coeffs.DevMin := MinD;
  Coeffs.DevMax := MaxD;
  Coeffs.A := ((MaxD - MinD) / 2) / Sqr(W / 2);
end;

function EstimatePageCurvature(AImage: TFPCustomImage;
  out Coeffs: TCurveCoeffs): Boolean;
var
  W, H, Threshold, StripCount, StripW, S, X, Y, D, MaxAdj: Integer;
  X0, X1, GY, BestD, BestScore, MeanScore: Integer;
  StripH: array of Integer;
  Cum, Qual: array of Double;
  Scores: array[-48..48] of Int64;
  Score, Norm, Cx, FX, FY, Weight, Delta, Denom: Double;
  M: TSolveMatrix;
  Sol: TSolveVector;
  Sag, AvgQual, R2, SSE, SST, MeanY, Pred: Double;
begin
  ClearCurveCoeffs(Coeffs);
  if (AImage = nil) or (AImage.Width < 80) or (AImage.Height < 80) then
    Exit(False);

  W := AImage.Width;
  H := AImage.Height;
  Threshold := ComputeInkThreshold(AImage);
  // 带贯通横线的表格页：优先按实测横线位移场展平（可处理波浪/折痕与残余倾斜）
  if EstimateTableDisplacement(AImage, W, H, Threshold, Coeffs) then
  begin
    // 表格上下方及横线之间的标题、段落文字逐行实测，补全位移场
    AugmentTableWithText(AImage, W, H, Threshold, Coeffs);
    Exit(True);
  end;
  // 纯文字或横线不足的合同/证明页：逐行文字中心线构造二维位移场，
  // 可拉直非对称波浪、折痕与随纵向变化的弯曲（不再局限整页一条二次曲线）
  if EstimateTextDisplacement(AImage, W, H, Threshold, Coeffs) then
    Exit(True);
  // 卷曲纸张的桶形纵向压缩（上下横线反向弯，普通模型会相互抵消）
  if EstimateBarrelCurvature(AImage, W, H, Threshold, Coeffs) then
    Exit(True);
  // 有贯通横线的表格页按表格横线弧度测量，精度高于整页行直方图互相关
  if EstimateRuleBow(AImage, W, H, Threshold, Coeffs) then
    Exit(True);
  StripCount := ClampI(W div 45, 12, 40);
  StripW := W div StripCount;
  MaxAdj := ClampI(Round(StripW * 0.5), 6, 36);
  Cx := W / 2;

  // 每个竖条的行墨迹直方图
  SetLength(StripH, StripCount * H);
  for S := 0 to StripCount - 1 do
  begin
    X0 := S * StripW;
    X1 := X0 + StripW;
    if S = StripCount - 1 then X1 := W;
    FillChar(StripH[S * H], SizeOf(Integer) * H, 0);
    for Y := 0 to H - 1 do
      for X := X0 to X1 - 1 do
        if GrayByte(AImage.Colors[X, Y]) < Threshold then
          Inc(StripH[S * H + Y]);
  end;

  // 相邻竖条互相关求相对位移，再累积成整页弯曲位移曲线
  SetLength(Cum, StripCount);
  SetLength(Qual, StripCount);
  Cum[0] := 0;
  Qual[0] := 0;
  AvgQual := 0;
  for S := 1 to StripCount - 1 do
  begin
    BestD := 0;
    BestScore := -1;
    MeanScore := 0;
    for D := -MaxAdj to MaxAdj do
    begin
      Score := 0;
      for Y := 0 to H - 1 do
      begin
        GY := Y + D;
        if (GY >= 0) and (GY < H) then
          Score := Score + StripH[(S - 1) * H + GY] * StripH[S * H + Y];
      end;
      Scores[D] := Round(Score);
      Inc(MeanScore, Round(Score));
      if Score > BestScore then
      begin
        BestScore := Round(Score);
        BestD := D;
      end;
    end;
    // 抛物线插值求亚像素位移峰值，捕捉小于 1 像素/条的轻微纸张拱曲
    Delta := 0;
    if (BestD > -MaxAdj) and (BestD < MaxAdj) then
    begin
      Denom := Scores[BestD - 1] - 2 * Scores[BestD] + Scores[BestD + 1];
      if Denom < -1E-6 then
        Delta := ClampD(0.5 * (Scores[BestD - 1] - Scores[BestD + 1]) / Denom, -0.5, 0.5);
    end;
    Cum[S] := Cum[S - 1] - (BestD + Delta);
    MeanScore := MeanScore div (2 * MaxAdj + 1);
    if MeanScore > 0 then
      Norm := BestScore / MeanScore
    else
      Norm := 1;
    // 触及搜索边界或首尾稀疏条带视为不可靠，不参与拟合
    if (Abs(BestD) >= MaxAdj) or (S = StripCount - 1) then
      Qual[S] := 0
    else
      Qual[S] := ClampD((Norm - 1.0) * 2.0, 0.05, 1.0);
    AvgQual := AvgQual + Qual[S];
  end;
  AvgQual := AvgQual / StripCount;

  // 加权二次拟合：Cum(x) = A*(x-Cx)^2 + B*(x-Cx) + C
  FillChar(M, SizeOf(M), 0);
  for S := 0 to StripCount - 1 do
  begin
    Weight := Qual[S];
    FX := (S + 0.5) * StripW - Cx;
    FY := Cum[S];
    M[0, 0] := M[0, 0] + Weight;
    M[0, 1] := M[0, 1] + Weight * FX;
    M[0, 2] := M[0, 2] + Weight * FX * FX;
    M[0, 3] := M[0, 3] + Weight * FY;
    M[1, 2] := M[1, 2] + Weight * FX * FX * FX;
    M[1, 3] := M[1, 3] + Weight * FX * FY;
    M[2, 2] := M[2, 2] + Weight * FX * FX * FX * FX;
    M[2, 3] := M[2, 3] + Weight * FX * FX * FY;
  end;
  M[1, 0] := M[0, 1]; M[1, 1] := M[0, 2];
  M[2, 0] := M[0, 2]; M[2, 1] := M[1, 2];
  if not Solve3(M, Sol) then
    Exit(False);

  // 加权拟合优度 R²，剔除噪声造成的假弯曲
  MeanY := 0;
  Weight := 0;
  for S := 0 to StripCount - 1 do
  begin
    MeanY := MeanY + Qual[S] * Cum[S];
    Weight := Weight + Qual[S];
  end;
  if Weight > 0 then
    MeanY := MeanY / Weight;
  SSE := 0; SST := 0;
  for S := 0 to StripCount - 1 do
  begin
    if Qual[S] <= 0 then
      Continue;
    FX := (S + 0.5) * StripW - Cx;
    Pred := Sol[0] + Sol[1] * FX + Sol[2] * FX * FX;
    SSE := SSE + Qual[S] * Sqr(Cum[S] - Pred);
    SST := SST + Qual[S] * Sqr(Cum[S] - MeanY);
  end;
  if SST > 1 then
    R2 := 1 - SSE / SST
  else
    R2 := 0;

  // 系数定义为采样偏移：sy = ty + A*(x-Cx)^2 + B*(x-Cx)
  // Cum(x) 为内容位移，与采样偏移符号相反，故直接取拟合二次项
  Coeffs.A := Sol[2];
  Coeffs.B := Sol[1];
  Sag := Abs(Coeffs.A) * Sqr(W / 2);
  Coeffs.Confidence := ClampD(Sag / 12.0, 0, 1) * ClampD(R2, 0, 1) *
                       ClampD(AvgQual * 1.5, 0, 1);

  Result := (Sag >= 2.0) and (R2 >= 0.50) and (AvgQual > 0.08);
  Coeffs.Valid := Result;
end;

function DewarpImage(AImage: TFPCustomImage; const Coeffs: TCurveCoeffs;
  const ASettings: TDewarpSettings): TFPCustomImage;
var
  W, H, NW, NH, X, Y, Iter, Outer, TopTrim, MaxTrim, K: Integer;
  Cx, Cy, Kb, Strength, F, MinF, MaxF, Sy, Sx, T, Gx, Tn, Ty, Shift, Range,
  ShiftX, RangeX: Double;
  Threshold: Byte;
  Cropped, Trimmed: TFPCustomImage;
  Blank: Boolean;
begin
  if (AImage = nil) or (AImage.Width <= 0) or (AImage.Height <= 0) then
    Exit(nil);
  W := AImage.Width;
  H := AImage.Height;
  Cx := W / 2;
  Cy := Coeffs.Cy;
  if Cy <= 0 then Cy := (H - 1) / 2;
  Strength := ClampD(ASettings.Strength, 0, 1);
  Kb := Strength * Coeffs.K;
  Threshold := ComputeInkThreshold(AImage);

  if Coeffs.UseTable then
  begin
    // 实测横线/竖线二维位移场：
    // 纵向 Y = y_src - dev(x,y_src) + Shift，横向 X = x_src - dx(y) + ShiftX；
    // 反向映射迭代收敛后双线性采样
    Shift := Strength * Coeffs.DevMax;
    Range := Strength * (Coeffs.DevMax - Coeffs.DevMin);
    NH := H + Max(0, Ceil(Range));
    if Coeffs.UseCols and (Coeffs.ColCount > 0) then
    begin
      ShiftX := Strength * Coeffs.DevXMax;
      RangeX := Strength * (Coeffs.DevXMax - Coeffs.DevXMin);
      NW := W + Max(0, Ceil(RangeX));
    end
    else
    begin
      ShiftX := 0;
      NW := W;
    end;
    Result := TFPMemoryImage.Create(NW, NH);
    for Y := 0 to NH - 1 do
      for X := 0 to NW - 1 do
      begin
        Sx := X - ShiftX;
        Sy := Y - Shift;
        for Outer := 0 to 1 do
        begin
          Tn := (Sx - Cx) / Cx;
          Sy := Y - Shift;
          for Iter := 0 to 2 do
            Sy := Y - Shift + Strength * EvalTableDev(Coeffs, Tn, Sy, 0, H - 1);
          if Coeffs.UseCols and (Coeffs.ColCount > 0) then
          begin
            Ty := (Sy - Coeffs.ColCy) / Coeffs.ColHalf;
            for Iter := 0 to 2 do
              Sx := (X - ShiftX) + Strength * EvalColDev(Coeffs, Sx, Ty);
          end;
        end;
        Result.Colors[X, Y] := SampleBilinear(AImage, Sx, Sy, ASettings.FillWhite);
      end;
  end
  else
  begin
    MinF := 1E12;
    MaxF := -1E12;
    for X := 0 to W - 1 do
    begin
      T := X - Cx;
      F := Strength * (Coeffs.A * T * T + Coeffs.B * T);
      if F < MinF then MinF := F;
      if F > MaxF then MaxF := F;
    end;
    NH := H + Max(0, Round(MaxF - MinF));

    Result := TFPMemoryImage.Create(W, NH);
    for Y := 0 to NH - 1 do
      for X := 0 to W - 1 do
      begin
        T := X - Cx;
        F := Strength * (Coeffs.A * T * T + Coeffs.B * T);
        // 目标平坦行 Y-MinF 反向映射到源图弯曲行
        Sy := (Y - MinF) + Strength * Coeffs.Slope * T + F;
        // 卷曲纸张桶形压缩：中部纵向拉伸，消除上半下弯、下半上弯
        if Kb <> 0 then
        begin
          Gx := Sqr(W / 2) - T * T;
          Sy := Cy + (Sy - Cy) * (1 - Kb * Gx);
        end;
        Result.Colors[X, Y] := SampleBilinear(AImage, X, Sy, ASettings.FillWhite);
      end;
  end;

  if Coeffs.UseTable then
  begin
    // 页顶/页底去背景时留下的极窄空白带（≤2% 页高，例如被清除的卷边/夹子所在边缘）
    // 不是纸张留白：顶部有多余空白时裁掉，使纸张上沿（及夹在页边的别针）贴齐画布边缘；
    // 大于该宽度的原有页边距（页眉留白）保持不动。
    MaxTrim := Round(H * 0.02);
    TopTrim := 0;
    while (TopTrim < MaxTrim) and (TopTrim < Result.Height) do
    begin
      Blank := True;
      for K := 0 to Result.Width - 1 do
        if (Result.Colors[K, TopTrim].Red < 62000) or
           (Result.Colors[K, TopTrim].Green < 62000) or
           (Result.Colors[K, TopTrim].Blue < 62000) then
        begin
          Blank := False;
          Break;
        end;
      if not Blank then Break;
      Inc(TopTrim);
    end;
    if TopTrim > 0 then
    begin
      Trimmed := TFPMemoryImage.Create(Result.Width, Result.Height - TopTrim);
      for Y := 0 to Trimmed.Height - 1 do
        for X := 0 to Result.Width - 1 do
          Trimmed.Colors[X, Y] := Result.Colors[X, Y + TopTrim];
      Result.Free;
      Result := Trimmed;
    end;
  end;

  if ASettings.AutoCrop and
     CropWhiteMargin(Result, Threshold, ASettings.MarginPx, Cropped) then
  begin
    Result.Free;
    Result := Cropped;
  end;
end;

end.
