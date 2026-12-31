# Contributing to Limo

Small fixes, clearer docs, and sanitized provider fixtures are welcome. Before beginning a large feature, open an issue describing the problem and the smallest change that solves it. Keep provider-specific behavior in its adapter and keep UI code in the Swift shell.

## Build and test

Use the [setup in the README](README.md#build-and-run); pin Blood to 0.0.28 (`blood toolchain install 0.0.28` and `blood toolchain default 0.0.28` on installations that use Blood’s toolchain manager). The build refuses other compiler versions because Blood changes rapidly before 1.0.

```sh
sh app/build.sh                                 # Blood check, lint, test, build; Swift compile and ad hoc signing
/usr/bin/python3 -B app/integration.py           # fake CLI tests; no provider logins required
"dist/Limo.app/Contents/MacOS/Limo" --render dist/ui-review  # fixture screenshots; no provider requests
```

- `app/*.blood`: provider adapters, CLI transports, normalized snapshots, display/alert rules, and unit tests.
- `app/shell/*.swift`: menu bar, popover, app lifecycle, preferences and notifications.
- `app/integration.py`: provider CLI and failure fixtures. Add a fixture for an adapter regression.
- `app/brand/Limo`: first-party marks and icons. Don’t add provider wordmarks or logos to the release.

In pull requests, describe what changed and paste the checks you ran. Test light and dark panels for UI changes. Fixtures must be synthetic or sanitized: remove emails, account identifiers, paths, tokens, session IDs and actual account data. Report security problems using [SECURITY.md](SECURITY.md), not a public issue.
