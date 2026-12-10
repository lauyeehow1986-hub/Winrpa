unit mainform;
{ CardioSys (Pascal) - login, splash and main window, all built in code so the
  same source compiles in Lazarus and in Delphi (no .lfm/.dfm files).

  Deliberately hard for UI Automation, like many real Delphi apps:
  - Home and Export PDF are TSpeedButtons (no window handle, not in the UIA tree).
  - The search results are a TStringGrid (self-drawn; its rows are not exposed).
  Synthetic data only. }

{$IFDEF FPC}{$MODE DELPHI}{$ENDIF}

interface

uses
  SysUtils, Classes, Graphics, Controls, Forms, StdCtrls, ExtCtrls, ComCtrls, Grids, Buttons, Dialogs,
  cisdata;

type
  TLoginForm = class(TForm)
  private
    FUser, FPass: TEdit;
    procedure LoginClick(Sender: TObject);
  public
    constructor CreateNew(AOwner: TComponent; Dummy: Integer = 0); override;
    class function Execute: Boolean;
  end;

  TSplashForm = class(TForm)
  private
    FText: TLabel;
    FBar: TProgressBar;
    FTimer: TTimer;
    FStart, FTotal: Cardinal;
    procedure Tick(Sender: TObject);
  public
    constructor CreateNew(AOwner: TComponent; Dummy: Integer = 0); override;
    class procedure Execute;
  end;

  TMainForm = class(TForm)
  private
    FToolbar, FBanner, FHome, FHomeTop, FRecord: TPanel;
    FBtnHome, FBtnExport: TSpeedButton;
    FBannerText: TLabel;
    FProc: TEdit;
    FSearch, FOpen: TButton;
    FGrid: TStringGrid;
    FTabs: TPageControl;
    FMemos: array[0..3] of TMemo;
    FDocs: TListView;
    FStatus: TStatusBar;
    FSearchTimer: TTimer;
    FSave: TSaveDialog;
    FPendingQuery: string;
    FFound, FCurrent, FPrevTab: Integer;
    FReverting: Boolean;
    procedure Build;
    procedure SetStatus(const S: string);
    procedure TryFocus(C: TWinControl);
    procedure ClearGrid;
    procedure GoHome;
    procedure OpenRecord;
    procedure ShowTab(T: Integer);
    procedure StartSearch;
    procedure FinishSearch(Sender: TObject);
    procedure TryExport;
    procedure SaveReport;
    procedure HomeClick(Sender: TObject);
    procedure ExportClick(Sender: TObject);
    procedure SearchClick(Sender: TObject);
    procedure OpenClick(Sender: TObject);
    procedure ProcKeyPress(Sender: TObject; var Key: Char);
    procedure GridClick(Sender: TObject);
    procedure GridDblClick(Sender: TObject);
    procedure GridKeyDown(Sender: TObject; var Key: Word; Shift: TShiftState);
    procedure TabsChange(Sender: TObject);
  public
    constructor Create(AOwner: TComponent); override;
  end;

var
  CisMain: TMainForm; { not "MainForm": Delphi treats that as the unit name mainform }

procedure RunCardioSys;

implementation

const
  TabNames: array[0..4] of string = ('Summary', 'Procedure', 'Haemodynamics', 'Medications', 'Reports');
  MedsTab = 3;
  ReportsTab = 4;
  KeyReturn = 13;

function S(V: Integer): Integer;
begin
  Result := (V * Screen.PixelsPerInch + 48) div 96;
end;

procedure SetUiFont(F: TForm);
begin
  F.Font.Name := 'Segoe UI';
  F.Font.Size := 9;
end;

function Ask(const Text: string; DlgType: TMsgDlgType; Buttons: TMsgDlgButtons): Integer;
var
  Answer: string;
begin
  LogEvent('dialog', ['text', 'kind'], [Text, 'messagedlg']);
  Result := MessageDlg(Text, DlgType, Buttons, 0);
  case Result of
    mrYes: Answer := 'Yes';
    mrNo: Answer := 'No';
    mrOk: Answer := 'OK';
  else
    Answer := 'Cancel';
  end;
  LogEvent('dialog_answer', ['text', 'answer'], [Text, Answer]);
end;

procedure MaybeSessionWarning;
begin
  if (OptChaos > 0) and (Rand01 < OptChaos) then
    Ask('Session will expire in 5 minutes.', mtInformation, [mbOK]);
end;

