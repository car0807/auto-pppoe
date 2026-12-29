# Manager.ps1 - first-run setup wizard and non-resident control panel.

param(
    [switch]$Setup,
    [switch]$SelfTest
)

Add-Type -AssemblyName PresentationFramework -ErrorAction SilentlyContinue
Add-Type -AssemblyName PresentationCore -ErrorAction SilentlyContinue
Add-Type -AssemblyName WindowsBase -ErrorAction SilentlyContinue

. (Join-Path $PSScriptRoot 'Common.ps1')

$script:applying = $false

function Invoke-TaskAction {
    param([ValidateSet('register','unregister')][string]$Action, [ValidateSet('boot','watchdog','wake')][string]$Mode)
    try {
        if ($Action -eq 'register') { Register-ModeTask -Mode $Mode } else { Unregister-ModeTask -Mode $Mode }
        return
    } catch {
        # Direct registration failed; retry with elevation.
    }
    $pwsh = Join-Path $env:WINDIR 'System32\WindowsPowerShell\v1.0\powershell.exe'
    $args = @('-NoProfile','-ExecutionPolicy','Bypass','-File',('"' + $script:TaskHelperPs1 + '"'),'-Action',$Action,'-Mode',$Mode)
    $proc = Start-Process -FilePath $pwsh -ArgumentList $args -WindowStyle Hidden -Verb RunAs -PassThru -Wait
    if ($proc.ExitCode -ne 0) { throw "计划任务操作失败：$Action $Mode" }
}

$xaml = @'
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="AutoPPPoE 宽带拨号助手"
        Height="660" Width="540"
        WindowStartupLocation="CenterScreen"
        ResizeMode="NoResize"
        Background="White"
        FontFamily="Microsoft YaHei UI"
        FontSize="13">
  <Grid>
    <StackPanel x:Name="setupPanel" Margin="22,18,22,18">
      <TextBlock Text="AutoPPPoE 首次设置" FontSize="21" FontWeight="Bold"/>
      <TextBlock Margin="0,6,0,0" Foreground="#1A73E8" TextWrapping="Wrap"
                 Text="请填写你的宽带账号信息。密码将用 Windows DPAPI 加密，仅当前 Windows 用户可解密。"/>
      <TextBlock Margin="0,12,0,0" Text="连接名称（必须是 Windows 里已有的宽带连接）"/>
      <DockPanel Margin="0,4,0,0">
        <Button x:Name="btnDetect" Content="重新检测" DockPanel.Dock="Right" Width="90" Height="28" Margin="8,0,0,0"/>
        <ComboBox x:Name="cmbConnection" IsEditable="True" Height="28"/>
      </DockPanel>
      <TextBlock x:Name="setupHint" Margin="0,6,0,0" Foreground="#B26A00" TextWrapping="Wrap"/>
      <TextBlock Margin="0,10,0,0" Text="宽带账号"/>
      <TextBox x:Name="txtUser" Height="28" Margin="0,4,0,0"/>
      <TextBlock Margin="0,10,0,0" Text="宽带密码"/>
      <PasswordBox x:Name="txtPass" Height="28" Margin="0,4,0,0"/>
      <TextBlock Margin="0,10,0,0" Text="确认密码"/>
      <PasswordBox x:Name="txtPass2" Height="28" Margin="0,4,0,0"/>
      <TextBlock x:Name="setupStatus" Margin="0,10,0,0" TextWrapping="Wrap"/>
      <DockPanel Margin="0,16,0,0">
        <Button x:Name="btnSave" Content="保存并完成" Width="130" Height="34" DockPanel.Dock="Right"/>
        <Button x:Name="btnTest" Content="测试拨号" Width="110" Height="34" HorizontalAlignment="Left"/>
      </DockPanel>
    </StackPanel>

    <StackPanel x:Name="mainPanel" Margin="22,18,22,18" Visibility="Collapsed">
      <TextBlock Text="AutoPPPoE 宽带拨号助手" FontSize="21" FontWeight="Bold"/>
      <TextBlock x:Name="onlineText" Margin="0,6,0,0" Foreground="#1A73E8"/>
      <TextBlock Margin="0,2,0,0" FontSize="11" Foreground="Gray"
                 Text="面板关闭后已开启的模式仍会生效；点击开关立即应用并保存。"/>

      <Border BorderBrush="#DDDDDD" BorderThickness="1" CornerRadius="6" Padding="12,10" Margin="0,14,0,0" Background="#FAFBFC">
        <StackPanel>
          <DockPanel>
            <CheckBox x:Name="chkBoot" Content="开机自动拨号" FontSize="15" FontWeight="SemiBold" VerticalAlignment="Center"/>
            <TextBlock x:Name="stBoot" HorizontalAlignment="Right" VerticalAlignment="Center"/>
          </DockPanel>
          <TextBlock Margin="0,4,0,0" FontSize="11" Foreground="Gray" TextWrapping="Wrap"
                     Text="登录后等待约 10 秒，若宽带未连接则自动拨号。"/>
        </StackPanel>
      </Border>

      <Border BorderBrush="#DDDDDD" BorderThickness="1" CornerRadius="6" Padding="12,10" Margin="0,10,0,0" Background="#FAFBFC">
        <StackPanel>
          <DockPanel>
            <CheckBox x:Name="chkWatch" Content="掉线自动重连" FontSize="15" FontWeight="SemiBold" VerticalAlignment="Center"/>
            <TextBlock x:Name="stWatch" HorizontalAlignment="Right" VerticalAlignment="Center"/>
          </DockPanel>
          <TextBlock Margin="0,4,0,0" FontSize="11" Foreground="Gray" TextWrapping="Wrap"
                     Text="平时使用时若宽带掉线，按退避策略自动重拨；账号类错误会暂停并提示。"/>
        </StackPanel>
      </Border>

      <Border BorderBrush="#DDDDDD" BorderThickness="1" CornerRadius="6" Padding="12,10" Margin="0,10,0,0" Background="#FAFBFC">
        <StackPanel>
          <DockPanel>
            <CheckBox x:Name="chkWake" Content="睡眠唤醒自动重连" FontSize="15" FontWeight="SemiBold" VerticalAlignment="Center"/>
            <TextBlock x:Name="stWake" HorizontalAlignment="Right" VerticalAlignment="Center"/>
          </DockPanel>
          <TextBlock Margin="0,4,0,0" FontSize="11" Foreground="Gray" TextWrapping="Wrap"
                     Text="从睡眠/休眠恢复后检查网络，必要时自动重连。"/>
        </StackPanel>
      </Border>

      <DockPanel Margin="0,18,0,0">
        <Button x:Name="btnClose" Content="关闭" Width="90" Height="34" DockPanel.Dock="Right"/>
        <Button x:Name="btnRefresh" Content="刷新状态" Width="100" Height="34" DockPanel.Dock="Right" Margin="0,0,8,0"/>
        <Button x:Name="btnReconfig" Content="重新配置" Width="100" Height="34" HorizontalAlignment="Left"/>
      </DockPanel>
    </StackPanel>
  </Grid>
