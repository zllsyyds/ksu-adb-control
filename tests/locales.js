// SPDX-FileCopyrightText: 2026 zllsyyds
// SPDX-License-Identifier: MIT
const assert = require('node:assert/strict');
global.window = {};
require('../webroot/locales.js');
const {languages, translations} = window.__ADB_LOCALES;
const codes = languages.map(item => item.code);
assert.equal(new Set(codes).size, 24);
assert.deepEqual(codes.sort(), ['system','zh-CN',...Object.keys(translations)].sort());
const keys = '保存|外观|设置|跟随系统|语言|模式|浅色|深色|纯黑|启用 Monet 颜色|使用系统壁纸生成动态配色|强调色|默认|红色|粉色|紫色|深紫|靛青|蓝色|青色|青绿|绿色|黄色|琥珀|橙色|棕色|灰蓝|樱花|未知|关闭|没有匹配的应用'.split('|');
for (const [code, dict] of Object.entries(translations)) {
  for (const key of keys) assert.ok(dict[key]?.trim(), code + ' ' + key);
}
