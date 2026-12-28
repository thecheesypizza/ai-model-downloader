# ------------------------------------------------------------ the folder for unfinished downloads: look, delete, check ------------------------------------------------------------
# What is in the temporary folder is compared with the queue at every start. You can look inside, delete whole downloads or
# single files, and after every removal the lists are read again to make sure that nothing of it is left in them.
# Only what lies directly in a temporary folder can be touched. The page sends names, never a path.

$TempPath = Join-Path $HOME '.ai-model-downloader-temp.json'
$TempGoing = '_deleting-'           # a folder is renamed to this first, so it is out of every list at once, however long deleting takes
$TempSkip = [IO.EnumerationOptions]@{ RecurseSubdirectories = $true; IgnoreInaccessible = $true; AttributesToSkip = 'ReparsePoint' }    # links are never followed
$script:TempKnown = $null           # name -> its temporary folder, as last seen: tells a download whose files you deleted from one that never began
$script:TempIgnore = @()            # leftovers you said to keep without asking again
$script:TempDue = $false            # there are leftovers to ask about
$script:TempGone = [System.Collections.Generic.List[object]]::new()    # taken off the queue because their files were deleted outside the app; shown until you have seen it
$script:TempJobs = [System.Collections.Generic.List[object]]::new()    # deletions that wait for a download to stop, or for the drive
$script:TempWork = $null            # the one that empties folders in the background
$script:TempNote = ''; $script:TempNo = 0    # the outcome of the last deletion, and how many there were
$script:TempLook = [DateTime]::MinValue

function Read-TempRecord {
    if ($null -ne $script:TempKnown) { return }
    $script:TempKnown = @{}
    if (-not [IO.File]::Exists($TempPath)) { return }
    try {
        $d = [IO.File]::ReadAllText($TempPath) | ConvertFrom-Json -AsHashtable
        foreach ($n in @($d.known.Keys)) { $script:TempKnown["$n"] = "$($d.known[$n])" }
        $script:TempIgnore = @($d.ignore | Where-Object { $_ })
    }
    catch { Write-Verbose 'The note about temporary files is not readable.' }
}
function Save-TempRecord { try { Write-Safely $TempPath (@{ known = $script:TempKnown; ignore = @($script:TempIgnore) } | ConvertTo-Json -Depth 3 -Compress) } catch { $script:Shared.Log.Enqueue("WARNING: Could not note the temporary files: $($_.Exception.Message)") } }

# One thing in a temporary folder, from its folder and its name. Throws at everything that is not exactly that.
function Resolve-TempItem([string]$Temp, [string]$Name, [string]$Sub = '') {
    $root = @(Get-Temps | Where-Object { Test-Same $_ $Temp } | Select-Object -First 1)
    if (-not $root.Count) { throw 'That is not the folder for unfinished downloads any more. Open this again.' }
    if (-not $Name -or $Name -in '.', '..' -or $Name.IndexOfAny([char[]]'/\:') -ge 0 -or $Name.StartsWith($TempGoing) -or $Name -ne $Name.TrimEnd(' ', '.')) { throw 'That name cannot be used.' }
    $path = Join-Path $root[0] $Name
    if (-not (Test-Same (Split-Path -Parent ([IO.Path]::GetFullPath($path))) $root[0])) { throw 'That name cannot be used.' }
    foreach ($r in @(Get-Roots) + @($script:Places | ForEach-Object { $_.path })) { if ($r -and (Test-Within $r $path)) { throw 'Your finished downloads are in there, so it is not touched.' } }
    if (-not $Sub) { return $path }
    if ([IO.Path]::IsPathRooted($Sub) -or $Sub -match '(^|[/\\])\.{1,2}([/\\]|$)' -or $Sub.Contains(':')) { throw 'That name cannot be used.' }
    $full = [IO.Path]::GetFullPath((Join-Path $path $Sub))
    if ((Test-Same $full $path) -or -not (Test-Within $full $path)) { throw 'That name cannot be used.' }
    # A link on the way would lead somewhere else.
    for ($p = Split-Path -Parent $full; $p -and -not (Test-Same $p $root[0]); $p = Split-Path -Parent $p) { if ([IO.Directory]::Exists($p) -and ([IO.File]::GetAttributes($p) -band [IO.FileAttributes]::ReparsePoint)) { throw 'That is behind a link to another folder, so it is not touched.' } }
    $full
}
# Its size, number of files and newest change, without opening anything. After $Until it stops and says so.
function Measure-Tree([string]$Path, [DateTime]$Until = [DateTime]::MaxValue) {
    $sum = 0L; $n = 0; $new = [DateTime]::MinValue; $whole = $true
    try {
        foreach ($f in [IO.DirectoryInfo]::new($Path).EnumerateFiles('*', $TempSkip)) {
            $sum += $f.Length; $n++; if ($f.LastWriteTimeUtc -gt $new) { $new = $f.LastWriteTimeUtc }
            if ($n % 500 -eq 0 -and [DateTime]::UtcNow -gt $Until) { $whole = $false; break }
        }
    }
    catch { Write-Verbose "$Path`: $($_.Exception.Message)" }
    @{ Bytes = $sum; Files = $n; At = $new; Whole = $whole }
}
function Test-Holding([string]$Folder) { try { foreach ($f in [IO.Directory]::EnumerateFiles($Folder, '*', $TempSkip)) { if ([IO.Path]::GetFileName($f) -ne '_download.lock') { return $true } } } catch { Write-Verbose "Not there: $Folder" }; $false }

