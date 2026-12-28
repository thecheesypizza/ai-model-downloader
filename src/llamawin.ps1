# ---- llama.cpp in the window: the same screen as on the page
$LlamaXaml = @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="llama.cpp" Width="720" Height="620" MinWidth="520" MinHeight="380"
        ShowInTaskbar="False" WindowStartupLocation="CenterOwner" FontFamily="Segoe UI" FontSize="13">
  <DockPanel Margin="18">
    <TextBlock x:Name="LlHead" DockPanel.Dock="Top" TextWrapping="Wrap" Margin="0,0,0,8"/>
    <TextBlock x:Name="LlExe" DockPanel.Dock="Top" TextWrapping="Wrap" FontSize="12" Margin="0,0,0,10"/>
    <WrapPanel DockPanel.Dock="Top" Margin="0,0,0,6">
      <Button x:Name="LlList" Content="Update the model list" Margin="0,0,8,4"/>
      <Button x:Name="LlStart" Content="Start llama.cpp" FontWeight="SemiBold" Margin="0,0,8,4"/>
      <Button x:Name="LlStop" Content="Stop llama.cpp" Margin="0,0,8,4"/>
      <Button x:Name="LlGet" Content="Get llama.cpp" Margin="0,0,8,4"/>
    </WrapPanel>
    <TextBlock x:Name="LlStatus" DockPanel.Dock="Top" TextWrapping="Wrap" FontWeight="SemiBold" Margin="0,2,0,8" MinHeight="20" AutomationProperties.LiveSetting="Polite"/>
    <Button x:Name="LlClose" DockPanel.Dock="Bottom" Content="Close" MinWidth="90" IsCancel="True" HorizontalAlignment="Right" Margin="0,12,0,0"/>
    <TextBox x:Name="LlCommand" DockPanel.Dock="Bottom" IsReadOnly="True" TextWrapping="Wrap" FontFamily="Consolas" FontSize="12" Margin="0,2,0,0" AutomationProperties.Name="For your own start command"/>
    <TextBlock x:Name="LlOwn" DockPanel.Dock="Bottom" TextWrapping="Wrap" FontSize="12" Margin="0,10,0,0" Text="To use the list with your own start command, add this. Lines that you add to the list yourself stay."/>
    <ScrollViewer VerticalScrollBarVisibility="Auto" HorizontalScrollBarVisibility="Disabled">
      <StackPanel x:Name="LlBody" Margin="0,0,10,0"/>
    </ScrollViewer>
  </DockPanel>
