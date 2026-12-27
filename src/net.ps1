# ---- speed for everything together, a calm network, and the timetable
# While one of these is on, every download engine goes through a small gate inside this program (127.0.0.1, with a password of its own).
# The gate hands the bytes on unread and lets through no more than allowed, so the limit is for everything together and can change at any moment.
$PanelSpec = @(
    @{ id = 'slow'; items = @(
            @{ k = 'slowMove'; t = 'bool'; label = 'Move a slow download to the bottom of the queue and go on with the next one'; def = $true }
            @{ k = 'slowUnder'; t = 'number'; label = 'Slow means: below this speed, in MB/s'; def = 1; max = 1000 }
            @{ k = 'slowWait'; t = 'number'; label = 'For this many seconds without a break'; def = 60; max = 3600 }
        ) }
    @{ id = 'speed'; items = @(
            @{ k = 'netCalm'; t = 'bool'; label = 'Slow down by itself when the network gets busy'; def = $false }
            @{ k = 'netWatch'; t = 'choice'; label = 'What to watch'; def = 'both'; of = [ordered]@{ both = 'My router and the internet connection'; router = 'Only my router (Wi-Fi and home network)'; internet = 'Only the internet connection (asks 1.1.1.1 how quickly it answers)' } }
            @{ k = 'netMs'; t = 'number'; label = 'Busy means: answers take this much longer than normal, in milliseconds'; def = 40; max = 2000 }
            @{ k = 'netFloor'; t = 'number'; label = 'Never go below this speed, in MB/s'; def = 1; max = 1000 }
            @{ k = 'netOthers'; t = 'number'; label = 'Also slow down when other programs on this PC use more than this, in MB/s (0 = ignore them)'; def = 0; max = 1000 }
        ) }
    @{ id = 'after'; items = @(
            @{ k = 'dmAfter'; t = 'choice'; label = 'After pressing Download'; def = 'auto'; of = [ordered]@{ auto = 'Show the download manager, unless its own window is open'; always = 'Always show the download manager'; never = 'Stay where I am' } }
            @{ k = 'queueStart'; t = 'choice'; label = 'The queue when the app opens again'; def = 'go'; of = [ordered]@{ go = 'Carries on by itself, if it was running when you closed the app'; hold = 'Is there, but waits until I press Start all' } }
            @{ k = 'slowDrive'; t = 'choice'; label = 'On hard disks and other slow drives'; def = 'curl'; of = [ordered]@{ curl = 'Use curl: writes from front to back, which such a drive does best'; aria2 = 'Use aria2: 16 connections, which makes the drive jump around'; same = 'Use the engine chosen above, also when it has to join pieces' } }
        ) }
    @{ id = 'folders'; items = @(
            @{ k = 'treeNew'; t = 'bool'; label = 'Put new downloads into the folder tree (Models, Software, Knowledge, then the section)'; def = $false }
        ) }
    @{ id = 'phone'; items = @(
            @{ k = 'phoneWait'; t = 'choice'; label = 'When a download has a question and my phone gets notifications, wait this long before the next one starts'; def = '10'; of = [ordered]@{ '2' = '2 minutes'; '10' = '10 minutes'; '30' = '30 minutes'; '120' = '2 hours' } }
            @{ k = 'phoneAwake'; t = 'bool'; label = 'Keep this PC awake while the phone remote is on, also when nothing is downloading'; def = $false }
        ) }
)
foreach ($s in $PanelSpec) { foreach ($o in $s.items) { $OptionOf[$o.k] = $o } }

$GateCode = @'
using System; using System.Collections.Concurrent; using System.Collections.Generic; using System.Diagnostics; using System.IO; using System.Linq;
using System.Net; using System.Net.NetworkInformation; using System.Net.Security; using System.Net.Sockets; using System.Text; using System.Threading; using System.Threading.Tasks;
namespace AiModelDownloader {
public static class Gate {
    static TcpListener listener; public static int Port;
    static readonly object door = new object();
    static readonly ConcurrentDictionary<string, string> routes = new ConcurrentDictionary<string, string>();   // password -> proxy behind it, or ""
    public static long Limit;          // bytes a second for everything together, 0 = none
    static long calm;                  // what the network watch allows, 0 = everything
    public static long Total;          // bytes received through the gate
    public static long Calm { get { return Interlocked.Read(ref calm); } }
    public static long Allowed { get { long a = Interlocked.Read(ref Limit), b = Interlocked.Read(ref calm); return a <= 0 ? b : b <= 0 ? a : Math.Min(a, b); } }

    public static void Start() {
        lock (door) {
            if (listener != null) return;
            var l = new TcpListener(IPAddress.Loopback, 0); l.Start(64); Port = ((IPEndPoint)l.LocalEndpoint).Port; listener = l;
            Task.Run(async () => { while (true) { TcpClient c; try { c = await l.AcceptTcpClientAsync().ConfigureAwait(false); } catch { await Task.Delay(200).ConfigureAwait(false); continue; } var t = Task.Run(() => Serve(c)); } });
        }
    }
    public static string Open(string upstream) { string pass = Guid.NewGuid().ToString("N"); routes[pass] = upstream ?? ""; return pass; }
    public static void Close(string pass) { string x; if (pass != null) routes.TryRemove(pass, out x); }

