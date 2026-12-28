# ---- the description in the window: a second box beside the one with the facts
$script:TipLive = $null
# Made when the box opens, not for all cards beforehand, so the list appears sooner.
$script:TipOpen = [scriptblock] { param($from) try { Open-CardTip $from } catch { $from.ToolTip = Get-CardTip $ByNo[[int]$from.Tag] } }
function Set-CardTip($Card) {
    if ($Card.ToolTip) { return }
    $Card.ToolTip = $ByNo[[int]$Card.Tag].Name    # only a stand-in; without any text the box would not open
    $Card.Add_ToolTipOpening($script:TipOpen)
}
function New-TipBox([double]$Width) {
    $b = [System.Windows.Controls.Border]::new(); $b.Width = $Width; $b.Padding = [System.Windows.Thickness]::new(12, 10, 12, 8); $b.CornerRadius = [System.Windows.CornerRadius]::new(6)
    $b.BorderThickness = [System.Windows.Thickness]::new(1); $b.VerticalAlignment = 'Top'
    $b.SetResourceReference([System.Windows.Controls.Border]::BackgroundProperty, 'Panel'); $b.SetResourceReference([System.Windows.Controls.Border]::BorderBrushProperty, 'Accent')
    $b.Child = [System.Windows.Controls.StackPanel]::new()
    $b
}
function Open-CardTip($Card) {
    $m = $ByNo[[int]$Card.Tag]
    $tip = [System.Windows.Controls.ToolTip]::new(); $tip.Resources.MergedDictionaries.Add($script:Window.Resources)
    $tip.Background = [System.Windows.Media.Brushes]::Transparent; $tip.BorderThickness = [System.Windows.Thickness]::new(0); $tip.Padding = [System.Windows.Thickness]::new(0); $tip.HasDropShadow = $false
    $facts = New-TipBox 300; $what = New-TipBox 340; $what.Margin = [System.Windows.Thickness]::new(8, 0, 0, 0)
    $t = New-ArcText (Get-CardTip $m); $t.FontSize = 12; $null = $facts.Child.Children.Add($t)
    $both = [System.Windows.Controls.StackPanel]::new(); $both.Orientation = 'Horizontal'; $null = $both.Children.Add($facts); $null = $both.Children.Add($what)
    $tip.Content = $both
    $view = Get-AboutView $m; Add-AboutText $what.Child $view
    $script:TipLive = @{ Tip = $tip; Model = $m; Panel = $what.Child; Busy = $view.busy; Shown = $false }
    $Card.ToolTip = $tip
}
function Add-AboutText($Panel, $View) {
    $Panel.Children.Clear()
    $head = { param($s) $t = New-ArcText $s 'Heading' 6; $t.FontWeight = 'SemiBold'; $t.FontSize = 12; $t.Margin = [System.Windows.Thickness]::new(0, $(if ($Panel.Children.Count) { 6 } else { 0 }), 0, 2); $null = $Panel.Children.Add($t) }
    $line = { param($s, $c) $t = New-ArcText $s $c; $t.FontSize = 12; $t.Margin = [System.Windows.Thickness]::new(0, 0, 0, 3); $null = $Panel.Children.Add($t) }
    & $head 'What it is'; & $line $View.what 'Fg'
    if ($View.maker) { & $head "In the maker's words"; & $line $View.maker 'Muted' } elseif ($View.busy) { & $line "Fetching the maker's own summary..." 'Muted' }
    if ($View.version.Count) { & $head 'What the version means'; foreach ($v in $View.version) { & $line $v 'Fg' } }
    foreach ($s in $View.needs) {
        $got = @($s.items | Where-Object { $_.here }); $rest = @($s.items | Where-Object { -not $_.here })
        & $head (Get-NeedHead $s)
        foreach ($i in $(if ($s.one -and $got.Count) { $got } else { $got + $rest })) {
            $row = [System.Windows.Controls.StackPanel]::new(); $row.Orientation = 'Horizontal'; $row.Margin = [System.Windows.Thickness]::new(0, 0, 0, 3)
            $mark = New-ArcText $(if ($i.here) { "$([char]0x2713)" } else { '!' }) $(if ($i.here) { 'Good' } else { 'Warn' }); $mark.FontWeight = 'Bold'; $mark.Width = 16; $mark.FontSize = 13; $mark.Margin = [System.Windows.Thickness]::new(0)
            $name = New-ArcText "$($i.name), $(Get-NeedWord $i)" 'Fg'; $name.FontSize = 12; $name.Width = 295; $name.Margin = [System.Windows.Thickness]::new(0)
            $null = $row.Children.Add($mark); $null = $row.Children.Add($name); $null = $Panel.Children.Add($row)
        }
        if ($s.one -and $got.Count -and $rest.Count) { & $line "Also: $(@($rest | ForEach-Object { $_.name }) -join ', ')." 'Muted' }
    }
}
# The maker's words can arrive while the box is open.
function Update-OpenTip {
    $l = $script:TipLive; if (-not $l) { return }
    if ($l.Tip.IsOpen) { $l.Shown = $true } elseif ($l.Shown) { $script:TipLive = $null; return } else { return }
    if ($l.Busy) { $v = Get-AboutView $l.Model; Add-AboutText $l.Panel $v; $l.Busy = $v.busy }
}
