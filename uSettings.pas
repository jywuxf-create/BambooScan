unit uSettings;

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, Forms;

const
  { 软件信息（设置中心「关于」页与菜单「关于」共用） }
  AppName = 'PageStraighten';
  AppVersion = '2.1.0';
  AppAuthor = '日尧';
  AppQQ = '32803929';
  AppEmail = '32802929@qq.com';

type
  { 应用配置（保存到程序目录 settings.ini；蓝牙目录/开关同步写入 input.ini） }
  TAppConfig = record
    OutputDir: string;          // 默认输出目录（PDF / 图片 / OCR 表格导出）
    ArchiveDir: string;         // 归档库根目录（由主程序与 archive.ini 同步）
    ThreadCount: Integer;       // 批量处理线程数
    MergePdf: Boolean;          // 批量处理合并为 PDF
    CorrectionMode: Integer;    // 默认校正方式：0 旋转校直 / 1 透视矫正 / 2 旋转 + 透视
    CameraDevice: Integer;      // 默认摄像头序号（0 起）
    CameraCaptureDir: string;   // 摄像头拍照暂存目录
    BluetoothEnabled: Boolean;  // 是否启用蓝牙 / 文件夹自动接收
    BluetoothDir: string;       // 蓝牙接收文件夹
    OneKeyAutoRotate: Boolean;  // 一键处理：自动转正 90/180/270
    OneKeyAutoQuad: Boolean;    // 一键处理：自动检测页面四角
    OneKeyDeskew: Boolean;      // 一键处理：旋转校直（去倾斜）
    OneKeyDewarp: Boolean;      // 一键处理：纸张弯曲展平
    OneKeyRemoveBg: Boolean;    // 一键处理：四边去背景
    OneKeyAutoCrop: Boolean;    // 一键处理：按墨迹裁白边
    PhoneNewDoc: Boolean;       // 手机上传是否新建文档（不追加到当前文档）
  end;

  { 设置中心「文档工具箱」里的操作，由主窗口针对当前页执行 }
  TDocToolAction = (dtAutoDetect, dtStraighten, dtPerspective, dtDewarp, dtAutoFix,
    dtRemoveBg, dtRotate90, dtRotate180, dtCompare, dtReset, dtSaveArchive,
    dtSavePdf, dtSaveImage, dtExport, dtOCR, dtAnnot, dtShape, dtSeal, dtSign);
  TDocToolEvent = procedure(AAction: TDocToolAction) of object;

function DefaultAppConfig: TAppConfig;
function SettingsIniPath: string;
function LoadAppConfig: TAppConfig;
procedure SaveAppConfig(const ACfg: TAppConfig);
{ 打开「设置中心」模态窗口；点保存返回 True 并回写 ACfg，取消返回 False。
  「文档工具箱」页的按钮通过 AOnTool 回调主窗口执行当前页操作。 }
function ShowSettingsCenter(AOwner: TComponent; var ACfg: TAppConfig;
  AOnTool: TDocToolEvent = nil): Boolean;

implementation

uses
  Controls, StdCtrls, ExtCtrls, Graphics, Dialogs, IniFiles, ComCtrls, Math,
  Clipbrd, fpimage, IntfGraphics, uCamera, uFlatButton, uSponsorQr;

function ExeDir: string;
begin
  Result := IncludeTrailingPathDelimiter(ExtractFilePath(ParamStr(0)));
end;

function SettingsIniPath: string;
begin
  Result := ExeDir + 'settings.ini';
end;

function InputIniPath: string;
begin
  Result := ExeDir + 'input.ini';
end;

function DefaultAppConfig: TAppConfig;
begin
  Result.OutputDir := ExeDir + 'output';
  Result.ArchiveDir := '';
  Result.ThreadCount := 4;
  Result.MergePdf := True;
  Result.CorrectionMode := 0;
  Result.CameraDevice := 0;
  Result.CameraCaptureDir := ExeDir + 'camera_captures';
  Result.BluetoothEnabled := True;
  Result.BluetoothDir := '';
  Result.OneKeyAutoRotate := True;
  Result.OneKeyAutoQuad := True;
  Result.OneKeyDeskew := True;
  Result.OneKeyDewarp := True;
  Result.OneKeyRemoveBg := True;
  Result.OneKeyAutoCrop := False;
  Result.PhoneNewDoc := False;
end;

function LoadAppConfig: TAppConfig;
var
  Ini: TIniFile;
  S: string;
