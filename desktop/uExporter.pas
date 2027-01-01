unit uExporter;

{$mode objfpc}{$H+}

interface

uses
  SysUtils, fpimage, uPageModel;

{ 将单页结果保存为 PNG/JPG/BMP/TIFF }
function SaveImageAsFile(AImage: TFPCustomImage; const AOutFile: string;
  out AError: string): Boolean;

{ 将整份多页文档合并导出为 PDF（按 ADpi 计算物理页面尺寸，默认 300 DPI） }
function SaveDocumentAsPdf(ADoc: TScanDocument; const AOutFile: string;
  out AError: string; ADpi: Double = 300): Boolean;

implementation

uses
  Classes, Math, StrUtils, fppdf, fpwritejpeg, fpwritepng, fpwritebmp, fpwritetiff;

function SaveImageAsFile(AImage: TFPCustomImage; const AOutFile: string;
  out AError: string): Boolean;
var
  Writer: TFPCustomImageWriter;
  Stream: TFileStream;
  Ext: string;
begin
  AError := '';
  if AImage = nil then
  begin
    AError := '没有可导出的图像';
    Exit(False);
  end;
  Ext := LowerCase(ExtractFileExt(AOutFile));
  if AnsiMatchText(Ext, ['.jpg', '.jpeg']) then Writer := TFPWriterJPEG.Create
  else if Ext = '.png' then Writer := TFPWriterPNG.Create
  else if Ext = '.bmp' then Writer := TFPWriterBMP.Create
  else if AnsiMatchText(Ext, ['.tif', '.tiff']) then Writer := TFPWriterTIFF.Create
  else
  begin
    AError := '不支持的导出格式: ' + Ext;
    Exit(False);
  end;

  Stream := nil;
  try
    ForceDirectories(ExtractFilePath(AOutFile));
    Stream := TFileStream.Create(AOutFile, fmCreate);
    AImage.SaveToStream(Stream, Writer);
    Result := True;
  except
    on E: Exception do
    begin
      AError := '导出失败: ' + E.Message;
      Result := False;
    end;
  end;
  Stream.Free;
  Writer.Free;
end;

function SaveDocumentAsPdf(ADoc: TScanDocument; const AOutFile: string;
  out AError: string; ADpi: Double): Boolean;
var
  Pdf: TPDFDocument;
  Sec: TPDFSection;
  Page: TPDFPage;
  Item: TPDFImageItem;
  PP: TPDFPaper;
  Img: TFPCustomImage;
  I, ImgIdx: Integer;
  Wpt, Hpt: Double;
begin
  AError := '';
  Result := False;
  if (ADoc = nil) or (ADoc.PageCount = 0) then
  begin
    AError := '没有可导出的页面';
    Exit;
  end;
  if ADpi < 36 then ADpi := 300;

  Pdf := TPDFDocument.Create(nil);
  try
    try
      Pdf.Options := [poPageOriginAtTop, poCompressImages, poNoEmbeddedFonts];
      Pdf.StartDocument;
      Sec := Pdf.Sections.AddSection;
      for I := 0 to ADoc.PageCount - 1 do
      begin
        Img := ADoc[I].Corrected;
        if Img = nil then
          Img := ADoc[I].Image;
        if Img = nil then
          Continue;

        Item := Pdf.Images.AddImageItem;
        Item.OwnsImage := False;
        Item.Image := Img;
        ImgIdx := Item.Index;

        Page := Pdf.Pages.AddPage;
        Sec.AddPage(Page);
        Wpt := Img.Width * 72.0 / ADpi;
        Hpt := Img.Height * 72.0 / ADpi;
        PP.W := Max(1, Round(Wpt));
        PP.H := Max(1, Round(Hpt));
        Page.PaperType := ptCustom;
        Page.Paper := PP;
        Page.UnitOfMeasure := uomPixels;

        // poPageOriginAtTop 下 Y 为顶边坐标；传 PP.H 使 PDF 内变换的 f=0，图像正好落在 MediaBox 内
        Page.DrawImageRawSize(0, PP.H, PP.W, PP.H, ImgIdx);
      end;
      if Pdf.Pages.Count = 0 then
      begin
        AError := '文档中没有有效图像';
        Exit;
      end;
      ForceDirectories(ExtractFilePath(AOutFile));
      Pdf.SaveToFile(AOutFile);
      Result := True;
    except
      on E: Exception do
        AError := 'PDF 导出失败: ' + E.Message;
    end;
  finally
    Pdf.Free;
  end;
end;

end.
