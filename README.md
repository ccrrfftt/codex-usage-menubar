# Codex Usage for macOS

简体中文 · [English](README.en.md)

在 macOS 菜单栏并排查看 Codex 与 Grok Build 的剩余额度和重置倒计时。

**当前推荐版本 1.9.1（build 19）**

**[下载最新版](https://github.com/ccrrfftt/codex-usage-menubar/releases/latest)**

<p align="center">
  <img src="Assets/screenshot.png" alt="Codex 与 Grok Build 在菜单栏并排显示，展开后上下显示两张额度卡片" width="360">
</p>

截图仅使用虚构演示数据。

- **双用量显示。** 左侧 C 代表 Codex，右侧 G 代表 Grok Build。剩余额度低于 20% 时圆环变红，点击后可查看上下两张用量卡片。
- **Codex 重置卡。** 查看可用数量和每张卡的到期时间。
- **中英文切换**：在面板右上角点击「EN / 中文」，自动记住上次选择。
- **按供电状态刷新。** 插电每 1 分钟、电池每 5 分钟，打开面板可按需补查。倒计时在本地更新。

## 安装

需要 **Apple Silicon Mac 和 macOS 14 或更新版本**。查询 Codex 用量需要已登录的 Codex / ChatGPT 桌面应用。

支持系统和个人「应用程序」目录，也能识别改名的 ChatGPT 桌面应用。已核对 ChatGPT 26.1117.41037 的内置 CLI 路径。服务端限制常规用量时，会显示明确提示。

1. 下载并解压最新版的 `Codex-Usage-版本号-macOS-arm64.zip`。
2. 把 `Codex Usage.app` 拖进「应用程序」，双击打开。

查询 Grok Build 额度需要支持 `grok usage --json` 的 Grok CLI。安装 CLI 后运行 `grok login` 登录。 [Grok Build CLI 官方说明](https://docs.grok.com/build/overview)

**升级**：先退出旧版，再替换 App。**退出**：点击面板中的「退出应用」。**删除**：退出后把 App 移到废纸篓。

当前安装包使用本地签名，尚未经过 Apple 公证。

原生应用，无需网页、Python 或 API Key；只读查询额度，不发起模型请求、不使用重置卡。不自动设置开机启动。

---

[开发说明](DEVELOPMENT.md) · [更新记录](CHANGELOG.md) · [图标来源](Assets/README.md)

个人项目，非 OpenAI 官方应用。

## 许可证

本项目的原创源码和文档采用 [MIT 许可证](LICENSE)。OpenAI 名称、图标等第三方素材（包括截图中的相关标识）不在该许可的授权范围内，详见[图标来源](Assets/README.md)。
