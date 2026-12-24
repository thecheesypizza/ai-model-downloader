# ------------------------------------------------------------ phone remote ------------------------------------------------------------
# The same web page on your phone, for the window as well as for Start Web Page.
#   Phone -> Tailscale (your own private network, encrypted) -> tailscale serve on this PC -> 127.0.0.1 -> this program
# The program itself keeps listening on 127.0.0.1 only; nothing is opened in the firewall or put on the internet.
# A request from a phone needs three things: the right host name, your own Tailscale sign-in (Tailscale writes it into every request
# and removes what a visitor puts there), and the key that this phone got when it was paired with a code from the PC.
$PhonesPath = Join-Path $HOME '.ai-model-downloader-phones'
$script:RemoteOn = $false        # the switch, remembered between runs
$script:RemoteServe = 0          # the port at Tailscale that is ours
$script:Remote = @{ State = 'off'; Text = ''; Link = ''; Host = ''; Login = ''; Url = '' }
$script:RemoteJob = $null
$script:PairCode = $null         # @{ Code; Until; Left }
$script:Phones = $null           # @{ phones = @(...); vapid = @{...} }
$script:PhoneSeen = @{}
$script:PhoneLook = [DateTime]::MinValue
$script:Caller = 'pc'; $script:Phone = $null
$RemotePorts = 8443, 9443, 10443, 11443, 12443

function Get-Hash([string]$Text) { [Convert]::ToHexString([System.Security.Cryptography.SHA256]::HashData([Text.Encoding]::UTF8.GetBytes($Text))).ToLowerInvariant() }
function ConvertTo-B64Url([byte[]]$Bytes) { [Convert]::ToBase64String($Bytes).TrimEnd('=').Replace('+', '-').Replace('/', '_') }
function ConvertFrom-B64Url([string]$Text) { $t = $Text.Replace('-', '+').Replace('_', '/'); , [Convert]::FromBase64String($t + ('=' * ((4 - $t.Length % 4) % 4))) }

# ---- the paired phones. On Windows the file is encrypted for your account on this PC, like the address for alerts.
function Read-Phones {
    if ($script:Phones) { return $script:Phones }
    $data = $null
    if ([IO.File]::Exists($PhonesPath)) {
        try { $data = [System.Net.NetworkCredential]::new('', (ConvertTo-SecureString ([IO.File]::ReadAllText($PhonesPath).Trim()))).Password | ConvertFrom-Json -AsHashtable } catch { Write-Verbose 'Paired phones not readable.' }
    }
    if (-not $data) { $data = @{} }
    $data.phones = @($data.phones | Where-Object { $_ -and "$($_.id)" -and "$($_.hash)" -match '^[0-9a-f]{64}$' })
    $script:Phones = $data
    $data
}
function Save-Phones {
    Write-Safely $PhonesPath (ConvertFrom-SecureString (ConvertTo-SecureString (ConvertTo-Json -InputObject $script:Phones -Depth 6 -Compress) -AsPlainText -Force))
    if (-not $IsWindows) { [IO.File]::SetUnixFileMode($PhonesPath, 'UserRead, UserWrite') }
}
function Test-HasPush { [bool]@((Read-Phones).phones | Where-Object { $_.sub }).Count }
function Find-Phone([string]$Key) {
    if ($Key -notmatch '^[0-9a-f]{64}$') { return }
    $hash = Get-Hash $Key
    foreach ($p in (Read-Phones).phones) { if (Test-SameText $hash $p.hash) { return $p } }
}

# ---- pairing: a code on the PC, good once, for ten minutes and five tries
function New-PairCode {
    $n = [System.Security.Cryptography.RandomNumberGenerator]::GetInt32(0, 100000000)
    $script:PairCode = @{ Code = $n.ToString('00000000'); Until = [DateTime]::UtcNow.AddMinutes(10); Left = 5 }
}
function Get-PairCode { if ($script:PairCode -and $script:PairCode.Left -gt 0 -and [DateTime]::UtcNow -lt $script:PairCode.Until) { $script:PairCode } }
function Add-Phone([string]$Code, [string]$Name) {
    $now = Get-PairCode
    if (-not $now) { throw 'This code is not valid any more. Press New code on the PC and use that one.' }
    if (-not (Test-SameText ($Code -replace '\D', '') $now.Code)) {
        $now.Left--
        throw $(if ($now.Left -gt 0) { "Wrong code. $($now.Left) more $(if ($now.Left -eq 1) { 'try' } else { 'tries' })." } else { 'Wrong code. Press New code on the PC.' })
    }
    $data = Read-Phones
    if ($data.phones.Count -ge 10) { throw 'Ten phones are paired already. Remove one on the PC first.' }
    $script:PairCode = $null
    $key = [Convert]::ToHexString([System.Security.Cryptography.RandomNumberGenerator]::GetBytes(32)).ToLowerInvariant()
    $label = ("$Name" -replace '[^\p{L}\p{Nd} ._()-]', '').Trim(); if (-not $label) { $label = 'Phone' }
    if ($label.Length -gt 40) { $label = $label.Substring(0, 40) }
    $data.phones = @($data.phones) + @{ id = [guid]::NewGuid().ToString('N').Substring(0, 8); name = $label; hash = Get-Hash $key; added = (Get-Date -Format 'yyyy-MM-dd HH:mm') }
    Save-Phones
    $script:Shared.Log.Enqueue("Phone remote: $label is paired now.")
    $key
}
function Remove-Phone([string]$Id) {
    $data = Read-Phones
    $gone = $data.phones | Where-Object { $_.id -eq $Id } | Select-Object -First 1
    if (-not $gone) { return '' }
    $data.phones = @($data.phones | Where-Object { $_.id -ne $Id })
    Save-Phones
    "$($gone.name) is removed. It cannot reach the downloader any more."
}

