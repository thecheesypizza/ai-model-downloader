# Run with:  Invoke-Pester .\Get-AIModels.Tests.ps1      (needs Pester 5; nothing is downloaded from the internet)

BeforeAll {
    . (Join-Path $PSScriptRoot 'Get-AIModels.ps1') -Engine
    $script:CanReadKeys = $false
    $Pwsh = Join-Path $PSHOME $(if ($IsWindows) { 'pwsh.exe' } else { 'pwsh' })
    function New-File([string]$Path, [long]$Size, [string]$Sha = '') {
        [pscustomobject]@{ path = $Path; size = $Size; sha256 = $Sha; url = "https://huggingface.co/x/y/resolve/abc/$Path"; done = $false }
    }
}

Describe 'the list' {
    It 'has unique numbers' {
        @($Models.No | Sort-Object -Unique).Count | Should -Be $Models.Count
    }
    It 'gives every entry a name and a well formed source' {
        foreach ($m in $Models) {
            $m.Name | Should -Not -BeNullOrEmpty
            $m.Source | Should -Match '^((gh|zim|data):[\w.-]+/[\w.-]+|(web|file|dir):https://\S+|osx:books|[\w.-]+/[\w.-]+)$'
        }
    }
    It 'gives every entry its own folder name' {
        $folders = $Models | ForEach-Object { Get-SafeName $_.Name }
        @($folders | Sort-Object -Unique).Count | Should -Be $Models.Count
    }
    It 'has the wider categories' {
        $names = @($Models.Category | Select-Object -Unique)
        foreach ($c in 'Embeddings and rerankers', 'Speech and music', 'Vision and video', 'Code and agents', 'Math, science and medical', '3D, safety and other', 'Roleplay and creative writing', 'Translation and multilingual', 'Robotics') { $names | Should -Contain $c }
        $names | Where-Object { $_ -like 'Software*' } | Should -HaveCount 13
        $names | Where-Object { $_ -like 'Knowledge*' } | Should -HaveCount 9
    }
    It 'keeps every category in one block' {
        $seen = @(); $last = ''
        foreach ($m in $Models) { if ($m.Category -ne $last) { $seen | Should -Not -Contain $m.Category; $seen += $m.Category; $last = $m.Category } }
    }
    It 'has the big 400 to 500 GB models' {
        @($Models | Where-Object { $_.Category -notlike 'Software*' -and [double]$_.GB -ge 400 -and [double]$_.GB -lt 500 }).Count | Should -BeGreaterThan 3
    }
    It 'has files and a size for every download' {
        foreach ($m in $Models | Where-Object { $_.Category -notlike 'Software*' }) {
            $m.GB | Should -Match '^\d+(\.\d+)?$'
            [double]$m.GB | Should -BeLessThan 1000
            $m.Set | Should -BeIn 'Core', 'Extra', 'Small', 'Lic'
        }
    }
    It 'includes <_>' -ForEach 'KoboldCpp', 'llmfit', 'aria2', 'HuggingFaceModelDownloader', 'par2cmdline-turbo', 'ModelScan', 'vLLM' {
        $Models.Name | Should -Contain $_
    }
}

Describe 'file names from the internet' {
    It 'refuses <_>' -ForEach '..\x', 'a/../../x', '/etc/passwd', 'a.txt:hidden', "a`nheader=x", '_download.json', '_download.lock', '.hfd/x',
        '_download.json.', '_download.json ', 'a/CON', 'NUL.txt', 'a/aux.bin', 'a<b', 'a|b', 'a?b', 'a*b', 'PROGRA~1', ' lead', 'C:\x', '\\server\share\x', "a`0b" {
        { Assert-SafePath $_ } | Should -Throw
    }
    It 'accepts <_>' -ForEach 'model.safetensors', 'text_encoder/model-00001-of-00002.safetensors', 'config_download.json', '.hfdata' {
        { Assert-SafePath $_ } | Should -Not -Throw
    }
}

Describe 'typing numbers' {
    It 'reads singles and ranges' {
        (Expand-Numbers '1,5,9-11' $MaxNo) -join ',' | Should -Be '1,5,9,10,11'
    }
}

Describe 'choosing files from a Hugging Face repo' {
    BeforeAll {
        Mock Invoke-Hf { [pscustomobject]@{ Content = '{"sha":"abc123"}' } }
        Mock Get-HfTree {
            foreach ($p in '.gitattributes', 'README.md', 'LICENSE', 'model.safetensors', 'onnx/model.onnx', 'config.json') {
                [pscustomobject]@{ type = 'file'; path = $p; size = 10; lfs = $null }
            }
        }
    }
    It 'keeps the readme and licence, obeys include and exclude, and pins the revision' {
        $plan = @(Get-HfPlan ([pscustomobject]@{ Source = 'a/b'; Files = '*.safetensors;*.json;!onnx/*' }))
        $plan.path | Should -Be @('README.md', 'LICENSE', 'model.safetensors', 'config.json')
        $plan[0].url | Should -BeLike 'https://huggingface.co/a/b/resolve/abc123/*'
    }
}

Describe 'keeping the token on Hugging Face' {
    BeforeAll { $script:Token = 'hf_test' }
    AfterAll { $script:Token = $null }

    It 'gives a link on another site without the token' {
        Mock Invoke-WebRequest { [pscustomobject]@{ StatusCode = 302; Headers = @{ Location = @('https://cdn.example.com/f?sig=1') } } }
        $r = Resolve-DirectUrl 'https://huggingface.co/a/b/resolve/x/f'
        $r.Url | Should -Be 'https://cdn.example.com/f?sig=1'
        $r.Auth | Should -BeFalse
    }
    It 'does not treat a look-alike host as Hugging Face' {
        Mock Invoke-WebRequest { [pscustomobject]@{ StatusCode = 302; Headers = @{ Location = @('https://huggingface.co.example.com/f') } } }
        (Resolve-DirectUrl 'https://huggingface.co/a/b/resolve/x/f').Auth | Should -BeFalse
    }
    It 'says it cannot be sure when the server answers with an error' {
        Mock Invoke-WebRequest { [pscustomobject]@{ StatusCode = 401; Headers = @{} } }
        Resolve-DirectUrl 'https://huggingface.co/a/b/resolve/x/f' | Should -BeNullOrEmpty
    }
}

