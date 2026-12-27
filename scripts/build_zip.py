#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 zllsyyds
# SPDX-License-Identifier: MIT
"""读取 module.prop 和模块清单，在 dist 中生成安装包。仅显式归档正式版时写入 packages。"""
import argparse, hashlib, html, json, re
import stat
import zipfile
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
OUT_DIR = ROOT / "dist"
PACKAGES_DIR = ROOT / "packages"

# 需要打入模块 ZIP 的文件及权限（不需要把 README、.github 等仓库文件打进去）
LICENSES = {
    "LICENSE": "MIT · ADB 智能控制",
    "licenses/Apache-2.0.txt": "Apache-2.0 · kernelsu 3.3.0",
    "THIRD_PARTY_NOTICES.md": "第三方声明 / Third-party notices",
}
FILES: dict[str, int] = {
    **dict.fromkeys(LICENSES, 0o644),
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
    "webroot/locales.js": 0o644,
    **{f"webroot/lang-{code}.js": 0o644 for code in
       "ar az bn de el en es-ES fa fr id it ja ko pt-BR pl ru th tl tr uk vi zh-TW".split()},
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
DIRS = ("bin/", "webroot/", "licenses/")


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


def render_licenses(page, data):
    # WebView 未必能打开模块根目录。把同一份协议转成纯文本嵌入页面，离线也能读。
    start, end = '<!-- LICENSES:START -->', '<!-- LICENSES:END -->'
    source = page.decode()
    if source.count(start) != 1 or source.count(end) != 1 or source.index(start) >= source.index(end):
        raise ValueError('关于页面许可区标记异常')
    sections = []
    for name, title in LICENSES.items():
        body = data[name].decode()
        if not body.strip():
            raise ValueError('空许可文件 ' + name)
        sections.append(f'<details><summary>{html.escape(title)}</summary>'
                        f'<pre tabindex="0" dir="ltr"><span>{html.escape(body)}</span></pre></details>')
    return (source.partition(start)[0] + start + chr(10) + chr(10).join(sections)
            + chr(10) + end + source.partition(end)[2]).encode()


# 固定已审阅的文本，防止截断或误改。MIT 版权行变更时也需要重新确认。
PINNED_LICENSES = {
    'LICENSE': 'cffa6e1b746067486454b20020825e921d4d85227db4633acccc30330f634b5e',
    'licenses/Apache-2.0.txt': 'cfc7749b96f63bd31c3c42b5c471bf756814053e847c10f3eb003417bc523d30',
}


def verify_licenses(data):
    for name, digest in PINNED_LICENSES.items():
        if hashlib.sha256(data[name]).hexdigest() != digest:
            raise ValueError(name)
    notice = data['THIRD_PARTY_NOTICES.md'].decode()
    page = data['webroot/index.html']
    for phrase in ['kernelsu@3.3.0','weishu','Apache-2.0','__ksuLib']:
        if phrase not in notice or phrase.encode() not in page.split(b'<!-- LICENSES:END -->')[-1]:
            raise ValueError(phrase)
    if 'modified by' not in page.decode() or render_licenses(page, data) != page:
        raise ValueError('内联声明或离线协议缺失')


def pack_locales(data):
    # 保持源码词典可读。打包时只保存一次中文键，并以键的顺序和内容校验不同版本。
    keys = json.loads((ROOT/'i18n/zh-CN.json').read_text(encoding='utf-8'))
    if not keys or len(keys) != len(set(keys)):
        raise ValueError('中文键重复或为空')
    def encode(obj):
        return json.dumps(obj, ensure_ascii=False, separators=(',', ':')).encode()
    identity = hashlib.sha256(encode(keys)).hexdigest()
    loader = 'webroot/locales.js'
    if data[loader].count(b'/*PACKED_KEYS*/null') != 1:
        raise ValueError('语言索引入口异常')
    data[loader] = data[loader].replace(b'/*PACKED_KEYS*/null',
        b'(' + encode(dict(id=identity, keys=keys)) + b')')
    for name in data:
        if not name.startswith('webroot/lang-'):
            continue
        code = name[len('webroot/lang-'):-3]
        header, sep, raw = data[name].partition(b'window.__ADB_LOCALES.translations[' + encode(code) + b'] = ')
        if not sep or not raw.endswith(b';\n') or not all(x.startswith(b'// ') for x in header.splitlines()):
            raise ValueError('语言包格式异常 ' + name)
        pairs = json.loads(raw[:-2], object_pairs_hook=list)
        if [k for k, _ in pairs] != keys or not all(isinstance(v, str) and v.strip() for _, v in pairs):
            raise ValueError('译文缺失或顺序不一致 ' + name)
        data[name] = header + b'window.__ADB_LOCALES.register(' + b','.join(
            [encode(code), encode(identity), encode([v for _, v in pairs])]) + b');\n'


def sources():
    data = {n: (ROOT / n).read_bytes() for n in FILES if n != 'files.sha256'}
    version, _ = metadata(data['module.prop'])
    page, count = re.subn(rb"var CURRENT_VERSION = '[^']*';",
                          f"var CURRENT_VERSION = 'v{version}';".encode(), data['webroot/index.html'])
    if count != 1:
        raise ValueError('WebUI 版本入口缺失或重复')
    data['webroot/index.html'] = render_licenses(page, data)
    verify_licenses(data)
    pack_locales(data)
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
        # 老包已从分发目录撤下，仍须拒绝以旧标签或旧版本码重复归档。
        retired = json.loads((ROOT/'scripts/retired.json').read_text())
        for item in retired.values():
            if code <= item['code'] or tuple(map(int,version.split('.'))) <= tuple(map(int,item['version'].split('.'))):
                raise ValueError('拒绝复用已撤下的版本或版本码')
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
    # 对整个 ZIP 另生成下载校验文件，包内 files.sha256 只检查安装后的文件。
    digest = hashlib.sha256(out.read_bytes()).hexdigest()
    out.with_suffix(".zip.sha256").write_text(f"{digest}  {out.name}\n", encoding="ascii")
    print('本地构建完成', out)
    return out


if __name__ == '__main__':
    parser = argparse.ArgumentParser()
    parser.add_argument('--sync', action='store_true', help='同步源码中的版本和校验清单')
    parser.add_argument('--archive', action='store_true', help='另存新正式包到 packages，不发布')
    build(**vars(parser.parse_args()))
