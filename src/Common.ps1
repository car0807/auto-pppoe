# Common.ps1 - shared helpers for AutoPPPoE.
# Dot-source from Manager.ps1 / DialOnce.ps1 / Watchdog.ps1 / WakeReconnect.ps1 / TaskHelper.ps1 / Uninstall.ps1

$script:AppName       = 'AutoPPPoE'
$script:AppVersion    = '1.1.0'
$script:SourceRoot    = $PSScriptRoot
$script:ScriptRoot    = $PSScriptRoot
$script:AppDataDir    = Join-Path $env:LOCALAPPDATA $script:AppName
$script:ConfigPath    = Join-Path $script:AppDataDir 'config.json'
$script:LogPath       = Join-Path $script:AppDataDir 'manager.log'
$script:MaxLogBytes   = 5MB

$script:DialOncePs1      = Join-Path $script:ScriptRoot 'DialOnce.ps1'
$script:WatchdogPs1      = Join-Path $script:ScriptRoot 'Watchdog.ps1'
$script:WakeReconnectPs1 = Join-Path $script:ScriptRoot 'WakeReconnect.ps1'
$script:TaskHelperPs1    = Join-Path $script:ScriptRoot 'TaskHelper.ps1'

$script:TaskNames = @{
    boot     = 'AutoPPPoE-Boot'
    watchdog = 'AutoPPPoE-Watchdog'
    wake     = 'AutoPPPoE-WakeReconnect'
}

$script:GBK       = [System.Text.Encoding]::GetEncoding(936)
$script:UTF8NoBom = New-Object System.Text.UTF8Encoding($false)
$script:UTF8Bom   = New-Object System.Text.UTF8Encoding($true)

Add-Type -AssemblyName System.Security -ErrorAction SilentlyContinue
Add-Type -AssemblyName System.Windows.Forms -ErrorAction SilentlyContinue
Add-Type -AssemblyName System.Drawing -ErrorAction SilentlyContinue

function Write-AppLog {
    param([string]$Message)
    try {
        New-Item -ItemType Directory -Force -Path $script:AppDataDir | Out-Null
        if ((Test-Path -LiteralPath $script:LogPath) -and ((Get-Item -LiteralPath $script:LogPath).Length -gt $script:MaxLogBytes)) {
            if (Test-Path -LiteralPath ($script:LogPath + '.old')) {
                Remove-Item -LiteralPath ($script:LogPath + '.old') -Force -ErrorAction SilentlyContinue
            }
            Rename-Item -LiteralPath $script:LogPath -NewName ($script:LogPath + '.old') -Force -ErrorAction SilentlyContinue
        }
        if (-not (Test-Path -LiteralPath $script:LogPath)) {
            [System.IO.File]::WriteAllText($script:LogPath, '', $script:UTF8Bom)
        }
        $line = '[' + (Get-Date -Format 'yyyy-MM-dd HH:mm:ss') + '] ' + $Message + [Environment]::NewLine
        [System.IO.File]::AppendAllText($script:LogPath, $line, $script:UTF8NoBom)
    } catch {
        # Logging must never break the caller.
    }
}

function Protect-AppString {
    param([string]$Plain)
    if ([string]::IsNullOrEmpty($Plain)) { return '' }
    try {
        $bytes = [System.Text.Encoding]::UTF8.GetBytes($Plain)
        $protected = [System.Security.Cryptography.ProtectedData]::Protect(
            $bytes, $null, [System.Security.Cryptography.DataProtectionScope]::CurrentUser)
        return [Convert]::ToBase64String($protected)
    } catch {
        throw '无法使用 Windows DPAPI 加密密码，请在本机正常登录的用户会话中重试。'
    }
}

function Unprotect-AppString {
    param([string]$Protected)
    if ([string]::IsNullOrEmpty($Protected)) { return '' }
    try {
        $bytes = [Convert]::FromBase64String($Protected)
        $plain = [System.Security.Cryptography.ProtectedData]::Unprotect(
            $bytes, $null, [System.Security.Cryptography.DataProtectionScope]::CurrentUser)
        return [System.Text.Encoding]::UTF8.GetString($plain)
    } catch {
        throw '无法解密保存的密码（可能不是同一 Windows 用户），请重新运行安装向导输入密码。'
    }
}

