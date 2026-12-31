unit uGeometry;

{$mode objfpc}{$H+}

interface

type
  TPointF = record
    X, Y: Double;
  end;

  { 源页面四角，按 左上 -> 右上 -> 右下 -> 左下 顺时针排列 }
  TQuad = record
    TL, TR, BR, BL: TPointF;
  end;

  TMatrix3x3 = array[0..2, 0..2] of Double;
  TPointFArray = array[0..3] of TPointF;
  TLinear8Matrix = array[0..7, 0..8] of Double;
  TVector8 = array[0..7] of Double;

function MakePoint(AX, AY: Double): TPointF;
function DefaultQuad(AWidth, AHeight, AMargin: Integer): TQuad;
function QuadToArray(const Q: TQuad): TPointFArray;

{ 计算把 Src 四点映射到 Dst 四点的 3x3 单应矩阵（透视变换） }
function ComputeHomography(const Src, Dst: TQuad; out H: TMatrix3x3): Boolean;
function ApplyHomography(const H: TMatrix3x3; const P: TPointF): TPointF;
function InvertMatrix3x3(const H: TMatrix3x3; out Inv: TMatrix3x3): Boolean;

{ 用上下边中点连线估计页面倾斜角（角度制，正值表示顺时针倾斜） }
function QuadSkewAngle(const Q: TQuad): Double;

implementation

uses
  Math, SysUtils;

function MakePoint(AX, AY: Double): TPointF;
begin
  Result.X := AX;
  Result.Y := AY;
end;

function DefaultQuad(AWidth, AHeight, AMargin: Integer): TQuad;
var
  M: Double;
begin
  M := Max(0, AMargin);
  Result.TL := MakePoint(M, M);
  Result.TR := MakePoint(AWidth - M, M);
  Result.BR := MakePoint(AWidth - M, AHeight - M);
  Result.BL := MakePoint(M, AHeight - M);
end;

function QuadToArray(const Q: TQuad): TPointFArray;
begin
  Result[0] := Q.TL;
  Result[1] := Q.TR;
  Result[2] := Q.BR;
  Result[3] := Q.BL;
end;

function SolveLinear8(const A: TLinear8Matrix; out X: TVector8): Boolean;
var
  M: TLinear8Matrix;
  I, J, K, Pivot: Integer;
  Tmp: Double;
begin
  Result := False;
  M := A;
  FillChar(X, SizeOf(X), 0);
  for I := 0 to 7 do
  begin
    Pivot := I;
    for J := I + 1 to 7 do
      if Abs(M[J, I]) > Abs(M[Pivot, I]) then
        Pivot := J;
    if Abs(M[Pivot, I]) < 1E-12 then
      Exit;
    for K := 0 to 8 do
    begin
      Tmp := M[I, K]; M[I, K] := M[Pivot, K]; M[Pivot, K] := Tmp;
    end;
    for J := I + 1 to 7 do
    begin
      Tmp := M[J, I] / M[I, I];
      for K := I to 8 do
        M[J, K] := M[J, K] - Tmp * M[I, K];
    end;
  end;
  for I := 7 downto 0 do
  begin
    Tmp := M[I, 8];
    for J := I + 1 to 7 do
      Tmp := Tmp - M[I, J] * X[J];
    X[I] := Tmp / M[I, I];
  end;
  Result := True;
end;

function ComputeHomography(const Src, Dst: TQuad; out H: TMatrix3x3): Boolean;
var
  S, D: TPointFArray;
  A: TLinear8Matrix;
  X: TVector8;
  I: Integer;
begin
  Result := False;
  S := QuadToArray(Src);
  D := QuadToArray(Dst);
  for I := 0 to 3 do
  begin
    A[2 * I, 0] := S[I].X; A[2 * I, 1] := S[I].Y; A[2 * I, 2] := 1;
    A[2 * I, 3] := 0;       A[2 * I, 4] := 0;       A[2 * I, 5] := 0;
    A[2 * I, 6] := -D[I].X * S[I].X;
    A[2 * I, 7] := -D[I].X * S[I].Y;
    A[2 * I, 8] := D[I].X;

    A[2 * I + 1, 0] := 0;       A[2 * I + 1, 1] := 0;       A[2 * I + 1, 2] := 0;
    A[2 * I + 1, 3] := S[I].X;  A[2 * I + 1, 4] := S[I].Y;  A[2 * I + 1, 5] := 1;
    A[2 * I + 1, 6] := -D[I].Y * S[I].X;
    A[2 * I + 1, 7] := -D[I].Y * S[I].Y;
    A[2 * I + 1, 8] := D[I].Y;
  end;
  if not SolveLinear8(A, X) then
    Exit;
  H[0, 0] := X[0]; H[0, 1] := X[1]; H[0, 2] := X[2];
  H[1, 0] := X[3]; H[1, 1] := X[4]; H[1, 2] := X[5];
  H[2, 0] := X[6]; H[2, 1] := X[7]; H[2, 2] := 1;
  Result := True;
end;

function ApplyHomography(const H: TMatrix3x3; const P: TPointF): TPointF;
var
  W: Double;
begin
  W := H[2, 0] * P.X + H[2, 1] * P.Y + H[2, 2];
  if Abs(W) < 1E-12 then
    W := 1E-12;
  Result.X := (H[0, 0] * P.X + H[0, 1] * P.Y + H[0, 2]) / W;
  Result.Y := (H[1, 0] * P.X + H[1, 1] * P.Y + H[1, 2]) / W;
end;

function InvertMatrix3x3(const H: TMatrix3x3; out Inv: TMatrix3x3): Boolean;
var
  Det, C00, C01, C02, C10, C11, C12, C20, C21, C22: Double;
begin
  C00 := H[1, 1] * H[2, 2] - H[1, 2] * H[2, 1];
  C01 := H[1, 2] * H[2, 0] - H[1, 0] * H[2, 2];
  C02 := H[1, 0] * H[2, 1] - H[1, 1] * H[2, 0];
  Det := H[0, 0] * C00 + H[0, 1] * C01 + H[0, 2] * C02;
  Result := Abs(Det) > 1E-12;
  if not Result then
    Exit;
  C10 := H[0, 2] * H[2, 1] - H[0, 1] * H[2, 2];
  C11 := H[0, 0] * H[2, 2] - H[0, 2] * H[2, 0];
  C12 := H[0, 1] * H[2, 0] - H[0, 0] * H[2, 1];
  C20 := H[0, 1] * H[1, 2] - H[0, 2] * H[1, 1];
  C21 := H[0, 2] * H[1, 0] - H[0, 0] * H[1, 2];
  C22 := H[0, 0] * H[1, 1] - H[0, 1] * H[1, 0];
  Inv[0, 0] := C00 / Det; Inv[0, 1] := C10 / Det; Inv[0, 2] := C20 / Det;
  Inv[1, 0] := C01 / Det; Inv[1, 1] := C11 / Det; Inv[1, 2] := C21 / Det;
  Inv[2, 0] := C02 / Det; Inv[2, 1] := C12 / Det; Inv[2, 2] := C22 / Det;
end;

function QuadSkewAngle(const Q: TQuad): Double;
var
  TopMid, BottomMid: TPointF;
begin
  TopMid := MakePoint((Q.TL.X + Q.TR.X) / 2, (Q.TL.Y + Q.TR.Y) / 2);
  BottomMid := MakePoint((Q.BL.X + Q.BR.X) / 2, (Q.BL.Y + Q.BR.Y) / 2);
  Result := RadToDeg(ArcTan2(BottomMid.X - TopMid.X, TopMid.Y - BottomMid.Y));
end;

end.
