// SPDX-FileCopyrightText: 2026 zllsyyds
/* 动效与辅助功能。根据设备和用户选择添加或移除样式类。滚动时减少昂贵的视觉效果，停止后恢复，避免重复绘制。 */
/*
 * SPDX-License-Identifier: MIT
 * ADB 智能控制 · 外观 / 无障碍 / UI 性能增强模块
 *
 * 加载方式：由 preferences.js 在 initPreferences 之后动态引入本文件并调用
 * window.initPreferences13(ctx)；文件缺失时跳过，页面保持原样（优雅降级）。
 * 不修改 index.html 与原有 preferences.js 的控件，只在其上增加 外观层。
 *
 * 覆盖范围：
 *   - 主题变体（Material / Miuix / OLED / 跟随系统 / 动态取色缓存 /
 *     自定义纯色与渐变 / 明暗各自独立）
 *   - 壁纸取景、缩放、焦点、模糊、不透明度与明暗各自独立的变暗
 *   - 卡片与文字样式（圆角 / 间距 / 边框 / 阴影 / 不透明度 / 内边距 /
 *     开关样式 / 字号 / 字重 / 行高 / 界面缩放 / 紧凑模式）
 *   - 底栏选项（位置 / 大小 / 不透明度 / 安全区 / 选中样式 / 图标样式 /
 *     粗细 / 标签）
 *   - 液态玻璃按表面控制（自动 / 完整 / 轻量 / 关闭 + 饱和度 / 高光 /
 *     边缘 /  brightness / 透明度 / 模糊 / 噪点 / 跟随主题）
 *   - 动画与反馈（页面切换样式 / 速度 / 曲线 / 跟随系统 / 关闭 /
 *     连接动画 / 振动强度 + 预览 / 收藏 / 分享 / 导入 / 复位）
 *   - 无障碍与布局（TalkBack 标签 / 大字体 / 触控目标 / 高对比度 /
 *     色盲 / 减少动画 / 单手模式 / 全屏 / 横屏与平板双栏）
 *   - UI 流畅度：滚动 / 低端 / 后台时暂停或减弱模糊与动画、CSS 包含、
 *     合并主题与布局更新、遵守系统减少动画、避免重复昂贵工作
 *
 * 数据保存在 preferences.js 的 'adb_control_preferences' JSON 内的 a13 字段，
 * 旧的偏好与数据全部保留；桥接或存储不可用时优雅降级（不抛错、保留原样）。
 */
