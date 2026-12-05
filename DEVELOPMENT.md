# 开发与实现

## 显示与用量规则

- 优先读取 `rateLimitsByLimitId`；不存在时兼容旧的 `rateLimits`。
- 剩余比例按 `100 - usedPercent` 计算，限制在 0–100%。缺失数据展示为 `—`。
- 主数字显示 Codex 主额度中剩余比例最低的周期；同一周期的重置倒计时显示在第二行。一天及以上显示 `2d3h`，不足一天显示 `2h15m`，不足一小时显示 `0h45m`。缺失或已到期的倒计时显示 `—`。
- 菜单栏两行文字以 10 pt 居中对齐，百分比使用粗体，倒计时使用常规字重。
- 菜单栏左侧为 Codex（C），右侧为 Grok Build（G）。点击任一位置展开同一个面板，Codex 在上，Grok Build 在下。
- 菜单栏圆环与主数字共用剩余额度：从顶部顺时针绘制，100% 为满环，0% 为空环；严格低于 20% 时显示红色，未知额度为空的中性环。
- 圆环占 16 × 16 pt，两组圆环和文字合成为一张 2× 位图，通过原生菜单栏按钮显示。内容变化时才替换图像，正常额度使用系统模板着色。
- 打开面板时，如果上次查询已过 1 分钟，尝试立即更新。手动刷新仍可立即发起查询，受连续请求冷却和系统状态限制。
- 断网保留最近成功数据，在百分比后显示提示点，详情中明确提示旧数据。
- 重置时间已过时，详情和菜单栏提示显示“等待额度更新”，保留上次收到的百分比。

“其他额度”整行都能点击展开和折叠。面板采用紧凑布局，顶部固定，展开内容向下增加，取消了窗口缩放动画。

## 中英文界面

点击面板右上角的「EN / 中文」即可切换。首次使用默认中文，选择保存在本应用的 `displayLanguage` 偏好中；不修改 macOS 的系统语言。日期、时间、额度周期、错误和辅助功能提示同步切换。

双语文案与格式集中在 `Models/AppLanguage.swift`。错误保存为类型而不是已翻译的字符串，因此已有错误也能即时换语言。语言切换只发布一次本地状态，不读取网络，不调整查询定时器。

1.5.0 验证：40 项模型检查和 32 项运行检查通过；本机确认中英文双向切换、英文日期和提示、切换时保留展开状态，以及退出重启后恢复语言选择。

## 节能运行方式

| 状态 | 自动查询频率 |
| --- | --- |
| 插电 | 每 1 分钟 |
| 使用电池 | 每 5 分钟 |
| 系统休眠、屏幕熄灭、用户会话不活跃、离线 | 暂停，恢复后更新 |

- 电源、显示器、休眠和网络变化使用系统通知，避免轮询探测。
- 菜单栏倒计时使用一次性显示定时器，在下一次小时或分钟变化时更新；休眠、熄屏、用户会话不活跃或倒计时已到期时停止。离线时仍可根据上次收到的重置时间显示倒计时。
- 自动查询使用独立的一次性定时器。显示更新和查询都允许系统合并唤醒，显示更新只读取已有数据。
- 每次查询结束后释放 Codex 查询子进程，菜单展开时也不保持闲置连接。
- 休眠、离线或退出会取消正在等待的查询；握手和查询共用一个 25 秒总超时。
- 查询进程优先通过关闭输入正常退出，异常不退出时采用有时限的清理；正常退出应用会等待当前查询清理完成。
- 每次查询仅在开始和完成时发布界面状态；菜单栏值未变化时跳过更新。
- 重置卡排序和额度分组只在收到新数据时计算。发布包使用 Release 优化构建。
- 反复失败时逐步延长重试，最长 30 分钟；断网期间不定时重试。
- 不保持系统唤醒，不禁用 App Nap，不更改 macOS 的电池设置。