function Save-AppConfig {
    param([object]$Config)
    New-Item -ItemType Directory -Force -Path $script:AppDataDir | Out-Null
    $json = $Config | ConvertTo-Json -Depth 5
    [System.IO.File]::WriteAllText($script:ConfigPath, $json, $script:UTF8NoBom)
}

function Get-AppConfig {
    if (-not (Test-Path -LiteralPath $script:ConfigPath)) { return $null }
    try {
        return (Get-Content -LiteralPath $script:ConfigPath -Raw -Encoding UTF8 | ConvertFrom-Json)
    } catch {
        return $null
    }
}

function Test-AppConfigured {
    $cfg = Get-AppConfig
    return [bool]($cfg -and $cfg.connectionName -and $cfg.userName -and $cfg.passwordProtected)
}

function Set-AppModeState {
    param([string]$Mode, [bool]$Enabled)
    $cfg = Get-AppConfig
    if (-not $cfg) { return }
    if (-not $cfg.modes) {
        $cfg | Add-Member -NotePropertyName modes -NotePropertyValue ([pscustomobject]@{ boot = $false; watchdog = $false; wake = $false })
    }
    $prop = $cfg.modes.PSObject.Properties[$Mode]
    if ($prop) { $prop.Value = $Enabled }
    Save-AppConfig -Config $cfg
}

function Get-DialCredential {
    $cfg = Get-AppConfig
    if (-not $cfg) { return $null }
    return [pscustomobject]@{
        ConnectionName = $cfg.connectionName
        UserName       = $cfg.userName
        Password       = (Unprotect-AppString $cfg.passwordProtected)
    }
}

function Get-PppoeConnections {
    param([string[]]$PbkPath)
    if (-not $PbkPath -or $PbkPath.Count -eq 0) {
        $PbkPath = @(
            (Join-Path $env:APPDATA 'Microsoft\Network\Connections\Pbk\rasphone.pbk'),
            (Join-Path $env:ProgramData 'Microsoft\Network\Connections\Pbk\rasphone.pbk'),
            (Join-Path $env:ProgramData 'Microsoft\Network\Connections\Pbk\rasphone.pbk')
        ) | Select-Object -Unique
    }
    $names = New-Object System.Collections.Generic.List[string]
    $utf8Strict = New-Object System.Text.UTF8Encoding($false, $true)
    foreach ($path in $PbkPath) {
        if (-not (Test-Path -LiteralPath $path)) { continue }
        $bytes = [System.IO.File]::ReadAllBytes($path)
        $text = $null
        if ($bytes.Length -ge 2 -and $bytes[0] -eq 0xFF -and $bytes[1] -eq 0xFE) {
            $text = [System.Text.Encoding]::Unicode.GetString($bytes)
        } elseif ($bytes.Length -ge 2 -and $bytes[0] -eq 0xFE -and $bytes[1] -eq 0xFF) {
            $text = [System.Text.Encoding]::BigEndianUnicode.GetString($bytes)
        } else {
            try { $text = $utf8Strict.GetString($bytes) }
            catch { $text = $script:GBK.GetString($bytes) }
        }
        foreach ($m in [regex]::Matches($text, '(?ms)^\[([^\]\r\n]+)\](.*?)(?=^\[|\z)')) {
            $name = $m.Groups[1].Value.Trim()
            $body = $m.Groups[2].Value
            if ($body -match '(?im)^\s*(DEVICE\s*=\s*PPPoE|Device\s*=\s*WAN Miniport \(PPPOE\))') {
                if (-not $names.Contains($name)) { $names.Add($name) }
            }
        }
    }
    return $names.ToArray()
}

function Get-RasErrorKind {
    param([int]$Code)
    if ($Code -eq 0) { return 'Ok' }
    $authCodes = @(691,646,647,648,649,709,623,703,692)
    if ($authCodes -contains $Code) { return 'Auth' }
    return 'Transient'
}

