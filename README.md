# MT Agent（MT 智能体复刻 · 骨架版）

iOS 16+ / SwiftUI / 无第三方依赖。当前实现的是复刻方案里的**方案一（运行时展示）+ 方案二前半段（下载、校验、重签、探活、完整性）**，方案三的对话引擎尚未接入。

## 已实现

- 扫描 `Documents/ExtractedTools/`（以及 App 内 `ManagedRuntimes/`）下的运行时目录
- 解析 `manifest.json` 契约：`components` / `install.path_entries` / `environment` / `probe` / `required_paths` / `sign_paths`
- 状态判定：`ready` / `broken`（目录为空）/ `unknown`（manifest 缺失或解析失败）
- 详情页展示 PATH 注入、环境变量、探活命令、签名清单、原始 JSON
- 探活：`posix_spawn` + 管道读取，按 `probe.contains` 判定匹配
- 完整性：逐文件 SHA256 流式计算，登记 / 校验（`RuntimeSecurity/integrity-v1.json`）
- 下载器：GitHub 代理前缀重试 + Range 断点续传 + 进度回调（供后续 Runtime 生命周期使用）
- ldid 重签工具（需设备上存在 `TheosRuntime/usr/bin/ldid`）

## 目录

```
MTAClone/
├── project.yml                 # XcodeGen 工程定义
├── MTA/
│   ├── App/                    # 入口与全局状态
│   ├── Models/                 # manifest 契约与运行时模型
│   ├── Services/               # 扫描 / 进程 / 完整性 / 下载 / 签名
│   ├── UI/                     # 赛博风列表、详情、设置
│   ├── Resources/              # Info.plist、Assets
│   └── MTA.entitlements        # TrollStore 私有权限
└── .github/workflows/build-ipa.yml
```

## 构建

本地（需 macOS + Xcode 15）：

```bash
brew install xcodegen
cd MTAClone
xcodegen generate
open MTA.xcodeproj
```

云端出未签名 IPA：推到 GitHub 仓库后 `Actions → Build Unsigned IPA`，产物在 Artifacts 里。未签名 IPA 只能走 TrollStore 安装；装完需要用 TrollStore 的方式给二进制应用 entitlements（或自行 `ldid -S MTA.entitlements MTA.app/MTA`）。

## 使用

1. 把 `ExtractedTools` 整个文件夹拷进 App 的 Documents（文件 App → 我的 iPhone → MT Agent → ExtractedTools）。
2. 打开 App，下拉刷新，列表出现 8 个运行时。
3. 进详情页点「运行探活」验证工具链；点「登记指纹」建立完整性基线。

## 硬门槛（必须知道）

- `platform-application`、`no-sandbox`、`no-container`、`persona-mgmt`、`proc_info-allow` 均为 Apple 私有 entitlements，**普通 Xcode 签名 / TestFlight / App Store 拿不到**，只有 TrollStore 侧载或企业证书 + MDM。
- 没有这些权限时：App 仍能扫描目录、解析 manifest、展示 UI，但 `posix_spawn` 任意二进制、访问沙盒外路径会失败——列表里的「运行探活」会报错。
- 本仓库不做原版的 `build_authorized=no` 策略门禁，也不含任何绕过能力——状态只按磁盘实际情况判定。

## 下一步（方案二/三）

1. 解压器（tar.gz，保留软链接 / 硬链接 / 权限）+ SWCompression 依赖
2. 运行时安装编排：下载 → SHA256 → 解压 → 重签 → 探活 → 登记 → 状态流转
3. 对话层：Provider 抽象（OpenAI / Anthropic / OpenAI 兼容）、SSE 流式、工具调用、SQLite 会话
4. codex-cli 直连路线（最省力）：`posix_spawn` 调 `codex` 并解析 stdout

---

## B 方案：对话助手（本轮新增）

- 聊天界面：流式输出、Markdown 内联渲染、代码块独立展示、工具调用气泡
- Provider：OpenAI 兼容接口（`/chat/completions` SSE），可填 DeepSeek / GLM / Moonshot / OpenRouter 等
- Key 存 Keychain，Base URL 与模型存 UserDefaults
- 工具调用：`execute_command` / `read_file` / `write_file` / `list_directory` / `search_files`，OpenAI function calling 格式
- 逐次审批：每次工具执行前弹确认框，可关；模型最多连续调 5 层
- 工具读写在沙盒目录内（Documents / Application Support / tmp），越界直接拒绝
- 会话持久化：`Application Support/Conversations/<uuid>.json`

限制：没有私有 entitlements 时 `execute_command` 只会返回失败；Anthropic 原生协议暂未接（用 OpenAI 兼容代理即可）。

## 会话权限（B 方案）

- 每个会话一个权限模式，默认 `restricted`（受限）。新会话顶部权限条可切换。
- 受限白名单：`git `、`ls`、`cat `、`rg `、`grep `、`find `、`python3 `、`node `、`npm`、`pip3 `、`wc`、`head`、`tail`、`file `；禁止路径前缀：`/var/jb`、`/usr/bin`、`/private/var/containers/Bundle`、`/System`、`/usr/libexec`。
- 拦截点在执行层：`ToolExecutor.run(_:permission:)` 在 `posix_spawn` 之前判定，不是 UI 层假拦。
- 会话中途切到「全权限」需二次确认；切换后追加一条系统消息，模型下一轮就能看到权限变化。
- 持久化：会话 JSON 里携带 `permissionMode` 字段（与原设计文档的 `conversations.permission_mode` 等价；当前工程未引入 SQLite）。

## Entitlements

`MTA/MTA.entitlements` 已对齐 MT 智能体 11 项私有权限，`application-groups` 使用自己的前缀 `group.com.mtagent.app`（照抄原版 `group.wiki.qaq.codexapp` 会导致 TrollStore 校验失败）。

只有 TrollStore 能注入这套 `platform-application` / `no-sandbox` 权限；普通签名下 App 可启动、可扫描、可聊天，但 `posix_spawn` 任意二进制会失败。
