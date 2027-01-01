unit uCoreTextFt;

{$mode objfpc}{$H+}

{ 基于 FreeType（FCL 的 fcl-image 动态加载 libfreetype）的跨平台文字渲染核心。
  - 不依赖 LCL / GDI；非 Windows 平台由 uCoreDraw 调用，Windows 也可作为回退方案。
  - 字体来源：环境变量 PAGESCAN_CORE_FONT 指定的字体文件 → 程序目录 corefont.* →
    系统字体目录中按优先级查找的常见中文字体（Noto Sans CJK / 思源黑体 /
    文泉驿 / DroidSansFallback / 苹方 / 微软雅黑等）。
  - 运行期若找不到 libfreetype 或字体文件，FtDrawAvailable 返回 False。 }

interface

type
  TFtMask = record
    W, H: Integer;
    Data: array of Byte;
  end;

const
  FT_TEXT_PAD = 4;   // 掩码四周留边（与 uCoreDraw 的 CORE_TEXT_PAD 一致）

{ 是否可用（FreeType 动态库与中文字体均已成功加载） }
function FtDrawAvailable: Boolean;

{ 当前选用的字体文件（诊断用，未找到时为空串） }
function FtFontFile: string;

{ 测量单行文字：AWidth 为行宽（含左右伸展），AHeight 为行高（上沿+下伸） }
procedure FtTextMeasure(const AText: string; AFontSize: Integer; ABold: Boolean;
  out AWidth, AHeight: Integer);

{ 生成覆盖率掩码：W = 行宽 + 2*FT_TEXT_PAD，H = 行高 + 2*FT_TEXT_PAD，
  文字左上角对齐掩码坐标 (FT_TEXT_PAD, FT_TEXT_PAD) }
function FtTextMask(const AText: string; AFontSize: Integer; ABold: Boolean;
  out AMask: TFtMask): Boolean;

implementation

uses
  SysUtils, Classes, SyncObjs, Math, freetype, freetypehdyn;

const
  { 优先匹配的中文字体文件名（小写）与 .ttc 内的字面索引 }
  FontCandName: array[0..12] of string = (
    'notosanscjk-regular.ttc',
    'notosanssc-regular.otf',
    'notosanssc-regular.ttf',
    'sourcehansanssc-regular.otf',
    'pingfang.ttc',
    'hiragino sans gb.ttc',
    'wqy-microhei.ttc',
    'wqy-zenhei.ttc',
    'droidsansfallbackfull.ttf',
    'droidsansfallback.ttf',
    'msyh.ttc',
    'simhei.ttf',
    'arial unicode.ttf'
  );
  FontCandFace: array[0..12] of Integer = (
    2, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0, 0);
  FontCandCount = 13;

var
  GLock: TCriticalSection = nil;
  GMgr: TFontManager = nil;
  GFontID: Integer = -1;
  GFontFace: Integer = 0;
  GFontPath: string = '';
  GInitTried: Boolean = False;
  GInitOk: Boolean = False;

function FaceIndexForName(const AFileName: string): Integer;
var
  I: Integer;
  L: string;
begin
  L := LowerCase(ExtractFileName(AFileName));
  for I := 0 to FontCandCount - 1 do
    if L = FontCandName[I] then
      Exit(FontCandFace[I]);
  Result := 0;
end;

{ 在目录树中按候选优先级查找字体文件；返回 True 表示已找到最高优先级可停止 }
function ScanFontDir(const ADir: string; ADepth: Integer;
  var ABestPrio: Integer; var ABestPath: string; var ADirsVisited: Integer): Boolean;
var
  SR: TSearchRec;
  SubDirs: TStringList;
  Full, LowerName: string;
  I, P: Integer;
begin
  Result := False;
  if ADepth > 5 then Exit;
  Inc(ADirsVisited);
  if ADirsVisited > 4000 then Exit;   // 防御性上限
  SubDirs := TStringList.Create;
  try
    if FindFirst(IncludeTrailingPathDelimiter(ADir) + '*', faAnyFile, SR) <> 0 then
      Exit;
    try
      repeat
        if (SR.Name = '.') or (SR.Name = '..') then Continue;
        Full := IncludeTrailingPathDelimiter(ADir) + SR.Name;
        if (SR.Attr and faDirectory) <> 0 then
        begin
          SubDirs.Add(Full);
          Continue;
        end;
        if SR.Name[1] = '.' then Continue;
        LowerName := LowerCase(SR.Name);
        for I := 0 to ABestPrio - 1 do
          if LowerName = FontCandName[I] then
          begin
            ABestPrio := I;
            ABestPath := Full;
            if I = 0 then
            begin
              Result := True;
              Exit;
            end;
            Break;
          end;
      until FindNext(SR) <> 0;
    finally
      FindClose(SR);
    end;
    for P := 0 to SubDirs.Count - 1 do
      if ScanFontDir(SubDirs[P], ADepth + 1, ABestPrio, ABestPath, ADirsVisited) then
      begin
        Result := True;
        Exit;
      end;
  finally
    SubDirs.Free;
  end;
end;

