# Privacy

Limo has no backend, analytics SDK, advertising, or crash-report upload. It invokes installed provider CLIs using their existing sign-ins. Those CLIs may contact their providers; provider terms and privacy policies apply to their traffic. Limo does not read CLI credential files directly or forward inherited provider API-key variables to its CLI subprocesses. It does not collect or display prompts or conversation history.

Limo stores preferences (including provider aliases), latest successful quota snapshots, blocked-source flags, and an alert ledger locally under the macOS preferences domain `local.dantino.Limo`. It uses `~/Library/Application Support/Limo/probe` as a working directory for CLI calls; the CLIs manage their own files and session behavior. Reports displayed in the UI can contain plan information, limits, and reset times. Treat those as private when sharing screenshots or logs.

Disconnecting a provider clears its saved Limo readings. Removing the app does not remove the preferences domain or change third-party CLI sign-ins. If you want to remove all Limo preferences, quit the app and run `defaults delete local.dantino.Limo`. You can separately remove the Limo support folder and any Open at Login item.
