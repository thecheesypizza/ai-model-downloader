# ---- the phone remote and "add by link" in the window
$RemoteXaml = @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="Phone remote" Width="560" Height="720" MinWidth="440" MinHeight="420"
        ShowInTaskbar="False" WindowStartupLocation="CenterOwner" FontFamily="Segoe UI" FontSize="13">
  <DockPanel Margin="16">
    <TextBlock x:Name="RemStatus" DockPanel.Dock="Bottom" TextWrapping="Wrap" FontWeight="SemiBold" Margin="0,10,0,0" MinHeight="20"/>
    <ScrollViewer VerticalScrollBarVisibility="Auto" HorizontalScrollBarVisibility="Disabled">
      <StackPanel Margin="0,0,10,0">
        <TextBlock x:Name="RemState" FontSize="17" FontWeight="SemiBold" TextWrapping="Wrap"/>
        <TextBlock x:Name="RemText" TextWrapping="Wrap" Margin="0,6,0,8"/>
        <WrapPanel>
          <Button x:Name="RemSwitch" Margin="0,0,8,6"/>
          <Button x:Name="RemAgain" Content="Try again" Margin="0,0,8,6"/>
          <Button x:Name="RemLink" Content="Open the link" Margin="0,0,8,6"/>
        </WrapPanel>
        <StackPanel x:Name="RemPair" Visibility="Collapsed">
          <TextBlock Style="{DynamicResource SideHeading}" Text="Pair a phone"/>
          <TextBlock TextWrapping="Wrap" Margin="0,4,0,8" Text="1. Install Tailscale on the phone, sign in with the same account and switch it on.&#x0a;2. Point the camera of the phone at this code and open the link.&#x0a;3. On an iPhone: tap Share, then Add to Home Screen, and open it from there."/>
          <Border Background="White" Padding="14" Width="248" Height="248" HorizontalAlignment="Left" AutomationProperties.Name="Code for the camera of your phone">
            <Path x:Name="RemQr" Fill="Black" Stretch="Uniform"/>
          </Border>
          <TextBlock x:Name="RemCode" FontSize="15" FontWeight="SemiBold" Margin="0,8,0,0" TextWrapping="Wrap"/>
          <TextBox x:Name="RemUrl" IsReadOnly="True" Margin="0,6,0,0" AutomationProperties.Name="Address of the phone remote"/>
        </StackPanel>
        <Button x:Name="RemNew" Content="New code" HorizontalAlignment="Left" Margin="0,8,0,0" ToolTip="For another phone, or when the code has run out"/>
        <TextBlock x:Name="RemHead" Style="{DynamicResource SideHeading}" Text="Paired phones"/>
        <StackPanel x:Name="RemPhones"/>
      </StackPanel>
    </ScrollViewer>
  </DockPanel>
</Window>
'@
$LinkXaml = @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="Add by link" Width="680" SizeToContent="Height" MaxHeight="720"
        ShowInTaskbar="False" WindowStartupLocation="CenterOwner" FontFamily="Segoe UI" FontSize="13">
  <StackPanel Margin="16">
    <TextBlock x:Name="LinkName" FontSize="17" FontWeight="SemiBold" TextWrapping="Wrap"/>
    <TextBlock x:Name="LinkNote" TextWrapping="Wrap" Margin="0,4,0,8"/>
    <ScrollViewer VerticalScrollBarVisibility="Auto" MaxHeight="430"><StackPanel x:Name="LinkRows"/></ScrollViewer>
    <TextBlock x:Name="LinkError" TextWrapping="Wrap" FontWeight="SemiBold" Margin="0,8,0,0"/>
    <StackPanel Orientation="Horizontal" HorizontalAlignment="Right" Margin="0,8,0,0">
      <Button x:Name="LinkOk" Content="Download" MinWidth="100" IsDefault="True" Margin="0,0,8,0"/>
      <Button x:Name="LinkNo" Content="Cancel" MinWidth="90" IsCancel="True"/>
    </StackPanel>
  </StackPanel>
