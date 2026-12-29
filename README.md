# AutoPPPoE

Windows 10/11 宽带（PPPoE）自动拨号与自动重连工具，使用 PowerShell、WPF 和 C# 启动器，无第三方依赖。

> 适用于需要电脑自己拨号上网的场景（例如光猫桥接、校园网/宿舍网 PPPoE）。如果你的路由器已经负责拨号，电脑通常不需要再拨一次。

## v1.1.0 更新

- 桌面快捷方式和三个计划任务统一使用无控制台启动器。查询连接状态时直接运行 rasdial，省去中间的 cmd 窗口。
- 登录、唤醒和掉线重连共用拨号锁。拨号前再次核对完整连接名，避免多个任务同时拨号或断开刚连上的宽带。
- 已联网时点击“测试拨号”会提示本次没有验证新凭据。

**从 v1.0 升级**：下载新版后双击新版的「安装.cmd」，确认连接和账号，按提示填写密码并保存。安装程序会重建快捷方式并更新已开启的计划任务。保存成功后可移动或删除下载目录。

## 功能

- **首次设置向导**：填写连接名称、宽带账号和密码，自动保存并创建桌面快捷方式。
- **开机自动拨号**：登录后等待约 10 秒，宽带未连接时自动拨号。
- **掉线自动重连**：平时检测到宽带掉线后按退避策略自动重拨；账号类错误会暂停并通知，避免无意义重试。
- **睡眠唤醒自动重连**：从睡眠/休眠恢复后自动检查网络并重连。
- **非驻留面板**：管理面板平时不运行，关闭面板不影响已开启的模式。
- **密码加密**：密码使用 Windows DPAPI（CurrentUser）加密，只保存在本机当前 Windows 用户下，换用户或换电脑都无法解密。

## 系统要求

- Windows 10 或 Windows 11
- Windows PowerShell 5.1（系统自带）
- 已经有一个可用的 Windows 宽带（PPPoE）连接

本工具**不会自动创建宽带连接**。如果还没有，请先创建：

`设置` → `网络和 Internet` → `拨号` → `设置新连接` → `连接到 Internet` → `宽带(PPPoE)`，填写运营商给的账号密码。

创建完成后，再回到本工具点击“重新检测”。

## 安装

1. 下载本仓库（`Code` → `Download ZIP`，或 `git clone`）。
2. 双击 `安装.cmd`。
3. 在向导里选择检测到的宽带连接，填写宽带账号和密码。
4. 可以点“测试拨号”确认能连上，然后点“保存并完成”。
5. 在面板里按需打开：开机自动拨号 / 掉线自动重连 / 睡眠唤醒自动重连。

之后可以从桌面快捷方式“AutoPPPoE”打开面板，或双击 `打开面板.cmd`。

## 卸载

双击 `卸载.cmd`，会：

- 停止后台重连进程
- 删除三个计划任务
- 删除桌面快捷方式
- 询问是否同时删除本地配置和日志

## 数据与安全

- 配置和日志目录：`%LOCALAPPDATA%\AutoPPPoE\`
- 安装后会把运行脚本复制到 `%LOCALAPPDATA%\AutoPPPoE\app\`，计划任务和快捷方式都指向这里；下载目录可以删除或移动。
- `config.json` 中只保存连接名、用户名，以及 **DPAPI 加密后的密码**。
- 仓库中不包含任何账号、密码或本机路径。
- 日志超过 5 MB 会自动轮转为 `manager.log.old`。

## 常见问题

**检测不到宽带连接？**

先在 Windows 设置里创建 PPPoE 宽带连接，然后点击“重新检测”。连接名称必须和“网络连接”里显示的名称一致。

**提示 691 / 623 等错误？**

- `691`：用户名或密码错误，或账号已在别处登录。
- `623`：找不到指定的拨号连接，通常是连接名称不对。
- `651`：线路或光猫报错，检查网线、光猫和运营商状态。

**会一直重试吗？**

不会。瞬时故障会按退避策略重试；账号/密码类错误会暂停并弹通知。掉线重连失败后进入冷却，之后自动再试一轮。

**需要管理员权限吗？**

创建计划任务通常不需要管理员权限；如果系统策略阻止，首次开启对应模式时可能弹出一次 UAC。

## 目录结构

```text
安装.cmd / 打开面板.cmd / 卸载.cmd
src/
  Launcher.cs        无控制台启动器，安装时由系统 .NET Framework 编译
  Manager.ps1        面板 + 首次设置向导
  Common.ps1         配置、DPAPI、拨号、任务管理
  DialOnce.ps1       开机拨号
  Watchdog.ps1       掉线重连
  WakeReconnect.ps1  唤醒重连
  TaskHelper.ps1     提权注册任务
  Uninstall.ps1      卸载
tests/
  Run-Tests.ps1      基础功能测试
```

## 开发与测试

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\tests\Run-Tests.ps1
```

## 参考与致谢

感谢 [SakuraChanNya 的轻拨 PPPoE（QuickPPPoE）](https://github.com/SakuraChanNya/QuickPPPoE)。本次更新参考了它让用户在图形界面中控制掉线自动重连的交互方式。AutoPPPoE 将登录拨号、掉线重连和唤醒重连分成三个可独立开关的模式。

## License

[MIT](LICENSE)

## English quick start

AutoPPPoE is a lightweight Windows 10/11 PPPoE auto-dial and auto-reconnect tool built with PowerShell, WPF and a windowless C# launcher.

1. Create a Broadband (PPPoE) connection in Windows first.
2. Run `安装.cmd` (install).
3. Pick the detected connection, enter your ISP account and password.
4. Enable boot dial / drop reconnect / wake reconnect as needed.

The password is encrypted with Windows DPAPI (CurrentUser) and stored in `%LOCALAPPDATA%\AutoPPPoE\`.