Describe 'pause' {
    BeforeEach { $script:PauseHit = $false }
    AfterAll { $script:PauseHit = $false }

    It 'stays on once pressed' {
        Mock Test-PauseKey { $true }
        Test-Pause | Should -BeTrue
        Mock Test-PauseKey { $false }
        Test-Pause | Should -BeTrue
    }
    It 'cuts a wait short' {
        Mock Test-PauseKey { $true }
        $took = Measure-Command { Wait-OrPause 30 | Should -BeTrue }
        $took.TotalSeconds | Should -BeLessThan 5
    }
    It 'stops a running program and its children' {
        $script:calls = 0
        Mock Test-PauseKey { (++$script:calls) -gt 10 }
        $r = Invoke-Watched -Exe $Pwsh -Arguments @('-NoProfile', '-Command', 'Start-Sleep 60')
        $r.Paused | Should -BeTrue
    }
    It 'passes back the exit code and output of a program that finishes' {
        Mock Test-PauseKey { $false }
        $lines = [System.Collections.Generic.List[string]]::new()
        $r = Invoke-Watched -Exe $Pwsh -Arguments @('-NoProfile', '-Command', "'hello'; exit 3") `
            -OnLine { param($line, $isError) $lines.Add($line) }
        $r.Code | Should -Be 3
        $r.Paused | Should -BeFalse
        $lines | Should -Contain 'hello'
    }
}

Describe 'one file' {
    BeforeAll {
        $good = 'hello world'
        $sha = [Convert]::ToHexString([Security.Cryptography.SHA256]::HashData([Text.Encoding]::ASCII.GetBytes($good))).ToLower()
    }
    BeforeEach {
        $script:PauseHit = $false
        $folder = Join-Path $TestDrive ([guid]::NewGuid().ToString('n'))
        $null = New-Item -ItemType Directory $folder
        Mock Test-PauseKey { $false }
        Mock Write-Host { }
        Mock Write-Warning { }
        Mock Invoke-Curl { [IO.File]::WriteAllText($Partial, 'hello world'); [pscustomobject]@{ Paused = $false; Ok = $true; Have = 11 } }
        Mock Invoke-Aria { [IO.File]::WriteAllText($Partial, 'hello world'); [pscustomobject]@{ Paused = $false; Ok = $true; Have = 11 } }
    }

    It 'moves a good file into place' {
        Get-OneFile (New-File 'a.bin' 11 $sha) $folder 0 11 '[1/1]' $null | Should -Be 'ok'
        Join-Path $folder 'a.bin' | Should -Exist
    }
    It 'deletes a file whose checksum is wrong' {
        Get-OneFile (New-File 'a.bin' 11 ('0' * 64)) $folder 0 11 '[1/1]' $null | Should -Be 'failed'
        Join-Path $folder 'a.bin' | Should -Not -Exist
        Join-Path $folder 'a.bin.partial' | Should -Not -Exist
    }
    It 'does not start anything when already paused' {
        $script:PauseHit = $true
        Get-OneFile (New-File 'a.bin' 11 $sha) $folder 0 11 '[1/1]' $null | Should -Be 'paused'
        Should -Invoke Invoke-Curl -Times 0 -Exactly
    }
    It 'lets curl finish a file that curl started, even if aria2 is available' {
        [IO.File]::WriteAllText((Join-Path $folder 'a.bin.partial'), 'hello')
        Get-OneFile (New-File 'a.bin' 11 $sha) $folder 0 11 '[1/1]' 'aria2c' | Should -Be 'ok'
        Should -Invoke Invoke-Curl -Times 1 -Exactly
        Should -Invoke Invoke-Aria -Times 0 -Exactly
    }
    It 'starts again if aria2 left a gappy file with no notes' {
        [IO.File]::WriteAllText((Join-Path $folder 'a.bin.partial'), 'xxxxxxxxxxx')
        [IO.File]::WriteAllText((Join-Path $folder 'a.bin.partial.by-aria2'), 'aria2')
        Mock Find-Tool { $null }
        Get-OneFile (New-File 'a.bin' 11 $sha) $folder 0 11 '[1/1]' $null | Should -Be 'ok'
        Should -Invoke Invoke-Curl -Times 1 -Exactly
    }
    It 'checks a whole file that nobody noted as checked, without fetching it again' {
        [IO.File]::WriteAllText((Join-Path $folder 'a.bin'), 'hello world'); [IO.File]::WriteAllText((Join-Path $folder 'a.bin.partial'), '<metalink/>'); [IO.File]::WriteAllText((Join-Path $folder 'a.bin.partial.by-aria2'), 'aria2'); [IO.File]::WriteAllText((Join-Path $folder 'a.bin.aria2__temp'), 'x')
        Get-OneFile (New-File 'a.bin' 11 $sha) $folder 0 11 '[1/1]' 'aria2c' | Should -Be 'ok'
        Should -Invoke Invoke-Curl -Times 0 -Exactly; Should -Invoke Invoke-Aria -Times 0 -Exactly
        @(Get-ChildItem $folder -Force).Name | Should -Be 'a.bin'
        [IO.File]::WriteAllText((Join-Path $folder 'a.bin'), 'hello wOrld')
        Get-OneFile (New-File 'a.bin' 11 $sha) $folder 0 11 '[1/1]' $null | Should -Be 'failed'; Join-Path $folder 'a.bin' | Should -Not -Exist
    }
    It 'keeps an older version, but not a piece that aria2 left' {
        [IO.File]::WriteAllText((Join-Path $folder 'a.bin'), 'older'); $null = Get-OneFile (New-File 'a.bin' 11 $sha) $folder 0 11 '[1/1]' $null; Join-Path $folder 'a.bin.old' | Should -Exist
        [IO.File]::WriteAllText((Join-Path $folder 'b.bin'), 'piece'); [IO.File]::WriteAllText((Join-Path $folder 'b.bin.aria2__temp'), 'x'); Get-OneFile (New-File 'b.bin' 11 $sha) $folder 0 11 '[1/1]' $null | Should -Be 'ok'
        Join-Path $folder 'b.bin.old' | Should -Not -Exist; Join-Path $folder 'b.bin.aria2__temp' | Should -Not -Exist
    }
    It 'refuses a web page where a file was expected' {
        Mock Invoke-Curl { [IO.File]::WriteAllText($Partial, '<!DOCTYPE html><html></html>'); [pscustomobject]@{ Paused = $false; Ok = $true; Have = 28 } }
        Get-OneFile (New-File 'a.bin' 0) $folder 0 0 '[1/1]' $null | Should -Be 'failed'
    }
}

Describe 'checking while the next one downloads' {
    BeforeAll { $sha = [Convert]::ToHexString([Security.Cryptography.SHA256]::HashData([Text.Encoding]::ASCII.GetBytes('hello world'))).ToLower() }
    BeforeEach {
        $script:PauseHit = $false; $script:CheckLaterFrom = 1; $script:Downloader = 'curl'; $script:order = [System.Collections.Generic.List[string]]::new()
        $folder = Join-Path $TestDrive ([guid]::NewGuid().ToString('n')); $null = New-Item -ItemType Directory $folder
        $model = [pscustomobject]@{ No = 1; Name = 'thing'; Source = 'file:https://example.org/a'; GB = '1'; License = 'x' }
        Mock Test-PauseKey { $false }; Mock Write-Host { }; Mock Write-Warning { }; Mock Save-About { }
        Mock Invoke-Curl { $script:order.Add("fetch $($File.path), done before: $(@($script:Checks.Man.files | Where-Object done).Count)"); [IO.File]::WriteAllText($Partial, 'hello world'); [pscustomobject]@{ Paused = $false; Ok = $true; Have = 11 } }
    }
    AfterEach { $script:CheckLaterFrom = 64MB; if ($script:CheckGate.CurrentCount -eq 0) { $null = $script:CheckGate.Release() } }
    It 'fetches the next file while the check of the one before still waits, and finishes only after all checks' {
        $null = $script:CheckGate.Wait(0)    # another item is being checked, so these have to wait
        Mock Write-Status { if ($Text -like 'Downloaded, waiting*' -and $script:CheckGate.CurrentCount -eq 0) { $script:order.Add("waiting, $(@(Get-ChildItem $folder -Filter *.partial).Count) not in place, $((Read-Manifest $folder).status)"); $null = $script:CheckGate.Release() } }
        Save-Model $model $folder $null @((New-File 'a.bin' 11 $sha), (New-File 'b.bin' 11 $sha)) | Should -Be 'ok'
        $script:order[0..2] | Should -Be 'fetch a.bin, done before: 0', 'fetch b.bin, done before: 0', 'waiting, 2 not in place, downloading'
        $man = Read-Manifest $folder; $man.status | Should -Be 'complete'; @($man.files | Where-Object done).Count | Should -Be 2; @(Get-ChildItem $folder -Filter *.bin).Count | Should -Be 2; $script:Checks | Should -BeNullOrEmpty
    }
    It 'fails when a check fails, keeps the good file and deletes the bad one' {
        Save-Model $model $folder $null @((New-File 'a.bin' 11 ('0' * 64)), (New-File 'b.bin' 11 $sha)) | Should -Be 'failed'
        Join-Path $folder 'b.bin' | Should -Exist; Join-Path $folder 'a.bin' | Should -Not -Exist; Join-Path $folder 'a.bin.partial' | Should -Not -Exist
        $man = Read-Manifest $folder; $man.status | Should -Be 'failed'; @($man.files | Where-Object done).path | Should -Be 'b.bin'; $man.downloaded | Should -Be 11
    }
    It 'can be paused during the check and goes on from the whole file' {
        $null = $script:CheckGate.Wait(0); Mock Write-Status { $script:PauseHit = $true }
        Save-Model $model $folder $null @(New-File 'a.bin' 11 $sha) | Should -Be 'paused'
        $man = Read-Manifest $folder; $man.status | Should -Be 'paused'; $man.downloaded | Should -Be 11; Join-Path $folder 'a.bin.partial' | Should -Exist
        $script:PauseHit = $false; $null = $script:CheckGate.Release(); Mock Write-Status { }
        Save-Model $model $folder $man @($man.files) | Should -Be 'ok'; Should -Invoke Invoke-Curl -Times 1 -Exactly
        $script:CheckGate.CurrentCount | Should -Be 1
    }
    It 'starts a chart again when its publisher replaced it halfway, and only then' {
        $f = [pscustomobject]@{ path = 'TX.zip'; size = 5L; sha256 = ''; url = 'https://example.org/TX.zip'; done = $false; rev = 'Wed' }; $part = Join-Path $folder 'TX.zip.partial'; [IO.File]::WriteAllText($part, 'hel')
        Mock Get-WebFile { [pscustomobject]@{ size = 5L; rev = 'Wed' } }; Update-Replaced $folder @($f); $part | Should -Exist
        Mock Get-WebFile { throw 'offline' }; Update-Replaced $folder @($f); $part | Should -Exist; $f.size | Should -Be 5
        Mock Get-WebFile { [pscustomobject]@{ size = 11L; rev = 'Sat' } }; Update-Replaced $folder @($f); $part | Should -Not -Exist; $f.size | Should -Be 11; $f.rev | Should -Be 'Sat'
        [IO.File]::WriteAllText($part, 'hel'); Mock Get-WebFile { [pscustomobject]@{ size = 11L; rev = 'Sun' } }; Update-Replaced $folder @($f); $part | Should -Not -Exist
        $f.done = $true; Update-Replaced $folder @($f); $f.rev | Should -Be 'Sun'
    }
    It 'asks for the plain file, never for a list of mirrors' {
        Mock Test-SlowDrive { $false }; Mock Get-EngineProxy { '' }; Mock Invoke-Watched { $script:seen = @{ In = $InputLines; Args = $Arguments }; [pscustomobject]@{ Paused = $false; Code = 0; Tail = @() } }
        $null = Invoke-Aria (New-File 'a.bin' 3) (Join-Path $folder 'q.partial') 0 3 '[1/1]' 'aria2c'
        $script:seen.In | Should -Contain '  header=Accept: */*'; $script:seen.Args | Should -Contain '--follow-metalink=false'
    }
}

Describe 'helper programs' {
    BeforeAll {
        function Get-Release([string]$Url, [string]$Digest) {
            [pscustomobject]@{ tag_name = 'v1'; assets = @([pscustomobject]@{ name = 'hfdownloader_windows_amd64_v1.exe'; size = 3; digest = $Digest; browser_download_url = $Url }) }
        }
        $script:GoodUrl = "https://github.com/$($ToolSpecs['hfdownloader'].Repo)/releases/download/v1/hfdownloader_windows_amd64_v1.exe"
    }
    It 'does not install a download whose checksum is wrong' -Skip:(-not $IsWindows) {
        Mock Invoke-RestMethod { Get-Release $script:GoodUrl ('sha256:' + ('0' * 64)) }
        Mock Invoke-WebRequest { [IO.File]::WriteAllText($OutFile, 'abc') }
        Mock Read-Host { 'y' }
        $ToolDir = Join-Path $TestDrive 'tools'
        { Install-Tool 'hfdownloader' } | Should -Throw '*Checksum*'
        Join-Path $ToolDir 'hfdownloader.exe' | Should -Not -Exist
    }
    It 'does not download from an address outside the project release page' -Skip:(-not $IsWindows) {
        Mock Invoke-RestMethod { Get-Release 'https://evil.example/hfdownloader.exe' ('sha256:' + ('0' * 64)) }
        Mock Invoke-WebRequest { throw 'must not be called' }
        Mock Read-Host { 'y' }
        { Install-Tool 'hfdownloader' } | Should -Throw '*Unexpected download address*'
        Should -Invoke Invoke-WebRequest -Times 0 -Exactly
    }
    It 'does not install a file that has no checksum unless told to' -Skip:(-not $IsWindows) {
        Mock Invoke-RestMethod { Get-Release $script:GoodUrl '' }
        Mock Invoke-WebRequest { [IO.File]::WriteAllText($OutFile, 'abc') }
        Mock Read-Host { if ($Prompt -like 'Install it anyway*') { 'n' } else { 'y' } }
        $ToolDir = Join-Path $TestDrive 'tools2'
        { Install-Tool 'hfdownloader' } | Should -Throw '*No checksum*'
    }
}

Describe 'safety against tampered or hostile input' {
    BeforeEach {
        $script:Root = Join-Path $TestDrive 'models'
        $folder = Join-Path $script:Root 'm1'
        $null = New-Item -ItemType Directory -Force $folder
        $outside = Join-Path $TestDrive 'secret.txt'
        [IO.File]::WriteAllText($outside, 'top secret')
    }
    It 'does not read files outside the folder when a record has been tampered with' {
        $man = [pscustomobject]@{ name = 'm1'; status = 'complete'; downloaded = 0; updated = ''; files = @(
            [pscustomobject]@{ path = '..\..\secret.txt'; size = 10; sha256 = ''; url = ''; done = $true },
            [pscustomobject]@{ path = $outside; size = 10; sha256 = ''; url = ''; done = $true }) }
        Save-Manifest (Join-Path $script:Root 'm1') $man
        $d = @(Get-Downloads)
        $d.Count | Should -Be 1
        $d[0].Have | Should -Be 0
        $model = [pscustomobject]@{ No = 1; Name = 'm1' }
        $out = Test-Download $model 6>&1 | Out-String
        $out | Should -Match 'BAD NAME'
        $out | Should -Not -Match 'OK '
    }
    It 'sends the Hugging Face token only to Hugging Face' {
        $script:Token = 'hf_secret_value'
        Mock Invoke-WebRequest { $script:SeenHeaders = $Headers; [pscustomobject]@{ Content = '{}'; Headers = @{} } }
        $script:SeenHeaders = $null
        $null = Invoke-Hf 'https://evil.example/api'
        $script:SeenHeaders.ContainsKey('Authorization') | Should -BeFalse
        $null = Invoke-Hf "$HF/api/models/x/y"
        $script:SeenHeaders['Authorization'] | Should -Be 'Bearer hf_secret_value'
        $script:Token = $null
    }
    It 'never puts the token on a command line or follows a redirect to plain http' {
        $script:Token = 'hf_secret_value'
        $script:Seen = $null
        Mock Invoke-Watched { $script:Seen = @{ Args = $Arguments; Stdin = $InputLines }; [pscustomobject]@{ Code = 0; Paused = $false; Tail = @() } }
        $null = Invoke-Curl (New-File 'a.bin' 3) (Join-Path $TestDrive 'p.partial') 0 3 '[1/1]'
        ($script:Seen.Args -join ' ') | Should -Not -Match 'hf_secret_value'
        ($script:Seen.Args -join ' ') | Should -Match '--proto-redir =https'
        $script:Seen.Stdin -join '' | Should -Match 'hf_secret_value'
        $script:Token = $null
    }
    It 'hands aria2 no token when Hugging Face redirects elsewhere' {
        $script:Token = 'hf_secret_value'
        Mock Invoke-WebRequest { [pscustomobject]@{ StatusCode = 302; Headers = @{ Location = @('https://cdn.example.net/file?sig=1') } } }
        $r = Resolve-DirectUrl "$HF/x/y/resolve/main/a.bin"
        $r.Auth | Should -BeFalse
        $r.Url | Should -Be 'https://cdn.example.net/file?sig=1'
        $script:Token = $null
    }
    It 'accepts only https links for web downloads' {
        Mock Read-Host { 'http://example.com/a.zip' }
        Mock Start-Process { }
        { Get-WebPlan 'https://example.com/' } | Should -Throw '*https*'
    }
}


Describe 'download counts and sorting' {
    It 'reads the built-in snapshot' {
        $script:StatsDate | Should -Match '^\d{4}-\d{2}-\d{2}$'
        ($Models | Where-Object { $_.Dl30 -ge 0 }).Count | Should -BeGreaterThan 200
        ($Models | Where-Object { $_.Source -like 'gh:*' -and $_.Dl30 -ge 0 }) | Should -BeNullOrEmpty
    }
    It 'writes counts short' {
        Format-Count 999 | Should -Be '999'
        Format-Count 12500 | Should -Be '12.5K'
        Format-Count 3400000 | Should -Be '3.4M'
        Format-Count -1 | Should -Be ''
    }
    It 'reads <t> as <n>' -ForEach @(@{ t = '10k'; n = 10000 }, @{ t = '1.5M'; n = 1500000 }, @{ t = '2,000'; n = 2000 }, @{ t = 'abc'; n = 0 }) {
        (ConvertTo-Number $t) | Should -Be $n
    }
    It 'sorts by downloads, most first, and puts rows with none last' {
        $rows = @(Get-SortedModels $Models 'dl30' $false)
        $rows.Count | Should -Be $Models.Count
        $known = @($rows | Where-Object { $_.Dl30 -ge 0 })
        for ($i = 1; $i -lt $known.Count; $i++) { $known[$i - 1].Dl30 | Should -BeGreaterOrEqual $known[$i].Dl30 }
        $rows[-1].Dl30 | Should -Be -1
    }
    It 'reverses a sort' {
        $up = @(Get-SortedModels $Models 'gb' $false | Where-Object { $_.GB -ne '-' })
        $down = @(Get-SortedModels $Models 'gb' $true | Where-Object { $_.GB -ne '-' })
        [double]$up[0].GB | Should -BeLessOrEqual ([double]$up[-1].GB)
        [double]$down[0].GB | Should -BeGreaterOrEqual ([double]$down[-1].GB)
    }
    It 'sorts every column without error' {
        foreach ($k in $SortKeys.Keys) { @(Get-SortedModels $Models $k $false).Count | Should -Be $Models.Count }
    }
    It 'marks uncensored models' {
        ($Models | Where-Object { $_.Category -eq 'Abliterated' -and -not $_.Unc }) | Should -BeNullOrEmpty
        ($Models | Where-Object { $_.Unc }).Count | Should -BeGreaterThan 20
        ($Models | Where-Object { $_.Name -eq 'Qwen3 Embedding 4B' }).Unc | Should -BeFalse
    }
    It 'lists with filters in the menu' {
        $out = (Show-Models 'unc min 1k sort dl30' 6>&1 | Out-String)
        $out | Should -Match '30 days'
        $out | Should -Not -Match 'Qwen3 Embedding'
    }
    It 'refuses an unknown sort column' {
        (Show-Models 'sort nonsense' 6>&1 | Out-String) | Should -Match 'Sort by one of'
    }
}

Describe 'my PC and fit' {
    BeforeEach { $script:Hw = $null; $script:LimitMBps = 0.0 }
    It 'detector returns the expected shape and never throws' {
        $info = Get-HardwareInfo
        $info.Keys | Should -Contain 'gpus'
        $info.Keys | Should -Contain 'ramGB'
        [double]$info.ramGB | Should -BeGreaterOrEqual 0
        foreach ($g in $info.gpus) { $g.name | Should -Not -BeNullOrEmpty; [double]$g.vramGB | Should -BeGreaterOrEqual 0 }
    }
    It 'turns a detection into settings and rejects nonsense' {
        $ok = ConvertTo-Hardware @{ best = @{ name = 'Test GPU'; vramGB = 24; source = 'x' }; ramGB = 64; detectedAt = 'now' }
        $ok.vramGB | Should -Be 24
        ConvertTo-Hardware @{ best = @{ name = 'Bad'; vramGB = 99999; source = 'x' }; ramGB = 64 } | Should -BeNullOrEmpty
        ConvertTo-Hardware @{ best = $null; ramGB = 8 } | Should -BeNullOrEmpty
    }
    It 'sorts models into fits, needs RAM and too big' {
        $script:Hw = @{ name = 'T'; vramGB = 24.0; ramGB = 64.0 }
        Get-Fit ([pscustomobject]@{ GB = '16' }) | Should -Be 'gpu'
        Get-Fit ([pscustomobject]@{ GB = '21' }) | Should -Be 'ram'     # 21 x 1.12 + 1.5 is over 24
        Get-Fit ([pscustomobject]@{ GB = '60' }) | Should -Be 'ram'
        Get-Fit ([pscustomobject]@{ GB = '400' }) | Should -Be 'big'
        Get-Fit ([pscustomobject]@{ GB = '-' }) | Should -Be ''
    }
    It 'says nothing when the memory is unknown' {
        Get-Fit ([pscustomobject]@{ GB = '5' }) | Should -Be ''
        $script:Hw = @{ name = 'T'; vramGB = 0.0; ramGB = 8.0 }
        Get-Fit ([pscustomobject]@{ GB = '5' }) | Should -Be ''
    }
    It 'accepts typed memory and refuses junk' {
        $r = Set-HardwareByHand '12 32' 6>$null
        $r | Should -BeTrue
        $script:Hw.vramGB | Should -Be 12
        (Set-HardwareByHand 'abc' 3>$null) | Should -BeFalse
        (Set-HardwareByHand '1 2 3' 3>$null) | Should -BeFalse
    }
    It 'rates who made a model' {
        Get-Trust ([pscustomobject]@{ Source = 'Qwen/Qwen3-8B'; Dl30 = 5 }) | Should -Be 'Official maker'
        Get-Trust ([pscustomobject]@{ Source = 'unsloth/x-GGUF'; Dl30 = 5 }) | Should -Be 'Known quantiser'
        Get-Trust ([pscustomobject]@{ Source = 'someone/model'; Dl30 = 250000 }) | Should -Be 'Popular'
        Get-Trust ([pscustomobject]@{ Source = 'someone/model'; Dl30 = 10 }) | Should -Be 'Community, unvetted'
        Get-Trust ([pscustomobject]@{ Source = 'gh:a/b'; Dl30 = -1 }) | Should -Be 'Project page'
    }
    It 'reads speed limits' {
        Set-SpeedLimit '10' *>$null; $script:LimitMBps | Should -Be 10
        (Get-RateArg 'k') | Should -Be '10240k'
        Set-SpeedLimit 'off' *>$null; $script:LimitMBps | Should -Be 0
        Set-SpeedLimit 'fast' 3>$null; $script:LimitMBps | Should -Be 0
    }
    It 'reads start times and rolls them to the future' {
        $w = ConvertTo-StartTime '02:30'
        $w | Should -BeGreaterThan (Get-Date)
        $w.Minute | Should -Be 30
        (ConvertTo-StartTime '11:45pm').Hour | Should -Be 23
        ConvertTo-StartTime 'soon' | Should -BeNullOrEmpty
    }
    It 'filters the menu list to what fits' {
        $script:Hw = @{ name = 'T'; vramGB = 8.0; ramGB = 16.0 }
        $out = (Show-Models 'fit' 6>&1 | Out-String)
        $out | Should -Match 'fits GPU'
        $out | Should -Not -Match 'DeepSeek V4 Flash 0731 original'
    }
    It 'keeps the 500 GB models out of a small card' {
        $script:Hw = @{ name = 'T'; vramGB = 24.0; ramGB = 64.0 }
        $big = $Models | Where-Object { $_.Name -like 'Qwen3.5 397B-A17B original*' }
        Get-Fit $big | Should -Be 'big'
    }
}

Describe 'drives and free space' {
    It 'detector lists drives with free and total space' {
        $info = Get-HardwareInfo
        $info.Keys | Should -Contain 'disks'
        foreach ($d in $info.disks) { $d.name | Should -Not -BeNullOrEmpty; [double]$d.totalGB | Should -BeGreaterThan 0; [double]$d.freeGB | Should -BeLessOrEqual ([double]$d.totalGB) }
    }
    It 'flags a model bigger than the free space' {
        $script:Root = [IO.Path]::GetTempPath()
        $free = Get-FreeBytes $script:Root
        $free | Should -Not -BeNullOrEmpty
        Test-NoSpace ([pscustomobject]@{ GB = '5000000' }) | Should -BeTrue
        Test-NoSpace ([pscustomobject]@{ GB = '0.001' }) | Should -BeFalse
        Test-NoSpace ([pscustomobject]@{ GB = '-' }) | Should -BeFalse
        Get-FitText ([pscustomobject]@{ GB = '5000000' }) | Should -Match 'no disk'
    }
    It 'filters the menu list to what fits the disk' {
        $script:Root = [IO.Path]::GetTempPath()
        $out = (Show-Models 'space' 6>&1 | Out-String)
        $out | Should -Not -Match 'no disk'
    }
}

Describe 'colour rating' {
    BeforeAll {
        function M([string]$gb) { [pscustomobject]@{ GB = $gb; Source = 'x/y' } }
    }
    BeforeEach { Mock Get-FreeBytes { [long]1e13 }; $script:MostFreeAt = [DateTime]::MinValue;
        $script:Root = [IO.Path]::GetTempPath()
        $script:SavedHw = $script:Hw
        $script:Hw = @{ name = 'Test card'; vramGB = 24.0; ramGB = 64.0; source = 'typed' }
    }
    AfterEach { $script:Hw = $script:SavedHw }
    It 'is green when it fits the graphics card' {
        Get-Rating (M '8') | Should -Be 'green'
        Get-Rating (M '19') | Should -Be 'green'
    }
    It 'is yellow when a smaller part sits in computer memory' {
        Get-Rating (M '40') | Should -Be 'yellow'
        Get-FitText (M '40') | Should -Be 'needs RAM'
    }
    It 'is red when most of it would sit in computer memory' {
        Get-Rating (M '60') | Should -Be 'red'
        Get-FitText (M '60') | Should -Be 'mostly RAM'
        Get-FitText (M '60') -Long | Should -Match 'very slow'
    }
    It 'is red when it is too big for the graphics card and memory together' {
        Get-Rating (M '397') | Should -Be 'red'
        Get-FitText (M '397') | Should -Match '^too big'
    }
    It 'is red when there is no room on the drive, even if it fits the card' {
        Get-Rating (M '5000000') | Should -Be 'red'
        Get-RatingText (M '8') | Should -Not -Match 'free space'
        $tiny = M '19'
        Mock Get-FreeBytes { [long]1e9 }; $script:MostFreeAt = [DateTime]::MinValue
        Get-Rating $tiny | Should -Be 'red'
        Get-RatingText $tiny | Should -Match 'free space'
    }
    It 'does not rate programs, or anything before this PC has been read' {
        Get-Rating (M '-') | Should -Be ''
        $script:Hw = $null
        Get-Rating (M '8') | Should -Be ''
        $script:Hw = @{ name = 'x'; vramGB = 0.0; ramGB = 16.0 }
        Get-Rating (M '8') | Should -Be ''
        Get-RatingText (M '8') | Should -Be ''
    }
    It 'moves with the graphics card and the yellow limit' {
        $script:Hw.vramGB = 80.0
        Get-Rating (M '60') | Should -Be 'green'
        $script:Hw.vramGB = 8.0; $script:Hw.ramGB = 8.0
        Get-Rating (M '30') | Should -Be 'red'
    }
    It 'colours every row of the console list' {
        $rows = @($Models | Where-Object { $_.Kind -eq 'model' })
        $colours = @($rows | ForEach-Object { Get-Rating $_ } | Sort-Object -Unique)
        $colours | Should -Contain 'green'
        $colours | Should -Contain 'red'
        foreach ($c in $colours) { $c | Should -BeIn @('green', 'yellow', 'red') }
        $out = (Show-Models 'core' 6>&1 | Out-String)
        $out | Should -Match 'Colours for this PC'
    }
    It 'has a colour for every theme' {
        foreach ($t in $Themes.Values) { foreach ($k in 'Good', 'Warn', 'Bad') { $t.Keys | Should -Contain $k } }
    }
}

Describe 'choosing files from a model repository' {
    BeforeAll { function F([string]$Path, [double]$GB) { [pscustomobject]@{ path = $Path; size = [long]($GB * 1e9) } } }
    It 'takes all parts of one version, plus the picture reader' {
        $r = Select-ModelFiles @((F 'm-Q4_K_M-00001-of-00002.gguf' 10), (F 'm-Q4_K_M-00002-of-00002.gguf' 9), (F 'm-Q8_0.gguf' 30), (F 'mmproj-F16.gguf' 1))
        $r.Files | Should -Be 'm-Q4_K_M-0*-of-*.gguf;mmproj-F16.gguf'
        $r.Size | Should -Be 20e9
    }
    It 'never takes a helper file for the model' {
        (Select-ModelFiles @((F 'mtp-m-Q4_0.gguf' 2), (F 'm-IQ3_S.gguf' 12))).Files | Should -Be 'm-IQ3_S.gguf'
        Select-ModelFiles @((F 'mtp-m-Q4_0.gguf' 2)) | Should -BeNullOrEmpty
    }
    It 'refuses a version with a missing part, unless a shared table is in the repository' {
        Select-ModelFiles @((F 'm-Q4_K_S-00001-of-00002.gguf' 20)) | Should -BeNullOrEmpty
        (Select-ModelFiles @((F 'm-Q4_K_S-00001-of-00002.gguf' 20), (F 'ngram/m-ngram-Q8_0.gguf' 21))).Files | Should -Be 'm-Q4_K_S-0*-of-*.gguf;ngram/m-ngram-Q8_0.gguf'
    }
}

Describe 'choosing program files' {
    BeforeAll { function A([string[]]$Names) { $Names | ForEach-Object { [pscustomobject]@{ name = $_ } } } }
    It 'prefers the 64-bit Windows installer' {
        Select-WindowsFile (A @('App-arm64-setup.exe', 'App-x64.zip', 'App-x64-setup.exe', 'App.dmg', 'App-x64-setup.exe.sig')) | Should -Be 'App-x64-setup.exe'
    }
    It 'returns nothing without a Windows file' { Select-WindowsFile (A @('App.dmg', 'nightly-tag.txt')) | Should -BeNullOrEmpty }
}

Describe 'proxy' {
    AfterEach { $null = Set-Proxy '' }
    It 'accepts <_>' -ForEach 'http://1.2.3.4:8080', '1.2.3.4:8080', 'socks5://me:pw@host.example:1080' { Set-Proxy $_ | Should -BeTrue }
    It 'refuses <_>' -ForEach 'ftp://a:1', 'http://host', 'http://a b:80', "http://a:80`nheader=x", 'http://a:99999', 'http://a"b:80' { Set-Proxy $_ | Should -BeFalse }
    It 'gives curl the proxy on standard input, with names looked up by the proxy' {
        Mock Invoke-Watched { $script:Seen = @{ Args = $Arguments; Stdin = $InputLines }; [pscustomobject]@{ Code = 0; Paused = $false; Tail = @() } }
        $null = Set-Proxy 'socks5://me:secret@host.example:1080'
        $null = Invoke-Curl (New-File 'a.bin' 3) (Join-Path $TestDrive 'p.partial') 0 3 '[1/1]'
        $script:Seen.Stdin -join ' ' | Should -Match 'proxy = "socks5h://me:secret@host.example:1080"'
        $script:Seen.Args -join ' ' | Should -Not -Match 'secret'
    }
    It 'does not let aria2 go around a SOCKS proxy' {
        Mock Invoke-Watched { throw 'must not run' }
        $null = Set-Proxy 'socks5://host.example:1080'
        (Invoke-Aria (New-File 'a.bin' 3) (Join-Path $TestDrive 'q.partial') 0 3 '[1/1]' 'aria2c').Fatal | Should -Match 'SOCKS'
    }
    It 'waits when a password is missing' {
        $null = Set-Proxy 'http://host.example:80'; $script:ProxyLogin = $true
        Test-ProxyReady | Should -BeFalse
    }
}

Describe 'community score' {
    BeforeAll { function M([long]$Likes, [long]$All) { [pscustomobject]@{ Likes = $Likes; DlAll = $All; Source = 'a/b' } } }
    It 'stays between 0 and 100 and rises with likes' {
        Get-Score (M 0 0) | Should -Be 0
        Get-Score (M 1000000 9000000000) | Should -Be 100
        Get-Score (M 1000 100000) | Should -BeGreaterThan (Get-Score (M 10 100000))
    }
    It 'is unknown without likes' { Get-Score (M -1 5) | Should -BeNullOrEmpty }
}

Describe 'queue' {
    BeforeEach {
        $script:Items.Clear(); $script:Slots = @{}; $script:Going = $false; $script:Shared = New-Shared
        $QueuePath = Join-Path $TestDrive 'queue.json'
        Mock Set-Reopen { }
        $names = @($Models[0..2].Name)
        $null = Add-Downloads $names
    }
    It 'keeps the order and ignores doubles' { $null = Add-Downloads $names; $script:Items.Name | Should -Be $names }
    It 'moves an item to the front' { Invoke-QueueAction 'top' $names[2]; $script:Items[0].Name | Should -Be $names[2] }
    It 'pauses one item and leaves the others' { Invoke-QueueAction 'pause' $names[0]; $script:Items.State | Should -Be @('paused', 'waiting', 'waiting') }
    It 'removes an item' { Invoke-QueueAction 'remove' $names[1]; $script:Items.Name | Should -Be @($names[0], $names[2]) }
}

Describe 'order of the queue and groups' {
    BeforeEach {
        $script:Items.Clear(); $script:Slots = @{}; $script:Going = $false; $script:Shared = New-Shared; $script:Packing = $null; $QueuePath = Join-Path $TestDrive 'queue2.json'; Mock Set-Reopen { }; Mock Save-Queue { }
        foreach ($n in 'A', 'B', 'C', 'D', 'E', 'F') { $script:Items.Add([pscustomobject]@{ Name = $n; No = 1; GB = '1'; State = 'waiting'; Tries = 0; Drop = $false; Dest = ''; Model = $null }) }
        $run = { foreach ($n in $args) { $script:Slots[$n] = @{ Shared = New-Shared }; (Get-QueueItem $n).State = 'active' } }
        $order = { @($script:Items | Where-Object { -not $script:Slots.ContainsKey($_.Name) } | ForEach-Object Name) -join '' }
    }
    AfterEach { $script:Slots = @{}; $script:Items.Clear() }
    It 'moves to the front wherever the running ones stand' {
        & $run A D E; Invoke-QueueAction 'top' 'C'; & $order | Should -Be 'CBF'; Invoke-QueueAction 'top' 'F'; & $order | Should -Be 'FCB'
        (Get-QueueItem 'B').State = 'paused'; Invoke-QueueAction 'play' 'B'; & $order | Should -Be 'BFC'
        $script:Items.Count | Should -Be 6; $script:Slots.D.Shared.Pause | Should -BeFalse
    }
    It 'drops a group before another one or at the end, in its own order' {
        & $run E; Move-QueueItem @('D', 'B') 'A' | Should -Be 2; & $order | Should -Be 'BDACF'
        Move-QueueItem @('B', 'A') '' | Should -Be 2; & $order | Should -Be 'DCFBA'
        Move-QueueItem @('E') '' | Should -Be 0; Move-QueueItem @('A') 'E' | Should -Be 1; & $order | Should -Be 'ADCFB'
        { Move-QueueItem @('A') 'gone' } | Should -Throw; $script:Items.Count | Should -Be 6
    }
    It 'moves one place up or down and to the end, each keeping its distance' {
        & $run E; Invoke-QueueGroup 'up' @('C', 'F') | Should -Be '2 moved.'; & $order | Should -Be 'ACBFD'
        Invoke-QueueGroup 'up' @('A', 'C') | Should -BeLike '*further up.'; & $order | Should -Be 'ACBFD'
        $null = Invoke-QueueGroup 'down' @('A', 'C'); & $order | Should -Be 'BACFD'; $null = Invoke-QueueGroup 'down' @('F', 'D', 'B'); & $order | Should -Be 'ABCFD'
        $null = Invoke-QueueGroup 'end' @('A', 'C'); & $order | Should -Be 'BFDAC'; $null = Invoke-QueueGroup 'down' @('E'); & $order | Should -Be 'BFDAC'; $script:Items.Count | Should -Be 6
        Invoke-WebAction ([pscustomobject]@{ op = 'group'; value = 'up'; names = @('C') }) | Should -Be '1 moved.'; & $order | Should -Be 'BFDCA'
    }
    It 'pauses, continues and removes a group, and saves once' {
        & $run A; Invoke-QueueGroup 'pause' @('A', 'C', 'E', 'gone') | Should -Be '3 paused.'; Should -Invoke Save-Queue -Times 1 -Exactly
        $script:Slots.A.Shared.Pause | Should -BeTrue; (Get-QueueItem 'C').State | Should -Be 'paused'; (Get-QueueItem 'B').State | Should -Be 'waiting'
        $null = Invoke-QueueGroup 'play' @('C', 'E'); (Get-QueueItem 'E').State | Should -Be 'waiting'; & $order | Should -Be 'BCDEF'; $script:Going | Should -BeTrue
        Invoke-QueueGroup 'remove' @('B', 'F') | Should -BeLike '2 removed*'; & $order | Should -Be 'CDE'
        { Invoke-QueueGroup 'format' @('C') } | Should -Throw; { Invoke-QueueGroup 'pause' @('gone') } | Should -Throw
        Invoke-WebAction ([pscustomobject]@{ op = 'group'; value = 'move'; names = @('E'); before = 'C' }) | Should -Be '1 moved.'; & $order | Should -Be 'ECD'
    }
    It 'finds the place under the pointer' { Get-DropPlace @('A', 'B') @(10, 30) 5 | Should -Be 'A'; Get-DropPlace @('A', 'B') @(10, 30) 20 | Should -Be 'B'; Get-DropPlace @('A', 'B') @(10, 30) 99 | Should -Be '' }
}

Describe 'checksums' {
    BeforeEach {
        $script:Root = Join-Path $TestDrive 'sums'; $null = New-Item -ItemType Directory -Force $script:Root
        $script:File = Join-Path $script:Root 'hello.txt'; [IO.File]::WriteAllText($script:File, 'hello')
        $script:CheckRows = [System.Collections.Generic.List[object]]::new(); $script:CheckNote = ''
        Mock Write-Status { }; Mock Test-Pause { $false }
    }
    It 'recognises <Text> as <Type>' -TestCases @(
        @{ Text = 'MD5: 5D41402ABC4B2A76B9719D911017C592'; Type = 'MD5' }, @{ Text = ('a' * 40); Type = 'SHA1' }, @{ Text = 'sha256:' + ('b' * 64); Type = 'SHA256' }, @{ Text = ('c' * 128) + '  file.iso'; Type = 'SHA512' }
    ) { (Read-Expected $Text).Type | Should -Be $Type }
    It 'refuses text that is not a checksum' { Read-Expected 'hello' | Should -BeNullOrEmpty; Read-Expected ('a' * 33) | Should -BeNullOrEmpty }
    It 'finds a match for <Type>' -TestCases @(
        @{ Type = 'MD5'; Sum = '5d41402abc4b2a76b9719d911017c592' }, @{ Type = 'SHA1'; Sum = 'aaf4c61ddcc5e8a2dabede0f3b482cd9aea9434d' }, @{ Type = 'GIT'; Sum = 'b6fc4c620b67d95f953a5c1c1230aaab5db5a1b0' }
        @{ Type = 'SHA256'; Sum = '2cf24dba5fb0a30e26e83b2ac5b9e29e1b161e5c1fa7425e73043362938b9824' }
    ) { Test-AnyFile $script:File $Sum $Type 'example.com' 6>$null; $script:CheckRows[0].state | Should -Be 'match'; $script:CheckRows[0].yours | Should -Be $Sum }
    It 'says no match for a wrong checksum' { Test-AnyFile $script:File ('0' * 32) 'MD5' 'example.com' 3>$null 6>$null; $script:CheckRows[0].state | Should -Be 'bad' }
    It 'does not pass a file without a checksum' { Test-AnyFile $script:File '' '' '' 6>$null; $script:CheckRows[0].state | Should -Be 'none' }
}

Describe 'PC detector' -Skip:$IsWindows {
    BeforeEach { $script:MostFreeAt = [DateTime]::MinValue;
        $script:SavedHw = $script:Hw; $script:SavedOS = $env:OS; $script:SavedPath = $env:PATH
        $env:OS = 'Windows_NT'; $env:SystemRoot = '/none'; $env:ProgramFiles = '/none'
        $script:Cards = @([pscustomobject]@{ Name = 'NVIDIA GeForce RTX 4090'; DriverVersion = '32.0.15.9000' }); $script:Smi = @('NVIDIA GeForce RTX 4090, 24564, 22900, 590.12, 4, 16')
        $script:Ram = @(1, 2 | ForEach-Object { [pscustomobject]@{ Capacity = 32GB; SMBIOSMemoryType = 34; ConfiguredClockSpeed = 6000; Manufacturer = 'Test' } })
        function global:Get-CimInstance {
            param($ClassName, $Filter, $ErrorAction)
            switch ($ClassName) {
                'Win32_VideoController' { $script:Cards }
                'Win32_Processor' { [pscustomobject]@{ Name = 'Test(R) Core(TM) i9-1  CPU @ 3.00GHz'; NumberOfCores = 16; NumberOfLogicalProcessors = 32; MaxClockSpeed = 3000; L3CacheSize = 36864 } }
                'Win32_PnPEntity' { }
                'Win32_PhysicalMemory' { $script:Ram }
                'Win32_PhysicalMemoryArray' { [pscustomobject]@{ MemoryDevices = 4 } }
                'Win32_OperatingSystem' { [pscustomobject]@{ FreePhysicalMemory = 40MB } }
                'Win32_ComputerSystem' { [pscustomobject]@{ TotalPhysicalMemory = 32GB * $script:Ram.Count } }
                'Win32_LogicalDisk' { [pscustomobject]@{ DeviceID = 'C:'; Size = 2000GB; FreeSpace = 500GB } }
            }
        }
        function Set-Smi { $f = Join-Path $TestDrive 'nvidia-smi'; [IO.File]::WriteAllText($f, "#!/bin/sh`ncat <<X`n$($script:Smi -join "`n")`nX`n"); chmod +x $f; $env:PATH = "$TestDrive$([IO.Path]::PathSeparator)$script:SavedPath" }
    }
    AfterEach { $env:OS = $script:SavedOS; $env:PATH = $script:SavedPath; $script:Hw = $script:SavedHw; Remove-Item function:global:Get-CimInstance -ErrorAction SilentlyContinue }
    It 'reads card, processor, memory and drives' {
        Set-Smi; $script:Hw = ConvertTo-Hardware (Get-HardwareInfo); $t = (Get-PcReport | ForEach-Object lines) -join "`n"
        $script:Hw.vramGB | Should -Be 24; $script:Hw.cpuOnly | Should -BeFalse; @($script:Hw.gpus).Count | Should -Be 1
        $t | Should -Match 'RTX 4090'; $t | Should -Match 'Driver 590\.12, PCI Express 4 x16'; $t | Should -Match 'Test Core i9-1\n16 cores, 32 threads, 3\.0 GHz base, 36 MB L3'
        $t | Should -Match '64 GB DDR5, 6000 MT/s'; $t | Should -Match 'Modules: 2 x 32 GB, 2 of 4 slots used'; $t | Should -Match '40 GB free when read'; $t | Should -Match 'C:  500 GB free of'
    }
    It 'leaves out display adapters that are no graphics card' {
        $script:Cards = @($script:Cards[0], [pscustomobject]@{ Name = 'DisplayLink USB Device'; DriverVersion = '1' }); Set-Smi; @((Get-HardwareInfo).gpus).Count | Should -Be 1
    }
    It 'counts two equal cards as two' {
        $script:Smi = @($script:Smi[0], $script:Smi[0]); $script:Cards = @($script:Cards[0], $script:Cards[0]); Set-Smi; $script:Hw = ConvertTo-Hardware (Get-HardwareInfo)
        @($script:Hw.gpus).Count | Should -Be 2; $script:Hw.vramGB | Should -Be 24; ((Get-PcReport | ForEach-Object lines) -join "`n") | Should -Match '2 cards with 48 GB together'
    }
    It 'copes with a driver that does not know a value' { $script:Smi = @('NVIDIA GeForce RTX 3060, 12288, [N/A], 550.1, [N/A], [N/A]'); Set-Smi; $i = Get-HardwareInfo; $i.best.vramGB | Should -Be 12; $i.best.pcie | Should -BeNullOrEmpty }
    It 'rates for the processor when there is no graphics card' {
        $script:Cards = @(); $script:Ram = @($script:Ram[0]); $script:Hw = ConvertTo-Hardware (Get-HardwareInfo)
        $script:Hw.cpuOnly | Should -BeTrue; Mock Get-FreeBytes { [long]1e13 }
        Get-Rating ([pscustomobject]@{ GB = '5' }) | Should -Be 'yellow'; Get-Rating ([pscustomobject]@{ GB = '60' }) | Should -Be 'red'; Get-Fit ([pscustomobject]@{ GB = '5' }) | Should -Be 'ram'
        ((Get-PcReport | ForEach-Object lines) -join "`n") | Should -Match 'only one memory module'
    }
    It 'does not take graphics built into the processor for a graphics card' {
        $r = ConvertTo-Hardware @{ best = @{ name = 'AMD Radeon(TM) Graphics'; vramGB = 4; vendor = 'AMD'; source = 'registry' }; cpu = @{ name = 'AMD Ryzen 5 5600GT with Radeon Graphics' }; ramGB = 32 }
        $r.cpuOnly | Should -BeTrue
        (ConvertTo-Hardware @{ best = @{ name = 'AMD Radeon RX 7900 XTX'; vramGB = 24; vendor = 'AMD' }; cpu = @{ name = 'x' }; ramGB = 32 }).cpuOnly | Should -BeFalse
    }
    It 'keeps what it read after saving, loading and typing the memory by hand' {
        Set-Smi; $script:Hw = ConvertTo-Hardware (Get-HardwareInfo); $HwPath = Join-Path $TestDrive 'hw.json'; Save-Hardware; Read-Hardware; $script:Hw.cpu.cores | Should -Be 16; $script:Hw.ram.type | Should -Be 'DDR5'
        Set-HardwareByHand '16 32' | Should -BeTrue; $script:Hw.vramGB | Should -Be 16; $script:Hw.cpu.cores | Should -Be 16; Test-HwStale | Should -BeFalse
    }
}

Describe 'live meters' {
    AfterEach { $script:Meter = $null }
    It 'shows only what is known' {
        $script:Meter = @{ at = [DateTime]::UtcNow; cpu = 12; ramUsed = 8.0; ramTotal = 32.0; gpu = $null; vramUsed = $null; vramTotal = 0 }
        (Get-MeterView).id | Should -Be @('cpu', 'ram'); (Get-MeterView)[1].percent | Should -Be 25
        $script:Meter.gpu = 91; $script:Meter.temp = 70; $script:Meter.vramUsed = 6.0; $script:Meter.vramTotal = 24.0
        (Get-MeterView).id | Should -Be @('gpu', 'vram', 'cpu', 'ram'); (Get-MeterView)[0].text | Should -Match '^91%, 70 .C$'
    }
    It 'hides values that are too old' { $script:Meter = @{ at = [DateTime]::UtcNow.AddMinutes(-1); cpu = 12; ramTotal = 0 }; Get-MeterView | Should -BeNullOrEmpty }
}

Describe 'what the test on the real PC showed' {
    AfterEach { $script:Hw = $null }
    It 'counts the built-in memory, not what Windows leaves over' {
        $script:Hw = @{ ramGB = 15.4; ram = @{ sizes = @(8, 8) }; source = 'registry' }; Get-RamSize | Should -Be 16
        $script:Hw.source = 'typed'; Get-RamSize | Should -Be 15.4
        $script:Hw = @{ ramGB = 31.9 }; Get-RamSize | Should -Be 31.9
    }
}

Describe 'refreshing the list' {
    BeforeEach {
        $script:SavedModels = $script:Models; $FoundPath = Join-Path $TestDrive 'found.json'; $RefreshPath = Join-Path $TestDrive 'refresh.json'; $RefreshLock = Join-Path $TestDrive 'refresh.lock'; $TrendPath = Join-Path $TestDrive 'trend.json'
        foreach ($f in $FoundPath, $RefreshPath) { if (Test-Path $f) { Remove-Item $f } }
        Mock Write-Status { }; Mock Test-Pause { $false }; Mock Reset-Pause { }
        $script:Rules = $FindRules; $FindRules = @(@{ Cat = 'Robotics'; Ask = 'pipeline_tag=robotics'; Dl = 100; Likes = 10; Use = 'Robot control' })
        $hit = { param($Id, $Dl = 500, $Likes = 50, $Tags = @()) [pscustomobject]@{ id = $Id; downloads = $Dl; downloadsAllTime = 900; likes = $Likes; createdAt = '2026-12-01'; tags = $Tags; pipeline_tag = 'robotics'; gated = $false } }
        $script:Hits = @((& $hit 'a/good'), (& $hit 'a/unknown' 5), (& $hit 'a/unloved' 500 1), (& $hit 'a/addon' 500 50 @('base_model:adapter:x')), (& $hit 'a/copy' 500 50 @('base_model:quantized:x')), (& $hit 'a/nsfw-thing'), (& $hit $Models[0].Source))
        Mock Invoke-RestMethod { if ($Uri -match 'blobs') { [pscustomobject]@{ siblings = @([pscustomobject]@{ rfilename = 'model.safetensors'; size = 2e9 }); cardData = [pscustomobject]@{ license = 'mit' } } } else { $script:Hits } }
    }
    AfterEach { $script:Models = $script:SavedModels; foreach ($n in @($ByNo.Keys | Where-Object { $_ -ge 20000 })) { $ByNo.Remove($n) } }
    It 'adds only models that are popular, whole and new' {
        Find-NewModels 6>$null
        $f = @($script:Models | Where-Object { $_.No -ge 20000 }); $f.Source | Should -Be 'a/good'; $f[0].Category | Should -Be 'Robotics'; $f[0].GB | Should -Be '2.0'; $ByNo[20001].Name | Should -Be 'good'
    }
    It 'adds nothing twice and keeps the numbers' { Find-NewModels 6>$null; Find-NewModels 6>$null; @($script:Models | Where-Object { $_.No -ge 20000 }).No | Should -Be 20001 }
    It 'refuses a damaged entry' { Write-Safely $FoundPath '{"models":[{"No":20001,"Name":"x","GB":"1.0","Source":"a/b","Files":"../x","Category":"Robotics"},{"No":7,"Name":"y","GB":"1.0","Source":"a/c","Files":"","Category":"Robotics"}]}'; Import-Found; @($script:Models | Where-Object { $_.No -ge 20000 }).Count | Should -Be 0 }
    It 'knows when it is time' {
        $script:RefreshHours = 12; Mock Test-ProxyReady { $true }; Test-RefreshDue | Should -BeTrue
        Write-Safely $RefreshPath (@{ at = [DateTime]::UtcNow.AddHours(-5).ToString('o'); added = 1 } | ConvertTo-Json); Test-RefreshDue | Should -BeFalse
        Write-Safely $RefreshPath (@{ at = [DateTime]::UtcNow.AddHours(-12).ToString('o'); added = 1 } | ConvertTo-Json); Test-RefreshDue | Should -BeTrue
        $script:RefreshHours = 0; Test-RefreshDue | Should -BeFalse; $script:RefreshHours = 12
    }
    It 'reads the time of the last refresh right in every time zone' {
        $at = [DateTime]::UtcNow.AddHours(-3); Write-Safely $RefreshPath (@{ at = $at.ToString('o'); added = 0 } | ConvertTo-Json)
        [math]::Abs(((Get-LastRefresh) - $at).TotalSeconds) | Should -BeLessThan 1
    }
    It 'does not run twice at the same time' {
        $lock = [IO.FileStream]::new($RefreshLock, 'OpenOrCreate', 'ReadWrite', 'None'); Mock Find-NewModels { throw 'should not run' }
        try { Update-Everything 6>$null } finally { $lock.Dispose() }; Should -Invoke Find-NewModels -Times 0
    }
    It 'lists adult language models, but no adult picture makers and never minors or fakes' {
        Test-Listed ([pscustomobject]@{ id = 'a/story-nsfw-12b'; tags = @(); pipeline_tag = 'text-generation' }) | Should -BeTrue
        Test-Listed ([pscustomobject]@{ id = 'a/nsfw-image'; tags = @(); pipeline_tag = 'text-to-image' }) | Should -BeFalse
        foreach ($id in 'a/undress-it', 'a/loli-12b', 'a/deepfake-x') { Test-Listed ([pscustomobject]@{ id = $id; tags = @(); pipeline_tag = 'text-generation' }) | Should -BeFalse }
    }
}

Describe 'comparing with the sources' {
    BeforeEach {
        $script:SavedModels = $script:Models; $WatchPath = Join-Path $TestDrive 'watch.json'; $script:Root = Join-Path $TestDrive 'dl'; $null = New-Item -ItemType Directory $script:Root -Force
        Get-ChildItem $script:Root | Remove-Item -Recurse; if (Test-Path $WatchPath) { Remove-Item $WatchPath }
        $Models = $script:Models = @(foreach ($n in 1..60) { [pscustomobject]@{ No = $n; Name = "m$n"; Source = "o/m$n"; Files = ''; Warn = ''; Use = 'x'; License = 'mit'; Released = '' } })
        Mock Write-Status { }; Mock Test-Pause { $false }; Mock Get-DeadLinks { }; Mock Write-Warning { }
        $script:A = 'a' * 40; $script:B = 'b' * 40; $script:Code = 404; $script:Now = @{ 'w.safetensors' = 'new' }
        $script:RepoFacts = @{}; foreach ($m in $script:Models) { $script:RepoFacts[$m.Source] = @{ Sha = $script:A; Gated = $false; Disabled = $false; Moved = '' } }; $script:RepoMissing = @()
        Mock Get-HfAnswer { @{ Code = $script:Code } }
        Mock Get-FileSums { if ($Rev -eq $script:A) { @{ 'w.safetensors' = 'old' } } else { $script:Now } }
        Update-Watch 6>$null
    }
    AfterEach { $script:Models = $script:SavedModels; $script:Watch = @{} }
    It 'notes nothing the first time' { $script:Watch.Count | Should -Be 0 }
    It 'notes a deleted repository, and forgets it when it is back' {
        $script:RepoFacts.Remove('o/m1'); $script:RepoMissing = @('o/m1'); Update-Watch 6>$null; $script:Watch['o/m1'].state | Should -Be 'gone'
        $script:RepoMissing = @(); $script:RepoFacts['o/m1'] = @{ Sha = $script:A; Gated = $false; Disabled = $false; Moved = '' }; Update-Watch 6>$null; $script:Watch.Count | Should -Be 0
    }
    It 'does not believe it when the second question is answered' { $script:Code = 200; $script:RepoMissing = @('o/m1'); Update-Watch 6>$null; $script:Watch.Count | Should -Be 0 }
    It 'does not believe that half the list is gone' { $script:RepoMissing = @(1..30 | ForEach-Object { "o/m$_" }); Update-Watch 6>$null; $script:Watch.Count | Should -Be 0 }
    It 'notes a new sign-in, not an old one' {
        $script:RepoFacts['o/m2'].Gated = $true; Update-Watch 6>$null; $script:Watch['o/m2'].state | Should -Be 'locked'; Update-Watch 6>$null; $script:Watch['o/m2'].state | Should -Be 'locked'
    }
    It 'notes replaced files, but not a new page text' {
        $script:RepoFacts['o/m3'].Sha = $script:B; Update-Watch 6>$null; $script:Watch['o/m3'].state | Should -Be 'changed'; Update-Watch 6>$null; $script:Watch['o/m3'].state | Should -Be 'changed'
        $script:Now = @{ 'w.safetensors' = 'old'; 'extra.bin' = 'x' }; $script:RepoFacts['o/m4'].Sha = $script:B; Update-Watch 6>$null; $script:Watch['o/m4'] | Should -BeNullOrEmpty
    }
    It 'notes a new address' { $script:RepoFacts['o/m5'].Moved = 'p/m5'; Update-Watch 6>$null; $script:Watch['o/m5'].state | Should -Be 'moved' }
}

Describe 'the papers of a download' {
    BeforeEach {
        $script:Root = Join-Path $TestDrive 'ab'; $folder = Join-Path $script:Root 'thing'; if (Test-Path $folder) { Remove-Item $folder -Recurse }; $null = New-Item -ItemType Directory $folder -Force
        [IO.File]::WriteAllText((Join-Path $folder 'a.txt'), 'hello'); Mock Write-Status { }; Mock Test-Pause { $false }
        $script:M1 = [pscustomobject]@{ No = 1; Name = 'thing'; Use = 'Test'; License = 'mit'; Source = 'o/thing'; Released = '' }
        $man = [pscustomobject]@{ name = 'thing'; source = 'o/thing'; status = 'complete'; updated = ''; rev = 'c' * 40; files = @([pscustomobject]@{ path = 'a.txt'; size = 5; sha256 = ''; url = 'https://x/a.txt'; done = $true }) }; Save-Manifest $folder $man
        $script:Up = $true
        Mock Invoke-Hf { if (-not $script:Up) { throw 'gone' }; [pscustomobject]@{ Content = '{"author":"o","createdAt":"2024-05-06T00:00:00Z","cardData":{"license":"mit"},"siblings":[{"rfilename":"a.txt"}]}' } }
        Mock Get-PageText { if (-not $script:Up) { '' } elseif ($Url -match 'spdx') { 'MIT License text' } else { '# The page' } }
    }
    It 'saves page, licence, version and sums' {
        Save-About $script:M1 $folder | Should -BeTrue; $p = Join-Path $folder '_about'
        Get-Content (Join-Path $p 'DESCRIPTION.md') | Should -Be '# The page'; Get-Content (Join-Path $p 'LICENSE.txt') | Should -Be 'MIT License text'
        Get-Content (Join-Path $p 'SHA256SUMS.txt') | Should -Be '2cf24dba5fb0a30e26e83b2ac5b9e29e1b161e5c1fa7425e73043362938b9824  a.txt'
        $about = Get-Content (Join-Path $p 'ABOUT.txt') -Raw; $about | Should -Match ('c' * 40); $about | Should -Match '2024-05-06'
    }
    It 'keeps the saved page when the source is gone' { $null = Save-About $script:M1 $folder; $script:Up = $false; Save-About $script:M1 $folder | Should -BeTrue; Get-Content (Join-Path $folder '_about/DESCRIPTION.md') | Should -Be '# The page' }
    It 'does nothing for an unfinished download' { $man = Read-Manifest $folder; $man.status = 'paused'; Save-Manifest $folder $man; Save-About $script:M1 $folder | Should -BeFalse }
}

Describe 'the wider search' {
    It 'keeps adult picture, video and voice makers out, marked by name or by tag' {
        foreach ($tag in 'not-for-all-audiences', 'nsfw') { foreach ($kind in 'text-to-image', 'image-to-video', 'text-to-speech') { Test-Listed ([pscustomobject]@{ id = 'a/plain'; tags = @($tag); pipeline_tag = $kind }) | Should -BeFalse } }
    }
}

Describe 'archive tools: settings' {
    BeforeEach { $script:Opt = @{}; $script:Scenario = '' }
    AfterEach { $script:Opt = @{}; $script:Scenario = '' }
    It 'takes only values that are offered' {
        Set-Opt 'planStyle' 'risk' | Should -BeTrue; Get-Opt 'planStyle' | Should -Be 'risk'; Set-Opt 'planStyle' 'rm -rf' | Should -BeFalse; Get-Opt 'planStyle' | Should -Be 'risk'
        Set-Opt 'planSize' '1e99' | Should -BeFalse; Set-Opt 'nothing' '1' | Should -BeFalse; Set-Opt 'planEach' 'False' | Should -BeTrue; Get-Opt 'planEach' | Should -BeFalse
    }
    It 'has only valid values in every ready-made setup, and standard values that are offered' {
        foreach ($s in $Scenarios) { foreach ($k in $s.set.Keys) { Set-Opt $k $s.set[$k] | Should -BeTrue -Because "$($s.id) $k" } }
        foreach ($o in $OptionOf.Values) { if ($o.t -eq 'choice') { $o.of.Contains("$($o.def)") | Should -BeTrue -Because $o.k } }
    }
    It 'starts with everything off that acts by itself' { Get-Opt 'autoMode' | Should -Be 'off'; Get-Opt 'copyWhat' | Should -Be 'off'; Get-Opt 'healthDays' | Should -Be '0'; Get-Opt 'alertBy' | Should -Be 'off'; Get-Opt 'protectNew' | Should -Be 'off' }
    It 'keeps the alerts when a setup is chosen' { $null = Set-Opt 'alertBy' 'ntfy'; $null = Set-Opt 'autoMode' 'go'; Use-Scenario 'hand' | Should -BeTrue; Get-Opt 'alertBy' | Should -Be 'ntfy'; Get-Opt 'autoMode' | Should -Be 'off' }
    It 'knows the quiet hours' { $null = Set-Opt 'alertQuiet' '22-7'; Test-Quiet ([datetime]'2026-01-01 23:00') | Should -BeTrue; Test-Quiet ([datetime]'2026-01-01 06:59') | Should -BeTrue; Test-Quiet ([datetime]'2026-01-01 07:00') | Should -BeFalse }
    It 'hides names in alerts when asked' { $null = Set-Opt 'alertNames' 'count'; Get-AlertText @(@{ What = 'finished'; Names = @('secret thing', 'b') }) | Should -Be '2 finished' }
}

Describe 'archive tools: planner' {
    BeforeEach { $script:Opt = @{}; $script:HaveInfo = @{}; $script:Away = @{}; $script:Root = "$TestDrive"; Mock Get-FreeBytes { [long]5e12 } }
    AfterEach { $script:Opt = @{}; $script:Plan = $null }
    It 'never goes over the size, the item limit or the kind' {
        foreach ($s in $Scenarios) {
            $null = Use-Scenario $s.id; $null = Set-Opt 'planSize' 300; New-ArchivePlan
            $script:Plan.gb | Should -BeLessOrEqual 300; $script:Plan.rows.Count | Should -BeGreaterThan 5; @($script:Plan.rows.no | Select-Object -Unique).Count | Should -Be $script:Plan.rows.Count
            $picked = @($script:Plan.rows | ForEach-Object { $ByNo[[int]$_.no] })
            if ((Get-Opt 'planKinds') -eq 'models') { @($picked | Where-Object Kind -ne 'model') | Should -HaveCount 0 -Because $s.id }
            if (Get-Opt 'planMax') { @($picked | Where-Object { $_.GB -ne '-' -and [double]$_.GB -gt (Get-Opt 'planMax') }) | Should -HaveCount 0 }
            if ((Get-Opt 'planVersion') -eq 'onlygguf') { @($picked | Where-Object { $_.Kind -eq 'model' -and -not (Test-Gguf $_) }) | Should -HaveCount 0 }
        }
    }
    It 'leaves out what is here, on an unplugged drive, uncensored or gated when asked' {
        $null = Set-Opt 'planSize' 500; $null = Set-Opt 'planUnc' 'no'; New-ArchivePlan; $a, $b = $script:Plan.rows[0, 1].name
        @($script:Plan.rows | Where-Object { $ByNo[[int]$_.no].Unc }) | Should -HaveCount 0; @($script:Plan.rows | Where-Object { $ByNo[[int]$_.no].Warn -eq 'gated' }) | Should -HaveCount 0
        $script:HaveInfo = @{ $a = 1 }; $script:Away = @{ $b = 'x' }; New-ArchivePlan; $script:Plan.rows.name | Should -Not -Contain $a; $script:Plan.rows.name | Should -Not -Contain $b
    }
}

Describe 'archive tools: files' {
    BeforeEach {
        $script:Opt = @{ placeKeep = 0 }; $script:Places = @(); $script:Damaged.Clear(); $script:FetchAgain.Clear(); $script:Catalog = @{}
        $base = Join-Path $TestDrive ([guid]::NewGuid().ToString('N')); $script:Root = Join-Path $base 'main'; $HealthPath = Join-Path $base 'h.json'; $CatalogPath = Join-Path $base 'c.json'
        $folder = Join-Path $script:Root 'thing'; $null = New-Item -ItemType Directory $folder -Force
        [IO.File]::WriteAllText((Join-Path $folder 'a.txt'), 'hello')
        Save-Manifest $folder ([pscustomobject]@{ name = 'thing'; source = 'o/t'; status = 'complete'; updated = ''; engine = 'curl'; downloaded = 5; rev = ''; files = @([pscustomobject]@{ path = 'a.txt'; size = 5; sha256 = '2cf24dba5fb0a30e26e83b2ac5b9e29e1b161e5c1fa7425e73043362938b9824'; url = 'https://x/a'; done = $true }) })
        Mock Save-Config { }; Mock Write-Status { }; Mock Test-Pause { $false }; Mock Write-Host { }; Mock Write-Warning { }; Mock Get-FreeBytes { [long]1e12 }
        $script:T = [pscustomobject]@{ No = 1; Name = 'thing'; GB = '0.1' }; $script:F = Join-Path $folder 'a.txt'
    }
    AfterEach { $script:Opt = @{}; $script:Places = @() }
    It 'copies, notices damage and mends it from the copy' {
        $null = Add-Place (Join-Path $base 'copy') 'copy'; Copy-Download $script:T | Should -BeTrue; $c = Join-Path $base 'copy/thing/a.txt'; [IO.File]::ReadAllText($c) | Should -Be 'hello'
        [IO.File]::WriteAllText($script:F, 'jello'); Test-Health @('thing'); [IO.File]::ReadAllText($script:F) | Should -Be 'hello'; $script:Damaged[0] | Should -Match 'other copy'
        [IO.File]::WriteAllText($c, 'jello'); $script:Damaged.Clear(); Test-Health @('thing'); [IO.File]::ReadAllText($c) | Should -Be 'hello'
    }
    It 'lists what is still to do, one job at a time' { $null = Add-Place (Join-Path $base 'copy') 'copy'; $script:Opt.copyWhat = 'all'; $script:Slots = @{}; Update-HaveInfo; $u = @(Get-Upkeep); $u.Count | Should -Be 1; $u[0].Do | Should -Be 'copy'; $u[0].Name | Should -Be 'thing'; $null = Copy-Download $script:T; Update-HaveInfo; @(Get-Upkeep).Count | Should -Be 0; $script:Opt.healthDays = '30'; $script:Opt.healthWhen = 'any'; @(Get-Upkeep)[0].Do | Should -Be 'health' }
    It 'never copies a damaged file over a good one' { $null = Add-Place (Join-Path $base 'copy') 'copy'; $null = Copy-Download $script:T; [IO.File]::WriteAllText($script:F, 'jello'); Copy-Download $script:T | Should -BeFalse; [IO.File]::ReadAllText((Join-Path $base 'copy/thing/a.txt')) | Should -Be 'hello' }
    It 'only reports when told to' { $script:Opt.healthFix = 'report'; [IO.File]::WriteAllText($script:F, 'jello'); Test-Health @('thing'); [IO.File]::ReadAllText($script:F) | Should -Be 'jello'; (Read-Health)['main|thing'].state | Should -Be 'damaged' }
    It 'fetches again only when allowed, and keeps the damaged file' {
        [IO.File]::WriteAllText($script:F, 'jello'); Test-Health @('thing'); $script:FetchAgain.Count | Should -Be 0
        $script:Opt.healthFix = 'all'; Test-Health @('thing'); $script:FetchAgain[0] | Should -Be 'thing'; [IO.File]::Exists("$($script:F).damaged") | Should -BeTrue; (Read-Manifest $folder).files[0].done | Should -BeFalse
    }
    It 'finds a download on another drive, and remembers it when unplugged' {
        $null = Add-Place (Join-Path $base 'more') 'more'; [IO.Directory]::Move($folder, (Join-Path $base 'more/thing')); Get-ModelFolder 'thing' | Should -Be (Join-Path $base 'more/thing')
        Update-HaveInfo; $script:HaveInfo.ContainsKey('thing') | Should -BeTrue
        [IO.Directory]::Move((Join-Path $base 'more'), (Join-Path $base 'gone')); Update-HaveInfo; $script:HaveInfo.ContainsKey('thing') | Should -BeFalse; $script:Away['thing'] | Should -Not -BeNullOrEmpty
        [IO.Directory]::Move((Join-Path $base 'gone'), (Join-Path $base 'more')); Update-HaveInfo; $script:HaveInfo.ContainsKey('thing') | Should -BeTrue; $script:Away.Count | Should -Be 0
    }
    It 'chooses the drive by the rule' {
        $null = Add-Place (Join-Path $base 'more') 'more'; $more = Join-Path $base 'more'
        Mock Get-FreeBytes { if ("$Path" -like '*more*') { [long]9e11 } else { [long]5e10 } }
        Get-ModelFolder 'new' '30' | Should -Be (Join-Path $script:Root 'new'); $script:Opt.placeRule = 'free'; Get-ModelFolder 'new' '30' | Should -Be (Join-Path $more 'new')
        $script:Opt.placeRule = 'fill'; Get-ModelFolder 'new' '30' | Should -Be (Join-Path $script:Root 'new'); Get-ModelFolder 'new' '90' | Should -Be (Join-Path $more 'new'); $script:Opt.placeRule = 'big'; Get-ModelFolder 'new' '5' | Should -Be (Join-Path $script:Root 'new'); Get-ModelFolder 'new' '25' | Should -Be (Join-Path $more 'new')
    }
}

Describe 'archive tools: rules' {
    BeforeEach {
        $script:Opt = @{ placeKeep = 0; autoNew = $true; autoMode = 'go' }; $script:HaveInfo = @{}; $script:Away = @{}; $script:Root = "$TestDrive"; $AutoPath = Join-Path $TestDrive "$([guid]::NewGuid()).json"
        $script:SavedModels = $script:Models; $script:Shared = New-Shared; $script:Shared.Token = ''
        $new = { param($n, $gb, $unc = $false, $added = (Get-Date -Format 'yyyy-MM-dd')) [pscustomobject]@{ No = $n; Name = "n$n"; Source = "o/n$n"; GB = "$gb"; Kind = 'model'; Category = 'Chat'; Use = 'Chat'; Unc = $unc; Added = $added; Rank = 0; Warn = ''; License = 'mit'; Likes = 100; DlAll = 1000; Dl30 = 10; Files = ''; Released = '' } }
        $Models = $script:Models = @((& $new 1 10), (& $new 2 40), (& $new 3 5 $true), (& $new 4 5 $false '2020-01-01'), (& $new 5 8))
        Mock Get-FreeBytes { [long]1e12 }; Mock Add-Downloads { $script:Got = $Names; $Names.Count }; Mock Add-Alert { }; $script:Got = @()
    }
    AfterEach { $script:Models = $script:SavedModels; $script:Opt = @{} }
    It 'takes new ones within the limits, once' { Invoke-AutoRules; $script:Got | Sort-Object | Should -Be @('n1', 'n3', 'n5'); $script:Got = @(); Invoke-AutoRules; $script:Got | Should -HaveCount 0 }
    It 'keeps to the month' { $script:Opt.autoMonth = 14; Invoke-AutoRules; ($Models | Where-Object Name -in $script:Got | ForEach-Object { [double]$_.GB } | Measure-Object -Sum).Sum | Should -BeLessOrEqual 14 }
    It 'leaves out uncensored when asked' { $script:Opt.autoUnc = 'no'; Invoke-AutoRules; $script:Got | Should -Not -Contain 'n3' }
    It 'does nothing when off, and downloads nothing when it may only suggest' { $script:Opt.autoMode = 'off'; Invoke-AutoRules; $script:Got | Should -HaveCount 0; $script:Opt.autoMode = 'suggest'; Invoke-AutoRules; $script:Got | Should -HaveCount 0; (Read-Auto).picks.Count | Should -Be 3 }
    It 'needs a token for locked ones' { $script:Opt.autoNew = $false; $script:Watch = @{ 'o/n1' = @{ state = 'locked' }; 'o/n5' = @{ state = 'changed' } }; try { Invoke-AutoRules; $script:Got | Should -Be @('n5') } finally { $script:Watch = @{} } }
}

Describe 'a folder on a web server' {
    It 'takes the newest matching file and its checksum' {
        Mock Invoke-WebRequest { if ("$Uri" -like '*SHA256SUMS') { [pscustomobject]@{ Content = ('a' * 64) + " *os-10.1-amd64.iso`n" } } elseif ("$Uri" -like '*/') { [pscustomobject]@{ Content = '<a href="os-9.9-amd64.iso">x</a><a href="os-10.1-amd64.iso">x</a><a href="os-10.2_rc1-amd64.iso">x</a><a href="os-10.1-arm.iso">x</a>' } } else { throw 'no' } }
        Mock Get-WebFile { [pscustomobject]@{ path = $Name; size = 5; sha256 = ''; url = $Url; done = $false; rev = '' } }
        $f = Get-DirPlan 'https://x.org/d/' 'os-*-amd64.iso;!*_rc*'; $f.path | Should -Be 'os-10.1-amd64.iso'; $f.url | Should -Be 'https://x.org/d/os-10.1-amd64.iso'; $f.sha256 | Should -Be ('a' * 64)
        { Get-DirPlan 'http://x.org/d/' '*' } | Should -Throw
    }
}

Describe 'where downloads go' {
    BeforeEach {
        $script:Opt = @{ placeKeep = 0 }; $script:Places = @(); $script:Catalog = @{}; $script:Slots = @{}; $script:Items.Clear(); $script:Packing = $null; $script:Shared = New-Shared; $script:LostRoot = ''; $script:OldTemps = @(); $script:Job = $null
        $base = Join-Path $TestDrive ([guid]::NewGuid().ToString('N')); $script:Root = Join-Path $base 'main'; $script:Temp = Join-Path $base 'temp'; $CatalogPath = Join-Path $base 'c.json'
        foreach ($f in $script:Root, $script:Temp) { $null = New-Item -ItemType Directory $f -Force }
        Mock Save-Config { }; Mock Save-Queue { }; Mock Write-Status { }; Mock Test-Pause { $false }; Mock Write-Host { }; Mock Write-Warning { }; Mock Get-FreeBytes { [long]1e12 }
        $script:T = [pscustomobject]@{ No = 1; Name = 'thing'; GB = '0.1' }
        $put = { param($at, $status = 'complete') $d = Join-Path $at 'thing'; $null = New-Item -ItemType Directory $d -Force; [IO.File]::WriteAllText((Join-Path $d 'a.txt'), 'hello'); Save-Manifest $d ([pscustomobject]@{ name = 'thing'; source = 'o/t'; status = $status; updated = ''; engine = 'curl'; downloaded = 5; rev = ''; files = @([pscustomobject]@{ path = 'a.txt'; size = 5; sha256 = '2cf24dba5fb0a30e26e83b2ac5b9e29e1b161e5c1fa7425e73043362938b9824'; url = 'https://x/a'; done = $true }) }); $d }
    }
    AfterEach { $script:Opt = @{}; $script:Places = @(); $script:Temp = ''; $script:OldTemps = @(); $script:Items.Clear() }
    It 'starts in the temporary folder and ends in the final one' {
        Get-ModelFolder 'thing' '0.1' | Should -Be (Join-Path $script:Temp 'thing'); $d = & $put $script:Temp; (Get-Downloads).Status | Should -Be 'moving'
        Complete-Place $script:T $d | Should -Be 'ok'; [IO.File]::ReadAllText((Join-Path $script:Root 'thing/a.txt')) | Should -Be 'hello'; [IO.Directory]::Exists($d) | Should -BeFalse; (Get-Downloads).Status | Should -Be 'complete'
    }
    It 'goes to the folder chosen for it' { $d = & $put $script:Temp; $to = Join-Path $base 'other'; Mock Read-Dest { $to }; Complete-Place $script:T $d | Should -Be 'ok'; [IO.File]::Exists((Join-Path $to 'thing/a.txt')) | Should -BeTrue }
    It 'copies piece by piece when it cannot move in one step, and only then removes the old files' { $d = & $put $script:Temp; $to = Join-Path $script:Root 'thing'; $null = New-Item -ItemType Directory $to; Move-Tree $d $to 'thing' | Should -Be 'ok'; [IO.File]::ReadAllText((Join-Path $to 'a.txt')) | Should -Be 'hello'; [IO.Directory]::Exists($d) | Should -BeFalse }
    It 'keeps the old files when stopped, when there is no room and when they are damaged' {
        $d = & $put $script:Temp; $to = Join-Path $script:Root 'thing'; $null = New-Item -ItemType Directory $to
        Mock Test-Pause { $true }; Move-Tree $d $to 'thing' | Should -Be 'stopped'; [IO.File]::Exists((Join-Path $d 'a.txt')) | Should -BeTrue
        Mock Test-Pause { $false }; Mock Get-FreeBytes { [long]10 }; Move-Tree $d $to 'thing' | Should -Be 'full'; Mock Get-FreeBytes { [long]1e12 }
        [IO.File]::WriteAllText((Join-Path $d 'a.txt'), 'jello'); Move-Tree $d $to 'thing' | Should -Be 'damaged'; [IO.File]::Exists((Join-Path $d 'a.txt')) | Should -BeTrue
    }
    It 'never overwrites a download that is there already' { $d = & $put $script:Temp; $null = & $put $script:Root; Move-Tree $d (Join-Path $script:Root 'thing') 'thing' | Should -Be 'exists'; [IO.Directory]::Exists($d) | Should -BeTrue }
    It 'refuses folders that would get in each other''s way' {
        { Set-Folders (Join-Path $base 't/in') (Join-Path $base 't') $true } | Should -Throw; { Set-Folders 'here' '' $true } | Should -Throw; { Set-Folders '' '' $true } | Should -Throw
        $null = Add-Place (Join-Path $base 'copies') 'copy'; { Set-Folders (Join-Path $base 'copies') '' $true } | Should -Throw; { Resolve-DownloadRoot (Join-Path $base 'copies') } | Should -Throw; { Resolve-DownloadRoot $script:Temp } | Should -Throw
    }
    It 'keeps an old main folder and an old temporary folder that still hold something' {
        $null = & $put $script:Root; $d = Join-Path $script:Temp 'half'; $null = New-Item -ItemType Directory $d; Copy-Item (Join-Path $script:Root 'thing/_download.json') $d; $old = $script:Root; $oldTemp = $script:Temp
        $null = Set-Folders (Join-Path $base 'new') '' $false; Get-Roots | Should -Contain $old; $script:OldTemps | Should -Be $oldTemp; $script:AskFolders | Should -BeFalse; Find-ModelFolder 'thing' | Should -Be (Join-Path $old 'thing')
        $null = Set-Folders $old '' $true; $script:Root | Should -Be $old; @(Get-Roots | Where-Object { $_ -eq $old }) | Should -HaveCount 1
    }
    It 'changes one download, and stops it only when its files have to move along' {
        $script:Items.Add([pscustomobject]@{ Name = 'thing'; No = 1; GB = '0.1'; State = 'active'; Tries = 0; Drop = $false; Dest = '' }); $script:Slots = @{ thing = @{ Shared = New-Shared } }; $to = Join-Path $base 'other'
        $d = & $put $script:Temp 'downloading'; $null = Set-ItemDest 'thing' $to; $script:Slots.thing.Shared.Dest | Should -Be $to; $script:Slots.thing.Shared.Pause | Should -BeFalse; $script:Places[0].path | Should -Be $to
        [IO.Directory]::Move($d, (Join-Path $script:Root 'thing')); $null = Set-ItemDest 'thing' $to; $script:Slots.thing.Shared.Pause | Should -BeTrue
        $script:Slots.thing.Shared.Moving = $true; { Set-ItemDest 'thing' $script:Root } | Should -Throw
    }
}

Describe 'joining, checking and moving' {
    BeforeEach { $script:s = New-Shared; $script:s.Done = 10; $script:s.Total = 10; $script:s.Files['a'] = @{ State = 'done' }; $script:Slots = @{} }
    AfterEach { $script:Slots = @{}; $script:SlowDrives = @{} }
    It 'knows when only this PC still has work with it' {
        $script:s.Files['b'] = @{ State = 'joining' }; Get-Finishing $script:s | Should -Be 'Joining the pieces'
        $script:s.Files['b'] = @{ State = 'checking' }; Get-Finishing $script:s | Should -Be 'Checking'
        $script:s.Files['b'] = @{ State = 'active' }; Get-Finishing $script:s | Should -Be ''
        $script:s.Files['b'] = @{ State = 'checking' }; $script:s.Done = 4; Get-Finishing $script:s | Should -Be ''
        $script:s.Moving = $true; Get-Finishing $script:s | Should -Not -Be ''
        Get-Finishing (New-Shared) | Should -Be ''
    }
    It 'never keeps the line waiting for a check, however many there are' {
        $script:s.Files['b'] = @{ State = 'checking' }; $script:Slots = @{ a = @{ Shared = $script:s }; b = @{ Shared = $script:s }; c = @{ Shared = $script:s }; d = @{ Shared = New-Shared } }; Get-BusySlots | Should -Be 1
        $w = New-Shared; $w.Total = 10; $w.Done = 3; $w.Checking = $true; Get-Finishing $w | Should -Be 'Checking'
    }
    It 'gives the slot away, but never for more than two at once' {
        $script:Slots = @{ a = @{ Shared = $script:s } }; Get-BusySlots | Should -Be 0
        $script:Slots.b = @{ Shared = New-Shared }; Get-BusySlots | Should -Be 1
        $script:Slots.c = @{ Shared = $script:s }; $script:Slots.d = @{ Shared = $script:s }; Get-BusySlots | Should -Be 2
    }
    It 'writes in place on a slow drive and when there is no room for a second copy' {
        $f = @([pscustomobject]@{ size = 1GB; done = $false }); Mock Get-FreeBytes { [long]1e12 }; Mock Test-SlowDrive { $true }; Get-JoinProblem $TestDrive $f | Should -Match 'slow'
        Mock Test-SlowDrive { $false }; Get-JoinProblem $TestDrive $f | Should -Be ''; Mock Get-FreeBytes { [long]1.5GB }; Get-JoinProblem $TestDrive $f | Should -Match 'room'
        Mock Test-SlowDrive { $true }; Get-JoinProblem $TestDrive @([pscustomobject]@{ size = 1MB; done = $false }) | Should -Be ''
    }
}

Describe 'ticking a whole category in the window' {
    BeforeEach {
        $script:Items.Clear(); $script:Away = @{}; $two = @($Models | Where-Object { $_.Kind -eq 'model' } | Group-Object Category | Where-Object Count -ge 4 | Select-Object -First 1).Group[0..3]
        $script:cat = $two[0].Category; $script:Have = @{ $two[0].Name = 'complete' }; $script:Items.Add([pscustomobject]@{ Name = $two[1].Name; State = 'waiting' })
        $script:Cards = @($two | ForEach-Object { [pscustomobject]@{ Tag = $_.No; Visibility = 'Visible'; IsChecked = $false } }); $script:Groups = @([pscustomobject]@{ Name = $cat; All = [pscustomobject]@{ IsChecked = $false } }); Mock Update-Count { Update-GroupBoxes }
    }
    AfterEach { $script:Items.Clear(); $script:Have = @{}; $script:Cards = $null; $script:Groups = $null }
    It 'leaves out what is here or waiting, and takes everything off again' {
        Set-GroupTicks $cat; ($Cards.IsChecked -join ' ') | Should -Be 'False False True True'; $Groups[0].All.IsChecked | Should -BeTrue
        $Cards[2].IsChecked = $false; Update-GroupBoxes; $Groups[0].All.IsChecked | Should -Be $null
        Set-GroupTicks $cat; Set-GroupTicks $cat; ($Cards.IsChecked -join ' ') | Should -Be 'False False False False'; $Groups[0].All.IsChecked | Should -BeFalse
    }
    It 'does not touch what a filter hides' { $Cards[3].Visibility = 'Collapsed'; Set-GroupTicks $cat; $Cards[3].IsChecked | Should -BeFalse; $Cards[2].IsChecked | Should -BeTrue }
}

Describe 'pausing everything except what is running' {
    BeforeEach { Mock Save-Queue { }; Mock Set-Reopen { }; $script:Held.Clear(); $script:Items.Clear(); $script:Going = $true
        foreach ($x in @('run', 'active'), @('mine', 'paused'), @('b', 'waiting'), @('c', 'waiting')) { $script:Items.Add([pscustomobject]@{ Name = $x[0]; State = $x[1]; Tries = 0; Drop = $false; Dest = '' }) }
        $script:Slots = @{ run = @{ Shared = New-Shared } } }
    AfterEach { $script:Held.Clear(); $script:Items.Clear(); $script:Slots = @{}; $script:Going = $false }
    It 'holds the rest, leaves the running one alone, and lets only the rest go on again' {
        Get-RestAction | Should -Be 'pauserest'; Invoke-QueueAction 'pauserest'
        ($Items.State -join ' ') | Should -Be 'active paused paused paused'; $Slots.run.Shared.Pause | Should -BeFalse; $script:Going | Should -BeTrue
        Get-RestAction | Should -Be 'playrest'; Invoke-QueueAction 'playrest'; ($Items.State -join ' ') | Should -Be 'active paused waiting waiting'
    }
    It 'can go on after the running one is finished' { Invoke-QueueAction 'pauserest'; $script:Items.RemoveAt(0); $script:Slots = @{}; $script:Going = $false; Get-RestAction | Should -Be 'playrest'; Invoke-QueueAction 'playrest'; $script:Going | Should -BeTrue }
}

Describe 'will it fit' {
    BeforeEach {
        $script:Items.Clear(); $script:Slots = @{}; $script:Places = @(); $script:Temp = ''; $script:OldTemps = @(); $script:HaveInfo = @{}; $script:MaxActive = 1; $script:Opt = @{ placeKeep = 0; placeRule = 'fill' }
        $script:Root = '/main'; $script:room = @{ '/main' = 100GB; '/two' = 50GB; '/tmp1' = 10GB }
        Mock Get-FreeBytes { [long]$script:room[$Path] }; Mock Get-DriveKey { $Path }
        $script:q = { param($n, $gb, $dest = '') $script:Items.Add([pscustomobject]@{ Name = $n; GB = "$gb"; State = 'waiting'; Dest = $dest }) }
    }
    AfterEach { $script:Items.Clear(); $script:Opt = @{}; $script:Places = @(); $script:Temp = ''; $script:HaveInfo = @{}; $script:Slots = @{} }
    It 'adds the ticked items to the queue and says how much is short' {
        & $q 'a' 60; $r = Get-Room @([pscustomobject]@{ Name = 'b'; GB = '70' }, [pscustomobject]@{ Name = 'a'; GB = '60' }, [pscustomobject]@{ Name = 'x'; GB = '-' }); $d = $r.drives[0]
        $d.queue | Should -Be 60e9; $d.ticked | Should -Be 70e9; $d.shortQueue | Should -Be 0; $d.short | Should -Be (130e9 - 100GB); $d.unknown | Should -Be 1; Get-RoomText $d $true | Should -Match 'NOT ENOUGH'; Get-RoomText $d $false | Should -Match 'has room'
    }
    It 'counts only what is left, and nothing for what is here already' {
        & $q 'half' 60; & $q 'full' 60; $script:HaveInfo = @{ half = [pscustomobject]@{ Total = [long]60e9; Have = [long]50e9; Status = 'paused'; Packed = $false; Folder = '/main/half' }; full = [pscustomobject]@{ Total = [long]60e9; Have = [long]60e9; Status = 'complete'; Packed = $false; Folder = '/main/full' } }
        (Get-Room @()).drives[0].queue | Should -Be 10e9
    }
    It 'names the waiting downloads that will not fit any more' { & $q 'a' 60; & $q 'b' 60; & $q 'c' 1; (Get-Room @()).over | Should -Be @('b', 'c') }
    It 'uses the drive every download really goes to' {
        $script:Places = @([pscustomobject]@{ path = '/two'; role = 'more'; online = $true }); & $q 'a' 60 '/two'; & $q 'b' 90; & $q 'c' 30
        $r = Get-Room @(); $two = $r.drives | Where-Object drive -eq '/two'; $two.shortQueue | Should -BeGreaterThan 0; ($r.drives | Where-Object drive -eq '/main').queue | Should -BeIn @(90e9, 120e9)
    }
    It 'needs room for only the running ones in the folder for unfinished downloads' {
        $t = Join-Path $TestDrive 'unfinished'; $null = New-Item -ItemType Directory $t -Force; $script:Temp = $t; $script:room[$t] = 10GB; & $q 'a' 8; & $q 'b' 9
        $r = Get-Room @(); ($r.drives | Where-Object folder -eq $t).queue | Should -Be 9e9; ($r.drives | Where-Object drive -eq '/main').queue | Should -Be 17e9
    }
}

Describe 'the queue after closing the app' {
    BeforeEach { $script:oldQ = $QueuePath; $script:oldModels = $Models; $script:QueuePath = Join-Path $TestDrive "$([guid]::NewGuid().ToString('N')).json"; $QueuePath = $script:QueuePath; $script:Shared = New-Shared; $script:Items.Clear(); $script:Held.Clear(); $script:Slots = @{}; $script:StartAt = $null; $script:Queue = @(); $script:PackNames.Clear(); Mock Test-OtherCopy { $false }; Mock Get-Downloads { } }
    AfterEach { $script:QueuePath = $script:oldQ; $script:Models = $script:oldModels; $script:Items.Clear(); $script:Held.Clear(); $script:StartAt = $null; $script:ResumeNext = $false; $ByNo.Remove(19999) }
    It 'comes back with order, pauses, folders and what was held' {
        $n = @($Models[0..2].Name); foreach ($x in $n[2], $n[0], $n[1]) { $null = Add-QueueItem $x }; $Items[1].State = 'paused'; $null = $Held.Add($n[0]); $Items[2].Dest = '/x'; $script:StartAt = (Get-Date).AddHours(3); $script:ResumeNext = $true
        Save-Queue $false; $script:StartAt = $null; $script:ResumeNext = $false; Restore-Queue | Should -Be 'normal'
        ($Items.Name -join '|') | Should -Be "$($n[2])|$($n[0])|$($n[1])"; $Items[1].State | Should -Be 'paused'; $Held.Contains($n[0]) | Should -BeTrue; $Items[2].Dest | Should -Be '/x'; $script:StartAt | Should -Not -BeNullOrEmpty; $script:ResumeNext | Should -BeTrue
    }
    It 'keeps a download that has left the list' {
        $null = Add-QueueItem $Models[0].Name; $m = $Models[0].PSObject.Copy(); $m.Name = 'gone from the list'; $Items[0].Name = $m.Name; $Items[0].Model = $m; Save-Queue $false
        $null = Restore-Queue; $Items | Should -HaveCount 1; $ByNo[$Items[0].No].Name | Should -Be 'gone from the list'
    }
    It 'takes nothing odd from the file' { ConvertTo-KeptModel ([pscustomobject]@{ Name = 'a'; Source = 'o/n'; Files = '../../x'; GB = '1' }) | Should -BeNullOrEmpty; ConvertTo-KeptModel ([pscustomobject]@{ Name = 'a'; Source = "o/n' x"; Files = ''; GB = '1' }) | Should -BeNullOrEmpty }
}

Describe 'the timetable' {
    BeforeEach { Mock Save-Config { }; Mock Save-Queue { }; Mock Set-Reopen { }; $script:Shared = New-Shared; $script:Slots = @{}; $script:Items.Clear(); $script:Anyway = $null; $script:StartAt = $null; $script:EndAt = $null; $script:LimitMBps = 0.0; $script:Opt = @{} }
    AfterEach { $script:Timetable = $null; $script:Anyway = $null; $script:NetAllow = $true; $script:NetLimit = 0.0; $script:StartAt = $null; $script:EndAt = $null; $script:LimitMBps = 0.0; $script:Items.Clear(); $script:Slots = @{} }
    It 'runs past midnight and belongs to the day it starts' {
        $script:Timetable = ConvertTo-Timetable @{ on = $true; outside = 'pause'; outsideLimit = 1; rows = @(@{ days = @(5); from = '23:00'; to = '07:00'; limit = 0 }) }
        (Get-TimeState ([datetime]'2026-12-25 23:30')).Allow | Should -BeTrue; (Get-TimeState ([datetime]'2026-12-26 06:59')).Allow | Should -BeTrue
        (Get-TimeState ([datetime]'2026-12-26 07:00')).Allow | Should -BeFalse; (Get-TimeState ([datetime]'2026-12-26 23:30')).Allow | Should -BeFalse
        Get-NextChange ([datetime]'2026-12-25 23:30') | Should -Be ([datetime]'2026-12-26 07:00'); Get-NextChange ([datetime]'2026-12-26 12:00') | Should -Be ([datetime]'2027-01-01 23:00')
    }
    It 'takes the fastest of overlapping periods, whole days, and a slow rest of the week' {
        $script:Timetable = ConvertTo-Timetable @{ on = $true; outside = 'slow'; outsideLimit = 2; rows = @(@{ days = 0, 6; from = '00:00'; to = '24:00'; limit = 5 }, @{ days = @(6); from = '10:00'; to = '12:00'; limit = 0 }) }
        (Get-TimeState ([datetime]'2026-12-26 09:00')).Limit | Should -Be 5; (Get-TimeState ([datetime]'2026-12-26 11:00')).Limit | Should -Be 0; (Get-TimeState ([datetime]'2026-12-27 23:59')).Limit | Should -Be 5
        $s = Get-TimeState ([datetime]'2026-12-28 09:00'); $s.Allow | Should -BeTrue; $s.Limit | Should -Be 2
    }
    It 'refuses what makes no sense' { { ConvertTo-Timetable @{ rows = @(@{ days = @(1); from = '25:00'; to = '07:00'; limit = 0 }) } } | Should -Throw; { ConvertTo-Timetable @{ rows = @(@{ days = @(); from = '23:00'; to = '07:00'; limit = 0 }) } } | Should -Throw; { ConvertTo-Timetable @{ on = $true; rows = @() } } | Should -Throw; { ConvertTo-Timetable @{ rows = @(@{ days = @(1); from = '1:00'; to = '2:00'; limit = 'fast' }) } } | Should -Throw }
    It 'holds what is running, leaves a finishing one alone, and can be overruled' {
        $a = New-Shared; $b = New-Shared; $b.Done = 5; $b.Total = 5; $b.Files['x'] = @{ State = 'checking' }; $script:Slots = @{ a = @{ Shared = $a }; b = @{ Shared = $b } }; $script:Items.Add([pscustomobject]@{ Name = 'a'; State = 'active' })
        $d = [int](Get-Date).AddDays(3).DayOfWeek; $null = Set-Timetable @{ on = $true; outside = 'pause'; outsideLimit = 1; rows = @(@{ days = @($d); from = '10:00'; to = '11:00'; limit = 0 }) }
        $script:NetAllow | Should -BeFalse; $a.Pause | Should -BeTrue; $b.Pause | Should -BeFalse; (Get-NetLines) -join ' ' | Should -Match 'On hold by the timetable until'
        $null = Set-Anyway $true; $script:NetAllow | Should -BeTrue; $null = Set-Anyway $false; $script:NetAllow | Should -BeFalse
    }
    It 'stops everything at the time you set' { $script:EndAt = (Get-Date).AddSeconds(-1); $script:Going = $true; Update-Net -Now | Should -BeTrue; $script:Going | Should -BeFalse; $script:EndAt | Should -BeNullOrEmpty; { Set-Moment 'stop' '2020-01-01 10:00' } | Should -Throw; { Set-Moment 'start' 'soon' } | Should -Throw }
    It 'reads limits the way people type them' { $null = Set-Limit '2,5'; $script:LimitMBps | Should -Be 2.5; { Set-Limit 'fast' } | Should -Throw; { Set-Limit 0.01 } | Should -Throw; $null = Set-Limit ''; $script:LimitMBps | Should -Be 0 }
}

Describe 'the network watch' {
    BeforeAll { $null = Start-Gate; $script:g = [AiModelDownloader.Gate]; function Feed($n, $router, $net, $mine, $other = 0) { foreach ($i in 1..$n) { $g::Step($router, $net, $mine, $other) } } }
    BeforeEach { $g::Limit = 0; $g::SetCalm($false, 'both', 40, 1000000, 0); $g::Forget() }
    AfterAll { $g::SetCalm($false, 'both', 40, 1000000, 0); $g::Forget(); $g::Limit = 0 }
    It 'does nothing while answers stay normal' { Feed 30 3 15 20e6; $g::Calm | Should -Be 0 }
    It 'slows down when answers take too long, never below the floor, and recovers' {
        Feed 30 3 15 20e6; Feed 4 3 150 20e6; $first = $g::Calm; $first | Should -BeGreaterThan 1e6; $first | Should -BeLessThan 20e6; $g::Why | Should -Match 'internet'
        Feed 60 3 150 2e6; $g::Calm | Should -Be 1000000; Feed 12 3 15 1e6; $g::Calm | Should -BeGreaterThan 1000000; Feed 400 3 15 15e6; $g::Calm | Should -Be 0
    }
    It 'counts lost answers as busy, but not from something that never answers' { Feed 30 3 -1 20e6; $g::Calm | Should -Be 0; $g::Deaf | Should -BeFalse; Feed 4 -1 -1 20e6; $g::Calm | Should -BeGreaterThan 0; $g::Forget(); Feed 10 -1 -1 20e6; $g::Deaf | Should -BeTrue; $g::Calm | Should -Be 0 }
    It 'makes room for other programs when asked to' { $g::SetCalm($false, 'both', 40, 1000000, 5000000); Feed 10 3 15 20e6 1e6; $g::Calm | Should -Be 0; Feed 10 3 15 20e6 9e6; $g::Calm | Should -BeGreaterThan 0; $g::Why | Should -Match 'other programs' }
    It 'lets nobody through without the password' { $c = [System.Net.Sockets.TcpClient]::new('127.0.0.1', $g::Port); $s = $c.GetStream(); $b = [Text.Encoding]::ASCII.GetBytes("CONNECT example.com:443 HTTP/1.1`r`n`r`n"); $s.Write($b, 0, $b.Length); [IO.StreamReader]::new($s).ReadLine() | Should -Match '407'; $c.Dispose() }
}

Describe 'finding out why it is slow' {
    BeforeEach { $script:facts = @{ Source = 15e6; Other = 20e6; Drive = 100e6; Rate = 14e6; Running = 'x'; Busy = ''; Held = $false; Cap = 0; Capped = $false; Settings = ''; Watch = '' } }
    It 'finds nothing when all is well' { Get-SlowVerdict $facts | Should -Match 'Nothing holds it back' }
    It 'names a setting, the drive, the source, the line or the engine' {
        $facts.Capped = $true; $facts.Cap = 2e5; $facts.Settings = 'Slowed.'; Get-SlowVerdict $facts | Should -Match 'A setting'; $facts.Capped = $false; $facts.Cap = 0
        $facts.Drive = 3e6; $facts.Busy = 'y (checking)'; Get-SlowVerdict $facts | Should -Match 'drive is the slowest.*y \(checking\)'; $facts.Drive = 100e6; $facts.Busy = ''
        $facts.Source = 1e5; Get-SlowVerdict $facts | Should -Match 'Hugging Face is slow'; $facts.Other = 2e5; Get-SlowVerdict $facts | Should -Match 'internet connection is slow'; $facts.Source = -1; $facts.Other = -1; Get-SlowVerdict $facts | Should -Match 'could be reached'
        $facts.Source = 15e6; $facts.Other = 20e6; $facts.Rate = 5e4; Get-SlowVerdict $facts | Should -Match 'another engine'; $facts.Held = $true; Get-SlowVerdict $facts | Should -Match 'on hold'
    }
    It 'gives up on a crawling connection twice, but not while a limit is on' { $script:SlowTry = 0; $script:GateOn = $false; $script:LimitMBps = 0.0; Get-SlowGuard | Should -Be 200000; $script:SlowTry = 2; Get-SlowGuard | Should -Be 1024; $script:SlowTry = 0; $script:LimitMBps = 0.1; Get-SlowGuard | Should -Be 1024; $script:LimitMBps = 0.0 }
    It 'measures a drive and cleans up' { Measure-Drive $TestDrive 16 | Should -BeGreaterThan 0; @(Get-ChildItem $TestDrive -Filter '_speed-*') | Should -HaveCount 0 }
}

Describe 'slow downloads make room' {
    BeforeEach {
        $script:Shared = New-Shared; $script:Opt = @{}; $script:Going = $true; $script:SlowRow = 0; $script:SlowRest = [DateTime]::MinValue; $script:Items.Clear(); [AiModelDownloader.Gate]::Limit = 0
        foreach ($x in 'a', 'b', 'c', 'd', 'e') { $script:Items.Add([pscustomobject]@{ Name = $x; State = 'waiting'; Tries = 0; Drop = $false; Dest = ''; GB = '5' }) }
        $script:run = { param($n, $rate, $for = 61) $h = New-Shared; $h.Total = 5e9; $h.Done = 1e8; $h.Rate = $rate; $h.Files['f'] = @{ State = 'active' }; $script:Slots = @{ $n = @{ Shared = $h; SlowSince = [DateTime]::UtcNow.AddSeconds(-$for) } }; $h }
    }
    AfterEach { $script:Items.Clear(); $script:Slots = @{}; $script:Going = $false; $script:Opt = @{}; $script:SlowRest = [DateTime]::MinValue; [AiModelDownloader.Gate]::Limit = 0 }
    It 'moves a slow one to the bottom and keeps a fast one' {
        $h = & $run 'a' 5e4; Update-Slow -Now | Should -BeTrue; $h.Pause | Should -BeTrue; ($Items.Name -join '') | Should -Be 'bcdea'
        $h = & $run 'b' 5e6; Update-Slow -Now | Should -BeFalse; $h.Pause | Should -BeFalse; $Slots.b.SlowSince | Should -BeNullOrEmpty
        $h = & $run 'b' 5e4 30; Update-Slow -Now | Should -BeFalse
    }
    It 'stays when your own limit, a file being checked, or the last few megabytes are the reason, and when switched off' {
        $h = & $run 'a' 5e4; [AiModelDownloader.Gate]::Limit = 500000; Update-Slow -Now | Should -BeFalse; [AiModelDownloader.Gate]::Limit = 0
        $h = & $run 'a' 5e4; $b = New-Shared; $b.Total = 5; $b.Done = 5; $b.Files['f'] = @{ State = 'checking' }; $Slots['b'] = @{ Shared = $b }; Update-Slow -Now | Should -BeFalse
        $h = & $run 'a' 5e4; $h.Done = 5e9 - 1e6; Update-Slow -Now | Should -BeFalse
        $h = & $run 'a' 5e4; $script:Opt['slowMove'] = $false; Update-Slow -Now | Should -BeFalse
    }
    It 'does not go round in circles' {
        foreach ($x in 'a', 'b', 'c') { $h = & $run $x 5e4; Update-Slow -Now | Should -BeTrue }
        $h = & $run 'd' 5e4; Update-Slow -Now | Should -BeFalse; $h.Pause | Should -BeFalse; $script:SlowRest | Should -BeGreaterThan ([DateTime]::UtcNow)
        $script:SlowRest = [DateTime]::MinValue; $script:SlowRow = 0; foreach ($i in $Items) { $i | Add-Member SlowAt ([DateTime]::UtcNow) -Force }; $h = & $run 'e' 5e4; Update-Slow -Now | Should -BeFalse
    }
}

Describe 'estimates, sorting and separate files' {
    BeforeEach {
        $script:Shared = New-Shared; $script:Items.Clear(); $script:Slots = @{}; $script:HaveInfo = @{}; $script:Peek = @{}; $script:PeekDrive = 0.0; $script:LimitMBps = 0; $script:SizeDown = $false; $script:Peeker = $null; $script:PeekUrgent.Clear(); $script:PeekTodo.Clear(); $script:PeekAsked.Clear(); $script:PeekAll = 0
        foreach ($x in @('a', '9'), @('b', '-'), @('c', '2'), @('d', '5')) { $script:Items.Add([pscustomobject]@{ Name = $x[0]; No = 0; GB = $x[1]; State = 'waiting'; Tries = 0; Drop = $false; Dest = ''; Model = [pscustomobject]@{ Name = $x[0]; Source = 'x/y'; Files = '' } }) }
        $script:know = { param($n, $rate, $total = 0) $script:Peek[$n] = @{ At = 'Wed 10:00'; Files = @(@{ p = 'one.gguf'; s = 7 }, @{ p = 'two.gguf'; s = 5 }); Count = 2; Total = [long]$total; Rate = [double]$rate; Busy = $false; Error = '' } }
        Mock Save-Queue { }; Mock Start-Peeker { }
    }
    AfterEach { $script:Items.Clear(); $script:Slots = @{}; $script:Peek = @{}; $script:PeekUrgent.Clear(); $script:PeekTodo.Clear(); $script:PeekAsked.Clear(); $script:PeekAll = 0; $script:LimitMBps = 0; $script:PeekDrive = 0.0 }
    It 'sorts by size, turns round the second time, and keeps what runs on top' {
        $script:Slots = @{ d = @{ Shared = New-Shared } }
        Set-QueueOrder 'size' | Should -BeLike '*smallest*'; ($Items.Name -join '') | Should -Be 'dcab'
        Set-QueueOrder 'size' | Should -BeLike '*largest*'; ($Items.Name -join '') | Should -Be 'dacb'
    }
    It 'sorts by estimated speed, unknown ones last' {
        { Set-QueueOrder 'fast' } | Should -Throw
        & $know 'c' 2e6; & $know 'd' 9e6; & $know 'a' -1
        $null = Set-QueueOrder 'fast'; ($Items.Name -join '') | Should -Be 'dcab'
        { Set-QueueOrder 'name' } | Should -Throw
    }
    It 'never estimates more than the drive or your limit allows' {
        & $know 'a' 2e7 1e9
        (Get-Estimate 'a').Rate | Should -Be 2e7
        $script:PeekDrive = 8e6; (Get-Estimate 'a').Rate | Should -Be 8e6
        $script:LimitMBps = 2; (Get-Estimate 'a').Rate | Should -Be 2e6; (Get-Estimate 'a').Why | Should -BeLike '*limit*'
        $v = @(Get-QueueView | Where-Object Name -EQ 'a')[0]; $v.Total | Should -Be 1e9; $v.EstLeft | Should -Be 500; Get-ViewText $v | Should -BeLike '*Estimated 2*MB/s*'
        $p = Get-PeekView @(Get-QueueView); $p.known | Should -Be 1; Get-PeekText $p | Should -BeLike '*8 minutes*1 of 4*'
        & $know 'a' 2e7 37138675351; (Get-PeekView @(Get-QueueView)).seconds | Should -BeGreaterThan 18000
    }
    It 'asks for a file list once, and shows it with the live state' {
        (Get-ItemFiles 'a').known | Should -BeFalse; $null = Get-ItemFiles 'a'; $script:PeekUrgent.Count | Should -Be 1
        & $know 'a' 0; $s = New-Shared; $s.Files['two.gguf'] = @{ Have = 3L; Size = 5L; Rate = 1.0; State = 'active' }; $script:Slots = @{ a = @{ Shared = $s } }
        $f = Get-ItemFiles 'a'; $f.count | Should -Be 2; $f.files[0].state | Should -Be 'waiting'; $f.files[1].state | Should -Be 'active'; Get-PartsText $f | Should -BeLike '*two.gguf*downloading*60%*'
        (Get-ItemFiles 'zzz').error | Should -Not -BeNullOrEmpty
    }
    It 'starts the test for all that waits and stops it when pressed again' {
        $null = Switch-Estimate; $script:PeekTodo.Count | Should -Be 4; $script:PeekAll | Should -Be 4
        $null = Switch-Estimate; $script:PeekTodo.Count | Should -Be 0; $script:PeekAll | Should -Be 0
    }
}

Describe 'the phone remote' {
    BeforeEach {
        $script:Shared = New-Shared
        $script:keepPhones = $PhonesPath; $PhonesPath = Join-Path $TestDrive "phones-$([guid]::NewGuid().ToString('N'))"
        $script:Phones = $null; $script:PairCode = $null
        $script:RemoteOn = $true
        $script:Remote = @{ State = 'on'; Text = ''; Link = ''; Host = 'pc.tail1.ts.net:8443'; Login = 'me@example.com'; Url = 'https://pc.tail1.ts.net:8443/' }
        $script:good = @{ host = 'pc.tail1.ts.net:8443'; 'tailscale-user-login' = 'me@example.com'; 'x-forwarded-for' = '100.64.0.2' }
    }
    AfterEach { $PhonesPath = $script:keepPhones; $script:Phones = $null; $script:RemoteOn = $false; $script:Remote = @{ State = 'off'; Text = ''; Link = ''; Host = ''; Login = ''; Url = '' }; $script:Opt = @{} }

    It 'lets in the PC and your own phone, and nobody else' {
        Get-WebCaller @{ Headers = @{ host = '127.0.0.1:8765' } } 8765 | Should -Be 'pc'
        Get-WebCaller @{ Headers = $good } 8765 | Should -Be 'phone'
        foreach ($change in @{ host = 'evil.com' }, @{ host = '127.0.0.1:8765' }, @{ 'tailscale-user-login' = 'you@example.com' }, @{ 'tailscale-user-login' = '' }, @{ 'tailscale-funnel-request' = '?1' }) {
            $h = $good.Clone(); foreach ($k in $change.Keys) { $h[$k] = $change[$k] }
            Get-WebCaller @{ Headers = $h } 8765 | Should -Be ''
        }
        Get-WebCaller @{ Headers = @{ host = 'pc.tail1.ts.net:8443' } } 8765 | Should -Be ''
        $script:Remote.State = 'starting'; Get-WebCaller @{ Headers = $good } 8765 | Should -Be ''
        $script:Remote.State = 'on'; $script:RemoteOn = $false; Get-WebCaller @{ Headers = $good } 8765 | Should -Be ''
    }
    It 'pairs once with a code, and keeps only a fingerprint of the key' {
        New-PairCode; $code = $script:PairCode.Code
        $key = Add-Phone $code.Insert(4, ' ') 'iPhone <b>'
        $key | Should -Match '^[0-9a-f]{64}$'
        (Find-Phone $key).name | Should -Be 'iPhone b'
        { Add-Phone $code 'again' } | Should -Throw '*not valid any more*'
        $script:Phones = $null
        (Find-Phone $key).name | Should -Be 'iPhone b'
        (ConvertTo-Json $script:Phones -Depth 5) | Should -Not -Match $key
        Find-Phone ('0' * 64) | Should -BeNullOrEmpty
        $null = Remove-Phone (Find-Phone $key).id
        Find-Phone $key | Should -BeNullOrEmpty
    }
    It 'gives up a code after five wrong tries and after ten minutes' {
        New-PairCode; $code = $script:PairCode.Code; $wrong = if ($code -eq '00000000') { '11111111' } else { '00000000' }
        1..5 | ForEach-Object { { Add-Phone $wrong 'x' } | Should -Throw 'Wrong code*' }
        { Add-Phone $code 'x' } | Should -Throw '*not valid any more*'
        New-PairCode; $script:PairCode.Until = [DateTime]::UtcNow.AddSeconds(-1)
        { Add-Phone $script:PairCode.Code 'x' } | Should -Throw '*not valid any more*'
    }
    It 'does not let a phone change who gets in' {
        $script:Caller = 'phone'; $script:Phone = @{ id = 'a'; name = 'x' }
        try { foreach ($op in 'remoteon', 'remoteoff', 'remotecode', 'remotedrop') { { Invoke-WebAction ([pscustomobject]@{ op = $op; id = 'a' }) } | Should -Throw '*at the PC*' } }
        finally { $script:Caller = 'pc'; $script:Phone = $null }
        { Invoke-WebAction ([pscustomobject]@{ op = 'pushon' }) } | Should -Throw '*for the phone*'
    }
    It 'takes only addresses of known notification services' {
        $keys = [pscustomobject]@{ p256dh = ConvertTo-B64Url ([byte[]](, [byte]4 + [byte[]]::new(64))); auth = ConvertTo-B64Url ([byte[]]::new(16)) }
        (ConvertTo-PushSub ([pscustomobject]@{ endpoint = 'https://web.push.apple.com/abc'; keys = $keys })).endpoint | Should -Be 'https://web.push.apple.com/abc'
        foreach ($bad in 'http://web.push.apple.com/a', 'https://evil.com/a', 'https://web.push.apple.com.evil.com/a', 'https://web.push.apple.com:444/a', 'https://127.0.0.1/a', 'file:///c:/x', '') { { ConvertTo-PushSub ([pscustomobject]@{ endpoint = $bad; keys = $keys }) } | Should -Throw }
    }
    It 'encrypts a notification so that only the phone can read it' {
        $phone = [System.Security.Cryptography.ECDiffieHellman]::Create([System.Security.Cryptography.ECCurve+NamedCurves]::nistP256)
        $q = $phone.ExportParameters($false).Q; $theirs = [byte[]](, [byte]4 + $q.X + $q.Y); $auth = [System.Security.Cryptography.RandomNumberGenerator]::GetBytes(16)
        $body = New-PushBody @{ p256dh = ConvertTo-B64Url $theirs; auth = ConvertTo-B64Url $auth } ([Text.Encoding]::UTF8.GetBytes('needs an answer'))
        [Text.Encoding]::ASCII.GetString($body) | Should -Not -Match 'answer'
        # what the phone does with it
        $salt = [byte[]]$body[0..15]; $ours = [byte[]]$body[21..85]; $cipher = [byte[]]$body[86..($body.Length - 17)]; $tag = [byte[]]$body[($body.Length - 16)..($body.Length - 1)]
        $p = [System.Security.Cryptography.ECParameters]::new(); $p.Curve = [System.Security.Cryptography.ECCurve+NamedCurves]::nistP256; $pt = [System.Security.Cryptography.ECPoint]::new(); $pt.X = [byte[]]$ours[1..32]; $pt.Y = [byte[]]$ours[33..64]; $p.Q = $pt
        $prk = $phone.DeriveKeyFromHmac([System.Security.Cryptography.ECDiffieHellman]::Create($p).PublicKey, 'SHA256', $auth)
        $ikm = Get-Hmac $prk ([byte[]]([Text.Encoding]::ASCII.GetBytes("WebPush: info`0") + $theirs + $ours + [byte]1)); $prk = Get-Hmac $salt $ikm
        $cek = [byte[]](Get-Hmac $prk ([byte[]]([Text.Encoding]::ASCII.GetBytes("Content-Encoding: aes128gcm`0") + [byte]1)))[0..15]; $nonce = [byte[]](Get-Hmac $prk ([byte[]]([Text.Encoding]::ASCII.GetBytes("Content-Encoding: nonce`0") + [byte]1)))[0..11]
        $plain = [byte[]]::new($cipher.Length); [System.Security.Cryptography.AesGcm]::new($cek).Decrypt($nonce, $cipher, $tag, $plain, $null)
        [Text.Encoding]::UTF8.GetString($plain, 0, $plain.Length - 1) | Should -Be 'needs an answer'
        $plain[-1] | Should -Be 2
    }
    It 'takes a free port at Tailscale and leaves the ones of others alone' {
        Select-ServePort @{} 0 | Should -Be 8443
        Select-ServePort @{ TCP = @{ '8443' = @{ HTTPS = $true } } } 0 | Should -Be 9443
        $mine = @{ TCP = @{ '8443' = @{ HTTPS = $true } }; Web = @{ 'pc.x.ts.net:8443' = @{ Handlers = @{ '/' = @{ Proxy = 'http://127.0.0.1:8766' } } } } }
        Select-ServePort $mine 8443 | Should -Be 8443
        $mine.Web['pc.x.ts.net:8443'].Handlers['/'].Proxy = 'http://192.168.1.5:80'
        Select-ServePort $mine 8443 | Should -Be 9443
    }
    It 'waits longer for an answer only when a phone gets notifications' {
        Get-AskWait | Should -Be 90
        New-PairCode; $key = Add-Phone $script:PairCode.Code 'x'; (Find-Phone $key).sub = @{ endpoint = 'x' }
        Get-AskWait | Should -Be 600
        $script:RemoteOn = $false; Get-AskWait | Should -Be 90
    }
    It 'tells the phone once about a question, and not while somebody looks' {
        Mock Start-Alert { $script:told += 1 }; Mock Test-CanAlert { $true }; Mock Get-PendingAsk { @{ Shared = $script:Shared; Ask = @{ Id = 'q1'; Prompt = 'Which files? e.g. 1,3-4,S  (suggested for this PC: 1. Empty = cancel)' } } }
        $script:told = 0; $script:AskTold = ''; $script:Leaving = $false; $script:Alerter = $null; $script:PhoneLook = [DateTime]::MinValue
        Update-AskAlert; $script:told | Should -Be 0
        $script:AskFrom.At = [DateTime]::UtcNow.AddSeconds(-11)
        $script:PhoneLook = [DateTime]::UtcNow; Update-AskAlert; $script:told | Should -Be 0
        $script:PhoneLook = [DateTime]::MinValue; Update-AskAlert; Update-AskAlert; $script:told | Should -Be 1
        Get-AskText (Get-PendingAsk) | Should -Be 'Which files?'
    }
    It 'draws a code of the right size with its three corners' {
        $rows = Get-QrRows 'https://desktop-abc123.tail12345.ts.net:8443/#pair=12345678'
        $rows.Count | Should -Be 33
        foreach ($r in $rows) { $r | Should -Match '^[01]{33}$' }
        foreach ($corner in $rows[0].Substring(0, 8), $rows[0].Substring(25) , $rows[26].Substring(0, 8)) { $corner | Should -Match '1111111' }
    }
}

Describe 'adding a download by its link' {
    It 'understands <Text>' -ForEach @(
        @{ Text = 'https://huggingface.co/Qwen/Qwen3-4B-GGUF'; Source = 'Qwen/Qwen3-4B-GGUF'; File = '' }
        @{ Text = 'Qwen/Qwen3-4B-GGUF'; Source = 'Qwen/Qwen3-4B-GGUF'; File = '' }
        @{ Text = 'huggingface.co/a/b/tree/main/Q4_K_M?x=1#y'; Source = 'a/b'; File = 'Q4_K_M/' }
        @{ Text = 'https://huggingface.co/a/b/blob/main/sub/m%20x.gguf'; Source = 'a/b'; File = 'sub/m x.gguf' }
        @{ Text = 'https://huggingface.co/datasets/a/b'; Source = 'data:a/b'; File = '' }
        @{ Text = 'https://github.com/a/b.git'; Source = 'gh:a/b'; File = '' }
        @{ Text = 'https://github.com/a/b/releases/tag/v1'; Source = 'gh:a/b'; File = '' }
        @{ Text = 'https://github.com/a/b/releases/download/v1/x.zip'; Source = 'file:https://github.com/a/b/releases/download/v1/x.zip'; File = '' }
        @{ Text = 'https://example.com/d/m.gguf?download=true'; Source = 'file:https://example.com/d/m.gguf?download=true'; File = '' }
    ) { $l = ConvertFrom-Link $Text; $l.Source | Should -Be $Source; $l.File | Should -Be $File }
    It 'refuses <_>' -ForEach 'http://example.com/a.zip', 'file:///c:/a.zip', 'https://127.0.0.1/a.zip', 'https://[::1]/a.zip', 'https://localhost/a.zip', 'https://nas.local/a.zip', 'https://u:p@example.com/a.zip', 'https://example.com/', 'https://huggingface.co/Qwen', 'https://huggingface.co/spaces/a/b', 'hello there', '' {
        { ConvertFrom-Link $_ } | Should -Throw
    }
    It 'keeps the parts of one size together and suggests the largest that fits' {
        $files = @(@('README.md', 1000), @('m-Q4_K_M.gguf', 8e9), @('m-Q8_0.gguf', 15e9), @('F16/m-F16-00001-of-00002.gguf', 20e9), @('F16/m-F16-00002-of-00002.gguf', 9e9), @('mmproj-F16.gguf', 9e8) | ForEach-Object { [pscustomobject]@{ path = $_[0]; size = [long]$_[1] } })
        $c = @(Get-HfChoices $files '' 24)
        $c[0].alone | Should -BeTrue; $c[0].size | Should -Be 52900001000
        $big = $c | Where-Object { $_.label -like 'F16*' }; $big.count | Should -Be 2; $big.size | Should -Be 29000000000
        @($files.path | Where-Object { $_ -like $big.files }).Count | Should -Be 2
        @($c | Where-Object { $_.tick }).label | Should -Be 'm-Q8_0.gguf', 'mmproj-F16.gguf'
        @(Get-HfChoices $files '' 0 | Where-Object { $_.tick }).label | Should -Be 'm-Q4_K_M.gguf', 'mmproj-F16.gguf'
        @(Get-HfChoices $files 'm-Q8_0.gguf' 24 | Where-Object { $_.tick }).label | Should -Be 'm-Q8_0.gguf'
    }
    It 'matches a strange file name only with itself' {
        'a[1].bin' | Should -BeLike (ConvertTo-Pattern 'a[1].bin')
        'a1.bin' | Should -Not -BeLike (ConvertTo-Pattern 'a[1].bin')
        { ConvertTo-Pattern 'a;!b' } | Should -Throw
    }
    It 'puts the choice in the queue and keeps it in the list' {
        $was = $LinksPath; $LinksPath = Join-Path $TestDrive 'links.json'; $script:Shared = New-Shared
        Mock Add-Downloads { $script:added = $Names; 1 }
        try {
            $rows = @([pscustomobject]@{ label = 'Everything on the page'; files = ''; size = 3e9; count = 3; tick = $false; alone = $true; kind = 'all' }, [pscustomobject]@{ label = 'zz-Q4.gguf'; files = 'zz-Q4.gguf'; size = 1.5e9; count = 1; tick = $true; alone = $false; kind = 'gguf' })
            $view = { @{ id = 'x1'; state = 'ready'; name = 'zz-GGUF'; text = ''; data = @{ source = 'nobody/zz-GGUF'; name = 'zz-GGUF'; use = 'Chat'; license = 'mit'; gated = $false; kind = 'model'; choices = $rows } } }
            $script:LinkView = & $view
            { Add-Link 'other' @(1) } | Should -Throw; { Add-Link 'x1' @() } | Should -Throw; { Add-Link 'x1' @(7) } | Should -Throw
            Add-Link 'x1' @(1) | Should -Be 'zz-Q4 is in the queue.'
            $m = $script:Models | Where-Object { $_.Name -eq 'zz-Q4' }; $m.GB | Should -Be '1.5'; $m.Files | Should -Be 'zz-Q4.gguf'; $ByNo[$m.No].Name | Should -Be 'zz-Q4'
            $script:LinkView = & $view; $null = Add-Link 'x1' @(0, 1); $script:added | Should -Be 'zz-GGUF'
            $script:LinkView = & $view; $null = Add-Link 'x1' @(1); $script:added | Should -Be 'zz-Q4'
            Import-Trending
            @($script:Models | Where-Object { $_.Category -eq $LinkCategory }).Count | Should -Be 2
        }
        finally { $LinksPath = $was; Import-Trending }
        @($script:Models | Where-Object { $_.Category -eq $LinkCategory }).Count | Should -Be 0
    }
    It 'takes the chosen GitHub files without asking, and asks when the names have changed' {
        Mock Get-GitHubRelease { [pscustomobject]@{ tag_name = 'v2'; prerelease = $false; assets = @([pscustomobject]@{ name = 'app-2.zip'; size = 5; digest = ''; browser_download_url = 'https://github.com/a/b/releases/download/v2/app-2.zip' }) } }
        Mock Read-Host { '' }
        @(Get-GitHubPlan 'a/b' 'app-2.zip;@source').path | Should -Be 'app-2.zip', 'b-v2-source.zip'
        Should -Invoke Read-Host -Times 0 -Exactly
        Get-GitHubPlan 'a/b' 'app-1.zip' | Should -BeNullOrEmpty
        Should -Invoke Read-Host -Times 1 -Exactly
        $script:AskChoices.t | Should -Be 'app-2.zip', 'Source code (zip)'
    }
}

Describe 'the folder tree' {
    BeforeAll {
        $ConfigPath = Join-Path ([IO.Path]::GetTempPath()) "tree-$([guid]::NewGuid().ToString('N')).json"
        Mock Test-Pause { $false }
        $put = {
            param($at, $name, $status = 'complete', $source = '', $file = 'a.txt')
            $d = Join-Path $at (Get-SafeName $name); $null = [IO.Directory]::CreateDirectory((Split-Path -Parent (Join-Path $d $file)))
            [IO.File]::WriteAllText((Join-Path $d $file), 'hello')
            Save-Manifest $d ([pscustomobject]@{ name = $name; source = $source; status = $status; updated = ''; downloaded = 0; files = @([pscustomobject]@{ path = $file; size = 5; done = $true; sha256 = '2cf24dba5fb0a30e26e83b2ac5b9e29e1b161e5c1fa7425e73043362938b9824' }) })
            $d
        }
        $here = { param($name) $f = Find-ModelFolder $name; if ($f) { ([IO.Path]::GetRelativePath($script:Root, $f)) -replace '\\', '/' } }
    }
    BeforeEach {
        $base = Join-Path ([IO.Path]::GetTempPath()) ([guid]::NewGuid().ToString('N'))
        $script:Root = Join-Path $base 'main'; $null = [IO.Directory]::CreateDirectory($script:Root)
        $script:Temp = ''; $script:OldTemps = @(); $script:Places = @(); $script:Opt = @{}; $script:Items.Clear(); $script:Slots = @{}; $script:Job = $null; $script:OddModel = $null
        [IO.File]::Delete($ConfigPath)
    }
    AfterAll { $script:Opt = @{}; $script:Places = @(); $script:Items.Clear(); $script:Slots = @{}; [IO.File]::Delete($ConfigPath) }

    It 'gives every entry of the list a place that is safe as a folder name' {
        foreach ($m in $Models) { $p = Get-TreePlace $m.Name; $p.Top | Should -BeIn 'Models', 'Software', 'Knowledge'; $p.Section | Should -Match '^[A-Za-z0-9][A-Za-z0-9._-]*$'; $p.Section | Should -Not -Be 'Other' }
    }
    It 'keeps every section of the list apart' { @($Models | ForEach-Object { $p = Get-TreePlace $_.Name; "$($p.Top)/$($p.Section)" } | Sort-Object -Unique).Count | Should -Be @($Models.Category | Select-Object -Unique).Count }
    It 'only guesses sections that are in the list' { foreach ($s in $TreeWords.Keys) { $Models.Category | Should -Contain $s } }
    It 'puts <Name> into <Where>' -ForEach @(
        @{ Name = 'Godot'; Source = ''; Where = 'Software/Core_runners_and_tools' }, @{ Name = 'Coast Pilot 1'; Source = ''; Where = 'Knowledge/Nautical_charts_and_Coast_Pilot' }, @{ Name = 'Gemma 4 E4B Heretic Q4'; Source = ''; Where = 'Models/Abliterated' }
        @{ Name = 'huihui-ai_Qwen3-14B-abliterated Q4_K_M'; Source = 'x/y'; Where = 'Models/Abliterated' }, @{ Name = 'OmniParser'; Source = 'microsoft/OmniParser'; Where = 'Models/Vision_and_video' }, @{ Name = 'Pack-of-Pups'; Source = 'x/Pack-of-Pups'; Where = 'Models/Other' }
        @{ Name = 'Some-9B-Instruct Q4'; Source = 'x/some'; Where = 'Models/Chat_writing_reasoning_code' }, @{ Name = 'my tool'; Source = 'gh:a/b'; Where = 'Software/Other' }, @{ Name = 'my data'; Source = 'data:a/b'; Where = 'Knowledge/Training_datasets' }
    ) { $p = Get-TreePlace $Name $Source; "$($p.Top)/$($p.Section)" | Should -Be $Where }
    It 'moves everything into the tree, still finds it, and puts it back' {
        foreach ($n in 'Godot', 'Coast Pilot 1', 'OmniParser') { $null = & $put $script:Root $n }
        Invoke-Organize @() $false
        & $here 'Godot' | Should -Be 'Software/Core_runners_and_tools/Godot'; & $here 'Coast Pilot 1' | Should -Be 'Knowledge/Nautical_charts_and_Coast_Pilot/Coast_Pilot_1'
        @(Get-Downloads | Where-Object { $_.Status -eq 'complete' -and $_.Have -eq 5 }).Name | Sort-Object | Should -Be @('Coast Pilot 1', 'Godot', 'OmniParser')
        [IO.File]::ReadAllText((Join-Path (Find-ModelFolder 'Godot') 'a.txt')) | Should -Be 'hello'
        (Get-TreeView).count | Should -Be 0; (Get-TreeView).sorted | Should -Be 3
        Undo-Organize @()
        & $here 'Godot' | Should -Be 'Godot'; @([IO.Directory]::GetDirectories($script:Root)).Count | Should -Be 3
    }
    It 'leaves alone what is unfinished, queued, busy, in the way or changed by you' {
        $null = & $put $script:Root 'Godot' 'paused'; $null = & $put $script:Root 'Ghidra'; $b = & $put $script:Root 'Blender'; $w = & $put $script:Root 'KoboldCpp'; $o = & $put $script:Root 'ComfyUI'
        $null = [IO.Directory]::CreateDirectory((Join-Path $o 'ComfyUI_windows_portable')); $p = Get-TreePlace 'KoboldCpp'; $null = [IO.Directory]::CreateDirectory((Join-Path $script:Root "$($p.Top)/$($p.Section)/KoboldCpp"))
        $lock = Lock-Folder $b
        try { Invoke-Organize @('Ghidra') $false } finally { $lock.Dispose() }
        foreach ($n in 'Godot', 'Ghidra', 'Blender', 'KoboldCpp', 'ComfyUI') { & $here $n | Should -Be $n }
        $script:TreeNote | Should -Match 'Organized 0 downloads .* 5 stayed'
        Invoke-Organize @() $true; & $here 'ComfyUI' | Should -Be 'Software/Core_runners_and_tools/ComfyUI'; [IO.Directory]::Exists((Join-Path (Find-ModelFolder 'ComfyUI') 'ComfyUI_windows_portable')) | Should -BeTrue
    }
    It 'never moves what is unfinished or in the temporary folder, in either direction' {
        $wait = & $put (Join-Path $script:Root 'Software/Core_runners_and_tools') 'Godot' 'paused'; $part = & $put $script:Root 'Ghidra'; [IO.File]::WriteAllText((Join-Path $part 'a.txt.partial'), 'x'); $pm = Read-Manifest $part; $pm.files[0].done = $false; Save-Manifest $part $pm
        $hfd = & $put $script:Root 'Blender'; $null = [IO.Directory]::CreateDirectory((Join-Path $hfd '.hfd'))
        foreach ($t in (Join-Path $base 'wait'), (Join-Path $script:Root 'wait'), (Join-Path $script:Root 'Models'), (Join-Path $script:Root 'Models/wait')) {
            $script:Temp = $t; $done = & $put $t 'OmniParser'; $half = & $put $t 'KoboldCpp' 'downloading'
            Invoke-Organize @() $true; Undo-Organize @()
            foreach ($d in $wait, $part, $hfd, $done, $half) { [IO.File]::Exists((Join-Path $d $ManifestName)) | Should -BeTrue -Because "$d with $t" }
            Move-Place $done (Join-Path $script:Root 'x') | Should -Be 'temp'; Move-Place $wait (Join-Path $script:Root 'x') | Should -Be 'unfinished'
            [IO.Directory]::Delete($done, $true); [IO.Directory]::Delete($half, $true)
        }
        $script:Temp = Join-Path $base 'new'; $script:OldTemps = @(Join-Path $base 'wait'); $old = & $put (Join-Path $base 'wait') 'OmniParser'; Move-Place $old (Join-Path $script:Root 'x') | Should -Be 'temp'
    }
    It 'does not take its own papers and leftovers for files of yours' {
        $d = & $put $script:Root 'Godot' 'complete' '' 'sub/a.bin'; $null = [IO.Directory]::CreateDirectory((Join-Path $d '_about')); foreach ($n in '_repair.par2', '_repair.vol0+1.par2', 'x.zim.old', 'x.zim.aria2__temp') { [IO.File]::WriteAllText((Join-Path $d $n), 'x') }
        Test-OwnFiles $d (Read-Manifest $d) | Should -BeFalse; [IO.File]::WriteAllText((Join-Path $d 'mine.txt'), 'x'); Test-OwnFiles $d (Read-Manifest $d) | Should -BeTrue
    }
    It 'stops when asked and loses nothing' {
        foreach ($n in 'Godot', 'Ghidra', 'Blender') { $null = & $put $script:Root $n }
        $script:Asked = 0; Mock Test-Pause { $script:Asked++; $script:Asked -gt 1 }
        Invoke-Organize @() $false
        @(Get-Downloads).Count | Should -Be 3; @((Get-TreeView).sorted, (Get-TreeView).count) | Should -Be @(1, 2)
    }
    It 'keeps every drive to itself' {
        $two = Join-Path $base 'two'; $null = Add-Place $two 'more'; $copies = Join-Path $base 'copies'; $null = Add-Place $copies 'copy'
        $null = & $put $script:Root 'Godot'; $null = & $put $two 'Ghidra'; $c = & $put $copies 'Godot'
        Invoke-Organize @() $false
        Test-Within (Find-ModelFolder 'Ghidra') $two | Should -BeTrue; Get-RootOf (Find-ModelFolder 'Ghidra') | Should -Be $two; [IO.Directory]::Exists($c) | Should -BeTrue
        Update-HaveInfo; $script:HaveInfo['Ghidra'].Status | Should -Be 'complete'; $script:Copies['Godot'] | Should -HaveCount 1
    }
    It 'leaves folders of your own with those names alone' {
        $mine = Join-Path $script:Root 'Models/my stuff/deep'; $null = [IO.Directory]::CreateDirectory($mine); $null = & $put $script:Root 'Godot'
        Invoke-Organize @() $false; Undo-Organize @(); [IO.Directory]::Exists($mine) | Should -BeTrue; @(Get-Downloads).Count | Should -Be 1
    }
    It 'sends new downloads into the tree only while that is switched on' {
        $m = Get-ByName 'Godot'
        Get-ModelFolder 'Godot' 1 | Should -Be (Join-Path $script:Root 'Godot')
        $null = Set-Opt 'treeNew' $true; Save-Config
        $want = Join-Path $script:Root 'Software/Core_runners_and_tools/Godot'
        Get-ModelFolder 'Godot' 1 | Should -Be $want; Get-NewHome 'Godot' 1 | Should -Be $want; Get-RootOf $want | Should -Be $script:Root
        $script:Temp = Join-Path $base 'wait'; $d = & $put $script:Temp 'Godot'; Complete-Place $m $d | Should -Be 'ok'; & $here 'Godot' | Should -Be 'Software/Core_runners_and_tools/Godot'
    }
    It 'sorts a download that was already running when the tree was made' {
        $d = & $put $script:Root 'Godot'; $null = Set-Opt 'treeNew' $true; Save-Config; $script:Opt = @{}
        Complete-Place (Get-ByName 'Godot') $d | Should -Be 'ok'; & $here 'Godot' | Should -Be 'Software/Core_runners_and_tools/Godot'
    }
    It 'goes on with an unfinished download where it is, also inside the tree' {
        $null = Set-Opt 'treeNew' $true; $d = & $put (Join-Path $script:Root 'Software/Core_runners_and_tools') 'Godot' 'paused'; $null = Set-Opt 'treeNew' $false
        Get-ModelFolder 'Godot' 1 $script:Root | Should -Be $d; Test-Same (Get-RootOf $d) $script:Root | Should -BeTrue; Test-Holds $script:Root | Should -BeTrue
        $null = Add-QueueItem 'Godot' 'paused'; Set-ItemDest 'Godot' $script:Root | Should -Be "Goes to $($script:Root)."
    }
    It 'checks the health of what is in the tree' {
        $null = & $put $script:Root 'Godot'; Invoke-Organize @() $false; $HealthPath = Join-Path $base 'health.json'
        Mock Read-Health { @{} }; Mock Save-Health { $script:Saved = $Data }; Test-Health @('Godot'); $script:Saved['main|Godot'].state | Should -Be 'good'
    }
    It 'switches the option with the buttons, and refuses while something else runs' {
        Mock Start-AnyJob { }; $null = Start-Organize 'organize' $false $true; Get-Opt 'treeNew' | Should -BeTrue; (Read-Config).Opt.treeNew | Should -BeTrue
        $null = Use-Scenario 'hand'; Get-Opt 'treeNew' | Should -BeTrue
        $null = Start-Organize 'flatten' $false $true; Get-Opt 'treeNew' | Should -BeFalse
        $script:Job = @{ Mode = 'x' }; { Start-Organize 'organize' $false $true } | Should -Throw; $script:Job = $null
    }
    It 'has every part of the window that the code asks for' {
        foreach ($pair in @($TreeXaml, 'treewin'), @($OptionsXaml, 'optwin')) { $x = [xml]$pair[0]; $x.DocumentElement.LocalName | Should -Be 'Window' }
        foreach ($n in 'TreeHead', 'TreeUndo', 'TreeClose', 'TreeGo', 'TreeStatus', 'TreeNewBox', 'TreeOwnBox', 'TreeOwnText', 'TreeBody') { $TreeXaml | Should -Match "x:Name=`"$n`"" }
        foreach ($n in 'FolderItems', 'TreeOptButton') { $OptionsXaml | Should -Match "x:Name=`"$n`"" }
    }
}

Describe 'opening it while another copy is there' {
    BeforeAll { $base = Join-Path ([IO.Path]::GetTempPath()) ([guid]::NewGuid().ToString('N')); $null = [IO.Directory]::CreateDirectory($base); $ShowPath = Join-Path $base 'show'; $QueuePath = Join-Path $base 'queue.json'; $StartLog = Join-Path $base 'log.txt'
        $sleeper = { $p = Start-Process -FilePath $Pwsh -ArgumentList '-NoProfile', '-Command', 'Start-Sleep 60' -PassThru; [IO.File]::WriteAllText($QueuePath, (@{ running = $true; pid = $p.Id; started = $p.StartTime.ToUniversalTime().ToString('o'); items = @() } | ConvertTo-Json)); $p } }
    It 'goes on as soon as the old one has closed' { $p = & $sleeper; $p.Kill(); $p.WaitForExit(); Wait-OtherCopy 5 | Should -Be 'gone'; [IO.File]::Exists($ShowPath) | Should -BeFalse }
    It 'waits, and says when it does not answer' { $p = & $sleeper; try { Wait-OtherCopy 1 | Should -Be 'busy' } finally { $p.Kill() } }
    It 'ends a copy that hangs only after a yes' {
        $p = & $sleeper; Mock Read-Host { 'n' }; Stop-OtherCopy $false | Should -BeFalse; $p.HasExited | Should -BeFalse
        Mock Read-Host { '' }; Stop-OtherCopy $false | Should -BeTrue; $p.WaitForExit(5000) | Should -BeTrue
    }
    It 'never ends a program that only got the same number' {
        $p = & $sleeper; $f = Read-QueueOwner; $f.started = [DateTime]::UtcNow.AddHours(-3).ToString('o'); [IO.File]::WriteAllText($QueuePath, ($f | ConvertTo-Json)); Mock Read-Host { '' }
        $null = Stop-OtherCopy $false; $p.HasExited | Should -BeFalse; $p.Kill()
    }
}

Describe 'looking at what is there without opening it' {
    It 'never opens a finished or paused file, and still knows the sizes' {
        $script:Root = Join-Path ([IO.Path]::GetTempPath()) ([guid]::NewGuid().ToString('N')); $script:Temp = ''; $script:OldTemps = @(); $script:Places = @()
        foreach ($x in @('one', 'complete'), @('two', 'paused'), @('three', 'downloading')) {
            $d = Join-Path $script:Root $x[0]; $null = [IO.Directory]::CreateDirectory($d); [IO.File]::WriteAllText((Join-Path $d 'a'), '12345'); [IO.File]::WriteAllText((Join-Path $d 'b.partial'), '123')
            Save-Manifest $d ([pscustomobject]@{ name = $x[0]; status = $x[1]; updated = ''; downloaded = 0; files = @([pscustomobject]@{ path = 'a'; size = 5; done = $true }, [pscustomobject]@{ path = 'b'; size = 9; done = $false }) })
        }
        Mock Get-Length { 1000 }
        $by = @{}; foreach ($d in Get-Downloads) { $by[$d.Name] = $d.Have }
        $by.one | Should -Be 8; $by.two | Should -Be 8; $by.three | Should -Be 1005; Should -Invoke Get-Length -Times 1 -Exactly
        Get-ListedLength (Join-Path $script:Root 'nothing') | Should -Be 0
    }
}

Describe 'temporary files' {
    BeforeAll {
        $was = @{ Config = $ConfigPath; Queue = $QueuePath; Temp = $TempPath }
        $put = {
            param($at, $name, $status = 'paused', $source = '')
            $d = Join-Path $at (Get-SafeName $name); $null = [IO.Directory]::CreateDirectory((Join-Path $d 'sub'))
            [IO.File]::WriteAllText((Join-Path $d 'a.txt'), 'hello'); [IO.File]::WriteAllText((Join-Path $d 'sub/b.bin.partial'), '1234567'); [IO.File]::WriteAllText((Join-Path $d 'sub/b.bin.partial.aria2'), 'xx')
            Save-Manifest $d ([pscustomobject]@{ name = $name; source = $source; status = $status; updated = ''; downloaded = 12; files = @([pscustomobject]@{ path = 'a.txt'; size = 5; done = $true }, [pscustomobject]@{ path = 'sub/b.bin'; size = 20; done = ($status -eq 'complete') }) })
            $d
        }
        # Runs the clock until the deletions are over
        $run = { $n = 0; while (($script:TempJobs.Count -or $script:TempWork) -and $n++ -lt 500) { $null = Step-TempJobs; Start-Sleep -Milliseconds 20 }; $script:TempJobs.Count | Should -Be 0 }
        $saved = { @(([IO.File]::ReadAllText($args[0]) | ConvertFrom-Json).items | ForEach-Object { $_.Name }) }
        $one = { param($name) @{ temp = $script:Temp; name = (Get-SafeName $name) } }
    }
    BeforeEach {
        $base = Join-Path ([IO.Path]::GetTempPath()) ([guid]::NewGuid().ToString('N'))
        $script:Root = Join-Path $base 'main'; $script:Temp = Join-Path $base 'wait'; foreach ($d in $script:Root, $script:Temp) { $null = [IO.Directory]::CreateDirectory($d) }
        $script:ConfigPath = Join-Path $base 'config.json'; $script:QueuePath = Join-Path $base 'queue.json'; $script:TempPath = Join-Path $base 'temp.json'
        $ConfigPath = $script:ConfigPath; $QueuePath = $script:QueuePath; $TempPath = $script:TempPath
        $script:OldTemps = @(); $script:Places = @(); $script:Opt = @{}; $script:Items.Clear(); $script:Slots = @{}; $script:Job = $null; $script:HaveInfo = @{}; $script:Held.Clear(); $script:Ticked.Clear(); $script:PackNames.Clear(); $script:Finished.Clear()
        $script:TempKnown = $null; $script:TempIgnore = @(); $script:TempDue = $false; $script:TempGone.Clear(); $script:TempJobs.Clear(); $script:TempWork = $null; $script:Shared = New-Shared; $script:Going = $false; $script:QueueCopied = [DateTime]::MinValue
    }
    AfterAll { $script:Items.Clear(); $script:Slots = @{}; $script:HaveInfo = @{}; $script:Temp = ''; $script:TempKnown = $null; $script:ConfigPath = $was.Config; $script:QueuePath = $was.Queue; $script:TempPath = $was.Temp }

    It 'tells at the start what does not belong to the queue' {
        $null = & $put $script:Temp 'Godot'; $null = & $put $script:Temp 'Ghidra'; [IO.File]::WriteAllText((Join-Path $script:Temp 'loose.bin'), 'x'); $null = Add-QueueItem 'Godot' 'paused'
        Start-TempLook | Should -Be '3 in the temporary folder, 2 of them not in your queue.'
        $script:TempDue | Should -BeTrue
        $v = Get-TempView; @($v.items | Where-Object { $_.state -eq 'left' }).name | Sort-Object | Should -Be 'Ghidra', 'loose.bin'
        $g = $v.items | Where-Object { $_.name -eq 'Godot' }; $g.state | Should -Be 'paused'; $g.can | Should -BeFalse; ($v.items | Where-Object { $_.name -eq 'Ghidra' }).can | Should -BeTrue
        ($v.items | Where-Object { $_.name -eq 'Ghidra' }).have | Should -Be 12; ($v.items | Where-Object { $_.name -eq 'Ghidra' }).total | Should -Be 25
    }
    It 'asks nothing when everything belongs to the queue, or was kept on purpose' {
        $null = & $put $script:Temp 'Godot'; $null = Add-QueueItem 'Godot' 'paused'; $null = Start-TempLook; $script:TempDue | Should -BeFalse
        $null = & $put $script:Temp 'Ghidra'; $null = Start-TempLook; $script:TempDue | Should -BeTrue
        $null = Invoke-TempAction 'keep' @{ items = @(& $one 'Ghidra') }; $script:TempKnown = $null; $script:TempIgnore = @(); $null = Start-TempLook; $script:TempDue | Should -BeFalse
    }
    It 'deletes a download and takes it out of every list, also the older copy of the queue' {
        $null = & $put $script:Temp 'Godot'; $null = Add-QueueItem 'Godot' 'paused'; $null = Add-QueueItem 'Ghidra' 'paused'; $null = Start-TempLook; Save-Queue; [IO.File]::Copy($QueuePath, "$QueuePath.bak", $true); Update-HaveInfo
        $null = $script:Held.Add('Godot'); $null = $script:Ticked.Add('Godot'); $script:Finished.Add(@{ Name = 'Godot' })
        @(Find-TempTrace 'Godot' | Select-Object -Unique).Count | Should -Be 3
        $null = Remove-TempItems @(& $one 'Godot'); & $run
        [IO.Directory]::GetFileSystemEntries($script:Temp).Count | Should -Be 0
        Find-TempTrace 'Godot' | Should -BeNullOrEmpty; & $saved $QueuePath | Should -Be 'Ghidra'; & $saved "$QueuePath.bak" | Should -Be 'Ghidra'
        $script:HaveInfo.ContainsKey('Godot') | Should -BeFalse; $script:TempNote | Should -Match '^Deleted Godot, .+ freed\. Checked: gone'; $script:TempNo | Should -BeGreaterThan 0
        $script:TempKnown = $null; Read-TempRecord; $script:TempKnown.ContainsKey('Godot') | Should -BeFalse
    }
    It 'leaves a finished copy of the same download, and its place in the lists, alone' {
        $null = & $put $script:Temp 'Godot'; $done = & $put $script:Root 'Godot' 'complete'; $null = Start-TempLook
        $null = Remove-TempItems @(& $one 'Godot'); & $run; Update-HaveInfo
        [IO.File]::Exists((Join-Path $done 'a.txt')) | Should -BeTrue; $script:HaveInfo['Godot'].Status | Should -Be 'complete'; $script:TempNote | Should -Match 'Checked: gone'
    }
    It 'stops a running download first, and only then deletes' {
        $d = & $put $script:Temp 'Godot'; $null = Add-QueueItem 'Godot' 'active'; $script:Slots['Godot'] = @{ Shared = New-Shared }
        $null = Remove-TempItems @(& $one 'Godot'); $script:Slots['Godot'].Shared.Pause | Should -BeTrue; $null = Step-TempJobs; [IO.Directory]::Exists($d) | Should -BeTrue
        $script:Slots.Remove('Godot'); & $run; [IO.Directory]::Exists($d) | Should -BeFalse; Get-QueueItem 'Godot' | Should -BeNullOrEmpty
    }
    It 'keeps what was complete and moved in that very moment' {
        $d = & $put $script:Temp 'Godot'; $null = Add-QueueItem 'Godot' 'active'; $script:Slots['Godot'] = @{ Shared = New-Shared }; $null = Remove-TempItems @(& $one 'Godot')
        $to = Join-Path $script:Root 'Godot'; [IO.Directory]::Move($d, $to); $script:Slots.Remove('Godot'); & $run
        [IO.File]::Exists((Join-Path $to 'a.txt')) | Should -BeTrue; $script:TempNote | Should -Match 'so it was kept'
        $script:Slots['Ghidra'] = @{ Shared = New-Shared }; $script:Slots['Ghidra'].Shared.Moving = $true; $null = & $put $script:Temp 'Ghidra'; { Remove-TempItems @(& $one 'Ghidra') } | Should -Throw '*so it stays*'
    }
    It 'says so when another program holds the files, and loses nothing' {
        $d = & $put $script:Temp 'Godot'; $null = Add-QueueItem 'Godot' 'paused'; $lock = Lock-Folder $d
        try { $null = Remove-TempItems @(& $one 'Godot'); & $run } finally { $lock.Dispose() }
        [IO.File]::Exists((Join-Path $d 'a.txt')) | Should -BeTrue; $script:TempNote | Should -Match 'could not be deleted.*using it'
        $null = Remove-TempItems @(& $one 'Godot'); & $run; [IO.Directory]::Exists($d) | Should -BeFalse
    }
    It 'refuses every name that leads out of the temporary folder' {
        $null = & $put $script:Temp 'Godot'; $mine = & $put $script:Root 'Ghidra' 'complete'
        foreach ($n in '', '.', '..', '../main', 'a/b', 'a\b', 'C:', '_deleting-1', 'Godot.', 'Godot ') { { Resolve-TempItem $script:Temp $n } | Should -Throw }
        foreach ($s in '..', '../Ghidra', 'sub/../../x', '/etc', './a.txt', 'a:b') { { Resolve-TempItem $script:Temp 'Godot' $s } | Should -Throw }
        { Resolve-TempItem $script:Root 'Ghidra' } | Should -Throw; { Remove-TempItems @(@{ temp = $script:Root; name = 'Ghidra' }) } | Should -Throw; [IO.Directory]::Exists($mine) | Should -BeTrue
        $script:Places = @(@{ path = (Join-Path $script:Temp 'inner'); online = $false; role = 'more' }); { Resolve-TempItem $script:Temp 'inner' } | Should -Throw '*finished downloads*'
    }
    It 'deletes a link, never what it leads to' -Skip:$IsWindows {
        $mine = & $put $script:Root 'Ghidra' 'complete'; $null = & $put $script:Temp 'Godot'
        $null = New-Item -ItemType SymbolicLink -Path (Join-Path $script:Temp 'way') -Target $mine; $null = New-Item -ItemType SymbolicLink -Path (Join-Path $script:Temp 'Godot/in') -Target $mine
        { Resolve-TempItem $script:Temp 'Godot' 'in/a.txt' } | Should -Throw '*link*'
        $null = Remove-TempItems @(@{ temp = $script:Temp; name = 'way' }, (& $one 'Godot')); & $run
        [IO.File]::Exists((Join-Path $mine 'a.txt')) | Should -BeTrue; [IO.Directory]::GetFileSystemEntries($script:Temp).Count | Should -Be 0
    }
    It 'takes a download off the queue when its files were deleted outside the app, and can put it back' {
        $d = & $put $script:Temp 'Godot'; $null = Add-QueueItem 'Godot' 'paused'; $null = Add-QueueItem 'Ghidra' 'waiting'; $null = Start-TempLook; $script:TempGone.Count | Should -Be 0
        Remove-Item $d -Recurse -Force; $script:TempKnown = $null; $null = Start-TempLook
        $script:TempGone.Name | Should -Be 'Godot'; @($script:Items).Name | Should -Be 'Ghidra'; & $saved $QueuePath | Should -Be 'Ghidra'
        Close-TempGone $true | Should -Match '^1 back in the queue'; Get-QueueItem 'Godot' | Should -Not -BeNullOrEmpty; $script:TempGone.Count | Should -Be 0; Find-TempGone | Should -BeFalse
    }
    It 'never does that while the drive is away, or when the download is somewhere else' {
        $d = & $put $script:Temp 'Godot'; $null = Add-QueueItem 'Godot' 'paused'; $null = Start-TempLook
        [IO.Directory]::Move($script:Temp, "$($script:Temp)-away"); Find-TempGone | Should -BeFalse; Get-QueueItem 'Godot' | Should -Not -BeNullOrEmpty
        [IO.Directory]::Move("$($script:Temp)-away", $script:Temp); [IO.Directory]::Move($d, (Join-Path $script:Root 'Godot')); Find-TempGone | Should -BeFalse; Get-QueueItem 'Godot' | Should -Not -BeNullOrEmpty
    }
    It 'shows the files inside, and deletes one with its notes' {
        $d = & $put $script:Temp 'Godot'; $null = Add-QueueItem 'Godot' 'paused'
        $in = Get-TempFolder $script:Temp 'Godot' ''; @($in.items.name) | Should -Contain 'sub'; ($in.items | Where-Object { $_.name -eq $ManifestName }).fixed | Should -BeTrue
        @((Get-TempFolder $script:Temp 'Godot' 'sub').items).name | Should -Be 'b.bin.partial'
        Remove-TempFiles $script:Temp 'Godot' @('sub/b.bin.partial', 'a.txt') | Should -Match '^2 deleted, .+ freed\. Godot stays in the queue'
        [IO.Directory]::GetFiles((Join-Path $d 'sub')).Count | Should -Be 0; $m = Read-Manifest $d; @($m.files | Where-Object { $_.done }).Count | Should -Be 0; $m.downloaded | Should -Be 0
        { Remove-TempFiles $script:Temp 'Godot' @($ManifestName) } | Should -Throw '*record*'; $script:Slots['Godot'] = @{ Shared = New-Shared }; { Remove-TempFiles $script:Temp 'Godot' @('sub') } | Should -Throw 'Pause*'
    }
    It 'removes from the queue with or without the files' {
        $d = & $put $script:Temp 'Godot'; $null = Add-QueueItem 'Godot' 'paused'; $null = Add-QueueItem 'Ghidra' 'paused'; $null = Start-TempLook
        Test-HasTemp 'Godot' | Should -BeTrue; Test-HasTemp 'Ghidra' | Should -BeFalse
        Invoke-QueueAction 'remove' 'Godot'; [IO.Directory]::Exists($d) | Should -BeTrue
        $null = Add-QueueItem 'Godot' 'paused'; $null = Remove-WithFiles @('Godot', 'Ghidra'); & $run; [IO.Directory]::Exists($d) | Should -BeFalse; $script:Items.Count | Should -Be 0
    }
    It 'finishes at the next start what was cut off, and never lists it' {
        $d = & $put $script:Temp 'Godot'; [IO.Directory]::Move($d, (Join-Path $script:Temp '_deleting-abc')); @(Get-TempItems).Count | Should -Be 0
        $null = Start-TempLook; $script:TempDue | Should -BeFalse; & $run; [IO.Directory]::GetFileSystemEntries($script:Temp).Count | Should -Be 0
    }
    It 'puts a leftover back in the queue' {
        $null = & $put $script:Temp 'Godot'; $null = & $put $script:Temp 'not in any list'
        Invoke-TempAction 'resume' @{ items = @(& $one 'Godot') } | Should -Match '^1 back in the queue'; Get-QueueItem 'Godot' | Should -Not -BeNullOrEmpty; Test-HasTemp 'Godot' | Should -BeTrue
        { Invoke-TempAction 'resume' @{ items = @(& $one 'not in any list') } } | Should -Throw
    }
}

Describe 'the window stays quick' {
    BeforeEach {
        $script:Root = Join-Path ([IO.Path]::GetTempPath()) ([guid]::NewGuid().ToString('N')); $script:Temp = ''; $script:OldTemps = @(); $script:Places = @(); $script:Items.Clear(); $script:Slots = @{}; $script:HaveInfo = @{}; $script:DirCache = @{}; $script:ViewCache = @{}; $script:Peek = @{}; $script:Going = $true; $script:TempKnown = $null
        foreach ($n in 'Godot', 'Ghidra') { $d = Join-Path $script:Root $n; $null = [IO.Directory]::CreateDirectory($d); [IO.File]::WriteAllText((Join-Path $d 'a'), '12345'); Save-Manifest $d ([pscustomobject]@{ name = $n; status = 'complete'; updated = ''; downloaded = 5; files = @([pscustomobject]@{ path = 'a'; size = 5; done = $true }) }) }
    }
    AfterAll { $script:Items.Clear(); $script:HaveInfo = @{}; $script:ViewCache = @{}; $script:DirCache = @{}; $script:Going = $false; $script:Peek = $null }
    It 'reads the record of a finished download only once, and again when it changed' {
        @(Get-Downloads).Count | Should -Be 2
        Mock Read-Manifest { throw 'read again' }
        @(Get-Downloads | Sort-Object Name).Name | Should -Be 'Ghidra', 'Godot'; Should -Invoke Read-Manifest -Times 0 -Exactly
        [IO.File]::SetLastWriteTimeUtc((Join-Path $script:Root "Godot/$ManifestName"), [DateTime]::UtcNow.AddMinutes(-9)); { Get-Downloads } | Should -Throw 'read again'
    }
    It 'notices a finished download that was deleted, or is not complete any more' {
        $null = Get-Downloads; Remove-Item (Join-Path $script:Root 'Godot') -Recurse -Force; @(Get-Downloads).Name | Should -Be 'Ghidra'
        $d = Join-Path $script:Root 'Ghidra'; $m = Read-Manifest $d; $m.status = 'paused'; Save-Manifest $d $m; @(Get-Downloads).Status | Should -Be 'paused'
    }
    It 'works out the line of a waiting download again only when something changed' {
        foreach ($n in 'KoboldCpp', 'llama.cpp', 'ComfyUI') { $null = Add-QueueItem $n }
        $a = @(Get-QueueView); $a.State | Should -Be 'next', 'waiting', 'waiting'
        $b = @(Get-QueueView); foreach ($i in 0..2) { [object]::ReferenceEquals($a[$i], $b[$i]) | Should -BeTrue }
        (Get-QueueItem 'KoboldCpp').State = 'paused'; (Get-QueueItem 'ComfyUI').Dest = '/x'; $script:Peek['llama.cpp'] = @{ Count = 3; Total = 77; Rate = 5.0; At = 'now' }
        $c = @(Get-QueueView); $c.State | Should -Be 'paused', 'next', 'waiting'; $c[2].Dest | Should -Be '/x'; $c[1].Total | Should -Be 77; $c[1].Est | Should -Be 5
        $script:HaveInfo['ComfyUI'] = [pscustomobject]@{ Have = 4; Total = 8 }; @(Get-QueueView)[2].Done | Should -Be 4
        $script:Going = $false; @(Get-QueueView)[1].State | Should -Be 'waiting'
        (Get-QueueItem 'llama.cpp') | Add-Member -NotePropertyName SlowAt -NotePropertyValue ([DateTime]::UtcNow) -Force; (Get-QueueItem 'llama.cpp') | Add-Member -NotePropertyName SlowRate -NotePropertyValue 5000 -Force; @(Get-QueueView)[1].Note | Should -Match '^was slow'
    }
    It 'changes the order of the rows without making or moving the others' {
        $class = 'using System.Collections.Generic; public class RowList : List<object> { public int Work; public new void RemoveAt(int i) { Work++; base.RemoveAt(i); } public new void Insert(int i, object o) { Work++; base.Insert(i, o); } public new bool Remove(object o) { Work++; return base.Remove(o); } }'
        if (-not ('RowList' -as [type])) { Add-Type $class }
        $rows = @(0..9 | ForEach-Object { [pscustomobject]@{ N = $_ } }); $list = [RowList]::new(); foreach ($r in $rows) { $list.Add($r) }
        $new = [pscustomobject]@{ N = 99 }
        foreach ($case in @((1..9), 2), @((@(1..9) + 0), 2), @((@(9) + 0..8), 2), @((@(0, 2, 1) + 3..9), 2)) {
            $list.Clear(); foreach ($r in $rows) { $list.Add($r) }; $list.Work = 0
            Set-RowOrder $list @($case[0] | ForEach-Object { $rows[$_] }); $list.N | Should -Be $case[0]; $list.Work | Should -BeLessOrEqual $case[1]
        }
        Set-RowOrder $list @($new; $rows[5]; $rows[0]); $list.N | Should -Be 99, 5, 0; Set-RowOrder $list @(); $list.Count | Should -Be 0
    }
}

Describe 'descriptions of the items' {
    It 'has a text of its own for every entry of the list' { @($Models | Where-Object { $_.No -lt 5000 -and -not (Get-FamilyText $_) }).Count | Should -Be 0 }
    It 'names only programs that are in the list, or that have a link' {
        $all = @($NeedRules | ForEach-Object { $_ | Select-Object -Skip 1 }) + @($NeedModels | ForEach-Object { $_ | Select-Object -Skip 1 }) + $ChatApps + $PaintApps
        @($all | ForEach-Object { $_ -split '\|' } | Select-Object -Unique | Where-Object { -not (Get-ByName $_) -and -not $NeedLinks[$_] }) | Should -BeNullOrEmpty
    }
    It 'says something about a new find that belongs to no known family' {
        $m = [pscustomobject]@{ No = 9001; Name = 'Zzyzx One'; Source = 'someone/zzyzx-one'; Use = 'Chat'; Kind = 'model'; Files = ''; Category = 'New' }
        Get-WhatText $m | Should -Be 'A model by someone for chat.'
    }
    It 'explains the words in a name' {
        $lines = @(Get-VersionLines (Get-ByName 'Qwen4-35B abliterated GGUF Q4'))
        "$lines" | Should -Match 'removed its habit of refusing'; "$lines" | Should -Match 'GGUF: packed'; "$lines" | Should -Match 'Q4: shrunk to about a quarter'
        "$(@(Get-VersionLines (Get-ByName 'Qwen4-35B-A3B GGUF Q4')))" | Should -Match 'only 3 billion work at a time'
        @(Get-VersionLines (Get-ByName 'Ghidra')).Count | Should -Be 0
    }
    It 'marks what is here, and what still has to be fetched' {
        $script:Away = @{}; $script:Installed = @{ 'Python 3 for Windows' = $true }; $script:LlamaExe = $null
        $script:HaveInfo = @{ 'LM Studio' = [pscustomobject]@{ Status = 'complete' }; 'RMBG-2.0 (TRELLIS.2 add-on)' = [pscustomobject]@{ Status = 'paused' } }
        $chat = @(Get-NeedLines (Get-ByName 'Qwen4-35B-A3B GGUF Q4'))[0]
        $chat.ok | Should -BeTrue; $chat.items[0].name | Should -Be 'LM Studio'; $chat.items[0].mark | Should -Be 'yes'; @($chat.items | Where-Object mark -eq 'no').Count | Should -Be 0
        $need = @(Get-NeedLines (Get-ByName 'TRELLIS.2 4B')); $need.Count | Should -Be 1; $need[0].ok | Should -BeFalse
        @($need[0].items.mark) | Should -Be @('no', 'no', 'yes'); $need[0].items[2].here | Should -Be 'installed'
        $script:HaveInfo = @{}; @(Get-NeedLines (Get-ByName 'Qwen4-35B-A3B GGUF Q4'))[0].items[0].mark | Should -Be 'no'
    }
    It 'takes the first real sentences of a page' {
        $page = "---`nlicense: mit`n---`n# Big Model`n![logo](x.png) [![badge](b)](c)`n`n| a | b |`n|---|---|`n`n**Big Model** is a [small](http://x) language model that answers questions on a normal laptop. It speaks twelve languages and reads long texts without trouble.`n`n``````python`nprint(1)`n``````"
        Get-PageLead $page | Should -Be 'Big Model is a small language model that answers questions on a normal laptop. It speaks twelve languages and reads long texts without trouble.'
        (Get-PageLead ("This is a sentence that is long enough to count as one. " * 20)).Length | Should -BeLessOrEqual 324
        Get-PageLead '# Only a title' | Should -Be ''
    }
    It 'keeps the words of the maker for later' {
        $AboutPath = Join-Path $TestDrive 'about.json'; $script:MakerText = $null; $script:MakerStamp = ''
        Import-Maker; $script:MakerText['a/b'] = 'Kept.'; Save-Maker; $script:MakerText = $null; $script:MakerStamp = ''; Import-Maker
        $script:MakerText['a/b'] | Should -Be 'Kept.'
    }
}

Describe 'llama.cpp' {
    BeforeAll {
        function New-Gguf([string]$Path, $Pairs) {
            $null = [IO.Directory]::CreateDirectory((Split-Path -Parent $Path))
            $ms = [IO.MemoryStream]::new(); $w = [IO.BinaryWriter]::new($ms); $word = { param($t) $b = [Text.Encoding]::UTF8.GetBytes($t); $w.Write([uint64]$b.Length); $w.Write([byte[]]$b) }
            $w.Write([uint32]0x46554747); $w.Write([uint32]3); $w.Write([uint64]0); $w.Write([uint64]$Pairs.Count)
            foreach ($k in $Pairs.Keys) { & $word $k; $v = $Pairs[$k]; if ($v -is [string]) { $w.Write([uint32]8); & $word $v } elseif ($v -is [int]) { $w.Write([uint32]4); $w.Write([uint32]$v) } else { $w.Write([uint32]9); $w.Write([uint32]8); $w.Write([uint64]$v.Count); foreach ($x in $v) { & $word $x } } }
            $w.Flush(); [IO.File]::WriteAllBytes($Path, $ms.ToArray())
        }
        function New-Item2([string]$Name, $Files, [bool]$Packed) { $d = Join-Path $LRoot (Get-SafeName $Name); $null = [IO.Directory]::CreateDirectory($d); foreach ($k in $Files.Keys) { New-Gguf (Join-Path $d $k) $Files[$k] }; [pscustomobject]@{ Name = $Name; Status = 'complete'; Folder = $d; Packed = $Packed } }
        $chat = [ordered]@{ 'general.architecture' = 'qwen3'; 'general.type' = 'model' }
    }
    BeforeEach {
        $LRoot = Join-Path $TestDrive ([guid]::NewGuid().ToString('N')); $null = [IO.Directory]::CreateDirectory($LRoot)
        $LlamaIni = Join-Path $LRoot 'list.ini'; $LlamaPath = Join-Path $LRoot 'list.json'
    }
    It 'reads what a GGUF file is, also when its word list comes first' {
        New-Gguf "$LRoot/a.gguf" ([ordered]@{ 'tokenizer.ggml.tokens' = @('a', 'b'); 'general.architecture' = 'llama' }); (Read-GgufInfo "$LRoot/a.gguf").arch | Should -Be 'llama'
        [IO.File]::WriteAllText("$LRoot/b.gguf", 'not a model'); (Read-GgufInfo "$LRoot/b.gguf").ok | Should -BeFalse
    }
    It 'lists every model with its place, its parts and its picture file' {
        $items = @((New-Item2 'Eyes' ([ordered]@{ 'deep/m-Q4.gguf' = $chat; 'mmproj-F32.gguf' = $chat; 'mmproj-BF16.gguf' = $chat })), (New-Item2 'Parts' ([ordered]@{ 'x-00002-of-00002.gguf' = $chat; 'x-00001-of-00002.gguf' = $chat })))
        (Update-LlamaList $items @($LRoot)).Text | Should -Be '2 models are in the llama.cpp list.'
        $ini = Read-LlamaIni; Get-IniValue $ini['Eyes'] 'model' | Should -Be ([IO.Path]::Combine($items[0].Folder, 'deep', 'm-Q4.gguf')); Get-IniValue $ini['Eyes'] 'mmproj' | Should -BeLike '*mmproj-BF16.gguf'
        Get-IniValue $ini['Parts'] 'model' | Should -BeLike '*x-00001-of-00002.gguf'
        [IO.File]::ReadAllBytes($LlamaIni)[0] | Should -Be 59    # no byte order mark: llama.cpp refuses the file with one
    }
    It 'leaves out what llama.cpp cannot open, and says why' {
        $items = @((New-Item2 'Paint' @{ 'f.gguf' = @{ 'general.architecture' = 'flux' } }), (New-Item2 'Half' @{ 'x-00001-of-00003.gguf' = $chat }), (New-Item2 'Raw' @{}), (New-Item2 'Zipped' @{} $true), (New-Item2 'Add' @{ 'l.gguf' = [ordered]@{ 'general.architecture' = 'llama'; 'general.type' = 'adapter' } }), (New-Item2 'Odd' @{ 'a#b.gguf' = $chat }))
        $null = Update-LlamaList $items @($LRoot); $s = Read-LlamaState; @($s.rows).Count | Should -Be 0
        $why = @{}; foreach ($l in $s.left) { $why[$l.name] = $l.why }
        $why.Paint | Should -Match 'ComfyUI'; $why.Half | Should -Be 'Only 1 of its 3 parts are here.'; $why.Raw | Should -Match 'Not a GGUF model'; $why.Zipped | Should -Match 'Unpack it'; $why.Add | Should -Match 'add-on'; $why.Odd | Should -Match 'cannot read'
    }
    It 'sets search models up as such' {
        $null = Update-LlamaList @(New-Item2 'Find' @{ 'e.gguf' = [ordered]@{ 'general.architecture' = 'qwen3'; 'qwen3.pooling_type' = 3 } }) @($LRoot); Get-IniValue (Read-LlamaIni)['Find'] 'embeddings' | Should -Be 'true'
    }
    It 'keeps your own lines and models, and drops what is gone' {
        $a = New-Item2 'One' @{ 'a.gguf' = $chat }; $b = New-Item2 'Two' @{ 'b.gguf' = $chat }; $null = Update-LlamaList @($a, $b) @($LRoot)
        [IO.File]::WriteAllText($LlamaIni, [IO.File]::ReadAllText($LlamaIni).Replace("[One]`n", "[*]`nctx-size = 8192`n`n[One]`ntemp = 0.5`n") + "`n[Mine]`nmodel = /elsewhere/m.gguf`n")
        (Update-LlamaList @($a) @($LRoot)).Text | Should -Be '1 model is in the llama.cpp list (1 gone).'
        $ini = Read-LlamaIni; @($ini.Keys) | Should -Be @('*', 'One', 'Mine'); Get-IniValue $ini['*'] 'ctx-size' | Should -Be '8192'; Get-IniValue $ini['One'] 'temp' | Should -Be '0.5'
        $before = [IO.File]::ReadAllText($LlamaIni); $null = Update-LlamaList @($a) @($LRoot); [IO.File]::ReadAllText($LlamaIni) | Should -Be $before
    }
    It 'gives every model a name that the list allows' {
        $null = Update-LlamaList @(New-Item2 'A [b]: c' ([ordered]@{ 'q4.gguf' = $chat; 'q8.gguf' = $chat })) @($LRoot); @((Read-LlamaIni).Keys) | Should -Be @('A (b) - c, q4', 'A (b) - c, q8')
    }
    It 'can only be reached from this PC, and not by other web sites' {
        $a = Get-LlamaArguments 9931; $a[$a.IndexOf('--host') + 1] | Should -Be '127.0.0.1'; $a[$a.IndexOf('--cors-origins') + 1] | Should -Be 'localhost'; $a[$a.IndexOf('--models-max') + 1] | Should -Be '1'
    }
    It 'prefers a copy for the graphics card, then the newest' {
        Mock Find-Llama { [pscustomobject]@{ path = 'c'; gpu = ''; build = 9000 }, [pscustomobject]@{ path = 'a'; gpu = 'graphics card'; build = 100 }, [pscustomobject]@{ path = 'b'; gpu = 'graphics card'; build = 200 } }
        (Select-Llama).path | Should -Be 'b'
    }
    It 'does not take another program for llama.cpp' { Get-LlamaProcess @{ pid = $PID; started = "$((Get-Process -Id $PID).StartTime.ToUniversalTime().Ticks)" } | Should -BeNullOrEmpty }
    It 'accepts only its own words from the page' { { Request-Llama 'format' } | Should -Throw }
}