function Get-RasErrorMessage {
    param([int]$Code)
    $map = @{
        0 = '连接成功'; 619 = '端口已断开或未打开'; 623 = '找不到指定的拨号连接'; 638 = '拨号超时';
        646 = '账号在当前时段不可用'; 647 = '账号已被禁用'; 648 = '密码已过期'; 649 = '账号没有拨入权限';
        651 = '调制解调器/线路报告错误'; 678 = '拨号无应答'; 691 = '用户名或密码错误，或账号已被占用';
        692 = '调制解调器无响应'; 703 = '拨号参数错误'; 709 = '域设置错误'; 718 = '等待超时';
        720 = '无法建立连接（端口被占用或协议异常）'; 797 = '找不到调制解调器'
    }
    if ($map.ContainsKey($Code)) { return $map[$Code] }
    return "RAS 错误 $Code"
}

function Get-RasRetryDelay {
    param([int]$Attempt, [int]$MaxDelaySeconds = 60)
    if ($Attempt -lt 1) { $Attempt = 1 }
    $delay = [math]::Pow(2, $Attempt - 1)
    if ($delay -gt $MaxDelaySeconds) { return $MaxDelaySeconds }
    return [int]$delay
}

function Test-PhysicalLinkUp {
    try {
        $adapters = Get-NetAdapter -Physical -ErrorAction Stop | Where-Object { $_.Status -eq 'Up' }
        if (-not $adapters) { return $false }
        return [bool]($adapters | Where-Object { $_.PhysicalMediaType -like '802.3*' })
    } catch {
        return $true
    }
}

function Get-RasdialText {
    $psi=New-Object Diagnostics.ProcessStartInfo
    $psi.FileName=Join-Path $env:windir 'System32\rasdial.exe'
    $psi.UseShellExecute=$false
    $psi.CreateNoWindow=$true
    $psi.RedirectStandardOutput=$true
    $p=[Diagnostics.Process]::Start($psi)
    try {
        $ms=New-Object IO.MemoryStream
        $read=$p.StandardOutput.BaseStream.CopyToAsync($ms)
        if (!$p.WaitForExit(8000)) { $p.Kill(); throw '无法查询宽带状态' }
        $read.Wait()
        $bytes=$ms.ToArray()
        @($script:GBK.GetString($bytes),$script:UTF8NoBom.GetString($bytes),[Text.Encoding]::Unicode.GetString($bytes))
    } finally { if ($ms) { $ms.Dispose() }; $p.Dispose() }
}

function Test-PppoeOnline {
    param([string]$ConnectionName)
    if (-not $ConnectionName) { return $false }
    foreach ($text in (Get-RasdialText)) {
        if ($text -match ('(?m)^\s*' + [regex]::Escape($ConnectionName) + '\s*$')) { return $true }
    }
    return $false
}

function Clear-RasSession {
    param([string]$ConnectionName)
    if (-not $ConnectionName) { return }
    try {
        $psi = New-Object System.Diagnostics.ProcessStartInfo
        $psi.FileName = Join-Path $env:WINDIR 'System32\rasdial.exe'
        $psi.Arguments = '"' + $ConnectionName + '" /disconnect'
        $psi.UseShellExecute = $false
        $psi.CreateNoWindow = $true
        $psi.RedirectStandardOutput = $true
        $psi.RedirectStandardError = $true
        $proc = [System.Diagnostics.Process]::Start($psi)
        if (-not $proc.WaitForExit(15000)) { try { $proc.Kill() } catch { } }
        $proc.Dispose()
    } catch {
        # Best effort only.
    }
    Start-Sleep -Milliseconds 800
}