begin
  Result := DefaultAppConfig;
  if FileExists(SettingsIniPath) then
  begin
    Ini := TIniFile.Create(SettingsIniPath);
    try
      Result.OutputDir := Trim(Ini.ReadString('general', 'OutputDir', Result.OutputDir));
      Result.ThreadCount := Ini.ReadInteger('general', 'ThreadCount', Result.ThreadCount);
      Result.MergePdf := Ini.ReadBool('general', 'MergePdf', Result.MergePdf);
      Result.CorrectionMode := Ini.ReadInteger('general', 'Mode', Result.CorrectionMode);
      Result.CameraDevice := Ini.ReadInteger('camera', 'Device', Result.CameraDevice);
      S := Trim(Ini.ReadString('camera', 'CaptureDir', ''));
      if S <> '' then Result.CameraCaptureDir := S;
      Result.OneKeyAutoRotate := Ini.ReadBool('autofix', 'AutoRotate', Result.OneKeyAutoRotate);
      Result.OneKeyAutoQuad := Ini.ReadBool('autofix', 'AutoQuad', Result.OneKeyAutoQuad);
      Result.OneKeyDeskew := Ini.ReadBool('autofix', 'Deskew', Result.OneKeyDeskew);
      Result.OneKeyDewarp := Ini.ReadBool('autofix', 'Dewarp', Result.OneKeyDewarp);
      Result.OneKeyRemoveBg := Ini.ReadBool('autofix', 'RemoveBackground', Result.OneKeyRemoveBg);
      Result.OneKeyAutoCrop := Ini.ReadBool('autofix', 'AutoCrop', Result.OneKeyAutoCrop);
    finally
      Ini.Free;
    end;
  end;
  if FileExists(InputIniPath) then
  begin
    Ini := TIniFile.Create(InputIniPath);
    try
      Result.BluetoothDir := Trim(Ini.ReadString('bluetooth', 'Dir', ''));
      Result.BluetoothEnabled := Ini.ReadBool('bluetooth', 'Enabled', Result.BluetoothEnabled);
      Result.PhoneNewDoc := Ini.ReadBool('input', 'PhoneNewDoc', Result.PhoneNewDoc);
    finally
      Ini.Free;
    end;
  end;
  if Result.ThreadCount < 1 then Result.ThreadCount := 1;
  if Result.ThreadCount > 32 then Result.ThreadCount := 32;
  if (Result.CorrectionMode < 0) or (Result.CorrectionMode > 2) then Result.CorrectionMode := 0;
  if Result.CameraDevice < 0 then Result.CameraDevice := 0;
end;

procedure SaveAppConfig(const ACfg: TAppConfig);
var
  Ini: TIniFile;
begin
  Ini := TIniFile.Create(SettingsIniPath);
  try
    Ini.WriteString('general', 'OutputDir', ACfg.OutputDir);
    Ini.WriteInteger('general', 'ThreadCount', ACfg.ThreadCount);
    Ini.WriteBool('general', 'MergePdf', ACfg.MergePdf);
    Ini.WriteInteger('general', 'Mode', ACfg.CorrectionMode);
    Ini.WriteInteger('camera', 'Device', ACfg.CameraDevice);
    Ini.WriteString('camera', 'CaptureDir', ACfg.CameraCaptureDir);
    Ini.WriteBool('autofix', 'AutoRotate', ACfg.OneKeyAutoRotate);
    Ini.WriteBool('autofix', 'AutoQuad', ACfg.OneKeyAutoQuad);
    Ini.WriteBool('autofix', 'Deskew', ACfg.OneKeyDeskew);
    Ini.WriteBool('autofix', 'Dewarp', ACfg.OneKeyDewarp);
    Ini.WriteBool('autofix', 'RemoveBackground', ACfg.OneKeyRemoveBg);
    Ini.WriteBool('autofix', 'AutoCrop', ACfg.OneKeyAutoCrop);
  finally
    Ini.Free;
  end;
  Ini := TIniFile.Create(InputIniPath);
  try
    Ini.WriteString('bluetooth', 'Dir', ACfg.BluetoothDir);
    Ini.WriteBool('bluetooth', 'Enabled', ACfg.BluetoothEnabled);
    Ini.WriteBool('input', 'PhoneNewDoc', ACfg.PhoneNewDoc);
  finally
    Ini.Free;
  end;
end;

{ ==================== 设置中心窗口 ==================== }

type
  TSettingsForm = class(TForm)
  private
    FCfg: TAppConfig;
    FCamDevs: TCameraDeviceArray;
    FOnTool: TDocToolEvent;
    FTabs: TPageControl;
    FEdtOut, FEdtArchive, FEdtThreads, FEdtCamDir, FEdtBtDir: TEdit;
    FCmbCam, FCmbMode: TComboBox;
    FLblCam: TLabel;
    FChkMerge, FChkBtEnabled: TCheckBox;
    FChkRot, FChkQuad, FChkDeskew, FChkDewarp, FChkRbg, FChkCrop: TCheckBox;
    FQrBox: TPaintBox;
    FLogoAbout: TPaintBox;
    FQrImg: TFPCustomImage;
    FLblCopied: TLabel;
    FAboutQQ, FAboutEmail: string;
    procedure BuildUI;
    procedure QrBoxPaint(Sender: TObject);
    procedure QrBoxClick(Sender: TObject);
    procedure QrPreviewPaint(Sender: TObject);
    procedure QrPreviewClick(Sender: TObject);
    procedure AboutLogoPaint(Sender: TObject);
    procedure CopyAboutClick(Sender: TObject);
    function MakeToolButton(AParent: TWinControl; X, Y, W, H: Integer;
      const ACaption: string; AAction: TDocToolAction): TFlatButton;
    procedure ToolClick(Sender: TObject);
    procedure FillCams(APreferred: Integer);
    procedure RefreshCamClick(Sender: TObject);
    procedure BrowseOutClick(Sender: TObject);
    procedure BrowseArchiveClick(Sender: TObject);
    procedure BrowseCamDirClick(Sender: TObject);
    procedure BrowseBtClick(Sender: TObject);
    procedure DefaultClick(Sender: TObject);
  public
    constructor CreateNew(AOwner: TComponent; Num: Integer = 0); override;
    destructor Destroy; override;
  end;

function MakeLabel(AParent: TWinControl; X, Y, W, H: Integer; const AText: string;
  ABold: Boolean = False; AMuted: Boolean = False): TLabel;
