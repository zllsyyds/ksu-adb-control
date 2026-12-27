# SPDX-FileCopyrightText: 2026 zllsyyds
# SPDX-License-Identifier: MIT
"""把模块复制到临时目录，模拟改版、管理器解压和下载。不会访问真实设备。"""
import base64, hashlib, io, os, shutil, subprocess, sys, tempfile, zipfile
from pathlib import Path
sys.path.insert(0, str(Path(__file__).resolve().parents[1] / 'scripts'))
from build_zip import ROOT, FILES


def run(args, *, ok=True, **kw):
    p = subprocess.run(args, capture_output=True, timeout=30, **kw)
    assert (p.returncode == 0) == ok, (args, p.stdout[-400:], p.stderr[-400:])
    return p.stdout


def install(path, old, code, ok):
    # 仅替换设备上的绝对路径，执行包内真正的安装代码。
    mod = path / f'extracted-{code}'
    with zipfile.ZipFile(path / 'dist' / 'disable_adb_inte-v9.8.7-rc.1.zip') as z:
        z.extractall(mod)
    old.mkdir(exist_ok=True)
    (old/'module.prop').write_text(f'versionCode={code}\n')
    src = (mod/'customize.sh').read_text().replace('/data/adb/modules/disable_adb_inte', str(old)).replace('/data/adb/disable_adb_inte', str(path/'data'))
    if code == 1:
        (mod/'service.sh').write_text('# 模拟文件损坏')
    out = run(['sh','-c','abort(){ exit 1; }; getprop(){ echo 35; };\n'+src],
              env=dict(os.environ, MODPATH=str(mod)), cwd=mod, ok=ok).decode()
    if ok:
        assert 'v9.8.7-rc.1' in out and '预发布版' in out
    else:
        assert ('校验失败' if code == 1 else '降级') in out


def downloads(root):
    dest = root / 'download'
    dest.mkdir()
    name = 'disable_adb_inte-v9.8.7.zip'
    final = dest / name
    final.write_bytes(b'keep')
    env = dict(os.environ, DISABLE_ADB_DATA_DIR=str(root/'runtime'), DISABLE_ADB_EXPORT_DIR=str(dest))
    ctl = ['sh',str(ROOT/'bin/ctl.sh')]
    def check(data, ok=False, digest=None, size=None):
        run(ctl+['save-base64', name,'reset'], env=env, input=base64.b64encode(data))
        run(ctl+['finish-download',name,str(size or len(data)),digest or hashlib.sha256(data).hexdigest(),'v9.8.7'],env=env,ok=ok)
        assert final.read_bytes() == (data if ok else b'keep')
    check(b'not a zip')
    for mid, v in [('wrong','v9.8.7'),('disable_adb_inte','v9.8.6'),('disable_adb_inte','v9.8.7')]:
        buf = io.BytesIO()
        with zipfile.ZipFile(buf,'w') as z:
            z.writestr('module.prop',f'id={mid}\nversion={v}\nversionCode=9999\n')
        data = buf.getvalue()
        if mid == 'wrong' or v != 'v9.8.7':
            check(data)
    check(data, digest='0'*64)
    check(data, size=len(data)+1)
    check(data, True)


with tempfile.TemporaryDirectory() as directory:
    root = Path(directory)
    for name in FILES:
        (root/name).parent.mkdir(exist_ok=True)
        shutil.copyfile(ROOT/name,root/name)
    shutil.copytree(ROOT/'scripts',root/'scripts')
    shutil.copytree(ROOT/'i18n',root/'i18n')
    props = root/'module.prop'
    props.write_text('id=disable_adb_inte\nversion=v9.8.7-rc.1\nversionCode=9999\n')
    (root/'files.sha256').write_text('stale')
    with (root/'webroot/index.html').open('a') as out:
        out.write('<!-- changed -->')
    build = [sys.executable,'scripts/build_zip.py']
    run(build,cwd=root)
    run([sys.executable,'scripts/check_package.py'],cwd=root)
    assert not (root/'packages').exists()
    run(build+['--archive'],cwd=root,ok=False)
    for code in [101,10000,1]:
        install(root,root/'old',code,code==101)
    # 移除老包以后，不能因此允许用老标签和低版本码创建新归档。
    props.write_text('id=disable_adb_inte\nversion=v3.0.2\nversionCode=103\n')
    run(build+['--archive'],cwd=root,ok=False)
    props.write_text('id=disable_adb_inte\nversion=v9.8.7\nversionCode=9999\n')
    run(build+['--archive'],cwd=root)
    archived = root/'packages/disable_adb_inte-v9.8.7.zip'
    original = archived.read_bytes()
    (root/'service.sh').write_text('# changed')
    run(build+['--archive'],cwd=root,ok=False)
    assert archived.read_bytes()==original
    props.write_text(props.read_text()+'versionCode=1\n')
    run(build,cwd=root,ok=False)
    downloads(root)
print('安装、摘要、降级保护、归档和下载检查通过')