function MakeLabel(AOwner: TComponent; AParent: TWinControl; const Text: string; X, Y: Integer): TLabel;
begin
  Result := TLabel.Create(AOwner);
  Result.Parent := AParent;
  Result.Caption := Text;
  Result.Left := X;
  Result.Top := Y;
end;

{ ---------------------------------------------------------------- login }

constructor TLoginForm.CreateNew(AOwner: TComponent; Dummy: Integer);
var
  T: TLabel;
  B: TButton;
begin
  inherited CreateNew(AOwner, Dummy);
  SetUiFont(Self);
  Caption := 'CardioSys ' + EmDash + ' Sign in';
  BorderStyle := bsDialog;
  Position := poScreenCenter;
  ClientWidth := S(420);
  ClientHeight := S(180);

  T := MakeLabel(Self, Self, 'CardioSys ' + EmDash + ' Cardiology Information System (test build, synthetic data)',
    S(20), S(16));
  T.Font.Style := [fsBold];
  MakeLabel(Self, Self, 'User ID', S(20), S(56));
  FUser := TEdit.Create(Self);
  FUser.Parent := Self;
  FUser.SetBounds(S(120), S(52), S(260), S(26));
  FUser.Name := 'UserId';
  FUser.Text := '';
  MakeLabel(Self, Self, 'Password', S(20), S(94));
  FPass := TEdit.Create(Self);
  FPass.Parent := Self;
  FPass.SetBounds(S(120), S(90), S(260), S(26));
  FPass.Name := 'Password';
  FPass.Text := '';
  FPass.PasswordChar := '*';
  B := TButton.Create(Self);
  B.Parent := Self;
  B.Caption := 'Log in';
  B.Default := True;
  B.SetBounds(S(280), S(132), S(100), S(30));
  B.OnClick := LoginClick;
  ActiveControl := FUser;
end;

procedure TLoginForm.LoginClick(Sender: TObject);
var
  U: string;
begin
  U := Trim(FUser.Text);
  if (U = 'cardio1') and (FPass.Text = 'Test-1234') then
  begin
    LogEvent('login_ok', ['user'], [U]);
    ModalResult := mrOk;
  end
  else
  begin
    LogEvent('login_fail', ['user'], [U]);
    Ask('Invalid user ID or password.', mtError, [mbOK]);
    FPass.Text := '';
    FPass.SetFocus;
  end;
end;

class function TLoginForm.Execute: Boolean;
var
  F: TLoginForm;
begin
  F := TLoginForm.CreateNew(nil);
  try
    Result := F.ShowModal = mrOk;
  finally
    F.Free;
  end;
end;

{ ---------------------------------------------------------------- splash }

constructor TSplashForm.CreateNew(AOwner: TComponent; Dummy: Integer);
begin
  inherited CreateNew(AOwner, Dummy);
  SetUiFont(Self);
  Caption := 'CardioSys ' + EmDash + ' Loading';
  BorderStyle := bsSingle;
  BorderIcons := [];
  Position := poScreenCenter;
  ClientWidth := S(420);
  ClientHeight := S(100);
  FText := MakeLabel(Self, Self, 'Connecting to procedure database', S(20), S(20));
  FBar := TProgressBar.Create(Self);
  FBar.Parent := Self;
  FBar.SetBounds(S(20), S(52), S(380), S(18));
  FBar.Min := 0;
  FBar.Max := 100;
  FStart := TickMs;
  if OptFast then FTotal := 300 else FTotal := 2000 + Cardinal(Trunc(Rand01 * 4000));
  FTimer := TTimer.Create(Self);
  FTimer.Interval := 50;
  FTimer.OnTimer := Tick;
  FTimer.Enabled := True;
end;

procedure TSplashForm.Tick(Sender: TObject);
const
  Steps: array[0..3] of string = ('Connecting to procedure database', 'Loading worklists',
    'Checking report signatures', 'Starting');
var
  El: Cardinal;
  F: Double;
  Si: Integer;
begin
  El := TickMs - FStart;
  F := El / FTotal;
  Si := Trunc(F * 4);
  if Si > 3 then Si := 3;
  FText.Caption := Steps[Si];
  if F > 1 then FBar.Position := 100 else FBar.Position := Trunc(F * 100);
  if El >= FTotal then
  begin
    FTimer.Enabled := False;
    ModalResult := mrOk;
  end;
end;

class procedure TSplashForm.Execute;
var
  F: TSplashForm;