</Window>
'@
$script:LlamaWin = $null; $script:LlamaUI = @{}; $script:LlamaShown = 0; $script:LlamaWas = ''
$LlamaUse = @{ chat = 'chat'; search = 'search by meaning'; rank = 'sorts search results' }
function Update-LlamaWin {
    $ui = $script:LlamaUI; $v = Get-LlamaView; $n = @($v.rows).Count; $busy = [bool]$v.state.busy
    $ui.LlHead.Text = if ($n) { "$n of your models $(if ($n -eq 1) { 'is' } else { 'are' }) in the list for llama.cpp. The list follows your downloads by itself. Nothing is moved or copied." } else { 'The app makes a list of your models, so that llama.cpp finds them. Nothing is moved or copied.' }
    $ui.LlExe.Text = Get-LlamaText $v; $ui.LlExe.SetResourceReference([System.Windows.Controls.TextBlock]::ForegroundProperty, $(if ($v.looked -and -not $v.gpu) { 'Warn' } else { 'Muted' }))
    $ui.LlStart.Content = if ($v.on) { 'Open the chat page' } else { 'Start llama.cpp' }
    $ui.LlStop.Visibility = if ($v.on) { 'Visible' } else { 'Collapsed' }
    $ui.LlGet.Content = if (-not $v.exe) { 'Get llama.cpp' } elseif ($v.gpu) { 'Get the newest version' } else { 'Get the graphics card version' }
    foreach ($k in 'LlList', 'LlStart', 'LlStop', 'LlGet') { $ui[$k].IsEnabled = -not $busy }
    $ui.LlCommand.Text = "--models-preset `"$($v.list)`""
    $ui.LlBody.Children.Clear()
    foreach ($r in $v.rows) { $t = New-ArcText $r.name 'Fg' 4; $t.FontWeight = 'SemiBold'; $t.Margin = [System.Windows.Thickness]::new(0, 6, 0, 0); $null = $ui.LlBody.Children.Add($t); $null = $ui.LlBody.Children.Add((New-ArcText ((@($LlamaUse["$($r.use)"], $(if ($r.sees) { 'reads pictures' }), (Format-Size ([long]$r.size))) | Where-Object { $_ }) -join ', ') 'Muted')) }
    if (-not $n) { $null = $ui.LlBody.Children.Add((New-ArcText $(if ($busy) { 'Looking through your downloads...' } else { 'No finished GGUF model yet.' }) 'Muted' 8)) }
    foreach ($g in @($v.left | Group-Object { $_.why })) { $t = New-ArcText "$($g.Count) not in the list: $($g.Name)" 'Fg' 12; $t.FontWeight = 'SemiBold'; $null = $ui.LlBody.Children.Add($t); $null = $ui.LlBody.Children.Add((New-ArcText (@($g.Group | ForEach-Object { $_.name }) -join ', ') 'Muted')) }
    if ($busy) { $ui.LlStatus.Text = $v.state.busy } elseif ($ui.LlStatus.Text -like '*...') { $ui.LlStatus.Text = '' }
    $script:LlamaWas = $v.state.busy
}
function Show-Llama {
    if (-not $script:LlamaWin) {
        $w = [System.Windows.Markup.XamlReader]::Parse($LlamaXaml); $script:LlamaWin = $w
        $w.Resources.MergedDictionaries.Add($script:Window.Resources)
        $w.SetResourceReference([System.Windows.Controls.Control]::BackgroundProperty, 'Panel'); $w.SetResourceReference([System.Windows.Controls.Control]::ForegroundProperty, 'Fg')
        $w.Owner = $script:Window
        foreach ($n in 'LlHead', 'LlExe', 'LlList', 'LlStart', 'LlStop', 'LlGet', 'LlStatus', 'LlClose', 'LlCommand', 'LlOwn', 'LlBody') { $script:LlamaUI[$n] = $w.FindName($n) }
        $w.Add_Closing({ param($from, $e) if (-not $script:Leaving) { $e.Cancel = $true; $script:LlamaWin.Hide() } })
        $script:LlamaUI.LlClose.Add_Click({ $script:LlamaWin.Hide() })
        foreach ($p in @('LlList', 'update'), @('LlStart', 'start'), @('LlStop', 'stop'), @('LlGet', 'get')) { $script:LlamaUI[$p[0]].Tag = $p[1]; $script:LlamaUI[$p[0]].Add_Click({ try { $null = Request-Llama "$($this.Tag)"; Update-LlamaWin } catch { $script:LlamaUI.LlStatus.Text = $_.Exception.Message } }) }
    }
    $script:LlamaUI.LlStatus.Text = ''; $script:LlamaShown = $script:LlamaNo
    Update-LlamaWin
    $script:LlamaWin.Show(); $null = $script:LlamaWin.Activate()
}
# Once a second: what came out of it
function Update-LlamaNews {
    $new = $script:LlamaShown -ne $script:LlamaNo; $script:LlamaShown = $script:LlamaNo
    if ($script:LlamaWin -and $script:LlamaWin.IsVisible) {
        if ($new -or $script:LlamaWas -ne (Get-LlamaState).busy) { Update-LlamaWin; if ($new) { $script:LlamaUI.LlStatus.Text = $script:LlamaNote } }
    }
    elseif ($new) { $script:UI.StatusText.Text = $script:LlamaNote }
}