# ---- Tailscale. The three functions with Tailscale in their name run in a worker, because the program can take its time.
function Find-Tailscale {
    if ($IsWindows) { foreach ($d in $env:ProgramFiles, ${env:ProgramFiles(x86)}) { if ($d) { $p = Join-Path $d 'Tailscale\tailscale.exe'; if ([IO.File]::Exists($p)) { return $p } } } }
    $found = @(Get-Command -Name $(if ($IsWindows) { 'tailscale.exe' } else { 'tailscale' }) -CommandType Application -ErrorAction SilentlyContinue)
    if ($found.Count) { $found[0].Source }
}
# Runs it with a time limit. OnLine gets every line at once, also while it is still waiting for something.
function Invoke-Tailscale([string]$Exe, [string[]]$Arguments, [int]$Seconds = 20, [scriptblock]$OnLine) {
    $info = [System.Diagnostics.ProcessStartInfo]::new($Exe)
    foreach ($a in $Arguments) { $info.ArgumentList.Add($a) }
    $info.UseShellExecute = $false; $info.CreateNoWindow = $true
    $info.RedirectStandardOutput = $true; $info.RedirectStandardError = $true; $info.RedirectStandardInput = $true
    $info.StandardOutputEncoding = [Text.Encoding]::UTF8; $info.StandardErrorEncoding = [Text.Encoding]::UTF8
    $p = [System.Diagnostics.Process]::Start($info)
    try {
        $p.StandardInput.Close()
        $watch = [System.Diagnostics.Stopwatch]::StartNew()
        $text = @{ Out = [Text.StringBuilder]::new(); Err = [Text.StringBuilder]::new() }
        $readers = @{ Out = $p.StandardOutput; Err = $p.StandardError }
        $tasks = @{ Out = $p.StandardOutput.ReadLineAsync(); Err = $p.StandardError.ReadLineAsync() }
        $late = $false
        while ($tasks.Out -or $tasks.Err) {
            $some = $false
            foreach ($k in 'Out', 'Err') {
                if (-not $tasks[$k] -or -not $tasks[$k].IsCompleted) { continue }
                $some = $true
                $line = $tasks[$k].Result
                if ($null -eq $line) { $tasks[$k] = $null; continue }
                $null = $text[$k].AppendLine($line)
                if ($OnLine) { & $OnLine $line }
                $tasks[$k] = $readers[$k].ReadLineAsync()
            }
            if ($some) { continue }
            if ($watch.Elapsed.TotalSeconds -gt $Seconds -or $Shared.Closing -or $Shared.Pause) { $late = $true; $p.Kill($true); break }
            Start-Sleep -Milliseconds 50
        }
        $null = $p.WaitForExit(3000)
        @{ Code = $(if ($late) { -1 } else { $p.ExitCode }); Late = $late; Out = $text.Out.ToString(); Err = $text.Err.ToString() }
    }
    finally { $p.Dispose() }
}
# Which of our ports at Tailscale to use: the one from last time, else the first that nobody uses.
function Select-ServePort($Config, [int]$Mine) {
    $used = @{}
    if ($Config -and $Config['TCP']) { foreach ($k in $Config['TCP'].Keys) { $used["$k"] = $true } }
    if ($Mine -and -not $used["$Mine"]) { return $Mine }
    if ($Mine) {
        # Still there from last time: ours only if it leads to this PC and nothing else hangs on it.
        $web = @(if ($Config['Web']) { $Config['Web'].GetEnumerator() | Where-Object { $_.Key -match ":$Mine$" } })
        $to = @($web | ForEach-Object { $_.Value['Handlers'].GetEnumerator() } | ForEach-Object { "$($_.Key) $($_.Value['Proxy'])" })
        if ($to.Count -eq 1 -and $to[0] -match '^/ http://127\.0\.0\.1:\d+$') { return $Mine }
    }
    foreach ($p in $RemotePorts) { if (-not $used["$p"]) { return $p } }
    throw 'Tailscale already uses all the ports that the phone remote could take.'
}
# Hands the page to your own Tailscale network. Result: what the PC shows.
function Connect-Tailscale([int]$Port, [int]$Mine) {
    $exe = Find-Tailscale
    if (-not $exe) { return @{ State = 'problem'; Text = 'Tailscale is not installed on this PC. Install it, sign in, and press Try again. Put the Tailscale app on your phone too, with the same account.'; Link = 'https://tailscale.com/download' } }
    $r = Invoke-Tailscale $exe @('status', '--json', '--peers=false')
    $st = $null; try { $st = $r.Out | ConvertFrom-Json -AsHashtable } catch { Write-Verbose 'No status.' }
    if (-not $st) { return @{ State = 'problem'; Text = "Tailscale does not answer. Open it from the Start menu, then press Try again.$(if ($r.Err.Trim()) { " It said: $(($r.Err.Trim() -split "`n")[0])" })"; Link = '' } }
    if ($st['BackendState'] -ne 'Running') { return @{ State = 'problem'; Text = "Tailscale is installed, but it is $(if ($st['BackendState'] -in 'NeedsLogin', 'NoState') { 'not signed in' } else { 'switched off' }). Click its icon next to the clock, $(if ($st['BackendState'] -in 'NeedsLogin', 'NoState') { 'sign in' } else { 'connect' }), then press Try again."; Link = '' } }
    $self = $st['Self']; $name = "$($self['DNSName'])".TrimEnd('.').ToLowerInvariant()
    $user = if ($st['User']) { $st['User']["$($self['UserID'])"] }
    $login = "$(if ($user) { $user['LoginName'] })"
    if (@($self['Tags'] | Where-Object { $_ }).Count -or $login -notmatch '@' -or $login -eq 'tagged-devices') { return @{ State = 'problem'; Text = 'This PC is a tagged device at Tailscale, so it cannot tell which phone is yours. Sign in to Tailscale on this PC with your own account.'; Link = '' } }
    if ($name -notmatch '^[a-z0-9-]+(\.[a-z0-9-]+)+$') { return @{ State = 'problem'; Text = 'This PC has no name at Tailscale. Switch on MagicDNS on the DNS page of Tailscale, then press Try again.'; Link = 'https://login.tailscale.com/admin/dns' } }

    $r = Invoke-Tailscale $exe @('serve', 'status', '--json')
    $config = @{}; try { $c = $r.Out | ConvertFrom-Json -AsHashtable; if ($c) { $config = $c } } catch { Write-Verbose 'Nothing served yet.' }
    $serve = Select-ServePort $config $Mine
    # The first time, Tailscale asks once whether this network may use HTTPS. It prints a link and waits for your yes.
    $r = Invoke-Tailscale $exe @('serve', '--bg', '--yes', "--https=$serve", "http://127.0.0.1:$Port") 300 {
        param($Line)
        if ($Line -match '(https://login\.tailscale\.com/\S+)') { $Shared.Result = @{ State = 'consent'; Text = 'Tailscale asks once for permission. Open this link, allow HTTPS (Serve), and come back. It goes on by itself.'; Link = $Matches[1] } }
    }
    if ($r.Code -ne 0) {
        $why = (("$($r.Err)`n$($r.Out)" -split "`n") | Where-Object { $_.Trim() } | Select-Object -First 1)
        return @{ State = 'problem'; Text = $(if ($r.Late) { 'Tailscale is still waiting for your permission. Open the link, allow HTTPS (Serve), then press Try again.' } else { "Tailscale said no: $why" }); Link = $(if ($Shared.Result) { "$($Shared.Result.Link)" } else { '' }) }
    }
    $r = Invoke-Tailscale $exe @('serve', 'status', '--json')
    $now = $null; try { $now = $r.Out | ConvertFrom-Json -AsHashtable } catch { Write-Verbose 'No answer.' }
    $handler = if ($now -and $now['Web'] -and $now['Web']["${name}:$serve"]) { $now['Web']["${name}:$serve"]['Handlers']['/'] }
    if (-not $handler -or $handler['Proxy'] -ne "http://127.0.0.1:$Port") { return @{ State = 'problem'; Text = 'Tailscale did not take over the page. Press Try again. If that does not help, update Tailscale.'; Link = 'https://tailscale.com/download' } }
    if ($now['AllowFunnel'] -and $now['AllowFunnel']["${name}:$serve"]) { return @{ State = 'problem'; Text = "Tailscale Funnel is on for port $serve, which would put the page on the internet. Switch it off with:  tailscale funnel --https=$serve off"; Link = '' } }
    # The certificate is made at the first visit. Pay it that visit now, so the phone does not have to wait for it.
    $Shared.Result = @{ State = 'starting'; Text = 'Getting a certificate for this PC. The first time this can take a minute.'; Link = '' }
    try { $null = Invoke-WebRequest -Uri "https://${name}:$serve/" -NoProxy -TimeoutSec 60 -SkipHttpErrorCheck } catch { Write-Verbose 'The phone will ask for it.' }
    @{ State = 'on'; Text = ''; Link = ''; Host = "${name}:$serve"; Login = $login; Url = "https://${name}:$serve/"; Serve = $serve }
}
function Disconnect-Tailscale([int]$Serve) {
    $exe = Find-Tailscale
    if ($exe -and $Serve) { $null = Invoke-Tailscale $exe @('serve', '--yes', "--https=$Serve", 'off') 8 }
}

