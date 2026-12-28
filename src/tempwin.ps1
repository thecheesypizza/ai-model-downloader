# ---- temporary files in the window: the same screen as on the page
$TempXaml = @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="Temporary files" Width="760" Height="640" MinWidth="520" MinHeight="380"
        ShowInTaskbar="False" WindowStartupLocation="CenterOwner" FontFamily="Segoe UI" FontSize="13">
  <DockPanel Margin="18">
    <TextBlock x:Name="TempHead" DockPanel.Dock="Top" TextWrapping="Wrap" Margin="0,0,0,8"/>
    <WrapPanel x:Name="TempTools" DockPanel.Dock="Top" Margin="0,0,0,8"/>
    <WrapPanel DockPanel.Dock="Bottom" HorizontalAlignment="Right" Margin="0,12,0,0">
      <Button x:Name="TempClose" Content="Close" MinWidth="90" IsCancel="True" Margin="0,0,8,0"/>
      <Button x:Name="TempResume" Content="Continue selected" MinWidth="130" Margin="0,0,8,0"/>
      <Button x:Name="TempGo" Content="Delete selected" MinWidth="150" FontWeight="SemiBold"/>
    </WrapPanel>
    <TextBlock x:Name="TempStatus" DockPanel.Dock="Bottom" TextWrapping="Wrap" FontWeight="SemiBold" Margin="0,10,0,0" MinHeight="20" AutomationProperties.LiveSetting="Polite"/>
    <ScrollViewer VerticalScrollBarVisibility="Auto" HorizontalScrollBarVisibility="Disabled">
      <StackPanel x:Name="TempBody" Margin="0,0,10,0"/>
    </ScrollViewer>
  </DockPanel>
</Window>
'@
$ChoiceXaml = @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="AI Model Downloader" Width="520" SizeToContent="Height" ResizeMode="NoResize"
        ShowInTaskbar="False" WindowStartupLocation="CenterOwner" FontFamily="Segoe UI" FontSize="13">
  <StackPanel Margin="18">
    <TextBlock x:Name="ChoiceTitle" TextWrapping="Wrap" FontWeight="SemiBold" FontSize="16" Margin="0,0,0,8"/>
    <TextBlock x:Name="ChoiceText" TextWrapping="Wrap"/>
    <ScrollViewer MaxHeight="260" VerticalScrollBarVisibility="Auto"><TextBlock x:Name="ChoiceList" TextWrapping="Wrap" Margin="12,8,0,8"/></ScrollViewer>
    <TextBlock x:Name="ChoiceMore" TextWrapping="Wrap"/>
    <WrapPanel x:Name="ChoiceButtons" HorizontalAlignment="Right" Margin="0,14,0,0"/>
  </StackPanel>
</Window>
'@
$script:TempWin = $null; $script:TempUI = @{}; $script:TempData = $null
$script:TempAt = $null                 # the item you are looking into, or nothing for all items
$script:TempAsk = $false               # the question at the start
$script:TempPicked = [System.Collections.Generic.HashSet[string]]::new(); $script:TempTodo = @{}
$script:GoneOpen = $false
$script:TempShown = 0                  # the last outcome that was shown
$TempWords = @{ left = 'Not in your queue'; failed = 'Stopped after errors'; paused = 'Paused'; waiting = 'Waiting in the queue'; running = 'Downloading now'; moving = 'Complete, moving to its folder' }

