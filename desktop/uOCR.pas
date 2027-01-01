unit uOCR;

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, fpimage;

type
  TOcrWord = record
    Text: string;
    Left, Top, Width, Height: Integer;
    Conf: Double;
    LineKey: Integer;
  end;
  TOcrWordArray = array of TOcrWord;

  TOcrResult = record
    Ok: Boolean;
    Error: string;
    Text: string;
    Words: TOcrWordArray;
  end;

  TOcrAnalysis = record
    DocType: string;      // 合同 / 发票 / 证明 / 证件 / 其他
    Category: string;     // 归档分类
    ContractNo: string;   // 识别到的合同号/编号
    Title: string;        // 建议标题（合同号优先）
    Summary: string;
  end;

  TSimpleTable = record
    Rows: array of array of string;
    ColCount: Integer;
  end;

{ 查找可用的 tesseract（程序目录 / 本机安装目录 / PATH） }
function FindTesseract(out AExe, ATessData: string): Boolean;

{ 在指定基准目录下查找 tesseract：先 <目录>\tesseract[.exe]，再 <目录>\tesseract\tesseract[.exe]，
  然后系统常见安装目录与 PATH；空串等价于程序所在目录 }
function FindTesseractIn(const ABaseDir: string; out AExe, ATessData: string): Boolean;

{ 设置共享库宿主指定的查找基准目录（空串恢复默认 = 程序所在目录） }
procedure SetTesseractSearchDir(const ADir: string);

{ 对页面图像执行 OCR（chi_sim+eng，TSV 输出，带词坐标） }
function OcrImage(AImage: TFPCustomImage; out ARes: TOcrResult): Boolean;

{ 指定版面模式（psm）执行单次 OCR，便于诊断/扩展 }
function OcrImagePsm(AImage: TFPCustomImage; const APsm: string;
  out ARes: TOcrResult): Boolean;
function ScoreOcrResult(const ARes: TOcrResult): Int64;

{ 根据 OCR 文本判定文档类型、提取合同号 }
function AnalyzeOcrText(const AText: string): TOcrAnalysis;

{ 按词坐标还原表格（同行按纵向位置分组，宽间距拆列） }
function BuildTable(const AWords: TOcrWordArray): TSimpleTable;

{ 导出表格为真正的 .xlsx / .docx }
function ExportTableXlsx(const ATable: TSimpleTable; const AFileName,
  ATitle: string; out AError: string): Boolean;
function ExportTableDocx(const ATable: TSimpleTable; const AFileName,
  ATitle: string; out AError: string): Boolean;

function TableCellCount(const ATable: TSimpleTable): Integer;

implementation

uses
  Math, StrUtils, Process, uExporter, zipper;

{ ---------- 文本工具 ---------- }

