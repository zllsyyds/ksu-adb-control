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

from hashlib import sha256
from build_zip import metadata
v, code = metadata((root/'module.prop').read_bytes())
path = root/'dist'/f'disable_adb_inte-v{v}.zip'
verify_download(dict(digest='sha256:'+sha256(path.read_bytes()).hexdigest(),size=path.stat().st_size),path)
for bad in [dict(size=0), dict(digest='sha256:bad')]:
    try:
        verify_download(bad, path)
    except ValueError:
        continue
    raise AssertionError('未拒绝损坏的下载')
if v == '3.0.3':
    assert code == 104
    # 不同 zlib 构建可能选择不同的压缩块。校验每个解压条目、权限和发布文件摘要。
    from check_package import verify
    from build_zip import sources
    verify(root/'packages'/path.name, sources())

# 所有版本都应验证手动触发，包括将来更新版本码之后。
from contextlib import redirect_stdout
from io import StringIO
from types import SimpleNamespace
from unittest.mock import Mock, patch
import os
import tg_release as tg

flow = (root/'.github/workflows/telegram-release.yml').read_text()
trigger = flow.split('\non:\n')[1].split('\npermissions:')[0]
assert [line for line in trigger.splitlines() if line.startswith('  ') and not line.startswith('   ')] == ['  workflow_dispatch:']
assert '      send:\n' in trigger and '        default: false' in trigger
assert "if: github.event_name == 'workflow_dispatch' && github.ref == 'refs/heads/main'" in flow
preview, send = flow.split('        if: inputs.send == true\n')
assert 'TELEGRAM_BOT_TOKEN' not in preview and '--dry-run' in preview
assert '--send' in send and flow.count('--send') == 1
assert 'github.event.release' not in flow and 'release:' not in trigger

# 使用本地 ZIP 和伪造的 HTTP 响应走完整流程，测试不会访问网络。
tag = 'v' + v
env = dict(GITHUB_REPOSITORY='example/module', RELEASE_TAG=tag, GITHUB_ACTIONS='true',
           GITHUB_REF='refs/heads/main', GITHUB_EVENT_NAME='workflow_dispatch',
           GITHUB_RUN_ATTEMPT='1')
data = path.read_bytes()
asset = dict(name=path.name, size=len(data), digest='sha256:' + sha256(data).hexdigest(),
             browser_download_url='https://example.invalid/module.zip')
published = dict(tag_name=tag, published_at='2026-01-01T00:00:00Z',
                 prerelease=False, draft=False, assets=[asset])
http = SimpleNamespace(get=Mock(), post=Mock(), exceptions=SimpleNamespace(RequestException=OSError))
meta = Mock(status_code=200)
binary = Mock(status_code=200)
binary.iter_content.return_value = [data]
from contextlib import nullcontext
http.get.side_effect = lambda url, **kw: nullcontext(binary) if url == asset['browser_download_url'] else meta
def invoke(*args):
    out = StringIO()
    with redirect_stdout(out), patch.object(sys, 'argv', ['tg_release.py', *args]):
        assert tg.main() == 0
    return out.getvalue()

def refused(*args):
    try:
        invoke(*args)
    except (ValueError, RuntimeError) as error:
        assert 'example-secret' not in str(error)
        return
    raise AssertionError('未阻止无效发送')

with patch.dict(sys.modules, requests=http), patch.dict(os.environ, env, clear=True):
    meta.json.return_value = published
    assert '[dry-run]' in invoke()
    assert asset['name'] in invoke('--dry-run')
    refused('--send')  # 无频道凭据
    os.environ['TELEGRAM_BOT_TOKEN'] = 'example-secret'
    for key, bad in [('RELEASE_TAG', 'v1.0.0/../latest'), ('GITHUB_EVENT_NAME', 'release'),
                     ('GITHUB_REF', 'refs/heads/topic'), ('GITHUB_RUN_ATTEMPT', '2')]:
        with patch.dict(os.environ, {key: bad}):
            refused('--send')
    for bad in [dict(draft=True), dict(prerelease=True), dict(published_at=None), dict(tag_name='v0.1.0')]:
        meta.json.return_value = {**published, **bad}
        refused('--send')
    meta.json.return_value = published
    http.post.assert_not_called()
    http.post.side_effect = OSError('example-secret')
    refused('--send')
    assert http.post.call_count == 1  # 超时后不自动重发
    http.post.reset_mock()
    reply = Mock()
    reply.json.return_value = {'ok': True, 'result': {'message_id': 123}}
    http.post.side_effect = [reply]
    assert 'message_id=123' in invoke('--send')
    http.post.assert_called_once()
    http.post.reset_mock()
    busy = Mock()
    busy.json.return_value = {'ok': False, 'error_code': 429, 'parameters': {'retry_after': 1}}
    http.post.side_effect = [busy, busy, busy]
    with patch.object(tg.time, 'sleep') as delay:
        refused('--send')
        assert http.post.call_count == 3 and delay.call_count == 2
print('手动预览、确认发送、版本匹配、重跑保护和限流检查通过')
