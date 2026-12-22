# Started with "Run as administrator" (one UAC prompt, answered by the user). Runs the
# administrator's half of the UIPI test, then the full stress run of the admin apps.
#   -Apps     which apps get the full run, separated by commas
#   -Fast     the apps' short delays, as in the other suites
#   -Lib      R library that holds the winrpa build under test
#   -Dir      exchange folder shared with xpass.R; the logs go there too
# Create a file named "stop" in -Dir to skip what has not started yet.
param([string]$Rscript, [string]$Lib, [string]$Dir, [int]$Rounds = 9,
      [string]$Apps = 'win32-admin,wpf-admin', [switch]$Fast)
$env:R_LIBS = $Lib
$stress = Split-Path -Parent (Split-Path -Parent $MyInvocation.MyCommand.Path)
Set-Location $stress
function Invoke-Part([string]$Log, [string[]]$RArgs) {
  if (Test-Path (Join-Path $Dir 'stop')) { return }
  $p = Start-Process -FilePath $Rscript -ArgumentList $RArgs -NoNewWindow -Wait -PassThru `
    -RedirectStandardOutput (Join-Path $Dir "$Log.out.txt") -RedirectStandardError (Join-Path $Dir "$Log.err.txt")
  "$Log exit $($p.ExitCode)" | Out-File -Append -Encoding ascii (Join-Path $Dir 'parts.txt')
}
Invoke-Part 'elevated_side' @("`"$stress\uipi\elevated_side.R`"", "`"$Dir`"")
if ($Rounds -gt 0) {
  foreach ($app in $Apps.Split(',')) {
    $a = @("`"$stress\run_stress.R`"", $app, '1', '--direct', '--rounds-min', "$Rounds")
    if ($Fast) { $a += '--fast' }
    Invoke-Part $app $a
  }
}
'all done' | Out-File -Append -Encoding ascii (Join-Path $Dir 'parts.txt')
