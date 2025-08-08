unit Win.Shell.DropHandler;

(*
OutputDebugStringの使用: IDEのデバッガに依存せず、Windowsのデバッグメッセージ機構を利用する。これにより、SysinternalsのDebugViewなどのツールでログをリアルタイムに監視できる。

条件付きコンパイルシンボルの導入: {$DEFINE DEBUG_DROPHANDLER}というシンボルをユニットの先頭に追加する。これにより、デバッグコードの有効/無効を簡単に切り替えられる。

詳細なログ出力: DragEnter, DragOverの各ステップ、特にUpdateNativeDropTarget内のAPI呼び出しの成否と、コールバック関数から返される値を逐一ログに出力する。


DebugViewの準備:

MicrosoftのサイトからDebugView (Dbgview.exe) をダウンロードし、起動する。
管理者として実行するのが望ましい。
Captureメニューで "Capture Win32" が有効になっていることを確認する。

アプリケーションの実行:
上記コードを使用してアプリケーションをコンパイルし、IDEからではなく、エクスプローラから直接.exeを実行する。これにより、IDEのフリーズを回避できる。

操作の実行:
ファイル（画像ファイルなど）をエクスプローラからドラッグし、テストフォームのTListView上に移動させる。
まず、リストビューの背景（アイテムがない場所）の上を通過させる。
次に、フォルダアイテムの上を通過させる。
最後に、実行ファイル（GV.exeなど）の上を通過させる。

ログの分析:
DebugViewに[DropHandler]で始まるログが出力されるのを確認する。


*)

// MODIFIED: デバッグシンボルを追加。不要になったらコメントアウトする。
{$DEFINE DEBUG_DROPHANDLER}

interface

uses
  System.Classes, Winapi.Windows, Winapi.Ole2, System.SysUtils,
  Winapi.ShlObj, Winapi.ShellAPI, Winapi.ActiveX, Vcl.Controls,
  Win.Shell.PIDLUtils;

type
  TDropAction = (
    daCopy,
    daMove,
    daLink,
    daExecute
  );

  TShellDropEvent = procedure(Sender: TObject; const DropAction: TDropAction;
    const SourceFiles: TStrings; const TargetPath: string) of object;

  TGetTargetPathEvent = function(const Point: TPoint): string of object;

  TShellContextDropEvent = procedure(Sender: TObject; const TargetPath: string) of object;


  TDropTargetHandler = class(TInterfacedObject, IDropTarget)
  private
    FWindowHandle: HWND;
    FIsRightDrag: Boolean;
    FCurrentDropEffect: Longint;
    FCurrentDataObject: IDataObject;
    FOnShellDrop: TShellDropEvent;
    FOnGetTargetPath: TGetTargetPathEvent;
    FOnShellContextDrop: TShellContextDropEvent;

    function GetFilenamesFromDataObject(const ADataObject: IDataObject): TStrings;
    function IsPerceivedAsApplication(const APath: string): Boolean;
    procedure ShowContextMenu(const ADataObject: IDataObject; grfKeyState: Longint; const APoint: TPoint; const ATargetPath: string);
  protected
    function DragEnter(const dataObj: IDataObject; grfKeyState: Longint; pt: TPoint; var dwEffect: Longint): HResult; stdcall;
    function DragOver(grfKeyState: Longint; pt: TPoint; var dwEffect: Longint): HResult; stdcall;
    function DragLeave: HResult; stdcall;
    function Drop(const dataObj: IDataObject; grfKeyState: Longint; pt: TPoint; var dwEffect: Longint): HResult; stdcall;
  public
    constructor Create(AWindowHandle: HWND);
    destructor Destroy; override;
    property OnShellDrop: TShellDropEvent read FOnShellDrop write FOnShellDrop;
    property OnGetTargetPath: TGetTargetPathEvent read FOnGetTargetPath write FOnGetTargetPath;
    property OnShellContextDrop: TShellContextDropEvent read FOnShellContextDrop write FOnShellContextDrop;
  end;

function RegisterDropTarget(AControl: TWinControl): IDropTarget;
procedure UnregisterDropTarget(AControl: TWinControl);

implementation

uses System.IOUtils, System.Win.ComObj, Winapi.ShLwApi;

var
  CF_HDROPFormat: TFormatEtc = (cfFormat: CF_HDROP; ptd: nil; dwAspect: DVASPECT_CONTENT; lindex: -1; tymed: TYMED_HGLOBAL);

const
  ASSOCF_INIT_DEFAULT = ASSOCF_INIT_IGNOREUNKNOWN;
  ASSOCSTR_PERCEIVEDTYPE = ASSOCSTR_CONTENTTYPE;