# A question with buttons of its own: @('answer', 'text'), ... The first one is Escape. Returns the answer.
function Show-Choice([string]$Title, [string]$Text, [string[]]$List, [string]$More, $Buttons, $Owner = $script:Window) {
    $w = [System.Windows.Markup.XamlReader]::Parse($ChoiceXaml)
    $w.Resources.MergedDictionaries.Add($script:Window.Resources)
    $w.SetResourceReference([System.Windows.Controls.Control]::BackgroundProperty, 'Panel')
    $w.SetResourceReference([System.Windows.Controls.Control]::ForegroundProperty, 'Fg')
    $w.Owner = $Owner
    $w.FindName('ChoiceTitle').Text = $Title; $w.FindName('ChoiceText').Text = $Text; $w.FindName('ChoiceMore').Text = $More
    $w.FindName('ChoiceList').Text = (@($List) | Select-Object -First 200) -join "`n"
    if (-not $List) { $w.FindName('ChoiceList').Visibility = 'Collapsed' }
    $script:ChoiceSaid = "$($Buttons[0][0])"; $first = $true
    foreach ($x in $Buttons) {
        $b = [System.Windows.Controls.Button]::new(); $b.Content = $x[1]; $b.Tag = $x[0]; $b.MinWidth = 90; $b.Margin = [System.Windows.Thickness]::new(8, 0, 0, 0); $b.IsCancel = $first; $first = $false
        $b.Add_Click({ $script:ChoiceSaid = "$($this.Tag)"; [System.Windows.Window]::GetWindow($this).DialogResult = $true })
        $null = $w.FindName('ChoiceButtons').Children.Add($b)
    }
    $null = $w.ShowDialog()
    $script:ChoiceSaid
}
# Remove in the download manager: what was fetched can go as well.
function Invoke-Remove([string[]]$Names, [bool]$Group) {
    $has = @(Get-QueueView | Where-Object { $_.Tmp -and $Names -contains $_.Name })
    if ($has.Count) {
        $owner = if ($script:Manager -and $script:Manager.IsVisible) { $script:Manager } else { $script:Window }
        $said = Show-Choice $(if ($Names.Count -gt 1) { "Remove $($Names.Count) downloads" } else { 'Remove this download' }) $(if ($has.Count -eq $Names.Count) { 'Should the temporary files be deleted too?' } else { "$($has.Count) of them $(if ($has.Count -eq 1) { 'has' } else { 'have' }) temporary files. Should those be deleted too?" }) @($has | ForEach-Object { "$($_.Name)$(if ($_.Done -gt 0) { ", $(Format-Size $_.Done) fetched" })" }) 'Deleted files cannot be brought back. If you keep them, you can continue later from where it stopped.' @(@('', 'Cancel'), @('only', 'Remove, keep the files'), @('files', 'Remove and delete files')) $owner
        if (-not $said) { return }
        if ($said -eq 'files') { Add-Log (Remove-WithFiles $Names); return }
    }
    if ($Group) { Add-Log (Invoke-QueueGroup 'remove' $Names '') } else { Invoke-QueueAction 'remove' $Names[0] }
}
# Taken off the queue because the files were deleted outside the app
function Show-TempGone {
    $names = @($script:TempGone | ForEach-Object { $_.Name }); $n = $names.Count
    if (-not $n) { return }
    $said = Show-Choice 'Removed from the download manager' "The temporary files of $(if ($n -eq 1) { 'this download' } else { "these $n downloads" }) were deleted outside the app, so $(if ($n -eq 1) { 'it was' } else { 'they were' }) taken out of the queue." $names 'Put back starts from the beginning.' @(@('ok', 'OK'), @('back', $(if ($n -eq 1) { 'Put it back' } else { 'Put them back' })))
    $t = Close-TempGone ($said -eq 'back'); if ($t) { Add-Log $t }
    Update-Marks; Update-Manager
}

