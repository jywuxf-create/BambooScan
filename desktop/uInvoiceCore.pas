unit uInvoiceCore;

{$mode objfpc}{$H+}

{ 发票 / 票据排版与合版 PDF 的纯逻辑核心（不依赖 LCL）：
  - 版面模式与单元格布局（单张 / 重复两张 / 两张拼版 / 自动多格）
  - 旋转、按格缩放合成整页位图
  - 由文件列表直接生成 A4 合版 PDF }

interface

uses
  SysUtils, Classes, fpimage, uPageModel, uLoaders, uExporter;

const
  { 发票排版版面模式（对应 Bill Print Tool 的 4 种打印模式） }
  invSingle = 0;      // 单张发票打印（A4 单页排版）
  invDupTwo = 1;      // 单张发票重复打印两张（上下排版）
  invPairTwo = 2;     // 两张不同发票合并打印（上下排版）
  invAutoGrid = 3;    // 多张发票自动排版（每页 APerPage 张）

  InvDpiPdf = 200;    // 另存 PDF 时的合成分辨率（A4 → 200 DPI）

  InvMarginX = 0.028;
  InvMarginY = 0.024;
  InvGap = 0.012;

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

  { 一个排版来源（一个文件可能多页），Doc 为借用，不负责释放 }
  TInvSource = record
    Doc: TScanDocument;
    Angle: Integer;       // 逆时针旋转角度：0 / 90 / 180 / 270
  end;
  TInvSourceArray = array of TInvSource;

function InvPages(ARefCount, AMode, APerPage: Integer): Integer;
procedure InvGridDims(APerPage: Integer; out ACols, ARows: Integer);
procedure InvBuildCells(APage, ARefCount, AMode, APerPage: Integer;
  out ACells: TInvCellArray);

{ 逆时针旋转 0/90/180/270 度，返回新图像（角度为 0 或失败返回 nil） }
function InvRotate(AImage: TFPCustomImage; AAngle: Integer): TFPMemoryImage;

{ 合成第 APage 页为 A4 纵向整页位图（ADpi 分辨率），失败返回 nil }
function InvComposePageImage(const ASources: TInvSourceArray;
  const ARefs: TInvRefArray; APage, AMode, APerPage, ADpi: Integer;
  AGray: Boolean): TFPMemoryImage;

{ 纯逻辑入口：把多个发票 / 票据文件按同一版面规则合成为 A4 PDF。
  AMode 取 invSingle / invDupTwo / invPairTwo / invAutoGrid；APerPage 为自动排版每页张数。 }
function BuildInvoicePdfCore(const AFiles: array of string; AMode, APerPage: Integer;
  const AOutPdf: string; out AError: string): Boolean;

implementation

uses
  Math, uCorrector;

{ ==================== 版面 ==================== }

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

{ ==================== 旋转与缩放合成 ==================== }

function InvRotate(AImage: TFPCustomImage; AAngle: Integer): TFPMemoryImage;
var
  W, H, X, Y: Integer;
begin
  Result := nil;
  if AImage = nil then Exit;
  AAngle := ((AAngle mod 360) + 360) mod 360;
  if AAngle <> 90 then
    if AAngle <> 180 then
      if AAngle <> 270 then Exit;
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
    else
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

procedure InvBlitScaled(ADst: TFPMemoryImage; ASrc: TFPCustomImage;
  ADL, ADT, ADW, ADH: Integer; AGray: Boolean);
var
  X, Y, KX, KY, DX, DY, R8, G8, B8, Lum: Integer;
  Col: TFPColor;
  Sub: Boolean;