# Everything directly in the temporary folders, and what each has to do with the queue. Fast: only names and records.
function Get-TempItems {
    foreach ($t in Get-Temps) {
        try { $all = @([IO.DirectoryInfo]::new($t).EnumerateFileSystemInfos()) } catch { Write-Verbose "$t`: $($_.Exception.Message)"; continue }
        foreach ($e in $all) {
            if ($e.Name.StartsWith($TempGoing) -or $e.Name -like '_test-*') { continue }
            if ($e.Attributes -band [IO.FileAttributes]::System) { continue }
            $dir = $e -is [IO.DirectoryInfo]; $link = [bool]($e.Attributes -band [IO.FileAttributes]::ReparsePoint)
            $man = if ($dir -and -not $link) { Read-Manifest $e.FullName }
            $name = "$($man.name)"; $item = if ($name) { Get-QueueItem $name }
            $state = if ($name -and $script:Slots.ContainsKey($name)) { if ($script:Slots[$name].Shared.Moving) { 'moving' } else { 'running' } } elseif ($item) { if ($item.State -in 'paused', 'failed') { $item.State } else { 'waiting' } } else { 'left' }
            [pscustomobject]@{ Temp = $t; Leaf = $e.Name; Path = $e.FullName; Dir = $dir; Link = $link; Name = $name; Man = $man; State = $state; At = $e.LastWriteTimeUtc; Size = $(if ($dir) { 0L } else { [long]$e.Length })
                Can = [bool]($name -and $state -eq 'left' -and @($Models | Where-Object { $_.Name -eq $name } | Select-Object -First 1).Count) }
        }
    }
}
function Test-TempIgnored($i) { $p = $i.Path; foreach ($x in $script:TempIgnore) { if (Test-Same $x $p) { return $true } }; $false }

