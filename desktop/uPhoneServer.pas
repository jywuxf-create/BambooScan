unit uPhoneServer;

{$mode objfpc}{$H+}

interface

uses
  Classes, SysUtils, SyncObjs;

type
  TPhoneUpload = record
    FilePath: string;
    MimeType: string;
  end;
  TPhoneUploadArray = array of TPhoneUpload;
  TPhoneAddrArray = array of string;

  { 手机扫描上传服务：局域网 HTTP 服务，手机浏览器打开页面后拍照/处理并上传 }
  TPhoneServer = class
  private
    FPort: Integer;
    FPageFile: string;
    FUploadDir: string;
    FThread: TThread;
    FListenSock: LongInt;
    FLock: TCriticalSection;
    FQueue: TPhoneUploadArray;
    FReceived: Integer;
    FCounter: Integer;
    FActive: Boolean;
    FToken: string;
  public
    constructor Create;
    destructor Destroy; override;
    function Start(APort: Integer; const APageFile, AUploadDir: string;
      out AError: string): Boolean;
    procedure Stop;
    function Active: Boolean;
    function Port: Integer;
    property Token: string read FToken;
    function URLForHost(const AHost: string): string;
    function LanAddresses: TPhoneAddrArray;
    procedure EnqueueUpload(const AUpload: TPhoneUpload);
    function TakeUploads: TPhoneUploadArray;
    function ReceivedCount: Integer;
    function NextFileStamp: string;
    property PageFile: string read FPageFile;
    property UploadDir: string read FUploadDir;
  end;

implementation

uses
  Math, StrUtils
  {$IFDEF WINDOWS}, winsock2{$ENDIF}, sockets
  {$IFNDEF WINDOWS}, BaseUnix, Unix{$ENDIF};

const
  MaxHeaderSize = 32 * 1024;
  MaxBodySize = 30 * 1024 * 1024;
  {$IFNDEF WINDOWS}
  {$IFDEF LINUX}
  PhoneSendFlags = MSG_NOSIGNAL;
  {$ELSE}
  PhoneSendFlags = 0;
  {$ENDIF}
  {$ENDIF}

type
  TPhoneSock = LongInt;

  TPhoneServerThread = class(TThread)
  private
    FServer: TPhoneServer;
    FListenSock: TPhoneSock;
    procedure HandleClient(ASock: TPhoneSock);
    procedure SendResponse(ASock: TPhoneSock; AStatus: Integer;
      const AStatusText, AContentType: string; const ABody: string);
  protected
    procedure Execute; override;
  public
    constructor Create(AServer: TPhoneServer; AListenSock: TPhoneSock);
  end;

function WaitReadable(ASock: TPhoneSock; ATimeoutMs: Integer): Boolean;
var
  FDS: TFDSet;
  TV: TTimeVal;
begin
  {$IFDEF WINDOWS}
  FD_ZERO(FDS);
  FD_SET(TSocket(ASock), FDS);
  TV.tv_sec := ATimeoutMs div 1000;
  TV.tv_usec := (ATimeoutMs mod 1000) * 1000;
  Result := select(0, @FDS, nil, nil, @TV) > 0;
  {$ELSE}
  fpFD_ZERO(FDS);
  fpFD_SET(ASock, FDS);
  TV.tv_sec := ATimeoutMs div 1000;
  TV.tv_usec := (ATimeoutMs mod 1000) * 1000;
  Result := fpSelect(ASock + 1, @FDS, nil, nil, @TV) > 0;
  {$ENDIF}
end;

function RecvTimeout(ASock: TPhoneSock; ABuf: Pointer; ALen, ATimeoutMs: Integer): Integer;
begin
  if not WaitReadable(ASock, ATimeoutMs) then Exit(-2);
  Result := fprecv(ASock, ABuf, ALen, 0);
end;

function SockSendAll(ASock: TPhoneSock; P: PByte; ALen: Integer): Boolean;
var
  N, Sent: Integer;
