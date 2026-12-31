unit uArchive;

{$mode objfpc}{$H+}

interface

uses
  SysUtils, Classes, fpimage, uPageModel;

type
  { 一条已归档文档记录：对应归档根目录下某个分类文件夹中的一份 PDF }
  TArchiveDoc = record
    Id: string;
    Title: string;
    Category: string;
    RelFile: string;    // 相对归档根目录的 PDF 路径
    RelThumb: string;   // 相对归档根目录的封面缩略图（PNG）
    SourceName: string;
    PageCount: Integer;
    ArchivedAt: TDateTime;
    Version: Integer;      // 同一标题+分类下的第几版（从 1 递增）
    SavedDate: string;     // 归档日期 yyyy-mm-dd
  end;

  TArchiveDocArray = array of TArchiveDoc;
  TStringArray = array of string;

const
  DefaultCategories: array[0..4] of string = ('证明', '合同', '发票', '证件', '其他');

function ConfigFilePath: string;
function DefaultArchiveRoot: string;
function LoadArchiveRoot: string;
procedure SaveArchiveRoot(const ARoot: string);

{ 归档根目录下的分类文件夹（默认分类在前、其余按名称排序；不存在的默认分类也会列出） }
function ListCategories(const ARoot: string): TStringArray;
function EnsureCategory(const ARoot, ACategory: string): Boolean;
function SanitizeCategoryName(const S: string): string;
function SanitizeFilePart(const S: string): string;

{ 按文件名/来源路径中的关键词推测归档文件夹（证明/合同/发票/证件/其他） }
function SuggestCategory(const ANameOrPath: string;
  const ACategories: TStringArray): string;

function ArchiveDocPdfPath(const ARoot: string; const ADoc: TArchiveDoc): string;
function ArchiveDocThumbPath(const ARoot: string; const ADoc: TArchiveDoc): string;

{ 等比缩小生成缩略图，返回新图像由调用方释放 }
function MakeThumbnail(AImage: TFPCustomImage; AMaxW, AMaxH: Integer): TFPMemoryImage;

{ 把文档保存为 PDF 到 <根>\<分类>\，生成封面缩略图，并写入 library.ini }
function AddArchiveDoc(const ARoot, ATitle, ACategory, ASourceName: string;
  ADoc: TScanDocument; out AEntry: TArchiveDoc; out AError: string): Boolean;

{ 读取归档库（按归档时间倒序） }
function LoadArchiveDocs(const ARoot: string): TArchiveDocArray;
function DeleteArchiveDoc(const ARoot: string; const ADoc: TArchiveDoc;
  out AError: string): Boolean;
function MoveArchiveDoc(const ARoot: string; const ADoc: TArchiveDoc;
  const ANewCategory: string; out AEntry: TArchiveDoc; out AError: string): Boolean;

implementation

uses
  IniFiles, DateUtils, Math, uExporter, uCorrector;

function ConfigFilePath: string;
begin
  Result := IncludeTrailingPathDelimiter(ExtractFilePath(ParamStr(0))) + 'archive.ini';
end;

function DefaultArchiveRoot: string;
begin
  Result := IncludeTrailingPathDelimiter(ExtractFilePath(ParamStr(0))) + '归档';
end;

function LoadArchiveRoot: string;
var
  Ini: TIniFile;
begin
  Result := '';
  if FileExists(ConfigFilePath) then
  begin
    Ini := TIniFile.Create(ConfigFilePath, TEncoding.UTF8);
    try
      Result := Trim(Ini.ReadString('archive', 'Root', ''));
    finally
      Ini.Free;
    end;
  end;
  if Result = '' then Result := DefaultArchiveRoot;
  Result := ExcludeTrailingPathDelimiter(Result);
  if Result = '' then Result := DefaultArchiveRoot;
end;

procedure SaveArchiveRoot(const ARoot: string);
var
  Ini: TIniFile;
begin
  ForceDirectories(ExtractFilePath(ConfigFilePath));
  Ini := TIniFile.Create(ConfigFilePath, TEncoding.UTF8);
  try
    Ini.WriteString('archive', 'Root', ExcludeTrailingPathDelimiter(Trim(ARoot)));
  finally
    Ini.Free;
  end;
end;

function SanitizeCategoryName(const S: string): string;
var
  T: string;
  I: Integer;