begin
  if (ADst = nil) or (ASrc = nil) or (ADW <= 0) or (ADH <= 0) then Exit;
  Sub := (ASrc.Width * 4 > ADW * 5) or (ASrc.Height * 4 > ADH * 5);
  for Y := 0 to ADH - 1 do
  begin
    DY := ADT + Y;
    if (DY < 0) or (DY >= ADst.Height) then Continue;
    for X := 0 to ADW - 1 do
    begin
      DX := ADL + X;
      if (DX < 0) or (DX >= ADst.Width) then Continue;
      R8 := 0; G8 := 0; B8 := 0;
      if Sub then
      begin
        for KY := 0 to 1 do
          for KX := 0 to 1 do
          begin
            Col := SampleBilinear(ASrc,
              ((X + 0.25 + 0.5 * KX) * ASrc.Width / ADW) - 0.5,
              ((Y + 0.25 + 0.5 * KY) * ASrc.Height / ADH) - 0.5, True);
            Inc(R8, Col.Red shr 8);
            Inc(G8, Col.Green shr 8);
            Inc(B8, Col.Blue shr 8);
          end;
        R8 := R8 div 4;
        G8 := G8 div 4;
        B8 := B8 div 4;
      end
      else
      begin
        Col := SampleBilinear(ASrc,
          ((X + 0.5) * ASrc.Width / ADW) - 0.5,
          ((Y + 0.5) * ASrc.Height / ADH) - 0.5, True);
        R8 := Col.Red shr 8;
        G8 := Col.Green shr 8;
        B8 := Col.Blue shr 8;
      end;
      if AGray then
      begin
        Lum := (R8 * 77 + G8 * 150 + B8 * 29) shr 8;
        if Lum < 0 then Lum := 0;
        if Lum > 255 then Lum := 255;
        R8 := Lum;
        G8 := Lum;
        B8 := Lum;
      end;
      ADst.Colors[DX, DY] := FPColor(R8 * 257, G8 * 257, B8 * 257, 65535);
    end;
  end;
end;

procedure InvDrawRef(ADst: TFPMemoryImage; const ASources: TInvSourceArray;
  const ARefs: TInvRefArray; ARefIdx, ADL, ADT, ADR, ADB: Integer; AGray: Boolean);
var
  Src, Rot: TFPCustomImage;
  ItemIdx, PageIdx, W, H, DW, DH, DstL, DstT: Integer;
  Scale: Double;
begin
  if (ADst = nil) or (ARefIdx < 0) or (ARefIdx >= Length(ARefs)) then Exit;
  if (ADR <= ADL) or (ADB <= ADT) then Exit;
  ItemIdx := ARefs[ARefIdx].ItemIdx;
  PageIdx := ARefs[ARefIdx].PageIdx;
  if (ItemIdx < 0) or (ItemIdx >= Length(ASources)) then Exit;
  if (ASources[ItemIdx].Doc = nil) then Exit;
  if (PageIdx < 0) or (PageIdx >= ASources[ItemIdx].Doc.PageCount) then Exit;
  Src := ASources[ItemIdx].Doc[PageIdx].Corrected;
  if Src = nil then Src := ASources[ItemIdx].Doc[PageIdx].Image;
  if Src = nil then Exit;
  Rot := nil;
  try
    if (ASources[ItemIdx].Angle mod 360) <> 0 then
    begin
      Rot := InvRotate(Src, ASources[ItemIdx].Angle);
      if Rot <> nil then Src := Rot;
    end;
    W := Src.Width;
    H := Src.Height;
    if (W <= 0) or (H <= 0) then Exit;
    Scale := Min((ADR - ADL) / W, (ADB - ADT) / H);
    if Scale <= 0 then Exit;
    DW := Max(1, Round(W * Scale));
    DH := Max(1, Round(H * Scale));
    DstL := ADL + ((ADR - ADL) - DW) div 2;
    DstT := ADT + ((ADB - ADT) - DH) div 2;
    InvBlitScaled(ADst, Src, DstL, DstT, DW, DH, AGray);
  finally
    Rot.Free;
  end;
end;

function InvComposePageImage(const ASources: TInvSourceArray;
  const ARefs: TInvRefArray; APage, AMode, APerPage, ADpi: Integer;
  AGray: Boolean): TFPMemoryImage;
