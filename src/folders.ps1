# ---- where downloads go
# Unfinished downloads can have a folder of their own. When one is complete it moves to its final folder: the main folder, the
# drive chosen by the rule, or the folder you gave that download in the download manager.
$script:Temp = ''             # '' = unfinished files sit in the final folder
$script:OldTemps = @()        # earlier ones that still hold something unfinished
$script:AskFolders = $true    # ask at every start
$script:FoldersDue = $false
function Read-Dest { '' }     # the background worker has its own version of this

function Get-CleanFolder([string]$Path) {
    $p = $Path.Trim().Trim('"')
    if (-not $p) { return '' }
    if (-not [IO.Path]::IsPathFullyQualified($p)) { throw 'Type the whole folder name, for example D:\AI-Models.' }
    $p = [IO.Path]::GetFullPath($p)
    if ([IO.Path]::GetPathRoot($p) -eq $p) { $p = Join-Path $p 'AI-Models' }    # not loose on the drive itself
    $p = [IO.Path]::TrimEndingDirectorySeparator($p)
    if ($IsWindows) { foreach ($bad in $env:SystemRoot, $env:ProgramFiles, ${env:ProgramFiles(x86)}) { if ($bad -and (Test-Within $p $bad)) { throw 'Windows needs that folder for itself. Choose another one.' } } }
    $p
}
function Test-Within([string]$Path, [string]$Parent) {    # the same folder counts as well
    $s = [IO.Path]::DirectorySeparatorChar
    $how = if ($IsWindows) { [StringComparison]::OrdinalIgnoreCase } else { [StringComparison]::Ordinal }
    "$([IO.Path]::TrimEndingDirectorySeparator($Path))$s".StartsWith("$([IO.Path]::TrimEndingDirectorySeparator($Parent))$s", $how)
}
function Test-Same([string]$A, [string]$B) { $A -and $B -and (Test-Within $A $B) -and (Test-Within $B $A) }
function Test-Writable([string]$Path) {
    $probe = Join-Path $Path "_test-$([guid]::NewGuid().ToString('N'))"
    try { $null = [IO.Directory]::CreateDirectory($Path); [IO.File]::WriteAllText($probe, 'x'); [IO.File]::Delete($probe) }
    catch { throw "Nothing can be saved in $Path. Is the drive connected? $($_.Exception.Message)" }
}
function Get-Temps { foreach ($t in @($script:Temp) + @($script:OldTemps)) { if ($t -and [IO.Directory]::Exists($t)) { $t } } }
function Test-InTemp([string]$Folder) { foreach ($t in Get-Temps) { if (Test-Same (Split-Path -Parent $Folder) $t) { return $true } }; $false }
function Test-Holds([string]$Path) { if (-not $Path -or -not [IO.Directory]::Exists($Path)) { return $false }; [bool]@(Get-ItemDirs $Path | Select-Object -First 1).Count }
function Find-ModelFolder([string]$Name) {
    foreach ($r in @(Get-Roots) + @(Get-Temps)) { $d = Find-InRoot $r $Name; if ($d) { return $d } }
}
# Where a download is, or where it would start.
function Get-ModelFolder([string]$Name, $GB, [string]$Dest) {
    $found = Find-ModelFolder $Name
    if ($found) { return $found }
    $safe = Get-SafeName $Name
    if ($null -eq $GB) { return (Join-Path $script:Root $safe) }
    if ($script:Temp) {
        try { $null = [IO.Directory]::CreateDirectory($script:Temp); return (Join-Path $script:Temp $safe) }
        catch { Write-Warning "The folder for unfinished downloads is not available ($($script:Temp)), so this one goes straight to its final folder." }
    }
    if ($Dest) { return (Get-Home $Dest $Name) }
    Get-NewHome $Name $GB
}

