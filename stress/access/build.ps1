# Builds stress\access\build\CardioSys.accdb, the Access forms build of CardioSys.
#   powershell -ExecutionPolicy Bypass -File stress\access\build.ps1
#
# Needs Microsoft Access, or the free Microsoft 365 Access Runtime (64-bit), and the build\
# folder added as a Trusted Location in Access (otherwise Access shows its Security Notice and
# the VBA does not run). The runtime cannot open forms in Design view, so nothing is drawn
# by hand: the table is made with ADOX, the forms, the report and the AutoExec macro are
# written here as Access's own text format and loaded with Application.LoadFromText, and the
# code comes from src\modCardio.bas. All data is synthetic (stress\data\procedures.csv).
param([string]$Out = (Join-Path $PSScriptRoot 'build\CardioSys.accdb'))
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$tmp = Join-Path $env:TEMP 'cardiosys-access-build'
New-Item -ItemType Directory -Force $tmp, (Split-Path -Parent $Out) | Out-Null
$EM = [char]0x2014

# ---------------------------------------------------------------- table
foreach ($f in $Out, [IO.Path]::ChangeExtension($Out, '.laccdb')) { if (Test-Path $f) { Remove-Item $f } }
$cat = New-Object -ComObject ADOX.Catalog
$cn = $cat.Create("Provider=Microsoft.ACE.OLEDB.16.0;Data Source=$Out")
$rows = Import-Csv (Join-Path $root 'data\procedures.csv') -Encoding UTF8
$cols = $rows[0].PSObject.Properties.Name
$cn.Execute('CREATE TABLE procedures (' + (($cols | ForEach-Object {
  if ($_ -eq 'proc_no') { '[proc_no] TEXT(20) PRIMARY KEY' } else { "[$_] TEXT(255)" } }) -join ', ') + ')') | Out-Null
foreach ($r in $rows) {
  $vals = $cols | ForEach-Object { $v = $r.$_; if ($v -eq '') { 'NULL' } else { "'" + $v.Replace("'", "''") + "'" } }
  $cn.Execute('INSERT INTO procedures (' + (($cols | ForEach-Object { "[$_]" }) -join ', ') + ') VALUES (' + ($vals -join ', ') + ')') | Out-Null
}
$cn.Close()
[Runtime.InteropServices.Marshal]::ReleaseComObject($cat) | Out-Null
Write-Host "table: $($rows.Count) procedures"