begin
  Result := TLabel.Create(AParent);
  Result.Parent := AParent;
  Result.AutoSize := False;
  Result.WordWrap := False;
  Result.SetBounds(X, Y, W, H);
  Result.Caption := AText;
  Result.Font.Name := 'Microsoft YaHei UI';
  Result.Font.Height := -13;
  if ABold then Result.Font.Style := [fsBold] else Result.Font.Style := [];
  if AMuted then
    Result.Font.Color := RGBToColor(105, 117, 135)
  else
    Result.Font.Color := RGBToColor(31, 41, 55);
end;

function MakeButton(AParent: TWinControl; X, Y, W, H: Integer;
  const ACaption: string): TFlatButton;
begin
  Result := TFlatButton.Create(AParent);
  Result.Parent := AParent;
  Result.SetBounds(X, Y, W, H);
  Result.Caption := ACaption;
  StyleFlatButton(Result, False);
  Result.Radius := 6;
end;

function MakeCheck(AParent: TWinControl; X, Y, W, H: Integer;
  const ACaption: string): TCheckBox;
begin
  Result := TCheckBox.Create(AParent);
  Result.Parent := AParent;
  Result.SetBounds(X, Y, W, H);
  Result.Caption := ACaption;
  Result.Font.Name := 'Microsoft YaHei UI';
  Result.Font.Height := -13;
end;

function MakeGroup(AParent: TWinControl; X, Y, W, H: Integer;
  const ACaption: string): TGroupBox;
begin
  Result := TGroupBox.Create(AParent);
  Result.Parent := AParent;
  Result.SetBounds(X, Y, W, H);
  Result.Caption := ' ' + ACaption + ' ';
  Result.Font.Name := 'Microsoft YaHei UI';
  Result.Font.Height := -13;
  Result.Font.Style := [fsBold];
  Result.Font.Color := RGBToColor(31, 41, 55);
end;

function MakeEdit(AParent: TWinControl; X, Y, W, H: Integer): TEdit;
begin
  Result := TEdit.Create(AParent);
  Result.Parent := AParent;
  Result.SetBounds(X, Y, W, H);
  Result.Font.Name := 'Microsoft YaHei UI';
  Result.Font.Height := -13;
end;

function MakeSheet(ATabs: TPageControl; const ACaption: string): TTabSheet;
begin
  Result := TTabSheet.Create(ATabs);
  Result.PageControl := ATabs;
  Result.Caption := ACaption;
end;

constructor TSettingsForm.CreateNew(AOwner: TComponent; Num: Integer);
begin
  inherited CreateNew(AOwner, Num);
  FCfg := DefaultAppConfig;
  FQrImg := nil;
  FAboutQQ := AppQQ;
  FAboutEmail := AppEmail;
end;

destructor TSettingsForm.Destroy;
begin
  FQrImg.Free;
  FQrImg := nil;
  inherited Destroy;
end;

procedure TSettingsForm.QrBoxPaint(Sender: TObject);
var
  B: TPaintBox;
  R, Dst: TRect;
  Side, DX, DY, X, Y: Integer;
  Sc: Double;
  Bmp: TBitmap;
  Intf: TLazIntfImage;
begin
  B := TPaintBox(Sender);
  B.Canvas.Brush.Color := clWhite;
  B.Canvas.Brush.Style := bsSolid;
  B.Canvas.Pen.Style := psSolid;
  B.Canvas.Pen.Color := UIBorder;
  B.Canvas.Rectangle(0, 0, B.Width, B.Height);
  if FQrImg = nil then
  begin
    B.Canvas.Brush.Style := bsClear;
    B.Canvas.Font.Name := 'Microsoft YaHei UI';
    B.Canvas.Font.Height := -12;
    B.Canvas.Font.Color := UIMuted;
    B.Canvas.TextRect(B.ClientRect, 8, 8, '暂未加载到二维码图片');
    Exit;
  end;
  R := Rect(6, 6, B.Width - 6, B.Height - 6);
  Side := Min(R.Right - R.Left, R.Bottom - R.Top);
  Sc := Min(Side / FQrImg.Width, Side / FQrImg.Height);
  DX := Max(1, Round(FQrImg.Width * Sc));
  DY := Max(1, Round(FQrImg.Height * Sc));
  Dst.Left := R.Left + (R.Right - R.Left - DX) div 2;
  Dst.Top := R.Top + (R.Bottom - R.Top - DY) div 2;
  Dst.Right := Dst.Left + DX;
  Dst.Bottom := Dst.Top + DY;
  Bmp := TBitmap.Create;
  try
    Bmp.SetSize(FQrImg.Width, FQrImg.Height);
    Intf := Bmp.CreateIntfImage;
    try
      for Y := 0 to FQrImg.Height - 1 do
        for X := 0 to FQrImg.Width - 1 do
          Intf.Colors[X, Y] := FQrImg.Colors[X, Y];
      Bmp.LoadFromIntfImage(Intf);
    finally
      Intf.Free;
    end;
    B.Canvas.Brush.Style := bsClear;
    B.Canvas.StretchDraw(Dst, Bmp);
  finally
    Bmp.Free;
  end;
end;

procedure TSettingsForm.QrPreviewClick(Sender: TObject);
var
  C: TComponent;
begin
  C := Sender as TComponent;
  while (C <> nil) and not (C is TForm) do C := C.Owner;
  if C is TForm then TForm(C).Close;
end;

procedure TSettingsForm.QrPreviewPaint(Sender: TObject);
var
  B: TPaintBox;
  R, Dst: TRect;
  Side, DX, DY, X, Y: Integer;
  Sc: Double;
  Bmp: TBitmap;
  Intf: TLazIntfImage;