# ---- the switch
function Start-Remote {
    if ($script:RemoteJob -or -not $script:WebServer) { return }
    $script:Remote = @{ State = 'starting'; Text = 'Connecting with Tailscale...'; Link = ''; Host = ''; Login = ''; Url = '' }
    $shared = New-Shared; $shared.Log = $script:Shared.Log
    $shared.Extra = @{ Port = $script:WebServer.Port; Mine = $script:RemoteServe }
    $script:RemoteJob = New-Worker $shared 'remoteon' @()
}
function Set-Remote([bool]$On) {
    $script:RemoteOn = $On
    Save-Config
    if ($On) { Start-WebServer; if (-not (Get-PairCode)) { New-PairCode }; Start-Remote; return '' }
    Stop-Remote
    if ($script:Window -and $script:WebServer) { $script:WebServer.Listener.Stop(); $script:WebServer = $null }
    'The phone remote is off. Your phone cannot reach this PC any more.'
}
# Also when the program closes: the address must not lead to a port that another program could take over later.
function Stop-Remote([switch]$Wait) {
    if ($script:RemoteJob) { $script:RemoteJob.Shared.Closing = $true; $null = $script:RemoteJob.Handle.AsyncWaitHandle.WaitOne(4000); $script:RemoteJob = $null }
    $was = $script:RemoteServe
    $script:Remote = @{ State = 'off'; Text = ''; Link = ''; Host = ''; Login = ''; Url = '' }
    $script:PairCode = $null
    if (-not $was) { return }
    $shared = New-Shared; $shared.Log = $script:Shared.Log; $shared.Extra = @{ Serve = $was }
    $job = New-Worker $shared 'remoteoff' @()
    if ($Wait) { $null = $job.Handle.AsyncWaitHandle.WaitOne(9000) }
}
# About once a second
function Update-Remote {
    if ($script:RemoteJob) {
        $s = $script:RemoteJob.Shared
        if ($s.Result -and $s.Result.State -ne 'on') { foreach ($k in 'State', 'Text', 'Link') { $script:Remote[$k] = "$($s.Result[$k])" } }
        if ($script:RemoteJob.Handle.IsCompleted) {
            Close-Worker $script:RemoteJob; $script:RemoteJob = $null
            if ($s.Result) { foreach ($k in 'State', 'Text', 'Link', 'Host', 'Login', 'Url') { $script:Remote[$k] = "$($s.Result[$k])" } }
            else { $script:Remote.State = 'problem'; $script:Remote.Text = 'Tailscale could not be reached. Details are in the status log.' }
            if ($script:Remote.State -eq 'on') {
                if ($script:RemoteServe -ne [int]$s.Result.Serve) { $script:RemoteServe = [int]$s.Result.Serve; Save-Config }
                $script:Shared.Log.Enqueue("Phone remote: on, at $($script:Remote.Url)")
            }
            elseif ($script:Remote.State -eq 'problem') { $script:Shared.Log.Enqueue("WARNING: Phone remote: $($script:Remote.Text)") }
        }
    }
    if ($IsWindows -and $script:RemoteOn -ne $script:AwakeOn -or ($script:AwakeOn -and -not (Get-Opt 'phoneAwake'))) {
        $want = $script:RemoteOn -and (Get-Opt 'phoneAwake')
        if ($want -ne $script:AwakeOn -and (Initialize-Native)) { [AiModelDownloader.Native]::KeepAwake($want); $script:AwakeOn = $want }
    }
    Update-AskAlert
}
$script:AwakeOn = $false

# What the PC shows. The code and the picture are only for the PC, never for a phone.
function Get-RemoteView {
    $code = if ($script:Remote.State -eq 'on') { Get-PairCode }
    $link = if ($code) { "$($script:Remote.Url)#pair=$($code.Code)" } else { '' }
    [ordered]@{
        on = $script:RemoteOn; state = $script:Remote.State; text = $script:Remote.Text; link = $script:Remote.Link; url = $script:Remote.Url; login = $script:Remote.Login
        code = "$(if ($code) { $code.Code.Insert(4, ' ') })"; minutes = $(if ($code) { [int][math]::Ceiling(($code.Until - [DateTime]::UtcNow).TotalMinutes) } else { 0 })
        qr = @(if ($link) { Get-QrRows $link })
        phones = @((Read-Phones).phones | ForEach-Object { [ordered]@{ id = $_.id; name = $_.name; added = $_.added; push = [bool]$_.sub; seen = $(if ($script:PhoneSeen[$_.id]) { $script:PhoneSeen[$_.id].ToLocalTime().ToString('HH:mm') } else { '' }) } })
    }
}
function Invoke-RemoteAction([string]$Op, $In) {
    if ($Op -in 'pushon', 'pushoff', 'pushtest', 'forget') {
        if ($script:Caller -ne 'phone') { throw 'This button is for the phone.' }
        switch ($Op) {
            'pushon' { $script:Phone.sub = ConvertTo-PushSub $In.sub; Save-Phones; Start-Alert 'Notifications are on. You get one when a download needs an answer.' $script:Phone.id; return 'Notifications are on.' }
            'pushoff' { $null = $script:Phone.Remove('sub'); Save-Phones; return 'Notifications are off on this phone.' }
            'pushtest' { if (-not $script:Phone.sub) { throw 'Switch notifications on first.' }; if ($script:Alerter) { return 'Still sending the last one.' }; Start-Alert 'This is a test. Notifications work.' $script:Phone.id; return 'Sending a test.' }
            'forget' { $null = Remove-Phone $script:Phone.id; return 'This phone is not paired any more.' }
        }
    }
    if ($script:Caller -ne 'pc') { throw 'Do this at the PC. A phone cannot let other phones in or switch the remote off.' }
    switch ($Op) {
        'remoteon' { return (Set-Remote $true) }
        'remoteoff' { return (Set-Remote $false) }
        'remotecode' { New-PairCode; return 'New code. The old one does not work any more.' }
        'remotedrop' { return (Remove-Phone "$($In.id)") }
    }
}