    // Every piece gets a place in one long line of bytes, and the line moves at the allowed speed.
    static double issued, moved; static long at = Stopwatch.GetTimestamp();
    static async Task Wait(int n) {
        Interlocked.Add(ref Total, n);
        double place = -1;
        while (true) {
            long lim = Allowed; int ms;
            lock (door) {
                long now = Stopwatch.GetTimestamp(); double sec = (now - at) / (double)Stopwatch.Frequency; at = now;
                if (lim <= 0) { moved = issued; if (place < 0) return; return; }
                moved = Math.Min(moved + sec * lim, issued + lim * 0.1);
                if (place < 0) { issued += n; place = issued; }
                if (moved >= place) return;
                ms = (int)Math.Min(200, Math.Max(5, 1000 * (place - moved) / lim));
            }
            await Task.Delay(ms).ConfigureAwait(false);
        }
    }
    static async Task Pump(Stream from, Stream to, bool counted) {
        var buf = new byte[counted ? 32768 : 8192]; int n;
        while ((n = await from.ReadAsync(buf, 0, buf.Length).ConfigureAwait(false)) > 0) {
            if (counted) await Wait(n).ConfigureAwait(false);
            await to.WriteAsync(buf, 0, n).ConfigureAwait(false);
        }
    }
    static async Task<string> Head(Stream s) {
        var b = new List<byte>(); var one = new byte[1];
        while (b.Count < 16384) {
            if (await s.ReadAsync(one, 0, 1).ConfigureAwait(false) < 1) return "";
            b.Add(one[0]); int c = b.Count;
            if (c >= 4 && b[c - 1] == 10 && b[c - 2] == 13 && b[c - 3] == 10 && b[c - 4] == 13) return Encoding.ASCII.GetString(b.ToArray());
        }
        return "";
    }
    static Task Say(Stream s, string text) { var b = Encoding.ASCII.GetBytes(text); return s.WriteAsync(b, 0, b.Length); }
    static async Task Serve(TcpClient c) {
        TcpClient far = null;
        try {
            c.NoDelay = true; var s = c.GetStream(); string head = await Head(s).ConfigureAwait(false);
            var lines = head.Split(new[] { "\r\n" }, StringSplitOptions.None); var first = lines[0].Split(' '); string pass = null, up;
            foreach (var l in lines) if (l.StartsWith("Proxy-Authorization: Basic ", StringComparison.OrdinalIgnoreCase)) try { pass = Encoding.UTF8.GetString(Convert.FromBase64String(l.Substring(27).Trim())).Split(':')[0]; } catch { }
            if (pass == null || !routes.TryGetValue(pass, out up)) { await Say(s, "HTTP/1.1 407 Proxy Authentication Required\r\nProxy-Authenticate: Basic realm=\"gate\"\r\nContent-Length: 0\r\nConnection: close\r\n\r\n").ConfigureAwait(false); return; }
            int cut = first.Length > 1 ? first[1].LastIndexOf(':') : -1, port = 0;
            if (first[0] != "CONNECT" || cut < 1 || !int.TryParse(first[1].Substring(cut + 1), out port) || port < 1 || port > 65535) { await Say(s, "HTTP/1.1 405 Method Not Allowed\r\nContent-Length: 0\r\nConnection: close\r\n\r\n").ConfigureAwait(false); return; }
            string host = first[1].Substring(0, cut).Trim('[', ']');
            Stream f;
            try {
                if (up == "") { far = await Reach(host, port).ConfigureAwait(false); f = far.GetStream(); }
                else { var u = new Uri(up); far = await Reach(u.Host.Trim('[', ']'), u.Port).ConfigureAwait(false); f = await Through(far, u, host, port).ConfigureAwait(false); }
            } catch { await Say(s, "HTTP/1.1 502 Bad Gateway\r\nContent-Length: 0\r\nConnection: close\r\n\r\n").ConfigureAwait(false); return; }
            await Say(s, "HTTP/1.1 200 Connection established\r\n\r\n").ConfigureAwait(false);
            await Task.WhenAny(Pump(s, f, false), Pump(f, s, true)).ConfigureAwait(false);
        } catch { } finally { try { c.Close(); } catch { } try { if (far != null) far.Close(); } catch { } }
    }
    static async Task<TcpClient> Reach(string host, int port) {
        IPAddress ip; var all = IPAddress.TryParse(host, out ip) ? new[] { ip } : await Dns.GetHostAddressesAsync(host).ConfigureAwait(false); Exception last = null;
        foreach (var a in all.OrderBy(x => x.AddressFamily == AddressFamily.InterNetwork ? 0 : 1).Take(4)) {
            var t = new TcpClient(a.AddressFamily);
            try {
                if (Allowed > 0) t.ReceiveBufferSize = 262144;    // or the system collects far more than is let through
                t.NoDelay = true; var go = t.ConnectAsync(a, port);
                if (await Task.WhenAny(go, Task.Delay(10000)).ConfigureAwait(false) != go) { var x = go.ContinueWith(y => { var e = y.Exception; }); throw new TimeoutException(); }
                await go.ConfigureAwait(false); return t;
            } catch (Exception e) { last = e; t.Close(); }
        }
        throw last ?? new IOException("no address");
    }
    static async Task<Stream> Through(TcpClient t, Uri u, string host, int port) {
        Stream f = t.GetStream(); string user = null, word = "";
        if (u.UserInfo != "") { var p = u.UserInfo.Split(new[] { ':' }, 2); user = Uri.UnescapeDataString(p[0]); if (p.Length > 1) word = Uri.UnescapeDataString(p[1]); }
        if (u.Scheme == "socks5") {
            await f.WriteAsync(user == null ? new byte[] { 5, 1, 0 } : new byte[] { 5, 2, 0, 2 }, 0, user == null ? 3 : 4).ConfigureAwait(false);
            var r = await Exactly(f, 2).ConfigureAwait(false); if (r[0] != 5 || r[1] == 255) throw new IOException("socks");
            if (r[1] == 2) { var a = Encoding.UTF8.GetBytes(user); var b = Encoding.UTF8.GetBytes(word); var m = new List<byte> { 1, (byte)a.Length }; m.AddRange(a); m.Add((byte)b.Length); m.AddRange(b); await f.WriteAsync(m.ToArray(), 0, m.Count).ConfigureAwait(false); if ((await Exactly(f, 2).ConfigureAwait(false))[1] != 0) throw new IOException("login"); }
            var h = Encoding.ASCII.GetBytes(host); var q = new List<byte> { 5, 1, 0, 3, (byte)h.Length }; q.AddRange(h); q.Add((byte)(port >> 8)); q.Add((byte)port); await f.WriteAsync(q.ToArray(), 0, q.Count).ConfigureAwait(false);
            var z = await Exactly(f, 4).ConfigureAwait(false); if (z[1] != 0) throw new IOException("refused");
            await Exactly(f, (z[3] == 1 ? 4 : z[3] == 4 ? 16 : (await Exactly(f, 1).ConfigureAwait(false))[0]) + 2).ConfigureAwait(false); return f;
        }
        if (u.Scheme == "https") { var ssl = new SslStream(f); await ssl.AuthenticateAsClientAsync(u.Host).ConfigureAwait(false); f = ssl; }
        string to = (host.Contains(":") ? "[" + host + "]" : host) + ":" + port;
        await Say(f, "CONNECT " + to + " HTTP/1.1\r\nHost: " + to + "\r\n" + (user == null ? "" : "Proxy-Authorization: Basic " + Convert.ToBase64String(Encoding.UTF8.GetBytes(user + ":" + word)) + "\r\n") + "\r\n").ConfigureAwait(false);
        var answer = (await Head(f).ConfigureAwait(false)).Split(' '); if (answer.Length < 2 || answer[1] != "200") throw new IOException("proxy"); return f;
    }
    static async Task<byte[]> Exactly(Stream s, int n) { var b = new byte[n]; int i = 0, k; while (i < n) { k = await s.ReadAsync(b, i, n - i).ConfigureAwait(false); if (k < 1) throw new IOException("closed"); i += k; } return b; }

