# Builds stress/excel/CardioSys.xlsx from the synthetic procedures in stress/data/procedures.csv.
# Every name and number is made up. Run with Windows PowerShell 5.1:
#   powershell -NoProfile -ExecutionPolicy Bypass -File stress/excel/make_workbook.ps1 [-Rows 3000]
#
# Sheets:
#   Home           Procedure no. (the input cell, named ProcNo), a status line and a summary
#   Procedure, Haemodynamics, Medications, Reports
#                  the record, as formulas that look ProcNo up in the Procedures table
#   Procedures     the table (ListObject "Procedures"): the 30 real rows spread among filler
#                  rows (CP-2025-xxxxx), so a search has to scroll a long, virtualised grid
param(
  [int]$Rows = 3000,
  [string]$Out = (Join-Path $PSScriptRoot "CardioSys.xlsx")
)
$ErrorActionPreference = "Stop"
$csv = Import-Csv (Join-Path $PSScriptRoot "..\data\procedures.csv")
$cols = @($csv[0].PSObject.Properties.Name)
if ($Rows -lt $csv.Count) { $Rows = $csv.Count }

# Real row k (0-based) goes to position floor((k + 0.5) * Rows / n): spread over the whole table.
$n = $csv.Count
$slot = @{}
for ($k = 0; $k -lt $n; $k++) { $slot[[int][math]::Floor(($k + 0.5) * $Rows / $n)] = $csv[$k] }
$data = New-Object 'object[,]' ($Rows + 1), $cols.Count
for ($c = 0; $c -lt $cols.Count; $c++) { $data[0, $c] = $cols[$c] }
$rng = New-Object System.Random 20261213
$docs = @("Dr A. Seow", "Dr M. Varga", "Dr P. Nair", "Dr K. Hollis")
$procs = @("Coronary angiogram", "Right heart catheterisation", "Fractional flow reserve")
$f = 0
for ($r = 0; $r -lt $Rows; $r++) {
  if ($slot.ContainsKey($r)) {
    $rec = $slot[$r]
    for ($c = 0; $c -lt $cols.Count; $c++) { $data[($r + 1), $c] = [string]$rec.($cols[$c]) }
  } else {
    $f++
    $vals = @(
      ("CP-2025-{0:D5}" -f $f), ("M9{0:D6}" -f $f), ("Filler Patient {0:D5}" -f $f),
      ("19{0:D2}-0{1}-1{2}" -f (40 + $rng.Next(50)), (1 + $rng.Next(9)), $rng.Next(10)),
      @("F", "M")[$rng.Next(2)], $procs[$rng.Next(3)], ("2025-0{0}-1{1}" -f (1 + $rng.Next(9)), $rng.Next(10)),
      $docs[$rng.Next(4)], [string](30 + $rng.Next(40)), ("{0}/{1}" -f (110 + $rng.Next(50)), (60 + $rng.Next(30))),
      [string](6 + $rng.Next(20)), ("{0:N1}" -f (3 + $rng.NextDouble() * 4)), "Aspirin 100 mg", "", "Y")
    for ($c = 0; $c -lt $cols.Count; $c++) { $data[($r + 1), $c] = $vals[$c] }
  }
}

