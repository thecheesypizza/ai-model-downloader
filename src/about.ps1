# ------------------------------------------------------------ what an item is: the second hover box ------------------------------------------------------------
# Four parts: a short description written for this app (it comes with the program and works offline), what the version means, which
# programs it needs with a mark for what is on this PC already, and the maker's own summary, fetched once and then kept.

$AboutPath = Join-Path $HOME '.ai-model-downloader-about.json'
$FamilyText = @{
    model = @'
#ABOUT-MODELS#
'@
    other = @'
#ABOUT-OTHER#
'@
}
$script:Families = $null; $script:FamilyOf = @{}
function Get-FamilyText($m) {
    if ($null -eq $script:Families) {
        $script:Families = @{}
        foreach ($k in $FamilyText.Keys) {
            $script:Families[$k] = @(foreach ($line in $FamilyText[$k] -split "`r?`n") {
                    if (-not $line -or $line[0] -eq '#') { continue }
                    $at = $line.IndexOf(' => '); [pscustomobject]@{ Find = [regex]::new($line.Substring(0, $at), 'IgnoreCase, CultureInvariant'); Text = $line.Substring($at + 4) }
                })
        }
    }
    $isModel = $m.Kind -notin 'software', 'knowledge'; $key = "$($m.Kind)|$($m.Name)|$($m.Source)"
    if ($script:FamilyOf.ContainsKey($key)) { return $script:FamilyOf[$key] }
    $look = if ($isModel) { "$($m.Name) | $($m.Source)" } else { "$($m.Name)" }; $text = ''
    foreach ($f in $script:Families[$(if ($isModel) { 'model' } else { 'other' })]) { if ($f.Find.IsMatch($look)) { $text = $f.Text; break } }
    $script:FamilyOf[$key] = $text
    $text
}
# New finds and links that belong to no known family still say what kind of thing they are.
function Get-WhatText($m) {
    $t = Get-FamilyText $m; if ($t) { return $t }
    $owner = if ($m.Source -match '^(gh:|data:)?([\w.-]+)/[\w.-]+$') { $Matches[2] } else { '' }
    $what = switch -Regex ("$($m.Source)") { '^gh:' { 'A project on GitHub'; break } '^data:' { 'A collection of data'; break } '^(web|file|dir|zim|osx):' { 'A download'; break } default { 'A model' } }
    $use = "$($m.Use)".Trim()
    "$what$(if ($owner) { " by $owner" })$(if ($use -and $use -notin 'Model', 'Chat', '-') { ", for: $($use.Substring(0, 1).ToLowerInvariant() + $use.Substring(1))" } elseif ($use -eq 'Chat') { ' for chat' })."
}