# At the start, before anything downloads: finish what was being deleted, notice what disappeared, and find leftovers to ask about.
function Start-TempLook {
    Read-TempRecord
    foreach ($t in Get-Temps) { foreach ($d in @(Get-SubDirs $t)) { if ([IO.Path]::GetFileName($d).StartsWith($TempGoing)) { $script:TempJobs.Add(@{ Name = ''; Leaf = 'an earlier deletion'; Path = $d; Gone = $d; Step = 'empty'; Tries = 0; Quiet = $true; Said = @() }) } } }
    Update-TempKnown -All
    $null = Find-TempGone
    $items = @(Get-TempItems); $left = @($items | Where-Object { $_.State -eq 'left' -and -not (Test-TempIgnored $_) })
    $script:TempDue = [bool]$left.Count
    if ($items.Count) { "$($items.Count) in the temporary folder, $($left.Count) of them not in your queue." } elseif (@(Get-Temps).Count) { 'The temporary folder is empty.' }
}
# Remembers where the unfinished files of each queued download are.
function Update-TempKnown([switch]$All) {
    Read-TempRecord
    $changed = $false
    foreach ($i in $script:Items) {
        if (-not $All -and -not $script:Slots.ContainsKey($i.Name)) { continue }
        foreach ($t in Get-Temps) {
            $d = Join-Path $t (Get-SafeName $i.Name)
            if ($script:TempKnown[$i.Name] -ne $d -and [IO.File]::Exists((Join-Path $d $ManifestName))) { $script:TempKnown[$i.Name] = $d; $changed = $true }
        }
    }
    foreach ($n in @($script:TempKnown.Keys)) { if (-not (Get-QueueItem $n)) { $script:TempKnown.Remove($n); $changed = $true } }
    $keep = @($script:TempIgnore | Where-Object { [IO.Directory]::Exists($_) -or [IO.File]::Exists($_) -or -not [IO.Directory]::Exists((Split-Path -Parent $_)) })
    if ($keep.Count -ne @($script:TempIgnore).Count) { $script:TempIgnore = $keep; $changed = $true }
    if ($changed) { Save-TempRecord }
}
# Downloads whose files you deleted outside the app leave the queue. Not when the drive is away, and not when they are somewhere else now.
function Find-TempGone {
    $names = @()
    foreach ($n in @($script:TempKnown.Keys)) {
        $d = $script:TempKnown[$n]
        if ($script:Slots.ContainsKey($n) -or @($script:TempJobs | Where-Object { $_.Name -eq $n }).Count -or -not [IO.Directory]::Exists((Split-Path -Parent $d))) { continue }
        if ([IO.File]::Exists((Join-Path $d $ManifestName)) -or (Test-Holding $d)) { continue }
        $item = Get-QueueItem $n
        if ($item -and -not (Find-ModelFolder $n)) { $names += $n; $script:TempGone.Add(@{ Name = $n; Item = $item; At = Get-Date }) }
        $script:TempKnown.Remove($n)
    }
    if (-not $names.Count) { return $false }
    foreach ($n in $names) { $null = Clear-TempLists $n; $script:Shared.Log.Enqueue("$n was removed from the download manager, because its temporary files were deleted outside the app.") }
    Save-TempRecord
    $true
}
function Close-TempGone([bool]$Back) {
    $list = @($script:TempGone); $script:TempGone.Clear()
    if (-not $Back -or -not $list.Count) { return '' }
    foreach ($g in $list) { if (-not (Get-QueueItem $g.Name)) { $g.Item.State = 'waiting'; $g.Item.Tries = 0; $g.Item.Drop = $false; $script:Items.Add($g.Item) } }
    Save-Queue
    "$($list.Count) back in the queue. $(if ($list.Count -eq 1) { 'It starts' } else { 'They start' }) from the beginning."
}

# Where a download still turns up. A copy in one of your download folders is a real one and does not count.
function Find-TempTrace([string]$Name) {
    if (-not $Name) { return }
    if (Get-QueueItem $Name) { 'the download manager' }
    if ($script:Slots.ContainsKey($Name)) { 'the running downloads' }
    foreach ($f in $QueuePath, "$QueuePath.bak") {
        if (-not [IO.File]::Exists($f)) { continue }
        try { if (@(([IO.File]::ReadAllText($f) | ConvertFrom-Json).items | Where-Object { $_.Name -eq $Name }).Count) { 'the saved queue' } } catch { Write-Verbose 'Not readable, so nothing comes back from it.' }
    }
    if ($script:Held.Contains($Name) -or ($null -ne $script:Ticked -and $script:Ticked.Contains($Name)) -or $script:TempKnown.ContainsKey($Name)) { 'the notes about the queue' }
    if (-not (Find-ModelFolder $Name)) {
        if ($script:HaveInfo.ContainsKey($Name) -or $script:PackNames.Contains($Name)) { 'the list of downloads' }
        if (@($script:Finished | Where-Object { $_.Name -eq $Name }).Count) { 'the finished downloads' }
    }
}
# Takes it out of all of them, then reads them again. Returns where it still is: nothing, when all is well.
function Clear-TempLists([string]$Name) {
    if (-not $Name) { return }
    Read-TempRecord
    foreach ($i in @($script:Items | Where-Object { $_.Name -eq $Name })) { $null = $script:Items.Remove($i) }
    $null = $script:Held.Remove($Name); if ($null -ne $script:Ticked) { $null = $script:Ticked.Remove($Name) }
    if ($script:TempKnown.ContainsKey($Name)) { $script:TempKnown.Remove($Name); Save-TempRecord }
    if (-not (Find-ModelFolder $Name)) {
        $script:HaveInfo.Remove($Name); $null = $script:PackNames.Remove($Name)
        foreach ($f in @($script:Finished | Where-Object { $_.Name -eq $Name })) { $null = $script:Finished.Remove($f) }
    }
    Save-Queue
    # The older copy is used when the newest is damaged, and would bring it back.
    try { if ([IO.File]::Exists("$QueuePath.bak") -and [IO.File]::Exists($QueuePath)) { [IO.File]::Copy($QueuePath, "$QueuePath.bak", $true) } } catch { Write-Verbose 'The older copy of the queue stays.' }
    Find-TempTrace $Name | Select-Object -Unique
}