begin
  F := TSplashForm.CreateNew(nil);
  try
    F.ShowModal;
  finally
    F.Free;
  end;
end;

{ ---------------------------------------------------------------- main }

constructor TMainForm.Create(AOwner: TComponent);
begin
  { No .lfm/.dfm: skip resource loading. }
  inherited CreateNew(AOwner);
  Build;
end;

procedure TMainForm.Build;
var
  i: Integer;
  Sheet: TTabSheet;
  Col: TListColumn;
  Title: TLabel;
const
  GridCols: array[0..5] of string = ('Procedure no.', 'MRN', 'Patient', 'Procedure', 'Date', 'Cardiologist');
  GridWidths: array[0..5] of Integer = (120, 100, 180, 260, 100, 160);
begin
  SetUiFont(Self);
  Caption := 'CardioSys ' + EmDash + ' Pascal';
  Position := poScreenCenter;
  Width := S(1100);
  Height := S(720);
  FFound := -1;
  FCurrent := -1;
  FPrevTab := 0;

  FStatus := TStatusBar.Create(Self);
  FStatus.Parent := Self;
  FStatus.SimplePanel := True;

  { Toolbar: a panel with two speed buttons. }
  FToolbar := TPanel.Create(Self);
  FToolbar.Parent := Self;
  FToolbar.Align := alTop;
  FToolbar.Height := S(40);
  FToolbar.BevelOuter := bvNone;
  FToolbar.Caption := '';
  FBtnHome := TSpeedButton.Create(Self);
  FBtnHome.Parent := FToolbar;
  FBtnHome.SetBounds(S(6), S(5), S(90), S(30));
  FBtnHome.Caption := HomeGlyph + ' Home';
  FBtnHome.Flat := True;
  FBtnHome.OnClick := HomeClick;
  FBtnExport := TSpeedButton.Create(Self);
  FBtnExport.Parent := FToolbar;
  FBtnExport.SetBounds(S(100), S(5), S(110), S(30));
  FBtnExport.Caption := 'Export PDF';
  FBtnExport.Flat := True;
  FBtnExport.OnClick := ExportClick;
  Title := MakeLabel(Self, FToolbar, 'CardioSys ' + EmDash + ' Cardiology Information System', S(230), S(12));
  Title.Font.Style := [fsBold];

  { Patient banner (record view only). }
  FBanner := TPanel.Create(Self);
  FBanner.Parent := Self;
  FBanner.Align := alTop;
  FBanner.Top := S(41);
  FBanner.Height := S(52);
  FBanner.BevelOuter := bvNone;
  FBanner.Caption := '';
  FBanner.Color := $005B3512;
  FBanner.ParentBackground := False;
  FBannerText := MakeLabel(Self, FBanner, '', S(12), S(6));
  FBannerText.Font.Color := $00FFFFFF;
  FBannerText.Font.Style := [fsBold];

  { Home: search box, buttons, results grid. }
  FHome := TPanel.Create(Self);
  FHome.Parent := Self;
  FHome.Align := alClient;
  FHome.BevelOuter := bvNone;
  FHome.BorderWidth := S(10);
  FHome.Caption := '';
  FHomeTop := TPanel.Create(Self);
  FHomeTop.Parent := FHome;
  FHomeTop.Align := alTop;
  FHomeTop.Height := S(44);
  FHomeTop.BevelOuter := bvNone;
  FHomeTop.Caption := '';
  MakeLabel(Self, FHomeTop, 'Procedure no.', 0, S(10));
  FProc := TEdit.Create(Self);
  FProc.Parent := FHomeTop;
  FProc.Name := 'ProcNo';
  FProc.Text := '';
  FProc.SetBounds(S(100), S(6), S(200), S(26));
  FProc.OnKeyPress := ProcKeyPress;
  FSearch := TButton.Create(Self);
  FSearch.Parent := FHomeTop;
  FSearch.Caption := 'Search';
  FSearch.SetBounds(S(310), S(4), S(90), S(30));
  FSearch.OnClick := SearchClick;
  FOpen := TButton.Create(Self);
  FOpen.Parent := FHomeTop;
  FOpen.Caption := 'Open';
  FOpen.SetBounds(S(406), S(4), S(90), S(30));
  FOpen.OnClick := OpenClick;
  FGrid := TStringGrid.Create(Self);
  FGrid.Parent := FHome;
  FGrid.Align := alClient;
  FGrid.ColCount := 6;
  FGrid.RowCount := 2;
  FGrid.FixedCols := 0;
  FGrid.FixedRows := 1;
  FGrid.DefaultRowHeight := S(24);
  FGrid.Options := [goFixedVertLine, goFixedHorzLine, goVertLine, goHorzLine, goRowSelect, goColSizing];
  for i := 0 to 5 do
  begin
    FGrid.Cells[i, 0] := GridCols[i];
    FGrid.ColWidths[i] := S(GridWidths[i]);
  end;
  FGrid.OnClick := GridClick;
  FGrid.OnDblClick := GridDblClick;
  FGrid.OnKeyDown := GridKeyDown;

  { Record: five tabs; Reports holds the document list. }
  FRecord := TPanel.Create(Self);
  FRecord.Parent := Self;
  FRecord.Align := alClient;
  FRecord.BevelOuter := bvNone;
  FRecord.BorderWidth := S(10);
  FRecord.Caption := '';
  FTabs := TPageControl.Create(Self);
  FTabs.Parent := FRecord;
  FTabs.Align := alClient;
  for i := 0 to 4 do
  begin
    Sheet := TTabSheet.Create(Self);
    Sheet.PageControl := FTabs;
    Sheet.Caption := TabNames[i];
    if i < 4 then
    begin
      FMemos[i] := TMemo.Create(Self);
      FMemos[i].Parent := Sheet;
      FMemos[i].Align := alClient;
      FMemos[i].ReadOnly := True;
      FMemos[i].BorderStyle := bsNone;
      FMemos[i].ScrollBars := ssVertical;
    end
    else
    begin
      FDocs := TListView.Create(Self);
      FDocs.Parent := Sheet;
      FDocs.Align := alClient;
      FDocs.ViewStyle := vsReport;
      FDocs.ReadOnly := True;
      FDocs.RowSelect := True;
      Col := FDocs.Columns.Add; Col.Caption := 'Document'; Col.Width := S(260);
      Col := FDocs.Columns.Add; Col.Caption := 'Type'; Col.Width := S(80);
      Col := FDocs.Columns.Add; Col.Caption := 'Status'; Col.Width := S(100);
    end;
  end;
  FTabs.ActivePageIndex := 0;
  FTabs.OnChange := TabsChange;

  FSearchTimer := TTimer.Create(Self);
  FSearchTimer.Enabled := False;
  FSearchTimer.OnTimer := FinishSearch;

  FSave := TSaveDialog.Create(Self);
  FSave.Title := 'Save report as';
  FSave.Filter := 'PDF files (*.pdf)|*.pdf';
  FSave.DefaultExt := 'pdf';
  FSave.Options := [ofOverwritePrompt, ofPathMustExist, ofEnableSizing];

  GoHome;