# ---- what the words in the name mean
function Test-Shrunk($m) { "$($m.Name) $($m.Source) $($m.Files)" -match '(?i)gguf' }
# Makes or changes pictures and video, so it belongs into a paint program and not into a chat app
function Test-Picture($m) {
    $n = "$($m.Name)"
    ("$($m.Use) $($m.Category)" -match '(?i)\b(images?|video|picture|controlnets)\b' -and "$($m.Use)" -notmatch '(?i)vision|chat|3D|search|caption|ocr|upscal|classif|cut-outs|background|detect|depth|segment') -or $n -match '(?i)^(flux|wan ?2|ltx|z-image|qwen-image|minimax-h3|stable.diffusion|sdxl)|\blora\b'
}
function Get-VersionLines($m) {
    if ($m.Kind -in 'software', 'knowledge') { return }
    $all = "$($m.Name) $($m.Source) $($m.Files)"; $name = "$($m.Name)"
    if ($all -match '(?i)abliterat|uncensor|heretic|unbound|obliterat|\bcrack\b|decensor') {
        $by = ("$($m.Source)" -split '/')[0]
        "Uncensored or abliterated: somebody$(if ($by -and $by -notin $QuantMakers) { " ($by)" }), not the original maker, removed its habit of refusing. It answers more openly, and is also more often wrong or harmful."
    }
    if ($name -match '(?i)\blora\b') { 'LoRA: a small add-on, not a complete model.' }
    if ((Test-Shrunk $m) -and (Test-Picture $m)) { 'GGUF: packed so that it needs less video memory. ComfyUI opens it with an add-on.' }
    elseif (Test-Shrunk $m) { 'GGUF: packed for programs such as LM Studio and Ollama, and able to use graphics card and normal memory together.' }
    elseif ($name -match '(?i)comfyui' -or $m.Source -match '^(?i)Comfy-Org/') { 'ComfyUI: the files are ready for the model folders of ComfyUI.' }
    elseif ($name -match '(?i)\boriginal\b' -and $m.Unc) { 'Original: the full weights of this version, not shrunk. Best quality and largest size.' }
    elseif ($name -match '(?i)\boriginal\b') { 'Original: the full weights as the maker published them. Best quality, largest size, and the starting point for every other version.' }
    $q = if ("$name $($m.Files)" -match '(?i)(?<![a-z0-9])(?:UD-)?I?Q(\d)(?:_|\b)') { [int]$Matches[1] } else { 0 }
    if ($q -ge 8) { 'Q8: shrunk to about half, with almost no loss.' }
    elseif ($q -in 5, 6) { "Q$($q): shrunk to about a third, with very little loss." }
    elseif ($q -eq 4) { 'Q4: shrunk to about a quarter, with a small loss. The usual choice.' }
    elseif ($q -eq 3) { 'Q3: strongly shrunk so that it fits. You can notice the loss.' }
    elseif ($q -in 1, 2) { "Q$($q): shrunk as far as it goes. Clearly weaker than the original." }
    elseif ($name -match '(?i)nvfp4') { 'NVFP4: shrunk to about a quarter in a format that the newest NVIDIA cards calculate directly.' }
    elseif ($name -match '(?i)\b(fp8|int8|mxfp8|w4a8)\b') { 'fp8: about half the size of the original, with nearly the same quality.' }
    if ($all -match '(?i)\bqat\b') { 'QAT: trained by its maker for this small size, so little quality is lost.' }
    if ($name -match '(?i)\b(\d+(?:\.\d+)?)B-A(\d+(?:\.\d+)?)B\b') { "$($Matches[1])B-A$($Matches[2])B: it has $($Matches[1]) billion parameters, but only $($Matches[2]) billion work at a time. That makes it quick for its size." }
    elseif ($name -match '(?i)(?<![\w.])(\d+(?:\.\d+)?)B\b') { "$($Matches[1])B: $($Matches[1]) billion parameters. More usually means better results, but also slower and larger." }
    if ($name -match '(?i)\b(distilled|turbo|lightning|schnell)\b' -and $m.Category -match '(?i)image|video|control|official|popular') { 'Distilled or Turbo: needs far fewer steps, so it is many times faster.' }
    elseif ($name -match '(?i)[- ]base\b' -and "$($m.Use)" -match 'Chat|Model|tuning') { 'Base: not taught to chat. It is meant for further training.' }
}