# Asks for whole downloads to be deleted. A running one stops first; the rest happens in Step-TempJobs.
function Remove-TempItems($List) {
    $n = 0; $why = @(); $here = @(Get-TempItems)
    foreach ($x in @($List)) {
        $path = Resolve-TempItem "$($x.temp)" "$($x.name)"
        if (@($script:TempJobs | Where-Object { Test-Same $_.Path $path }).Count) { continue }
        $i = @($here | Where-Object { Test-Same $_.Path $path } | Select-Object -First 1)
        if (-not $i.Count) { $why += "$($x.name) is not there any more."; continue }
        $i = $i[0]
        if ($i.State -eq 'moving') { $why += "$($i.Name) is complete and moves to its folder right now, so it stays."; continue }
        $script:TempJobs.Add(@{ Name = $i.Name; Leaf = $(if ($i.Name) { $i.Name } else { $i.Leaf }); Path = $path; Gone = ''; Step = 'stop'; Tries = 0; Quiet = $false; Next = [DateTime]::MinValue; Said = @() })
        if ($i.Name) { Invoke-QueueAction 'remove' $i.Name }
        $n++
    }
    if (-not $n) { throw $(if ($why.Count) { $why -join ' ' } else { 'Nothing was chosen.' }) }
    $null = Step-TempJobs
    "Deleting $n.$(if ($why.Count) { ' ' + ($why -join ' ') })"
}
# Remove, together with the files. For names from the download manager.
function Remove-WithFiles([string[]]$Names) {
    $here = @(Get-TempItems); $list = @(); $only = @()
    foreach ($n in @($Names | Where-Object { $_ } | Select-Object -Unique)) {
        $i = @($here | Where-Object { $_.Name -eq $n } | Select-Object -First 1)
        if ($i.Count) { $list += @{ temp = $i[0].Temp; name = $i[0].Leaf } } elseif (Get-QueueItem $n) { $only += $n }
    }
    foreach ($n in $only) { Invoke-QueueAction 'remove' $n }
    if (-not $list.Count) { return "$($only.Count) removed. There were no temporary files." }
    Remove-TempItems $list
}

