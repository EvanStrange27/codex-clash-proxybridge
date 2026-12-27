---
name: codex-clash-proxybridge
description: 在 Windows 上通过本机 Clash Verge 系统代理和免费 ProxyBridge 配置或排查 Codex 桌面端“控制其他设备”的 WebSocket 握手超时（Opening handshake has timed out），包括本机分流、旧代理迁移、开机启动和托盘运行。适用于控制端，不用于 SSH 登录、手机配对或一般网络代理安装。
---

# Codex 远控与 Clash 系统代理

目标是让发起控制的 Windows 桌面端通过本机 Clash 出站，保留用户现有的 TUN、VPN、订阅和其他应用设置。只排查时只做检查。已有授权覆盖的操作直接完成，未授权的安装、配置变更或清理要先确认。不要代点系统授权、登录或安全提示。

## 1. 识别本机环境

在技能目录运行下列 PowerShell 命令。脚本兼容 Windows PowerShell 5.1 和 PowerShell 7。不要把工作项目目录当成技能目录。

```powershell
& .\scripts\Check.ps1
```

- 先核对 `SystemLoopbackPort`、`ListenerProcesses`、`LocalSocks5`。脚本只在 IPv4 回环端口做无认证 SOCKS5 协商。若系统使用 PAC、远程地址、HTTP 专用端口或不同端口，从 Clash 界面确认本机混合端口，给脚本传 `-Port`。不得猜测端口或把远程代理设为后备。
- 如果手动选择了端口，以下所有脚本都要沿用同一个 `-Port`，包括下载、生成和复测。若指定旧版 `-App`，检查和生成脚本要一致。
- 确认监听者属于用户正在使用的 Clash，再按需执行 `Check.ps1 -Probe`。该选项通过本机 SOCKS5 向 `chatgpt.com` 的控制端接口发出无凭据的 WebSocket 升级请求，保留 TLS 校验。HTTP 400 或 401 只能说明收到了响应。超时先查节点或分流。
- 分开判断普通 Codex 请求、云端长连接和远控。能看到设备列表、能聊天或普通请求返回 HTTP 101 都不能证明远控已连接。只报告汇总结果，避免输出设备标识、完整日志、代理凭据和环境变量值。

## 2. 准备 ProxyBridge 和规则