</Window>
'@
$script:RemWindow = $null; $script:RemUI = @{}; $script:RemKey = ''
$script:AskDialog = $null       # the question on screen, so that it can go away when the phone answers it
$script:FoldDue = $false
$script:LinkMine = $false       # looked up from this window
$script:LinkUI = @{}

function Invoke-RemoteButton([scriptblock]$Do) { try { $script:RemUI.RemStatus.Text = "$(& $Do)" } catch { $script:RemUI.RemStatus.Text = $_.Exception.Message }; $script:RemKey = ''; Update-RemoteWindow }
function Show-Remote {
    if (-not $script:RemWindow) {
        $w = [System.Windows.Markup.XamlReader]::Parse($RemoteXaml)
        $script:RemWindow = $w
        $w.Resources.MergedDictionaries.Add($script:Window.Resources)
        $w.SetResourceReference([System.Windows.Controls.Control]::BackgroundProperty, 'Panel')
        $w.SetResourceReference([System.Windows.Controls.Control]::ForegroundProperty, 'Fg')
        $w.Owner = $script:Window
        $ui = @{}
        foreach ($n in 'RemStatus', 'RemState', 'RemText', 'RemSwitch', 'RemAgain', 'RemLink', 'RemPair', 'RemQr', 'RemCode', 'RemUrl', 'RemNew', 'RemHead', 'RemPhones') { $ui[$n] = $w.FindName($n) }
        $script:RemUI = $ui
        $w.Add_Closing({ param($from, $e) if (-not $script:Leaving) { $e.Cancel = $true; $script:RemWindow.Hide() } })
        $w.Add_PreviewKeyDown({ param($from, $e) if ($e.Key -eq 'Escape') { $script:RemWindow.Hide(); $e.Handled = $true } })
        $ui.RemSwitch.Add_Click({ Invoke-RemoteButton { Set-Remote (-not $script:RemoteOn) } })
        $ui.RemAgain.Add_Click({ Invoke-RemoteButton { Set-Remote $true } })
        $ui.RemLink.Add_Click({ if ($script:Remote.Link) { Open-Page $script:Remote.Link } })
        $ui.RemNew.Add_Click({ Invoke-RemoteButton { New-PairCode; 'New code. The old one does not work any more.' } })
    }
    $script:RemUI.RemStatus.Text = ''; $script:RemKey = ''
    Update-RemoteWindow
    $script:RemWindow.Show(); $null = $script:RemWindow.Activate()
}
function Update-RemoteWindow {
    if (-not $script:RemWindow) { return }
    $v = Get-RemoteView; $key = $v | ConvertTo-Json -Depth 4 -Compress
    if ($key -eq $script:RemKey) { return }
    $script:RemKey = $key; $ui = $script:RemUI
    $show = { param($n, $on) $ui[$n].Visibility = if ($on) { 'Visible' } else { 'Collapsed' } }
    $ui.RemState.Text = switch ($v.state) { 'on' { 'The phone remote is on' } 'starting' { 'Connecting...' } 'consent' { 'Tailscale needs your permission' } 'problem' { 'Not connected yet' } default { 'The phone remote is off' } }
    $ui.RemText.Text = switch ($v.state) { 'on' { "Your phone can see and control this downloader from anywhere, over your own Tailscale network ($($v.login)). It works while this program is open and the PC is awake." } 'off' { 'See and control your downloads from your phone. It uses Tailscale, a free private network between your own devices. Nothing is put on the internet.' } default { $v.text } }
    $ui.RemSwitch.Content = if ($v.on) { 'Switch off' } else { 'Switch on' }
    & $show 'RemAgain' ($v.state -eq 'problem'); & $show 'RemLink' ([bool]$v.link)
    & $show 'RemPair' ([bool]$v.code); & $show 'RemNew' ($v.state -eq 'on')
    if ($v.code) {
        $path = [Text.StringBuilder]::new(); $y = 0
        foreach ($row in $v.qr) { foreach ($m in [regex]::Matches($row, '1+')) { $null = $path.Append("M$($m.Index),${y}h$($m.Length)v1h-$($m.Length)z ") }; $y++ }
        $ui.RemQr.Data = [System.Windows.Media.Geometry]::Parse($path.ToString())
        $ui.RemCode.Text = "Or type this code on the phone: $($v.code)   (good for $($v.minutes) min)"
        $ui.RemUrl.Text = $v.url
    }
    & $show 'RemHead' ([bool]$v.phones.Count)
    $ui.RemPhones.Children.Clear()
    foreach ($p in $v.phones) {
        $line = [System.Windows.Controls.DockPanel]::new(); $line.Margin = [System.Windows.Thickness]::new(0, 4, 0, 4)
        $b = [System.Windows.Controls.Button]::new(); $b.Content = 'Remove'; $b.Tag = $p.id
        [System.Windows.Controls.DockPanel]::SetDock($b, 'Right'); [System.Windows.Automation.AutomationProperties]::SetName($b, "Remove $($p.name)")
        $b.Add_Click({ $id = "$($this.Tag)"; Invoke-RemoteButton { Remove-Phone $id } })
        $t = New-Text "$($p.name), since $($p.added)$(if ($p.seen) { ", last seen $($p.seen)" })$(if ($p.push) { ', gets notifications' })" ''
        $t.VerticalAlignment = 'Center'
        $null = $line.Children.Add($b); $null = $line.Children.Add($t); $null = $ui.RemPhones.Children.Add($line)
    }
}