# ---------------------------------------------------------------- Access text format
# A property is NAME =value; a string is quoted, with \" for " and \\ for \ (as SaveAsText
# writes them: "" would end the string and leave the rest as a parameter); $true is written as Access
# writes a non-default flag (NAME = NotDefault), so give it only for flags whose default is off
# (PopUp, Modal, ...) or that are on by default and must be off (RecordSelectors, ...).
function Prop($k, $v, $ind) {
  if ($v -is [bool]) { "$ind$k = NotDefault" }
  elseif ($v -is [int] -or $v -is [long]) { "$ind$k =$v" }
  else { "$ind$k =`"" + ([string]$v).Replace('\', '\\').Replace('"', '\"') + '"' }
}
function Block($type, $props, $children = @(), $depth = 0) {
  $ind = '    ' * $depth
  $lines = @("${ind}Begin $type")
  foreach ($k in $props.Keys) { $lines += Prop $k $props[$k] ($ind + '    ') }
  if ($children.Count) {
    $lines += "$ind    Begin"
    foreach ($c in $children) { $lines += ($c -split "`n" | ForEach-Object { "        $_" }) }
    $lines += "$ind    End"
  }
  $lines += "${ind}End"
  $lines -join "`n"
}
function Lbl($name, $caption, $l, $t, $w, $h = 300, $extra = @{}) {
  $p = [ordered]@{ Left = $l; Top = $t; Width = $w; Height = $h; Name = $name; Caption = $caption }
  foreach ($k in $extra.Keys) { $p[$k] = $extra[$k] }
  Block 'Label' $p
}
# A text box with its attached label to the left (Access names the box after the label in UIA).
function TBox($name, $label, $source, $l, $t, $w, $extra = @{}) {
  $p = [ordered]@{ Left = $l; Top = $t; Width = $w; Height = 315; Name = $name }
  if ($source) { $p.ControlSource = $source }
  foreach ($k in $extra.Keys) { $p[$k] = $extra[$k] }
  $kids = @()
  if ($label) { $kids += Lbl "lbl_$name" $label ($l - 2100) $t 2000 315 }
  Block 'TextBox' $p $kids
}
function Btn($name, $caption, $onclick, $l, $t, $w = 1300, $extra = @{}) {
  $p = [ordered]@{ Left = $l; Top = $t; Width = $w; Height = 400; Name = $name; Caption = $caption; OnClick = "=$onclick" }
  foreach ($k in $extra.Keys) { $p[$k] = $extra[$k] }
  Block 'CommandButton' $p
}
function Form($props, $height, $controls, $kind = 'Form') {
  $sec = Block 'Section' ([ordered]@{ Height = $height; Name = 'Detail' }) $controls
  "Version =20`nVersionRequired =20`n" + (Block $kind $props @($sec))
}
$noChrome = [ordered]@{ RecordSelectors = $true; NavigationButtons = $true; DividingLines = $true; ScrollBars = 0 }
function FormProps($caption, $width, $more) {
  $p = [ordered]@{}
  foreach ($k in $noChrome.Keys) { $p[$k] = $noChrome[$k] }
  $p.DefaultView = 0; $p.Width = $width; $p.Caption = $caption
  foreach ($k in $more.Keys) { $p[$k] = $more[$k] }
  $p
}
function Merge($a, $b) { $m = [ordered]@{}; foreach ($k in $a.Keys) { $m[$k] = $a[$k] }; foreach ($k in $b.Keys) { $m[$k] = $b[$k] }; $m }
$dialog = [ordered]@{ PopUp = $true; Modal = $true; AutoCenter = $true; BorderStyle = 3 }

$objects = [ordered]@{}

$objects['frmLogin'] = @(2, (Form (FormProps "CardioSys $EM Sign in" 6600 $dialog) 2700 @(
  (Lbl 'lblTitle' "CardioSys $EM Cardiology Information System (test build, synthetic data)" 300 200 6000),
  (TBox 'txtUser' 'User ID' $null 2400 800 2400),
  (TBox 'txtPass' 'Password' $null 2400 1300 2400 @{ InputMask = 'Password' }),
  (Btn 'btnLogin' 'Log in' 'LoginClick()' 3500 1950 1300 @{ Default = $true })
)))

$objects['frmLoading'] = @(2, (Form (FormProps "CardioSys $EM Loading" 5400 (Merge $dialog ([ordered]@{ OnLoad = '=LoadingStart()'; OnTimer = '=LoadingTick()' }))) 1500 @(
  (Lbl 'lblStep' 'Connecting to procedure database' 300 250 4800 300 @{ TextAlign = 2 }),
  (Block 'Rectangle' ([ordered]@{ Left = 300; Top = 800; Width = 4800; Height = 300; Name = 'boxFrame' })),
  (Block 'Rectangle' ([ordered]@{ Left = 300; Top = 800; Width = 10; Height = 300; Name = 'boxBar'; BackStyle = 1; BackColor = 13395456 }))
)))

$objects['frmHome'] = @(2, (Form (FormProps 'Home' 11000 @{ OnTimer = '=HomeTimer()' }) 4300 @(
  (Lbl 'lblHeader' "CardioSys $EM Cardiology Information System (test build, synthetic data)" 300 200 9000),
  (TBox 'txtProc' 'Procedure no.' $null 2400 800 2400),
  (Btn 'btnSearch' 'Search' 'SearchClick()' 5000 760 1300 @{ Default = $true }),
  (Btn 'btnOpen' 'Open' 'OpenClick()' 6500 760 1300 @{ Enabled = $true }),
  (Block 'ListBox' ([ordered]@{ Left = 300; Top = 1400; Width = 10400; Height = 1600; Name = 'lstResults'
     RowSourceType = 'Value List'; ColumnCount = 6; ColumnHeads = $true; BoundColumn = 1
     ColumnWidths = '1700;1400;2100;2900;1200;1600'; OnClick = '=ResultsClick()'; OnDblClick = '=OpenClick()' })),
  (Lbl 'lblStatus' 'Ready.' 300 3300 9000)
)))
# Enabled = $true above means "not the default", i.e. disabled until a result is selected.

$tabL = 300; $tabT = 900; $pageL = 450; $pageT = 1350; $pageW = 9900; $pageH = 3500
function Page($name, $caption, $controls) {
  Block 'Page' ([ordered]@{ Left = $pageL; Top = $pageT; Width = $pageW; Height = $pageH; Name = $name; Caption = $caption }) $controls
}
function Rows($specs) {
  $i = 0
  foreach ($s in $specs) { TBox $s[0] $s[1] $s[2] 2700 (1550 + 450 * $i) 5000 @{ Locked = $true; TabStop = $true }; $i++ }
}
$tab = Block 'Tab' ([ordered]@{ Left = $tabL; Top = $tabT; Width = 10200; Height = 4000; Name = 'tabRec'; OnChange = '=TabChange()' }) @(
  (Page 'pgSummary' 'Summary' @(Rows @(
    @('patient_name', 'Patient', 'patient_name'), @('mrn', 'MRN', 'mrn'), @('dob', 'Date of birth', 'dob'),
    @('sex', 'Sex', 'sex'), @('cardiologist', 'Cardiologist', 'cardiologist')))),
  (Page 'pgProcedure' 'Procedure' @(Rows @(
    @('procedure', 'Procedure', 'procedure'), @('proc_date', 'Date', 'proc_date'),
    @('txtContrast', 'Contrast volume', '=Shown("Contrast volume",[missing_field],"120 mL")'),
    @('txtAccess', 'Access site', '=Shown("Access site",[missing_field],"Right radial")'),
    @('txtFluoro', 'Fluoroscopy time', '=Shown("Fluoroscopy time",[missing_field],"9.4 min")')))),
  (Page 'pgHaemo' 'Haemodynamics' @(Rows @(
    @('txtLvef', 'LVEF', '=[lvef] & " %"'), @('txtAo', 'Aortic pressure', '=[ao_pressure] & " mmHg"'),
    @('txtLvedp', 'LVEDP', '=[lv_edp] & " mmHg"'), @('txtCo', 'Cardiac output', '=[cardiac_output] & " L/min"')))),
  (Page 'pgMeds' 'Medications' @(Rows @(
    @('txtMed1', 'Medication 1', '=MedItem([medications],1)'), @('txtMed2', 'Medication 2', '=MedItem([medications],2)'),
    @('txtMed3', 'Medication 3', '=MedItem([medications],3)'), @('txtMed4', 'Medication 4', '=MedItem([medications],4)'),
    @('txtAllergy', 'Allergy status', '=Shown("Allergy status",[missing_field],"No known drug allergies")')))),
  (Page 'pgReports' 'Reports' @(
    (Block 'ListBox' ([ordered]@{ Left = 700; Top = 1600; Width = 6400; Height = 1300; Name = 'lstDocs'
       RowSourceType = 'Value List'; ColumnCount = 3; ColumnHeads = $true; ColumnWidths = '3200;1400;1700' })),
    (Btn 'btnExport' 'Export PDF' 'ExportClick()' 7400 1600 1600)))
)
$objects['frmRecord'] = @(2, (Form (FormProps 'Patient record' 11000 ([ordered]@{ RecordSource = 'procedures'; AllowAdditions = $true; AllowDeletions = $true })) 5200 @(
  (Lbl 'lblBanner' '' 300 250 8200 360 @{ FontWeight = 700 }),
  (Btn 'btnHome' 'Home' 'HomeClick()' 9000 200 1300),
  $tab
)))
# AllowAdditions/AllowDeletions = $true: not the default, so no new or deleted records.

$lines = @(
  '="CardioSys - Cardiac Catheterisation Report"', '="SYNTHETIC TEST DATA - NOT A REAL PATIENT"', '=""',
  '="Procedure no: " & [proc_no]',
  '="Patient: " & [patient_name] & "   MRN: " & [mrn] & "   DOB: " & [dob] & "   Sex: " & [sex]',
  '="Procedure: " & [procedure] & "   Date: " & [proc_date]', '="Cardiologist: " & [cardiologist]', '=""',
  '="LVEF: " & [lvef] & "%   Aortic pressure: " & [ao_pressure] & " mmHg"',
  '="LVEDP: " & [lv_edp] & " mmHg   Cardiac output: " & [cardiac_output] & " L/min"',
  '="Medications: " & Replace(Nz([medications],""),";",", ")', '=""',
  '=IIf([signed]="Y","Report status: signed","Report status: DRAFT (unsigned)")')
$i = 0
$rptCtl = foreach ($l in $lines) { $i++; Block 'TextBox' ([ordered]@{ Left = 300; Top = 300 * $i; Width = 9000; Height = 300; Name = "txtLine$i"; ControlSource = $l }) }
$objects['rptCath'] = @(3, (Form ([ordered]@{ Width = 9600; Caption = 'Catheterisation report'
  RecordSource = 'SELECT * FROM procedures WHERE proc_no=[TempVars]![proc]' }) (300 * ($lines.Count + 2)) $rptCtl 'Report'))

$objects['AutoExec'] = @(4, "Version =196611`nColumnsShown =0`nBegin`n    Action =`"RunCode`"`n    Argument =`"Startup()`"`nEnd")

# ---------------------------------------------------------------- load into Access
# Open the new database in Access through Explorer (the user's own shell, so the Trusted
# Location applies), then attach to that instance by its file moniker.
$before = @(Get-Process MSACCESS -ErrorAction SilentlyContinue | ForEach-Object Id)
Start-Process explorer.exe -ArgumentList "`"$Out`""
$deadline = (Get-Date).AddSeconds(60)
do {
  Start-Sleep -Milliseconds 500
  $p = Get-Process MSACCESS -ErrorAction SilentlyContinue | Where-Object { $before -notcontains $_.Id -and $_.MainWindowHandle -ne 0 }
} until ($p -or (Get-Date) -gt $deadline)
if (-not $p) { throw 'Access did not open the new database within 60 s.' }
Start-Sleep 3
$acc = ([Runtime.InteropServices.Marshal]::BindToMoniker($Out)).Application
if ($acc.CurrentDb().Name -ne $Out) { throw "Attached to the wrong database: $($acc.CurrentDb().Name)" }
Write-Host "Access $($acc.Version) (runtime: $($acc.SysCmd(6))), pid $($p.Id)"

$ansi = [Text.Encoding]::GetEncoding(1252)
function LoadText($type, $name, $text, $enc) {
  $f = Join-Path $tmp "$name.txt"
  [IO.File]::WriteAllText($f, ($text -replace "`r?`n", "`r`n"), $enc)
  $acc.LoadFromText($type, $name, $f)
  Write-Host "loaded $name"
}
# Modules are read as ANSI; forms, reports and macros as UTF-16.
LoadText 5 'modCardio' ([IO.File]::ReadAllText((Join-Path $PSScriptRoot 'src\modCardio.bas'))) $ansi
foreach ($k in $objects.Keys) {
  if ($k -ne 'AutoExec') { LoadText $objects[$k][0] $k $objects[$k][1] ([Text.Encoding]::Unicode) }
}

$db = $acc.CurrentDb()
function SetDbProp($name, $type, $value) {
  try { $db.Properties.Item($name).Value = $value }
  catch { $db.Properties.Append($db.CreateProperty($name, $type, $value)) }
}
SetDbProp 'AppTitle' 10 "CardioSys $EM Access"
SetDbProp 'StartUpShowDBWindow' 1 $false
SetDbProp 'UseMDIMode' 2 0          # tabbed documents
if ($acc.Run('MedItem', 'a;b', 2) -ne 'b') { throw 'modCardio did not run' }   # compiles the module
LoadText 4 'AutoExec' $objects['AutoExec'][1] ([Text.Encoding]::Unicode)
# Application.Quit over COM from here blocks (seen twice), so let go of the instance and close
# its window instead. Everything above is already saved; LoadFromText writes as it loads.
$db = $null
[Runtime.InteropServices.Marshal]::ReleaseComObject($acc) | Out-Null
$acc = $null; [GC]::Collect(); [GC]::WaitForPendingFinalizers()
$p.CloseMainWindow() | Out-Null
if (-not $p.WaitForExit(20000)) { Write-Host "Access did not close; stopping pid $($p.Id) (started by this build)"; Stop-Process -Id $p.Id -Force }
Write-Host "built $Out"
