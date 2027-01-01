{ 通用扁平圆角按钮与界面主题色，供主窗口及各对话框统一使用 }
unit uFlatButton;

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, Controls, Forms, Graphics, ExtCtrls, StdCtrls, LCLType;

const
  { 主题配色（TColor 为 BGR 顺序） }
  UIBg = TColor($00F9F5F3);            // RGB(243,245,249) 页面背景
  UIAccent = TColor($00F67C2F);        // RGB(47,124,246) 主色蓝
  UIAccentHot = TColor($00DC661E);     // 悬停深蓝
  UIGreen = TColor($0070AA1C);         // RGB(28,170,112) 归档绿
  UIGreenHot = TColor($005E9114);      // 悬停深绿
  UIText = TColor($0037291F);          // RGB(31,41,55) 正文
  UIMuted = TColor($00877569);         // RGB(105,117,135) 次要文字
  UIBorder = TColor($00EEE8E4);        // RGB(228,232,238) 边框
  UINavHot = TColor($00F7F0EC);        // RGB(236,240,247) 悬停底
  UISelectBg = TColor($00FFF3E5);      // RGB(229,243,255) 选中底
  UIDanger = TColor($00D93A3A);        // RGB(217,58,58) 危险红
  UIDangerSoft = TColor($00ECFDFD);    // RGB(237,236,253) 红色悬停底
  UISurface = TColor($00FFFFFF);

type
  { 扁平圆角按钮：自绘背景与居中文字，支持悬停变色、描边与禁用态 }
  TFlatButton = class(TPaintBox)
  private
    FCaption: string;
    FBaseColor: TColor;
    FHotColor: TColor;
    FTextColor: TColor;
    FHover: Boolean;
    FBold: Boolean;
    FOutline: Boolean;
    FRadius: Integer;
    FFontHeight: Integer;
    FModalResult: TModalResult;
    FDefault: Boolean;
    FCancel: Boolean;
    procedure SetCaption(const AValue: string);
    procedure SetBaseColor(AValue: TColor);
    procedure SetHotColor(AValue: TColor);
    procedure SetTextColor(AValue: TColor);
    procedure SetBold(AValue: Boolean);
    procedure SetOutline(AValue: Boolean);
    procedure SetRadius(AValue: Integer);
    procedure SetFontHeight(AValue: Integer);
    procedure SetModalResult(AValue: TModalResult);
    procedure SetDefault(AValue: Boolean);
    procedure SetCancel(AValue: Boolean);
    procedure DoPaint(Sender: TObject);
    procedure DoMouseEnter(Sender: TObject);
    procedure DoMouseLeave(Sender: TObject);
  protected
    procedure SetEnabled(Value: Boolean); override;
    procedure Click; override;
  public
    constructor Create(AOwner: TComponent); override;
    property Caption: string read FCaption write SetCaption;
    property BaseColor: TColor read FBaseColor write SetBaseColor;
    property HotColor: TColor read FHotColor write SetHotColor;
    property TextColor: TColor read FTextColor write SetTextColor;
    property Bold: Boolean read FBold write SetBold;
    property Outline: Boolean read FOutline write SetOutline;
    property Radius: Integer read FRadius write SetRadius;
    property FontHeight: Integer read FFontHeight write SetFontHeight;
    property ModalResult: TModalResult read FModalResult write SetModalResult;
    property Default: Boolean read FDefault write SetDefault;
    property Cancel: Boolean read FCancel write SetCancel;
  end;

{ 按主/次按钮风格快速套用配色 }
procedure StyleFlatButton(ABtn: TFlatButton; APrimary: Boolean;
  AAccent: TColor = UIAccent; AAccentHot: TColor = UIAccentHot;
  ADanger: Boolean = False);

implementation

procedure StyleFlatButton(ABtn: TFlatButton; APrimary: Boolean;
  AAccent: TColor; AAccentHot: TColor; ADanger: Boolean);
begin
  if ABtn = nil then Exit;
  if APrimary then
  begin
    ABtn.BaseColor := AAccent;
    ABtn.HotColor := AAccentHot;
    ABtn.TextColor := clWhite;
    ABtn.Outline := False;
    ABtn.Bold := True;
  end
  else
  begin
    ABtn.BaseColor := clWhite;
    ABtn.HotColor := UINavHot;
    ABtn.TextColor := UIText;
    if ADanger then
    begin
      ABtn.TextColor := UIDanger;
      ABtn.HotColor := UIDangerSoft;
    end;
    ABtn.Outline := True;
    ABtn.Bold := False;
  end;
  ABtn.Radius := 8;
end;

constructor TFlatButton.Create(AOwner: TComponent);
begin
  inherited Create(AOwner);
  FBaseColor := UIAccent;
  FHotColor := UIAccentHot;
  FTextColor := clWhite;
  FRadius := 8;
  FFontHeight := -14;
  FBold := True;
  FOutline := False;
  FHover := False;
  FModalResult := mrNone;
  FDefault := False;
  FCancel := False;
  Cursor := crHandPoint;
  OnPaint := @DoPaint;
  OnMouseEnter := @DoMouseEnter;
  OnMouseLeave := @DoMouseLeave;
end;

procedure TFlatButton.SetCaption(const AValue: string);
begin
  if FCaption = AValue then Exit;
  FCaption := AValue;
  Invalidate;
end;

procedure TFlatButton.SetBaseColor(AValue: TColor);
begin
  if FBaseColor = AValue then Exit;
  FBaseColor := AValue;
  Invalidate;
end;

procedure TFlatButton.SetHotColor(AValue: TColor);
begin
  if FHotColor = AValue then Exit;
  FHotColor := AValue;
  Invalidate;
end;

