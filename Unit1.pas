unit Unit1;

interface

uses
  Winapi.Windows, Winapi.Messages, System.SysUtils, System.Variants, System.Classes, Vcl.Graphics,
  Vcl.Controls, Vcl.Forms, Vcl.Dialogs, Vcl.ComCtrls, Vcl.Buttons, Vcl.StdCtrls,
//ここから D&D に必要な uses
  Winapi.ShellAPI, Winapi.ActiveX,
  System.Types, System.IOUtils,
  Win.Shell.DropHandler;

type
  TForm1 = class(TForm)
    ListView1: TListView;
    Edit1: TEdit;
    Label1: TLabel;
    Button1: TButton;
    procedure FormCreate(Sender: TObject);
    procedure FormDestroy(Sender: TObject);
    procedure ListView1CustomDrawItem(Sender: TCustomListView; Item: TListItem;
      State: TCustomDrawState; var DefaultDraw: Boolean);
    procedure Button1Click(Sender: TObject);
    procedure FormShow(Sender: TObject);
  private
    { Private 宣言 }
    FDropTarget: IDropTarget;
    FCurrentFolder: string;
    procedure SetPath(Path:string);
    function GetFullPath(Item: TListItem): string;

// ドラッグ＆ドロップイベントハンドラ
    function DropTargetGetTargetPath(const Point: TPoint): string;
    procedure DropTargetShellDrop(Sender: TObject; const DropAction: TDropAction;
      const SourceFiles: TStrings; const TargetPath: string);
    procedure DropTargetContextDrop(Sender: TObject; const TargetPath: string);
  public
    { Public 宣言 }
  end;

var
  Form1: TForm1;

implementation

{$R *.dfm}

const
  LinkExt='.lnk';

// TDropTargetHandlerのコールバック。現在のターゲットパスを返す。
procedure TForm1.Button1Click(Sender: TObject);
begin
  SetPath(Edit1.Text);
end;

// ドラッグ＆ドロップ完了時の処理
procedure TForm1.DropTargetContextDrop(Sender: TObject;
  const TargetPath: string);
begin
//  ShowMessageFmt('Context menu was shown for target: %s'#13#10'The shell handled the operation.', [TargetPath]);
// 必要であればUIの更新などを行う
end;

function TForm1.DropTargetGetTargetPath(const Point: TPoint): string;
var
  DropItem: TListItem;
  LocalPoint: TPoint;
begin
  // ListViewのクライアント座標に変換
  LocalPoint := ListView1.ScreenToClient(Point);
  DropItem := ListView1.GetItemAt(LocalPoint.X, LocalPoint.Y);

  if Assigned(DropItem) then
    Result := GetFullPath(DropItem) // アイテム上の場合はそのフルパス
  else
    Result := FCurrentFolder; // アイテム上でない場合はカレントフォルダ
end;

// ドラッグ＆ドロップ時の処理
procedure TForm1.DropTargetShellDrop(Sender: TObject;
  const DropAction: TDropAction; const SourceFiles: TStrings;
  const TargetPath: string);
var
  ActionStr: string;
  FirstTarget:string;
  SEInfo: TShellExecuteInfo;
  i:integer;
begin
  if ((not DirectoryExists(TargetPath))and(not FileExists(TargetPath)))or
          (SourceFiles.Count < 0) then exit;
  FirstTarget:=SourceFiles[0];

  case DropAction of
    daCopy: ActionStr := 'Copy';
    daMove: ActionStr := 'Move';
    daLink: ActionStr := 'Link';
    daExecute: ActionStr := 'Execute';
  else
    ActionStr := 'Unknown';
  end;

{  ShowMessageFmt('Action: %s'#13#10'Source Count: %d'#13#10'Target: %s',
    [ActionStr, SourceFiles.Count, TargetPath]);
  exit;}

  // --- ここに実際のファイル操作を実装 ---
  // 例：daExecuteの場合
  if DropAction = daExecute then
  begin
    FillChar(SEInfo, SizeOf(SEInfo), 0);
    SEInfo.cbSize := SizeOf(SEInfo);
    SEInfo.fMask := SEE_MASK_FLAG_NO_UI;
    SEInfo.Wnd := Handle;
    SEInfo.lpFile := PChar(TargetPath); // 実行ファイル
    SEInfo.lpParameters := PChar(SourceFiles[0]); // パラメータとしてソースファイルを渡す
    SEInfo.nShow := SW_SHOWNORMAL;
    ShellExecuteEx(@SEInfo);
  end;

  if DropAction = daLink then
  begin
    if MessageDlg('複数のファイルがドロップされましたが'+#13+
            'すべてのショートカットを作成してよろしいですか？',
               mtConfirmation,mbOkCancel,0)<>mrOk then exit;
    for i:=0 to SourceFiles.Count-1 do
    begin
      //ショートカット作成
    end;
    exit;
  end;
  begin
    //コピー or 移動
  end;
end;

procedure TForm1.FormCreate(Sender: TObject);
begin
  ShowHint:=True;

  ListView1.DoubleBuffered:=True;
  ListView1.ViewStyle:=vsReport;
  ListView1.Columns.Add.Width:=300;

  FDropTarget := RegisterDropTarget(ListView1);
  if Assigned(FDropTarget) then
  begin
    with (FDropTarget as TDropTargetHandler) do
    begin
      OnGetTargetPath := DropTargetGetTargetPath;
      OnShellDrop := DropTargetShellDrop;
      OnShellContextDrop := DropTargetContextDrop;
    end;
  end;
end;

procedure TForm1.FormDestroy(Sender: TObject);
begin
  if Assigned(FDropTarget) then FDropTarget := nil;
end;

procedure TForm1.FormShow(Sender: TObject);
const
  Path='C:\';
begin
  OnShow:=nil;

  Edit1.Text:=Path;
  SetPath(Path);
end;

function TForm1.GetFullPath(Item: TListItem): string;
begin
  // アイテムのキャプションからフルパスを組み立てる
  Result := TPath.Combine(FCurrentFolder, Item.Caption);
end;

procedure TForm1.ListView1CustomDrawItem(Sender: TCustomListView;
  Item: TListItem; State: TCustomDrawState; var DefaultDraw: Boolean);
begin
  if DirectoryExists(GetFullPath(Item)) then
    Sender.Canvas.Font.Color:=clGreen else Sender.Canvas.Font.Color:=clWindowText;
end;

procedure TForm1.SetPath(Path: string);
var
  FileNames,
  Folders: TStringDynArray;
  FileName,
  FolderName: string;
const
  SearchPattern='*.*'; //テストしやすいように定数宣言
//  SearchPattern='*.exe';
begin
  FCurrentFolder := Path;
  ListView1.Hint := FCurrentFolder;
  ListView1.Items.Clear;

  ListView1.Items.BeginUpdate;
  try
    Folders:=TDirectory.GetDirectories(FCurrentFolder);
    for FolderName in Folders do
    begin
      ListView1.Items.Add.Caption:=ExtractFileName(FolderName);
    end;

    FileNames:=TDirectory.GetFiles(FCurrentFolder,SearchPattern,TSearchOption.soTopDirectoryOnly);
    for FileName in FileNames do
    begin
      ListView1.Items.Add.Caption:=ExtractFileName(FileName);
    end;
  finally
    ListView1.Items.EndUpdate;
  end;

  Caption:=IntToStr(ListView1.Items.Count)+' 個のアイテム'+' / '+Path;
end;

end.
