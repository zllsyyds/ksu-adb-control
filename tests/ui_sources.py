# SPDX-FileCopyrightText: 2026 zllsyyds
# SPDX-License-Identifier: MIT
"""核对素材、词典和分发包。--record 只在审核新来源后手动执行。"""
import argparse
import hashlib
import json
import re
import struct
import xml.etree.ElementTree as ET
import zipfile
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
WEB = ROOT / 'webroot'
ASSETS = ROOT / 'assets'
LEDGER = ROOT / 'docs/ui-sources.json'


def check_icons():
    svg = ET.parse(ASSETS / 'icon.svg').getroot()
    assert svg.get('viewBox') == '0 0 512 512'
    for node in svg.iter():
        assert node.tag.split('}')[-1] not in ('image', 'script', 'foreignObject', 'use')
        for key, value in node.attrib.items():
            assert not key.endswith('href') and not key.startswith('on')
            assert not re.search(r'https?:|data:|url\((?!#)', value)
    png = (ASSETS / 'icon.png').read_bytes()
    assert png[:8] == b'\x89PNG\r\n\x1a\n' and struct.unpack('>II', png[16:24]) == (512, 512)
    catalog = json.loads((ASSETS / 'ui-icons.json').read_text())
    code = '\n'.join(p.read_text() for p in WEB.iterdir()
                     if p.suffix in ('.html', '.js', '.css') and not p.name.startswith('lang-'))
    literals = re.findall(r"""['"]([Mm][0-9][0-9 .,MmLlHhVvCcSsQqTtAaZz+-]{7,})['"]""", code)
    paths = set(catalog.values())
    assert set(literals) == paths, set(literals) ^ paths
    assert not re.search(r'<(?:circle|line|ellipse|polygon|polyline|image)\s', code, re.I)
    return len(paths)


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument('--record', action='store_true')
    record = parser.parse_args().record
    count = check_icons()
    ledger = json.loads(LEDGER.read_text())
    assert ledger['license'] == 'MIT' and ledger['tools'] and ledger['models']
    for model in ledger['models']:
        assert model['url'].startswith('https://') and re.fullmatch('[a-f0-9]{64}', model['sha256'])
    files = [*ASSETS.iterdir(), ROOT / 'i18n/zh-CN.json', WEB / 'locales.js', *WEB.glob('lang-*.js')]
    current = {p.relative_to(ROOT).as_posix(): hashlib.sha256(p.read_bytes()).hexdigest()
               for p in sorted(files)}
    banned = set(ledger['retired_sha256'].values())
    assert len(banned) >= 5 and not banned.intersection(current.values())
    if record:
        ledger['sha256'] = current
        LEDGER.write_text(json.dumps(ledger, ensure_ascii=False, indent=2) + '\n')
    expected = ledger['sha256']
    assert expected == current, [k for k in expected.keys() | current.keys() if expected.get(k) != current.get(k)]
    with zipfile.ZipFile(ROOT / 'dist/disable_adb_inte.zip') as package:
        names = set(package.namelist())
        for name in names:
            assert not name.startswith(('i18n/', 'docs/', 'assets/')), name
            assert name not in ('webroot/languages11.js', 'webroot/locales13.js', 'webroot/controls-l10n.js')
            assert hashlib.sha256(package.read(name)).hexdigest() not in banned, name
        for name, digest in current.items():
            if name.startswith('webroot/'):
                assert hashlib.sha256(package.read(name)).hexdigest() == digest, name
    print(f'Checked {count} icon paths and {len(current)} UI sources against ledger and ZIP')


if __name__ == '__main__':
    main()