end;

procedure TMainForm.SetStatus(const S: string);
begin
  FStatus.SimpleText := S;
end;

procedure TMainForm.TryFocus(C: TWinControl);
begin
  if Visible and C.CanFocus then C.SetFocus;
end;

procedure TMainForm.ClearGrid;
var
  i: Integer;
begin
  for i := 0 to FGrid.ColCount - 1 do FGrid.Cells[i, 1] := '';
end;

procedure TMainForm.GoHome;
begin
  FCurrent := -1;
  FFound := -1;
  FProc.Text := '';
  ClearGrid;
  FOpen.Enabled := False;
  FRecord.Visible := False;
  FBanner.Visible := False;
  FHome.Visible := True;
  FBtnHome.Enabled := False;
  FBtnExport.Enabled := False;
  SetStatus('Ready. Built with ' + AppLabel + '.');
  TryFocus(FProc);
end;

procedure TMainForm.OpenRecord;
var
  R: TProcRec;
  It: TListItem;
begin
  if FFound < 0 then Exit;
  FCurrent := FFound;
  R := Procs[FCurrent];
  LogEvent('open', ['proc_no'], [R.ProcNo]);
  FBannerText.Caption := R.PatientName + '   MRN ' + R.Mrn + '   DOB ' + R.Dob + '   ' + R.Sex + sLineBreak +
    R.Procedure_ + '   ' + R.ProcNo;
  FDocs.Items.Clear;
  It := FDocs.Items.Add;
  It.Caption := 'Catheterisation report';
  It.SubItems.Add('PDF');
  if R.Signed = 'Y' then It.SubItems.Add('Signed') else It.SubItems.Add('Draft');
  It := FDocs.Items.Add;
  It.Caption := 'Consent form';
  It.SubItems.Add('Scan');
  It.SubItems.Add('Filed');
  FHome.Visible := False;
  FBanner.Top := FToolbar.Top + FToolbar.Height;
  FBanner.Visible := True;
  FRecord.Visible := True;
  FReverting := True;
  try
    FTabs.ActivePageIndex := 0;
  finally
    FReverting := False;
  end;
  ShowTab(0);
  FBtnHome.Enabled := True;
  SetStatus('Opened ' + R.ProcNo);
  TryFocus(FTabs);
