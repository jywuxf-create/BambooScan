{ pagecore.dll 冒烟测试：PDF 加载 -> 页面导出 -> 校正 -> 展平 -> 导出 -> 批处理 }
program test_pagecore;

{$mode objfpc}{$H+}

uses
  SysUtils, Classes, Process;

type
  TPcPoint = record
    X, Y: Integer;
  end;

  TPcQuad = record
    Pts: array[0..7] of Double;
  end;

  TPcCorrectionSettings = record
    Mode: Integer;
    ManualAngle: Double;
    MarginPx: Integer;
    AutoCrop: Integer;
    TargetWidth: Integer;
    FillWhite: Integer;
    RemoveBackground: Integer;
    AutoRotate: Integer;
    DeskewEnabled: Integer;
  end;

  TPcDewarpSettings = record
    Strength: Double;
    AutoCrop: Integer;
    MarginPx: Integer;
    FillWhite: Integer;
  end;

  TPcBatchOptions = record
    InputPath: PAnsiChar;
    OutputDir: PAnsiChar;
    FilePrefix: PAnsiChar;
    Settings: TPcCorrectionSettings;
    EnableDewarp: Integer;
    MergeToPdf: Integer;
    ThreadCount: Integer;
  end;

  TPcProgressCallback = procedure(AUser: Pointer; APageIndex, APageCount: Integer;
    AFileName: PAnsiChar); cdecl;

  TPcStampOptions = record
    ImagePath: PAnsiChar;
    SizeMM: Double;
    RotationDeg: Double;
    OpacityPct: Integer;
    WhiteTransparent: Integer;
    RandomJitter: Integer;
    PageMode: Integer;
    CenterX: Double;
    CenterY: Double;
    PageRange: PAnsiChar;
    RideMode: Integer;
    RideEdge: Integer;
    RidePosPct: Integer;
    MaxSplits: Integer;
    SignDateEnabled: Integer;
    SignDateText: PAnsiChar;
  end;

const
  LibName = 'pagecore.dll';

function pc_version: PAnsiChar; cdecl; external LibName;
function pc_init: Integer; cdecl; external LibName;
procedure pc_free(AP: Pointer); cdecl; external LibName;
function pc_image_load_file(APath: PAnsiChar; out AImg: Pointer; out AErr: PAnsiChar): Integer; cdecl; external LibName;
function pc_image_info(AImg: Pointer; out AW, AH, AFormat: Integer): Integer; cdecl; external LibName;
procedure pc_image_free(AImg: Pointer); cdecl; external LibName;
function pc_doc_load(APath, APassword: PAnsiChar; out ADoc: Pointer; out ANeedPassword: Integer; out AErr: PAnsiChar): Integer; cdecl; external LibName;
function pc_doc_page_count(ADoc: Pointer): Integer; cdecl; external LibName;
function pc_doc_get_page(ADoc: Pointer; AIndex: Integer; out AImg: Pointer): Integer; cdecl; external LibName;
procedure pc_doc_free(ADoc: Pointer); cdecl; external LibName;
function pc_correct_image(AImg: Pointer; APQuad: Pointer; ASettings: Pointer;
  out AOut: Pointer; out AOutQuad: TPcQuad; out AAngleDeg: Double; out AErr: PAnsiChar): Integer; cdecl; external LibName;
