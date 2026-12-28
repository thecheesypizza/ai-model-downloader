
# ------------------------------------------------------------ window: right click anywhere ------------------------------------------------------------

$script:MenuFrom = $null    # what the mouse was on when the right button came up

# Gives a window one menu for every place that has no menu of its own. Text boxes keep their own: cut, copy, paste.
function Add-WindowMenu($Window, [scriptblock]$Fill) {
    $menu = [System.Windows.Controls.ContextMenu]::new()
    $menu.Tag = $Fill
    $menu.Add_Opened({ $this.Items.Clear(); foreach ($i in & $this.Tag) { $null = $this.Items.Add($i) }; $script:MenuFrom = $null })
    $null = $menu.Items.Add([System.Windows.Controls.MenuItem]::new())    # an empty menu would not open
    $Window.ContextMenu = $menu
    $Window.Add_PreviewMouseRightButtonUp({ param($from, $e) $script:MenuFrom = $e.OriginalSource })
}
function New-MenuItem([string]$Text, [scriptblock]$Do, $With = '', [bool]$On = $true) {
    $i = [System.Windows.Controls.MenuItem]::new()
    $i.Header = $Text -replace '_', '__'; $i.IsEnabled = $On; $i.Tag = @{ Do = $Do; With = $With }
    $i.Add_Click({ $t = $this.Tag; try { & $t.Do $t.With } catch { Show-Message $_.Exception.Message } })
    $i
}
# The card and the category that something in the window belongs to
function Find-MenuPlace($From) {
    $card = $null; $n = $From
    while ($n) {
        if (-not $card -and $n -is [System.Windows.Controls.Primitives.ToggleButton] -and "$($n.Tag)" -match '^\d+$' -and $ByNo[[int]$n.Tag]) { $card = $n }
        foreach ($g in $script:Groups) { if ([object]::ReferenceEquals($g.Box, $n)) { return @{ Card = $card; Group = $g.Name } } }
        $n = if ($n -is [System.Windows.Media.Visual]) { [System.Windows.Media.VisualTreeHelper]::GetParent($n) } else { $n.Parent }
    }
    @{ Card = $card; Group = $(if ($card) { $ByNo[[int]$card.Tag].Category } else { '' }) }
}

# Everything in the open categories (or in the sorted list), except what you have already
function Get-OpenCards { Update-Queued; foreach ($c in $script:Cards) { if ($c.IsVisible -and -not (Test-Owned $ByNo[[int]$c.Tag].Name)) { $c } } }
function Set-CardTicks($Cards, [bool]$On) {
    $script:Bulk = $true
    try { foreach ($c in $Cards) { $c.IsChecked = $On } } finally { $script:Bulk = $false }
    Update-Count
}
function Select-OpenCards {
    $open = @(Get-OpenCards)
    if (-not $open.Count) { Show-Message 'Open a category first. Select all ticks what is in the open ones, except what you have already.'; return }
    Set-CardTicks $open $true
}
# Asks, puts them in the queue and shows the download manager. True = done.
function Start-Chosen($Chosen) {
    $gb = 0.0
    foreach ($m in $Chosen) { if ($m.GB -ne '-') { $gb += [double]$m.GB } }
    $free = Get-FreeBytes $script:Root
    $text = "Download $(@($Chosen).Count) item(s), about $([math]::Round($gb, 1)) GB of models, to:`n$($script:Root)"
    if ($null -ne $free) {
        $text += "`n`nFree space: $(Format-Size $free)"
        if ($gb * 1e9 -gt $free) { $text += "`nThat is not enough for everything you ticked." }
    }
    if (-not (Confirm-Message $text)) { return $false }
    $null = Add-Downloads @($Chosen | ForEach-Object { $_.Name })
    foreach ($c in $script:Cards) { if ($c.IsChecked -and @($Chosen).No -contains [int]$c.Tag) { $c.IsChecked = $false } }
    Show-ManagerAfter
    $true
}
function Get-ListMenu {
    $at = Find-MenuPlace $script:MenuFrom
    if ($at.Card) {
        $m = $ByNo[[int]$at.Card.Tag]
        New-MenuItem "$(if ($at.Card.IsChecked) { 'Deselect' } else { 'Select' }) $($m.Name)" { param($c) $c.IsChecked = -not $c.IsChecked; Update-Count } $at.Card
        New-MenuItem 'Download just this one' { param($m) $null = Start-Chosen @($m) } $m
        New-MenuItem 'Show its details' { param($m) Show-Message "$(Get-CardTip $m)`n`n$(Get-AboutText (Get-AboutView $m))" } $m
        New-MenuItem 'Open its page' { param($m) Open-Page (Get-Link $m) } $m
    }
    if ($at.Group) {
        Update-Queued
        $todo = @((Get-GroupCards $at.Group).Todo); $on = [bool]@($todo | Where-Object { -not $_.IsChecked }).Count
        if ($todo.Count) { New-MenuItem "$(if ($on) { 'Select' } else { 'Deselect' }) all $($todo.Count) in $($at.Group)" { param($g) Set-GroupTicks $g } $at.Group }
    }
    if ($at.Card -or $at.Group) { [System.Windows.Controls.Separator]::new() }
    $n = @(Get-CheckedModels).Count
    New-MenuItem "Select all in the open categories ($(@(Get-OpenCards).Count))" { Select-OpenCards }
    New-MenuItem "Deselect all$(if ($n) { " ($n)" })" { Set-CardTicks $script:Cards $false } '' ([bool]$n)
    New-MenuItem "Download selected$(if ($n) { " ($n)" })" { $null = Start-Chosen @(Get-CheckedModels) } '' ([bool]$n)
}

# Download manager. Without a name: for what is ticked.
$GroupWords = [ordered]@{ pause = 'Pause selected'; play = 'Resume selected'; up = 'Move selected up'; down = 'Move selected down'; top = 'Move selected to the front'; end = 'Move selected to the back'; remove = 'Remove selected' }
function Get-ManagerMenu {
    $n = $script:Ticked.Count; $all = $script:Items.Count
    if ($n) {
        foreach ($k in $GroupWords.Keys) { New-MenuItem "$($GroupWords[$k]) ($n)" { param($k) Invoke-GroupButton $k } $k }
        [System.Windows.Controls.Separator]::new()
    }
    New-MenuItem "Select all ($all)" { Set-Ticked 'all' } '' ([bool]$all)
    New-MenuItem "Deselect all$(if ($n) { " ($n)" })" { Set-Ticked 'none' } '' ([bool]$n)
    [System.Windows.Controls.Separator]::new()
    New-MenuItem 'Temporary files...' { Show-Temp }
}
