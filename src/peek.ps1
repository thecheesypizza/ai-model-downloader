# ------------------------------------------------------------ looking ahead: which files an item has, and how fast it would come in ------------------------------------------------------------
# One worker of its own does both. A file list is asked for when you open an item; a speed test when you press the button.
# The speed test fetches a few megabytes of the largest file, measures, and throws them away.

$PeekPath = Join-Path $HOME '.ai-model-downloader-peek.json'
$PeekMost = 3000    # files kept per item
$script:Peek = $null
$script:Peeker = $null
$script:PeekUrgent = [System.Collections.Concurrent.ConcurrentQueue[object]]::new()    # file lists somebody is waiting for
$script:PeekTodo = [System.Collections.Concurrent.ConcurrentQueue[object]]::new()      # speed tests
$script:PeekAsked = [System.Collections.Generic.HashSet[string]]::new()
$script:PeekDrive = 0.0
$script:PeekAll = 0; $script:PeekDone = 0
$script:SizeDown = $false

function Import-Peek {
    $script:Peek = @{}
    if (-not [IO.File]::Exists($PeekPath)) { return }
    try {
        $all = [IO.File]::ReadAllText($PeekPath) | ConvertFrom-Json -AsHashtable
        $script:PeekDrive = [double]$all.drive
        foreach ($n in @($all.items.Keys)) { $i = $all.items[$n]; $script:Peek["$n"] = @{ At = "$($i.At)"; Files = @($i.Files); Count = [int]$i.Count; Total = [long]$i.Total; Rate = [double]$i.Rate; Busy = [bool]$i.Busy; Error = '' } }
    }
    catch { $script:Peek = @{}; Write-Verbose 'The saved file lists were not readable.' }
}
function Get-Peek([string]$Name) { if ($null -eq $script:Peek) { Import-Peek }; $script:Peek[$Name] }
function Save-Peek {
    if ($null -eq $script:Peek) { return }
    $keep = @{}; foreach ($i in $script:Items) { $p = $script:Peek[$i.Name]; if ($p -and -not $p.Error) { $keep[$i.Name] = $p } }    # what left the queue is dropped
    try { Write-Safely $PeekPath (@{ drive = $script:PeekDrive; items = $keep } | ConvertTo-Json -Depth 6 -Compress) } catch { Write-Verbose 'The file lists were not saved.' }
}

# Bytes a second over one connection, without the slow first moment. -1 = could not be measured. At most 16 MB or 4 seconds.
function Measure-Burst([string]$Url, [bool]$Auth) {
    $client = [System.Net.Http.HttpClient]::new(); $client.Timeout = [TimeSpan]::FromSeconds(20)
    try {
        $ask = [System.Net.Http.HttpRequestMessage]::new('Get', $Url)
        if ($Auth) { $null = $ask.Headers.TryAddWithoutValidation('Authorization', "Bearer $($script:Token)") }
        $answer = $client.SendAsync($ask, [System.Net.Http.HttpCompletionOption]::ResponseHeadersRead).GetAwaiter().GetResult()
        if (-not $answer.IsSuccessStatusCode) { return -1.0 }
        $s = $answer.Content.ReadAsStream(); $buffer = [byte[]]::new(262144); $sum = 0L; $w = [System.Diagnostics.Stopwatch]::StartNew(); $from = 0L; $since = 0.0
        while ($w.Elapsed.TotalSeconds -lt 4 -and $sum -lt 16MB -and -not (Test-Pause)) {
            $go = $s.ReadAsync($buffer, 0, $buffer.Length); if (-not $go.Wait(4000)) { break }; if ($go.Result -lt 1) { break }; $sum += $go.Result
            if (-not $since -and ($sum -ge 3MB -or $w.Elapsed.TotalSeconds -ge 0.8)) { $from = $sum; $since = $w.Elapsed.TotalSeconds }
        }
        $end = $w.Elapsed.TotalSeconds
        if ($since -and $end - $since -ge 0.15 -and $sum - $from -ge 200KB) { return ($sum - $from) / ($end - $since) }
        return $sum / [math]::Max(0.2, $end)
    }
    catch { return -1.0 }
    finally { $client.Dispose() }
}