</Window>
'@

$window = [System.Windows.Markup.XamlReader]::Parse($xaml)
$setupPanel = $window.FindName('setupPanel')
$mainPanel  = $window.FindName('mainPanel')

$btnDetect = $window.FindName('btnDetect')
$btnTest   = $window.FindName('btnTest')
$btnSave   = $window.FindName('btnSave')
$cmbConnection = $window.FindName('cmbConnection')
$setupHint = $window.FindName('setupHint')
$txtUser   = $window.FindName('txtUser')
$txtPass   = $window.FindName('txtPass')
$txtPass2  = $window.FindName('txtPass2')
$setupStatus = $window.FindName('setupStatus')

$onlineText = $window.FindName('onlineText')
$stBoot  = $window.FindName('stBoot')
$stWatch = $window.FindName('stWatch')
$stWake  = $window.FindName('stWake')
$chkBoot  = $window.FindName('chkBoot')
$chkWatch = $window.FindName('chkWatch')
$chkWake  = $window.FindName('chkWake')
$btnRefresh  = $window.FindName('btnRefresh')
$btnReconfig = $window.FindName('btnReconfig')
$btnClose    = $window.FindName('btnClose')

function Refresh-ConnectionList {
    $names = @(Get-PppoeConnections)
    $cmbConnection.ItemsSource = $names
    if ($names.Count -gt 0) {
        $setupHint.Text = '检测到 ' + $names.Count + ' 个宽带连接。'
        $setupHint.Foreground = [System.Windows.Media.Brushes]::DarkGreen
        if (-not $cmbConnection.Text) { $cmbConnection.Text = $names[0] }
    } else {
        $setupHint.Text = '未检测到宽带连接。请先在 Windows 中创建：设置 → 网络和 Internet → 拨号 → 设置新连接 → 连接到 Internet → 宽带(PPPoE)，然后点击“重新检测”。'
        $setupHint.Foreground = [System.Windows.Media.Brushes]::DarkOrange
    }
}

function Show-SetupPanel {
    $mainPanel.Visibility = 'Collapsed'
    $setupPanel.Visibility = 'Visible'
    $setupStatus.Text = ''
    $txtPass.Password = ''
    $txtPass2.Password = ''
    $cfg = Get-AppConfig
    if ($cfg) {
        $cmbConnection.Text = $cfg.connectionName
        $txtUser.Text = $cfg.userName
    }
    Refresh-ConnectionList
}