begin
  Sent := 0;
  while Sent < ALen do
  begin
    {$IFDEF WINDOWS}
    N := fpsend(ASock, P + Sent, ALen - Sent, 0);
    {$ELSE}
    N := fpsend(ASock, P + Sent, ALen - Sent, PhoneSendFlags);
    {$ENDIF}
    if N <= 0 then Exit(False);
    Inc(Sent, N);
  end;
  Result := True;
end;

function ReadFileToString(const AFile: string; out S: string): Boolean;
var
  FS: TFileStream;
begin
  Result := False;
  S := '';
  if not FileExists(AFile) then Exit;
  try
    FS := TFileStream.Create(AFile, fmOpenRead or fmShareDenyWrite);
    try
      SetLength(S, FS.Size);
      if FS.Size > 0 then FS.ReadBuffer(S[1], FS.Size);
      Result := True;
    finally
      FS.Free;
    end;
  except
    Result := False;
    S := '';
  end;
end;

function LooksLikeImage(const Data: string): Boolean;
begin
  Result := False;
  if Length(Data) < 12 then Exit;
  if (Byte(Data[1]) = $FF) and (Byte(Data[2]) = $D8) then Exit(True);
  if (Byte(Data[1]) = $89) and (Byte(Data[2]) = $50) and
     (Byte(Data[3]) = $4E) and (Byte(Data[4]) = $47) then Exit(True);
  if Copy(Data, 1, 4) = 'RIFF' then Exit(True);
  if (Byte(Data[1]) = $42) and (Byte(Data[2]) = $4D) then Exit(True);
end;

function ExtForMime(const AMime: string): string;
var
  M: string;
begin
  M := LowerCase(Trim(AMime));
  if Pos('image/png', M) = 1 then Result := '.png'
  else if Pos('image/webp', M) = 1 then Result := '.webp'
  else if Pos('image/bmp', M) = 1 then Result := '.bmp'
  else Result := '.jpg';
end;

function QueryParam(const AQuery, AName: string): string;
var
  I, P, Q: Integer;
  Part, Key, Val: string;
begin
  Result := '';
  I := 1;
  while I <= Length(AQuery) do
  begin
    P := PosEx('&', AQuery, I);
    if P = 0 then P := Length(AQuery) + 1;
    Part := Copy(AQuery, I, P - I);
    Q := Pos('=', Part);
    if Q > 0 then
    begin
      Key := Copy(Part, 1, Q - 1);
      Val := Copy(Part, Q + 1, MaxInt);
      if SameText(Key, AName) then
      begin
        Result := Val;
        Exit;
      end;
    end;
    I := P + 1;
  end;
end;

{ TPhoneServerThread }

constructor TPhoneServerThread.Create(AServer: TPhoneServer; AListenSock: TPhoneSock);
begin
  FServer := AServer;
  FListenSock := AListenSock;
  FreeOnTerminate := False;
  inherited Create(False);
end;

procedure TPhoneServerThread.SendResponse(ASock: TPhoneSock; AStatus: Integer;
  const AStatusText, AContentType: string; const ABody: string);
var
  H: string;
begin
  H := 'HTTP/1.1 ' + IntToStr(AStatus) + ' ' + AStatusText + #13#10 +
    'Content-Type: ' + AContentType + #13#10 +
    'Content-Length: ' + IntToStr(Length(ABody)) + #13#10 +
    'Cache-Control: no-store, no-cache, must-revalidate' + #13#10 +
    'Connection: close' + #13#10#13#10;
  if Length(H) > 0 then
    SockSendAll(ASock, @H[1], Length(H));
  if Length(ABody) > 0 then
    SockSendAll(ASock, @ABody[1], Length(ABody));
end;

procedure TPhoneServerThread.HandleClient(ASock: TPhoneSock);
const
  CH = #13#10#13#10;