function FindCoreFont(out APath: string; out AFace: Integer): Boolean;
var
  Env, ExeDir, Dirs, Dir, Hit: string;
  Best, Visited, I, P: Integer;
  SL: TStringList;

  procedure TryDir(const ADir: string);
  begin
    if (ADir <> '') and DirectoryExists(ADir) then
      Dirs := Dirs + IncludeTrailingPathDelimiter(ADir) + PathSeparator;
  end;

  function TryFile(const AFull: string): Boolean;
  begin
    Result := FileExists(AFull);
    if Result then
    begin
      APath := AFull;
      AFace := FaceIndexForName(AFull);
    end;
  end;

begin
  Result := False;
  APath := '';
  AFace := 0;
  // 1) 环境变量指定
  Env := Trim(GetEnvironmentVariable('PAGESCAN_CORE_FONT'));
  if (Env <> '') and TryFile(Env) then
    Exit(True);
  // 2) 程序目录（随程序分发的中文字体）
  ExeDir := ExtractFileDir(ParamStr(0));
  for I := 0 to FontCandCount - 1 do
    if TryFile(IncludeTrailingPathDelimiter(ExeDir) + FontCandName[I]) then
      Exit(True);
  if TryFile(IncludeTrailingPathDelimiter(ExeDir) + 'corefont.ttf') then
    Exit(True);
  if TryFile(IncludeTrailingPathDelimiter(ExeDir) + 'fonts' + PathDelim + 'corefont.ttf') then
    Exit(True);
  // 3) 系统字体目录
  Dirs := '';
  TryDir('/usr/share/fonts');
  TryDir('/usr/local/share/fonts');
  TryDir(IncludeTrailingPathDelimiter(GetEnvironmentVariable('HOME')) + '.fonts');
  TryDir(IncludeTrailingPathDelimiter(GetEnvironmentVariable('HOME')) + '.local/share/fonts');
  TryDir('/system/fonts');
  TryDir('/System/Library/Fonts');
  TryDir('/Library/Fonts');
  TryDir('/System/Library/Fonts/Supplemental');
  TryDir('C:\Windows\fonts');
  Best := FontCandCount;
  Hit := '';
  Visited := 0;
  SL := TStringList.Create;
  try
    SL.Delimiter := PathSeparator;
    SL.StrictDelimiter := True;
    SL.DelimitedText := Dirs;
    for P := 0 to SL.Count - 1 do
    begin
      Dir := Trim(SL[P]);
      if Dir = '' then Continue;
      if ScanFontDir(Dir, 0, Best, Hit, Visited) then
        Break;
    end;
  finally
    SL.Free;
  end;
  if Hit <> '' then
  begin
    APath := Hit;
    AFace := FontCandFace[Best];
    Result := True;
  end;
end;

function EnsureFont: Boolean;
var
  Path: string;
  Face: Integer;
begin
  if GInitTried then Exit(GInitOk);
  GInitTried := True;
  GInitOk := False;
  try
    if not FindCoreFont(Path, Face) then Exit;
    GFontPath := Path;
    GFontFace := Face;
    GMgr := TFontManager.Create;
    GMgr.Resolution := 72;   // 字号直接等于像素字号
    GFontID := GMgr.RequestFont(GFontPath, GFontFace);
    if GFontID < 0 then
    begin
      FreeAndNil(GMgr);
      Exit;
    end;
    GInitOk := True;
  except
    on E: Exception do
    begin
      FreeAndNil(GMgr);
      GFontID := -1;
      GInitOk := False;
    end;
  end;
  Result := GInitOk;
end;

function FtDrawAvailable: Boolean;
begin
  GLock.Enter;
  try
    Result := EnsureFont;
  finally
    GLock.Leave;
  end;
end;

function FtFontFile: string;
begin
  Result := GFontPath;
end;

procedure FtTextMeasure(const AText: string; AFontSize: Integer; ABold: Boolean;
  out AWidth, AHeight: Integer);
var
  U: UnicodeString;
  Item: TUnicodeStringBitmaps;
  Face: PFT_Face;
  Bm: PFontBitmap;
  I, TotalAdv, MinX, MaxRight, AscPx, DescPx: Integer;
begin
  AWidth := 0;
  AHeight := Max(1, AFontSize);
  if Trim(AText) = '' then Exit;
  GLock.Enter;
  try
    if not EnsureFont then
    begin
      // 无 FreeType 时给出粗略估算，保证布局不崩
      AWidth := Max(1, AFontSize div 2) * Length(AText);
      Exit;
    end;
    try
      U := UTF8Decode(AText);
      Item := GMgr.GetStringGray(GFontID, U, AFontSize);
      try
        TotalAdv := 0;
        MinX := 0;
        MaxRight := 0;
        for I := 0 to Item.Count - 1 do
        begin
          Bm := Item.Bitmaps[I];
          Inc(TotalAdv, Bm^.advanceX div 1024);
          if Bm^.width > 0 then
          begin
            if Bm^.x < MinX then MinX := Bm^.x;
            if Bm^.x + Bm^.width > MaxRight then MaxRight := Bm^.x + Bm^.width;
          end;
        end;
        AWidth := Max(1, Max(TotalAdv, MaxRight - MinX));
      finally
        Item.Free;
      end;
      Face := GMgr.GetFreeTypeFont(GFontID);
      if (Face <> nil) and (Face^.size <> nil) then
      begin
        AscPx := (Face^.size^.metrics.ascender + 63) div 64;
        DescPx := Face^.size^.metrics.descender div 64;
        if DescPx > 0 then DescPx := 0;
        if AscPx > 0 then
          AHeight := Max(1, AscPx - DescPx);
      end;
    except
      on E: Exception do
        AWidth := Max(1, AFontSize div 2) * Length(AText);
    end;
  finally
    GLock.Leave;
  end;
