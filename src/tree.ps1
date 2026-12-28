# ---- the folder tree: Models, Software and Knowledge, each with the sections of the list
# A download sits either directly in a download folder, or two folders deeper: Models\Abliterated\<download>. The app finds it in
# both places, so nothing is lost when organizing stops half way. Organizing only renames folders on the same drive; it never copies.
$TreeTops = [ordered]@{ model = 'Models'; software = 'Software'; knowledge = 'Knowledge' }
$TreeOther = 'Other'
# For what is not in the list (trending, added by link, or dropped from it since): words in its name or use -> section. First match counts.
$TreeWords = [ordered]@{
    'Abliterated'                                = 'abliterat|uncensor|heretic'
    'ControlNets and style add-ons'              = '\bcontrol ?nets?\b|\bloras?\b|\bip adapter'
    'Embeddings and rerankers'                   = 'embed|rerank|sentence similarity|text ranking|feature extraction'
    'OCR, speech, search'                        = 'speech recognition|whisper|parakeet|transcri|\bocr\b|speech to text'
    'Speech and music'                           = 'text to speech|\btts\b|\baudio\b|\bmusic|\bvoice'
    '3D, safety and other'                       = '\b3d\b|time series|forecast|\bguard\b|safety'
    'Images and video'                           = '(text|image|video) to (image|video)|diffusion|\bflux\b|\bsdxl\b|makes (pictures|video)|edits (pictures|video)|picture to video'
    'Vision and video'                           = '\bdepth\b|object detection|segment|image classif|\byolo|parser\b|finds objects'
    'Robotics'                                   = 'robot'
    'Translation and multilingual'               = 'translat'
    'Weather and climate'                        = 'weather|climate'
    'Satellite and mapping'                      = 'satellite|geospatial|earth observation'
    'Biology and chemistry'                      = 'protein|chemi|biolog|genom|molecul'
    'Coding, reverse engineering, game creation' = 'coder\b|\bcod(e|ing)\b|devstral|programming'
    'Math, science and medical'                  = '\bmaths?\b|medical|\bmed\b|scien'
    'Roleplay and creative writing'              = 'role ?play|creative|\bstor(y|ies)\b|writer'
    'Chat, writing, reasoning, code'             = 'text generation|image text to text|any to any|\bchat|instruct|gguf|\bq\d\b|\biq\d|\b\d+(\.\d+)?b\b'
}
function Get-SectionFolder([string]$Section) {
    $s = Get-SafeName ($Section -replace '^(Software|Knowledge):\s*', '')
    if (-not $s) { return $TreeOther }
    $s.Substring(0, 1).ToUpperInvariant() + $s.Substring(1)
}
# Where something belongs: its top folder and its section. $Source is only needed for what is not in the list.
function Get-TreePlace([string]$Name, [string]$Source) {
    $m = Get-ByName $Name
    if (-not $m -and $script:OddModel -and $script:OddModel.Name -eq $Name) { $m = $script:OddModel }
    $kind = if ($m -and $TreeTops.Contains("$($m.Kind)")) { "$($m.Kind)" } else { '' }
    if ($m -and $kind -and "$($m.Category)" -notin '', 'Other', 'Trending now', "$LinkCategory") { return @{ Top = $TreeTops[$kind]; Section = (Get-SectionFolder $m.Category) } }
    if ($m) { $Source = "$($m.Source)" }
    if (-not $kind) { $kind = if ($Source -match '^(gh|web|osx):') { 'software' } elseif ($Source -match '^(data|zim|dir):') { 'knowledge' } else { 'model' } }
    $section = $TreeOther
    if ($kind -eq 'knowledge' -and $Source -like 'data:*') { $section = Get-SectionFolder 'Knowledge: training datasets' }
    elseif ($kind -eq 'model') {
        $text = "$Name $($m.Use) $Source" -replace '[_\-./:]+', ' '
        foreach ($s in $TreeWords.Keys) { if ($text -match $TreeWords[$s]) { $section = Get-SectionFolder $s; break } }
    }
    @{ Top = $TreeTops[$kind]; Section = $section }
}
# The folder of a new download inside one of the download folders
function Get-Home([string]$Root, [string]$Name) {
    $safe = Get-SafeName $Name
    if (-not (Get-Opt 'treeNew')) { return (Join-Path $Root $safe) }
    $p = Get-TreePlace $Name
    Join-Path (Join-Path (Join-Path $Root $p.Top) $p.Section) $safe
}
function Get-SubDirs([string]$Path) { try { [IO.Directory]::GetDirectories($Path) } catch { Write-Verbose "Not readable: $Path" } }
# The section folders of a download folder that exist now
function Get-SectionDirs([string]$Root) {
    foreach ($top in $TreeTops.Values) {
        $t = Join-Path $Root $top
        if (-not [IO.Directory]::Exists($t) -or [IO.File]::Exists((Join-Path $t $ManifestName))) { continue }
        $own = $false; foreach ($x in Get-Temps) { if (Test-Same $t $x) { $own = $true } }    # the folder for unfinished downloads can be called anything
        if (-not $own) { Get-SubDirs $t }
    }
}
# Every folder below $Root that holds a download
function Get-ItemDirs([string]$Root) {
    if (-not $Root -or -not [IO.Directory]::Exists($Root)) { return }
    foreach ($d in Get-SubDirs $Root) { if ([IO.File]::Exists((Join-Path $d $ManifestName))) { $d } }
    foreach ($s in Get-SectionDirs $Root) { foreach ($d in Get-SubDirs $s) { if ([IO.File]::Exists((Join-Path $d $ManifestName))) { $d } } }
}
function Find-InRoot([string]$Root, [string]$Name) {
    if (-not $Root) { return }
    $safe = Get-SafeName $Name
    $d = Join-Path $Root $safe
    if ([IO.File]::Exists((Join-Path $d $ManifestName))) { return $d }
    foreach ($s in Get-SectionDirs $Root) { $d = Join-Path $s $safe; if ([IO.File]::Exists((Join-Path $d $ManifestName))) { return $d } }
}
# The download folder something is in, however deep. Unknown places: the folder around it.
function Get-RootOf([string]$Folder) {
    foreach ($r in @(Get-Temps) + @(Get-Roots)) { if ($r -and -not (Test-Same $Folder $r) -and (Test-Within $Folder $r)) { return $r } }
    Split-Path -Parent $Folder
}

