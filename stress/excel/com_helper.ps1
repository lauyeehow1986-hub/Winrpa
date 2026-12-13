# Excel COM helper for the CardioSys stress runner (stress/R/excel.R). Windows PowerShell 5.1.
#
# Reads one command per line on stdin, fields separated by tabs, and answers each with one line of
# JSON on stdout: {"ok":true,"value":...} or {"ok":false,"error":"..."}.
#
# It attaches to the workbook that the runner opened in its own Excel instance (EXCEL.EXE /x), by
# the workbook's file moniker, and checks that the instance's PID is the one the runner started:
# it never attaches to an Excel the user has open. Calls that Excel rejects while it is busy (a
# cell in edit mode, a dialog open) are retried for up to 10 s.
$ErrorActionPreference = "Stop"
[Console]::OutputEncoding = New-Object System.Text.UTF8Encoding $false
Add-Type -Namespace CisXl -Name U -MemberDefinition '[DllImport("user32.dll")] public static extern uint GetWindowThreadProcessId(System.IntPtr h, out uint p);'

$script:xl = $null
$script:wb = $null

function Invoke-Com([scriptblock]$Block) {
  $t0 = Get-Date
  while ($true) {
    try { return & $Block }
    catch [System.Runtime.InteropServices.COMException] {
      $hr = $_.Exception.HResult
      # RPC_E_CALL_REJECTED, RPC_E_SERVERCALL_RETRYLATER, VBA_E_IGNORE: Excel is busy.
      if (($hr -eq -2147418111 -or $hr -eq -2147417846 -or $hr -eq -2146777998) -and ((Get-Date) - $t0).TotalSeconds -lt 10) {
        Start-Sleep -Milliseconds 100
        continue
      }
      throw
    }
  }
}

# A cell being edited (or a modal dialog) makes the object model hand back nulls, not errors:
# wait for Application.Ready first.
function Wait-Ready {
  if (-not $script:xl) { return }
  $t0 = Get-Date
  while (-not (Invoke-Com { $script:xl.Ready })) {
    if (((Get-Date) - $t0).TotalSeconds -ge 10) { throw "Excel is not ready (a cell is being edited or a dialog is open)" }
    Start-Sleep -Milliseconds 100
  }
}

function Get-Sheet([string]$Name) { Invoke-Com { $script:wb.Worksheets.Item($Name) } }
function Get-Table { Invoke-Com { (Get-Sheet "Procedures").ListObjects.Item("Procedures") } }
function Get-VisibleRows($lo) {
  try { Invoke-Com { $lo.DataBodyRange.SpecialCells(12).Rows.Count } }   # xlCellTypeVisible
  catch { 0 }   # "No cells were found."
}