function Invoke-RasDialCore {
    param(
        [string]$ConnectionName,
        [string]$UserName,
        [string]$Password,
        [int]$TimeoutSeconds = 60,
        [switch]$CleanupFirst
    )
    if (-not $ConnectionName -or -not $UserName -or -not $Password) {
        return [pscustomobject]@{
            Success = $false; Code = 1; Kind = 'Auth'
            Message = '缺少连接名、用户名或密码'; Seconds = 0
        }
    }
    if ($CleanupFirst) { Clear-RasSession -ConnectionName $ConnectionName }

    $started = Get-Date
    $proc = $null
    $code = 1
    $message = ''
    try {
        $psi = New-Object System.Diagnostics.ProcessStartInfo
        $psi.FileName = Join-Path $env:WINDIR 'System32\rasdial.exe'
        $psi.Arguments = '"' + $ConnectionName + '" "' + $UserName + '" "' + $Password + '"'
        $psi.UseShellExecute = $false
        $psi.CreateNoWindow = $true
        $psi.RedirectStandardOutput = $true
        $psi.RedirectStandardError = $true
        $proc = [System.Diagnostics.Process]::Start($psi)
        $timeoutMs = [math]::Max(5, $TimeoutSeconds) * 1000
        if (-not $proc.WaitForExit($timeoutMs)) {
            try { $proc.Kill() } catch { }
            $code = 638
            $message = '拨号超时（已取消本次尝试）'
        } else {
            $code = [int]$proc.ExitCode
            $message = Get-RasErrorMessage $code
        }
    } catch {
        $code = 1
        $message = '无法启动 rasdial：' + $_.Exception.Message
    } finally {
        if ($proc) { try { $proc.Dispose() } catch { } }
    }
    $elapsed = [int]((Get-Date) - $started).TotalSeconds
    return [pscustomobject]@{
        Success = ($code -eq 0)
        Code    = $code
        Kind    = (Get-RasErrorKind $code)
        Message = $message
        Seconds = $elapsed
    }
}

function Invoke-AppDial {
    param([int]$TimeoutSeconds = 60, [switch]$CleanupFirst)
    $cred = Get-DialCredential
    if (-not $cred) {
        return [pscustomobject]@{
            Success = $false; Code = 1; Kind = 'Auth'
            Message = '尚未完成账号设置，请先运行安装向导'; Seconds = 0
        }
    }
    return Invoke-RasDial -ConnectionName $cred.ConnectionName -UserName $cred.UserName -Password $cred.Password -TimeoutSeconds $TimeoutSeconds -CleanupFirst:$CleanupFirst
}

function Show-AppNotification {
    param([string]$Title, [string]$Text)
    try {
        $icon = New-Object System.Windows.Forms.NotifyIcon
        $icon.Text = 'AutoPPPoE'
        $icon.Icon = [System.Drawing.SystemIcons]::Warning
        $icon.BalloonTipIcon = [System.Windows.Forms.ToolTipIcon]::Warning
        $icon.BalloonTipTitle = $Title
        $icon.BalloonTipText = $Text
        $icon.Visible = $true
        $icon.ShowBalloonTip(15000)
        Start-Sleep -Seconds 8
        $icon.Dispose()
    } catch {
        Write-AppLog "notification failed: $_"
    }
}

function Test-WatchdogRunning {
    param([string]$Path = $script:WatchdogPs1)
    try {
        $procs = Get-CimInstance Win32_Process -Filter "Name='powershell.exe'" -ErrorAction Stop
        return [bool]($procs | Where-Object { $_.CommandLine -and $_.CommandLine.Contains($Path) })
    } catch {
        return $false
    }
}

function Stop-WatchdogProcess {
    param([string]$Path = $script:WatchdogPs1)
    try {
        $procs = Get-CimInstance Win32_Process -Filter "Name='powershell.exe'" -ErrorAction Stop
        $procs | Where-Object { $_.CommandLine -and $_.CommandLine.Contains($Path) } | ForEach-Object {
            Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue
        }
    } catch {
        # Nothing to stop.
    }
}

