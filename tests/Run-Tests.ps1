$ErrorActionPreference = 'Stop'

$repoRoot = Split-Path -Parent $PSScriptRoot
$commonPs1 = Join-Path $repoRoot 'src\Common.ps1'

$script:fails = 0
function Check([string]$Name, [bool]$Ok) {
    if ($Ok) { Write-Output "PASS $Name" } else { Write-Output "FAIL $Name"; $script:fails++ }
}
function TryCheck([string]$Name, [scriptblock]$Body) {
    try { Check $Name ([bool](& $Body)) }
    catch { Write-Output "FAIL $Name (exception: $($_.Exception.Message))"; $script:fails++ }
}
function SkipCheck([string]$Name, [string]$Reason) {
    Write-Output "SKIP $Name ($Reason)"
}

if (-not (Test-Path -LiteralPath $commonPs1)) {
    Write-Output 'FAIL src/Common.ps1 is missing'
    exit 1
}

. $commonPs1

TryCheck 'error 691 -> Auth'       { (Get-RasErrorKind 691) -eq 'Auth' }
TryCheck 'error 651 -> Transient'  { (Get-RasErrorKind 651) -eq 'Transient' }
TryCheck 'error 0 -> Ok'           { (Get-RasErrorKind 0) -eq 'Ok' }
TryCheck 'retry delays 1..6'       { ((1..6 | ForEach-Object { Get-RasRetryDelay $_ }) -join ',') -eq '1,2,4,8,16,32' }
TryCheck 'retry delay cap 60'      { (Get-RasRetryDelay 10) -eq 60 }
TryCheck 'link check returns bool' { (Test-PhysicalLinkUp) -is [bool] }

$dpapiAvailable = $false
try {
    $null = [System.Security.Cryptography.ProtectedData]::Protect(
        [byte[]](1,2,3), $null, [System.Security.Cryptography.DataProtectionScope]::CurrentUser)
    $dpapiAvailable = $true
} catch { }

if ($dpapiAvailable) {
    TryCheck 'DPAPI roundtrip' {
        $protected = Protect-AppString 'hello-dpapi'
        (Unprotect-AppString $protected) -eq 'hello-dpapi'
    }
} else {
    SkipCheck 'DPAPI roundtrip' 'DPAPI needs a normal interactive user profile (not available in this sandbox)'
}

TryCheck 'PPPoE entry detection from PBK' {
    $pbk = Join-Path $env:TEMP ('pbktest_' + [guid]::NewGuid().ToString('N') + '.pbk')
    $text = "[Test PPPoE]`r`nDevice=WAN Miniport (PPPOE)`r`nDEVICE=PPPoE`r`n`r`n[Not PPPoE]`r`nDevice=Some Modem`r`n"
    [System.IO.File]::WriteAllText($pbk, $text, (New-Object System.Text.UTF8Encoding($false)))
    try {
        $names = @(Get-PppoeConnections -PbkPath $pbk)
        ($names.Count -eq 1) -and ($names[0] -eq 'Test PPPoE')
    } finally {
        Remove-Item -LiteralPath $pbk -Force -ErrorAction SilentlyContinue
    }
}

if ($dpapiAvailable) {
    TryCheck 'config save/load with DPAPI password' {
        $tmp = Join-Path $env:TEMP ('appcfg_' + [guid]::NewGuid().ToString('N'))
        New-Item -ItemType Directory -Force -Path $tmp | Out-Null
        try {
            $script:AppDataDir = $tmp
            $script:ConfigPath = Join-Path $tmp 'config.json'
            $script:LogPath = Join-Path $tmp 'manager.log'
            $cfg = [pscustomobject]@{
                version           = 1
                connectionName    = 'TestConn'
                userName          = 'user'
                passwordProtected = (Protect-AppString 'secret')
                modes             = [pscustomobject]@{ boot = $true; watchdog = $false; wake = $false }
            }
            Save-AppConfig -Config $cfg
            $loaded = Get-AppConfig
            ($loaded.connectionName -eq 'TestConn') -and
            ((Unprotect-AppString $loaded.passwordProtected) -eq 'secret') -and
            ([bool]$loaded.modes.boot)
        } finally {
            Remove-Item -LiteralPath $tmp -Recurse -Force -ErrorAction SilentlyContinue
        }
    }
} else {
    SkipCheck 'config save/load with DPAPI password' 'DPAPI needs a normal interactive user profile (not available in this sandbox)'
}