# ---- what it needs to run
# Names of the list, so they can be found, downloaded and marked. What is not in the list has a link instead.
$NeedLinks = @{ 'VS Code' = 'https://code.visualstudio.com/'; 'Krita' = 'https://krita.org/'; 'IDA Pro' = 'https://hex-rays.com/ida-pro'; 'Java 21' = 'https://adoptium.net/'; 'Node.js' = 'https://nodejs.org/' }
$NeedRules = @(    # for software: name in the list => sets; inside a set one is enough
    @('^ComfyUI-GGUF|^ComfyUI-Manager$|^ComfyUI Manager$|^ComfyUI MCP$', 'ComfyUI'), @('^Krita AI Diffusion$', 'Krita'), @('^Ghidra$', 'Java 21'), @('^GhidraMCP$', 'Ghidra', 'Python 3 for Windows'), @('^IDA Pro MCP$', 'IDA Pro', 'Python 3 for Windows'), @('^Godot MCP$', 'Godot', 'Node.js'), @('^(Playwright MCP|Qwen Code)$', 'Node.js'), @('^MCP for Blender$', 'Blender'), @('^LMCache$', 'vLLM'),
    @('^MCP client for Ollama$', 'Ollama', 'Python 3 for Windows'), @('^(Cline|Kilo Code)$', 'VS Code'), @('^llama\.vscode$', 'VS Code', 'llama.cpp'), @('^Page Assist$', 'Ollama|LM Studio'),
    @('^SillyTavern$', 'KoboldCpp|LM Studio|Ollama|llama.cpp|text-generation-webui', 'Node.js', 'Git for Windows'), @('^Open WebUI$', 'Docker Desktop|Python 3 for Windows', 'Ollama|LM Studio|llama.cpp'), @('^llama-swap$', 'llama.cpp'),
    @('^(vLLM|SGLang|LMDeploy|Text Embeddings Inference)$', 'Windows Subsystem for Linux|Docker Desktop'),
    @('^(Dify|RAGFlow|Onyx|LibreChat|Paperless-ngx|SearXNG|OpenHands|n8n|Project NOMAD|Zimit)$', 'Docker Desktop'),
    @('^(Aider|InvokeAI|faster-whisper|sentence-transformers|WhisperX|Docling|MinerU|MarkItDown|OCRmyPDF|mergekit|LLM Compressor|LM Evaluation Harness|Chroma|FastMCP|huggingface_hub|ModelScan|Langflow|ArchiveBox|Khoj|PrivateGPT|OpenLLM|ExLlamaV3)$', 'Python 3 for Windows'),
    @('^(ai-toolkit|OneTrainer|LlamaFactory|Axolotl|sd-scripts|TabbyAPI|KTransformers|SD\.Next|TTS WebUI|Fooocus|BitNet)$', 'Python 3 for Windows', 'Git for Windows'),
    @('^PyTorch wheel', 'Python 3 for Windows'), @('^PyTorch wheel, CUDA', 'NVIDIA graphics driver')
)
$NeedModels = @(    # add-ons and models that do not work alone: pattern => other items of the list
    @('^Pixel art LoRA|^Z-Image Turbo Fun', 'Z-Image-Turbo ComfyUI|Z-Image-Turbo original'), @('^ControlNet (Union|Tile|Canny|Depth|OpenPose) SDXL|^Control-LoRA SDXL|^IP-Adapter$|^LCM-LoRA SDXL|^SDXL VAE|^sdxl-vae$|^SDXL-Lightning$|^stable-diffusion-xl-refiner', 'Stable Diffusion XL base 1.0'),
    @('^FLUX\.1 ControlNet|^FLUX IP-Adapter', 'FLUX.1-dev original|FLUX.1-dev GGUF Q8|Flux-1-Dev'), @('^Qwen-Image ControlNet|^Qwen-Image 2512 Fun|^Qwen-Image Lightning', 'Qwen-Image 2512 ComfyUI|Qwen-Image 2512 original'), @('^Qwen-Image-Edit 2511 angles|^Comfy-Tatami', 'Qwen-Image-Edit 2511 ComfyUI|Qwen-Image-Edit 2511 original'),
    @('^LTX-Video detailer', 'LTX-Video'), @('^Wan 2\.2 (14B|5B) video ComfyUI|^Wan 2\.2 TI2V 5B \(', 'Wan text encoder ComfyUI'), @('^TRELLIS\.2', 'DINOv3 ViT-L (TRELLIS.2 add-on)', 'RMBG-2.0 (TRELLIS.2 add-on)'), @('^pyannote speaker-diarization 3\.1', 'pyannote segmentation 3.0', 'WeSpeaker ResNet34')
)
$ChatApps = 'LM Studio|Ollama|KoboldCpp|llama.cpp|Jan|GPT4All'
$PaintApps = 'ComfyUI|Stable Diffusion WebUI Forge|SwarmUI|InvokeAI|Fooocus|SD.Next'
function Get-NeedSets($m) {
    $name = "$($m.Name)"; $source = "$($m.Source)"
    if ($m.Kind -eq 'software') { foreach ($r in $NeedRules) { if ($name -match $r[0]) { $r[1..9] | Where-Object { $_ } } }; return }
    if ($m.Kind -eq 'knowledge') {
        switch -Regex ($source) {
            '^zim:' { return 'Kiwix reader' }
            '^file:.*ENCs' { return 'OpenCPN|QGIS' }
            '\.osm\.pbf|geofabrik|openstreetmap' { return 'QGIS' }
            '^data:' { return 'Python 3 for Windows' }
        }
        return
    }
    foreach ($r in $NeedModels) { if ($name -match $r[0]) { $r[1..9] | Where-Object { $_ } } }
    $picture = Test-Picture $m
    if ($m.Source -match '(?i)^Comfy-Org/' -or $name -match '(?i)comfyui') { return 'ComfyUI' }
    if (Test-Shrunk $m) { if ($picture) { return 'ComfyUI', 'ComfyUI-GGUF add-on' }; return $ChatApps }
    if ($name -match '(?i)^faster-whisper') { return 'faster-whisper|Subtitle Edit|WhisperX' }
    if ($name -match '(?i)^sdxl-turbo|^sd-turbo|^stable.diffusion.xl base|^juggernaut') { return $PaintApps }
    if ($picture) { return 'ComfyUI|SD.Next' }
    if ("$($m.Use) $($m.Category)" -match '(?i)embed|rerank|document search') { return 'sentence-transformers|Text Embeddings Inference' }
    if ("$($m.Use)" -match '(?i)chat|code|coding|reason|roleplay|stories|agent|abliterated|uncensored|translation') { return 'text-generation-webui|vLLM|SGLang' }
    'Python 3 for Windows'
}

