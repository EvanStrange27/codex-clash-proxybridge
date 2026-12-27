# Codex 远控 · Clash Verge + ProxyBridge

Windows 上打开 Codex 的「控制其他设备」时，如果能看到设备，但一直显示「连接失败 · Opening handshake has timed out」，这个技能可以检查桌面端是否绕过了系统代理，并按需配置免费的 [ProxyBridge](https://github.com/InterceptSuite/ProxyBridge) 转发连接。适用于发起控制的电脑。另一台电脑仍需在线、允许远控并完成配对。

## 在另一台电脑上使用

1. 在 Windows x64 电脑上启动 Clash Verge，打开系统代理，确认节点可用。可以保持 TUN 关闭。
2. 复制[技能目录](skills/codex-clash-proxybridge)的链接，粘贴到 Codex 消息中，附上「请用 `$skill-installer` 安装这个 GitHub 目录中的技能」。也可以下载仓库 ZIP，把其中的 `skills/codex-clash-proxybridge` 整个文件夹复制到 `%USERPROFILE%\.codex\skills\`。若设置过 `CODEX_HOME`，使用该目录下的 `skills`。
3. 在下一轮对话调用技能。若未识别，重新打开 Codex。

```text
使用 $codex-clash-proxybridge 检查这台 Windows 电脑。
让 Codex 跟随本机 Clash 系统代理，修复“控制其他设备”的握手超时。
保留已有分流和 TUN 设置，设置 ProxyBridge 登录后隐藏到托盘。
```

如果只想排查，可以说「使用 `$codex-clash-proxybridge` 只做诊断，不改设置」。

## 会改哪些设置

| 范围 | 行为 |
| --- | --- |
| 本机代理 | 读取 Windows 当前用户的回环代理端口，验证 SOCKS5 协商。也可指定混合端口。 |
| 远控规则 | 默认仅代理 `ChatGPT.exe` 访问 `chatgpt.com` 和 `codex-cloud-backend.chatgpt.com` 的 TCP 443，保留 localhost 直连。 |
| 普通 Codex 请求 | 根据版本和用户选择验证 `respect_system_proxy`。旧 `.env` 中的代理项仅在明确要求时处理。 |
| 登录自启 | 使用 ProxyBridge 自带的 Run at Startup 和 Close to Tray。 |
| 验证 | 对照本次重试的远控连接状态和 ProxyBridge 日志，区分远控、云端和普通请求。 |

首次安装 ProxyBridge 需要在 Windows 上确认管理员提示，会安装系统服务和网络驱动。仓库只包含文本和脚本。安装助手核对 [Windows 4.4.0 发行包](https://github.com/InterceptSuite/ProxyBridge/releases/tag/v4.4.0_Windows)的 SHA-256 和 Windows 签名，不自行运行安装程序。已有兼容版本可直接使用。

## 单独使用脚本

在仓库根目录打开 PowerShell。正常检查不访问外部服务，增加 `-Probe` 才会向控制端接口发起无凭据请求。

```powershell
$tools = '.\skills\codex-clash-proxybridge\scripts'
& "$tools\Check.ps1"
& "$tools\New-Profile.ps1" -OutFile .\Codex-Local-Clash.pbprofile
```

若检测到的是 HTTP 专用端口，给两条命令传入 `-Port` 和本机 Clash 的实际混合端口。新文件需通过 ProxyBridge 的 **Profile → Import Profile** 导入。导入会切换活动配置，已有其他规则时请参考[技能说明](skills/codex-clash-proxybridge/SKILL.md)在原配置中合并。

可通过 `& .\tests\Smoke.ps1` 运行离线测试。不要把实际的配置文件、环境变量、安装包、截图或原始日志提交到仓库。