$TempEmptier = {
    param($Work)
    foreach ($w in $Work) {
        try {
            $skip = [IO.EnumerationOptions]@{ RecurseSubdirectories = $true; IgnoreInaccessible = $true; AttributesToSkip = 'ReparsePoint' }
            foreach ($f in [IO.DirectoryInfo]::new($w.Gone).EnumerateFiles('*', $skip)) { $w.Bytes += $f.Length; if ($f.IsReadOnly) { $f.IsReadOnly = $false } }
            for ($try = 1; ; $try++) {
                try { [IO.Directory]::Delete($w.Gone, $true); break }
                catch { if (-not [IO.Directory]::Exists($w.Gone)) { break }; if ($try -ge 6) { throw }; Start-Sleep -Milliseconds (300 * $try) }    # a virus scanner can hold a file for a moment
            }
        }
        catch { $w.Error = "$($_.Exception.Message)" }
        $w.Over = $true
    }
}
# Called with the queue, several times a second. True = something changed.
function Step-TempJobs {
    $changed = $false
    foreach ($j in @($script:TempJobs | Where-Object { $_.Step -eq 'stop' })) {
        if ($j.Name -and $script:Slots.ContainsKey($j.Name)) { continue }    # still stopping
        if ([DateTime]::UtcNow -lt $j.Next) { continue }
        $changed = $true; $busy = $false
        # It was just complete when you pressed Delete, and is in its own folder now. That is not a temporary file any more.
        if ($j.Name -and -not [IO.Directory]::Exists($j.Path) -and (Find-ModelFolder $j.Name)) { $j.Kept = $true; $j.Step = 'over'; continue }
        if ([IO.Directory]::Exists($j.Path)) {
            $gone = Join-Path (Split-Path -Parent $j.Path) "$TempGoing$([guid]::NewGuid().ToString('N').Substring(0, 12))"
            try {
                if ($j.Name) { $lock = Lock-Folder $j.Path; if (-not $lock) { throw 'another program is using it' }; $lock.Dispose(); [IO.File]::Delete((Join-Path $j.Path '_download.lock')) }
                if ([IO.File]::GetAttributes($j.Path) -band [IO.FileAttributes]::ReparsePoint) { [IO.Directory]::Delete($j.Path) }    # only the link, not what it leads to
                else { [IO.Directory]::Move($j.Path, $gone); $j.Gone = $gone; $m = Join-Path $gone $ManifestName; if ([IO.File]::Exists($m)) { [IO.File]::Delete($m) } }
            }
            catch { if (-not $j.Gone) { $busy = $true }; $j.Why = $_.Exception.Message }
        }
        elseif ([IO.File]::Exists($j.Path)) {
            try { $f = [IO.FileInfo]::new($j.Path); $size = $f.Length; if ($f.IsReadOnly) { $f.IsReadOnly = $false }; $f.Delete(); $j.Bytes = $size } catch { $busy = $true; $j.Why = $_.Exception.Message }
        }
        if ($busy) {
            $j.Tries++
            if ($j.Tries -lt 6) { $j.Next = [DateTime]::UtcNow.AddMilliseconds(400 * $j.Tries); continue }
            $j.Step = 'over'; $j.Error = $j.Why; continue
        }
        $j.Said = @(Clear-TempLists $j.Name)
        $j.Step = if ($j.Gone) { 'empty' } else { 'over' }
    }
    if ($script:TempWork -and $script:TempWork.Handle.IsCompleted) {
        try { $null = $script:TempWork.Shell.EndInvoke($script:TempWork.Handle) } catch { Write-Verbose $_.Exception.Message }
        $script:TempWork.Shell.Dispose()
        foreach ($w in $script:TempWork.List) { $w.Job.Bytes = $w.Bytes; $w.Job.Error = $w.Error; $w.Job.Step = 'over' }
        $script:TempWork = $null; $changed = $true
    }
    if (-not $script:TempWork) {
        $todo = @($script:TempJobs | Where-Object { $_.Step -eq 'empty' })
        if ($todo.Count) {
            $list = @($todo | ForEach-Object { $_.Step = 'emptying'; [hashtable]::Synchronized(@{ Job = $_; Gone = $_.Gone; Bytes = 0L; Error = ''; Over = $false }) })
            $shell = [powershell]::Create(); $null = $shell.AddScript($TempEmptier.ToString()).AddArgument($list)
            $script:TempWork = @{ Shell = $shell; List = $list; Handle = $shell.BeginInvoke() }
        }
    }
    if ($script:TempJobs.Count -and -not @($script:TempJobs | Where-Object { $_.Step -ne 'over' }).Count) { Complete-TempJobs; $changed = $true }
    $changed
}
# All done: look at the drive and at the lists once more, and say what came out of it.
function Complete-TempJobs {
    $list = $script:TempJobs.ToArray(); $script:TempJobs.Clear()
    $good = @(); $bad = @(); $held = $false; $bytes = 0L; $traces = @()
    foreach ($j in $list) {
        if ($j.Kept) { $bad += "$($j.Leaf) was just complete and has moved to its folder, so it was kept."; continue }
        $left = if ($j.Gone) { [IO.Directory]::Exists($j.Gone) } else { [IO.Directory]::Exists($j.Path) -or [IO.File]::Exists($j.Path) }
        $bytes += [long]$j.Bytes
        if ($j.Quiet) { if ($left) { $script:Shared.Log.Enqueue("WARNING: $($j.Gone) could not be deleted: $($j.Error)") }; continue }
        if ($left) { $held = $true; $bad += "$($j.Leaf) could not be deleted completely$(if ($j.Error) { ": $("$($j.Error)".TrimEnd('.'))" })." } else { $good += $j.Leaf }
        foreach ($t in @($j.Said)) { $traces += "$($j.Leaf) is still in $t." }
    }
    if (-not @($list | Where-Object { -not $_.Quiet }).Count) { return }
    $text = @()
    if ($good.Count) { $text += "Deleted $(if ($good.Count -le 3) { $good -join ', ' } else { "$($good.Count) items" }), $(Format-Size $bytes) freed." }
    if ($good.Count -and -not $traces.Count) { $text += "Checked: gone from the drive$(if (@($list | Where-Object { $_.Name }).Count) { ', the queue, the download manager and the list of downloads' })." }
    $text += $bad + $traces
    if ($held) { $text += 'Close the program that uses it, then delete it again in Temporary files.' }
    $script:TempNote = $text -join ' '; $script:TempNo++
    $script:Shared.Log.Enqueue("$(if ($bad.Count -or $traces.Count) { 'WARNING: ' })$($script:TempNote)")
}