end;

procedure TMainForm.ShowTab(T: Integer);
var
  R: TProcRec;
  Meds: TStringList;
  i: Integer;

  function Miss(const Field, Normal: string): string;
  begin
    if R.MissingField = Field then Result := '(not recorded)' else Result := Normal;
  end;

begin
  R := Procs[FCurrent];
  case T of
    0: FMemos[0].Text := 'Patient:            ' + R.PatientName + sLineBreak +
         'MRN:                ' + R.Mrn + sLineBreak +
         'Date of birth:      ' + R.Dob + sLineBreak +
         'Sex:                ' + R.Sex + sLineBreak +
         'Attending:          ' + R.Cardiologist;
    1: FMemos[1].Text := 'Procedure:          ' + R.Procedure_ + sLineBreak +
         'Date:               ' + R.ProcDate + sLineBreak +
         'Operator:           ' + R.Cardiologist + sLineBreak +
         'Contrast volume:    ' + Miss('Contrast volume', '120 mL') + sLineBreak +
         'Access site:        ' + Miss('Access site', 'Right radial') + sLineBreak +
         'Fluoroscopy time:   ' + Miss('Fluoroscopy time', '9.4 min');
    2: FMemos[2].Text := 'LVEF:               ' + R.Lvef + ' %' + sLineBreak +
         'Aortic pressure:    ' + R.AoPressure + ' mmHg' + sLineBreak +
         'LVEDP:              ' + R.LvEdp + ' mmHg' + sLineBreak +
         'Cardiac output:     ' + R.CardiacOutput + ' L/min';
    3:
      begin
        Meds := SplitStr(R.Medications, ';');
        try
          for i := 0 to Meds.Count - 1 do Meds[i] := '- ' + Meds[i];
          Meds.Add('');
          Meds.Add('Allergy status:     ' + Miss('Allergy status', 'No known drug allergies'));
          FMemos[3].Text := Meds.Text;
        finally
          Meds.Free;
        end;
      end;
  end;
  FBtnExport.Enabled := T = ReportsTab;
  FPrevTab := T;
end;

procedure TMainForm.StartSearch;
var
  Q: string;
begin
  Q := Trim(FProc.Text);
  if Q = '' then Exit;
  LogEvent('search', ['proc_no'], [Q]);
  FPendingQuery := Q;
  FFound := -1;
  ClearGrid;
  FOpen.Enabled := False;
  FSearch.Enabled := False;
  SetStatus('Searching...');
  if OptFast then FSearchTimer.Interval := 50
  else FSearchTimer.Interval := 300 + Trunc(Rand01 * 900);
  FSearchTimer.Enabled := True;
end;

procedure TMainForm.FinishSearch(Sender: TObject);
var
  i: Integer;
  R: TProcRec;
begin
  FSearchTimer.Enabled := False;
  FSearch.Enabled := True;
  i := FindProc(FPendingQuery);
  if i < 0 then
  begin
    SetStatus('No match.');
    Ask('No procedure found for ' + FPendingQuery + '.', mtWarning, [mbOK]);
    TryFocus(FProc);
    Exit;
  end;
  FFound := i;
  R := Procs[i];
  FGrid.Cells[0, 1] := R.ProcNo;
  FGrid.Cells[1, 1] := R.Mrn;
  FGrid.Cells[2, 1] := R.PatientName;
  FGrid.Cells[3, 1] := R.Procedure_;
  FGrid.Cells[4, 1] := R.ProcDate;
  FGrid.Cells[5, 1] := R.Cardiologist;
  SetStatus('1 procedure found. Select it, then Open.');
end;

procedure TMainForm.TryExport;
var
  R: TProcRec;
