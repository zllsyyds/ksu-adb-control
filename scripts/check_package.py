# SPDX-FileCopyrightText: 2026 zllsyyds
# SPDX-License-Identifier: MIT
"""逐项核对包内内容、安装器校验清单、权限、版本和历史正式包。"""
from html.parser import HTMLParser
import hashlib, stat, subprocess, zipfile
from build_zip import ABIS, FILES, DIRS, ROOT, OUT_DIR, PACKAGES_DIR, metadata, manifest, sources, verify_licenses


def verify(path, expected):
    with zipfile.ZipFile(path) as z:
        names = z.namelist()
        if z.testzip() or len(names) != len(set(names)) or set(names) != set(FILES) | set(DIRS):
            raise ValueError('包内路径、重复条目或 CRC 异常')
        actual = {n: z.read(n) for n in FILES}
        verify_licenses(actual)
        if actual['files.sha256'] != manifest(actual):
            raise ValueError('安装器摘要不匹配')
        for n in FILES:
            if actual[n] != expected[n] or stat.S_IMODE(z.getinfo(n).external_attr >> 16) != FILES[n]:
                raise ValueError('内容或权限不一致 ' + n)
        for abi in ABIS:
            for n in (f'bin/events-{abi}.so', f'bin/cable-event-{abi}'):
                if not actual[n].startswith(b'\x7fELF'):
                    raise ValueError(n)
        for n in ('bin/observer.dex', 'bin/bridge.dex'):
            if not actual[n].startswith(b'dex\n'):
                raise ValueError(n)
        return metadata(actual['module.prop'])


if __name__ == '__main__':
    data = sources()
    v, code = metadata(data['module.prop'])
    verify(OUT_DIR / f'disable_adb_inte-v{v}.zip', data)
    html = data['webroot/index.html'].decode()
    if 'https://t.me/ksuadb' not in html:
        raise ValueError('频道入口缺失')
    class Scripts(HTMLParser):
        # HTML 注释里的示例标签不能当成可执行脚本。
        active = False

        def handle_starttag(self, tag, attrs):
            self.active = tag == 'script' and dict(attrs).get('type','') in ('','text/javascript','application/javascript')

        def handle_endtag(self, tag):
            self.active = False

        def handle_data(self, js):
            if self.active and js.strip():
                subprocess.run(['node','--check'], input=js, text=True, check=True)

    parser = Scripts()
    parser.feed(html)
    parser.close()
    for path in (ROOT/'webroot').glob('*.js'):
        subprocess.run(['node','--check',str(path)], check=True)
    for path in PACKAGES_DIR.glob('*.zip'):
        with zipfile.ZipFile(path) as z:
            tag, old_code = metadata(z.read('module.prop'))
            if z.testzip() or '-' in tag or tag.startswith('0.') or path.name != f'disable_adb_inte-v{tag}.zip':
                raise ValueError(path)
            if 'files.sha256' in z.namelist():
                for line in z.read('files.sha256').decode().splitlines():
                    digest, name = line.split('  ', 1)
                    if hashlib.sha256(z.read(name)).hexdigest() != digest:
                        raise ValueError(f'{path}: {name}')
    print('检查通过', v, code)