var
  W, H, I, X, Y, RL, RT, RR, RB: Integer;
  Cells: TInvCellArray;
begin
  Result := nil;
  if APage < 0 then Exit;
  if APage >= InvPages(Length(ARefs), AMode, APerPage) then Exit;
  if ADpi < 72 then ADpi := 150;
  W := Round(8.2677 * ADpi);
  H := Round(11.6929 * ADpi);
  if (W < 16) or (H < 16) then Exit;
  try
    Result := TFPMemoryImage.Create(W, H);
    for Y := 0 to H - 1 do
      for X := 0 to W - 1 do
        Result.Colors[X, Y] := FPColor(65535, 65535, 65535, 65535);
    InvBuildCells(APage, Length(ARefs), AMode, APerPage, Cells);
    for I := 0 to High(Cells) do
    begin
      RL := Round(Cells[I].L * W);
      RT := Round(Cells[I].T * H);
      RR := Round(Cells[I].R * W);
      RB := Round(Cells[I].B * H);
      InvDrawRef(Result, ASources, ARefs, Cells[I].RefIdx, RL, RT, RR, RB, AGray);
    end;
  except
    FreeAndNil(Result);
  end;
end;

{ ==================== 合版 PDF ==================== }

function BuildInvoicePdfCore(const AFiles: array of string; AMode, APerPage: Integer;
  const AOutPdf: string; out AError: string): Boolean;
var
  Sources: TInvSourceArray;
  Refs: TInvRefArray;
  I, J, Pg, Pages, OkCount, SrcCount: Integer;
  D: TScanDocument;
  Comp: TFPMemoryImage;
  Page: TScanPage;
  Err, FirstErr: string;
  OutDoc: TScanDocument;
begin
  Result := False;
  AError := '';
  SrcCount := 0;
  SetLength(Sources, 0);
  SetLength(Refs, 0);
  OutDoc := nil;
  try
    FirstErr := '';
    for I := 0 to High(AFiles) do
    begin
      Err := '';
      D := nil;
      if not FileExists(AFiles[I]) then
        Err := '文件不存在：' + AFiles[I]
      else
      begin
        D := TScanDocument.Create;
        if not (LoadDocument(AFiles[I], D, Err) and (D.PageCount > 0)) then
        begin
          if Err = '' then Err := '文件中没有可用页面';
          FreeAndNil(D);
        end;
      end;
      if D = nil then
      begin
        if (Err <> '') and (FirstErr = '') then FirstErr := Err;
        Continue;
      end;
      SetLength(Sources, SrcCount + 1);
      Sources[SrcCount].Doc := D;
      Sources[SrcCount].Angle := 0;
      for J := 0 to D.PageCount - 1 do
      begin
        SetLength(Refs, Length(Refs) + 1);
        Refs[High(Refs)].ItemIdx := SrcCount;
        Refs[High(Refs)].PageIdx := J;
      end;
      Inc(SrcCount);
    end;
    if SrcCount = 0 then
    begin
      AError := FirstErr;
      if AError = '' then AError := '没有可用的发票文件';
      Exit;
    end;
    Pages := InvPages(Length(Refs), AMode, APerPage);
    if Pages <= 0 then
    begin
      AError := '没有可排版的发票页面';
      Exit;
    end;
    OutDoc := TScanDocument.Create;
    OkCount := 0;
    for Pg := 0 to Pages - 1 do
    begin
      Comp := InvComposePageImage(Sources, Refs, Pg, AMode, APerPage, InvDpiPdf, False);
      if Comp = nil then Continue;
      Page := TScanPage.Create;
      Page.Image := Comp;
      OutDoc.AddPage(Page);
      Inc(OkCount);
    end;
    if OkCount = 0 then
      AError := '版面合成失败'
    else if not SaveDocumentAsPdf(OutDoc, AOutPdf, Err, InvDpiPdf) then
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
  OutDoc.Free;
  for I := 0 to SrcCount - 1 do
    Sources[I].Doc.Free;
end;

end.
