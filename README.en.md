# Codex Usage for macOS

[简体中文](README.md) · English

See remaining Codex and Grok Build quota and reset countdowns side by side in the macOS menu bar.

**Current recommended release is 1.9.1 (build 19).**

**[Download the latest version](https://github.com/ccrrfftt/codex-usage-menubar/releases/latest)**

<p align="center">
  <img src="Assets/screenshot.png" alt="Codex and Grok Build side by side in the menu bar and stacked in the details panel" width="360">
</p>

Screenshot uses fictional demo data only.

- **Two quotas in the menu bar.** The left ring is marked C for Codex and the right ring is marked G for Grok Build. A ring turns red below 20% remaining. Click to see the two stacked usage cards.
- **Codex reset cards.** See the available count and expiry dates.
- **Chinese and English:** click **EN / 中文** at the top right of the panel. Your choice is remembered.
- **Automatic updates.** Updates run every minute on AC power and every 5 minutes on battery. Opening the panel can refresh older data on demand. The countdown runs locally.

## Install

Requires an **Apple Silicon Mac with macOS 14 or later**. Codex usage requires a signed-in Codex or ChatGPT desktop app.

The app searches both system and user Applications folders and recognizes renamed ChatGPT desktop installations. The bundled CLI path was checked against ChatGPT 26.1117.41037. A warning appears when the server blocks included usage.

1. Download and unzip the latest `Codex-Usage-VERSION-macOS-arm64.zip`.
2. Drag `Codex Usage.app` into **Applications**, then open it.

Grok Build usage requires a Grok CLI version that supports `grok usage --json`. Install the CLI and sign in with `grok login`. [Official Grok Build CLI guide](https://docs.grok.com/build/overview)

**Upgrade:** quit the old version before replacing the app. **Quit:** click **Quit** in the panel. **Uninstall:** quit, then move the app to Trash.

The current app is locally signed and has not been notarized by Apple.

A native app with no browser, Python, or API key requirement. It only reads usage information: it does not make model requests or redeem reset cards. It does not enable launch at login automatically.

---

[Development notes (Chinese)](DEVELOPMENT.md) · [Changelog (Chinese)](CHANGELOG.md) · [Icon attribution](Assets/README.md)

A personal project, not an official OpenAI app.

## License

Original source code and documentation in this project are licensed under the [MIT License](LICENSE). Third-party assets, including OpenAI names, icons, and marks shown in screenshots, are not covered by that license grant. See [Icon attribution](Assets/README.md).