(function () {
  'use strict';

  var KEY = 'adb_control_preferences';
  var A13 = 'a13';

  /* ---------- 默认状态（白名单字段，旧数据缺字段时补默认值） ---------- */

  var DEFAULTS = {
    v: 1,
    theme: {
      variant: 'auto',          // material | miuix | oled | auto
      dcolor: true,             // 动态取色缓存开关
      solid: '',                // 自定义纯色主题底色（#rrggbb）
      grad: '',                 // 自定义渐变主题（linear-gradient(...)）
      lockLight: false,         // 强制浅色
      lockDark: false           // 强制深色
    },
    wall: {
      blur: 10,                 // 0-16
      zoom: 100,                // 80-180
      fx: 50, fy: 50,           // 焦点 0-100
      opacity: 100,             // 0-100
      dimLight: 35,             // 浅色变暗 0-80
      dimDark: 45,              // 深色变暗 0-80
      visible: true             // 是否显示本层壁纸幕
    },
    card: {
      radius: 18,               // 0-32
      gap: 12,                  // 4-24 卡片间距
      border: 1,                // 0/1
      shadow: 1,                // 0-3
      opacity: 100,             // 60-100
      pad: 1,                   // 0 紧凑 / 1 标准 / 2 宽松
      switchStyle: 'default'    // default | slim | large
    },
    text: {
      size: 15,                 // 12-20
      weight: 400,              // 100-900
      line: 1.5,                // 1.2-2
      scale: 100,               // 80-120
      compact: false
    },
    nav: {
      pos: 'bottom',            // bottom | top | hidden
      size: 100,                // 80-130
      opacity: 100,             // 40-100
      safe: true,               // 预留安全区
      sel: 'pill',              // pill | round | squircle
      icons: 'outline',         // outline | fill
      weight: 100,              // 80-130 图标粗细
      labels: true
    },
    glass: {
      topbar: true, card: true, bottomnav: true, modal: false, page: false, sw: false,
      grade: 'auto',            // auto | full | light | off
      sat: 100, hl: 60, edge: 40, bright: 100,
      alpha: 80, blur: 22, noise: 0, follow: true
    },
    motion: {
      page: 'fade',             // fade | slide | curl | none
      speed: 100,               // 50-200
      curve: 'ease-out',        // ease-out | ease-in-out | spring | linear
      follow: true,             // 跟随系统减少动画
      conn: 'pulse',            // pulse | dots | none
      haptic: 60                // 0-100 振动强度倍率
    },
    a11y: {
      largeFont: false, targets: false, contrast: false, colorblind: false,
      rm: false, oneHand: false, fullscreen: false,
      landscape: false, tablet: false, talkback: true
    },
    ui: {
      scrollPause: true, contain: true, coalesce: true
    },
    fav: []                     // 收藏的外观快照 [{name, at, data}]
  };

  function has(o, k) { return o != null && Object.prototype.hasOwnProperty.call(o, k); }
  function clamp(n, lo, hi, dflt) {
    n = Number(n);
    if (!isFinite(n)) return dflt;
    return Math.max(lo, Math.min(hi, n));
  }
  function bool(v, dflt) { return typeof v === 'boolean' ? v : !!dflt; }
  function pick(v, list, dflt) { return list.indexOf(v) >= 0 ? v : dflt; }

  function defaultState() {
    return JSON.parse(JSON.stringify(DEFAULTS));
  }

  function mergeA13(raw) {
    var s = defaultState();
    if (!raw || typeof raw !== 'object') return s;
    var g = function (sec, keys) {
      var src = raw[sec];
      var out = {};
      for (var i = 0; i < keys.length; i++) {
        var k = keys[i];
        if (src && has(src, k)) out[k] = src[k];
      }
      return out;
    };
    s.theme = Object.assign(s.theme, g('theme', ['variant', 'dcolor', 'solid', 'grad', 'lockLight', 'lockDark']));
    s.wall = Object.assign(s.wall, g('wall', ['blur', 'zoom', 'fx', 'fy', 'opacity', 'dimLight', 'dimDark', 'visible']));
    s.card = Object.assign(s.card, g('card', ['radius', 'gap', 'border', 'shadow', 'opacity', 'pad', 'switchStyle']));
    s.text = Object.assign(s.text, g('text', ['size', 'weight', 'line', 'scale', 'compact']));
    s.nav = Object.assign(s.nav, g('nav', ['pos', 'size', 'opacity', 'safe', 'sel', 'icons', 'weight', 'labels']));
    s.glass = Object.assign(s.glass, g('glass',
      ['topbar', 'card', 'bottomnav', 'modal', 'page', 'sw', 'grade', 'sat', 'hl', 'edge', 'bright', 'alpha', 'blur', 'noise', 'follow']));
    s.motion = Object.assign(s.motion, g('motion', ['page', 'speed', 'curve', 'follow', 'conn', 'haptic']));
    s.a11y = Object.assign(s.a11y, g('a11y',
      ['largeFont', 'targets', 'contrast', 'colorblind', 'rm', 'oneHand', 'fullscreen', 'landscape', 'tablet', 'talkback']));
    s.ui = Object.assign(s.ui, g('ui', ['scrollPause', 'contain', 'coalesce']));
    if (Array.isArray(raw.fav)) s.fav = raw.fav.filter(function (f) { return f && typeof f === 'object' && f.data; }).slice(0, 12);
    return s;
  }

  /* ---------- 存储（走 preferences.js 的 Store11；独立加载时回退 localStorage） ---------- */

  var store = null;
  // readBlob：从已有来源取得数据。空值可能意味着尚未配置，也可能是来源暂时不可用。
  function readBlob() {
    try {
      var raw = store.getItem(KEY);
      if (!raw) return null;
      var parsed = JSON.parse(raw);
      return parsed && typeof parsed === 'object' ? parsed : null;
    } catch (e) { return null; }
  }
  // writeBlob：把新值交给保存流程。写入有可能失败，调用位置还需要判断结果。
  function writeBlob(obj) {
    try { store.setItem(KEY, JSON.stringify(obj)); return true; } catch (e) { return false; }
  }

  var _s = null;
  // load：从已有来源取得数据。空值可能意味着尚未配置，也可能是来源暂时不可用。
  function load() {
    var blob = readBlob();
    var s = mergeA13(blob && blob[A13]);
    return s;
  }
  // save：把新值交给保存流程。写入有可能失败，调用位置还需要判断结果。
  function save(extra) {
    if (!_s) return false;
    var blob = readBlob();
    if (!blob) blob = {};
    blob[A13] = _s;
    var ok = writeBlob(blob);
    if (ok && extra) extra();
    return ok;
  }

  /* ---------- 上下文（由 preferences.js 注入；独立加载时回退到全局） ---------- */

  var api = null, toastFn = null, hapticFn = null;
  var lowEnd = false, reduceMotion = false, motionMq = null;
  var getAppearance = null, applyAppearanceFn = null, saveAppearanceFn = null;
  var rootEl = null, bodyEl = null;

  /* ---------- 翻译（复用 locales.js 词典，缺词条回退英文，再回退中文原文） ---------- */

  var DICT = null, LANG = 'zh-CN';
  function resolveLang() {
    try {
      var pref = store && typeof store.getItem === 'function' ? store.getItem('adb_control_language') : null;
      if (pref && pref !== 'system') return pref;
    } catch (e) {}
    try {
      var n = (navigator.languages && navigator.languages[0]) || navigator.language || '';
      if (/^zh/i.test(n)) return 'zh-CN';
      return n.split('-')[0].toLowerCase();
    } catch (e) { return 'en'; }
  }
  function t13(zh, en) {
    // zh-CN 即原文；其它语言查词典，缺失用英文，最后用中文原文。
    if (LANG === 'zh-CN' || !DICT) return zh;
    var dict = DICT[LANG] || DICT.en;
    if (dict && has(dict, zh)) return dict[zh];
    return en != null ? en : zh;
  }
  // refreshLang：让已有状态与最新数据保持一致，注意判断新旧结果到达的顺序。
  function refreshLang() {
    LANG = resolveLang();
    if (store && window.__ADB_LOCALES) DICT = window.__ADB_LOCALES.translations;
  }

  /* ---------- CSS 变量与类名应用（rAF 合并，避免重复昂贵工作） ---------- */

  var _raf = 0, _lastApplied = '';

  function setVar(el, name, value) {
    try { el.style.setProperty('--' + name, value); } catch (e) {}
  }

  var GRADE_ORDER = ['off', 'light', 'full'];

  function effectiveGrade() {
    var a = null;
    try { a = getAppearance ? getAppearance() : null; } catch (e) { a = null; }
    if (!a) return 'off';
    if (_s.glass.grade !== 'auto') return _s.glass.grade;
    var on = !!(a.liquidGlass === true || a.blur === true || a.glassGrade === 'full' ||
      (a.glassGrade !== 'off' && a.glassGrade));
    if (!on) return 'off';
    return (a.glassGrade === 'full' || a.glassGrade === 'auto') ? 'full' : 'light';
  }

  function apply() {
    if (!_s || !rootEl) return;
    var r = rootEl, t = _s.theme, w = _s.wall, c = _s.card, x = _s.text,
        n = _s.nav, g = _s.glass, m = _s.motion, a = _s.a11y, u = _s.ui;

    /* 主题变体与明暗独立 */
    r.classList.toggle('ap13-material', t.variant === 'material');
    r.classList.toggle('ap13-miuix', t.variant === 'miuix');
    r.classList.toggle('ap13-oled', t.variant === 'oled');
    r.classList.toggle('ap13-lock-light', bool(t.lockLight, false));
    r.classList.toggle('ap13-lock-dark', bool(t.lockDark, false));
    r.classList.toggle('ap13-dcolor', bool(t.dcolor, true));
    r.classList.toggle('ap13-solid', !!t.solid);
    r.classList.toggle('ap13-grad', !!t.grad);
    setVar(r, 'p13-solid', t.solid || 'transparent');
    setVar(r, 'p13-grad', t.grad || 'none');

    /* 壁纸层 */
    var veil = document.getElementById('pref13Veil');
    if (veil) {
      veil.classList.toggle('ap13-veil-off', !bool(w.visible, true));
      veil.style.setProperty('--p13-w-img', veilImg());
      veil.style.setProperty('--p13-w-blur', clamp(Number(w.blur), 0, 16, 10) + 'px');
      veil.style.setProperty('--p13-w-zoom', clamp(Number(w.zoom), 80, 180, 100) + '%');
      veil.style.setProperty('--p13-w-focus', clamp(Number(w.fx), 0, 100, 50) + '% ' + clamp(Number(w.fy), 0, 100, 50) + '%');
      veil.style.setProperty('--p13-w-opacity', clamp(Number(w.opacity), 0, 100, 100) / 100);
      veil.style.setProperty('--p13-w-dim-light', clamp(Number(w.dimLight), 0, 80, 35) / 100);
      veil.style.setProperty('--p13-w-dim-dark', clamp(Number(w.dimDark), 0, 80, 45) / 100);
    }

    /* 卡片与文字 */
    r.classList.toggle('ap13-compact', c.pad === 0 || bool(x.compact, false));
    r.classList.toggle('ap13-switch-slim', c.switchStyle === 'slim');
    r.classList.toggle('ap13-switch-large', c.switchStyle === 'large');
    setVar(r, 'p13-card-radius', clamp(Number(c.radius), 0, 32, 18) + 'px');
    setVar(r, 'p13-card-gap', clamp(Number(c.gap), 4, 24, 12) + 'px');
    r.classList.toggle('ap13-card-noborder', !bool(c.border, true));
    setVar(r, 'p13-card-shadow', clamp(Number(c.shadow), 0, 3, 1));
    setVar(r, 'p13-card-opacity', clamp(Number(c.opacity), 60, 100, 100) / 100);
    setVar(r, 'p13-card-pad', pick(String(c.pad), ['0', '1', '2'], '1'));
    setVar(r, 'p13-font-size', clamp(Number(x.size), 12, 20, 15) + 'px');
    setVar(r, 'p13-font-weight', clamp(Number(x.weight), 100, 900, 400));
    setVar(r, 'p13-line-height', clamp(Number(x.line), 1.2, 2, 1.5));
    setVar(r, 'p13-ui-scale', clamp(Number(x.scale), 80, 120, 100) / 100);

    /* 底栏 */
    r.classList.toggle('ap13-nav-top', n.pos === 'top');
    r.classList.toggle('ap13-nav-hidden', n.pos === 'hidden');
    r.classList.toggle('ap13-nav-round', n.sel === 'round');
    r.classList.toggle('ap13-nav-squircle', n.sel === 'squircle');
    r.classList.toggle('ap13-nav-fill-icons', n.icons === 'fill');
    r.classList.toggle('ap13-nav-no-labels', !bool(n.labels, true));
    setVar(r, 'p13-nav-size', clamp(Number(n.size), 80, 130, 100) / 100);
    setVar(r, 'p13-nav-opacity', clamp(Number(n.opacity), 40, 100, 100) / 100);
    setVar(r, 'p13-nav-icon-w', clamp(Number(n.weight), 80, 130, 100));
    setVar(r, 'p13-nav-safe', bool(n.safe, true) ? 'max(0px, env(safe-area-inset-bottom, 0px))' : '0px');

    /* 液态玻璃：表面独立开关 + grade 渲染层级 + 参数 + 跟随 */
    r.classList.toggle('ap13-g-f-topbar', bool(g.topbar, true));
    r.classList.toggle('ap13-g-f-card', bool(g.card, true));
    r.classList.toggle('ap13-g-f-bottomnav', bool(g.bottomnav, true));
    r.classList.toggle('ap13-g-f-modal', bool(g.modal, false));
    r.classList.toggle('ap13-g-f-page', bool(g.page, false));
    r.classList.toggle('ap13-g-f-sw', bool(g.sw, false));
    r.classList.toggle('ap13-g-noise', clamp(Number(g.noise), 0, 100, 0) > 0);
    r.classList.toggle('ap13-g-follow', bool(g.follow, true));
    r.setAttribute('data-glass13', pick(g.grade, GRADE_ORDER.concat(['auto']), 'auto') === 'auto' ? effectiveGrade() : g.grade);
    setVar(r, 'p13-g-sat', clamp(Number(g.sat), 0, 200, 100) / 100);
    setVar(r, 'p13-g-hl', clamp(Number(g.hl), 0, 100, 60) / 100);
    setVar(r, 'p13-g-edge', clamp(Number(g.edge), 0, 100, 40) / 100);
    setVar(r, 'p13-g-bright', clamp(Number(g.bright), 0, 200, 100) / 100);
    setVar(r, 'p13-g-alpha', clamp(Number(g.alpha), 0, 100, 80) / 100);
    setVar(r, 'p13-g-blur', clamp(Number(g.blur), 0, 100, 22));

    /* 动效与反馈 */
    r.classList.toggle('ap13-page-slide', m.page === 'slide');
    r.classList.toggle('ap13-page-curl', m.page === 'curl');
    r.classList.toggle('ap13-page-none', m.page === 'none');
    r.classList.toggle('ap13-conn-dots', m.conn === 'dots');
    r.classList.toggle('ap13-conn-none', m.conn === 'none');
    setVar(r, 'p13-speed', clamp(Number(m.speed), 50, 200, 100) / 100);
    setVar(r, 'p13-curve', curveName(m.curve));
    setVar(r, 'p13-haptic', clamp(Number(m.haptic), 0, 100, 60) / 100);
    if (hapticFn) {
      try { hapticFn(4); } catch (e) {}
    }

    /* 无障碍与布局 */
    r.classList.toggle('ap13-large-font', bool(a.largeFont, false));
    r.classList.toggle('ap13-targets', bool(a.targets, false));
    r.classList.toggle('ap13-contrast', bool(a.contrast, false));
    r.classList.toggle('ap13-colorblind', bool(a.colorblind, false));
    r.classList.toggle('ap13-rm', bool(a.rm, false) || reduceMotion);
    r.classList.toggle('ap13-one-hand', bool(a.oneHand, false));
    r.classList.toggle('ap13-fullscreen', bool(a.fullscreen, false));
    r.classList.toggle('ap13-landscape', bool(a.landscape, false));
    r.classList.toggle('ap13-tablet', bool(a.tablet, false));
    r.classList.toggle('ap13-talkback-off', !bool(a.talkback, true));

    /* UI 性能 */
    r.classList.toggle('ap13-no-contain', !bool(u.contain, true));
    syncPerfClasses();

    var sig = JSON.stringify(_s);
    if (sig !== _lastApplied) _lastApplied = sig;
  }

  // syncPerfClasses：让已有状态与最新数据保持一致，注意判断新旧结果到达的顺序。
  function syncPerfClasses() {
    if (!_s || !rootEl || !bodyEl) return;
    rootEl.classList.toggle('ap13-scroll-pause', bool(_s.ui.scrollPause, true) && _scrollActive);
    rootEl.classList.toggle('ap13-low-end', lowEnd);
    rootEl.classList.toggle('ap13-bg', typeof document !== 'undefined' && document.hidden);
    bodyEl.classList.toggle('ap13-scrolling', _scrollActive);
  }

  /* ---------- 滚动 / 后台 / 低端暂停 ---------- */

  var _scrollActive = false, _scrollTimer = 0;
  function onScroll() {
    if (_scrollActive) return;
    _scrollActive = true;
    bodyEl && bodyEl.classList.add('ap13-scrolling');
    rootEl && rootEl.classList.add('ap13-scroll-pause');
    clearTimeout(_scrollTimer);
    _scrollTimer = setTimeout(function () {
      _scrollActive = false;
      bodyEl && bodyEl.classList.remove('ap13-scrolling');
      if (_s) rootEl && rootEl.classList.remove('ap13-scroll-pause');
      syncPerfClasses();
    }, 140);
  }

  // installScrollManager：准备运行所需的状态或连接。重复初始化时要留意是否产生了重复监听。
  function installScrollManager() {
    if (!rootEl || typeof window.addEventListener !== 'function') return;
    var scroller = (document.getElementById('port31') || bodyEl || document.scrollingElement || rootEl);
    if (scroller && typeof scroller.addEventListener === 'function') scroller.addEventListener('scroll', onScroll, { passive: true });
    else window.addEventListener('scroll', onScroll, { passive: true });
    window.addEventListener('resize', function () { scheduleApply(); syncA11yMeta(); }, { passive: true });
    document.addEventListener('visibilitychange', function () { syncPerfClasses(); scheduleApply(); });
    window.addEventListener('pagehide', function () { syncPerfClasses(); });
    if (motionMq) {
      var onChange = function (e) { reduceMotion = !!(e && e.matches); scheduleApply(); };
      try { motionMq.addEventListener('change', onChange); } catch (e) {}
    }
  }

  /* ---------- TalkBack / 无障碍标签（补齐缺失 aria-label，不改已有控件） ---------- */

  // syncA11yMeta：让已有状态与最新数据保持一致，注意判断新旧结果到达的顺序。
  function syncA11yMeta() {
    if (!_s || !_s.a11y.talkback || !bodyEl) return;
    try {
      var nav = bodyEl.querySelectorAll ? bodyEl.querySelectorAll('.bottom-nav .nav-btn') : [];
      for (var i = 0; i < nav.length; i++) {
        var b = nav[i];
        if (b && !b.getAttribute('aria-label')) {
          var page = b.getAttribute('data-page') || '';
          b.setAttribute('aria-label', page === 'home' ? '主页' : page === 'functions' ? '功能' : '设置');
        }
      }
      rootEl.setAttribute('aria-label', 'ADB 智能控制设置');
    } catch (e) {}
  }

  /* ---------- 壁纸读取（与 index.html 同一存储键，缺图片时优雅回退） ---------- */

  function veilImg() {
    try {
      if (!store || typeof store.getItem !== 'function') return '';
      var dark = prefersDarkNow();
      return store.getItem('adb_control_wallpaper' + (dark ? '.dark' : '')) || '';
    } catch (e) { return ''; }
  }
  function prefersDarkNow() {
    try {
      if (window.matchMedia && matchMedia('(prefers-color-scheme: dark)').matches) return true;
    } catch (e) {}
    var attr = rootEl && rootEl.getAttribute ? rootEl.getAttribute('data-theme') : '';
    return attr === 'dark' || attr === 'amoled';
  }

  /* ---------- 缓动曲线 ---------- */

  var CURVES = {
    'ease-out': 'cubic-bezier(.22,1,.36,1)',
    'ease-in-out': 'cubic-bezier(.65,0,.35,1)',
    'spring': 'cubic-bezier(.34,1.56,.64,1)',
    'linear': 'linear'
  };
  function curveName(name) { return CURVES[name] || CURVES['ease-out']; }

  /* ---------- 卡片 UI ---------- */

  function esc(s) {
    return String(s == null ? '' : s).replace(/[&<>"']/g, function (c) {
      return { '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c];
    });
  }
  function groupHtml(zhTitle, zhDesc, inner) {
    return '<div class="pref13-group" data-pref-search="1" data-pref-title="' + esc(t13(zhTitle, zhTitle)) +
      '" data-pref-desc="' + esc(t13(zhDesc, zhDesc)) + '"><div class="pref13-head">' +
      '<div class="row-title">' + esc(t13(zhTitle, zhTitle)) + '</div>' +
      '<div class="row-desc">' + esc(t13(zhDesc, zhDesc)) + '</div></div>' + inner + '</div>';
  }
  function swHtml(key, zhTitle, zhDesc, on, zhAria) {
    return '<div class="row pref-row ap13-row"><div><div class="row-title">' + esc(t13(zhTitle, zhTitle)) +
      '</div><div class="row-desc">' + esc(t13(zhDesc, zhDesc)) + '</div></div>' +
      '<label class="switch ap13-switch ap13-sw-' + key + '"><input type="checkbox" data-k="' + key + '"' +
      (on ? ' checked' : '') + ' aria-label="' + esc(t13(zhAria, zhAria)) + '"><span></span></label></div>';
  }
  function rangeHtml(key, zhTitle, zhDesc, min, max, val, unit) {
    return '<div class="row pref-row ap13-row"><div><div class="row-title">' + esc(t13(zhTitle, zhTitle)) +
      '</div><div class="row-desc">' + esc(t13(zhDesc, zhDesc)) + '</div></div>' +
      '<span class="pref13-scale" id="pref13-' + key + 'Val">' + val + (unit || '') + '</span></div>' +
      '<div class="pref13-range ap13-range"><input type="range" min="' + min + '" max="' + max + '" step="1" value="' + val +
      '" id="pref13-' + key + '" data-k="' + key + '" data-unit="' + (unit || '') + '" aria-label="' + esc(t13(zhTitle, zhTitle)) + '"></div>';
  }
  function selHtml(key, zhTitle, zhDesc, options, current) {
    var h = '<div class="row pref-row ap13-row"><div><div class="row-title">' + esc(t13(zhTitle, zhTitle)) +
      '</div><div class="row-desc">' + esc(t13(zhDesc, zhDesc)) + '</div></div>' +
      '<span class="pref13-sel-wrap"><select id="pref13-' + key + '" data-k="' + key + '" class="select-input" aria-label="' +
      esc(t13(zhTitle, zhTitle)) + '">';
    for (var i = 0; i < options.length; i++) {
      var o = options[i];
      h += '<option value="' + o[0] + '"' + (String(o[0]) === String(current) ? ' selected' : '') + '>' + esc(t13(o[1], o[1])) + '</option>';
    }
    return h + '</select></span></div>';
  }
  function textHtml(key, zhTitle, zhDesc, val, placeholder) {
    return '<div class="row pref-row ap13-row"><div><div class="row-title">' + esc(t13(zhTitle, zhTitle)) +
      '</div><div class="row-desc">' + esc(t13(zhDesc, zhDesc)) + '</div></div>' +
      '<input type="text" id="pref13-' + key + '" data-k="' + key + '" maxlength="64" value="' + esc(val || '') +
      '" aria-label="' + esc(t13(zhTitle, zhTitle)) + '" placeholder="' + esc(placeholder || '') + '"></div>';
  }
  function btnHtml(id, zhLabel, zhAria) {
    return '<button class="mini-btn ap13-btn" type="button" id="' + id + '" aria-label="' + esc(t13(zhAria, zhAria)) + '">' + esc(t13(zhLabel, zhLabel)) + '</button>';
  }

  function buildHtml() {
    var s = _s, h = '';

    h += groupHtml('主题变体', 'Material / Miuix / OLED / 跟随系统；支持动态取色缓存、自定义纯色与渐变、明暗各自独立',
      selHtml('themeVariant', '界面变体', '选择应用的界面变体',
        [['auto', '跟随系统'], ['material', 'Material'], ['miuix', 'Miuix'], ['oled', 'OLED 纯黑']], s.theme.variant) +
      swHtml('dcolor', '动态取色缓存', '缓存系统动态取色结果，减少重复计算', s.theme.dcolor, '动态取色缓存') +
      textHtml('solid', '自定义纯色底色', '浅色界面的自定义纯色底色（#rrggbb）', s.theme.solid, '#10151f') +
      textHtml('grad', '自定义渐变主题', '浅色界面的自定义渐变（linear-gradient(...)）', s.theme.grad, 'linear-gradient(135deg,#10151f,#2f6fed)'));

    h += groupHtml('明暗独立', '分别固定浅色与深色界面；关闭后恢复跟随系统',
      swHtml('lockLight', '强制浅色', '即使系统为深色也保持浅色界面', s.theme.lockLight, '强制浅色') +
      swHtml('lockDark', '强制深色', '即使系统为浅色也保持深色界面', s.theme.lockDark, '强制深色'));

    h += groupHtml('壁纸取景', '裁剪、缩放、焦点、模糊、不透明度；明暗各自独立的变暗',
      rangeHtml('wZoom', '壁纸缩放', '放大壁纸以填充屏幕', 80, 180, s.wall.zoom, '%') +
      rangeHtml('wBlur', '壁纸模糊', '模糊壁纸程度（像素）', 0, 16, s.wall.blur, 'px') +
      rangeHtml('wFx', '水平焦点', '取景水平焦点位置', 0, 100, s.wall.fx, '%') +
      rangeHtml('wFy', '垂直焦点', '取景垂直焦点位置', 0, 100, s.wall.fy, '%') +
      rangeHtml('wOpacity', '壁纸不透明度', '壁纸层整体不透明度', 0, 100, s.wall.opacity, '%') +
      swHtml('wVisible', '显示壁纸层', '启用本模块独立的壁纸幕层', s.wall.visible, '显示壁纸层') +
      rangeHtml('wDimLight', '浅色变暗', '浅色主题下壁纸变暗程度', 0, 80, s.wall.dimLight, '%') +
      rangeHtml('wDimDark', '深色变暗', '深色主题下壁纸变暗程度', 0, 80, s.wall.dimDark, '%'));

    h += groupHtml('卡片与文字', '圆角 / 间距 / 边框 / 阴影 / 不透明度 / 内边距；字号 / 字重 / 行高 / 界面缩放 / 紧凑',
      rangeHtml('cRadius', '卡片圆角', '卡片圆角大小（像素）', 0, 32, s.card.radius, 'px') +
      rangeHtml('cGap', '卡片间距', '卡片之间的间距（像素）', 4, 24, s.card.gap, 'px') +
      rangeHtml('cShadow', '卡片阴影', '卡片阴影强度 0-3', 0, 3, s.card.shadow, '') +
      rangeHtml('cOpacity', '卡片不透明度', '卡片整体不透明度', 60, 100, s.card.opacity, '%') +
      selHtml('cPad', '卡片内边距', '卡片内边距模式', [['0', '紧凑'], ['1', '标准'], ['2', '宽松']], String(s.card.pad)) +
      selHtml('cBorder', '卡片边框', '是否显示卡片边框', [['1', '显示'], ['0', '隐藏']], s.card.border ? '1' : '0') +
      selHtml('cSwitch', '开关样式', '开关外观', [['default', '默认'], ['slim', '纤细'], ['large', '大尺寸']], s.card.switchStyle) +
      rangeHtml('tSize', '字号', '界面文字大小（像素）', 12, 20, s.text.size, 'px') +
      rangeHtml('tWeight', '字重', '文字字重 100-900', 100, 900, s.text.weight, '') +
      rangeHtml('tLine', '行高', '文字行高', 120, 200, Math.round(s.text.line * 100), '%') +
      rangeHtml('tScale', '界面缩放', '全局界面缩放', 80, 120, s.text.scale, '%') +
      swHtml('tCompact', '紧凑模式', '更紧凑的文字与间距', s.text.compact, '紧凑模式'));

    h += groupHtml('底栏选项', '位置 / 大小 / 不透明度 / 安全区 / 选中样式 / 图标样式 / 粗细 / 标签',
      selHtml('nPos', '底栏位置', '底栏垂直位置', [['bottom', '底部'], ['top', '顶部'], ['hidden', '隐藏']], s.nav.pos) +
      rangeHtml('nSize', '底栏大小', '底栏整体缩放', 80, 130, s.nav.size, '%') +
      rangeHtml('nOpacity', '底栏不透明度', '底栏整体不透明度', 40, 100, s.nav.opacity, '%') +
      swHtml('nSafe', '底栏安全区', '底栏预留系统安全区', s.nav.safe, '底栏安全区') +
      selHtml('nSel', '选中样式', '选中项外观', [['pill', '胶囊'], ['round', '圆形'], ['squircle', '圆角方块']], s.nav.sel) +
      selHtml('nIcons', '图标样式', '导航图标风格', [['outline', '线框'], ['fill', '填充']], s.nav.icons) +
      rangeHtml('nWeight', '图标粗细', '导航图标粗细 80-130', 80, 130, s.nav.weight, '') +
      swHtml('nLabels', '显示标签', '导航按钮下方显示文字标签', s.nav.labels, '显示标签'));

    h += groupHtml('液态玻璃', '按表面独立控制 + 饱和度 / 高光 / 边缘 / 亮度 / 透明度 / 模糊 / 噪点 / 跟随主题',
      swHtml('gTopbar', '顶栏玻璃', '顶栏使用液态玻璃', s.glass.topbar, '顶栏玻璃') +
      swHtml('gCard', '卡片玻璃', '卡片使用液态玻璃', s.glass.card, '卡片玻璃') +
      swHtml('gBottomnav', '底栏玻璃', '底栏使用液态玻璃', s.glass.bottomnav, '底栏玻璃') +
      swHtml('gModal', '弹窗玻璃', '弹窗使用液态玻璃', s.glass.modal, '弹窗玻璃') +
      swHtml('gPage', '页面玻璃', '整页使用液态玻璃', s.glass.page, '页面玻璃') +
      swHtml('gSw', '开关玻璃', '开关使用液态玻璃', s.glass.sw, '开关玻璃') +
      selHtml('gGrade', '玻璃层级', '液态玻璃渲染层级（自动沿用外观设置）',
        [['auto', '自动'], ['full', '完整'], ['light', '轻量'], ['off', '关闭']], s.glass.grade) +
      rangeHtml('gSat', '饱和度', '玻璃饱和度', 0, 200, s.glass.sat, '%') +
      rangeHtml('gHl', '高光', '玻璃高光强度', 0, 100, s.glass.hl, '%') +
      rangeHtml('gEdge', '边缘', '玻璃边缘光强', 0, 100, s.glass.edge, '%') +
      rangeHtml('gBright', '亮度', '玻璃整体亮度', 0, 200, s.glass.bright, '%') +
      rangeHtml('gAlpha', '透明度', '玻璃透明度', 0, 100, s.glass.alpha, '%') +
      rangeHtml('gBlur', '模糊', '玻璃模糊强度', 0, 100, s.glass.blur, '%') +
      rangeHtml('gNoise', '噪点', '玻璃噪点纹理强度', 0, 100, s.glass.noise, '%') +
      swHtml('gFollow', '跟随主题', '玻璃颜色跟随当前明暗主题', s.glass.follow, '跟随主题'));

    h += groupHtml('动画与反馈', '页面切换样式 / 速度 / 曲线 / 跟随系统 / 连接动画 / 振动强度',
      selHtml('mPage', '页面切换样式', '切页动画样式', [['fade', '淡入淡出'], ['slide', '滑动'], ['curl', '卷页'], ['none', '关闭']], s.motion.page) +
      rangeHtml('mSpeed', '切换速度', '切页动画速度', 50, 200, s.motion.speed, '%') +
      selHtml('mCurve', '切换曲线', '切页动画缓动曲线', [['ease-out', '缓出'], ['ease-in-out', '缓入缓出'], ['spring', '回弹'], ['linear', '线性']], s.motion.curve) +
      swHtml('mFollow', '跟随系统', '遵守系统“减少动画”', s.motion.follow, '跟随系统减少动画') +
      selHtml('mConn', '连接动画', '连接状态动画样式', [['pulse', '脉冲'], ['dots', '圆点'], ['none', '关闭']], s.motion.conn) +
      rangeHtml('mHaptic', '振动强度', '振动反馈强度倍率', 0, 100, s.motion.haptic, '%') +
      '<div class="pref13-actions">' +
      btnHtml('p13Preview', '预览', '预览当前外观层') +
      btnHtml('p13Fav', '收藏', '把当前外观层加入收藏') +
      btnHtml('p13Share', '分享', '把当前外观层导出为文本分享') +
      btnHtml('p13Import', '导入', '从文本导入外观层') +
      btnHtml('p13Reset', '复位', '恢复外观层默认值') +
      '</div>');

    h += '<p class="pref13-foot" id="pref13Meta"></p>';
    return h;
  }

  /* ---------- 事件绑定 ---------- */

  function swWire(key, get, set) {
    var el = document.querySelector('[data-k="' + key + '"]');
    if (!el || el.type !== 'checkbox') return;
    el.addEventListener('change', function () { set(el.checked); commit(); });
  }
  function rangeWire(key, get, set) {
    var el = document.getElementById('pref13-' + key);
    var val = document.getElementById('pref13-' + key + 'Val');
    if (!el) return;
    el.addEventListener('input', function () {
      var n = Number(el.value);
      if (!isFinite(n)) return;
      set(n);
      if (val) val.textContent = el.value + (el.dataset.unit || '');
      scheduleApply();
    });
    el.addEventListener('change', function () { commit(); });
  }
  function textWire(key, sect) {
    var el = document.getElementById('pref13-' + key);
    if (!el) return;
    el.addEventListener('change', function () {
      var v = el.value.trim();
      if (sect) sect[key] = v;
      commit();
    });
  }
  function selWire(key, get, set) {
    var el = document.getElementById('pref13-' + key);
    if (!el || el.tagName !== 'SELECT') return;
    el.addEventListener('change', function () { set(el.value); commit(); });
  }

  /* ---------- 应用调度：rAF 合并，遵守减少动画 / 离线退化 ---------- */

  var _raf = 0;
  function flush() {
    _raf = 0;
    try { apply(); } catch (e) {}
    syncPerfClasses();
  }
  // scheduleApply：处理场景或时间范围。注意星期、实际日期和跨午夜时段的区别。
  function scheduleApply() {
    if (!_s) { apply(); return; }
    if (reduceMotion || _s.motion.page === 'none') { apply(); return; }
    if (typeof requestAnimationFrame !== 'function') { apply(); return; }
    if (_raf) return;
    _raf = requestAnimationFrame(function () { _raf = 0; flush(); });
  }

  // commit：把新值交给保存流程。写入有可能失败，调用位置还需要判断结果。
  function commit() {
    save(function () { renderMeta(); });
    if (toastFn) toastFn(t13('已保存外观层', 'appearance layer saved'));
  }

  // bind：准备运行所需的状态或连接。重复初始化时要留意是否产生了重复监听。
  function bind() {
    var s = _s;
    renderCard();
    /* 主题 */
    selWire('themeVariant', function () { return s.theme.variant; }, function (v) { s.theme.variant = pick(v, ['auto', 'material', 'miuix', 'oled'], 'auto'); });
    swWire('dcolor', function () { return s.theme.dcolor; }, function (v) { s.theme.dcolor = bool(v, true); });
    textWire('solid', s.theme); textWire('grad', s.theme);
    swWire('lockLight', function () { return s.theme.lockLight; }, function (v) { s.theme.lockLight = bool(v, false); });
    swWire('lockDark', function () { return s.theme.lockDark; }, function (v) { s.theme.lockDark = bool(v, false); });
    /* 壁纸 */
    rangeWire('wZoom', function () { return s.wall.zoom; }, function (v) { s.wall.zoom = clamp(v, 80, 180, 100); });
    rangeWire('wBlur', function () { return s.wall.blur; }, function (v) { s.wall.blur = clamp(v, 0, 16, 10); });
    rangeWire('wFx', function () { return s.wall.fx; }, function (v) { s.wall.fx = clamp(v, 0, 100, 50); });
    rangeWire('wFy', function () { return s.wall.fy; }, function (v) { s.wall.fy = clamp(v, 0, 100, 50); });
    rangeWire('wOpacity', function () { return s.wall.opacity; }, function (v) { s.wall.opacity = clamp(v, 0, 100, 100); });
    swWire('wVisible', function () { return s.wall.visible; }, function (v) { s.wall.visible = bool(v, true); });
    rangeWire('wDimLight', function () { return s.wall.dimLight; }, function (v) { s.wall.dimLight = clamp(v, 0, 80, 35); });
    rangeWire('wDimDark', function () { return s.wall.dimDark; }, function (v) { s.wall.dimDark = clamp(v, 0, 80, 45); });
    /* 卡片与文字 */
    rangeWire('cRadius', function () { return s.card.radius; }, function (v) { s.card.radius = clamp(v, 0, 32, 18); });
    rangeWire('cGap', function () { return s.card.gap; }, function (v) { s.card.gap = clamp(v, 4, 24, 12); });
    rangeWire('cShadow', function () { return s.card.shadow; }, function (v) { s.card.shadow = clamp(v, 0, 3, 1); });
    rangeWire('cOpacity', function () { return s.card.opacity; }, function (v) { s.card.opacity = clamp(v, 60, 100, 100); });
    selWire('cPad', function () { return String(s.card.pad); }, function (v) { s.card.pad = pick(v, ['0', '1', '2'], '1'); });
    selWire('cBorder', function () { return s.card.border ? '1' : '0'; }, function (v) { s.card.border = v === '1'; });
    selWire('cSwitch', function () { return s.card.switchStyle; }, function (v) { s.card.switchStyle = pick(v, ['default', 'slim', 'large'], 'default'); });
    rangeWire('tSize', function () { return s.text.size; }, function (v) { s.text.size = clamp(v, 12, 20, 15); });
    rangeWire('tWeight', function () { return s.text.weight; }, function (v) { s.text.weight = clamp(v, 100, 900, 400); });
    rangeWire('tLine', function () { return Math.round(s.text.line * 100); }, function (v) { s.text.line = clamp(v, 120, 200, 150) / 100; });
    rangeWire('tScale', function () { return s.text.scale; }, function (v) { s.text.scale = clamp(v, 80, 120, 100); });
    swWire('tCompact', function () { return s.text.compact; }, function (v) { s.text.compact = bool(v, false); });
    /* 底栏 */
    selWire('nPos', function () { return s.nav.pos; }, function (v) { s.nav.pos = pick(v, ['bottom', 'top', 'hidden'], 'bottom'); });
    rangeWire('nSize', function () { return s.nav.size; }, function (v) { s.nav.size = clamp(v, 80, 130, 100); });
    rangeWire('nOpacity', function () { return s.nav.opacity; }, function (v) { s.nav.opacity = clamp(v, 40, 100, 100); });
    swWire('nSafe', function () { return s.nav.safe; }, function (v) { s.nav.safe = bool(v, true); });
    selWire('nSel', function () { return s.nav.sel; }, function (v) { s.nav.sel = pick(v, ['pill', 'round', 'squircle'], 'pill'); });
    selWire('nIcons', function () { return s.nav.icons; }, function (v) { s.nav.icons = pick(v, ['outline', 'fill'], 'outline'); });
    rangeWire('nWeight', function () { return s.nav.weight; }, function (v) { s.nav.weight = clamp(v, 80, 130, 100); });
    swWire('nLabels', function () { return s.nav.labels; }, function (v) { s.nav.labels = bool(v, true); });
    /* 玻璃 */
    swWire('gTopbar', function () { return s.glass.topbar; }, function (v) { s.glass.topbar = bool(v, true); });
    swWire('gCard', function () { return s.glass.card; }, function (v) { s.glass.card = bool(v, true); });
    swWire('gBottomnav', function () { return s.glass.bottomnav; }, function (v) { s.glass.bottomnav = bool(v, true); });
    swWire('gModal', function () { return s.glass.modal; }, function (v) { s.glass.modal = bool(v, false); });
    swWire('gPage', function () { return s.glass.page; }, function (v) { s.glass.page = bool(v, false); });
    swWire('gSw', function () { return s.glass.sw; }, function (v) { s.glass.sw = bool(v, false); });
    selWire('gGrade', function () { return s.glass.grade; }, function (v) { s.glass.grade = pick(v, ['auto', 'full', 'light', 'off'], 'auto'); });
    rangeWire('gSat', function () { return s.glass.sat; }, function (v) { s.glass.sat = clamp(v, 0, 200, 100); });
    rangeWire('gHl', function () { return s.glass.hl; }, function (v) { s.glass.hl = clamp(v, 0, 100, 60); });
    rangeWire('gEdge', function () { return s.glass.edge; }, function (v) { s.glass.edge = clamp(v, 0, 100, 40); });
    rangeWire('gBright', function () { return s.glass.bright; }, function (v) { s.glass.bright = clamp(v, 0, 200, 100); });
    rangeWire('gAlpha', function () { return s.glass.alpha; }, function (v) { s.glass.alpha = clamp(v, 0, 100, 80); });
    rangeWire('gBlur', function () { return s.glass.blur; }, function (v) { s.glass.blur = clamp(v, 0, 100, 22); });
    rangeWire('gNoise', function () { return s.glass.noise; }, function (v) { s.glass.noise = clamp(v, 0, 100, 0); });
    swWire('gFollow', function () { return s.glass.follow; }, function (v) { s.glass.follow = bool(v, true); });
    /* 动效与反馈 */
    selWire('mPage', function () { return s.motion.page; }, function (v) { s.motion.page = pick(v, ['fade', 'slide', 'curl', 'none'], 'fade'); });
    rangeWire('mSpeed', function () { return s.motion.speed; }, function (v) { s.motion.speed = clamp(v, 50, 200, 100); });
    selWire('mCurve', function () { return s.motion.curve; }, function (v) { s.motion.curve = pick(v, ['ease-out', 'ease-in-out', 'spring', 'linear'], 'ease-out'); });
    swWire('mFollow', function () { return s.motion.follow; }, function (v) { s.motion.follow = bool(v, true); });
    selWire('mConn', function () { return s.motion.conn; }, function (v) { s.motion.conn = pick(v, ['pulse', 'dots', 'none'], 'pulse'); });
    rangeWire('mHaptic', function () { return s.motion.haptic; }, function (v) { s.motion.haptic = clamp(v, 0, 100, 60); });
    /* 收藏 / 分享 / 导入 / 复位 / 预览 */
    wireActions();
    scheduleApply();
  }

  /* ---------- 收藏 / 分享 / 导入 / 复位 / 预览 ---------- */

  function wireActions() {
    var p = function (id) { return document.getElementById(id); };
    if (p('p13Preview')) p('p13Preview').addEventListener('click', function () { preview(); });
    if (p('p13Fav')) p('p13Fav').addEventListener('click', function () { favorite(); });
    if (p('p13Share')) p('p13Share').addEventListener('click', function () { share(); });
    if (p('p13Import')) p('p13Import').addEventListener('click', function () { imp(); });
    if (p('p13Reset')) p('p13Reset').addEventListener('click', function () { resetMe(); });
  }

  var _previewOpen = false, _snapshot = null;
  // preview：把当前数据转换成屏幕能显示的元素。重新绘制不代表设置已经写入系统。
  function preview() {
    if (_previewOpen) return;
    _previewOpen = true;
    _snapshot = JSON.parse(JSON.stringify(_s));
    delete _snapshot.fav;
    var meta = document.getElementById('pref13Meta');
    if (meta) meta.dataset.preview = '1';
    renderMeta();
    if (toastFn) toastFn(t13('已预览外观层，可收藏或导入保存', 'previewing appearance layer'));
  }

  function favorite() {
    var name = t13('快照 ' + (_s.fav.length + 1), 'snapshot ' + (_s.fav.length + 1));
    var snap = JSON.parse(JSON.stringify(_s));
    delete snap.fav;
    _s.fav.push({ name: name, at: Date.now(), data: snap });
    commit();
    if (toastFn) toastFn(name + t13('已收藏', ' saved'));
  }

  function share() {
    var text = JSON.stringify(_s, null, 1);
    function done() { if (toastFn) toastFn(t13('已复制分享文本', 'share text copied')); }
    function fail() { if (toastFn) toastFn(t13('分享不可用', 'share unavailable')); }
    try {
      if (navigator.share) {
        navigator.share({ title: 'ADB 智能控制 · 外观', text: text }).then(done, fail);
        return;
      }
    } catch (e) {}
    try {
      if (navigator.clipboard && navigator.clipboard.writeText) {
        navigator.clipboard.writeText(text).then(done, fail);
        return;
      }
    } catch (e) {}
    fail();
  }

  function imp() {
    var raw = null;
    try {
      raw = window.prompt ? window.prompt(t13('粘贴外观层 JSON：', 'paste appearance layer JSON:')) : null;
    } catch (e) { raw = null; }
    if (!raw) return;
    try {
      var parsed = JSON.parse(raw);
      _s = mergeA13(parsed);
      apply(); save(); bind(); renderMeta();
      if (toastFn) toastFn(t13('已导入外观层', 'appearance layer imported'));
    } catch (e) {
      if (toastFn) toastFn(t13('导入失败：格式错误', 'import failed: invalid format'));
    }
  }

  // resetMe：结束当前工作或清理旧状态。检查操作针对的是页面、临时数据还是持久配置。
  function resetMe() {
    var ok = window.confirm ? window.confirm(t13('恢复外观层默认值？收藏也会一并清空。', 'Reset appearance layer to defaults? Favorites will be cleared.')) : true;
    if (!ok) return;
    _s = defaultState();
    apply(); save(); bind(); renderMeta();
    if (toastFn) toastFn(t13('已恢复默认', 'restored to defaults'));
  }

  // renderMeta：把当前数据转换成屏幕能显示的元素。重新绘制不代表设置已经写入系统。
  function renderMeta() {
    var meta = document.getElementById('pref13Meta');
    if (!meta) return;
    var parts = [];
    if (lowEnd) parts.push(t13('低端设备', 'low-end device'));
    if (reduceMotion) parts.push(t13('系统减少动画', 'system reduced motion'));
    if (!_s.ui.scrollPause) parts.push(t13('滚动暂停已关闭', 'scroll pause off'));
    if (!_s.ui.contain) parts.push(t13('包含已关闭', 'containment off'));
    meta.textContent =
      (parts.length ? parts.join(' · ') : t13('运行流畅', 'running smoothly'));
  }

  // renderCard：把当前数据转换成屏幕能显示的元素。重新绘制不代表设置已经写入系统。
  function renderCard() {
    if (!bodyEl) return;
    var old = document.getElementById('prefCard13');
    if (old && old.parentNode) old.parentNode.removeChild(old);
    var card = document.createElement('section');
    card.className = 'card pref-card ap13-card';
    card.id = 'prefCard13';
    card.setAttribute('aria-label', '外观与无障碍');
    card.innerHTML = buildHtml();
    card.querySelectorAll('.pref13-group').forEach(function(g){
      const d=document.createElement('details'),title=document.createElement('summary');
      const name=g.querySelector('.pref13-head .row-title');
      title.textContent=name?name.textContent:g.dataset.prefTitle;
      if(name)name.hidden=true;
      g.before(d);d.append(title,g);
    });
    var pane = document.getElementById('settingsAppearance') || document.getElementById('pageSettings');
    if (pane && pane.appendChild) pane.appendChild(card);
    // 动态外观卡片里的 select 必须与主页面使用同一套自定义弹层。
    try {
      if (typeof window.enhanceAllSelects === 'function') window.enhanceAllSelects();
    } catch (e) {}
  }

  /* ---------- 初始化 ---------- */

  // init：准备运行所需的状态或连接。重复初始化时要留意是否产生了重复监听。
  function init(ctx) {
    try {
      api = ctx && ctx.api || api;
      store = (ctx && ctx.store) || (typeof Store11 !== 'undefined' ? Store11 : null);
      if (!store) store = (typeof localStorage !== 'undefined' ? localStorage : null);
      toastFn = ctx && ctx.toast || function (m) { try { if (api && typeof api.toast === 'function') api.toast(m); } catch (e) {} };
      hapticFn = ctx && ctx.haptic || null;
      lowEnd = ctx && ctx.lowEnd ? ctx.lowEnd() : false;
      reduceMotion = ctx && ctx.reduceMotion ? ctx.reduceMotion() :
        !!(window.matchMedia && matchMedia('(prefers-reduced-motion: reduce)').matches);
      try { motionMq = matchMedia('(prefers-reduced-motion: reduce)'); } catch (e) { motionMq = null; }
      getAppearance = ctx && ctx.appearance || null;
      applyAppearanceFn = ctx && ctx.applyAppearance || null;
      saveAppearanceFn = ctx && ctx.saveAppearance || null;
      rootEl = (typeof document !== 'undefined' && document.documentElement) || null;
      bodyEl = (typeof document !== 'undefined' && document.body) || null;
      refreshLang();
      _s = load();
      installScrollManager();
      ensureVeil();
      bind();
      apply();
      renderMeta();
      syncA11yMeta();
    } catch (e) {
      /* 优雅降级：桥接或存储不可用时保留原页面，不抛错 */
    }
  }

  function ensureVeil() {
    if (!bodyEl || document.getElementById('pref13Veil')) return;
    var veil = document.createElement('div');
    veil.id = 'pref13Veil';
    veil.className = 'ap13-veil';
    veil.setAttribute('aria-hidden', 'true');
    bodyEl.appendChild(veil);
  }

  /* ---------- 暴露给 preferences.js 与测试 ---------- */

  // scheduleApplyPublic：处理场景或时间范围。注意星期、实际日期和跨午夜时段的区别。
  function scheduleApplyPublic() { scheduleApply(); }
  function changes25(i,reset) {
    if(!_s)return 0;
    var parts=[['theme'],['theme'],['wall'],['card','text'],['nav'],['glass'],['motion']][i];
    if(!parts)return 0;
    var keys=[];
    parts.forEach(function(part){
      Object.keys(DEFAULTS[part]).forEach(function(k){
        if(part==='theme' && /^lock/.test(k)!==(i===1))return;
        if(['card.radius','card.gap','text.scale','nav.size'].includes(part+'.'+k))return;
        if(_s[part][k]!==DEFAULTS[part][k])keys.push([part,k,_s[part][k]]);
      })
    });
    if(reset&&keys.length){
      keys.forEach(function(a){_s[a[0]][a[1]]=DEFAULTS[a[0]][a[1]]});
      if(!save()){keys.forEach(function(a){_s[a[0]][a[1]]=a[2]});return -1}
      bind();apply();renderMeta()
    }
    return keys.length
  }
  function statePublic() { return _s; }

  window.initPreferences13 = init;
  window.PREF13 = { DEFAULTS: DEFAULTS, load: load, save: save, apply: apply, scheduleApply: scheduleApplyPublic, state: statePublic, changes25:changes25 };
})();
