
# ------------------------------------------------------------ order of the queue, and several downloads at a time ------------------------------------------------------------

# What runs or finishes always comes first. Only what waits has an order, so moving never disturbs a running download.
# Puts them before the waiting item $Before, or at the end when that is empty. They keep their own order. Returns how many moved.
function Move-QueueItem([string[]]$Names, [string]$Before) {
    $set = [System.Collections.Generic.HashSet[string]]::new([string[]]@($Names))
    $top = @($script:Items | Where-Object { $script:Slots.ContainsKey($_.Name) }); $rest = @($script:Items | Where-Object { -not $script:Slots.ContainsKey($_.Name) })
    $move = @($rest | Where-Object { $set.Contains($_.Name) }); $keep = @($rest | Where-Object { -not $set.Contains($_.Name) })
    if (-not $move.Count) { return 0 }
    $at = $keep.Count
    if ($Before) {
        $at = -1
        for ($i = 0; $i -lt $keep.Count; $i++) { if ($keep[$i].Name -eq $Before) { $at = $i; break } }
        if ($at -lt 0) { if ($script:Slots.ContainsKey($Before)) { $at = 0 } else { throw 'The queue changed meanwhile. Please move it again.' } }    # that one has just started
    }
    $script:Items.Clear()
    foreach ($i in $top) { $script:Items.Add($i) }
    for ($i = 0; $i -lt $at; $i++) { $script:Items.Add($keep[$i]) }
    foreach ($i in $move) { $script:Items.Add($i) }
    for ($i = $at; $i -lt $keep.Count; $i++) { $script:Items.Add($keep[$i]) }
    $move.Count
}
function Move-ToFront([string[]]$Names) {
    $first = @($script:Items | Where-Object { -not $script:Slots.ContainsKey($_.Name) -and $_.Name -notin $Names } | Select-Object -First 1)
    Move-QueueItem $Names $(if ($first.Count) { $first[0].Name } else { '' })
}

# Pause, continue, remove or move everything that is ticked in the download manager. The queue is saved once, at the end.
function Invoke-QueueGroup([string]$Do, [string[]]$Names, [string]$Before) {
    if ($Do -notin 'pause', 'play', 'remove', 'top', 'move') { throw 'That cannot be done with several downloads.' }
    $list = @($Names | Where-Object { $_ -and (Get-QueueItem $_) } | Select-Object -Unique)
    if (-not $list.Count) { throw 'Those are not in the queue any more.' }
    $n = $list.Count
    if ($Do -eq 'top') { $n = Move-ToFront $list } elseif ($Do -eq 'move') { $n = Move-QueueItem $list $Before }
    else { foreach ($name in $list) { Invoke-QueueAction $Do $name -Group } }
    Save-Queue
    Set-Reopen $script:Going
    switch ($Do) {
        'pause' { "$n paused." }
        'play' { "$n will continue, in the order of the queue." }
        'remove' { "$n removed from the queue. What was fetched stays on the drive." }
        default { if ($n) { "$n moved." } else { 'Those are running already, so there is nothing to move.' } }
    }
}
