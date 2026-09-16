# WakeReconnect.ps1 - runs once after the machine wakes from sleep.

param(
    [int]$InitialDelaySeconds  = 10,
    [int]$LinkWaitSeconds      = 60,
    [int]$MaxAttempts          = 3,
    [int]$MaxRetryDelaySeconds = 60,
    [switch]$NoNotify
)

. (Join-Path $PSScriptRoot 'Common.ps1')

if (-not (Test-AppConfigured)) {
    Write-AppLog 'wake reconnect skipped: not configured'
    exit 0
}

$cfg = Get-AppConfig
$connectionName = $cfg.connectionName

Write-AppLog 'wake reconnect started'
Start-Sleep -Seconds $InitialDelaySeconds

$deadline = (Get-Date).AddSeconds($LinkWaitSeconds)
while (-not (Test-PhysicalLinkUp)) {
    if ((Get-Date) -ge $deadline) {
        Write-AppLog 'wired link still down after wake - skipping dial'
        exit 0
    }
    Start-Sleep -Seconds 5
}

$connected = $false
$authFail = $false
for ($attempt = 1; $attempt -le $MaxAttempts; $attempt++) {
    if (Test-PppoeOnline -ConnectionName $connectionName) { $connected = $true; break }
    $result = Invoke-AppDial -CleanupFirst:($attempt -eq 1)
    Write-AppLog ("wake dial attempt {0}/{1}: code={2} kind={3} msg={4}" -f $attempt, $MaxAttempts, $result.Code, $result.Kind, $result.Message)

    if ($result.Success -or (Test-PppoeOnline -ConnectionName $connectionName)) {
        $connected = $true
        break
    }
    if ($result.Kind -eq 'Auth') {
        $authFail = $true
        if (-not $NoNotify) { Show-AppNotification -Title 'AutoPPPoE 唤醒拨号已暂停' -Text ('需要人工处理：' + $result.Message) }
        break
    }
    if ($attempt -lt $MaxAttempts) {
        Start-Sleep -Seconds (Get-RasRetryDelay -Attempt $attempt -MaxDelaySeconds $MaxRetryDelaySeconds)
    }
}

if ($connected) {
    Write-AppLog 'wake reconnect finished: online'
} elseif (-not $authFail) {
    Write-AppLog 'wake reconnect finished: failed'
    if (-not $NoNotify) { Show-AppNotification -Title 'AutoPPPoE 唤醒拨号失败' -Text "唤醒后已重试 $MaxAttempts 次仍未连上。" }
}