# ---- notifications that go straight to the paired phones (Web Push). The text is encrypted for the phone (RFC 8291),
# so Apple, Google or Mozilla pass it on without being able to read it.
$PushHosts = '(^|\.)push\.apple\.com$|^fcm\.googleapis\.com$|(^|\.)push\.services\.mozilla\.com$|(^|\.)notify\.windows\.com$'
function ConvertTo-PushSub($Sub) {
    $u = $null
    if (-not [uri]::TryCreate("$($Sub.endpoint)", 'Absolute', [ref]$u) -or $u.Scheme -ne 'https' -or -not $u.IsDefaultPort -or $u.UserInfo -or $u.Host -notmatch $PushHosts -or $u.AbsoluteUri.Length -gt 1500) { throw 'This phone gave an address for notifications that is not known.' }
    $key = ConvertFrom-B64Url "$($Sub.keys.p256dh)"; $auth = ConvertFrom-B64Url "$($Sub.keys.auth)"
    if ($key.Length -ne 65 -or $key[0] -ne 4 -or $auth.Length -ne 16) { throw 'This phone gave a key for notifications that is not valid.' }
    @{ endpoint = $u.AbsoluteUri; p256dh = "$($Sub.keys.p256dh)"; auth = "$($Sub.keys.auth)" }
}
# The key pair that this PC signs its notifications with. Made once.
function Get-Vapid {
    $data = Read-Phones
    if (-not $data.vapid) {
        $ec = [System.Security.Cryptography.ECDsa]::Create([System.Security.Cryptography.ECCurve+NamedCurves]::nistP256)
        try { $p = $ec.ExportParameters($true); $data.vapid = @{ d = ConvertTo-B64Url $p.D; x = ConvertTo-B64Url $p.Q.X; y = ConvertTo-B64Url $p.Q.Y } } finally { $ec.Dispose() }
        Save-Phones
    }
    $data.vapid
}
function Get-VapidPublic { $v = Get-Vapid; ConvertTo-B64Url ([byte[]](, [byte]4 + (ConvertFrom-B64Url $v.x) + (ConvertFrom-B64Url $v.y))) }
function Get-Hmac([byte[]]$Key, [byte[]]$Data) { , [System.Security.Cryptography.HMACSHA256]::HashData($Key, $Data) }
function New-PushBody($Sub, [byte[]]$Text) {
    $theirs = ConvertFrom-B64Url $Sub.p256dh; $auth = ConvertFrom-B64Url $Sub.auth
    $p = [System.Security.Cryptography.ECParameters]::new(); $p.Curve = [System.Security.Cryptography.ECCurve+NamedCurves]::nistP256
    $q = [System.Security.Cryptography.ECPoint]::new(); $q.X = [byte[]]$theirs[1..32]; $q.Y = [byte[]]$theirs[33..64]; $p.Q = $q
    $far = [System.Security.Cryptography.ECDiffieHellman]::Create($p)
    $near = [System.Security.Cryptography.ECDiffieHellman]::Create([System.Security.Cryptography.ECCurve+NamedCurves]::nistP256)
    try {
        $o = $near.ExportParameters($false); $ours = [byte[]](, [byte]4 + $o.Q.X + $o.Q.Y)
        $prk = $near.DeriveKeyFromHmac($far.PublicKey, [System.Security.Cryptography.HashAlgorithmName]::SHA256, $auth)
    }
    finally { $far.Dispose(); $near.Dispose() }
    $say = { param($t) [Text.Encoding]::ASCII.GetBytes($t) }
    $ikm = Get-Hmac $prk ([byte[]]((& $say "WebPush: info`0") + $theirs + $ours + [byte]1))
    $salt = [System.Security.Cryptography.RandomNumberGenerator]::GetBytes(16)
    $prk = Get-Hmac $salt $ikm
    $cek = [byte[]](Get-Hmac $prk ([byte[]]((& $say "Content-Encoding: aes128gcm`0") + [byte]1)))[0..15]
    $nonce = [byte[]](Get-Hmac $prk ([byte[]]((& $say "Content-Encoding: nonce`0") + [byte]1)))[0..11]
    $plain = [byte[]]($Text + [byte]2); $cipher = [byte[]]::new($plain.Length); $tag = [byte[]]::new(16)
    $aes = [System.Security.Cryptography.AesGcm]::new($cek)
    try { $aes.Encrypt($nonce, $plain, $cipher, $tag, $null) } finally { $aes.Dispose() }
    , [byte[]]($salt + [byte[]](0, 0, 16, 0) + [byte]65 + $ours + $cipher + $tag)
}
function Get-VapidHeader([string]$Endpoint) {
    $v = Get-Vapid; $u = [uri]$Endpoint
    $claims = @{ aud = "$($u.Scheme)://$($u.Authority)"; exp = [DateTimeOffset]::UtcNow.AddHours(12).ToUnixTimeSeconds(); sub = 'https://github.com/thecheesypizza/ai-model-downloader' } | ConvertTo-Json -Compress
    $text = "$(ConvertTo-B64Url ([Text.Encoding]::UTF8.GetBytes('{"typ":"JWT","alg":"ES256"}'))).$(ConvertTo-B64Url ([Text.Encoding]::UTF8.GetBytes($claims)))"
    $p = [System.Security.Cryptography.ECParameters]::new(); $p.Curve = [System.Security.Cryptography.ECCurve+NamedCurves]::nistP256; $p.D = ConvertFrom-B64Url $v.d
    $q = [System.Security.Cryptography.ECPoint]::new(); $q.X = ConvertFrom-B64Url $v.x; $q.Y = ConvertFrom-B64Url $v.y; $p.Q = $q
    $ec = [System.Security.Cryptography.ECDsa]::Create($p)
    try { $sign = $ec.SignData([Text.Encoding]::ASCII.GetBytes($text), [System.Security.Cryptography.HashAlgorithmName]::SHA256) } finally { $ec.Dispose() }
    "vapid t=$text.$(ConvertTo-B64Url $sign), k=$(Get-VapidPublic)"
}
# Sends to every paired phone, or to one. Returns how many got it, and which phones took their permission back.
function Send-Push([string]$Text, [string]$Only = '') {
    $sent = 0; $gone = @(); $why = ''
    if ($Text.Length -gt 900) { $Text = $Text.Substring(0, 897) + '...' }
    $body = [Text.Encoding]::UTF8.GetBytes((@{ title = 'AI Model Downloader'; body = $Text } | ConvertTo-Json -Compress))
    foreach ($p in (Read-Phones).phones) {
        if (-not $p.sub -or ($Only -and $p.id -ne $Only)) { continue }
        try {
            $null = ConvertTo-PushSub ([pscustomobject]@{ endpoint = $p.sub.endpoint; keys = [pscustomobject]@{ p256dh = $p.sub.p256dh; auth = $p.sub.auth } })
            $r = Invoke-WebRequest -Uri $p.sub.endpoint -Method Post -Body (New-PushBody $p.sub $body) -ContentType 'application/octet-stream' -TimeoutSec 30 -MaximumRedirection 0 -SkipHttpErrorCheck -Headers @{ 'Content-Encoding' = 'aes128gcm'; TTL = '43200'; Urgency = 'high'; Authorization = Get-VapidHeader $p.sub.endpoint } -SkipHeaderValidation
            if ([int]$r.StatusCode -in 200, 201, 202) { $sent++ } elseif ([int]$r.StatusCode -in 404, 410) { $gone += $p.id } else { $why = "the notification service answered $([int]$r.StatusCode)" }
        }
        catch { $why = $_.Exception.Message }
    }
    @{ Sent = $sent; Gone = $gone; Why = $why }
}
# A phone that switched notifications off in its settings is not asked again.
function Complete-Push($Gone) {
    $some = $false
    foreach ($p in (Read-Phones).phones) { if ($Gone -contains $p.id -and $p.sub) { $null = $p.Remove('sub'); $some = $true } }
    if ($some) { Save-Phones }
}

# ---- "a download needs an answer". Goes out once for every question, when nobody answered it at the PC within ten seconds.
$script:AskTold = ''; $script:AskFrom = @{ Id = ''; At = [DateTime]::MinValue }
function Get-AskText($Pending) {
    if (-not $Pending) { return 'The downloader was opened again and waits until you confirm the folders.' }
    $name = ''
    foreach ($n in @($script:Slots.Keys)) { if ([object]::ReferenceEquals($script:Slots[$n].Shared, $Pending.Shared)) { $name = $n } }
    if ((Get-Opt 'alertNames') -eq 'count') { return 'A download needs an answer.' }
    $ask = ("$($Pending.Ask.Prompt)" -replace '\s*\[(y/N|Y/n)\]', '' -replace '\s*\((suggested|1-)[^)]*\)', '' -replace '\s*e\.g\. \S+', '').Trim()
    "$(if ($name) { "$name needs an answer: " })$ask"
}
function Update-AskAlert {
    $pending = Get-PendingAsk
    $id = if ($pending) { "$($pending.Ask.Id)" } elseif ($script:HoldForFolders -and $script:FoldersDue) { 'folders' } else { '' }
    if ($id -ne $script:AskFrom.Id) { $script:AskFrom = @{ Id = $id; At = [DateTime]::UtcNow } }
    if (-not $id -or $id -eq $script:AskTold) { return }
    if (([DateTime]::UtcNow - $script:AskFrom.At).TotalSeconds -lt 10 -or ([DateTime]::UtcNow - $script:PhoneLook).TotalSeconds -lt 6) { return }    # you are looking at it already
    if (-not (Test-CanAlert) -or -not (Get-Opt 'alertAsk') -or (Test-Quiet) -or $script:Alerter -or $script:Leaving) { return }
    $script:AskTold = $id
    Start-Alert (Get-AskText $pending)
}
# With a phone that gets notifications there is time to answer; without one the old 90 seconds stay.
function Get-AskWait { if ($script:RemoteOn -and (Test-HasPush) -and (Get-Opt 'alertAsk')) { 60 * [int](Get-Opt 'phoneWait') } else { 90 } }

