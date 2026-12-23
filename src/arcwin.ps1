# ---- the same panel in the window. The controls are made from $OptionSpec.
$ArchiveXaml = @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="Archive tools" Width="980" Height="780" MinWidth="620" MinHeight="460"
        ShowInTaskbar="False" WindowStartupLocation="CenterOwner" FontFamily="Segoe UI" FontSize="13">
  <DockPanel Margin="16">
    <WrapPanel x:Name="ArcTabs" DockPanel.Dock="Top" Margin="0,0,0,10"/>
    <TextBlock x:Name="ArcStatus" DockPanel.Dock="Bottom" TextWrapping="Wrap" FontWeight="SemiBold" Margin="0,10,0,0" MinHeight="20"/>
    <ScrollViewer x:Name="ArcScroll" VerticalScrollBarVisibility="Auto" HorizontalScrollBarVisibility="Disabled">
      <StackPanel x:Name="ArcBody" Margin="0,0,10,0"/>
    </ScrollViewer>
  </DockPanel>
</Window>
'@
$script:Arc = $null
$script:ArcAt = 'setups'
function Show-Archive {
    if (-not $script:Arc) {
        $w = [System.Windows.Markup.XamlReader]::Parse($ArchiveXaml)
        $script:Arc = $w
        $w.Resources.MergedDictionaries.Add($script:Window.Resources)
        $w.SetResourceReference([System.Windows.Controls.Control]::BackgroundProperty, 'Panel')
        $w.SetResourceReference([System.Windows.Controls.Control]::ForegroundProperty, 'Fg')
        $w.Owner = $script:Window
        $script:ArcUI = @{}
        foreach ($n in 'ArcTabs', 'ArcBody', 'ArcStatus', 'ArcScroll') { $script:ArcUI[$n] = $w.FindName($n) }
        $w.Add_Closing({ param($from, $e) if (-not $script:Leaving) { $e.Cancel = $true; $script:Arc.Hide() } })
        $w.Add_PreviewKeyDown({ param($from, $e) if ($e.Key -eq 'Escape') { $script:Arc.Hide(); $e.Handled = $true } })
        foreach ($t in @(@{ id = 'setups'; title = 'Ready-made setups' }) + $OptionSpec) {
            $b = [System.Windows.Controls.RadioButton]::new()
            $b.Style = $script:Window.FindResource('Pill'); $b.GroupName = 'arc'; $b.Content = $t.title; $b.Tag = $t.id; $b.IsChecked = $t.id -eq $script:ArcAt
            $b.Add_Checked({ $script:ArcAt = "$($this.Tag)"; $script:ArcUI.ArcStatus.Text = ''; Update-Archive; $script:ArcUI.ArcScroll.ScrollToTop() })
            $null = $script:ArcUI.ArcTabs.Children.Add($b)
        }
    }
    Update-Archive
    $script:Arc.Show()
    $null = $script:Arc.Activate()
}
function New-ArcText([string]$Text, [string]$Color = 'Fg', [double]$Top = 0) {
    $t = [System.Windows.Controls.TextBlock]::new()
    $t.Text = $Text; $t.TextWrapping = 'Wrap'; $t.Margin = [System.Windows.Thickness]::new(0, $Top, 0, 4)
    $t.SetResourceReference([System.Windows.Controls.TextBlock]::ForegroundProperty, $Color)
    $t
}
function Update-Archive {
    $body = $script:ArcUI.ArcBody
    $script:ArcFilling = $true
    try {
        $body.Children.Clear()
        if ($script:ArcAt -eq 'setups') {
            $null = $body.Children.Add((New-ArcText 'Pick what comes closest. It fills in the settings under the other headings, and you can change each of them afterwards. Your alert settings stay as they are.' 'Muted'))
            foreach ($s in $Scenarios) {
                $b = [System.Windows.Controls.Button]::new()
                $inside = [System.Windows.Controls.StackPanel]::new()
                $head = New-ArcText "$($s.title)$(if ($script:Scenario -eq $s.id) { '  (chosen)' })"; $head.FontWeight = 'SemiBold'
                $null = $inside.Children.Add($head); $null = $inside.Children.Add((New-ArcText $s.text 'Muted'))
                $b.Content = $inside; $b.Tag = $s.id; $b.HorizontalContentAlignment = 'Left'; $b.Margin = [System.Windows.Thickness]::new(0, 6, 0, 0)
                [System.Windows.Automation.AutomationProperties]::SetName($b, $s.title)
                $b.Add_Click({
                        $n = $Scenarios | Where-Object { $_.id -eq "$($this.Tag)" }
                        if ($n.set.autoMode -eq 'go' -and -not (Confirm-Message "$($n.title)`n`n$($n.text)`n`nDownloads then start without asking. Switch this on?")) { return }
                        Invoke-ArcButton 'scenario' $n.id @()
                    })
                $null = $body.Children.Add($b)
            }
            return
        }
        $s = $OptionSpec | Where-Object { $_.id -eq $script:ArcAt }
        $null = $body.Children.Add((New-ArcText $s.text 'Muted'))
        foreach ($o in $s.items) {
            if ($o.t -eq 'bool') {
                $c = [System.Windows.Controls.CheckBox]::new()
                $c.Content = $o.label; $c.IsChecked = [bool](Get-Opt $o.k); $c.Tag = $o.k; $c.Margin = [System.Windows.Thickness]::new(0, 10, 0, 0)
                $c.SetResourceReference([System.Windows.Controls.Control]::ForegroundProperty, 'Fg')
                $c.Add_Click({ Save-ArcOption "$($this.Tag)" "$($this.IsChecked)" })
            }
            else {
                $null = $body.Children.Add((New-ArcText $o.label 'Fg' 10))
                if ($o.t -eq 'choice') {
                    $c = [System.Windows.Controls.ComboBox]::new()
                    foreach ($e in $o.of.GetEnumerator()) { $i = [System.Windows.Controls.ComboBoxItem]::new(); $i.Content = "$($e.Value)"; $i.Tag = "$($e.Key)"; $null = $c.Items.Add($i); if ("$($e.Key)" -eq "$(Get-Opt $o.k)") { $c.SelectedItem = $i } }
                    $c.Tag = $o.k
                    $c.Add_SelectionChanged({ if (-not $script:ArcFilling -and $this.SelectedItem) { Save-ArcOption "$($this.Tag)" "$($this.SelectedItem.Tag)" } })
                }
                else {
                    $c = [System.Windows.Controls.TextBox]::new()
                    $value = Get-Opt $o.k
                    $c.Text = if ($o.t -eq 'number') { ([double]$value).ToString([cultureinfo]::InvariantCulture) } else { "$value" }
                    $c.Tag = $o.k
                    $c.Add_LostKeyboardFocus({ if (-not $script:ArcFilling) { Save-ArcOption "$($this.Tag)" $this.Text } })
                }
                $c.MaxWidth = 520; $c.HorizontalAlignment = 'Left'; $c.MinWidth = 320
                [System.Windows.Automation.AutomationProperties]::SetName($c, $o.label)
            }
            $null = $body.Children.Add($c)
        }
        $row = [System.Windows.Controls.WrapPanel]::new(); $row.Margin = [System.Windows.Thickness]::new(0, 16, 0, 8)
        foreach ($a in $s.acts) {
            $b = [System.Windows.Controls.Button]::new()
            $b.Content = $a.label; $b.Tag = $a; $b.Margin = [System.Windows.Thickness]::new(0, 0, 8, 6); $b.Padding = [System.Windows.Thickness]::new(12, 5, 12, 5)
            if ($a.main) { $b.FontWeight = 'SemiBold' }
            $b.Add_Click({ Start-ArcAction $this.Tag })
            $null = $row.Children.Add($b)
        }
        $null = $body.Children.Add($row)
        $r = [System.Windows.Controls.TextBox]::new()
        $r.IsReadOnly = $true; $r.TextWrapping = 'Wrap'; $r.VerticalScrollBarVisibility = 'Auto'; $r.MaxHeight = 420; $r.Padding = [System.Windows.Thickness]::new(10); $r.VerticalContentAlignment = 'Top'
        $r.Text = @(Get-SectionReport $s.id) -join "`r`n"
        [System.Windows.Automation.AutomationProperties]::SetName($r, 'Result')
        $null = $body.Children.Add($r)
    }
    finally { $script:ArcFilling = $false }
}
function Save-ArcOption([string]$Key, [string]$Value) {
    if ("$(Get-Opt $Key)" -eq $Value) { return }
    if ($Key -eq 'autoMode' -and $Value -eq 'go' -and -not (Confirm-Message 'Downloads then start without asking, within the limits below. Switch this on?')) { Update-Archive; return }
    try { $null = Invoke-ArchiveAction 'opt' "$Key=$Value" @(); $script:ArcUI.ArcStatus.Text = 'Saved.' } catch { $script:ArcUI.ArcStatus.Text = $_.Exception.Message }
}
function Invoke-ArcButton([string]$Op, [string]$Value, [string[]]$Names) {
    try { $m = Invoke-ArchiveAction $Op $Value $Names; $script:ArcUI.ArcStatus.Text = if ($m) { $m } elseif ($script:Job) { 'Working...' } else { '' } }
    catch { $script:ArcUI.ArcStatus.Text = $_.Exception.Message }
    if ($Op -in 'placeadd', 'copyadd', 'placedrop', 'planqueue', 'autoqueue') { Update-Marks; Update-Manager }
    Update-Archive
}
function Start-ArcAction($Act) {
    $names = @(); $value = ''
    if ($Act.ticked) { $names = @(Get-CheckedModels | ForEach-Object { $_.Name }); if (-not $names.Count) { $script:ArcUI.ArcStatus.Text = 'Tick the downloads you want in the list first.'; return } }
    if ($Act.ask -and -not (Confirm-Message $Act.ask)) { return }
    if ($Act.folder) {
        Add-Type -AssemblyName System.Windows.Forms
        $picker = [System.Windows.Forms.FolderBrowserDialog]::new(); $picker.Description = $Act.label
        if ($picker.ShowDialog() -ne [System.Windows.Forms.DialogResult]::OK) { return }
        $value = $picker.SelectedPath
        if ([IO.Path]::GetPathRoot($value) -eq $value) { $value = Join-Path $value 'AI-Models' }    # not loose on the drive itself
    }
    if ($Act.input) { $value = Show-InputDialog $Act.input ([bool]$Act.secret); if (-not $value) { return } }
    if ($Act.op -eq 'plantick') {
        if (-not $script:Plan) { $script:ArcUI.ArcStatus.Text = 'Make a plan first.'; return }
        $want = @{}; foreach ($r in $script:Plan.rows) { $want[[int]$r.no] = $true }
        foreach ($card in $script:Cards) { if ($want[[int]$card.Tag]) { $card.IsChecked = $true } }
        $script:ArcUI.ArcStatus.Text = "$($want.Count) items are ticked. Close this to look through them."
        return
    }
    Invoke-ArcButton $Act.op $value $names
}