function pc_dewarp_estimate(AImg: Pointer; out AModel: Pointer; out AErr: PAnsiChar): Integer; cdecl; external LibName;
function pc_dewarp_apply(AImg, AModel: Pointer; ASettings: Pointer; out AOut: Pointer; out AErr: PAnsiChar): Integer; cdecl; external LibName;
procedure pc_dewarp_free(AModel: Pointer); cdecl; external LibName;
function pc_export_image(AImg: Pointer; AOutPath: PAnsiChar; out AErr: PAnsiChar): Integer; cdecl; external LibName;
function pc_batch_run(AOptions: Pointer; ACallback: TPcProgressCallback; AUser: Pointer; out AErr: PAnsiChar): Integer; cdecl; external LibName;
function pc_ocr_find(out AExe, ATessData: PAnsiChar; out AErr: PAnsiChar): Integer; cdecl; external LibName;
procedure pc_ocr_set_search_dir(ADir: PAnsiChar); cdecl; external LibName;
function pc_ocr_image(AImg: Pointer; APsm: PAnsiChar; out AJson: PAnsiChar; out AErr: PAnsiChar): Integer; cdecl; external LibName;
function pc_ocr_analyze(AText: PAnsiChar; out AJson: PAnsiChar): Integer; cdecl; external LibName;
function pc_table_export(AOcrJson: PAnsiChar; AOutPath, ATitle: PAnsiChar; AFormat: Integer; out AErr: PAnsiChar): Integer; cdecl; external LibName;
function pc_archive_categories(ARoot: PAnsiChar; out AJson: PAnsiChar; out AErr: PAnsiChar): Integer; cdecl; external LibName;
function pc_archive_suggest(ARoot, ANameOrPath: PAnsiChar; out ACategory: PAnsiChar; out AErr: PAnsiChar): Integer; cdecl; external LibName;
function pc_archive_list(ARoot: PAnsiChar; out AJson: PAnsiChar; out AErr: PAnsiChar): Integer; cdecl; external LibName;
function pc_archive_add(ARoot, ATitle, ACategory, ASourceName: PAnsiChar; AImgs: PPointer; ACount: Integer; out AJson: PAnsiChar; out AErr: PAnsiChar): Integer; cdecl; external LibName;
function pc_archive_delete(ARoot, AId: PAnsiChar; out AErr: PAnsiChar): Integer; cdecl; external LibName;
function pc_archive_move(ARoot, AId, ANewCategory: PAnsiChar; out AJson: PAnsiChar; out AErr: PAnsiChar): Integer; cdecl; external LibName;
function pc_make_thumbnail(AImg: Pointer; AMaxW, AMaxH: Integer; out AOut: Pointer; out AErr: PAnsiChar): Integer; cdecl; external LibName;
procedure pc_stamp_default_options(AKind: Integer; out AOpts: TPcStampOptions); cdecl; external LibName;
function pc_stamp_load_master(AImagePath: PAnsiChar; AWhiteTransparent: Integer; out AMaster: Pointer; out AErr: PAnsiChar): Integer; cdecl; external LibName;
procedure pc_stamp_free_master(AMaster: Pointer); cdecl; external LibName;
function pc_stamp_page_has(APageIndex, APageTotal: Integer; AOpts: Pointer): Integer; cdecl; external LibName;
function pc_stamp_render_page(AImg: Pointer; APageIndex, APageTotal: Integer; AMaster: Pointer; AOpts: Pointer; out AOut: Pointer; out AErr: PAnsiChar): Integer; cdecl; external LibName;
function pc_text_render_available: Integer; cdecl; external LibName;
function pc_text_mark(AImg: Pointer; AText: PAnsiChar; AFontSize, APosIdx, AColorIdx: Integer; out AOut: Pointer; out AErr: PAnsiChar): Integer; cdecl; external LibName;
function pc_text_mark_at(AImg: Pointer; AText: PAnsiChar; AFontSize, AAnchorX, AAnchorY, AColorIdx: Integer; out AOut: Pointer; out AErr: PAnsiChar): Integer; cdecl; external LibName;
function pc_seal_mark(AImg: Pointer; AOrgName, ASealText: PAnsiChar; ARadiusPct, APosIdx: Integer; out AOut: Pointer; out AErr: PAnsiChar): Integer; cdecl; external LibName;
function pc_text_seal_png(AOrgName, ASealText, AOutFile: PAnsiChar; out AErr: PAnsiChar): Integer; cdecl; external LibName;
function pc_stamp_compose_date(AMaster: Pointer; ADateText: PAnsiChar; out AOutMaster: Pointer; out AErr: PAnsiChar): Integer; cdecl; external LibName;
function pc_invoice_build_pdf(AFiles: PPAnsiChar; AFileCount, AMode, APerPage: Integer; AOutPdf: PAnsiChar; out AErr: PAnsiChar): Integer; cdecl; external LibName;
function pc_mark_line(AImg: Pointer; AX1, AY1, AX2, AY2, ALineWidth, AColorIdx, AArrow: Integer; out AOut: Pointer; out AErr: PAnsiChar): Integer; cdecl; external LibName;
function pc_mark_rect(AImg: Pointer; AX1, AY1, AX2, AY2, ALineWidth, AColorIdx: Integer; out AOut: Pointer; out AErr: PAnsiChar): Integer; cdecl; external LibName;
function pc_mark_ellipse(AImg: Pointer; AX1, AY1, AX2, AY2, ALineWidth, AColorIdx: Integer; out AOut: Pointer; out AErr: PAnsiChar): Integer; cdecl; external LibName;
function pc_mark_freehand(AImg: Pointer; APoints: Pointer; APointCount, ALineWidth, AColorIdx: Integer; out AOut: Pointer; out AErr: PAnsiChar): Integer; cdecl; external LibName;
function pc_sponsor_qr(out AImg: Pointer; out AErr: PAnsiChar): Integer; cdecl; external LibName;