# ---- QR code for the camera of the phone: byte mode, error correction M, versions 1 to 10 (213 characters)
$QrCode = @'
using System; using System.Collections.Generic; using System.Text;
namespace AiModelDownloader {
public static class Qr {
    static readonly int[][] Spec = { null, new[]{10,1,16,0,0}, new[]{16,1,28,0,0}, new[]{26,1,44,0,0}, new[]{18,2,32,0,0}, new[]{24,2,43,0,0}, new[]{16,4,27,0,0}, new[]{18,4,31,0,0}, new[]{22,2,38,2,39}, new[]{22,3,36,2,37}, new[]{26,4,43,1,44} };
    static readonly int[][] Align = { null, new int[0], new[]{6,18}, new[]{6,22}, new[]{6,26}, new[]{6,30}, new[]{6,34}, new[]{6,22,38}, new[]{6,24,42}, new[]{6,26,46}, new[]{6,28,50} };
    static readonly byte[] Exp = new byte[512]; static readonly int[] Log = new int[256];
    static Qr() { int x = 1; for (int i = 0; i < 255; i++) { Exp[i] = (byte)x; Log[x] = i; x <<= 1; if (x > 255) x ^= 0x11D; } for (int i = 255; i < 512; i++) Exp[i] = Exp[i - 255]; }
    static byte[] Check(byte[] data, int n) {
        var g = new byte[] { 1 };
        for (int i = 0; i < n; i++) { var h = new byte[g.Length + 1]; for (int j = 0; j < g.Length; j++) { h[j] ^= g[j]; if (g[j] != 0) h[j + 1] ^= Exp[Log[g[j]] + i]; } g = h; }
        var r = new byte[data.Length + n]; Array.Copy(data, r, data.Length);
        for (int i = 0; i < data.Length; i++) if (r[i] != 0) { int f = Log[r[i]]; for (int j = 0; j < g.Length; j++) if (g[j] != 0) r[i + j] ^= Exp[Log[g[j]] + f]; }
        var e = new byte[n]; Array.Copy(r, data.Length, e, 0, n); return e;
    }
    public static string[] Rows(string text) {
        var raw = Encoding.UTF8.GetBytes(text); int v = 1, room = 0;
        for (; v <= 10; v++) { var s = Spec[v]; room = s[1] * s[2] + s[3] * s[4]; if (4 + (v < 10 ? 8 : 16) + raw.Length * 8 <= room * 8) break; }
        if (v > 10) throw new ArgumentException("Too long for a QR code.");
        var bits = new List<bool>(); Action<int, int> put = (val, len) => { for (int i = len - 1; i >= 0; i--) bits.Add(((val >> i) & 1) == 1); };
        put(4, 4); put(raw.Length, v < 10 ? 8 : 16); foreach (var b in raw) put(b, 8);
        for (int i = 0; i < 4 && bits.Count < room * 8; i++) bits.Add(false);
        while (bits.Count % 8 != 0) bits.Add(false);
        for (int k = 0; bits.Count < room * 8; k++) put(k % 2 == 0 ? 0xEC : 0x11, 8);
        var all = new byte[room]; for (int i = 0; i < bits.Count; i++) if (bits[i]) all[i / 8] |= (byte)(0x80 >> (i % 8));
        var sp = Spec[v]; var D = new List<byte[]>(); var E = new List<byte[]>(); int at = 0;
        for (int i = 0; i < sp[1] + sp[3]; i++) { int len = i < sp[1] ? sp[2] : sp[4]; var d = new byte[len]; Array.Copy(all, at, d, 0, len); at += len; D.Add(d); E.Add(Check(d, sp[0])); }
        var line = new List<byte>();
        for (int i = 0; i < Math.Max(sp[2], sp[4]); i++) foreach (var d in D) if (i < d.Length) line.Add(d[i]);
        for (int i = 0; i < sp[0]; i++) foreach (var e in E) line.Add(e[i]);

        int n = 17 + 4 * v; var m = new bool[n, n]; var fix = new bool[n, n];
        Action<int, int, bool> set = (r, c, on) => { if (r >= 0 && c >= 0 && r < n && c < n) { m[r, c] = on; fix[r, c] = true; } };
        foreach (var p in new[] { new[] { 0, 0 }, new[] { 0, n - 7 }, new[] { n - 7, 0 } })
            for (int r = -1; r <= 7; r++) for (int c = -1; c <= 7; c++) { int q = Math.Max(Math.Abs(r - 3), Math.Abs(c - 3)); set(p[0] + r, p[1] + c, q != 2 && q != 4); }
        for (int i = 8; i < n - 8; i++) { set(6, i, i % 2 == 0); set(i, 6, i % 2 == 0); }
        var A = Align[v];
        foreach (var r in A) foreach (var c in A) { if ((r == 6 && c == 6) || (r == 6 && c == n - 7) || (r == n - 7 && c == 6)) continue; for (int y = -2; y <= 2; y++) for (int x = -2; x <= 2; x++) set(r + y, c + x, Math.Max(Math.Abs(y), Math.Abs(x)) != 1); }
        if (v >= 7) { int rem = v; for (int i = 0; i < 12; i++) rem = (rem << 1) ^ ((rem >> 11) * 0x1F25); int info = v << 12 | rem; for (int i = 0; i < 18; i++) { bool on = ((info >> i) & 1) == 1; set(i / 3, n - 11 + i % 3, on); set(n - 11 + i % 3, i / 3, on); } }
        for (int i = 0; i < 9; i++) { if (!fix[8, i]) set(8, i, false); if (!fix[i, 8]) set(i, 8, false); if (i < 8) { set(8, n - 1 - i, false); set(n - 1 - i, 8, false); } }
        set(n - 8, 8, true);
        int k2 = 0, total = line.Count * 8;
        for (int right = n - 1; right >= 1; right -= 2) { if (right == 6) right = 5; for (int t = 0; t < n; t++) for (int j = 0; j < 2; j++) { int c = right - j; bool up = ((right + 1) & 2) == 0; int r = up ? n - 1 - t : t; if (!fix[r, c] && k2 < total) { m[r, c] = ((line[k2 / 8] >> (7 - k2 % 8)) & 1) == 1; k2++; } } }
        bool[,] best = null; int least = int.MaxValue;
        for (int mask = 0; mask < 8; mask++) {
            var w = (bool[,])m.Clone();
            for (int r = 0; r < n; r++) for (int c = 0; c < n; c++) if (!fix[r, c] && Flip(mask, r, c)) w[r, c] = !w[r, c];
            int data = 0 << 3 | mask, rem = data; for (int i = 0; i < 10; i++) rem = (rem << 1) ^ ((rem >> 9) * 0x537); int f = (data << 10 | rem) ^ 0x5412;
            for (int i = 0; i <= 5; i++) w[i, 8] = Bit(f, i); w[7, 8] = Bit(f, 6); w[8, 8] = Bit(f, 7); w[8, 7] = Bit(f, 8); for (int i = 9; i < 15; i++) w[8, 14 - i] = Bit(f, i);
            for (int i = 0; i < 8; i++) w[8, n - 1 - i] = Bit(f, i); for (int i = 8; i < 15; i++) w[n - 15 + i, 8] = Bit(f, i);
            int s = Score(w, n); if (s < least) { least = s; best = w; }
        }
        var rows = new string[n]; for (int r = 0; r < n; r++) { var b = new StringBuilder(); for (int c = 0; c < n; c++) b.Append(best[r, c] ? '1' : '0'); rows[r] = b.ToString(); }
        return rows;
    }
    static bool Bit(int f, int i) { return ((f >> i) & 1) == 1; }
    static bool Flip(int k, int r, int c) {
        switch (k) { case 0: return (r + c) % 2 == 0; case 1: return r % 2 == 0; case 2: return c % 3 == 0; case 3: return (r + c) % 3 == 0; case 4: return (r / 2 + c / 3) % 2 == 0; case 5: return r * c % 2 + r * c % 3 == 0; case 6: return (r * c % 2 + r * c % 3) % 2 == 0; default: return ((r + c) % 2 + r * c % 3) % 2 == 0; }
    }
    static int Score(bool[,] w, int n) {
        int s = 0, dark = 0;
        for (int a = 0; a < n; a++) for (int way = 0; way < 2; way++) {
            int run = 0; bool last = false; int pat = 0;
            for (int b = 0; b < n; b++) { bool on = way == 0 ? w[a, b] : w[b, a]; if (b > 0 && on == last) { run++; if (run == 5) s += 3; else if (run > 5) s++; } else { run = 1; last = on; } pat = (pat << 1 | (on ? 1 : 0)) & 0x7FF; if (b >= 10 && (pat == 0x5D0 || pat == 0x05D)) s += 40; }
        }
        for (int r = 0; r < n; r++) for (int c = 0; c < n; c++) { if (w[r, c]) dark++; if (r < n - 1 && c < n - 1 && w[r, c] == w[r + 1, c] && w[r, c] == w[r, c + 1] && w[r, c] == w[r + 1, c + 1]) s += 3; }
        return s + Math.Abs(dark * 20 - n * n * 10) / (n * n) * 10;
    }
}
}
'@
$script:QrLast = @{ Text = ''; Rows = @() }
function Get-QrRows([string]$Text) {
    if ($script:QrLast.Text -eq $Text) { return $script:QrLast.Rows }
    if (-not ('AiModelDownloader.Qr' -as [type])) { Add-Type -TypeDefinition $QrCode -ErrorAction Stop }
    $script:QrLast = @{ Text = $Text; Rows = [AiModelDownloader.Qr]::Rows($Text) }
    $script:QrLast.Rows
}

