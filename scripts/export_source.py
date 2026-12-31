"""Export only reviewed public source and first-party assets; no installed binary."""
import argparse
from pathlib import Path
import plistlib
import re
import zipfile

ROOT = Path(__file__).resolve().parent.parent
FILES = (
    '.gitignore README.md LICENSE PRIVACY.md SECURITY.md CONTRIBUTING.md CHANGELOG.md '
    'RELEASING.md THIRD_PARTY_NOTICES.md LICENSES/Blood-MIT.txt '
    '.github/ISSUE_TEMPLATE/bug_report.md scripts/export_source.py '
    'evidence/limo-preview.png evidence/limo-focus.png evidence/limo-settings.png '
    'app/.gitignore app/Info.plist app/README.md app/build.sh app/install.sh app/integration.py '
    'app/package.blood app/main.blood app/transport.blood '
    'app/model.blood app/rules.blood app/tests.blood app/claude.blood app/codex.blood '
    'app/gemini.blood app/grok.blood app/shell/Logo.swift app/shell/Model.swift '
    'app/shell/Render.swift app/shell/Store.swift app/shell/Views.swift app/shell/main.swift '
    'app/brand/Limo/Limo.icns app/brand/Limo/Limo.svg app/brand/Limo/LimoTemplate.svg '
    'app/brand/Limo/Limo-Logo-on-light.png app/brand/Limo/Limo-Logo-on-dark.png '
    'app/brand/Limo/Limo-Logo-on-light.svg app/brand/Limo/Limo-Logo-on-dark.svg '
    'app/brand/Limo/Limo.png'
).split()
SENSITIVE = re.compile(
    rb'[/]Users[/][^/\s]+/|/Volumes[/]Work/|-----BEGIN (?:[A-Z ]+ )?PRIVATE KEY-----|'
    rb'\b(?:gh[pousr]_[A-Za-z0-9]{20,}|github_pat_[A-Za-z0-9_]{25,}|sk-[A-Za-z0-9_-]{24,})\b'
)

def validate():
    version = plistlib.loads((ROOT / 'app/Info.plist').read_bytes())['CFBundleShortVersionString']
    if not re.fullmatch(r'[0-9]+\.[0-9]+\.[0-9]+', version):
        raise SystemExit('Expected a numeric release version')
    values = []
    for name in sorted(FILES):
        path = ROOT / name
        if not path.is_file() or path.resolve() != path:
            raise SystemExit(f'Missing file or symlink: {name}')
        data = path.read_bytes()
        if path.suffix.lower() not in {'.icns', '.png'}:
            data.decode('utf-8')
            if SENSITIVE.search(data):
                raise SystemExit(f'Potential secret or private path in {name}')
        values.append((name, path, data))
    return version, values


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--check', action='store_true', help='validate the export without creating an archive')
    args = parser.parse_args()
    version, values = validate()
    if args.check:
        print(f'Limo v{version}: {len(values)} allowlisted files validated (no archive created)')
        return
    out = ROOT / 'dist' / f'Limo-{version}-source.zip'
    out.parent.mkdir(exist_ok=True)
    with zipfile.ZipFile(out, 'w', compression=zipfile.ZIP_DEFLATED) as archive:
        for name, path, data in values:
            info = zipfile.ZipInfo(f'Limo-{version}/{name}')
            info.create_system = 3
            info.external_attr = ((0o100755 if path.suffix == '.sh' else 0o100644) << 16)
            archive.writestr(info, data, compress_type=zipfile.ZIP_DEFLATED)
    with zipfile.ZipFile(out) as archive:
        if archive.testzip() is not None or len(archive.namelist()) != len(set(FILES)):
            raise SystemExit('Archive verification failed')
    print(f'{out.relative_to(ROOT)} ({len(values)} allowlisted files)')

if __name__ == '__main__':
    main()