function Get-TempKey($I) { "$($I.temp)|$($I.leaf)" }
function New-TempTool([string]$Text, [scriptblock]$Do, $With = $null) {
    $b = [System.Windows.Controls.Button]::new(); $b.Content = $Text -replace '_', '__'; $b.Tag = @{ Do = $Do; With = $With }; $b.Margin = [System.Windows.Thickness]::new(0, 0, 8, 4)
    $b.Add_Click({ $t = $this.Tag; try { & $t.Do $t.With } catch { $script:TempUI.TempStatus.Text = $_.Exception.Message } })
    $null = $script:TempUI.TempTools.Children.Add($b)
}
# One line: a box to tick (or a choice at the start), the name, the size, and what is known about it
function Add-TempRow([string]$Key, [string]$Name, [string]$Size, [string]$Facts, [string]$Color, [bool]$Can, $Open, $Choices) {
    $row = [System.Windows.Controls.DockPanel]::new(); $row.Margin = [System.Windows.Thickness]::new(0, 0, 0, 12)
    $gap = [System.Windows.Thickness]::new(0, 2, 10, 0)
    if ($Choices) {
        $c = [System.Windows.Controls.ComboBox]::new(); $c.Tag = $Key; $c.MinWidth = 190; $c.VerticalAlignment = 'Center'
        foreach ($x in $Choices) { $i = [System.Windows.Controls.ComboBoxItem]::new(); $i.Content = $x[1]; $i.Tag = $x[0]; $null = $c.Items.Add($i); if ($x[0] -eq "$($script:TempTodo[$Key])") { $c.SelectedItem = $i } }
        [System.Windows.Automation.AutomationProperties]::SetName($c, "What to do with $Name")
        $c.Add_SelectionChanged({ $script:TempTodo["$($this.Tag)"] = "$($this.SelectedItem.Tag)"; Update-TempButtons })
        [System.Windows.Controls.DockPanel]::SetDock($c, 'Right'); $null = $row.Children.Add($c)
    }
    else {
        $s = New-ArcText $Size 'Fg' 2; $s.TextWrapping = 'NoWrap'; $s.Margin = [System.Windows.Thickness]::new(10, 2, 0, 0); [System.Windows.Controls.DockPanel]::SetDock($s, 'Right'); $null = $row.Children.Add($s)
        $t = [System.Windows.Controls.CheckBox]::new(); $t.Tag = $Key; $t.IsEnabled = $Can; $t.IsChecked = $script:TempPicked.Contains($Key); $t.Margin = $gap; $t.VerticalAlignment = 'Top'
        [System.Windows.Automation.AutomationProperties]::SetName($t, "Select $Name")
        $t.Add_Click({ if ($this.IsChecked) { $null = $script:TempPicked.Add("$($this.Tag)") } else { $null = $script:TempPicked.Remove("$($this.Tag)") }; Update-TempButtons })
        [System.Windows.Controls.DockPanel]::SetDock($t, 'Left'); $null = $row.Children.Add($t)
    }
    $text = [System.Windows.Controls.StackPanel]::new()
    $n = New-ArcText $Name 'Fg'; $n.FontWeight = 'SemiBold'; $n.Margin = [System.Windows.Thickness]::new(0)
    if ($Open) {
        $n.TextDecorations = [System.Windows.TextDecorations]::Underline
        $b = [System.Windows.Controls.Button]::new(); $b.Style = $script:Window.FindResource('CategoryHeader'); $b.FontFamily = [System.Windows.Media.FontFamily]::new('Segoe UI'); $b.FontSize = 13; $b.Margin = [System.Windows.Thickness]::new(0); $b.Content = $n; $b.Tag = $Open
        [System.Windows.Automation.AutomationProperties]::SetName($b, "Show the files of $Name")
        $b.Add_Click({ Open-TempItem $this.Tag })
        $null = $text.Children.Add($b)
    }
    else { $null = $text.Children.Add($n) }
    if ($Facts) { $f = New-ArcText $Facts $(if ($Color) { $Color } else { 'Muted' }); $f.FontSize = 12; $null = $text.Children.Add($f) }
    $null = $row.Children.Add($text)
    $null = $script:TempUI.TempBody.Children.Add($row)
}
function Get-TempShown { @($script:TempData.items | Where-Object { -not $script:TempAsk -or ($_.state -eq 'left' -and -not $_.kept) }) }
function Update-TempButtons {
    $ui = $script:TempUI
    if ($script:TempAsk) {
        $n = @(Get-TempShown | Where-Object { $script:TempTodo[(Get-TempKey $_)] }).Count
        $ui.TempClose.Content = 'Decide later'; $ui.TempResume.Visibility = 'Collapsed'; $ui.TempGo.Content = if ($n) { "Do this for $n" } else { 'Do this' }; $ui.TempGo.IsEnabled = [bool]$n
        return
    }
    $key = { param($i) if ($script:TempAt) { $i.sub } else { Get-TempKey $i } }
    $pick = @($script:TempData.items | Where-Object { $script:TempPicked.Contains((& $key $_)) }); $can = @($pick | Where-Object { $_.can })
    $ui.TempClose.Content = 'Close'
    $ui.TempResume.Visibility = if ($can.Count) { 'Visible' } else { 'Collapsed' }; $ui.TempResume.Content = "Continue $($can.Count)"
    $ui.TempGo.Content = if ($pick.Count) { "Delete $($pick.Count), $(Format-Size ([long]($pick | ForEach-Object { $_.size } | Measure-Object -Sum).Sum))" } else { 'Delete selected' }; $ui.TempGo.IsEnabled = [bool]$pick.Count
}
function Update-TempWin {
    $ui = $script:TempUI; $at = $script:TempAt
    $script:TempData = if ($at) { Get-TempFolder $at.temp $at.leaf $at.sub } else { Get-TempView }
    $d = $script:TempData
    $ui.TempBody.Children.Clear(); $ui.TempTools.Children.Clear()
    $script:TempWin.Title = if ($script:TempAsk) { 'Found in your temporary folder' } else { 'Temporary files' }
    if ($at) {
        $parts = @($d.sub -split '/' | Where-Object { $_ }); $busy = $at.state -in 'running', 'moving'
        $ui.TempHead.Text = "$($at.name)$(if ($parts.Count) { " \ $($parts -join ' \ ')" })"
        New-TempTool 'All items' { Open-TempItem $null }
        if ($parts.Count) { New-TempTool 'Up one folder' { param($up) Open-TempItem $up } @{ temp = $at.temp; leaf = $at.leaf; name = $at.name; state = $at.state; ours = $at.ours; sub = (@($parts | Select-Object -SkipLast 1) -join '/') } }
        if ($busy) { $ui.TempStatus.Text = 'Pause this download first if you want to delete files in it.' }
        foreach ($i in $d.items) {
            $open = if ($i.dir -and -not $i.link) { @{ temp = $at.temp; leaf = $at.leaf; name = $at.name; state = $at.state; ours = $at.ours; sub = $i.sub } }
            $facts = @($(if ($open) { "Folder, $($i.files) file$(if ($i.files -ne 1) { 's' })" }), $i.note, $i.at) | Where-Object { $_ }
            Add-TempRow $i.sub $i.name $(if ($i.link) { 'Link' } else { "$(if ($i.more) { 'over ' })$(Format-Size $i.size)" }) ($facts -join ', ') '' (-not $i.fixed -and -not $busy) $open $null
        }
        if ($d.count -gt $d.items.Count) { $null = $ui.TempBody.Children.Add((New-ArcText "$($d.count - $d.items.Count) more are not shown." 'Muted')) }
        if (-not $d.items.Count) { $null = $ui.TempBody.Children.Add((New-ArcText 'This folder is empty.' 'Muted')) }
        Update-TempButtons; return
    }
    $list = @(Get-TempShown); $where = @($d.folders | ForEach-Object { $_.path }) -join ' and '
    $ui.TempHead.Text = if ($d.lost) { "$($d.path) is not connected right now, so nothing in it can be shown. Your queue stays as it is." }
    elseif (-not @($d.folders).Count) { 'You keep unfinished downloads in the same folder as the finished ones, so there is no temporary folder to look through. Choose one with Change Folder.' }
    elseif ($script:TempAsk) { "$(if ($list.Count -eq 1) { 'This is' } else { 'These are' }) in $where, but not in your download queue. What should happen?" }
    elseif ($list.Count) { "$($list.Count) item$(if ($list.Count -ne 1) { 's' }) in $where, $(Format-Size ([long]($list | ForEach-Object { $_.size } | Measure-Object -Sum).Sum)). Press a name to see its files." }
    else { "$where is empty." }
    if ($list.Count -gt 1) {
        if ($script:TempAsk) {
            $all = { param($v) foreach ($i in Get-TempShown) { if ($v -ne 'resume' -or $i.can) { $script:TempTodo[(Get-TempKey $i)] = $v } }; Update-TempWin }
            if (@($list | Where-Object { $_.can }).Count) { New-TempTool 'Continue all' $all 'resume' }
            New-TempTool 'Delete all' $all 'delete'; New-TempTool 'Keep all' $all 'keep'
        }
        else {
            $all = { param($v) $script:TempPicked.Clear(); foreach ($i in $script:TempData.items) { if ($i.state -ne 'moving' -and ($v -eq 'all' -or $v -eq $i.state)) { $null = $script:TempPicked.Add((Get-TempKey $i)) } }; Update-TempWin }
            New-TempTool 'Select all' $all 'all'; New-TempTool 'None' $all 'none'
            if (@($list | Where-Object { $_.state -eq 'left' }).Count) { New-TempTool 'Not in the queue' $all 'left' }
        }
    }
    foreach ($i in $list) {
        $facts = @($(if (-not $script:TempAsk) { if ($i.kept) { 'Kept, not in your queue' } else { $TempWords[$i.state] } }), $(if (-not $i.ours) { 'not made by this app' } elseif ($i.whole) { 'complete, not moved yet' } elseif ($i.total -gt 0) { "$(Format-Size $i.have) of $(Format-Size $i.total) fetched" }), $(if ($i.dir) { "$($i.files)$(if ($i.more) { ' or more' }) file$(if ($i.files -ne 1) { 's' })" }), "last change $(if ($i.days -lt 1) { 'today' } elseif ($i.days -eq 1) { 'yesterday' } else { "$($i.days) days ago" })") | Where-Object { $_ }
        $size = if ($i.link) { 'Link' } else { "$(if ($i.more) { 'over ' })$(Format-Size $i.size)" }
        $open = if ($i.dir) { @{ temp = $i.temp; leaf = $i.leaf; name = $i.name; state = $i.state; ours = $i.ours; sub = '' } }
        $choices = if ($script:TempAsk) { , @('', 'Decide later'); if ($i.can) { , @('resume', $(if ($i.whole) { 'Finish it' } else { 'Continue download' })) }; , @('delete', 'Delete'); , @('keep', 'Keep, do not ask again') }
        Add-TempRow (Get-TempKey $i) $(if ($script:TempAsk) { "$($i.name), $size" } else { $i.name }) $size ($facts -join ', ') $(if ($i.state -eq 'failed') { 'Bad' } elseif ($i.state -eq 'left' -and -not $script:TempAsk) { 'Warn' } else { 'Muted' }) ($i.state -ne 'moving') $(if (-not $script:TempAsk) { $open }) $choices
    }
    if (-not $list.Count -and @($d.busy).Count) { $null = $ui.TempBody.Children.Add((New-ArcText 'Deleting. This can take a moment.' 'Muted')) }
    Update-TempButtons
}
function Open-TempItem($At) { $script:TempAt = $At; $script:TempPicked.Clear(); $script:TempUI.TempStatus.Text = ''; try { Update-TempWin } catch { $script:TempAt = $null; $script:TempUI.TempStatus.Text = $_.Exception.Message; Update-TempWin } }
function Confirm-TempDelete($List, [string]$More) {
    $sum = [long]($List | ForEach-Object { $_.size } | Measure-Object -Sum).Sum
    (Show-Choice "Delete $(if ($List.Count -eq 1) { 'this' } else { "$($List.Count) items" }) for good?" "$(Format-Size $sum) will be deleted. This cannot be undone." @($List | ForEach-Object { "$($_.name), $(Format-Size $_.size)" }) $More @(@('', 'Cancel'), @('yes', 'Delete for good')) $script:TempWin) -eq 'yes'
}
function Invoke-TempButton([string]$What) {
    $ui = $script:TempUI; $names = { param($l) @{ items = @($l | ForEach-Object { @{ temp = $_.temp; name = $_.leaf } }) } }
    try {
        if ($script:TempAsk) {
            $list = @(Get-TempShown); $by = @{}; foreach ($k in 'keep', 'resume', 'delete') { $by[$k] = @($list | Where-Object { $script:TempTodo[(Get-TempKey $_)] -eq $k }) }
            if ($by.delete.Count -and -not (Confirm-TempDelete $by.delete '')) { return }
            $said = @(foreach ($k in 'keep', 'resume', 'delete') { if ($by[$k].Count) { Invoke-TempAction $k (& $names $by[$k]) } })
            foreach ($t in $said) { Add-Log $t }; $script:TempTodo.Clear(); Update-Marks; Update-Manager; Update-TempWin; $ui.TempStatus.Text = $said -join ' '
            if (-not @(Get-TempShown).Count) { $script:TempWin.Hide() }
            return
        }
        if ($script:TempAt) {
            $at = $script:TempAt; $pick = @($script:TempData.items | Where-Object { $script:TempPicked.Contains("$($_.sub)") }); if (-not $pick.Count) { return }
            if (-not (Confirm-TempDelete $pick $(if ($at.ours -and $at.state -ne 'left') { "$($at.name) stays in your queue and fetches these again. To get rid of the whole download, go back to All items and delete it there." }))) { return }
            $t = Remove-TempFiles $at.temp $at.leaf @($pick | ForEach-Object { $_.sub }); $script:TempPicked.Clear(); Update-Marks; Update-Manager; Update-TempWin; $ui.TempStatus.Text = $t; return
        }
        $pick = @($script:TempData.items | Where-Object { $script:TempPicked.Contains((Get-TempKey $_)) }); if ($What -eq 'resume') { $pick = @($pick | Where-Object { $_.can }) }
        if (-not $pick.Count) { return }
        $q = @($pick | Where-Object { $_.state -ne 'left' }).Count
        if ($What -eq 'delete' -and -not (Confirm-TempDelete $pick $(if ($q) { "$(if ($pick.Count -eq 1) { 'It is' } elseif ($q -eq 1) { 'One of them is' } else { "$q of them are" }) in your queue and will be removed from the download manager as well." }))) { return }
        $t = Invoke-TempAction $What (& $names $pick); $script:TempPicked.Clear(); Update-Marks; Update-Manager; Update-TempWin; $ui.TempStatus.Text = $t
    }
    catch { $ui.TempStatus.Text = $_.Exception.Message }
}
function Show-Temp([switch]$Ask) {
    if (-not $script:TempWin) {
        $w = [System.Windows.Markup.XamlReader]::Parse($TempXaml)
        $script:TempWin = $w
        $w.Resources.MergedDictionaries.Add($script:Window.Resources)
        $w.SetResourceReference([System.Windows.Controls.Control]::BackgroundProperty, 'Panel')
        $w.SetResourceReference([System.Windows.Controls.Control]::ForegroundProperty, 'Fg')
        $w.Owner = $script:Window
        foreach ($n in 'TempHead', 'TempTools', 'TempClose', 'TempResume', 'TempGo', 'TempStatus', 'TempBody') { $script:TempUI[$n] = $w.FindName($n) }
        $w.Add_Closing({ param($from, $e) if (-not $script:Leaving) { $e.Cancel = $true; $script:TempWin.Hide() } })
        $w.Add_IsVisibleChanged({ if (-not $script:TempWin.IsVisible -and $script:TempAsk) { $script:TempAsk = $false; $script:TempDue = $false } })
        $script:TempUI.TempClose.Add_Click({ $script:TempWin.Hide() })
        $script:TempUI.TempResume.Add_Click({ Invoke-TempButton 'resume' })
        $script:TempUI.TempGo.Add_Click({ Invoke-TempButton 'delete' })
    }
    $script:TempAsk = [bool]$Ask; $script:TempAt = $null; $script:TempPicked.Clear(); $script:TempTodo.Clear(); $script:TempUI.TempStatus.Text = ''; $script:TempShown = $script:TempNo
    Update-TempWin
    $script:TempWin.Show(); $null = $script:TempWin.Activate()
}
# Once a second: the outcome of a deletion, and downloads whose files disappeared
function Update-TempNews {
    if ($script:TempShown -ne $script:TempNo) {
        $script:TempShown = $script:TempNo
        if ($script:TempWin -and $script:TempWin.IsVisible) { try { Update-TempWin } catch { $script:TempAt = $null; Update-TempWin }; $script:TempUI.TempStatus.Text = $script:TempNote }
        else { $script:UI.StatusText.Text = $script:TempNote }
    }
    if ($script:TempAsk -and -not $script:TempDue -and $script:TempWin -and $script:TempWin.IsVisible) { $script:TempWin.Hide() }    # answered on the phone
    # Shown after this round of the clock, so the downloads go on behind it.
    if ($script:TempGone.Count -and -not $script:GoneOpen) { $script:GoneOpen = $true; $null = $script:Window.Dispatcher.BeginInvoke([Action] { try { Show-TempGone } catch { Add-Log "WARNING: $($_.Exception.Message)" } finally { $script:GoneOpen = $false } }) }
}
