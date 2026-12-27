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
    flow = (root/'.github/workflows/telegram-release.yml').read_text()
    assert "github.event.release.tag_name != 'v3.0.3'" in flow