{$IFDEF DEBUG_DROPHANDLER}
procedure DebugOut(const AFormat: string; const AArgs: array of const);
var
  S: string;
begin
  try
    S := '[DropHandler] ' + Format(AFormat, AArgs);
    OutputDebugString(PChar(S));
  except
    on E: Exception do
      OutputDebugString(PChar('[DropHandler] FORMATTING ERROR: ' + E.Message));
  end;
end;
{$ENDIF}

{ TDropTargetHandler }

constructor TDropTargetHandler.Create(AWindowHandle: HWND);
begin
  inherited Create;
  FWindowHandle := AWindowHandle;
  {$IFDEF DEBUG_DROPHANDLER}DebugOut('Instance Created for HWND: $%X', [NativeUInt(AWindowHandle)]);{$ENDIF}
end;

destructor TDropTargetHandler.Destroy;
begin
  {$IFDEF DEBUG_DROPHANDLER}DebugOut('Instance Destroyed', []);{$ENDIF}
  inherited Destroy;
end;

function TDropTargetHandler.DragEnter(const dataObj: IDataObject; grfKeyState: Longint; pt: TPoint; var dwEffect: Longint): HResult; stdcall;
begin
  FCurrentDataObject := dataObj;
  FIsRightDrag := (grfKeyState and MK_RBUTTON) = MK_RBUTTON;
  dwEffect := DROPEFFECT_COPY or DROPEFFECT_MOVE or DROPEFFECT_LINK;
  Result := S_OK;
end;

function TDropTargetHandler.DragLeave: HResult; stdcall;
begin
  FCurrentDataObject := nil;
  FIsRightDrag := False;
  FCurrentDropEffect := DROPEFFECT_NONE;
  Result := S_OK;
end;

function TDropTargetHandler.DragOver(grfKeyState: Longint; pt: TPoint; var dwEffect: Longint): HResult; stdcall;
var
  TargetPath, FirstSourcePath: string;
  SourceFiles: TStrings;
begin
  if not Assigned(FCurrentDataObject) then
  begin
    dwEffect := DROPEFFECT_NONE;
    Result := E_UNEXPECTED;
    Exit;
  end;

  if Assigned(FOnGetTargetPath) then
    TargetPath := FOnGetTargetPath(pt)
  else
    TargetPath := '';

  if TargetPath.IsEmpty then
  begin
    dwEffect := DROPEFFECT_NONE;
  end
  else if IsPerceivedAsApplication(TargetPath) then
  begin
    dwEffect := DROPEFFECT_LINK;
  end
  else if TDirectory.Exists(TargetPath) then
  begin
    if FIsRightDrag then
    begin
      dwEffect := DROPEFFECT_COPY or DROPEFFECT_MOVE or DROPEFFECT_LINK;
    end
    else
    begin
      if (grfKeyState and (MK_CONTROL or MK_SHIFT)) = (MK_CONTROL or MK_SHIFT) then
        dwEffect := DROPEFFECT_LINK
      else if (grfKeyState and MK_CONTROL) = MK_CONTROL then
        dwEffect := DROPEFFECT_COPY
      else if (grfKeyState and MK_SHIFT) = MK_SHIFT then
        dwEffect := DROPEFFECT_MOVE
      else
      begin
        SourceFiles := GetFilenamesFromDataObject(FCurrentDataObject);
        try
          if SourceFiles.Count > 0 then
          begin
            FirstSourcePath := SourceFiles[0];
            if SameText(ExtractFileDrive(FirstSourcePath), ExtractFileDrive(TargetPath)) then
              dwEffect := DROPEFFECT_MOVE
            else
              dwEffect := DROPEFFECT_COPY;
          end
          else
            dwEffect := DROPEFFECT_COPY;
        finally
          SourceFiles.Free;
        end;
      end;
    end;
  end
  else
  begin
    dwEffect := DROPEFFECT_NONE;
  end;

  FCurrentDropEffect := dwEffect;
  Result := S_OK;
end;

function TDropTargetHandler.Drop(const dataObj: IDataObject; grfKeyState: Longint; pt: TPoint; var dwEffect: Longint): HResult; stdcall;
var
  TargetPath, FirstSourcePath: string;
  SourceFiles: TStrings;
  DropAction: TDropAction;
