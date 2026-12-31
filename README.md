# Limo

Initial source release: **v0.12.0**.

**See what’s left of your AI subscription limits, without leaving your Mac’s menu bar.**

<table>
  <tr><th>Windows · Dark</th><th>Focus · Light</th></tr>
  <tr>
    <td valign="top"><img src="evidence/limo-preview.png" width="372" alt="Limo in dark mode showing all quota windows"></td>
    <td valign="top"><img src="evidence/limo-focus.png" width="372" alt="Limo in light mode showing the tightest quota window per provider"></td>
  </tr>
</table>

Screenshots use sample quota data. [See Settings in v0.12.0](evidence/limo-settings.png).

Limo reads the subscription windows reported by Claude Code, Codex, Google Antigravity (Gemini), and Grok. See remaining or used capacity and the next reset. It’s not a token counter, API billing dashboard, or prediction of how much work a quota will cover.

- Pin one provider or several. Switch between **Windows** (all windows) and **Focus** (the tightest window).
- See stale or unavailable readings as unknown, not zero.
- Optionally enable macOS notifications for low capacity.

## Platform support

| Platform | Status |
| --- | --- |
| macOS on Apple Silicon | Supported target: macOS 15 or later. Tested on macOS 27.3; earlier versions have not been verified. |
| macOS on Intel | Not supported by this build. |
| Windows | Not supported or tested. No Windows build is available. |
| Linux | Not supported or tested. No Linux build is available. |

## Build and run

**Apple Silicon · macOS 15+ · Xcode Command Line Tools · Blood 0.0.28 · Python 3.**

1. Install the Xcode Command Line Tools (`xcode-select --install`) and the pinned [Blood 0.0.28 release](https://github.com/anomalyco/blood/releases/tag/v0.0.28). Follow the [Blood setup guide](https://github.com/anomalyco/blood#get-started), and confirm `blood --version` reports `0.0.28`. The build also checks `~/.blood/bin`.
2. Install and sign in to the **provider CLIs you use**. They are optional for building and testing and are never bundled.
3. From this directory:

   ```sh
   sh app/build.sh
   /usr/bin/python3 -B app/integration.py
   open dist/Limo.app
   ```

To install for your user, run `sh app/install.sh`. This installs to `~/Applications/Limo.app`. Quit any running Limo instance before launching another copy from `dist/`. Builds are signed ad hoc for local use; v0.12.0 is **source only**, not a signed or notarized download.

## Provider support

| Provider | CLI | How limits are read |
|---|---|---|
| Claude | `claude` | Auth status and `/usage`; report formatting can change. |
| Codex | `codex` | App Server `account/rateLimits/read`. |
| Gemini | `agy` | `agy usage --json` where the CLI exposes quota windows. |
| Grok | `grok` | `grok usage --json` where supported. An undocumented fallback is off by default; opt in from Settings. |

Coverage depends on your CLI version, account and plan. Limo is independent and not endorsed by the providers. Provider names identify compatible services; the public build uses system symbols, not vendor logos.

[User guide](app/README.md) · [Privacy](PRIVACY.md) · [Contributing](CONTRIBUTING.md) · [Security](SECURITY.md) · [Changelog](CHANGELOG.md) · [MIT license](LICENSE)
