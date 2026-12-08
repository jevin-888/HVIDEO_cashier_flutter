# HVideo Flutter 收银系统

独立的 Flutter Windows 收银客户端，严格调用现有 HVideo Server API。

## 环境

- Flutter 3.44.8 stable
- Dart 3.12.2 stable
- Windows 10/11 x64
- 服务端地址：登录前自动发现；没有默认本机地址。

## 已接入接口

- `POST /auth/employee/login`
- `GET /rooms`
- `GET /rooms/configs/types`
- `GET /rooms/configs/areas`
- `GET /billing/room-bill?roomId={roomId}`
- `GET /license/status`（登录前自动查找服务器，使用 `code/data` 封装及 `machineCode`、`licensePath`、`valid`、`status`、`message` 字段）

## 登录时自动获取服务器地址

- `config.ini` 手动地址非空时优先固定连接该服务器，不广播、不使用旧缓存；留空时，登录页先通过公开 `GET /api/v1/license/status` 校验已保存地址；支持保存的域名、HTTPS 和非默认端口。有效地址直接使用。
- 首次使用或原地址不可达时，客户端按有效 IPv4 网卡向实际子网广播地址的 **18081/UDP** 发请求；同时向该网卡本机地址单播，以支持服务器与收银在同一台电脑。Windows 网卡和掩码由原生 `GetAdaptersAddresses` 取得，无 PowerShell 子进程，也不逐个扫描 IP 或 TCP 端口。
- 客户端每轮最多发 3 次请求，间隔 500 毫秒，UDP 收集窗口为 5 秒；缓存/手动 HTTP 校验各有独立的 5 秒超时，窗口结束前收到的回复仍完成 HTTP 校验。服务器只向请求来源单播回复实际 HTTP 端口；回包从服务器选定的 HTTP 网卡发出。客户端采用回包来源 IP，不采用 JSON 自报 IP/URL。
- 请求带 128 位随机 `requestId`；客户端严格匹配请求 ID、协议、版本、设备角色、应用标识及端口，再校验 HTTP 的 `code/data` 和 `machineCode`、`licensePath`、`valid`、`status`、`message` 字段。未授权或过期服务器仍可被识别，账号与授权仍由登录 API 校验。此发现握手不等于加密身份认证。
- 找到可用服务器即停止并显示“已连接服务器”，界面不显示地址。未找到显示“未连接服务器”和“重新连接”；发现期间或失败后，登录按钮及回车提交都不能向旧地址发密码。离开页面或重连取消旧请求，迟到结果无效。
- **服务器和客户端必须一起升级到包含本协议的版本**。收银发现固定使用 18081/UDP，与播放器 18080/UDP 独立，不注册收银端为播放器，也不修改房间/终端数据。服务端实际 HTTP 端口随响应返回，不要求固定 9898。
- UDP 广播适用于同一广播域，通常不会穿过路由器或 VLAN；“能 ping 通”不代表能收到广播。服务器防火墙须允许 18081/UDP 和配置的 HTTP TCP 端口。跨广播域可继续使用先前保存且可达的服务器地址；跨 VLAN 可在 EXE 同目录的 `config.ini` 填写服务器地址直接连接。
- 完整协议见服务器 `docs/features/收银服务器发现协议.md`。

## 连接失败：手动 config.ini 与日志

正式包包含 EXE 同目录的 `config.ini`。用记事本修改 `[server]` 下的 `address`，填写**服务器电脑**实际 IPv4 和 HTTP 端口，例如：

```ini
[server]
address=http://192.168.1.100:9898
```

上面地址仅为示例。支持 `https://服务器域名:端口`，可带 `/api/v1`。填写后保存，登录页点击“重新连接”立即重读，无需重新编译。手动地址优先于旧缓存；不可达或配置错误时保持未连接，不会偷偷切换其他服务器。将 `address=` 留空恢复自动发现。手动直连使用原 `license/status` 与员工登录 API，旧服务器只要这些 HTTP 接口正常，即使没有 UDP 18081 回复也能使用。

连接日志保存在 EXE 同目录 `logs/cashier.log`，旧日志为 `logs/cashier.previous.log`，单文件约 1 MiB 后轮转。程序目录不能写时自动回退到 `%LOCALAPPDATA%\HVideo Cashier\logs`。每行包含时间、事件与结构化诊断信息：

