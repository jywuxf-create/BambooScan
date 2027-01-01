unit uSealCore;

{$mode objfpc}{$H+}

{ 印章/骑缝章/签字 的纯算法部分（不依赖 LCL）：栅格类型、印章图加载、
  页面叠加渲染与界面预览，供 uSeal 界面与 nativecore 共享 }

interface

uses
  SysUtils, Classes, fpimage;

type
  TStampKind = (skSeal, skSign);

  { 每页整枚公章/签字的作用范围 }
  TSealPageMode = (spmNone, spmAll, spmFirstSkipped, spmLastSkipped,
    spmFirstOnly, spmLastOnly, spmCustom);
  { 骑缝章类型 }
  TSealRideMode = (srmNone, srmAll, srmOdd, srmEven, srmCustom);
  { 骑缝章位于页面哪条边 }
  TSealEdge = (seTop, seBottom, seLeft, seRight);

  TStampOptions = record
    ImagePath: string;           // 印章 / 签字图片路径
    SizeMM: Double;              // 印章/签字宽度（mm，按页面短边 210mm 折算）
    RotationDeg: Double;         // 旋转角度（度，顺时针）
    OpacityPct: Integer;         // 不透明度（%）
    WhiteTransparent: Boolean;   // 白色背景自动透明
    RandomJitter: Boolean;       // 随机参数：每页位置 ±2%、角度 ±2°
    PageMode: TSealPageMode;     // 每页公章（签字）范围
    CenterX, CenterY: Double;    // 公章 / 签字中心在页面上的比例（0~1）
    PageRange: string;           // 自定义页码（如 1,3-5）
    RideMode: TSealRideMode;     // 骑缝章类型
    RideEdge: TSealEdge;         // 骑缝章位于上 / 下 / 左 / 右
    RidePosPct: Integer;         // 骑缝章沿边位置百分比（0~100）
    MaxSplits: Integer;          // 骑缝章最大分割数
    SignDateEnabled: Boolean;    // 手工签字时同时添加签字日期
    SignDateText: string;        // 签字日期文字（默认当天，可在对话框修改）
  end;

  TStampApplyAction = (taaNone, taaApply, taaApplyExport);

  TSealPixel = packed record
    R, G, B, A: Byte;
  end;

  TStampRaster = class
  public
    Width, Height: Integer;
    Data: array of TSealPixel;
    constructor Create(AW, AH: Integer);
  end;

  TStampGetPageImage = function(AIndex: Integer): TFPCustomImage of object;

const
  SealPageModes: array[0..4] of TSealPageMode =
    (spmNone, spmAll, spmFirstSkipped, spmLastSkipped, spmCustom);
  SignPageModes: array[0..3] of TSealPageMode =
    (spmLastOnly, spmFirstOnly, spmAll, spmCustom);
  RideModes: array[0..4] of TSealRideMode =
    (srmNone, srmAll, srmOdd, srmEven, srmCustom);
  RideEdges: array[0..3] of TSealEdge =
    (seTop, seBottom, seLeft, seRight);

type
  TIntArray = array of Integer;

function DefaultStampOptions(AKind: TStampKind): TStampOptions;

function LoadStampMaster(const APath: string; AWhiteTransparent: Boolean;
  out AMaster: TStampRaster; out AError: string): Boolean;
procedure FreeStampRaster(var ARaster: TStampRaster);

function PageHasStamp(APageIndex, APageTotal: Integer;
  const AOpts: TStampOptions): Boolean;

function RenderPageWithStamp(APage: TFPCustomImage; APageIndex, APageTotal: Integer;
  const AMaster: TStampRaster; const AOpts: TStampOptions;
  out AOut: TFPMemoryImage): Boolean;

function RenderStampPreview(APage: TFPCustomImage; APageIndex, APageTotal: Integer;
  const AMaster: TStampRaster; const AOpts: TStampOptions;
  AMaxW, AMaxH: Integer): TFPMemoryImage;

function ClampInt(AValue, AMin, AMax: Integer): Integer;
function ClampF(AValue, AMin, AMax: Double): Double;
function ParsePageSpec(const ASpec: string; ACount: Integer): TIntArray;

{ 在签字栅格下方合成日期文字（颜色取自签字笔迹），返回新栅格（由调用方释放）；
  日期为空、栅格无效或平台无文字渲染时返回 nil }
function ComposeSignatureDateCore(AMaster: TStampRaster;
  const ADateText: string): TStampRaster;

implementation

uses
  Math, StrUtils, uLoaders, uCoreDraw;

function ClampInt(AValue, AMin, AMax: Integer): Integer;
begin
  if AValue < AMin then Result := AMin
  else if AValue > AMax then Result := AMax
  else Result := AValue;
end;

function ClampF(AValue, AMin, AMax: Double): Double;
begin
  if AValue < AMin then Result := AMin
  else if AValue > AMax then Result := AMax
  else Result := AValue;