TryCheck 'boot task xml' {
    $x = [xml](New-ModeTaskXml -Mode boot)
    (@($x.Task.Triggers.LogonTrigger).Count -eq 1) -and ($x.Task.Actions.Exec.Arguments -match '^DialOnce$')
}

TryCheck 'watchdog task xml' {
    $x = [xml](New-ModeTaskXml -Mode watchdog)
    (@($x.Task.Triggers.LogonTrigger).Count -eq 1) -and ($x.Task.Actions.Exec.Arguments -match '^Watchdog$')
}

TryCheck 'wake task xml has 131/107/507' {
    $x = [xml](New-ModeTaskXml -Mode wake)
    if (@($x.Task.Triggers.EventTrigger).Count -ne 3) { return $false }
    $subs = (@($x.Task.Triggers.EventTrigger) | ForEach-Object { $_.Subscription }) -join ' '
    ($subs -match '131') -and ($subs -match '107') -and ($subs -match '507')
}

TryCheck 'exact connection name and online guard' {
    function Get-RasdialText { "Connected to" + [Environment]::NewLine + "Home (2)" }
    function Invoke-RasDialCore { throw 'must not dial while online' }
    $result = Invoke-RasDial -ConnectionName 'Home (2)' -CleanupFirst
    $result.Kind -eq 'AlreadyOnline' -and !(Test-PppoeOnline 'Home')
}

TryCheck 'tasks use the installed windowless launcher' {
    foreach ($mode in 'boot','watchdog','wake') {
        $xml = [xml](New-ModeTaskXml $mode)
        if ($xml.Task.Actions.Exec.Command -ne (Join-Path $script:ScriptRoot 'AutoPPPoE.exe')) { return $false }
    }
    return $true
}

TryCheck 'bogus entry dial fails with code' {
    $r = Invoke-RasDial -ConnectionName 'DefinitelyNotARealConnectionXyz' -UserName 'x' -Password 'y' -TimeoutSeconds 15
    (-not $r.Success) -and ($r.Code -ne 0)
}

TryCheck 'install copies application files' {
    $saved = @{
        AppDataDir = $script:AppDataDir; ScriptRoot = $script:ScriptRoot
        DialOncePs1 = $script:DialOncePs1; WatchdogPs1 = $script:WatchdogPs1
        WakeReconnectPs1 = $script:WakeReconnectPs1; TaskHelperPs1 = $script:TaskHelperPs1
        ConfigPath = $script:ConfigPath; LogPath = $script:LogPath
    }
    $tmp = Join-Path $env:TEMP ('appinstall_' + [guid]::NewGuid().ToString('N'))
    try {
        $script:AppDataDir = $tmp
        $script:ConfigPath = Join-Path $tmp 'config.json'
        $script:LogPath = Join-Path $tmp 'manager.log'
        Install-AppFiles
        $exe = Join-Path $tmp 'app\AutoPPPoE.exe'
        if (!(Test-Path $exe)) { return $false }
        if ((Start-Process $exe -ArgumentList Invalid -PassThru -Wait).ExitCode -ne 2) { return $false }
        Install-AppFiles
        (Test-Path -LiteralPath (Join-Path $tmp 'app\Common.ps1')) -and
        (Test-Path -LiteralPath (Join-Path $tmp 'app\Manager.ps1')) -and
        ($script:ScriptRoot -eq (Join-Path $tmp 'app'))
    } finally {
        Remove-Item -LiteralPath $tmp -Recurse -Force -ErrorAction SilentlyContinue
        $script:AppDataDir = $saved.AppDataDir; $script:ScriptRoot = $saved.ScriptRoot
        $script:DialOncePs1 = $saved.DialOncePs1; $script:WatchdogPs1 = $saved.WatchdogPs1
        $script:WakeReconnectPs1 = $saved.WakeReconnectPs1; $script:TaskHelperPs1 = $saved.TaskHelperPs1
        $script:ConfigPath = $saved.ConfigPath; $script:LogPath = $saved.LogPath
    }
}

Write-Output "FAILCOUNT=$script:fails"
if ($script:fails -gt 0) { exit 1 } else { exit 0 }