function StripSpaces(const S: string): string;
begin
  Result := StringReplace(S, ' ', '', [rfReplaceAll]);
  Result := StringReplace(Result, #9, '', [rfReplaceAll]);
  Result := StringReplace(Result, #13, '', [rfReplaceAll]);
  Result := StringReplace(Result, #10, '', [rfReplaceAll]);
  Result := StringReplace(Result, #$E3#$80#$80, '', [rfReplaceAll]); { 全角空格 }
end;

function IsAsciiAlphaNum(C: Char): Boolean;
begin
  Result := (C in ['A'..'Z', 'a'..'z', '0'..'9']);
end;

function LastCharIsAscii(const S: string): Boolean;
begin
  Result := (S <> '') and IsAsciiAlphaNum(S[Length(S)]);
end;

function FirstCharIsAscii(const S: string): Boolean;
begin
  Result := (S <> '') and IsAsciiAlphaNum(S[1]);
end;

function JoinOcrWords(const A, B: string): string;
begin
  if A = '' then Exit(B);
  if B = '' then Exit(A);
  if LastCharIsAscii(A) and FirstCharIsAscii(B) then
    Result := A + ' ' + B
  else
    Result := A + B;
end;

function SplitFields(const S: string; Sep: Char): TStringArray;
var
  I, Start, N: Integer;
begin
  SetLength(Result, 16);
  N := 0;
  Start := 1;
  for I := 1 to Length(S) + 1 do
    if (I > Length(S)) or (S[I] = Sep) then
    begin
      if N >= Length(Result) then SetLength(Result, N + 16);
      Result[N] := Copy(S, Start, I - Start);
      Inc(N);
      Start := I + 1;
    end;
  SetLength(Result, N);
end;

function XmlEscape(const S: string): string;
begin
  Result := StringReplace(S, '&', '&amp;', [rfReplaceAll]);
  Result := StringReplace(Result, '<', '&lt;', [rfReplaceAll]);
  Result := StringReplace(Result, '>', '&gt;', [rfReplaceAll]);
  Result := StringReplace(Result, '"', '&quot;', [rfReplaceAll]);
  Result := StringReplace(Result, '''', '&apos;', [rfReplaceAll]);
end;

{ ---------- 查找 / 调用 Tesseract ---------- }

var
  FTesseractSearchDir: string = '';

function TesseractExeName: string;
begin
  {$IFDEF WINDOWS}
  Result := 'tesseract.exe';
  {$ELSE}
  Result := 'tesseract';
  {$ENDIF}
end;

function FindTesseractIn(const ABaseDir: string; out AExe, ATessData: string): Boolean;
var
  Base, Env, Name, PathSep: string;
  I: Integer;
  function CheckExe(const P: string): Boolean;
  var
    Dir, Td: string;
  begin
    Result := False;
    if (P = '') or not FileExists(P) then Exit;
    AExe := P;
    Dir := IncludeTrailingPathDelimiter(ExtractFilePath(P));
    Td := Dir + 'tessdata';
    { 若程序目录下没有 tessdata，则让 tesseract 使用自身目录里的默认 tessdata }
    if DirectoryExists(Td) then
      ATessData := Td
    else
      ATessData := '';
    Result := True;
  end;
begin
  Result := False;
  AExe := '';
  ATessData := '';
  Name := TesseractExeName;
  Base := Trim(ABaseDir);
  if Base = '' then
    Base := ExtractFilePath(ParamStr(0));
  Base := IncludeTrailingPathDelimiter(Base);
  if CheckExe(Base + Name) then Exit(True);
  if CheckExe(Base + 'tesseract' + PathDelim + Name) then Exit(True);
  {$IFDEF WINDOWS}
  if CheckExe('C:\Program Files\Tesseract-OCR\' + Name) then Exit(True);
  if CheckExe('C:\Program Files (x86)\Tesseract-OCR\' + Name) then Exit(True);
  if CheckExe('D:\Program Files\Tesseract-OCR\' + Name) then Exit(True);
  PathSep := ';';
  {$ELSE}
  if CheckExe('/usr/bin/' + Name) then Exit(True);
  if CheckExe('/usr/local/bin/' + Name) then Exit(True);
  PathSep := ':';
  {$ENDIF}
  { 在 PATH 中查找 }
  Env := GetEnvironmentVariable('PATH');
  while Env <> '' do
  begin
    I := Pos(PathSep, Env);
    if I > 0 then
    begin
      if CheckExe(IncludeTrailingPathDelimiter(Trim(Copy(Env, 1, I - 1))) + Name) then Exit(True);
      Env := Copy(Env, I + 1, MaxInt);
    end
    else
    begin
      if CheckExe(IncludeTrailingPathDelimiter(Trim(Env)) + Name) then Exit(True);
      Env := '';
    end;
  end;
  Result := False;
end;

function FindTesseract(out AExe, ATessData: string): Boolean;
begin
  Result := FindTesseractIn(FTesseractSearchDir, AExe, ATessData);
end;

procedure SetTesseractSearchDir(const ADir: string);
begin
  FTesseractSearchDir := Trim(ADir);
end;

function RunTesseract(const AExe, ATessData, AImagePath, AOutBase, APsm: string;
  out AError: string): Boolean;
var
  Proc: TProcess;
  Params: TStringList;
  I: Integer;
begin
  Result := False;
  AError := '';
  Proc := TProcess.Create(nil);
  Params := TStringList.Create;
  try
    try
      Proc.Executable := AExe;
      Params.Add(AImagePath);
      Params.Add(AOutBase);
      Params.Add('-l');
      Params.Add('chi_sim+eng');
      Params.Add('--psm');
      Params.Add(APsm);
      if ATessData <> '' then
      begin
        Params.Add('--tessdata-dir');
        Params.Add(ATessData);
      end;
      Params.Add('tsv');
      for I := 0 to Params.Count - 1 do
        Proc.Parameters.Add(Params[I]);
      Proc.Options := [poWaitOnExit, poNoConsole];
      Proc.Execute;
      if Proc.ExitCode <> 0 then
      begin
        AError := 'tesseract 退出码 ' + IntToStr(Proc.ExitCode) +
          '（请确认已安装中文语言包 chi_sim）';
        Exit;
      end;
      Result := True;
    except
      on E: Exception do
        AError := '无法启动 OCR 引擎：' + E.Message;
    end;
  finally
    Params.Free;
    Proc.Free;
  end;
end;

function ReadWholeFileUtf8(const AFileName: string): string;
var
  FS: TFileStream;
begin
  Result := '';
  if not FileExists(AFileName) then Exit;
  FS := TFileStream.Create(AFileName, fmOpenRead or fmShareDenyNone);
  try
    SetLength(Result, FS.Size);
    if FS.Size > 0 then FS.ReadBuffer(Result[1], FS.Size);
  finally
    FS.Free;
  end;
end;

function IsNoiseToken(const S: string): Boolean;
var
  I: Integer;
begin
  Result := True;
  for I := 1 to Length(S) do
    if not (S[I] in ['|', '[', ']', '{', '}', '!', '~', '^', '`', '_', '\']) then
    begin
      Result := False;
      Exit;
    end;
end;

procedure ParseTsv(const ATsv: string; var ARes: TOcrResult);
var
  Lines: TStringList;
  F: TStringArray;
  I, Level, Block, Par, Line, Left, Top, W, H: Integer;
  Conf: Double;
  Txt: string;
  Key: Integer;
  PrevKey: Integer;
  Word: TOcrWord;
begin
  Lines := TStringList.Create;
  try
    Lines.Text := ATsv;
    PrevKey := -1;
    for I := 0 to Lines.Count - 1 do
    begin
      if Trim(Lines[I]) = '' then Continue;
      F := SplitFields(Lines[I], #9);
      if Length(F) < 12 then Continue;
      Level := StrToIntDef(F[0], 0);
      if Level <> 5 then Continue;
      Txt := Trim(F[11]);
      { 去表格竖线/方括号等版面噪声 }
      while (Txt <> '') and (Txt[1] in ['|', '[', ']']) do Delete(Txt, 1, 1);
      while (Txt <> '') and (Txt[Length(Txt)] in ['|', '[', ']']) do
        Delete(Txt, Length(Txt), 1);
      if Txt = '' then Continue;
      if IsNoiseToken(Txt) then Continue;
      Conf := StrToFloatDef(F[10], -1, DefaultFormatSettings);
      if Conf < 5 then Continue;
      Block := StrToIntDef(F[2], 0);
      Par := StrToIntDef(F[3], 0);
      Line := StrToIntDef(F[4], 0);
      Left := StrToIntDef(F[6], 0);
      Top := StrToIntDef(F[7], 0);
      W := StrToIntDef(F[8], 0);
      H := StrToIntDef(F[9], 0);
      Key := Block * 1000000 + Par * 1000 + Line;
      Word.Text := Txt;
      Word.Left := Left;
      Word.Top := Top;
      Word.Width := W;
      Word.Height := H;
      Word.Conf := Conf;
      Word.LineKey := Key;
      SetLength(ARes.Words, Length(ARes.Words) + 1);
      ARes.Words[High(ARes.Words)] := Word;
      if PrevKey = -1 then
        ARes.Text := Txt
      else if Key <> PrevKey then
        ARes.Text := ARes.Text + LineEnding + Txt
      else
        ARes.Text := JoinOcrWords(ARes.Text, Txt);
      PrevKey := Key;
    end;
  finally
    Lines.Free;
  end;
end;

function ScoreOcrResult(const ARes: TOcrResult): Int64;
var
  I: Integer;
begin
  Result := 0;
  for I := 0 to High(ARes.Words) do
    if ARes.Words[I].Conf >= 50 then
      Result := Result + Round(ARes.Words[I].Conf) * Length(ARes.Words[I].Text);
end;

function OcrImagePsm(AImage: TFPCustomImage; const APsm: string;
  out ARes: TOcrResult): Boolean;
var
  Exe, TessData, TempDir, Base, Png, Tsv, Err: string;
  Stamp: string;
begin
  ARes.Ok := False;
  ARes.Error := '';
  ARes.Text := '';
  SetLength(ARes.Words, 0);
  if AImage = nil then
  begin
    ARes.Error := '没有可识别的页面图像';
    Exit(False);
  end;
  if not FindTesseract(Exe, TessData) then
  begin
    ARes.Error := '未找到 OCR 引擎 ' + TesseractExeName + '。请安装 Tesseract-OCR（含 chi_sim 中文语言包），' +
      '或把 ' + TesseractExeName + ' 放到本程序目录。';
    Exit(False);
  end;
  TempDir := IncludeTrailingPathDelimiter(GetTempDir);
  Stamp := FormatDateTime('hhnnsszzz', Now) + '_' + IntToStr(GetProcessID) +
    '_p' + APsm;
  Base := TempDir + 'ps_ocr_' + Stamp;
  Png := Base + '.png';
  Tsv := Base + '.tsv';
  try
    if not SaveImageAsFile(AImage, Png, Err) then
    begin
      ARes.Error := '无法写临时图片：' + Err;
      Exit(False);
    end;
    if not RunTesseract(Exe, TessData, Png, Base, APsm, Err) then
    begin
      ARes.Error := Err;
      Exit(False);
    end;
    if not FileExists(Tsv) then
    begin
      ARes.Error := 'OCR 未生成结果文件（可能缺少 chi_sim 语言包）';
      Exit(False);
    end;
    ParseTsv(ReadWholeFileUtf8(Tsv), ARes);
    ARes.Ok := True;
    Result := True;
  finally
    SysUtils.DeleteFile(Png);
    SysUtils.DeleteFile(Tsv);
  end;
end;

function OcrImage(AImage: TFPCustomImage; out ARes: TOcrResult): Boolean;
var
  R6, R3: TOcrResult;
  Ok6, Ok3: Boolean;
  Score6, Score3: Int64;
begin
  ARes.Ok := False;
  ARes.Error := '';
  ARes.Text := '';
  SetLength(ARes.Words, 0);
  { 两种版面模式：psm 6（整块，适合合同/表格）与 psm 3（自动分栏，适合票据/多栏）}
  Ok6 := OcrImagePsm(AImage, '6', R6);
  Ok3 := OcrImagePsm(AImage, '3', R3);
  if Ok6 and Ok3 then
  begin
    Score6 := ScoreOcrResult(R6);
    Score3 := ScoreOcrResult(R3);
    { 得分接近时优先 psm 6（表格行还原更稳定）；psm 3 明显更高时采用 psm 3 }
    if Score6 * 10 >= Score3 * 9 then
      ARes := R6
    else
      ARes := R3;
    Result := True;
  end
  else if Ok6 then
  begin
    ARes := R6;
    Result := True;
  end
  else if Ok3 then
  begin
    ARes := R3;
    Result := True;
  end
  else
  begin
    if R6.Error <> '' then
      ARes.Error := R6.Error
    else
      ARes.Error := R3.Error;
    Result := False;
  end;
end;

{ ---------- 文档类型 / 合同号识别 ---------- }

function ExtractContractNo(const AText: string): string;
const
  Keywords: array[0..10] of string = (
    '合同编号', '合同号', '合同编码', '协议编号', '协议号', '订单号',
    '发票号码', '单据编号', '编号', 'contractno', 'no.');
var
  SpaceLess, LowText, Tail, Token: string;
  I, J, K: Integer;
  HasDigit, HasAlpha: Boolean;
  Key: string;
  function IsTokenChar(C: Char): Boolean;
  begin
    Result := C in ['A'..'Z', 'a'..'z', '0'..'9', '-', '_', '/'];
  end;
begin
  Result := '';
  SpaceLess := StripSpaces(AText);
  LowText := LowerCase(SpaceLess);
  for K := Low(Keywords) to High(Keywords) do
  begin
    Key := Keywords[K];
    I := Pos(Key, LowText);
    while I > 0 do
    begin
      Tail := Copy(SpaceLess, I + Length(Key), 48);
      { 跳过冒号、空格、横线等分隔符 }
      J := 1;
      while (J <= Length(Tail)) and not IsTokenChar(Tail[J]) do Inc(J);
      Token := '';
      HasDigit := False;
      HasAlpha := False;
      while (J <= Length(Tail)) and IsTokenChar(Tail[J]) do
      begin
        { 合同号通常为「字母+数字(+短横线后缀)」；数字后再出现字母视为下一段文字 }
        if (Tail[J] in ['A'..'Z', 'a'..'z']) and HasDigit and (Length(Token) >= 8) then
          Break;
        if Tail[J] in ['0'..'9'] then HasDigit := True;
        if Tail[J] in ['A'..'Z', 'a'..'z'] then HasAlpha := True;
        Token := Token + Tail[J];
        Inc(J);
      end;
      while (Token <> '') and (Token[Length(Token)] in ['-', '_', '/', '.', ':']) do
        SetLength(Token, Length(Token) - 1);
      HasDigit := False;
      HasAlpha := False;
      for J := 1 to Length(Token) do
      begin
        if Token[J] in ['0'..'9'] then HasDigit := True;
        if Token[J] in ['A'..'Z', 'a'..'z'] then HasAlpha := True;
      end;
      { 防止把“编号”后的普通中文/短数字误当合同号 }
      if (Length(Token) >= 4) and (Length(Token) <= 40) and HasDigit and
         (HasAlpha or (Length(Token) >= 6)) then
      begin
        if (Key = '编号') and (Length(Token) < 6) then
        begin
          I := Pos(Key, LowText, I + 1);
          Continue;
        end;
        Exit(Token);
      end;
      I := Pos(Key, LowText, I + 1);
    end;
  end;
  { 兜底：在全文中寻找“字母+数字”混合的编码（如 JSHT20261226、HT-2024-001） }
  I := 1;
  while I <= Length(SpaceLess) do
  begin
    if IsTokenChar(SpaceLess[I]) then
    begin
      J := I;
      while (J <= Length(SpaceLess)) and IsTokenChar(SpaceLess[J]) do Inc(J);
      Token := Copy(SpaceLess, I, J - I);
      while (Token <> '') and (Token[Length(Token)] in ['-', '_', '/', '.', ':']) do
        SetLength(Token, Length(Token) - 1);
      HasDigit := False;
      HasAlpha := False;
      for K := 1 to Length(Token) do
      begin
        if Token[K] in ['0'..'9'] then HasDigit := True;
        if Token[K] in ['A'..'Z', 'a'..'z'] then HasAlpha := True;
      end;
      if (Length(Token) >= 6) and (Length(Token) <= 24) and HasDigit and HasAlpha and
         (Pos('202', Token) > 0) then
        Exit(Token);
      I := J;
    end
    else
      Inc(I);
  end;
end;

function ScoreKeywords(const ALowText: string; const AKeys: array of string): Integer;
var
  I: Integer;
begin
  Result := 0;
  for I := Low(AKeys) to High(AKeys) do
    if Pos(AKeys[I], ALowText) > 0 then
      Inc(Result);
end;

function AnalyzeOcrText(const AText: string): TOcrAnalysis;
var
  Low: string;
  SInv, SContract, SProof, SId: Integer;
begin
  Result.DocType := '其他';
  Result.Category := '其他';
  Result.ContractNo := ExtractContractNo(AText);
  Result.Title := Result.ContractNo;
  Low := LowerCase(StripSpaces(AText));
  if Low = '' then
  begin
    Result.Summary := '未识别到文字';
    Exit;
  end;

  SInv := ScoreKeywords(Low, ['发票', '增值税', '价税合计', '纳税人识别号', '发票代码',
    '发票号码', '开票日期', '销售方', '购买方', '税率']);
  SContract := ScoreKeywords(Low, ['合同', '协议', '甲方', '乙方', '签订', '违约责任',
    '合同金额', '合同编号', '租赁', '采购', '委托', '发包', '承包']);
  SProof := ScoreKeywords(Low, ['证明', '兹证明', '特此证明', '在职', '收入证明',
    '居住', '户籍', '实习', '工作经历']);
  SId := ScoreKeywords(Low, ['身份证', '护照', '驾驶证', '营业执照', '统一社会信用代码',
    '居民身份证', '签发机关', '有效期限']);

  if (SInv >= 2) and (SInv >= SContract) then
    Result.DocType := '发票'
  else if (SContract >= 2) and (SContract >= SInv) then
    Result.DocType := '合同'
  else if (SId >= 2) and (SId >= SProof) then
    Result.DocType := '证件'
  else if SProof >= 2 then
    Result.DocType := '证明'
  else if Pos('发票', Low) > 0 then
    Result.DocType := '发票'
  else if Pos('合同', Low) > 0 then
    Result.DocType := '合同'
  else if Pos('证明', Low) > 0 then
    Result.DocType := '证明'
  else
    Result.DocType := '其他';
  Result.Category := Result.DocType;

  Result.Summary := Format('文档类型：%s　｜　合同号/编号：%s', [
    Result.DocType,
    IfThen(Result.ContractNo <> '', Result.ContractNo, '未识别到')]);
end;

{ ---------- 表格还原 ---------- }

function BuildTable(const AWords: TOcrWordArray): TSimpleTable;
var
  I, J, K, N: Integer;
  MedH, Threshold, RowTol: Integer;
  Heights, Centers, Order: array of Integer;
  CurRowCenter, SumCY, CntCY, CY, Tmp: Integer;
  Rows: array of array of Integer;
  RowCount, MaxCols, CellCount: Integer;
  Cells: array of string;
  CurCell, Val: string;
  PrevRight, Gap: Integer;
  WIdx: Integer;
  procedure AddRowCells;
  var
    L: Integer;
  begin
    if CellCount = 0 then Exit;
    SetLength(Result.Rows, Length(Result.Rows) + 1);
    SetLength(Result.Rows[High(Result.Rows)], CellCount);
    for L := 0 to CellCount - 1 do
      Result.Rows[High(Result.Rows)][L] := Cells[L];
    if CellCount > MaxCols then MaxCols := CellCount;
    CellCount := 0;
  end;
begin
  Result.ColCount := 0;
  SetLength(Result.Rows, 0);
  N := Length(AWords);
  if N = 0 then Exit;
  SetLength(Heights, N);
  SetLength(Centers, N);
  SetLength(Order, N);
  for I := 0 to N - 1 do
  begin
    Heights[I] := Max(8, AWords[I].Height);
    Centers[I] := AWords[I].Top + AWords[I].Height div 2;
    Order[I] := I;
  end;
  { 中位行高 }
  for I := 0 to N - 1 do
    for J := I + 1 to N - 1 do
      if Heights[J] < Heights[I] then
      begin
        Tmp := Heights[I];
        Heights[I] := Heights[J];
        Heights[J] := Tmp;
      end;
  MedH := Heights[N div 2];
  Threshold := Max(14, Round(MedH * 1.05));
  RowTol := Max(6, Round(MedH * 0.55));

  { 按纵向中心排序（同一行的词聚在一起，不依赖 TSV 的块/行划分） }
  for I := 0 to N - 1 do
    for J := I + 1 to N - 1 do
    begin
      K := Order[J];
      WIdx := Order[I];
      if (Centers[K] < Centers[WIdx]) or
         ((Centers[K] = Centers[WIdx]) and (AWords[K].Left < AWords[WIdx].Left)) then
      begin
        Tmp := Order[I];
        Order[I] := Order[J];
        Order[J] := Tmp;
      end;
    end;

  { 聚类成行 }
  RowCount := 0;
  SumCY := 0;
  CntCY := 0;
  CurRowCenter := 0;
  for I := 0 to N - 1 do
  begin
    WIdx := Order[I];
    CY := Centers[WIdx];
    if (RowCount = 0) or (Abs(CY - CurRowCenter) > RowTol) then
    begin
      SetLength(Rows, RowCount + 1);
      SetLength(Rows[RowCount], 0);
      SumCY := CY;
      CntCY := 1;
      CurRowCenter := CY;
      Inc(RowCount);
    end
    else
    begin
      Inc(SumCY, CY);
      Inc(CntCY);
      CurRowCenter := SumCY div CntCY;
    end;
    SetLength(Rows[RowCount - 1], Length(Rows[RowCount - 1]) + 1);
    Rows[RowCount - 1][High(Rows[RowCount - 1])] := WIdx;
  end;

  { 行内按左边界排序，按间距切分单元格 }
  MaxCols := 0;
  CellCount := 0;
  SetLength(Cells, 0);
  for I := 0 to RowCount - 1 do
  begin
    for J := 0 to High(Rows[I]) - 1 do
      for K := J + 1 to High(Rows[I]) do
        if AWords[Rows[I][K]].Left < AWords[Rows[I][J]].Left then
        begin
          Tmp := Rows[I][J];
          Rows[I][J] := Rows[I][K];
          Rows[I][K] := Tmp;
        end;
    PrevRight := 0;
    CurCell := '';
    for J := 0 to High(Rows[I]) do
    begin
      WIdx := Rows[I][J];
      Val := AWords[WIdx].Text;
      Gap := AWords[WIdx].Left - PrevRight;
      if (CurCell <> '') and (Gap > Threshold) then
      begin
        if CellCount >= Length(Cells) then SetLength(Cells, CellCount + 8);
        Cells[CellCount] := CurCell;
        Inc(CellCount);
        CurCell := Val;
      end
      else
        CurCell := JoinOcrWords(CurCell, Val);
      PrevRight := AWords[WIdx].Left + AWords[WIdx].Width;
    end;
    if CurCell <> '' then
    begin
      if CellCount >= Length(Cells) then SetLength(Cells, CellCount + 8);
      Cells[CellCount] := CurCell;
      Inc(CellCount);
    end;
    AddRowCells;
  end;

  Result.ColCount := MaxCols;
  for J := 0 to High(Result.Rows) do
    if Length(Result.Rows[J]) < MaxCols then
    begin
      K := Length(Result.Rows[J]);
      SetLength(Result.Rows[J], MaxCols);
      while K < MaxCols do
      begin
        Result.Rows[J][K] := '';
        Inc(K);
      end;
    end;
end;

function TableCellCount(const ATable: TSimpleTable): Integer;
var
  I: Integer;
begin
  Result := 0;
  for I := 0 to High(ATable.Rows) do
    Inc(Result, Length(ATable.Rows[I]));
end;

{ ---------- XLSX / DOCX 导出 ---------- }

function ColName(AIndex: Integer): string; { 0 -> A }
var
  N: Integer;
begin
  Result := '';
  N := AIndex + 1;
  while N > 0 do
  begin
    Dec(N);
    Result := Chr(Ord('A') + (N mod 26)) + Result;
    N := N div 26;
  end;
end;

function StreamFromString(const S: string): TStringStream;
begin
  Result := TStringStream.Create(S);
end;

function WriteZipEntries(const AFileName: string;
  const ANames: array of string; const AContents: array of string;
  out AError: string): Boolean;
var
  Zip: TZipper;
  Streams: array of TStream;
  I: Integer;
begin
  Result := False;
  AError := '';
  Zip := TZipper.Create;
  SetLength(Streams, Length(ANames));
  try
    try
      ForceDirectories(ExtractFilePath(AFileName));
      Zip.FileName := AFileName;
      for I := 0 to High(ANames) do
      begin
        Streams[I] := StreamFromString(AContents[I]);
        Zip.Entries.AddFileEntry(Streams[I], ANames[I]);
      end;
      Zip.ZipAllFiles;
      Result := True;
    except
      on E: Exception do
        AError := '写入 Office 文件失败：' + E.Message;
    end;
  finally
    for I := 0 to High(Streams) do
      Streams[I].Free;
    Zip.Free;
  end;
end;

function BuildSheetXml(const ATable: TSimpleTable): string;
var
  R, C: Integer;
  SB: TStringBuilder;
  CellRef, Val: string;
begin
  SB := TStringBuilder.Create;
  try
    SB.Append('<?xml version="1.0" encoding="UTF-8" standalone="yes"?>');
    SB.Append('<worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">');
    SB.Append('<sheetData>');
    for R := 0 to High(ATable.Rows) do
    begin
      SB.Append('<row r="' + IntToStr(R + 1) + '">');
      for C := 0 to High(ATable.Rows[R]) do
      begin
        Val := ATable.Rows[R][C];
        if Val = '' then Continue;
        CellRef := ColName(C) + IntToStr(R + 1);
        SB.Append('<c r="' + CellRef + '" t="inlineStr"><is><t xml:space="preserve">');
        SB.Append(XmlEscape(Val));
        SB.Append('</t></is></c>');
      end;
      SB.Append('</row>');
    end;
    SB.Append('</sheetData></worksheet>');
    Result := SB.ToString;
  finally
    SB.Free;
  end;
end;

function ExportTableXlsx(const ATable: TSimpleTable; const AFileName,
  ATitle: string; out AError: string): Boolean;
var
  ContentTypes, Rels, Workbook, WorkbookRels, Sheet: string;
begin
  Result := False;
  if Length(ATable.Rows) = 0 then
  begin
    AError := '没有可导出的表格内容';
    Exit;
  end;
  ContentTypes :=
    '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>' +
    '<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">' +
    '<Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>' +
    '<Default Extension="xml" ContentType="application/xml"/>' +
    '<Override PartName="/xl/workbook.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"/>' +
    '<Override PartName="/xl/worksheets/sheet1.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/>' +
    '</Types>';
  Rels :=
    '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>' +
    '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">' +
    '<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="xl/workbook.xml"/>' +
    '</Relationships>';
  Workbook :=
    '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>' +
    '<workbook xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" ' +
    'xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships">' +
    '<sheets><sheet name="OCR表格" sheetId="1" r:id="rId1"/></sheets></workbook>';
  WorkbookRels :=
    '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>' +
    '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">' +
    '<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet" Target="worksheets/sheet1.xml"/>' +
    '</Relationships>';
  Sheet := BuildSheetXml(ATable);
  Result := WriteZipEntries(AFileName,
    ['[Content_Types].xml', '_rels/.rels', 'xl/workbook.xml',
     'xl/_rels/workbook.xml.rels', 'xl/worksheets/sheet1.xml'],
    [ContentTypes, Rels, Workbook, WorkbookRels, Sheet], AError);
end;

function BuildDocumentXml(const ATable: TSimpleTable; const ATitle: string): string;
var
  R, C: Integer;
  SB: TStringBuilder;
  CellWidth: Integer;
begin
  SB := TStringBuilder.Create;
  try
    SB.Append('<?xml version="1.0" encoding="UTF-8" standalone="yes"?>');
    SB.Append('<w:document xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main"><w:body>');
    if ATitle <> '' then
    begin
      SB.Append('<w:p><w:pPr><w:jc w:val="center"/></w:pPr><w:r><w:rPr><w:b/><w:sz w:val="32"/></w:rPr>');
      SB.Append('<w:t xml:space="preserve">' + XmlEscape(ATitle) + '</w:t></w:r></w:p>');
    end;
    SB.Append('<w:tbl><w:tblPr><w:tblW w:w="0" w:type="auto"/>');
    SB.Append('<w:tblBorders>');
    SB.Append('<w:top w:val="single" w:sz="4" w:space="0" w:color="808080"/>');
    SB.Append('<w:left w:val="single" w:sz="4" w:space="0" w:color="808080"/>');
    SB.Append('<w:bottom w:val="single" w:sz="4" w:space="0" w:color="808080"/>');
    SB.Append('<w:right w:val="single" w:sz="4" w:space="0" w:color="808080"/>');
    SB.Append('<w:insideH w:val="single" w:sz="4" w:space="0" w:color="808080"/>');
    SB.Append('<w:insideV w:val="single" w:sz="4" w:space="0" w:color="808080"/>');
    SB.Append('</w:tblBorders></w:tblPr>');
    CellWidth := Max(800, 9000 div Max(1, ATable.ColCount));
    for R := 0 to High(ATable.Rows) do
    begin
      SB.Append('<w:tr>');
      for C := 0 to High(ATable.Rows[R]) do
      begin
        SB.Append('<w:tc><w:tcPr><w:tcW w:w="' + IntToStr(CellWidth) + '" w:type="dxa"/></w:tcPr><w:p><w:r>');
        if ATable.Rows[R][C] <> '' then
          SB.Append('<w:t xml:space="preserve">' + XmlEscape(ATable.Rows[R][C]) + '</w:t>');
        SB.Append('</w:r></w:p></w:tc>');
      end;
      SB.Append('</w:tr>');
    end;
    SB.Append('</w:tbl>');
    SB.Append('<w:sectPr><w:pgSz w:w="11906" w:h="16838"/><w:pgMar w:top="1440" w:right="1080" w:bottom="1440" w:left="1080"/></w:sectPr>');
    SB.Append('</w:body></w:document>');
    Result := SB.ToString;
  finally
    SB.Free;
  end;
end;

function ExportTableDocx(const ATable: TSimpleTable; const AFileName,
  ATitle: string; out AError: string): Boolean;
var
  ContentTypes, Rels, DocXml: string;
begin
  Result := False;
  if Length(ATable.Rows) = 0 then
  begin
    AError := '没有可导出的表格内容';
    Exit;
  end;
  ContentTypes :=
    '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>' +
    '<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">' +
    '<Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>' +
    '<Default Extension="xml" ContentType="application/xml"/>' +
    '<Override PartName="/word/document.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.document.main+xml"/>' +
    '</Types>';
  Rels :=
    '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>' +
    '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">' +
    '<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="word/document.xml"/>' +
    '</Relationships>';
  DocXml := BuildDocumentXml(ATable, ATitle);
  Result := WriteZipEntries(AFileName,
    ['[Content_Types].xml', '_rels/.rels', 'word/document.xml'],
    [ContentTypes, Rels, DocXml], AError);
end;

end.