function PStr(P: PAnsiChar): string;
begin
  if P = nil then
    Result := ''
  else
    Result := P;
end;

procedure Dump(const AName, AText: string);
var
  FS: TFileStream;
begin
  FS := TFileStream.Create(AName, fmCreate);
  try
    if Length(AText) > 0 then
      FS.WriteBuffer(AText[1], Length(AText));
  finally
    FS.Free;
  end;
end;

function ExtractId(const AJson: string): string;
var
  P, Q: Integer;
begin
  Result := '';
  P := Pos('"id"', AJson);
  if P = 0 then
    Exit;
  P := Pos(':', AJson, P);
  if P = 0 then
    Exit;
  P := Pos('"', AJson, P);
  if P = 0 then
    Exit;
  Q := Pos('"', AJson, P + 1);
  if Q = 0 then
    Exit;
  Result := Copy(AJson, P + 1, Q - P - 1);
end;

var
  BaseDir, Pdf, OutDir: string;

procedure Fail(const AStep, AErr: PAnsiChar);
begin
  WriteLn('FAIL [', AStep, ']: ', AErr);
  Halt(1);
end;

procedure Callback(AUser: Pointer; APageIndex, APageCount: Integer; AFileName: PAnsiChar); cdecl;
begin
  WriteLn(Format('  progress %d/%d %s', [APageIndex, APageCount, AFileName]));
end;

var
  Doc, Img, Img2, Img3, Model: Pointer;
  NeedPwd: Integer;
  Err: PAnsiChar;
  W, H, Fmt, Count: Integer;
  Quad: TPcQuad;
  Angle: Double;
  S: TPcCorrectionSettings;
  DW: TPcDewarpSettings;
  Opt: TPcBatchOptions;
  T0: QWord;
  Path, JsonStr, EntryJson, Id, ArchRoot, DummyOut, Arg, StampPath: string;
  JsonPtr, CatPtr, Thumb, StampMaster, StampImg, Mk, DateMaster: Pointer;
  SO: TPcStampOptions;
  ExeP, TdP: PAnsiChar;
  Arr: array[0..1] of Pointer;
  InvFileArr: array[0..1] of PAnsiChar;
  InvPdf: string;
  Pts: array[0..4] of TPcPoint;
  PtImg: Pointer;