begin
  B := TPaintBox(Sender);
  B.Canvas.Brush.Style := bsSolid;
  B.Canvas.Brush.Color := clWhite;
  B.Canvas.FillRect(B.ClientRect);
  if FQrImg = nil then Exit;
  R := Rect(8, 8, B.Width - 8, B.Height - 8);
  Side := Min(R.Right - R.Left, R.Bottom - R.Top);
  if Side <= 0 then Exit;
  Sc := Min(Side / FQrImg.Width, Side / FQrImg.Height);
  DX := Max(1, Round(FQrImg.Width * Sc));
  DY := Max(1, Round(FQrImg.Height * Sc));
  Dst.Left := R.Left + (R.Right - R.Left - DX) div 2;
  Dst.Top := R.Top + (R.Bottom - R.Top - DY) div 2;
  Dst.Right := Dst.Left + DX;
  Dst.Bottom := Dst.Top + DY;
  Bmp := TBitmap.Create;
  try
    Bmp.SetSize(FQrImg.Width, FQrImg.Height);
    Intf := Bmp.CreateIntfImage;
    try
      for Y := 0 to FQrImg.Height - 1 do
        for X := 0 to FQrImg.Width - 1 do
          Intf.Colors[X, Y] := FQrImg.Colors[X, Y];
      Bmp.LoadFromIntfImage(Intf);
    finally
      Intf.Free;
    end;
    B.Canvas.Brush.Style := bsClear;
    B.Canvas.StretchDraw(Dst, Bmp);
  finally
    Bmp.Free;
  end;
end;

procedure TSettingsForm.QrBoxClick(Sender: TObject);
var
  Dlg: TForm;
  PB: TPaintBox;
begin
  if FQrImg = nil then Exit;
  Dlg := TForm.CreateNew(Self);
  try
    Dlg.Caption := '赞助二维码（请用另一台手机微信扫码）';
    Dlg.BorderStyle := bsDialog;
    Dlg.Position := poMainFormCenter;
    Dlg.Color := clWhite;
    Dlg.ClientWidth := 460;
    Dlg.ClientHeight := 460;
    Dlg.OnClick := @QrPreviewClick;
    PB := TPaintBox.Create(Dlg);
    PB.Parent := Dlg;
    PB.SetBounds(10, 10, 440, 440);
    PB.Cursor := crHandPoint;
    PB.OnPaint := @QrPreviewPaint;
    PB.OnClick := @QrPreviewClick;
    Dlg.ShowModal;
  finally
    Dlg.Free;
  end;
end;

procedure TSettingsForm.AboutLogoPaint(Sender: TObject);
var
  B: TPaintBox;
  C: TCanvas;
begin
  B := TPaintBox(Sender);
  C := B.Canvas;
  C.Brush.Style := bsSolid;
  C.Brush.Color := UIBg;
  C.Pen.Style := psClear;
  C.FillRect(B.ClientRect);
  C.Brush.Color := UIAccent;
  C.RoundRect(0, 0, B.Width, B.Height, 28, 28);
  C.Brush.Style := bsClear;
  C.Font.Name := 'Microsoft YaHei UI';
  C.Font.Height := -26;
  C.Font.Style := [fsBold];
  C.Font.Color := clWhite;
  C.TextOut((B.Width - C.TextWidth('PS')) div 2,
    (B.Height - C.TextHeight('PS')) div 2, 'PS');
end;

procedure TSettingsForm.CopyAboutClick(Sender: TObject);
var
  Txt, Tip: string;
begin
  case TComponent(Sender).Tag of
    1: begin Txt := FAboutQQ; Tip := '已复制 QQ 号：'; end;
    2: begin Txt := FAboutEmail; Tip := '已复制邮箱：'; end;
  else
    Exit;
  end;
  try
    Clipboard.AsText := Txt;
    if FLblCopied <> nil then
      FLblCopied.Caption := Tip + Txt;
  except
    if FLblCopied <> nil then
      FLblCopied.Caption := '复制失败，请手动选择复制：' + Txt;
  end;
end;

function TSettingsForm.MakeToolButton(AParent: TWinControl; X, Y, W, H: Integer;
  const ACaption: string; AAction: TDocToolAction): TFlatButton;
begin
  Result := MakeButton(AParent, X, Y, W, H, ACaption);
  if AAction = dtAutoFix then
    StyleFlatButton(Result, True)
  else if AAction = dtSaveArchive then
    StyleFlatButton(Result, True, UIGreen, UIGreenHot);
  Result.Tag := Ord(AAction);
  Result.OnClick := @ToolClick;
end;

procedure TSettingsForm.ToolClick(Sender: TObject);
begin
  if Assigned(FOnTool) then
    FOnTool(TDocToolAction(TComponent(Sender).Tag));
end;

procedure TSettingsForm.BuildUI;
var
  G: TGroupBox;
  B: TFlatButton;
  S: TTabSheet;
  L: TLabel;
  Ini: TIniFile;
  AAuthor, AQQ, AEmail, ASponsorText: string;
