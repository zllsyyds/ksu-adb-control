#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
"""读取 module.prop 和模块清单，在 dist 中生成安装包。仅显式归档正式版时写入 packages。"""
import argparse, hashlib, re
import stat
import zipfile
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
OUT_DIR = ROOT / "dist"
PACKAGES_DIR = ROOT / "packages"

# 需要打入模块 ZIP 的文件及权限（不需要把 README、.github 等仓库文件打进去）
FILES: dict[str, int] = {
    "files.sha256": 0o644,
    "bin/limits.sh": 0o644,
    "bin/modes.sh": 0o644,
    "bin/suite.sh": 0o644,
    "bin/plus.sh": 0o644,
    "webroot/suite.js": 0o644,
    "webroot/suite.css": 0o644,
    "module.prop": 0o644,
    "config.prop": 0o644,
    "customize.sh": 0o755,
    "service.sh": 0o755,
    "hotinstall.sh": 0o755,
    "uninstall.sh": 0o755,
    "bin/bridge.dex": 0o444,
    "bin/observer.dex": 0o444,
    "bin/AdbObserver.java": 0o644,
    "bin/cable-event.c": 0o644,
    "bin/common.sh": 0o644,
    "bin/policy.sh": 0o644,
    "bin/health.sh": 0o644,
    "bin/rules13.sh": 0o644,
    "bin/runtime13.sh": 0o644,
    "bin/integrity13.sh": 0o644,
    "bin/usb_watch.sh": 0o755,
    "bin/ctl.sh": 0o755,
    "bin/apply.sh": 0o755,
    "webroot/index.html": 0o644,
    "webroot/languages11.js": 0o644,
    "webroot/locales.js": 0o644,
    "webroot/locales13.js": 0o644,
    "webroot/controls-l10n.js": 0o644,
    "webroot/preferences.js": 0o644,
    "webroot/preferences.css": 0o644,
    "webroot/controls.js": 0o644,
    "webroot/controls.css": 0o644,
    "webroot/features13.js": 0o644,
    "webroot/features13.css": 0o644,
    "webroot/preferences13.js": 0o644,
    "action.sh": 0o755,
    "bin/cable-event-aarch64": 0o755,
    "bin/events-aarch64.so": 0o444,
    "bin/cable-event-armv7a": 0o755,
    "bin/events-armv7a.so": 0o444,
    "bin/cable-event-i686": 0o755,
    "bin/events-i686.so": 0o444,
    "bin/cable-event-x86_64": 0o755,
    "bin/events-x86_64.so": 0o444,
    "bin/cable-event-riscv64": 0o755,
    "bin/events-riscv64.so": 0o444,
}
HAS_EVENTS = True
ABIS = ("aarch64", "armv7a", "i686", "x86_64", "riscv64")
DIRS = ("bin/", "webroot/")


def metadata(raw):
    # 只解析文本，绝不把配置当作 shell 脚本执行。
    fields = {}
    for line in raw.decode().splitlines():
        key, _, value = line.partition('=')
        if key in ('id', 'version', 'versionCode'):
            if key in fields:
                raise ValueError('重复字段 ' + key)
            fields[key] = value
    if fields.get('id') != 'disable_adb_inte':
        raise ValueError('模块 ID 不匹配')
    v = fields.get('version', '')
    if not re.fullmatch(r'v(?:0|[1-9]\d*)(?:\.(?:0|[1-9]\d*)){2}(?:-(?:beta|rc)\.[1-9]\d*)?', v, re.ASCII):
        raise ValueError('版本号不符合规范')
    code = fields.get('versionCode', '')
    if not re.fullmatch('[1-9][0-9]{0,9}', code) or int(code) > 2147483647:
        raise ValueError('versionCode 无效')
    return v[1:], int(code)


def read_version(module_prop):
    return metadata(module_prop.read_bytes())[0]


def manifest(data):
    # 清单无法校验自身。其余所有文件均按最终写入 ZIP 的字节计算。
    return ''.join(f'{hashlib.sha256(data[n]).hexdigest()}  {n}\n'
                   for n in sorted(data) if n != 'files.sha256').encode()


def sources():
    data = {n: (ROOT / n).read_bytes() for n in FILES if n != 'files.sha256'}
    version, _ = metadata(data['module.prop'])
    page, count = re.subn(rb"var CURRENT_VERSION = '[^']*';",
                          f"var CURRENT_VERSION = 'v{version}';".encode(), data['webroot/index.html'])
    if count != 1:
        raise ValueError('WebUI 版本入口缺失或重复')
    data['webroot/index.html'] = page
    data['files.sha256'] = manifest(data)
    return data


def build(sync=False, archive=False):
    data = sources()
    version, code = metadata(data['module.prop'])
    if sync:
        for n in ('webroot/index.html', 'files.sha256'):
            (ROOT / n).write_bytes(data[n])
    OUT_DIR.mkdir(exist_ok=True)
    out = OUT_DIR / f'disable_adb_inte-v{version}.zip'
    with zipfile.ZipFile(out, 'w') as z:
        for n in (*DIRS, *FILES):
            info = zipfile.ZipInfo(n)
            info.create_system = 3
            if n in DIRS:
                info.external_attr = (stat.S_IFDIR | 0o755) << 16
            else:
                info.compress_type = zipfile.ZIP_DEFLATED
                info.external_attr = (stat.S_IFREG | FILES[n]) << 16
            z.writestr(info, data.get(n, b''))
    from check_package import verify
    verify(out, data)
    if '-' not in version and not version.startswith('0.'):
        (OUT_DIR / 'disable_adb_inte.zip').write_bytes(out.read_bytes())
    elif archive:
        raise ValueError('不允许归档测试或预发布版本')
    if archive:
        PACKAGES_DIR.mkdir(exist_ok=True)
        dest = PACKAGES_DIR / out.name
        if dest.exists():
            if dest.read_bytes() != out.read_bytes():
                raise ValueError('已存在不同的同版本正式包，拒绝覆盖')
        else:
            for previous in PACKAGES_DIR.glob('*.zip'):
                with zipfile.ZipFile(previous) as z:
                    old, old_code = metadata(z.read('module.prop'))
                if code <= old_code or tuple(map(int, version.split('.'))) <= tuple(map(int, old.split('.'))):
                    raise ValueError('正式版版本号和版本码必须同时递增')
            with dest.open('xb') as target:
                target.write(out.read_bytes())
    print('本地构建完成', out)
    return out


if __name__ == '__main__':
    parser = argparse.ArgumentParser()
    parser.add_argument('--sync', action='store_true', help='同步源码中的版本和校验清单')
    parser.add_argument('--archive', action='store_true', help='另存新正式包到 packages，不发布')
    build(**vars(parser.parse_args()))