- `config.ini_read`：实际配置文件路径与状态；`config.automatic`：未解析到非空手动地址，随后可能使用历史缓存；`config.manual`：已读取手动地址；`config.ini_error`：配置无法读取或格式错误。
- `network.interfaces`、`udp.bound/sent`：网卡与广播发送；`udp.reply`：收到匹配回复。
- `discovery.finish` 中 `udpReplies=0`：没有收到发现回复；这不能单独证明服务器未启动，广播、防火墙和服务器版本也需核对。
- `http.probe_timeout`：5 秒内未完成 HTTP 响应（不能单独区分建连超时与服务器响应慢）；`http.probe_failed`：其他 HTTP/网络错误类型（可获得时记录系统错误码）；`http.status_error`：HTTP 状态异常；`http.contract_mismatch`：不是符合接口规范的服务器；`http.verified`：确认可用。
- `api.transport_error/api.rejected`：业务请求连接错误或服务端拒绝的 HTTP/API 代码。日志不记录密码、Token、请求体、响应体或业务内容。

出现问题时提供 `cashier.log` 和登录框左上角版本号。界面从原生构建版本读取软件版本，仅显示 `v1.0.7`，不显示 `+2` 等构建后缀；EXE 和诊断日志保留完整构建版本。构建保留本机已修改的 config.ini，分发 ZIP 使用空白配置模板并排除运行日志，避免把开发电脑地址和日志带到客户电脑。

## 开发验证

预定、会员、库存、财务、基础设置、系统管理在 Flutter 窗口内加载当前服务器的完整版收银模块，复用现有页面和 API。前台房态保持 Flutter 页面。模块沿用当前员工登录，Token 仅在内存中传递，退出登录即销毁内嵌页面。需要 Microsoft Edge WebView2 Runtime。

会员和预定均通过服务器 `/api/v1/admin/members`、`/api/v1/admin/reservations` 统一存储。服务器必须部署 2026-09-17 版本（包含数据库迁移 038 和 `desktop_bridge.js`）。原浏览器的旧数据需在原浏览器打开会员或预定页面，点击“导入本浏览器旧数据”；导入不会覆盖冲突记录，结果列出失败项，并保留原本地数据。

开发机器首次使用 Windows 插件需要启用开发者模式以支持插件链接；当前工作区已使用目录联接连接 Pub 缓存中的 `webview_windows`，未修改系统设置。运行数据目录为 `%LOCALAPPDATA%\HVideo Cashier\WebView2`，不放进 Release 目录。

```powershell
D:\dev\flutter\bin\dart.bat analyze
D:\dev\flutter\bin\flutter.bat test
.\build-release.ps1
```

## Release 产物

统一构建入口为项目根目录的 `build-release.ps1`，固定构建 Windows x64 Release；成功后检查运行依赖，并删除构建目录内旧的 Debug/Profile 产物。SDK 路径不同时使用 `-FlutterPath '实际路径\flutter.bat'`。

唯一运行和分发目录：

```text
build\windows\x64\runner\Release
```

分发时必须复制整个 `Release` 目录，不能只复制 `hvideo_cashier.exe`，因为程序还依赖 `flutter_windows.dll`、`webview_windows_plugin.dll`、`WebView2Loader.dll` 和 `data` 目录。

构建成功后，同一 `Release` 目录自动生成 `HVideo-Cashier-Windows-x64.zip` 完整包，并逐个校验压缩文件的 SHA-256。复制此 ZIP 到其他电脑，右键“全部解压”到固定文件夹，再运行解压目录里的 `hvideo_cashier.exe`；不要在压缩包预览中直接运行，也不要单独移走 EXE。桌面入口使用快捷方式。

完整包同时包含从当前 Visual Studio 官方 Redist/x64 目录取得的 Visual C++ 运行库（包括 `vcruntime140.dll`、`vcruntime140_1.dll`、`msvcp140.dll`），不从系统目录或调试目录复制。构建缺少这些文件会直接失败。目标系统为 Windows 10/11 x64；WebView2 Runtime 仍是独立要求。

旧包若提示缺少 `VCRUNTIME140.dll`，可重新下载完整包并全部解压，或安装微软官方 x64 运行库：<https://aka.ms/vs/17/release/vc_redist.x64.exe>。安装完成后重新打开收银程序；无需从第三方网站单独下载 DLL。

若提示缺少 `webview_windows_plugin.dll`，重新完整解压上述 ZIP，确认该 DLL 和 EXE 在同一目录；它是随程序发布的插件，安装 Edge 或 WebView2 不能补回这个文件。完整文件夹存在后，内嵌页面仍需目标电脑安装 Microsoft Edge WebView2 Runtime。