# Single files or folders inside one item. The download stays in the queue and fetches them again.
function Remove-TempFiles([string]$Temp, [string]$Name, [string[]]$Subs) {
    $path = Resolve-TempItem $Temp $Name
    if (-not [IO.Directory]::Exists($path) -or ([IO.File]::GetAttributes($path) -band [IO.FileAttributes]::ReparsePoint)) { throw 'That folder is not there any more.' }
    $man = Read-Manifest $path
    if ($man -and ($script:Slots.ContainsKey("$($man.name)") -or @($script:TempJobs | Where-Object { Test-Same $_.Path $path }).Count)) { throw "Pause $($man.name) first. Its files are in use while it downloads." }
    $full = @(foreach ($s in $Subs) { if ($s -in $ManifestName, '_download.lock') { throw 'That is the app''s own record of this download. Delete the whole item instead.' }; Resolve-TempItem $Temp $Name $s })
    if (-not $full.Count) { throw 'Nothing was chosen.' }
    $lock = if ($man) { Lock-Folder $path }
    if ($man -and -not $lock) { throw 'Another program is using it. Try again in a moment.' }
    $bytes = 0L; $n = 0; $bad = @()
    try {
        foreach ($f in $full) {
            try {
                if ([IO.Directory]::Exists($f)) {
                    if ([IO.File]::GetAttributes($f) -band [IO.FileAttributes]::ReparsePoint) { [IO.Directory]::Delete($f) }
                    else { $bytes += (Measure-Tree $f).Bytes; Remove-Item -LiteralPath $f -Recurse -Force -ErrorAction Stop }
                    $n++
                }
                elseif ([IO.File]::Exists($f)) {
                    $bytes += [IO.FileInfo]::new($f).Length
                    if ($f -like '*.partial') { Remove-Partial $f }    # with the notes about it
                    if ([IO.File]::Exists($f)) { [IO.File]::SetAttributes($f, 'Normal'); [IO.File]::Delete($f) }
                    $n++
                }
            }
            catch { $bad += "$([IO.Path]::GetFileName($f)): $($_.Exception.Message)" }
        }
        if ($man) {
            foreach ($x in $man.files) { if ($x.done -and -not [IO.File]::Exists((Join-Path $path "$($x.path)"))) { $x.done = $false } }
            if ($man.status -eq 'complete' -and @($man.files | Where-Object { -not $_.done }).Count) { $man.status = 'paused' }
            $done = [long]($man.files | Where-Object { $_.done } | Measure-Object size -Sum).Sum
            $man.downloaded = [math]::Max($done, [long]$man.downloaded - $bytes)
            Save-Manifest $path $man
        }
    }
    finally { if ($lock) { $lock.Dispose(); try { [IO.File]::Delete((Join-Path $path '_download.lock')) } catch { Write-Verbose 'The lock file stays.' } } }
    if ($man -and $script:HaveInfo.ContainsKey("$($man.name)")) { foreach ($d in Get-Downloads) { if ($d.Name -eq $man.name) { $script:HaveInfo[$d.Name] = $d } } }
    if ($bad.Count) { throw "$n deleted. Not deleted: $($bad -join '; ')" }
    $again = if ($man -and (Get-QueueItem "$($man.name)")) { " $($man.name) stays in the queue and fetches what is missing again." }
    "$n deleted, $(Format-Size $bytes) freed.$again"
}