# ------------------------------------------------------------ add a download by its link ------------------------------------------------------------
# A page on Hugging Face or GitHub, or a direct link to a file. The PC looks up what is there, you choose, and it joins the queue.
$LinksPath = Join-Path $HOME '.ai-model-downloader-links.json'
$LinkCategory = 'Added by link'
$script:Linker = $null
$script:LinkView = $null

# What a link means: @{ Source; File; Name }. Throws a sentence that helps when it cannot be used.
function ConvertFrom-Link([string]$Text) {
    $t = "$Text".Trim().Trim('<', '>', '"', "'")
    if ($t -match '^[A-Za-z0-9][\w.-]*/[A-Za-z0-9][\w.-]*$') { $t = "$HF/$t" }
    elseif ($t -match '^(huggingface\.co|hf\.co|github\.com|www\.)' ) { $t = "https://$t" }
    $u = $null
    if ($t.Length -gt 2000 -or $t -match '\s' -or -not [uri]::TryCreate($t, 'Absolute', [ref]$u)) { throw 'That is not a link. Copy the whole address, starting with https://' }
    if ($u.Scheme -ne 'https') { throw 'Only links that start with https:// are accepted.' }
    if ($u.UserInfo) { throw 'Links with a user name or password in them are not accepted.' }
    if ($u.HostNameType -in 'IPv4', 'IPv6') { throw 'Links to a bare IP address are not accepted.' }
    if ($u.Host -notmatch '\.' -or $u.Host -match '(^|\.)(localhost|local|internal|lan)$') { throw 'Only links to the internet are accepted.' }
    $parts = @($u.AbsolutePath.Trim('/') -split '/' | Where-Object { $_ } | ForEach-Object { [uri]::UnescapeDataString($_) })
    $ok = '^[A-Za-z0-9][\w.-]*$'
    if ($u.Host -in 'huggingface.co', 'www.huggingface.co', 'hf.co') {
        $kind = ''
        if ($parts.Count -and $parts[0] -eq 'datasets') { $kind = 'data:'; $parts = @($parts | Select-Object -Skip 1) }
        elseif ($parts.Count -and $parts[0] -in 'spaces', 'collections', 'papers', 'docs', 'blog', 'models', 'posts', 'organizations') { throw 'That page is not a model or a dataset. Open the model itself and copy that link.' }
        if ($parts.Count -lt 2 -or $parts[0] -notmatch $ok -or $parts[1] -notmatch $ok) { throw 'That link shows a maker or a list. Open one model and copy that link.' }
        $file = ''
        if ($parts.Count -ge 5 -and $parts[2] -in 'blob', 'resolve', 'raw') { $file = $parts[4..($parts.Count - 1)] -join '/' }
        elseif ($parts.Count -ge 5 -and $parts[2] -eq 'tree') { $file = ($parts[4..($parts.Count - 1)] -join '/') + '/' }
        return @{ Source = "$kind$($parts[0])/$($parts[1])"; File = $file; Name = $parts[1] }
    }
    if ($u.Host -in 'github.com', 'www.github.com' -and -not ($parts.Count -ge 6 -and $parts[2] -eq 'releases' -and $parts[3] -eq 'download') -and -not ($parts.Count -ge 4 -and $parts[2] -in 'archive', 'raw')) {
        if ($parts.Count -lt 2 -or $parts[0] -notmatch $ok -or $parts[1] -notmatch $ok) { throw 'That link shows a maker or a list. Open one project and copy that link.' }
        return @{ Source = "gh:$($parts[0])/$($parts[1] -replace '\.git$', '')"; File = ''; Name = $parts[1] -replace '\.git$', '' }
    }
    if (-not $parts.Count -or $parts[-1] -notmatch '\.\w{1,12}$') { throw 'That looks like a web page, not a file. Copy the link of the download button itself.' }
    $clean = $u.GetComponents('SchemeAndServer, PathAndQuery', 'UriEscaped')
    if ($clean -match '["'']') { throw 'That link has a quotation mark in it, which cannot be used.' }
    @{ Source = "file:$clean"; File = ''; Name = $parts[-1] }
}
# A name as a pattern that matches only itself
function ConvertTo-Pattern([string]$Path) { if ($Path -match ';') { throw "This file name cannot be used: $Path" }; [WildcardPattern]::Escape($Path) }

