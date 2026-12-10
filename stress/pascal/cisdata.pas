unit cisdata;
{ CardioSys (Pascal) - data, options, event log and PDF writer.
  Synthetic data only. Compiles with Free Pascal/Lazarus and Delphi. }

{$IFDEF FPC}{$MODE DELPHI}{$ENDIF}

interface

uses
  SysUtils, Classes;

const
  { Both builds log as "pascal" so one runner drives either; the start event
    records which compiler built it. }
  AppKind = 'pascal';
{$IFDEF FPC}
  EmDash = #$E2#$80#$94;
  HomeGlyph = #$E2#$8C#$82;
  BuildName = 'lazarus';
  AppLabel = 'Lazarus';
{$ELSE}
  EmDash = #$2014;
  HomeGlyph = #$2302;
  BuildName = 'delphi';
  AppLabel = 'Delphi';
{$ENDIF}

type
  TProcRec = record
    ProcNo, Mrn, PatientName, Dob, Sex, Procedure_, ProcDate, Cardiologist: string;
    Lvef, AoPressure, LvEdp, CardiacOutput, Medications, MissingField, Signed: string;
  end;

var
  Procs: array of TProcRec;
  OptChaos: Double = 0.2;
  OptFast: Boolean = False;
  OptSeed: Integer = 0;
  OptData: string = '';

procedure ParseOptions;
function LoadProcedures(const FileName: string): Boolean;
function FindProc(const ProcNo: string): Integer;
procedure LogEvent(const Event: string; const Keys, Values: array of string);
function MakePdf(const R: TProcRec): TBytes;
function SplitStr(const S: string; Sep: Char): TStringList;
function Rand01: Double;
function TickMs: Cardinal;
function ProcessId: Cardinal;

implementation

uses
  Windows;

function TickMs: Cardinal;
begin
  Result := GetTickCount;
end;

function ProcessId: Cardinal;
begin
  Result := GetCurrentProcessId;
end;

function SplitStr(const S: string; Sep: Char): TStringList;
var
  i, Start: Integer;
begin
  Result := TStringList.Create;
  Start := 1;
  for i := 1 to Length(S) do
    if S[i] = Sep then
    begin
      Result.Add(Copy(S, Start, i - Start));
      Start := i + 1;
    end;
  Result.Add(Copy(S, Start, Length(S) - Start + 1));
end;

function Rand01: Double;
begin
  Result := Random;
end;

function FindData: string;
var
  Dir, Cand: string;
  i: Integer;
begin
  Result := '';
  Dir := ExtractFileDir(ParamStr(0));
  for i := 0 to 5 do
  begin
    Cand := IncludeTrailingPathDelimiter(Dir) + 'data' + PathDelim + 'procedures.csv';
    if FileExists(Cand) then Exit(Cand);
    Cand := IncludeTrailingPathDelimiter(Dir) + 'stress' + PathDelim + 'data' + PathDelim + 'procedures.csv';
    if FileExists(Cand) then Exit(Cand);
    Dir := ExtractFileDir(Dir);
  end;
end;

procedure ParseOptions;
var
  i: Integer;
  A: string;
  FS: TFormatSettings;
begin
  FS := FormatSettings;
  FS.DecimalSeparator := '.';
  OptSeed := Integer(GetTickCount and $7FFFFFFF);
  OptData := FindData;
  i := 1;
  while i <= ParamCount do
  begin
    A := ParamStr(i);
    if (A = '--chaos') and (i < ParamCount) then
    begin
      Inc(i);
      OptChaos := StrToFloatDef(ParamStr(i), 0.2, FS);
    end
    else if (A = '--seed') and (i < ParamCount) then
    begin
      Inc(i);
      OptSeed := StrToIntDef(ParamStr(i), OptSeed);
    end
    else if (A = '--data') and (i < ParamCount) then
    begin
      Inc(i);
      OptData := ParamStr(i);
    end
    else if A = '--fast' then
      OptFast := True;
    Inc(i);
  end;
  if OptChaos < 0 then OptChaos := 0;
  if OptChaos > 1 then OptChaos := 1;
  RandSeed := OptSeed;
end;

