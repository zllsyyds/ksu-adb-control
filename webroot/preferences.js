// SPDX-FileCopyrightText: 2026 zllsyyds
/* 外观偏好。读取本地保存的设置，补上缺失的默认值，再把配置应用到控件。这里的本地值不等同于后台的 USB 策略。 */
/*
 * SPDX-License-Identifier: MIT
 * ADB 智能控制 · 体验与个性化增强模块
 *
 * 独立加载：由 index.html 在主脚本之后调用 window.initPreferences(api)。
 * 不依赖外部资源，不修改 index.html 里的旧设置，只在其上增加：
 *   - 设置搜索与跨页定位（通用 / 外观 / 功能行）
 *   - 首页卡片隐藏、快捷操作分组排序与显示
 *   - 振动反馈开关
 *   - 首次升级说明（按版本只自动显示一次）
 *   - 主题预览与撤销恢复
 *   - 流畅 / 均衡 / 精致 / 自定义体验方案
 *   - 动画速度与关闭动画
 *   - 低端设备、系统“减少动画”自动适配
 *
 * 本模块自己的偏好保存在独立 localStorage 键中，
 * 不写入 _appearance（现有 sanitizeAppearance 只接受白名单字段）。
 */
(function () {
  'use strict';

  var STORAGE_KEY = 'adb_control_preferences';
  var NOTES_KEY = 'adb_control_preferences_notes';
  var QUICK_IDS = ['adb', 'dev', 'watcher'];
  var QUICK_LABELS = { adb: 'USB 调试开关', dev: '开发者选项', watcher: '监听与刷新' };
  var PROFILE_ORDER = ['smooth', 'balanced', 'refined', 'custom'];
  var systemScale=1;
  var ANIM_ORDER = ['system','off', 'slow', 'normal', 'fast'];
  var ANIM_BASE = { '12': 0.12, '16': 0.16, '18': 0.18, '20': 0.20, '22': 0.22, '25': 0.25, '32': 0.32 };
  var PROFILE_INFO = {
    smooth: { name: '流畅', desc: '关闭模糊、液态玻璃和切页动画，适合低端设备或追求响应速度。' },
    balanced: { name: '均衡', desc: '保留模糊与平滑切页，关闭液态玻璃，适合多数设备。' },
    refined: { name: '精致', desc: '启用液态玻璃、底栏玻璃渲染与平滑切页，视觉效果更丰富。' },
    custom: { name: '自定义', desc: '保留当前外观设置，可按上方原有外观选项自由调整。' }
  };
  var PROFILE_APPEARANCE = {
    smooth: { performanceMode: true, blur: false, liquidGlass: false, navRender: 'standard', smoothPage: false, animation: 'off' },
    balanced: { performanceMode: false, blur: true, liquidGlass: false, navRender: 'standard', smoothPage: true, animation: 'normal' },
    refined: { performanceMode: false, blur: true, liquidGlass: true, navRender: 'glass', smoothPage: true, animation: 'normal' }
  };
  var ANIM_LABELS = { system:'跟随系统',off: '关闭', slow: '慢 0.75×', normal: '标准 1×', fast: '快 1.25×' };
  var THEME_PRESETS = [
    {
      id: 'system', name: '系统默认', desc: '跟随系统明暗，使用系统动态取色',
      fields: { mode: 'auto', monet: true, accent: 'default', paletteStyle: 'TonalSpot', colorSpec: 'SPEC_2025', uiStyle: 'default' },
      swatch: { bg: '#f5f7fb', card: '#ffffff', accent: '#2f6fed' }
    },
    {
      id: 'sakura', name: '樱花浅色', desc: '浅色界面配樱花强调色，柔和圆润',
      fields: { mode: 'light', monet: true, accent: 'sakura', paletteStyle: 'Vibrant', colorSpec: 'SPEC_2025', uiStyle: 'material' },
      swatch: { bg: '#fff4f7', card: '#ffffff', accent: '#ff7f95' }
    },
    {
      id: 'deepsea', name: '深海暗色', desc: '深色界面配蓝色强调色，沉稳耐看',
      fields: { mode: 'dark', monet: true, accent: 'blue', paletteStyle: 'TonalSpot', colorSpec: 'SPEC_2021', uiStyle: 'material' },
      swatch: { bg: '#0f1420', card: '#1b2230', accent: '#4d8dff' }
    },
    {
      id: 'amoled', name: '纯黑极简', desc: '纯黑背景配蓝色强调色，省电且对比鲜明',
      fields: { mode: 'amoled', monet: true, accent: 'blue', paletteStyle: 'TonalSpot', colorSpec: 'SPEC_2025', uiStyle: 'default' },
      swatch: { bg: '#000000', card: '#0d0e10', accent: '#4d8dff' }
    }
  ];
  var SEARCH_SUGGESTIONS = ['振动', '主题', '动画', '首页', '深色', '快捷操作', '搜索', '备份', '更新', '语言', '壁纸', '应用保护'];

  var api = null;
  var _state = null;
  var _inited = false;
  var _lowEnd = false;
  var _reduceMotion = false;
  var _motionMql = null;
  var _existingAppState = false;
  var _undo = null;
  var _undoTimer = 0;
  var _preview = null;
  var _previewOpen = false;
  var _searchOpen = false;
  var _searchResults = [];
  var _searchIndex = -1;
  var _searchReturnFocus = null;
  var _notesOpen = false;

  var _hitTimer = 0;
  var _quickEls = {};
  var _quickSection = null;
  var _suppressProfileSync = false;
  var _prefItems = {};

  /* ---------- 基础工具 ---------- */

  function byId(id) { return document.getElementById(id); }

  function has(obj, key) {
    return obj != null && Object.prototype.hasOwnProperty.call(obj, key);
  }

  function esc(s) {
    return String(s == null ? '' : s).replace(/[&<>"']/g, function (c) {
      return { '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' }[c];
    });
  }

  function toBool(value, fallback) {
    return typeof value === 'boolean' ? value : fallback;
  }

  function toast(msg) {
    try {
      if (api && typeof api.toast === 'function') api.toast(msg);
    } catch (e) {}
  }

  function getAppearance() {
    try {
      return api && typeof api.getAppearance === 'function' ? api.getAppearance() : null;
    } catch (e) { return null; }
  }

  // saveAppearance：把新值交给保存流程。写入有可能失败，调用位置还需要判断结果。
  function saveAppearance() {
    try {
      if (api && typeof api.saveAppearance === 'function') return api.saveAppearance();
    } catch (e) {}
    return false;
  }

  function applyAppearance() {
    try {
      if (api && typeof api.applyAppearance === 'function') api.applyAppearance();
    } catch (e) {}
  }

  function showPage(name) {
    try {
      if (api && typeof api.showPage === 'function') api.showPage(name);
    } catch (e) {}
  }

  function showSettingsTab(name) {
    try {
      if (api && typeof api.showSettingsTab === 'function') api.showSettingsTab(name);
    } catch (e) {}
  }

  function currentVersion() {
    return String(api && api.version ? api.version : 'current');
  }

  function cloneAppearance() {
    var a = getAppearance();
    if (!a || typeof a !== 'object') return null;
    var out = {};
    for (var k in a) if (has(a, k)) out[k] = a[k];
    return out;
  }

  // restoreAppearance：从保存的状态尝试恢复。注意区分恢复文件与让系统重新读取文件。
  function restoreAppearance(snapshot) {
    var live = getAppearance();
    if (!live || !snapshot) return;
    var k;
    for (k in live) {
      if (has(live, k) && !has(snapshot, k)) {
        try { delete live[k]; } catch (e) { live[k] = undefined; }
      }
    }
    for (k in snapshot) if (has(snapshot, k)) live[k] = snapshot[k];
  }

  function normalizeOrder(raw) {
    var out = [];
    var i, id;
    if (Object.prototype.toString.call(raw) === '[object Array]') {
      for (i = 0; i < raw.length; i++) {
        id = raw[i];
        if (QUICK_IDS.indexOf(id) >= 0 && out.indexOf(id) < 0) out.push(id);
      }
    }
    for (i = 0; i < QUICK_IDS.length; i++) {
      if (out.indexOf(QUICK_IDS[i]) < 0) out.push(QUICK_IDS[i]);
    }
    return out;
  }

  function defaultState() {
    return {
      v: 1,
      haptics: true,
      autoAdapt: true,
      animation: 'normal',
      profile: 'balanced',
      home: {
        showStatus: true,
        showQuick: true,
        showFoot: true,
        quick: {
          order: QUICK_IDS.slice(),
          visible: { adb: true, dev: true, watcher: true }
        }
      },
      a13: null          // 外观扩展层（preferences13.js 白名单合并）
    };
  }

  function normalizeState(raw) {
    var s = defaultState();
    if (!raw || typeof raw !== 'object') return s;
    s.haptics = toBool(raw.haptics, s.haptics);
    s.autoAdapt = toBool(raw.autoAdapt, s.autoAdapt);
    if (ANIM_ORDER.indexOf(raw.animation) >= 0) s.animation = raw.animation;
    if (PROFILE_ORDER.indexOf(raw.profile) >= 0) s.profile = raw.profile;
    var h = raw.home && typeof raw.home === 'object' ? raw.home : null;
    if (h) {
      s.home.showStatus = toBool(h.showStatus, true);
      s.home.showQuick = toBool(h.showQuick, true);
      s.home.showFoot = toBool(h.showFoot, true);
      var q = h.quick && typeof h.quick === 'object' ? h.quick : null;
      if (q) {
        s.home.quick.order = normalizeOrder(q.order);
        var v = q.visible && typeof q.visible === 'object' ? q.visible : null;
        if (v) {
          for (var i = 0; i < QUICK_IDS.length; i++) {
            var id = QUICK_IDS[i];
            if (typeof v[id] === 'boolean') s.home.quick.visible[id] = v[id];
          }
        }
      }
    }
    if (raw.a13 && typeof raw.a13 === 'object') s.a13 = raw.a13;
    return s;
  }

  // loadState：从已有来源取得数据。空值可能意味着尚未配置，也可能是来源暂时不可用。
  function loadState() {
    var raw = null;
    try { raw = Store11.getItem(STORAGE_KEY); } catch (e) { raw = null; }
    if (!raw) return { state: defaultState(), fresh: true };
    var s;
    try { s = normalizeState(JSON.parse(raw)); } catch (e) { s = defaultState(); }
    return { state: s, fresh: false };
  }

  // saveState：把新值交给保存流程。写入有可能失败，调用位置还需要判断结果。
  function saveState() {
    try {
      Store11.setItem(STORAGE_KEY, JSON.stringify(_state));
      return true;
    } catch (e) { return false; }
  }

  // hasStoredAppearance：把新值交给保存流程。写入有可能失败，调用位置还需要判断结果。
  function hasStoredAppearance() {
    try { return !!Store11.getItem('adb_control_appearance'); } catch (e) { return false; }
  }

  function hasExistingAppState() {
    try {
      return !!(Store11.getItem('adb_control_appearance') ||
        Store11.getItem('adb_control_language') ||
        Store11.getItem('adb_control_theme') ||
        Store11.getItem('adb_control_update_channel'));
    } catch (e) { return false; }
  }

  /* ---------- 设备与动效检测 ---------- */

  function detectLowEnd() {
    var cores = 0;
    var mem = 0;
    var ua = '';
    try { cores = Number(navigator.hardwareConcurrency) || 0; } catch (e) {}
    try { mem = Number(navigator.deviceMemory) || 0; } catch (e) {}
    try { ua = String(navigator.userAgent || ''); } catch (e) {}
    if (mem > 0) return mem <= 3;
    // 部分旧 WebView 不暴露 deviceMemory；此时只对 Android 的低核心设备降级，
    // 避免把桌面浏览器（例如 4 核测试机）误判成低端手机。
    if (/Android/i.test(ua) && cores > 0) return cores <= 4;
    return false;
  }

  // initMotionListener：准备运行所需的状态或连接。重复初始化时要留意是否产生了重复监听。
  function initMotionListener() {
    try {
      if (window.matchMedia) _motionMql = window.matchMedia('(prefers-reduced-motion: reduce)');
    } catch (e) { _motionMql = null; }
    _reduceMotion = !!(_motionMql && _motionMql.matches);
    if (!_motionMql) return;
    var onChange = function (e) {
      _reduceMotion = !!(e && e.matches);
      applyPreferences();
      renderPrefs();
    };
    try {
      if (_motionMql.addEventListener) _motionMql.addEventListener('change', onChange);
      else if (_motionMql.addListener) _motionMql.addListener(onChange);
    } catch (e) {}
  }

  function perfOn() {
    var a = getAppearance();
    return !!(a && a.performanceMode === true);
  }

  function animationReasons() {
    var reasons = [];
    if (_reduceMotion) reasons.push('系统已开启“减少动画”');
    if (_lowEnd && _state.autoAdapt) reasons.push('低端设备自动适配');
    if (perfOn()) reasons.push('性能模式已开启');
    return reasons;
  }

  function effectiveAnimation() {
    if (!_state) return 'off';
    if (_state.animation === 'off'||(_state.animation==='system'&&systemScale===0)) return 'off';
    if (animationReasons().length) return 'off';
    return _state.animation;
  }

  function animationHintText() {
    var reasons = animationReasons();
    if (_state.animation === 'off') {
      return '已关闭界面动画' + (reasons.length ? '（' + reasons.join('、') + '）' : '') + '。';
    }
    if (reasons.length) {
      var eff = effectiveAnimation();
      if (eff === 'off') {
        return '当前生效：关闭（' + reasons.join('、') + '）；你的选择仍为“' + ANIM_LABELS[_state.animation] + '”。';
      }
    }
    return '当前生效：' + ANIM_LABELS[_state.animation] + '。';
  }

  function setAnimVars(factor) {
    var root = document.documentElement;
    for (var k in ANIM_BASE) {
      if (has(ANIM_BASE, k)) {
        root.style.setProperty('--pref-anim-d-' + k, (ANIM_BASE[k] * factor).toFixed(3) + 's');
      }
    }
  }

  // clearAnimVars：结束当前工作或清理旧状态。检查操作针对的是页面、临时数据还是持久配置。
  function clearAnimVars() {
    var root = document.documentElement;
    for (var k in ANIM_BASE) {
      if (has(ANIM_BASE, k)) root.style.removeProperty('--pref-anim-d-' + k);
    }
  }

  function applyPreferences() {
    if (!_state) return;
    var root = document.documentElement;
    var eff = effectiveAnimation();
    var tuned = eff==='system'||eff === 'slow' || eff === 'fast';
    root.classList.toggle('pref-anim-off', eff === 'off');
    root.classList.toggle('pref-anim-tuned', tuned);
    if (tuned) setAnimVars(eff==='system'?systemScale:eff === 'slow' ? 1.3333 : 0.8);
    else clearAnimVars();
    root.classList.toggle('pref-low-end', !!_lowEnd);
    root.classList.toggle('pref-auto-adapt', !!(_lowEnd && _state.autoAdapt));
    root.classList.toggle('pref-reduce-motion', !!_reduceMotion);
    root.classList.toggle('pref-haptics-on', !!_state.haptics);
  }

  function currentProfileMatch() {
    var a = getAppearance();
    if (!a) return 'custom';
    var anim = _state ? _state.animation : 'normal';
    if (a.performanceMode === true && a.blur === false && a.liquidGlass === false &&
        a.navRender === 'standard' && a.smoothPage === false && anim === 'off') {
      return 'smooth';
    }
    if (a.performanceMode === false && a.blur === true && a.liquidGlass === false &&
        a.navRender === 'standard' && a.smoothPage === true && anim === 'normal') {
      return 'balanced';
    }
    if (a.performanceMode === false && a.blur === true && a.liquidGlass === true &&
        a.navRender === 'glass' && a.smoothPage === true && anim === 'normal') {
      return 'refined';
    }
    return 'custom';
  }

  /* ---------- 撤销 ---------- */

  function rememberUndo(label) {
    _undo = {
      appearance: cloneAppearance(),
      animation: _state ? _state.animation : null,
      profile: _state ? _state.profile : null,
      label: label,
      at: Date.now()
    };
    showUndoBar();
    renderPrefs();
  }

  function showUndoBar() {
    if (!_undo) return;
    var bar = byId('prefUndoBar');
    var txt = byId('prefUndoText');
    if (!bar) return;
    if (txt) txt.textContent = '已应用：' + _undo.label;
    bar.hidden = false;
    clearTimeout(_undoTimer);
    _undoTimer = setTimeout(function () { hideUndoBar(); }, 9000);
  }

  function hideUndoBar() {
    clearTimeout(_undoTimer);
    _undoTimer = 0;
    var bar = byId('prefUndoBar');
    if (bar) bar.hidden = true;
  }

  function performUndo() {
    if (!_undo) {
      toast('没有可撤销的更改');
      return;
    }
    var u = _undo;
    _undo = null;
    hideUndoBar();
    if (u.appearance) restoreAppearance(u.appearance);
    if (u.animation != null) _state.animation = u.animation;
    if (u.profile != null) _state.profile = u.profile;
    if (_state.profile !== 'custom') _state.profile = currentProfileMatch();
    _suppressProfileSync = true;
    var ok = saveAppearance();
    applyAppearance();
    saveState();
    _suppressProfileSync = false;
    applyPreferences();
    applyHomeLayout();
    renderPrefs();
    if (ok === false) toast('外观保存失败，已尝试恢复显示');
    else toast('已撤销：' + u.label);
  }

  /* ---------- 体验方案与动画 ---------- */

  function applyProfile(name, opts) {
    if (!_state) return;
    opts = opts || {};
    if (name === 'custom') {
      _state.profile = 'custom';
      saveState();
      renderPrefs();
      if (!opts.silent) toast('已切换为自定义方案');
      return;
    }
    var conf = PROFILE_APPEARANCE[name];
    if (!conf) return;
    var live = getAppearance();
    if (!live) return;
    if (!opts.initial && _state.profile === name && currentProfileMatch() === name) {
      toast('当前已是' + PROFILE_INFO[name].name + '方案');
      return;
    }
    if (!opts.initial) rememberUndo('体验方案：' + PROFILE_INFO[name].name);
    _suppressProfileSync = true;
    live.performanceMode = conf.performanceMode;
    live.blur = conf.blur;
    live.liquidGlass = conf.liquidGlass;
    live.navRender = conf.navRender;
    live.smoothPage = conf.smoothPage;
    _state.animation = conf.animation;
    _state.profile = name;
    var ok = saveAppearance();
    applyAppearance();
    saveState();
    _suppressProfileSync = false;
    applyPreferences();
    renderPrefs();
    if (ok === false) {
      if (!opts.silent) toast('外观保存失败，请检查存储空间');
    }
    else if (!opts.silent) toast('已应用' + PROFILE_INFO[name].name + '方案');
  }

  // readSystemScale：从已有来源取得数据。空值可能意味着尚未配置，也可能是来源暂时不可用。
  async function readSystemScale(){
    if(!_state||_state.animation!=='system'||!api.readScale||document.hidden)return;
    try{systemScale=await api.readScale();applyPreferences();renderPrefs()}catch(_){}
  }
  function setAnimation(value) {
    if (ANIM_ORDER.indexOf(value) < 0) return;
    if (_state.animation === value) {
      renderPrefs();
      return;
    }
    _state.animation = value;
    if(value==='system')readSystemScale();
    _state.profile = currentProfileMatch();
    saveState();
    applyPreferences();
    renderPrefs();
    var eff = effectiveAnimation();
    if (eff === 'off' && value !== 'off') {
      var reasons = animationReasons();
      toast('动画速度：' + ANIM_LABELS[value] + (reasons.length ? '（' + reasons.join('、') + '生效中，动画仍关闭）' : ''));
    } else {
      toast('动画速度：' + ANIM_LABELS[value]);
    }
  }

  function setAutoAdapt(value) {
    _state.autoAdapt = !!value;
    saveState();
    applyPreferences();
    renderPrefs();
    toast(_state.autoAdapt ? '已开启自动适配' : '已关闭自动适配');
  }

  function setHaptics(value) {
    _state.haptics = !!value;
    saveState();
    applyPreferences();
    renderPrefs();
    if (_state.haptics) haptic(8);
    toast(_state.haptics ? '已开启振动反馈' : '已关闭振动反馈');
  }

  function setHomeFlag(key, value, label) {
    _state.home[key] = !!value;
    saveState();
    applyHomeLayout();
    renderPrefs();
    toast((value ? '已显示' : '已隐藏') + label);
  }

  // resetPrefs：结束当前工作或清理旧状态。检查操作针对的是页面、临时数据还是持久配置。
  function resetPrefs() {
    if (window.confirm && !window.confirm('恢复体验设置的默认值？不会修改原有外观、壁纸和功能配置。')) return;
    _state = defaultState();
    _state.profile = currentProfileMatch();
    saveState();
    applyPreferences();
    applyHomeLayout();
    renderPrefs();
    toast('已恢复体验设置');
  }

  /* ---------- 首页布局 ---------- */

  // setupQuickGroups：准备运行所需的状态或连接。重复初始化时要留意是否产生了重复监听。
  function setupQuickGroups() {
    _quickEls = {};
    _quickSection = null;
    var adbBtn = document.querySelector('#pageHome .quick-adb [data-action="adb-on"]');
    var adb = adbBtn && adbBtn.closest ? adbBtn.closest('.quick-adb') : document.querySelector('#pageHome .quick-adb');
    if (!adb) return;
    _quickSection = adb.closest ? adb.closest('section') : adb.parentNode;
    _quickEls.adb = adb;
    if (!_quickSection) return;
    var devBtn = _quickSection.querySelector('[data-action="dev-on"]');
    if (devBtn && devBtn.closest) _quickEls.dev = devBtn.closest('.quick-row');
    var watchBtn = _quickSection.querySelector('[data-action="restart-watcher"]');
    if (watchBtn && watchBtn.closest) _quickEls.watcher = watchBtn.closest('.quick-row');
    // 语言切换后按钮文字会变，用 data-action 找不到时再退回文字识别。
    var rows = _quickSection.querySelectorAll('.quick-row');
    Array.prototype.forEach.call(rows, function (row) {
      var label = row.querySelector('.quick-label');
      var text = label ? (label.textContent || '') : '';
      if (!_quickEls.dev && text.indexOf('开发者') >= 0) _quickEls.dev = row;
      if (!_quickEls.watcher && (text.indexOf('监听') >= 0 || text.indexOf('刷新') >= 0)) _quickEls.watcher = row;
    });
  }

  function applyHomeLayout() {
    if (!_state) return;
    var home = byId('pageHome');
    if (!home) return;
    var status = home.querySelector('.status-card');
    if (status) status.classList.toggle('pref-hidden', !_state.home.showStatus);
    var foot = home.querySelector('.foot');
    if (foot) foot.classList.toggle('pref-hidden', !_state.home.showFoot);
    var order = _state.home.quick.order;
    var visible = _state.home.quick.visible;
    var anyGroup = false;
    var i, id, el;
    for (i = 0; i < order.length; i++) {
      if (visible[order[i]] !== false) anyGroup = true;
    }
    if (_quickSection) {
      var ref = _quickSection.querySelector('h2');
      if (ref) {
        for (i = 0; i < order.length; i++) {
          id = order[i];
          el = _quickEls[id];
          if (el && el.parentNode === _quickSection) {
            _quickSection.insertBefore(el, ref.nextSibling);
            ref = el;
          }
        }
      }
    }
    for (id in _quickEls) {
      if (has(_quickEls, id)) {
        el = _quickEls[id];
        if (el && el.classList) el.classList.toggle('pref-hidden', visible[id] === false);
      }
    }
    var quickVisible = !!_quickSection && _state.home.showQuick && anyGroup;
    if (_quickSection) _quickSection.classList.toggle('pref-hidden', !quickVisible);
    var empty = byId('prefHomeEmpty');
    if (empty) {
      var showEmpty = !_state.home.showStatus && !_state.home.showFoot && !quickVisible;
      empty.classList.toggle('pref-hidden', !showEmpty);
    }
  }

  function buildQuickOrder() {
    var box = byId('prefQuickOrder');
    if (!box) return;
    box.innerHTML = '';
    _prefItems = {};
    for (var i = 0; i < QUICK_IDS.length; i++) {
      var id = QUICK_IDS[i];
      var item = document.createElement('div');
      item.className = 'pref-order-item';
      item.setAttribute('data-quick-id', id);
      var label = document.createElement('label');
      label.className = 'pref-order-check';
      var cb = document.createElement('input');
      cb.type = 'checkbox';
      cb.setAttribute('data-quick-visible', id);
      cb.setAttribute('aria-label', '显示' + QUICK_LABELS[id]);
      var txt = document.createElement('span');
      txt.textContent = QUICK_LABELS[id];
      label.appendChild(cb);
      label.appendChild(txt);
      var actions = document.createElement('div');
      actions.className = 'pref-order-actions';
      var up = document.createElement('button');
      up.type = 'button';
      up.className = 'pref-reorder-btn';
      up.setAttribute('data-quick-up', id);
      up.setAttribute('aria-label', '上移' + QUICK_LABELS[id]);
      up.textContent = '↑';
      var down = document.createElement('button');
      down.type = 'button';
      down.className = 'pref-reorder-btn';
      down.setAttribute('data-quick-down', id);
      down.setAttribute('aria-label', '下移' + QUICK_LABELS[id]);
      down.textContent = '↓';
      actions.appendChild(up);
      actions.appendChild(down);
      item.appendChild(label);
      item.appendChild(actions);
      _prefItems[id] = item;
      box.appendChild(item);
    }
    box.addEventListener('change', function (e) {
      var t = e.target;
      if (!t || !t.getAttribute) return;
      var id = t.getAttribute('data-quick-visible');
      if (!id || !has(QUICK_LABELS, id)) return;
      _state.home.quick.visible[id] = !!t.checked;
      saveState();
      applyHomeLayout();
      renderPrefs();
      toast(t.checked ? '已显示' + QUICK_LABELS[id] : '已隐藏' + QUICK_LABELS[id]);
    });
    box.addEventListener('click', function (e) {
      var t = e.target;
      if (!t || !t.closest) return;
      var btn = t.closest('.pref-reorder-btn');
      if (!btn || btn.disabled) return;
      var upId = btn.getAttribute('data-quick-up');
      var downId = btn.getAttribute('data-quick-down');
      if (upId) moveQuick(upId, -1, 'data-quick-up');
      else if (downId) moveQuick(downId, 1, 'data-quick-down');
    });
  }

  function moveQuick(id, delta, focusAttr) {
    var order = _state.home.quick.order;
    var idx = order.indexOf(id);
    var next = idx + delta;
    if (idx < 0 || next < 0 || next >= order.length) return;
    var tmp = order[idx];
    order[idx] = order[next];
    order[next] = tmp;
    saveState();
    applyHomeLayout();
    renderPrefs();
    var box = byId('prefQuickOrder');
    if (box && focusAttr) {
      var btn = box.querySelector('[' + focusAttr + '="' + id + '"]');
      if (btn && btn.focus) {
        try { btn.focus(); } catch (e) {}
      }
    }
  }

  // renderQuickOrder：把当前数据转换成屏幕能显示的元素。重新绘制不代表设置已经写入系统。
  function renderQuickOrder() {
    var box = byId('prefQuickOrder');
    if (!box) return;
    var order = _state.home.quick.order;
    for (var i = 0; i < order.length; i++) {
      var id = order[i];
      var item = _prefItems[id];
      if (!item) continue;
      box.appendChild(item);
      var cb = item.querySelector('input[data-quick-visible]');
      if (cb) cb.checked = _state.home.quick.visible[id] !== false;
      var up = item.querySelector('[data-quick-up]');
      var down = item.querySelector('[data-quick-down]');
      if (up) up.disabled = i === 0;
      if (down) down.disabled = i === order.length - 1;
    }
  }

  /* ---------- 界面构建 ---------- */

  function prefCardHtml() {
    return '' +
      '<h2>体验与个性化</h2>' +
      '<div class="row pref-row">' +
        '<div><div class="row-title">设置搜索</div><div class="row-desc">搜索通用、外观与功能页中的选项，点结果直接定位到对应行</div></div>' +
        '<button class="mini-btn" id="prefCardSearchBtn" type="button">搜索</button>' +
      '</div>' +
      '<div class="row pref-row">' +
        '<div><div class="row-title">主题预览</div><div class="row-desc">先预览浅色、深色等主题，再决定应用；应用后可以撤销恢复</div></div>' +
        '<button class="mini-btn" id="prefCardThemeBtn" type="button">预览</button>' +
      '</div>' +
      '<div class="row pref-row">' +
        '<div><div class="row-title">撤销上次外观更改</div><div class="row-desc" id="prefUndoDesc">暂无可撤销的更改</div></div>' +
        '<button class="mini-btn" id="prefUndoBtn" type="button" disabled>撤销</button>' +
      '</div>' +
      '<div class="pref-block" data-pref-search="1" data-pref-title="体验方案" data-pref-desc="流畅 均衡 精致 自定义 模糊 液态玻璃 切页动画 性能模式">' +
        '<div class="pref-block-head"><div class="row-title">体验方案</div><div class="row-desc">一次调整现有外观中的模糊、液态玻璃与动画效果，不修改主题配色</div></div>' +
        '<div class="pref-seg" id="prefProfileSeg" role="radiogroup" aria-label="体验方案">' +
          '<button class="pref-seg-btn" type="button" role="radio" data-profile="smooth">流畅</button>' +
          '<button class="pref-seg-btn" type="button" role="radio" data-profile="balanced">均衡</button>' +
          '<button class="pref-seg-btn" type="button" role="radio" data-profile="refined">精致</button>' +
          '<button class="pref-seg-btn" type="button" role="radio" data-profile="custom">自定义</button>' +
        '</div>' +
        '<div class="pref-hint" id="prefProfileHint"></div>' +
      '</div>' +
      '<div class="pref-block" data-pref-search="1" data-pref-title="动画速度" data-pref-desc="关闭 慢 标准 快 过渡 切页 减少动画 低端设备 性能模式">' +
        '<div class="pref-block-head"><div class="row-title">动画速度</div><div class="row-desc">调整界面过渡与切页动画的快慢；可随时关闭动画</div></div>' +
        '<div class="pref-seg" id="prefAnimSeg" role="radiogroup" aria-label="动画速度">' +
          '<button class="pref-seg-btn" type="button" role="radio" data-anim="system">系统</button>' +
          '<button class="pref-seg-btn" type="button" role="radio" data-anim="off">关闭</button>' +
          '<button class="pref-seg-btn" type="button" role="radio" data-anim="slow">慢 0.75×</button>' +
          '<button class="pref-seg-btn" type="button" role="radio" data-anim="normal">标准 1×</button>' +
          '<button class="pref-seg-btn" type="button" role="radio" data-anim="fast">快 1.25×</button>' +
        '</div>' +
        '<div class="pref-hint" id="prefAnimHint"></div>' +
      '</div>' +
      '<div class="row pref-row">' +
        '<div><div class="row-title">自动适配</div><div class="row-desc" id="prefAdaptDesc">低端设备自动采用流畅方案并降低动画；系统开启“减少动画”时始终关闭动画</div></div>' +
        '<label class="switch"><input type="checkbox" id="prefAdaptToggle" aria-label="自动适配低端设备与系统减少动画"><span></span></label>' +
      '</div>' +
      '<div class="row pref-row">' +
        '<div><div class="row-title">振动反馈</div><div class="row-desc">点击按钮、切换开关和拖动底栏时提供轻微振动；关闭后停止振动</div></div>' +
        '<label class="switch"><input type="checkbox" id="prefHapticsToggle" aria-label="振动反馈"><span></span></label>' +
      '</div>' +
      '<div class="pref-subhead">首页布局</div>' +
      '<div class="row pref-row">' +
        '<div><div class="row-title">状态卡片</div><div class="row-desc">在首页显示数据线、USB 调试与监听状态</div></div>' +
        '<label class="switch"><input type="checkbox" id="prefHomeStatus" aria-label="显示状态卡片"><span></span></label>' +
      '</div>' +
      '<div class="row pref-row">' +
        '<div><div class="row-title">快捷操作</div><div class="row-desc">在首页显示 USB 调试、开发者选项与监听快捷操作</div></div>' +
        '<label class="switch"><input type="checkbox" id="prefHomeQuick" aria-label="显示快捷操作"><span></span></label>' +
      '</div>' +
      '<div class="row pref-row">' +
        '<div><div class="row-title">页脚说明</div><div class="row-desc">在首页底部显示版本与连接提示</div></div>' +
        '<label class="switch"><input type="checkbox" id="prefHomeFoot" aria-label="显示页脚说明"><span></span></label>' +
      '</div>' +
      '<div class="pref-block" data-pref-search="1" data-pref-title="快捷操作顺序" data-pref-desc="首页 快捷操作 顺序 隐藏 USB 调试 开发者选项 监听与刷新">' +
        '<div class="pref-block-head"><div class="row-title">快捷操作顺序</div><div class="row-desc">上移或下移调整分组顺序，取消勾选可单独隐藏分组</div></div>' +
        '<div class="pref-order-list" id="prefQuickOrder"></div>' +
        '<div class="pref-hint" id="prefQuickHint"></div>' +
      '</div>' +
      '<div class="row pref-row">' +
        '<div><div class="row-title">更新说明</div><div class="row-desc" id="prefNotesDesc">查看本次更新的新功能与升级说明</div></div>' +
        '<button class="mini-btn" id="prefNotesBtn" type="button">查看</button>' +
      '</div>' +
      '<div class="row pref-row">' +
        '<div><div class="row-title">恢复体验设置</div><div class="row-desc">只重置本卡片的偏好，不影响原有外观、壁纸与功能配置</div></div>' +
        '<button class="mini-btn" id="prefResetBtn" type="button">重置</button>' +
      '</div>' +
      '<p class="pref-foot" id="prefDeviceStatus"></p>';
  }

  function buildTopbarButton() {
    if (byId('prefSearchTopBtn')) return;
    var topbar = document.querySelector('.topbar');
    if (!topbar) return;
    var btn = document.createElement('button');
    btn.type = 'button';
    btn.id = 'prefSearchTopBtn';
    btn.className = 'pref-search-trigger';
    btn.setAttribute('aria-label', '搜索设置');
    btn.title = '搜索设置';
    btn.innerHTML = '<svg aria-hidden="true" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.85" stroke-linecap="round" stroke-linejoin="round"><path d="M17.6 10.4a7.2 7.2 0 1 1-14.4 0 7.2 7.2 0 1 1 14.4 0Zm-2 5.2 5 5M7.2 10.4q0-2.2 2.2-3"/></svg>';
    var master = byId('stMaster');
    if (master && master.parentNode === topbar) topbar.insertBefore(btn, master);
    else topbar.appendChild(btn);
    btn.addEventListener('click', function () { openSearch(btn); });
  }

  function buildPrefCard() {
    if (byId('prefCard')) return;
    var pane = byId('settingsAppearance') || byId('pageSettings');
    if (!pane) return;
    var card = document.createElement('section');
    card.className = 'card pref-card';
    card.id = 'prefCard';
    card.setAttribute('aria-label', '体验与个性化');
    card.innerHTML = prefCardHtml();
    pane.appendChild(card);
  }

  function searchOverlayHtml() {
    return '' +
      '<div id="prefSearchOverlay" class="pref-search" hidden>' +
        '<div class="pref-search-backdrop" id="prefSearchBackdrop"></div>' +
        '<div class="pref-search-panel" role="dialog" aria-modal="true" aria-label="设置搜索">' +
          '<div class="pref-search-head">' +
            '<div class="pref-search-input-wrap">' +
              '<svg aria-hidden="true" viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.85" stroke-linecap="round" stroke-linejoin="round"><path d="M17.6 10.4a7.2 7.2 0 1 1-14.4 0 7.2 7.2 0 1 1 14.4 0Zm-2 5.2 5 5M7.2 10.4q0-2.2 2.2-3"/></svg>' +
              '<input id="prefSearchInput" type="search" placeholder="搜索设置与功能…" aria-label="搜索设置与功能" autocomplete="off" spellcheck="false">' +
            '</div>' +
            '<button class="pref-icon-btn" id="prefSearchClose" type="button" aria-label="关闭搜索">×</button>' +
          '</div>' +
          '<div class="pref-search-meta" id="prefSearchMeta">输入关键词搜索通用、外观和功能页</div>' +
          '<div class="pref-search-results" id="prefSearchResults" role="listbox" aria-label="搜索结果"></div>' +
        '</div>' +
      '</div>';
  }

  function themeSheetHtml() {
    return '' +
      '<div id="prefThemeSheet" class="pref-sheet" hidden>' +
        '<div class="pref-sheet-backdrop" id="prefThemeBackdrop"></div>' +
        '<div class="pref-sheet-panel" role="dialog" aria-modal="true" aria-labelledby="prefThemeTitle">' +
          '<div class="pref-sheet-head">' +
            '<div><div class="pref-sheet-title" id="prefThemeTitle">主题预览</div><div class="pref-sheet-desc">点选主题即可在页面上实时预览，尚未保存</div></div>' +
            '<button class="pref-icon-btn" id="prefThemeClose" type="button" aria-label="取消主题预览">×</button>' +
          '</div>' +
          '<div class="pref-theme-grid" id="prefThemeGrid" role="radiogroup" aria-label="主题"></div>' +
          '<div class="pref-sheet-note" id="prefThemeNote"></div>' +
          '<div class="pref-sheet-error" id="prefThemeError" hidden></div>' +
          '<div class="pref-sheet-actions">' +
            '<button class="btn" id="prefThemeCancel" type="button">取消预览</button>' +
            '<button class="btn primary" id="prefThemeApply" type="button" disabled>应用主题</button>' +
          '</div>' +
        '</div>' +
      '</div>';
  }

  function notesModalHtml() {
    return '' +
      '<div id="prefNotesModal" class="pref-modal" hidden>' +
        '<div class="pref-modal-backdrop" id="prefNotesBackdrop"></div>' +
        '<div class="pref-modal-panel" role="dialog" aria-modal="true" aria-labelledby="prefNotesTitle">' +
          '<div class="pref-modal-head">' +
            '<div><div class="pref-modal-title" id="prefNotesTitle">升级说明</div><div class="pref-modal-ver" id="prefNotesVer"></div></div>' +
            '<button class="pref-icon-btn" id="prefNotesClose" type="button" aria-label="关闭更新说明">×</button>' +
          '</div>' +
          '<p class="pref-modal-lead" id="prefNotesLead"></p>' +
          '<ul class="pref-notes-list" id="prefNotesList"></ul>' +
          '<div class="pref-modal-actions">' +
            '<button class="btn" id="prefNotesLater" type="button">以后再说</button>' +
            '<button class="btn primary" id="prefNotesOpen" type="button">查看设置</button>' +
          '</div>' +
        '</div>' +
      '</div>';
  }

  function undoBarHtml() {
    return '' +
      '<div id="prefUndoBar" class="pref-undo-bar" hidden role="status" aria-live="polite">' +
        '<span class="pref-undo-text" id="prefUndoText"></span>' +
        '<button class="pref-undo-btn" id="prefUndoBarBtn" type="button">撤销</button>' +
        '<button class="pref-icon-btn pref-undo-close" id="prefUndoClose" type="button" aria-label="关闭撤销提示">×</button>' +
      '</div>';
  }

  function homeEmptyHtml() {
    return '' +
      '<div id="prefHomeEmpty" class="pref-home-empty pref-hidden">' +
        '<div>首页内容已全部隐藏。</div>' +
        '<button class="btn" id="prefHomeEmptyBtn" type="button">自定义首页</button>' +
      '</div>';
  }

  function appendBodyHtml(html) {
    var wrap = document.createElement('div');
    wrap.innerHTML = html;
    var node = wrap.firstChild;
    if (node && document.body) document.body.appendChild(node);
    return node;
  }

  // 浮层打开时阻止触摸事件继续冒泡到 index.html 的页面切换手势，
  // 但不禁用默认滚动，搜索列表与主题面板仍可正常滑动。
  function isolateOverlay(node) {
    if (!node) return;
    var stop = function (e) {
      if (e && e.stopPropagation) e.stopPropagation();
    };
    try {
      node.addEventListener('touchstart', stop, { passive: true });
      node.addEventListener('touchmove', stop, { passive: true });
      node.addEventListener('touchend', stop, { passive: true });
      node.addEventListener('touchcancel', stop, { passive: true });
    } catch (e) {
      node.addEventListener('touchstart', stop, false);
      node.addEventListener('touchmove', stop, false);
      node.addEventListener('touchend', stop, false);
      node.addEventListener('touchcancel', stop, false);
    }
  }

  function buildOverlays() {
    if (!byId('prefSearchOverlay')) appendBodyHtml(searchOverlayHtml());
    if (!byId('prefThemeSheet')) appendBodyHtml(themeSheetHtml());
    if (!byId('prefNotesModal')) appendBodyHtml(notesModalHtml());
    if (!byId('prefUndoBar')) appendBodyHtml(undoBarHtml());
    isolateOverlay(byId('prefSearchOverlay'));
    isolateOverlay(byId('prefThemeSheet'));
    isolateOverlay(byId('prefNotesModal'));
    var home = byId('pageHome');
    if (home && !byId('prefHomeEmpty')) {
      var wrap = document.createElement('div');
      wrap.innerHTML = homeEmptyHtml();
      if (wrap.firstChild) home.appendChild(wrap.firstChild);
    }
  }

  /* ---------- 渲染 ---------- */

  // renderPrefs：把当前数据转换成屏幕能显示的元素。重新绘制不代表设置已经写入系统。
  function renderPrefs() {
    if (!_state) return;
    var segs = document.querySelectorAll('#prefProfileSeg .pref-seg-btn');
    Array.prototype.forEach.call(segs, function (btn) {
      var active = btn.getAttribute('data-profile') === _state.profile;
      btn.classList.toggle('active', active);
      btn.setAttribute('aria-checked', active ? 'true' : 'false');
    });
    var profileHint = byId('prefProfileHint');
    if (profileHint) {
      var info = PROFILE_INFO[_state.profile] || PROFILE_INFO.custom;
      var text = info.name + '：' + info.desc;
      if (_state.profile !== 'custom') text += ' 细调仍可使用上方原有外观设置。';
      if (_lowEnd && _state.autoAdapt && _state.profile !== 'smooth') {
        text += ' 低端自动适配已开启，会降低动画与部分特效。';
      }
      profileHint.textContent = text;
    }
    var animBtns = document.querySelectorAll('#prefAnimSeg .pref-seg-btn');
    Array.prototype.forEach.call(animBtns, function (btn) {
      var active = btn.getAttribute('data-anim') === _state.animation;
      btn.classList.toggle('active', active);
      btn.setAttribute('aria-checked', active ? 'true' : 'false');
    });
    var animHint = byId('prefAnimHint');
    if (animHint) animHint.textContent = animationHintText();
    var adapt = byId('prefAdaptToggle');
    if (adapt) adapt.checked = !!_state.autoAdapt;
    var adaptDesc = byId('prefAdaptDesc');
    if (adaptDesc) {
      adaptDesc.textContent = _lowEnd
        ? '检测到低端设备：首次使用会自动采用流畅方案并降低动画；系统开启“减少动画”时始终关闭动画'
        : '低端设备自动采用流畅方案并降低动画；系统开启“减少动画”时始终关闭动画';
    }
    var haptics = byId('prefHapticsToggle');
    if (haptics) haptics.checked = !!_state.haptics;
    var homeStatus = byId('prefHomeStatus');
    if (homeStatus) homeStatus.checked = !!_state.home.showStatus;
    var homeQuick = byId('prefHomeQuick');
    if (homeQuick) homeQuick.checked = !!_state.home.showQuick;
    var homeFoot = byId('prefHomeFoot');
    if (homeFoot) homeFoot.checked = !!_state.home.showFoot;
    renderQuickOrder();
    var quickHint = byId('prefQuickHint');
    if (quickHint) {
      var visibleCount = 0;
      for (var i = 0; i < QUICK_IDS.length; i++) {
        if (_state.home.quick.visible[QUICK_IDS[i]] !== false) visibleCount++;
      }
      if (!_state.home.showQuick) {
        quickHint.textContent = '快捷操作卡片当前已隐藏；分组顺序和显示设置会保留，重新打开后生效。';
      } else if (!visibleCount) {
        quickHint.textContent = '所有快捷操作分组均已隐藏，首页不会显示快捷操作卡片。';
      } else {
        quickHint.textContent = '当前显示 ' + visibleCount + ' / ' + QUICK_IDS.length + ' 个分组；顺序与隐藏设置会自动保存。';
      }
    }
    var undoDesc = byId('prefUndoDesc');
    var undoBtn = byId('prefUndoBtn');
    if (undoDesc) undoDesc.textContent = _undo ? ('可撤销：' + _undo.label) : '暂无可撤销的更改';
    if (undoBtn) undoBtn.disabled = !_undo;
    var notesDesc = byId('prefNotesDesc');
    if (notesDesc) notesDesc.textContent = (notesSeenVersion()===currentVersion()?'查看 ':'新版本 · ') + currentVersion() + ' 的更新说明';
    var deviceStatus = byId('prefDeviceStatus');
    if (deviceStatus) {
      var parts = [_lowEnd ? '低端设备' : '标准设备'];
      if (_lowEnd && _state.autoAdapt) parts.push('自动适配已开启');
      parts.push(_reduceMotion ? '系统减少动画：已开启' : '系统减少动画：未开启');
      deviceStatus.textContent = '当前设备：' + parts.join(' · ');
    }
  }

  /* ---------- 设置搜索 ---------- */

  function closeCustomSelectUI() {
    var menu = byId('customSelectMenu');
    if (menu && !menu.hidden) {
      // 不直接改内部 _customSelectOpen 状态；用一次 body 点击让 index.html
      // 自己的 closeCustomSelect() 收尾，避免自定义下拉需要点两次才能打开。
      try {
        if (document.body && typeof document.body.click === 'function') {
          document.body.click();
          if (!menu.hidden) menu.hidden = true;
        } else {
          menu.hidden = true;
        }
      } catch (e) {
        try { menu.hidden = true; } catch (e2) {}
      }
    }
    var triggers = document.querySelectorAll('.select-trigger[aria-expanded="true"]');
    Array.prototype.forEach.call(triggers, function (t) {
      t.setAttribute('aria-expanded', 'false');
    });
  }

  // syncBodyModal：让已有状态与最新数据保持一致，注意判断新旧结果到达的顺序。
  function syncBodyModal() {
    var any = _searchOpen || _previewOpen || _notesOpen;
    if (document.body && document.body.classList) {
      document.body.classList.toggle('pref-modal-open', any);
    }
  }

  function searchIndexItems() {
    var items = [];
    var seen = {};
    var order = 0;

    function addFrom(list, page) {
      for (var i = 0; i < list.length; i++) {
        var el = list[i];
        if (!el || !el.getAttribute || el.closest('.merged24')) continue;
        if (el.getAttribute('data-pref-no-search') === '1') continue;
        var title = el.getAttribute('data-pref-title') || '';
        if (!title) {
          var titleEl = el.querySelector ? el.querySelector('.row-title') : null;
          if (titleEl) title = titleEl.textContent || '';
        }
        var desc = el.getAttribute('data-pref-desc') || '';
        if (!desc) {
          var descEl = el.querySelector ? el.querySelector('.row-desc') : null;
          if (descEl) desc = descEl.textContent || '';
        }
        title = String(title).replace(/\s+/g, ' ').trim();
        desc = String(desc).replace(/\s+/g, ' ').trim();
        if (!title) continue;
        var card = el.closest ? el.closest('.card') : null;
        var section = card && card.getAttribute ? (card.getAttribute('aria-label') || '') : '';
        var tab = 'general';
        if (page === 'settings') {
          if (el.closest && el.closest('#settingsAppearance')) tab = 'appearance';
          else if (el.closest && el.closest('#settingsGeneral')) tab = 'general';
        }
        var badge = page === 'functions' ? '功能' : (tab === 'appearance' ? '外观' : '通用');
        var key = page + '|' + tab + '|' + title + '|' + desc;
        if (seen[key]) continue;
        seen[key] = true;
        items.push({
          el: el,
          title: title,
          desc: desc,
          section: section,
          page: page,
          tab: tab,
          badge: badge,
          titleLower: title.toLowerCase(),
          descLower: desc.toLowerCase(),
          haystack: (title + ' ' + desc + ' ' + section + ' ' + badge).toLowerCase(),
          order: order++
        });
      }
    }

    addFrom(document.querySelectorAll('#pageSettings .row, #pageSettings [data-pref-search]'), 'settings');
    addFrom(document.querySelectorAll('#pageFunctions .row, #pageFunctions [data-pref-search]'), 'functions');
    return items;
  }

  function searchItems(query) {
    var q = String(query || '').trim().toLowerCase();
    if (!q) return [];
    var terms = q.split(/\s+/);
    var all = searchIndexItems();
    var out = [];
    var i, j;
    for (i = 0; i < all.length; i++) {
      var item = all[i];
      var ok = true;
      for (j = 0; j < terms.length; j++) {
        if (item.haystack.indexOf(terms[j]) < 0) { ok = false; break; }
      }
      if (!ok) continue;
      var score = 0;
      if (item.titleLower === q) score += 120;
      if (item.titleLower.indexOf(q) >= 0) score += 80;
      for (j = 0; j < terms.length; j++) {
        var t = terms[j];
        if (item.titleLower.indexOf(t) >= 0) score += 20;
        else if (item.descLower.indexOf(t) >= 0) score += 8;
        else if (item.section.toLowerCase().indexOf(t) >= 0) score += 3;
        else score += 1;
      }
      if (item.page === 'settings') score += 2;
      item.score = score;
      out.push(item);
    }
    out.sort(function (a, b) {
      if (b.score !== a.score) return b.score - a.score;
      return a.order - b.order;
    });
    if (out.length > 40) out = out.slice(0, 40);
    return out;
  }

  function escapeRegExp(s) {
    return String(s).replace(/[.*+?^${}()|[\]\\]/g, '\\$&');
  }

  function highlightText(text, terms) {
    var raw = String(text == null ? '' : text);
    if (!terms || !terms.length) return esc(raw);
    var uniq = [];
    var i;
    for (i = 0; i < terms.length; i++) {
      var t = terms[i];
      if (t && uniq.indexOf(t) < 0) uniq.push(t);
    }
    if (!uniq.length) return esc(raw);
    uniq.sort(function (a, b) { return b.length - a.length; });
    var pattern = '';
    for (i = 0; i < uniq.length; i++) {
      if (i) pattern += '|';
      pattern += escapeRegExp(uniq[i]);
    }
    var re;
    try { re = new RegExp('(' + pattern + ')', 'gi'); } catch (e) { return esc(raw); }
    var parts = raw.split(re);
    var out = '';
    for (i = 0; i < parts.length; i++) {
      var part = parts[i] || '';
      if (i % 2 === 1) out += '<mark>' + esc(part) + '</mark>';
      else out += esc(part);
    }
    return out;
  }

  function truncateText(text, max) {
    var s = String(text || '');
    if (s.length <= max) return s;
    return s.slice(0, max - 1) + '…';
  }

  // renderSearchResults：把当前数据转换成屏幕能显示的元素。重新绘制不代表设置已经写入系统。
  function renderSearchResults() {
    var input = byId('prefSearchInput');
    var meta = byId('prefSearchMeta');
    var box = byId('prefSearchResults');
    if (!input || !box) return;
    var q = String(input.value || '').trim();
    if (!q) {
      _searchResults = [];
      _searchIndex = -1;
      if (meta) meta.textContent = '输入关键词搜索通用、外观和功能页';
      var chips = '',recent='';
      try{
        JSON.parse(Store11.getItem('adb.recent.settings')||'[]').slice(0,4).forEach(function(title){
          recent+='<button class="pref-chip" type="button" data-pref-query="'+esc(title)+'">'+esc(title)+'</button>';
        });
      }catch(e){}
      for (var i = 0; i < SEARCH_SUGGESTIONS.length; i++) {
        chips += '<button class="pref-chip" type="button" data-pref-query="' + esc(SEARCH_SUGGESTIONS[i]) + '">' + esc(SEARCH_SUGGESTIONS[i]) + '</button>';
      }
      box.innerHTML=(recent?'<div class="pref-search-hint">最近查看</div><div class="pref-search-chips">'+recent+'</div>':'')+'<div class="pref-search-hint">常用设置</div><div class="pref-search-chips">'+chips+'</div>';
      return;
    }
    var list = searchItems(q);
    _searchResults = list;
    if (_searchIndex >= list.length) _searchIndex = list.length - 1;
    if (_searchIndex < 0 && list.length) _searchIndex = 0;
    if (!list.length) {
      _searchIndex = -1;
      if (meta) meta.textContent = '没有找到匹配项';
      box.innerHTML = '<div class="pref-search-empty">未找到匹配的设置。<br>试试“振动”“主题”“动画”“首页”“深色”或“备份”。</div>';
      return;
    }
    if (meta) meta.textContent = '找到 ' + list.length + ' 项';
    var terms = q.toLowerCase().split(/\s+/);
    var html = '';
    for (var j = 0; j < list.length; j++) {
      var item = list[j];
      var active = j === _searchIndex;
      html += '<button class="pref-result' + (active ? ' selected' : '') + '" type="button" role="option" aria-selected="' + (active ? 'true' : 'false') + '" data-search-idx="' + j + '">' +
        '<span class="pref-result-main">' +
          '<span class="pref-result-title">' + highlightText(item.title, terms) + '</span>' +
          (item.desc ? '<span class="pref-result-desc">' + highlightText(truncateText(item.desc, 96), terms) + '</span>' : '') +
        '</span>' +
        '<span class="pref-result-badge">' + esc(item.badge) + '</span>' +
      '</button>';
    }
    box.innerHTML = html;
  }

  // updateSearchSelection：让已有状态与最新数据保持一致，注意判断新旧结果到达的顺序。
  function updateSearchSelection() {
    var box = byId('prefSearchResults');
    if (!box) return;
    var nodes = box.querySelectorAll('.pref-result');
    for (var i = 0; i < nodes.length; i++) {
      var active = i === _searchIndex;
      nodes[i].classList.toggle('selected', active);
      nodes[i].setAttribute('aria-selected', active ? 'true' : 'false');
      if (active) {
        try { nodes[i].scrollIntoView({ block: 'nearest' }); }
        catch (e) { try { nodes[i].scrollIntoView(false); } catch (e2) {} }
      }
    }
  }

  function moveSearchSelection(delta) {
    if (!_searchResults.length) return;
    _searchIndex = (_searchIndex + delta + _searchResults.length) % _searchResults.length;
    updateSearchSelection();
  }

  function activateSearchSelection() {
    if (_searchIndex >= 0 && _searchResults[_searchIndex]) locateSearchItem(_searchResults[_searchIndex]);
    else if (_searchResults.length) locateSearchItem(_searchResults[0]);
  }

  function openSearch(trigger) {
    if (_searchOpen || _previewOpen || _notesOpen) return;
    if (!byId('prefSearchOverlay')) return;
    closeCustomSelectUI();
    _searchOpen = true;
    _searchReturnFocus = trigger || document.activeElement;
    var overlay = byId('prefSearchOverlay');
    overlay.hidden = false;
    syncBodyModal();
    _searchIndex = -1;
    var input = byId('prefSearchInput');
    if (input) input.value = '';
    renderSearchResults();
    setTimeout(function () {
      if (!_searchOpen) return;
      try { if (input) input.focus(); } catch (e) {}
    }, 30);
  }

  function closeSearch(restoreFocus) {
    if (!_searchOpen) return;
    _searchOpen = false;
    var overlay = byId('prefSearchOverlay');
    if (overlay) overlay.hidden = true;
    syncBodyModal();
    var focusEl = _searchReturnFocus;
    _searchReturnFocus = null;
    if (restoreFocus !== false && focusEl && focusEl.focus) {
      try { focusEl.focus(); } catch (e) {}
    }
  }

  function locateSearchItem(item) {
    if (!item || !item.el) return;
    var target = item.el;
    try {
      var recent=JSON.parse(Store11.getItem('adb.recent.settings')||'[]');
      Store11.setItem('adb.recent.settings',JSON.stringify([item.title].concat(recent.filter(x=>x!==item.title)).slice(0,4)));
    } catch(e){}
    closeSearch(false);
    if (item.page === 'functions') {
      showPage('functions');
      if(window.revealFeature)window.revealFeature(target);
    } else {
      showPage('settings');
      showSettingsTab(item.tab || 'general');
    }
    if(window.revealLook)window.revealLook(target);
    var details = target.closest ? target.closest('details') : null;
    if (details) details.open = true;
    setTimeout(function () {
      var actual = target;
      var hidden = false;
      try {
        hidden = !actual.offsetParent && (!actual.getClientRects || actual.getClientRects().length === 0);
      } catch (e) {}
      if (hidden) {
        var card = actual.closest ? actual.closest('.card') : null;
        if (card) actual = card;
        toast('该项在当前配置下已折叠，已定位到所在卡片');
      }
      try {
        if (actual.scrollIntoView) actual.scrollIntoView({ behavior: _reduceMotion ? 'auto' : 'smooth', block: 'center' });
      } catch (e) {
        try { if (actual.scrollIntoView) actual.scrollIntoView(true); } catch (e2) {}
      }
      var prev = document.querySelector('.pref-row-hit');
      if (prev) prev.classList.remove('pref-row-hit');
      actual.classList.add('pref-row-hit');
      clearTimeout(_hitTimer);
      _hitTimer = setTimeout(function () { actual.classList.remove('pref-row-hit'); }, 2800);
    }, 80);
  }

  /* ---------- 主题预览 ---------- */

  function findTheme(id) {
    for (var i = 0; i < THEME_PRESETS.length; i++) {
      if (THEME_PRESETS[i].id === id) return THEME_PRESETS[i];
    }
    return null;
  }

  function themeMatches(preset) {
    var a = getAppearance() || {};
    for (var k in preset.fields) {
      if (has(preset.fields, k) && a[k] !== preset.fields[k]) return false;
    }
    return true;
  }

  function currentThemeId() {
    for (var i = 0; i < THEME_PRESETS.length; i++) {
      if (themeMatches(THEME_PRESETS[i])) return THEME_PRESETS[i].id;
    }
    return '';
  }

  function themeDiffersFromOriginal(preset) {
    if (!_preview || !_preview.original) return false;
    var a = getAppearance() || {};
    for (var k in preset.fields) {
      if (has(preset.fields, k) && a[k] !== _preview.original[k]) return true;
    }
    return false;
  }

  // renderThemeGrid：把当前数据转换成屏幕能显示的元素。重新绘制不代表设置已经写入系统。
  function renderThemeGrid() {
    var grid = byId('prefThemeGrid');
    if (!grid || !_preview) return;
    var currentId = _preview.currentId;
    var selectedId = _preview.presetId;
    var html = '';
    for (var i = 0; i < THEME_PRESETS.length; i++) {
      var p = THEME_PRESETS[i];
      var selected = p.id === selectedId;
      var current = p.id === currentId;
      html += '<button class="pref-theme-card' + (selected ? ' selected' : '') + '" type="button" role="radio" aria-checked="' + (selected ? 'true' : 'false') + '" data-theme-id="' + esc(p.id) + '">' +
        '<span class="pref-theme-swatch" style="background:' + p.swatch.bg + '">' +
          '<span class="pref-theme-swatch-card" style="background:' + p.swatch.card + '"></span>' +
          '<span class="pref-theme-swatch-accent" style="background:' + p.swatch.accent + '"></span>' +
        '</span>' +
        '<span class="pref-theme-info">' +
          '<span class="pref-theme-name">' + esc(p.name) + '</span>' +
          '<span class="pref-theme-desc">' + esc(p.desc) + '</span>' +
          (current ? '<span class="pref-theme-badge">原主题</span>' : '') +
        '</span>' +
      '</button>';
    }
    grid.innerHTML = html;
  }

  // updateThemeSheet：让已有状态与最新数据保持一致，注意判断新旧结果到达的顺序。
  function updateThemeSheet() {
    if (!_preview) return;
    var preset = _preview.presetId ? findTheme(_preview.presetId) : null;
    var applyBtn = byId('prefThemeApply');
    var note = byId('prefThemeNote');
    var err = byId('prefThemeError');
    if (err) { err.hidden = true; err.textContent = ''; }
    var changed = preset ? themeDiffersFromOriginal(preset) : false;
    if (applyBtn) applyBtn.disabled = !(preset && changed);
    if (note) {
      if (preset) {
        note.textContent = changed
          ? '正在预览：' + preset.name + '。点“应用主题”保存；点“取消预览”或关闭会恢复原主题。'
          : '当前已是“' + preset.name + '”，无需重复应用。可选择其他主题预览。';
      } else {
        note.textContent = '当前为自定义主题。点选上方主题即可实时预览，尚未保存。';
      }
    }
    renderThemeGrid();
  }

  function openThemeSheet() {
    if (_previewOpen || _searchOpen || _notesOpen) return;
    if (!byId('prefThemeSheet')) return;
    if (!getAppearance()) {
      toast('无法读取外观设置');
      return;
    }
    closeCustomSelectUI();
    var current = currentThemeId();
    _preview = {
      original: cloneAppearance(),
      currentId: current,
      presetId: current
    };
    _previewOpen = true;
    var sheet = byId('prefThemeSheet');
    sheet.hidden = false;
    syncBodyModal();
    updateThemeSheet();
    setTimeout(function () {
      if (!_previewOpen) return;
      var closeBtn = byId('prefThemeClose');
      if (closeBtn && closeBtn.focus) {
        try { closeBtn.focus(); } catch (e) {}
      }
    }, 30);
  }

  // applyThemePreview：把当前数据转换成屏幕能显示的元素。重新绘制不代表设置已经写入系统。
  function applyThemePreview(id) {
    if (!_previewOpen || !_preview) return;
    var preset = findTheme(id);
    if (!preset) return;
    var live = getAppearance();
    if (!live) return;
    for (var k in preset.fields) {
      if (has(preset.fields, k)) live[k] = preset.fields[k];
    }
    _preview.presetId = id;
    applyAppearance();
    updateThemeSheet();
  }

  // cancelThemePreview：把当前数据转换成屏幕能显示的元素。重新绘制不代表设置已经写入系统。
  function cancelThemePreview(showToast) {
    if (!_previewOpen) return;
    var original = _preview ? _preview.original : null;
    var changed = false;
    if (original) {
      var live = getAppearance() || {};
      for (var k in original) {
        if (has(original, k) && live[k] !== original[k]) { changed = true; break; }
      }
      restoreAppearance(original);
    }
    applyAppearance();
    _previewOpen = false;
    _preview = null;
    var sheet = byId('prefThemeSheet');
    if (sheet) sheet.hidden = true;
    syncBodyModal();
    if (showToast && changed) toast('已取消主题预览，恢复原主题');
  }

  // commitThemePreview：把当前数据转换成屏幕能显示的元素。重新绘制不代表设置已经写入系统。
  function commitThemePreview() {
    if (!_previewOpen || !_preview) return;
    var preset = _preview.presetId ? findTheme(_preview.presetId) : null;
    if (!preset || !themeDiffersFromOriginal(preset)) return;
    var err = byId('prefThemeError');
    var saved = saveAppearance();
    if (saved === false) {
      if (err) {
        err.hidden = false;
        err.textContent = '保存主题失败，请检查存储空间；当前仍为预览状态。';
      }
      toast('保存主题失败');
      return;
    }
    var original = _preview.original;
    _undo = {
      appearance: original,
      label: '主题：' + preset.name,
      at: Date.now()
    };
    _previewOpen = false;
    _preview = null;
    var sheet = byId('prefThemeSheet');
    if (sheet) sheet.hidden = true;
    syncBodyModal();
    applyAppearance();
    showUndoBar();
    renderPrefs();
    toast('已应用主题：' + preset.name);
  }

  /* ---------- 更新说明 ---------- */

  function notesSeenVersion() {
    try { return Store11.getItem(NOTES_KEY) || ''; } catch (e) { return ''; }
  }

  function markNotesSeen() {
    try { Store11.setItem(NOTES_KEY, currentVersion()); } catch (e) {}
  }

  function fillNotes() {
    var title = byId('prefNotesTitle');
    var ver = byId('prefNotesVer');
    var lead = byId('prefNotesLead');
    var list = byId('prefNotesList');
    if (title) title.textContent = _existingAppState ? '升级说明' : '欢迎使用';
    if (ver) ver.textContent = currentVersion();
    if (lead) {
      lead.textContent='所有操作都在模块和 WebUI 内完成。';
    }
    if (list) {
      list.innerHTML='<li>连接规则可以保存为场景，支持定时暂停自动开启。</li>'+
        '<li>无线调试可单独设置关闭时间，默认不干预。</li>'+
        '<li>在通用设置查看异常开启记录、备注电脑或恢复升级前配置。</li>';
    }
  }

  function openNotes() {
    if (_notesOpen || _searchOpen || _previewOpen) return;
    if (!byId('prefNotesModal')) return;
    closeCustomSelectUI();
    _notesOpen = true;
    fillNotes();
    markNotesSeen();
    var modal = byId('prefNotesModal');
    modal.hidden = false;
    syncBodyModal();
    setTimeout(function () {
      if (!_notesOpen) return;
      var btn = byId('prefNotesOpen');
      if (btn && btn.focus) {
        try { btn.focus(); } catch (e) {}
      }
    }, 30);
  }

  function closeNotes() {
    if (!_notesOpen) return;
    _notesOpen = false;
    var modal = byId('prefNotesModal');
    if (modal) modal.hidden = true;
    syncBodyModal();
  }

  function goToPrefCard() {
    showPage('settings');
    showSettingsTab('appearance');
    if(window.revealLook)window.revealLook(byId('prefCard'));
    setTimeout(function () {
      var card = byId('prefCard');
      if (!card) return;
      try {
        if (card.scrollIntoView) card.scrollIntoView({ behavior: _reduceMotion ? 'auto' : 'smooth', block: 'start' });
      } catch (e) {
        try { if (card.scrollIntoView) card.scrollIntoView(true); } catch (e2) {}
      }
      var prev = document.querySelector('.pref-row-hit');
      if (prev) prev.classList.remove('pref-row-hit');
      card.classList.add('pref-row-hit');
      clearTimeout(_hitTimer);
      _hitTimer = setTimeout(function () { card.classList.remove('pref-row-hit'); }, 2600);
    }, 90);
  }

  /* ---------- 振动反馈 ---------- */

  function haptic(ms) {
    if (!_state || !_state.haptics) return;
    var dur = typeof ms === 'number' ? ms : 6;
    try {
      if (navigator && typeof navigator.vibrate === 'function') navigator.vibrate(dur);
    } catch (e) {}
  }

  // installHaptics：准备运行所需的状态或连接。重复初始化时要留意是否产生了重复监听。
  function installHaptics() {
    // 让底栏共用同一个偏好，不修改浏览器原生 API。
    window.adbHaptic = haptic;
    document.addEventListener('click', function (e) {
      if (!_state || !_state.haptics) return;
      var t = e.target;
      if (!t || !t.closest) return;
      var btn = t.closest('button, [role="button"]');
      if (!btn || btn.disabled) return;
      var id = btn.id || '';
      if (id === 'prefSearchTopBtn' || id === 'prefCardSearchBtn' || id === 'prefCardThemeBtn' || id === 'prefNotesBtn') haptic(8);
      else haptic(6);
    }, true);
    document.addEventListener('change', function (e) {
      var t = e.target;
      if (!t || !t.matches) return;
      if (t.id === 'prefHapticsToggle') return;
      if (t.matches('input[type="checkbox"], input[type="radio"]')) {
        if (_state && _state.haptics) haptic(6);
      }
    }, true);
  }

  /* ---------- 事件绑定 ---------- */

  // bindPrefEvents：准备运行所需的状态或连接。重复初始化时要留意是否产生了重复监听。
  function bindPrefEvents() {
    var searchBtn = byId('prefCardSearchBtn');
    if (searchBtn) searchBtn.addEventListener('click', function () { openSearch(searchBtn); });
    var themeBtn = byId('prefCardThemeBtn');
    if (themeBtn) themeBtn.addEventListener('click', openThemeSheet);
    var undoBtn = byId('prefUndoBtn');
    if (undoBtn) undoBtn.addEventListener('click', performUndo);
    var undoBarBtn = byId('prefUndoBarBtn');
    if (undoBarBtn) undoBarBtn.addEventListener('click', performUndo);
    var undoClose = byId('prefUndoClose');
    if (undoClose) undoClose.addEventListener('click', hideUndoBar);

    var profileSeg = byId('prefProfileSeg');
    if (profileSeg) {
      profileSeg.addEventListener('click', function (e) {
        var t = e.target;
        if (!t || !t.closest) return;
        var btn = t.closest('.pref-seg-btn');
        if (!btn) return;
        var name = btn.getAttribute('data-profile');
        if (name) applyProfile(name);
      });
    }
    document.addEventListener('visibilitychange',readSystemScale);readSystemScale();
    var animSeg = byId('prefAnimSeg');
    if (animSeg) {
      animSeg.addEventListener('click', function (e) {
        var t = e.target;
        if (!t || !t.closest) return;
        var btn = t.closest('.pref-seg-btn');
        if (!btn) return;
        var val = btn.getAttribute('data-anim');
        if (val) setAnimation(val);
      });
    }

    var adapt = byId('prefAdaptToggle');
    if (adapt) adapt.addEventListener('change', function () { setAutoAdapt(adapt.checked); });
    var haptics = byId('prefHapticsToggle');
    if (haptics) haptics.addEventListener('change', function () { setHaptics(haptics.checked); });
    var homeStatus = byId('prefHomeStatus');
    if (homeStatus) homeStatus.addEventListener('change', function () { setHomeFlag('showStatus', homeStatus.checked, '状态卡片'); });
    var homeQuick = byId('prefHomeQuick');
    if (homeQuick) homeQuick.addEventListener('change', function () { setHomeFlag('showQuick', homeQuick.checked, '快捷操作'); });
    var homeFoot = byId('prefHomeFoot');
    if (homeFoot) homeFoot.addEventListener('change', function () { setHomeFlag('showFoot', homeFoot.checked, '页脚说明'); });

    var notesBtn = byId('prefNotesBtn');
    if (notesBtn) notesBtn.addEventListener('click', function () { openNotes(); });
    var resetBtn = byId('prefResetBtn');
    if (resetBtn) resetBtn.addEventListener('click', resetPrefs);
    var homeEmptyBtn = byId('prefHomeEmptyBtn');
    if (homeEmptyBtn) homeEmptyBtn.addEventListener('click', goToPrefCard);

    var searchClose = byId('prefSearchClose');
    if (searchClose) searchClose.addEventListener('click', function () { closeSearch(); });
    var searchBackdrop = byId('prefSearchBackdrop');
    if (searchBackdrop) searchBackdrop.addEventListener('click', function () { closeSearch(); });
    var searchInput = byId('prefSearchInput');
    if (searchInput) {
      searchInput.addEventListener('input', function () {
        _searchIndex = -1;
        renderSearchResults();
        if (_searchResults.length) _searchIndex = 0;
        updateSearchSelection();
      });
    }
    var results = byId('prefSearchResults');
    if (results) {
      results.addEventListener('click', function (e) {
        var t = e.target;
        if (!t || !t.closest) return;
        var chip = t.closest('[data-pref-query]');
        if (chip) {
          var q = chip.getAttribute('data-pref-query') || '';
          var input = byId('prefSearchInput');
          if (input) input.value = q;
          _searchIndex = -1;
          renderSearchResults();
          if (_searchResults.length) _searchIndex = 0;
          updateSearchSelection();
          if (input && input.focus) { try { input.focus(); } catch (e) {} }
          return;
        }
        var btn = t.closest('.pref-result');
        if (!btn) return;
        var idx = Number(btn.getAttribute('data-search-idx'));
        if (!isNaN(idx) && _searchResults[idx]) locateSearchItem(_searchResults[idx]);
      });
    }

    var themeClose = byId('prefThemeClose');
    if (themeClose) themeClose.addEventListener('click', function () { cancelThemePreview(true); });
    var themeCancel = byId('prefThemeCancel');
    if (themeCancel) themeCancel.addEventListener('click', function () { cancelThemePreview(true); });
    var themeBackdrop = byId('prefThemeBackdrop');
    if (themeBackdrop) themeBackdrop.addEventListener('click', function () { cancelThemePreview(true); });
    var themeGrid = byId('prefThemeGrid');
    if (themeGrid) {
      themeGrid.addEventListener('click', function (e) {
        var t = e.target;
        if (!t || !t.closest) return;
        var card = t.closest('.pref-theme-card');
        if (!card) return;
        var id = card.getAttribute('data-theme-id');
        if (id) applyThemePreview(id);
      });
    }
    var themeApply = byId('prefThemeApply');
    if (themeApply) themeApply.addEventListener('click', commitThemePreview);

    var notesClose = byId('prefNotesClose');
    if (notesClose) notesClose.addEventListener('click', closeNotes);
    var notesLater = byId('prefNotesLater');
    if (notesLater) notesLater.addEventListener('click', closeNotes);
    var notesBackdrop = byId('prefNotesBackdrop');
    if (notesBackdrop) notesBackdrop.addEventListener('click', closeNotes);
    var notesOpen = byId('prefNotesOpen');
    if (notesOpen) {
      notesOpen.addEventListener('click', function () {
        closeNotes();
        goToPrefCard();
      });
    }
  }

  function onDocumentKeydown(e) {
    if (e.isComposing || e.keyCode === 229) return;
    var key = e.key;
    if (_searchOpen) {
      if (key === 'Escape') { e.preventDefault(); e.stopPropagation(); closeSearch(); }
      else if (key === 'ArrowDown') { e.preventDefault(); moveSearchSelection(1); }
      else if (key === 'ArrowUp') { e.preventDefault(); moveSearchSelection(-1); }
      else if (key === 'Enter') { e.preventDefault(); activateSearchSelection(); }
      return;
    }
    if (_previewOpen) {
      if (key === 'Escape') { e.preventDefault(); e.stopPropagation(); cancelThemePreview(true); }
      return;
    }
    if (_notesOpen) {
      if (key === 'Escape') { e.preventDefault(); e.stopPropagation(); closeNotes(); }
      return;
    }
    var t = e.target;
    var tag = t && t.tagName ? String(t.tagName).toUpperCase() : '';
    var editing = tag === 'INPUT' || tag === 'TEXTAREA' || tag === 'SELECT' || (t && t.isContentEditable);
    var mod = e.ctrlKey || e.metaKey;
    if (mod && (key === 'k' || key === 'K')) {
      if (document.querySelector('.modal:not([hidden])')) return;
      e.preventDefault();
      openSearch();
      return;
    }
    if (!editing && key === '/') {
      if (document.querySelector('.modal:not([hidden])')) return;
      e.preventDefault();
      openSearch();
    }
  }

  // bindAppearanceWatchers：检查或管理监听状态。监听是接收变化提醒的过程，与是否允许调试是两回事。
  function bindAppearanceWatchers() {
    // 用 document 冒泡阶段监听，确保在 index.html 自己的 change 处理
    // （保存并应用外观）之后才读取 _appearance，避免读到旧值。
    var watched = {
      performanceModeToggle: true,
      blurToggle: true,
      liquidGlassToggle: true,
      navRenderSelect: true,
      smoothPageToggle: true
    };
    document.addEventListener('change', function (e) {
      var t = e.target;
      if (!t || !t.id || !watched[t.id]) return;
      if (_suppressProfileSync) return;
      _state.profile = currentProfileMatch();
      saveState();
      applyPreferences();
      renderPrefs();
    });
    var afterRestore = { btnImportBackup: true, btnResetConfig: true };
    document.addEventListener('click', function (e) {
      var t = e.target;
      if (!t || !t.closest) return;
      var btn = t.closest('button, [role="button"]');
      if (!btn || !btn.id || !afterRestore[btn.id]) return;
      setTimeout(function () {
        _state.profile = currentProfileMatch();
        saveState();
        applyPreferences();
        applyHomeLayout();
        renderPrefs();
      }, 1200);
    });
    document.addEventListener('visibilitychange', function () {
      if (!document.hidden) {
        applyPreferences();
        renderPrefs();
      }
    });
  }

  /* ---------- 初始化 ---------- */

  // initPreferences：准备运行所需的状态或连接。重复初始化时要留意是否产生了重复监听。
  function initPreferences(apiArg) {
    if (!apiArg || typeof apiArg !== 'object') return;
    if (document.readyState === 'loading') {
      document.addEventListener('DOMContentLoaded', function () { initPreferences(apiArg); });
      return;
    }
    if (_inited) return;
    api = apiArg;
    _lowEnd = detectLowEnd();
    _existingAppState = hasExistingAppState();
    initMotionListener();
    var loaded = loadState();
    _state = loaded.state;
    var autoSmooth = loaded.fresh && _lowEnd && !hasStoredAppearance();
    if (autoSmooth) {
      _state.profile = 'smooth';
      _state.animation = 'off';
    } else {
      _state.profile = currentProfileMatch();
    }
    buildTopbarButton();
    buildPrefCard();
    buildQuickOrder();
    buildOverlays();
    setupQuickGroups();
    bindPrefEvents();
    installHaptics();
    applyPreferences();
    applyHomeLayout();
    renderPrefs();
    _inited = true;
    if (autoSmooth) {
      applyProfile('smooth', { initial: true, silent: true });
      saveState();
      applyHomeLayout();
    } else {
      saveState();
    }
    bindAppearanceWatchers();
    document.addEventListener('keydown', onDocumentKeydown);
    window.addEventListener('popstate', function (e) {
      if (_searchOpen) {
        closeSearch();
        if (e && e.stopImmediatePropagation) e.stopImmediatePropagation();
      } else if (_previewOpen) {
        cancelThemePreview(true);
        if (e && e.stopImmediatePropagation) e.stopImmediatePropagation();
      } else if (_notesOpen) {
        closeNotes();
        if (e && e.stopImmediatePropagation) e.stopImmediatePropagation();
      }
    }, true);

    /* 外观扩展（preferences13.js）：动态加载，文件缺失时跳过，保持原样 */
    ensurePref13();
  }

  /* ---------- 外观扩展接入 ---------- */

  function pref13Ctx() {
    return {
      api: api,
      store: Store11,
      toast: toast,
      haptic: haptic,
      lowEnd: function () { return !!_lowEnd; },
      reduceMotion: function () { return !!_reduceMotion; },
      appearance: getAppearance,
      applyAppearance: applyAppearance,
      saveAppearance: saveAppearance,
      showPage: showPage,
      showSettingsTab: showSettingsTab,
      version: currentVersion
    };
  }

  function ensurePref13() {
    if (typeof window.initPreferences13 === 'function') {
      try { window.initPreferences13(pref13Ctx()); } catch (e) {}
      return;
    }
    var s = null;
    try { s = document.createElement('script'); } catch (e) { return; }
    s.src = 'preferences13.js';
    s.async = false;
    s.onload = runPref13;
    s.onerror = function () {};
    try { document.head.appendChild(s); } catch (e) {}
  }

  function runPref13() {
    if (typeof window.initPreferences13 !== 'function') return;
    try { window.initPreferences13(pref13Ctx()); } catch (e) {}
  }

  window.getPref13Ctx = pref13Ctx;
  window.initPreferences = initPreferences;
})();