# ---- add by link
function Show-LinkInput {
    $start = ''
    try { $c = "$([System.Windows.Clipboard]::GetText())".Trim(); if ($c -match '^https://\S{4,1990}$') { $start = $c } } catch { Write-Verbose 'Clipboard busy.' }
    $text = Show-InputDialog 'Paste the link of a model or dataset on Hugging Face, a project on GitHub, or a direct link to a file.' $false $start
    if (-not "$text".Trim()) { return }
    try { Start-Link $text; $script:LinkMine = $true; Add-Log 'Looking up the link...' } catch { Show-Message $_.Exception.Message }
}
function Show-LinkChoice {
    $script:LinkMine = $false
    $v = Get-LinkView
    if (-not $v) { return }
    if ($v.state -ne 'ready') { $script:LinkView = $null; Show-Message $v.text; return }
    $w = [System.Windows.Markup.XamlReader]::Parse($LinkXaml)
    $w.Resources.MergedDictionaries.Add($script:Window.Resources)
    $w.SetResourceReference([System.Windows.Controls.Control]::BackgroundProperty, 'Panel')
    $w.SetResourceReference([System.Windows.Controls.Control]::ForegroundProperty, 'Fg')
    $w.Owner = $script:Window
    $ui = @{ Window = $w; Id = $v.id }
    foreach ($n in 'LinkName', 'LinkNote', 'LinkRows', 'LinkError', 'LinkOk') { $ui[$n] = $w.FindName($n) }
    $script:LinkUI = $ui
    $ui.LinkName.Text = $v.name
    $ui.LinkNote.Text = (@($v.use, $v.license, $v.text) | Where-Object { $_ }) -join '. '
    $ui.LinkError.SetResourceReference([System.Windows.Controls.TextBlock]::ForegroundProperty, 'Bad')
    foreach ($c in $v.choices) {
        $b = [System.Windows.Controls.CheckBox]::new(); $b.Tag = @($c.n, $c.alone); $b.IsChecked = $c.tick; $b.Margin = [System.Windows.Thickness]::new(0, 4, 0, 4)
        $b.Content = "$($c.label)$(if ($c.size -gt 0) { "   $(Format-Size $c.size)" })$(if ($c.count -gt 1) { ", $($c.count) files" })$(if ($c.fit -eq 'gpu') { '   fits your graphics card' })"
        $b.SetResourceReference([System.Windows.Controls.Control]::ForegroundProperty, 'Fg')
        # Everything on the page and single files exclude each other.
        $b.Add_Click({ if ($this.IsChecked) { $alone = $this.Tag[1]; foreach ($x in $script:LinkUI.LinkRows.Children) { if ($x -ne $this -and ($alone -or $x.Tag[1])) { $x.IsChecked = $false } } } })
        $null = $ui.LinkRows.Children.Add($b)
    }
    $ui.LinkOk.Add_Click({
            $picks = @($script:LinkUI.LinkRows.Children | Where-Object { $_.IsChecked } | ForEach-Object { $_.Tag[0] })
            try { Add-Log (Add-Link $script:LinkUI.Id $picks); $script:LinkUI.Window.DialogResult = $true } catch { $script:LinkUI.LinkError.Text = $_.Exception.Message }
        })
    if ($w.ShowDialog()) { $script:SyncWindow = $true; Show-ManagerAfter } else { $script:LinkView = $null }
}
function Add-LinkCards {
    $ticked = @(Get-CheckedModels | ForEach-Object { $_.Name })
    foreach ($group in @($script:Groups | Where-Object { $_.Name -eq $LinkCategory })) {
        foreach ($card in @($script:Cards | Where-Object { $_.Tag -and $ByNo[[int]$_.Tag].Category -eq $LinkCategory })) { if ($card.Parent) { $card.Parent.Children.Remove($card) }; $null = $script:Cards.Remove($card) }
        $script:UI.Content.Children.Remove($group.Box); $null = $script:Groups.Remove($group)
    }
    if (@($Models | Where-Object { $_.Category -eq $LinkCategory }).Count) { New-CardGroup $LinkCategory }
    foreach ($card in $script:Cards) { if ($ByNo[[int]$card.Tag].Category -eq $LinkCategory -and $ticked -contains $ByNo[[int]$card.Tag].Name) { $card.IsChecked = $true } }
}