# The choices of a Hugging Face page. GGUF files that belong together (parts of one size) are one choice.
function Get-HfChoices($Files, [string]$Wanted, [double]$Vram) {
    $all = @($Files | Where-Object { $_.path -ne '.gitattributes' })
    $sum = { param($x) [long]($x | Measure-Object size -Sum).Sum }
    $rows = [System.Collections.Generic.List[object]]::new()
    $rows.Add([pscustomobject]@{ label = 'Everything on the page'; files = ''; size = (& $sum $all); count = $all.Count; tick = $false; alone = $true; kind = 'all' })
    if ($Wanted) {
        $hit = @($all | Where-Object { if ($Wanted.EndsWith('/')) { $_.path.StartsWith($Wanted) } else { $_.path -ceq $Wanted } })
        if ($hit.Count) {
            $rows.Insert(0, [pscustomobject]@{ label = $Wanted; files = $(if ($Wanted.EndsWith('/')) { "$(ConvertTo-Pattern $Wanted)*" } else { ConvertTo-Pattern $Wanted }); size = (& $sum $hit); count = $hit.Count; tick = $true; alone = $false; kind = 'wanted' })
        }
    }
    $weights = @($all | Where-Object { $_.path -match '\.(gguf|safetensors|ckpt|pth|pt|bin|onnx|llamafile|task|litertlm|zip|7z|parquet)$' -and [long]$_.size -gt 20MB })
    $groups = [ordered]@{}
    foreach ($f in $weights) {
        $key = $f.path -replace '-\d{5}-of-\d{5}(?=\.\w+$)', '-*'
        if (-not $groups.Contains($key)) { $groups[$key] = [System.Collections.Generic.List[object]]::new() }
        $groups[$key].Add($f)
    }
    $gguf = @($groups.Keys | Where-Object { $_ -match '\.gguf$' }).Count
    if ($groups.Count -gt 1 -or $gguf) {
        foreach ($k in $groups.Keys) {
            $g = $groups[$k]
            if ($Wanted -and @($g | Where-Object { $_.path -ceq $Wanted }).Count -and $g.Count -eq 1) { continue }
            $pattern = ($g | ForEach-Object { $_.path } | Select-Object -First 1)
            $pattern = if ($g.Count -gt 1) { (ConvertTo-Pattern ($pattern -replace '-\d{5}-of-\d{5}(?=\.\w+$)', '-<>')).Replace('<>', '*-of-*') } else { ConvertTo-Pattern $pattern }
            $rows.Add([pscustomobject]@{ label = ($k -replace '-\*(?=\.)', ''); files = $pattern; size = (& $sum $g); count = $g.Count; tick = $false; alone = $false; kind = $(if ($k -match '(?i)mmproj') { 'eyes' } elseif ($k -match '\.gguf$') { 'gguf' } else { 'part' }) })
        }
    }
    if (-not @($rows | Where-Object { $_.tick }).Count) {
        $sizes = @($rows | Where-Object { $_.kind -eq 'gguf' } | Sort-Object size)
        if ($sizes.Count) {
            # The largest that leaves room in the video memory, else a medium one
            $best = if ($Vram -gt 0) { $sizes | Where-Object { $_.size -le $Vram * 0.88e9 } | Select-Object -Last 1 }
            if (-not $best) { $best = $sizes | Where-Object { $_.label -match '(?i)Q4_K_M' } | Select-Object -First 1 }
            if (-not $best) { $best = $sizes[0] }
            $best.tick = $true
            $eyes = @($rows | Where-Object { $_.kind -eq 'eyes' }); $eye = @($eyes | Where-Object { $_.label -match '(?i)f16' -and $_.label -notmatch '(?i)bf16' }) + $eyes | Select-Object -First 1
            if ($eye) { $eye.tick = $true }
        }
        else { $rows[0].tick = $true }
    }
    $rows | Select-Object -First 80
}
# Runs in a worker
function Read-Link($Link) {
    $vram = [double]"$($script:Hw.vramGB)"
    $out = @{ source = $Link.Source; name = $Link.Name; license = ''; use = ''; gated = $false; kind = 'model'; choices = @(); note = '' }
    if ($Link.Source.StartsWith('gh:')) {
        $release = Get-GitHubRelease $Link.Source.Substring(3)
        $out.kind = 'software'; $out.use = 'From GitHub'; $out.license = 'See the page'
        $best = @(if ($release) { Select-WindowsFile $release.assets })
        $rows = @(foreach ($a in @(if ($release) { $release.assets })) { [pscustomobject]@{ label = "$($a.name)"; files = ConvertTo-Pattern "$($a.name)"; size = [long]$a.size; count = 1; tick = $best -contains $a.name; alone = $false; kind = 'part' } })
        $rows += [pscustomobject]@{ label = 'Source code (zip)'; files = '@source'; size = 0L; count = 1; tick = -not $best.Count; alone = $false; kind = 'part' }
        $out.choices = $rows
        $out.note = if ($release) { "Newest release: $($release.tag_name)" } else { 'This project has no releases, only its source code.' }
        return $out
    }
    if ($Link.Source.StartsWith('file:')) {
        $url = $Link.Source.Substring(5)
        $r = Invoke-WebRequest -Uri $url -Method Head -TimeoutSec 60 -UserAgent 'Mozilla/5.0 ai-model-downloader'
        if ("$(@($r.Headers['Content-Type'])[0])" -match '^text/html') { throw 'That address opens a web page, not a file. Copy the link of the download button itself.' }
        $file = Get-FilePlan $url
        $out.name = $file.path; $out.kind = $(if ($file.path -match '(?i)\.(exe|msi|zip|7z|iso|deb|appimage)$') { 'software' } else { 'model' }); $out.use = "From $(([uri]$url).Host)"; $out.license = 'See the page'
        $out.choices = @([pscustomobject]@{ label = $file.path; files = ''; size = [long]$file.size; count = 1; tick = $true; alone = $true; kind = 'all' })
        $out.note = 'There is no published checksum for a link like this, so only its size can be checked.'
        return $out
    }
    $repo = $Link.Source -replace '^data:', ''; $type = if ($Link.Source.StartsWith('data:')) { 'datasets' } else { 'models' }
    try { $info = (Invoke-Hf "$HF/api/$type/$repo").Content | ConvertFrom-Json -AsHashtable }
    catch { if ("$($_.Exception.Message)" -match '40[14]') { throw 'There is no such page on Hugging Face, or it is private.' }; throw }
    $files = @(Get-HfTree $repo $(if ($info['sha']) { $info['sha'] } else { 'main' }) $type)
    if (-not $files.Count) { throw 'There are no files on that page.' }
    $out.gated = "$($info['gated'])" -notin '', 'False'
    $tag = @($info['tags'] | Where-Object { $_ -like 'license:*' })[0]; $out.license = if ($tag) { "$tag".Substring(8) } else { 'See the page' }
    $out.use = if ($type -eq 'datasets') { 'Dataset' } elseif ($info['pipeline_tag']) { "$($info['pipeline_tag'])".Replace('-', ' ') } else { 'Model' }
    $out.kind = if ($type -eq 'datasets') { 'knowledge' } else { 'model' }
    $out.choices = @(Get-HfChoices $files $Link.File $vram)
    if ($out.gated) { $out.note = 'The maker wants you to accept the terms on its page first. You will be asked for your Hugging Face token.' }
    $out
}
function Start-Link([string]$Text) {
    $link = ConvertFrom-Link $Text
    if ($script:Linker) { $script:Linker.Shared.Closing = $true; $script:Linker = $null }
    $shared = New-Shared; $shared.Log = $script:Shared.Log; $shared.Token = $script:Shared.Token; $shared.Extra = @{ Link = $link }
    $script:LinkView = @{ id = [guid]::NewGuid().ToString('N').Substring(0, 12); state = 'busy'; name = $link.Name; text = 'Looking up what is there...' }
    $script:Linker = New-Worker $shared 'link' @()
}
# True = there is something new to show
function Update-Link {
    if (-not $script:Linker -or -not $script:Linker.Handle.IsCompleted) { return $false }
    $r = $script:Linker.Shared.Result
    Close-Worker $script:Linker; $script:Linker = $null
    if (-not $script:LinkView) { return $false }
    if ($r -and $r.choices) { $script:LinkView += @{ data = $r }; $script:LinkView.state = 'ready'; $script:LinkView.name = $r.name; $script:LinkView.text = $r.note }
    else { $script:LinkView.state = 'error'; $script:LinkView.text = $(if ($r -and $r.error) { "$($r.error)" } else { 'It could not be looked up. Try again.' }) }
    $true
}
function Get-LinkView {
    $v = $script:LinkView; if (-not $v) { return }
    $i = 0
    [ordered]@{ id = $v.id; state = $v.state; name = $v.name; text = $v.text; use = "$($v.data.use)"; license = "$($v.data.license)"
        choices = @(foreach ($c in @($v.data.choices | Where-Object { $_ })) { [ordered]@{ n = $i; label = $c.label; size = $c.size; count = $c.count; tick = $c.tick; alone = $c.alone; fit = $(if ($c.kind -eq 'gguf' -and [double]"$($script:Hw.vramGB)" -gt 0) { if ($c.size -le [double]$script:Hw.vramGB * 0.88e9) { 'gpu' } else { 'big' } } else { '' }) }; $i++ }) }
}
function Add-Link([string]$Id, $Picks) {
    $v = $script:LinkView
    if (-not $v -or $v.id -ne $Id -or $v.state -ne 'ready') { throw 'Paste the link again.' }
    $all = @($v.data.choices); $picked = @(foreach ($n in @($Picks)) { if ($null -ne ($n -as [int]) -and [int]$n -ge 0 -and [int]$n -lt $all.Count) { $all[[int]$n] } })
    if (-not $picked.Count) { throw 'Choose at least one.' }
    $whole = @($picked | Where-Object { $_.alone })
    if ($whole.Count) { $picked = @($whole[0]) }
    $files = @($picked | ForEach-Object { $_.files } | Where-Object { $_ }) -join ';'
    $same = $script:Models | Where-Object { $_.Source -eq $v.data.source -and "$($_.Files)" -eq $files } | Select-Object -First 1
    if ($same) { $name = $same.Name }
    else {
        $size = [double]($picked | Measure-Object size -Sum).Sum
        $name = "$($v.data.name)"
        $main = @($picked | Where-Object { $_.kind -ne 'eyes' })
        if (-not $whole.Count -and $main.Count -eq 1 -and -not $v.data.source.StartsWith('gh:')) { $stem = ($main[0].label.TrimEnd('/') -split '/')[-1] -replace '\.\w+$', ''; $name = if ($stem -match [regex]::Escape(($name -replace '(?i)-gguf$', ''))) { $stem } else { "$name $stem" } }
        if ($name.Length -gt 110) { $name = $name.Substring(0, 110) }
        $used = [System.Collections.Generic.HashSet[string]]::new([string[]]@($script:Models | ForEach-Object { Get-SafeName $_.Name }), [StringComparer]::OrdinalIgnoreCase)
        $base = $name; for ($i = 2; $used.Contains((Get-SafeName $name)); $i++) { $name = "$base ($i)" }
        $gb = if ($size -gt 0) { [math]::Max(0.001, $size / 1e9).ToString('0.###', [cultureinfo]::InvariantCulture) } else { '-' }
        $entry = ConvertTo-KeptModel @{ Name = $name; Set = 'Extra'; GB = $gb; Use = $v.data.use; License = $v.data.license; Source = $v.data.source; Files = $files; Warn = $(if ($v.data.gated) { 'gated' } else { '' }); Category = $LinkCategory; Kind = $v.data.kind; Dl30 = -1; DlAll = -1; Likes = -1; Released = '' }
        if (-not $entry) { throw 'This download has a name that cannot be used.' }
        $list = @(Read-LinkFile) + $entry
        Write-Safely $LinksPath (ConvertTo-Json -InputObject @{ models = @($list) } -Depth 4)
        Import-Links
    }
    $script:LinkView = $null
    $script:ListVersion++
    $null = Add-Downloads @($name)
    "$name is in the queue."
}
function Read-LinkFile {
    if (-not [IO.File]::Exists($LinksPath)) { return }
    try { foreach ($x in ([IO.File]::ReadAllText($LinksPath) | ConvertFrom-Json).models) { $m = ConvertTo-KeptModel $x; if ($m) { $m.Category = $LinkCategory; if ($m.Kind -notin 'model', 'software', 'knowledge') { $m.Kind = 'model' }; $m } } } catch { Write-Verbose 'Own links not readable.' }
}
# Numbers 15001 to 18999. They are made again at every start; everything else goes by name.
function Import-Links {
    $script:Models = @($script:Models | Where-Object { $_.Category -ne $LinkCategory })
    foreach ($n in @($ByNo.Keys | Where-Object { $_ -gt 15000 -and $_ -lt 19000 -and $ByNo[$_].Category -eq $LinkCategory })) { $ByNo.Remove($n) }
    $own = @(Read-LinkFile); if (-not $own.Count) { return }
    $names = [System.Collections.Generic.HashSet[string]]::new([string[]]@($script:Models | ForEach-Object { Get-SafeName $_.Name }), [StringComparer]::OrdinalIgnoreCase)
    $no = 15001
    $own = @(foreach ($m in $own) { if (-not $names.Add((Get-SafeName $m.Name)) -or $no -ge 19000) { continue }; while ($ByNo.ContainsKey($no)) { $no++ }; $m.No = $no; $ByNo[$no] = $m; $m })
    $script:Models = @($script:Models) + $own
}

