unit uCamera;

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, Forms, Controls, StdCtrls, ExtCtrls, Graphics, Windows;

type
  TCameraDevice = record
    Index: Integer;
    Name: string;
    Version: string;
  end;
  TCameraDeviceArray = array of TCameraDevice;

  TCameraCaptureEvent = procedure(Sender: TObject; const AFileName: string) of object;

  { 电脑摄像头拍照窗口（Windows VfW / avicap32）：实时预览 + 拍照输出 BMP 文件 }
  TCameraForm = class(TForm)
  private
    FCamCombo: TComboBox;
    FPreviewPanel: TPanel;
    FHintLabel: TLabel;
    FTitleLabel: TLabel;
    FStatusLabel: TLabel;
    FBtnShoot, FBtnSettings, FBtnRefresh, FBtnClose: TButton;
    FDevices: TCameraDeviceArray;
    FStartTimer: TTimer;
    FHCam: HWND;
    FConnected: Boolean;
    FRefreshing: Boolean;
    FShooting: Boolean;
    FCaptureDir: string;
    FPreferredDevice: Integer;
    FOnCapture: TCameraCaptureEvent;
    FShootCount: Integer;
    procedure BuildUI;
    procedure RefreshDevices;
    procedure ConnectDevice(AIndex: Integer);
    procedure DisconnectDevice;
    procedure UpdateLayout;
    procedure FormShowEvent(Sender: TObject);
    procedure StartTimerTick(Sender: TObject);
    procedure FormHideEvent(Sender: TObject);
    procedure FormResizeEvent(Sender: TObject);
    procedure ShootClick(Sender: TObject);
    procedure SettingsClick(Sender: TObject);
    procedure RefreshClick(Sender: TObject);
    procedure CloseClick(Sender: TObject);
    procedure ComboChange(Sender: TObject);
    function SaveFrameToFile(const APath: string): Boolean;
  public
    constructor CreateNew(AOwner: TComponent; Num: Integer = 0); override;
    destructor Destroy; override;
    property OnCapture: TCameraCaptureEvent read FOnCapture write FOnCapture;
    property CaptureDir: string read FCaptureDir write FCaptureDir;
    property PreferredDevice: Integer read FPreferredDevice write FPreferredDevice;
    procedure SetStatusText(const S: string);
  end;

function EnumerateCameras: TCameraDeviceArray;
function CameraCount: Integer;

implementation

const
  WM_CAP_START = $0400;
  WM_CAP_UNICODE_START = $0400 + 100;
  WM_CAP_DRIVER_CONNECT = WM_CAP_START + 10;
  WM_CAP_DRIVER_DISCONNECT = WM_CAP_START + 11;
  WM_CAP_DLG_VIDEOFORMAT = WM_CAP_START + 41;
  WM_CAP_SET_PREVIEW = WM_CAP_START + 50;
  WM_CAP_SET_PREVIEWRATE = WM_CAP_START + 52;
  WM_CAP_SET_SCALE = WM_CAP_START + 53;
  WM_CAP_GRAB_FRAME = WM_CAP_START + 60;
  WM_CAP_GRAB_FRAME_NOSTOP = WM_CAP_START + 61;
  WM_CAP_FILE_SAVEDIBW = WM_CAP_UNICODE_START + 25;

  ColText = TColor($0037291F);
  ColMuted = TColor($00877569);

function capGetDriverDescriptionW(wDriverIndex: UINT; lpszName: PWideChar;
  cbName: Integer; lpszVer: PWideChar; cbVer: Integer): BOOL; stdcall;
  external 'avicap32.dll' name 'capGetDriverDescriptionW';

function capCreateCaptureWindowW(lpszWindowName: PWideChar; dwStyle: DWORD;
  x, y, nWidth, nHeight: Integer; hwndParent: HWND; nID: Integer): HWND; stdcall;
  external 'avicap32.dll' name 'capCreateCaptureWindowW';

function WideBufToStr(const ABuf: array of WideChar): string;
var
  S: UnicodeString;
begin
  S := PWideChar(@ABuf[0]);
  Result := string(UTF8Encode(S));
end;

function EnumerateCameras: TCameraDeviceArray;
const
  MaxDevices = 16;
var
  I: Integer;
  NameBuf, VerBuf: array[0..255] of WideChar;
begin
  Result := nil;
  for I := 0 to MaxDevices - 1 do
  begin
    FillChar(NameBuf, SizeOf(NameBuf), 0);
    FillChar(VerBuf, SizeOf(VerBuf), 0);
    if not capGetDriverDescriptionW(I, @NameBuf[0], 256, @VerBuf[0], 256) then
      Break;
    SetLength(Result, Length(Result) + 1);
    Result[High(Result)].Index := I;
    Result[High(Result)].Name := WideBufToStr(NameBuf);
    Result[High(Result)].Version := WideBufToStr(VerBuf);
  end;
