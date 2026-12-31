unit uLoaders;

{$mode objfpc}{$H+}

interface

uses
  SysUtils, fpimage, uPageModel;

function IsSupportedImage(const AFileName: string): Boolean;
function IsSupportedInput(const APath: string): Boolean;

{ 读取单张图片（JPG/PNG/BMP/TIFF/GIF），图像由调用方释放 }
function LoadImageFile(const AFileName: string; out AImage: TFPCustomImage;
  out AError: string): Boolean;

{ 统一入口：PDF 文件 / 单张图片 / 图片文件夹 -> TScanDocument }
function LoadDocument(const APath: string; ADoc: TScanDocument;
  out AError: string): Boolean;
{ 支持加密 PDF：ANeedPassword 表示需要（或需要重新输入）密码 }
function LoadDocumentEx(const APath, APassword: string; ADoc: TScanDocument;
  out AError: string; out ANeedPassword: Boolean): Boolean;

implementation

uses
  Classes, StrUtils, fpreadjpeg, fpreadpng, fpreadbmp, fpreadtiff, fpreadgif, uPdfium;

function IsSupportedImage(const AFileName: string): Boolean;
begin
  Result := AnsiMatchText(LowerCase(ExtractFileExt(AFileName)),
    ['.jpg', '.jpeg', '.png', '.bmp', '.tif', '.tiff', '.gif']);
end;

function IsSupportedInput(const APath: string): Boolean;
begin
  Result := DirectoryExists(APath) or FileExists(APath) and
    (IsSupportedImage(APath) or SameText(ExtractFileExt(APath), '.pdf'));
end;

function LoadImageFile(const AFileName: string; out AImage: TFPCustomImage;
  out AError: string): Boolean;
var
  Reader: TFPCustomImageReader;
  Stream: TFileStream;
  Ext: string;
begin
  AImage := nil;
  AError := '';
  if not FileExists(AFileName) then
  begin
    AError := '文件不存在: ' + AFileName;
    Exit(False);
  end;
  Ext := LowerCase(ExtractFileExt(AFileName));
  if AnsiMatchText(Ext, ['.jpg', '.jpeg']) then Reader := TFPReaderJPEG.Create
  else if Ext = '.png' then Reader := TFPReaderPNG.Create
  else if Ext = '.bmp' then Reader := TFPReaderBMP.Create
  else if AnsiMatchText(Ext, ['.tif', '.tiff']) then Reader := TFPReaderTIFF.Create
  else if Ext = '.gif' then Reader := TFPReaderGIF.Create
  else
  begin
    AError := '不支持的图片格式: ' + Ext;
    Exit(False);
  end;

  Stream := nil;
  try
    AImage := TFPMemoryImage.Create(0, 0);
    Stream := TFileStream.Create(AFileName, fmOpenRead or fmShareDenyWrite);
    AImage.LoadFromStream(Stream, Reader);
    Result := True;
  except
    on E: Exception do
    begin
      FreeAndNil(AImage);
      AError := '读取图片失败: ' + E.Message;
      Result := False;
    end;
  end;
  Stream.Free;
  Reader.Free;
end;

function AddImagePage(ADoc: TScanDocument; const AFileName: string;
  out AError: string): Boolean;
var
  Img: TFPCustomImage;
  Page: TScanPage;
begin
  if not LoadImageFile(AFileName, Img, AError) then
    Exit(False);
  Page := TScanPage.Create;
  Page.Image := Img;
  Page.SourceName := AFileName;
  ADoc.AddPage(Page);
  Result := True;
end;

function LoadDocument(const APath: string; ADoc: TScanDocument;
  out AError: string): Boolean;
var
  NeedPwd: Boolean;
begin
  Result := LoadDocumentEx(APath, '', ADoc, AError, NeedPwd);
end;

function LoadDocumentEx(const APath, APassword: string; ADoc: TScanDocument;
  out AError: string; out ANeedPassword: Boolean): Boolean;
var
  SR: TSearchRec;
  Files: TStringList;
  I: Integer;
begin
  AError := '';
  ANeedPassword := False;
  ADoc.Clear;
  if DirectoryExists(APath) then
  begin
    Files := TStringList.Create;
    try
      Files.Sorted := True;
      if FindFirst(IncludeTrailingPathDelimiter(APath) + '*', faAnyFile, SR) = 0 then
      try
        repeat
          if ((SR.Attr and faDirectory) = 0) and IsSupportedImage(SR.Name) then
            Files.Add(IncludeTrailingPathDelimiter(APath) + SR.Name);
        until FindNext(SR) <> 0;
      finally
        FindClose(SR);
      end;
      if Files.Count = 0 then
      begin
        AError := '目录中没有支持的图片文件';
        Exit(False);
      end;
      ADoc.Kind := dkImages;
      ADoc.SourcePath := APath;
      for I := 0 to Files.Count - 1 do
        if not AddImagePage(ADoc, Files[I], AError) then
          Exit(False);
    finally
      Files.Free;
    end;
    Result := True;
  end
  else if FileExists(APath) then
  begin
    if SameText(ExtractFileExt(APath), '.pdf') then
    begin
      Result := LoadPdfDocumentEx(APath, APassword, ADoc, AError, ANeedPassword);
      if Result then
      begin
        ADoc.Kind := dkPdf;
        ADoc.SourcePath := APath;
      end;
    end
    else if IsSupportedImage(APath) then
    begin
      Result := AddImagePage(ADoc, APath, AError);
      if Result then
      begin
        ADoc.Kind := dkImages;
        ADoc.SourcePath := ExtractFilePath(APath);
      end;
    end
    else
    begin
      AError := '不支持的文件类型: ' + APath;
      Result := False;
    end;
  end
  else
  begin
    AError := '路径不存在: ' + APath;
    Result := False;
  end;
end;

end.