# Runs in the worker until nothing is asked for any more
function Invoke-Peek($Shared) {
    $x = $Shared.Extra
    if ($x.Drive) { $x.Out.Enqueue(@{ Drive = (Measure-Drive $x.Drive 128) }) }
    while (-not $Shared.Closing) {
        $job = $null; $speed = $false
        if (-not $x.Urgent.TryDequeue([ref]$job)) { if ($Shared.Pause -or -not $x.Todo.TryDequeue([ref]$job)) { break }; $speed = $true }
        $m = $job.Model; $r = @{ Name = "$($m.Name)"; Files = @(); Count = 0; Total = 0L; Rate = 0.0; Error = ''; Speed = $speed }
        $Shared.Status = $r.Name
        try {
            if ("$($m.Source)" -like 'osx:*') { throw 'You choose the books when it starts, so the files are not known before that.' }
            $plan = @(Get-Plan $m | Where-Object { $_ -and $_.path } | Sort-Object path)
            if (-not $plan.Count) { throw 'The source shows no files for this one.' }
            $r.Count = $plan.Count; $r.Total = [long]($plan | Measure-Object size -Sum).Sum
            $r.Files = @($plan | Select-Object -First $x.Most | ForEach-Object { @{ p = "$($_.path)"; s = [long]$_.size } })
            if ($speed -and -not $Shared.Pause) {
                $big = @($plan | Sort-Object { [long]$_.size } -Descending)[0]
                $direct = Resolve-DirectUrl $big.url
                $r.Rate = if ($direct) { Measure-Burst $direct.Url ([bool]$direct.Auth) } else { -1.0 }
            }
        }
        catch { $r.Error = "$($_.Exception.Message)"; if ($speed) { $r.Rate = -1.0 } }
        $x.Out.Enqueue($r)
    }
}

function Start-Peeker {
    if ($script:Peeker -or $script:Leaving -or ($script:PeekUrgent.IsEmpty -and $script:PeekTodo.IsEmpty)) { return }
    $shared = New-Shared
    $shared.Log = $script:Shared.Log; $shared.Token = $script:Shared.Token; $shared.NoAsk = $true
    # The drive is only measured while nothing is written to it.
    $drive = if (-not $script:PeekTodo.IsEmpty -and -not $script:Slots.Count) { if ($script:Temp -and [IO.Directory]::Exists($script:Temp)) { $script:Temp } elseif ([IO.Directory]::Exists($script:Root)) { $script:Root } }
    $shared.Extra = @{ Urgent = $script:PeekUrgent; Todo = $script:PeekTodo; Out = [System.Collections.Concurrent.ConcurrentQueue[object]]::new(); Drive = "$drive"; Most = $PeekMost }
    $script:Peeker = New-Worker $shared 'peek' @()
}

# Collects what the worker found. Called several times a second.
function Update-Peek {
    if (-not $script:Peeker) { Start-Peeker; return }
    $over = $script:Peeker.Handle.IsCompleted; $r = $null
    while ($script:Peeker.Shared.Extra.Out.TryDequeue([ref]$r)) {
        if ($r.ContainsKey('Drive')) { $script:PeekDrive = [double]$r.Drive; continue }
        $old = Get-Peek $r.Name; $null = $script:PeekAsked.Remove($r.Name)
        if ($r.Speed) { $script:PeekDone++ }
        $new = @{ At = $(if ($old) { $old.At } else { '' }); Files = $r.Files; Count = $r.Count; Total = $r.Total; Rate = $(if ($old) { $old.Rate } else { 0.0 }); Busy = $(if ($old) { $old.Busy } else { $false }); Error = $r.Error }
        if ($r.Speed) { $new.Rate = $r.Rate; $new.At = (Get-Date).ToString('ddd HH:mm'); $new.Busy = [bool]$script:Slots.Count }
        if ($r.Error -and $old -and $old.Count) { $new.Files = $old.Files; $new.Count = $old.Count; $new.Total = $old.Total }
        $script:Peek[$r.Name] = $new
    }
    if (-not $over) { return }
    Close-Worker $script:Peeker
    $stopped = $script:Peeker.Shared.Pause
    if ($script:Peeker.Shared.Token) { $script:Shared.Token = $script:Peeker.Shared.Token }
    $script:Peeker = $null
    if ($stopped) { $script:PeekTodo.Clear() }
    if ($script:PeekTodo.IsEmpty -and $script:PeekAll) {
        $known = @($script:Items | ForEach-Object { $p = $script:Peek[$_.Name]; if ($p -and $p.Rate -gt 0) { $p.Rate } } | Sort-Object)
        if ($known.Count) { $script:Shared.Log.Enqueue("Speed test $(if ($stopped) { 'stopped' } else { 'finished' }): $($script:PeekDone) of $($script:PeekAll) tested. Slowest $(Format-Size ([long]$known[0]))/s, fastest $(Format-Size ([long]$known[-1]))/s.") }
        elseif (-not $stopped) { $script:Shared.Log.Enqueue('WARNING: No speed could be measured. Check the internet connection.') }
        $script:PeekAll = 0; $script:PeekDone = 0
    }
    Save-Peek
    Start-Peeker
}

