# ---- the same Options panel in the window. The settings that used to stand in the side bar move in here.
$OptionsXaml = @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="Options" Width="800" Height="700" MinWidth="560" MinHeight="420"
        ShowInTaskbar="False" WindowStartupLocation="CenterOwner" FontFamily="Segoe UI" FontSize="13">
  <DockPanel Margin="16">
    <WrapPanel x:Name="OptTabs" DockPanel.Dock="Top" Margin="0,0,0,10"/>
    <TextBlock x:Name="OptStatus" DockPanel.Dock="Bottom" TextWrapping="Wrap" FontWeight="SemiBold" Margin="0,10,0,0" MinHeight="20"/>
    <ScrollViewer x:Name="OptScroll" VerticalScrollBarVisibility="Auto" HorizontalScrollBarVisibility="Disabled">
      <Grid>
        <StackPanel x:Name="PageSchedule" Margin="0,0,10,0">
          <TextBlock x:Name="NowText" TextWrapping="Wrap" Margin="0,0,0,8"/>
          <TextBlock Style="{DynamicResource SideHeading}" Text="Once"/>
          <TextBlock Text="Start everything at (23:30, or 2026-12-31 23:30; empty = now)" TextWrapping="Wrap" Margin="0,4,0,2"/>
          <TextBox x:Name="StartBox" AutomationProperties.Name="Start everything at" Width="220" HorizontalAlignment="Left"/>
          <TextBlock Text="Stop everything at (empty = do not stop)" TextWrapping="Wrap" Margin="0,8,0,2"/>
          <TextBox x:Name="StopBox" AutomationProperties.Name="Stop everything at" Width="220" HorizontalAlignment="Left"/>
          <TextBlock Style="{DynamicResource SideHeading}" Text="Every week"/>
          <CheckBox x:Name="TableOn" Content="Only download at the times below" Margin="0,4,0,6"/>
          <StackPanel x:Name="TableRows"/>
          <WrapPanel x:Name="TableButtons" Margin="0,8,0,4"/>
          <TextBlock Text="At all other times" Margin="0,8,0,2"/>
          <WrapPanel>
            <ComboBox x:Name="OutBox" AutomationProperties.Name="At all other times" Width="180" Margin="0,0,8,0">
              <ComboBoxItem Content="Wait" Tag="pause"/><ComboBoxItem Content="Go on slowly" Tag="slow"/>
            </ComboBox>
            <TextBox x:Name="OutLimit" AutomationProperties.Name="Speed at all other times, in MB/s" Width="70"/>
            <TextBlock x:Name="OutUnit" Text="MB/s" VerticalAlignment="Center" Margin="6,0,0,0"/>
          </WrapPanel>
          <Button x:Name="AnywayButton" Content="Download now anyway" HorizontalAlignment="Left" Margin="0,14,0,0"/>
        </StackPanel>
        <StackPanel x:Name="PageSpeed" Margin="0,0,10,0" Visibility="Collapsed">
          <TextBlock Style="{DynamicResource SideHeading}" Text="Speed limit"/>
          <TextBlock Text="All downloads together, in MB/s (0 = no limit)" Margin="0,4,0,2"/>
          <TextBox x:Name="LimitText" AutomationProperties.Name="Speed limit in MB/s" Width="120" HorizontalAlignment="Left"/>
          <WrapPanel x:Name="LimitQuick" Margin="0,8,0,0"/>
          <Button x:Name="WhyButton" Content="Find out why it is slow" HorizontalAlignment="Left" Margin="0,8,0,0"/>
          <TextBlock x:Name="WhyText" TextWrapping="Wrap" Margin="0,8,0,0"/>
          <TextBlock Style="{DynamicResource SideHeading}" Text="Slow downloads"/>
          <StackPanel x:Name="SlowItems"/>
          <TextBlock Style="{DynamicResource SideHeading}" Text="Keep the network calm"/>
          <StackPanel x:Name="SpeedItems"/>
          <TextBlock x:Name="WatchText" TextWrapping="Wrap" Margin="0,12,0,0"/>
        </StackPanel>
        <StackPanel x:Name="PageDownloads" Margin="0,0,10,0" Visibility="Collapsed"/>
        <StackPanel x:Name="PageFolders" Margin="0,0,10,0" Visibility="Collapsed">
          <TextBlock x:Name="FoldersText" TextWrapping="Wrap" Margin="0,0,0,8"/>
          <Button x:Name="FoldersButton" Content="Choose folders..." HorizontalAlignment="Left"/>
          <CheckBox x:Name="AskFoldersBox" Content="Ask where downloads go every time I open the app" Margin="0,12,0,0"/>
          <StackPanel x:Name="FolderItems" Margin="0,4,0,0"/>
          <Button x:Name="TreeOptButton" Content="Organize into folders..." HorizontalAlignment="Left" Margin="0,14,0,0"/>
        </StackPanel>
        <StackPanel x:Name="PageMore" Margin="0,0,10,0" Visibility="Collapsed"/>
      </Grid>
    </ScrollViewer>
  </DockPanel>
