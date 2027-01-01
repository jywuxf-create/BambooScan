unit uBatch;

{$mode objfpc}{$H+}

interface

uses
  fpimage, uGeometry, uCorrector, uPageModel;

type
  TBatchProgressEvent = procedure(Sender: TObject; APageIndex, APageCount: Integer;
    const AFileName: string) of object;

  TBatchOptions = record
    InputPath: string;             // PDF 文件 / 图片文件 / 图片目录
    OutputDir: string;             // 输出目录
    FilePrefix: string;            // 输出文件名前缀
    Settings: TCorrectionSettings; // 校直参数
    EnableDewarp: Boolean;         // 自动检测并展平弯曲纸张
    MergeToPdf: Boolean;           // True = 合并输出单份 PDF
    ThreadCount: Integer;          // 并行工作线程数（1 = 单线程）
    DirectProgress: Boolean;       // True = 进度回调直接在 worker 线程触发（非 LCL 宿主/共享库用），不做 Synchronize
  end;

{ 批量处理：加载 -> 并行逐页检测/矫正/展平 -> 导出，逐页回调进度 }
function RunBatch(const AOptions: TBatchOptions;
  AProgress: TBatchProgressEvent; out AError: string): Boolean;

implementation

uses
  Classes, SysUtils, SyncObjs, Math, uDewarp, uExporter, uLoaders;

type
  TResultArray = array of TFPCustomImage;
  PResultArray = ^TResultArray;
  PBatchOptions = ^TBatchOptions;
  PInt = ^Integer;

  TBatchWorker = class(TThread)
  private
    FDoc: TScanDocument;
    FOpts: PBatchOptions;
    FResults: PResultArray;
    FNextIndex: PInt;
    FLock: TCriticalSection;
    FProgress: TBatchProgressEvent;
    FProgIdx, FProgCount: Integer;
    FProgName: string;
    FFailed: Boolean;
    procedure CallProgress;
  protected
    procedure Execute; override;
  public
    constructor Create(ADoc: TScanDocument; AOpts: PBatchOptions;
      AResults: PResultArray; ANext: PInt; ALock: TCriticalSection;
      AProgress: TBatchProgressEvent);
    property Failed: Boolean read FFailed;
  end;

constructor TBatchWorker.Create(ADoc: TScanDocument; AOpts: PBatchOptions;
  AResults: PResultArray; ANext: PInt; ALock: TCriticalSection;
  AProgress: TBatchProgressEvent);
begin
  inherited Create(True);
  FreeOnTerminate := False;
  FDoc := ADoc;
  FOpts := AOpts;
  FResults := AResults;
  FNextIndex := ANext;
  FLock := ALock;
  FProgress := AProgress;
  FFailed := False;
end;

procedure TBatchWorker.CallProgress;
begin
  if Assigned(FProgress) then
    FProgress(Self, FProgIdx, FProgCount, FProgName);
end;

procedure TBatchWorker.Execute;
var
  Idx, I: Integer;
  Page: TScanPage;
  Opts: TBatchOptions;
  Img, Warped: TFPCustomImage;
  Q: TQuad;
  Curve: TCurveCoeffs;
  DW: TDewarpSettings;