    // ---- the network watch
    static bool on, running; static string watch = "both"; static double tooSlow = 40; static long floor = 1000000, others;
    public static double[] Ms = { -1, -1 }, Normal = { -1, -1 }; public static double Ours, Others; public static string Why = ""; public static bool Deaf;
    static readonly List<double>[] seen = { new List<double>(), new List<double>() }; static readonly int[] asked = new int[2], heard = new int[2]; static double peak; static int rest, quiet;
    public static void SetCalm(bool wanted, string what, double ms, long lowest, long other) {
        if (what != watch) { lock (seen) { foreach (var l in seen) l.Clear(); asked[0] = asked[1] = heard[0] = heard[1] = 0; } }
        watch = what; tooSlow = Math.Max(1, ms); floor = Math.Max(200000, lowest); others = other;
        if (!wanted) { on = false; Interlocked.Exchange(ref calm, 0); Why = ""; return; }
        on = true; if (running) return; running = true;
        Task.Run(async () => { long was = 0, card = 0; while (true) { try {
            if (!on) { was = 0; await Task.Delay(1000).ConfigureAwait(false); continue; }
            var a = watch == "internet" ? Task.FromResult(-2.0) : Ask(Router()); var b = watch == "router" ? Task.FromResult(-2.0) : Ask("1.1.1.1");
            await Task.WhenAll(a, b, Task.Delay(1000)).ConfigureAwait(false);
            long t = Interlocked.Read(ref Total), r = Received(); double mine = was > 0 ? t - was : 0, all = card > 0 ? r - card : 0; was = Math.Max(1, t); card = r;
            Step(a.Result, b.Result, mine, Math.Max(0, all - mine * 1.06));
        } catch { await Task.Delay(1000).ConfigureAwait(false); } } });
    }
    static async Task<double> Ask(string who) { if (who == null) return -2; try { using (var p = new Ping()) { var r = await p.SendPingAsync(who, 1000).ConfigureAwait(false); return r.Status == IPStatus.Success ? Math.Max(0.5, r.RoundtripTime) : -1; } } catch { return -1; } }
    static IEnumerable<NetworkInterface> Cards() { return NetworkInterface.GetAllNetworkInterfaces().Where(n => n.OperationalStatus == OperationalStatus.Up && n.GetIPProperties().GatewayAddresses.Any(g => g.Address.AddressFamily == AddressFamily.InterNetwork && !g.Address.Equals(IPAddress.Any))); }
    static string Router() { try { return Cards().SelectMany(n => n.GetIPProperties().GatewayAddresses).Where(g => g.Address.AddressFamily == AddressFamily.InterNetwork && !g.Address.Equals(IPAddress.Any)).Select(g => g.Address.ToString()).FirstOrDefault(); } catch { return null; } }
    static long Received() { try { return Cards().Select(n => n.GetIPStatistics().BytesReceived).DefaultIfEmpty(0L).Max(); } catch { return 0; } }
    public static void Forget() { lock (seen) { foreach (var l in seen) l.Clear(); asked[0] = asked[1] = heard[0] = heard[1] = 0; peak = 0; rest = quiet = 0; Interlocked.Exchange(ref calm, 0); Why = ""; Deaf = false; } }
    // One second of watching. Answer times in ms, -1 = no answer, -2 = not asked. Speeds in bytes a second.
    public static void Step(double router, double internet, double mine, double other) {
        lock (seen) {
            Ours = Ours * 0.6 + mine * 0.4; Others = Others * 0.6 + other * 0.4; if (Calm == 0) peak = Math.Max(peak * 0.999, Ours);
            string why = ""; int deaf = 0, used = 0; var got = new[] { router, internet };
            for (int i = 0; i < 2; i++) {
                if (got[i] == -2) { Ms[i] = -1; continue; }
                used++; asked[i]++; if (got[i] >= 0) heard[i]++;
                if (heard[i] == 0) { if (asked[i] >= 8) deaf++; Ms[i] = -1; continue; }    // it never answers, so silence says nothing
                var l = seen[i]; l.Add(got[i] < 0 ? 1000 : got[i]); if (l.Count > 300) l.RemoveAt(0);
                var sorted = l.OrderBy(x => x).ToList(); Normal[i] = sorted[(int)(sorted.Count * 0.2)];
                var last = l.Skip(Math.Max(0, l.Count - 3)).OrderBy(x => x).ToList(); Ms[i] = last[last.Count / 2];
                if (l.Count >= 3 && Ms[i] > Normal[i] + tooSlow && why == "") why = (i == 0 ? "the router" : "the internet connection") + (Ms[i] >= 1000 ? " does not answer" : " answers in " + (int)Ms[i] + " ms, normally " + (int)Math.Ceiling(Normal[i]));
            }
            Deaf = used > 0 && deaf == used;
            if (why == "" && others > 0 && Others > others) why = "other programs use " + (Others / 1e6).ToString("0.0", System.Globalization.CultureInfo.InvariantCulture) + " MB/s";
            if (rest > 0) rest--;
            long now = Calm;
            if (why != "") {
                Why = why; quiet = 0;
                if (rest == 0) { double from = now > 0 ? Math.Min(now, Math.Max(Ours, now * 0.7)) : Ours; if (from > 0 || now > 0) { Interlocked.Exchange(ref calm, Math.Max(floor, (long)(from * 0.65))); rest = 3; } }
            } else if (now > 0 && ++quiet >= 8) {
                double up = now * 1.12 + 100000; if (up > Math.Max(peak, floor) * 1.4 || (Limit > 0 && up > Limit * 1.2)) { Interlocked.Exchange(ref calm, 0); Why = ""; } else Interlocked.Exchange(ref calm, (long)up);
            }
        }
    }
}
}
'@
$script:GateOn = $false; $script:GateFor = $null; $script:GateFailed = $false; $script:GateUrl = ''
function Start-Gate {
    if ($script:GateFailed) { return $false }
    try {
        if (-not ('AiModelDownloader.Gate' -as [type])) { Add-Type -TypeDefinition $GateCode -ErrorAction Stop }
        [AiModelDownloader.Gate]::Start()
        return $true
    }
    catch { $script:GateFailed = $true; Write-Warning "The shared speed limit is not available here, so each download gets its own share: $($_.Exception.Message)"; return $false }
}
# The proxy that the engines use: the gate when it is needed (it goes on through your own proxy), otherwise your own proxy or nothing.
function Get-EngineProxy {
    if (-not $script:GateOn) { return $script:Proxy }
    if (-not (Start-Gate)) { $script:GateOn = $false; return $script:Proxy }
    if ($script:GateFor -cne "$($script:Proxy)" -or -not $script:GateUrl) { $script:GateFor = "$($script:Proxy)"; $script:GateUrl = "http://$([AiModelDownloader.Gate]::Open($script:Proxy)):x@127.0.0.1:$([AiModelDownloader.Gate]::Port)" }
    $script:GateUrl
}
function Close-EngineProxy { if ($script:GateUrl -match '//([0-9a-f]{32}):') { [AiModelDownloader.Gate]::Close($Matches[1]) }; $script:GateUrl = '' }