begin
  AAuthor := AppAuthor;
  AQQ := AppQQ;
  AEmail := AppEmail;
  ASponsorText := '微信扫一扫，感谢您的赞助支持。';
  if FileExists(SettingsIniPath) then
  begin
    Ini := TIniFile.Create(SettingsIniPath);
    try
      AAuthor := Trim(Ini.ReadString('about', 'Author', AAuthor));
      AQQ := Trim(Ini.ReadString('about', 'QQ', AQQ));
      AEmail := Trim(Ini.ReadString('about', 'Email', AEmail));
      ASponsorText := Trim(Ini.ReadString('about', 'SponsorText', ASponsorText));
    finally
      Ini.Free;
    end;
  end;
  if AAuthor = '' then AAuthor := AppAuthor;
  if AQQ = '' then AQQ := AppQQ;
  if AEmail = '' then AEmail := AppEmail;
  if ASponsorText = '' then ASponsorText := '微信扫一扫，感谢您的赞助支持。';
  FAboutQQ := AQQ;
  FAboutEmail := AEmail;
  Caption := '设置中心 — PageStraighten';
  BorderStyle := bsDialog;
  Position := poMainFormCenter;
  ClientWidth := 780;
  ClientHeight := 624;
  Color := clWhite;
  Font.Name := 'Microsoft YaHei UI';
  Font.Height := -13;

  FTabs := TPageControl.Create(Self);
  FTabs.Parent := Self;
  FTabs.SetBounds(16, 12, 748, 548);
  FTabs.Font.Name := 'Microsoft YaHei UI';
  FTabs.Font.Height := -13;

  { ---------- 页 1：保存与批量 ---------- }
  S := MakeSheet(FTabs, '保存与批量');
  G := MakeGroup(S, 12, 10, 716, 176, '① 保存位置与默认输出');
  MakeLabel(G, 14, 26, 660, 18, '默认输出目录（保存 PDF / 图片、导出 OCR 表格的默认位置）');
  FEdtOut := MakeEdit(G, 14, 46, 596, 26);
  B := MakeButton(G, 618, 45, 86, 28, '浏览…');
  B.OnClick := @BrowseOutClick;

  MakeLabel(G, 14, 78, 660, 18, '归档库位置（归档 PDF、封面缩略图与版本记录 library.ini 存放处）');
  FEdtArchive := MakeEdit(G, 14, 98, 596, 26);
  B := MakeButton(G, 618, 97, 86, 28, '浏览…');
  B.OnClick := @BrowseArchiveClick;

  MakeLabel(G, 14, 134, 118, 22, '批量线程数');
  FEdtThreads := MakeEdit(G, 136, 132, 54, 26);
  FChkMerge := MakeCheck(G, 214, 133, 260, 24, '批量处理时合并为 PDF');
  FChkMerge.Parent := G;

  L := MakeLabel(S, 12, 198, 716, 36,
    '提示：点「保存设置」后立即生效，并写入程序目录下 settings.ini（蓝牙目录与开关写入 input.ini）。', False, True);
  L.WordWrap := True;

  { ---------- 页 2：摄像头与蓝牙 ---------- }
  S := MakeSheet(FTabs, '摄像头与蓝牙');
  G := MakeGroup(S, 12, 10, 716, 190, '② 系统摄像头 / 蓝牙摄像头配置');
  MakeLabel(G, 14, 24, 680, 18, '默认摄像头（自动列出本机 VfW 驱动设备：内置 / USB / 蓝牙 / 虚拟摄像头）');
  FCmbCam := TComboBox.Create(G);
  FCmbCam.Parent := G;
  FCmbCam.Style := csDropDownList;
  FCmbCam.SetBounds(14, 46, 492, 26);
  FCmbCam.Font.Name := 'Microsoft YaHei UI';
  FCmbCam.Font.Height := -13;
  B := MakeButton(G, 516, 45, 90, 28, '刷新检测');
  B.OnClick := @RefreshCamClick;
  FLblCam := MakeLabel(G, 14, 78, 690, 34, '', False, True);
  FLblCam.Parent := G;
  FLblCam.WordWrap := True;
  MakeLabel(G, 14, 118, 200, 18, '摄像头拍照保存目录');
  FEdtCamDir := MakeEdit(G, 14, 140, 596, 26);
  B := MakeButton(G, 618, 139, 86, 28, '浏览…');
  B.OnClick := @BrowseCamDirClick;

  G := MakeGroup(S, 12, 208, 716, 108, '③ 蓝牙 / 手机蓝牙传图接收');
  FChkBtEnabled := MakeCheck(G, 14, 26, 690, 24,
    '启用蓝牙 / 文件夹自动接收（手机通过蓝牙发送到电脑后自动导入并校正）');
  FChkBtEnabled.Parent := G;
  MakeLabel(G, 14, 64, 84, 22, '接收文件夹');
  FEdtBtDir := MakeEdit(G, 100, 62, 518, 26);
  B := MakeButton(G, 620, 61, 84, 28, '浏览…');
  B.OnClick := @BrowseBtClick;

  { ---------- 页 3：一键处理方式 ---------- }
  S := MakeSheet(FTabs, '一键处理方式');
  G := MakeGroup(S, 12, 10, 716, 142, '④ 文档一键处理方式（一键校正 / 一键校正并归档 / 多端输入导入时使用）');
  FChkRot := MakeCheck(G, 14, 28, 340, 24, '自动转正（纠正 90° / 180° / 270° 横置、倒置页）');
  FChkRot.Parent := G;
  FChkQuad := MakeCheck(G, 376, 28, 330, 24, '自动检测页面四角');
  FChkQuad.Parent := G;
  FChkDeskew := MakeCheck(G, 14, 58, 340, 24, '旋转校直（自动检测倾斜并去倾斜）');
  FChkDeskew.Parent := G;
  FChkDewarp := MakeCheck(G, 376, 58, 330, 24, '纸张弯曲展平（含表格 / 文字行拉直）');
  FChkDewarp.Parent := G;
  FChkRbg := MakeCheck(G, 14, 88, 340, 24, '四边去背景（清除扫描台 / 黑边 / 阴影）');
  FChkRbg.Parent := G;
  FChkCrop := MakeCheck(G, 376, 88, 330, 24, '按墨迹裁白边（会裁掉页内空白）');
  FChkCrop.Parent := G;
  MakeLabel(G, 14, 116, 690, 18,
    '提示：以上选项决定「一键校正」「一键校正并归档」以及摄像头 / 手机 / 蓝牙导入后的自动处理步骤。', False, True);

  G := MakeGroup(S, 12, 162, 716, 152, '默认校正方式');
  MakeLabel(G, 14, 26, 660, 18, '校正方式（「一键校正」与「保存并归档」自动处理当前页时采用）');
  FCmbMode := TComboBox.Create(G);
  FCmbMode.Parent := G;
  FCmbMode.Style := csDropDownList;
  FCmbMode.SetBounds(14, 48, 320, 26);
  FCmbMode.Font.Name := 'Microsoft YaHei UI';
  FCmbMode.Font.Height := -13;
  FCmbMode.Items.Add('旋转校直（去倾斜）');
  FCmbMode.Items.Add('透视矫正（四角拉正）');
  FCmbMode.Items.Add('旋转 + 透视');
  FCmbMode.ItemIndex := 0;
  L := MakeLabel(G, 14, 82, 680, 40,
    '透视矫正需要已检测到页面四角（可勾选上方「自动检测页面四角」）；选择「旋转 + 透视」时优先透视，四角无效时回退旋转校直。', False, True);
  L.WordWrap := True;

  { ---------- 页 4：文档工具箱 ---------- }
  S := MakeSheet(FTabs, '文档工具箱');
  L := MakeLabel(S, 12, 8, 716, 34,
    '以下功能对应原右侧「处理与归档」面板：针对主窗口当前文档的当前页执行，结果立即显示在主窗口画布上；配置修改请先点「保存设置」后生效。', False, True);
  L.WordWrap := True;

  G := MakeGroup(S, 12, 46, 716, 92, '① 校正当前页');
  MakeToolButton(G, 14, 26, 104, 30, '自动检测', dtAutoDetect);
  MakeToolButton(G, 126, 26, 104, 30, '校直当前页', dtStraighten);
  MakeToolButton(G, 238, 26, 104, 30, '透视拉正', dtPerspective);
  MakeToolButton(G, 350, 26, 104, 30, '纸张展平', dtDewarp);
  MakeToolButton(G, 462, 26, 104, 30, '一键校正', dtAutoFix);
  MakeToolButton(G, 574, 26, 104, 30, '仅去四边背景', dtRemoveBg);

  G := MakeGroup(S, 12, 146, 716, 82, '② 画布与纠错');
  MakeToolButton(G, 14, 24, 120, 30, '顺转 90°（纠错）', dtRotate90);
  MakeToolButton(G, 142, 24, 120, 30, '旋转 180°', dtRotate180);
  MakeToolButton(G, 270, 24, 120, 30, '前后对比', dtCompare);
  MakeToolButton(G, 398, 24, 120, 30, '重置本页', dtReset);
  L := MakeLabel(G, 534, 20, 174, 44, '二次校正：继续去倾斜 / 展平；批量用顶栏「一键处理」', False, True);
  L.WordWrap := True;

  G := MakeGroup(S, 12, 236, 716, 82, '③ 保存与归档');
  MakeToolButton(G, 14, 24, 132, 30, '一键校正并归档', dtSaveArchive);
  MakeToolButton(G, 152, 24, 112, 30, '保存为 PDF…', dtSavePdf);
  MakeToolButton(G, 270, 24, 112, 30, '保存当前页…', dtSaveImage);
  MakeToolButton(G, 388, 24, 150, 30, '另存为…（PDF / 图片）', dtExport);

  G := MakeGroup(S, 12, 326, 716, 82, '④ OCR / 盖章与手工签字');
  MakeToolButton(G, 14, 24, 112, 30, 'OCR识别', dtOCR);
  MakeToolButton(G, 132, 24, 112, 30, '文字批注', dtAnnot);
  MakeToolButton(G, 250, 24, 112, 30, '图形划线', dtShape);
  MakeToolButton(G, 368, 24, 112, 30, '加盖公章', dtSeal);
  MakeToolButton(G, 486, 24, 112, 30, '手工签字', dtSign);

  { ---------- 页 5：关于 ---------- }
  S := MakeSheet(FTabs, '关于');

  FLogoAbout := TPaintBox.Create(S);
  FLogoAbout.Parent := S;
  FLogoAbout.SetBounds(24, 18, 64, 64);
  FLogoAbout.OnPaint := @AboutLogoPaint;

  L := MakeLabel(S, 100, 20, 380, 30, 'PageStraighten', True);
  L.Font.Height := -20;
  L := MakeLabel(S, 100, 52, 380, 18, '扫描后校直及矫正软件', False, True);
  L := MakeLabel(S, 24, 94, 420, 18, '扫描文档归档 · 校直矫正 · OCR · 印章签字', False, True);

  G := MakeGroup(S, 16, 122, 414, 214, '软件信息');
  MakeLabel(G, 16, 26, 88, 20, '软件版本');
  L := MakeLabel(G, 112, 26, 270, 20, 'v' + AppVersion, True);
  L.Font.Color := UIAccent;
  MakeLabel(G, 16, 60, 88, 20, '作者');
  MakeLabel(G, 112, 60, 270, 20, AAuthor, True);
  MakeLabel(G, 16, 94, 88, 20, 'QQ');
  MakeLabel(G, 112, 94, 214, 20, AQQ, True);
  B := MakeButton(G, 330, 90, 68, 28, '复制');
  B.Tag := 1;
  B.OnClick := @CopyAboutClick;
  MakeLabel(G, 16, 128, 88, 20, '邮箱');
  MakeLabel(G, 112, 128, 222, 20, AEmail, True);
  B := MakeButton(G, 330, 124, 68, 28, '复制');
  B.Tag := 2;
  B.OnClick := @CopyAboutClick;
  MakeLabel(G, 16, 164, 384, 18, '感谢使用 PageStraighten，欢迎反馈问题与建议。', False, True);

  G := MakeGroup(S, 444, 122, 276, 330, '赞助支持');
  FQrBox := TPaintBox.Create(G);
  FQrBox.Parent := G;
  FQrBox.SetBounds(47, 26, 182, 182);
  FQrBox.Cursor := crHandPoint;
  FQrBox.OnPaint := @QrBoxPaint;
  FQrBox.OnClick := @QrBoxClick;
  L := MakeLabel(G, 12, 218, 250, 20, '扫码赞助 / 联系作者', True);
  L.Alignment := taCenter;
  L := MakeLabel(G, 16, 244, 244, 20, ASponsorText, False, True);
  L.WordWrap := True;

  FLblCopied := MakeLabel(S, 24, 352, 640, 20, '', False, True);
  FLblCopied.Font.Color := RGBToColor(28, 158, 104);

  if FQrImg = nil then
    LoadSponsorQr(FQrImg);

  { 底部按钮 }
  B := MakeButton(Self, 16, 574, 108, 34, '恢复默认');
  B.OnClick := @DefaultClick;
  B := MakeButton(Self, 656, 574, 108, 34, '保存设置');
  StyleFlatButton(B, True);
  B.Default := True;
  B.ModalResult := mrOk;
  B := MakeButton(Self, 556, 574, 88, 34, '取消');
  B.Cancel := True;
  B.ModalResult := mrCancel;
