# TaskHelper.ps1 - registers or removes a mode task. Run elevated when needed.

param(
    [ValidateSet('register','unregister')][string]$Action,
    [ValidateSet('boot','watchdog','wake')][string]$Mode
)

. (Join-Path $PSScriptRoot 'Common.ps1')

try {
    if ($Action -eq 'register') {
        Register-ModeTask -Mode $Mode
        Write-Output ('registered ' + $Mode)
    } else {
        Unregister-ModeTask -Mode $Mode
        Write-Output ('removed ' + $Mode)
    }
    exit 0
} catch {
    Write-Error $_
    exit 1
}