</Window>
'@
$script:OptWindow = $null; $script:OptFilling = $false; $script:OptTable = $null
$DayNames = 'Sun', 'Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat'
function Set-OptStatus([string]$Text, [bool]$Bad) { $t = $script:OptUI.OptStatus; $t.Text = $Text; $t.SetResourceReference([System.Windows.Controls.TextBlock]::ForegroundProperty, $(if ($Bad) { 'Bad' } else { 'Fg' })) }
function Invoke-OptChange([scriptblock]$Do) { if ($script:OptFilling) { return }; try { Set-OptStatus "$(& $Do)" $false } catch { Set-OptStatus $_.Exception.Message $true }; Update-OptNow }
function New-OptControl($O) {
    if ($O.t -eq 'bool') {
        $c = [System.Windows.Controls.CheckBox]::new(); $c.Content = $O.label; $c.IsChecked = [bool](Get-Opt $O.k); $c.Tag = $O.k; $c.Margin = [System.Windows.Thickness]::new(0, 8, 0, 0)
        $c.SetResourceReference([System.Windows.Controls.Control]::ForegroundProperty, 'Fg')
        $c.Add_Click({ Save-PanelOption "$($this.Tag)" "$($this.IsChecked)" })
        return $c
    }
    New-ArcText $O.label 'Fg' 10
    if ($O.t -eq 'choice') {
        $c = [System.Windows.Controls.ComboBox]::new()
        foreach ($e in $O.of.GetEnumerator()) { $i = [System.Windows.Controls.ComboBoxItem]::new(); $i.Content = "$($e.Value)"; $i.Tag = "$($e.Key)"; $null = $c.Items.Add($i); if ("$($e.Key)" -eq "$(Get-Opt $O.k)") { $c.SelectedItem = $i } }
        $c.Tag = $O.k; $c.MinWidth = 320
        $c.Add_SelectionChanged({ if ($this.SelectedItem) { Save-PanelOption "$($this.Tag)" "$($this.SelectedItem.Tag)" } })
    }
    else {
        $c = [System.Windows.Controls.TextBox]::new(); $c.Text = ([double](Get-Opt $O.k)).ToString([cultureinfo]::InvariantCulture); $c.Tag = $O.k; $c.Width = 120
        $c.Add_LostKeyboardFocus({ Save-PanelOption "$($this.Tag)" $this.Text })
    }
    $c.HorizontalAlignment = 'Left'; [System.Windows.Automation.AutomationProperties]::SetName($c, $O.label)
    $c
}
function Save-PanelOption([string]$Key, [string]$Value) {
    if ($script:OptFilling -or "$(Get-Opt $Key)" -eq $Value) { return }
    Invoke-OptChange { if (-not (Set-Opt $Key $Value)) { throw 'That value does not work here.' }; Save-Config; $null = Update-Net -Now; 'Saved.' }
}
function Save-OptTable { Invoke-OptChange { Set-Timetable $script:OptTable } }
function New-OptButton([string]$Text, $Tag, [scriptblock]$Click) {
    $b = [System.Windows.Controls.Button]::new(); $b.Content = $Text; $b.Tag = $Tag; $b.Margin = [System.Windows.Thickness]::new(0, 0, 8, 6); $b.Padding = [System.Windows.Thickness]::new(10, 4, 10, 4); $b.Add_Click($Click); $b
}
function New-OptPeriod([int[]]$Days, [string]$From, [string]$To) { [pscustomobject]@{ days = $Days; from = $From; to = $To; limit = 0.0 } }
function Update-OptRows {
    $was = $script:OptFilling; $script:OptFilling = $true
    try {
        $ui = $script:OptUI; $t = $script:OptTable
        $ui.TableOn.IsChecked = $t.on; $ui.OutBox.SelectedIndex = [int]($t.outside -eq 'slow'); $ui.OutLimit.Text = ([double]$t.outsideLimit).ToString([cultureinfo]::InvariantCulture)
        foreach ($n in 'OutLimit', 'OutUnit') { $ui[$n].Visibility = if ($t.outside -eq 'slow') { 'Visible' } else { 'Collapsed' } }
        $ui.TableRows.Children.Clear()
        for ($i = 0; $i -lt $t.rows.Count; $i++) {
            $r = $t.rows[$i]
            $line = [System.Windows.Controls.WrapPanel]::new(); $line.Margin = [System.Windows.Thickness]::new(0, 6, 0, 4)
            foreach ($d in 1, 2, 3, 4, 5, 6, 0) {
                $b = [System.Windows.Controls.CheckBox]::new(); $b.Content = $DayNames[$d]; $b.IsChecked = $r.days -contains $d; $b.Tag = @($i, $d); $b.Margin = [System.Windows.Thickness]::new(0, 4, 10, 4)
                $b.SetResourceReference([System.Windows.Controls.Control]::ForegroundProperty, 'Fg')
                $b.Add_Click({ $row, $day = $this.Tag; $x = $script:OptTable.rows[$row]; $x.days = @(if ($this.IsChecked) { @($x.days) + $day } else { @($x.days | Where-Object { $_ -ne $day }) }); Save-OptTable })
                $null = $line.Children.Add($b)
            }
            foreach ($f in @('from', 'from', 60), @('to', 'to', 60), @('limit', 'at most MB/s (0 = full)', 60)) {
                $label = New-ArcText $f[1] 'Muted'; $label.VerticalAlignment = 'Center'; $label.Margin = [System.Windows.Thickness]::new(4, 0, 6, 0)
                $b = [System.Windows.Controls.TextBox]::new(); $b.Width = $f[2]; $b.Text = if ($f[0] -eq 'limit') { ([double]$r.limit).ToString([cultureinfo]::InvariantCulture) } else { $r.($f[0]) }
                $b.Tag = @($i, $f[0]); $b.Margin = [System.Windows.Thickness]::new(0, 0, 8, 0); [System.Windows.Automation.AutomationProperties]::SetName($b, "Period $($i + 1), $($f[1])")
                $b.Add_LostKeyboardFocus({ $row, $key = $this.Tag; if ($row -lt $script:OptTable.rows.Count -and "$($script:OptTable.rows[$row].$key)" -ne $this.Text) { $script:OptTable.rows[$row].$key = $(if ($key -eq 'limit') { $this.Text.Replace(',', '.') } else { $this.Text }); Save-OptTable } })
                $null = $line.Children.Add($label); $null = $line.Children.Add($b)
            }
            $null = $line.Children.Add((New-OptButton 'Remove' $i { $n = [int]$this.Tag; $rows = $script:OptTable.rows; $script:OptTable.rows = @(for ($k = 0; $k -lt $rows.Count; $k++) { if ($k -ne $n) { $rows[$k] } }); if (-not $script:OptTable.rows.Count) { $script:OptTable.on = $false }; Update-OptRows; Save-OptTable }))
            $null = $ui.TableRows.Children.Add($line)
        }
    }
    finally { $script:OptFilling = $was }
}
function Set-OptRows($Rows) { $script:OptTable.rows = @($Rows); $script:OptTable.on = $true; Update-OptRows; Save-OptTable }
# The lines that change by themselves
function Update-OptNow {
    if (-not $script:OptWindow -or -not $script:OptWindow.IsVisible) { return }
    $lines = @(Get-NetLines); $ui = $script:OptUI
    $ui.NowText.Text = if ($lines.Count) { $lines -join ' ' } else { 'Downloads may run at any time, at full speed.' }
    $ui.WatchText.Text = Get-WatchText
    $ui.WhyText.Text = if ($script:Job -and $script:Job.Mode -eq 'whyslow') { "$($script:Shared.Status)" } else { $script:SlowReport -join "`n" }
    $ui.FoldersText.Text = "Completed downloads: $($script:Root)`nUnfinished downloads: $(if ($script:Temp) { $script:Temp } else { 'in the same folder' })"
    $ui.AnywayButton.Visibility = if (-not $script:NetAllow -or $script:Anyway) { 'Visible' } else { 'Collapsed' }
    $ui.AnywayButton.Content = if ($script:Anyway) { 'Back to the timetable' } else { 'Download now anyway' }
}
function Update-OptFields {
    $script:OptFilling = $true
    try {
        $ui = $script:OptUI
        $script:OptTable = Get-Timetable | ConvertTo-Json -Depth 5 | ConvertFrom-Json; $script:OptTable.rows = @($script:OptTable.rows)
        Update-OptRows
        $ui.LimitText.Text = $script:LimitMBps.ToString([cultureinfo]::InvariantCulture)
        $ui.StartBox.Text = if ($script:StartAt) { $script:StartAt.ToString('yyyy-MM-dd HH:mm') } else { '' }; $ui.StartBox.Tag = $ui.StartBox.Text
        $ui.StopBox.Text = if ($script:EndAt) { $script:EndAt.ToString('yyyy-MM-dd HH:mm') } else { '' }; $ui.StopBox.Tag = $ui.StopBox.Text
        $ui.AskFoldersBox.IsChecked = $script:AskFolders
        $ui.FolderItems.Children.Clear(); foreach ($o in ($PanelSpec | Where-Object { $_.id -eq 'folders' }).items) { foreach ($c in New-OptControl $o) { $null = $ui.FolderItems.Children.Add($c) } }    # organizing changes it too
        Set-OptStatus '' $false
    }
    finally { $script:OptFilling = $false }
}
function Show-Options {
    if (-not $script:OptWindow) {
        $w = [System.Windows.Markup.XamlReader]::Parse($OptionsXaml)
        $script:OptWindow = $w
        $w.Resources.MergedDictionaries.Add($script:Window.Resources)
        $w.SetResourceReference([System.Windows.Controls.Control]::BackgroundProperty, 'Panel')
        $w.SetResourceReference([System.Windows.Controls.Control]::ForegroundProperty, 'Fg')
        $w.Owner = $script:Window
        $ui = @{}
        foreach ($n in 'OptTabs', 'OptStatus', 'OptScroll', 'PageSchedule', 'PageSpeed', 'PageDownloads', 'PageFolders', 'PageMore', 'NowText', 'StartBox', 'StopBox', 'TableOn', 'TableRows', 'TableButtons', 'OutBox', 'OutLimit', 'OutUnit', 'AnywayButton', 'LimitText', 'LimitQuick', 'SpeedItems', 'SlowItems', 'WhyButton', 'WhyText', 'WatchText', 'FoldersText', 'FoldersButton', 'AskFoldersBox', 'FolderItems', 'TreeOptButton') { $ui[$n] = $w.FindName($n) }
        $script:OptUI = $ui
        foreach ($n in 'TableOn', 'AskFoldersBox') { $ui[$n].SetResourceReference([System.Windows.Controls.Control]::ForegroundProperty, 'Fg') }
        $w.Add_Closing({ param($from, $e) if (-not $script:Leaving) { $e.Cancel = $true; $script:OptWindow.Hide() } })
        $w.Add_PreviewKeyDown({ param($from, $e) if ($e.Key -eq 'Escape') { $script:OptWindow.Hide(); $e.Handled = $true } })
        foreach ($t in @('PageSchedule', 'Schedule'), @('PageSpeed', 'Speed'), @('PageDownloads', 'Downloads'), @('PageFolders', 'Folders'), @('PageMore', 'List, privacy, look')) {
            $b = [System.Windows.Controls.RadioButton]::new(); $b.Style = $script:Window.FindResource('Pill'); $b.GroupName = 'opt'; $b.Content = $t[1]; $b.Tag = $t[0]; $b.IsChecked = $t[0] -eq 'PageSchedule'
            $b.Add_Checked({ foreach ($p in 'PageSchedule', 'PageSpeed', 'PageDownloads', 'PageFolders', 'PageMore') { $script:OptUI[$p].Visibility = if ($p -eq "$($this.Tag)") { 'Visible' } else { 'Collapsed' } }; Set-OptStatus '' $false; $script:OptUI.OptScroll.ScrollToTop() })
            $null = $ui.OptTabs.Children.Add($b)
        }
        # What stood in the side bar
        foreach ($move in @('OptEngine', 'PageDownloads'), @('OptPack', 'PageDownloads'), @('OptList', 'PageMore'), @('OptPrivacy', 'PageMore'), @('OptLook', 'PageMore')) {
            $part = $script:UI[$move[0]]; $script:UI.OptStore.Children.Remove($part); $null = $ui[$move[1]].Children.Add($part)
        }
        $after = [System.Windows.Controls.StackPanel]::new(); foreach ($o in ($PanelSpec | Where-Object { $_.id -eq 'after' }).items) { foreach ($c in New-OptControl $o) { $null = $after.Children.Add($c) } }
        $null = $ui.PageDownloads.Children.Add($after)
        $phone = [System.Windows.Controls.StackPanel]::new(); $phone.Margin = [System.Windows.Thickness]::new(0, 14, 0, 0); foreach ($o in ($PanelSpec | Where-Object { $_.id -eq 'phone' }).items) { foreach ($c in New-OptControl $o) { $null = $phone.Children.Add($c) } }
        $null = $ui.PageDownloads.Children.Add($phone)
        foreach ($o in ($PanelSpec | Where-Object { $_.id -eq 'speed' }).items) { foreach ($c in New-OptControl $o) { $null = $ui.SpeedItems.Children.Add($c) } }
        foreach ($o in ($PanelSpec | Where-Object { $_.id -eq 'slow' }).items) { foreach ($c in New-OptControl $o) { $null = $ui.SlowItems.Children.Add($c) } }
        foreach ($v in 0, 1, 2, 5, 10, 25, 50) { $null = $ui.LimitQuick.Children.Add((New-OptButton $(if ($v) { "$v MB/s" } else { 'No limit' }) $v { $v = $this.Tag; $script:OptUI.LimitText.Text = "$v"; Invoke-OptChange { Set-Limit $v } })) }
        $ui.LimitText.Add_LostKeyboardFocus({ $v = $this.Text; if ($v -ne $script:LimitMBps.ToString([cultureinfo]::InvariantCulture)) { Invoke-OptChange { Set-Limit $v } } })
        $ui.StartBox.Add_LostKeyboardFocus({ $v = $this.Text; if ($v -ne "$($this.Tag)") { $this.Tag = $v; Invoke-OptChange { Set-Moment 'start' $v } } })
        $ui.StopBox.Add_LostKeyboardFocus({ $v = $this.Text; if ($v -ne "$($this.Tag)") { $this.Tag = $v; Invoke-OptChange { Set-Moment 'stop' $v } } })
        $ui.TableOn.Add_Click({ if ($this.IsChecked -and -not $script:OptTable.rows.Count) { Set-OptRows @(New-OptPeriod (0..6) '23:00' '07:00') } else { $script:OptTable.on = [bool]$this.IsChecked; Save-OptTable } })
        $ui.OutBox.Add_SelectionChanged({ if ($script:OptFilling -or -not $this.SelectedItem) { return }; $script:OptTable.outside = "$($this.SelectedItem.Tag)"; Update-OptRows; Save-OptTable })
        $ui.OutLimit.Add_LostKeyboardFocus({ if ("$($script:OptTable.outsideLimit)" -ne $this.Text) { $script:OptTable.outsideLimit = $this.Text.Replace(',', '.'); Save-OptTable } })
        $null = $ui.TableButtons.Children.Add((New-OptButton 'Add a period' $null { Set-OptRows (@($script:OptTable.rows) + (New-OptPeriod (0..6) '23:00' '07:00')) }))
        $null = $ui.TableButtons.Children.Add((New-OptButton 'Nights' $null { Set-OptRows @(New-OptPeriod (0..6) '23:00' '07:00') }))
        $null = $ui.TableButtons.Children.Add((New-OptButton 'Nights and weekends' $null { Set-OptRows @((New-OptPeriod (0..4) '23:00' '07:00'), (New-OptPeriod @(6, 0) '00:00' '00:00')) }))
        $null = $ui.TableButtons.Children.Add((New-OptButton 'Outside working hours' $null { Set-OptRows @((New-OptPeriod (1..5) '18:00' '08:00'), (New-OptPeriod @(6, 0) '00:00' '00:00')) }))
        $ui.AnywayButton.Add_Click({ Invoke-OptChange { Set-Anyway (-not $script:Anyway) } })
        $ui.WhyButton.Add_Click({ if ($script:Job) { Set-OptStatus 'Another task is still running. Wait for it, then try again.' $true; return }; $script:SlowReport = @(); $script:Shared.Extra = Get-SlowFacts; Start-Task 'whyslow' @() })
        $ui.FoldersButton.Add_Click({ Show-Folders; Update-OptNow })
        $ui.TreeOptButton.Add_Click({ $script:OptWindow.Hide(); Show-Tree })
        $ui.AskFoldersBox.Add_Click({ $script:AskFolders = [bool]$this.IsChecked; Save-Config; Set-OptStatus 'Saved.' $false })
    }
    Update-OptFields
    $script:OptWindow.Show(); $null = $script:OptWindow.Activate()
    Update-OptNow
}
function Show-ManagerAfter {
    $how = Get-Opt 'dmAfter'; $open = $script:Manager -and $script:Manager.IsVisible
    if ($how -eq 'never' -or ($how -eq 'auto' -and $open)) { Update-Manager; return }
    Show-Manager
}