function LoadProcedures(const FileName: string): Boolean;
var
  Lines, Head, Cells: TStringList;
  i: Integer;
  R: TProcRec;

  function Cell(const Name: string): string;
  var
    k: Integer;
  begin
    k := Head.IndexOf(Name);
    if (k >= 0) and (k < Cells.Count) then Result := Cells[k] else Result := '';
  end;

begin
  Result := False;
  SetLength(Procs, 0);
  if (FileName = '') or not FileExists(FileName) then Exit;
  Lines := TStringList.Create;
  Head := nil;
  try
    Lines.LoadFromFile(FileName);
    if Lines.Count < 2 then Exit;
    Head := SplitStr(Lines[0], ',');
    for i := 1 to Lines.Count - 1 do
    begin
      if Trim(Lines[i]) = '' then Continue;
      Cells := SplitStr(Lines[i], ',');
      try
        R.ProcNo := Cell('proc_no');
        R.Mrn := Cell('mrn');
        R.PatientName := Cell('patient_name');
        R.Dob := Cell('dob');
        R.Sex := Cell('sex');
        R.Procedure_ := Cell('procedure');
        R.ProcDate := Cell('proc_date');
        R.Cardiologist := Cell('cardiologist');
        R.Lvef := Cell('lvef');
        R.AoPressure := Cell('ao_pressure');
        R.LvEdp := Cell('lv_edp');
        R.CardiacOutput := Cell('cardiac_output');
        R.Medications := Cell('medications');
        R.MissingField := Cell('missing_field');
        R.Signed := Cell('signed');
        SetLength(Procs, Length(Procs) + 1);
        Procs[High(Procs)] := R;
      finally
        Cells.Free;
      end;
    end;
    Result := Length(Procs) > 0;
  finally
    Head.Free;
    Lines.Free;
  end;
end;

function FindProc(const ProcNo: string): Integer;
var
  i: Integer;
  Key: string;
begin
  Key := UpperCase(Trim(ProcNo));
  for i := 0 to High(Procs) do
    if Procs[i].ProcNo = Key then Exit(i);
  Result := -1;
end;

{ ---- event log: one JSON object per line, UTF-8 ---- }

function JsonEsc(const S: string): string;
var
  i: Integer;
  C: Char;