若 ProxyBridge 已安装且支持域名规则，沿用当前版本。缺少应用且用户同意安装时，先查看 [Windows 发行版](https://github.com/InterceptSuite/ProxyBridge/releases) 和 [官方安装说明](https://proxybridge.interceptsuite.com/docs/installation-windows/)。安装会添加 Windows 服务和 WinDivert 驱动。以下助手只下载并校验已测试的 x64 版 4.4.0，不运行安装包。若需要新版，单独核实该版的官方来源、摘要、签名和配置格式，不绕过校验。

```powershell
$folder = [Environment]::GetFolderPath('MyDocuments')
& .\scripts\Get-Installer.ps1 -Directory $folder
```

仅在校验通过且获准时启动交互式向导，让用户亲自处理 UAC。在应用中确认 `ProxyBridgeSvc` 正常运行。无需关闭防火墙、安装根证书或修改 hosts。

核对发起远控的实际进程。当前桌面版通常是 `ChatGPT.exe`。只在旧版确实使用 `Codex.exe` 时加 `-App Codex.exe`，并提醒同名 CLI 也可能命中。生成独立文件，已有不同内容的文件会拒绝覆盖，换一个新文件名即可。

```powershell
$folder = [Environment]::GetFolderPath('MyDocuments')
$out = Join-Path $folder 'Codex-Local-Clash.pbprofile'
& .\scripts\New-Profile.ps1 -OutFile $out
```

在 ProxyBridge 中使用 **Profile → Import Profile** 导入。先记录原配置名称。已有相同有效规则时跳过重复导入。若当前配置包含其他用途的规则，在原配置内添加下面的代理和单条规则，保留已有规则及其顺序，放到会提前匹配这两个域名的规则之前。导入新配置会切换活动配置，不能自动合并。

| 项目 | 取值 |
| --- | --- |
| 代理 | 本机 `127.0.0.1`，使用已验证的混合端口，SOCKS5，无认证 |
| DNS | 启用 Let proxy resolve DNS，将识别到的域名发送给 Clash |
| Applications | 已确认的桌面进程 |
| Target Hosts | `chatgpt.com;codex-cloud-backend.chatgpt.com` |
| 端口和协议 | TCP 443 |
| Action | 指向上述本机 SOCKS5，保持 localhost 直连 |

配置文件将 IP 条目和域名分开保存。当 `TargetDomains` 有值时，`TargetHosts` 的 `*` 表示没有额外 IP 条目。导入后在 **Proxy → Proxy Rules** 确认界面只列出两个域名，并检查代理已启用。打包版应用可能把 AppData 写入虚拟目录，应以 ProxyBridge 实际加载的配置为准。参见[配置格式](https://proxybridge.interceptsuite.com/docs/windows-profiles/)和[域名匹配限制](https://proxybridge.interceptsuite.com/docs/windows-rules/)。

## 3. 按用户需要迁移和自启

- 只在用户需要普通 Codex 也跟随 Windows 系统代理时，找到对应的 Codex CLI，运行 `codex features list`。版本支持时，先试 `codex doctor --network-only --summary --enable respect_system_proxy`。若适用且用户同意，执行 `codex features enable respect_system_proxy`，再用 `codex doctor --network-only --summary` 复测。不要因某个版本支持就写入其他版本的未知开关。
- 只在用户要求摆脱旧转发时处理 Codex 用户目录（优先 `CODEX_HOME`，默认 `~/.codex`）的 `.env`。先在单独的测试进程移除继承的旧代理变量，验证本机链路。只删除已确认指向旧代理的 `HTTP_PROXY`、`HTTPS_PROXY`、`ALL_PROXY` 行，键名忽略大小写。保留无关行、注释、编码和换行。不要输出值、清空项目的 `.env` 或更改全局变量。若还有其他代理且目标不明，先确认。当前进程可能继承旧值，提醒用户在工作保存后完全退出并重开桌面端。独立后台服务只在确认空闲且已获授权时才重启。
- 要求登录自启时，勾选 **Settings → Run at Startup** 和 **Close to Tray**。前者负责登录后隐藏启动，后者负责点关闭时保留后台运行。检查当前用户 Run 项指向实际的 `ProxyBridge.exe` 并带 `--minimized`，同时确认 Windows 没禁用该项。不能只看 `settings.json` 的 `StartWithWindows`。参见[托盘和自启](https://proxybridge.interceptsuite.com/docs/windows-settings/)。

## 4. 验证与撤销

在重试前记录 `$since = [DateTimeOffset]::Now`，让用户在“设置 → 连接 → 控制其他设备”选择一台已配对且在线的设备。随后在同一 PowerShell 会话运行 `& .\scripts\Check.ps1 -Since $since`，跨会话可传带时区的 ISO 8601 时间。

- 在 ProxyBridge 看新连接是否通过本机 SOCKS5。仅云端域名命中仍需验证 `chatgpt.com`。未命中时先看上游规则和 DNS 是否可识别。应用内加密 DNS 会使域名匹配失效，勿擅自扩大为全局代理。
- `RecentInitializedHosts` 只统计指定时间后，日志中最后一个远控状态为 `initialized=true` 且 `next=connected` 的不同目标。对照界面和 `RemoteTimeouts` 判断。脚本只扫描最近 20 个日志文件的尾部，无新事件、日志路径不同或缺失时，应说明尚未验证。不得把旧日志、连接数或普通请求成功当作远控已修复。
- 需要撤销时，切回之前的配置或只停用新增规则，按原状恢复自启、托盘与本次改过的 Codex 开关。若旧代理曾被移除，仅按用户明确要求用其本地留存的原值恢复。