function Refresh-MainStatus {
    $cfg = Get-AppConfig
    if (-not $cfg) { return }
    if (Test-PppoeOnline -ConnectionName $cfg.connectionName) {
        $onlineText.Text = '宽带状态：已连接 ' + $cfg.connectionName
        $onlineText.Foreground = [System.Windows.Media.Brushes]::DarkGreen
    } else {
        $onlineText.Text = '宽带状态：当前未连接'
        $onlineText.Foreground = [System.Windows.Media.Brushes]::DarkOrange
    }

    if (Test-ModeTaskEnabled -Mode 'boot') { $stBoot.Text = '已启用'; $stBoot.Foreground = [System.Windows.Media.Brushes]::DarkGreen }
    else { $stBoot.Text = '未启用'; $stBoot.Foreground = [System.Windows.Media.Brushes]::Gray }

    if (Test-WatchdogRunning) { $stWatch.Text = '运行中'; $stWatch.Foreground = [System.Windows.Media.Brushes]::DarkGreen }
    elseif (Test-ModeTaskEnabled -Mode 'watchdog') { $stWatch.Text = '已启用（下次登录运行）'; $stWatch.Foreground = [System.Windows.Media.Brushes]::DarkOrange }
    else { $stWatch.Text = '未启用'; $stWatch.Foreground = [System.Windows.Media.Brushes]::Gray }

    if (Test-ModeTaskEnabled -Mode 'wake') { $stWake.Text = '已注册'; $stWake.Foreground = [System.Windows.Media.Brushes]::DarkGreen }
    else { $stWake.Text = '未注册'; $stWake.Foreground = [System.Windows.Media.Brushes]::Gray }
}

function Show-MainPanel {
    $cfg = Get-AppConfig
    if (-not $cfg) { Show-SetupPanel; return }
    $setupPanel.Visibility = 'Collapsed'
    $mainPanel.Visibility = 'Visible'
    $script:applying = $true
    $chkBoot.IsChecked  = [bool]$cfg.modes.boot
    $chkWatch.IsChecked = [bool]$cfg.modes.watchdog
    $chkWake.IsChecked  = [bool]$cfg.modes.wake
    $script:applying = $false
    Refresh-MainStatus
}

function Test-SetupDial {
    $conn = $cmbConnection.Text.Trim()
    $user = $txtUser.Text.Trim()
    $pass = $txtPass.Password
    if (-not $conn -or -not $user -or -not $pass) {
        $setupStatus.Text = '请先填写连接名称、账号和密码。'
        $setupStatus.Foreground = [System.Windows.Media.Brushes]::Red
        return
    }
    $setupStatus.Text = '正在测试拨号...'
    $setupStatus.Foreground = [System.Windows.Media.Brushes]::DimGray
    $window.Dispatcher.Invoke([action]{}, [System.Windows.Threading.DispatcherPriority]::Background)
    $result = Invoke-RasDial -ConnectionName $conn -UserName $user -Password $pass -TimeoutSeconds 30
    if ($result.Success) {
        $setupStatus.Text = if ($result.Kind -eq 'AlreadyOnline') { $result.Message } else { '拨号成功：' + $conn }
        $setupStatus.Foreground = [System.Windows.Media.Brushes]::DarkGreen
    } else {
        $setupStatus.Text = "测试失败（$($result.Code)）：$($result.Message)"
        $setupStatus.Foreground = [System.Windows.Media.Brushes]::Red
    }
}

