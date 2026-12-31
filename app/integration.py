"""Drives the built engine against fake CLIs. Run: python3 -B integration.py (after build.sh)."""
import json, os, plistlib, stat, subprocess, sys, tempfile, time
from pathlib import Path

ENGINE = Path(__file__).resolve().parent.parent / 'dist/Limo.app/Contents/MacOS/quota'
NOW = 1798682400  # 2026-12-31 02:00 UTC
failed = []


def check(name, ok, detail=''):
    print(('pass ' if ok else 'FAIL ') + name + ('' if ok else f'  {detail}'))
    if not ok:
        failed.append(name)


def fake(folder, name, body):
    path = folder / name
    path.write_text('#!/bin/sh\n' + body)
    path.chmod(path.stat().st_mode | stat.S_IXUSR)
    return str(path)


def run(mode, program, cwd, stdin=None, env=None, now=NOW, extra=()):
    args = [str(ENGINE), mode] + ([] if mode == 'rules' else [program, str(cwd), str(now), *extra])
    out = subprocess.run(args, input=stdin, capture_output=True, text=True, timeout=90, env=env)
    return json.loads(out.stdout), out


def codex_script(reply):
    return (
        'read a; printf \'%s\\n\' \'{"id":1,"result":{}}\'\n'
        'read b; read c\n'
        'printf \'%s\\n\' \'{"method":"noise/notification","params":{"id":2}}\'\n'
        f"printf '%s\\n' '{reply}'\n"
        'sleep 30\n'
    )


def claude_script(status, report):
    return f"if [ \"$1\" = auth ]; then printf '%s' '{status}'; else printf '%s' '{report}'; fi\n"