end;

procedure TSettingsForm.FillCams(APreferred: Integer);
var
  I: Integer;
begin
  FCamDevs := EnumerateCameras;
  FCmbCam.Items.Clear;
  for I := 0 to High(FCamDevs) do
    FCmbCam.Items.Add(Format('%d. %s', [I + 1, FCamDevs[I].Name]));
  if Length(FCamDevs) = 0 then
  begin
    FCmbCam.ItemIndex := -1;
    FCmbCam.Enabled := False;
    FLblCam.Caption := '未检测到本机摄像头驱动。可外接 USB 摄像头、使用蓝牙 / 手机摄像头（若驱动已安装会出现在此列表），或改用「多端输入 → 手机 Wi-Fi 拍照」。';
  end
  else
  begin
    FCmbCam.Enabled := True;
    if APreferred < 0 then APreferred := 0;
    if APreferred > High(FCamDevs) then APreferred := High(FCamDevs);
    FCmbCam.ItemIndex := APreferred;
    FLblCam.Caption := Format('检测到 %d 个摄像头设备；打开摄像头（含「多端输入」）时优先连接所选默认设备。', [Length(FCamDevs)]);
  end;
end;

procedure TSettingsForm.RefreshCamClick(Sender: TObject);
var
  Pref: Integer;