# ---- what a phone needs to put the page on its Home Screen
$PhoneIcon = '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'
$PhoneWorker = @'
// Shows notifications, and keeps a copy of the page so that it still opens when the PC is off.
const COPY='aimd-page';
self.addEventListener('install',()=>self.skipWaiting());
self.addEventListener('activate',e=>e.waitUntil(self.clients.claim()));
self.addEventListener('fetch',e=>{
  if(e.request.mode!=='navigate'||new URL(e.request.url).pathname!=='/')return;
  e.respondWith((async()=>{
    const copies=await caches.open(COPY),old=await copies.match('/');
    const fresh=fetch(e.request).then(r=>{if(r.ok){copies.put('/',r.clone());return r}throw new Error('closed')});
    if(!old)return fresh;
    return Promise.race([fresh.catch(()=>old),new Promise(done=>setTimeout(()=>done(old),4000))])})())});
self.addEventListener('push',e=>{let d={};try{d=e.data.json()}catch{}
  e.waitUntil(self.registration.showNotification(d.title||'AI Model Downloader',{body:d.body||'Open the remote to see it.',icon:'/icon.png'}))});
self.addEventListener('notificationclick',e=>{e.notification.close();
  e.waitUntil((async()=>{const all=await self.clients.matchAll({type:'window',includeUncontrolled:true});if(all.length)return all[0].focus();return self.clients.openWindow('/')})())});
'@
function Get-PhoneManifest([string]$Key) {
    # The key travels in the start address, because a Home Screen app on an iPhone does not share the memory of Safari.
    ConvertTo-Json -Compress -Depth 4 ([ordered]@{ name = 'AI Model Downloader'; short_name = 'Downloader'; id = '/'; start_url = "/#key=$Key"; scope = '/'; display = 'standalone'; background_color = '#151A23'; theme_color = '#1B2029'
            icons = @([ordered]@{ src = '/icon.png'; sizes = '192x192'; type = 'image/png' }) })
}