# ---- the window follows what the phone does
$script:SeenVersion = 1
function Sync-Window {
    $ui = $script:UI
    foreach ($x in @('EngineBox', @($EngineNames.Keys).IndexOf($script:Downloader)), @('MaxBox', ($script:MaxActive - 1)), @('ArchiveBox', @('off', 'smart', 'always').IndexOf($script:Archive)), @('RefreshBox', @(12, 6, 24, 0).IndexOf([int]$script:RefreshHours))) { if ($ui[$x[0]].SelectedIndex -ne $x[1]) { $ui[$x[0]].SelectedIndex = $x[1] } }
    Update-ProxyText; Update-HwText
    if ($script:SeenVersion -ne $script:ListVersion) { $script:SeenVersion = $script:ListVersion; Add-LinkCards; Update-Cards; Set-Order }
    $script:RoomAt = $null
    Update-Marks; Update-Manager
    if ($script:OptWindow -and $script:OptWindow.IsVisible) { Update-OptFields; Update-OptNow }
    if ($script:Arc -and $script:Arc.IsVisible) { Update-Archive }
}
$script:RemoteTick = 0
# Runs on a clock of its own, so the phone gets its answers also while a question or a dialog is open on the PC.
function Update-WindowRemote {
    $null = Update-WebServer
    if ($script:AskDialog -and (-not $script:AskDialog.Shared.Ask -or $script:AskDialog.Shared.Ask.Id -ne $script:AskDialog.Id)) { $d = $script:AskDialog; $script:AskDialog = $null; $d.Window.Close() }
    if ($script:FoldDue -and -not $script:FoldersDue -and $script:FoldWindow) { $script:FoldDue = $false; $script:FoldWindow.Close() }
    if ($script:QuitAsked) { $script:QuitAsked = $false; $script:Window.Close(); return }
    $script:RemoteTick++
    if ($script:RemoteTick % 10) { return }
    Update-Remote
    $null = Update-Link
    if ($script:Asking) { Update-Alerts; Read-LogQueue }
    if ($script:RemWindow -and $script:RemWindow.IsVisible) { Update-RemoteWindow }
}
