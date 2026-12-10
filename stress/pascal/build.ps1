# Build the Lazarus version of CardioSys (cardiosys-pascal.exe).
# Delphi: open CardioSysDelphi.dpr in the IDE and build (see README.md).
param([string]$Lazbuild = "C:\lazarus\lazbuild.exe")
$ErrorActionPreference = "Stop"
& $Lazbuild --build-mode=Default (Join-Path $PSScriptRoot "cardiosys.lpi")
if ($LASTEXITCODE -ne 0) { throw "lazbuild failed ($LASTEXITCODE)" }
Get-Item (Join-Path $PSScriptRoot "cardiosys-pascal.exe")
