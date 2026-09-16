# DialOnce.ps1 - dial once at logon (boot mode).

param(
    [int]$InitialDelaySeconds  = 10,
    [int]$LinkWaitSeconds      = 60,
    [int]$MaxAttempts          = 3,
    [int]$MaxRetryDelaySeconds = 60,
    [switch]$NoNotify
)

. (Join-Path $PSScriptRoot 'Common.ps1')

if (-not (Test-AppConfigured)) {
    Write-AppLog 'boot dial skipped: not configured'
    exit 0
}

$cfg = Get-AppConfig
$connectionName = $cfg.connectionName

Write-AppLog 'boot dial started'
Start-Sleep -Seconds $InitialDelaySeconds

$deadline = (Get-Date).AddSeconds($LinkWaitSeconds)
while (-not (Test-PhysicalLinkUp)) {
    if ((Get-Date) -ge $deadline) {
        Write-AppLog 'boot dial skipped: wired link down'
        exit 0
    }
    Start-Sleep -Seconds 5
}

if (Test-PppoeOnline -ConnectionName $connectionName) {
    Write-AppLog 'boot dial skipped: already online'
    exit 0
}

$connected = $false
$authFail = $false
for ($attempt = 1; $attempt -le $MaxAttempts; $attempt++) {
    $result = Invoke-AppDial -CleanupFirst:($attempt -eq 1)
    Write-AppLog ("boot dial attempt {0}/{1}: code={2} kind={3} msg={4}" -f $attempt, $MaxAttempts, $result.Code, $result.Kind, $result.Message)

    if ($result.Success -or (Test-PppoeOnline -ConnectionName $connectionName)) {
        $connected = $true
        break
    }
    if ($result.Kind -eq 'Auth') {
        $authFail = $true
        if (-not $NoNotify) { Show-AppNotification -Title 'AutoPPPoE 拨号已暂停' -Text ('需要人工处理：' + $result.Message) }
        break
    }
    if ($attempt -lt $MaxAttempts) {
        Start-Sleep -Seconds (Get-RasRetryDelay -Attempt $attempt -MaxDelaySeconds $MaxRetryDelaySeconds)
    }
}

if ($connected) {
    Write-AppLog 'boot dial finished: online'
} elseif (-not $authFail) {
    Write-AppLog 'boot dial finished: failed'
    if (-not $NoNotify) { Show-AppNotification -Title 'AutoPPPoE 开机拨号失败' -Text "已重试 $MaxAttempts 次仍未连上，请检查线路或账号设置。" }
}