function Invoke-Command1([string[]]$f) {
  if ($f[0] -notin @("attach", "ping", "ready")) { Wait-Ready }
  switch ($f[0]) {
    "attach" {
      # attach <workbook path> <pid>
      $wbk = [Runtime.InteropServices.Marshal]::BindToMoniker($f[1])
      [uint32]$p = 0
      [void][CisXl.U]::GetWindowThreadProcessId([IntPtr]$wbk.Application.Hwnd, [ref]$p)
      if ($p -ne [uint32]$f[2]) { throw "the workbook is open in Excel PID $p, not the runner's PID $($f[2])" }
      $script:wb = $wbk
      $script:xl = $wbk.Application
      return [int]$p
    }
    "formula" { return Invoke-Com { (Get-Sheet $f[1]).Range($f[2]).Formula } }
    "text" {
      # text <sheet> <addr> [<addr> ...]: the cells' displayed text
      $ws = Get-Sheet $f[1]
      return @($f[2..($f.Count - 1)] | ForEach-Object { [string](Invoke-Com { $ws.Range($_).Text }) })
    }
    "table" {
      $lo = Get-Table
      return @{ rows = [int](Invoke-Com { $lo.ListRows.Count }); visible = [int](Get-VisibleRows $lo)
                filtered = [bool](Invoke-Com { $lo.AutoFilter.FilterMode }) }
    }
    "filter" {
      $lo = Get-Table
      Invoke-Com { [void]$lo.Range.AutoFilter(1, $f[1]) }
      return [int](Get-VisibleRows $lo)
    }
    "unfilter" {
      $lo = Get-Table
      if (Invoke-Com { $lo.AutoFilter.FilterMode }) { Invoke-Com { $lo.AutoFilter.ShowAllData() } }
      return [int](Get-VisibleRows $lo)
    }
    "set" {
      # set <value>: the Procedure no. input cell (the name ProcNo); "" clears it
      $r = Invoke-Com { $script:wb.Names.Item("ProcNo").RefersToRange }
      if ($f.Count -lt 2 -or $f[1] -eq "") { Invoke-Com { [void]$r.ClearContents() } } else { Invoke-Com { $r.Value2 = $f[1] } }
      return [string](Invoke-Com { $script:wb.Names.Item("Status").RefersToRange.Text })
    }
    "goto" {
      # goto <sheet> <addr>: activate the sheet and scroll the cell into view
      $ws = Get-Sheet $f[1]
      Invoke-Com { [void]$script:xl.Goto($ws.Range($f[2]), $true) }
      return $f[2]
    }
    "activate" { Invoke-Com { [void](Get-Sheet $f[1]).Activate() }; return [string](Invoke-Com { $script:xl.ActiveSheet.Name }) }
    "active" { return [string](Invoke-Com { $script:xl.ActiveSheet.Name }) }
    "export" {
      # export <sheet> <pdf path>: ExportAsFixedFormat(xlTypePDF, path, standard quality,
      # document properties, honour the print area, all pages, OpenAfterPublish = false)
      $ws = Get-Sheet $f[1]
      Invoke-Com { $ws.ExportAsFixedFormat(0, $f[2], 0, $true, $false, [Type]::Missing, [Type]::Missing, $false) }
      return $f[2]
    }
    "chaos" {
      # Perturbations of the window between steps: another sheet, the grid scrolled away, a
      # random cell selected, the window minimised.
      switch ($f[1]) {
        "sheet" { Invoke-Com { [void](Get-Sheet $f[2]).Activate() } }
        "scroll" { Invoke-Com { $script:xl.ActiveWindow.ScrollRow = [int]$f[2] } }
        "select" { Invoke-Com { [void]$script:xl.ActiveSheet.Cells.Item([int]$f[2], [int]$f[3]).Select() } }
        "minimize" { Invoke-Com { $script:xl.WindowState = -4140 } }
        default { throw "unknown chaos '$($f[1])'" }
      }
      return $f[1]
    }
    "close" {
      # Discard the run's edits (the Procedure no. cell, filters) and quit this instance.
      if ($script:wb) { Invoke-Com { $script:wb.Saved = $true; [void]$script:wb.Close($false) } }
      if ($script:xl) { Invoke-Com { $script:xl.Quit() } }
      $script:wb = $null; $script:xl = $null
      return $true
    }
    "ping" { return "pong" }
    "ready" { return [bool](Invoke-Com { $script:xl.Ready }) }
    "selection" { return [string](Invoke-Com { $script:xl.ActiveSheet.Name + "!" + $script:xl.ActiveCell.Address($false, $false) }) }
    default { throw "unknown command '$($f[0])'" }
  }
}

while ($null -ne ($line = [Console]::In.ReadLine())) {
  if ($line -eq "") { continue }
  $f = $line.Split("`t")
  try {
    $v = Invoke-Command1 $f
    $out = @{ ok = $true; value = $v } | ConvertTo-Json -Compress -Depth 4
  } catch {
    $out = @{ ok = $false; error = $_.Exception.Message } | ConvertTo-Json -Compress
  }
  [Console]::Out.WriteLine($out)
  [Console]::Out.Flush()
  if ($f[0] -eq "close") { break }
}
if ($script:wb) { [void][Runtime.InteropServices.Marshal]::ReleaseComObject($script:wb) }
if ($script:xl) { [void][Runtime.InteropServices.Marshal]::ReleaseComObject($script:xl) }