# Files you put into a download folder yourself, such as an unpacked program. Shortcuts may point at them.
function Test-OwnFiles([string]$Folder, $Man) {
    $known = [System.Collections.Generic.HashSet[string]]::new([StringComparer]::OrdinalIgnoreCase)
    foreach ($f in $Man.files) { $null = $known.Add(("$($f.path)" -split '[\\/]')[0]) }
    foreach ($n in $ManifestName, "$ManifestName.tmp", $AboutName, '_download.lock', "$($Man.archive)", '.hfd', '.cache', 'desktop.ini', 'Thumbs.db', '.DS_Store') { if ($n) { $null = $known.Add($n) } }
    foreach ($e in [IO.Directory]::EnumerateFileSystemEntries($Folder)) {
        $n = [IO.Path]::GetFileName($e)
        if ($known.Contains($n) -or $n -match '^_(repair|sample|packing|speed-|test-)' -or $n -match '\.(old|partial|aria2(__temp)?|damaged|copying)$') { continue }
        return $true
    }
    $false
}
# Only what is complete and in its final place may move. '' = it may, otherwise why not. Every move asks this, in both directions.
function Get-MoveBar([string]$Folder, $Man) {
    foreach ($t in Get-Temps) { if (Test-Within $Folder $t) { return 'temp' } }    # also when that folder is somewhere inside the main one
    if (-not $Man -or $Man.status -ne 'complete' -or [IO.Directory]::Exists((Join-Path $Folder '.hfd'))) { return 'unfinished' }
    foreach ($f in $Man.files) { if ($f.done) { continue }; $p = Join-Path $Folder "$($f.path)"; if ([IO.File]::Exists("$p.partial") -or [IO.File]::Exists("$p.aria2")) { return 'unfinished' } }
    ''
}
# Names that must stay where they are now, because something works with them or is about to
function Get-BusyNames {
    @($script:Items | ForEach-Object { $_.Name }) + @($script:Slots.Keys) + @($script:PackNames) + @(if ($script:Packing) { $script:Packing.Name }) + @(if ($script:Keeper -and $script:Keeper.Name) { $script:Keeper.Name }) | Where-Object { $_ } | Select-Object -Unique
}
$TreeWhy = @{ unfinished = 'not finished yet'; temp = 'in the folder for unfinished downloads'; busy = 'in the download queue'; own = 'you added files of your own'; exists = 'there is a folder with that name already'; long = 'the name would become too long for Windows'; held = 'in use by another program' }
$script:TreeNote = ''; $script:TreeNo = 0    # what the last run said, and how many there were
# What organizing would do. Nothing is changed here.
function Get-TreePlan([string[]]$Busy) {
    $moves = [System.Collections.Generic.List[object]]::new(); $stay = [System.Collections.Generic.List[object]]::new(); $sorted = 0
    foreach ($root in Get-Roots) {
        foreach ($dir in Get-ItemDirs $root) {
            if (-not (Test-Same (Split-Path -Parent $dir) $root)) { $sorted++; continue }
            $man = Read-Manifest $dir
            if (-not $man) { continue }
            $name = "$($man.name)"
            $place = Get-TreePlace $name "$($man.source)"
            $to = Join-Path (Join-Path (Join-Path $root $place.Top) $place.Section) ([IO.Path]::GetFileName($dir))
            $bar = Get-MoveBar $dir $man
            $why = if ($bar) { $bar } elseif ($Busy -contains $name) { 'busy' } elseif ([IO.Directory]::Exists($to) -or [IO.File]::Exists($to)) { 'exists' } else { '' }
            if (-not $why) {
                $most = 0; foreach ($f in $man.files) { $most = [math]::Max($most, "$($f.path)".Length) }
                if ($to.Length + 1 + $most -gt 255 -and $dir.Length + 1 + $most -le 255) { $why = 'long' }
            }
            if ($why) { $stay.Add([pscustomobject]@{ name = $name; why = $why }); continue }
            $moves.Add([pscustomobject]@{ name = $name; root = $root; top = $place.Top; section = $place.Section; from = $dir; to = $to; own = (Test-OwnFiles $dir $man) })
        }
    }
    @{ moves = $moves.ToArray(); stay = $stay.ToArray(); sorted = $sorted }
}
# The same for the page and the window: per download folder the sections with their items
function Get-TreeView {
    $plan = Get-TreePlan @(Get-BusyNames)
    $order = @($TreeTops.Values)
    [ordered]@{
        count = $plan.moves.Count; own = @($plan.moves | Where-Object { $_.own }).Count; sorted = $plan.sorted; on = [bool](Get-Opt 'treeNew')
        roots = @($plan.moves | Group-Object root | ForEach-Object {
                [ordered]@{ path = $_.Name; sections = @($_.Group | Group-Object top, section | Sort-Object { $order.IndexOf($_.Group[0].top) }, { $_.Group[0].section } | ForEach-Object {
                            [ordered]@{ top = $_.Group[0].top; section = $_.Group[0].section; items = @($_.Group | Sort-Object name | ForEach-Object { [ordered]@{ name = $_.name; own = $_.own } }) } }) }
            })
        stay = @($plan.stay | Sort-Object why, name | ForEach-Object { [ordered]@{ name = $_.name; why = $TreeWhy[$_.why] } })
    }
}