begin
  Result := E_FAIL;
  dwEffect := FCurrentDropEffect;

  if dwEffect = DROPEFFECT_NONE then
  begin
    FCurrentDataObject := nil;
    Exit;
  end;

  if Assigned(FOnGetTargetPath) then
    TargetPath := FOnGetTargetPath(pt)
  else
    TargetPath := '';

  if TargetPath.IsEmpty then
  begin
    FCurrentDataObject := nil;
    Exit;
  end;

  if FIsRightDrag then
  begin
    ShowContextMenu(dataObj, grfKeyState, pt, TargetPath);
    Result := S_OK;
  end
  else
  begin
    if not Assigned(FOnShellDrop) then
    begin
      FCurrentDataObject := nil;
      Exit;
    end;

    SourceFiles := GetFilenamesFromDataObject(dataObj);
    try
      if SourceFiles.Count = 0 then
      begin
        Result := S_OK;
        Exit;
      end;

      if IsPerceivedAsApplication(TargetPath) then
      begin
        DropAction := daExecute;
      end
      else
      begin
        if (grfKeyState and (MK_CONTROL or MK_SHIFT)) = (MK_CONTROL or MK_SHIFT) then
          DropAction := daLink
        else if (grfKeyState and MK_CONTROL) = MK_CONTROL then
          DropAction := daCopy
        else if (grfKeyState and MK_SHIFT) = MK_SHIFT then
          DropAction := daMove
        else
        begin
          FirstSourcePath := SourceFiles[0];
          if SameText(ExtractFileDrive(FirstSourcePath), ExtractFileDrive(TargetPath)) then
            DropAction := daMove
          else
            DropAction := daCopy;
        end;
      end;

      FOnShellDrop(Self, DropAction, SourceFiles, TargetPath);
      Result := S_OK;

    finally
      SourceFiles.Free;
    end;
  end;

  FCurrentDataObject := nil;
end;

function TDropTargetHandler.GetFilenamesFromDataObject(const ADataObject: IDataObject): TStrings;
var
  Medium: TStgMedium;
  i: Integer;
  DropHandle: HDROP;
  Filename: array[0..MAX_PATH] of Char;
begin
  Result := TStringList.Create;
  if not Assigned(ADataObject) then Exit;
  if ADataObject.GetData(CF_HDROPFormat, Medium) = S_OK then
  begin
    DropHandle := Medium.hGlobal;
    if DropHandle <> 0 then
    begin
      for i := 0 to DragQueryFile(DropHandle, $FFFFFFFF, nil, 0) - 1 do
      begin
        DragQueryFile(DropHandle, i, Filename, MAX_PATH);
        Result.Add(Filename);
      end;
    end;
    ReleaseStgMedium(Medium);
  end;
end;

function TDropTargetHandler.IsPerceivedAsApplication(const APath: string): Boolean;
var
  PathToTest: string;
  Ext: string;
  ShellLink: IShellLink;
  PersistFile: IPersistFile;
  LinkTarget: array[0..MAX_PATH-1] of Char;
  FindData: TWin32FindData;
  PerceivedType: PWideChar;
  dwSize: DWORD;
  hr: HRESULT;
begin
  Result := False;
  PathToTest := APath;

  if not TFile.Exists(PathToTest) then Exit;

  if SameText(TPath.GetExtension(PathToTest), '.lnk') then
  begin
    if SUCCEEDED(CoCreateInstance(CLSID_ShellLink, nil, CLSCTX_INPROC_SERVER, IID_IShellLink, ShellLink)) then
    begin
      if SUCCEEDED(ShellLink.QueryInterface(IID_IPersistFile, PersistFile)) then
      begin
        if SUCCEEDED(PersistFile.Load(PWideChar(APath), STGM_READ)) then
        begin
          if SUCCEEDED(ShellLink.GetPath(LinkTarget, MAX_PATH, FindData, SLGP_UNCPRIORITY)) then
            PathToTest := LinkTarget
          else
            Exit;
        end else Exit;
      end else Exit;
    end else Exit;
  end;

  if TDirectory.Exists(PathToTest) then Exit;
  if not TFile.Exists(PathToTest) then Exit;

  Ext := TPath.GetExtension(PathToTest).ToLower;

  if (Ext = '.exe') or (Ext = '.com') or (Ext = '.bat') or (Ext = '.cmd') then
  begin
    Result := True;
    {$IFDEF DEBUG_DROPHANDLER}DebugOut('"%s" is App by Extension.', [APath]);{$ENDIF}
    Exit;
  end;

  PerceivedType := nil;
  dwSize := 0;
  hr := AssocQueryString(ASSOCF_INIT_DEFAULT, ASSOCSTR_PERCEIVEDTYPE, PChar(PathToTest), nil, nil, @dwSize);
  if (hr = S_OK) and (dwSize > 0) then
  begin
    GetMem(PerceivedType, dwSize * SizeOf(WideChar));
    try
      hr := AssocQueryString(ASSOCF_INIT_DEFAULT, ASSOCSTR_PERCEIVEDTYPE, PChar(PathToTest), nil, PerceivedType, @dwSize);
      if SUCCEEDED(hr) then
      begin
        Result := SameText(PerceivedType, 'application');
        {$IFDEF DEBUG_DROPHANDLER}DebugOut('"%s" PerceivedType: %s -> IsApp: %s', [APath, string(PerceivedType), BoolToStr(Result, True)]);{$ENDIF}
      end;
    finally
      FreeMem(PerceivedType);
    end;
  end;