function New-ModeTaskXml {
    param([ValidateSet('boot','watchdog','wake')][string]$Mode)
    $command = [Security.SecurityElement]::Escape((Join-Path $script:ScriptRoot 'AutoPPPoE.exe'))
    $arguments = switch ($Mode) {
        boot { 'DialOnce' }
        watchdog { 'Watchdog' }
        wake { 'WakeReconnect' }
    }
    $userId = [Security.SecurityElement]::Escape($env:USERDOMAIN + '\' + $env:USERNAME)

    if ($Mode -eq 'wake') {
        $specs = @(
            @{ Provider = 'Microsoft-Windows-Kernel-Power'; Id = 131 },
            @{ Provider = 'Microsoft-Windows-Kernel-Power'; Id = 107 },
            @{ Provider = 'Power-Troubleshooter'; Id = 507 }
        )
        $triggerXml = foreach ($spec in $specs) {
            $select = "*[System[Provider[@Name='$($spec.Provider)'] and EventID=$($spec.Id)]]"
            $queryList = '<QueryList><Query Id="0" Path="System"><Select Path="System">' + $select + '</Select></Query></QueryList>'
            $subscription = $queryList.Replace('&','&amp;').Replace('<','&lt;').Replace('>','&gt;')
            @"
    <EventTrigger>
      <Enabled>true</Enabled>
      <Subscription>$subscription</Subscription>
    </EventTrigger>
"@
        }
        $triggers = $triggerXml -join "`r`n"
        $limit = 'PT10M'
        $restart = @"
    <RestartOnFailure>
      <Interval>PT1M</Interval>
      <Count>3</Count>
    </RestartOnFailure>
"@
    } else {
        $delay = if ($Mode -eq 'boot') { 'PT10S' } else { 'PT20S' }
        $triggers = @"
    <LogonTrigger>
      <Enabled>true</Enabled>
      <UserId>$userId</UserId>
      <Delay>$delay</Delay>
    </LogonTrigger>
"@
        $limit = if ($Mode -eq 'watchdog') { 'PT0S' } else { 'PT5M' }
        $restart = ''
    }

    return @"
<?xml version="1.0" encoding="UTF-16"?>
<Task version="1.2" xmlns="http://schemas.microsoft.com/windows/2004/02/mit/task">
  <RegistrationInfo>
    <Description>AutoPPPoE $Mode task</Description>
  </RegistrationInfo>
  <Triggers>
$triggers
  </Triggers>
  <Principals>
    <Principal id="Author">
      <UserId>$userId</UserId>
      <LogonType>InteractiveToken</LogonType>
      <RunLevel>LeastPrivilege</RunLevel>
    </Principal>
  </Principals>
  <Settings>
    <MultipleInstancesPolicy>IgnoreNew</MultipleInstancesPolicy>
    <DisallowStartIfOnBatteries>false</DisallowStartIfOnBatteries>
    <StopIfGoingOnBatteries>false</StopIfGoingOnBatteries>
    <AllowHardTerminate>true</AllowHardTerminate>
    <StartWhenAvailable>false</StartWhenAvailable>
    <RunOnlyIfNetworkAvailable>false</RunOnlyIfNetworkAvailable>
    <Enabled>true</Enabled>
    <ExecutionTimeLimit>$limit</ExecutionTimeLimit>
$restart
  </Settings>
  <Actions Context="Author">
    <Exec>
      <Command>$command</Command>
      <Arguments>$arguments</Arguments>
    </Exec>
  </Actions>
</Task>
"@
}

function Register-ModeTask {
    param([ValidateSet('boot','watchdog','wake')][string]$Mode)
    Import-Module ScheduledTasks -ErrorAction Stop
    $xml = New-ModeTaskXml -Mode $Mode
    Register-ScheduledTask -TaskName $script:TaskNames[$Mode] -Xml $xml -Force -ErrorAction Stop | Out-Null
    Write-AppLog "task registered: $Mode"
}

function Unregister-ModeTask {
    param([ValidateSet('boot','watchdog','wake')][string]$Mode)
    Import-Module ScheduledTasks -ErrorAction Stop
    $task = Get-ScheduledTask -TaskName $script:TaskNames[$Mode] -ErrorAction SilentlyContinue
    if ($task) {
        Unregister-ScheduledTask -TaskName $script:TaskNames[$Mode] -Confirm:$false -ErrorAction Stop
    }
    Write-AppLog "task removed: $Mode"
}

function Test-ModeTaskEnabled {
    param([ValidateSet('boot','watchdog','wake')][string]$Mode)
    try {
        $task = Get-ScheduledTask -TaskName $script:TaskNames[$Mode] -ErrorAction Stop
        return ($task.State -ne 'Disabled')
    } catch {
        return $false
    }
}

function Get-ShortcutPath {
    return (Join-Path ([Environment]::GetFolderPath('Desktop')) 'AutoPPPoE.lnk')
}

function New-AppShortcut {
    $ws = New-Object -ComObject WScript.Shell
    $lnk = $ws.CreateShortcut((Get-ShortcutPath))
    $lnk.TargetPath = Join-Path $script:ScriptRoot 'AutoPPPoE.exe'
    $lnk.Arguments = 'Manager'
    $lnk.WorkingDirectory = $script:ScriptRoot
    $lnk.Description = 'AutoPPPoE 宽带拨号助手'
    $lnk.Save()
}

function Remove-AppShortcut {
    $path = Get-ShortcutPath
    if (Test-Path -LiteralPath $path) {
        Remove-Item -LiteralPath $path -Force -ErrorAction SilentlyContinue
    }
}

function Install-AppFiles {
    $installDir = Join-Path $script:AppDataDir 'app'
    New-Item -ItemType Directory -Force -Path $installDir | Out-Null
    $exe = Join-Path $installDir 'AutoPPPoE.exe'
    if ($script:SourceRoot -ne $installDir) {
        $compiler = Join-Path ([Runtime.InteropServices.RuntimeEnvironment]::GetRuntimeDirectory()) 'csc.exe'
        $source = Join-Path $script:SourceRoot 'Launcher.cs'
        $tempExe = Join-Path $installDir ([guid]::NewGuid().ToString() + '.exe')
        try {
            & $compiler /nologo /target:winexe "/out:$tempExe" $source | Out-Null
            if ($LASTEXITCODE -ne 0) { throw '无法编译启动器，请检查 .NET Framework。' }
            if (!(Test-Path $exe) -or (Get-FileHash $exe).Hash -ne (Get-FileHash $tempExe).Hash) {
                $installedWatchdog = Join-Path $installDir 'Watchdog.ps1'
                if (Test-WatchdogRunning -Path $installedWatchdog) {
                    Stop-WatchdogProcess -Path $installedWatchdog
                    Start-Sleep -Milliseconds 500
                }
                Move-Item $tempExe $exe -Force -ErrorAction Stop
            }
        } finally {
            if (Test-Path $tempExe) { Remove-Item $tempExe -Force }
        }
        Get-ChildItem -LiteralPath $script:SourceRoot -Filter *.ps1 | ForEach-Object {
            Copy-Item -LiteralPath $_.FullName -Destination $installDir -Force -ErrorAction Stop
        }
    }
    $script:ScriptRoot      = $installDir
    $script:DialOncePs1      = Join-Path $installDir 'DialOnce.ps1'
    $script:WatchdogPs1      = Join-Path $installDir 'Watchdog.ps1'
    $script:WakeReconnectPs1 = Join-Path $installDir 'WakeReconnect.ps1'
    $script:TaskHelperPs1    = Join-Path $installDir 'TaskHelper.ps1'
    Write-AppLog "application files installed to $installDir"
}

function Invoke-RasDial {
 param([string]$ConnectionName='', [string]$UserName='', [string]$Password='', [int]$TimeoutSeconds=60, [switch]$CleanupFirst)
 $gate=[Threading.Mutex]::new($false,'Local\AutoPPPoE_Dial')
 $locked=$false
 try {
    try { $locked=$gate.WaitOne(1000) } catch [Threading.AbandonedMutexException] { $locked=$true }
    if (!$locked) { return [pscustomobject]@{Success=$false;Code=756;Kind='Transient';Message='正在拨号，请稍后再试';Seconds=0} }
    if (Test-PppoeOnline $ConnectionName) { return [pscustomobject]@{Success=$true;Code=0;Kind='AlreadyOnline';Message='当前已连接，未验证新账号或密码';Seconds=0} }
    Invoke-RasDialCore @PSBoundParameters
 } finally { if ($locked) { $gate.ReleaseMutex() }; $gate.Dispose() }
}
