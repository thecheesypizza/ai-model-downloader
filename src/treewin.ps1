# ---- the same in the window: the plan, two choices, and three buttons
$TreeXaml = @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="Organize into folders" Width="680" Height="700" MinWidth="480" MinHeight="420"
        ShowInTaskbar="False" WindowStartupLocation="CenterOwner" FontFamily="Segoe UI" FontSize="13">
  <DockPanel Margin="18">
    <TextBlock x:Name="TreeHead" DockPanel.Dock="Top" TextWrapping="Wrap" Margin="0,0,0,10"/>
    <WrapPanel DockPanel.Dock="Bottom" HorizontalAlignment="Right" Margin="0,12,0,0">
      <Button x:Name="TreeUndo" Content="Put everything back" MinWidth="140" Margin="0,0,8,0"/>
      <Button x:Name="TreeClose" Content="Close" MinWidth="90" IsCancel="True" Margin="0,0,8,0"/>
      <Button x:Name="TreeGo" Content="Organize" MinWidth="110" FontWeight="SemiBold"/>
    </WrapPanel>
    <TextBlock x:Name="TreeStatus" DockPanel.Dock="Bottom" TextWrapping="Wrap" FontWeight="SemiBold" Margin="0,10,0,0" MinHeight="20" AutomationProperties.LiveSetting="Polite"/>
    <CheckBox x:Name="TreeNewBox" DockPanel.Dock="Bottom" Content="Put new downloads into these folders too" Margin="0,8,0,0"/>
    <CheckBox x:Name="TreeOwnBox" DockPanel.Dock="Bottom" Margin="0,10,0,0" Visibility="Collapsed"><TextBlock x:Name="TreeOwnText" TextWrapping="Wrap"/></CheckBox>
    <ScrollViewer VerticalScrollBarVisibility="Auto" HorizontalScrollBarVisibility="Disabled">
      <StackPanel x:Name="TreeBody" Margin="0,0,10,0"/>
    </ScrollViewer>
  </DockPanel>