# One rename on the same drive. Returns ok, or why it stays.
function Move-Place([string]$From, [string]$To) {
    $bar = Get-MoveBar $From (Read-Manifest $From)    # looked at again right before the move: a download can have started meanwhile
    if ($bar) { return $bar }
    $lock = Lock-Folder $From
    if (-not $lock) { return 'held' }
    $lock.Dispose()
    try { [IO.File]::Delete((Join-Path $From '_download.lock')) } catch { return 'held' }
    if ([IO.Directory]::Exists($To) -or [IO.File]::Exists($To)) { return 'exists' }
    for ($try = 1; ; $try++) {
        try { $null = [IO.Directory]::CreateDirectory((Split-Path -Parent $To)); [IO.Directory]::Move($From, $To); return 'ok' }
        catch { Write-Verbose "$From`: $($_.Exception.Message)"; if ($try -ge 3) { return 'held' }; Start-Sleep -Milliseconds (150 * $try) }    # a virus scanner can hold a file for a moment
    }
}
# Removes a section, and the folder around it, when nothing at all is left in it.
function Remove-EmptySection([string]$Section) {
    foreach ($d in $Section, (Split-Path -Parent $Section)) {
        try { if ([IO.Directory]::Exists($d) -and -not [IO.Directory]::GetFileSystemEntries($d).Count) { [IO.Directory]::Delete($d) } } catch { Write-Verbose "Kept: $d" }
    }
}
function Write-TreeStay($Stay) {
    foreach ($g in @($Stay) | Group-Object why) { Write-Host "  Stays, $($TreeWhy[$g.Name]): $(($g.Group.name | Sort-Object) -join ', ')" }
}
function Invoke-Organize([string[]]$Busy, [bool]$Own) {
    $plan = Get-TreePlan $Busy
    $stay = [System.Collections.Generic.List[object]]::new(); foreach ($s in $plan.stay) { $stay.Add($s) }
    $n = 0; $done = 0; $sections = @{}
    foreach ($m in $plan.moves) {
        $n++
        if (Test-Pause) { Write-Host 'Stopped. What was moved stays in the folder tree, the rest is where it was.'; break }
        Write-Status "organizing $n of $($plan.moves.Count): $($m.name)  [P] stop" ([int](100 * $n / $plan.moves.Count))
        if ($m.own -and -not $Own) { $stay.Add([pscustomobject]@{ name = $m.name; why = 'own' }); continue }
        $r = Move-Place $m.from $m.to
        if ($r -eq 'ok') { $done++; $sections[(Split-Path -Parent $m.to)] = $true } else { $stay.Add([pscustomobject]@{ name = $m.name; why = $r }); Remove-EmptySection (Split-Path -Parent $m.to) }
    }
    $script:TreeNote = "Organized $done download$(if ($done -ne 1) { 's' }) into $($sections.Count) folder$(if ($sections.Count -ne 1) { 's' }).$(if ($stay.Count) { " $($stay.Count) stayed where they were." })"
    Write-Host $script:TreeNote -ForegroundColor Green
    Write-TreeStay $stay
}
# Undo: everything from the tree goes back, side by side in its download folder. Also what was downloaded into the tree later.
function Undo-Organize([string[]]$Busy) {
    $stay = [System.Collections.Generic.List[object]]::new(); $done = 0; $n = 0
    $all = @(foreach ($root in Get-Roots) { foreach ($d in Get-ItemDirs $root) { if (-not (Test-Same (Split-Path -Parent $d) $root)) { @{ Root = $root; From = $d } } } })
    foreach ($m in $all) {
        $n++
        if (Test-Pause) { Write-Host 'Stopped. The rest is still in the folder tree.'; break }
        $leaf = [IO.Path]::GetFileName($m.From)
        Write-Status "putting back $n of $($all.Count): $leaf  [P] stop" ([int](100 * $n / $all.Count))
        $name = "$((Read-Manifest $m.From).name)"
        $r = if ($Busy -contains $name) { 'busy' } else { Move-Place $m.From (Join-Path $m.Root $leaf) }
        if ($r -eq 'ok') { $done++; Remove-EmptySection (Split-Path -Parent $m.From) } else { $stay.Add([pscustomobject]@{ name = $name; why = $r }) }
    }
    $script:TreeNote = "Put $done download$(if ($done -ne 1) { 's' }) back side by side.$(if ($stay.Count) { " $($stay.Count) stayed in the folder tree." })"
    Write-Host $script:TreeNote -ForegroundColor Green
    Write-TreeStay $stay
}
# The buttons. $New = put new downloads into the tree from now on.
function Start-Organize([string]$Do, [bool]$Own, [bool]$New) {
    if ($script:Job) { throw 'Another task is still running. Wait for it, or press Stop.' }
    $null = Set-Opt 'treeNew' ($Do -eq 'organize' -and $New)
    Save-Config    # the task and the next downloads read it from there
    $script:Shared.Extra = @{ Busy = @(Get-BusyNames); Own = $Own }
    Start-AnyJob $Do @()
    if ($Do -eq 'organize') { 'Organizing your downloads. The status log shows what happens.' } else { 'Putting your downloads back.' }
}
# A download that was running when the switch changed still has the old answer.
function Update-TreeOpt { $c = Read-Config; if ($null -ne $c.Opt.treeNew) { $null = Set-Opt 'treeNew' $c.Opt.treeNew } }