begin
  T := Trim(S);
  for I := 1 to Length(T) do
    if T[I] in ['<', '>', ':', '"', '/', '\', '|', '?', '*'] then
      T[I] := '_';
  while (Length(T) > 0) and (T[Length(T)] in [' ', '.']) do
    Delete(T, Length(T), 1);
  while (Length(T) > 0) and (T[1] = '.') do
    Delete(T, 1, 1);
  T := Trim(T);
  if T = '' then T := '其他';
  if Length(T) > 40 then
  begin
    // 按 UTF-8 字符边界截断
    I := 40;
    while (I > 1) and ((Ord(T[I + 1]) and $C0) = $80) do Dec(I);
    T := Copy(T, 1, I);
  end;
  Result := T;
end;

function SanitizeFilePart(const S: string): string;
var
  T: string;
  I, Count: Integer;
begin
  T := Trim(S);
  for I := 1 to Length(T) do
    if (T[I] in ['<', '>', ':', '"', '/', '\', '|', '?', '*']) or (Ord(T[I]) < 32) then
      T[I] := '_';
  while (Length(T) > 0) and (T[Length(T)] in [' ', '.']) do
    Delete(T, Length(T), 1);
  T := Trim(T);
  if Length(T) > 96 then
  begin
    // 按 UTF-8 字符边界截断，避免切坏汉字
    I := 96;
    while (I > 1) and ((Ord(T[I + 1]) and $C0) = $80) do Dec(I);
    Count := I;
    T := Copy(T, 1, Count);
  end;
  Result := T;
end;

function ListCategories(const ARoot: string): TStringArray;
var
  SR: TSearchRec;
  Names: TStringList;
  Extra: TStringList;
  I: Integer;
  Root: string;
  procedure AddUnique(const AName: string);
  begin
    if (AName = '') or (AName[1] = '.') then Exit;
    if Names.IndexOf(AName) < 0 then Names.Add(AName);
  end;
begin
  Root := ExcludeTrailingPathDelimiter(Trim(ARoot));
  Names := TStringList.Create;
  Extra := TStringList.Create;
  try
    Names.CaseSensitive := False;
    Extra.CaseSensitive := False;
    for I := Low(DefaultCategories) to High(DefaultCategories) do
      Names.Add(DefaultCategories[I]);
    if DirectoryExists(Root) and (FindFirst(IncludeTrailingPathDelimiter(Root) + '*', faDirectory, SR) = 0) then
    try
      repeat
        if ((SR.Attr and faDirectory) <> 0) and (SR.Name <> '.') and (SR.Name <> '..') then
          if (SR.Name <> '') and (SR.Name[1] <> '.') and (Names.IndexOf(SR.Name) < 0) then
            Extra.Add(SR.Name);
      until FindNext(SR) <> 0;
    finally
      FindClose(SR);
    end;
    Extra.Sorted := True;
    for I := 0 to Extra.Count - 1 do
      if Names.IndexOf(Extra[I]) < 0 then Names.Add(Extra[I]);
    SetLength(Result, Names.Count);
    for I := 0 to Names.Count - 1 do
      Result[I] := Names[I];
  finally
    Extra.Free;
    Names.Free;
  end;
end;

function EnsureCategory(const ARoot, ACategory: string): Boolean;
var
  Cat: string;
begin
  Result := False;
  if Trim(ARoot) = '' then Exit;
  Cat := SanitizeCategoryName(ACategory);
  if Cat = '' then Exit;
  Result := ForceDirectories(IncludeTrailingPathDelimiter(ARoot) + Cat);
end;

function SuggestCategory(const ANameOrPath: string;
  const ACategories: TStringArray): string;
var
  S: string;
  function Has(const Sub: string): Boolean;
  begin
    Result := Pos(Sub, S) > 0;
  end;
  function Pick(const Preferred, Fallback: string): string;
  var
    I: Integer;
  begin
    for I := 0 to High(ACategories) do
      if SameText(ACategories[I], Preferred) then Exit(ACategories[I]);
    for I := 0 to High(ACategories) do
      if SameText(ACategories[I], Fallback) then Exit(ACategories[I]);
    if Length(ACategories) > 0 then Result := ACategories[0] else Result := Fallback;
  end;
begin
  S := LowerCase(ANameOrPath);
  if Has('发票') or Has('增值税') or Has('收据') or Has('票据') or Has('invoice') or Has('fapiao') then
    Exit(Pick('发票', '其他'));
  if Has('身份证') or Has('证件') or Has('执照') or Has('护照') or Has('户口') or
     Has('许可证') or Has('资格证') or Has('证书') or Has('idcard') then
    Exit(Pick('证件', '其他'));
  if Has('合同') or Has('协议') or Has('订单') or Has('订货') or Has('采购') or Has('contract') then
    Exit(Pick('合同', '其他'));
  if Has('证明') or Has('在职') or Has('收入') or Has('户籍') or Has('居住') or
     Has('结婚') or Has('出生') or Has('certificate') or Has('cert') then
    Exit(Pick('证明', '其他'));
  Result := Pick('其他', '其他');
end;

function ArchiveDocPdfPath(const ARoot: string; const ADoc: TArchiveDoc): string;
begin
  Result := IncludeTrailingPathDelimiter(ARoot) +
    StringReplace(ADoc.RelFile, '/', PathDelim, [rfReplaceAll]);
end;

function ArchiveDocThumbPath(const ARoot: string; const ADoc: TArchiveDoc): string;
begin
  if ADoc.RelThumb = '' then Exit('');
  Result := IncludeTrailingPathDelimiter(ARoot) +
    StringReplace(ADoc.RelThumb, '/', PathDelim, [rfReplaceAll]);
end;

function MakeThumbnail(AImage: TFPCustomImage; AMaxW, AMaxH: Integer): TFPMemoryImage;
var
  TW, TH, X, Y: Integer;
  Scale: Double;
begin
  Result := nil;
  if (AImage = nil) or (AImage.Width <= 0) or (AImage.Height <= 0) then Exit;
  if AMaxW < 8 then AMaxW := 8;
  if AMaxH < 8 then AMaxH := 8;
  Scale := Min(AMaxW / AImage.Width, AMaxH / AImage.Height);
  if Scale > 1.0 then Scale := 1.0;
  TW := Max(1, Round(AImage.Width * Scale));
  TH := Max(1, Round(AImage.Height * Scale));
  Result := TFPMemoryImage.Create(TW, TH);
  try
    for Y := 0 to TH - 1 do
      for X := 0 to TW - 1 do
        Result.Colors[X, Y] := SampleBilinear(AImage,
          (X + 0.5) / Scale - 0.5, (Y + 0.5) / Scale - 0.5, True);
  except
    Result.Free;
    Result := nil;
  end;
end;

function NextArchiveVersion(const AIniPath, ATitle, ACategory: string): Integer;
var
  Ini: TIniFile;
  Sections: TStringList;
  I, V, MaxV: Integer;
  Id, T, C: string;
begin
  Result := 1;
  if not FileExists(AIniPath) then Exit;
  MaxV := 0;
  Ini := TIniFile.Create(AIniPath, TEncoding.UTF8);
  Sections := TStringList.Create;
  try
    Ini.ReadSections(Sections);
    for I := 0 to Sections.Count - 1 do
    begin
      Id := Sections[I];
      T := Ini.ReadString(Id, 'Title', '');
      C := Ini.ReadString(Id, 'Category', '');
      if SameText(T, ATitle) and SameText(C, ACategory) then
      begin
        V := Ini.ReadInteger(Id, 'Version', 1);
        if V > MaxV then MaxV := V;
      end;
    end;
  finally
    Sections.Free;
    Ini.Free;
  end;
  Result := MaxV + 1;
end;

function AddArchiveDoc(const ARoot, ATitle, ACategory, ASourceName: string;
  ADoc: TScanDocument; out AEntry: TArchiveDoc; out AError: string): Boolean;
var
  Ini: TIniFile;
  Cat, SafeTitle, FileBase, PdfName, BaseId, Id, ThumbDir, RelThumb, RelFile,
  AbsPdf, Err, IniPath, DateStr: string;
  N, K, Version: Integer;
  Img: TFPCustomImage;
  Thumb: TFPMemoryImage;
  Root: string;
begin
  Result := False;
  AError := '';
  FillChar(AEntry, SizeOf(AEntry), 0);
  if (ADoc = nil) or (ADoc.PageCount = 0) then
  begin
    AError := '没有可归档的页面';
    Exit;
  end;
  Root := ExcludeTrailingPathDelimiter(Trim(ARoot));
  if Root = '' then
  begin
    AError := '归档目录为空';
    Exit;
  end;
  Cat := SanitizeCategoryName(ACategory);
  if not EnsureCategory(Root, Cat) then
  begin
    AError := '无法创建归档文件夹：' + Cat;
    Exit;
  end;

  IniPath := IncludeTrailingPathDelimiter(Root) + 'library.ini';
  SafeTitle := SanitizeFilePart(ATitle);
  if SafeTitle = '' then SafeTitle := '扫描文档';
  Version := NextArchiveVersion(IniPath, SafeTitle, Cat);
  DateStr := FormatDateTime('yyyy-mm-dd', Now);
  FileBase := SafeTitle;
  PdfName := Format('%s_v%d_%s.pdf', [FileBase, Version, FormatDateTime('yyyymmdd', Now)]);
  N := 1;
  while FileExists(IncludeTrailingPathDelimiter(Root) + Cat + PathDelim + PdfName) do
  begin
    Inc(N);
    PdfName := Format('%s_v%d_%s (%d).pdf', [FileBase, Version,
      FormatDateTime('yyyymmdd', Now), N]);
  end;
  AbsPdf := IncludeTrailingPathDelimiter(Root) + Cat + PathDelim + PdfName;
  if not SaveDocumentAsPdf(ADoc, AbsPdf, Err) then
  begin
    AError := Err;
    Exit;
  end;

  Ini := TIniFile.Create(IniPath, TEncoding.UTF8);
  try
    BaseId := FormatDateTime('yyyymmddhhnnss', Now);
    Id := BaseId;
    K := 1;
    while Ini.SectionExists(Id) do
    begin
      Inc(K);
      Id := BaseId + '_' + IntToStr(K);
    end;

    RelThumb := '';
    Img := nil;
    if ADoc[0].Corrected <> nil then Img := ADoc[0].Corrected
    else Img := ADoc[0].Image;
    if Img <> nil then
    begin
      Thumb := MakeThumbnail(Img, 320, 400);
      if Thumb <> nil then
      try
        ThumbDir := IncludeTrailingPathDelimiter(Root) + '.thumbs';
        if ForceDirectories(ThumbDir) and
           SaveImageAsFile(Thumb, IncludeTrailingPathDelimiter(Root) + '.thumbs' +
             PathDelim + Id + '.png', Err) then
          RelThumb := '.thumbs' + PathDelim + Id + '.png';
      finally
        Thumb.Free;
      end;
    end;

    RelFile := Cat + PathDelim + PdfName;
    Ini.WriteString(Id, 'Title', SafeTitle);
    Ini.WriteString(Id, 'Category', Cat);
    Ini.WriteString(Id, 'File', RelFile);
    Ini.WriteString(Id, 'Thumb', RelThumb);
    Ini.WriteInteger(Id, 'Pages', ADoc.PageCount);
    Ini.WriteInteger(Id, 'Version', Version);
    Ini.WriteString(Id, 'SavedDate', DateStr);
    Ini.WriteString(Id, 'UnixTime', IntToStr(DateTimeToUnix(Now, False)));
    Ini.WriteString(Id, 'Source', ASourceName);

    AEntry.Id := Id;
    AEntry.Title := SafeTitle;
    AEntry.Category := Cat;
    AEntry.RelFile := RelFile;
    AEntry.RelThumb := RelThumb;
    AEntry.SourceName := ASourceName;
    AEntry.PageCount := ADoc.PageCount;
    AEntry.ArchivedAt := Now;
    AEntry.Version := Version;
    AEntry.SavedDate := DateStr;
  finally
    Ini.Free;
  end;
  Result := True;
end;

function LoadArchiveDocs(const ARoot: string): TArchiveDocArray;
var
  Ini: TIniFile;
  Sections: TStringList;
  I, J, N: Integer;
  Id, Root: string;
  E: TArchiveDoc;
  RelFile: string;
  Tmp: TArchiveDoc;
begin
  SetLength(Result, 0);
  Root := ExcludeTrailingPathDelimiter(Trim(ARoot));
  if (Root = '') or not FileExists(IncludeTrailingPathDelimiter(Root) + 'library.ini') then Exit;
  Ini := TIniFile.Create(IncludeTrailingPathDelimiter(Root) + 'library.ini', TEncoding.UTF8);
  Sections := TStringList.Create;
  try
    Ini.ReadSections(Sections);
    N := 0;
    for I := 0 to Sections.Count - 1 do
    begin
      Id := Sections[I];
      RelFile := Ini.ReadString(Id, 'File', '');
      if RelFile = '' then Continue;
      if not FileExists(IncludeTrailingPathDelimiter(Root) +
        StringReplace(RelFile, '/', PathDelim, [rfReplaceAll])) then Continue;
      E.Id := Id;
      E.Title := Ini.ReadString(Id, 'Title', '未命名文档');
      E.Category := Ini.ReadString(Id, 'Category', '其他');
      if E.Category = '' then E.Category := '其他';
      E.RelFile := RelFile;
      E.RelThumb := Ini.ReadString(Id, 'Thumb', '');
      E.SourceName := Ini.ReadString(Id, 'Source', '');
      E.PageCount := Ini.ReadInteger(Id, 'Pages', 1);
      E.ArchivedAt := UnixToDateTime(
        StrToInt64Def(Ini.ReadString(Id, 'UnixTime', '0'), 0), False);
      E.Version := Ini.ReadInteger(Id, 'Version', 1);
      if E.Version < 1 then E.Version := 1;
      E.SavedDate := Trim(Ini.ReadString(Id, 'SavedDate', ''));
      if E.SavedDate = '' then
        E.SavedDate := FormatDateTime('yyyy-mm-dd', E.ArchivedAt);
      SetLength(Result, N + 1);
      Result[N] := E;
      Inc(N);
    end;
  finally
    Sections.Free;
    Ini.Free;
  end;
  // 按归档时间倒序（最新在前）
  for I := 0 to High(Result) do
    for J := I + 1 to High(Result) do
      if Result[J].ArchivedAt > Result[I].ArchivedAt then
      begin
        Tmp := Result[I];
        Result[I] := Result[J];
        Result[J] := Tmp;
      end;
end;

function DeleteArchiveDoc(const ARoot: string; const ADoc: TArchiveDoc;
  out AError: string): Boolean;
var
  AbsPdf, AbsThumb, Root: string;
  Ini: TIniFile;
begin
  Result := False;
  AError := '';
  Root := ExcludeTrailingPathDelimiter(Trim(ARoot));
  AbsPdf := ArchiveDocPdfPath(Root, ADoc);
  AbsThumb := ArchiveDocThumbPath(Root, ADoc);
  if FileExists(AbsPdf) and not DeleteFile(AbsPdf) then
  begin
    AError := '无法删除文件（可能正在被占用）：' + AbsPdf;
    Exit;
  end;
  if (AbsThumb <> '') and FileExists(AbsThumb) then
    DeleteFile(AbsThumb);
  if FileExists(IncludeTrailingPathDelimiter(Root) + 'library.ini') then
  begin
    Ini := TIniFile.Create(IncludeTrailingPathDelimiter(Root) + 'library.ini', TEncoding.UTF8);
    try
      Ini.EraseSection(ADoc.Id);
    finally
      Ini.Free;
    end;
  end;
  Result := True;
end;

function MoveArchiveDoc(const ARoot: string; const ADoc: TArchiveDoc;
  const ANewCategory: string; out AEntry: TArchiveDoc; out AError: string): Boolean;
var
  Root, NewCat, OldPath, NewDir, NewPath, NewName, BaseName: string;
  N: Integer;
  Ini: TIniFile;
begin
  Result := False;
  AError := '';
  AEntry := ADoc;
  Root := ExcludeTrailingPathDelimiter(Trim(ARoot));
  NewCat := SanitizeCategoryName(ANewCategory);
  if SameText(NewCat, ADoc.Category) then
  begin
    Result := True;
    Exit;
  end;
  if not EnsureCategory(Root, NewCat) then
  begin
    AError := '无法创建归档文件夹：' + NewCat;
    Exit;
  end;
  OldPath := ArchiveDocPdfPath(Root, ADoc);
  if not FileExists(OldPath) then
  begin
    AError := '归档文件不存在：' + OldPath;
    Exit;
  end;
  NewDir := IncludeTrailingPathDelimiter(Root) + NewCat + PathDelim;
  BaseName := ChangeFileExt(ExtractFileName(OldPath), '');
  NewName := ExtractFileName(OldPath);
  N := 1;
  while FileExists(NewDir + NewName) do
  begin
    Inc(N);
    NewName := Format('%s (%d).pdf', [BaseName, N]);
  end;
  NewPath := NewDir + NewName;
  if not RenameFile(OldPath, NewPath) then
  begin
    AError := '移动文件失败：' + OldPath;
    Exit;
  end;
  AEntry.Category := NewCat;
  AEntry.RelFile := NewCat + PathDelim + NewName;
  Ini := TIniFile.Create(IncludeTrailingPathDelimiter(Root) + 'library.ini', TEncoding.UTF8);
  try
    Ini.WriteString(ADoc.Id, 'Category', AEntry.Category);
    Ini.WriteString(ADoc.Id, 'File', AEntry.RelFile);
  finally
    Ini.Free;
  end;
  Result := True;
end;

end.