# Speed test for everything that waits, in the order of the queue; pressed again it stops
function Switch-Estimate {
    if ($script:PeekAll) { $script:PeekTodo.Clear(); if ($script:Peeker) { $script:Peeker.Shared.Pause = $true } else { $script:PeekAll = 0 }; return 'Stopping the speed test.' }
    if (-not (Test-ProxyReady)) { throw 'The proxy needs its user name and password first.' }
    $list = @($script:Items | Where-Object { -not $script:Slots.ContainsKey($_.Name) -and $_.Model })
    if (-not $list.Count) { throw 'Nothing is waiting in the queue.' }
    foreach ($i in $list) { $script:PeekTodo.Enqueue(@{ Model = $i.Model }) }
    $script:PeekAll = $list.Count; $script:PeekDone = 0
    Start-Peeker
    "Testing $($list.Count) downloads, a few seconds each.$(if ($script:Slots.Count) { ' Something is downloading, so the estimates will come out lower.' })"
}

# What the estimate comes to: the slowest of source, drive and your own limit. 0 = not known.
function Get-Estimate([string]$Name) {
    $p = Get-Peek $Name
    if (-not $p -or $p.Rate -le 0) { return @{ Rate = 0.0; Why = $(if ($p -and $p.Rate -lt 0) { 'could not be tested' } else { '' }) } }
    $rate = $p.Rate; $why = "tested $($p.At)$(if ($p.Busy) { ' while others were downloading' })"
    if ($script:PeekDrive -gt 0 -and $script:PeekDrive -lt $rate) { $rate = $script:PeekDrive; $why = 'as fast as your drive writes' }
    $limit = [double]$script:LimitMBps * 1e6
    if ($limit -gt 0 -and $limit -lt $rate) { $rate = $limit; $why = 'your speed limit' }
    @{ Rate = $rate; Why = $why }
}

function Get-PeekView($View) {
    $wait = @($View | Where-Object { $_.State -in 'next', 'waiting', 'paused', 'failed' }); $known = @($wait | Where-Object { $_.Est -gt 0 })
    $sum = 0.0; foreach ($v in $known) { $sum += [math]::Max(0.0, [double]($v.Total - $v.Done)) / $v.Est }
    @{ all = $script:PeekAll; done = $script:PeekDone; known = $known.Count; waiting = $wait.Count; seconds = $sum; sizeDown = [bool]$script:SizeDown }
}
function Get-PeekText($P) {
    if (-not $P.known) { return '' }
    $h = $P.seconds / 3600
    $long = if ($h -ge 48) { "$([math]::Round($h / 24, 1)) days" } elseif ($h -ge 1) { $r = [math]::Round($h, 1); "$r hour$(if ($r -ne 1) { 's' })" } else { "$([math]::Max(1, [math]::Round($h * 60))) minutes" }
    "Estimate: about $long for $(if ($P.known -eq $P.waiting) { 'everything that waits' } else { "$($P.known) of $($P.waiting) that wait" })."
}

