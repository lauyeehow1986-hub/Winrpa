# Starts both halves of the UIPI test (see README.md) from an ordinary PowerShell window.
#   run_uipi.ps1 -Control     ordinary builds, no administrator prompt: the raw input must arrive
#   run_uipi.ps1              administrator builds: Windows asks once, then the runs follow
# -Rounds 0 leaves out the full stress runs; -Apps wpf-admin runs only that one; -Fast uses the
# apps' short delays. The mouse and keyboard are in use throughout.
param([switch]$Control, [int]$Rounds = 9, [string]$Rscript = '', [string]$Lib = $env:R_LIBS,
      [string]$Apps = 'win32-admin,wpf-admin', [switch]$Fast)
$ErrorActionPreference = 'Stop'
$here = Split-Path -Parent $MyInvocation.MyCommand.Path
if (-not $Rscript) { $Rscript = (Get-Command Rscript.exe).Source }
$name = if ($Control) { 'control' } else { 'admin' }
$dir = Join-Path (Split-Path -Parent $here) ("out\uipi\$name-" + (Get-Date -Format 'yyyyMMdd-HHmmss'))
New-Item -ItemType Directory -Force $dir | Out-Null
"exchange folder: $dir"
if ($Lib) { $env:R_LIBS = $Lib }
if ($Control) {
  Start-Process -FilePath $Rscript -WindowStyle Minimized -ArgumentList "`"$here\elevated_side.R`"", "`"$dir`"", '--control'
  & $Rscript "$here\xpass.R" $dir --control
} else {
  $a = '-NoProfile -File "{0}\run_elevated.ps1" -Rscript "{1}" -Lib "{2}" -Dir "{3}" -Rounds {4} -Apps {5}' -f `
    $here, $Rscript, $Lib, $dir, $Rounds, $Apps
  if ($Fast) { $a += ' -Fast' }
  Start-Process -FilePath powershell.exe -Verb RunAs -WindowStyle Minimized -ArgumentList $a
  & $Rscript "$here\xpass.R" $dir
}