定时器容差与系统事件监听参考 [Apple 能效指南](https://developer.apple.com/library/archive/documentation/Performance/Conceptual/power_efficiency_guidelines_osx/Timers.html)。

重置卡按最早到期顺序显示日期和时间。未返回的明细或到期时间会明确显示为未知，不推断“永久有效”，也不自动消耗卡片。

## Codex 客户端兼容

查询时在系统和个人「应用程序」目录中查找 `ChatGPT.app` / `Codex.app`。优先使用 `Contents/Resources/codex-cli/bin/codex` 启动入口，兼容同目录的 `CodexCLI.app` 原生程序和旧版 `Contents/Resources/codex`。标准安装路径不可用时，按 `com.openai.codex` bundle ID 查找改名的桌面应用，再尝试独立 CLI。忽略目录及没有执行权限的候选项。每次查询重新查找，客户端升级后无需重启监测 App。

已核对新版 ChatGPT 桌面应用 26.1117.41037（build 29803，内置 Codex CLI 0.171.0-alpha.13）的 Bundle ID 与 CLI 路径。额度字段继续使用 [account/rateLimits/read](https://github.com/openai/codex/tree/rust-v0.171.0/codex-rs/app-server)，并兼容 Codex CLI 0.171.0 的可选字段。测试样例仅使用虚构数据。

解析 `ordinaryUsageAllowed`：明确为 `false` 时，即使剩余比例大于零或重置时间已过，也在面板、菜单栏提示和辅助功能文本中提示常规用量暂不可用；原始百分比保持原值。字段缺失或 `null` 保留为未知，不转成已允许。原有额度/支出限制提示继续生效。菜单栏状态点表示数据新鲜度，不表示账户已获准使用。

实时兼容性检查可运行 `./script/check_live.sh`。该脚本使用生产连接代码执行一次只读查询，只输出检测到的 CLI 版本与验证结果，不输出账户标识、额度数值或卡片明细。它是开发时手动运行的检查，不会加入 App 的后台刷新。


## 从源码构建

安装支持 Swift 6 的 Xcode Command Line Tools。项目没有第三方 Swift 包依赖。

Grok Build 额度来自支持 `grok usage --json` 的官方 CLI。App 在标准用户或系统路径查找该命令，由 CLI 使用现有登录。两项用量独立刷新，共用系统的睡眠、供电和网络状态。Grok CLI 缺失或查询失败时，对应卡片显示状态提示。可运行 `./script/check_live.sh --grok` 同时验证两项额度读取。

```sh
./script/check.sh                  # 模型、圆环渲染和运行检查，无需完整 Xcode
./script/build_and_run.sh          # 构建并运行
./script/build_and_run.sh --build-only
./script/package.sh                # 以 Release 构建，在 dist/ 生成 app、ZIP 和 SHA-256
```

构建目录为 `.build/local`，也可以用 `CODEX_USAGE_BUILD_ROOT` 指定其他位置。日常构建默认为 Debug，可用 `CODEX_USAGE_CONFIGURATION=release` 覆盖；打包始终使用 Release。Codex 项目里的 Run 动作指向同一个构建入口。

版本与构建号以 `script/build_and_run.sh` 生成的 Info.plist 为唯一来源。兼容的新功能升次版本，不兼容变更升主版本，修复和维护升补丁版本。`script/package.sh` 从 App 读取版本，并将版本、平台和架构写入 ZIP 文件名。

改动 App 源码、Swift 包配置、安装包图标或构建打包脚本的 PR，在同一条 PR 中更新应用版本号、构建号和 `CHANGELOG.md`。版本和构建号须高于最新的 `main`，版本标签须可用。变更条目沿用 `## X.Y.Z · 日期`，测试版在标题最后加「预发布」。在同一 PR 补交修复时沿用计划版本。如果其他 PR 先占用了该版本，更新分支后重新选择版本和构建号。

在本机运行 `./script/check.sh` 验证 App 改动。指向 `main` 的 PR 在 GitHub 上运行 Ubuntu 的 `plan` 检查，核对版本、构建号、标签和更新记录。文档、测试和 CI 维护的 PR 可以沿用当前版本。

本仓库分支指向 `main` 的正式 PR 通过 `plan` 后，由 **Auto-merge repository PRs** 按分支规则自动合并。草稿标记为 **Ready for review** 后进入同一流程。来自 fork 的 PR 由维护者合并。

App 改动合入 `main` 后，Actions 在 Apple Silicon runner 上从合并提交构建和打包，核验 ZIP 里的版本、签名、架构和 SHA-256，再发布 Git 标签、GitHub Release 与下载附件。正式版通过后更新 Releases 的 Latest 入口。项目测试在本机执行。

由 Actions 自动合并时，**Project Release** 会收到该 PR 的合并提交 SHA，并以这个提交为准决定是否发版。

需要补发 `main` 上已经合入且尚未发布的版本时，在 GitHub Actions 的 **Project Release** 中选择 `main`，开启 **Publish the current version from main after verifying the ZIP** 后运行。默认手动运行只验证打包。若某次发布已经创建了标签或草稿，优先重跑原工作流，沿用原发布提交。

## 结构

- `App/`：应用入口、启动和退出生命周期。
- `Services/StatusItemController.swift`：原生菜单栏按钮和 SwiftUI 弹出面板之间的边界。
- `Services/StatusItemRing.swift`：按剩余额度绘制菜单栏圆环。
- `Services/CodexConnection.swift`：串行管理只读 Codex app-server 连接。
- `Stores/UsageStore.swift`：刷新、错误和数据时效状态。
- `Services/RefreshScheduler.swift`：单次定时器的创建、时间容差和取消。
- `Services/StatusItemArtwork.swift`：合成菜单栏位图，图像随可见内容变化更新。
- `Models/`：额度模型与展示规则。
- `Models/UsageState.swift`：一次发布的界面状态和去重后的菜单栏数据。
- `Views/`：主布局，以及额度、重置卡和其他额度三个独立视图。

上述代码目录均位于 `Sources/CodexUsage/`。

运行检查使用本地模拟查询进程，覆盖取消、超时、重连、旧结果丢弃和资源释放，不连接真实账户。设计审查与测量边界见 [REVIEW.md](REVIEW.md)。

## 隐私与范围

只调用本机 Codex 程序的初始化和 `account/rateLimits/read`，不发起模型请求、不兑换重置券、不购买额度、不修改登录、不读取对话。认证由 Codex 自己处理，应用不读取或复制登录凭据。

额度仅留在内存中。独立运行状态位于当前用户缓存目录的 `local.codexusage.menubar` 中；删除这个工具不会删除或退出你的 Codex 账户。

语言偏好单独保存在 macOS 的应用偏好中，不保存账户数据。

本项目是个人工具，并非 OpenAI 官方应用。Codex 图标资源的归属见 [Assets/README.md](Assets/README.md)。

## 发布隐私检查

构建脚本会替换个人源码与构建目录，移除调试专用符号，并在签名前检查二进制中是否残留个人路径；检查不通过时停止打包。Release ZIP 和 SHA256SUMS 必须来自同一次已验证打包。

公开截图由 `./script/render_demo.sh` 离线生成，使用固定的虚构额度和日期，并标注演示数据。渲染器不读取账户、登录凭据或本机 Codex，也不访问网络。

发布前仍需检查提交邮箱、全部待公开历史、配置与文档、图片元数据和最终附件。路径检查不能替代完整的密钥与个人信息检查；提交使用 GitHub noreply 邮箱。