end;

function DefaultStampOptions(AKind: TStampKind): TStampOptions;
begin
  FillChar(Result, SizeOf(Result), 0);
  Result.ImagePath := '';
  Result.SizeMM := 40;
  Result.RotationDeg := 0;
  Result.OpacityPct := 80;
  Result.WhiteTransparent := True;
  Result.RandomJitter := False;
  Result.PageMode := spmAll;
  Result.CenterX := 0.80;
  Result.CenterY := 0.84;
  Result.PageRange := '';
  Result.RideMode := srmNone;
  Result.RideEdge := seRight;
  Result.RidePosPct := 50;
  Result.MaxSplits := 20;
  if AKind = skSign then
  begin
    Result.SizeMM := 45;
    Result.OpacityPct := 90;
    Result.PageMode := spmLastOnly;
    Result.CenterX := 0.68;
    Result.CenterY := 0.80;
    Result.SignDateEnabled := True;
  end;
end;

{ ---------- 栅格操作 ---------- }

constructor TStampRaster.Create(AW, AH: Integer);
begin
  inherited Create;
  Width := Max(0, AW);
  Height := Max(0, AH);
  SetLength(Data, Width * Height);
  if Length(Data) > 0 then
    FillChar(Data[0], Length(Data) * SizeOf(TSealPixel), 0);
end;

procedure FreeStampRaster(var ARaster: TStampRaster);
begin
  if ARaster <> nil then
  begin
    ARaster.Free;
    ARaster := nil;
  end;
end;

function CloneRaster(const A: TStampRaster): TStampRaster;
begin
  Result := TStampRaster.Create(A.Width, A.Height);
  if Length(A.Data) > 0 then
    Move(A.Data[0], Result.Data[0], Length(A.Data) * SizeOf(TSealPixel));
end;

function CropRaster(const A: TStampRaster; AX, AY, AW, AH: Integer): TStampRaster;
var
  X0, Y0, X1, Y1, CW, CH, Y: Integer;
begin
  X0 := ClampInt(AX, 0, A.Width);
  Y0 := ClampInt(AY, 0, A.Height);
  X1 := ClampInt(AX + AW, 0, A.Width);
  Y1 := ClampInt(AY + AH, 0, A.Height);
  CW := Max(0, X1 - X0);
  CH := Max(0, Y1 - Y0);
  Result := TStampRaster.Create(CW, CH);
  if (CW = 0) or (CH = 0) then Exit;
  for Y := 0 to CH - 1 do
    Move(A.Data[(Y0 + Y) * A.Width + X0], Result.Data[Y * CW], CW * SizeOf(TSealPixel));
end;

function ScaleRaster(const A: TStampRaster; AW, AH: Integer): TStampRaster;
var
  X, Y, X0, Y0, X1, Y1, R, G, B, Al: Integer;
  FX, FY, W00, W01, W10, W11: Double;
  P00, P01, P10, P11: TSealPixel;
  Dst: TSealPixel;
begin
  AW := Max(1, AW);
  AH := Max(1, AH);
  if (AW = A.Width) and (AH = A.Height) then Exit(CloneRaster(A));
  Result := TStampRaster.Create(AW, AH);
  for Y := 0 to AH - 1 do
  begin
    FY := (Y + 0.5) * A.Height / AH - 0.5;
    Y0 := Floor(FY);
    FY := FY - Y0;
    if Y0 < 0 then begin Y0 := 0; FY := 0; end;
    Y1 := Y0 + 1;
    if Y1 >= A.Height then begin Y1 := A.Height - 1; end;
    if Y0 >= A.Height then Y0 := A.Height - 1;
    for X := 0 to AW - 1 do
    begin
      FX := (X + 0.5) * A.Width / AW - 0.5;
      X0 := Floor(FX);
      FX := FX - X0;
      if X0 < 0 then begin X0 := 0; FX := 0; end;
      X1 := X0 + 1;
      if X1 >= A.Width then X1 := A.Width - 1;
      if X0 >= A.Width then X0 := A.Width - 1;
      P00 := A.Data[Y0 * A.Width + X0];
      P01 := A.Data[Y0 * A.Width + X1];
      P10 := A.Data[Y1 * A.Width + X0];
      P11 := A.Data[Y1 * A.Width + X1];
      W00 := (1 - FX) * (1 - FY);
      W01 := FX * (1 - FY);
      W10 := (1 - FX) * FY;
      W11 := FX * FY;
      R := Round(P00.R * W00 + P01.R * W01 + P10.R * W10 + P11.R * W11);
      G := Round(P00.G * W00 + P01.G * W01 + P10.G * W10 + P11.G * W11);
      B := Round(P00.B * W00 + P01.B * W01 + P10.B * W10 + P11.B * W11);
      Al := Round(P00.A * W00 + P01.A * W01 + P10.A * W10 + P11.A * W11);
      Dst.R := ClampInt(R, 0, 255);
      Dst.G := ClampInt(G, 0, 255);
      Dst.B := ClampInt(B, 0, 255);
      Dst.A := ClampInt(Al, 0, 255);
      Result.Data[Y * AW + X] := Dst;
    end;
  end;
