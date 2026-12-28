# ---- the same in the window
$FoldersXaml = @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="Where should downloads go?" Width="680" SizeToContent="Height" ResizeMode="NoResize"
        ShowInTaskbar="False" WindowStartupLocation="CenterOwner" FontFamily="Segoe UI" FontSize="13">
  <StackPanel Margin="18">
    <TextBlock x:Name="LostText" TextWrapping="Wrap" Margin="0,0,0,10" Visibility="Collapsed"/>
    <TextBlock Text="Completed downloads" FontWeight="SemiBold"/>
    <DockPanel Margin="0,4,0,2">
      <Button x:Name="DoneButton" DockPanel.Dock="Right" Content="Browse..." MinWidth="90" Margin="8,0,0,0"/>
      <TextBox x:Name="DoneBox" AutomationProperties.Name="Folder for completed downloads"/>
    </DockPanel>
    <WrapPanel x:Name="DoneDrives" Margin="0,2,0,0"/>
    <TextBlock Text="Unfinished downloads (temporary files)" FontWeight="SemiBold" Margin="0,16,0,0"/>
    <RadioButton x:Name="SameChoice" GroupName="temp" Content="Keep them in the same folder" Margin="0,6,0,0"/>
    <RadioButton x:Name="OtherChoice" GroupName="temp" Content="In this folder, and move them when they are complete" Margin="0,6,0,4"/>
    <DockPanel Margin="20,0,0,2">
      <Button x:Name="TempButton" DockPanel.Dock="Right" Content="Browse..." MinWidth="90" Margin="8,0,0,0"/>
      <TextBox x:Name="TempBox" AutomationProperties.Name="Folder for unfinished downloads"/>
    </DockPanel>
    <WrapPanel x:Name="TempDrives" Margin="20,2,0,0"/>
    <TextBlock x:Name="FolderError" TextWrapping="Wrap" FontWeight="SemiBold" Margin="0,10,0,0" MinHeight="20"/>
    <CheckBox x:Name="AskBox" Content="Ask me every time I open the app" Margin="0,4,0,0"/>
    <StackPanel Orientation="Horizontal" HorizontalAlignment="Right" Margin="0,14,0,0">
      <Button x:Name="UseButton" Content="Use these folders" MinWidth="140" FontWeight="SemiBold" IsDefault="True" Margin="0,0,8,0"/>
      <Button x:Name="KeepButton" Content="Keep as it was" MinWidth="110" IsCancel="True"/>
    </StackPanel>
  </StackPanel>