begin
  Pref := FCmbCam.ItemIndex;
  if Pref < 0 then Pref := FCfg.CameraDevice;
  FillCams(Pref);
end;

procedure TSettingsForm.BrowseOutClick(Sender: TObject);
var
  Dlg: TSelectDirectoryDialog;
begin
  Dlg := TSelectDirectoryDialog.Create(Self);
  try
    Dlg.Title := '选择默认输出目录';
    if DirectoryExists(Trim(FEdtOut.Text)) then
      Dlg.InitialDir := Trim(FEdtOut.Text);
    if Dlg.Execute then
      FEdtOut.Text := ExcludeTrailingPathDelimiter(Dlg.FileName);
  finally
    Dlg.Free;
  end;
end;

procedure TSettingsForm.BrowseArchiveClick(Sender: TObject);
var
  Dlg: TSelectDirectoryDialog;
begin
  Dlg := TSelectDirectoryDialog.Create(Self);
  try
    Dlg.Title := '选择归档库位置';
    if DirectoryExists(Trim(FEdtArchive.Text)) then
      Dlg.InitialDir := Trim(FEdtArchive.Text);
    if Dlg.Execute then
      FEdtArchive.Text := ExcludeTrailingPathDelimiter(Dlg.FileName);
  finally
    Dlg.Free;
  end;
end;

procedure TSettingsForm.BrowseCamDirClick(Sender: TObject);
var
  Dlg: TSelectDirectoryDialog;
begin
  Dlg := TSelectDirectoryDialog.Create(Self);
  try
    Dlg.Title := '选择摄像头拍照保存目录';
    if DirectoryExists(Trim(FEdtCamDir.Text)) then
      Dlg.InitialDir := Trim(FEdtCamDir.Text);
    if Dlg.Execute then
      FEdtCamDir.Text := ExcludeTrailingPathDelimiter(Dlg.FileName);
  finally
    Dlg.Free;
  end;
end;

procedure TSettingsForm.BrowseBtClick(Sender: TObject);
var
  Dlg: TSelectDirectoryDialog;
begin
  Dlg := TSelectDirectoryDialog.Create(Self);
  try
    Dlg.Title := '选择蓝牙 / 手机传图接收文件夹';
    if DirectoryExists(Trim(FEdtBtDir.Text)) then
      Dlg.InitialDir := Trim(FEdtBtDir.Text);
    if Dlg.Execute then
      FEdtBtDir.Text := ExcludeTrailingPathDelimiter(Dlg.FileName);
  finally
    Dlg.Free;
  end;
