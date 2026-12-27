# SPDX-FileCopyrightText: 2026 zllsyyds
# SPDX-License-Identifier: MIT
"""只用本地归档测试附件选择和发送前校验，无需频道凭据。"""
import json
import sys
from pathlib import Path

root = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(root / 'scripts'))
from tg_release import select_asset, verify_download

release = dict(tag_name='v3.0.1', assets=[dict(name='other.zip'),dict(name='disable_adb_inte-v3.0.0.zip')])
try:
    select_asset(release)
except RuntimeError:
    pass
else:
    raise AssertionError('误选附件')
for name in ['disable_adb_inte.zip', 'disable_adb_inte-v3.0.1.zip']:
    release['assets'].append(dict(name=name))
    assert select_asset(release)['name'] == name

history = json.loads((root/'docs/history.json').read_text())
for archive in history['archives']:
    path = root / archive['path']
    if path.name in ('disable_adb_inte-v2.0.0.zip', 'disable_adb_inte-v3.0.0.zip'):
        verify_download(dict(digest='sha256:'+archive['sha256']), path)
for bad in [dict(size=0), dict(digest='sha256:bad')]:
    try:
        verify_download(bad, root/'packages/disable_adb_inte-v3.0.0.zip')
    except ValueError:
        continue
    raise AssertionError('未拒绝损坏的下载')