$xl = New-Object -ComObject Excel.Application
$xlPid = 0
try {
  Add-Type -Namespace W -Name U -MemberDefinition '[DllImport("user32.dll")] public static extern uint GetWindowThreadProcessId(System.IntPtr h, out uint p);' -ErrorAction SilentlyContinue
  [uint32]$p = 0; [void][W.U]::GetWindowThreadProcessId([IntPtr]$xl.Hwnd, [ref]$p); $xlPid = $p
  $xl.Visible = $false
  $xl.DisplayAlerts = $false
  $wb = $xl.Workbooks.Add()
  while ($wb.Worksheets.Count -lt 6) { [void]$wb.Worksheets.Add([Type]::Missing, $wb.Worksheets.Item($wb.Worksheets.Count)) }
  $names = @("Home", "Procedure", "Haemodynamics", "Medications", "Reports", "Procedures")
  for ($i = 0; $i -lt 6; $i++) { $wb.Worksheets.Item($i + 1).Name = $names[$i] }

  # The table. Every column is text, so "127/81" and dates stay as typed.
  $ws = $wb.Worksheets.Item("Procedures")
  $last = $ws.Cells.Item($Rows + 1, $cols.Count)
  $all = $ws.Range($ws.Cells.Item(1, 1), $last)
  $all.NumberFormat = "@"
  $all.Value2 = $data
  $lo = $ws.ListObjects.Add(1, $all, [Type]::Missing, 1)
  $lo.Name = "Procedures"
  $lo.TableStyle = "TableStyleLight9"
  [void]$ws.Columns.AutoFit()

  # Home: the input cell and a summary.
  $h = $wb.Worksheets.Item("Home")
  $h.Range("A1").Value2 = "CardioSys (Excel)"
  $h.Range("A1").Font.Size = 16
  $h.Range("A1").Font.Bold = $true
  $h.Range("A2").Value2 = "Synthetic test data only. Type a procedure number in B4."
  $h.Range("A4").Value2 = "Procedure no."
  $h.Range("B4").NumberFormat = "@"
  $wb.Names.Add("ProcNo", "=Home!`$B`$4") | Out-Null
  $h.Range("B4").Interior.Color = 0xCCFFFF
  $h.Range("A6").Value2 = "Status"
  $h.Range("B6").Formula = '=IF(ProcNo="","",IF(ISNA(MATCH(ProcNo,Procedures[proc_no],0)),"No procedure found: "&ProcNo,"Found"))'
  $wb.Names.Add("Status", "=Home!`$B`$6") | Out-Null
  # The record's row on the Procedures sheet (the table starts in row 1 with its header).
  $h.Range("A7").Value2 = "Table row"
  $h.Range("B7").Formula = '=IFERROR(MATCH(ProcNo,Procedures[proc_no],0)+1,"")'
  $h.Range("B7").HorizontalAlignment = -4131   # xlLeft

  function Put-Fields($sheet, $title, $fields) {
    $s = $wb.Worksheets.Item($sheet)
    $s.Range("A1").Value2 = $title
    $s.Range("A1").Font.Size = 14
    $s.Range("A1").Font.Bold = $true
    $r = 3
    foreach ($fld in $fields) {
      $s.Cells.Item($r, 1).Value2 = $fld[0]
      $s.Cells.Item($r, 2).Formula = ('=IFERROR(INDEX(Procedures[{0}],MATCH(ProcNo,Procedures[proc_no],0))&"","")' -f $fld[1])
      $r++
    }
    [void]$s.Columns.Item(1).AutoFit()
    $s.Columns.Item(2).ColumnWidth = 48
  }
  $hr = 8
  foreach ($fld in @(@("MRN", "mrn"), @("Patient", "patient_name"), @("Procedure", "procedure"), @("Date", "proc_date"), @("Cardiologist", "cardiologist"))) {
    $h.Cells.Item($hr, 1).Value2 = $fld[0]
    $h.Cells.Item($hr, 2).Formula = ('=IFERROR(INDEX(Procedures[{0}],MATCH(ProcNo,Procedures[proc_no],0))&"","")' -f $fld[1])
    $hr++
  }
  $h.Columns.Item(2).ColumnWidth = 40
  Put-Fields "Procedure" "Procedure" @(@("Procedure no.", "proc_no"), @("MRN", "mrn"), @("Patient", "patient_name"), @("Date of birth", "dob"), @("Sex", "sex"), @("Procedure", "procedure"), @("Date", "proc_date"), @("Cardiologist", "cardiologist"))
  Put-Fields "Haemodynamics" "Haemodynamics" @(@("Procedure no.", "proc_no"), @("LVEF (%)", "lvef"), @("Aortic pressure (mmHg)", "ao_pressure"), @("LVEDP (mmHg)", "lv_edp"), @("Cardiac output (L/min)", "cardiac_output"))
  Put-Fields "Medications" "Medications" @(@("Procedure no.", "proc_no"), @("Medications", "medications"))
  Put-Fields "Reports" "Cardiac catheterisation report (synthetic)" @(@("Procedure no.", "proc_no"), @("MRN", "mrn"), @("Patient", "patient_name"), @("Date of birth", "dob"), @("Procedure", "procedure"), @("Date", "proc_date"), @("Cardiologist", "cardiologist"), @("LVEF (%)", "lvef"), @("Aortic pressure (mmHg)", "ao_pressure"), @("LVEDP (mmHg)", "lv_edp"), @("Cardiac output (L/min)", "cardiac_output"), @("Medications", "medications"), @("Missing field", "missing_field"), @("Signed", "signed"))
  $rep = $wb.Worksheets.Item("Reports")
  $rep.PageSetup.PrintArea = "`$A`$1:`$B`$16"
  $rep.PageSetup.Orientation = 1

  $h.Activate()
  [void]$h.Range("B4").Select()
  if (Test-Path $Out) { Remove-Item $Out }
  $wb.SaveAs($Out, 51)   # xlOpenXMLWorkbook
  $wb.Close($false)
  Write-Output ("wrote {0}: {1} rows ({2} real)" -f $Out, $Rows, $n)
} finally {
  $xl.Quit()
  [void][Runtime.InteropServices.Marshal]::FinalReleaseComObject($xl)
  [GC]::Collect(); [GC]::WaitForPendingFinalizers()
  # The instance this script started, if it did not exit on Quit.
  Start-Sleep -Milliseconds 500
  if ($xlPid -gt 0) { Get-Process -Id $xlPid -ErrorAction SilentlyContinue | Stop-Process -Force }
}