end;

procedure TSettingsForm.DefaultClick(Sender: TObject);
begin
  FEdtOut.Text := DefaultAppConfig.OutputDir;
  FEdtThreads.Text := IntToStr(DefaultAppConfig.ThreadCount);
  FChkMerge.Checked := DefaultAppConfig.MergePdf;
  FEdtCamDir.Text := DefaultAppConfig.CameraCaptureDir;
  FChkBtEnabled.Checked := DefaultAppConfig.BluetoothEnabled;
  FChkRot.Checked := DefaultAppConfig.OneKeyAutoRotate;
  FChkQuad.Checked := DefaultAppConfig.OneKeyAutoQuad;
  FChkDeskew.Checked := DefaultAppConfig.OneKeyDeskew;
  FChkDewarp.Checked := DefaultAppConfig.OneKeyDewarp;
  FChkRbg.Checked := DefaultAppConfig.OneKeyRemoveBg;
  FChkCrop.Checked := DefaultAppConfig.OneKeyAutoCrop;
  FCmbMode.ItemIndex := DefaultAppConfig.CorrectionMode;
  if FCmbCam.Enabled and (FCmbCam.Items.Count > 0) then
    FCmbCam.ItemIndex := 0;
end;

function ShowSettingsCenter(AOwner: TComponent; var ACfg: TAppConfig;
  AOnTool: TDocToolEvent): Boolean;
var
  F: TSettingsForm;
begin
  Result := False;
  F := TSettingsForm.CreateNew(AOwner);
  try
    F.FCfg := ACfg;
    F.FOnTool := AOnTool;
    F.BuildUI;
    F.FEdtOut.Text := ACfg.OutputDir;
    F.FEdtArchive.Text := ACfg.ArchiveDir;
    F.FEdtThreads.Text := IntToStr(ACfg.ThreadCount);
    F.FChkMerge.Checked := ACfg.MergePdf;
    F.FEdtCamDir.Text := ACfg.CameraCaptureDir;
    F.FChkBtEnabled.Checked := ACfg.BluetoothEnabled;
    F.FEdtBtDir.Text := ACfg.BluetoothDir;
    F.FChkRot.Checked := ACfg.OneKeyAutoRotate;
    F.FChkQuad.Checked := ACfg.OneKeyAutoQuad;
    F.FChkDeskew.Checked := ACfg.OneKeyDeskew;
    F.FChkDewarp.Checked := ACfg.OneKeyDewarp;
    F.FChkRbg.Checked := ACfg.OneKeyRemoveBg;
    F.FChkCrop.Checked := ACfg.OneKeyAutoCrop;
    F.FCmbMode.ItemIndex := EnsureRange(ACfg.CorrectionMode, 0, 2);
    F.FillCams(ACfg.CameraDevice);
    if F.ShowModal <> mrOk then Exit;
    if Trim(F.FEdtOut.Text) = '' then
    begin
      ShowMessage('请填写默认输出目录');
      Exit;
    end;
    if Trim(F.FEdtArchive.Text) = '' then
    begin
      ShowMessage('请填写归档库位置');
      Exit;
    end;
    if Trim(F.FEdtBtDir.Text) = '' then
    begin
      ShowMessage('请填写蓝牙 / 手机传图接收文件夹');
      Exit;
    end;
    ACfg.OutputDir := ExcludeTrailingPathDelimiter(Trim(F.FEdtOut.Text));
    ACfg.ArchiveDir := ExcludeTrailingPathDelimiter(Trim(F.FEdtArchive.Text));
    ACfg.ThreadCount := StrToIntDef(Trim(F.FEdtThreads.Text), 4);
    if ACfg.ThreadCount < 1 then ACfg.ThreadCount := 1;
    if ACfg.ThreadCount > 32 then ACfg.ThreadCount := 32;
    ACfg.MergePdf := F.FChkMerge.Checked;
    ACfg.CorrectionMode := F.FCmbMode.ItemIndex;
    if ACfg.CorrectionMode < 0 then ACfg.CorrectionMode := 0;
    if F.FCmbCam.Enabled and (F.FCmbCam.ItemIndex >= 0) then
      ACfg.CameraDevice := F.FCmbCam.ItemIndex
    else if Length(F.FCamDevs) = 0 then
      ACfg.CameraDevice := 0;
    ACfg.CameraCaptureDir := ExcludeTrailingPathDelimiter(Trim(F.FEdtCamDir.Text));
    if ACfg.CameraCaptureDir = '' then
      ACfg.CameraCaptureDir := DefaultAppConfig.CameraCaptureDir;
    ACfg.BluetoothEnabled := F.FChkBtEnabled.Checked;
    ACfg.BluetoothDir := ExcludeTrailingPathDelimiter(Trim(F.FEdtBtDir.Text));
    ACfg.OneKeyAutoRotate := F.FChkRot.Checked;
    ACfg.OneKeyAutoQuad := F.FChkQuad.Checked;
    ACfg.OneKeyDeskew := F.FChkDeskew.Checked;
    ACfg.OneKeyDewarp := F.FChkDewarp.Checked;
    ACfg.OneKeyRemoveBg := F.FChkRbg.Checked;
    ACfg.OneKeyAutoCrop := F.FChkCrop.Checked;
    Result := True;
  finally
    F.Free;
  end;
end;

end.
