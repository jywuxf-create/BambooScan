unit uPageModel;

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, fpimage, uGeometry;

type
  TDocumentKind = (dkUnknown, dkPdf, dkImages);

  { 单页扫描数据：原图、可编辑四角、倾斜角、矫正结果 }
  TScanPage = class
  private
    FImage: TFPCustomImage;
    FCorrected: TFPCustomImage;
    FSourceName: string;
    FPageIndex: Integer;
    FQuad: TQuad;
    FSkewAngle: Double;
    FIsUserEdited: Boolean;
    procedure SetImage(AImage: TFPCustomImage);
  public
    constructor Create;
    destructor Destroy; override;
    procedure ResetQuad(AMargin: Integer = 0);
    property Image: TFPCustomImage read FImage write SetImage;
    property Corrected: TFPCustomImage read FCorrected write FCorrected;
    property SourceName: string read FSourceName write FSourceName;
    property PageIndex: Integer read FPageIndex write FPageIndex;
    property Quad: TQuad read FQuad write FQuad;
    property SkewAngle: Double read FSkewAngle write FSkewAngle;
    property IsUserEdited: Boolean read FIsUserEdited write FIsUserEdited;
  end;

  { 多页文档容器：一个 PDF 或多个图片文件 }
  TScanDocument = class
  private
    FPages: TList;
    FSourcePath: string;
    FKind: TDocumentKind;
    function GetPageCount: Integer;
    function GetPage(AIndex: Integer): TScanPage;
  public
    constructor Create;
    destructor Destroy; override;
    procedure Clear;
    function AddPage(APage: TScanPage): Integer;
    property Pages: TList read FPages;
    property PageCount: Integer read GetPageCount;
    property Page[AIndex: Integer]: TScanPage read GetPage; default;
    property SourcePath: string read FSourcePath write FSourcePath;
    property Kind: TDocumentKind read FKind write FKind;
  end;

implementation

{ TScanPage }

constructor TScanPage.Create;
begin
  inherited Create;
  FImage := nil;
  FCorrected := nil;
  FPageIndex := -1;
  FSkewAngle := 0;
  FIsUserEdited := False;
end;

destructor TScanPage.Destroy;
begin
  FImage.Free;
  FCorrected.Free;
  inherited Destroy;
end;

procedure TScanPage.SetImage(AImage: TFPCustomImage);
begin
  FreeAndNil(FImage);
  FImage := AImage;
  if Assigned(FImage) then
    ResetQuad(0);
end;

procedure TScanPage.ResetQuad(AMargin: Integer);
begin
  if Assigned(FImage) then
    FQuad := DefaultQuad(FImage.Width, FImage.Height, AMargin)
  else
    FQuad := DefaultQuad(0, 0, 0);
  FSkewAngle := 0;
  FIsUserEdited := False;
end;

{ TScanDocument }

constructor TScanDocument.Create;
begin
  inherited Create;
  FPages := TList.Create;
  FKind := dkUnknown;
end;

destructor TScanDocument.Destroy;
begin
  Clear;
  FPages.Free;
  inherited Destroy;
end;

procedure TScanDocument.Clear;
var
  I: Integer;
begin
  for I := 0 to FPages.Count - 1 do
    TObject(FPages[I]).Free;
  FPages.Clear;
  FKind := dkUnknown;
  FSourcePath := '';
end;

function TScanDocument.AddPage(APage: TScanPage): Integer;
begin
  APage.PageIndex := FPages.Count;
  Result := FPages.Add(APage);
end;

function TScanDocument.GetPageCount: Integer;
begin
  Result := FPages.Count;
end;

function TScanDocument.GetPage(AIndex: Integer): TScanPage;
begin
  Result := TScanPage(FPages[AIndex]);
end;

end.