begin
  BaseDir := ExtractFileDir(ParamStr(0));
  Pdf := ExpandFileName(ExtractFileDir(ParamStr(0)) + '\..\..\desktop\sample_pages.pdf');
  OutDir := ExtractFileDir(ParamStr(0)) + '\out';
  ForceDirectories(OutDir);
  DeleteFile(OutDir + '\page1.png');
  DeleteFile(OutDir + '\page1_corrected.png');
  DeleteFile(OutDir + '\page1_dewarped.png');

  WriteLn('version=', pc_version);
  if pc_init = 0 then Halt(2);

  T0 := GetTickCount64;
  if pc_doc_load(PAnsiChar(AnsiString(Pdf)), '', Doc, NeedPwd, Err) = 0 then
    Fail('pc_doc_load', Err);
  Count := pc_doc_page_count(Doc);
  WriteLn(Format('pdf pages=%d load=%d ms', [Count, GetTickCount64 - T0]));
  if Count <= 0 then Halt(3);

  if pc_doc_get_page(Doc, 0, Img) = 0 then Halt(4);
  pc_image_info(Img, W, H, Fmt);
  WriteLn(Format('page0 %dx%d', [W, H]));
  Path := OutDir + '\page1.png';
  T0 := GetTickCount64;
  if pc_export_image(Img, PAnsiChar(AnsiString(Path)), Err) = 0 then Fail('export raw', Err);
  WriteLn(Format('raw export=%d ms', [GetTickCount64 - T0]));

  FillChar(S, SizeOf(S), 0);
  S.Mode := 0;
  S.FillWhite := 1;
  S.RemoveBackground := 1;
  S.AutoRotate := 1;
  S.DeskewEnabled := 1;
  T0 := GetTickCount64;
  if pc_correct_image(Img, nil, @S, Img2, Quad, Angle, Err) = 0 then Fail('pc_correct_image', Err);
  pc_image_info(Img2, W, H, Fmt);
  WriteLn(Format('corrected %dx%d angle=%.2f in %d ms', [W, H, Angle, GetTickCount64 - T0]));
  Path := OutDir + '\page1_corrected.png';
  if pc_export_image(Img2, PAnsiChar(AnsiString(Path)), Err) = 0 then Fail('export corrected', Err);

  T0 := GetTickCount64;
  if pc_dewarp_estimate(Img2, Model, Err) <> 0 then
  begin
    DW.Strength := 1.0;
    DW.AutoCrop := 0;
    DW.MarginPx := 8;
    DW.FillWhite := 1;
    if pc_dewarp_apply(Img2, Model, @DW, Img3, Err) = 0 then Fail('pc_dewarp_apply', Err);
    pc_image_info(Img3, W, H, Fmt);
    WriteLn(Format('dewarped %dx%d in %d ms', [W, H, GetTickCount64 - T0]));
    Path := OutDir + '\page1_dewarped.png';
    if pc_export_image(Img3, PAnsiChar(AnsiString(Path)), Err) = 0 then Fail('export dewarped', Err);
    pc_image_free(Img3);
    pc_dewarp_free(Model);
  end
  else
    WriteLn('dewarp: no curvature detected (', Err, '), skipped');

  { OCR + 表格导出 }
  if ParamCount >= 1 then
  begin
    Arg := UTF8Encode(ParamStr(1));
    pc_ocr_set_search_dir(PAnsiChar(Arg));
  end;
  ExeP := nil;
  TdP := nil;
  Err := nil;
  if pc_ocr_find(ExeP, TdP, Err) = 0 then
    WriteLn('ocr engine not found: ', PStr(Err))
  else
  begin
    WriteLn('ocr engine: ', PStr(ExeP), ' | tessdata: ', PStr(TdP));
    pc_free(ExeP);
    pc_free(TdP);
  end;
  JsonPtr := nil;
  Err := nil;
  T0 := GetTickCount64;
  if pc_ocr_image(Img2, nil, JsonPtr, Err) = 0 then
    WriteLn('ocr failed: ', PStr(Err))
  else
  begin
    JsonStr := PStr(JsonPtr);
    Dump(OutDir + '\ocr.json', JsonStr);
    WriteLn(Format('ocr ok in %d ms, json %d bytes', [GetTickCount64 - T0, Length(JsonStr)]));
    pc_free(JsonPtr);
  end;

  { 表格导出（用固定 JSON 验证 xlsx / docx 生成，避免样本页无可识别文字） }
  JsonStr := '{"ok":true,"text":"sample","analysis":{},"table":{"colCount":3,' +
    '"rows":[["Name","Amount","Date"],["Zhang San","100.00","2026-01-01"],' +
    '["Li Si","250.50","2026-02-14"]]}}';
  Path := OutDir + '\ocr_table.xlsx';
  if pc_table_export(PAnsiChar(AnsiString(JsonStr)), PAnsiChar(AnsiString(Path)), 'OCR Table', 0, Err) = 0 then
    WriteLn('xlsx failed: ', PStr(Err))
  else
    WriteLn('xlsx ok: ', Path);
  Path := OutDir + '\ocr_table.docx';
  if pc_table_export(PAnsiChar(AnsiString(JsonStr)), PAnsiChar(AnsiString(Path)), 'OCR Table', 1, Err) = 0 then
    WriteLn('docx failed: ', PStr(Err))
  else
    WriteLn('docx ok: ', Path);

  { 归档 }
  ArchRoot := OutDir + '\arch';
  if DirectoryExists(ArchRoot) then
    RunCommand('cmd', ['/c', 'rmdir', '/s', '/q', '"' + ArchRoot + '"'], DummyOut);
  Arr[0] := Img2;
  JsonPtr := nil;
  Err := nil;
  if pc_archive_add(PAnsiChar(AnsiString(ArchRoot)), '测试合同', '合同', 'sample.pdf',
     @Arr[0], 1, JsonPtr, Err) = 0 then
    WriteLn('archive_add failed: ', PStr(Err))
  else
  begin
    EntryJson := PStr(JsonPtr);
    WriteLn('archive_add ok: ', EntryJson);
    pc_free(JsonPtr);
    JsonPtr := nil;
    if pc_archive_categories(PAnsiChar(AnsiString(ArchRoot)), JsonPtr, Err) = 0 then
      WriteLn('categories failed: ', PStr(Err))
    else
    begin
      WriteLn('categories: ', PStr(JsonPtr));
      pc_free(JsonPtr);
    end;
    JsonPtr := nil;
    if pc_archive_suggest(PAnsiChar(AnsiString(ArchRoot)), PAnsiChar(AnsiString('2026年租赁合同.pdf')), CatPtr, Err) = 0 then
      WriteLn('suggest failed: ', PStr(Err))
    else
    begin
      WriteLn('suggest: ', PStr(CatPtr));
      pc_free(CatPtr);
    end;
    JsonPtr := nil;
    if pc_archive_list(PAnsiChar(AnsiString(ArchRoot)), JsonPtr, Err) = 0 then
      WriteLn('list failed: ', PStr(Err))
    else
    begin
      WriteLn('list: ', PStr(JsonPtr));
      pc_free(JsonPtr);
    end;
    // 从条目 JSON 里取 id 再移动/删除
    Id := ExtractId(EntryJson);
    JsonPtr := nil;
    if pc_archive_move(PAnsiChar(AnsiString(ArchRoot)), PAnsiChar(AnsiString(Id)),
       PAnsiChar(AnsiString('发票')), JsonPtr, Err) = 0 then
      WriteLn('move failed: ', PStr(Err))
    else
    begin
      WriteLn('move ok: ', PStr(JsonPtr));
      pc_free(JsonPtr);
    end;
    if pc_archive_delete(PAnsiChar(AnsiString(ArchRoot)), PAnsiChar(AnsiString(Id)), Err) = 0 then
      WriteLn('delete failed: ', PStr(Err))
    else
      WriteLn('delete ok');
  end;

  { 缩略图 }
  if pc_make_thumbnail(Img2, 320, 400, Thumb, Err) = 0 then
    WriteLn('thumbnail failed: ', PStr(Err))
  else
  begin
    Path := OutDir + '\thumb.png';
    pc_export_image(Thumb, PAnsiChar(AnsiString(Path)), Err);
    pc_image_info(Thumb, W, H, Fmt);
    WriteLn(Format('thumbnail %dx%d', [W, H]));
    pc_image_free(Thumb);
  end;

  { 印章叠加（用 sponsor_qr.png 作印章母版验证 href 链路） }
  StampPath := ExtractFilePath(Pdf) + 'sponsor_qr.png';
  pc_stamp_default_options(0, SO);
  WriteLn(Format('stamp defaults: size=%.1f rot=%.1f opacity=%d pageMode=%d',
    [SO.SizeMM, SO.RotationDeg, SO.OpacityPct, SO.PageMode]));
  SO.SizeMM := 35;
  SO.OpacityPct := 85;
  SO.PageMode := 1;
  SO.CenterX := 0.5;
  SO.CenterY := 0.3;
  StampMaster := nil;
  Err := nil;
  if pc_stamp_load_master(PAnsiChar(AnsiString(StampPath)), 1, StampMaster, Err) = 0 then
    WriteLn('stamp load failed: ', PStr(Err))
  else
  begin
    WriteLn('stamp master ok, page_has=', pc_stamp_page_has(0, 1, @SO));
    StampImg := nil;
    if pc_stamp_render_page(Img2, 0, 1, StampMaster, @SO, StampImg, Err) = 0 then
      WriteLn('stamp render failed: ', PStr(Err))
    else if StampImg = nil then
      WriteLn('stamp render: page skipped')
    else
    begin
      Path := OutDir + '\page1_stamped.png';
      if pc_export_image(StampImg, PAnsiChar(AnsiString(Path)), Err) = 0 then
        WriteLn('stamped export failed: ', PStr(Err))
      else
        WriteLn('stamp render ok: ', Path);
      pc_image_free(StampImg);
    end;
    pc_stamp_free_master(StampMaster);
  end;

  { 批注 / 文字印章 / 签字日期 }
  WriteLn('text_render_available=', pc_text_render_available);
  Mk := nil;
  Err := nil;
  if pc_text_mark(Img2, PAnsiChar(AnsiString('审核通过 2026-01-01')), 28, 0, 1, Mk, Err) = 0 then
    WriteLn('text_mark failed: ', PStr(Err))
  else
  begin
    Path := OutDir + '\page1_textmark.png';
    if pc_export_image(Mk, PAnsiChar(AnsiString(Path)), Err) = 0 then
      WriteLn('text_mark export failed: ', PStr(Err))
    else
      WriteLn('text_mark ok: ', Path);
    pc_image_free(Mk);
  end;
  Mk := nil;
  Err := nil;
  if pc_text_mark_at(Img2, PAnsiChar(AnsiString('签字确认')), 32, 100, 100, 2, Mk, Err) = 0 then
    WriteLn('text_mark_at failed: ', PStr(Err))
  else
  begin
    Path := OutDir + '\page1_textmark_at.png';
    if pc_export_image(Mk, PAnsiChar(AnsiString(Path)), Err) = 0 then
      WriteLn('text_mark_at export failed: ', PStr(Err))
    else
      WriteLn('text_mark_at ok: ', Path);
    pc_image_free(Mk);
  end;
  Mk := nil;
  Err := nil;
  if pc_seal_mark(Img2, PAnsiChar(AnsiString('竹子科技有限公司')),
     PAnsiChar(AnsiString('合同专用章')), 20, 0, Mk, Err) = 0 then
    WriteLn('seal_mark failed: ', PStr(Err))
  else
  begin
    Path := OutDir + '\page1_sealmark.png';
    if pc_export_image(Mk, PAnsiChar(AnsiString(Path)), Err) = 0 then
      WriteLn('seal_mark export failed: ', PStr(Err))
    else
      WriteLn('seal_mark ok: ', Path);
    pc_image_free(Mk);
  end;
  Path := OutDir + '\textseal.png';
  Err := nil;
  if pc_text_seal_png(PAnsiChar(AnsiString('竹子科技有限公司')),
     PAnsiChar(AnsiString('合同专用章')), PAnsiChar(AnsiString(Path)), Err) = 0 then
    WriteLn('text_seal_png failed: ', PStr(Err))
  else
    WriteLn('text_seal_png ok: ', Path);

  { 签字日期合成：重新加载母版，合成日期后盖章导出 }
  StampMaster := nil;
  Err := nil;
  if pc_stamp_load_master(PAnsiChar(AnsiString(StampPath)), 1, StampMaster, Err) = 0 then
    WriteLn('stamp reload failed: ', PStr(Err))
  else
  begin
    DateMaster := nil;
    Err := nil;
    if pc_stamp_compose_date(StampMaster, PAnsiChar(AnsiString('2026年1月1日')),
       DateMaster, Err) = 0 then
      WriteLn('compose_date failed: ', PStr(Err))
    else
    begin
      SO.SizeMM := 55;
      SO.CenterX := 0.4;
      SO.CenterY := 0.5;
      StampImg := nil;
      Err := nil;
      if pc_stamp_render_page(Img2, 0, 1, DateMaster, @SO, StampImg, Err) = 0 then
        WriteLn('compose_date render failed: ', PStr(Err))
      else if StampImg <> nil then
      begin
        Path := OutDir + '\page1_signed_date.png';
        if pc_export_image(StampImg, PAnsiChar(AnsiString(Path)), Err) = 0 then
          WriteLn('compose_date export failed: ', PStr(Err))
        else
          WriteLn('compose_date ok: ', Path);
        pc_image_free(StampImg);
      end;
      pc_stamp_free_master(DateMaster);
    end;
    pc_stamp_free_master(StampMaster);
  end;

  { 图形/划线标注：直线(箭头) + 矩形 + 椭圆 + 自由线 链式叠加 }
  Mk := nil;
  PtImg := nil;
  Err := nil;
  if pc_mark_line(Img2, 80, 140, 360, 190, 5, 1, 1, Mk, Err) = 0 then
    WriteLn('mark_line failed: ', PStr(Err))
  else if pc_mark_rect(Mk, 100, 220, 330, 340, 4, 2, PtImg, Err) = 0 then
  begin
    WriteLn('mark_rect failed: ', PStr(Err));
    pc_image_free(Mk);
  end
  else
  begin
    pc_image_free(Mk);
    Mk := PtImg;
    PtImg := nil;
    if pc_mark_ellipse(Mk, 380, 220, 560, 360, 5, 3, PtImg, Err) = 0 then
    begin
      WriteLn('mark_ellipse failed: ', PStr(Err));
      pc_image_free(Mk);
    end
    else
    begin
      pc_image_free(Mk);
      Mk := PtImg;
      PtImg := nil;
      Pts[0].X := 120; Pts[0].Y := 520;
      Pts[1].X := 190; Pts[1].Y := 480;
      Pts[2].X := 260; Pts[2].Y := 540;
      Pts[3].X := 330; Pts[3].Y := 470;
      Pts[4].X := 420; Pts[4].Y := 520;
      if pc_mark_freehand(Mk, @Pts[0], 5, 4, 4, PtImg, Err) = 0 then
      begin
        WriteLn('mark_freehand failed: ', PStr(Err));
        pc_image_free(Mk);
      end
      else
      begin
        pc_image_free(Mk);
        Mk := PtImg;
        PtImg := nil;
        Path := OutDir + '\page1_marks.png';
        if pc_export_image(Mk, PAnsiChar(AnsiString(Path)), Err) = 0 then
          WriteLn('marks export failed: ', PStr(Err))
        else
          WriteLn('marks ok: ', Path);
        pc_image_free(Mk);
      end;
    end;
  end;

  { 内置赞助二维码 }
  Mk := nil;
  Err := nil;
  if pc_sponsor_qr(Mk, Err) = 0 then
    WriteLn('sponsor_qr failed: ', PStr(Err))
  else
  begin
    Path := OutDir + '\sponsor_qr.png';
    if pc_export_image(Mk, PAnsiChar(AnsiString(Path)), Err) = 0 then
      WriteLn('sponsor_qr export failed: ', PStr(Err))
    else
      WriteLn('sponsor_qr ok: ', Path);
    pc_image_free(Mk);
  end;

  { 发票合版 PDF }
  InvPdf := OutDir + '\invoice_test.pdf';
  if FileExists(InvPdf) then DeleteFile(InvPdf);
  InvFileArr[0] := PAnsiChar(AnsiString(Pdf));
  InvFileArr[1] := PAnsiChar(AnsiString(Pdf));
  Err := nil;
  T0 := GetTickCount64;
  if pc_invoice_build_pdf(@InvFileArr[0], 1, 0, 1, PAnsiChar(AnsiString(InvPdf)), Err) = 0 then
    WriteLn('invoice_build_pdf failed: ', PStr(Err))
  else
    WriteLn(Format('invoice_build_pdf(single,1 file) ok in %d ms: %s',
      [GetTickCount64 - T0, InvPdf]));
  InvPdf := OutDir + '\invoice_pair.pdf';
  if FileExists(InvPdf) then DeleteFile(InvPdf);
  Err := nil;
  T0 := GetTickCount64;
  if pc_invoice_build_pdf(@InvFileArr[0], 2, 2, 1, PAnsiChar(AnsiString(InvPdf)), Err) = 0 then
    WriteLn('invoice_build_pdf pair failed: ', PStr(Err))
  else
    WriteLn(Format('invoice_build_pdf(pairTwo,2 files) ok in %d ms: %s',
      [GetTickCount64 - T0, InvPdf]));

  pc_image_free(Img2);
  pc_image_free(Img);
  pc_doc_free(Doc);

  Opt.InputPath := PAnsiChar(AnsiString(Pdf));
  Opt.OutputDir := PAnsiChar(AnsiString(OutDir + '\batch'));
  Opt.FilePrefix := 'pg_';
  Opt.Settings := S;
  Opt.EnableDewarp := 1;
  Opt.MergeToPdf := 1;
  Opt.ThreadCount := 2;
  T0 := GetTickCount64;
  if pc_batch_run(@Opt, @Callback, nil, Err) = 0 then Fail('pc_batch_run', Err);
  WriteLn(Format('batch ok in %d ms', [GetTickCount64 - T0]));

  WriteLn('DONE');
end.
