// SPDX-FileCopyrightText: 2026 zllsyyds
// SPDX-License-Identifier: MIT
// 只解析语言包的数据部分，不执行由翻译贡献者提供的脚本。
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const root = path.join(__dirname, '..');
const read = name => fs.readFileSync(path.join(root, name), 'utf8');
global.window = {};
require('../webroot/locales.js');
const {languages, translations} = window.__ADB_LOCALES;
const expected = 'ar az bn de el en es-ES fa fr id it ja ko pt-BR pl ru th tl tr uk vi zh-TW'.split(' ').sort();
const codes = languages.map(item => item.code);
assert.deepEqual(codes.sort(), ['system','zh-CN',...expected].sort());
assert.deepEqual(Object.keys(translations), []);
const names = expected.map(code => 'lang-'+code+'.js');
assert.deepEqual(fs.readdirSync(path.join(root,'webroot')).filter(f=>f.startsWith('lang-')).sort(),names.sort());
const source = JSON.parse(read('i18n/zh-CN.json'));
assert.equal(new Set(source).size,source.length);
assert.ok(source.length >= 4151);
for (const key of source) assert.ok(/[\u3400-\u9fff]/u.test(key), key);
const basics = '保存|外观|设置|跟随系统|语言|模式|浅色|深色|纯黑|启用 Monet 颜色|使用系统壁纸生成动态配色|强调色|默认|红色|粉色|紫色|深紫|靛青|蓝色|青色|青绿|绿色|黄色|琥珀|橙色|棕色|灰蓝|樱花|未知|关闭|没有匹配的应用'.split('|');
const reviewed = JSON.parse(read('i18n/reviewed.json'));
assert.deepEqual(Object.keys(reviewed).sort(), expected);
const numbers = text => text.match(/\d+/g) || [];
// 长句原样退回英文通常表示漏译，只有需原样输入的命令和枚举值可以例外。
const english = JSON.parse(read('webroot/lang-en.js').split(' = ').slice(1).join(' = ').slice(0,-2));
const literal = new Set(['DAYS 只能是 all / weekday / weekend','runtime13 ack webui0 <事件ID>']);
const installer = read('customize.sh');
const header = '// SPDX-FileCopyrightText: 2026 zllsyyds\n// SPDX-License-Identifier: MIT\n';
for (const code of expected) {
  const file = 'webroot/lang-' + code + '.js';
  assert.ok(installer.split(/\s+/).includes(file),file);
  const prefix = header + 'window.__ADB_LOCALES.translations["' + code + '"] = ';
  const body = read(file);
  const dict = JSON.parse(body.slice(prefix.length,-2));
  // 回写对比可发现同一个键重复定义、夹带脚本和非标准尾部。
  assert.ok(body === prefix + JSON.stringify(dict,null,2) + ';\n',file);
  assert.deepEqual(Object.keys(dict), source, file);
  assert.deepEqual(Object.keys(reviewed[code]),Object.keys(reviewed.en));
  assert.ok(Object.keys(reviewed[code]).length >= 9);
  for (const [k,v] of Object.entries(reviewed[code])) assert.equal(dict[k],v,code+' '+k);
  assert.equal(dict['· 拔线'],'· '+dict['拔线']);
  assert.equal(dict['已拔线'],code==='en'?'Cable unplugged':dict['数据线已拔出']);
  for (const key of basics) assert.ok(dict[key]?.trim(),code + ' ' + key);
  for (const [k,v] of Object.entries(dict)) {
    const hint = file + ' ' + k + ' → ' + v;
    assert.ok(typeof v === 'string' && v.trim(),hint);
    assert.ok(!/<\/?(?!event ID>)[a-z]+[\s>]|%[sdif]|https?:\/\/|[\u0000-\u0008\u202a-\u202e\ufffd]|__proto__|<unk>/i.test(v),hint);
    if (code !== 'en' && !literal.has(k) && (v.match(/[a-zA-Z]{3,}/g) || []).length >= 4) {
      assert.notEqual(v, english[k], hint);
    }
    assert.ok(!/\?{2,}|\b(?:wiretap|diabolic|interception|disks|Festplatten)\b|糖尿病|ワイヤータップ/i.test(v),hint);
    assert.deepEqual(numbers(v),numbers(k),hint);
    assert.equal(v.split('%').length,k.split('%').length,hint);
    for (const term of ['USB','ADB','adbd','KernelSU','Monet','Wi-Fi','/data/local/tmp','usb=1,battery<=20','runtime13 ack webui0','svc usb setFunctions','MTP','PTP','NCM','RNDIS','MIDI','UVC','TLS','TCP','DELAY=3','YYYYMMDD','HH:MM','YYYYMMDD:rest','YYYYMMDD:work','DAYS','all / weekday / weekend','LOGIC','any / both','INVALID_BACKUP','RESERVED','MMRL','12345:08:00-12:00']) {
      if (k.includes(term)) assert.ok(v.includes(term),hint);
    }
    if (!['ja','zh-TW'].includes(code)) assert.ok(!/[\u3400-\u9fff]/u.test(v),hint);
  }
  for(const [on,off] of [['开启','关闭'],['启用','停用'],['已开启','已关闭'],['总开关开启','总开关关闭'],['已连接','未连接'],['开启 USB 调试','关闭 USB 调试'],['开启无线调试','关闭无线调试']]) {
    assert.ok(dict[on] && dict[off] && dict[on] !== dict[off], code+' '+on+' / '+off);
  }
}
console.log(expected.length + ' languages × ' + source.length + ' entries checked');
