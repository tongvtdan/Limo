# Using Limo

Click the menu bar readout. Right-click to refresh or quit. Pick **Remaining** or **Used**, then choose **Windows** (all windows) or **Focus** (the tightest window per provider). Select a provider for details; select a reset time to switch between a countdown and local time. In Settings, choose what’s pinned, set aliases, change theme, or manage alerts and Open at Login.

## Connect a provider

Use the provider’s CLI to sign in; Limo does not ask for a password or API key. Enable or disable each source in Limo. Limo searches `~/.local/bin`, `/opt/homebrew/bin`, `/usr/local/bin`, and `~/.grok/bin`; the CLI process also receives a fixed system PATH. If Limo cannot find a CLI, install it in one of these supported locations and refresh.

- Claude and Gemini: if the response indicates model turns, charges, or tokens, Limo pauses that source. It also rejects responses where it cannot establish the response was free.
- Grok: the optional **Experimental Grok reading** uses an undocumented request through the local CLI. Leave it off unless you want to try it. Availability can change and a missing percentage is shown as unknown.
- Limo refreshes about every five minutes when active; it backs off on idle or failure. An inaccessible source does not become a zero quota.

## Uninstalling

To uninstall, quit Limo, remove the app, and remove its Open at Login item in **System Settings → General → Login Items & Extensions** if enabled. See [Privacy](../PRIVACY.md) for the local data that may remain.

[Build and test instructions](../CONTRIBUTING.md)