procedure TFlatButton.SetTextColor(AValue: TColor);
begin
  if FTextColor = AValue then Exit;
  FTextColor := AValue;
  Invalidate;
end;

procedure TFlatButton.SetBold(AValue: Boolean);
begin
  if FBold = AValue then Exit;
  FBold := AValue;
  Invalidate;
end;

procedure TFlatButton.SetOutline(AValue: Boolean);
begin
  if FOutline = AValue then Exit;
  FOutline := AValue;
  Invalidate;
end;

procedure TFlatButton.SetRadius(AValue: Integer);
begin
  if FRadius = AValue then Exit;
  FRadius := AValue;
  Invalidate;
end;

procedure TFlatButton.SetFontHeight(AValue: Integer);
begin
  if FFontHeight = AValue then Exit;
  FFontHeight := AValue;
  Invalidate;
end;

procedure TFlatButton.SetModalResult(AValue: TModalResult);
begin
  FModalResult := AValue;
end;

procedure TFlatButton.SetDefault(AValue: Boolean);
begin
  FDefault := AValue;
end;

procedure TFlatButton.SetCancel(AValue: Boolean);
begin
  FCancel := AValue;
end;

procedure TFlatButton.DoMouseEnter(Sender: TObject);
begin
  if not Enabled then Exit;
  FHover := True;
  Invalidate;
end;

procedure TFlatButton.DoMouseLeave(Sender: TObject);
begin
  FHover := False;
  Invalidate;
end;

procedure TFlatButton.SetEnabled(Value: Boolean);
begin
  inherited SetEnabled(Value);
  if not Value then FHover := False;
  if Value then Cursor := crHandPoint else Cursor := crDefault;
  Invalidate;
end;

procedure TFlatButton.Click;
var
  F: TCustomForm;
  MR: TModalResult;
begin
  if not Enabled then Exit;
  inherited Click;
  MR := FModalResult;
  if (MR <> mrNone) and not (csDestroying in ComponentState) then
  begin
    F := GetParentForm(Self);
    if F <> nil then
      F.ModalResult := MR;
  end;
end;

procedure TFlatButton.DoPaint(Sender: TObject);
var
  TW, TH: Integer;
  BgCol, FgCol, BorderCol: TColor;
begin
  if not Enabled then
  begin
    if FOutline then
    begin
      BgCol := RGBToColor(246, 248, 251);
      FgCol := RGBToColor(158, 168, 182);
    end
    else
    begin
      BgCol := RGBToColor(203, 213, 225);
      FgCol := clWhite;
    end;
    BorderCol := UIBorder;
  end
  else
  begin
    if FHover then BgCol := FHotColor else BgCol := FBaseColor;
    FgCol := FTextColor;
    BorderCol := UIBorder;
  end;
  Canvas.Brush.Style := bsSolid;
  Canvas.Brush.Color := BgCol;
  if FOutline then
  begin
    Canvas.Pen.Style := psSolid;
    Canvas.Pen.Color := BorderCol;
    Canvas.Pen.Width := 1;
  end
  else
    Canvas.Pen.Style := psClear;
  if FRadius > 0 then
    Canvas.RoundRect(0, 0, Width, Height, FRadius * 2, FRadius * 2)
  else
  begin
    Canvas.FillRect(0, 0, Width, Height);
    if FOutline then Canvas.Rectangle(0, 0, Width, Height);
  end;
  Canvas.Brush.Style := bsClear;
  Canvas.Font.Name := 'Microsoft YaHei UI';
  Canvas.Font.Height := FFontHeight;
  if FBold then Canvas.Font.Style := [fsBold]
  else Canvas.Font.Style := [];
  Canvas.Font.Color := FgCol;
  TW := Canvas.TextWidth(FCaption);
  TH := Canvas.TextHeight('国Ag');
  Canvas.TextOut((Width - TW) div 2, (Height - TH) div 2, FCaption);
end;

function FindFlatButton(AControl: TWinControl; ACancel: Boolean): TFlatButton;
var
  I: Integer;
  C: TControl;
  B: TFlatButton;
begin
  Result := nil;
  for I := 0 to AControl.ControlCount - 1 do
  begin
    C := AControl.Controls[I];
    if C is TFlatButton then
    begin
      B := TFlatButton(C);
      if B.Visible and B.Enabled then
        if (ACancel and B.Cancel) or ((not ACancel) and B.Default) then
          Exit(B);
    end
    else if C is TWinControl then
    begin
      Result := FindFlatButton(TWinControl(C), ACancel);
      if Result <> nil then Exit;
    end;
  end;
end;

type
  TFlatKeyHook = class
    procedure KeyDown(Sender: TObject; var Key: Word; Shift: TShiftState);
  end;

procedure TFlatKeyHook.KeyDown(Sender: TObject; var Key: Word; Shift: TShiftState);
var
  F: TCustomForm;
  Btn: TFlatButton;
  Active: TControl;
begin
  if (Key <> VK_RETURN) and (Key <> VK_ESCAPE) then Exit;
  F := Screen.ActiveCustomForm;
  if F = nil then Exit;
  if Key = VK_RETURN then
  begin
    Active := F.ActiveControl;
    if Active is TCustomMemo then Exit;
    Btn := FindFlatButton(F, False);
    if Btn = nil then Exit;
  end
  else
  begin
    Btn := FindFlatButton(F, True);
    if Btn = nil then Exit;
  end;
  Key := 0;
  Btn.Click;
end;

var
  KeyHook: TFlatKeyHook;

initialization
  KeyHook := TFlatKeyHook.Create;
  Application.AddOnKeyDownHandler(@KeyHook.KeyDown, True);
finalization
  Application.RemoveOnKeyDownHandler(@KeyHook.KeyDown);
  FreeAndNil(KeyHook);
end.
