# ------------------------------------------------------------ llama.cpp: one list with every model it can open ------------------------------------------------------------
# llama.cpp only looks in one folder and one level below it. The downloads lie deeper (type, section, model), so it finds none of them.
# This writes a list with the place of every model (llama.cpp calls it a preset file) and starts llama.cpp with it. Nothing is moved or copied.

$LlamaIni = Join-Path $HOME '.ai-model-downloader-llama.ini'       # the list that llama.cpp reads
$LlamaPath = Join-Path $HOME '.ai-model-downloader-llama.json'     # what is in it, for the screen, and which llama.cpp was started
$LlamaKeys = 'model', 'mmproj', 'shard', 'embeddings', 'reranking' # written by this app. Every other line in the list is your own and stays.
$LlamaPort = 9931
# GGUF files of picture, video and sound models. They have the same ending, but llama.cpp cannot use them.
$PictureArch = '^(flux\d*|sd\d.*|sdxl|stable.?diffusion|aura.*|hidream.*|cosmos.*|ltx.*|hyvid|hunyuan.?(video|image).*|wan.*|lumina.*|z.?image.*|qwen.?image.*|chroma.*|krea.*|mochi.*|minimax.?h3.*|omnigen.*|pig|ace.?step.*)$'

# The start of a GGUF file says what is in it. Only that part is read, never the model itself.
function Read-GgufInfo([string]$Path) {
    $info = @{ ok = $false; arch = ''; type = ''; pooling = -1 }
    try {
        $fs = [IO.FileStream]::new($Path, [IO.FileMode]::Open, [IO.FileAccess]::Read, [IO.FileShare]'ReadWrite, Delete', 65536)
        try {
            $r = [IO.BinaryReader]::new($fs)
            if ($r.ReadUInt32() -ne 0x46554747 -or $r.ReadUInt32() -lt 2) { return $info }
            $null = $r.ReadUInt64(); $count = $r.ReadUInt64()
            $size = @{ 0 = 1; 1 = 1; 2 = 2; 3 = 2; 4 = 4; 5 = 4; 6 = 4; 7 = 1; 10 = 8; 11 = 8; 12 = 8 }
            $text = { $n = $r.ReadUInt64(); if ($n -gt 16MB) { throw 'Not a GGUF file.' }; [Text.Encoding]::UTF8.GetString($r.ReadBytes([int]$n)) }
            for ($i = 0; $i -lt $count -and $i -lt 2000; $i++) {
                $key = & $text; $kind = [int]$r.ReadUInt32()
                if ($key -like 'tokenizer.*' -and $info.arch) { break }    # word lists: long, and nothing in them is needed
                $value = $null
                if ($kind -eq 8) { $value = & $text }
                elseif ($kind -eq 9) {
                    $of = [int]$r.ReadUInt32(); $n = $r.ReadUInt64()
                    if ($of -eq 8) { for ($j = 0; $j -lt $n; $j++) { $null = & $text } } elseif ($size[$of]) { $null = $fs.Seek([long]$n * $size[$of], [IO.SeekOrigin]::Current) } else { break }
                }
                elseif ($kind -in 4, 5) { $value = $r.ReadUInt32() }
                elseif ($size[$kind]) { $null = $fs.Seek($size[$kind], [IO.SeekOrigin]::Current) } else { break }
                if ($key -eq 'general.architecture') { $info.arch = "$value" } elseif ($key -eq 'general.type') { $info.type = "$value" } elseif ($key -like '*.pooling_type') { $info.pooling = [int]$value }
            }
            $info.ok = [bool]$info.arch
        }
        finally { $fs.Dispose() }
    }
    catch { Write-Verbose "$Path : $($_.Exception.Message)" }
    $info
}