# What is installed on this PC, from Windows' own list of programs and the usual commands. Looked up in the background, at most once in ten minutes.
$InstalledAs = [ordered]@{    # name in the list = @(name in Windows' list of programs, command)
    'Python 3 for Windows' = @('^Python 3\.\d+.*(Core|Executables|Standard|\(64-bit\))', 'python'); 'Git for Windows' = @('^Git(\s|$)', 'git'); 'LM Studio' = @('^LM Studio', 'lms'); 'Ollama' = @('^Ollama', 'ollama'); 'Jan' = @('^Jan(\s|$)', ''); 'GPT4All' = @('^GPT4All', '')
    'AnythingLLM Desktop' = @('^AnythingLLM', ''); 'Docker Desktop' = @('^Docker Desktop', 'docker'); 'Blender' = @('^Blender', 'blender'); 'Krita' = @('^Krita', ''); 'VS Code' = @('^Microsoft Visual Studio Code', 'code'); 'Kiwix reader' = @('^Kiwix', ''); 'OpenCPN' = @('^OpenCPN', '')
    'QGIS' = @('^QGIS', ''); 'calibre' = @('^calibre', ''); '7-Zip' = @('^7-Zip', '7z'); 'FFmpeg builds' = @('^FFmpeg', 'ffmpeg'); 'Subtitle Edit' = @('^Subtitle Edit', ''); 'ComfyUI' = @('^ComfyUI', ''); 'InvokeAI' = @('^Invoke', ''); 'IDA Pro' = @('^IDA (Pro|Professional)', ''); 'uv' = @('', 'uv'); 'Java 21' = @('(Temurin|OpenJDK|Java\(TM\)).*(JDK|Development Kit).*\b(2[1-9])\b', ''); 'Node.js' = @('^Node\.js', 'node')
    'llama.cpp' = @('^llama\.cpp', 'llama-server'); 'huggingface_hub' = @('', 'hf'); 'NVIDIA graphics driver' = @('^NVIDIA Graphics Driver', 'nvidia-smi'); 'CUDA Toolkit' = @('^NVIDIA CUDA', 'nvcc'); 'whisper.cpp' = @('', 'whisper-cli')
}
$script:Installed = @{}; $script:InstalledAt = [DateTime]::MinValue; $script:InstalledAsked = $false
function Get-ProgramNames {
    if (-not $IsWindows) { return }
    foreach ($k in 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall', 'HKLM:\SOFTWARE\WOW6432Node\Microsoft\Windows\CurrentVersion\Uninstall', 'HKCU:\SOFTWARE\Microsoft\Windows\CurrentVersion\Uninstall') {
        $hive = if ($k -like 'HKLM*') { [Microsoft.Win32.Registry]::LocalMachine } else { [Microsoft.Win32.Registry]::CurrentUser }
        $key = $hive.OpenSubKey($k.Substring(6)); if (-not $key) { continue }
        try { foreach ($n in $key.GetSubKeyNames()) { $s = $key.OpenSubKey($n); if ($s) { try { "$($s.GetValue('DisplayName'))" } finally { $s.Dispose() } } } } finally { $key.Dispose() }
    }
}
function Test-Command([string]$Name) {
    foreach ($d in "$env:PATH" -split [IO.Path]::PathSeparator) {
        if (-not $d -or $d -match '\\WindowsApps\\?$' -and $Name -eq 'python') { continue }    # there Windows only keeps a link to its shop
        try { if ([IO.File]::Exists([IO.Path]::Combine($d, $(if ($IsWindows) { "$Name.exe" } else { $Name }))) -or ($IsWindows -and [IO.File]::Exists([IO.Path]::Combine($d, "$Name.cmd")))) { return $true } } catch { Write-Verbose "Odd entry in PATH: $d" }
    }
    $false
}
function Update-Installed {
    $script:InstalledAt = [DateTime]::UtcNow; $found = @{}
    $names = try { @(Get-ProgramNames | Where-Object { $_ }) } catch { Write-Verbose 'List of programs not readable.'; @() }
    foreach ($n in $InstalledAs.Keys) {
        $find, $command = $InstalledAs[$n]
        if (($find -and @($names -match $find).Count) -or ($command -and (Test-Command $command))) { $found[$n] = $true }
    }
    if ($IsWindows) {    # Linux in Windows only counts when a system is set up in it
        try { $k = [Microsoft.Win32.Registry]::CurrentUser.OpenSubKey('Software\Microsoft\Windows\CurrentVersion\Lxss'); if ($k) { if ($k.SubKeyCount) { $found['Windows Subsystem for Linux'] = $true }; $k.Dispose() } } catch { Write-Verbose 'WSL not looked up.' }
        try { if (@([IO.Directory]::GetDirectories((Join-Path $env:LOCALAPPDATA 'Packages'), '*Kiwix*')).Count) { $found['Kiwix reader'] = $true } } catch { Write-Verbose 'Shop apps not looked up.' }
    }
    $script:Installed = $found
}
# '' = not here, installed, or downloaded
function Get-HereState([string]$Name) {
    if ($Name -eq 'llama.cpp' -and $script:LlamaExe) { return 'installed' }
    if ($script:Installed[$Name]) { return 'installed' }
    $h = $script:HaveInfo[$Name]
    if ($h -and $h.Status -eq 'complete') { return 'downloaded' }
    if ($script:Away[$Name]) { return 'on a drive that is not connected' }
    ''
}
# One line per thing it needs: mark is yes, no or none (another one of the same line is here already).
function Get-NeedLines($m) {
    $all = @()    # what is needed in any case comes together, choices stay on their own
    foreach ($set in @(Get-NeedSets $m | Select-Object -Unique)) {
        $rows = @(foreach ($n in $set -split '\|') { $here = Get-HereState $n; [pscustomobject]@{ name = $n; here = $here; mark = $(if ($here) { 'yes' } else { 'no' }); link = "$($NeedLinks[$n])"; queued = [bool](Get-QueueItem $n) } })
        $got = @($rows | Where-Object { $_.here })
        if ($rows.Count -gt 1 -and $got.Count) { foreach ($r in $rows) { if (-not $r.here) { $r.mark = 'none' } } }
        if ($rows.Count -eq 1) { $all += $rows } else { [ordered]@{ one = $true; ok = [bool]$got.Count; items = @($got) + @($rows | Where-Object { -not $_.here }) } }
    }
    if ($all.Count) { [ordered]@{ one = $false; ok = -not @($all | Where-Object { -not $_.here }).Count; items = $all } }
}

