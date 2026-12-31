# Source releases

Start with a **source-only** release. Do not upload ad hoc-signed local builds. Work from an allowlisted export, not a recursive upload of the development folder.

Validate the release files without creating an archive using `/usr/bin/python3 -B scripts/export_source.py --check`. Create a ZIP only when approved.

```sh
/usr/bin/python3 -B scripts/export_source.py
unzip -t dist/Limo-0.12.0-source.zip
```

1. Extract the archive into a new directory. Follow the public build instructions and run the fake-CLI suite. Inspect the archive contents and scan them for secrets. The exporter’s checks are a guardrail, not a substitute for review.
2. Before making anything public, confirm the GitHub owner/repo, MIT licensing, and that the Limo name and first-party artwork can be distributed. Enable GitHub private vulnerability reporting before launch. Review provider terms, especially for the optional undocumented Grok fallback.
3. Publish only the exported files to a clean repository, tag the reviewed commit (`v0.12.0` for this candidate), and use [CHANGELOG.md](CHANGELOG.md) for release notes. A GitHub-generated source archive is sufficient. Do not publish a local `.app` by accident.
4. For later binary releases, separately review licensing of all compiled dependencies and perform Developer ID signing, Apple notarization and stapling, and a clean-Mac install test.

Excluded: private PRD, design studies and vendor marks, local builds, dev logs and account data.