# Everything one download adds to the list: @{ Rows; Why }. Why says in a few words what llama.cpp cannot do with it.
function Get-LlamaRows($Item, $Model) {
    $no = { param($why) @{ Rows = @(); Why = $why } }
    $gb = "$($Model.Name) $($Model.Source) $($Model.Files)" -match '(?i)gguf'
    if ($Item.Packed) { return (& $no 'Packed to save space. Unpack it first.') }
    $files = @(try { [IO.Directory]::EnumerateFiles($Item.Folder, '*.gguf', [IO.EnumerationOptions]@{ RecurseSubdirectories = $true; IgnoreInaccessible = $true; MatchCasing = 'CaseInsensitive' }) } catch { return (& $no 'Its folder cannot be read right now.') }) | Sort-Object
    if (-not $files.Count) { return (& $no $(if ($gb) { 'Its GGUF file is missing.' } else { 'Not a GGUF model. llama.cpp opens GGUF files only.' })) }
    $eyes = @(); $tables = @(); $main = [ordered]@{}
    foreach ($f in $files) {
        $leaf = [IO.Path]::GetFileName($f); $rel = $f.Substring($Item.Folder.Length).Replace('\', '/')
        if ($leaf -match '(?i)mmproj') { $eyes += $f; continue }
        if ($leaf -match '(?i)(^|[-_.])(ngram|ple|engram)[-_.]') { $tables += $f; continue }
        if ($rel -match $HelperFile) { continue }
        $key = $f -replace '-\d{5}-of-\d{5}(?=\.gguf$)', ''
        if (-not $main.Contains($key)) { $main[$key] = @() }; $main[$key] += $f
    }
    $rows = @(); $why = ''
    foreach ($key in $main.Keys) {
        $parts = @($main[$key]); $first = $parts[0]; $shard = ''
        if ($first -match '-\d{5}-of-(\d{5})\.gguf$') {
            $need = [int]$Matches[1]; $first = @($parts | Where-Object { $_ -match '-00001-of-' })[0]
            if (-not $first -or $parts.Count -lt $need) { if ($first -and $tables.Count) { $shard = $tables[0] } else { $why = "Only $($parts.Count) of its $need parts are here."; continue } }
        }
        $info = Read-GgufInfo $first
        if (-not $info.ok) { $why = 'Its GGUF file is damaged or of a kind that is not known.'; continue }
        if ($info.type -eq 'mmproj' -or $info.arch -eq 'clip') { $eyes += $first; continue }
        if ($info.type -eq 'adapter') { $why = 'An add-on for another model. It does not run alone.'; continue }
        if ($info.arch -match $PictureArch -or ($Model -and $info.arch -notmatch '^(qwen|llama|gemma)' -and (Test-Picture $Model))) { $why = 'Makes pictures or video. Open it in ComfyUI.'; continue }
        if (@($first, $shard) -match '[;#\r\n]') { $why = 'Its folder or file name has a ; or # in it, which llama.cpp cannot read.'; continue }
        $use = if ($info.pooling -eq 4 -or "$($Item.Name)" -match '(?i)rerank') { 'rank' } elseif ($info.pooling -ge 1 -or $info.arch -match '(?i)bert|embed') { 'search' } else { 'chat' }
        $rows += @{ base = [IO.Path]::GetFileNameWithoutExtension($key); model = $first; shard = $shard; use = $use; arch = $info.arch; size = [long](@($parts | ForEach-Object { [IO.FileInfo]::new($_).Length }) | Measure-Object -Sum).Sum; eyes = '' }
    }
    if (-not $rows.Count) { return (& $no $(if ($why) { $why } else { 'Only add-on files of a model, not the model itself.' })) }
    # The file that lets it see pictures: the best one that is there
    $eye = @($eyes | Where-Object { $_ -notmatch '[;#]' } | Sort-Object { $_ -notmatch '(?i)[-_.]b?f16' }, { $_ })[0]
    $label = ("$($Item.Name)" -replace '\[', '(' -replace '\]', ')' -replace ':', ' -' -replace '[\r\n]', ' ').Trim()
    foreach ($r in $rows) { $r.name = if ($rows.Count -gt 1) { "$label, $($r.base -replace '[\[\]:]', ' ')" } else { $label }; if ($eye -and $r.use -eq 'chat') { $r.eyes = $eye } }
    @{ Rows = $rows; Why = '' }
}

# The list as it is now: section name => its lines
function Read-LlamaIni {
    $all = [ordered]@{}; $at = ''
    if (-not [IO.File]::Exists($LlamaIni)) { return $all }
    foreach ($line in [IO.File]::ReadAllLines($LlamaIni)) {
        if ($line -match '^\s*\[\s*([^\]]+?)\s*\]') { $at = $Matches[1]; $all[$at] = [System.Collections.Generic.List[string]]::new() }
        elseif ($at -and $line.Trim()) { $all[$at].Add($line.TrimEnd()) }
    }
    $all
}
function Get-IniValue($Lines, [string]$Key) { foreach ($l in $Lines) { if ($l -match "^\s*$Key\s*=\s*(.*)$") { return $Matches[1].Trim() } }; '' }

# Writes the list new. $Items: the downloads (Name, Status, Folder, Packed). $Roots: the download folders.
function Update-LlamaList($Items, [string[]]$Roots) {
    $rows = @(); $left = @(); $by = @{}; foreach ($m in $Models) { $by[$m.Name] = $m }
    foreach ($i in @($Items | Where-Object { $_.Status -eq 'complete' } | Sort-Object Name)) {
        $m = $by["$($i.Name)"]
        if ($m -and $m.Kind -in 'software', 'knowledge') { continue }
        $r = Get-LlamaRows $i $m
        $rows += $r.Rows; if ($r.Why) { $left += @{ name = "$($i.Name)"; why = $r.Why } }
    }
    $old = Read-LlamaIni; $was = Read-LlamaState; $before = @($was.rows | ForEach-Object { "$($_.name)" }); $seen = @{}
    $out = [System.Collections.Generic.List[string]]::new()
    $out.Add('; The models of the AI Model Downloader, for llama.cpp. The app writes this list new when your downloads change.')
    $out.Add('; Your own lines stay, for example   ctx-size = 32768   below a model, or below [*] for all models.'); $out.Add('version = 1')
    if ($old.Contains('*')) { $out.Add(''); $out.Add('[*]'); $out.AddRange([string[]]@($old['*'])) }
    foreach ($r in $rows) {
        $n = $r.name; for ($k = 2; $seen[$n]; $k++) { $n = "$($r.name) ($k)" }; $r.name = $n; $seen[$n] = $true
        $out.Add(''); $out.Add("[$n]"); $out.Add("model = $($r.model)")
        if ($r.eyes) { $out.Add("mmproj = $($r.eyes)") }
        if ($r.shard) { $out.Add("shard = $($r.shard)") }
        if ($r.use -eq 'search') { $out.Add('embeddings = true') } elseif ($r.use -eq 'rank') { $out.Add('reranking = true') }
        if ($old.Contains($n)) { foreach ($l in $old[$n]) { if ($l -notmatch "^\s*($($LlamaKeys -join '|'))\s*=") { $out.Add($l) } } }
    }
    # Models that you added to the list yourself, from other folders
    foreach ($n in $old.Keys) {
        if ($n -eq '*' -or $seen[$n] -or $before -contains $n) { continue }
        $path = Get-IniValue $old[$n] 'model'; if ($path -and @($Roots | Where-Object { $_ -and $path.StartsWith($_, [StringComparison]::OrdinalIgnoreCase) }).Count) { continue }
        $out.Add(''); $out.Add("[$n]"); $out.AddRange([string[]]@($old[$n]))
    }
    $text = ($out -join "`n") + "`n"
    $new = -not [IO.File]::Exists($LlamaIni) -or [IO.File]::ReadAllText($LlamaIni) -cne $text
    if ($new) { Write-Safely $LlamaIni $text }
    $names = @($rows | ForEach-Object { $_.name })
    $was.rows = @($rows | ForEach-Object { @{ name = $_.name; use = $_.use; sees = [bool]$_.eyes; size = $_.size } }); $was.left = $left; $was.at = (Get-Date -Format 'yyyy-MM-dd HH:mm')
    Save-LlamaState $was
    $told = if ($new) { Send-LlamaReload } else { $true }
    $plus = @($names | Where-Object { $before -notcontains $_ }).Count; $minus = @($before | Where-Object { $names -notcontains $_ }).Count
    $text = "$($rows.Count) model$(if ($rows.Count -ne 1) { 's are' } else { ' is' }) in the llama.cpp list$(if ($before.Count -and ($plus -or $minus)) { ' (' + (@($(if ($plus) { "$plus new" }), $(if ($minus) { "$minus gone" })) -ne $null -join ', ') + ')' })."
    @{ Text = $(if ($told) { $text } else { "$text Stop and start llama.cpp to see the change." }); Changed = [bool]($plus -or $minus) }
}

# ---- which llama.cpp is here, and is it running
function Read-LlamaState {
    $s = @{ rows = @(); left = @(); at = ''; pid = 0; started = ''; port = 0; exe = $null }
    if ([IO.File]::Exists($LlamaPath)) { try { $d = [IO.File]::ReadAllText($LlamaPath) | ConvertFrom-Json -AsHashtable; foreach ($k in @($s.Keys)) { if ($null -ne $d[$k]) { $s[$k] = $d[$k] } } } catch { Write-Verbose 'llama.cpp record not readable.' } }
    $s
}
function Save-LlamaState($S) { Write-Safely $LlamaPath ($S | ConvertTo-Json -Depth 5 -Compress) }
# The start time belongs to it, because Windows gives a number to another program later.
function Get-LlamaProcess($S) {
    if (-not [int]$S.pid) { return }
    try { $p = [System.Diagnostics.Process]::GetProcessById([int]$S.pid); if ($p.ProcessName -like 'llama-server*' -and [math]::Abs($p.StartTime.ToUniversalTime().Ticks - [long]$S.started) -lt 100000000) { return $p } } catch { Write-Verbose 'llama.cpp is not running.' }
}
function Send-LlamaReload {
    $s = Read-LlamaState; if (-not (Get-LlamaProcess $s)) { return $true }
    try { $null = Invoke-RestMethod -Uri "http://127.0.0.1:$($s.port)/models?reload=1" -TimeoutSec 20 -NoProxy; $true } catch { Write-Verbose $_.Exception.Message; $false }
}
# Copies of llama.cpp on this PC. One that uses the graphics card comes first, then the newest.
function Find-Llama {
    $exe = if ($IsWindows) { 'llama-server.exe' } else { 'llama-server' }; $dirs = @()
    $mine = Join-Path $ToolDir 'llama'; if ([IO.Directory]::Exists($mine)) { $dirs += $mine; $dirs += [IO.Directory]::GetDirectories($mine) }
    $tops = @($script:Root, $(if ($script:Root) { Split-Path -Parent $script:Root }), $HOME, (Join-Path $HOME 'Downloads'))
    if ($IsWindows) {
        $tops += @([IO.DriveInfo]::GetDrives() | Where-Object { $_.IsReady -and $_.DriveType -eq 'Fixed' } | ForEach-Object { $_.RootDirectory.FullName })
        $tops += $env:ProgramFiles, (Join-Path $env:LOCALAPPDATA 'Programs'), (Join-Path $env:LOCALAPPDATA 'Microsoft\WinGet\Packages')
    }
    foreach ($t in $tops | Where-Object { $_ } | Select-Object -Unique) { try { $dirs += [IO.Directory]::GetDirectories($t, '*llama*') } catch { Write-Verbose "Not looked through: $t" } }
    $have = $script:HaveInfo['llama.cpp']; if ($have -and $have.Folder) { $dirs += $have.Folder }
    $found = @(foreach ($d in $dirs | Select-Object -Unique) {
            foreach ($sub in '', 'bin', 'build/bin', 'build/bin/Release') { $f = Join-Path $d $sub $exe; if ([IO.File]::Exists($f)) { $f; break } }
        }) + @(Get-Command -Name $exe -CommandType Application -ErrorAction SilentlyContinue | ForEach-Object { $_.Source })
    foreach ($f in $found | Select-Object -Unique) {
        $dir = Split-Path -Parent $f; $gpu = ''
        foreach ($g in @('cuda', 'NVIDIA card'), @('vulkan', 'graphics card'), @('hip', 'AMD card'), @('sycl', 'Intel card')) { if (@([IO.Directory]::GetFiles($dir, "*ggml-$($g[0])*")).Count) { $gpu = $g[1]; break } }
        [pscustomobject]@{ path = $f; gpu = $gpu; build = $(if ($f -match '(?i)[\\/-]b(\d{4,6})(?=[\\/-])') { [int]$Matches[1] } else { 0 }) }
    }
}
function Select-Llama { @(Find-Llama | Sort-Object { -not $_.gpu }, { - $_.build })[0] }

# The Vulkan build works with NVIDIA, AMD and Intel cards. It goes into a folder of its own, other copies stay as they are.
function Get-LlamaRelease {
    # The Windows files are in the numbered builds, not in the newest finished release.
    foreach ($r in Invoke-RestMethod -Uri 'https://api.github.com/repos/ggml-org/llama.cpp/releases?per_page=15' -Headers @{ 'User-Agent' = 'ai-model-downloader' } -TimeoutSec 60 | ForEach-Object { $_ }) {
        $asset = $r.assets | Where-Object { $_.name -match '^llama-.*bin-win-vulkan-x64\.zip$' } | Select-Object -First 1
        if ($asset -and "$($r.tag_name)" -match '^b\d+$' -and "$($asset.browser_download_url)".StartsWith('https://github.com/ggml-org/llama.cpp/releases/download/')) { return @{ Tag = "$($r.tag_name)"; Asset = $asset } }
    }
    throw 'No Windows version of llama.cpp was found. Get it from https://github.com/ggml-org/llama.cpp/releases'
}
function Install-Llama($Release) {
    $dir = Join-Path $ToolDir 'llama' $Release.Tag; $exe = Join-Path $dir 'llama-server.exe'
    if ([IO.File]::Exists($exe)) { return $exe }
    $work = "$dir.new"; if ([IO.Directory]::Exists($work)) { [IO.Directory]::Delete($work, $true) }
    $null = [IO.Directory]::CreateDirectory($work); $zip = "$dir.zip"
    try {
        Write-Status "fetching llama.cpp $($Release.Tag)"
        Invoke-WebRequest -Uri $Release.Asset.browser_download_url -OutFile $zip -MaximumRetryCount 3 -RetryIntervalSec 3
        $digest = "$($Release.Asset.digest)" -replace '^sha256:', ''
        if (-not $digest -or (Get-FileHash -LiteralPath $zip -Algorithm SHA256).Hash -ne $digest) { throw 'llama.cpp does not match the checksum GitHub lists; not used.' }
        [IO.Compression.ZipFile]::ExtractToDirectory($zip, $work)
        $got = Get-ChildItem -LiteralPath $work -Recurse -File -Filter 'llama-server.exe' | Select-Object -First 1
        if (-not $got) { throw 'The download of llama.cpp has no llama-server.exe in it.' }
        if ([IO.Directory]::Exists($dir)) { [IO.Directory]::Delete($dir, $true) }
        [IO.Directory]::Move($got.DirectoryName, $dir)
    }
    finally { if ([IO.File]::Exists($zip)) { [IO.File]::Delete($zip) }; if ([IO.Directory]::Exists($work)) { [IO.Directory]::Delete($work, $true) } }
    $exe
}

# Starts llama.cpp with the list. Only this PC can reach it, and other web sites in your browser cannot talk to it.
function Get-LlamaArguments([int]$Port) { '--models-preset', $LlamaIni, '--models-max', '1', '--host', '127.0.0.1', '--port', "$Port", '--cors-origins', 'localhost' }
function Start-Llama {
    $s = Read-LlamaState
    if (Get-LlamaProcess $s) { return "http://127.0.0.1:$($s.port)/" }
    $llama = Select-Llama; if (-not $llama) { throw 'llama.cpp was not found on this PC. Press Get llama.cpp first.' }
    $port = 0
    foreach ($p in $LlamaPort..($LlamaPort + 30)) { try { $l = [System.Net.Sockets.TcpListener]::new([System.Net.IPAddress]::Loopback, $p); $l.Start(); $l.Stop(); $port = $p; break } catch { Write-Verbose "Port $p is taken." } }
    if (-not $port) { throw 'No free port for llama.cpp.' }
    $from = [DateTime]::Now.AddSeconds(-2); $words = Get-LlamaArguments $port; $name = [IO.Path]::GetFileNameWithoutExtension($llama.path)
    if ($IsWindows) {
        # Through Explorer, so that llama.cpp does not get the administrator rights of this app.
        $file = Join-Path $HOME '.ai-model-downloader-llama.cmd'
        $line = (@($llama.path) + $words | ForEach-Object { "`"$($_ -replace '%', '%%')`"" }) -join ' '
        [IO.File]::WriteAllText($file, "@echo off`r`nchcp 65001 >nul`r`ntitle llama.cpp - closing this window stops it`r`n$line`r`nif errorlevel 1 pause`r`n", [Text.UTF8Encoding]::new($false))
        if (Test-Admin) { Start-Process -FilePath (Join-Path $env:SystemRoot 'explorer.exe') -ArgumentList "`"$file`"" } else { Start-Process -FilePath $file }
    }
    else { $log = Join-Path ([IO.Path]::GetTempPath()) "llama-$PID"; $null = Start-Process -FilePath $llama.path -ArgumentList @($words | ForEach-Object { "`"$_`"" }) -RedirectStandardOutput "$log.out" -RedirectStandardError "$log.err" -PassThru }
    Write-Status 'starting llama.cpp'
    $watch = [System.Diagnostics.Stopwatch]::StartNew()
    while ($watch.Elapsed.TotalSeconds -lt 90) {
        Start-Sleep -Milliseconds 400
        # The first one that was started is the one that answers. It starts another one for each model.
        $p = @([System.Diagnostics.Process]::GetProcessesByName($name) | Where-Object { try { $_.StartTime -ge $from -and $_.MainModule.FileName -eq $llama.path } catch { $false } } | Sort-Object StartTime)[0]
        try { $ok = "$((Invoke-RestMethod -Uri "http://127.0.0.1:$port/health" -TimeoutSec 3 -NoProxy).status)" -eq 'ok' } catch { $ok = $false }
        if ($ok -and $p) {
            $s = Read-LlamaState; $s.pid = $p.Id; $s.started = $p.StartTime.ToUniversalTime().Ticks.ToString(); $s.port = $port; $s.exe = $llama; Save-LlamaState $s
            return "http://127.0.0.1:$port/"
        }
        if ($watch.Elapsed.TotalSeconds -gt 20 -and -not $p) { break }
    }
    throw 'llama.cpp did not start. Its own black window says why.'
}
function Stop-Llama {
    $s = Read-LlamaState; $p = Get-LlamaProcess $s
    if (-not $p) { return 'llama.cpp is not running.' }
    $p.Kill($true); $null = $p.WaitForExit(5000); $s.pid = 0; Save-LlamaState $s
    'llama.cpp is stopped.'
}

# ---- in the app: one thing at a time in the background, so nothing waits for a slow drive
$script:LlamaWork = $null; $script:LlamaTodo = [System.Collections.Generic.List[string]]::new()
$script:LlamaNo = 0; $script:LlamaNote = ''; $script:LlamaExe = $null; $script:LlamaLooked = $false
$script:LlamaSeen = $null; $script:LlamaSign = $null; $script:LlamaAt = [DateTime]::MaxValue; $script:LlamaState = $null
function Invoke-LlamaJob($Shared) {
    $x = $Shared.Extra; $script:HaveInfo = @{}; foreach ($i in $x.Items) { $script:HaveInfo[$i.Name] = $i }
    $r = @{ Do = $x.Do; Text = ''; Open = ''; Exe = $null; Quiet = $false }
    try {
        if ($x.Do -in 'update', 'auto') { $u = Update-LlamaList $x.Items $x.Roots; $r.Text = $u.Text; $r.Quiet = $x.Do -eq 'auto' -and -not $u.Changed }
        elseif ($x.Do -eq 'start') { if (-not [IO.File]::Exists($LlamaIni)) { $null = Update-LlamaList $x.Items $x.Roots }; $r.Open = Start-Llama; $r.Text = 'llama.cpp is running. Its chat page opens in your browser. Choose a model next to the message box there.' }
        elseif ($x.Do -eq 'stop') { $r.Text = Stop-Llama }
        elseif ($x.Do -eq 'get') { $release = Get-LlamaRelease; $null = Install-Llama $release; $r.Text = "llama.cpp $($release.Tag) for your graphics card is ready.$(if (Get-LlamaProcess (Read-LlamaState)) { ' Stop and start llama.cpp to use it.' })" }
    }
    catch { $r.Text = $_.Exception.Message; $r.Bad = $true }
    try { $r.Exe = Select-Llama } catch { Write-Verbose $_.Exception.Message }
    $Shared.Result = $r
}
function Request-Llama([string]$What) {
    if ($What -notin 'update', 'auto', 'start', 'stop', 'get') { throw 'That is not possible.' }
    if (-not $script:LlamaTodo.Contains($What) -and -not ($script:LlamaWork -and $script:LlamaWork.Do -eq $What)) { $script:LlamaTodo.Add($What) }
    Update-Llama
}
# At every tick. True = there is something new to show.
function Update-Llama {
    $news = $false
    if ($script:LlamaWork -and $script:LlamaWork.Handle.IsCompleted) {
        $r = $script:LlamaWork.Shared.Result; Close-Worker $script:LlamaWork; $script:LlamaWork = $null; $script:LlamaState = $null; $news = $true
        if ($r) {
            $script:LlamaExe = $r.Exe; $script:LlamaLooked = $true
            if (-not $r.Quiet) { $script:LlamaNote = $r.Text; $script:LlamaNo++; $script:Shared.Log.Enqueue($r.Text) }
            if ($r.Open) { Open-Page $r.Open }
        }
    }
    # Something finished, moved or was deleted: the list follows by itself a few seconds later.
    if (-not [object]::ReferenceEquals($script:LlamaSeen, $script:HaveInfo) -and $script:HaveInfo.Count) {
        $script:LlamaSeen = $script:HaveInfo
        $sign = (@($script:HaveInfo.Values | Where-Object { $_.Status -eq 'complete' } | ForEach-Object { "$($_.Name)|$($_.Folder)|$($_.Packed)|$($_.Have)" }) | Sort-Object) -join "`n"
        if ($sign -ne $script:LlamaSign) { $script:LlamaSign = $sign; $script:LlamaAt = [DateTime]::UtcNow.AddSeconds(5) }
    }
    if ([DateTime]::UtcNow -gt $script:LlamaAt) { $script:LlamaAt = [DateTime]::MaxValue; if (-not $script:LlamaTodo.Contains('auto')) { $script:LlamaTodo.Add('auto') } }
    if (-not $script:LlamaWork -and $script:LlamaTodo.Count -and -not $script:Leaving) {
        $what = $script:LlamaTodo[0]; $script:LlamaTodo.RemoveAt(0)
        $shared = New-Shared; $shared.Log = $script:Shared.Log; $shared.NoAsk = $true
        $shared.Extra = @{ Do = $what; Items = @($script:HaveInfo.Values | Select-Object Name, Status, Folder, Packed); Roots = @(Get-Roots) }
        $script:LlamaWork = New-Worker $shared 'llama' @(); $script:LlamaWork.Do = $what; $news = $true
    }
    $news
}
function Get-LlamaView {
    $script:LlamaState = Read-LlamaState
    $s = $script:LlamaState; $exe = $script:LlamaExe; $on = [bool](Get-LlamaProcess $s)
    [ordered]@{ on = $on; address = $(if ($on) { "http://127.0.0.1:$($s.port)/" } else { '' }); at = "$($s.at)"; rows = @($s.rows); left = @($s.left); list = $LlamaIni; looked = $script:LlamaLooked
        exe = $(if ($exe) { "$($exe.path)" } else { '' }); gpu = $(if ($exe) { "$($exe.gpu)" } else { '' }); build = $(if ($exe) { [int]$exe.build } else { 0 }); state = (Get-LlamaState) }
}
$LlamaBusy = @{ update = 'Updating the list...'; auto = 'Updating the list...'; start = 'Starting llama.cpp...'; stop = 'Stopping llama.cpp...'; get = 'Fetching llama.cpp...' }
function Get-LlamaState { [ordered]@{ no = $script:LlamaNo; note = $script:LlamaNote; busy = $(if ($script:LlamaWork) { "$($LlamaBusy[$script:LlamaWork.Do])" } else { '' }); at = "$(if ($script:LlamaState) { $script:LlamaState.at })" } }
# Which llama.cpp this is, in a sentence
function Get-LlamaText($V) {
    if (-not $V.looked) { 'Looking for llama.cpp on this PC...' }
    elseif (-not $V.exe) { 'llama.cpp was not found on this PC. Get it with the button below.' }
    elseif ($V.gpu) { "It uses your $($V.gpu). $(if ($V.build) { "Build $($V.build), " })$($V.exe)" }
    else { "This copy uses only the processor, which is slow for larger models. $($V.exe)" }
}

# From the command line, or by Send Models to llama.cpp.cmd and Start llama.cpp.cmd
function Invoke-LlamaCommand([string]$What) {
    Update-HaveInfo
    if ($What -eq 'get') { $r = Get-LlamaRelease; $null = Install-Llama $r; Write-Host "llama.cpp $($r.Tag) for your graphics card is ready." -ForegroundColor Green; return }
    if ($What -eq 'stop') { Write-Host (Stop-Llama); return }
    $u = Update-LlamaList @($script:HaveInfo.Values) @(Get-Roots); $s = Read-LlamaState
    Write-Host "`n$($u.Text)" -ForegroundColor Green
    foreach ($r in $s.rows) { Write-Host "  $($r.name)" }
    if (@($s.left).Count) { Write-Host "`nNot in the list:" -ForegroundColor Yellow; foreach ($g in $s.left | Group-Object { $_.why }) { Write-Host "  $($g.Count): $($g.Name)" } }
    if ($What -eq 'start') { $a = Start-Llama; Write-Host "`nllama.cpp is running: $a" -ForegroundColor Green; Open-Page $a }
    else { Write-Host "`nThe list: $LlamaIni" -ForegroundColor DarkGray }
}
