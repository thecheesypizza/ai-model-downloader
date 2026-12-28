#Requires -Version 7.2
<#
  Puts the files in src/ together into the two files you run:
      Get-AIModels.ps1       the program (engine, window, web server, text menu)
      AI-Model-List.html     the web page, with the model list and the help texts inside

  .\build.ps1          build
  .\build.ps1 -Test    build, then run the tests (needs Pester 5:  Install-Module Pester -Scope CurrentUser)
#>
param([switch]$Test)
$ErrorActionPreference = 'Stop'
$src = Join-Path $PSScriptRoot 'src'
$script = Join-Path $PSScriptRoot 'Get-AIModels.ps1'
$page = Join-Path $PSScriptRoot 'AI-Model-List.html'

# 1. app.ps1 holds one line that says #EXTRA#. The other parts go there, in this order.
$extra = -join @(foreach ($p in 'extra', 'net', 'peek', 'queue', 'folders', 'tree', 'temp', 'about', 'llama', 'arcwin', 'foldwin', 'treewin', 'tempwin', 'aboutwin', 'llamawin', 'groupwin', 'menuwin', 'optwin', 'remote', 'remotewin') { [IO.File]::ReadAllText((Join-Path $src "$p.ps1")).Replace("`r`n", "`n") })
foreach ($p in 'models', 'other') { $extra = $extra.Replace("#ABOUT-$($p.ToUpper())#", [IO.File]::ReadAllText((Join-Path $src "about-$p.txt")).Replace("`r`n", "`n").TrimEnd("`n")) }    # the descriptions
$app = [IO.File]::ReadAllText((Join-Path $src 'app.ps1')).Replace("`r`n", "`n")
if (-not $app.Contains("#EXTRA#`n")) { throw 'src/app.ps1 has no #EXTRA# line.' }
[IO.File]::WriteAllText($script, $app.Replace("#EXTRA#`n", $extra))
"Get-AIModels.ps1     $([math]::Round((Get-Item $script).Length / 1KB)) KB"

# 2. The page gets the list, the shortcuts and the questions from the program itself, so both always say the same.
#    It runs with an empty home folder, so nothing of your own settings or lists ends up in the page.
$old = @{ HOME = $env:HOME; USERPROFILE = $env:USERPROFILE }
$empty = Join-Path ([IO.Path]::GetTempPath()) "aimd-build-$PID"; $null = New-Item -ItemType Directory -Path $empty -Force
$make = {
    param($Script, $Source, $Out, $Empty)
    Set-Variable -Name HOME -Value $Empty -Force
    . $Script -Engine
    $script:Hw = $null
    $data = [ordered]@{ date = $script:StatsDate; models = @($Models | Where-Object { $_.No -lt 5000 } | ForEach-Object { Get-WebModel $_ }); sites = $TrendSites; help = @{ keys = $Shortcuts; steps = $Steps; faq = $Faq }; about = @{ texts = @(); of = @{} } }
    $at = @{}; foreach ($m in $Models) { if ($m.No -ge 5000) { continue }; $t = Get-WhatText $m; if (-not $at.ContainsKey($t)) { $at[$t] = $data.about.texts.Count; $data.about.texts += $t }; $data.about.of["$($m.No)"] = $at[$t] }
    $json = (ConvertTo-Json -InputObject $data -Depth 6 -Compress).Replace('<', '\u003c')
    [IO.File]::WriteAllText($Out, [IO.File]::ReadAllText($Source).Replace("`r`n", "`n").Replace('__DATA__', $json))
    "AI-Model-List.html   $([math]::Round((Get-Item $Out).Length / 1KB)) KB, $($data.models.Count) entries"
}
try { $env:HOME = $empty; $env:USERPROFILE = $empty; & (Get-Process -Id $PID).Path -NoProfile -ExecutionPolicy Bypass -Command $make -args $script, (Join-Path $src 'page.html'), $page, $empty }
finally { foreach ($k in $old.Keys) { Set-Item "env:$k" $old[$k] }; Remove-Item -LiteralPath $empty -Recurse -Force -ErrorAction SilentlyContinue }
if ($LASTEXITCODE) { throw 'The page was not made.' }

if ($Test) {
    Import-Module Pester -MinimumVersion 5.0
    Invoke-Pester -Path (Join-Path $PSScriptRoot 'Get-AIModels.Tests.ps1') -Output Normal
}
