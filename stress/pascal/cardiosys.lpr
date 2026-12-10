program cardiosys;
{ CardioSys (Pascal) - Lazarus project. CardioSysDelphi.dpr is the same
  program for Delphi. Synthetic test data only. }

{$IFDEF FPC}{$MODE DELPHI}{$ENDIF}

uses
  {$IFDEF FPC}Interfaces,{$ENDIF}
  Forms,
  cisdata in 'cisdata.pas',
  mainform in 'mainform.pas';

{$R *.res}

begin
  Application.Initialize;
  Application.Title := 'CardioSys';
  RunCardioSys;
end.