end;

function FtTextMask(const AText: string; AFontSize: Integer; ABold: Boolean;
  out AMask: TFtMask): Boolean;
var
  U: UnicodeString;
  Item: TUnicodeStringBitmaps;
  Face: PFT_Face;
  Bm: PFontBitmap;
  I, X, Y, TotalAdv, MinX, MaxRight, AscPx, DescPx, TextW, TextH: Integer;
  DestX, DestY, RowBase, V, DX: Integer;
  Row: array of Byte;
  Src: PByteArray;
begin
  Result := False;
  AMask.W := 0;
  AMask.H := 0;
  SetLength(AMask.Data, 0);
  if Trim(AText) = '' then Exit;
  AFontSize := Max(1, AFontSize);
  GLock.Enter;
  try
    if not EnsureFont then Exit;
    try
      U := UTF8Decode(AText);
      Item := GMgr.GetStringGray(GFontID, U, AFontSize);
      try
        Face := GMgr.GetFreeTypeFont(GFontID);
        AscPx := AFontSize;
        DescPx := 0;
        if (Face <> nil) and (Face^.size <> nil) then
        begin
          AscPx := (Face^.size^.metrics.ascender + 63) div 64;
          DescPx := Face^.size^.metrics.descender div 64;
          if DescPx > 0 then DescPx := 0;
        end;
        if AscPx <= 0 then AscPx := AFontSize;
        TextW := 0;
        MinX := 0;
        MaxRight := 0;
        TotalAdv := 0;
        for I := 0 to Item.Count - 1 do
        begin
          Bm := Item.Bitmaps[I];
          Inc(TotalAdv, Bm^.advanceX div 1024);
          if Bm^.width > 0 then
          begin
            if Bm^.x < MinX then MinX := Bm^.x;
            if Bm^.x + Bm^.width > MaxRight then MaxRight := Bm^.x + Bm^.width;
          end;
        end;
        TextW := Max(1, Max(TotalAdv, MaxRight - MinX));
        TextH := Max(1, AscPx - DescPx);
        AMask.W := TextW + FT_TEXT_PAD * 2;
        AMask.H := TextH + FT_TEXT_PAD * 2;
        SetLength(AMask.Data, AMask.W * AMask.H);
        if Length(AMask.Data) > 0 then
          FillChar(AMask.Data[0], Length(AMask.Data), 0);

        for I := 0 to Item.Count - 1 do
        begin
          Bm := Item.Bitmaps[I];
          if (Bm^.width <= 0) or (Bm^.height <= 0) or (Bm^.data = nil) then Continue;
          Src := Bm^.data;
          for Y := 0 to Bm^.height - 1 do
          begin
            DestY := FT_TEXT_PAD + AscPx + Bm^.y + Y;
            if (DestY < 0) or (DestY >= AMask.H) then Continue;
            RowBase := Y * Bm^.pitch;
            for X := 0 to Bm^.width - 1 do
            begin
              V := Src^[RowBase + X];
              if V = 0 then Continue;
              DestX := FT_TEXT_PAD + (Bm^.x - MinX) + X;
              if (DestX < 0) or (DestX >= AMask.W) then Continue;
              if V > AMask.Data[DestY * AMask.W + DestX] then
                AMask.Data[DestY * AMask.W + DestX] := Byte(V);
            end;
          end;
        end;

        { FreeType 无字重合成：加粗用水平方向轻微重影模拟 }
        if ABold then
        begin
          DX := Max(1, AFontSize div 16);
          SetLength(Row, AMask.W);
          for Y := 0 to AMask.H - 1 do
          begin
            for X := 0 to AMask.W - 1 do
              Row[X] := AMask.Data[Y * AMask.W + X];
            for X := DX to AMask.W - 1 do
              if Row[X - DX] > AMask.Data[Y * AMask.W + X] then
                AMask.Data[Y * AMask.W + X] := Row[X - DX];
          end;
        end;
        Result := True;
      finally
        Item.Free;
      end;
    except
      AMask.W := 0;
      AMask.H := 0;
      SetLength(AMask.Data, 0);
      Result := False;
    end;
  finally
    GLock.Leave;
  end;
end;

initialization
  GLock := TCriticalSection.Create;

finalization
  FreeAndNil(GMgr);
  GFontID := -1;
  FreeAndNil(GLock);

end.