end;

function CameraCount: Integer;
begin
  Result := Length(EnumerateCameras);
end;

function FileBytes(const APath: string): Int64;
var
  FS: TFileStream;
begin
  Result := 0;
  if not FileExists(APath) then Exit;
  try
    FS := TFileStream.Create(APath, fmOpenRead or fmShareDenyNone);
    try
      Result := FS.Size;
    finally
      FS.Free;
    end;
  except
    Result := 0;
  end;
end;

{ TCameraForm }

constructor TCameraForm.CreateNew(AOwner: TComponent; Num: Integer);
begin
  inherited CreateNew(AOwner, Num);
  FCaptureDir := IncludeTrailingPathDelimiter(ExtractFilePath(ParamStr(0))) + 'camera_captures';
  FHCam := 0;
  FStartTimer := nil;
  FConnected := False;
  FRefreshing := False;
  FShooting := False;
  FShootCount := 0;
  BuildUI;
end;

destructor TCameraForm.Destroy;
begin
  if FStartTimer <> nil then
  begin
    FStartTimer.Enabled := False;
    FStartTimer.OnTimer := nil;
  end;
  DisconnectDevice;
  inherited Destroy;
end;

procedure TCameraForm.BuildUI;
begin
  Caption := '电脑摄像头扫描';
  BorderStyle := bsDialog;
  Position := poMainFormCenter;
  Color := clWhite;
  Font.Name := 'Microsoft YaHei UI';
  Font.Height := -14;
  ClientWidth := 720;
  ClientHeight := 648;
  OnShow := @FormShowEvent;
  OnHide := @FormHideEvent;
  OnResize := @FormResizeEvent;

  FTitleLabel := TLabel.Create(Self);
  FTitleLabel.Parent := Self;
  FTitleLabel.AutoSize := False;
  FTitleLabel.SetBounds(20, 12, 680, 24);
  FTitleLabel.Font.Height := -16;
  FTitleLabel.Font.Style := [fsBold];
  FTitleLabel.Font.Color := ColText;
  FTitleLabel.Caption := '电脑摄像头 → 拍照录入';

  FCamCombo := TComboBox.Create(Self);
  FCamCombo.Parent := Self;
  FCamCombo.SetBounds(20, 44, 430, 28);
  FCamCombo.Style := csDropDownList;
  FCamCombo.OnChange := @ComboChange;

  FBtnRefresh := TButton.Create(Self);
  FBtnRefresh.Parent := Self;
  FBtnRefresh.SetBounds(458, 43, 70, 30);
  FBtnRefresh.Caption := '刷新';
  FBtnRefresh.OnClick := @RefreshClick;

  FBtnSettings := TButton.Create(Self);
  FBtnSettings.Parent := Self;
  FBtnSettings.SetBounds(536, 43, 128, 30);
  FBtnSettings.Caption := '分辨率设置…';
  FBtnSettings.OnClick := @SettingsClick;

  FPreviewPanel := TPanel.Create(Self);
  FPreviewPanel.Parent := Self;
  FPreviewPanel.SetBounds(20, 84, 680, 452);
  FPreviewPanel.BevelOuter := bvNone;
  FPreviewPanel.Color := clBlack;
  FPreviewPanel.Align := alNone;

  FHintLabel := TLabel.Create(Self);
  FHintLabel.Parent := FPreviewPanel;
  FHintLabel.AutoSize := False;
  FHintLabel.WordWrap := True;
  FHintLabel.Alignment := taCenter;
  FHintLabel.SetBounds(20, 180, 640, 100);
  FHintLabel.Font.Height := -15;
  FHintLabel.Font.Color := clSilver;
  FHintLabel.Caption := '正在检测摄像头…';
  FHintLabel.Visible := False;

  FStatusLabel := TLabel.Create(Self);
  FStatusLabel.Parent := Self;
  FStatusLabel.AutoSize := False;
  FStatusLabel.WordWrap := True;
  FStatusLabel.SetBounds(20, 546, 680, 44);
  FStatusLabel.Font.Height := -13;
  FStatusLabel.Font.Color := ColMuted;
  FStatusLabel.Caption := '提示：点击「拍照并导入工作台」后会自动加入当前文档并完成转正、透视拉正与纸张展平，可连续拍摄多页。';

  FBtnShoot := TButton.Create(Self);
  FBtnShoot.Parent := Self;
  FBtnShoot.SetBounds(20, 598, 220, 38);
  FBtnShoot.Caption := '拍照并导入工作台';
  FBtnShoot.Font.Style := [fsBold];
  FBtnShoot.Enabled := False;
  FBtnShoot.OnClick := @ShootClick;

  FBtnClose := TButton.Create(Self);
  FBtnClose.Parent := Self;
  FBtnClose.SetBounds(610, 598, 90, 38);
  FBtnClose.Caption := '关闭';
  FBtnClose.Cancel := True;
  FBtnClose.OnClick := @CloseClick;