# ---- the timetable
$script:Timetable = $null
function ConvertTo-Clock([string]$Text) { if ("$Text".Trim() -match '^([01]?\d|2[0-4])[:.]([0-5]\d)$') { $m = [int]$Matches[1] * 60 + [int]$Matches[2]; if ($m -le 1440) { return $m % 1440 } }; return $null }
# Only what a timetable can be. Days: 0 = Sunday. Speeds in MB/s, 0 = full speed.
function ConvertTo-Timetable($t) {
    $rows = @(foreach ($r in @($t.rows)) {
            if (-not $r) { continue }
            $from = ConvertTo-Clock "$($r.from)"; $to = ConvertTo-Clock "$($r.to)"; $days = @($r.days | ForEach-Object { $_ -as [int] } | Where-Object { $_ -in 0..6 } | Sort-Object -Unique)
            if ($null -eq $from -or $null -eq $to) { throw 'Type times like 23:00.' }
            if (-not $days.Count) { throw 'Every period needs at least one day.' }
            $speed = $r.limit -as [double]; if ($null -eq $speed -or $speed -lt 0 -or $speed -gt 1000) { throw 'A speed is a number from 0 to 1000 MB/s.' }
            [pscustomobject]@{ days = $days; from = '{0:00}:{1:00}' -f [math]::Floor($from / 60), ($from % 60); to = '{0:00}:{1:00}' -f [math]::Floor($to / 60), ($to % 60); limit = $speed }
        })
    if ($rows.Count -gt 20) { throw 'Twenty periods is the most.' }
    if ($t.on -and -not $rows.Count) { throw 'Add a period first.' }
    $speed = $t.outsideLimit -as [double]; if ($null -eq $speed -or $speed -lt 0.1 -or $speed -gt 1000) { $speed = 1.0 }
    [pscustomobject]@{ on = [bool]$t.on; outside = $(if ("$($t.outside)" -eq 'slow') { 'slow' } else { 'pause' }); outsideLimit = $speed; rows = $rows }
}
function Get-Timetable { if ($script:Timetable) { $script:Timetable } else { [pscustomobject]@{ on = $false; outside = 'pause'; outsideLimit = 1.0; rows = @() } } }
function Get-TimeState([datetime]$At) {
    $t = Get-Timetable
    if (-not $t.on) { return @{ Allow = $true; Limit = 0.0 } }
    $m = $At.Hour * 60 + $At.Minute; $day = [int]$At.DayOfWeek; $before = ($day + 6) % 7; $best = $null
    foreach ($r in $t.rows) {
        $from = ConvertTo-Clock $r.from; $to = ConvertTo-Clock $r.to
        $in = if ($from -lt $to) { $r.days -contains $day -and $m -ge $from -and $m -lt $to } else { ($r.days -contains $day -and $m -ge $from) -or ($r.days -contains $before -and $m -lt $to) }    # past midnight
        if ($in -and ($null -eq $best -or ($best -ne 0 -and ($r.limit -eq 0 -or $r.limit -gt $best)))) { $best = [double]$r.limit }
    }
    if ($null -ne $best) { return @{ Allow = $true; Limit = $best } }
    if ($t.outside -eq 'slow') { @{ Allow = $true; Limit = [double]$t.outsideLimit } } else { @{ Allow = $false; Limit = 0.0 } }
}
# When the timetable does something else than now. $null = never.
function Get-NextChange([datetime]$At) {
    $now = Get-TimeState $At
    $points = foreach ($d in -1..8) { foreach ($r in (Get-Timetable).rows) { foreach ($c in $r.from, $r.to) { $At.Date.AddDays($d).AddMinutes((ConvertTo-Clock $c)) } } }
    foreach ($p in @($points | Where-Object { $_ -gt $At } | Sort-Object -Unique)) { $s = Get-TimeState $p; if ($s.Allow -ne $now.Allow -or $s.Limit -ne $now.Limit) { return $p } }
    $null
}