end;

procedure TDropTargetHandler.ShowContextMenu(const ADataObject: IDataObject; grfKeyState: Longint; const APoint: TPoint; const ATargetPath: string);
var
  DestFolderPath: string;
  DestFolderPIDL: PItemIDList;
  DesktopFolder, DestShellFolder: IShellFolder;
  NativeDropTarget: IDropTarget;
  Effect: Longint;
  PopupHandle: HMenu;
  Cmd: Cardinal;
  SourceFiles: TStrings;
  KeyStateToPass: Longint;
  hr: HRESULT; // MODIFIED: HRESULTを追跡するための変数
begin
  if IsPerceivedAsApplication(ATargetPath) then
  begin
    PopupHandle := CreatePopupMenu;
    if PopupHandle = 0 then Exit;
    try
      AppendMenu(PopupHandle, MF_STRING, 1, PChar('"' + TPath.GetFileName(ATargetPath) + '" で開く'));
      AppendMenu(PopupHandle, MF_SEPARATOR, 0, nil);
      AppendMenu(PopupHandle, MF_STRING, 2, 'キャンセル');

      Cmd := Cardinal(TrackPopupMenuEx(PopupHandle, TPM_RETURNCMD or TPM_RIGHTBUTTON, APoint.X, APoint.Y, FWindowHandle, nil));

      if (Cmd = 1) and Assigned(FOnShellDrop) then
      begin
        SourceFiles := GetFilenamesFromDataObject(ADataObject);
        try
          FOnShellDrop(Self, daExecute, SourceFiles, ATargetPath);
        finally
          SourceFiles.Free;
        end;
      end;
    finally
      DestroyMenu(PopupHandle);
    end;
  end
  else
  begin
    if TDirectory.Exists(ATargetPath) then
      DestFolderPath := ATargetPath
    else if TFile.Exists(ATargetPath) then
      DestFolderPath := TPath.GetDirectoryName(ATargetPath)
    else
      Exit;

    NativeDropTarget := nil;
    DestFolderPIDL := GetPIDLFromPath(DestFolderPath);
    if not Assigned(DestFolderPIDL) then Exit;
    try
      if SUCCEEDED(SHGetDesktopFolder(DesktopFolder)) then
        if SUCCEEDED(DesktopFolder.BindToObject(DestFolderPIDL, nil, IID_IShellFolder, Pointer(DestShellFolder))) then
          DestShellFolder.CreateViewObject(FWindowHandle, IID_IDropTarget, Pointer(NativeDropTarget));

      if not Assigned(NativeDropTarget) then Exit;

      try
        KeyStateToPass := grfKeyState or MK_RBUTTON;
        Effect := DROPEFFECT_COPY or DROPEFFECT_MOVE or DROPEFFECT_LINK;

        hr := NativeDropTarget.DragEnter(ADataObject, KeyStateToPass, APoint, Effect);
        if SUCCEEDED(hr) then
        begin
          hr := NativeDropTarget.DragOver(KeyStateToPass, APoint, Effect);
          if SUCCEEDED(hr) then
          begin
            // MODIFIED: CRITICAL FIX
            // Dropを呼び出す直前に、許可される全効果を再設定する。
            // これにより、シェルはすべての選択肢を含むメニューを構築する。
            Effect := DROPEFFECT_COPY or DROPEFFECT_MOVE or DROPEFFECT_LINK;

            hr := NativeDropTarget.Drop(ADataObject, KeyStateToPass, APoint, Effect);
          end;
          NativeDropTarget.DragLeave;
        end;
      finally
      end;
    finally
      CoTaskMemFree(DestFolderPIDL);
    end;
  end;

  if Assigned(FOnShellContextDrop) then
    FOnShellContextDrop(Self, ATargetPath);
end;

{ Helper Functions }

function RegisterDropTarget(AControl: TWinControl): IDropTarget;
begin
  Result := nil;
  if not (csDesigning in AControl.ComponentState) and (AControl.Handle <> 0) then
  begin
    Result := TDropTargetHandler.Create(AControl.Handle);
    if RegisterDragDrop(AControl.Handle, Result) <> S_OK then
      Result := nil;
  end;
end;

procedure UnregisterDropTarget(AControl: TWinControl);
begin
  if not (csDesigning in AControl.ComponentState) and (AControl.Handle <> 0) then
    RevokeDragDrop(AControl.Handle);
end;

initialization
  // PreferredDropEffectはシェルの挙動を過度に上書きするため、使用しない

end.
