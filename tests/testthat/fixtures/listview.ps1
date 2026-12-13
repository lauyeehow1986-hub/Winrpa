# A window with two SysListView32 controls for test-listview.R: an ordinary one, and a virtual
# (owner-data) one of 5,000 rows. Writes "<pid> <ordinary hwnd> <virtual hwnd> <form hwnd>" to
# -Out, and closes itself after -Seconds.
param([string]$Out, [int]$Seconds = 60)
Add-Type -AssemblyName System.Windows.Forms, System.Drawing
$f = New-Object System.Windows.Forms.Form
$f.Text = 'winrpa listview test'
$f.ClientSize = New-Object System.Drawing.Size(420, 320)
function New-List($top) {
  $l = New-Object System.Windows.Forms.ListView
  $l.View = 'Details'; $l.FullRowSelect = $true; $l.MultiSelect = $false; $l.HideSelection = $false
  $l.SetBounds(0, $top, 420, 150)
  [void]$l.Columns.Add('Number', 120); [void]$l.Columns.Add('Name', 180)
  $f.Controls.Add($l)
  $l
}
$a = New-List 0
foreach ($r in @(@('CP-1', "Zo$([char]0xEB) Tan"), @('CP-2', ''), @('CP-10', 'Ravi Kumar'))) {
  $i = New-Object System.Windows.Forms.ListViewItem($r[0]); [void]$i.SubItems.Add($r[1]); [void]$a.Items.Add($i)
}
$b = New-List 160
$b.VirtualMode = $true; $b.VirtualListSize = 5000
$b.add_RetrieveVirtualItem({
  param($s, $e)
  $e.Item = New-Object System.Windows.Forms.ListViewItem("V-$($e.ItemIndex + 1)")
  [void]$e.Item.SubItems.Add("name $($e.ItemIndex + 1)")
})
$t = New-Object System.Windows.Forms.Timer
$t.Interval = 1000 * $Seconds
$t.add_Tick({ $f.Close() })
$f.add_Shown({
  $t.Start()
  [IO.File]::WriteAllText($Out, ('{0} 0x{1:X} 0x{2:X} 0x{3:X}' -f $PID, $a.Handle.ToInt64(),
    $b.Handle.ToInt64(), $f.Handle.ToInt64()))
})
[System.Windows.Forms.Application]::Run($f)
