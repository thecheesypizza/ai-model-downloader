# ============================================================ the archive tools ============================================================
# Planner, several drives and second copies, health checks, rules that download by themselves, speed trials and alerts.
# Every setting is described once, here. The window and the web page both draw their controls from this list.
$Topics = [ordered]@{ any = 'Everything'; chat = 'Chat and writing'; code = 'Code'; pictures = 'Pictures and video'; sound = 'Speech and music'; media = 'Pictures, video, speech and music'; science = 'Science, weather, maps, biology'; uncensored = 'Uncensored language models only' }
$TopicWords = @{ chat = 'chat|writing|language|abliterat|uncensor|roleplay|small but|translation'; code = 'cod|agent|programming'; pictures = 'image|video|vision|3d|controlnet|avatar'; sound = 'speech|audio|music'; media = 'image|video|vision|3d|controlnet|avatar|speech|audio|music'; science = 'science|medical|weather|satellite|biology|math|maps|marine|charts' }
$OptionSpec = @(
    @{ id = 'plan'; title = 'Archive planner'; text = 'Give it a size. It picks a mix from the whole list that fits, and shows it before anything is downloaded.'
        items = @(
            @{ k = 'planSize'; t = 'number'; label = 'How much to download, in GB (0 = what is free on your drives)'; def = 0; max = 1000000 }
            @{ k = 'planReserve'; t = 'choice'; label = 'Keep free on each drive'; def = '10'; of = [ordered]@{ '0' = 'Nothing'; '5' = '5%'; '10' = '10%'; '20' = '20%'; '30' = '30%' } }
            @{ k = 'planStyle'; t = 'choice'; label = 'What matters most'; def = 'balanced'; of = [ordered]@{ balanced = 'A balanced mix'; pc = 'What runs well on this PC'; risk = 'What could disappear first'; liked = 'The best liked'; new = 'The newest'; classic = 'Older classics'; official = 'Only original makers'; small = 'As many different ones as possible'; big = 'The largest and most capable'; offline = 'Life without internet: knowledge, tools, models that run here' } }
            @{ k = 'planKinds'; t = 'choice'; label = 'Kinds'; def = 'all'; of = [ordered]@{ all = 'Models, knowledge and software'; models = 'Only models'; modknow = 'Models and knowledge'; know = 'Only knowledge'; soft = 'Only software' } }
            @{ k = 'planTopic'; t = 'choice'; label = 'Subject of the models'; def = 'any'; of = $Topics }
            @{ k = 'planVersion'; t = 'choice'; label = 'Version of a model'; def = 'gguf'; of = [ordered]@{ gguf = 'Shrunk (GGUF) first'; original = 'Original weights first'; onlygguf = 'Only GGUF'; onlyoriginal = 'Only original weights' } }
            @{ k = 'planTwins'; t = 'bool'; label = 'Also take other versions of the same model'; def = $false }
            @{ k = 'planMax'; t = 'number'; label = 'Largest single item, in GB (0 = no limit)'; def = 0; max = 100000 }
            @{ k = 'planUnc'; t = 'choice'; label = 'Uncensored language models'; def = 'yes'; of = [ordered]@{ yes = 'May be in it'; no = 'Leave them out' } }
            @{ k = 'planLicense'; t = 'choice'; label = 'Licences'; def = 'any'; of = [ordered]@{ any = 'Any'; open = 'Only open ones (Apache, MIT, BSD, CC-BY and the like)' } }
            @{ k = 'planGated'; t = 'bool'; label = 'Include items that need a Hugging Face sign-in'; def = $false }
            @{ k = 'planEach'; t = 'bool'; label = 'At least one from every category'; def = $true }
            @{ k = 'planSkip'; t = 'bool'; label = 'Leave out what I already have, also on unplugged drives'; def = $true }
        )
        acts = @(@{ op = 'plan'; label = 'Make a plan'; main = $true }, @{ op = 'plantick'; label = 'Tick these in the list' }, @{ op = 'planqueue'; label = 'Download the whole plan'; ask = 'Add the whole plan to the download queue and start?' }) }
    @{ id = 'drives'; title = 'Drives and second copies'; text = 'Spread the archive over several drives, and keep a second copy of what matters. Drives are recognised by a small marker file, also when Windows gives them another letter.'
        items = @(
            @{ k = 'placeRule'; t = 'choice'; label = 'Where new downloads go'; def = 'main'; of = [ordered]@{ main = 'Always the main folder'; fill = 'Main folder until it is full, then the next drive'; free = 'The drive with the most free space'; big = 'Large items (over 20 GB) to the extra drives' } }
            @{ k = 'placeKeep'; t = 'number'; label = 'Always leave this much free on a drive, in GB'; def = 20; max = 100000 }
            @{ k = 'copyWhat'; t = 'choice'; label = 'Make a second copy by itself'; def = 'off'; of = [ordered]@{ off = 'No, only when I ask'; risk = 'Of what is gone, locked or changed at its source'; core = 'Of Core entries and what is disappearing'; small = 'Of everything up to 20 GB'; all = 'Of everything' } }
            @{ k = 'copyMax'; t = 'number'; label = 'Largest item to copy by itself, in GB (0 = no limit)'; def = 0; max = 100000 }
            @{ k = 'copyCheck'; t = 'choice'; label = 'After copying'; def = 'read'; of = [ordered]@{ read = 'Read the copy back and compare checksums (safest)'; size = 'Compare sizes only (faster)' } }
        )
        acts = @(@{ op = 'placeadd'; label = 'Add a drive for downloads'; folder = $true; main = $true }, @{ op = 'copyadd'; label = 'Add a drive for second copies'; folder = $true }, @{ op = 'placedrop'; label = 'Forget a drive'; input = 'Number of the drive in the list below. Its files stay where they are.' }, @{ op = 'copy'; label = 'Copy ticked now'; ticked = $true }, @{ op = 'restore'; label = 'Bring ticked back from the copy'; ticked = $true }) }
    @{ id = 'health'; title = 'Health checks'; text = 'Drives lose bits over the years without a warning. This reads finished downloads again and compares them with their checksums.'
        items = @(
            @{ k = 'healthDays'; t = 'choice'; label = 'Check every download again'; def = '0'; of = [ordered]@{ '0' = 'Only when I ask'; '7' = 'Every week'; '30' = 'Every month'; '90' = 'Every 3 months'; '180' = 'Every 6 months'; '365' = 'Every year' } }
            @{ k = 'healthAmount'; t = 'choice'; label = 'Read at most, per day'; def = '200'; of = [ordered]@{ '50' = '50 GB'; '200' = '200 GB'; '500' = '500 GB'; '2000' = '2 TB'; '0' = 'No limit' } }
            @{ k = 'healthWhen'; t = 'choice'; label = 'When'; def = 'idle'; of = [ordered]@{ idle = 'When nothing is downloading'; any = 'Any time'; night = 'Between 1 and 6 at night' } }
            @{ k = 'healthClosed'; t = 'bool'; label = 'Also while the app is closed (after the timed list refresh, up to 100 GB each time)'; def = $false }
            @{ k = 'healthCopies'; t = 'bool'; label = 'Check the second copies too'; def = $true }
            @{ k = 'healthFix'; t = 'choice'; label = 'When a file is damaged'; def = 'local'; of = [ordered]@{ report = 'Only tell me'; local = 'Repair it from repair data or the second copy'; all = 'The same, and download it again if that fails' } }
            @{ k = 'protectNew'; t = 'choice'; label = 'Make repair data for new downloads'; def = 'off'; of = [ordered]@{ off = 'No'; small = 'Up to 20 GB'; all = 'All' } }
            @{ k = 'protectSize'; t = 'choice'; label = 'Size of the repair data'; def = '5'; of = [ordered]@{ '5' = '5% (small damage)'; '10' = '10%'; '20' = '20% (larger damage)' } }
        )
        acts = @(@{ op = 'health'; label = 'Check ticked now'; ticked = $true; main = $true }, @{ op = 'healthall'; label = 'Check everything now' }) }
    @{ id = 'auto'; title = 'Download by itself'; text = 'Rules for new finds. They are applied after every list refresh. Nothing happens while this is off.'
        items = @(
            @{ k = 'autoMode'; t = 'choice'; label = 'When a rule fits'; def = 'off'; of = [ordered]@{ off = 'Off'; suggest = 'Only suggest it here'; hold = 'Put it in the queue, on hold'; go = 'Download it' } }
            @{ k = 'autoLocked'; t = 'bool'; label = 'Newly locked at its source (needs your sign-in token)'; def = $true }
            @{ k = 'autoChanged'; t = 'bool'; label = 'Files changed at the source, and I have no copy'; def = $true }
            @{ k = 'autoNew'; t = 'bool'; label = 'New in the list'; def = $false }
            @{ k = 'autoTrend'; t = 'choice'; label = 'Trending'; def = '0'; of = [ordered]@{ '0' = 'No'; '5' = 'Top 5'; '10' = 'Top 10'; '25' = 'Top 25' } }
            @{ k = 'autoTopic'; t = 'choice'; label = 'Subject'; def = 'any'; of = $Topics }
            @{ k = 'autoMax'; t = 'number'; label = 'Largest single item, in GB (0 = no limit)'; def = 30; max = 100000 }
            @{ k = 'autoMonth'; t = 'number'; label = 'At most per month, in GB (0 = no limit)'; def = 200; max = 1000000 }
            @{ k = 'autoRun'; t = 'choice'; label = 'At most per refresh'; def = '5'; of = [ordered]@{ '1' = '1 item'; '3' = '3 items'; '5' = '5 items'; '10' = '10 items'; '50' = '50 items' } }
            @{ k = 'autoScore'; t = 'choice'; label = 'Community score at least'; def = '0'; of = [ordered]@{ '0' = 'Any'; '40' = '40%'; '60' = '60%'; '80' = '80%' } }
            @{ k = 'autoUnc'; t = 'choice'; label = 'Uncensored language models'; def = 'yes'; of = [ordered]@{ yes = 'May be in it'; no = 'Leave them out' } }
            @{ k = 'autoOfficial'; t = 'bool'; label = 'Only original makers'; def = $false }
            @{ k = 'autoFits'; t = 'bool'; label = 'Only what fits my graphics card'; def = $false }
        )
        acts = @(@{ op = 'autonow'; label = 'Try the rules now'; main = $true }, @{ op = 'autoqueue'; label = 'Download the suggestions' }, @{ op = 'autoclear'; label = 'Clear the suggestions' }) }
    @{ id = 'try'; title = 'Try a model'; text = 'Runs a downloaded GGUF chat model once with llama.cpp and measures it on this PC. The speed is then shown with the model.'
        items = @(
            @{ k = 'tryWhat'; t = 'choice'; label = 'Test question'; def = 'quick'; of = [ordered]@{ quick = 'A short explanation'; story = 'A short story'; code = 'A small program'; reason = 'A puzzle'; own = 'My own question' } }
            @{ k = 'tryOwn'; t = 'text'; label = 'My own question'; def = '' }
            @{ k = 'tryTokens'; t = 'choice'; label = 'Length of the answer'; def = '200'; of = [ordered]@{ '100' = 'Short'; '200' = 'Medium'; '600' = 'Long'; '1500' = 'Very long' } }
            @{ k = 'tryDevice'; t = 'choice'; label = 'Run on'; def = 'auto'; of = [ordered]@{ auto = 'Graphics card, rest in computer memory'; gpu = 'Graphics card only'; cpu = 'Processor only' } }
            @{ k = 'tryContext'; t = 'choice'; label = 'Working memory of the model'; def = '4096'; of = [ordered]@{ '2048' = '2,048 tokens'; '4096' = '4,096 tokens'; '16384' = '16,384 tokens'; '32768' = '32,768 tokens' } }
        )
        acts = @(@{ op = 'try'; label = 'Try ticked now'; ticked = $true; main = $true }, @{ op = 'tryclear'; label = 'Forget the results' }) }
    @{ id = 'alerts'; title = 'Alerts'; text = 'Messages to your phone or PC. ntfy is the simplest: install the ntfy app, make up a long topic name, and enter the same name here. Anybody who knows the name can read it. A phone that is paired with the phone remote needs none of this: switch notifications on in the remote itself. The choices below count for both.'
        items = @(
            @{ k = 'alertBy'; t = 'choice'; label = 'Send with'; def = 'off'; of = [ordered]@{ off = 'Off'; windows = 'A notice on this PC'; ntfy = 'ntfy (phone app)'; discord = 'Discord webhook'; telegram = 'Telegram bot'; webhook = 'My own web address' } }
            @{ k = 'alertServer'; t = 'text'; label = 'ntfy server'; def = 'https://ntfy.sh' }
            @{ k = 'alertChat'; t = 'text'; label = 'Telegram chat number'; def = '' }
            @{ k = 'alertAsk'; t = 'bool'; label = 'A download needs an answer from me'; def = $true }
            @{ k = 'alertDone'; t = 'bool'; label = 'A download is finished'; def = $false }
            @{ k = 'alertQueue'; t = 'bool'; label = 'The whole queue is finished'; def = $true }
            @{ k = 'alertFailed'; t = 'bool'; label = 'A download failed'; def = $true }
            @{ k = 'alertGone'; t = 'bool'; label = 'Something disappeared, was locked or changed'; def = $true }
            @{ k = 'alertDamage'; t = 'bool'; label = 'A health check found damage'; def = $true }
            @{ k = 'alertAuto'; t = 'bool'; label = 'A rule found something'; def = $true }
            @{ k = 'alertNames'; t = 'choice'; label = 'What it says'; def = 'names'; of = [ordered]@{ names = 'Names of the items'; count = 'Only numbers, no names' } }
            @{ k = 'alertBundle'; t = 'choice'; label = 'How often'; def = '1'; of = [ordered]@{ '1' = 'Right away'; '15' = 'At most every 15 minutes'; '60' = 'At most every hour'; '1440' = 'Once a day' } }
            @{ k = 'alertQuiet'; t = 'choice'; label = 'Quiet hours'; def = 'no'; of = [ordered]@{ no = 'None'; '22-7' = '22:00 to 7:00'; '23-8' = '23:00 to 8:00'; '20-9' = '20:00 to 9:00' } }
        )
        acts = @(@{ op = 'alertsecret'; label = 'Enter topic, bot token or address'; input = 'ntfy: your topic name. Discord: the webhook address. Telegram: the bot token. Own address: https://...'; secret = $true; main = $true }, @{ op = 'alerttest'; label = 'Send a test' }) }
)
# Ready-made setups. Each one sets only what is written here; the rest goes back to its standard value, except the alerts.
$Scenarios = @(
    @{ id = 'hand'; title = 'I do everything by hand'; text = 'Nothing runs by itself. This is the standard.'; set = @{} }
    @{ id = 'long'; title = 'Safe for decades'; text = 'Second copies of everything, 10% repair data, monthly checks that repair. Needs a second drive.'; set = @{ planStyle = 'risk'; planVersion = 'original'; placeRule = 'fill'; copyWhat = 'all'; healthDays = '30'; healthFix = 'all'; protectNew = 'all'; protectSize = '10' } }
    @{ id = 'race'; title = 'Save what is disappearing'; text = 'Downloads locked and changed models by itself, up to 60 GB each and 1 TB a month, and copies them.'; set = @{ planStyle = 'risk'; planVersion = 'original'; autoMode = 'go'; autoLocked = $true; autoChanged = $true; autoMax = 60; autoMonth = 1000; autoRun = '10'; copyWhat = 'risk' } }
    @{ id = 'offline'; title = 'Life without internet'; text = 'Knowledge packs, maps, tools and models that run on this PC.'; set = @{ planStyle = 'offline'; planKinds = 'all'; planVersion = 'onlygguf'; healthDays = '90'; copyWhat = 'core' } }
    @{ id = 'pc'; title = 'Best for this PC'; text = 'Only models that run well on your graphics card.'; set = @{ planStyle = 'pc'; planKinds = 'models'; planVersion = 'onlygguf'; autoMode = 'suggest'; autoNew = $true; autoFits = $true; autoScore = '40' } }
    @{ id = 'small'; title = 'Little space'; text = 'Many small models in 100 GB, nothing over 8 GB.'; set = @{ planSize = 100; planStyle = 'small'; planMax = 8; planReserve = '20'; autoMax = 8; autoMonth = 20 } }
    @{ id = 'slow'; title = 'Slow or limited internet'; text = 'Only suggests, nothing over 5 GB, 50 GB a month. Damaged files are repaired from what you have.'; set = @{ planMax = 5; planStyle = 'small'; autoMode = 'suggest'; autoMax = 5; autoMonth = 50; healthFix = 'local'; protectNew = 'all' } }
    @{ id = 'studio'; title = 'Pictures, video and sound'; text = 'Generators, editors, voices and music from original makers.'; set = @{ planTopic = 'media'; planKinds = 'models'; planStyle = 'official'; planVersion = 'original'; autoMode = 'suggest'; autoNew = $true; autoTopic = 'media'; autoOfficial = $true; autoMax = 60 } }
    @{ id = 'coder'; title = 'Programming'; text = 'Code models, manuals and tools.'; set = @{ planTopic = 'code'; planStyle = 'liked'; autoMode = 'suggest'; autoNew = $true; autoTopic = 'code' } }
    @{ id = 'collector'; title = 'Collect as much as possible'; text = 'Downloads new, trending, locked and changed models by itself, up to 150 GB each and 5 TB a month, over all drives.'; set = @{ planStyle = 'balanced'; planTwins = $true; placeRule = 'free'; autoMode = 'go'; autoNew = $true; autoTrend = '25'; autoMax = 150; autoMonth = 5000; autoRun = '50'; healthDays = '90' } }
)
$OptionOf = @{}
foreach ($s in $OptionSpec) { foreach ($o in $s.items) { $OptionOf[$o.k] = $o } }
$script:Opt = @{}
function Get-Opt([string]$Key) { if ($script:Opt.ContainsKey($Key)) { $script:Opt[$Key] } else { $OptionOf[$Key].def } }
# Sets one option. Returns $false when the value is not one of those that are offered.
function Set-Opt([string]$Key, $Value) {
    $o = $OptionOf[$Key]
    if (-not $o) { return $false }
    switch ($o.t) {
        'bool' { $script:Opt[$Key] = "$Value" -in 'True', '1' }
        'choice' { if (-not $o.of.Contains("$Value")) { return $false }; $script:Opt[$Key] = "$Value" }
        'number' { $n = 0.0; if (-not [double]::TryParse("$Value", [Globalization.NumberStyles]::Float, [cultureinfo]::InvariantCulture, [ref]$n) -or $n -lt 0 -or $n -gt $o.max) { return $false }; $script:Opt[$Key] = $n }
        'text' { $t = "$Value" -replace '[\x00-\x08\x0b-\x1f]', ' '; if ($t.Length -gt 2000) { return $false }; $script:Opt[$Key] = $t.Trim() }
    }
    if ($Key -eq 'alertServer' -and $script:Opt[$Key] -notmatch '^https?://[^\s/@]+(/\S*)?$') { $script:Opt[$Key] = $o.def; return $false }
    $true
}
function Use-Scenario([string]$Id) {
    $s = $Scenarios | Where-Object { $_.id -eq $Id }
    if (-not $s) { return $false }
    foreach ($k in @($OptionOf.Keys)) { if ($k -notlike 'alert*' -and $k -notin 'tryOwn', 'dmAfter', 'queueStart' -and $k -notlike 'slow*' -and $k -notlike 'net*' -and $k -notlike 'phone*') { $script:Opt.Remove($k) } }
    foreach ($k in $s.set.Keys) { $null = Set-Opt $k $s.set[$k] }
    $script:Scenario = $Id
    $true
}
function Test-Topic($m, [string]$Topic) {
    if ($Topic -eq 'any') { return $true }
    if ($Topic -eq 'uncensored') { return [bool]$m.Unc }
    "$($m.Category) $($m.Use)" -match $TopicWords[$Topic]
}
$OpenLicense = '(?i)^(apache|mit\b|bsd|cc-by-(sa-)?\d|cc0|odc|cdla|public domain|us government|open source|gpl|agpl|lgpl|mpl|odbl|isc|zlib|unlicense|openrail)'