# Moves a download, finished or not. On the same drive that is instant. Otherwise everything is copied and checked first, and
# the old files go only after that. Returns ok, stopped, full, exists, damaged or failed.
function Move-Tree([string]$From, [string]$To, [string]$Name) {
    if (Test-Same $From $To) { return 'ok' }
    if ([IO.File]::Exists((Join-Path $To $ManifestName))) { Write-Warning "$Name`: there is one already in $To, so it was not moved."; return 'exists' }
    $lock = Lock-Folder $From
    if (-not $lock) { Write-Warning "$Name is busy, so it was not moved."; return 'failed' }
    $lock.Dispose(); [IO.File]::Delete((Join-Path $From '_download.lock'))
    try { Test-Writable (Split-Path -Parent $To) } catch { Write-Warning $_.Exception.Message; return 'failed' }
    if (-not [IO.Directory]::Exists($To) -and [IO.Path]::GetPathRoot($From) -eq [IO.Path]::GetPathRoot($To)) {
        try { [IO.Directory]::Move($From, $To); return 'ok' } catch { Write-Verbose "Not in one step: $($_.Exception.Message)" }
    }
    $man = Read-Manifest $From
    $whole = $man.status -eq 'complete'
    $sums = if ($whole -and -not $man.archive) { Get-KnownSums $From $man } else { @{} }
    $files = @(Get-ChildItem -LiteralPath $From -Recurse -File -Force | Where-Object { $_.Name -ne '_download.lock' -and $_.Name -notlike '*.copying' } | Sort-Object { $_.Name -eq $ManifestName })    # the record goes last
    $need = [long]($files | Measure-Object Length -Sum).Sum
    foreach ($f in $files) { $need -= [math]::Min($f.Length, (Get-Length (Join-Path $To ([IO.Path]::GetRelativePath($From, $f.FullName))))) }
    $free = Get-FreeBytes (Split-Path -Parent $To)
    if ($null -ne $free -and $free -lt $need + 50MB) { Write-Warning "$Name needs $(Format-Size $need) in $(Split-Path -Parent $To), and only $(Format-Size $free) is free. It stays in $From."; return 'full' }
    $i = 0
    foreach ($f in $files) {
        $i++
        $rel = [IO.Path]::GetRelativePath($From, $f.FullName)
        $target = Join-Path $To $rel
        if ([IO.File]::Exists($target) -and (Get-Length $target) -eq $f.Length -and [IO.File]::GetLastWriteTimeUtc($target) -eq $f.LastWriteTimeUtc) { continue }    # from an earlier try
        $sha = Copy-Hashed $f.FullName $target "moving $Name, file $i of $($files.Count):"
        if ($null -eq $sha) { return 'stopped' }
        $known = $sums[($rel -replace '\\', '/')]
        if ($known -and $known -ne $sha) { [IO.File]::Delete("$target.copying"); Write-Warning "$Name`: $rel is damaged, so nothing was moved. Run a health check."; return 'damaged' }
        if ((Get-Opt 'copyCheck') -eq 'read') {
            $back = Get-Sha256 "$target.copying" "reading back $Name, file $i of $($files.Count):"
            if ($null -eq $back) { [IO.File]::Delete("$target.copying"); return 'stopped' }
            if ($back -ne $sha) { [IO.File]::Delete("$target.copying"); Write-Warning "$Name`: $rel came back different from the new drive, so nothing was moved. That drive may be failing."; return 'damaged' }
        }
        [IO.File]::Move("$target.copying", $target, $true)
        [IO.File]::SetLastWriteTimeUtc($target, $f.LastWriteTimeUtc)
    }
    foreach ($f in $files) { if ((Get-Length (Join-Path $To ([IO.Path]::GetRelativePath($From, $f.FullName)))) -ne $f.Length) { Write-Warning "$Name`: $($f.Name) is not complete in the new place, so the old files stay."; return 'failed' } }
    try { Remove-Item -LiteralPath $From -Recurse -Force -ErrorAction Stop } catch { Write-Warning "$Name is in its new place, but the old folder could not be removed: $From" }
    'ok'
}
# After the last file: from the folder for unfinished downloads to the final one. Returns what the queue understands.
function Complete-Place($Model, [string]$Folder) {
    Update-TreeOpt
    if (-not (Test-InTemp $Folder)) {    # it was started before there was a folder tree
        $root = Get-RootOf $Folder; $to = Get-Home $root $Model.Name
        if ((Get-Opt 'treeNew') -and (Test-Same (Split-Path -Parent $Folder) $root) -and -not (Test-OwnFiles $Folder (Read-Manifest $Folder)) -and (Move-Place $Folder $to) -eq 'ok') { Write-Host "Moved to $to" -ForegroundColor Green }
        return 'ok'
    }
    $dest = Read-Dest
    $to = if ($dest) { Get-Home $dest $Model.Name } else { Get-NewHome $Model.Name $Model.GB }
    Publish-Moving $true
    try { $r = Move-Tree $Folder $to $Model.Name } finally { Publish-Moving $false }
    if ($r -eq 'ok') { Write-Host "Moved to $to" -ForegroundColor Green; return 'ok' }
    if ($r -eq 'stopped') { Write-Host 'Moving stopped. It goes on when you continue this download.'; return 'paused' }
    Write-Warning "$($Model.Name) is complete, but still in $Folder. Fix what is said above, or choose another destination in the download manager, then continue it."
    'failed'
}
function Publish-Moving([bool]$On) { }