日常构建统一使用上述脚本。直接执行 `flutter run` 默认会重新生成 Debug 目录；需要运行正式版时使用 Release 目录中的程序。CMake 的 `CompilerIdCXX.exe` 是编译器检测工具，`.exe.recipe` 是构建记录，`runner.exe.manifest` 是源码清单，均不是另一个收银程序。

## 本地配置

配置保存于：

```text
%APPDATA%\HVideo Cashier\settings.json
```

只保存服务器地址和员工工号，不保存密码或登录 Token。

## 联调项目地址

- 收银端：`D:\HVIDEO\hvideo_cashier_flutter`
- 点歌服务器：`D:\HVIDEO\Hvideo_server`
- 播放器：`D:\CHUANGWEI`
- PAD：`D:\CHUANGWEI\Fultter_pad`

## 服务呼叫播报（1.0.3）

新呼叫在卡片上整卡绿色闪烁，同时使用 Windows SAPI 排队播报实际房间名、当前页面语言的服务名称及备注。房间名称、后台自定义名称和自由输入备注保留原文；已有翻译的服务类型跟随页面语言。重复推送/刷新不重播同一条，首次登录的历史呼叫不集中播报，退出登录清空语音队列。

未配置在线服务时使用已安装的 Windows SAPI 对应语音；缺少时自动调用随包提供的 eSpeak NG 离线引擎，支持中文、印尼语、越南语、泰语和英语，无需互联网或安装系统语音包。离线声音偏机械。请完整保留 EXE 同目录的 `speech` 文件夹（含语音数据、许可证和对应源码），不能只复制 EXE。合成音频仅在内存中传递，连续呼叫依次合成并交由 SAPI 排队播放；退出会终止合成、停止播放并丢弃未播报队列。

默认五种服务按服务器 svc 编号及标准/双语名称匹配翻译，自定义名称及实际房间名保留原文；混合内容中的中文/泰文自动调用相应离线语音读取，其他内容使用页面语言，避免外语引擎将汉字读为反复的“Chinese code”提示。不联网翻译任意自定义内容。

正常系统播报记录 `speech.queued`；离线接管记录 `speech.offline`，均含语言代码与 `callType`；全部语音途径失败时退回系统提示音，记录 `speech.failed`、语言及可用的原生错误码，不记录房间和服务正文。实际声音仍取决于系统输出设备及音量。引擎版本、许可证与重建方式见 `third_party/espeak-ng/README.md`。

可在 EXE 同目录 `config.ini` 追加以下配置，接入 Azure Speech REST 或兼容该协议的自有网关。需要自行开通语音资源并填写与密钥匹配的区域地址；这里没有内置账号、公共测试密钥或免费匿名服务。

```ini
[speech]
online_url=https://southeastasia.tts.speech.microsoft.com/cognitiveservices/v1
api_key=你的语音资源密钥
```

两个值均留空则直接使用本地；配置后重启收银程序，按“在线 → 系统语音 → 内置离线引擎 → 系统提示音”顺序回退。混合语言文本优先用支持逐段切换的引擎。在线请求最多等待 3 秒（含连接和音频下载），失败后 60 秒内直接走本地，之后再尝试在线。在线模式会把当前播报内容发送到所配置的语音服务。网络中断、401/403、非音频响应或播放拒绝都会回退，不影响服务卡片显示/完成；退出会取消在线请求和未播放队列。

协议固定为 POST SSML、`Ocp-Apim-Subscription-Key` 认证、`X-Microsoft-OutputFormat: riff-24khz-16bit-mono-pcm`，五语音色分别为 Xiaoxiao/Gadis/HoaiMy/Premwadee/Jenny。请勿把普通网页或其他不兼容的接口直接填入。参考 [Azure Speech REST 文档](https://learn.microsoft.com/en-us/azure/ai-services/speech-service/rest-text-to-speech)。在线成功日志为 `speech.online`；失败为 `speech.online_failed`（含错误代码及 HTTP 状态，不含密钥或正文）。

客户仅中英文有声音时，查看 `speech.failed`：`offline_engine_missing` 表示漏拷 `speech/espeak-ng.exe`；`offline_data_missing` 表示语音数据不完整；`offline_launch_failed` 的 `osCode` 可用于判断系统阻止运行；`offline_synthesis_failed` 含进程退出码。1.0.7 同时修复中文/特殊字符安装路径导致语音引擎无法读取资源的问题，改用 Unicode 工作目录和相对资源路径。本机已复现旧版失败并验证新版通过；仍需根据客户日志确认现场的具体原因。