begin
  if (FCurrent < 0) or (FPrevTab <> ReportsTab) then Exit;
  R := Procs[FCurrent];
  if (R.Signed <> 'Y') and (Ask('Unsigned report. Export a draft copy?', mtConfirmation, [mbYes, mbNo]) <> mrYes) then
    Exit;
  MaybeSessionWarning;
  SaveReport;
end;

procedure TMainForm.SaveReport;
var
  R: TProcRec;
  Pdf: TBytes;
  FS: TFileStream;
begin
  R := Procs[FCurrent];
  FSave.FileName := R.ProcNo + '_cath_report.pdf';
  FSave.InitialDir := IncludeTrailingPathDelimiter(GetEnvironmentVariable('USERPROFILE')) + 'Documents';
  if not FSave.Execute then
  begin
    LogEvent('save_cancel', ['proc_no'], [R.ProcNo]);
    Exit;
  end;
  Pdf := MakePdf(R);
  try
    FS := TFileStream.Create(FSave.FileName, fmCreate);
    try
      FS.WriteBuffer(Pdf[0], Length(Pdf));
    finally
      FS.Free;
    end;
    LogEvent('saved', ['proc_no', 'path', 'bytes'], [R.ProcNo, FSave.FileName, IntToStr(Length(Pdf))]);
    SetStatus('Saved ' + FSave.FileName);
  except
    on E: Exception do
      Ask('Could not write ' + FSave.FileName + '.', mtError, [mbOK]);
  end;
end;

procedure TMainForm.HomeClick(Sender: TObject);
begin
  if FCurrent >= 0 then
  begin
    LogEvent('home', [], []);
    GoHome;
  end;
end;

procedure TMainForm.ExportClick(Sender: TObject);
begin
  TryExport;
end;

procedure TMainForm.SearchClick(Sender: TObject);
begin
  StartSearch;
end;

procedure TMainForm.OpenClick(Sender: TObject);
begin
  OpenRecord;
end;

procedure TMainForm.ProcKeyPress(Sender: TObject; var Key: Char);
begin
  if Key = #13 then
  begin
    Key := #0;
    StartSearch;
  end;
end;

procedure TMainForm.GridClick(Sender: TObject);
begin
  { Like a real worklist: Open is enabled once a row is chosen. }
  if FFound >= 0 then FOpen.Enabled := True;
end;

procedure TMainForm.GridDblClick(Sender: TObject);
begin
  if FFound >= 0 then OpenRecord;
end;

procedure TMainForm.GridKeyDown(Sender: TObject; var Key: Word; Shift: TShiftState);
begin
  if (Key = KeyReturn) and (FFound >= 0) then
  begin
    Key := 0;
    OpenRecord;
  end;
end;

procedure TMainForm.TabsChange(Sender: TObject);
var
  T, From: Integer;
  R: TProcRec;
begin
  if FReverting or (FCurrent < 0) then Exit;
  T := FTabs.ActivePageIndex;
  From := FPrevTab;
  R := Procs[FCurrent];
  if (T = ReportsTab) and (From = MedsTab) and (R.MissingField <> '') then
    if Ask('Record not filled: ' + R.MissingField + ' is missing. Continue anyway?', mtWarning,
      [mbYes, mbNo]) <> mrYes then
    begin
      FReverting := True;
      try
        FTabs.ActivePageIndex := From;
      finally
        FReverting := False;
      end;
      Exit;
    end;
  MaybeSessionWarning;
  LogEvent('tab', ['proc_no', 'tab'], [R.ProcNo, TabNames[T]]);
  ShowTab(T);
end;

{ ---------------------------------------------------------------- entry }

procedure RunCardioSys;
var
  FS: TFormatSettings;
begin
  ParseOptions;
  FS := FormatSettings;
  FS.DecimalSeparator := '.';
  LogEvent('start', ['seed', 'chaos', 'build', 'pid'],
    [IntToStr(OptSeed), FormatFloat('0.000', OptChaos, FS), BuildName, IntToStr(ProcessId)]);
  if not LoadProcedures(OptData) then
  begin
    MessageDlg('Could not load the procedure list (data/procedures.csv).', mtError, [mbOK], 0);
    Exit;
  end;
  Application.ShowMainForm := False;
  Application.CreateForm(TMainForm, CisMain);
  if not TLoginForm.Execute then Exit;
  TSplashForm.Execute;
  CisMain.Show;
  CisMain.BringToFront;
  CisMain.TryFocus(CisMain.FProc);
  Application.Run;
end;

end.