# ---- the maker's own words
$script:MakerText = $null; $script:MakerStamp = ''; $script:MakerAsked = [System.Collections.Generic.HashSet[string]]::new(); $script:Maker = $null
$script:MakerTodo = [System.Collections.Concurrent.ConcurrentQueue[object]]::new()
function Import-Maker {
    $i = [IO.FileInfo]::new($AboutPath); $stamp = if ($i.Exists) { "$($i.LastWriteTimeUtc.Ticks)" } else { '' }
    if ($null -ne $script:MakerText -and $stamp -eq $script:MakerStamp) { return }
    $script:MakerStamp = $stamp; if ($null -eq $script:MakerText) { $script:MakerText = @{} }
    if (-not $stamp) { return }
    try { $d = [IO.File]::ReadAllText($AboutPath) | ConvertFrom-Json -AsHashtable; foreach ($k in @($d.Keys)) { $script:MakerText[$k] = "$($d[$k])" } } catch { Write-Verbose 'Descriptions not readable.' }
}
function Save-Maker { Import-Maker; try { Write-Safely $AboutPath ($script:MakerText | ConvertTo-Json -Compress); $script:MakerStamp = "$([IO.FileInfo]::new($AboutPath).LastWriteTimeUtc.Ticks)" } catch { Write-Verbose "Descriptions not saved: $($_.Exception.Message)" } }
function Test-HasPage($m) { "$($m.Source)" -match '^(gh:|data:)?[\w.-]+/[\w.-]+$' -or "$($m.Source)" -match '^web:https://github\.com/[\w.-]+/[\w.-]+' }

