# SPDX-FileCopyrightText: 2026 zllsyyds
# SPDX-License-Identifier: MIT
"""离线核对许可正文、内联组件、源码标识及分发文件。上游版本变化时重新审核。"""
import hashlib
import json
import re
import sys
import zipfile
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / 'scripts'))
from build_zip import ROOT, OUT_DIR, PACKAGES_DIR, LICENSES, read_version, verify_licenses

for folder in ('.', 'bin', 'webroot', 'tests', 'scripts', '.github'):
    for path in (ROOT.glob('*') if folder == '.' else (ROOT/folder).rglob('*')):
        if path.suffix not in {'.js','.css','.py','.sh','.html','.java','.c','.yml','.yaml'}:
            continue
        rel = path.relative_to(ROOT).as_posix()
        expected = 'MIT AND Apache-2.0' if rel == 'webroot/index.html' else 'MIT'
        header = '\n'.join(path.read_text().splitlines()[:10])
        identifiers = re.findall(r'(?m)^\s*(?:#|//|/\*|\*|<!--) SPDX-License-Identifier: (.*?)(?: \*/| -->)?$', header)
        if identifiers != [expected] or 'SPDX-FileCopyrightText: 2026 zllsyyds' not in header:
            raise ValueError(f'{rel}: SPDX 声明不符')

history = (ROOT/'docs/provenance.md').read_text()
assert 'license: MIT' in (ROOT/'module.yaml').read_text().splitlines()
for term in ('dcab6fc', 'b90a859', '9d11bb4', 'CustomMyKeymint', 'MIT AND Apache-2.0'):
    assert term in history, term
for term in ('2026 zllsyyds', '7bab12df939668a4406cec4c07f4e2b3c555e6b7',
             'AdbObserver.java', 'Bridge.java', 'cable-event.c', 'CustomMyKeymint'):
    assert term in (ROOT/'THIRD_PARTY_NOTICES.md').read_text(), term

# 只允许原始的两个旧版缺文件。新归档必须包含正文并与离线页面一致。
def check_inventory(directory, pattern):
    paths = {p.name: p for p in directory.glob(pattern)}
    recorded = dict(re.findall(r'(?m)^\| ([^ |]+) \| ([0-9a-f]{64}) \|', history))
    if directory == PACKAGES_DIR:
        retired = json.loads((ROOT/'scripts/retired.json').read_text())
        assert len(retired) == 4 and not paths.keys() & retired.keys()
        for name, info in retired.items():
            assert info['legacy'] and recorded.pop(name) == info['sha256']
    assert paths and set(paths) == {k for k in recorded if k.endswith(pattern[1:])}, directory
    for name, path in paths.items():
        assert hashlib.sha256(path.read_bytes()).hexdigest() == recorded[name], name
    return paths.values()


check_inventory(ROOT/'assets', '*.png')
for path in check_inventory(PACKAGES_DIR, '*.zip'):
    with zipfile.ZipFile(path) as archive:
        assert not {'webroot/controls-l10n.js','webroot/languages11.js','webroot/locales13.js'}.intersection(archive.namelist())
        verify_licenses({n: archive.read(n) for n in [*LICENSES, 'webroot/index.html']})

for doc in ['README.md','README_zh_en.md']:
    for name in LICENSES:
        assert f']({name})' in (ROOT/doc).read_text(), (doc, name)

version = read_version(ROOT/'module.prop')
with zipfile.ZipFile(OUT_DIR/f'disable_adb_inte-v{version}.zip') as z:
    assert not any(n.startswith('assets/') for n in z.namelist())
    data = {n:z.read(n) for n in [*LICENSES,'webroot/index.html']}
    verify_licenses(data)
    for name, body in data.items():
        assert body == (ROOT/name).read_bytes(), name
        assert f'{hashlib.sha256(body).hexdigest()}  {name}' in z.read('files.sha256').decode().splitlines()
    damaged = data.copy()
    damaged['webroot/index.html'] = damaged['webroot/index.html'].replace(b'END OF TERMS AND CONDITIONS', b'', 1)
    try:
        verify_licenses(damaged)
    except ValueError:
        pass
    else:
        raise AssertionError('未发现页面里的许可正文被截断')
    for name in LICENSES:
        for replacement in (None,b'incomplete'):
            broken = data.copy()
            if replacement is None:
                del broken[name]
            else:
                broken[name] = replacement
            try:
                verify_licenses(broken)
            except (ValueError, KeyError):
                continue
            raise AssertionError('未拒绝缺失或错误正文 '+name)
print('许可正文、第三方声明、SPDX、离线页面和安装包检查通过')