# What the screen shows
function Get-TempView {
    $until = [DateTime]::UtcNow.AddSeconds(4)
    $items = @(foreach ($i in Get-TempItems) {
            if (@($script:TempJobs | Where-Object { Test-Same $_.Path $i.Path }).Count) { continue }
            $m = if ($i.Dir -and -not $i.Link) { Measure-Tree $i.Path $until } else { @{ Bytes = $i.Size; Files = 1; At = $i.At; Whole = $true } }
            $total = if ($i.Man) { [long]($i.Man.files | Measure-Object size -Sum).Sum } else { 0L }
            $have = 0L
            if ($i.Man) { $have = if ($i.Man.status -eq 'complete') { $total } elseif ($script:Slots.ContainsKey($i.Name)) { [long]$script:Slots[$i.Name].Shared.Done } elseif ($script:HaveInfo[$i.Name] -and (Test-Same $script:HaveInfo[$i.Name].Folder $i.Path)) { [long]$script:HaveInfo[$i.Name].Have } else { [long]$i.Man.downloaded } }
            $at = if ($m.At -gt [DateTime]::MinValue) { $m.At } else { $i.At }
            [ordered]@{ temp = $i.Temp; leaf = $i.Leaf; name = $(if ($i.Name) { $i.Name } else { $i.Leaf }); ours = [bool]$i.Name; dir = $i.Dir -and -not $i.Link; link = $i.Link; state = $i.State; whole = $i.Man -and $i.Man.status -eq 'complete'
                size = $m.Bytes; more = -not $m.Whole; files = $m.Files; have = $have; total = $total; at = $at.ToLocalTime().ToString('yyyy-MM-dd'); days = [int][math]::Max(0, [math]::Floor(([DateTime]::UtcNow - $at).TotalDays)); can = $i.Can; kept = (Test-TempIgnored $i) }
        })
    $order = @('left', 'failed', 'paused', 'waiting', 'running', 'moving')
    [ordered]@{ set = [bool]$script:Temp; folders = @(foreach ($t in Get-Temps) { [ordered]@{ path = $t; free = (Get-FreeBytes $t) } }); lost = [bool]($script:Temp -and -not [IO.Directory]::Exists($script:Temp)); path = $script:Temp
        items = @($items | Sort-Object { $order.IndexOf($_.state) }, { - $_.size }); due = $script:TempDue; busy = @($script:TempJobs | Where-Object { -not $_.Quiet } | ForEach-Object { $_.Leaf }) }
}
# One level inside an item. The notes that aria2 keeps next to a file are shown with that file.
function Get-TempFolder([string]$Temp, [string]$Name, [string]$Sub) {
    $base = Resolve-TempItem $Temp $Name; $path = if ($Sub) { Resolve-TempItem $Temp $Name $Sub } else { $base }
    if (-not [IO.Directory]::Exists($path) -or ([IO.File]::GetAttributes($path) -band [IO.FileAttributes]::ReparsePoint)) { throw 'That folder is not there any more.' }
    $until = [DateTime]::UtcNow.AddSeconds(3); $dir = [IO.DirectoryInfo]::new($path); $prefix = if ($Sub) { "$($Sub.Replace('\', '/').Trim('/'))/" } else { '' }
    $folders = @($dir.EnumerateDirectories() | Sort-Object Name | Select-Object -First 1000 | ForEach-Object { $l = [bool]($_.Attributes -band [IO.FileAttributes]::ReparsePoint); $m = if ($l) { @{ Bytes = 0L; Files = 0; Whole = $true } } else { Measure-Tree $_.FullName $until }; [ordered]@{ name = $_.Name; sub = "$prefix$($_.Name)"; dir = $true; link = $l; size = $m.Bytes; files = $m.Files; more = -not $m.Whole; at = $_.LastWriteTime.ToString('yyyy-MM-dd'); note = $(if ($_.Name -eq '.hfd') { 'Pieces of files that are not finished' } else { '' }) } })
    $all = @($dir.EnumerateFiles()); $names = [System.Collections.Generic.HashSet[string]]::new([string[]]@($all | ForEach-Object { $_.Name }), [StringComparer]::OrdinalIgnoreCase)
    $files = @($all | Where-Object { $_.Name -ne '_download.lock' -and -not ($_.Name -match '^(.+\.partial)\.(aria2|aria2__temp|by-aria2)$' -and $names.Contains($Matches[1])) } | Sort-Object Length -Descending)
    [ordered]@{ temp = $Temp; leaf = $Name; sub = $prefix.TrimEnd('/'); count = $files.Count + $folders.Count; items = @($folders) + @($files | Select-Object -First 1000 | ForEach-Object {
                [ordered]@{ name = $_.Name; sub = "$prefix$($_.Name)"; dir = $false; link = $false; size = $_.Length; files = 1; more = $false; at = $_.LastWriteTime.ToString('yyyy-MM-dd'); fixed = (-not $Sub -and $_.Name -eq $ManifestName); note = $(if (-not $Sub -and $_.Name -eq $ManifestName) { 'The app''s record of this download' } elseif ($_.Name -like '*.partial') { 'Not finished' } else { '' }) } }) }
}

