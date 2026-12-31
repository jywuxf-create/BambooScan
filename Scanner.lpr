program Scanner;

{$mode objfpc}{$H+}

uses
  Interfaces, Forms, Classes, uMainForm
  {$IFDEF MSWINDOWS}, Windows, SysUtils{$ENDIF}
  ;

{$R *.res}
{$R 'ScannerIcon.res'}

{$IFDEF MSWINDOWS}
const
  APP_MUTEX_NAME = 'Local\PageStraighten_SingleInstance';

{ 找到已运行实例的窗口并提到前台：优先工作台窗口，其次主窗口 }
function BringExistingInstanceToFront: Boolean;
var
  hMain, hWork, hTarget: HWND;
begin
  Result := False;
  hMain := FindWindowW(nil, PWideChar(WideString(UTF8Decode(
    'PageStraighten - 扫描文档归档与校直矫正'))));
  hWork := FindWindowW(nil, PWideChar(WideString(UTF8Decode(
    '工作台 — 校直 / 矫正 / 编辑 / 盖章签字'))));
  hTarget := 0;
  if (hWork <> 0) and IsWindowVisible(hWork) then
    hTarget := hWork
  else if hMain <> 0 then
    hTarget := hMain;
  if hTarget = 0 then Exit;
  if IsIconic(hTarget) then
    ShowWindow(hTarget, SW_RESTORE);
  ShowWindow(hTarget, SW_SHOW);
  SetForegroundWindow(hTarget);
  Result := True;
end;

function AcquireSingleInstance: Boolean;
var
  Mutex: THandle;
  I: Integer;
begin
  Mutex := CreateMutexW(nil, False, PWideChar(WideString(APP_MUTEX_NAME)));
  if (Mutex <> 0) and (GetLastError = ERROR_ALREADY_EXISTS) then
  begin
    { 已有实例：把已打开的窗口提到前台后退出；若对方刚启动尚未建窗口则短暂重试 }
    for I := 1 to 20 do
    begin
      if BringExistingInstanceToFront then Break;
      Sleep(100);
    end;
    Result := False;
    Exit;
  end;
  { 互斥体随进程存活，不主动关闭；进程退出由系统自动释放 }
  Result := True;
end;
{$ENDIF}

{ 日志与未处理异常由 TMainForm 绑定 Application.OnException 记录 }

begin
  {$IFDEF MSWINDOWS}
  if not AcquireSingleInstance then
    Halt(0);
  {$ENDIF}
  RequireDerivedFormResource := True;
  Application.Title := 'PageStraighten';
  Application.Initialize;
  Application.CreateForm(TMainForm, MainForm);
  Application.Run;
end.