begin
  while not Terminated do
  begin
    FLock.Enter;
    try
      Idx := FNextIndex^;
      if Idx < FDoc.PageCount then
        Inc(FNextIndex^);
    finally
      FLock.Leave;
    end;
    if Idx >= FDoc.PageCount then
      Break;

    try
      Page := FDoc[Idx];
      Opts := FOpts^;
      // 倾斜角须在可能发生的 90° 转正之后估算，交由 CorrectPage 内部完成
      Opts.Settings.ManualAngle := 0;
      if AutoDetectQuad(Page.Image, Q) then
        Page.Quad := Q;

      if not CorrectPage(Page, Opts.Settings, Img) then
      begin
        FFailed := True;
        Exit;
      end;

      if Opts.EnableDewarp and EstimatePageCurvature(Img, Curve) then
      begin
        DW := DefaultDewarpSettings;
        DW.AutoCrop := Opts.Settings.AutoCrop;
        DW.MarginPx := Opts.Settings.MarginPx;
        Warped := DewarpImage(Img, Curve, DW);
        Img.Free;
        Img := Warped;
      end;

      FLock.Enter;
      try
        FResults^[Idx] := Img;
      finally
        FLock.Leave;
      end;

      if Assigned(FProgress) then
      begin
        FProgIdx := Idx + 1;
        FProgCount := FDoc.PageCount;
        FProgName := Page.SourceName;
        if Opts.DirectProgress then
          CallProgress
        else
          Synchronize(@CallProgress);
      end;
    except
      FFailed := True;
      Exit;
    end;
  end;
end;

function RunBatch(const AOptions: TBatchOptions;
  AProgress: TBatchProgressEvent; out AError: string): Boolean;
var
  Doc: TScanDocument;
  Results: TResultArray;
  Workers: array of TBatchWorker;
  Lock: TCriticalSection;
  NextIdx, ThreadCount, I: Integer;
  Opts: TBatchOptions;
  OutFile: string;
begin
  AError := '';
  Result := False;
  if AOptions.OutputDir = '' then
  begin
    AError := '请指定输出目录';
    Exit;
  end;
  ForceDirectories(AOptions.OutputDir);

  Doc := TScanDocument.Create;
  try
    if not LoadDocument(AOptions.InputPath, Doc, AError) then
      Exit;
    if Doc.PageCount = 0 then
    begin
      AError := '没有可处理的页面';
      Exit;
    end;

    Opts := AOptions;
    SetLength(Results, Doc.PageCount);
    NextIdx := 0;
    ThreadCount := Max(1, Min(Opts.ThreadCount, Doc.PageCount));
    Lock := TCriticalSection.Create;
    SetLength(Workers, ThreadCount);
    try
      for I := 0 to ThreadCount - 1 do
        Workers[I] := TBatchWorker.Create(Doc, @Opts, @Results,
          @NextIdx, Lock, AProgress);
      try
        for I := 0 to ThreadCount - 1 do
          Workers[I].Start;
        for I := 0 to ThreadCount - 1 do
          Workers[I].WaitFor;
        for I := 0 to ThreadCount - 1 do
          if Workers[I].Failed then
          begin
            AError := '部分页面处理失败';
            Exit;
          end;
      finally
        for I := 0 to ThreadCount - 1 do
          Workers[I].Free;
      end;

      for I := 0 to Doc.PageCount - 1 do
        if Results[I] = nil then
        begin
          AError := '第 ' + IntToStr(I + 1) + ' 页无处理结果';
          Exit;
        end;

      for I := 0 to Doc.PageCount - 1 do
      begin
        OutFile := IncludeTrailingPathDelimiter(Opts.OutputDir) +
          Opts.FilePrefix + Format('%.4d', [I + 1]) + '.png';
        if not SaveImageAsFile(Results[I], OutFile, AError) then
          Exit;
      end;

      if Opts.MergeToPdf then
      begin
        for I := 0 to Doc.PageCount - 1 do
          Doc[I].Corrected := Results[I];
        if not SaveDocumentAsPdf(Doc, IncludeTrailingPathDelimiter(Opts.OutputDir) +
          Opts.FilePrefix + '.pdf', AError) then
        begin
          for I := 0 to Doc.PageCount - 1 do
            Doc[I].Corrected := nil;
          Exit;
        end;
        for I := 0 to Doc.PageCount - 1 do
          Doc[I].Corrected := nil;
      end;
      Result := True;
    finally
      for I := 0 to Doc.PageCount - 1 do
        Results[I].Free;
      Lock.Free;
    end;
  finally
    Doc.Free;
  end;
end;

end.