end;

function RotateRaster(const A: TStampRaster; ADeg: Double): TStampRaster;
var
  Rad, Co, Si, AbsCo, AbsSi, DX, DY, SX, SY: Double;
  NW, NH, X, Y, IX, IY: Integer;
begin
  if Abs(ADeg) < 0.001 then Exit(CloneRaster(A));
  Rad := DegToRad(ADeg);
  Co := Cos(Rad);
  Si := Sin(Rad);
  AbsCo := Abs(Co);
  AbsSi := Abs(Si);
  NW := Max(1, Ceil(A.Width * AbsCo + A.Height * AbsSi));
  NH := Max(1, Ceil(A.Width * AbsSi + A.Height * AbsCo));
  Result := TStampRaster.Create(NW, NH);
  for Y := 0 to NH - 1 do
    for X := 0 to NW - 1 do
    begin
      { 屏幕坐标（Y 向下）顺时针旋转 ADeg 的逆映射 }
      DX := X + 0.5 - NW / 2.0;
      DY := Y + 0.5 - NH / 2.0;
      SX := DX * Co + DY * Si + A.Width / 2.0 - 0.5;
      SY := -DX * Si + DY * Co + A.Height / 2.0 - 0.5;
      IX := Round(SX);
      IY := Round(SY);
      if (IX >= 0) and (IX < A.Width) and (IY >= 0) and (IY < A.Height) then
        Result.Data[Y * NW + X] := A.Data[IY * A.Width + IX];
    end;
end;

function RotateRaster90CW(const A: TStampRaster): TStampRaster;
var
  SX, SY, DX, DY: Integer;
begin
  Result := TStampRaster.Create(A.Height, A.Width);
  for SY := 0 to A.Height - 1 do
    for SX := 0 to A.Width - 1 do
    begin
      DX := A.Height - 1 - SY;
      DY := SX;
      Result.Data[DY * Result.Width + DX] := A.Data[SY * A.Width + SX];
    end;
end;

{ ---------- 加载印章 / 签字图片 ---------- }

function HueDeg(AR, AG, AB: Integer): Double;
var
  MaxC, MinC, D: Integer;
begin
  MaxC := Max(AR, Max(AG, AB));
  MinC := Min(AR, Min(AG, AB));
  D := MaxC - MinC;
  if D <= 0 then Exit(-1);
  if MaxC = AR then
    Result := 60.0 * ((AG - AB) / D)
  else if MaxC = AG then
    Result := 60.0 * (2.0 + (AB - AR) / D)
  else
    Result := 60.0 * (4.0 + (AR - AG) / D);
  if Result < 0 then Result := Result + 360.0;
end;

function HueDiffDeg(AH1, AH2: Double): Double;
begin
  Result := Abs(AH1 - AH2);
  if Result > 180.0 then Result := 360.0 - Result;
end;

function LoadStampMaster(const APath: string; AWhiteTransparent: Boolean;
  out AMaster: TStampRaster; out AError: string): Boolean;
var
  Img: TFPCustomImage;
  W, H, X, Y, R, G, B, A, MinC, MaxC, Wt: Integer;
  Alpha: Double;
  C: TFPColor;
  Temp: TStampRaster;
  P: TSealPixel;
  MinX, MinY, MaxX, MaxY: Integer;
  InkR, InkG, InkB, InkRange: Integer;
  SumR, SumG, SumB, SumW: Int64;
  HueInk, HuePix: Double;
  HasInk: Boolean;