</Window>
'@
$script:TreeWin = $null; $script:TreeData = $null
# One section: its name and number. A click shows what is in it.
function Add-TreeSection($Body, [string]$Title, [string[]]$Names) {
    $line = [System.Windows.Controls.Button]::new(); $line.Style = $script:Window.FindResource('CategoryHeader'); $line.FontSize = 13.5
    $line.Content = "+  $Title   ($($Names.Count))"; $line.Margin = [System.Windows.Thickness]::new(0, 3, 0, 0)
    [System.Windows.Automation.AutomationProperties]::SetName($line, "$Title, $($Names.Count)")
    $list = New-ArcText ($Names -join "`n") 'Muted' 4; $list.Margin = [System.Windows.Thickness]::new(26, 4, 0, 6); $list.Visibility = 'Collapsed'
    $line.Tag = $list
    $line.Add_Click({ $show = $this.Tag.Visibility -ne 'Visible'; $this.Tag.Visibility = if ($show) { 'Visible' } else { 'Collapsed' }; $this.Content = "$(if ($show) { [char]0x2212 } else { '+' })$("$($this.Content)".Substring(1))" })
    $null = $Body.Children.Add($line); $null = $Body.Children.Add($list)
}
function Update-TreeBody {
    $ui = $script:TreeUI; $t = $script:TreeData; $own = [bool]$ui.TreeOwnBox.IsChecked
    $body = $ui.TreeBody; $body.Children.Clear()
    $n = 0; $folders = 0; $kept = [System.Collections.Generic.List[string]]::new()
    foreach ($r in $t.roots) {
        if (@($t.roots).Count -gt 1) { $null = $body.Children.Add((New-ArcText $r.path 'Muted' 10)) }
        $top = ''
        foreach ($s in $r.sections) {
            $names = @(foreach ($i in $s.items) { if ($own -or -not $i.own) { $i.name } else { $kept.Add($i.name) } })
            if (-not $names.Count) { continue }
            if ($s.top -ne $top) { $top = $s.top; $h = New-ArcText $top 'Fg' 12; $h.FontWeight = 'SemiBold'; $h.FontSize = 15; $null = $body.Children.Add($h) }
            Add-TreeSection $body $s.section $names
            $n += $names.Count; $folders++
        }
    }
    $stay = [ordered]@{}
    foreach ($x in $t.stay) { if (-not $stay.Contains($x.why)) { $stay[$x.why] = @() }; $stay[$x.why] += $x.name }
    if ($kept.Count) { $stay[$TreeWhy.own] = $kept.ToArray() }
    if ($stay.Count) {
        $h = New-ArcText 'Stays where it is' 'Fg' 16; $h.FontWeight = 'SemiBold'; $h.FontSize = 15; $null = $body.Children.Add($h)
        foreach ($k in $stay.Keys) { Add-TreeSection $body ($k.Substring(0, 1).ToUpper() + $k.Substring(1)) $stay[$k] }
    }
    $ui.TreeHead.Text = if ($n) { "$n download$(if ($n -ne 1) { 's' }) will move into $folders folder$(if ($folders -ne 1) { 's' }). They stay on the same drive, so this takes seconds.$(if ($t.sorted) { " $($t.sorted) are organized already." })" }
    elseif ($t.sorted) { "Nothing left to organize. $($t.sorted) download$(if ($t.sorted -ne 1) { 's are' } else { ' is' }) in the folder tree." }
    else { 'There is nothing to organize yet.' }
    $ui.TreeOwnBox.Visibility = if ($t.own) { 'Visible' } else { 'Collapsed' }
    $ui.TreeOwnText.Text = "Also move the $($t.own) folder$(if ($t.own -ne 1) { 's' }) I added files to, such as unpacked programs. Shortcuts to them stop working."
    $ui.TreeNewBox.Visibility = if ($n) { 'Visible' } else { 'Collapsed' }    # the switch itself is in Options, Folders
    $ui.TreeGo.IsEnabled = $n -and -not $script:Job; $ui.TreeUndo.IsEnabled = $t.sorted -and -not $script:Job
}
# Reads the drives again. After a run it also shows what came out of it.
function Update-Tree {
    $script:TreeData = Get-TreeView
    $script:TreeUI.TreeNewBox.IsChecked = $script:TreeData.on -or -not $script:TreeData.sorted
    Update-TreeBody
    $script:TreeUI.TreeStatus.Text = $script:TreeNote
}
function Invoke-TreeButton([string]$Do) {
    $ui = $script:TreeUI
    try { $ui.TreeStatus.Text = Start-Organize $Do ([bool]$ui.TreeOwnBox.IsChecked) ([bool]$ui.TreeNewBox.IsChecked); $ui.TreeGo.IsEnabled = $false; $ui.TreeUndo.IsEnabled = $false }
    catch { $ui.TreeStatus.Text = $_.Exception.Message }
}
function Show-Tree {
    if (-not $script:TreeWin) {
        $w = [System.Windows.Markup.XamlReader]::Parse($TreeXaml)
        $script:TreeWin = $w
        $w.Resources.MergedDictionaries.Add($script:Window.Resources)
        $w.SetResourceReference([System.Windows.Controls.Control]::BackgroundProperty, 'Panel')
        $w.SetResourceReference([System.Windows.Controls.Control]::ForegroundProperty, 'Fg')
        $w.Owner = $script:Window
        $ui = @{}
        foreach ($n in 'TreeHead', 'TreeUndo', 'TreeClose', 'TreeGo', 'TreeStatus', 'TreeNewBox', 'TreeOwnBox', 'TreeOwnText', 'TreeBody') { $ui[$n] = $w.FindName($n) }
        $script:TreeUI = $ui
        foreach ($n in 'TreeNewBox', 'TreeOwnBox') { $ui[$n].SetResourceReference([System.Windows.Controls.Control]::ForegroundProperty, 'Fg') }
        $w.Add_Closing({ param($from, $e) if (-not $script:Leaving) { $e.Cancel = $true; $script:TreeWin.Hide() } })
        $ui.TreeClose.Add_Click({ $script:TreeWin.Hide() })
        $ui.TreeOwnBox.Add_Click({ Update-TreeBody })
        $ui.TreeGo.Add_Click({ Invoke-TreeButton 'organize' })
        $ui.TreeUndo.Add_Click({ Invoke-TreeButton 'flatten' })
    }
    $ui = $script:TreeUI
    $script:TreeData = Get-TreeView
    $ui.TreeOwnBox.IsChecked = $false; $ui.TreeNewBox.IsChecked = $script:TreeData.on -or -not $script:TreeData.sorted
    $ui.TreeStatus.Text = if ($script:Job) { 'Another task is running. Wait for it, or stop it.' } else { '' }
    Update-TreeBody
    $script:TreeWin.Show(); $null = $script:TreeWin.Activate()
}