function Save-Setup {
    $conn = $cmbConnection.Text.Trim()
    $user = $txtUser.Text.Trim()
    $pass = $txtPass.Password
    $pass2 = $txtPass2.Password
    if (-not $conn -or -not $user -or -not $pass) {
        $setupStatus.Text = '连接名称、账号和密码都不能为空。'
        $setupStatus.Foreground = [System.Windows.Media.Brushes]::Red
        return
    }
    if ($pass -ne $pass2) {
        $setupStatus.Text = '两次输入的密码不一致。'
        $setupStatus.Foreground = [System.Windows.Media.Brushes]::Red
        return
    }
    $detected = @(Get-PppoeConnections)
    if ($detected.Count -eq 0) {
        [System.Windows.MessageBox]::Show($window, '没有检测到任何宽带连接。请先在 Windows 设置里创建 PPPoE 宽带连接，再回来重新检测。', 'AutoPPPoE') | Out-Null
        return
    }
    if ($detected -notcontains $conn) {
        $answer = [System.Windows.MessageBox]::Show($window, ('连接名称 [' + $conn + '] 不在检测到的列表里，仍要保存吗？'), 'AutoPPPoE', 'YesNo', 'Warning')
        if ($answer -ne [System.Windows.MessageBoxResult]::Yes) { return }
    }

    $old = Get-AppConfig
    $modes = [pscustomobject]@{ boot = $false; watchdog = $false; wake = $false }
    if ($old -and $old.modes) { $modes = $old.modes }
    try {
        $cfg = [pscustomobject]@{
            version           = 1
            connectionName    = $conn
            userName          = $user
            passwordProtected = (Protect-AppString $pass)
            modes             = $modes
        }
        Install-AppFiles
        Save-AppConfig -Config $cfg
        New-AppShortcut
        foreach ($mode in 'boot','watchdog','wake') {
            if ($modes.$mode) { Invoke-TaskAction -Action register -Mode $mode }
        }
        if ($modes.watchdog -and !(Test-WatchdogRunning)) {
            Start-Process (Join-Path $script:ScriptRoot 'AutoPPPoE.exe') -ArgumentList Watchdog
        }
    } catch {
        $setupStatus.Text = '保存失败：' + $_.Exception.Message
        $setupStatus.Foreground = [System.Windows.Media.Brushes]::Red
        return
    }
    Write-AppLog "configuration saved for connection '$conn'"
    Show-MainPanel
}

function Set-ModeByKey {
    param([string]$Key, [bool]$Enabled)
    if ($script:applying) { return }
    $script:applying = $true
    try {
        switch ($Key) {
            'boot' {
                Invoke-TaskAction -Action $(if ($Enabled) { 'register' } else { 'unregister' }) -Mode 'boot'
            }
            'watchdog' {
                if ($Enabled) {
                    Invoke-TaskAction -Action 'register' -Mode 'watchdog'
                    if (-not (Test-WatchdogRunning)) {
                        Start-Process (Join-Path $script:ScriptRoot 'AutoPPPoE.exe') -ArgumentList Watchdog
                    }
                } else {
                    Stop-WatchdogProcess
                    Invoke-TaskAction -Action 'unregister' -Mode 'watchdog'
                }
            }
            'wake' {
                Invoke-TaskAction -Action $(if ($Enabled) { 'register' } else { 'unregister' }) -Mode 'wake'
            }
        }
        Set-AppModeState -Mode $Key -Enabled $Enabled
        Write-AppLog "mode '$Key' set to $Enabled"
        Refresh-MainStatus
    } catch {
        $script:applying = $true
        switch ($Key) {
            'boot'     { $chkBoot.IsChecked = -not $Enabled }
            'watchdog' { $chkWatch.IsChecked = -not $Enabled }
            'wake'     { $chkWake.IsChecked = -not $Enabled }
        }
        [System.Windows.MessageBox]::Show($window, ('操作失败：' + $_.Exception.Message), 'AutoPPPoE') | Out-Null
    } finally {
        $script:applying = $false
    }
}

$btnDetect.Add_Click({ Refresh-ConnectionList })
$btnTest.Add_Click({ Test-SetupDial })
$btnSave.Add_Click({ Save-Setup })
$btnRefresh.Add_Click({ Refresh-MainStatus })
$btnReconfig.Add_Click({ Show-SetupPanel })
$btnClose.Add_Click({ $window.Close() })
$chkBoot.Add_Checked({  param($s,$e) Set-ModeByKey -Key 'boot'     -Enabled $true })
$chkBoot.Add_Unchecked({ param($s,$e) Set-ModeByKey -Key 'boot'     -Enabled $false })
$chkWatch.Add_Checked({ param($s,$e) Set-ModeByKey -Key 'watchdog' -Enabled $true })
$chkWatch.Add_Unchecked({ param($s,$e) Set-ModeByKey -Key 'watchdog' -Enabled $false })
$chkWake.Add_Checked({  param($s,$e) Set-ModeByKey -Key 'wake'     -Enabled $true })
$chkWake.Add_Unchecked({ param($s,$e) Set-ModeByKey -Key 'wake'     -Enabled $false })

if ($Setup -or -not (Test-AppConfigured)) {
    Show-SetupPanel
} else {
    Show-MainPanel
}

if ($SelfTest) {
    Write-Output ('configured=' + (Test-AppConfigured))
    Write-Output ('detected_connections=' + ((@(Get-PppoeConnections)) -join ';'))
    if ($mainPanel.Visibility -eq 'Visible') { Write-Output ('main_status=' + $onlineText.Text + ' | ' + $stBoot.Text + ' | ' + $stWatch.Text + ' | ' + $stWake.Text) }
    exit 0
}

$window.ShowDialog() | Out-Null
