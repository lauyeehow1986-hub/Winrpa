program CardioSysDelphi;
{ CardioSys (Pascal) - Delphi project. Open this file in Delphi (File > Open
  Project); cardiosys.lpr is the same program for Lazarus. Synthetic test data only. }

uses
  Vcl.Forms,
  cisdata in 'cisdata.pas',
  mainform in 'mainform.pas';

{$R *.res}

begin
  Application.Initialize;
  Application.Title := 'CardioSys';
  RunCardioSys;
end.