end;

procedure TCameraForm.SetStatusText(const S: string);
begin
  if FStatusLabel <> nil then FStatusLabel.Caption := S;
end;

procedure TCameraForm.CloseClick(Sender: TObject);
begin
  Hide;
end;

procedure TCameraForm.UpdateLayout;
begin
  if (FPreviewPanel = nil) or (FHintLabel = nil) then Exit;
  if FHCam <> 0 then
    MoveWindow(FHCam, 0, 0, FPreviewPanel.ClientWidth, FPreviewPanel.ClientHeight, True);
  FHintLabel.SetBounds(20, Max(20, FPreviewPanel.ClientHeight div 2 - 50),
    Max(100, FPreviewPanel.ClientWidth - 40), 110);
end;

procedure TCameraForm.FormResizeEvent(Sender: TObject);
begin
  UpdateLayout;
end;

procedure TCameraForm.RefreshDevices;
var
  I: Integer;
begin
  FRefreshing := True;
  try
    DisconnectDevice;
    FDevices := EnumerateCameras;
    FCamCombo.Items.Clear;
    for I := 0 to High(FDevices) do
      FCamCombo.Items.Add(Format('%d. %s', [I + 1, FDevices[I].Name]));
    if Length(FDevices) = 0 then
    begin
      FCamCombo.ItemIndex := -1;
      FHintLabel.Caption := '未检测到本机摄像头。' + sLineBreak +
        '请确认摄像头已连接且驱动正常（可外接 USB 摄像头），' + sLineBreak +
        '也可以使用「多端输入」里的手机拍照。';
      FHintLabel.Visible := True;
      FBtnShoot.Enabled := False;
      FBtnSettings.Enabled := False;
      SetStatusText('未检测到摄像头。可点击「刷新」重新检测，或改用手机扫描上传。');
    end
    else
    begin
      if (FPreferredDevice >= 0) and (FPreferredDevice <= High(FDevices)) then
        FCamCombo.ItemIndex := FPreferredDevice
      else
        FCamCombo.ItemIndex := 0;
      FBtnSettings.Enabled := True;
    end;
  finally
    FRefreshing := False;
  end;
  if Length(FDevices) > 0 then
    ConnectDevice(FCamCombo.ItemIndex);
end;

procedure TCameraForm.FormShowEvent(Sender: TObject);
begin
  { 等窗口显示后再连接，驱动弹出的「视频源」选择框不会挡住本窗口 }
  if FStartTimer = nil then
  begin
    FStartTimer := TTimer.Create(Self);
    FStartTimer.Interval := 150;
    FStartTimer.OnTimer := @StartTimerTick;
  end;
  FStartTimer.Enabled := True;
  SetStatusText('正在检测并连接摄像头…（若系统弹出「视频源」窗口，请选择视频设备或输入并点「确定」）');
end;

procedure TCameraForm.StartTimerTick(Sender: TObject);
begin
  FStartTimer.Enabled := False;
  RefreshDevices;
end;

procedure TCameraForm.FormHideEvent(Sender: TObject);
begin
  if FStartTimer <> nil then FStartTimer.Enabled := False;
  DisconnectDevice;
end;

procedure TCameraForm.DisconnectDevice;
begin
  if FHCam <> 0 then
  begin
    if FConnected then
    begin
      SendMessageW(FHCam, WM_CAP_SET_PREVIEW, 0, 0);
      SendMessageW(FHCam, WM_CAP_DRIVER_DISCONNECT, 0, 0);
    end;
    DestroyWindow(FHCam);
    FHCam := 0;
  end;
  FConnected := False;
  if FBtnShoot <> nil then FBtnShoot.Enabled := False;
  if FBtnSettings <> nil then FBtnSettings.Enabled := False;
end;

procedure TCameraForm.ConnectDevice(AIndex: Integer);
var
  W, H: Integer;