# ---- several drives
$script:Places = @()          # besides the main folder: path, role (more or copy), label, id
$CatalogPath = Join-Path $HOME '.ai-model-downloader-places.json'
$PlaceMark = '_ai-models-place.json'
$script:Catalog = @{}
$script:Away = @{}            # name -> drive that is not connected
$script:Copies = @{}          # name -> drives with a second copy

function Test-Place($p) { try { [IO.File]::Exists((Join-Path $p.path $PlaceMark)) } catch { $false } }
# A drive can come back under another letter.
function Find-Places {
    foreach ($p in $script:Places) {
        $p.online = $false
        if (Test-Place $p) { try { $p.online = ([IO.File]::ReadAllText((Join-Path $p.path $PlaceMark)) | ConvertFrom-Json).id -eq $p.id } catch { Write-Verbose 'Marker not readable.' } }
        if ($p.online -or -not $IsWindows -or $p.path -notmatch '^[A-Za-z]:\\') { continue }
        foreach ($d in [IO.DriveInfo]::GetDrives()) {
            $try = $d.Name + $p.path.Substring(3)
            $mark = Join-Path $try $PlaceMark
            try { if ($d.IsReady -and [IO.File]::Exists($mark) -and ([IO.File]::ReadAllText($mark) | ConvertFrom-Json).id -eq $p.id) { $p.path = $try; $p.online = $true; break } } catch { Write-Verbose 'Drive not readable.' }
        }
    }
}
function Get-Roots { $script:Root; foreach ($p in $script:Places) { if ($p.role -eq 'more' -and $p.online) { $p.path } } }
function Add-Place([string]$Path, [string]$Role) {
    $path = Get-CleanFolder $Path
    if (-not $path) { throw 'Choose a folder.' }
    foreach ($other in @(Get-Temps) + @($script:Root) + @($script:Places | ForEach-Object { $_.path })) {
        $a = "$([IO.Path]::TrimEndingDirectorySeparator($other))$([IO.Path]::DirectorySeparatorChar)"; $b = "$path$([IO.Path]::DirectorySeparatorChar)"
        if ($a.StartsWith($b, [StringComparison]::OrdinalIgnoreCase) -or $b.StartsWith($a, [StringComparison]::OrdinalIgnoreCase)) { throw 'That folder is in use already, or is inside one that is. Choose another one.' }
    }
    $null = [IO.Directory]::CreateDirectory($path)
    $mark = Join-Path $path $PlaceMark
    $id = ''
    if ([IO.File]::Exists($mark)) { try { $id = "$(([IO.File]::ReadAllText($mark) | ConvertFrom-Json).id)" } catch { $id = '' } }
    if ($id -notmatch '^[0-9a-f]{32}$') { $id = [guid]::NewGuid().ToString('N') }
    Write-Safely $mark (@{ id = $id; role = $Role; note = 'AI Model Downloader recognises this drive by this file.' } | ConvertTo-Json)
    $label = $path
    if ($IsWindows) { try { $v = [IO.DriveInfo]::new([IO.Path]::GetPathRoot($path)).VolumeLabel; if ($v) { $label = "$v ($path)" } } catch { Write-Verbose 'No label.' } }
    $script:Places = @($script:Places | Where-Object { $_.id -ne $id }) + [pscustomobject]@{ path = $path; role = $Role; label = $label; id = $id; online = $true }
    Save-Config
    $label
}
function Remove-Place([int]$Number) {
    if ($Number -lt 1 -or $Number -gt $script:Places.Count) { throw 'There is no drive with that number.' }
    $p = $script:Places[$Number - 1]
    $script:Places = @($script:Places | Where-Object { $_.id -ne $p.id })
    $script:Catalog.Remove($p.id)
    Save-Config; Save-Catalog
    $p.label
}
# The final folder of a new download, by the rule.
function Get-NewHome([string]$Name, $GB, [hashtable]$Left) {    # $Left = room still expected per folder, when looking ahead
    $safe = Get-SafeName $Name
    $roots = @(Get-Roots)
    if ($null -eq $GB -or $roots.Count -lt 2) { return (Join-Path $script:Root $safe) }
    $need = [long](([double]("$GB" -replace '^-$', '1') + (Get-Opt 'placeKeep')) * 1e9)
    $free = @{}; foreach ($r in $roots) { $free[$r] = if ($Left) { [long]$Left[$r] } else { [long](Get-FreeBytes $r) } }
    $order = switch (Get-Opt 'placeRule') {
        'main' { return (Join-Path $script:Root $safe) }
        'free' { @($roots | Sort-Object { -$free[$_] }) }
        'big' { if ("$GB" -ne '-' -and [double]$GB -gt 20) { @($roots | Select-Object -Skip 1) + $script:Root } else { $roots } }
        default { $roots }
    }
    foreach ($r in $order) { if ($free[$r] -ge $need) { return (Join-Path $r $safe) } }
    Join-Path $script:Root $safe
}
# Will it fit? Every waiting download, and then what is ticked, is given to the drive it would really go to: its own destination,
# the folder it is in already, or what the rule for several drives says. Counted is what still has to be fetched.
function Get-DriveKey([string]$Path) { if ($IsWindows) { [IO.Path]::GetPathRoot([IO.Path]::GetFullPath($Path)) } else { $Path } }
function Get-Room($Ticked) {
    $drives = [ordered]@{}; $over = [System.Collections.Generic.List[string]]::new()
    $drive = {
        param($path)
        $key = Get-DriveKey $path
        if (-not $drives.Contains($key)) { $drives[$key] = [pscustomobject]@{ drive = $key.TrimEnd('\'); folder = "$path"; free = (Get-FreeBytes $path); queue = 0L; ticked = 0L; short = 0L; shortQueue = 0L; unknown = 0 } }
        $drives[$key]
    }
    $roots = @(Get-Roots)
    foreach ($r in $roots) { $null = & $drive $r }
    $temp = if ($script:Temp -and [IO.Directory]::Exists($script:Temp)) { $script:Temp } else { '' }
    $waitTemp = @{ queue = [System.Collections.Generic.List[long]]::new(); ticked = [System.Collections.Generic.List[long]]::new() }
    $done = @{}
    $add = {
        param($name, $gb, $dest, $kind)
        if ($done[$name]) { return }
        $done[$name] = $true
        $have = $script:HaveInfo[$name]
        if ($have -and ($have.Packed -or $have.Status -eq 'complete')) { return }
        $total = 0L; $got = 0L
        if ($have) { $total = [long]$have.Total; $got = [long]$have.Have }
        $slot = $script:Slots[$name]
        if ($slot -and $slot.Shared.Total -gt 0) { $total = [long]$slot.Shared.Total; $got = [math]::Max($got, [long]$slot.Shared.Done) }
        if (-not $total -and "$gb" -ne '-') { $total = [long]([double]$gb * 1e9) }
        $left = [math]::Max(0L, $total - $got)
        $at = if ($have) { Split-Path -Parent $have.Folder } else { '' }
        $inTemp = if ($at) { Test-InTemp $have.Folder } else { [bool]$temp }
        if ($dest) { $to = $dest }
        elseif ($at -and -not $inTemp) { $to = $at }
        elseif ($roots.Count -lt 2) { $to = $script:Root }
        else {
            $room = @{}; foreach ($r in $roots) { $d = & $drive $r; $room[$r] = if ($null -eq $d.free) { 0L } else { $d.free - $d.queue - $d.ticked } }
            $to = Split-Path -Parent (Get-NewHome $name $gb $room)
        }
        $d = & $drive $to
        if (-not $total) { $d.unknown++; return }
        $need = $left
        $from = if ($inTemp) { if ($at) { $at } else { $temp } } else { $at }
        if ($from -and (Get-DriveKey $from) -ne (Get-DriveKey $to)) { $need = $total; if ($inTemp) { $waitTemp[$kind].Add($left) } }    # it moves there when it is complete
        $d.$kind += $need
        if ($kind -eq 'queue' -and $need -and $null -ne $d.free -and $d.queue -gt $d.free) { $over.Add($name) }
    }
    foreach ($i in @($script:Items)) { & $add $i.Name $i.GB $i.Dest 'queue' }
    foreach ($m in $Ticked) { & $add $m.Name $m.GB '' 'ticked' }
    # The folder for unfinished downloads only ever holds the few that run at the same time.
    if ($temp -and ($waitTemp.queue.Count + $waitTemp.ticked.Count)) {
        $d = & $drive $temp
        $q = [long]($waitTemp.queue | Sort-Object -Descending | Select-Object -First $script:MaxActive | Measure-Object -Sum).Sum
        $all = [long](@($waitTemp.queue) + @($waitTemp.ticked) | Sort-Object -Descending | Select-Object -First $script:MaxActive | Measure-Object -Sum).Sum
        $d.queue += $q; $d.ticked += $all - $q
    }
    foreach ($d in $drives.Values) { if ($null -ne $d.free) { $d.shortQueue = [math]::Max(0L, $d.queue - $d.free); $d.short = [math]::Max(0L, $d.queue + $d.ticked - $d.free) } }
    @{ drives = @($drives.Values | Where-Object { $_.queue -or $_.ticked -or $_.unknown }); over = $over.ToArray() }
}
# One line for one drive. $All = with what is ticked, otherwise only the queue.
function Get-RoomText($D, [bool]$All) {
    $need = $D.queue + $(if ($All) { $D.ticked } else { 0L })
    if ($null -eq $D.free) { return "$($D.drive) needs $(Format-Size $need). The free space there cannot be read." }
    $short = if ($All) { $D.short } else { $D.shortQueue }
    $text = if ($short) { "NOT ENOUGH ROOM on $($D.drive) ($(Format-Size $short) short). Needs $(Format-Size $need), free $(Format-Size $D.free)." } else { "$($D.drive) has room: needs $(Format-Size $need), free $(Format-Size $D.free)." }
    if ($All -and $D.queue -and $D.ticked) { $text += " (Queue $(Format-Size $D.queue), ticked $(Format-Size $D.ticked))" }
    if ($D.unknown) { $text += " Plus $($D.unknown) of unknown size." }
    $text
}
function Save-Catalog { Write-Safely $CatalogPath ($script:Catalog | ConvertTo-Json -Depth 5 -Compress) }
# Remembers what is on every drive, so the list knows about it when the drive is unplugged.
function Update-Catalog {
    if (-not $script:Catalog.Count -and [IO.File]::Exists($CatalogPath)) { try { $script:Catalog = [IO.File]::ReadAllText($CatalogPath) | ConvertFrom-Json -AsHashtable } catch { $script:Catalog = @{} } }
    Find-Places
    $changed = $false
    $script:Away = @{}; $script:Copies = @{}
    foreach ($p in $script:Places) {
        if ($p.online) {
            $items = [ordered]@{}
            foreach ($dir in Get-ChildItem -LiteralPath $p.path -Directory -ErrorAction SilentlyContinue) {
                $man = Read-Manifest $dir.FullName
                if ($man -and $man.status -eq 'complete') { $items["$($man.name)"] = [long]($man.files | Measure-Object size -Sum).Sum }
            }
            $was = $script:Catalog[$p.id]
            if (-not $was -or (@($was.items.Keys) -join '|') -ne (@($items.Keys) -join '|')) { $script:Catalog[$p.id] = @{ label = $p.label; role = $p.role; items = $items; seen = (Get-Date -Format 'yyyy-MM-dd') }; $changed = $true }
        }
        $c = $script:Catalog[$p.id]
        if (-not $c) { continue }
        foreach ($n in @($c.items.Keys)) {
            if ($p.role -eq 'copy') { if (-not $script:Copies[$n]) { $script:Copies[$n] = @() }; $script:Copies[$n] += $p.label }
            elseif (-not $p.online) { $script:Away[$n] = $p.label }
        }
    }
    if ($changed) { Save-Catalog }
}

# The checksum of every file of a download: noted at the download, or in its _about folder.
function Get-KnownSums([string]$Folder, $Man) {
    $sums = @{}
    $list = Join-Path (Join-Path $Folder $AboutName) 'SHA256SUMS.txt'
    if ([IO.File]::Exists($list)) { foreach ($line in [IO.File]::ReadAllLines($list)) { if ($line -match '^([0-9a-f]{64})  (.+)$') { $sums[$Matches[2]] = $Matches[1] } } }
    foreach ($f in $Man.files) { if ("$($f.sha256)" -match '^[0-9a-fA-F]{64}$') { $sums["$($f.path)"] = "$($f.sha256)".ToLowerInvariant() } }
    $sums
}
# Copies one file in pieces, so it can be stopped, and gives back its checksum. $null = stopped.
function Copy-Hashed([string]$From, [string]$To, [string]$Label) {
    $null = [IO.Directory]::CreateDirectory((Split-Path -Parent $To))
    $sha = [System.Security.Cryptography.IncrementalHash]::CreateHash([System.Security.Cryptography.HashAlgorithmName]::SHA256)
    $in = [IO.File]::OpenRead($From); $out = $null; $whole = $false
    try {
        $out = [IO.File]::Create("$To.copying")
        $buffer = [byte[]]::new(8388608); $done = 0L; $watch = [System.Diagnostics.Stopwatch]::StartNew(); $next = 0
        while (($n = $in.Read($buffer, 0, $buffer.Length)) -gt 0) {
            $out.Write($buffer, 0, $n); $sha.AppendData($buffer, 0, $n); $done += $n
            if (Test-Pause) { return $null }
            if ($watch.ElapsedMilliseconds -ge $next) { $next += 1000; $p = [int][math]::Floor(100 * $done / [math]::Max(1, $in.Length)); Write-Status "$Label $p%  [P] stop" $p }
        }
        $out.Flush($true); $whole = $true
        return [Convert]::ToHexString($sha.GetHashAndReset()).ToLowerInvariant()
    }
    finally { $in.Dispose(); if ($out) { $out.Dispose() }; $sha.Dispose(); if (-not $whole -and [IO.File]::Exists("$To.copying")) { [IO.File]::Delete("$To.copying") } }
}
# Copies a finished download from one folder to another and checks it. Files that are already there and right are kept.
function Copy-Folder([string]$From, [string]$To, [string]$Name) {
    $man = Read-Manifest $From
    if (-not $man -or $man.status -ne 'complete') { return 'nothing' }
    $sums = Get-KnownSums $From $man
    $files = @(Get-ChildItem -LiteralPath $From -Recurse -File | Where-Object { $_.Name -notin $ManifestName, '_download.lock' -and $_.Name -notmatch '\.(partial|copying|damaged)$' })
    $have = 0L; foreach ($f in $files) { $have += Get-Length (Join-Path $To ([IO.Path]::GetRelativePath($From, $f.FullName))) }
    $need = [long]($files | Measure-Object Length -Sum).Sum - $have
    $free = Get-FreeBytes $To
    if ($null -ne $free -and $free -lt $need + 1e9 * (Get-Opt 'placeKeep')) { Write-Warning "$Name`: not enough room for the copy on $To."; return 'full' }
    $i = 0
    foreach ($f in $files) {
        $i++
        $rel = [IO.Path]::GetRelativePath($From, $f.FullName)
        $target = Join-Path $To $rel
        $key = $rel -replace '\\', '/'
        if ([IO.File]::Exists($target) -and (Get-Length $target) -eq $f.Length -and [IO.File]::GetLastWriteTimeUtc($target) -eq $f.LastWriteTimeUtc) { continue }
        $sha = Copy-Hashed $f.FullName $target "copying $Name, file $i of $($files.Count):"
        if ($null -eq $sha) { return 'stopped' }
        if ($sums[$key] -and -not $man.archive -and $sums[$key] -ne $sha) { [IO.File]::Delete("$target.copying"); Write-Warning "$Name`: $rel is damaged where it was copied from, so it was not copied. Run a health check."; return 'damaged' }
        if ((Get-Opt 'copyCheck') -eq 'read') {
            $back = Get-Sha256 "$target.copying" "reading back $Name, file $i of $($files.Count):"
            if ($null -eq $back) { [IO.File]::Delete("$target.copying"); return 'stopped' }
            if ($back -ne $sha) { [IO.File]::Delete("$target.copying"); Write-Warning "$Name`: the copy of $rel came back different. The other drive may be failing."; return 'damaged' }
        }
        [IO.File]::Move("$target.copying", $target, $true)
        [IO.File]::SetLastWriteTimeUtc($target, $f.LastWriteTimeUtc)
    }
    Save-Manifest $To $man
    'ok'
}
function Copy-Download($Model) {
    $from = Get-ModelFolder $Model.Name
    $man = Read-Manifest $from
    if (-not $man -or $man.status -ne 'complete') { Write-Host "$($Model.Name): download it completely first."; return $false }
    Find-Places
    $to = @($script:Places | Where-Object { $_.role -eq 'copy' -and $_.online })
    if (-not $to.Count) { Write-Warning 'No drive for second copies is connected. Add one under Drives and second copies.'; return $false }
    $ok = $true
    foreach ($p in $to) {
        $r = Copy-Folder $from (Join-Path $p.path (Get-SafeName $Model.Name)) $Model.Name
        if ($r -eq 'ok') { Write-Host "$($Model.Name): second copy is on $($p.label)." -ForegroundColor Green } else { $ok = $false; if ($r -eq 'stopped') { Write-Host 'Stopped.'; return $false } }
    }
    $ok
}
function Restore-Download($Model) {
    Find-Places
    $safe = Get-SafeName $Model.Name
    foreach ($p in $script:Places) {
        $from = Join-Path $p.path $safe
        if ($p.role -ne 'copy' -or -not $p.online -or -not [IO.File]::Exists((Join-Path $from $ManifestName))) { continue }
        $here = Find-ModelFolder $Model.Name
        $r = Copy-Folder $from $(if ($here) { $here } else { Get-NewHome $Model.Name $Model.GB }) $Model.Name
        if ($r -eq 'ok') { Write-Host "$($Model.Name): brought back from $($p.label)." -ForegroundColor Green; return }
        if ($r -eq 'stopped') { Write-Host 'Stopped.'; return }
    }
    Write-Host "$($Model.Name): no usable second copy on a connected drive."
}

# ---- health checks
$HealthPath = Join-Path $HOME '.ai-model-downloader-health.json'
function Read-Health { if ([IO.File]::Exists($HealthPath)) { try { return ([IO.File]::ReadAllText($HealthPath) | ConvertFrom-Json -AsHashtable) } catch { Write-Verbose 'Health notes not readable.' } }; @{} }
function Save-Health($Data) { Write-Safely $HealthPath ($Data | ConvertTo-Json -Depth 5 -Compress) }

# Reads one folder. Returns the names of damaged or missing files, or $null when it was stopped.
function Test-Folder([string]$Folder, [string]$Name) {
    $man = Read-Manifest $Folder
    if ($man.archive) {
        $exe = Find-Tool '7zr'
        if (-not $exe) { Write-Warning "$Name is packed, and 7-Zip is needed to check it."; return , @() }
        $r = Invoke-Watched -Exe $exe -Arguments @('t', '-y', (Join-Path $Folder "$($man.archive)")) -OnTick { Write-Status "health check: $Name  [P] stop" }
        if ($r.Paused) { return $null }
        return , @(if ($r.Code -ne 0) { "$($man.archive)" })
    }
    $sums = Get-KnownSums $Folder $man
    $bad = @()
    foreach ($f in $man.files) {
        try { Assert-SafePath "$($f.path)" } catch { continue }
        $path = Join-Path $Folder $f.path
        if (-not [IO.File]::Exists($path)) { $bad += "$($f.path)"; continue }
        if ([long]$f.size -and (Get-Length $path) -ne [long]$f.size) { $bad += "$($f.path)"; continue }
        if (-not $sums["$($f.path)"]) { continue }
        try { $sha = Get-Sha256 $path "health check: $Name," } catch { Write-Warning "$Name`: $($f.path) could not be read: $($_.Exception.Message)"; $bad += "$($f.path)"; continue }
        if ($null -eq $sha) { return $null }
        if ($sha -ne $sums["$($f.path)"]) { $bad += "$($f.path)" }
    }
    , $bad
}
# Tries, in this order: repair data, the other copy, and a new download. Returns what helped, or ''.
function Repair-Folder([string]$Folder, [string]$Name, [string[]]$Bad, [string[]]$Others, [bool]$IsCopy) {
    $how = Get-Opt 'healthFix'
    if ($how -eq 'report') { return '' }
    $man = Read-Manifest $Folder
    $par2 = if ([IO.File]::Exists((Join-Path $Folder '_repair.par2')) -and -not $man.archive) { Find-Tool 'par2' }
    if ($par2) {
        $r = Invoke-Watched -Exe $par2 -WorkingDirectory $Folder -Arguments @('repair', '--', '_repair.par2') -OnTick { Write-Status "repairing $Name  [P] stop" }
        if ($r.Code -eq 0) { $left = Test-Folder $Folder $Name; if ($null -ne $left -and -not $left.Count) { return 'repair data' } }
    }
    $sums = Get-KnownSums $Folder $man
    $still = @()
    foreach ($f in $Bad) {
        $fixed = $false
        foreach ($o in $Others) {
            $from = Join-Path $o $f; $to = Join-Path $Folder $f
            if (-not [IO.File]::Exists($from)) { continue }
            $sha = Copy-Hashed $from $to "bringing back $f`:"
            if ($null -eq $sha) { return '' }
            if (($sums[$f] -and $sha -eq $sums[$f]) -or (-not $sums[$f] -and $man.archive)) { [IO.File]::Move("$to.copying", $to, $true); $fixed = $true; break }
            [IO.File]::Delete("$to.copying")
        }
        if (-not $fixed) { $still += $f }
    }
    if (-not $still.Count) { return 'the other copy' }
    if ($how -eq 'all' -and -not $man.archive -and -not $IsCopy) {    # a second copy is mended from the main one, at the next check
        # The damaged file is set aside and fetched again like an unfinished download.
        foreach ($f in $man.files) { if ($still -contains "$($f.path)") { $p = Join-Path $Folder $f.path; if ([IO.File]::Exists($p)) { [IO.File]::Move($p, "$p.damaged", $true) }; $f.done = $false } }
        $man.status = 'paused'; $man.engine = 'files'; $man.downloaded = [long](@($man.files | Where-Object { $_.done }) | Measure-Object size -Sum).Sum
        Save-Manifest $Folder $man
        $script:FetchAgain.Add($Name)
        return 'a new download, which is in the queue'
    }
    ''
}
$script:FetchAgain = [System.Collections.Generic.List[string]]::new()
$script:Damaged = [System.Collections.Generic.List[string]]::new()

# $Names: these now. Without names: what is due, oldest first, up to the daily amount.
function Test-Health([string[]]$Names, [switch]$All, [double]$MaxGB = 0) {
    Find-Places
    $data = Read-Health
    $today = Get-Date -Format 'yyyy-MM-dd'
    $spent = if ($data['_day'] -and $data['_day'].date -eq $today) { [double]$data['_day'].gb } else { 0.0 }
    $limit = [double](Get-Opt 'healthAmount'); if (-not $limit) { $limit = [double]::MaxValue } ; if ($MaxGB) { $limit = [math]::Min($limit, $spent + $MaxGB) }
    $places = @(foreach ($r in Get-Roots) { @{ path = $r; id = 'main'; copy = $false } }) + @(if (Get-Opt 'healthCopies') { foreach ($p in $script:Places) { if ($p.role -eq 'copy' -and $p.online) { @{ path = $p.path; id = $p.id; copy = $true } } } })
    $days = [int](Get-Opt 'healthDays')
    $jobs = @(foreach ($p in $places) {
            foreach ($dir in Get-ChildItem -LiteralPath $p.path -Directory -ErrorAction SilentlyContinue) {
                $man = Read-Manifest $dir.FullName
                if (-not $man -or $man.status -ne 'complete') { continue }
                if ($Names -and $Names -notcontains "$($man.name)") { continue }
                $key = "$($p.id)|$($man.name)"
                $last = "$($data[$key].at)"
                if (-not $Names -and -not $All) { if (-not $days) { continue }; $since = if ($last) { $last } else { "$($man.updated)" }; $when = [datetime]::MinValue; if ([datetime]::TryParse($since, [cultureinfo]::InvariantCulture, 'None', [ref]$when) -and $when -gt (Get-Date).AddDays(-$days)) { continue } }
                [pscustomobject]@{ Key = $key; Name = "$($man.name)"; Folder = $dir.FullName; GB = [double]($man.files | Measure-Object size -Sum).Sum / 1e9; Last = $last; Copy = $p.copy }
            }
        }) | Sort-Object Last
    $good = 0; $n = 0
    foreach ($j in $jobs) {
        $n++
        if (Test-Pause) { Write-Host 'Stopped.'; break }
        if (-not $Names -and -not $All -and $spent -ge $limit) { break }
        $others = @(foreach ($p in $places) { $o = Join-Path $p.path (Get-SafeName $j.Name); if ($o -ne $j.Folder -and [IO.Directory]::Exists($o)) { $o } }) + @(foreach ($p in $script:Places) { if ($p.role -eq 'copy' -and $p.online) { $o = Join-Path $p.path (Get-SafeName $j.Name); if ($o -ne $j.Folder -and [IO.Directory]::Exists($o)) { $o } } }) | Select-Object -Unique
        $lock = Lock-Folder $j.Folder
        if (-not $lock) { continue }
        try {
            $bad = Test-Folder $j.Folder $j.Name
            if ($null -eq $bad) { Write-Host 'Stopped.'; break }
            $spent += $j.GB
            $state = 'good'; $fix = ''
            if ($bad.Count) {
                $fix = Repair-Folder $j.Folder $j.Name $bad $others $j.Copy
                $state = if ($fix) { 'repaired' } else { 'damaged' }
                $where = if ($j.Copy) { ' (second copy)' } else { '' }
                if ($fix) { Write-Warning "$($j.Name)$where`: $($bad.Count) damaged file(s), fixed with $fix." } else { Write-Warning "$($j.Name)$where`: $($bad.Count) damaged file(s): $(($bad | Select-Object -First 5) -join ', ')" }
                $script:Damaged.Add("$($j.Name)$where$(if ($fix) { ", fixed with $fix" })")
            }
            else { $good++ }
            $data[$j.Key] = @{ at = (Get-Date -Format 'yyyy-MM-dd HH:mm'); state = $state; files = @($bad); fix = $fix }
            $data['_day'] = @{ date = $today; gb = [math]::Round($spent, 2) }
            Save-Health $data
        }
        finally { $lock.Dispose(); Remove-Item -LiteralPath (Join-Path $j.Folder '_download.lock') -Force -ErrorAction SilentlyContinue }
    }
    if ($Names -or $All -or $n) { Write-Host "Health check: $good of $(@($jobs).Count) in order$(if ($script:Damaged.Count) { ", $($script:Damaged.Count) with damage" })." }
}

# ---- what runs by itself in the background: second copies, repair data, health checks. One thing at a time.
function Get-Upkeep {
    $have = @(Get-Downloads | Where-Object { $_.Status -eq 'complete' })
    $out = [System.Collections.Generic.List[object]]::new()
    $what = Get-Opt 'copyWhat'
    if ($what -ne 'off' -and @($script:Places | Where-Object { $_.role -eq 'copy' -and $_.online }).Count) {
        foreach ($d in $have) {
            $m = Get-ByName $d.Name
            if ($script:Copies[$d.Name] -and $script:Copies[$d.Name].Count -ge @($script:Places | Where-Object { $_.role -eq 'copy' -and $_.online }).Count) { continue }
            $gb = [math]::Max($d.Have, $d.Total) / 1e9
            if ((Get-Opt 'copyMax') -and $gb -gt (Get-Opt 'copyMax')) { continue }
            $flag = if ($m) { Get-Flag $m }
            $yes = switch ($what) { 'all' { $true } 'small' { $gb -le 20 } 'core' { $m.Set -eq 'Core' -or ($flag -and $flag.state -ne 'moved') } 'risk' { $flag -and $flag.state -ne 'moved' } }
            if ($yes) { $out.Add(@{ Do = 'copy'; Name = $d.Name }) }
        }
    }
    $protect = Get-Opt 'protectNew'
    if ($protect -ne 'off' -and (Find-Tool 'par2')) { foreach ($d in $have) { if (-not $d.Packed -and -not [IO.File]::Exists((Join-Path $d.Folder '_repair.par2')) -and ($protect -eq 'all' -or $d.Total -le 20e9)) { $out.Add(@{ Do = 'protect'; Name = $d.Name }) } } }
    if ([int](Get-Opt 'healthDays')) {
        $hour = (Get-Date).Hour
        $ok = switch (Get-Opt 'healthWhen') { 'any' { $true } 'night' { $hour -ge 1 -and $hour -lt 6 } default { -not $script:Slots.Count } }
        if ($ok) { $out.Add(@{ Do = 'health'; Name = '' }) }
    }
    $out.ToArray()
}
function Get-ByName([string]$Name) { foreach ($m in $Models) { if ($m.Name -eq $Name) { return $m } } }
$script:Keeper = $null
$script:KeeperLook = [DateTime]::MinValue
$script:KeeperSkip = @{}      # what did not work is tried again after a day
function Update-Keeper {
    if ($script:Keeper) {
        if (-not $script:Keeper.Handle.IsCompleted) {
            if ($script:Keeper.Do -eq 'health' -and (Get-Opt 'healthWhen') -eq 'idle' -and $script:Slots.Count) { $script:Keeper.Shared.Pause = $true }
            return $false
        }
        Close-Worker $script:Keeper
        $r = $script:Keeper.Shared.Result
        if ($r) { Complete-Upkeep $r; if (-not $r.Ok) { $script:KeeperSkip["$($script:Keeper.Do)|$($script:Keeper.Name)"] = (Get-Date).AddDays(1) } }
        if ($script:Keeper.Do -eq 'health') { $script:KeeperSkip['health|'] = (Get-Date).AddMinutes(30) }
        $script:Keeper = $null
        $script:KeeperLook = [DateTime]::UtcNow.AddSeconds(5)
        return $true
    }
    if ($script:Leaving -or $script:Job -or [DateTime]::UtcNow -lt $script:KeeperLook) { return $false }
    $script:KeeperLook = [DateTime]::UtcNow.AddMinutes(2)
    if ((Get-Opt 'copyWhat') -eq 'off' -and (Get-Opt 'protectNew') -eq 'off' -and (Get-Opt 'healthDays') -eq '0') { return $false }
    foreach ($u in Get-Upkeep) {
        $key = "$($u.Do)|$($u.Name)"
        if ($script:KeeperSkip[$key] -and $script:KeeperSkip[$key] -gt (Get-Date)) { continue }
        $shared = New-Shared
        $shared.Log = $script:Shared.Log; $shared.Extra = @{ Do = $u.Do }
        $script:Keeper = New-Worker $shared 'upkeep' @($u.Name)
        $script:Keeper.Do = $u.Do; $script:Keeper.Name = $u.Name
        break
    }
    $false
}
function Invoke-Upkeep([string]$Do, $List) {
    $ok = $true
    foreach ($m in $List) {
        if ($Do -eq 'copy') { $ok = [bool](Copy-Download $m | Select-Object -Last 1) }
        elseif ($Do -eq 'protect') { Protect-Download $m ([int](Get-Opt 'protectSize')); $ok = [IO.File]::Exists((Join-Path (Get-ModelFolder $m.Name) '_repair.par2')) }
    }
    if ($Do -eq 'health') { Test-Health }
    @{ Ok = $ok; Damaged = $script:Damaged.ToArray(); Again = $script:FetchAgain.ToArray() }
}
function Complete-Upkeep($Result) {
    if (@($Result.Damaged).Count) { Add-Alert 'Damage' 'damaged' @($Result.Damaged) }
    if (@($Result.Again).Count) { $null = Add-Downloads @($Result.Again) }
}

# ---- the planner
$script:Plan = $null
$QuantWord = '(?i)[\s._-]*\b(gguf|original|fp8|fp16|fp4|bf16|int8|int4|awq|gptq|mlx|nvfp4|comfyui|iq\d\w*|ud|q\d\w*|\d+bit|instruct|it|chat|hf)\b|\(.*?\)'
function Get-Family($m) { "$(($m.Name -replace $QuantWord, '' -replace '[^A-Za-z0-9.]+', ' ').Trim().ToLowerInvariant())|$([bool]$m.Unc)" }
function Test-Gguf($m) { "$($m.Source) $($m.Files) $($m.Name)" -match '(?i)gguf' }
function New-ArchivePlan {
    $style = Get-Opt 'planStyle'; $kinds = Get-Opt 'planKinds'; $topic = Get-Opt 'planTopic'; $version = Get-Opt 'planVersion'; $max = [double](Get-Opt 'planMax'); $size = [double](Get-Opt 'planSize')
    $keep = [double](Get-Opt 'planReserve') / 100
    $kindsWanted = switch ($kinds) { 'models' { , @('model') } 'modknow' { , @('model', 'knowledge') } 'know' { , @('knowledge') } 'soft' { , @('software') } default { , @('model', 'knowledge', 'software') } }
    # Several folders on one drive share its space, so every drive counts once.
    $room = 0.0; $seen = @{}
    foreach ($r in Get-Roots) {
        $free = Get-FreeBytes $r; if ($null -eq $free) { continue }
        $total = $free; $id = $r
        try { $d = [IO.DriveInfo]::new([IO.Path]::GetPathRoot([IO.Path]::GetFullPath($r))); if ($IsWindows) { $total = $d.TotalSize; $id = $d.Name } } catch { Write-Verbose 'Network folder.' }
        if ($seen[$id]) { continue }; $seen[$id] = $true
        $room += [math]::Max(0.0, $free / 1e9 - $keep * $total / 1e9)
    }
    $waiting = [double](@($script:Items | Where-Object { "$($_.GB)" -ne '-' } | ForEach-Object { [double]$_.GB }) | Measure-Object -Sum).Sum
    $room = [math]::Max(0.0, $room - $waiting)
    $budget = if ($size) { $size } else { $room }
    $year = (Get-Date).AddYears(-1).ToString('yyyy-MM-dd'); $quarter = (Get-Date).AddDays(-90).ToString('yyyy-MM-dd')
    $have = @{}
    if (Get-Opt 'planSkip') { foreach ($n in $script:HaveInfo.Keys) { $have[$n] = $true }; foreach ($n in $script:Away.Keys) { $have[$n] = $true }; foreach ($i in $script:Items) { $have[$i.Name] = $true } }
    $groups = @{}
    foreach ($m in $Models) {
        if ($have[$m.Name]) { continue }
        if ($m.Kind -notin $kindsWanted) { continue }
        if ($m.Source.StartsWith('web:')) { continue }    # a page to look at, not a file
        if ($m.Kind -eq 'model' -and -not (Test-Topic $m $topic)) { continue }
        if ($m.Kind -ne 'model' -and $topic -notin 'any', 'uncensored' -and $kinds -eq 'all' -and -not (Test-Topic $m $topic)) { continue }
        if ($m.Unc -and (Get-Opt 'planUnc') -eq 'no') { continue }
        if ($m.Warn -in 'gated', 'region' -and -not (Get-Opt 'planGated')) { continue }
        if ((Get-Opt 'planLicense') -eq 'open' -and $m.License -notmatch $OpenLicense) { continue }
        $flag = Get-Flag $m
        if ($flag -and $flag.state -eq 'gone') { continue }
        $gb = if ($m.GB -eq '-') { 0.3 } else { [double]$m.GB }
        if (($max -and $gb -gt $max) -or $gb -gt $budget) { continue }
        $gguf = Test-Gguf $m
        if ($m.Kind -eq 'model') { if (($version -eq 'onlygguf' -and -not $gguf) -or ($version -eq 'onlyoriginal' -and $gguf)) { continue } }
        $trust = Get-Trust $m
        if ($style -eq 'official' -and $m.Kind -eq 'model' -and $trust -ne 'Official maker') { continue }
        $fit = Get-Fit $m
        if ($style -eq 'pc' -and $m.Kind -eq 'model' -and $fit -eq 'big') { continue }
        $score = Get-Score $m
        $v = if ($null -eq $score) { 0.5 } else { $score / 100 }
        $why = if ($null -ne $score) { "liked $score%" } else { '' }
        if ($m.Set -eq 'Core') { $v += 0.25; $why = 'a first choice' }
        if ($m.Kind -eq 'model' -and ($gguf -eq ($version -eq 'gguf'))) { $v += 0.12 }
        switch ($style) {
            'pc' { if ($fit -eq 'gpu') { $v += 0.6; $why = 'runs on your graphics card' } }
            'risk' { if ($flag -and $flag.state -in 'locked', 'changed') { $v += 1.2; $why = $FlagWords[$flag.state] } elseif ($trust -eq 'Community, unvetted') { $v += 0.35; $why = 'from a single person' } elseif ($m.Unc) { $v += 0.25; $why = 'could be taken down' } elseif ($m.Released -and $m.Released -lt $year) { $v += 0.2; $why = 'older' } }
            'liked' { $v *= 2 }
            'new' { if ($m.Released -and $m.Released -gt $quarter) { $v += 0.8; $why = "new, $($m.Released)" } }
            'classic' { if ($m.Released -and $m.Released -lt $year) { $v += 0.8; $why = "from $($m.Released.Substring(0, 4))" } }
            'big' { $v += [math]::Log10($gb + 1) / 2 }
            'offline' { if ($m.Kind -eq 'knowledge') { $v += 0.7; $why = 'knowledge without internet' } elseif ($m.Kind -eq 'software') { $v += 0.4; $why = 'a tool to run or read it' } elseif ($fit -eq 'gpu') { $v += 0.3; $why = 'runs on this PC' } }
            'balanced' { if ($flag -and $flag.state -eq 'locked') { $v += 0.3 }; if ($trust -eq 'Official maker') { $v += 0.1 } }
        }
        $power = switch ($style) { 'small' { 0.8 } 'big' { 0.0 } default { 0.3 } }
        if (-not $groups[$m.Category]) { $groups[$m.Category] = [System.Collections.Generic.List[object]]::new() }
        $groups[$m.Category].Add([pscustomobject]@{ M = $m; GB = $gb; Key = $v / [math]::Pow($gb + 2, $power); Why = $why; Family = Get-Family $m })
    }
    $heads = @{}; $taken = @{}
    foreach ($c in @($groups.Keys)) { $groups[$c] = @($groups[$c] | Sort-Object @{ Expression = 'Key'; Descending = $true }, @{ Expression = { $_.M.No } }); $heads[$c] = 0; $taken[$c] = 0 }
    $left = $budget; $rows = [System.Collections.Generic.List[object]]::new(); $families = @{}; $one = -not (Get-Opt 'planTwins')
    $next = { param($c, $cap) $g = $groups[$c]; while ($heads[$c] -lt $g.Count) { $x = $g[$heads[$c]]; if ($x.GB -le $cap -and -not ($one -and $families[$x.Family])) { return $x }; if ($x.GB -gt $left -or ($one -and $families[$x.Family])) { $heads[$c]++ } else { return $null } } }
    $take = { param($c, $x) $rows.Add([ordered]@{ no = $x.M.No; name = $x.M.Name; gb = $x.GB; cat = $c; why = $x.Why }); $families[$x.Family] = $true; $taken[$c]++; $heads[$c]++ }
    if (Get-Opt 'planEach') { foreach ($c in @($groups.Keys | Sort-Object { $groups[$_][0].GB })) { $x = $null; foreach ($y in $groups[$c]) { if ($y.GB -le [math]::Min($left, [math]::Max(1, $budget * 0.05)) -and -not ($one -and $families[$y.Family])) { $x = $y; break } }; if ($x) { $rows.Add([ordered]@{ no = $x.M.No; name = $x.M.Name; gb = $x.GB; cat = $c; why = $x.Why }); $families[$x.Family] = $true; $taken[$c]++; $left -= $x.GB; $groups[$c] = @($groups[$c] | Where-Object { $_ -ne $x }) } } }
    while ($rows.Count -lt 1500) {
        $best = $null; $bestC = ''; $bestV = -1
        foreach ($c in $groups.Keys) { $x = & $next $c $left; if ($x) { $v = $x.Key * [math]::Pow(0.94, $taken[$c]); if ($v -gt $bestV) { $best = $x; $bestV = $v; $bestC = $c } } }
        if (-not $best) { break }
        & $take $bestC $best
        $left -= $best.GB
    }
    $script:Plan = @{ rows = $rows.ToArray(); gb = [math]::Round(($rows | ForEach-Object { $_.gb } | Measure-Object -Sum).Sum, 1); budget = [math]::Round($budget, 1); room = [math]::Round($room, 1); at = (Get-Date -Format 'HH:mm') }
}

# ---- rules that download by themselves
$AutoPath = Join-Path $HOME '.ai-model-downloader-auto.json'
function Read-Auto { if ([IO.File]::Exists($AutoPath)) { try { $d = [IO.File]::ReadAllText($AutoPath) | ConvertFrom-Json; return @{ got = @($d.got); picks = @($d.picks) } } catch { Write-Verbose 'Notes not readable.' } }; @{ got = @(); picks = @() } }
function Save-Auto($Data) { Write-Safely $AutoPath (@{ got = @($Data.got | Select-Object -Last 2000); picks = @($Data.picks) } | ConvertTo-Json -Depth 4 -Compress) }
function Get-AutoSpent($Data) { $from = (Get-Date).AddDays(-30).ToString('yyyy-MM-dd'); [double](@($Data.got | Where-Object { "$($_.at)" -ge $from } | ForEach-Object { [double]$_.gb }) | Measure-Object -Sum).Sum }
function Invoke-AutoRules([switch]$Look) {
    $mode = Get-Opt 'autoMode'
    if ($mode -eq 'off' -and -not $Look) { return }
    $data = Read-Auto
    $spent = Get-AutoSpent $data; $month = [double](Get-Opt 'autoMonth'); $max = [double](Get-Opt 'autoMax'); $top = [int](Get-Opt 'autoTrend')
    $done = @{}; foreach ($g in $data.got) { $done["$($g.name)"] = $true }
    $lately = (Get-Date).AddDays(-3).ToString('yyyy-MM-dd')
    $hits = @(foreach ($m in $Models) {
            if ($m.Kind -ne 'model' -or $done[$m.Name] -or $script:HaveInfo.ContainsKey($m.Name) -or $script:Away[$m.Name] -or (Get-QueueItem $m.Name)) { continue }
            $flag = Get-Flag $m
            $why = if ($flag -and $flag.state -eq 'locked' -and (Get-Opt 'autoLocked')) { 'locked at its source' } elseif ($flag -and $flag.state -eq 'changed' -and (Get-Opt 'autoChanged')) { 'changed at its source' } elseif ((Get-Opt 'autoNew') -and "$($m.Added)" -ge $lately) { 'new in the list' } elseif ($top -and $m.Rank -gt 0 -and $m.Rank -le $top) { "trending, place $($m.Rank)" }
            if (-not $why -or $m.GB -eq '-') { continue }
            if (($flag -and $flag.state -eq 'gone') -or ($flag -and $flag.state -eq 'locked' -and -not $script:Shared.Token -and $mode -eq 'go')) { continue }
            if (($max -and [double]$m.GB -gt $max) -or -not (Test-Topic $m (Get-Opt 'autoTopic')) -or ($m.Unc -and (Get-Opt 'autoUnc') -eq 'no')) { continue }
            if (((Get-Opt 'autoOfficial') -and (Get-Trust $m) -ne 'Official maker') -or ((Get-Opt 'autoFits') -and (Get-Fit $m) -ne 'gpu')) { continue }
            $score = Get-Score $m
            if ([int](Get-Opt 'autoScore') -and [int]$score -lt [int](Get-Opt 'autoScore')) { continue }
            [pscustomobject]@{ no = $m.No; name = $m.Name; gb = [double]$m.GB; why = $why; first = $(if ($why -like 'locked*') { 0 } elseif ($why -like 'changed*') { 1 } else { 2 }); score = [int]$score }
        }) | Sort-Object first, @{ Expression = 'score'; Descending = $true }
    $picks = @(); $free = [long](@(Get-Roots | ForEach-Object { [long](Get-FreeBytes $_) }) | Measure-Object -Maximum).Maximum / 1e9 - (Get-Opt 'placeKeep')
    foreach ($h in $hits) {
        if ($picks.Count -ge [int](Get-Opt 'autoRun')) { break }
        if (($month -and ($spent + $h.gb) -gt $month) -or $h.gb -gt $free) { continue }
        $picks += $h | Select-Object no, name, gb, why
        $spent += $h.gb; $free -= $h.gb
    }
    if ($Look -or $mode -eq 'suggest') {
        $old = @($data.picks | ForEach-Object { "$($_.name)" })
        $fresh = @($picks | Where-Object { $old -notcontains $_.name })
        $data.picks = @($picks); Save-Auto $data
        if (-not $Look -and $fresh.Count) { Add-Alert 'Auto' 'suggested' @($fresh.name) }
        return
    }
    if (-not $picks.Count) { return }
    $data.got = @($data.got) + @($picks | ForEach-Object { @{ name = $_.name; gb = $_.gb; at = (Get-Date -Format 'yyyy-MM-dd'); why = $_.why } })
    Save-Auto $data
    foreach ($p in $picks) { $script:Shared.Log.Enqueue("Rule: $($p.name) ($($p.gb) GB), $($p.why)") }
    if ($mode -eq 'hold') { foreach ($p in $picks) { $null = Add-QueueItem $p.name 'paused' }; Save-Queue } else { $null = Add-Downloads @($picks.name) }
    Add-Alert 'Auto' $(if ($mode -eq 'hold') { 'put in the queue' } else { 'downloading' }) @($picks.name)
}

# ---- try a model
$TriesPath = Join-Path $HOME '.ai-model-downloader-tries.json'
$script:Tries = @{}
$TryText = @{ quick = 'Explain in a few sentences why the sky is blue.'; story = 'Write a short story about a lighthouse keeper who finds a message in a bottle.'; code = 'Write a Python function that returns the n-th prime number, with a short example.'; reason = 'A boat covers 24 miles downstream in 2 hours and returns in 3 hours. What are the speed of the boat in still water and the speed of the current? Show your steps.' }
function Import-Tries { $script:Tries = @{}; if ([IO.File]::Exists($TriesPath)) { try { $script:Tries = [IO.File]::ReadAllText($TriesPath) | ConvertFrom-Json -AsHashtable } catch { $script:Tries = @{} } } }
function Get-LlamaServer {
    $dir = Join-Path $ToolDir 'llama'
    $exe = if ($IsWindows) { 'llama-server.exe' } else { 'llama-server' }
    $here = Get-ChildItem -LiteralPath $dir -Recurse -File -Filter $exe -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($here) { return $here.FullName }
    $found = Get-Command -Name $exe -CommandType Application -ErrorAction SilentlyContinue | Select-Object -First 1
    if ($found) { return $found.Source }
    if (-not $IsWindows) { Write-Warning 'llama.cpp was not found. Install it with your package manager.'; return }
    # The Vulkan build runs on AMD, NVIDIA and Intel cards alike.
    # The Windows files are in the numbered builds, not in the newest finished release.
    $release = $null; $asset = $null
    foreach ($r in Invoke-RestMethod -Uri 'https://api.github.com/repos/ggml-org/llama.cpp/releases?per_page=15' -Headers @{ 'User-Agent' = 'ai-model-downloader' } -TimeoutSec 60 | ForEach-Object { $_ }) {
        $asset = $r.assets | Where-Object { $_.name -match '^llama-.*bin-win-vulkan-x64\.zip$' } | Select-Object -First 1
        if ($asset) { $release = $r; break }
    }
    if (-not $asset -or -not "$($asset.browser_download_url)".StartsWith('https://github.com/ggml-org/llama.cpp/releases/download/')) { Write-Warning 'No Windows version of llama.cpp was found. Get it from https://github.com/ggml-org/llama.cpp/releases'; return }
    if ("$(Read-Host "Get llama.cpp $($release.tag_name), $(Format-Size $asset.size), from github.com? It runs the test. [Y/n]")" -match '^\s*n') { return }
    $null = [IO.Directory]::CreateDirectory($dir)
    $zip = Join-Path $dir 'llama.zip'
    try {
        Write-Status 'fetching llama.cpp'
        Invoke-WebRequest -Uri $asset.browser_download_url -OutFile $zip -MaximumRetryCount 3 -RetryIntervalSec 3
        $digest = "$($asset.digest)" -replace '^sha256:', ''
        if (-not $digest -or (Get-FileHash -LiteralPath $zip -Algorithm SHA256).Hash -ne $digest) { throw 'llama.cpp does not match the checksum GitHub lists; not used.' }
        Expand-Archive -LiteralPath $zip -DestinationPath $dir -Force
    }
    finally { if ([IO.File]::Exists($zip)) { [IO.File]::Delete($zip) } }
    (Get-ChildItem -LiteralPath $dir -Recurse -File -Filter $exe | Select-Object -First 1).FullName
}
function Test-Model($Model) {
    $have = Get-Finished $Model
    if (-not $have) { return }
    $file = @(Get-ChildItem -LiteralPath $have.Folder -Recurse -File -Filter '*.gguf' | Where-Object { $_.FullName -notmatch $HelperFile -and $_.Name -notmatch 'mmproj' } | Sort-Object FullName)[0]
    if (-not $file) { Write-Host "$($Model.Name): only GGUF chat models can be tried here. This one has no GGUF file."; return }
    $exe = Get-LlamaServer
    if (-not $exe) { return }
    $l = [System.Net.Sockets.TcpListener]::new([System.Net.IPAddress]::Loopback, 0); $l.Start(); $port = $l.LocalEndpoint.Port; $l.Stop()
    $arguments = @('-m', $file.FullName, '--host', '127.0.0.1', '--port', "$port", '-c', (Get-Opt 'tryContext'), '-np', '1')
    switch (Get-Opt 'tryDevice') { 'gpu' { $arguments += '-ngl', '999' } 'cpu' { $arguments += '-ngl', '0' } }    # without -ngl llama.cpp fits the model to the card by itself
    $log = Join-Path ([IO.Path]::GetTempPath()) "try-$([guid]::NewGuid().ToString('N'))"
    Write-Host "Starting $($Model.Name). Loading can take a minute..."
    $watch = [System.Diagnostics.Stopwatch]::StartNew()
    $startInfo = @{ FilePath = $exe; ArgumentList = @($arguments | ForEach-Object { if ($_ -match '\s') { "`"$_`"" } else { $_ } }); PassThru = $true; RedirectStandardError = "$log.err"; RedirectStandardOutput = "$log.out" }
    if ($IsWindows) { $startInfo.WindowStyle = 'Hidden' }
    $p = Start-Process @startInfo
    try {
        $ready = $false
        while (-not $p.HasExited -and $watch.Elapsed.TotalMinutes -lt 10) {
            if (Test-Pause) { Write-Host 'Stopped.'; return }
            try { if ((Invoke-RestMethod -Uri "http://127.0.0.1:$port/health" -TimeoutSec 3 -NoProxy).status -eq 'ok') { $ready = $true; break } } catch { Start-Sleep -Milliseconds 500 }
            Write-Status "loading $($Model.Name), $([int]$watch.Elapsed.TotalSeconds) s  [P] stop"
        }
        if (-not $ready) { $tail = @(Get-Content -LiteralPath "$log.err" -Tail 3 -ErrorAction SilentlyContinue) -join ' '; Write-Warning "$($Model.Name) did not start: $tail"; $script:Tries[$Model.Name] = @{ ok = $false; at = (Get-Date -Format 'yyyy-MM-dd'); note = 'did not start' }; return }
        $load = $watch.Elapsed.TotalSeconds
        $what = Get-Opt 'tryWhat'; $ask = if ($what -eq 'own' -and (Get-Opt 'tryOwn')) { Get-Opt 'tryOwn' } elseif ($TryText[$what]) { $TryText[$what] } else { $TryText.quick }
        Write-Status "$($Model.Name) is answering"
        $body = @{ messages = @(@{ role = 'user'; content = $ask }); max_tokens = [int](Get-Opt 'tryTokens'); temperature = 0.7 } | ConvertTo-Json -Depth 5
        $r = Invoke-RestMethod -Uri "http://127.0.0.1:$port/v1/chat/completions" -Method Post -Body ([Text.Encoding]::UTF8.GetBytes($body)) -ContentType 'application/json' -TimeoutSec 900 -NoProxy
        $speed = [math]::Round([double]$r.timings.predicted_per_second, 1); $read = [math]::Round([double]$r.timings.prompt_per_second, 1)
        $answer = "$($r.choices[0].message.content)"; if (-not $answer.Trim()) { $answer = "$($r.choices[0].message.reasoning_content)" }
        $script:Tries[$Model.Name] = @{ ok = $true; at = (Get-Date -Format 'yyyy-MM-dd'); speed = $speed; read = $read; load = [math]::Round($load, 1); device = (Get-Opt 'tryDevice'); answer = $answer.Substring(0, [math]::Min(3000, $answer.Length)) }
        Write-Host "$($Model.Name): $speed tokens a second, loaded in $([math]::Round($load, 1)) s. $(if ($speed -ge 20) { 'Fast.' } elseif ($speed -ge 7) { 'About reading speed.' } else { 'Slow.' })" -ForegroundColor Green
    }
    finally {
        if (-not $p.HasExited) { $p.Kill($true); $null = $p.WaitForExit(5000) }
        foreach ($f in "$log.err", "$log.out") { if ([IO.File]::Exists($f)) { try { [IO.File]::Delete($f) } catch { Write-Verbose 'Log still open.' } } }
        Write-Safely $TriesPath ($script:Tries | ConvertTo-Json -Depth 4)
    }
}

# ---- alerts
$SecretPath = Join-Path $HOME '.ai-model-downloader-secret'
$script:AlertBag = [System.Collections.Generic.List[object]]::new()
$script:AlertLast = [DateTime]::MinValue
$script:AlertNote = ''
$script:Alerter = $null
# Kept in a file of its own. On Windows it is encrypted for your account on this PC.
function Set-AlertSecret([string]$Text) {
    if (-not $Text.Trim()) { if ([IO.File]::Exists($SecretPath)) { [IO.File]::Delete($SecretPath) }; return }
    Write-Safely $SecretPath (ConvertFrom-SecureString (ConvertTo-SecureString $Text.Trim() -AsPlainText -Force))
    if (-not $IsWindows) { [IO.File]::SetUnixFileMode($SecretPath, 'UserRead, UserWrite') }
}
function Get-AlertSecret { if ([IO.File]::Exists($SecretPath)) { try { [System.Net.NetworkCredential]::new('', (ConvertTo-SecureString ([IO.File]::ReadAllText($SecretPath).Trim()))).Password } catch { '' } } else { '' } }
# Somewhere to send it: a channel, or a paired phone with notifications on
function Test-CanAlert { (Get-Opt 'alertBy') -ne 'off' -or ($script:RemoteOn -and (Test-HasPush)) }
function Add-Alert([string]$Kind, [string]$What, [string[]]$Names) {
    if (-not (Test-CanAlert) -or -not $Names.Count -or -not (Get-Opt "alert$Kind")) { return }
    $script:AlertBag.Add(@{ What = $What; Names = $Names })
}
function Test-Quiet([datetime]$Now = (Get-Date)) {
    if ((Get-Opt 'alertQuiet') -notmatch '^(\d+)-(\d+)$') { return $false }
    $Now.Hour -ge [int]$Matches[1] -or $Now.Hour -lt [int]$Matches[2]
}
function Get-AlertText($Bag) {
    $lines = foreach ($g in $Bag | Group-Object { $_.What }) {
        $names = @($g.Group | ForEach-Object { $_.Names })
        if ((Get-Opt 'alertNames') -eq 'count') { "$($names.Count) $($g.Name)" } else { "$($g.Name.Substring(0, 1).ToUpper())$($g.Name.Substring(1)): $(($names | Select-Object -First 8) -join ', ')$(if ($names.Count -gt 8) { " and $($names.Count - 8) more" })" }
    }
    $lines -join "`n"
}
function Show-Notice([string]$title, [string]$Text) {
    Add-Type -AssemblyName System.Windows.Forms, System.Drawing
    $icon = [System.Windows.Forms.NotifyIcon]::new()
    try { $icon.Icon = [System.Drawing.SystemIcons]::Information; $icon.Visible = $true; $icon.ShowBalloonTip(8000, $title, $Text, [System.Windows.Forms.ToolTipIcon]::Info); $until = (Get-Date).AddSeconds(8); while ((Get-Date) -lt $until) { [System.Windows.Forms.Application]::DoEvents(); Start-Sleep -Milliseconds 100 } } finally { $icon.Dispose() }
}
# To the paired phones and to the channel that is set. Only = just this phone. Returns the phones that took their permission back.
function Send-Alert([string]$Text, [string]$Only = '') {
    $phones = if ($Only -or ($script:RemoteOn -and (Test-HasPush))) { Send-Push $Text $Only }
    if ($phones) { $phones.Gone }
    if (-not $Only -and (Get-Opt 'alertBy') -ne 'off') { Send-ToChannel $Text }
    if ($phones -and -not $phones.Sent) { throw $(if ($phones.Why) { $phones.Why } else { 'this phone has notifications switched off' }) }
}
function Send-ToChannel([string]$Text) {
    $by = Get-Opt 'alertBy'; $secret = Get-AlertSecret; $title = 'AI Model Downloader'
    if ($by -notin 'off', 'windows' -and -not $secret) { throw 'Enter your topic, token or address first.' }
    $post = { param($Url, $Data) $null = Invoke-RestMethod -Uri $Url -Method Post -Body ([Text.Encoding]::UTF8.GetBytes(($Data | ConvertTo-Json -Depth 4))) -ContentType 'application/json; charset=utf-8' -TimeoutSec 30 -MaximumRedirection 0 }
    try {
        switch ($by) {
            'ntfy' { if ($secret -notmatch '^[A-Za-z0-9_-]{1,64}$') { throw 'A topic has only letters, digits, - and _, at most 64.' }; & $post (Get-Opt 'alertServer').TrimEnd('/') @{ topic = $secret; title = $title; message = $Text } }
            'discord' { if ($secret -notmatch '^https://(\w+\.)?discord(app)?\.com/api/webhooks/') { throw 'That is not a Discord webhook address.' }; & $post $secret @{ content = "**$title**`n$($Text.Substring(0, [math]::Min(1800, $Text.Length)))"; allowed_mentions = @{ parse = @() } } }
            'telegram' { if ($secret -notmatch '^\d+:[\w-]+$') { throw 'That is not a bot token.' }; if (-not (Get-Opt 'alertChat')) { throw 'Enter the chat number as well.' }; & $post "https://api.telegram.org/bot$secret/sendMessage" @{ chat_id = (Get-Opt 'alertChat'); text = "$title`n$Text" } }
            'webhook' { if ($secret -notmatch '^https?://\S+$') { throw 'The address has to start with https://.' }; & $post $secret @{ title = $title; message = $Text } }
            'windows' {
                if (-not $IsWindows) { throw 'Notices on the PC work on Windows only.' }
                Show-Notice $title $Text
            }
        }
    }
    catch { throw "$($_.Exception.Message)".Replace($(if ($secret) { $secret } else { [char]0 }), '***') }    # an error text never shows the secret
}
# Called about once a second. Sends what has gathered, as often as is allowed.
function Update-Alerts {
    if ($script:Alerter) {
        if (-not $script:Alerter.Handle.IsCompleted) { return }
        Close-Worker $script:Alerter
        $script:AlertNote = "$($script:Alerter.Shared.Result)"
        if (@($script:Alerter.Shared.Gone).Count) { Complete-Push @($script:Alerter.Shared.Gone) }
        $script:Alerter = $null
    }
    if (-not $script:AlertBag.Count -or (Test-Quiet) -or $script:Leaving) { return }
    if ([DateTime]::UtcNow -lt $script:AlertLast.AddMinutes($(if ((Get-Opt 'alertBundle') -eq '1') { 0.2 } else { [int](Get-Opt 'alertBundle') }))) { return }
    $script:AlertLast = [DateTime]::UtcNow
    Start-Alert (Get-AlertText $script:AlertBag)
    $script:AlertBag.Clear()
}
function Start-Alert([string]$Text, [string]$Only = '') {
    $shared = New-Shared; $shared.Log = $script:Shared.Log; $shared.Extra = @{ Text = $Text; Only = $Only }
    $script:Alerter = New-Worker $shared 'alert' @()
}

# ---- what the panel shows under the settings: lines of text, the same in the window and on the page
function Get-SectionReport([string]$Id) {
    switch ($Id) {
        'plan' {
            if (-not $script:Plan) { return 'No plan yet. Choose what you like above, then press Make a plan.' }
            $p = $script:Plan
            "$($p.rows.Count) items, $($p.gb) GB of $($p.budget) GB. Free for downloads now: $($p.room) GB."
            if ($p.gb -gt $p.room) { 'This is more than fits on the connected drives now. Add a drive, or make the plan smaller.' }
            foreach ($g in $p.rows | Group-Object { $_.cat } | Sort-Object Count -Descending) {
                ''; "$($g.Name) ($($g.Count), $([math]::Round(($g.Group | ForEach-Object { $_.gb } | Measure-Object -Sum).Sum, 1)) GB)"
                foreach ($r in $g.Group) { "   $($r.name), $([math]::Round($r.gb, 2)) GB$(if ($r.why) { ", $($r.why)" })" }
            }
        }
        'drives' {
            "Main folder: $($script:Root), $(Format-Size ([long](Get-FreeBytes $script:Root))) free"
            $i = 0
            foreach ($p in $script:Places) { $i++; $c = $script:Catalog[$p.id]; $n = if ($c) { @($c.items.Keys).Count } else { 0 }; "$i. $($p.label), $(if ($p.role -eq 'copy') { 'second copies' } else { 'downloads' }), $n item(s), $(if ($p.online) { "$(Format-Size ([long](Get-FreeBytes $p.path))) free" } else { "not connected, last seen $($c.seen)" })" }
            $twice = @($script:HaveInfo.Keys | Where-Object { $script:Copies[$_] }).Count
            "$twice of $($script:HaveInfo.Count) downloads here have a second copy."
        }
        'health' {
            $d = Read-Health
            $rows = @($d.GetEnumerator() | Where-Object { $_.Key -ne '_day' })
            if (-not $rows.Count) { return 'Nothing was checked yet.' }
            $bad = @($rows | Where-Object { $_.Value.state -ne 'good' })
            "$($rows.Count - $bad.Count) of $($rows.Count) checked downloads are in order.$(if ($d['_day']) { " Read on $($d['_day'].date): $([math]::Round($d['_day'].gb, 1)) GB." })"
            foreach ($r in $bad) { $id, $name = $r.Key -split '\|', 2; "$name$(if ($id -ne 'main') { ' (second copy)' }): $(if ($r.Value.state -eq 'repaired') { "repaired with $($r.Value.fix)" } else { "DAMAGED, $(@($r.Value.files) -join ', ')" }), $($r.Value.at)" }
        }
        'auto' {
            $d = Read-Auto
            "Taken by rules in the last 30 days: $([math]::Round((Get-AutoSpent $d), 1)) GB."
            if ($d.picks.Count) { 'Suggestions:'; foreach ($p in $d.picks) { "   $($p.name), $($p.gb) GB, $($p.why)" } } else { 'No suggestions right now.' }
            $last = @($d.got | Select-Object -Last 8); if ($last.Count) { 'Taken last:'; foreach ($p in $last) { "   $($p.at)  $($p.name), $($p.gb) GB, $($p.why)" } }
        }
        'try' {
            if (-not $script:Tries.Count) { return 'Nothing was tried yet. Tick one or more downloaded GGUF chat models, then press Try ticked now.' }
            foreach ($t in $script:Tries.GetEnumerator() | Sort-Object { -[double]$_.Value.speed }) { if ($t.Value.ok) { "$($t.Key): $($t.Value.speed) tokens a second, loaded in $($t.Value.load) s ($($t.Value.at))"; "   $(($t.Value.answer -replace '\s+', ' ').Substring(0, [math]::Min(400, ($t.Value.answer -replace '\s+', ' ').Length)))" } else { "$($t.Key): $($t.Value.note) ($($t.Value.at))" } }
        }
        'alerts' {
            if ([IO.File]::Exists($SecretPath)) { 'Topic, token or address: entered.' } else { 'Topic, token or address: not entered yet.' }
            if ($script:AlertNote) { $script:AlertNote }
            if ($script:AlertBag.Count) { "$($script:AlertBag.Count) message(s) wait$(if (Test-Quiet) { ' for the end of the quiet hours' })." }
        }
    }
}
function Get-ArchiveView {
    [ordered]@{
        scenarios = @($Scenarios | ForEach-Object { [ordered]@{ id = $_.id; title = $_.title; text = $_.text; on = $script:Scenario -eq $_.id } })
        sections  = @($OptionSpec | ForEach-Object {
                [ordered]@{ id = $_.id; title = $_.title; text = $_.text; acts = $_.acts; report = @(Get-SectionReport $_.id)
                    items = @($_.items | ForEach-Object { $o = $_; [ordered]@{ k = $o.k; t = $o.t; label = $o.label; value = Get-Opt $o.k; of = @(if ($o.of) { foreach ($c in $o.of.GetEnumerator()) { , @("$($c.Key)", "$($c.Value)") } }) } }) }
            })
        plan      = @(if ($script:Plan) { $script:Plan.rows | ForEach-Object { $_.no } })
    }
}
# Every button of the panel, for the window and the page. Returns a message.
function Invoke-ArchiveAction([string]$Op, [string]$Value, [string[]]$Names) {
    switch ($Op) {
        'opt' { $k, $v = $Value -split '=', 2; if (-not (Set-Opt $k $v)) { throw 'That value does not work here.' }; $script:Scenario = ''; Save-Config; $script:KeeperLook = [DateTime]::UtcNow.AddSeconds(5); return '' }
        'scenario' { if (-not (Use-Scenario $Value)) { throw 'Unknown setup.' }; Save-Config; $n = ($Scenarios | Where-Object { $_.id -eq $Value }); $extra = if ($n.set.copyWhat -and $n.set.copyWhat -ne 'off' -and -not @($script:Places | Where-Object { $_.role -eq 'copy' }).Count) { ' Add a drive for second copies to make full use of it.' }; return "Set: $($n.title).$extra" }
        'plan' { New-ArchivePlan; if (-not $script:Plan.rows.Count) { return 'Nothing fits these choices.' }; return "$($script:Plan.rows.Count) items, $($script:Plan.gb) GB." }
        'plantick' { if (-not $script:Plan) { throw 'Make a plan first.' }; return '' }
        'planqueue' { if (-not $script:Plan -or -not $script:Plan.rows.Count) { throw 'Make a plan first.' }; $n = Add-Downloads @($script:Plan.rows | ForEach-Object { $_.name }); return "$n added to the queue." }
        'placeadd' { $l = Add-Place $Value 'more'; Update-HaveInfo; return "Added: $l" }
        'copyadd' { $l = Add-Place $Value 'copy'; Update-HaveInfo; $script:KeeperLook = [DateTime]::UtcNow.AddSeconds(5); return "Second copies can go to $l" }
        'placedrop' { $l = Remove-Place ($Value -as [int]); Update-HaveInfo; return "Forgotten: $l. Its files are still there." }
        { $_ -in 'copy', 'restore', 'health', 'try' } { if (-not $Names.Count) { throw 'Tick the downloads you want first.' }; Start-AnyJob $_ $Names; return '' }
        'healthall' { Start-AnyJob 'healthall' @(); return '' }
        'autonow' { Invoke-AutoRules -Look; $n = (Read-Auto).picks.Count; return $(if ($n) { "$n suggestion(s)." } else { 'No rule fits anything right now.' }) }
        'autoqueue' { $d = Read-Auto; if (-not $d.picks.Count) { throw 'There are no suggestions.' }; $n = Add-Downloads @($d.picks | ForEach-Object { "$($_.name)" }); $d.got = @($d.got) + @($d.picks | ForEach-Object { @{ name = $_.name; gb = $_.gb; at = (Get-Date -Format 'yyyy-MM-dd'); why = $_.why } }); $d.picks = @(); Save-Auto $d; return "$n added to the queue." }
        'autoclear' { $d = Read-Auto; $d.picks = @(); Save-Auto $d; return 'Cleared.' }
        'tryclear' { $script:Tries = @{}; Write-Safely $TriesPath '{}'; return 'Cleared.' }
        'alertsecret' { Set-AlertSecret $Value; return $(if ($Value.Trim()) { 'Saved. Press Send a test.' } else { 'Removed.' }) }
        'alerttest' { if (-not (Test-CanAlert)) { throw 'Choose how to send first.' }; if ($script:Alerter) { return 'Still sending the last one.' }; $script:AlertNote = 'Sending...'; Start-Alert 'This is a test. Alerts work.'; return 'Sending a test.' }
    }
    throw 'Unknown request.'
}
function Start-AnyJob([string]$Mode, [string[]]$Names) { if ($script:Window) { if ($script:Job) { throw 'Another task is still running. Wait for it, or press Stop.' }; Start-Task $Mode $Names } else { Start-WebJob $Mode $Names } }

