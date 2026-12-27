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
    const job = new Promise(resolve => {
      const script = document.createElement('script');
      script.src = 'lang-' + code + '.js';
      script.onload = script.onerror = () => {
        script.remove();
        pending.delete(code);
        resolve(!!translations[code]);
        // 晚到的旧请求不能长期占用内存。等 load 的调用方选定语言后再释放。
        setTimeout(() => keep(active), 0);
      };
      document.head.append(script);
    });
    pending.set(code, job);
    return job;
  }
  async function load(code) {
    if (!Object.hasOwnProperty.call(names, code) || code === 'system' || code === 'zh-CN') return 'zh-CN';
    if (await read(code)) return code;
    if (code !== 'en' && await read('en')) return 'en';
    return 'zh-CN';
  }
  return { languages, translations, keep, load };
})();