# ---- sorting. What is running stays on top; what has no known value goes last.
function Get-ItemSize($Item) {
    $have = $script:HaveInfo[$Item.Name]; if ($have -and $have.Total -gt 0) { return [double]$have.Total }
    $p = Get-Peek $Item.Name; if ($p -and $p.Total -gt 0) { return [double]$p.Total }
    if ("$($Item.GB)" -ne '-') { [double]$Item.GB * 1e9 } else { 0.0 }
}
function Set-QueueOrder([string]$By) {
    if ($By -notin 'size', 'fast') { throw 'Sort by size or fast.' }
    $top = @($script:Items | Where-Object { $script:Slots.ContainsKey($_.Name) }); $rest = @($script:Items | Where-Object { -not $script:Slots.ContainsKey($_.Name) })
    if ($rest.Count -lt 2) { return 'There is nothing to sort.' }
    $down = $script:SizeDown
    $rows = foreach ($i in $rest) { $v = if ($By -eq 'size') { Get-ItemSize $i } else { (Get-Estimate $i.Name).Rate }; [pscustomobject]@{ Item = $i; None = $v -le 0; Value = $(if ($By -eq 'fast' -or $down) { -$v } else { $v }) } }
    if ($By -eq 'fast' -and -not @($rows | Where-Object { -not $_.None }).Count) { throw 'Press Estimate speeds first.' }
    $rows = @($rows | Sort-Object -Stable None, Value)
    $script:Items.Clear(); foreach ($i in $top) { $script:Items.Add($i) }; foreach ($r in $rows) { $script:Items.Add($r.Item) }
    if ($By -eq 'size') { $script:SizeDown = -not $down }
    Save-Queue
    if ($By -eq 'fast') { 'Sorted: fastest first.' } elseif ($down) { 'Sorted: largest first.' } else { 'Sorted: smallest first.' }
}

# ---- the separate files of one item. From its own record once it has started, else from the source.
function Get-ItemFiles([string]$Name) {
    $item = Get-QueueItem $Name
    if (-not $item) { return @{ name = $Name; known = $true; error = 'Not in the queue any more.'; count = 0; files = @() } }
    $slot = $script:Slots[$Name]; $rows = [ordered]@{}; $count = 0
    $have = $script:HaveInfo[$Name]; $man = if ($have -and $have.Folder -and -not $have.Packed) { Read-Manifest $have.Folder }
    if ($man -and @($man.files).Count) {
        $count = @($man.files).Count
        foreach ($f in @($man.files) | Select-Object -First $PeekMost) {
            try { Assert-SafePath "$($f.path)" } catch { continue }
            $part = if ($f.done) { [long]$f.size } else { Get-Length (Join-Path $have.Folder "$($f.path).partial") }
            $rows["$($f.path)"] = @{ name = "$($f.path)"; size = [long]$f.size; have = [long]$part; state = $(if ($f.done) { 'done' } elseif ($part -gt 0) { 'part' } else { 'waiting' }) }
        }
    }
    else { $p = Get-Peek $Name; if ($p) { $count = $p.Count; foreach ($f in $p.Files) { $rows["$($f.p)"] = @{ name = "$($f.p)"; size = [long]$f.s; have = 0L; state = 'waiting' } } } }
    if ($slot) { foreach ($n in @($slot.Shared.Files.Keys)) { $f = $slot.Shared.Files[$n]; if ($f) { $rows["$n"] = @{ name = "$n"; size = [long]$f.Size; have = [long]$f.Have; state = "$($f.State)" } } }; $count = [math]::Max($count, $rows.Count) }
    $error1 = "$((Get-Peek $Name).Error)"
    if (-not $rows.Count -and -not $error1 -and $item.Model -and $script:PeekAsked.Add($Name)) { $script:PeekUrgent.Enqueue(@{ Model = $item.Model }); Start-Peeker }
    @{ name = $Name; known = [bool]($rows.Count -or $error1); error = $(if ($rows.Count) { '' } else { $error1 }); count = $count; files = @($rows.Values) }
}
$PartWords = @{ done = 'finished'; part = 'part downloaded'; active = 'downloading'; checking = 'checking'; joining = 'joining' }
function Get-PartsText($P) {
    if (-not $P.known) { return 'Looking up the files...' }
    if ($P.error) { return "The files could not be looked up: $($P.error)" }
    $lines = foreach ($f in $P.files | Select-Object -First 500) { $w = $PartWords[$f.state]; "$($f.name)   $(Format-Size $f.size)$(if ($w) { ", $w" })$(if ($f.state -in 'part', 'active' -and $f.size -gt 0) { ' {0:N0}%' -f (100 * $f.have / $f.size) })" }
    if ($P.count -gt 500) { $lines = @($lines) + "and $($P.count - 500) more" }
    $lines -join "`n"
}