# ---- brought together, about once a second
$script:NetAt = [DateTime]::MinValue; $script:NetAllow = $true; $script:NetLimit = 0.0; $script:EndAt = $null; $script:Anyway = $null; $script:NextChange = $null
function Test-GateWanted { $t = Get-Timetable; [bool]($script:LimitMBps -gt 0 -or (Get-Opt 'netCalm') -or ($t.on -and ($t.outside -eq 'slow' -or @($t.rows | Where-Object { $_.limit -gt 0 }).Count))) }
function Update-Net([switch]$Now) {
    if (-not $Now -and ([DateTime]::UtcNow - $script:NetAt).TotalMilliseconds -lt 900) { return $false }
    $script:NetAt = [DateTime]::UtcNow
    $clock = Get-Date; $changed = $false
    if ($script:EndAt -and $clock -ge $script:EndAt) { $script:EndAt = $null; Invoke-QueueAction 'pauseall'; $script:Shared.Log.Enqueue('Stopped at the time you set. Press Start all to go on.'); $changed = $true }
    if ($script:Anyway -and $clock -ge $script:Anyway) { $script:Anyway = $null }
    $state = if ($script:Anyway) { @{ Allow = $true; Limit = 0.0 } } else { Get-TimeState $clock }
    $script:NextChange = if ((Get-Timetable).on) { Get-NextChange $clock } else { $null }
    if ($script:NetAllow -ne $state.Allow) { $changed = $true; $script:NetAllow = $state.Allow; if ($script:Items.Count) { $script:Shared.Log.Enqueue($(if ($state.Allow) { 'The timetable lets downloads run again.' } else { "The timetable puts downloads on hold$(if ($script:NextChange) { " until $($script:NextChange.ToString('ddd HH:mm'))" })." })) } }
    $script:NetLimit = if ($state.Limit -le 0) { $script:LimitMBps } elseif ($script:LimitMBps -le 0) { $state.Limit } else { [math]::Min($state.Limit, $script:LimitMBps) }
    $wanted = Test-GateWanted
    if ($wanted -and (Start-Gate)) {
        [AiModelDownloader.Gate]::Limit = [long]($script:NetLimit * 1e6)
        [AiModelDownloader.Gate]::SetCalm([bool](Get-Opt 'netCalm'), (Get-Opt 'netWatch'), [double](Get-Opt 'netMs'), [long]([double](Get-Opt 'netFloor') * 1e6), [long]([double](Get-Opt 'netOthers') * 1e6))
    }
    elseif ('AiModelDownloader.Gate' -as [type]) { [AiModelDownloader.Gate]::Limit = 0; [AiModelDownloader.Gate]::SetCalm($false, 'both', 40, 1000000, 0) }
    foreach ($n in @($script:Slots.Keys)) {
        $s = $script:Slots[$n].Shared
        if ($s.Pause -or (Get-Finishing $s)) { continue }
        # On hold by the timetable, or started before there was a limit: it stops for a moment and goes on from where it was.
        if (-not $script:NetAllow -or ($wanted -and -not $s.Gate -and -not $script:GateFailed)) { $s.Pause = $true; $changed = $true }
    }
    $changed
}
# What to tell about it, in short sentences
function Get-NetLines {
    $out = [System.Collections.Generic.List[string]]::new()
    $next = if ($script:NextChange) { $script:NextChange.ToString('ddd HH:mm') } else { '' }
    if ($script:StartAt) { $out.Add("Starts $($script:StartAt.ToString('ddd d MMM HH:mm')).") }
    if ($script:EndAt) { $out.Add("Stops $($script:EndAt.ToString('ddd d MMM HH:mm')).") }
    if ($script:Anyway) { $out.Add("Downloading outside the timetable until $($script:Anyway.ToString('ddd HH:mm')).") }
    elseif (-not $script:NetAllow) { $out.Add("On hold by the timetable$(if ($next) { " until $next" }).") }
    elseif ((Get-Timetable).on -and $next) { $out.Add("Timetable: this lasts until $next.") }
    if ($script:NetAllow -and $script:NetLimit -gt 0) { $out.Add("At most $($script:NetLimit.ToString('0.##', [cultureinfo]::InvariantCulture)) MB/s together.") }
    if ((Get-Opt 'netCalm') -and 'AiModelDownloader.Gate' -as [type]) {
        $g = [AiModelDownloader.Gate]
        if ($g::Deaf) { $out.Add('The network watch gets no answer, so it cannot tell when the network is busy.') }
        elseif ($g::Calm -gt 0) { $out.Add("Slowed to $(Format-Size $g::Calm)/s$(if ($g::Why) { ": $($g::Why)" } else { '' }).") }
    }
    $out.ToArray()
}
function Get-WatchText {
    if (-not (Get-Opt 'netCalm')) { return 'The network watch is off.' }
    if (-not ('AiModelDownloader.Gate' -as [type])) { return 'Starting...' }
    $g = [AiModelDownloader.Gate]; $p = @()
    if ($g::Deaf) { return 'No answer from what is being watched. Choose something else to watch.' }
    if ($g::Ms[0] -ge 0) { $p += "Router $([int]$g::Ms[0]) ms (normally $([math]::Ceiling($g::Normal[0])))" }
    if ($g::Ms[1] -ge 0) { $p += "internet $([int]$g::Ms[1]) ms (normally $([math]::Ceiling($g::Normal[1])))" }
    if (-not $p.Count) { return 'Measuring...' }
    "$($p -join ', '). $(if ($g::Calm -gt 0) { "Slowed to $(Format-Size $g::Calm)/s." } else { 'All calm.' })"
}
# A moment you typed: 23:30, or with a date in front
function ConvertTo-Moment([string]$Text) {
    $t = "$Text".Trim() -replace 'T', ' '
    foreach ($f in 'yyyy-MM-dd HH:mm', 'yyyy-MM-dd H:mm', 'yyyy-MM-dd HH:mm:ss') { $d = [datetime]::MinValue; if ([datetime]::TryParseExact($t, $f, [cultureinfo]::InvariantCulture, 'None', [ref]$d)) { return $d } }
    ConvertTo-StartTime $t
}
function Set-Moment([string]$Which, [string]$Text) {
    $when = $null
    if ("$Text".Trim()) {
        $when = ConvertTo-Moment $Text
        if (-not $when) { throw 'That is not a time. Try 23:30, or 2026-12-31 23:30.' }
        if ($when -le (Get-Date)) { throw 'That moment is over already.' }
    }
    if ($Which -eq 'start') { $script:StartAt = $when } else { $script:EndAt = $when }
    if ($script:StartAt -and $script:EndAt -and $script:EndAt -le $script:StartAt) { if ($Which -eq 'start') { $script:StartAt = $null } else { $script:EndAt = $null }; throw 'The stop has to come after the start.' }
    if ($Which -eq 'start' -and $when) { $script:Going = [bool]$script:Items.Count; foreach ($s in $script:Slots.Values) { if (-not (Get-Finishing $s.Shared)) { $s.Shared.Pause = $true } } }    # everything waits for it, also what is running
    Save-Queue
    if (-not $when) { return "The $Which time is cleared." }
    "$(if ($Which -eq 'start') { 'Everything starts' } else { 'Everything stops' }) $($when.ToString('ddd d MMM HH:mm')). Keep the app open."
}
function Set-Timetable($t) { $script:Timetable = ConvertTo-Timetable $t; $script:Anyway = $null; Save-Config; $null = Update-Net -Now; 'Timetable saved.' }
function Set-Anyway([bool]$On) { if (-not $On) { $script:Anyway = $null } else { $n = Get-NextChange (Get-Date); $script:Anyway = if ($n) { $n } else { (Get-Date).AddDays(1) }; if ($script:Items.Count) { $script:Going = $true } }; $null = Update-Net -Now; $(if ($On) { "Downloading now, until $($script:Anyway.ToString('ddd HH:mm'))." } else { 'Back to the timetable.' }) }
function Set-Limit($Value) {
    $v = 0.0
    if ("$Value".Trim() -and (-not [double]::TryParse("$Value".Trim().Replace(',', '.'), [Globalization.NumberStyles]::Float, [cultureinfo]::InvariantCulture, [ref]$v) -or $v -lt 0 -or $v -gt 1000 -or ($v -gt 0 -and $v -lt 0.1))) { throw 'Type a speed from 0.1 to 1000 MB/s, or 0 for no limit.' }
    $script:LimitMBps = $v; Save-Config; $null = Update-Net -Now
    $(if ($v) { "At most $($v.ToString([cultureinfo]::InvariantCulture)) MB/s for all downloads together, from now on." } else { 'No speed limit.' })
}
# Finds out what holds the downloads back: a setting, the drive, the source, the line, or the engine.
function Measure-Source([string]$Url, [int]$Seconds) {
    $client = [System.Net.Http.HttpClient]::new(); $client.Timeout = [TimeSpan]::FromSeconds(30)
    try {
        $answer = $client.GetAsync($Url, [System.Net.Http.HttpCompletionOption]::ResponseHeadersRead).GetAwaiter().GetResult()
        if (-not $answer.IsSuccessStatusCode) { return -1.0 }
        $s = $answer.Content.ReadAsStream(); $buffer = [byte[]]::new(1048576); $sum = 0L; $w = [System.Diagnostics.Stopwatch]::StartNew()
        while ($w.Elapsed.TotalSeconds -lt $Seconds -and -not (Test-Pause)) { $go = $s.ReadAsync($buffer, 0, $buffer.Length); if (-not $go.Wait([int](1000 * $Seconds))) { break }; if ($go.Result -lt 1) { break }; $sum += $go.Result }
        return $sum / [math]::Max(0.5, $w.Elapsed.TotalSeconds)
    }
    catch { return -1.0 }
    finally { $client.Dispose() }
}
function Measure-Drive([string]$Folder, [int]$MB = 256) {
    $file = Join-Path $Folder "_speed-$([guid]::NewGuid().ToString('N')).tmp"
    try {
        $buffer = [byte[]]::new(8MB); [Random]::new(1).NextBytes($buffer); $w = [System.Diagnostics.Stopwatch]::StartNew(); $sum = 0L
        $fs = [IO.FileStream]::new($file, [IO.FileMode]::CreateNew, [IO.FileAccess]::Write, [IO.FileShare]::None, 4096, [IO.FileOptions]::WriteThrough)
        try { while ($sum -lt $MB * 1MB -and $w.Elapsed.TotalSeconds -lt 20) { $fs.Write($buffer, 0, $buffer.Length); $sum += $buffer.Length } } finally { $fs.Dispose() }
        return $sum / [math]::Max(0.01, $w.Elapsed.TotalSeconds)
    }
    catch { return -1.0 }
    finally { if ([IO.File]::Exists($file)) { [IO.File]::Delete($file) } }
}
# Speeds in bytes a second, -1 = could not be measured
function Get-SlowVerdict($m) {
    $size = { param($n) if ($n -lt 0) { 'not measured' } else { "$(Format-Size ([long]$n))/s" } }
    $line = [math]::Max($m.Source, $m.Other)
    if ($m.Held) { return "Downloads are on hold: $($m.Settings)" }
    if ($m.Capped -and $m.Cap -gt 0 -and ($line -lt 0 -or $m.Cap -lt 0.8 * $line)) { return "A setting holds it back: $($m.Settings) Change it in Options, Speed or Schedule." }
    if ($m.Drive -ge 0 -and $m.Drive -lt 1.2 * $line) { return "The drive is the slowest part: it writes $(& $size $m.Drive), and the line can bring $(& $size $line).$(if ($m.Busy) { " It is busy with $($m.Busy) as well." })" }
    if ($line -lt 0) { return 'Neither Hugging Face nor GitHub could be reached. Check the internet connection, or the proxy if you use one.' }
    if ($m.Source -lt 1e6 -and $m.Other -gt 3 * [math]::Max(1, $m.Source)) { return "Hugging Face is slow at the moment ($(& $size $m.Source)), while GitHub gives $(& $size $m.Other). This usually passes; nothing is wrong on your side." }
    if ($line -lt 2e6) { return "The internet connection is slow at the moment: $(& $size $line) from the best of two sources. Something else may be using it, or it is a slow spell; test again in a few minutes." }
    if ($m.Running -and $m.Rate -lt 0.35 * $m.Source) { return "The line, the source and the drive are all faster than the download ($(& $size $m.Rate)). Pause and continue it for new connections, or choose another engine in Options, Downloads$(if ($m.Busy) { '. ' + "The drive is also busy with $($m.Busy)" })." }
    "Nothing holds it back right now. About $(& $size ([math]::Min($line, $(if ($m.Drive -ge 0) { $m.Drive } else { $line })))) should be possible."
}
function Test-WhySlow($Now) {
    Write-Host 'Looking for what holds the downloads back. This takes about 20 seconds.'
    $m = @{} + $Now
    Write-Status 'Measuring Hugging Face...'; $f = @(Get-HfPlan $SpeedTestModel | Sort-Object size -Descending)[0]; $m.Source = Measure-Source $f.url 6
    Write-Status 'Measuring GitHub...'; $m.Other = Measure-Source 'https://github.com/PowerShell/PowerShell/releases/download/v7.4.6/powershell-7.4.6-linux-x64.tar.gz' 5
    Write-Status 'Measuring the drive...'; $m.Drive = Measure-Drive $m.Folder
    $size = { param($n) if ($n -lt 0) { 'not measured' } else { "$(Format-Size ([long]$n))/s" } }
    $out = @((Get-SlowVerdict $m), "Hugging Face, one connection: $(& $size $m.Source)", "GitHub, one connection: $(& $size $m.Other)", "Writing to $($m.Folder): $(& $size $m.Drive)",
        $(if ($m.Running) { "Downloading now: $($m.Running) at $(& $size $m.Rate)" } else { 'Nothing was downloading during this test.' }), $(if ($m.Busy) { "On the same PC at the same time: $($m.Busy)" }), $(if ($m.Settings) { "Settings: $($m.Settings)" } else { 'No limit, timetable or network watch was active.' }), $(if ($m.Watch) { "Network watch: $($m.Watch)" }) | Where-Object { $_ })
    foreach ($l in $out) { Write-Host $l }
    try { [IO.File]::WriteAllLines((Join-Path (Split-Path -Parent $ScriptFile) 'Speed report.txt'), @("Speed report, $(Get-Date -Format 'yyyy-MM-dd HH:mm')") + $out) } catch { Write-Verbose 'Report not saved.' }
    , $out
}
# What the main program knows, handed to the test above
function Get-SlowFacts {
    $view = @(Get-QueueView); $run = @($view | Where-Object { $_.State -eq 'active' }); $fin = @($view | Where-Object { $_.State -in 'finishing', 'packing' })
    $cap = if ('AiModelDownloader.Gate' -as [type]) { [double][AiModelDownloader.Gate]::Allowed } else { 0.0 }
    @{ Folder = $(if ($script:Temp -and [IO.Directory]::Exists($script:Temp)) { $script:Temp } else { $script:Root }); Rate = [double]($run | Measure-Object Rate -Sum).Sum; Running = ($run.Name -join ', '); Busy = (@($fin | ForEach-Object { "$($_.Name) ($("$($_.Note)".ToLower()))" }) -join ', ')
        Held = (-not $script:NetAllow -or [bool]$script:StartAt); Cap = $cap; Capped = $cap -gt 0; Settings = (@(Get-NetLines) -join ' '); Watch = $(if (Get-Opt 'netCalm') { Get-WatchText } else { '' }) }
}
$script:SlowReport = @()