# A folder chosen for one download. A new one is remembered as an extra drive, so the list finds what is in it.
function Resolve-DownloadRoot([string]$Path) {
    $p = Get-CleanFolder $Path
    if (-not $p) { throw 'Choose a folder.' }
    if (Test-Same $p $script:Root) { return $script:Root }
    foreach ($t in Get-Temps) { if (Test-Same $p $t) { throw 'That is the folder for unfinished downloads. Choose another one.' } }
    foreach ($x in $script:Places) { if (Test-Same $p $x.path) { if ($x.role -eq 'copy') { throw 'That folder is for second copies. Choose another one.' }; return $x.path } }
    Test-Writable $p
    $null = Add-Place $p 'more'
    $p
}
function Set-ItemDest([string]$Name, [string]$Path) {
    if ($script:Packing -and $script:Packing.Name -eq $Name) { throw 'It is being packed. Try again when that is finished.' }
    $item = Get-QueueItem $Name
    $slot = $script:Slots[$Name]
    if ($slot -and $slot.Shared.Moving) { throw 'It is being moved to its final folder right now. Change it when that is finished.' }
    $root = if ($Path) { Resolve-DownloadRoot $Path } else { '' }
    if (-not $item) {
        if (-not $root) { $root = $script:Root }
        $here = Find-ModelFolder $Name
        if (-not $here) { throw 'This download is not on a connected drive.' }
        if (Test-Same (Get-RootOf $here) $root) { return "It is in $root already." }
        if ($script:Job) { throw 'Another task is still running. Wait for it, then try again.' }
        $script:Shared.Extra = @{ Dest = $root }
        Start-AnyJob 'moveto' @($Name)
        return "Moving it to $root."
    }
    $item.Dest = $root
    $here = Find-ModelFolder $Name
    $inPlace = $here -and -not (Test-InTemp $here)
    $target = if ($root) { $root } else { $script:Root }
    $text = "Goes to $target."
    if ($slot) { $slot.Shared.Dest = $root }
    if ($inPlace -and -not (Test-Same (Get-RootOf $here) $target)) {
        $item.Dest = $target
        if ($slot) { $slot.Shared.Pause = $true; $text = "Stopping for a moment to move it to $target. It then goes on from where it was." }
        else { $text = "Goes to $target. What is there already moves along when it continues." }
    }
    Save-Queue
    $text
}
function Move-Download($Model, [string]$Dest) {
    $from = Find-ModelFolder $Model.Name
    if (-not $from) { Write-Host "$($Model.Name) is not on a connected drive."; return }
    $r = Move-Tree $from (Get-Home $Dest $Model.Name) $Model.Name
    if ($r -eq 'ok') { Write-Host "$($Model.Name) is now in $Dest" -ForegroundColor Green } elseif ($r -eq 'stopped') { Write-Host "Stopped. $($Model.Name) stays where it was." }
}

# The question at the start, and the Change folders button
function Set-Folders([string]$Done, [string]$Temp, [bool]$Ask) {
    $d = Get-CleanFolder $Done
    if (-not $d) { throw 'Choose a folder for completed downloads.' }
    $t = Get-CleanFolder $Temp
    if (Test-Same $t $d) { $t = '' }
    if ($t -and (Test-Within $d $t)) { throw 'The folder for completed downloads cannot be inside the one for unfinished downloads.' }
    foreach ($x in $script:Places) {
        if ((Test-Same $d $x.path) -and $x.role -eq 'copy') { throw 'That folder is for second copies. Choose another one for completed downloads.' }
        if ($t -and ((Test-Within $t $x.path) -or (Test-Within $x.path $t))) { throw "The folder for unfinished downloads overlaps with $($x.path). Choose another one." }
        if (-not (Test-Same $d $x.path) -and ((Test-Within $d $x.path) -or (Test-Within $x.path $d))) { throw "That folder overlaps with $($x.path), which is in use already. Choose another one." }
    }
    $old = $script:Root
    $keep = -not (Test-Same $d $old) -and ((Test-Holds $old) -or $script:Slots.Count)
    if ($keep -and ((Test-Within $d $old) -or (Test-Within $old $d))) { throw "Your downloads are in $old. Choose a folder that is not inside it or around it." }
    Test-Writable $d
    if ($t) { Test-Writable $t }
    if (-not (Test-Same $d $old)) {
        $script:Places = @($script:Places | Where-Object { -not (Test-Same $d $_.path) })
        $script:Root = $d; $script:LostRoot = ''
        if ($keep) { $null = Add-Place $old 'more'; $script:Shared.Log.Enqueue("Downloads in $old stay there and stay in the list.") }
    }
    $was = @($script:Temp) + @($script:OldTemps)
    $script:Temp = $t
    $script:OldTemps = @($was | Where-Object { $_ -and -not (Test-Same $_ $t) -and (Test-Holds $_) } | Select-Object -Unique)
    $script:AskFolders = $Ask
    $script:FoldersDue = $false
    Save-Config
    Update-HaveInfo
    "Completed downloads go to $d. $(if ($t) { "Unfinished ones wait in $t." } else { 'Unfinished ones are kept there too.' })"
}
function Get-FolderChoices {
    $drives = @(foreach ($d in [IO.DriveInfo]::GetDrives()) {
            try { if ($d.IsReady -and $d.DriveType -in 'Fixed', 'Removable', 'Network' -and $d.TotalSize -gt 1e9) { [ordered]@{ name = $d.Name; label = "$($d.VolumeLabel)"; free = [long]$d.AvailableFreeSpace; total = [long]$d.TotalSize; done = (Join-Path $d.Name 'AI-Models'); temp = (Join-Path $d.Name 'AI-Models-unfinished') } } } catch { Write-Verbose 'Drive not readable.' }
        })
    [ordered]@{ done = $(if ($script:LostRoot) { $script:LostRoot } else { $script:Root }); temp = $script:Temp; ask = $script:AskFolders; lost = $script:LostRoot; running = $script:Slots.Count; drives = @($drives | Select-Object -First 26) }
}

