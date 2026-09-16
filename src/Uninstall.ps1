# Uninstall.ps1 - removes tasks, shortcut, and optionally local data.

. (Join-Path $PSScriptRoot 'Common.ps1')

Stop-WatchdogProcess
foreach ($mode in @('boot','watchdog','wake')) {
    try { Unregister-ModeTask -Mode $mode } catch { Write-AppLog "uninstall: failed to remove $mode task: $_" }
}
Remove-AppShortcut

$answer = [System.Windows.Forms.MessageBox]::Show(
    "是否同时删除本地配置与日志？`r`n`r`n$($script:AppDataDir)",
    'AutoPPPoE 卸载',
    [System.Windows.Forms.MessageBoxButtons]::YesNo,
    [System.Windows.Forms.MessageBoxIcon]::Question)

if ($answer -eq [System.Windows.Forms.DialogResult]::Yes -and (Test-Path -LiteralPath $script:AppDataDir)) {
    Remove-Item -LiteralPath $script:AppDataDir -Recurse -Force -ErrorAction SilentlyContinue
}

[System.Windows.Forms.MessageBox]::Show('AutoPPPoE 已卸载。', 'AutoPPPoE', 'OK', 'Information') | Out-Null