</Window>
'@
function Select-FolderBox([string]$Title, [string]$Start) {
    Add-Type -AssemblyName System.Windows.Forms
    $picker = [System.Windows.Forms.FolderBrowserDialog]::new()
    $picker.Description = $Title; $picker.UseDescriptionForTitle = $true
    if ($Start -and [IO.Directory]::Exists($Start)) { $picker.SelectedPath = $Start }
    if ($picker.ShowDialog() -eq [System.Windows.Forms.DialogResult]::OK) { return $picker.SelectedPath }
}
function Show-Folders {
    $w = [System.Windows.Markup.XamlReader]::Parse($FoldersXaml)
    $w.Resources.MergedDictionaries.Add($script:Window.Resources)
    $w.SetResourceReference([System.Windows.Controls.Control]::BackgroundProperty, 'Panel')
    $w.SetResourceReference([System.Windows.Controls.Control]::ForegroundProperty, 'Fg')
    $w.Owner = $script:Window
    $ui = @{}
    foreach ($n in 'LostText', 'DoneButton', 'DoneBox', 'DoneDrives', 'SameChoice', 'OtherChoice', 'TempButton', 'TempBox', 'TempDrives', 'FolderError', 'AskBox', 'UseButton', 'KeepButton') { $ui[$n] = $w.FindName($n) }
    $script:FoldUI = $ui
    $script:FoldWindow = $w; $script:FoldDue = $script:FoldersDue
    foreach ($n in 'SameChoice', 'OtherChoice', 'AskBox') { $ui[$n].SetResourceReference([System.Windows.Controls.Control]::ForegroundProperty, 'Fg') }
    $ui.FolderError.SetResourceReference([System.Windows.Controls.TextBlock]::ForegroundProperty, 'Bad')
    $c = Get-FolderChoices
    $ui.DoneBox.Text = $c.done; $ui.TempBox.Text = $c.temp; $ui.AskBox.IsChecked = $c.ask
    if ($c.temp) { $ui.OtherChoice.IsChecked = $true } else { $ui.SameChoice.IsChecked = $true }
    if ($c.lost) { $ui.LostText.Text = "Your last folder $($c.lost) is not available right now. Connect the drive, or choose another folder."; $ui.LostText.Visibility = 'Visible' }
    elseif ($c.running) { $ui.LostText.Text = 'Downloads are running already. They finish where they started; your choice counts from the next one on.'; $ui.LostText.Visibility = 'Visible' }
    foreach ($d in $c.drives) {
        foreach ($kind in 'Done', 'Temp') {
            $b = [System.Windows.Controls.Button]::new()
            $b.Content = "$($d.name.TrimEnd('\'))  $(Format-Size $d.free) free"; $b.Margin = [System.Windows.Thickness]::new(0, 2, 6, 2)
            $b.Tag = @($kind, $(if ($kind -eq 'Done') { $d.done } else { $d.temp }))
            $b.ToolTip = $b.Tag[1]
            $b.Add_Click({ $kind, $path = $this.Tag; $script:FoldUI["$($kind)Box"].Text = $path })
            $null = $ui["$($kind)Drives"].Children.Add($b)
        }
    }
    $ui.TempBox.Add_TextChanged({ if ($script:FoldUI.TempBox.Text) { $script:FoldUI.OtherChoice.IsChecked = $true } })
    $ui.DoneButton.Add_Click({ $p = Select-FolderBox 'Folder for completed downloads' $script:FoldUI.DoneBox.Text; if ($p) { $script:FoldUI.DoneBox.Text = $p } })
    $ui.TempButton.Add_Click({ $p = Select-FolderBox 'Folder for unfinished downloads' $script:FoldUI.TempBox.Text; if ($p) { $script:FoldUI.TempBox.Text = $p } })
    $ui.UseButton.Add_Click({
            $temp = if ($script:FoldUI.OtherChoice.IsChecked) { $script:FoldUI.TempBox.Text } else { '' }
            if ($script:FoldUI.OtherChoice.IsChecked -and -not $temp.Trim()) { $script:FoldUI.FolderError.Text = 'Choose a folder for unfinished downloads, or keep them in the same folder.'; return }
            try { Add-Log (Set-Folders $script:FoldUI.DoneBox.Text $temp ([bool]$script:FoldUI.AskBox.IsChecked)); $script:FoldWindow.DialogResult = $true }
            catch { $script:FoldUI.FolderError.Text = $_.Exception.Message }
        })
    $null = $w.ShowDialog()
    $script:FoldWindow = $null; $script:FoldDue = $false
    $script:FoldersDue = $false
    Update-Marks
}
# Right click on a download
function Add-RowMenu($Box, [string]$Name) {
    $Box.Background = [System.Windows.Media.Brushes]::Transparent    # so the empty parts of the row can be clicked as well
    $menu = [System.Windows.Controls.ContextMenu]::new()
    $menu.Tag = $Name
    $menu.Add_Opened({ $this.Items.Clear(); foreach ($i in Get-RowMenu "$($this.Tag)") { $null = $this.Items.Add($i) } })
    $null = $menu.Items.Add([System.Windows.Controls.MenuItem]::new())    # an empty menu would not open
    $Box.ContextMenu = $menu
}
function Get-RowMenu([string]$Name) {
    $item = Get-QueueItem $Name
    if ($item -and $script:Ticked.Count -gt 1 -and $script:Ticked.Contains($Name)) { return (Get-ManagerMenu) }    # one of several that are ticked: for all of them
    $make = { param($text, $op, $value = '') $i = [System.Windows.Controls.MenuItem]::new(); $i.Header = $text -replace '_', '__'; $i.Tag = @($op, $Name, $value); $i.Add_Click({ Invoke-RowMenu $this.Tag }); $i }
    & $make $(if ($item) { 'Change destination...' } else { 'Move to another folder...' }) 'pick'
    foreach ($r in Get-Roots) { $i = & $make "$(if ($item) { 'Send to' } else { 'Move to' }) $r" 'dest' $r; if ($item -and (Test-Same "$($item.Dest)" $r)) { $i.IsChecked = $true }; $i }
    if ($item -and $item.Dest) { & $make 'Use the normal folder' 'dest' '' }
    [System.Windows.Controls.Separator]::new()
    & $make 'Open its folder' 'open'
    if ($item) {
        $on = $item.State -in 'active', 'waiting'
        & $make $(if ($on) { 'Pause' } else { 'Continue' }) $(if ($on) { 'pause' } else { 'play' })
        foreach ($k in 'up', 'down', 'top', 'end') { & $make ($GroupWords[$k] -replace ' selected') 'group' $k }
        & $make 'Remove from here' 'remove'
        [System.Windows.Controls.Separator]::new()
        & $make $(if ($script:Ticked.Contains($Name)) { 'Deselect this one' } else { 'Select this one' }) 'tick'
        New-MenuItem "Select all ($($script:Items.Count))" { Set-Ticked 'all' }
        New-MenuItem 'Deselect all' { Set-Ticked 'none' } '' ([bool]$script:Ticked.Count)
    }
}
function Invoke-RowMenu($Tag) {
    $op, $name, $value = $Tag
    try {
        if ($op -eq 'open') { $f = Find-ModelFolder $name; if (-not $f) { Show-Message 'Nothing is there yet.' } else { Invoke-Item -LiteralPath $f }; return }
        if ($op -eq 'group') { Add-Log (Invoke-QueueGroup $value @($name) ''); Update-Manager; return }
        if ($op -eq 'tick') { if (-not $script:Ticked.Remove($name)) { $null = $script:Ticked.Add($name) }; Update-Group; return }
        if ($op -eq 'remove') { Invoke-Remove @($name) $false; Update-Manager; return }
        if ($op -in 'pause', 'play') { Invoke-QueueAction $op $name; Update-Manager; return }
        if ($op -eq 'pick') { $item = Get-QueueItem $name; $value = Select-FolderBox "Destination of $name" $(if ($item -and $item.Dest) { $item.Dest } else { $script:Root }); if (-not $value) { return } }
        Add-Log "$name`: $(Set-ItemDest $name $value)"
        Update-Manager
    }
    catch { Show-Message $_.Exception.Message }
}

