
# ------------------------------------------------------------ window: ticking and dragging in the download manager ------------------------------------------------------------

$script:Ticked = [System.Collections.Generic.HashSet[string]]::new()    # names ticked in the manager
$script:RowDrag = $null

function Add-RowHandles($Line, [string]$Name) {
    $grip = New-Text ([string][char]0x2261) 'Muted' 20
    $grip.Tag = $Name; $grip.ToolTip = 'Drag to another place in the queue. Drag a ticked one to move everything that is ticked.'
    $grip.Cursor = [System.Windows.Input.Cursors]::SizeNS; $grip.Padding = [System.Windows.Thickness]::new(2, 0, 8, 0); $grip.VerticalAlignment = 'Center'
    $grip.Background = [System.Windows.Media.Brushes]::Transparent    # so the space around the lines can be gripped as well
    $grip.Add_MouseLeftButtonDown({ param($from, $e) Start-RowDrag $this; $e.Handled = $true })
    $grip.Add_MouseMove({ param($from, $e) if ($script:RowDrag) { Move-RowDrag $e } })
    $grip.Add_MouseLeftButtonUp({ param($from, $e) Stop-RowDrag $true; $e.Handled = $true })
    $grip.Add_LostMouseCapture({ Stop-RowDrag $false })
    $tick = [System.Windows.Controls.CheckBox]::new()
    $tick.Tag = $Name; $tick.VerticalAlignment = 'Center'; $tick.Margin = [System.Windows.Thickness]::new(0, 0, 8, 0); $tick.IsChecked = $script:Ticked.Contains($Name)
    [System.Windows.Automation.AutomationProperties]::SetName($tick, "Select $Name")
    $tick.Add_Click({ if ($this.IsChecked) { $null = $script:Ticked.Add("$($this.Tag)") } else { $null = $script:Ticked.Remove("$($this.Tag)") }; Update-Group })
    foreach ($x in $grip, $tick) { [System.Windows.Controls.DockPanel]::SetDock($x, 'Left'); $null = $Line.Children.Add($x) }
    @{ Grip = $grip; Tick = $tick }
}

function Update-Group {
    $here = @($script:Items | ForEach-Object { $_.Name })
    foreach ($n in @($script:Ticked)) { if ($here -notcontains $n) { $null = $script:Ticked.Remove($n) } }
    $ui = $script:ManagerUI; $n = $script:Ticked.Count
    foreach ($r in $script:ManagerRows.Values) { if ($r.Tick) { $on = $script:Ticked.Contains("$($r.Tick.Tag)"); if ($r.Tick.IsChecked -ne $on) { $r.Tick.IsChecked = $on } } }
    $ui.GroupBar.Visibility = if ($here.Count -gt 1) { 'Visible' } else { 'Collapsed' }
    $ui.GroupDo.Visibility = if ($n) { 'Visible' } else { 'Collapsed' }
    $ui.GroupText.Text = "$n selected"
}
function Set-Ticked([string]$Which) {
    $script:Ticked.Clear()
    foreach ($i in $script:Items) { if ($Which -eq 'all' -or $Which -eq $i.State) { $null = $script:Ticked.Add($i.Name) } }
    if ($Which -in 'paused', 'failed' -and -not $script:Ticked.Count) { Add-Log "Nothing is $(if ($Which -eq 'paused') { 'paused' } else { 'stopped after errors' })." }
    Update-Group
}
function Invoke-GroupButton([string]$What) { if ($What -eq 'remove') { Invoke-ManagerTool { Invoke-Remove @($script:Ticked) $true }; Update-Manager; return }; Invoke-ManagerTool { Invoke-QueueGroup $What @($script:Ticked) '' } }

function Start-RowDrag($Grip) {
    $name = "$($Grip.Tag)"
    $rest = @($script:Items | Where-Object { -not $script:Slots.ContainsKey($_.Name) } | ForEach-Object { $_.Name })
    if ($rest -notcontains $name) { return }
    $move = @(if ($script:Ticked.Contains($name)) { $rest | Where-Object { $script:Ticked.Contains($_) } } else { $name })
    $line = [System.Windows.Controls.Border]::new(); $line.Height = 3; $line.IsHitTestVisible = $false
    $line.SetResourceReference([System.Windows.Controls.Border]::BackgroundProperty, 'Accent')
    $script:RowDrag = @{ Grip = $Grip; Names = $move; Keep = @($rest | Where-Object { $move -notcontains $_ }); Before = $null; Line = $line }
    foreach ($n in $move) { if ($script:ManagerRows[$n]) { $script:ManagerRows[$n].Box.Opacity = 0.45 } }
    $null = $Grip.CaptureMouse()
}
# The first waiting row whose middle lies below the pointer. '' = after the last one.
function Get-DropPlace([string[]]$Names, [double[]]$Middles, [double]$Y) { for ($i = 0; $i -lt $Names.Count; $i++) { if ($Y -lt $Middles[$i]) { return $Names[$i] } }; '' }
function Move-RowDrag($E) {
    $d = $script:RowDrag; $rows = $script:ManagerUI.Rows; $scroll = $script:ManagerUI.RowScroll
    if (-not $d.Keep.Count) { return }
    $y = $E.GetPosition($scroll).Y
    if ($y -lt 30) { $scroll.ScrollToVerticalOffset($scroll.VerticalOffset - 24) } elseif ($y -gt $scroll.ActualHeight - 30) { $scroll.ScrollToVerticalOffset($scroll.VerticalOffset + 24) }
    $names = @($d.Keep | Where-Object { $script:ManagerRows[$_] })
    $middles = [double[]]@(foreach ($n in $names) { $b = $script:ManagerRows[$n].Box; $b.TranslatePoint([System.Windows.Point]::new(0, 0), $rows).Y + $b.ActualHeight / 2 })
    $before = Get-DropPlace $names $middles $E.GetPosition($rows).Y
    if ($null -ne $d.Before -and $d.Before -eq $before) { return }
    $d.Before = $before
    $rows.Children.Remove($d.Line)
    $at = if ($before) { $rows.Children.IndexOf($script:ManagerRows[$before].Box) } else { $rows.Children.IndexOf($script:ManagerRows[$names[-1]].Box) + 1 }
    $rows.Children.Insert($at, $d.Line)
}
function Stop-RowDrag([bool]$Drop) {
    $d = $script:RowDrag
    if (-not $d) { return }
    $script:RowDrag = $null    # first, because letting go of the mouse comes back here
    $d.Grip.ReleaseMouseCapture()
    $script:ManagerUI.Rows.Children.Remove($d.Line)
    foreach ($n in $d.Names) { if ($script:ManagerRows[$n]) { $script:ManagerRows[$n].Box.Opacity = 1.0 } }
    if ($Drop -and $null -ne $d.Before) { Invoke-ManagerTool { Invoke-QueueGroup 'move' $d.Names $d.Before } } else { Update-Manager }
}