# The answers to the question at the start, and every button of the screen
function Invoke-TempAction([string]$Do, $In) {
    switch ($Do) {
        'delete' { return (Remove-TempItems @($In.items | Select-Object -First 5000)) }
        'files' { return (Remove-TempFiles "$($In.temp)" "$($In.name)" @(@($In.subs) | Select-Object -First 5000 | ForEach-Object { "$_" })) }
        'remove' { return (Remove-WithFiles @(@($In.names) | Select-Object -First 5000 | ForEach-Object { "$_" })) }
        'resume' {
            $here = @(Get-TempItems)
            $names = @(foreach ($x in @($In.items)) { $p = Resolve-TempItem "$($x.temp)" "$($x.name)"; foreach ($i in $here) { if ($i.Can -and (Test-Same $i.Path $p)) { $i.Name } } })
            if (-not $names.Count) { throw 'That is not in the list of downloads any more, so it cannot continue.' }
            $n = Add-Downloads $names; Update-TempKnown -All
            return "$n back in the queue. $(if ($n -eq 1) { 'It continues' } else { 'They continue' }) from where $(if ($n -eq 1) { 'it' } else { 'they' }) stopped."
        }
        'keep' { Read-TempRecord; $script:TempIgnore = @(@($script:TempIgnore) + @(foreach ($x in @($In.items)) { Resolve-TempItem "$($x.temp)" "$($x.name)" }) | Select-Object -Unique); Save-TempRecord; return 'Kept. The app will not ask about it again.' }
        'seen' { $script:TempDue = $false; return '' }
        'gone' { return (Close-TempGone ([bool]$In.back)) }
    }
    throw 'Unknown request.'
}
# With the queue: what was asked for, and every 15 seconds a look whether files disappeared. True = something changed.
function Update-Temp {
    $changed = if ($script:TempJobs.Count -or $script:TempWork) { Step-TempJobs } else { $false }
    if (([DateTime]::UtcNow - $script:TempLook).TotalSeconds -gt 15) {
        $script:TempLook = [DateTime]::UtcNow
        Update-TempKnown
        if ($script:TempKnown.Count -and (Find-TempGone)) { $changed = $true }
    }
    $changed
}
# Has a queued download temporary files that Remove could take along?
function Test-HasTemp([string]$Name) { if ($null -eq $script:TempKnown) { return $false }; $script:TempKnown.ContainsKey($Name) -or ($script:Temp -and $script:Slots.ContainsKey($Name)) }
