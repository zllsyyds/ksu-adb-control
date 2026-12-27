# SPDX-FileCopyrightText: 2026 zllsyyds
# SPDX-License-Identifier: MIT
# 在独立临时目录模拟系统状态，不调用真实手机。
import base64, hashlib, json, os, re, shutil, subprocess, tempfile
from pathlib import Path

SOURCE = Path(__file__).resolve().parents[2]
with tempfile.TemporaryDirectory(prefix='i13-migrate-') as td:
    root = Path(td); data = root / 'data'; state = data / 'state'; mod = root / 'mod'
    (mod / 'bin').mkdir(parents=True); state.mkdir(parents=True)
    source_file = Path.cwd() / 'mod/bin/integrity13.sh'
    if not source_file.exists():
        source_file = SOURCE / 'bin/integrity13.sh'
    if source_file.resolve() != (mod / 'bin/integrity13.sh').resolve():
        shutil.copy2(source_file, mod / 'bin/integrity13.sh')
    (data / 'config.prop').write_text('AUTO_SWITCH=开启\nADB_TIMEOUT=0\n', encoding='utf-8')
    (data / 'applist.txt').write_text('org.example.base\n')
    (data / 'scenes.v1').write_text('1 6162 1234567 0 0 usb - - - -\n')
    env = dict(os.environ, DATA_DIR=str(data), STATE_DIR=str(state), MODDIR=str(mod),
        INTEGRITY13_ROOT=str(data/'i13'), INTEGRITY13_DEVICE_PROBE='0',
        INTEGRITY13_DEVICE_MODEL='Fixture Phone', INTEGRITY13_DEVICE_NAME='fixture',
        INTEGRITY13_DEVICE_BRAND='fixture', INTEGRITY13_DEVICE_SDK='35', INTEGRITY13_DEVICE_ABI='fixture64')

    def call(*args, data_in=None, ok=True):
        r = subprocess.run(['sh', '-c', '. "$MODDIR/bin/integrity13.sh"; integrity13_cmd integrity13 "$@"', 'sh', *args],
            input=data_in, text=True, capture_output=True, env=env, timeout=45)
        if ok and r.returncode:
            raise AssertionError((args, r.returncode, r.stdout[-2000:], r.stderr[-2000:]))
        return r

    def value(text, key):
        m = re.search(r'(?:^|\s)' + re.escape(key) + r'=([^\s]+)', text, re.M)
        assert m, (key, text)
        return m.group(1)

    def digest_dir(folder):
        folder.mkdir(parents=True, exist_ok=True)
        lines = []
        for f in sorted(folder.iterdir(), key=lambda p: p.name):
            if f.is_file() and f.name != '.digest':
                lines.append(hashlib.sha256(f.read_bytes()).hexdigest() + '  ./' + f.name)
        (folder/'.digest').write_text('\n'.join(lines)+'\n')

    profile = data/'history9/space.10'; profile.mkdir(parents=True)
    (profile/'config.prop').write_text('AUTO_SWITCH=开启\nADB_TIMEOUT=10\n', encoding='utf-8')
    (profile/'applist.txt').write_text('org.example.ten\n')
    (profile/'absent.list').write_text('scenes.v1\n')
    (profile/'info').write_text('1700000000 fixture\n')
    digest_dir(profile)

    export = '0123456789abcdef'
    prefs = {'suite.look': {'on': True}, 'suite.order': [1, 2]}
    call('migrate13-local', export, '0', 'preferences', data_in=json.dumps(prefs))
    call('migrate13-local', export, '0', 'appearance', data_in='{"theme":"dark","radius":20}')
    call('migrate13-local', export, '0', 'history', data_in='[{"at":1}]')
    call('migrate13-live', '0', 'preferences', data_in='{"suite.look":{"on":false},"suite.other":1}')
    call('migrate13-live', '0', 'history', data_in='[{"at":0}]')
    packed = call('migrate13-export', export, 'all').stdout
    assert int(value(packed, 'BYTES')) > 100 and len(value(packed, 'SHA256')) == 64
    raw_archive = (data/'i13/exports'/f'{export}.i13').read_bytes()
    assert len(raw_archive) == int(value(packed, 'BYTES'))
    assert hashlib.sha256(raw_archive).hexdigest() == value(packed, 'SHA256')

    imported = 'fedcba9876543210'
    call('migrate13-open', imported)
    offset = 0
    while True:
        row = call('migrate13-chunk', export, str(offset), '997').stdout
        chunk = value(row, 'BASE64')
        # Empty final chunks are not sent; every non-empty chunk is appended verbatim.
        if chunk:
            assert value(call('migrate13-part', imported, str(offset), chunk).stdout, 'PART') == str(offset + len(chunk))
            offset += len(chunk)
        if value(row, 'NEXT') == '-':
            break
    assert offset > 0
    call('migrate13-end', imported, str(len(raw_archive)), hashlib.sha256(raw_archive).hexdigest())
    # Change the live user-10 profile after export to prove cross-user diff/merge.
    (profile/'applist.txt').write_text('org.example.current\n')
    digest_dir(profile)
    differences = call('migrate13-diff', imported, 'all').stdout
    assert 'CHANGE=0/preferences' in differences and 'CHANGE=10/module/applist.txt' in differences

    result = call('migrate13-import', imported, 'incremental', 'YES', 'all').stdout
    assert value(result, 'IMPORT') == imported and int(value(result, 'SKIPPED')) == 0
    assert (data/'applist.txt').read_text().splitlines() == ['org.example.base']
    # Current user 0 has no new app entry, but its imported scene and local values merge.
    merged_prefs = json.loads(call('migrate13-result', imported, '0', 'preferences').stdout)
    assert merged_prefs['suite.look'] == {'on': False}
    assert merged_prefs['suite.other'] == 1 and merged_prefs['suite.order'] == [1, 2]
    merged_history = json.loads(call('migrate13-result', imported, '0', 'history').stdout)
    assert merged_history == [{'at': 0}, {'at': 1}]
    assert (profile/'applist.txt').read_text().splitlines() == ['org.example.current', 'org.example.ten']
    assert not (profile/'scenes.v1').exists()  # incremental never deletes or copies across users

    # Partial overwrite touches only the requested local section.
    call('migrate13-import', imported, 'partial', 'YES', '0', 'preferences')
    overwritten = json.loads(call('migrate13-result', imported, '0', 'preferences').stdout)
    assert overwritten == prefs
    assert (data/'config.prop').read_text(encoding='utf-8') == 'AUTO_SWITCH=开启\nADB_TIMEOUT=0\n'

    device_file = data/'i13/migrations'/imported/'payload/device/profile'
    original_device = device_file.read_text()
    device_file.write_text(original_device.replace('MODEL=Fixture Phone', 'MODEL=Other Phone'))
    r = call('migrate13-import', imported, 'replace', 'YES', '0', ok=False)
    assert r.returncode == 3 and 'SKIPPED=device' in r.stdout
    device_file.write_text(original_device)

    r = call('migrate13-local', export, '0', 'preferences', data_in='{"token":"do-not-export"}', ok=False)
    assert r.returncode == 2
    # Input is rejected before the awk JSON parser sees an over-limit document.
    r = call('migrate13-live', '0', 'preferences', data_in='"' + ('a' * 16777217) + '"', ok=False)
    assert r.returncode == 2

    # Existing history9 snapshots can still be restored through the new journal.
    call('migrate13-legacy', 'space.10', 'YES')
    assert 'ADB_TIMEOUT=10' in (data/'config.prop').read_text(encoding='utf-8')

    # Encrypted old JSON remains delegated to the established WebCrypto vault.
    encrypted = 'a123456789abcdef'
    call('migrate13-open', encrypted)
    blob = base64.b64encode(b'{"format":"adb-vault-1","salt":"AA==","iv":"AA==","body":"AA=="}').decode()
    call('migrate13-part', encrypted, '0', blob)
    r = call('migrate13-end', encrypted, str(len(base64.b64decode(blob))), hashlib.sha256(base64.b64decode(blob)).hexdigest(), ok=False)
    assert r.returncode == 6 and 'ENCRYPTED=1' in r.stdout, (r.returncode, r.stdout, r.stderr)

print('integrity13 migration PASS')