with tempfile.TemporaryDirectory(dir=os.environ.get('TMPDIR')) as tmp:
    d = Path(tmp)
    weekly = {"usedPercent": 25, "windowDurationMins": 10080, "resetsAt": NOW + 1000}
    good = json.dumps({"id": 2, "result": {"accountId": "secret-account", "rateLimits": {"planType": "plus", "primary": weekly, "secondary": None}}})
    started = time.time()
    snap, out = run('codex', fake(d, 'c-ok', codex_script(good)), d)
    check('codex reads past notifications', snap['state'] == 'ok' and snap['windows'][0]['left'] == 75, snap)
    check('codex does not wait for the server to exit', time.time() - started < 5)
    check('account id never leaves the engine', 'secret-account' not in out.stdout)
    handshake = fake(d, 'c-client', 'IFS= read -r request; printf "%s\\n" "$request" > client.json\n')
    run('codex', handshake, d)
    client = json.loads((d / 'client.json').read_text())['params']['clientInfo']
    bundle = plistlib.loads((ENGINE.parents[1] / 'Info.plist').read_bytes())
    check('codex identifies this Limo release', client == {'name': 'limo', 'version': bundle['CFBundleShortVersionString']}, client)
    signed_out = json.dumps({"id": 2, "error": {"code": -1, "message": "Not logged in: authentication required"}})
    check('codex signed out', run('codex', fake(d, 'c-auth', codex_script(signed_out)), d)[0]['state'] == 'reconnect')
    check('codex garbage', run('codex', fake(d, 'c-bad', 'echo nonsense\n'), d)[0]['state'] == 'error')
    check('codex missing', run('codex', str(d / 'absent'), d)[0]['state'] == 'not_installed')

    status = json.dumps({"loggedIn": True, "authMethod": "claude.ai", "subscriptionType": "pro", "orgId": "org-secret", "email": "person@example.com"})
    text = ('You are currently using your subscription to power your Claude Code usage\\n\\n'
            'Current session: 20% used · resets Dec 31 at 3am (UTC)\\n'
            'Current week (all models): 50% used · resets Jan 4, 2027 at 10pm (UTC)')
    free = '{"num_turns":0,"total_cost_usd":0,"is_error":false,"result":"' + text + '"}'
    snap, out = run('claude', fake(d, 'a-ok', claude_script(status, free)), d)
    check('claude reads both windows', snap['state'] == 'ok' and [w['left'] for w in snap['windows']] == [80, 50], snap)
    check('claude identity is not echoed', 'org-secret' not in out.stdout and 'example.com' not in out.stdout)
    paid = free.replace('"num_turns":0', '"num_turns":1')
    check('claude paid report refused', run('claude', fake(d, 'a-paid', claude_script(status, paid)), d)[0]['state'] == 'blocked')
    out_status = json.dumps({"loggedIn": False})
    check('claude signed out', run('claude', fake(d, 'a-out', claude_script(out_status, free)), d)[0]['state'] == 'reconnect')
    key_status = json.dumps({"loggedIn": True, "authMethod": "api_key"})
    check('claude api key login', run('claude', fake(d, 'a-key', claude_script(key_status, free)), d)[0]['state'] == 'unsupported')
    check('claude garbage', run('claude', fake(d, 'a-bad', 'echo nonsense\n'), d)[0]['state'] == 'format')
    check('claude missing', run('claude', str(d / 'absent'), d)[0]['state'] == 'not_installed')

    spy = fake(d, 'a-env', 'env > "' + str(d / 'seen-env') + '"\nif [ "$1" = auth ]; then printf \'%s\' \'' + status + "'; else printf '%s' '" + free + "'; fi\n")
    run('claude', spy, d, env=dict(os.environ, ANTHROPIC_API_KEY='sk-test', OPENAI_API_KEY='sk-test'))
    seen = (d / 'seen-env').read_text()
    check('api keys are not passed to the CLI', 'sk-test' not in seen)
    check('CLI runs in UTC', '\nTZ=UTC\n' in '\n' + seen)

    started = time.time()
    snap = run('codex', fake(d, 'c-hang', 'echo $$ > "' + str(d / 'pid') + '"\nexec sleep 120\n'), d)[0]
    took = time.time() - started
    check('hung CLI times out', snap['state'] == 'timeout' and took < 40, f'{snap} {took:.0f}s')
    pid = int((d / 'pid').read_text())
    try:
        os.kill(pid, 0)
        alive = True
    except ProcessLookupError:
        alive = False
    check('hung CLI is not left running', not alive)

    def agy(body):
        return f"printf '%s' '{body}'\n"

    quota = dict(status='SUCCESS', num_turns=0, usage=dict(total_tokens=0), command=dict(data=dict(groups=[
        dict(name='Gemini Models', buckets=[dict(id='w', window='weekly', remaining_fraction=0.73, reset_time='2027-01-05T22:34:32Z')])])))
    snap = run('gemini', fake(d, 'g-ok', agy(json.dumps(quota))), d)[0]
    check('gemini reads remaining', snap['state'] == 'ok' and round(snap['windows'][0]['left']) == 73, snap)
    spent = dict(quota, num_turns=1)
    check('gemini paid report refused', run('gemini', fake(d, 'g-paid', agy(json.dumps(spent))), d)[0]['state'] == 'blocked')
    signed = fake(d, 'g-out', 'echo "Error: Please sign in to view account usage." >&2\nexit 1\n')
    check('gemini signed out', run('gemini', signed, d)[0]['state'] == 'reconnect')
    check('gemini garbage', run('gemini', fake(d, 'g-bad', 'echo nonsense\n'), d)[0]['state'] == 'format')
    check('gemini missing', run('gemini', str(d / 'absent'), d)[0]['state'] == 'not_installed')

    billing = json.dumps({"jsonrpc": "2.0", "id": 2, "result": {"subscription_tier": "Free", "config": {
        "creditUsagePercent": 100.0, "currentPeriod": {"type": "USAGE_PERIOD_TYPE_WEEKLY", "end": "2026-12-31T23:41:22.345+00:00"}}}})
    refusal = 'echo "Error: grok usage can\'t show your plan\'s usage here yet. Run /usage inside grok instead." >&2; exit 1'

    def grok(name, usage, answer):
        return fake(d, name, (
            f'case "$*" in *agent*) echo asked >> "{d}/{name}.agent";;\n'
            f'*) {usage};; esac\n'
            'read a; printf \'%s\\n\' \'{"jsonrpc":"2.0","id":1,"result":{}}\'\n'
            'read b\n'
            'printf \'%s\\n\' \'{"jsonrpc":"2.0","id":2,"method":"client/request","params":{}}\'\n'
            f"printf '%s\\n' '{answer}'\n"
            'sleep 30\n'))

    snap = run('grok', grok('k-route', refusal, billing), d, extra=['experimental'])[0]
    check('grok falls back and says so', snap['state'] == 'ok' and snap['experimental'] and snap['windows'][0]['left'] == 0, snap)
    snap = run('grok', grok('k-off', refusal, billing), d)[0]
    check('grok experimental off', snap['state'] == 'route' and not (d / 'k-off.agent').exists(), snap)
    official = json.dumps({"status": "ok", "plan": "Pro", "period": "weekly", "usedPercent": 40, "resetsAt": "2027-01-05T00:00:00Z"})
    snap = run('grok', grok('k-doc', f"printf '%s' '{official}'; exit 0", billing), d, extra=['experimental'])[0]
    check('grok prefers the documented command', snap['state'] == 'ok' and not snap['experimental'] and snap['windows'][0]['left'] == 60
          and not (d / 'k-doc.agent').exists(), snap)
    denied = json.dumps({"jsonrpc": "2.0", "id": 2, "error": {"code": -32000, "message": "Authentication required"}})
    check('grok signed out', run('grok', grok('k-out', refusal, denied), d, extra=['experimental'])[0]['state'] == 'reconnect')
    gone = json.dumps({"jsonrpc": "2.0", "id": 2, "error": {"code": -32601, "message": "Method not found"}})
    check('grok request removed by an update', run('grok', grok('k-gone', refusal, gone), d, extra=['experimental'])[0]['state'] == 'format')
    check('grok missing', run('grok', str(d / 'absent'), d, extra=['experimental'])[0]['state'] == 'not_installed')

    reading = dict(provider='claude', state='ok', plan='', account='x', observed=NOW, partial=False, experimental=False,
                   windows=[dict(id='week', label='Week', scope='', minutes=10080, used=85, left=15, reset=NOW + 500)])
    base = dict(now=NOW, order=['claude'], pinned=['claude'], snapshots=[reading], ledger=[])
    first = run('rules', None, d, stdin=json.dumps(base))[0]
    again = run('rules', None, d, stdin=json.dumps(dict(base, ledger=first['ledger'])))[0]
    check('alert fires once', len(first['alerts']) == 1 and again['alerts'] == [], (first, again))

print(f'{len(failed)} failed')
sys.exit(1 if failed else 0)