# The first real sentences of a project page: without tables, pictures, badges, code and lists of links
function Get-PageLead([string]$Text, [int]$Most = 320) {
    $t = $Text.Replace("`r", '')
    $t = [regex]::Replace($t, '\A\s*---\n.*?\n---[ \t]*\n', '', 'Singleline'); $t = [regex]::Replace($t, '<!--.*?-->|```.*?```|<(style|script|table)\b.*?</\1>', ' ', 'Singleline, IgnoreCase')
    $out = ''
    foreach ($p in [regex]::Split($t, '\n\s*\n')) {
        $p = @($p -split '\n' | Where-Object { $_ -notmatch '^\s*(#|\||!\[|\[!|>\s*\[!|[-*]\s*\[|[-*_=]{3,}\s*$)' }) -join ' '
        $p = [regex]::Replace($p, '!\[[^\]]*\]\([^)]*\)', ' '); $p = [regex]::Replace($p, '\[([^\]]*)\]\([^)]*\)', '$1'); $p = [regex]::Replace($p, '<[^>]+>', ' '); $p = [regex]::Replace($p, 'https?://\S+', ' ')
        $p = [System.Net.WebUtility]::HtmlDecode($p); $p = [regex]::Replace($p, '[*`#>|~]+|(?<!\w)_+|_+(?!\w)|\\(?=\W)|\p{So}|\p{Cs}|\uFE0F', ''); $p = [regex]::Replace($p, '\s+', ' ').Trim(' ', '-')
        if ($p.Length -lt 60 -or $p -notmatch '[a-z]{3,} [a-z]{2,} ' -or [regex]::Matches($p, "[$([char]0x2022)$([char]0x00B7)]").Count -gt 3 -or $p -match '^\s*[-*] ' -or $p -match '[{}]' -or [regex]::Matches($p, '\[?20\d\d[-/.]\d').Count -gt 1) { continue }
        if ($p -match '(?i)^(\W*)(note|warning|important|news|update|this (repo|repository)( contains)?|quantized (by|using)|see (our|unsloth)|unsloth dynamic|for (users|more|further|full)|join (our|us|the)|read our|check out|visit|click|if you|please|license|for details|get started|temporary|all variants|to run|you can|run |use |available )\b') { continue }
        $out = if ($out) { "$out $p" } else { $p }
        if ($out.Length -gt 110) { break }
    }
    if ($out.Length -le $Most) { return $out }
    $cut = $out.Substring(0, $Most); $end = [regex]::Matches($cut, '[.!?](?=\s)')
    if ($end.Count -and $end[-1].Index -gt 90) { $cut.Substring(0, $end[-1].Index + 1) } else { $cut.Substring(0, [math]::Max(1, $cut.LastIndexOf(' '))) + '...' }
}
function Get-MakerPage($m) {
    $s = "$($m.Source)"
    if ($s -match '^web:https://github\.com/([\w.-]+/[\w.-]+)' -or $s -match '^gh:([\w.-]+/[\w.-]+)') {
        foreach ($f in 'README.md', 'readme.md', 'Readme.md', 'README.rst') { $t = Get-PageText "https://raw.githubusercontent.com/$($Matches[1])/HEAD/$f"; if ($t) { return $t } }
        return ''
    }
    if ($s -match '^data:(.+)$') { return (Get-PageText "$HF/datasets/$($Matches[1])/resolve/main/README.md") }
    # A shrunk or changed copy usually only tells how it was shrunk. The page of the model it was made from says more.
    $t = Get-PageText "$HF/$s/resolve/main/README.md"
    for ($hop = 0; $hop -lt 2 -and $m.Unc -ne $true -and (Test-Shrunk $m) -and $t -match '(?m)^base_model:\s*(?:\n\s*-\s*)?["'']?([\w.-]+/[\w.-]+)'; $hop++) {
        $up = Get-PageText "$HF/$($Matches[1])/resolve/main/README.md"; if (-not $up) { break }; $t = $up
    }
    $t
}
# In the background. Waits a while for more, because loading the program again takes longer than the page.
function Invoke-Maker($Shared) {
    $last = [DateTime]::UtcNow; $m = $null
    while (-not $Shared.Closing -and -not $Shared.Pause -and ([DateTime]::UtcNow - $last).TotalSeconds -lt 120) {
        if (-not $Shared.Extra.Todo.TryDequeue([ref]$m)) { Start-Sleep -Milliseconds 120; continue }
        $last = [DateTime]::UtcNow; $text = ''; $ok = $true
        if ($m -is [string]) { Update-Installed; $Shared.Extra.Out.Enqueue(@{ Installed = $script:Installed }); continue }    # which programs are on this PC
        try { $text = Get-PageLead (Get-MakerPage $m) } catch { $ok = $false; Write-Verbose $_.Exception.Message }
        $Shared.Extra.Out.Enqueue(@{ Source = "$($m.Source)"; Text = $text; Ok = $ok })
    }
}
function Update-Maker {
    if (-not $script:Maker) {
        if ($script:Leaving -or $script:MakerTodo.IsEmpty) { return }
        $shared = New-Shared; $shared.Log = $script:Shared.Log; $shared.Token = $script:Shared.Token; $shared.NoAsk = $true
        $shared.Extra = @{ Todo = $script:MakerTodo; Out = [System.Collections.Concurrent.ConcurrentQueue[object]]::new() }
        $script:Maker = New-Worker $shared 'maker' @()
        return
    }
    $r = $null; $new = $false
    while ($script:Maker.Shared.Extra.Out.TryDequeue([ref]$r)) {
        if ($r.Installed) { $script:Installed = $r.Installed; $script:InstalledAt = [DateTime]::UtcNow; $script:InstalledAsked = $false; continue }
        $null = $script:MakerAsked.Remove($r.Source); if ($r.Ok) { $script:MakerText[$r.Source] = $r.Text; $new = $true }
    }
    if ($new) { Save-Maker }
    if ($script:Maker.Handle.IsCompleted) { Close-Worker $script:Maker; $script:Maker = $null }
}
# During the refresh of the list: the pages of what was found new, so their boxes work offline as well
function Update-FoundAbout {
    Import-Trending; Import-Maker; $n = 0
    foreach ($m in @($Models | Where-Object { $_.No -ge 5000 -and (Test-HasPage $_) -and -not $script:MakerText.ContainsKey("$($_.Source)") } | Select-Object -First 400)) {
        if (Test-Pause) { break }
        $script:MakerText["$($m.Source)"] = Get-PageLead (Get-MakerPage $m); $n++
        if ($n % 25 -eq 0) { Save-Maker }
    }
    if ($n) { Save-Maker; Write-Host "Descriptions for $n new entries." }
}