var
  Buf: array[0..8191] of Byte;
  Raw, Header, Body, Line, Method, Target, Path, Query, LineLower: string;
  HeaderEnd, N, I, P, ContentLen, BodyStart: Integer;
  ContentType, Key, Val, PageHtml, Resp, FilePath: string;
  Ext: string;
  Lines: TStringList;
  Upload: TPhoneUpload;
  FS: TFileStream;
begin
  { 读取 HTTP 请求头 }
  Raw := '';
  HeaderEnd := 0;
  while True do
  begin
    N := RecvTimeout(ASock, @Buf[0], SizeOf(Buf), 3000);
    if N <= 0 then Exit;
    P := Length(Raw);
    SetLength(Raw, P + N);
    Move(Buf[0], Raw[P + 1], N);
    HeaderEnd := Pos(CH, Raw);
    if HeaderEnd > 0 then Break;
    if Length(Raw) > MaxHeaderSize then
    begin
      SendResponse(ASock, 431, 'Request Header Fields Too Large', 'text/plain; charset=utf-8', 'header too large');
      Exit;
    end;
  end;

  Header := Copy(Raw, 1, HeaderEnd - 1);
  Body := Copy(Raw, HeaderEnd + 4, MaxInt);

  { 解析请求行 }
  Lines := TStringList.Create;
  try
    Lines.Text := StringReplace(Header, #13#10, #10, [rfReplaceAll]);
    if Lines.Count = 0 then
    begin
      SendResponse(ASock, 400, 'Bad Request', 'text/plain; charset=utf-8', 'bad request');
      Exit;
    end;
    Line := Lines[0];
    P := Pos(' ', Line);
    if P <= 0 then
    begin
      SendResponse(ASock, 400, 'Bad Request', 'text/plain; charset=utf-8', 'bad request');
      Exit;
    end;
    Method := Copy(Line, 1, P - 1);
    Delete(Line, 1, P);
    P := Pos(' ', Line);
    if P > 0 then Target := Copy(Line, 1, P - 1)
    else Target := Line;
    Query := '';
    P := Pos('?', Target);
    if P > 0 then
    begin
      Query := Copy(Target, P + 1, MaxInt);
      Path := Copy(Target, 1, P - 1);
    end
    else
      Path := Target;

    ContentLen := 0;
    ContentType := '';
    for I := 1 to Lines.Count - 1 do
    begin
      Line := Lines[I];
      P := Pos(':', Line);
      if P <= 0 then Continue;
      Key := LowerCase(Trim(Copy(Line, 1, P - 1)));
      Val := Trim(Copy(Line, P + 1, MaxInt));
      if Key = 'content-length' then ContentLen := StrToIntDef(Val, 0)
      else if Key = 'content-type' then ContentType := Val
      else if Key = 'expect' then
      begin
        LineLower := LowerCase(Val);
        if Pos('100-continue', LineLower) > 0 then
          SockSendAll(ASock, PByte(PChar('HTTP/1.1 100 Continue' + #13#10#13#10)), 25);
      end;
    end;

    if Method = 'GET' then
    begin
      if (Path = '/') or (Path = '/index.html') or (Path = '/scan') then
      begin
        if not ReadFileToString(FServer.FPageFile, PageHtml) then
        begin
          PageHtml := '<!doctype html><meta charset="utf-8"><title>手机扫描</title>' +
            '<body style="font-family:sans-serif;padding:24px"><h2>找不到手机扫描页面</h2>' +
            '<p>请确认程序目录下存在 mobile\index.html。</p></body>';
          SendResponse(ASock, 500, 'Internal Server Error', 'text/html; charset=utf-8', PageHtml);
          Exit;
        end;
        { 仅向正常加载页面的手机下发本次会话令牌，上传必须携带该令牌 }
        PageHtml := StringReplace(PageHtml, '__PHONE_TOKEN__', FServer.Token, [rfReplaceAll]);
        SendResponse(ASock, 200, 'OK', 'text/html; charset=utf-8', PageHtml);
        Exit;
      end
      else if Path = '/status' then
      begin
        Resp := '{"ok":true,"received":' + IntToStr(FServer.ReceivedCount) + '}';
        SendResponse(ASock, 200, 'OK', 'application/json; charset=utf-8', Resp);
        Exit;
      end
      else if Path = '/favicon.ico' then
      begin
        SendResponse(ASock, 204, 'No Content', 'image/x-icon', '');
        Exit;
      end;
      SendResponse(ASock, 404, 'Not Found', 'text/plain; charset=utf-8', 'not found');
      Exit;
    end;

    if (Method = 'POST') and (Path = '/upload') then
    begin
      if (FServer.Token = '') or (QueryParam(Query, 'token') <> FServer.Token) then
      begin
        SendResponse(ASock, 403, 'Forbidden', 'text/plain; charset=utf-8', 'invalid token');
        Exit;
      end;
      if ContentLen <= 0 then
      begin
        SendResponse(ASock, 400, 'Bad Request', 'text/plain; charset=utf-8', 'empty body');
        Exit;
      end;
      if ContentLen > MaxBodySize then
      begin
        SendResponse(ASock, 413, 'Payload Too Large', 'text/plain; charset=utf-8', 'file too large');
        Exit;
      end;
      if LowerCase(Copy(Trim(ContentType), 1, 6)) <> 'image/' then
      begin
        SendResponse(ASock, 415, 'Unsupported Media Type', 'text/plain; charset=utf-8', 'only images are accepted');
        Exit;
      end;

      { 继续读完请求体 }
      BodyStart := Length(Body);
      if BodyStart > ContentLen then
        Body := Copy(Body, 1, ContentLen)
      else
        while Length(Body) < ContentLen do
        begin
          N := RecvTimeout(ASock, @Buf[0], Min(SizeOf(Buf), ContentLen - Length(Body)), 4000);
          if N <= 0 then Break;
          P := Length(Body);
          SetLength(Body, P + N);
          Move(Buf[0], Body[P + 1], N);
        end;
      if Length(Body) < ContentLen then
      begin
        SendResponse(ASock, 400, 'Bad Request', 'text/plain; charset=utf-8', 'incomplete body');
        Exit;
      end;
      if not LooksLikeImage(Body) then
      begin
        SendResponse(ASock, 415, 'Unsupported Media Type', 'text/plain; charset=utf-8', 'not a supported image');
        Exit;
      end;

      ForceDirectories(FServer.UploadDir);
      Ext := ExtForMime(ContentType);
      FilePath := IncludeTrailingPathDelimiter(FServer.UploadDir) +
        'phone_' + FServer.NextFileStamp + Ext;
      try
        FS := TFileStream.Create(FilePath, fmCreate);
        try
          if Length(Body) > 0 then FS.WriteBuffer(Body[1], Length(Body));
        finally
          FS.Free;
        end;
      except
        SendResponse(ASock, 500, 'Internal Server Error', 'text/plain; charset=utf-8', 'save failed');
        Exit;
      end;

      Upload.FilePath := FilePath;
      Upload.MimeType := Trim(ContentType);
      FServer.EnqueueUpload(Upload);
      Resp := '{"ok":true,"received":' + IntToStr(FServer.ReceivedCount) + '}';
      SendResponse(ASock, 200, 'OK', 'application/json; charset=utf-8', Resp);
      Exit;
    end;

    if Method = 'OPTIONS' then
    begin
      SendResponse(ASock, 204, 'No Content', 'text/plain; charset=utf-8', '');
      Exit;
    end;

    SendResponse(ASock, 404, 'Not Found', 'text/plain; charset=utf-8', 'not found');
  finally
    Lines.Free;
  end;
end;

procedure TPhoneServerThread.Execute;
var
  Client: TPhoneSock;
begin
  while not Terminated do
  begin
    if not WaitReadable(FListenSock, 200) then Continue;
    Client := fpaccept(FListenSock, nil, nil);
    if Client < 0 then Continue;
    try
      HandleClient(Client);
    except
      { 单个请求失败不影响服务 }
    end;
    CloseSocket(Client);
  end;
end;

{ TPhoneServer }

type
  TMibIpAddrRow = record
    dwAddr: DWORD;
    dwIndex: DWORD;
    dwMask: DWORD;
    dwBCastAddr: DWORD;
    dwReasmSize: DWORD;
    unused1: Word;
    wType: Word;
  end;
  TMibIpAddrTable = record
    dwNumEntries: DWORD;
    table: array[0..0] of TMibIpAddrRow;
  end;
  PMibIpAddrTable = ^TMibIpAddrTable;

{$IFDEF WINDOWS}
function GetIpAddrTable(pIpAddrTable: PMibIpAddrTable; pdwSize: PDWORD;
  bOrder: LongBool): DWORD; stdcall; external 'iphlpapi.dll' name 'GetIpAddrTable';
{$ELSE}
type
  PPhoneIfAddrs = ^TPhoneIfAddrs;
  TPhoneIfAddrs = record
    ifa_next: PPhoneIfAddrs;
    ifa_name: PChar;
    ifa_flags: Cardinal;
    ifa_addr: PSockAddr;
    ifa_netmask: PSockAddr;
    ifa_ifu: Pointer;
    ifa_data: Pointer;
  end;

function getifaddrs(ifap: PPPhoneIfAddrs): Integer; cdecl; external 'c';
procedure freeifaddrs(ifa: PPhoneIfAddrs); cdecl; external 'c';

{ 无 getifaddrs 时通过 UDP 路由取默认出口网卡地址 }
function PrimaryOutboundIP: string;
var
  S: TPhoneSock;
  Addr, Local: TInetSockAddr;
  Len: tsocklen;
begin
  Result := '';
  S := fpsocket(AF_INET, SOCK_DGRAM, 0);
  if S < 0 then Exit;
  try
    FillChar(Addr, SizeOf(Addr), 0);
    Addr.sin_family := AF_INET;
    Addr.sin_port := htons(53);
    Addr.sin_addr := StrToNetAddr('8.8.8.8');
    if fpconnect(S, PSockAddr(@Addr), SizeOf(Addr)) <> 0 then Exit;
    Len := SizeOf(Local);
    FillChar(Local, SizeOf(Local), 0);
    if fpgetsockname(S, PSockAddr(@Local), @Len) = 0 then
      Result := NetAddrToStr(Local.sin_addr);
  finally
    CloseSocket(S);
  end;
end;
{$ENDIF}

constructor TPhoneServer.Create;
begin
  inherited Create;
  FListenSock := -1;
  FLock := TCriticalSection.Create;
  FThread := nil;
  FPort := 0;
  FReceived := 0;
  FCounter := 0;
  FActive := False;
  Randomize;
end;

destructor TPhoneServer.Destroy;
begin
  Stop;
  if FLock <> nil then FLock.Free;
  inherited Destroy;
end;

function TPhoneServer.Start(APort: Integer; const APageFile, AUploadDir: string;
  out AError: string): Boolean;
var
  LSock: TPhoneSock;
  Addr: TInetSockAddr;
  Opt: Integer;
begin
  Result := False;
  AError := '';
  Stop;
  if not FileExists(APageFile) then
  begin
    AError := '找不到手机扫描页面文件：' + APageFile;
    Exit;
  end;
  LSock := fpsocket(AF_INET, SOCK_STREAM, IPPROTO_TCP);
  if LSock < 0 then
  begin
    AError := '创建监听套接字失败';
    Exit;
  end;
  Opt := 1;
  fpsetsockopt(LSock, SOL_SOCKET, SO_REUSEADDR, @Opt, SizeOf(Opt));
  {$IFDEF DARWIN}
  fpsetsockopt(LSock, SOL_SOCKET, SO_NOSIGPIPE, @Opt, SizeOf(Opt));
  {$ENDIF}
  FillChar(Addr, SizeOf(Addr), 0);
  Addr.sin_family := AF_INET;
  Addr.sin_port := htons(Word(APort));
  Addr.sin_addr.s_addr := INADDR_ANY;
  if fpbind(LSock, PSockAddr(@Addr), SizeOf(Addr)) <> 0 then
  begin
    CloseSocket(LSock);
    AError := Format('端口 %d 已被占用或无法监听', [APort]);
    Exit;
  end;
  if fplisten(LSock, 8) <> 0 then
  begin
    CloseSocket(LSock);
    AError := Format('端口 %d 监听失败', [APort]);
    Exit;
  end;
  FPort := APort;
  FPageFile := APageFile;
  FUploadDir := AUploadDir;
  FToken := Format('%.8x%.8x', [LongWord(Trunc(Now * 86400000)), Random($7FFFFFFF)]);
  FListenSock := LSock;
  FActive := True;
  FThread := TPhoneServerThread.Create(Self, LSock);
  Result := True;
end;

procedure TPhoneServer.Stop;
var
  T: TThread;
begin
  if FThread <> nil then
  begin
    T := FThread;
    FThread := nil;
    T.Terminate;
    T.WaitFor;
    T.Free;
  end;
  if FListenSock >= 0 then
  begin
    CloseSocket(FListenSock);
    FListenSock := -1;
  end;
  FActive := False;
  FToken := '';
end;

function TPhoneServer.Active: Boolean;
begin
  Result := FActive;
end;

function TPhoneServer.Port: Integer;
begin
  Result := FPort;
end;

function TPhoneServer.URLForHost(const AHost: string): string;
begin
  Result := Format('http://%s:%d/', [AHost, FPort]);
end;

function TPhoneServer.LanAddresses: TPhoneAddrArray;
var
  S, Tmp: string;
  I, J, Best: Integer;
  Scores: array of Integer;
  List: TPhoneAddrArray;
{$IFDEF WINDOWS}
  Size: DWORD;
  Buf: PMibIpAddrTable;
  Row: TMibIpAddrRow;
  HostName: array[0..255] of Char;
  HE: PHostEnt;
  P: PPChar;
  Addr: winsock2.TInAddr;
{$ELSE}
  IfList, Cur: PPhoneIfAddrs;
{$ENDIF}

  function ScoreOf(const AIP: string): Integer;
  var
    O1, O2: Integer;
    Parts: TStringList;
  begin
    Result := 10;
    Parts := TStringList.Create;
    try
      Parts.Delimiter := '.';
      Parts.StrictDelimiter := False;
      Parts.DelimitedText := AIP;
      if Parts.Count >= 2 then
      begin
        O1 := StrToIntDef(Parts[0], 0);
        O2 := StrToIntDef(Parts[1], 0);
        if (O1 = 192) and (O2 = 168) then Result := 100
        else if O1 = 10 then Result := 90
        else if (O1 = 172) and (O2 >= 16) and (O2 <= 31) then Result := 80
        else if (O1 = 169) and (O2 = 254) then Result := 1
        else if (O1 = 198) and ((O2 = 18) or (O2 = 19)) then Result := 5
        else if O1 = 127 then Result := 0;
      end;
    finally
      Parts.Free;
    end;
  end;

  procedure Collect(const AIP: string);
  var
    K, K2: Integer;
  begin
    if (AIP = '') or (Copy(AIP, 1, 4) = '127.') or (AIP = '0.0.0.0') then Exit;
    K := -1;
    for K2 := 0 to High(List) do
      if List[K2] = AIP then K := K2;
    if K < 0 then
    begin
      SetLength(List, Length(List) + 1);
      List[High(List)] := AIP;
    end;
  end;

begin
  SetLength(List, 0);
  {$IFDEF WINDOWS}
  { 优先用 GetIpAddrTable 枚举本机所有 IPv4（含 Wi-Fi / 有线网卡） }
  Size := 0;
  if (GetIpAddrTable(nil, @Size, False) = 122) and (Size > 0) then
  begin
    GetMem(Buf, Size);
    try
      if GetIpAddrTable(Buf, @Size, False) = 0 then
      begin
        for I := 0 to Integer(Buf^.dwNumEntries) - 1 do
        begin
          Row := Buf^.table[I];
          if (Row.wType and $0008) <> 0 then Continue; // 未连接
          if (Row.wType and $0040) <> 0 then Continue; // 已删除
          S := Format('%d.%d.%d.%d', [Row.dwAddr and $FF,
            (Row.dwAddr shr 8) and $FF, (Row.dwAddr shr 16) and $FF,
            (Row.dwAddr shr 24) and $FF]);
          Collect(S);
        end;
      end;
    finally
      FreeMem(Buf);
    end;
  end;
  { 兜底：主机名解析 }
  if Length(List) = 0 then
  begin
    if gethostname(@HostName[0], SizeOf(HostName)) = 0 then
    begin
      HE := gethostbyname(@HostName[0]);
      if HE <> nil then
      begin
        P := PPChar(HE^.h_addr_list);
        while (P <> nil) and (P^ <> nil) do
        begin
          FillChar(Addr, SizeOf(Addr), 0);
          Move(P^, Addr, SizeOf(Addr));
          Collect(StrPas(inet_ntoa(Addr)));
          Inc(P);
        end;
      end;
    end;
  end;
  {$ELSE}
  { 非 Windows：用 getifaddrs 枚举本机 IPv4 网卡地址 }
  IfList := nil;
  if getifaddrs(@IfList) = 0 then
  begin
    try
      Cur := IfList;
      while Cur <> nil do
      begin
        if (Cur^.ifa_addr <> nil) and (Cur^.ifa_addr^.sa_family = AF_INET) then
          Collect(NetAddrToStr(PInetSockAddr(Cur^.ifa_addr)^.sin_addr));
        Cur := Cur^.ifa_next;
      end;
    finally
      freeifaddrs(IfList);
    end;
  end;
  { 兜底：取默认路由出口网卡地址 }
  if Length(List) = 0 then
    Collect(PrimaryOutboundIP);
  {$ENDIF}
  { 私有局域网地址优先（192.168 > 10 > 172.16-31 > 其他） }
  SetLength(Scores, Length(List));
  for I := 0 to High(List) do Scores[I] := ScoreOf(List[I]);
  for I := 0 to High(List) - 1 do
    for J := I + 1 to High(List) do
      if Scores[J] > Scores[I] then
      begin
        Best := Scores[I]; Scores[I] := Scores[J]; Scores[J] := Best;
        Tmp := List[I]; List[I] := List[J]; List[J] := Tmp;
      end;
  Result := List;
end;

procedure TPhoneServer.EnqueueUpload(const AUpload: TPhoneUpload);
begin
  FLock.Enter;
  try
    SetLength(FQueue, Length(FQueue) + 1);
    FQueue[High(FQueue)] := AUpload;
    Inc(FReceived);
  finally
    FLock.Leave;
  end;
end;

function TPhoneServer.TakeUploads: TPhoneUploadArray;
begin
  FLock.Enter;
  try
    Result := FQueue;
    SetLength(FQueue, 0);
  finally
    FLock.Leave;
  end;
end;

function TPhoneServer.ReceivedCount: Integer;
begin
  FLock.Enter;
  try
    Result := FReceived;
  finally
    FLock.Leave;
  end;
end;

function TPhoneServer.NextFileStamp: string;
begin
  FLock.Enter;
  try
    Inc(FCounter);
    Result := FormatDateTime('yyyymmdd_hhnnss', Now) + '_' + Format('%.3d', [FCounter]);
  finally
    FLock.Leave;
  end;
end;

end.
