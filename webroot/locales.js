// SPDX-FileCopyrightText: 2026 zllsyyds
// SPDX-License-Identifier: MIT
// 显示名称用各语言自称。包名只能取自这个固定列表，不能由配置拼接任意路径。
window.__ADB_LOCALES = (() => {
  const names = {
    system:'跟随系统', 'zh-CN':'简体中文', 'zh-TW':'繁體中文', en:'English',
    ar:'العربية', az:'Azərbaycanca', bn:'বাংলা', de:'Deutsch', el:'Ελληνικά',
    'es-ES':'Español', fa:'فارسی', fr:'Français', id:'Bahasa Indonesia', it:'Italiano',
    ja:'日本語', ko:'한국어', pl:'Polski', 'pt-BR':'Português (Brasil)', ru:'Русский',
    th:'ไทย', tl:'Filipino', tr:'Türkçe', uk:'Українська', vi:'Tiếng Việt'
  };
  const languages = Object.entries(names).map(([code,name]) => ({code,name}));
  const translations = Object.create(null);
  // 源码版直接使用词典，ZIP 由构建器注入一份共用词条表。简体中文无需生成索引。
  const packed = () => /*PACKED_KEYS*/null;
  let source;
  function register(code, id, values) {
    if (!pending.has(code) || (document.currentScript && document.currentScript !== pending.get(code).script)) return;
    if (!source) source = packed();
    if (!source || source.id !== id || !Array.isArray(values) || values.length !== source.keys.length ||
        !Object.prototype.hasOwnProperty.call(names, code) || !values.every(x => typeof x === 'string' && x.trim())) return;
    const dict = Object.create(null);
    source.keys.forEach((key, i) => { dict[key] = values[i]; });
    translations[code] = dict;
  }
  const pending = new Map();
  let active = 'zh-CN';
  function keep(code) {
    active = code;
    for (const key of Object.keys(translations)) {
      if (key !== code && !pending.has(key)) delete translations[key];
    }
  }
  function read(code) {
    if (pending.has(code)) return pending.get(code);
    if (translations[code]) return Promise.resolve(true);
    let finish;
    const job = new Promise(resolve => { finish = resolve; });
    pending.set(code, job);
    const script = document.createElement('script');
    job.script = script;
    script.src = 'lang-' + code + '.js';
    // 缺失、读取失败或管理器未回调时都回退。迟到的请求不能覆盖新选择。
    const done = () => {
      if (pending.get(code) !== job) return;
      clearTimeout(timer);
      script.onload = script.onerror = null;
      script.remove();
      pending.delete(code);
      finish(!!translations[code]);
      setTimeout(() => keep(active), 0);
    };
    const timer = setTimeout(done, 5000);
    script.onload = script.onerror = done;
    try { document.head.append(script); } catch (_) { done(); }
    return job;
  }
  async function load(code) {
    if (!Object.prototype.hasOwnProperty.call(names, code) || code === 'system' || code === 'zh-CN') return 'zh-CN';
    if (await read(code)) return code;
    if (code !== 'en' && await read('en')) return 'en';
    return 'zh-CN';
  }
  return { languages, translations, keep, load, register };
})();
