# Watchdog.ps1 - keeps the PPPoE connection alive while the mode is enabled.

param(
    [int]$CheckIntervalSeconds    = 20,
    [int]$MaxAttempts             = 6,
    [int]$CooldownSeconds         = 900,
    [int]$AuthFailCooldownSeconds = 1800,
    [int]$MaxRetryDelaySeconds    = 60,
    [int]$LinkWaitSeconds         = 5,
    [string]$ConnectionName       = '',
    [string]$MutexName            = 'AutoPPPoE_Watchdog_Mutex',
    [switch]$NoNotify,
    [switch]$RunOnce
)

. (Join-Path $PSScriptRoot 'Common.ps1')

if (-not (Test-AppConfigured)) {
    Write-AppLog 'watchdog stopped: not configured'
    exit 0
}
if (-not $ConnectionName) { $ConnectionName = (Get-AppConfig).connectionName }

$mutex = New-Object System.Threading.Mutex($false, $MutexName)
if (-not $mutex.WaitOne(0)) {
    Write-AppLog 'watchdog already running, exiting duplicate'
    exit 0
}

Write-AppLog "watchdog started (connectionName='$ConnectionName', attempts=$MaxAttempts, check=$CheckIntervalSeconds)"

try {
    while ($true) {
        if (Test-PppoeOnline -ConnectionName $ConnectionName) {
            Start-Sleep -Seconds $CheckIntervalSeconds
            continue
        }

        if (-not (Test-PhysicalLinkUp)) {
            Write-AppLog 'wired link down - waiting before dialing'
            if ($RunOnce) { break }
            Start-Sleep -Seconds $LinkWaitSeconds
            continue
        }

        Write-AppLog 'PPPoE offline - starting retry round'
        $connected = $false
        $authFail = $false

        for ($attempt = 1; $attempt -le $MaxAttempts; $attempt++) {
            if (Test-PppoeOnline -ConnectionName $ConnectionName) { $connected = $true; break }
            $result = Invoke-AppDial -CleanupFirst:($attempt -eq 1)
            Write-AppLog ("dial attempt {0}/{1}: code={2} kind={3} msg={4}" -f $attempt, $MaxAttempts, $result.Code, $result.Kind, $result.Message)

            if ($result.Success -or (Test-PppoeOnline -ConnectionName $ConnectionName)) {
                $connected = $true
                break
            }
            if ($result.Kind -eq 'Auth') {
                $authFail = $true
                Write-AppLog "auth/input error - stopping retry round: $($result.Message)"
                if (-not $NoNotify) { Show-AppNotification -Title 'AutoPPPoE 拨号已暂停' -Text ('需要人工处理：' + $result.Message) }
                break
            }
            if ($attempt -lt $MaxAttempts) {
                $delay = Get-RasRetryDelay -Attempt $attempt -MaxDelaySeconds $MaxRetryDelaySeconds
                Write-AppLog "wait $delay s before next attempt"
                Start-Sleep -Seconds $delay
            }
        }

        if ($connected) {
            Write-AppLog 'PPPoE reconnected'
            continue
        }
        if ($RunOnce) { break }

        if ($authFail) {
            Write-AppLog "auth failure - cooldown $AuthFailCooldownSeconds s"
            Start-Sleep -Seconds $AuthFailCooldownSeconds
            continue
        }

        Write-AppLog 'retry round failed'
        if (-not $NoNotify) {
            $minutes = [math]::Max(1, [int]($CooldownSeconds / 60))
            Show-AppNotification -Title 'AutoPPPoE 拨号失败' -Text "已重试 $MaxAttempts 次仍未连上，将在 $minutes 分钟后自动再试。"
        }
        Start-Sleep -Seconds $CooldownSeconds
    }
} finally {
    try { $mutex.ReleaseMutex() } catch { }
    try { $mutex.Dispose() } catch { }
    Write-AppLog 'watchdog stopped'
}