begin
  Result := False;
  AMaster := nil;
  AError := '';
  if not FileExists(APath) then
  begin
    AError := '图片不存在：' + APath;
    Exit;
  end;
  Img := nil;
  if not LoadImageFile(APath, Img, AError) then Exit;
  Temp := nil;
  try
    W := Img.Width;
    H := Img.Height;
    if (W <= 0) or (H <= 0) then
    begin
      AError := '图片尺寸无效';
      Exit;
    end;
    Temp := TStampRaster.Create(W, H);

    { 第一遍：读入原始像素，并由较深的像素加权估计墨色（用于剔除异色杂边） }
    SumR := 0;
    SumG := 0;
    SumB := 0;
    SumW := 0;
    for Y := 0 to H - 1 do
      for X := 0 to W - 1 do
      begin
        C := Img.Colors[X, Y];
        R := C.Red shr 8;
        G := C.Green shr 8;
        B := C.Blue shr 8;
        A := C.Alpha shr 8;
        P.R := Byte(R);
        P.G := Byte(G);
        P.B := Byte(B);
        P.A := Byte(A);
        Temp.Data[Y * W + X] := P;
        MinC := Min(R, Min(G, B));
        if (A >= 128) and (MinC <= 170) then
        begin
          Wt := (255 - MinC) * A;
          Inc(SumR, Int64(R) * Wt);
          Inc(SumG, Int64(G) * Wt);
          Inc(SumB, Int64(B) * Wt);
          Inc(SumW, Wt);
        end;
      end;

    HasInk := SumW > 0;
    InkRange := 0;
    HueInk := -1;
    if HasInk then
    begin
      InkR := ClampInt(Round(SumR / SumW), 0, 255);
      InkG := ClampInt(Round(SumG / SumW), 0, 255);
      InkB := ClampInt(Round(SumB / SumW), 0, 255);
      InkRange := Max(InkR, Max(InkG, InkB)) - Min(InkR, Min(InkG, InkB));
      if InkRange >= 24 then
        HueInk := HueDeg(InkR, InkG, InkB);
    end;

    { 第二遍：白色背景转透明 + 剔除与墨色不符的半透明彩边
      （红色印章扫描/压缩后边缘常带浅蓝边，去白底会被放大成明显蓝晕；
       黑/灰墨迹的 ClearType 彩色描边也在此一并清掉） }
    for Y := 0 to H - 1 do
      for X := 0 to W - 1 do
      begin
        P := Temp.Data[Y * W + X];
        R := P.R;
        G := P.G;
        B := P.B;
        A := P.A;
        if AWhiteTransparent and (A >= 250) then
        begin
          MinC := Min(R, Min(G, B));
          if MinC >= 248 then
            A := 0
          else
          begin
            Alpha := 1.0 - MinC / 255.0;
            if Alpha < 0.02 then
              A := 0
            else
            begin
              { 去掉白底混色：还原笔画本色，用 alpha 表示白底透明程度 }
              R := ClampInt(Round((R - 255.0 * (1.0 - Alpha)) / Alpha), 0, 255);
              G := ClampInt(Round((G - 255.0 * (1.0 - Alpha)) / Alpha), 0, 255);
              B := ClampInt(Round((B - 255.0 * (1.0 - Alpha)) / Alpha), 0, 255);
              A := ClampInt(Round(Alpha * 255.0), 0, 255);
            end;
          end;
        end;
        if HasInk and (A > 0) and (A < 160) then
        begin
          MinC := Min(R, Min(G, B));
          MaxC := Max(R, Max(G, B));
          if MaxC - MinC >= 24 then
          begin
            if InkRange >= 24 then
            begin
              HuePix := HueDeg(R, G, B);
              if (HuePix >= 0) and (HueDiffDeg(HuePix, HueInk) > 45.0) then
                A := 0;
            end
            else
              A := 0;
          end;
        end;
        P.R := Byte(R);
        P.G := Byte(G);
        P.B := Byte(B);
        P.A := Byte(A);
        Temp.Data[Y * W + X] := P;
      end;

    MinX := W;
    MinY := H;
    MaxX := -1;
    MaxY := -1;
    for Y := 0 to H - 1 do
      for X := 0 to W - 1 do
        if Temp.Data[Y * W + X].A >= 8 then
        begin
          if X < MinX then MinX := X;
          if X > MaxX then MaxX := X;
          if Y < MinY then MinY := Y;
          if Y > MaxY then MaxY := Y;
        end;
    if MaxX < MinX then
    begin
      AError := '图片中没有可见内容（可能为全透明或空白图）';
      Exit;
    end;
    if (MinX = 0) and (MinY = 0) and (MaxX = W - 1) and (MaxY = H - 1) then
    begin
      AMaster := Temp;
      Temp := nil;
    end
    else
      AMaster := CropRaster(Temp, MinX, MinY, MaxX - MinX + 1, MaxY - MinY + 1);
    Result := True;
  finally
    Temp.Free;
    Img.Free;
  end;
end;

{ ---------- 页码解析与范围判断 ---------- }

function ParsePageSpec(const ASpec: string; ACount: Integer): TIntArray;
var
  S, Part, SA, SB: string;
  I, J, K, P, N1, N2, Tmp: Integer;
  Seen: array of Boolean;