begin
  Result := '';
  for i := 1 to Length(S) do
  begin
    C := S[i];
    if (C = '"') or (C = '\') then Result := Result + '\' + C
    else if Ord(C) < 32 then Result := Result + Format('\u%.4x', [Ord(C)])
    else Result := Result + C;
  end;
end;

procedure AppendLine(const FileName, Line: string);
var
  FS: TFileStream;
{$IFDEF FPC}
  B: string;
{$ELSE}
  B: UTF8String;
{$ENDIF}
begin
{$IFDEF FPC}
  B := Line;
{$ELSE}
  B := UTF8Encode(Line);
{$ENDIF}
  if FileExists(FileName) then
    FS := TFileStream.Create(FileName, fmOpenReadWrite or fmShareDenyNone)
  else
    FS := TFileStream.Create(FileName, fmCreate);
  try
    FS.Seek(0, soEnd);
    if Length(B) > 0 then FS.WriteBuffer(B[1], Length(B));
  finally
    FS.Free;
  end;
end;

procedure LogEvent(const Event: string; const Keys, Values: array of string);
var
  Dir, Line: string;
  i: Integer;
  ST: TSystemTime;
begin
  Dir := IncludeTrailingPathDelimiter(SysUtils.GetEnvironmentVariable('TEMP')) + 'cardiosys';
  ForceDirectories(Dir);
  GetSystemTime(ST);
  Line := Format('{"ts":"%.4d-%.2d-%.2dT%.2d:%.2d:%.2d.%.3dZ","app":"%s","event":"%s"',
    [ST.wYear, ST.wMonth, ST.wDay, ST.wHour, ST.wMinute, ST.wSecond, ST.wMilliseconds, AppKind, Event]);
  for i := 0 to High(Keys) do
    Line := Line + Format(',"%s":"%s"', [Keys[i], JsonEsc(Values[i])]);
  Line := Line + '}' + #10;
  try
    AppendLine(Dir + PathDelim + AppKind + '-events.jsonl', Line);
  except
    { the log is best-effort; never stop the app over it }
  end;
end;

{ ---- PDF: one page, Helvetica, ASCII text ---- }

function PdfEsc(const S: string): string;
var
  i: Integer;
  C: Char;
begin
  Result := '';
  for i := 1 to Length(S) do
  begin
    C := S[i];
    if (Ord(C) < 32) or (Ord(C) > 126) then Result := Result + '?'
    else if (C = '(') or (C = ')') or (C = '\') then Result := Result + '\' + C
    else Result := Result + C;
  end;
end;

function MakePdf(const R: TProcRec): TBytes;
var
  Lines: array[0..12] of string;
  Content, Pdf, Meds: string;
  Objs: array[0..4] of string;
  Offs: array[0..4] of Integer;
  i, XRef: Integer;
begin
  Meds := StringReplace(R.Medications, ';', ', ', [rfReplaceAll]);
  Lines[0] := 'CardioSys - Cardiac Catheterisation Report';
  Lines[1] := 'SYNTHETIC TEST DATA - NOT A REAL PATIENT';
  Lines[2] := '';
  Lines[3] := 'Procedure no: ' + R.ProcNo;
  Lines[4] := 'Patient: ' + R.PatientName + '   MRN: ' + R.Mrn + '   DOB: ' + R.Dob + '   Sex: ' + R.Sex;
  Lines[5] := 'Procedure: ' + R.Procedure_ + '   Date: ' + R.ProcDate;
  Lines[6] := 'Cardiologist: ' + R.Cardiologist;
  Lines[7] := '';
  Lines[8] := 'LVEF: ' + R.Lvef + '%   Aortic pressure: ' + R.AoPressure + ' mmHg';
  Lines[9] := 'LVEDP: ' + R.LvEdp + ' mmHg   Cardiac output: ' + R.CardiacOutput + ' L/min';
  Lines[10] := 'Medications: ' + Meds;
  Lines[11] := '';
  if R.Signed = 'Y' then Lines[12] := 'Report status: signed'
  else Lines[12] := 'Report status: DRAFT (unsigned)';

  Content := 'BT /F1 11 Tf 50 790 Td 16 TL' + #10;
  for i := 0 to High(Lines) do Content := Content + '(' + PdfEsc(Lines[i]) + ') Tj T*' + #10;
  Content := Content + 'ET' + #10;

  Objs[0] := '<< /Type /Catalog /Pages 2 0 R >>';
  Objs[1] := '<< /Type /Pages /Kids [3 0 R] /Count 1 >>';
  Objs[2] := '<< /Type /Page /Parent 2 0 R /MediaBox [0 0 595 842] /Resources << /Font << /F1 4 0 R >> >> /Contents 5 0 R >>';
  Objs[3] := '<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>';
  Objs[4] := '<< /Length ' + IntToStr(Length(Content)) + ' >>' + #10 + 'stream' + #10 + Content + 'endstream';

  Pdf := '%PDF-1.4' + #10;
  for i := 0 to High(Objs) do
  begin
    Offs[i] := Length(Pdf);
    Pdf := Pdf + IntToStr(i + 1) + ' 0 obj' + #10 + Objs[i] + #10 + 'endobj' + #10;
  end;
  XRef := Length(Pdf);
  Pdf := Pdf + 'xref' + #10 + '0 ' + IntToStr(Length(Objs) + 1) + #10 + '0000000000 65535 f ' + #10;
  for i := 0 to High(Offs) do Pdf := Pdf + Format('%.10d 00000 n ', [Offs[i]]) + #10;
  Pdf := Pdf + 'trailer' + #10 + '<< /Size ' + IntToStr(Length(Objs) + 1) + ' /Root 1 0 R >>' + #10 +
    'startxref' + #10 + IntToStr(XRef) + #10 + '%%EOF' + #10;

  { Every character is ASCII here, so one character is one byte. }
  SetLength(Result, Length(Pdf));
  for i := 1 to Length(Pdf) do Result[i - 1] := Byte(Ord(Pdf[i]));
end;

end.