# Everything the box shows. busy = the maker's text is on its way, ask again.
function Get-AboutView($m) {
    Import-Maker
    $source = "$($m.Source)"; $page = Test-HasPage $m; $known = $script:MakerText.ContainsKey($source)
    if ($page -and -not $known -and (Test-ProxyReady) -and -not $script:Leaving -and $script:MakerAsked.Add($source)) { $script:MakerTodo.Enqueue($m); Update-Maker }
    if (-not $script:Leaving -and -not $script:InstalledAsked -and ([DateTime]::UtcNow - $script:InstalledAt).TotalMinutes -gt 10) { $script:InstalledAsked = $true; $script:MakerTodo.Enqueue('installed'); Update-Maker }
    [ordered]@{ no = $m.No; name = $m.Name; what = (Get-WhatText $m); version = @(Get-VersionLines $m); needs = @(Get-NeedLines $m); maker = "$($script:MakerText[$source])"; busy = ($page -and -not $known -and $script:MakerAsked.Contains($source)) -or ($script:InstalledAsked -and $script:InstalledAt -eq [DateTime]::MinValue) }
}
function Get-NeedHead($Set) { if ($Set.one) { if ($Set.ok) { 'Runs in' } else { 'Needs one of these' } } else { 'Needs' } }
function Get-NeedWord($Item) { if ($Item.here) { $Item.here } elseif ($Item.queued) { 'in your queue' } elseif ($Item.link) { 'get it from its own site' } else { 'not here yet' } }
# The same as plain text, for "Show its details"
function Get-AboutText($View) {
    $out = @($View.what); if ($View.maker) { $out += '', "In the maker's words: $($View.maker)" }
    if ($View.version.Count) { $out += ''; $out += $View.version }
    foreach ($s in $View.needs) { $out += '', "$(Get-NeedHead $s):"; foreach ($i in $s.items) { if ($i.here -or -not ($s.one -and $s.ok)) { $out += "$(if ($i.here) { [char]0x2713 } else { '!' }) $($i.name), $(Get-NeedWord $i)" } } }
    $out -join "`n"
}