begin
  DisconnectDevice;
  if (AIndex < 0) or (AIndex > High(FDevices)) then Exit;
  if FPreviewPanel = nil then Exit;
  W := Max(160, FPreviewPanel.ClientWidth);
  H := Max(120, FPreviewPanel.ClientHeight);
  FHCam := capCreateCaptureWindowW(PWideChar(WideString('PageStraightenCam')),
    WS_CHILD or WS_VISIBLE or WS_CLIPCHILDREN, 0, 0, W, H,
    FPreviewPanel.Handle, 0);
  if FHCam = 0 then
  begin
    FHintLabel.Caption := '无法创建摄像头预览窗口。';
    FHintLabel.Visible := True;
    SetStatusText('无法创建摄像头预览窗口，请点击「刷新」重试。');
    Exit;
  end;
  if SendMessageW(FHCam, WM_CAP_DRIVER_CONNECT, FDevices[AIndex].Index, 0) = 0 then
  begin
    DestroyWindow(FHCam);
    FHCam := 0;
    FHintLabel.Caption := '无法连接摄像头。' + sLineBreak +
      '若弹出「视频源」窗口，请选择视频设备/输入并点「确定」；' + sLineBreak +
      '仍失败请关闭占用摄像头的程序后点「刷新」。';
    FHintLabel.Visible := True;
    SetStatusText('连接摄像头失败，请关闭占用摄像头的程序后点击「刷新」；弹出「视频源」时请选择设备并确定。');
    Exit;
  end;
  FConnected := True;
  SendMessageW(FHCam, WM_CAP_SET_PREVIEWRATE, 30, 0);
  SendMessageW(FHCam, WM_CAP_SET_SCALE, 1, 0);
  SendMessageW(FHCam, WM_CAP_SET_PREVIEW, 1, 0);
  UpdateLayout;
  FHintLabel.Visible := False;
  if FBtnShoot <> nil then FBtnShoot.Enabled := True;
  if FBtnSettings <> nil then FBtnSettings.Enabled := True;
  SetStatusText('摄像头已连接。将文档放平稳后点击「拍照并导入工作台」；默认分辨率偏低时请点「分辨率设置…」选择 1920×1080 等高清格式。');
end;

procedure TCameraForm.ComboChange(Sender: TObject);
begin
  if FRefreshing then Exit;
  if FCamCombo.ItemIndex >= 0 then
    ConnectDevice(FCamCombo.ItemIndex);
end;

procedure TCameraForm.RefreshClick(Sender: TObject);
begin
  RefreshDevices;
end;

procedure TCameraForm.SettingsClick(Sender: TObject);
begin
  if FConnected and (FHCam <> 0) then
    SendMessageW(FHCam, WM_CAP_DLG_VIDEOFORMAT, 0, 0);
end;

function TCameraForm.SaveFrameToFile(const APath: string): Boolean;
var
  W: WideString;
  Res: LRESULT;
  Tries: Integer;
begin
  Result := False;
  if (not FConnected) or (FHCam = 0) then Exit;
  W := WideString(APath);
  for Tries := 1 to 3 do
  begin
    SysUtils.DeleteFile(APath);
    SendMessageW(FHCam, WM_CAP_GRAB_FRAME_NOSTOP, 0, 0);
    Sleep(120);
    Res := SendMessageW(FHCam, WM_CAP_FILE_SAVEDIBW, 0, LPARAM(PWideChar(W)));
    if (Res <> 0) and (FileBytes(APath) > 512) then
      Exit(True);
    { 回退：暂停预览抓帧后再恢复预览 }
    SendMessageW(FHCam, WM_CAP_SET_PREVIEW, 0, 0);
    SendMessageW(FHCam, WM_CAP_GRAB_FRAME, 0, 0);
    Sleep(120);
    Res := SendMessageW(FHCam, WM_CAP_FILE_SAVEDIBW, 0, LPARAM(PWideChar(W)));
    SendMessageW(FHCam, WM_CAP_SET_PREVIEW, 1, 0);
    if FileExists(APath) and (FileBytes(APath) > 512) then
      Exit(True);
    Sleep(80);
  end;
end;

procedure TCameraForm.ShootClick(Sender: TObject);
var
  Dir, Path: string;
begin
  if (not FConnected) or FShooting then Exit;
  FShooting := True;
  try
    Dir := ExcludeTrailingPathDelimiter(FCaptureDir);
    if not DirectoryExists(Dir) then ForceDirectories(Dir);
    Path := IncludeTrailingPathDelimiter(Dir) + 'camera_' +
      FormatDateTime('yyyymmdd_hhnnss_zzz', Now) + '.bmp';
    if not SaveFrameToFile(Path) then
    begin
      SetStatusText('拍照失败：未能从摄像头读取画面，请稍候重试或重新选择摄像头。');
      Exit;
    end;
    Inc(FShootCount);
    SetStatusText(Format('已拍摄第 %d 张，正在导入工作台并自动校正…', [FShootCount]));
    if Assigned(FOnCapture) then
      FOnCapture(Self, Path);
  finally
    FShooting := False;
  end;
end;

end.
