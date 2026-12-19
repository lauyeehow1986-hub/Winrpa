# Builds dist/cardiosys-neutralino/ from the Electron renderer (../electron/renderer) plus
# cis-bridge.js. Needs Node.js and the Neutralino CLI (npm i -g @neutralinojs/neu, or pass
# -Neu with the path to a local copy). `neu update` fetches the 6.11.0 binaries into bin/ and
# the client library into resources/js/.
param([string]$Neu = 'neu')
$ErrorActionPreference = 'Stop'
Set-Location $PSScriptRoot
if (Test-Path resources) { Remove-Item -Recurse -Force resources }
Copy-Item -Recurse ..\electron\renderer resources
Copy-Item cis-bridge.js resources\
$index = Join-Path $PSScriptRoot 'resources\index.html'
$html = [IO.File]::ReadAllText($index)
$tag = '<script src="app.js"></script>'
if (-not $html.Contains($tag)) { throw 'resources/index.html has no app.js script tag' }
$html = $html.Replace($tag, '<script src="js/neutralino.js"></script>' + "`n  " +
                            '<script src="cis-bridge.js"></script>' + "`n  " + $tag)
[IO.File]::WriteAllText($index, $html)
& $Neu update
if ($LASTEXITCODE) { throw "neu update failed ($LASTEXITCODE)" }
& $Neu build --release
if ($LASTEXITCODE) { throw "neu build failed ($LASTEXITCODE)" }
Get-ChildItem dist\cardiosys-neutralino