# ---- slow downloads make room. What they have is kept, and they get their turn again after the others.
$script:SlowRow = 0; $script:SlowRest = [DateTime]::MinValue; $script:SlowSeen = [DateTime]::MinValue
function Update-Slow([switch]$Now) {
    if (-not (Get-Opt 'slowMove') -or -not $script:Going) { return $false }
    $clock = [DateTime]::UtcNow
    if (-not $Now -and ($clock - $script:SlowSeen).TotalMilliseconds -lt 900) { return $false }
    $script:SlowSeen = $clock
    $under = [double](Get-Opt 'slowUnder') * 1e6; $wait = [math]::Max(15, [double](Get-Opt 'slowWait'))
    $running = @(foreach ($n in @($script:Slots.Keys)) { $s = $script:Slots[$n]; if (-not $s.Shared.Pause) { @{ Name = $n; Slot = $s; Done = [bool](Get-Finishing $s.Shared) } } })
    # While a finished file is checked or joined, the drive is shared; and a limit you set yourself makes everything slow.
    $cap = if ('AiModelDownloader.Gate' -as [type]) { [double][AiModelDownloader.Gate]::Allowed } else { 0.0 }
    $active = @($running | Where-Object { -not $_.Done })
    $excused = @($running | Where-Object { $_.Done }).Count -or $clock -lt $script:SlowRest -or ($cap -gt 0 -and $cap / [math]::Max(1, $active.Count) -lt $under * 1.25)
    $changed = $false
    foreach ($r in $active) {
        $s = $r.Slot; $h = $s.Shared
        $rate = if (($clock - $h.Tick).TotalSeconds -lt 6) { [double]$h.Rate } else { 0.0 }
        if ($excused -or $h.Ask -or $h.Moving -or $h.Total -le 0 -or $h.Total - $h.Done -lt 50MB) { $s.SlowSince = $null; continue }
        if ($rate -ge $under) { $s.SlowSince = $null; $s.FastFor = [int]$s.FastFor + 1; if ($s.FastFor -ge 10) { $script:SlowRow = 0 }; continue }
        $s.FastFor = 0
        if (-not $s.SlowSince) { $s.SlowSince = $clock; continue }
        if (($clock - $s.SlowSince).TotalSeconds -lt $wait) { continue }
        $item = Get-QueueItem $r.Name
        $next = $script:Items | Where-Object { $_.State -eq 'waiting' -and -not $script:Slots.ContainsKey($_.Name) -and -not ($_.SlowAt -and ($clock - $_.SlowAt).TotalMinutes -lt 60) } | Select-Object -First 1
        if (-not $item -or -not $next) { $s.SlowSince = $null; continue }    # nothing better to do
        $script:SlowRow++
        if ($script:SlowRow -gt 3) {
            $script:SlowRow = 0; $script:SlowRest = $clock.AddMinutes(30); $s.SlowSince = $null
            $script:Shared.Log.Enqueue('Three downloads in a row were slow, so it is the internet connection or the drive, not the model. It stays with this one, and looks again in 30 minutes. Find out why it is slow, in Options, tells more.')
            return $changed
        }
        $item | Add-Member -NotePropertyName SlowAt -NotePropertyValue $clock -Force; $item | Add-Member -NotePropertyName SlowRate -NotePropertyValue ([long]$rate) -Force
        $null = $script:Items.Remove($item); $script:Items.Add($item)
        $h.Pause = $true; $changed = $true
        $script:Shared.Log.Enqueue("$($r.Name) came in at only $(Format-Size ([long]$rate))/s, so it moves to the bottom of the queue. What it has is kept. Next: $($next.Name).")
    }
    $changed
}
function Get-OptionsView {
    [ordered]@{ timetable = Get-Timetable; startAt = $(if ($script:StartAt) { $script:StartAt.ToString('yyyy-MM-ddTHH:mm') } else { '' }); endAt = $(if ($script:EndAt) { $script:EndAt.ToString('yyyy-MM-ddTHH:mm') } else { '' }); ask = $script:AskFolders
        sections = @($PanelSpec | ForEach-Object { @{ id = $_.id; items = @($_.items | ForEach-Object { @{ k = $_.k; t = $_.t; label = $_.label; value = (Get-Opt $_.k); of = $(if ($_.of) { , @($_.of.GetEnumerator() | ForEach-Object { , @("$($_.Key)", "$($_.Value)") }) } else { $null }) } }) } }) }
}