begin
  SetLength(Result, 0);
  if ACount <= 0 then Exit;
  S := StringReplace(ASpec, '，', ',', [rfReplaceAll]);
  S := StringReplace(S, '、', ',', [rfReplaceAll]);
  S := StringReplace(S, '；', ',', [rfReplaceAll]);
  S := StringReplace(S, ';', ',', [rfReplaceAll]);
  S := StringReplace(S, #9, ',', [rfReplaceAll]);
  S := StringReplace(S, ' ', ',', [rfReplaceAll]);
  SetLength(Seen, ACount + 1);
  for I := 1 to ACount do Seen[I] := False;
  P := 1;
  while P <= Length(S) + 1 do
  begin
    J := P;
    while (J <= Length(S)) and (S[J] <> ',') do Inc(J);
    Part := Trim(Copy(S, P, J - P));
    if Part <> '' then
    begin
      K := Pos('-', Part);
      if K = 0 then K := Pos('~', Part);
      if K > 0 then
      begin
        SA := Trim(Copy(Part, 1, K - 1));
        SB := Trim(Copy(Part, K + 1, MaxInt));
        N1 := StrToIntDef(SA, 0);
        N2 := StrToIntDef(SB, 0);
        if N1 > N2 then
        begin
          Tmp := N1; N1 := N2; N2 := Tmp;
        end;
        if (N1 >= 1) and (N2 >= 1) then
          for Tmp := N1 to N2 do
            if (Tmp >= 1) and (Tmp <= ACount) then Seen[Tmp] := True;
      end
      else
      begin
        N1 := StrToIntDef(Part, 0);
        if (N1 >= 1) and (N1 <= ACount) then Seen[N1] := True;
      end;
    end;
    P := J + 1;
  end;
  for I := 1 to ACount do
    if Seen[I] then
    begin
      SetLength(Result, Length(Result) + 1);
      Result[High(Result)] := I;
    end;
end;

function IntArrayHas(const A: TIntArray; AValue: Integer): Boolean;
var
  I: Integer;
begin
  for I := 0 to High(A) do
    if A[I] = AValue then Exit(True);
  Result := False;
end;

function FullPageIncluded(APageIndex, APageTotal: Integer;
  const AOpts: TStampOptions): Boolean;
var
  List: TIntArray;
begin
  Result := False;
  if (APageTotal <= 0) or (APageIndex < 0) or (APageIndex >= APageTotal) then Exit;
  case AOpts.PageMode of
    spmNone: Result := False;
    spmAll: Result := True;
    spmFirstSkipped: Result := (APageTotal <= 1) or (APageIndex > 0);
    spmLastSkipped: Result := (APageTotal <= 1) or (APageIndex < APageTotal - 1);
    spmFirstOnly: Result := APageIndex = 0;
    spmLastOnly: Result := APageIndex = APageTotal - 1;
    spmCustom:
      begin
        List := ParsePageSpec(AOpts.PageRange, APageTotal);
        Result := IntArrayHas(List, APageIndex + 1);
      end;
  end;
end;

function BuildSeamPages(APageTotal: Integer; const AOpts: TStampOptions): TIntArray;
var
  I: Integer;
begin
  SetLength(Result, 0);
  if APageTotal < 2 then Exit;
  case AOpts.RideMode of
    srmNone: Exit;
    srmAll:
      begin
        SetLength(Result, APageTotal);
        for I := 0 to APageTotal - 1 do Result[I] := I + 1;
      end;
    srmOdd:
      begin
        I := 1;
        while I <= APageTotal do
        begin
          SetLength(Result, Length(Result) + 1);
          Result[High(Result)] := I;
          Inc(I, 2);
        end;
      end;
    srmEven:
      begin
        I := 2;
        while I <= APageTotal do
        begin
          SetLength(Result, Length(Result) + 1);
          Result[High(Result)] := I;
          Inc(I, 2);
        end;
      end;
    srmCustom: Result := ParsePageSpec(AOpts.PageRange, APageTotal);
  end;
end;

{ 判断该页是否参与骑缝章，并计算所在分组大小与组内序号。
  骑缝章页数超过「最大分割数」时按组多次切分，每组重新分配一枚完整印章。 }
function SeamPosInfo(APageIndex, APageTotal: Integer; const AOpts: TStampOptions;
  out AGroupSize, ASliceIdx: Integer): Boolean;
var
  List: TIntArray;
  N, Pos, I, MaxS, Groups, Base, Rem, GroupIdx, Start, GSize: Integer;
begin
  Result := False;
  AGroupSize := 0;
  ASliceIdx := 0;
  if AOpts.RideMode = srmNone then Exit;
  List := BuildSeamPages(APageTotal, AOpts);
  N := Length(List);
  if N < 2 then Exit;
  Pos := -1;
  for I := 0 to N - 1 do
    if List[I] = APageIndex + 1 then
    begin
      Pos := I;
      Break;
    end;
  if Pos < 0 then Exit;
  MaxS := ClampInt(AOpts.MaxSplits, 1, 500);
  if MaxS > N then MaxS := N;
  Groups := (N + MaxS - 1) div MaxS;
  Base := N div Groups;
  Rem := N mod Groups;
  Start := 0;
  for GroupIdx := 0 to Groups - 1 do
  begin
    GSize := Base;
    if GroupIdx < Rem then Inc(GSize);
    if Pos < Start + GSize then
    begin
      AGroupSize := GSize;
      ASliceIdx := Pos - Start;
      Exit(True);
    end;
    Inc(Start, GSize);
  end;
end;

function PageHasStamp(APageIndex, APageTotal: Integer;
  const AOpts: TStampOptions): Boolean;
var
  GS, SI: Integer;
begin
  Result := FullPageIncluded(APageIndex, APageTotal, AOpts) or
    SeamPosInfo(APageIndex, APageTotal, AOpts, GS, SI);
end;

{ ---------- 叠加合成 ---------- }

procedure BlendRasterOntoPage(AOut: TFPMemoryImage; const ASrc: TStampRaster;
  AX, AY, AOpacityPct: Integer);
var
  SX, SY, DX, DY, DR, DG, DB, NR, NG, NB: Integer;
  SP: TSealPixel;
  DC: TFPColor;
  A: Double;
begin
  for SY := 0 to ASrc.Height - 1 do
  begin
    DY := AY + SY;
    if (DY < 0) or (DY >= AOut.Height) then Continue;
    for SX := 0 to ASrc.Width - 1 do
    begin
      DX := AX + SX;
      if (DX < 0) or (DX >= AOut.Width) then Continue;
      SP := ASrc.Data[SY * ASrc.Width + SX];
      if SP.A = 0 then Continue;
      A := SP.A / 255.0 * AOpacityPct / 100.0;
      if A <= 0 then Continue;
      if A > 1 then A := 1;
      DC := AOut.Colors[DX, DY];
      DR := DC.Red shr 8;
      DG := DC.Green shr 8;
      DB := DC.Blue shr 8;
      NR := ClampInt(Round(SP.R * A + DR * (1 - A)), 0, 255);
      NG := ClampInt(Round(SP.G * A + DG * (1 - A)), 0, 255);
      NB := ClampInt(Round(SP.B * A + DB * (1 - A)), 0, 255);
      AOut.Colors[DX, DY] := FPColor(NR * 257, NG * 257, NB * 257, 65535);
    end;
  end;
end;

function RenderPageWithStamp(APage: TFPCustomImage; APageIndex, APageTotal: Integer;
  const AMaster: TStampRaster; const AOpts: TStampOptions;
  out AOut: TFPMemoryImage): Boolean;
type
  TPlacement = record
    Raster: TStampRaster;
    X, Y: Integer;
  end;
var
  W, H, SealW, SealH, X, Y, I, PX, PY: Integer;
  Scaled, FullR, SliceR, RotR: TStampRaster;
  Places: array of TPlacement;
  HasFull, HasSeam: Boolean;
  GSize, SliceIdx, FirstW, RestW, RestN, MX0, MX1, SX0, SX1: Integer;
  Ang, CX, CY, Jx, Jy: Double;
  C: TFPColor;
  procedure AddPlace(ARaster: TStampRaster; AX, AY: Integer);
  begin
    SetLength(Places, Length(Places) + 1);
    Places[High(Places)].Raster := ARaster;
    Places[High(Places)].X := AX;
    Places[High(Places)].Y := AY;
  end;
begin
  Result := False;
  AOut := nil;
  if (APage = nil) or (APage.Width <= 0) or (APage.Height <= 0) then Exit;
  W := APage.Width;
  H := APage.Height;
  HasFull := FullPageIncluded(APageIndex, APageTotal, AOpts);
  HasSeam := SeamPosInfo(APageIndex, APageTotal, AOpts, GSize, SliceIdx);
  if (not HasFull) and (not HasSeam) then Exit;
  if AMaster = nil then Exit;

  SealW := Max(4, Round(AOpts.SizeMM / 210.0 * Min(W, H)));
  SealH := Max(4, Round(SealW * AMaster.Height / AMaster.Width));
  if SealW > W * 2 then SealW := W * 2;
  if SealH > H * 2 then SealH := H * 2;

  Scaled := nil;
  FullR := nil;
  SliceR := nil;
  RotR := nil;
  SetLength(Places, 0);
  try
    Scaled := ScaleRaster(AMaster, SealW, SealH);

    { 每页整枚公章 / 签字 }
    if HasFull then
    begin
      Ang := AOpts.RotationDeg;
      Jx := 0;
      Jy := 0;
      if AOpts.RandomJitter then
      begin
        Ang := Ang + (Random(5) - 2);
        Jx := Random(5) - 2;
        Jy := Random(5) - 2;
      end;
      if Abs(Ang) < 0.001 then
        FullR := CloneRaster(Scaled)
      else
        FullR := RotateRaster(Scaled, Ang);
      CX := ClampF(AOpts.CenterX + Jx * 0.01, 0.0, 1.0);
      CY := ClampF(AOpts.CenterY + Jy * 0.01, 0.0, 1.0);
      PX := Round(CX * W) - FullR.Width div 2;
      PY := Round(CY * H) - FullR.Height div 2;
      if FullR.Width <= W then
        PX := ClampInt(PX, 0, W - FullR.Width)
      else
        PX := (W - FullR.Width) div 2;
      if FullR.Height <= H then
        PY := ClampInt(PY, 0, H - FullR.Height)
      else
        PY := (H - FullR.Height) div 2;
      AddPlace(FullR, PX, PY);
      FullR := nil;
    end;

    { 骑缝章切片 }
    if HasSeam then
    begin
      if GSize <= 1 then
        SliceR := CloneRaster(Scaled)
      else
      begin
        FirstW := Max(1, AMaster.Width div 3);
        RestW := AMaster.Width - FirstW;
        RestN := GSize - 1;
        if SliceIdx = 0 then
        begin
          MX0 := 0;
          MX1 := FirstW;
        end
        else
        begin
          MX0 := FirstW + (RestW * (SliceIdx - 1)) div RestN;
          MX1 := FirstW + (RestW * SliceIdx) div RestN;
        end;
        SX0 := Round(MX0 * Scaled.Width / AMaster.Width);
        SX1 := Round(MX1 * Scaled.Width / AMaster.Width);
        if SX1 <= SX0 then
        begin
          SX0 := ClampInt(SX0, 0, Max(0, Scaled.Width - 1));
          SX1 := Min(Scaled.Width, SX0 + 1);
        end;
        SliceR := CropRaster(Scaled, SX0, 0, SX1 - SX0, Scaled.Height);
      end;
      if (AOpts.RideEdge = seTop) or (AOpts.RideEdge = seBottom) then
      begin
        RotR := RotateRaster90CW(SliceR);
        FreeAndNil(SliceR);
        SliceR := RotR;
        RotR := nil;
      end;
      case AOpts.RideEdge of
        seRight:
          begin
            PX := W - SliceR.Width;
            PY := Round((H - SliceR.Height) * AOpts.RidePosPct / 100.0);
          end;
        seLeft:
          begin
            PX := 0;
            PY := Round((H - SliceR.Height) * AOpts.RidePosPct / 100.0);
          end;
        seTop:
          begin
            PX := Round((W - SliceR.Width) * AOpts.RidePosPct / 100.0);
            PY := 0;
          end;
      else
        begin
          PX := Round((W - SliceR.Width) * AOpts.RidePosPct / 100.0);
          PY := H - SliceR.Height;
        end;
      end;
      if SliceR.Width <= W then
        PX := ClampInt(PX, 0, W - SliceR.Width)
      else
        PX := 0;
      if SliceR.Height <= H then
        PY := ClampInt(PY, 0, H - SliceR.Height)
      else
        PY := 0;
      AddPlace(SliceR, PX, PY);
      SliceR := nil;
    end;

    if Length(Places) = 0 then Exit;

    AOut := TFPMemoryImage.Create(W, H);
    for Y := 0 to H - 1 do
      for X := 0 to W - 1 do
      begin
        C := APage.Colors[X, Y];
        AOut.Colors[X, Y] := FPColor(C.Red, C.Green, C.Blue, 65535);
      end;
    for I := 0 to High(Places) do
      BlendRasterOntoPage(AOut, Places[I].Raster, Places[I].X, Places[I].Y,
        ClampInt(AOpts.OpacityPct, 1, 100));
    Result := True;
  finally
    FreeAndNil(FullR);
    FreeAndNil(SliceR);
    FreeAndNil(RotR);
    FreeAndNil(Scaled);
    for I := 0 to High(Places) do
      FreeAndNil(Places[I].Raster);
    if not Result then FreeAndNil(AOut);
  end;
end;

function ScalePageToFit(APage: TFPCustomImage; AMaxW, AMaxH: Integer): TFPMemoryImage;
var
  Sc: Double;
  DW, DH, X, Y, SX, SY: Integer;
  C: TFPColor;
begin
  Sc := Min(AMaxW / APage.Width, AMaxH / APage.Height);
  if Sc > 1.0 then Sc := 1.0;
  DW := Max(1, Round(APage.Width * Sc));
  DH := Max(1, Round(APage.Height * Sc));
  Result := TFPMemoryImage.Create(DW, DH);
  for Y := 0 to DH - 1 do
  begin
    SY := Min(APage.Height - 1, Trunc((Y + 0.5) * APage.Height / DH));
    for X := 0 to DW - 1 do
    begin
      SX := Min(APage.Width - 1, Trunc((X + 0.5) * APage.Width / DW));
      C := APage.Colors[SX, SY];
      Result.Colors[X, Y] := FPColor(C.Red, C.Green, C.Blue, 65535);
    end;
  end;
end;

function ComposeSignatureDateCore(AMaster: TStampRaster;
  const ADateText: string): TStampRaster;
var
  Text: string;
  FontH, TextW, TextH, Pad, NewW, NewH, X, Y, DX, DY, SXp, BaseX, BaseY: Integer;
  RSum, GSum, BSum, N: Int64;
  InkR, InkG, InkB, Lum, Alpha, XX, YY: Integer;
  SP, DP: TSealPixel;
  Mask: TCoreMask;
begin
  Result := nil;
  if AMaster = nil then Exit;
  Text := Trim(ADateText);
  if Text = '' then Exit;
  if (AMaster.Width <= 0) or (AMaster.Height <= 0) then Exit;
  if not CoreDrawAvailable then Exit;

  { 日期字号按签字尺寸自适应，保证缩放到页面后与签字比例协调 }
  FontH := Round(Max(AMaster.Height * 0.36, AMaster.Width * 0.10));
  if FontH < 14 then FontH := 14;
  if FontH > 160 then FontH := 160;
  CoreTextMeasure(Text, FontH, False, TextW, TextH);
  if TextW < 1 then TextW := 1;
  if TextH < 1 then TextH := FontH;
  Pad := Max(4, Round(AMaster.Height * 0.10));
  NewW := Max(AMaster.Width, TextW + 12);
  NewH := AMaster.Height + Pad + TextH + 8;
  if (NewW > 4000) or (NewH > 2000) then Exit;

  Result := TStampRaster.Create(NewW, NewH);
  try
    { 原签字居中放在上方 }
    DX := (NewW - AMaster.Width) div 2;
    for Y := 0 to AMaster.Height - 1 do
      for X := 0 to AMaster.Width - 1 do
      begin
        SP := AMaster.Data[Y * AMaster.Width + X];
        if SP.A = 0 then Continue;
        Result.Data[Y * NewW + (X + DX)] := SP;
      end;

    { 取签字笔迹的平均深色作为日期颜色（黑笔 / 蓝笔自动匹配） }
    RSum := 0;
    GSum := 0;
    BSum := 0;
    N := 0;
    for Y := 0 to AMaster.Height - 1 do
      for X := 0 to AMaster.Width - 1 do
      begin
        SP := AMaster.Data[Y * AMaster.Width + X];
        if SP.A < 128 then Continue;
        Lum := (SP.R * 77 + SP.G * 150 + SP.B * 29) div 256;
        if Lum > 150 then Continue;
        Inc(RSum, SP.R);
        Inc(GSum, SP.G);
        Inc(BSum, SP.B);
        Inc(N);
      end;
    if N > 0 then
    begin
      InkR := ClampInt(RSum div N, 0, 255);
      InkG := ClampInt(GSum div N, 0, 255);
      InkB := ClampInt(BSum div N, 0, 255);
    end
    else
    begin
      InkR := 24;
      InkG := 34;
      InkB := 64;
    end;

    { 取文字抗锯齿覆盖率掩码，按签字笔迹色合成到栅格 }
    if not CoreTextMask(Text, FontH, False, Mask) then
    begin
      FreeAndNil(Result);
      Exit;
    end;
    BaseX := (NewW - TextW) div 2 - CORE_TEXT_PAD;
    BaseY := AMaster.Height + Pad;
    for YY := 0 to Mask.H - 1 do
      for XX := 0 to Mask.W - 1 do
      begin
        Alpha := Mask.Data[YY * Mask.W + XX];
        if Alpha <= 0 then Continue;
        DY := BaseY + YY;
        SXp := BaseX + XX;
        if (DY < 0) or (DY >= NewH) or (SXp < 0) or (SXp >= NewW) then Continue;
        DP := Result.Data[DY * NewW + SXp];
        DP.R := Byte(InkR);
        DP.G := Byte(InkG);
        DP.B := Byte(InkB);
        if Alpha > DP.A then DP.A := Byte(Alpha);
        Result.Data[DY * NewW + SXp] := DP;
      end;
  except
    FreeAndNil(Result);
  end;
end;

function RenderStampPreview(APage: TFPCustomImage; APageIndex, APageTotal: Integer;
  const AMaster: TStampRaster; const AOpts: TStampOptions;
  AMaxW, AMaxH: Integer): TFPMemoryImage;
var
  PrevPage, Stamped: TFPMemoryImage;
begin
  Result := nil;
  if (APage = nil) or (APage.Width <= 0) or (APage.Height <= 0) then Exit;
  PrevPage := ScalePageToFit(APage, AMaxW, AMaxH);
  if AMaster <> nil then
  begin
    Stamped := nil;
    if RenderPageWithStamp(PrevPage, APageIndex, APageTotal, AMaster, AOpts, Stamped) then
    begin
      PrevPage.Free;
      Result := Stamped;
      Exit;
    end;
  end;
  Result := PrevPage;
end;

end.
