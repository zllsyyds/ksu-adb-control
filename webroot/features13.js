// SPDX-FileCopyrightText: 2026 zllsyyds
// SPDX-License-Identifier: MIT
/* 高级功能页。按需创建事件、规则和诊断面板。虚拟列表仅绘制屏幕附近的行，滚动时换入新数据，减少页面元素数量。 */
// WebUI 功能整合：由 suite.js 在 AdbSuite.init 后动态加载。
// 只通过现有 AdbSuite 菜单/详情流程注册面板，不修改 index.html。
// 命令契约：
//   runtime13 <sub> ...        （runtime13b 冻结契约，见 tests/webui13-keys.md）
//   rules13 <sub> ...          （自动化后端；可用 window.ADB13_COMMANDS 覆盖）
//   integrity13 <sub> ...      （配置/事务/迁移后端；可用 window.ADB13_COMMANDS 覆盖）
(function () {
  'use strict';
  if (window.__features13Loaded) return;
  var H = window.__suite13Host;
  if (!H || typeof H.register !== 'function') return;
  window.__features13Loaded = true;

  var $ = function (id) { return document.getElementById(id); };
  var Store = window.Store11;
  var T = function (s) { try { return typeof window.translate12 === 'function' ? window.translate12(s) : s; } catch (_) { return s; } };
  var CMD = Object.assign({
    rt: 'runtime13',
    r13: 'rules13',
    i13: 'integrity13'
  }, window.ADB13_COMMANDS || {});

  /* ---------------- 基础工具 ---------------- */
  function call(args) {
    var timer = 0;
    var timeout = new Promise(function (_, reject) {
      timer = setTimeout(function () { reject(new Error('操作超时，结果未知，请刷新状态')); }, 15000);
    });
    return Promise.race([H.raw(args), timeout]).then(function (r) {
      clearTimeout(timer);
      return { ok: !!r && r.errno === 0, out: String((r && r.out) || '').trim(), err: String((r && r.err) || ''), errno: r ? r.errno : -1 };
    }).catch(function (e) { clearTimeout(timer); return { ok: false, out: '', err: String(e && e.message ? e.message : e), errno: -1 }; });
  }
  function rt(sub) { return call(CMD.rt + ' ' + sub); }
  function r13(sub) { return call(CMD.r13 + ' ' + sub); }
  function i13(sub) { return call(CMD.i13 + ' ' + sub); }
  function kv(text) {
    var o = {};
    String(text || '').replace(/\r/g, '').split('\n').forEach(function (l) {
      var i = l.indexOf('=');
      if (i > 0) o[l.slice(0, i).trim()] = l.slice(i + 1).trim();
    });
    return o;
  }
  function jsonLines(text) {
    return String(text || '').replace(/\r/g, '').split('\n').map(function (l) {
      l = l.trim(); if (!l || l === 'GAP') return null;
      try { return JSON.parse(l); } catch (_) { return { raw: l }; }
    }).filter(Boolean);
  }
  function enc(s) {
    try {
      var bytes = new TextEncoder().encode(String(s)), bin = '';
      for (var i = 0; i < bytes.length; i += 0x8000) bin += String.fromCharCode.apply(null, bytes.subarray(i, i + 0x8000));
      return btoa(bin);
    } catch (_) { try { return btoa(unescape(encodeURIComponent(String(s)))); } catch (e) { return ''; } }
  }
  function lsGet(key, def) {
    try { var raw = Store.getItem('suite13.' + key); if (raw == null) return def; return JSON.parse(raw); } catch (_) { return def; }
  }
  function lsSet(key, val) {
    try { Store.setItem('suite13.' + key, JSON.stringify(val)); return true; } catch (_) { return false; }
  }
  // 文本保持中文源，由页面现有的 translateString/MutationObserver 按当前语言翻译；切回中文时才能还原。
  function el(tag, cls, text) { var e = document.createElement(tag); if (cls) e.className = cls; if (text != null) e.textContent = String(text); return e; }
  function note(text) { return el('p', 'row-desc', text); }
  function h3(text) { return el('h3', '', text); }
  // readout：从已有来源取得数据。空值可能意味着尚未配置，也可能是来源暂时不可用。
  function readout(id) { var d = el('div', 'readout'); if (id) d.id = id; d.setAttribute('role', 'status'); return d; }
  function line() {
    var d = el('div', 'tool-line');
    for (var i = 0; i < arguments.length; i++) if (arguments[i]) d.append(arguments[i]);
    return d;
  }
  function field(id, label, options, value) {
    var l = el('label', 'sx'), s = el('span', '', label), sel = el('select');
    sel.id = id;
    options.forEach(function (o) {
      var opt = document.createElement('option'); opt.value = String(o[0]); opt.textContent = T(String(o[1])); sel.append(opt);
    });
    if (value != null) sel.value = String(value);
    l.append(s, sel); return l;
  }
  function input(id, label, type, attrs) {
    var l = el('label', 'sx'), s = el('span', '', label), i = document.createElement('input');
    i.id = id; i.type = type || 'text';
    Object.keys(attrs || {}).forEach(function (k) { i.setAttribute(k, attrs[k]); });
    l.append(s, i); return l;
  }
  function copyText(text, ctx) {
    try {
      if (navigator.clipboard && navigator.clipboard.writeText) return navigator.clipboard.writeText(text).then(function () { ctx.toast('已复制'); }).catch(function () { ctx.toast('复制失败，请手动复制'); });
    } catch (_) { }
    ctx.toast('当前环境不支持剪贴板，请手动复制');
    return Promise.resolve();
  }
  // download：从已有来源取得数据。空值可能意味着尚未配置，也可能是来源暂时不可用。
  function download(name, text) {
    try {
      var blob = new Blob([text], { type: 'text/plain;charset=utf-8' });
      var url = URL.createObjectURL(blob), a = document.createElement('a');
      a.href = url; a.download = name; a.style.display = 'none'; document.body.append(a); a.click();
      setTimeout(function () { a.remove(); URL.revokeObjectURL(url); }, 800);
      return true;
    } catch (_) { return false; }
  }

  /* ---------------- 面板生命周期 ---------------- */
  var gen = 0, currentKey = '', cleanups = [], PANELS = [];
  function onCleanup(fn) { if (typeof fn === 'function') cleanups.push(fn); }
  function cleanup() { var list = cleanups; cleanups = []; for (var i = 0; i < list.length; i++) { try { list[i](); } catch (_) { } } }
  window.__adb13OnOpen = function (key) {
    if (key === currentKey) return;
    gen++; cleanup(); currentKey = key || '';
    if (typeof window.__adb13NavUpdate === 'function') try { window.__adb13NavUpdate(key); } catch (_) { }
  };
  window.addEventListener('pagehide', function () { gen++; cleanup(); });
  document.addEventListener('visibilitychange', function () {
    if (document.hidden) { gen++; cleanup(); }
  });

  function mkCtx(key, box, myGen) {
    function say(text) {
      if (myGen !== gen) return;
      var m = $('msg-' + key); if (m) m.textContent = String(text == null ? '' : text);
    }
    return {
      key: key, gen: myGen, box: box,
      alive: function () { return myGen === gen && !document.hidden; },
      say: say,
      toast: function (t) { if (myGen === gen) H.toast(T(String(t))); },
      onCleanup: onCleanup,
      later: function (fn, ms) { var id = setTimeout(function () { if (myGen === gen) fn(); }, ms); onCleanup(function () { clearTimeout(id); }); return id; }
    };
  }
  // 在面板可见且页面在前台时轮询；隐藏/离屏自动暂停，不累积定时器。
  function autoLoop(ctx, target, fn, ms) {
    var stopped = false, timer = 0, visible = true, busy = false;
    // schedule：处理场景或时间范围。注意星期、实际日期和跨午夜时段的区别。
    function schedule() {
      clearTimeout(timer);
      if (stopped || document.hidden || !visible) return;
      timer = setTimeout(function () {
        if (stopped || document.hidden || !visible || busy) return;
        busy = true;
        Promise.resolve().then(fn).catch(function () { }).then(function () { busy = false; schedule(); });
      }, ms);
    }
    function onVis() { if (document.hidden) clearTimeout(timer); else schedule(); }
    document.addEventListener('visibilitychange', onVis);
    var io = null;
    if (typeof IntersectionObserver === 'function' && target) {
      io = new IntersectionObserver(function (entries) {
        visible = entries.some(function (e) { return e.isIntersecting; });
        if (visible) schedule(); else clearTimeout(timer);
      }, { rootMargin: '60px 0px' });
      io.observe(target);
    }
    ctx.onCleanup(function () { stopped = true; clearTimeout(timer); document.removeEventListener('visibilitychange', onVis); if (io) io.disconnect(); });
    return { start: schedule, stop: function () { stopped = true; clearTimeout(timer); } };
  }
  // 有界虚拟列表：只保留可见窗口 + 缓冲，复用行节点，rAF 合并滚动绘制。
  function VirtualList(container, opts) {
    opts = opts || {};
    var rowH = opts.rowH || 36, buffer = opts.buffer || 6, max = opts.max || 500;
    var items = [], raf = 0, painted = '', canvas = el('div', 'vl13-inner');
    container.classList.add('vlist13');
    container.replaceChildren(canvas);
    // paint：把当前数据转换成屏幕能显示的元素。重新绘制不代表设置已经写入系统。
    function paint() {
      raf = 0;
      if (!container.isConnected) return;
      var total = items.length;
      var viewH = container.clientHeight || 300;
      var top = Math.max(0, container.scrollTop || 0);
      var first = Math.max(0, Math.floor(top / rowH) - buffer);
      var last = Math.min(total, first + Math.ceil(viewH / rowH) + buffer * 2);
      var sig = first + ':' + last + ':' + total;
      if (sig === painted) return;
      painted = sig;
      canvas.style.height = (total * rowH) + 'px';
      var keep = {};
      Array.prototype.slice.call(canvas.children).forEach(function (node) {
        var n = Number(node.dataset.n);
        if (n >= first && n < last) keep[n] = node; else node.remove();
      });
      var frag = document.createDocumentFragment();
      for (var n = first; n < last; n++) {
        var node = keep[n];
        if (!node) {
          node = el('div', opts.cls || 'vl-row13');
          node.dataset.n = String(n);
          node.setAttribute('role', 'listitem');
          node.style.top = (n * rowH) + 'px';
          if (opts.render) opts.render(node, items[n], n);
          if (opts.onPick) node.addEventListener('click', function (ev) { var row = ev.currentTarget; opts.onPick(items[Number(row.dataset.n)], row); });
        }
        frag.appendChild(node);
      }
      canvas.replaceChildren(frag);
    }
    // schedule：处理场景或时间范围。注意星期、实际日期和跨午夜时段的区别。
    function schedule() { if (!raf) raf = requestAnimationFrame(paint); }
    container.addEventListener('scroll', schedule, { passive: true });
    onCleanup(function () { if (raf) cancelAnimationFrame(raf); container.removeEventListener('scroll', schedule); container.replaceChildren(); });
    return {
      set: function (list) {
        items = (Array.isArray(list) ? list : []).slice(0, max);
        painted = ''; canvas.replaceChildren(); canvas.style.height = (items.length * rowH) + 'px';
        container.scrollTop = 0; schedule();
        if (opts.onCount) opts.onCount(items.length);
      },
      refresh: function () { painted = ''; schedule(); },
      count: function () { return items.length; },
      items: function () { return items; }
    };
  }
  function pill(text, cls) { return el('span', 'pill ' + (cls || 'off'), text); }
  function setPill(node, text, cls) { node.textContent = T(text); node.className = 'pill ' + (cls || 'off'); }

  function register(key, title, hint, fn) {
    var ok = H.register(key, title, hint, function (box) {
      var myGen = ++gen; currentKey = key; cleanups = [];
      box.replaceChildren();
      var ctx = mkCtx(key, box, myGen);
      var wrap = el('div', 'f13');
      box.append(wrap);
      try {
        var r = fn(wrap, ctx);
        if (r && typeof r.then === 'function') r.catch(function (e) { ctx.say(e && e.message ? e.message : e); });
      } catch (e) { ctx.say(e && e.message ? e.message : e); }
    });
    if (ok) PANELS.push(key);
    return ok;
  }

  /* ---------------- 1. 事件回执与回放 ---------------- */
  register('events13', '事件回执与回放', '确认游标、按类型读取与回放事件', function (box, ctx) {
    var consumer = 'webui' + (Store && Store.user ? Store.user : '0');
    if (!/^[a-z][a-z0-9_-]{0,31}$/.test(consumer)) consumer = 'webui0';
    var kinds = [['ALL', '全部'], ['USB', '数据线'], ['ADB', '调试开关'], ['DEV', '开发者选项'], ['CONFIG', '配置'], ['RADIO', '无线'], ['CONTEXT', '环境'], ['LIMITED', '限制'], ['DECISION', '裁决'], ['USER', '用户'], ['SCREEN', '屏幕'], ['NET', '网络'], ['KEYS', '授权密钥']];
    var selected = '', lastId = '', gap = false, loading = false;
    var filterSel = document.createElement('select'); filterSel.id = 'evKind13';
    kinds.forEach(function (k) { var o = document.createElement('option'); o.value = k[0]; o.textContent = T(k[1]); filterSel.append(o); });
    var listBox = el('div', 'vlist13'); listBox.id = 'evList13'; listBox.style.height = '44vh'; listBox.setAttribute('role', 'list'); listBox.setAttribute('aria-label', '事件列表');
    var curOut = readout('evCursor13'), infoOut = readout('evInfo13');
    var auto = autoLoop(ctx, listBox, function () { return load(false); }, 10000);
    var vl = VirtualList(listBox, {
      rowH: 38, max: 500,
      render: function (row, item) {
        var when = item.time ? new Date(Number(item.time) * 1000).toLocaleString() : '';
        row.textContent = (when ? when + ' · ' : '') + String(item.event || item.kind || '事件') + ' · ' + String(item.id || item.raw || '');
        row.classList.toggle('sel13', String(item.id || '') === selected);
      },
      onPick: function (item, row) {
        selected = String((item && item.id) || '');
        Array.prototype.forEach.call(listBox.querySelectorAll('.vl-row13'), function (r) { r.classList.toggle('sel13', r === row); });
        ctx.say(selected ? '已选择事件 ' + selected : '未选择事件');
      }
    });
    // renderCursor：按事件记录的位置读取或更新历史，记录过去发生的事情并不会让手机再次执行它。
    function renderCursor(c) {
      curOut.textContent = '消费者 ' + consumer + ' · 游标 ' + (c || '（空）') + (gap ? ' · 已读取区间存在缺口' : '');
    }
    // load：从已有来源取得数据。空值可能意味着尚未配置，也可能是来源暂时不可用。
    async function load(showErr) {
      if (loading) return; loading = true;
      try {
        var kind = filterSel.value;
        var res = await rt('journal-read ' + kind + ' 300');
        if (!res.ok) {
          var legacy = await call('events-read ' + kind);
          if (!legacy.ok) { infoOut.textContent = '事件日志不可用（' + (res.err || '命令未提供') + '）。旧版 events-read 也不可用。'; vl.set([]); return; }
          res = legacy;
        }
        var raw = res.out || '';
        gap = /^GAP$/m.test(raw);
        var list = jsonLines(raw);
        lastId = '';
        for (var i = list.length - 1; i >= 0; i--) { if (list[i].id) { lastId = String(list[i].id); break; } }
        vl.set(list);
        infoOut.textContent = '显示 ' + list.length + ' 条（最多 500 条）。' + (gap ? '游标之前的记录已被轮换。' : '');
        renderCursor(await cursor());
        ctx.say(showErr ? '事件已刷新' : '');
      } finally { loading = false; }
    }
    // cursor：按事件记录的位置读取或更新历史，记录过去发生的事情并不会让手机再次执行它。
    async function cursor() {
      var r = await rt('ack ' + consumer);
      if (r.ok) { var m = /^CURSOR=(.*)$/m.exec(r.out); return m ? m[1].trim() : ''; }
      return '';
    }
    async function ackTo(id) {
      if (!id) throw Error('没有可确认的事件编号');
      var r = await rt('ack ' + consumer + ' ' + id);
      if (!r.ok) throw Error('确认失败：' + (r.err || '命令不可用'));
      renderCursor(await cursor());
      ctx.say('已确认至 ' + id);
    }
    var kindWrap = el('label', 'sx'); kindWrap.append(el('span', '', '事件类型'), filterSel);
    var btnRefresh = el('button', '', '刷新事件'); btnRefresh.type = 'button';
    btnRefresh.addEventListener('click', function () { if (btnRefresh.disabled) return; btnRefresh.disabled = true; load(true).catch(function (e) { ctx.say(e.message); }).then(function () { btnRefresh.disabled = false; }); });
    var btnAck = el('button', '', '确认选中已读'); btnAck.type = 'button';
    btnAck.addEventListener('click', function () { if (btnAck.disabled) return; btnAck.disabled = true; ackTo(selected).catch(function (e) { ctx.say(e.message); }).then(function () { btnAck.disabled = false; }); });
    var btnAckLast = el('button', '', '确认当前读到最新'); btnAckLast.type = 'button';
    btnAckLast.addEventListener('click', function () { if (btnAckLast.disabled) return; btnAckLast.disabled = true; ackTo(lastId).catch(function (e) { ctx.say(e.message); }).then(function () { btnAckLast.disabled = false; }); });
    var btnReplay = el('button', '', '从游标回放'); btnReplay.type = 'button';
    btnReplay.addEventListener('click', async function () {
      var r = await rt('replay ' + consumer + ' ' + filterSel.value + ' 200');
      if (!r.ok) throw Error('回放不可用：' + (r.err || '命令未提供'));
      var list = jsonLines(r.out);
      vl.set(list);
      infoOut.textContent = '回放 ' + list.length + ' 条（自上次确认游标之后）。' + (/^GAP$/m.test(r.out) ? '游标已被轮换，存在缺口。' : '');
      ctx.say('回放完成');
    });
    var btnClear = el('button', '', '清空事件日志'); btnClear.type = 'button';
    btnClear.addEventListener('click', async function () {
      if (!confirm('清空事件日志和读取游标？此操作不可撤销。')) return;
      var r = await rt('journal-clear');
      if (!r.ok) throw Error('清空失败：' + (r.err || '命令不可用'));
      selected = ''; vl.set([]); renderCursor(''); ctx.say('事件日志已清空');
    });
    var btnStats = el('button', '', '存储与消费者'); btnStats.type = 'button';
    btnStats.addEventListener('click', async function () {
      var s = await rt('journal-stats'), c = await rt('consumers');
      var lines = [];
      if (s.ok) { var o = kv(s.out); lines.push('日志行数 ' + (o.JOURNAL_LINES || '未知') + ' · 字节 ' + (o.JOURNAL_BYTES || '未知') + ' · 轮换 ' + (o.ROTATIONS || '0')); }
      else lines.push('日志统计不可用：' + (s.err || '命令未提供'));
      if (c.ok) lines.push('消费者：' + (c.out.replace(/\n/g, ' · ') || '无'));
      infoOut.textContent = lines.join('\n');
    });
    var autoBtn = el('button', '', '开启每 10 秒刷新'); autoBtn.type = 'button';
    autoBtn.addEventListener('click', function () {
      if (autoBtn.dataset.on === '1') { autoBtn.dataset.on = '0'; auto.stop(); autoBtn.textContent = T('开启每 10 秒刷新'); }
      else { autoBtn.dataset.on = '1'; auto.start(); autoBtn.textContent = T('停止自动刷新'); }
    });
    filterSel.addEventListener('change', function () { load(false); });
    box.append(
      note('事件日志按类型分页读取。确认只推进本机 WebUI 的读取游标，不会删除事件；清空日志同时清除全部消费者游标。读取或回放时若游标已被轮换，会提示缺口。'),
      kindWrap,
      line(btnRefresh, btnAck, btnAckLast, btnReplay, btnStats, btnClear, autoBtn),
      curOut, infoOut, listBox
    );
    load(false).catch(function (e) { ctx.say(e.message); });
  });

  /* ---------------- 2. 运行模式与降级 ---------------- */
  register('modes13', '运行模式与降级', '切换只读、观察、演示等模式并查看降级原因', function (box, ctx) {
    var modes = [
      ['normal', '正常', '按现有规则自动控制 USB 调试。'],
      ['observe', '仅记录', '保留监听并记录事件，不修改系统设置。'],
      ['readonly', '只读', '禁止控制与配置写入，仅查询。'],
      ['manual', '手动', '暂停自动控制，允许手动操作。'],
      ['maintenance', '维护', '暂停监听，便于升级或排障。'],
      ['safe', '安全', '监听生效时保持 USB 调试关闭。'],
      ['eco', '省电', '延长兜底检查间隔，减少唤醒。'],
      ['compat', '兼容', '跳过合并事件监听，使用兼容事件读取。'],
      ['demo', '演示', '隔离演示，不控制真实设备。'],
      ['diagnostic', '诊断', '增加诊断日志与更密集的检查。']
    ];
    var sel = document.createElement('select'); sel.id = 'mode13';
    modes.forEach(function (m) { var o = document.createElement('option'); o.value = m[0]; o.textContent = T(m[1]); sel.append(o); });
    var info = readout('modeInfo13'), statusOut = readout('modeStatus13');
    var desc = note('');
    function showDesc() { var m = modes.filter(function (x) { return x[0] === sel.value; })[0]; desc.textContent = m ? T(m[2]) : ''; }
    sel.addEventListener('change', showDesc);
    var btnRefresh = el('button', '', '刷新模式'); btnRefresh.type = 'button';
    btnRefresh.addEventListener('click', async function () {
      var r = await call('mode-get'); if (!r.ok) throw Error('读取模式失败：' + (r.err || '命令不可用'));
      var cur = r.out.split(/\s+/)[0] || 'normal';
      if (modes.some(function (m) { return m[0] === cur; })) { sel.value = cur; showDesc(); }
      info.textContent = '当前模式：' + cur;
      var s = await rt('status'), p = await rt('preflight');
      var lines = [];
      if (s.ok) { var o = kv(s.out); lines.push('事件模式 ' + (o.EVENT_MODE || '未知') + ' · 监听 ' + (o.WATCHER === '1' ? '运行中' : o.WATCHER === '0' ? '未运行' : '未知') + ' · 健康分 ' + (o.HEALTH_SCORE || '未知')); }
      if (p.ok) { var q = kv(p.out); lines.push('预检 ' + (q.PREFLIGHT || '未知') + ' · 安装 ' + (q.INSTALL || '未知') + ' · 管理器 ' + (q.MANAGER || '未知') + ' · SELinux ' + (q.SELINUX || '未知')); }
      if (!s.ok && !p.ok) lines.push('诊断命令不可用：' + (s.err || '命令未提供'));
      statusOut.textContent = lines.join('\n');
    });
    var btnApply = el('button', '', '切换模式'); btnApply.type = 'button';
    btnApply.addEventListener('click', async function () {
      var target = sel.value;
      if (!confirm('切换到「' + T(sel.options[sel.selectedIndex].textContent) + '」会改变自动控制行为，并可能结束临时会话。继续？')) return;
      var r = await call('mode-set ' + target);
      if (!r.ok) throw Error('切换失败：' + (r.err || '命令不可用'));
      info.textContent = '已请求切换到 ' + target + '：' + (r.out || 'OK');
      ctx.say('模式切换已提交，请刷新核对');
      btnRefresh.click();
      await new Promise(function (resolve) { setTimeout(resolve, 120); });
    });
    var btnRules = el('button', '', '打开连接规则'); btnRules.type = 'button';
    btnRules.addEventListener('click', function () { H.jump('rules'); });
    box.append(
      note('模式决定监听与规则是否执行。只读、观察、维护和演示会暂停部分控制；切换前请结束临时会话和无线定时。旧版 operation 面板仍保留。'),
      (function () { var w = el('label', 'sx'); w.append(el('span', '', '目标模式'), sel); return w; })(),
      desc,
      line(btnRefresh, btnApply, btnRules),
      info, statusOut
    );
    showDesc();
    btnRefresh.onclick();
  });

  /* ---------------- 3. 高级动作链（rules13 契约） ---------------- */
  function labeled(text, node) { var l = el('label', 'sx'); l.append(el('span', '', text), node); return l; }
  function mkSelect(id, options, value) {
    var s = document.createElement('select'); s.id = id;
    options.forEach(function (o) { var opt = document.createElement('option'); opt.value = String(o[0]); opt.textContent = T(String(o[1])); s.append(opt); });
    if (value != null) s.value = String(value);
    return s;
  }
  function mkInput(id, type, attrs) {
    var i = document.createElement('input'); i.id = id; i.type = type || 'text';
    Object.keys(attrs || {}).forEach(function (k) { i.setAttribute(k, attrs[k]); });
    return i;
  }
  function btn13(text, fn, ctx) {
    var b = el('button', '', text); b.type = 'button';
    b.addEventListener('click', function () {
      if (b.disabled) return;
      b.disabled = true;
      Promise.resolve().then(function () { return fn(b); }).catch(function (e) { ctx.say(e && e.message ? e.message : e); }).then(function () { if (b.isConnected) b.disabled = false; });
    });
    return b;
  }
  // 把记录行解析成对象：支持 `KEY value KEY2 value2` 和 `KEY=value`。
  function recordKV(line) {
    var o = {}, m = String(line).trim().split(/\s+/), i = 0;
    while (i < m.length) {
      var t = m[i];
      if (t.indexOf('=') > 0) { var p = t.indexOf('='); o[t.slice(0, p)] = t.slice(p + 1); i++; }
      else if (i + 1 < m.length) { o[t] = m[i + 1]; i += 2; }
      else { o[t] = ''; i++; }
    }
    return o;
  }
  function ruleList(r, kind) {
    if (!r.ok) return [];
    return String(r.out || '').split('\n').filter(Boolean).map(recordKV).filter(function (o) { return o.kind === kind && o.id; }).sort(function (a, b) { return (Number(a.order) || 0) - (Number(b.order) || 0); });
  }
  register('chains13', '高级动作链', '条件分支、间隔、重试与固定安全动作', function (box, ctx) {
    var triggers = [['plug', '插线'], ['unplug', '拔线'], ['blocked', '被拦截'], ['corrected', '已纠正'], ['failed', '执行失败'], ['expired', '到期'], ['developer', '开发者选项变化'], ['radio', '无线调试变化'], ['scene', '进入场景']];
    var listOut = readout('chainsList13'), form = {}, current = '';
    var trigSel = mkSelect('chTrig13', triggers, 'plug');
    var enSel = mkSelect('chEn13', [['1', '启用'], ['0', '暂停']], '1');
    var onceSel = mkSelect('chOnce13', [['always', '每次'], ['plug', '每次连接'], ['boot', '每次开机'], ['day', '每天']], 'always');
    var condIn = mkInput('chCond13', 'text', { placeholder: '如 usb=1,battery<=20 或 -', maxlength: 240, autocomplete: 'off' });
    var actsIn = mkInput('chActs13', 'text', { placeholder: 'log_alert 或带 if 条件与分支', maxlength: 300, autocomplete: 'off' });
    var optsIn = mkInput('chOpts13', 'text', { placeholder: 'retry:2,backoff:5,interval:60', maxlength: 240, autocomplete: 'off' });
    var nameIn = mkInput('chName13', 'text', { placeholder: '动作链名称（可选）', maxlength: 40, autocomplete: 'off' });
    var noteIn = mkInput('chNote13', 'text', { placeholder: '备注（可选）', maxlength: 120, autocomplete: 'off' });
    var gapIn = mkInput('chGap13', 'number', { min: '0', max: '86400', value: '0' });
    var fromIn = mkInput('chFrom13', 'text', { placeholder: 'YYYYMMDD-HH:MM 或 -', maxlength: 20, autocomplete: 'off' });
    var untilIn = mkInput('chUntil13', 'text', { placeholder: 'YYYYMMDD-HH:MM 或 -', maxlength: 20, autocomplete: 'off' });
    var testEvent = mkSelect('chTestEvent13', triggers, 'plug');
    var testDate = mkInput('chTestDate13', 'date', {});
    var testTime = mkInput('chTestTime13', 'time', { value: '12:00' });
    var testOut = readout('chTestOut13');
    // resetForm：结束当前工作或清理旧状态。检查操作针对的是页面、临时数据还是持久配置。
    function resetForm() { current = ''; trigSel.value = 'plug'; enSel.value = '1'; onceSel.value = 'always'; gapIn.value = '0'; condIn.value = ''; actsIn.value = 'log'; optsIn.value = ''; nameIn.value = ''; noteIn.value = ''; fromIn.value = ''; untilIn.value = ''; ctx.say(''); }
    function fill(o) {
      current = o.id || '';
      trigSel.value = o.TRIG || o.trig || 'plug'; enSel.value = String(o.ENABLED != null ? o.ENABLED : (o.enabled || '1'));
      onceSel.value = o.ONCE || o.once || 'always'; gapIn.value = String(o.GAP != null ? o.GAP : (o.gap || 0));
      condIn.value = (o.COND || o.cond) === '-' ? '' : (o.COND || o.cond || '');
      actsIn.value = o.ACTIONS || o.actions || ''; optsIn.value = (o.OPTS || o.opts) === '-' ? '' : (o.OPTS || o.opts || '');
      nameIn.value = o.NAME || o.name || ''; noteIn.value = o.NOTE || o.note || '';
      fromIn.value = (o.FROM || o.from) === '-' ? '' : (o.FROM || o.from || '');
      untilIn.value = (o.UNTIL || o.until) === '-' ? '' : (o.UNTIL || o.until || '');
      ctx.say(current ? '正在编辑 ' + current : '正在新建动作链');
    }
    // load：从已有来源取得数据。空值可能意味着尚未配置，也可能是来源暂时不可用。
    async function load() {
      var r = await r13('rule-list'), rows = ruleList(r, 'chain');
      if (!r.ok) { listOut.textContent = '动作链列表不可用：' + (r.err || '命令未提供'); return; }
      listOut.textContent = rows.length ? rows.map(function (o, i) { return (i + 1) + '. ' + (o.id) + ' · ' + (o.name || o.id) + ' · ' + (o.enabled === '1' ? '已启用' : '已暂停'); }).join('\n') : '还没有动作链';
    }
    // loadOne：从已有来源取得数据。空值可能意味着尚未配置，也可能是来源暂时不可用。
    async function loadOne(id) {
      var r = await r13('chain-get ' + id);
      if (!r.ok) throw Error('读取动作链失败：' + (r.err || '命令不可用'));
      fill(kv(r.out));
    }
    var listBox = el('div', 'readout'); listBox.id = 'chainPick13';
    async function pick() {
      var r = await r13('rule-list'), rows = ruleList(r, 'chain');
      listBox.replaceChildren();
      if (!r.ok) { listBox.textContent = '动作链列表不可用：' + (r.err || '命令未提供'); return; }
      if (!rows.length) { listBox.textContent = '还没有动作链'; return; }
      rows.forEach(function (o) {
        var row = el('div', 'local-entry'); row.append(el('span', '', o.id + ' · ' + (o.name || o.id) + (o.enabled === '1' ? ' · 已启用' : ' · 已暂停')));
        row.append(btn13('编辑', async function () { await loadOne(o.id); }, ctx));
        listBox.append(row);
      });
    }
    var btnLoad = btn13('刷新列表', async function () { await load(); await pick(); }, ctx);
    var btnSave = btn13('保存动作链', async function () {
      var acts = actsIn.value.trim();
      if (!acts) throw Error('请填写动作（如 log、alert、lock 或条件分支）');
      if (!/^[a-z0-9_.,:+<>=!_\- ]+$/i.test(acts)) throw Error('动作只允许固定安全动作及条件/分支标记');
      var gap = Number(gapIn.value);
      if (!Number.isInteger(gap) || gap < 0 || gap > 86400) throw Error('冷却必须是 0–86400 的整数');
      if (!confirm('保存动作链？包含关闭无线或锁定 USB 的动作可能立即影响调试。')) return;
      var keys = ['trig=' + trigSel.value, 'enabled=' + enSel.value, 'gap=' + gap, 'once=' + onceSel.value,
        'cond=' + (condIn.value.trim() || '-'), 'actions=' + acts, 'opts=' + (optsIn.value.trim() || '-'),
        'name=' + (nameIn.value.trim().replace(/\s+/g, '_').slice(0, 40) || '-'),
        'note=' + (noteIn.value.trim().replace(/\s+/g, '_').slice(0, 120) || '-'),
        'from=' + (fromIn.value.trim() || '-'), 'until=' + (untilIn.value.trim() || '-')];
      if (current) keys.unshift('id=' + current);
      var r = await r13('chain-set ' + keys.join(' '));
      if (!r.ok) throw Error('保存失败：' + (r.err || '命令不可用'));
      var o = kv(r.out); if (o.ID) current = o.ID;
      ctx.say(o.CREATED === '1' ? '动作链已创建' : '动作链已更新');
      await load(); await pick();
    }, ctx);
    var btnDelete = btn13('删除当前动作链', async function () {
      if (!current) throw Error('请先选择要删除的动作链');
      if (!confirm('删除动作链 ' + current + '？')) return;
      var r = await r13('chain-delete ' + current);
      if (!r.ok) throw Error('删除失败：' + (r.err || '命令不可用'));
      resetForm(); await load(); await pick(); ctx.say('已删除');
    }, ctx);
    var btnCheck = btn13('检查循环与冲突', async function () {
      var r = await r13('chain-check');
      if (!r.ok) throw Error('检查不可用：' + (r.err || '命令不可用'));
      var o = kv(r.out);
      testOut.textContent = '有效 ' + (o.VALID === '1' ? '是' : '否') + ' · 数量 ' + (o.COUNT || '0') + (o.ERRORS && o.ERRORS !== '-' ? '\n错误 ' + o.ERRORS : '') + (o.LOOPS && o.LOOPS !== '-' ? '\n循环 ' + o.LOOPS : '') + (o.CONFLICTS && o.CONFLICTS !== '-' ? '\n冲突 ' + o.CONFLICTS : '');
    }, ctx);
    var btnTest = btn13('试算事件', async function () {
      var args = testEvent.value + (testDate.value ? ' ' + testDate.value.replace(/-/g, '') : '') + (testTime.value ? ' ' + testTime.value : '');
      var r = await r13('chain-test ' + args);
      if (!r.ok) throw Error('试算失败：' + (r.err || '命令不可用'));
      testOut.textContent = r.out || '（无匹配）';
    }, ctx);
    var btnReset = btn13('清空表单', async function () { resetForm(); }, ctx);
    box.append(
      note('动作链只允许固定安全动作，不执行任意命令。新后端以 14 字段保存条件、分支与重试，旧 5 字段记录仍可读取；修改前请先确认当前模式允许写入。'),
      h3('已保存动作链'), line(btnLoad, btnCheck), listOut, listBox,
      h3('编辑 / 新建'), line(btnSave, btnReset, btnDelete),
      labeled('触发事件', trigSel), labeled('启用', enSel), labeled('冷却（秒）', gapIn), labeled('执行频率', onceSel),
      labeled('条件（后缀表达式，逗号分隔；- 为无条件）', condIn),
      labeled('动作程序（如 log_alert_if<cond>.<then>.<else>_stop）', actsIn),
      labeled('选项（retry:2,backoff:5,maxdelay:120,stopok:1,interval:60,loopcheck:1）', optsIn),
      labeled('名称', nameIn), labeled('备注', noteIn), labeled('生效开始', fromIn), labeled('生效结束', untilIn),
      h3('试算'), labeled('事件', testEvent), labeled('日期（可选）', testDate), labeled('时间（可选）', testTime), line(btnTest), testOut
    );
    load().then(pick).catch(function (e) { ctx.say(e.message); });
  });

  /* ---------------- 4. 调度器、节假日与补执行 ---------------- */
  register('sched13', '调度与调休', '每周多时段、单次任务、节假日和错过补偿', function (box, ctx) {
    var listOut = readout('schedList13'), simOut = readout('schedSim13');
    var idIn = mkInput('schedId13', 'text', { placeholder: '留空自动编号', maxlength: 32, autocomplete: 'off' });
    var enSel = mkSelect('schedEn13', [['1', '启用'], ['0', '暂停']], '1');
    var kindSel = mkSelect('schedKind13', [['weekly', '每周'], ['once', '单次']], 'weekly');
    var winIn = mkInput('schedWin13', 'text', { placeholder: '12345:08:00-12:00,6W:22:00-06:00 或 20261225:09:00-10:00', maxlength: 400, autocomplete: 'off' });
    var exceptIn = mkInput('schedExcept13', 'text', { placeholder: '例外日期 20261225,20270101 或 -', maxlength: 240, autocomplete: 'off' });
    var actionSel = mkSelect('schedAction13', [['usb', '限制 USB'], ['wifi', '限制无线'], ['both', '限制两者'], ['lock', '锁定 USB'], ['log', '仅记录'], ['chain', '触发动作链（填编号）']], 'usb');
    var chainIn = mkInput('schedChain13', 'text', { placeholder: '动作链编号（动作选“触发动作链”时必填）', maxlength: 32, autocomplete: 'off' });
    var safeSel = mkSelect('schedSafe13', [['1', '安全限制'], ['0', '完整动作']], '1');
    var nameIn = mkInput('schedName13', 'text', { placeholder: '时段名称', maxlength: 40, autocomplete: 'off' });
    var noteIn = mkInput('schedNote13', 'text', { placeholder: '备注', maxlength: 120, autocomplete: 'off' });
    var skipSel = mkInput('schedSkipN13', 'number', { min: '0', max: '99', value: '1' });
    var shiftIn = mkInput('schedShift13', 'number', { min: '1', max: '1440', value: '30' });
    var testDate = mkInput('schedDate13', 'date', {});
    var testTime = mkInput('schedTime13', 'time', { value: '12:00' });
    var calText = el('textarea', 'backup-text'); calText.id = 'calText13'; calText.rows = 4; calText.spellcheck = false; calText.setAttribute('aria-label', '节假日与调休列表');
    var calOut = readout('calOut13');
    var currentId = '';
    // load：从已有来源取得数据。空值可能意味着尚未配置，也可能是来源暂时不可用。
    async function load() {
      var r = await r13('sched-list'), s = await r13('status'), c = await r13('calendar13-get'), o = await r13('sched-overlap');
      listOut.textContent = (r.ok ? (String(r.out || '').trim() || '还没有时段') : '时段列表不可用：' + (r.err || '命令未提供')) +
        '\n' + (o.ok ? '重叠检查：' + (String(o.out || '').trim() || 'COUNT=0') : '') + (s.ok ? '\n' + String(s.out).replace(/\n/g, ' · ') : '');
      calText.value = c.ok ? String(c.out || '').trim() : '';
      calOut.textContent = c.ok ? '节假日与调休已载入 ' + (c.out.split('\n').filter(Boolean).length) + ' 项' : '节假日读取不可用：' + (c.err || '命令未提供');
    }
    var btnLoad = btn13('刷新时段与日历', load, ctx);
    var btnSave = btn13('保存时段', async function () {
      var win = winIn.value.trim();
      if (!win) throw Error('请填写时段窗口');
      if (!/^[0-9WR:,:\- ]+$/.test(win)) throw Error('窗口格式无效，例如 12345:08:00-12:00');
      if (!confirm('保存时段？新的禁止时段可能立即关闭 USB 调试。')) return;
      var action = actionSel.value;
      if (action === 'chain') {
        var cid = chainIn.value.trim();
        if (!/^[A-Za-z0-9_.-]+$/.test(cid)) throw Error('请填写有效的动作链编号');
        action = 'chain:' + cid;
      }
      var keys = ['kind=' + kindSel.value, 'enabled=' + enSel.value, 'windows=' + win,
        'except=' + (exceptIn.value.trim() || '-'), 'action=' + action, 'safe=' + safeSel.value,
        'name=' + (nameIn.value.trim().replace(/\s+/g, '_').slice(0, 40) || '-'), 'note=' + (noteIn.value.trim().replace(/\s+/g, '_').slice(0, 120) || '-')];
      if (idIn.value.trim()) keys.unshift('id=' + idIn.value.trim());
      var r = await r13('sched-set ' + keys.join(' '));
      if (!r.ok) throw Error('保存失败：' + (r.err || '命令不可用'));
      var o = kv(r.out); if (o.ID) { currentId = o.ID; idIn.value = o.ID; }
      ctx.say(o.CREATED === '1' ? '已创建时段 ' + currentId : '时段已更新');
      await load();
    }, ctx);
    var btnDelete = btn13('删除时段', async function () {
      if (!currentId) throw Error('请先填写或选择时段编号');
      if (!confirm('删除时段 ' + currentId + '？')) return;
      var r = await r13('sched-delete ' + currentId);
      if (!r.ok) throw Error('删除失败：' + (r.err || '命令不可用'));
      currentId = ''; idIn.value = ''; await load(); ctx.say('时段已删除');
    }, ctx);
    var btnNext = btn13('计算下次运行', async function () {
      if (!currentId) throw Error('请先填写时段编号');
      var r = await r13('sched-next ' + currentId + (testDate.value ? ' ' + testDate.value.replace(/-/g, '') + ' ' + (testTime.value || '00:00') : ''));
      if (!r.ok) throw Error('下次运行不可用：' + (r.err || '命令不可用'));
      simOut.textContent = r.out;
    }, ctx);
    var btnSkip = btn13('跳过下次', async function () {
      if (!currentId) throw Error('请先填写时段编号');
      var r = await r13('sched-skip ' + currentId + ' ' + (Number(skipSel.value) || 1));
      if (!r.ok) throw Error('跳过失败：' + (r.err || '命令不可用'));
      simOut.textContent = r.out; await load();
    }, ctx);
    var btnShift = btn13('推迟下次', async function () {
      if (!currentId) throw Error('请先填写时段编号');
      var r = await r13('sched-postpone ' + currentId + ' ' + (Number(shiftIn.value) || 30));
      if (!r.ok) throw Error('推迟失败：' + (r.err || '命令不可用'));
      simOut.textContent = r.out; await load();
    }, ctx);
    var btnClear = btn13('清除跳过错峰', async function () {
      if (!currentId) throw Error('请先填写时段编号');
      var r = await r13('sched-clear ' + currentId);
      if (!r.ok) throw Error('清除失败：' + (r.err || '命令不可用'));
      simOut.textContent = r.out; await load();
    }, ctx);
    var btnTest = btn13('试算日期与时刻', async function () {
      if (!/^\d{4}-\d{2}-\d{2}$/.test(testDate.value) || !/^\d{2}:\d{2}$/.test(testTime.value)) throw Error('请选择日期和时间');
      var r = await r13('sched-test ' + testDate.value.replace(/-/g, '') + ' ' + testTime.value);
      if (!r.ok) throw Error('试算不可用：' + (r.err || '命令不可用'));
      simOut.textContent = r.out;
    }, ctx);
    var btnCalSave = btn13('保存节假日与调休', async function () {
      var pairs = calText.value.split(/\s+/).filter(Boolean);
      if (!pairs.length) throw Error('请填写至少一项，如 20261225:rest');
      if (pairs.length > 128 || pairs.some(function (p) { return !/^20\d{6}:(rest|work|skip)$/.test(p); })) throw Error('格式应为 YYYYMMDD:rest 或 YYYYMMDD:work');
      if (!confirm('保存 ' + pairs.length + ' 个特殊日期？')) return;
      var r = await r13('calendar13-set ' + pairs.join(' '));
      if (!r.ok) throw Error('保存失败：' + (r.err || '命令不可用'));
      var o = kv(r.out); ctx.say('已保存 ' + (o.COUNT || pairs.length) + ' 个日期'); await load();
    }, ctx);
    var btnCalTest = btn13('查询某天类型', async function () {
      if (!/^\d{4}-\d{2}-\d{2}$/.test(testDate.value)) throw Error('请选择日期');
      var r = await r13('calendar13-test ' + testDate.value.replace(/-/g, ''));
      if (!r.ok) throw Error('查询不可用：' + (r.err || '命令不可用'));
      calOut.textContent = r.out;
    }, ctx);
    var catchIn = mkInput('catch13', 'number', { min: '0', max: '120', value: '0' });
    var catchOut = readout('catchOut13');
    var btnCatch = btn13('读取 / 保存补执行', async function () {
      var g = await r13('catchup-get');
      if (!g.ok) { catchOut.textContent = '补执行设置读取不可用：' + (g.err || '后端未提供 catchup-get；补执行由监听在规则内按错过时段处理'); return; }
      if (!catchIn.dataset.saving) { var m = /(\d+)/.exec(g.out); if (m) catchIn.value = m[1]; catchIn.dataset.saving = '1'; ctx.say('已载入补执行设置，再次点击保存'); return; }
      var s = await r13('catchup-set ' + (Number(catchIn.value) || 0));
      if (!s.ok) throw Error('保存失败：' + (s.err || '命令不可用'));
      catchOut.textContent = '补执行已保存：' + s.out;
    }, ctx);
    box.append(
      note('调度支持每周多时段、跨午夜、单次任务、节假日与调休（W 调休工作日、R 休息日）及例外日期。丢弃的时段可在下次运行前跳过或推迟；补执行只对安全限制生效，不补开调试。'),
      h3('时段列表'), line(btnLoad), listOut,
      h3('编辑时段'), line(btnSave, btnDelete, btnNext, btnSkip, btnShift, btnClear),
      labeled('时段编号（编辑/删除时填写）', idIn), labeled('启用', enSel), labeled('类型', kindSel),
      labeled('窗口（周/日期:起-止，逗号分隔）', winIn), labeled('例外日期', exceptIn),
      labeled('动作', actionSel), labeled('动作链编号', chainIn), labeled('仅安全限制', safeSel), labeled('名称', nameIn), labeled('备注', noteIn),
      labeled('跳过次数', skipSel), labeled('推迟分钟', shiftIn),
      h3('试算与下次运行'), labeled('日期', testDate), labeled('时间', testTime), line(btnTest), simOut,
      h3('节假日与调休'), calText, line(btnCalSave, btnCalTest), calOut,
      h3('错过补偿'), labeled('补执行时限（分钟，0 关闭）', catchIn), line(btnCatch), catchOut
    );
    var now = new Date(); testDate.value = [now.getFullYear(), String(now.getMonth() + 1).padStart(2, '0'), String(now.getDate()).padStart(2, '0')].join('-');
    load().catch(function (e) { ctx.say(e.message); });
  });

  /* ---------------- 7. 规则沙箱与时间线模拟 ---------------- */
  register('sandbox13', '规则沙箱', '只读模拟写入失败、监听退出和规则组合', function (box, ctx) {
    var out = readout('sandboxOut13'), localOut = readout('sandboxLocal13');
    var fields = [
      ['usb', '数据线', [['1', '已连接'], ['0', '未连接']], '1'],
      ['adb', 'USB 调试', [['0', '关闭'], ['1', '开启']], '0'],
      ['dev', '开发者选项', [['0', '关闭'], ['1', '开启']], '1'],
      ['wifi', '无线调试', [['0', '关闭'], ['1', '开启']], '0'],
      ['locked', '锁屏', [['0', '否'], ['1', '是']], '0'],
      ['battery', '电量 %', null, '80'],
      ['temp', '电池温度 ℃', null, '30'],
      ['charge', '正在充电', [['1', '是'], ['0', '否'], ['unknown', '未知']], '1'],
      ['weekday', '星期', [['1', '一'], ['2', '二'], ['3', '三'], ['4', '四'], ['5', '五'], ['6', '六'], ['7', '日']], '1'],
      ['minute', '分钟（0-1439）', null, '720'],
      ['date', '日期 YYYYMMDD', null, '20261224'],
      ['user', '前台用户编号', null, '0'],
      ['pkg', '前台包名', null, 'com.example.app'],
      ['link', '连接类型', [['data', '数据'], ['charger', '充电器'], ['unknown', '未知']], 'data'],
      ['vpn', 'VPN', [['0', '否'], ['1', '是']], '0'],
      ['cell', '移动网络', [['0', '否'], ['1', '是']], '0'],
      ['wlan', 'Wi-Fi', [['0', '否'], ['1', '是']], '1'],
      ['hotspot', '热点', [['0', '否'], ['1', '是']], '0'],
      ['flight', '飞行模式', [['0', '否'], ['1', '是']], '0'],
      ['saver', '省电模式', [['0', '否'], ['1', '是']], '0'],
      ['dnd', '勿扰', [['0', '否'], ['1', '是']], '0'],
      ['headset', '耳机', [['0', '否'], ['1', '是']], '0'],
      ['game', '游戏', [['0', '否'], ['1', '是']], '0'],
      ['cast', '投屏', [['0', '否'], ['1', '是']], '0'],
      ['bt', '蓝牙', [['0', '否'], ['1', '是']], '0'],
      ['boot', '已启动完成', [['1', '是'], ['0', '否']], '1'],
      ['unlocked', '已解锁', [['1', '是'], ['0', '否']], '1'],
      ['writefail', '写入失败', [['0', '正常'], ['1', '模拟失败']], '0'],
      ['listenerexit', '监听退出', [['0', '运行'], ['1', '模拟退出']], '0']
    ];
    var inputs = {};
    var rows = fields.map(function (f) {
      var node;
      if (f[2]) node = mkSelect('sb_' + f[0], f[2], f[3]);
      else node = mkInput('sb_' + f[0], 'text', { value: f[3], maxlength: 40, autocomplete: 'off' });
      inputs[f[0]] = node;
      return labeled(f[1], node);
    });
    function collect() {
      var args = [];
      fields.forEach(function (f) {
        var v = String(inputs[f[0]].value || '').trim();
        if (v !== '') args.push(f[0] + '=' + encodeURIComponent(v));
      });
      return args;
    }
    async function runSandbox() {
      var args = collect();
      var r = await r13('sandbox-run ' + args.join(' '));
      if (!r.ok) {
        out.textContent = 'rules13 沙箱不可用：' + (r.err || '后端未提供 sandbox-run');
        await localFallback();
        return;
      }
      var o = kv(r.out);
      out.textContent = [
        '目标关闭 USB：' + (o.USB_STOP === '1' ? '是' : '否') + ' · 关闭无线：' + (o.WIFI_STOP === '1' ? '是' : '否'),
        '原因：' + (o.REASON || '无') + ' · 场景：' + (o.SCENE || '无') + ' · 时段：' + (o.WINDOW || '无') + ' · 预设：' + (o.PRESET || '无'),
        '用户规则：' + (o.USER || '无') + ' · 组合：' + (o.GROUP || '无') + ' · 嵌套：' + (o.NESTED || '无') + ' · 调度：' + (o.SCHED || '无'),
        '动作链：' + (o.CHAIN_MATCH || '无') + (o.CHAIN_RETRY ? ' · 重试 ' + o.CHAIN_RETRY : ''),
        '写入：' + (o.WRITE || '未知') + ' · 监听：' + (o.LISTENER || '未知') + ' · 系统写入次数：' + (o.SYSTEM_WRITES || '0'),
        '（沙箱只读，不修改系统设置）'
      ].join('\n');
    }
    async function localFallback() {
      try {
        var p = await call('policy-status');
        if (!p.ok) { localOut.textContent = '旧规则读取也不可用，无法本地试算。'; return; }
        var o = kv(p.out);
        var battery = Number(inputs.battery.value), minute = Number(inputs.minute.value);
        var low = Number(o.LOW || 0), full = Number(o.FULL || 0), quiet = o.QUIET_START && o.QUIET_START !== '-' && o.QUIET_END && o.QUIET_END !== '-';
        var batteryHit = (low > 0 && Number.isFinite(battery) && battery <= low) || (full === 1 && battery >= 100);
        function toMin(s) { var m = /^(\d\d):(\d\d)$/.exec(s || ''); return m ? Number(m[1]) * 60 + Number(m[2]) : -1; }
        var quietHit = quiet;
        if (quiet) {
          var a = toMin(o.QUIET_START), b = toMin(o.QUIET_END), t = ((minute % 1440) + 1440) % 1440;
          quietHit = a === b ? true : a < b ? (t >= a && t < b) : (t >= a || t < b);
        }
        var weekday = Number(inputs.weekday.value);
        var days = o.DAYS || 'all'; var dayHit = days === 'all' ? false : days === 'weekday' ? (weekday >= 1 && weekday <= 5) : (weekday === 6 || weekday === 7);
        var hit = o.LOGIC === 'both' ? batteryHit && dayHit : (batteryHit || dayHit);
        localOut.textContent = '本地旧规则试算（仅电量/定时/日期）：' +
          [batteryHit ? '电量触发' : '', quietHit ? '处于定时关闭时段' : '', dayHit ? '日期限制' : '', hit ? '电量与日期组合命中' : ''].filter(Boolean).join('、') || '本地旧规则未命中';
      } catch (e) { localOut.textContent = '本地试算失败：' + e.message; }
    }
    var btnRun = btn13('运行沙箱', runSandbox, ctx);
    var btnReset = btn13('恢复默认输入', async function () { fields.forEach(function (f) { inputs[f[0]].value = f[3]; }); out.textContent = ''; localOut.textContent = ''; ctx.say('已恢复默认输入'); }, ctx);
    box.append(
      note('沙箱使用输入值模拟规则裁决，不写入系统、不执行动作。可模拟写入失败和监听退出，确认失败时的兜底路径；结果仅用于排查。'),
      line(btnRun, btnReset),
      (function () { var w = el('div', 'sb-grid13'); rows.forEach(function (r) { w.append(r); }); return w; })(),
      h3('沙箱结果'), out, h3('旧规则本地试算'), localOut
    );
  });

  /* ---------------- 8. 系统能力与三态报告 ---------------- */
  register('caps13', '系统能力报告', '桥接能力、三态探测与降级说明', function (box, ctx) {
    function has(name) { try { return typeof window.ksu !== 'undefined' && window.ksu && typeof window.ksu[name] === 'function'; } catch (_) { return false; } }
    var caps = [
      ['执行桥接 ksu.exec', !!(window.ksu && typeof window.ksu.exec === 'function' || window.isolated14), window.isolated14 ? '隔离演示使用内存模拟接口' : '未检测到桥接时只能查看静态内容，命令按钮会提示不可用'],
      ['事件流 ksu.spawn', has('spawn'), '缺少时退回 1.5 秒轮询，无法实时监听线缆事件'],
      ['包管理 ksu.pm', has('pm'), '缺少时回退 pm list packages 命令'],
      ['文件接口 ksu.io', has('io'), '缺少时依赖 ctl.sh 的文件操作'],
      ['WebCrypto', !!(window.crypto && window.crypto.subtle), '缺少时整合加密备份不可用，只能导出明文 JSON'],
      ['TextEncoder / TextDecoder', typeof TextEncoder === 'function' && typeof TextDecoder === 'function', '缺少时分享码/编码写入不可用'],
      ['剪贴板', !!(navigator.clipboard && navigator.clipboard.writeText), '缺少时复制按钮会提示手动复制'],
      ['IntersectionObserver', typeof IntersectionObserver === 'function', '缺少时离屏暂停退化为仅隐藏时暂停'],
      ['ResizeObserver', typeof ResizeObserver === 'function', '缺少时导航指示器每次重新测量'],
      ['requestAnimationFrame', typeof requestAnimationFrame === 'function', '缺少时虚拟列表同步绘制'],
      ['BarcodeDetector', typeof window.BarcodeDetector === 'function', '缺少时二维码配对只能粘贴原文'],
      ['本地存储 Store11', !!window.Store11, '缺少时偏好无法保存'],
      ['fetch', typeof fetch === 'function', '缺少时更新检查不可用']
    ];
    var localBox = el('div', 'cap-list13');
    caps.forEach(function (c) {
      var row = el('div', 'cap-row13');
      row.append(el('span', 'row-title', c[0]), pill(c[1] ? '可用' : '不可用', c[1] ? 'on' : c[1] === false ? 'off' : 'warn'), el('span', 'row-desc', c[2]));
      localBox.append(row);
    });
    var probeOut = readout('probeOut13'), triOut = readout('probeTri13');
    var areaLabels = {
      PC_EVIDENCE: '当前电脑证据', PC_CONFIDENCE: '电脑识别可信度', KEYS_STATE: '授权密钥集合', KEYS_COUNT: '授权密钥数量',
      TEMP_AUTH_COUNT: '临时授权数量', TEMP_AUTH_NEXT: '临时授权到期', WRITER_HINT: 'ADB 写入线索', FILE_SESSION: '文件会话',
      TRANSFER_ACTIVITY: '传输活动', MULTI_WINDOW: '多窗口', PIP: '画中画', CLONE: '应用分身', RESUMED_USER: '前台用户',
      PROJECTION: '投屏', GAME: '游戏', HEADSET: '耳机', CABLE: '接口/供电', NOTIFY: '通知能力', CURRENT_USER: '当前用户', USERS_COUNT: '用户数量', SCOPE: '作用域'
    };
    function tri(v) {
      if (v === 'observed' || v === '1') return ['已观测', 'on'];
      if (v === 'absent' || v === '0') return ['未观测', 'off'];
      if (v === 'reported') return ['系统报告', 'on'];
      if (v === 'unknown' || v === '' || v == null) return ['未知', 'warn'];
      return [String(v), 'off'];
    }
    async function probes() {
      var r = await rt('probes');
      if (!r.ok) { probeOut.textContent = '三态探测不可用：' + (r.err || '命令未提供'); return; }
      var o = kv(r.out), frag = document.createDocumentFragment();
      var keys = Object.keys(o);
      if (!keys.length) { probeOut.textContent = '没有返回探测字段'; return; }
      var areaRows = [];
      keys.forEach(function (k) {
        if (areaLabels[k] && ['observed', 'absent', 'unknown', 'reported'].includes(o[k])) {
          var row = el('div', 'cap-row13'); var t = tri(o[k]);
          row.append(el('span', 'row-title', areaLabels[k]), pill(t[0], t[1]), el('span', 'row-desc', '来源值 ' + o[k]));
          frag.append(row);
        } else areaRows.push(k + '=' + o[k]);
      });
      probeOut.replaceChildren(frag);
      triOut.textContent = '其他探测字段：' + (areaRows.join(' · ') || '无') + '\n未知表示系统未提供、无权限或当前无法判断，不等于功能关闭。';
    }
    var btnProbe = btn13('刷新系统探测', probes, ctx);
    var btnKeysBase = btn13('记录授权密钥基准', async function () {
      if (!confirm('记录当前已授权电脑公钥集合的摘要（不保存密钥内容）？')) return;
      var r = await rt('keys-baseline');
      if (!r.ok) throw Error('无法记录基准：' + (r.err || '命令不可用'));
      ctx.say('密钥基准已保存'); await probes();
    }, ctx);
    var btnKeysCheck = btn13('检查授权密钥变化', async function () {
      var r = await rt('keys-check');
      if (!r.ok) throw Error('检查失败：' + (r.err || '命令不可用'));
      probeOut.textContent = r.out; await probes();
    }, ctx);
    var btnSources = btn13('检查事件来源', async function () {
      var r = await rt('sources');
      if (!r.ok) throw Error('来源检查不可用：' + (r.err || '命令未提供'));
      triOut.textContent = r.out;
    }, ctx);
    box.append(
      note('本机能力为三态：可用 / 不可用 / 未知。标记为不可用的能力会自动降级；未知表示系统未提供或无权读取，不代表关闭。系统限制的 10 类探测结果只用于说明，不保证绕过系统限制。'),
      h3('WebUI 与桥接能力'), localBox,
      h3('系统受限能力探测'), line(btnProbe, btnSources, btnKeysBase, btnKeysCheck), probeOut, triOut
    );
    probes().catch(function (e) { ctx.say(e.message); });
  });

  /* ---------------- 9. 诊断、资源与故障修复 ---------------- */
  register('diag13', '诊断与故障修复', '运行计数、资源、健康分、故障现场与修复', function (box, ctx) {
    var statusOut = readout('diagStatus13'), counterOut = readout('diagCounter13'), resOut = readout('diagRes13'), faultOut = readout('diagFault13');
    var faIn = mkInput('faultA13', 'text', { placeholder: '故障编号 A（f1…）', maxlength: 8, autocomplete: 'off' });
    var fbIn = mkInput('faultB13', 'text', { placeholder: '故障编号 B', maxlength: 8, autocomplete: 'off' });
    var repairSel = mkSelect('repairWhat13', [['config', '主配置'], ['watcher', '监听服务'], ['journal', '事件日志'], ['perms', '权限'], ['reader', '读取接口'], ['compat', '兼容模式']], 'config');
    // loadStatus：从已有来源取得数据。空值可能意味着尚未配置，也可能是来源暂时不可用。
    async function loadStatus() {
      var s = await rt('status'), v = await rt('services'), src = await rt('sources'), p = await rt('preflight'), h = await rt('health-score');
      var lines = [];
      if (s.ok) lines.push('状态：' + s.out.replace(/\n/g, ' · '));
      if (v.ok) lines.push('服务：' + v.out.replace(/\n/g, ' · '));
      if (src.ok) lines.push('来源：' + src.out.replace(/\n/g, ' · '));
      if (p.ok) lines.push('预检：' + p.out.replace(/\n/g, ' · '));
      if (h.ok) lines.push('健康：' + h.out.replace(/\n/g, ' · '));
      if (!s.ok && !v.ok) lines.push('诊断命令不可用：' + (s.err || '命令未提供'));
      statusOut.textContent = lines.join('\n');
    }
    // loadCounters：从已有来源取得数据。空值可能意味着尚未配置，也可能是来源暂时不可用。
    async function loadCounters() {
      var c = await rt('counters'), h = await rt('compat-status');
      var lines = [c.ok ? c.out : '计数不可用：' + (c.err || '命令未提供')];
      if (h.ok) lines.push('兼容：' + h.out.replace(/\n/g, ' · '));
      var o = c.ok ? kv(c.out) : {};
      lines.push('开销说明：唤醒 ' + (o.WAKES || '0') + ' 次、shell 调用 ' + (o.SHELL_CALLS || '0') + ' 次、设置读取 ' + (o.SETTINGS_READS || '0') + ' 次。计数用于排查，不代表实际耗电。');
      counterOut.textContent = lines.join('\n');
    }
    // loadResources：从已有来源取得数据。空值可能意味着尚未配置，也可能是来源暂时不可用。
    async function loadResources() {
      var r = await rt('resources'), h = await rt('resource-history');
      resOut.textContent = (r.ok ? r.out.replace(/\n/g, ' · ') : '资源不可用：' + (r.err || '命令未提供')) + (h.ok && h.out ? '\n历史采样（最近 ' + h.out.split('\n').filter(Boolean).length + ' 条）：\n' + h.out : '');
    }
    // loadFaults：从已有来源取得数据。空值可能意味着尚未配置，也可能是来源暂时不可用。
    async function loadFaults() {
      var r = await rt('faults');
      faultOut.textContent = r.ok ? (r.out || '暂无故障现场') : '故障现场不可用：' + (r.err || '命令未提供');
    }
    var btnStatus = btn13('刷新状态与预检', async function () { await loadStatus(); await loadCounters(); await loadResources(); ctx.say('诊断已刷新'); }, ctx);
    var btnReset = btn13('重置计数器', async function () {
      if (!confirm('清零运行计数器？不影响规则与日志。')) return;
      var r = await rt('counters-reset'); if (!r.ok) throw Error('重置失败：' + (r.err || '命令不可用')); await loadCounters(); ctx.say('计数器已重置');
    }, ctx);
    var btnSample = btn13('采样一次资源', async function () {
      var r = await rt('resource-sample'); if (!r.ok) throw Error('采样失败：' + (r.err || '命令不可用')); await loadResources(); ctx.say('已采样');
    }, ctx);
    var btnCompat = btn13('重新检测兼容模式', async function () {
      var r = await rt('compat-recheck'); if (!r.ok) throw Error('操作失败：' + (r.err || '命令不可用')); await loadCounters(); ctx.say('已请求下次空闲时重试');
    }, ctx);
    var btnFaults = btn13('读取故障现场', loadFaults, ctx);
    var btnCompare = btn13('对比两个故障', async function () {
      if (!/^f\d{1,2}$/.test(faIn.value.trim()) || !/^f\d{1,2}$/.test(fbIn.value.trim())) throw Error('请输入 f1…f20 形式的编号');
      var r = await rt('fault-compare ' + faIn.value.trim() + ' ' + fbIn.value.trim());
      if (!r.ok) throw Error('对比失败：' + (r.err || '命令不可用'));
      faultOut.textContent = r.out;
    }, ctx);
    var btnExport = btn13('导出脱敏故障', async function () {
      var r = await rt('faults-export'); if (!r.ok) throw Error('导出失败：' + (r.err || '命令不可用'));
      faultOut.textContent = r.out; ctx.say('故障已导出（仅脱敏代码）');
    }, ctx);
    var btnClear = btn13('清空故障现场', async function () {
      if (!confirm('清空最近 20 条故障现场？')) return;
      var r = await rt('faults-clear'); if (!r.ok) throw Error('清空失败：' + (r.err || '命令不可用')); await loadFaults(); ctx.say('已清空');
    }, ctx);
    var btnRepair = btn13('执行所选修复', async function () {
      var what = repairSel.value;
      if (!confirm('执行修复「' + what + '」？修复只做明确列出的安全操作，可能重启监听。')) return;
      var r = await rt('repair ' + what);
      if (!r.ok) throw Error('修复失败：' + (r.err || '命令不可用'));
      faultOut.textContent = r.out; ctx.say('修复结果：' + r.out); await loadStatus();
    }, ctx);
    box.append(
      note('诊断集中展示事件/唤醒计数、资源采样、健康分、故障现场和兼容状态。修复操作是显式调用，不会自动执行；健康分用于趋势参考，不是系统体检结论。'),
      line(btnStatus, btnReset, btnSample, btnCompat),
      h3('状态与服务'), statusOut, h3('资源与开销'), resOut, h3('计数与兼容'), counterOut,
      h3('故障现场'), line(btnFaults, btnExport, btnClear),
      labeled('故障 A', faIn), labeled('故障 B', fbIn), line(btnCompare), faultOut,
      h3('一键修复'), labeled('修复对象', repairSel), line(btnRepair)
    );
    loadStatus().then(loadCounters).then(loadResources).then(loadFaults).catch(function (e) { ctx.say(e.message); });
  });

  /* ---------------- 10. 日志、统计、筛选与存储 ---------------- */
  register('logs13', '日志检索与存储', '虚拟列表、筛选、统计、导出与存储占用', function (box, ctx) {
    var data = [], filtered = [], seq = 0, loading = false, filterFrame = 0;
    var issue = /failed|error|denied|retry=[1-9]|unknown|mismatch|switch_changed|异常|失败/i;
    var listBox = el('div', 'vlist13'); listBox.id = 'logsList13'; listBox.style.height = '46vh'; listBox.setAttribute('role', 'list'); listBox.setAttribute('aria-label', '日志列表'); listBox.tabIndex = 0;
    var sourceSel = mkSelect('logsSource13', [['global-log', '全局日志'], ['journal', '事件日志（runtime13）'], ['faults', '故障现场'], ['events', '执行历史'], ['links', '连接记录']], 'global-log');
    var classSel = mkSelect('logsClass13', [['', '全部'], ['issue', '异常'], ['MANUAL', '手动'], ['WATCH', '监听'], ['VERIFY', '纠正'], ['WIFI', '无线']], '');
    var queryIn = mkInput('logsQuery13', 'search', { placeholder: '搜索关键词', autocomplete: 'off' });
    var infoOut = readout('logsInfo13'), statsOut = readout('logsStats13');
    var vl = VirtualList(listBox, { rowH: 34, max: 500, render: function (row, item) { row.textContent = item; if (issue.test(item)) row.classList.add('sxBad'); } });
    function applyFilter() {
      var q = String(queryIn.value || '').trim().toLowerCase(), cls = classSel.value;
      filtered = [];
      for (var i = 0; i < data.length && filtered.length < 500; i++) {
        var line = data[i];
        if (q && line.toLowerCase().indexOf(q) < 0) continue;
        if (cls === 'issue' ? !issue.test(line) : cls && line.indexOf(cls) < 0) continue;
        filtered.push(line);
      }
      vl.set(filtered);
      infoOut.textContent = '匹配 ' + filtered.length + ' 条 / 共 ' + data.length + ' 条' + (filtered.length ? '（最多显示 500 条）' : '');
    }
    // scheduleFilter：处理场景或时间范围。注意星期、实际日期和跨午夜时段的区别。
    function scheduleFilter() {
      if (filterFrame) return;
      filterFrame = requestAnimationFrame(function () { filterFrame = 0; if (ctx.gen === gen) applyFilter(); });
    }
    function normalize(text, isJournal) {
      return String(text || '').replace(/\r/g, '').split('\n').filter(Boolean).map(function (line) {
        if (!isJournal) return line.length > 600 ? line.slice(0, 600) + '…' : line;
        var o; try { o = JSON.parse(line); } catch (_) { return line; }
        var t = o.time ? new Date(Number(o.time) * 1000).toLocaleString() : '';
        return (t ? t + ' · ' : '') + (o.event || '事件') + ' · ' + (o.id || '') + (o.usb != null ? ' · usb=' + o.usb : '') + (o.target != null ? ' · target=' + o.target : '');
      }).reverse();
    }
    // load：从已有来源取得数据。空值可能意味着尚未配置，也可能是来源暂时不可用。
    async function load(showToast) {
      if (loading) return; loading = true;
      var my = ++seq;
      try {
        var source = sourceSel.value, res;
        if (source === 'journal') res = await rt('journal-read ALL 300');
        else res = await call(source);
        if (my !== seq || ctx.gen !== gen) return;
        if (!res.ok) { infoOut.textContent = '读取失败：' + (res.err || '命令不可用'); data = []; applyFilter(); return; }
        data = normalize(res.out, source === 'journal');
        applyFilter();
        if (showToast) ctx.say('日志已刷新');
      } finally { loading = false; }
    }
    var btnRefresh = btn13('刷新日志', function () { return load(true); }, ctx);
    var autoCtl = autoLoop(ctx, listBox, function () { return load(false); }, 5000);
    var autoBtn = btn13('开启每 5 秒刷新', async function (b) {
      if (b.dataset.on === '1') { b.dataset.on = '0'; autoCtl.stop(); b.textContent = T('开启每 5 秒刷新'); }
      else { b.dataset.on = '1'; autoCtl.start(); b.textContent = T('停止自动刷新'); }
    }, ctx);
    var btnCopy = btn13('复制筛选结果', async function () {
      if (!filtered.length) throw Error('没有可复制的内容');
      await copyText(filtered.join('\n').slice(0, 200000), ctx);
    }, ctx);
    var btnDownload = btn13('下载文本', async function () {
      if (!filtered.length) throw Error('没有可下载的内容');
      if (download('adb13-logs-' + Date.now() + '.txt', filtered.join('\n'))) ctx.toast('已生成下载文件'); else ctx.toast('当前环境不支持下载，请复制文本');
    }, ctx);
    var btnStats = btn13('查看统计与存储', async function () {
      var j = await rt('journal-stats'), c = await rt('counters'), r = await rt('resources'), p = await call('perf-status'), t = await call('time-report');
      var lines = [];
      if (j.ok) lines.push('事件日志：' + j.out.replace(/\n/g, ' · '));
      if (p.ok) lines.push('性能与日志：' + p.out.split('\n').filter(function (l) { return /^(LOG_BYTES|FD_COUNT|OBSERVERS|MOD_KB|DATA_KB)=/.test(l); }).join(' · '));
      if (r.ok) lines.push('资源：' + r.out.replace(/\n/g, ' · '));
      if (c.ok) lines.push('运行计数：' + c.out.replace(/\n/g, ' · '));
      if (t.ok) lines.push('调试时长（日期 开启秒 观测秒）：\n' + (t.out || '暂无'));
      statsOut.textContent = lines.join('\n') || '统计不可用';
    }, ctx);
    queryIn.addEventListener('input', function () { clearTimeout(queryIn._t); queryIn._t = setTimeout(scheduleFilter, 150); });
    classSel.addEventListener('change', scheduleFilter);
    sourceSel.addEventListener('change', function () { load(false); });
    box.append(
      note('日志与事件列表使用虚拟滚动，最多保留 500 行；离开面板或页面进入后台时自动刷新会暂停。复制或导出前请检查隐私信息。'),
      line(labeled('来源', sourceSel), labeled('筛选', classSel), labeled('关键词', queryIn)),
      line(btnRefresh, autoBtn, btnCopy, btnDownload, btnStats),
      infoOut, listBox, h3('统计与存储占用'), statsOut
    );
    load(false).catch(function (e) { ctx.say(e.message); });
  });

  /* ---------------- 11. 本地 API、帮助与示例 ---------------- */
  register('api13', '本地 API 与示例', 'ctl.sh 命令索引、参数说明和复制', function (box, ctx) {
    var groups = [
      ['runtime13', '运行时事件与诊断', [
        ['runtime13 journal-read ALL 200', '读取最近 200 条事件（JSONL）'],
        ['runtime13 ack webui0 <事件ID>', '确认读取游标（不删除事件）'],
        ['runtime13 replay webui0 ALL 200', '从游标回放事件'],
        ['runtime13 probes', '系统受限能力三态探测'],
        ['runtime13 status', '事件模式、健康分与监听状态'],
        ['runtime13 counters', '事件/唤醒/shell/设置读写计数'],
        ['runtime13 resources', '监听进程资源占用'],
        ['runtime13 health-score', '健康评分与依据'],
        ['runtime13 preflight', '安装、版本、ABI、管理器与权限预检'],
        ['runtime13 faults', '最近 20 条故障现场'],
        ['runtime13 repair config', '修复主配置（需显式执行）'],
        ['runtime13 compat-status', '兼容学习状态']
      ]],
      ['rules13', '规则、调度、场景与沙箱', [
        ['rules13 status', '规则数量、默认场景与撤销栈'],
        ['rules13 chain-set trig=plug enabled=1 actions=log', '创建/更新动作链'],
        ['rules13 sched-set kind=weekly windows=12345:08:00-12:00 action=usb', '创建每周时段'],
        ['rules13 sched-test 20261225 12:00', '试算某日某时刻调度'],
        ['rules13 calendar13-set 20261225:rest', '设置节假日/调休'],
        ['rules13 rule-list', '列出动作链、时段与场景预设'],
        ['rules13 share-encode sched <id>', '生成规则分享码'],
        ['rules13 scene-center-get', '场景中心状态'],
        ['rules13 sandbox-run usb=1 adb=0 battery=20', '只读沙箱试算']
      ]],
      ['integrity13', '事务、备份与迁移', [
        ['integrity13 txn13-list', '列出配置事务'],
        ['integrity13 txn13-recover', '查看待恢复事务（只读）'],
        ['integrity13 backup13-list', '列出备份与摘要'],
        ['integrity13 backup13-verify <id>', '校验备份完整性'],
        ['integrity13 config13-list', '列出配置快照'],
        ['integrity13 config13-undo YES', '撤销最近配置更改'],
        ['integrity13 device13-detect', '检测设备型号与系统信息'],
        ['integrity13 module13-info', '模块版本、体积与路径'],
        ['integrity13 migrate13-diff <id>', '比较多用户迁移内容']
      ]],
      ['基础命令', '既有 ctl.sh 接口', [
        ['status', '读取 USB/ADB/监听状态'],
        ['mode-get', '读取运行模式'],
        ['events-read ALL', '读取旧版事件日志'],
        ['faults', '读取故障现场'],
        ['runtime', '模块运行时快照'],
        ['export-logs', '导出全局日志']
      ]]
    ];
    var out = el('div', 'api-list13');
    groups.forEach(function (g) {
      var sec = el('details', 'tools'); sec.open = true;
      sec.append(el('summary', '', g[0] + ' · ' + g[1]));
      g[2].forEach(function (item) {
        var row = el('div', 'local-entry');
        var code = el('code', 'api-cmd13', item[0]);
        row.append(code, el('span', 'row-desc', item[1]));
        row.append(btn13('复制', function () { return copyText(item[0], ctx); }, ctx));
        sec.append(row);
      });
      out.append(sec);
    });
    var ex = el('pre', 'readout');
    ex.textContent = 'cd /data/adb/modules/disable_adb_inte\nsh bin/ctl.sh runtime13 probes\nsh bin/ctl.sh rules13 status\nsh bin/ctl.sh rules13 sandbox-run usb=1 battery=20\nsh bin/ctl.sh mode-get';
    box.append(
      note('这些命令只在模块本机脚本中可用，不开放网络端口。手动执行命令可能改变系统设置，请先确认参数；WebUI 只提供复制与说明。'),
      out, h3('终端示例'), ex
    );
  });

  /* ---------------- 12. 备份、事务与多用户迁移 ---------------- */
  register('backup13', '备份与事务', '配置快照、事务回滚、备份与多用户迁移入口', function (box, ctx) {
    var txnOut = readout('txnOut13'), snapOut = readout('snapOut13'), backupOut = readout('backupOut13');
    var txnId = mkInput('txnId13', 'text', { placeholder: '事务编号', maxlength: 16, autocomplete: 'off' });
    var backupId = mkInput('backupId13', 'number', { placeholder: '备份编号', maxlength: 6 });
    var backupNote = mkInput('backupNote13', 'text', { placeholder: '备份备注（不含空格）', maxlength: 80, autocomplete: 'off' });
    var backupLock = mkSelect('backupLock13', [['off', '解除锁定'], ['on', '锁定']], 'on');
    var deviceName = mkInput('deviceName13', 'text', { placeholder: '设备档案名称', maxlength: 32, autocomplete: 'off' });
    // loadTxn：从已有来源取得数据。空值可能意味着尚未配置，也可能是来源暂时不可用。
    async function loadTxn() {
      var r = await i13('txn13-list'), p = await i13('txn13-recover');
      txnOut.textContent = (r.ok ? (r.out || '暂无事务记录') : '事务列表不可用：' + (r.err || '命令未提供')) + '\n' + (p.ok ? '待恢复：' + (p.out || '无') : '');
    }
    // loadSnap：从已有来源取得数据。空值可能意味着尚未配置，也可能是来源暂时不可用。
    async function loadSnap() {
      var r = await i13('config13-list');
      snapOut.textContent = r.ok ? (r.out || '暂无配置快照') : '配置快照不可用：' + (r.err || '命令未提供');
    }
    // loadBackup：处理某一时刻的数据副本，便于之后对照。副本可能含设备设置，分享前先检查。
    async function loadBackup() {
      var r = await i13('backup13-list'), h = await i13('backup13-history');
      backupOut.textContent = (r.ok ? (r.out || '暂无备份') : '备份列表不可用：' + (r.err || '命令未提供')) + '\n' + (h.ok && h.out ? '历史：\n' + h.out : '');
    }
    var btnTxn = btn13('刷新事务', loadTxn, ctx);
    var btnTxnRecover = btn13('恢复待处理事务', async function () {
      if (!txnId.value.trim()) throw Error('请填写事务编号');
      if (!confirm('回滚事务 ' + txnId.value.trim() + '？将替换相关配置文件。')) return;
      var r = await i13('txn13-recover ' + txnId.value.trim() + ' rollback YES');
      if (!r.ok) throw Error('恢复失败：' + (r.err || '命令不可用'));
      txnOut.textContent = r.out; await loadTxn(); ctx.say('事务已回滚');
    }, ctx);
    var btnTxnRollback = btn13('直接回滚事务', async function () {
      if (!txnId.value.trim()) throw Error('请填写事务编号');
      if (!confirm('回滚事务 ' + txnId.value.trim() + '？')) return;
      var r = await i13('txn13-rollback ' + txnId.value.trim() + ' YES');
      if (!r.ok) throw Error('回滚失败：' + (r.err || '命令不可用'));
      txnOut.textContent = r.out; await loadTxn(); ctx.say('已回滚');
    }, ctx);
    var btnSnap = btn13('刷新配置快照', loadSnap, ctx);
    var btnSnapCreate = btn13('立即保存配置快照', async function () {
      var r = await i13('config13-snapshot manual');
      if (!r.ok) throw Error('快照失败：' + (r.err || '命令不可用'));
      snapOut.textContent = r.out; await loadSnap(); ctx.say('快照已保存');
    }, ctx);
    var btnUndo = btn13('撤销配置更改', async function () {
      if (!confirm('撤销最近一次配置更改？')) return;
      var r = await i13('config13-undo YES'); if (!r.ok) throw Error('撤销失败：' + (r.err || '命令不可用')); await loadSnap(); ctx.say('已撤销');
    }, ctx);
    var btnRedo = btn13('重做配置更改', async function () {
      var r = await i13('config13-redo YES'); if (!r.ok) throw Error('重做失败：' + (r.err || '命令不可用')); await loadSnap(); ctx.say('已重做');
    }, ctx);
    var btnBackupList = btn13('刷新备份', loadBackup, ctx);
    var btnBackupCreate = btn13('创建手动备份', async function () {
      var noteText = backupNote.value.trim().replace(/\s+/g, '_').slice(0, 60);
      var r = await i13('backup13-create manual' + (noteText ? ' ' + noteText : ''));
      if (!r.ok) throw Error('创建失败：' + (r.err || '命令不可用'));
      backupOut.textContent = r.out; await loadBackup(); ctx.say('备份已创建');
    }, ctx);
    var btnBackupVerify = btn13('校验备份', async function () {
      if (!/^\d{1,6}$/.test(backupId.value.trim())) throw Error('请输入备份编号');
      var r = await i13('backup13-verify ' + backupId.value.trim()); if (!r.ok) throw Error('校验失败：' + (r.err || '命令不可用'));
      backupOut.textContent = r.out;
    }, ctx);
    var btnBackupRestore = btn13('恢复备份', async function () {
      if (!/^\d{1,6}$/.test(backupId.value.trim())) throw Error('请输入备份编号');
      if (!confirm('恢复备份 ' + backupId.value.trim() + '？将覆盖当前配置，建议先创建备份。')) return;
      var r = await i13('backup13-restore ' + backupId.value.trim() + ' YES'); if (!r.ok) throw Error('恢复失败：' + (r.err || '命令不可用'));
      backupOut.textContent = r.out; ctx.say('备份已恢复');
    }, ctx);
    var btnBackupLock = btn13('锁定 / 解锁备份', async function () {
      if (!/^\d{1,6}$/.test(backupId.value.trim())) throw Error('请输入备份编号');
      var r = await i13('backup13-lock ' + backupId.value.trim() + ' ' + backupLock.value); if (!r.ok) throw Error('操作失败：' + (r.err || '命令不可用'));
      backupOut.textContent = r.out; await loadBackup(); ctx.say('已更新锁定状态');
    }, ctx);
    var btnBackupPrune = btn13('清理过期备份', async function () {
      if (!confirm('按保留设置清理备份？被锁定的备份不会删除。')) return;
      var r = await i13('backup13-prune'); if (!r.ok) throw Error('清理失败：' + (r.err || '命令不可用'));
      backupOut.textContent = r.out; await loadBackup(); ctx.say('已清理');
    }, ctx);
    var btnDetect = btn13('检测当前设备', async function () {
      var r = await i13('device13-detect'); if (!r.ok) throw Error('检测失败：' + (r.err || '命令不可用'));
      backupOut.textContent = r.out;
    }, ctx);
    var btnDeviceCompare = btn13('比较设备档案', async function () {
      if (!deviceName.value.trim()) throw Error('请填写设备档案名称');
      var dname = deviceName.value.trim().replace(/\s+/g, '_');
      if (!/^[A-Za-z0-9_.\-\u4e00-\u9fff]{1,32}$/.test(dname)) throw Error('设备档案名只能包含文字、数字、下划线、点和连字符');
      var r = await i13('device13-compare ' + dname); if (!r.ok) throw Error('比较失败：' + (r.err || '命令不可用'));
      backupOut.textContent = r.out;
    }, ctx);
    var btnDeviceStore = btn13('保存为设备档案', async function () {
      if (!deviceName.value.trim()) throw Error('请填写设备档案名称');
      var dname = deviceName.value.trim().replace(/\s+/g, '_');
      if (!/^[A-Za-z0-9_.\-\u4e00-\u9fff]{1,32}$/.test(dname)) throw Error('设备档案名只能包含文字、数字、下划线、点和连字符');
      var r = await i13('device13-store ' + dname); if (!r.ok) throw Error('保存失败：' + (r.err || '命令不可用'));
      backupOut.textContent = r.out; ctx.say('设备档案已保存');
    }, ctx);
    var btnOpenBackup = el('button', '', '打开整合备份（加密/多用户）'); btnOpenBackup.type = 'button';
    btnOpenBackup.addEventListener('click', function () { var b = $('btnExportBackup'); if (b) b.click(); ctx.say('已打开备份窗口，导入加密备份时请填写密码'); });
    var btnOpenImport = el('button', '', '打开导入恢复'); btnOpenImport.type = 'button';
    btnOpenImport.addEventListener('click', function () { var b = $('btnImportBackup'); if (b) b.click(); });
    var btnModule = btn13('查看模块信息', async function () {
      var i = await i13('module13-info'), f = await i13('module13-files');
      backupOut.textContent = (i.ok ? i.out : '模块信息不可用：' + (i.err || '')) + '\n' + (f.ok ? f.out : '');
    }, ctx);
    var btnCacheDry = btn13('检查可清理缓存', async function () {
      var r = await i13('module13-cache-clear'); if (!r.ok) throw Error('检查失败：' + (r.err || '命令不可用'));
      backupOut.textContent = r.out + '\n如需清理请再次确认后点击「清理缓存」。';
    }, ctx);
    var btnCacheClear = btn13('清理缓存', async function () {
      if (!confirm('清理临时缓存？不会删除配置、名单、规则和日志。')) return;
      var r = await i13('module13-cache-clear YES'); if (!r.ok) throw Error('清理失败：' + (r.err || '命令不可用'));
      backupOut.textContent = r.out; ctx.say('缓存已清理');
    }, ctx);
    box.append(
      note('事务与配置快照由模块后端提供，不支持跨文件原子性承诺；中断后请先查看待恢复事务再决定回滚。加密备份和多用户迁移继续使用原备份窗口，迁移前请先核对差异与设备兼容性。'),
      h3('整合备份与多用户迁移'), line(btnOpenBackup, btnOpenImport),
      h3('配置事务'), line(btnTxn), labeled('事务编号', txnId), line(btnTxnRecover, btnTxnRollback), txnOut,
      h3('配置快照'), line(btnSnap, btnSnapCreate, btnUndo, btnRedo), snapOut,
      h3('备份管理'), line(btnBackupList), labeled('备份编号', backupId), labeled('备份备注', backupNote), labeled('锁定操作', backupLock), line(btnBackupCreate, btnBackupVerify, btnBackupRestore, btnBackupLock, btnBackupPrune), backupOut,
      h3('设备档案与模块'), labeled('设备档案名', deviceName), line(btnDetect, btnDeviceCompare, btnDeviceStore), line(btnModule, btnCacheDry, btnCacheClear)
    );
    loadTxn().then(loadSnap).then(loadBackup).catch(function (e) { ctx.say(e.message); });
  });

  /* ---------------- 13. 设置搜索与编辑体验 ---------------- */
  register('settings13', '设置搜索与编辑', '整页搜索、批量编辑、撤销重做与差异预览', function (box, ctx) {
    var stateOut = readout('settingsState13');
    function status() {
      var c = window.__controls13;
      var lines = [];
      if (c) {
        var r = c.getRules ? c.getRules() : null;
        lines.push('连接规则：' + (r ? r.join(' / ') : '未读取') + ' · 未保存：' + (c.isDirty && c.isDirty() ? '是' : '否'));
      } else lines.push('规则编辑器未就绪');
      lines.push('设置页搜索：' + ($('settingsSearch13') ? '已启用' : '未找到设置页'));
      lines.push('差异预览、批量编辑、撤销/重做、失败重试与离开提示位于「功能 → 连接规则 → 批量编辑与撤销」。');
      stateOut.textContent = lines.join('\n');
    }
    var btnSettings = el('button', '', '打开设置搜索'); btnSettings.type = 'button';
    btnSettings.addEventListener('click', function () {
      var tab = document.querySelector('.nav-btn[data-page="settings"]'); if (tab) tab.click();
      if ($('settingsSearch13')) $('settingsSearch13').focus();
    });
    var btnRules = el('button', '', '打开连接规则编辑'); btnRules.type = 'button';
    btnRules.addEventListener('click', function () {
      H.jump('rules');
      var panel = $('rulePanel'); if (panel) panel.open = true;
      var edit = $('ruleEdit13'); if (edit) edit.open = true;
    });
    var btnRefresh = btn13('刷新编辑状态', async function () { status(); }, ctx);
    box.append(
      note('设置搜索会过滤设置页中的匹配项并切换分类；连接规则编辑提供脏状态提醒、批量文本编辑、撤销/重做、差异预览与写入重试。设置值变更不会自动保存。'),
      line(btnSettings, btnRules, btnRefresh), stateOut,
      h3('操作提示'),
      note('批量编辑：在连接规则下方粘贴 DELAY=3 等行后先「应用到表单」，再「预览差异」，确认无误后点「保存并重试」。离开页面前若仍有未保存规则会弹出提示。')
    );
    status();
  });

  /* ---------------- 14. 首页卡片、标题与起始页 ---------------- */
  var HOME_CARDS13 = { quickCard: '快捷操作', sessionPanel: '本次连接', quickPanel: '模块快捷操作', eventPanel: '操作历史', overview12: '状态摘要', tools12: '常用入口' };
  function applyHomeCards13(v) {
    var keys = Object.keys(HOME_CARDS13);
    var list = (Array.isArray(v.cards) ? v.cards : []).filter(function (k) { return HOME_CARDS13[k]; });
    keys.forEach(function (k) { if (list.indexOf(k) < 0) list.push(k); });
    var hidden = Array.isArray(v.hiddenCards) ? v.hiddenCards : [];
    list.forEach(function (k, i) { var el = $(k); if (!el) return; el.style.order = String(i); el.classList.toggle('card8Hidden', hidden.indexOf(k) >= 0); });
    return list;
  }
  function applyCustomTitle() {
    var title = lsGet('title', ''), sub = lsGet('sub', '');
    var home = $('pageHome');
    if (!home || !home.classList.contains('active')) return;
    [['appTitle', title], ['appSub', sub]].forEach(function (pair) {
      var n = $(pair[0]);
      if (n && pair[1] && n.textContent !== pair[1]) n.textContent = pair[1];
    });
  }
  function applyStartPage(force) {
    var start = lsGet('start', 'home');
    if (start !== 'home' && start !== 'functions' && start !== 'settings') return;
    if (start === 'home') return;
    try { if (!force && sessionStorage.getItem('adb13.start') === '1') return; sessionStorage.setItem('adb13.start', '1'); } catch (_) { }
    var btn = document.querySelector('.nav-btn[data-page="' + start + '"]');
    if (btn) setTimeout(function () { if (btn.isConnected) btn.click(); }, force ? 0 : 650);
  }
  register('home13', '首页与起始页', '卡片显示与排序、自定义标题、起始页', function (box, ctx) {
    var titleIn = mkInput('homeTitle13', 'text', { placeholder: '留空使用默认标题', maxlength: 24, autocomplete: 'off' });
    var subIn = mkInput('homeSub13', 'text', { placeholder: '留空使用默认副标题', maxlength: 48, autocomplete: 'off' });
    var startSel = mkSelect('homeStart13', [['home', '主页'], ['functions', '功能'], ['settings', '设置']], lsGet('start', 'home'));
    var cardsBox = el('div', 'home-cards13'); cardsBox.id = 'homeCards13';
    var layout = H.get('look', {}) || {};
    // saveLayout：把新值交给保存流程。写入有可能失败，调用位置还需要判断结果。
    function saveLayout() { H.save('look', layout); applyHomeCards13(layout); }
    // drawCards：把当前数据转换成屏幕能显示的元素。重新绘制不代表设置已经写入系统。
    function drawCards() {
      var list = applyHomeCards13(layout);
      layout.cards = list;
      cardsBox.replaceChildren();
      list.forEach(function (k, i) {
        var row = el('div', 'local-entry');
        var cb = document.createElement('input'); cb.type = 'checkbox'; cb.checked = !(Array.isArray(layout.hiddenCards) && layout.hiddenCards.indexOf(k) >= 0);
        cb.setAttribute('aria-label', '显示 ' + HOME_CARDS13[k]);
        cb.addEventListener('change', function () {
          layout.hiddenCards = Array.isArray(layout.hiddenCards) ? layout.hiddenCards.slice() : [];
          var at = layout.hiddenCards.indexOf(k);
          if (cb.checked) { if (at >= 0) layout.hiddenCards.splice(at, 1); } else if (at < 0) layout.hiddenCards.push(k);
          saveLayout();
        });
        row.append(cb, el('span', '', HOME_CARDS13[k]));
        [['上移', -1], ['下移', 1]].forEach(function (step) {
          var b = el('button', '', step[0]); b.type = 'button'; b.disabled = !list[i + step[1]];
          b.addEventListener('click', function () { list.splice(i + step[1], 0, list.splice(i, 1)[0]); layout.cards = list; saveLayout(); drawCards(); });
          row.append(b);
        });
        cardsBox.append(row);
      });
    }
    var btnSaveTitle = btn13('保存标题', async function () {
      var t = titleIn.value.trim(), s = subIn.value.trim();
      if (t && /\s{2,}/.test(t)) throw Error('标题不能包含连续空格');
      lsSet('title', t); lsSet('sub', s);
      applyCustomTitle(); ctx.say(t || s ? '标题已保存，仅主页显示' : '已恢复默认标题');
    }, ctx);
    var btnClearTitle = btn13('恢复默认标题', async function () {
      titleIn.value = ''; subIn.value = ''; lsSet('title', ''); lsSet('sub', '');
      var h = $('pageHome'); if (h && h.classList.contains('active')) { var b = document.querySelector('.nav-btn[data-page="home"]'); if (b) b.click(); }
      ctx.say('已恢复默认标题');
    }, ctx);
    var btnStart = btn13('保存起始页', async function () {
      lsSet('start', startSel.value); ctx.say('起始页已保存为 ' + T(startSel.options[startSel.selectedIndex].textContent));
    }, ctx);
    var btnStartNow = btn13('立即前往', async function () {
      var target = startSel.value; lsSet('start', target);
      var b = document.querySelector('.nav-btn[data-page="' + target + '"]'); if (b) b.click();
    }, ctx);
    var btnResetCards = btn13('恢复默认顺序', async function () {
      layout.cards = Object.keys(HOME_CARDS13); layout.hiddenCards = [];
      saveLayout(); drawCards(); ctx.say('首页布局已恢复默认');
    }, ctx);
    titleIn.value = lsGet('title', '') || ''; subIn.value = lsGet('sub', '') || '';
    box.append(
      note('首页卡片可调整顺序与显示状态，重要安全提示不会被隐藏。自定义标题只影响主页顶栏；起始页在下次打开 WebUI 时生效，也可立即前往。'),
      h3('自定义标题'), labeled('主页标题', titleIn), labeled('副标题', subIn), line(btnSaveTitle, btnClearTitle),
      h3('起始页'), labeled('打开后进入', startSel), line(btnStart, btnStartNow),
      h3('首页卡片'), line(btnResetCards), cardsBox
    );
    drawCards();
  });

  /* ---------------- 15. 帮助、FAQ 与错误码 ---------------- */
  register('help13', '帮助与错误码', '常见问题、排查顺序与错误码解释', function (box, ctx) {
    var faqs = [
      ['为什么插线后没有自动开启 USB 调试？', '依次检查总开关、插拔动作、连接规则、安全限制（低电量/温度/首次解锁）、执行次数上限、运行模式和监听服务。可先用规则沙箱试算。'],
      ['拔线后 USB 调试仍然开启？', '检查手动接管、关闭规则、延迟关闭和回读结果；查看运行中心与故障现场。无线调试开启时 adbd 可能仍被共享。'],
      ['事件回执确认会删除事件吗？', '不会。确认只推进本机 WebUI 的读取游标；清空事件日志才会删除事件并清除消费者游标。'],
      ['规则保存后未生效？', '确认当前模式允许写入（只读/演示/维护可能阻止），并检查保存后回读。可用「连接规则 → 保存并重试」进行最多三次写入与回读确认。'],
      ['系统探测显示 unknown 是什么意思？', '表示系统未提供、无权限或当前无法判断，不代表关闭。三态报告中的“不可用”能力会自动降级。'],
      ['补执行会补开 USB 调试吗？', '不会。补偿只针对安全限制（关闭调试），不补开调试、不补动作链；错过跨重启或无法确认条件时不补。'],
      ['调度如何区分调休工作日和休息日？', '在节假日与调休中设置 rest/work，再用 W（调休工作日）或 R（休息日）标记窗口。日期例外优先于星期判断。'],
      ['分享码可以公开吗？', '不可以。分享码或场景导出文本可能包含应用包名、网络名和用户编号，请只分享给可信对象。'],
      ['备份恢复失败怎么办？', '先查看事务与配置快照：若导入中断，优先回滚待处理事务；模块和界面版本不一致时重新打开管理器。'],
      ['如何减少 WebUI 卡顿？', '开启性能模式或高对比度/减少动态效果；日志与事件列表使用虚拟滚动，面板离屏或页面隐藏时自动刷新会暂停。']
    ];
    var errors = [
      ['E_BRIDGE', '没有可用的 root 执行桥接', '在支持 KernelSU WebUI API 的管理器中打开并授权；后台规则仍可通过配置文件工作。'],
      ['E_CMD', '命令不存在或参数无效', '检查模块版本与 ctl.sh 是否包含对应子命令；参数需符合命令说明。'],
      ['E_TIMEOUT', '操作超时，结果未知', '不要重复提交，先刷新状态或回读确认；必要时查看故障现场。'],
      ['E_STORAGE', '本地存储空间不足或写入失败', '清理备份、快照或壁纸后重试；避免把大数据写入 WebView 存储。'],
      ['E_CRYPTO', 'WebCrypto 不可用或密码错误', '使用支持 WebCrypto 的管理器，或改用明文导出；密码错误时无法解密。'],
      ['E_PERM', '系统权限不足或接口受限', '查看系统受限能力报告；部分能力只能由系统界面或授权应用操作。'],
      ['E_CONFIG', '配置格式无效或校验失败', '使用配置修复或最近快照恢复；导入前先预览差异。'],
      ['E_LOCK', 'USB 已锁定或事务占用', '在安全与省电中解除锁定；活动事务需先回滚或等待完成。'],
      ['E_VERIFY', '写入后回读不一致', '等待监听重试或查看全局日志；不要假定操作成功。'],
      ['E_UNSUPPORTED', '当前设备或系统不支持', '该能力标记为不可用并自动降级，不影响其它功能。']
    ];
    var queryIn = mkInput('helpQuery13', 'search', { placeholder: '搜索问题或错误码', autocomplete: 'off' });
    var countOut = el('p', 'row-desc', ''); countOut.id = 'helpCount13';
    var listBox = el('div', 'help-list13');
    // draw：把当前数据转换成屏幕能显示的元素。重新绘制不代表设置已经写入系统。
    function draw() {
      var q = String(queryIn.value || '').trim().toLowerCase();
      var shown = 0, frag = document.createDocumentFragment();
      faqs.forEach(function (f) {
        if (shown >= 60) return;
        if (q && (f[0] + ' ' + f[1]).toLowerCase().indexOf(q) < 0) return;
        var d = el('details', 'tools'); d.append(el('summary', '', '问：' + f[0]), el('p', 'row-desc', f[1]));
        frag.append(d); shown++;
      });
      errors.forEach(function (e) {
        if (shown >= 60) return;
        if (q && (e[0] + ' ' + e[1] + ' ' + e[2]).toLowerCase().indexOf(q) < 0) return;
        var d = el('details', 'tools'); d.append(el('summary', '', e[0] + ' · ' + e[1]), el('p', 'row-desc', e[2]));
        frag.append(d); shown++;
      });
      listBox.replaceChildren(frag);
      countOut.textContent = '显示 ' + shown + ' 条' + (shown >= 60 ? '（最多 60 条，请补充关键词）' : '');
    }
    var timer = 0;
    queryIn.addEventListener('input', function () { clearTimeout(timer); timer = setTimeout(draw, 130); });
    box.append(
      note('帮助内容为离线说明，不联网。遇到问题按“数据线/系统开关/无线占用/模块规则/事件监听/回读”的顺序排查，导出日志前请检查隐私。'),
      labeled('搜索', queryIn), countOut, listBox
    );
    draw();
  });

  /* ---------------- 16. 手势与无障碍 ---------------- */
  register('a11y13', '手势与无障碍', '触控、对比度、动态效果与读屏标签', function (box, ctx) {
    var v = H.get('look', {}) || {};
    var opts = [
      ['touch', '增大触控区域'], ['high', '高对比度'], ['still', '减少动态效果'],
      ['labels', '隐藏导航文字'], ['speak', '读屏播报规则变化'], ['color', '状态增加下划线'], ['pull', '首页下拉刷新']
    ];
    var checks = {};
    // syncRoot：让已有状态与最新数据保持一致，注意判断新旧结果到达的顺序。
    function syncRoot() {
      var root = document.documentElement;
      root.classList.toggle('sxHigh', !!v.high);
      root.classList.toggle('sxTouch', !!v.touch);
      root.classList.toggle('sxNoMovement', !!v.still);
      root.classList.toggle('sxNoLabels', !!v.labels);
      root.classList.toggle('sxColor', !!v.color);
      root.classList.toggle('sxPull', !!v.pull);
      root.classList.toggle('sxSpeak', !!v.speak);
      var dt = $('decisionText'); if (dt) dt.setAttribute('aria-live', v.speak ? 'polite' : 'off');
      root.dataset.gestureDistance = String(Math.max(45, Math.min(140, Number(v.distance) || 70)));
    }
    var rows = opts.map(function (o) {
      var l = el('label', 'sx'), cb = document.createElement('input'); cb.type = 'checkbox'; cb.id = 'a11y_' + o[0]; cb.checked = !!v[o[0]];
      cb.addEventListener('change', function () { v[o[0]] = cb.checked; H.save('look', v); syncRoot(); });
      checks[o[0]] = cb;
      l.append(el('span', '', o[1]), cb); return l;
    });
    var distIn = mkInput('a11yDist13', 'number', { min: '45', max: '140', step: '5', value: String(v.distance || 70) });
    distIn.addEventListener('change', function () { v.distance = Math.max(45, Math.min(140, Number(distIn.value) || 70)); H.save('look', v); syncRoot(); ctx.say('横滑触发距离已保存'); });
    var btnAria = btn13('补充关键控件无障碍标签', async function () {
      var labels = { btnRefresh: '刷新状态', readEvents: '刷新事件记录', globalRefresh: '刷新全局日志', globalClear: '清空全局日志', exportEvents: '导出事件', btnExportLogs: '导出全局日志', checkHealth: '一键排查', safeReport: '复制脱敏报告', featureFind: '搜索功能', appSearch: '搜索应用', btnBackupAction: '保存备份到文件', btnBackupCopy: '复制备份文本', stMaster: '总开关状态', appTitle: '页面标题' };
      var n = 0;
      Object.keys(labels).forEach(function (id) { var el = $(id); if (el && !el.getAttribute('aria-label')) { el.setAttribute('aria-label', T(labels[id])); n++; } });
      ctx.say('已补充 ' + n + ' 个无障碍标签');
    }, ctx);
    var btnReset = btn13('恢复默认无障碍选项', async function () {
      opts.forEach(function (o) { v[o[0]] = false; checks[o[0]].checked = false; });
      v.distance = 70; distIn.value = '70'; H.save('look', v); syncRoot(); ctx.say('已恢复默认');
    }, ctx);
    box.append(
      note('这些选项只影响当前 WebUI 的显示和触控，不改变系统设置。手势识别在页面边缘与控件交互区会避让；读屏播报通过 aria-live 区域输出。'),
      rows,
      labeled('横滑触发距离（px，45–140）', distIn),
      line(btnAria, btnReset),
      note('页面切换、预测性返回、滑动返回与底栏拖拽手势由原页面逻辑处理；此处仅调整触发距离与辅助反馈。')
    );
    syncRoot();
  });

  /* ---------------- 全局增强：设置搜索、导航层级、标题与起始页 ---------------- */
  // installSettingsSearch：准备运行所需的状态或连接。重复初始化时要留意是否产生了重复监听。
  function installSettingsSearch() {
    var page = $('pageSettings'); if (!page || $('settingsSearch13')) return;
    var wrap = el('div', 'settings-search13');
    var inp = document.createElement('input'); inp.type = 'search'; inp.id = 'settingsSearch13'; inp.className = 'app-search';
    inp.placeholder = '搜索设置项、开关或说明…'; inp.setAttribute('aria-label', '搜索设置项');
    var out = el('p', 'row-desc', ''); out.id = 'settingsSearchOut13';
    wrap.append(inp, out); page.prepend(wrap);
    var timer = 0;
    function apply() {
      var q = inp.value.trim().toLowerCase();
      var panes = page.querySelectorAll('.settings-pane');
      panes.forEach(function (p) { p.classList.toggle('searching13', !!q); });
      var count = 0, first = null;
      page.querySelectorAll('.settings-pane .row, .settings-pane details, .settings-pane .scale-control, .settings-pane .pref-card > .tools, .layout21 label, .styles18 button').forEach(function (node) {
        if (!q) { node.classList.remove('searchHide13'); return; }
        function visibleText26(el){
          if(el.nodeType===3)return el.nodeValue;
          if(el.nodeType!==1||el.classList.contains('merged24'))return '';
          if(!el.querySelector('.merged24'))return el.textContent;
          return Array.from(el.childNodes,visibleText26).join('');
        }
        var text = (visibleText26(node) + ' ' + (node.getAttribute('data-pref-title') || '') + ' ' + (node.getAttribute('data-pref-desc') || '')).toLowerCase();
        var hit = !node.closest('.merged24') && text.indexOf(q) >= 0;
        node.classList.toggle('searchHide13', !hit);
        if (hit) { count++; if (!first) first = node; }
      });
      out.textContent = q ? (count ? '匹配 ' + count + ' 处，已过滤非匹配设置' : '没有匹配的设置项') : '';
      if (q && first) {
        var pane = first.closest('.settings-pane');
        if (pane) {
          var tab = pane.id === 'settingsAppearance' ? 'appearance' : 'general';
          var btn = page.querySelector('.settings-tab[data-settings-tab="' + tab + '"]');
          if (btn && !btn.classList.contains('active')) btn.click();
          if (window.revealLook) window.revealLook(first);
        }
      }
    }
    inp.addEventListener('input', function () { clearTimeout(timer); timer = setTimeout(apply, 140); });
  }
  // installNavSummary：准备运行所需的状态或连接。重复初始化时要留意是否产生了重复监听。
  function installNavSummary() {
    var page = $('pageFunctions'); if (!page || $('navSummary13')) return;
    var bar = el('div', 'nav-summary13'); bar.id = 'navSummary13'; bar.setAttribute('role', 'status');
    var txt = el('span', 'nav-summary-text13', '功能层级：功能总览'); txt.id = 'navSummaryText13';
    var back = el('button', 'mini-btn', '返回上一级'); back.id = 'navBack13'; back.type = 'button'; back.hidden = true;
    back.addEventListener('click', function () { var f = $('featureBack'); if (f) f.click(); });
    bar.append(txt, back);
    var root = $('featureRoot');
    if (root && root.parentNode) root.parentNode.insertBefore(bar, root); else page.prepend(bar);
    window.__adb13NavUpdate = function (key) {
      var panel = key ? $('feature-' + key) : null;
      var h = panel ? panel.querySelector('h2') : null;
      txt.textContent = key ? '功能 › ' + (h ? h.textContent : key) + ' · 详情' : '功能层级：功能总览 · 共 ' + H.buttons().length + ' 项功能';
      back.hidden = !key;
    };
  }
  function watchTitle() {
    var t = $('appTitle'), s = $('appSub'); if (!t || !s || typeof MutationObserver !== 'function') return;
    var mo = new MutationObserver(function () {
      if (!document.hidden) applyCustomTitle();
    });
    mo.observe(t, { childList: true, characterData: true, subtree: true });
    mo.observe(s, { childList: true, characterData: true, subtree: true });
    applyCustomTitle();
  }
  // 首页快捷场景按钮（场景中心调用）
  window.__sceneHomeApply = function (targets, names) {
    var boxEl = $('homeList'); if (!boxEl) return;
    Array.prototype.slice.call(boxEl.querySelectorAll('.scene13Btn')).forEach(function (b) { b.remove(); });
    (targets || []).slice(0, 8).forEach(function (id) {
      var b = el('button', 'scene13Btn', '场景 · ' + (names[id] || id)); b.type = 'button';
      if (window.__suite13Host && window.__suite13Host.api) b.disabled = !window.__suite13Host.api().bridge;
      b.addEventListener('click', async function () {
        if (b.disabled) return; b.disabled = true;
        try {
          var r = await r13('scene-quick-apply ' + id);
          if (!r.ok) throw Error(r.err || '命令不可用');
          H.toast('已切换场景 ' + (names[id] || id));
        } catch (e) { H.toast(e.message); } finally { b.disabled = false; }
      });
      boxEl.append(b);
    });
  };
  installSettingsSearch();
  installNavSummary();
  watchTitle();
  setTimeout(function () { applyStartPage(false); }, 620);
  // 其余面板（规则管理、场景中心）在下方继续注册，全部注册完成后再导出。
  function finalize13() {
    window.__features13 = {
      version: window.ADB_MODULE_VERSION.slice(1), panels: PANELS.slice(), commands: CMD,
      call: call, rt: rt, r13: r13, i13: i13, lsGet: lsGet, lsSet: lsSet,
      applyHomeCards13: applyHomeCards13, applyCustomTitle: applyCustomTitle, applyStartPage: applyStartPage,
      homeCards: HOME_CARDS13
    };
    try { window.dispatchEvent(new Event('adb13:ready')); } catch (_) { }
  }

  /* ---------------- 5. 规则管理、导入与分享码 ---------------- */
  register('rules13', '规则管理与分享', '批量启停、排序、模板、分享码和历史', function (box, ctx) {
    var listOut = readout('rulesList13'), histOut = readout('rulesHist13'), shareOut = readout('rulesShare13');
    var kindSel = mkSelect('ruleKind13', [['chain', '动作链'], ['sched', '时段'], ['preset', '场景预设']], 'chain');
    var idIn = mkInput('ruleId13', 'text', { placeholder: '规则编号', maxlength: 32, autocomplete: 'off' });
    var nameIn = mkInput('ruleName13', 'text', { placeholder: '新名称（不含空格）', maxlength: 40, autocomplete: 'off' });
    var noteIn = mkInput('ruleNote13', 'text', { placeholder: '备注', maxlength: 120, autocomplete: 'off' });
    var batchSel = mkSelect('ruleBatchSel13', [['enable', '批量启用'], ['disable', '批量暂停']], 'enable');
    var batchIn = mkInput('ruleBatchIds13', 'text', { placeholder: '编号（空格或逗号分隔）或 all', maxlength: 200, autocomplete: 'off' });
    var targetSel = mkSelect('rulePos13', [['before', '移到目标之前'], ['after', '移到目标之后']], 'before');
    var targetIn = mkInput('ruleTarget13', 'text', { placeholder: '目标规则编号', maxlength: 32, autocomplete: 'off' });
    var tmplSel = document.createElement('select'); tmplSel.id = 'ruleTmpl13';
    var shareIn = el('textarea', 'backup-text'); shareIn.id = 'shareCode13'; shareIn.rows = 3; shareIn.spellcheck = false; shareIn.placeholder = '粘贴 S13-… 分享码'; shareIn.setAttribute('aria-label', '分享码');
    // load：从已有来源取得数据。空值可能意味着尚未配置，也可能是来源暂时不可用。
    async function load() {
      var r = await r13('rule-list');
      if (!r.ok) { listOut.textContent = '规则列表不可用：' + (r.err || '命令未提供'); return; }
      var rows = String(r.out || '').split('\n').filter(Boolean).map(recordKV);
      listOut.textContent = rows.length ? rows.map(function (o, i) {
        return (i + 1) + '. [' + o.kind + '] ' + o.id + ' · ' + (o.name || o.id) + ' · ' + (o.enabled === '1' ? '已启用' : '已暂停') + (o.note ? ' · ' + o.note : '');
      }).join('\n') : '还没有可管理的规则';
      var t = await r13('template-list');
      if (t.ok) {
        var m = /^TEMPLATES=(.*)$/m.exec(t.out), names = m && m[1] ? m[1].split(',').filter(Boolean) : [];
        tmplSel.replaceChildren();
        names.forEach(function (n) { var o = document.createElement('option'); o.value = n; o.textContent = T(n); tmplSel.append(o); });
      }
    }
    var btnRefresh = btn13('刷新规则列表', load, ctx);
    var btnEnable = btn13('启用', async function () {
      if (!idIn.value.trim()) throw Error('请填写规则编号');
      var rid = idIn.value.trim();
      if (!/^[A-Za-z0-9_.-]+$/.test(rid)) throw Error('规则编号只能包含字母、数字、下划线、点和连字符');
      var r = await r13('rule-enable ' + kindSel.value + ' ' + rid);
      if (!r.ok) throw Error('操作失败：' + (r.err || '命令不可用')); await load(); ctx.say(r.out || '已启用');
    }, ctx);
    var btnDisable = btn13('暂停', async function () {
      if (!idIn.value.trim()) throw Error('请填写规则编号');
      var rid = idIn.value.trim();
      if (!/^[A-Za-z0-9_.-]+$/.test(rid)) throw Error('规则编号只能包含字母、数字、下划线、点和连字符');
      var r = await r13('rule-disable ' + kindSel.value + ' ' + rid);
      if (!r.ok) throw Error('操作失败：' + (r.err || '命令不可用')); await load(); ctx.say(r.out || '已暂停');
    }, ctx);
    var btnRename = btn13('重命名', async function () {
      if (!idIn.value.trim() || !nameIn.value.trim()) throw Error('请填写规则编号和新名称');
      if (/\s/.test(nameIn.value.trim())) throw Error('名称不能包含空格');
      var rid = idIn.value.trim();
      if (!/^[A-Za-z0-9_.-]+$/.test(rid)) throw Error('规则编号只能包含字母、数字、下划线、点和连字符');
      var r = await r13('rule-rename ' + kindSel.value + ' ' + rid + ' ' + nameIn.value.trim());
      if (!r.ok) throw Error('重命名失败：' + (r.err || '命令不可用')); await load(); ctx.say('已重命名');
    }, ctx);
    var btnNote = btn13('保存备注', async function () {
      if (!idIn.value.trim()) throw Error('请填写规则编号');
      var rid = idIn.value.trim();
      if (!/^[A-Za-z0-9_.-]+$/.test(rid)) throw Error('规则编号只能包含字母、数字、下划线、点和连字符');
      var noteText = noteIn.value.trim().replace(/\s+/g, '_');
      var r = await r13('rule-note ' + kindSel.value + ' ' + rid + ' ' + (noteText || '-'));
      if (!r.ok) throw Error('保存失败：' + (r.err || '命令不可用')); await load(); ctx.say('备注已保存');
    }, ctx);
    var btnCopy = btn13('复制规则', async function () {
      if (!idIn.value.trim()) throw Error('请填写规则编号');
      var r = await r13('rule-copy ' + kindSel.value + ' ' + idIn.value.trim());
      if (!r.ok) throw Error('复制失败：' + (r.err || '命令不可用')); await load(); ctx.say(r.out || '已复制');
    }, ctx);
    var btnDelete = btn13('删除规则', async function () {
      if (!idIn.value.trim()) throw Error('请填写规则编号');
      if (!confirm('删除 ' + kindSel.value + ' ' + idIn.value.trim() + '？')) return;
      var r = await r13('rule-delete ' + kindSel.value + ' ' + idIn.value.trim());
      if (!r.ok) throw Error('删除失败：' + (r.err || '命令不可用')); await load(); ctx.say('已删除');
    }, ctx);
    var btnMove = btn13('调整顺序', async function () {
      if (!idIn.value.trim() || !targetIn.value.trim()) throw Error('请填写规则编号和目标编号');
      var r = await r13('rule-move ' + kindSel.value + ' ' + idIn.value.trim() + ' ' + targetSel.value + ' ' + targetIn.value.trim());
      if (!r.ok) throw Error('移动失败：' + (r.err || '命令不可用')); await load(); ctx.say(r.out || '已调整');
    }, ctx);
    var btnBatch = btn13('批量操作', async function () {
      var ids = batchIn.value.trim().replace(/,/g, ' ');
      if (!ids) throw Error('请填写编号或 all');
      if (ids !== 'all' && !/^[A-Za-z0-9_.\- ]+$/.test(ids)) throw Error('编号包含非法字符');
      if (!confirm('对 ' + kindSel.value + ' 执行批量' + (batchSel.value === 'enable' ? '启用' : '暂停') + '？')) return;
      var r = await r13('rule-batch ' + kindSel.value + ' ' + batchSel.value + ' ' + ids);
      if (!r.ok) throw Error('批量操作失败：' + (r.err || '命令不可用')); await load(); ctx.say(r.out || '已更新');
    }, ctx);
    var btnTmpl = btn13('应用模板', async function () {
      if (!tmplSel.value) throw Error('请选择模板');
      var r = await r13('template-apply ' + tmplSel.value);
      if (!r.ok) throw Error('应用失败：' + (r.err || '命令不可用')); await load(); ctx.say(r.out || '模板已应用');
    }, ctx);
    var btnHist = btn13('查看历史', async function () {
      var r = await r13('rule-history 10');
      if (!r.ok) throw Error('历史不可用：' + (r.err || '命令不可用'));
      histOut.textContent = r.out || '暂无历史';
    }, ctx);
    var btnUndo = btn13('撤销规则更改', async function () {
      var r = await r13('rule-undo'); if (!r.ok) throw Error('没有可撤销的记录：' + (r.err || '')); await load(); ctx.say(r.out || '已撤销');
    }, ctx);
    var btnRedo = btn13('重做规则更改', async function () {
      var r = await r13('rule-redo'); if (!r.ok) throw Error('没有可重做的记录：' + (r.err || '')); await load(); ctx.say(r.out || '已重做');
    }, ctx);
    var btnShare = btn13('生成分享码', async function () {
      if (!idIn.value.trim()) throw Error('请填写规则编号');
      var r = await r13('share-encode ' + kindSel.value + ' ' + idIn.value.trim());
      if (!r.ok) throw Error('生成失败：' + (r.err || '命令不可用'));
      var m = /^CODE=(.*)$/m.exec(r.out); var code = m ? m[1].trim() : r.out;
      shareIn.value = code;
      shareOut.textContent = '分享码已生成。分享前请检查是否包含个人包名、网络名或用户编号。';
      await copyText(code, ctx);
    }, ctx);
    var btnDecode = btn13('检查分享码', async function () {
      var code = shareIn.value.trim(); if (!/^S13-[0-9a-fA-F]{8}-[A-Za-z0-9+/=_-]+$/.test(code)) throw Error('分享码格式应为 S13-<8位十六进制>-<base64>');
      var r = await r13('share-decode ' + code);
      if (!r.ok) throw Error('无法解码：' + (r.err || '命令不可用'));
      shareOut.textContent = r.out;
    }, ctx);
    var btnImport = btn13('导入分享规则', async function () {
      var code = shareIn.value.trim(); if (!/^S13-[0-9a-fA-F]{8}-[A-Za-z0-9+/=_-]+$/.test(code)) throw Error('分享码格式不正确');
      if (!confirm('导入分享码中的规则？请只导入可信来源。')) return;
      var r = await r13('share-import ' + code);
      if (!r.ok) throw Error('导入失败：' + (r.err || '命令不可用'));
      shareOut.textContent = r.out; await load(); ctx.say('分享规则已导入');
    }, ctx);
    box.append(
      note('规则管理覆盖动作链、时段和场景预设：启用/暂停、重命名、备注、复制、删除、排序、批量操作、模板与分享码。修改会进入规则历史，可用撤销/重做恢复。'),
      h3('全部规则'), line(btnRefresh, btnHist, btnUndo, btnRedo), listOut,
      h3('单条操作'), labeled('类型', kindSel), labeled('规则编号', idIn), labeled('名称', nameIn), labeled('备注', noteIn),
      line(btnEnable, btnDisable, btnRename, btnNote, btnCopy, btnDelete),
      labeled('移动方式', targetSel), labeled('目标编号', targetIn), line(btnMove),
      h3('批量与排序'), labeled('批量动作', batchSel), labeled('编号列表或 all', batchIn), line(btnBatch),
      h3('模板'), labeled('模板', tmplSel), line(btnTmpl),
      h3('分享码'), shareIn, line(btnShare, btnDecode, btnImport), shareOut,
      h3('规则历史'), histOut
    );
    load().catch(function (e) { ctx.say(e.message); });
  });

  /* ---------------- 6. 场景中心、默认与首页快捷切换 ---------------- */
  register('scenes13', '场景中心与快捷切换', '默认场景、首页快捷、自动切换与导入导出', function (box, ctx) {
    var stateOut = readout('sceneState13'), listOut = readout('sceneList13'), out13 = readout('sceneOut13');
    var idIn = mkInput('sceneId13', 'text', { placeholder: '场景编号', maxlength: 32, autocomplete: 'off' });
    var quickIn = mkInput('sceneQuick13', 'text', { placeholder: '首页快捷场景编号，逗号分隔，最多 8 个', maxlength: 200, autocomplete: 'off' });
    var autoSel = mkSelect('sceneAuto13', [['auto', '自动选择'], ['manual', '手动'], ['__id__', '指定场景编号（用输入框）']], 'auto');
    var condIn = mkInput('sceneCond13', 'text', { placeholder: '自动切换条件（- 关闭）', maxlength: 200, autocomplete: 'off' });
    var tmplSel = document.createElement('select'); tmplSel.id = 'sceneTmpl13';
    var dataIn = el('textarea', 'backup-text'); dataIn.id = 'sceneData13'; dataIn.rows = 3; dataIn.spellcheck = false; dataIn.placeholder = '场景导出/导入的 base64 文本'; dataIn.setAttribute('aria-label', '场景导入导出文本');
    // parseCenter：把存储或传输用的文本还原成程序可以处理的值。遇到错误格式需要保留失败结果。
    function parseCenter(text) {
      var o = kv(text), scenes = [];
      String(text || '').split('\n').forEach(function (l) {
        var m = /^SCENE=(.*)$/.exec(l.trim());
        if (m) { var a = m[1].split('|'); scenes.push({ id: a[0], enabled: a[1], weekdays: a[2], start: a[3], end: a[4], channel: a[5], low: a[6], cond: a[7], action: a[8], order: a[9], name: a[10] || a[0] }); }
      });
      return { kv: o, scenes: scenes };
    }
    // load：从已有来源取得数据。空值可能意味着尚未配置，也可能是来源暂时不可用。
    async function load() {
      var r = await r13('scene-center-get');
      if (!r.ok) { listOut.textContent = '场景中心不可用：' + (r.err || '命令未提供'); return; }
      var c = parseCenter(r.out);
      stateOut.textContent = '默认 ' + (c.kv.DEFAULT || '-') + ' · 当前 ' + (c.kv.ACTIVE || '-') + ' · 模式 ' + (c.kv.MODE || '未知') + ' · 快捷 ' + (c.kv.QUICK || '-') + ' · 预设 ' + (c.kv.PRESETS || '-');
      quickIn.value = c.kv.QUICK || '';
      listOut.textContent = c.scenes.length ? c.scenes.map(function (s, i) {
        return (i + 1) + '. ' + s.id + ' · ' + s.name + ' · ' + (s.enabled === '1' ? '启用' : '暂停') + ' · 周 ' + s.weekdays + ' ' + s.start + '-' + s.end + ' · 通道 ' + s.channel + ' · 动作 ' + s.action + (s.cond && s.cond !== '-' ? ' · 条件 ' + s.cond : '');
      }).join('\n') : '还没有场景预设';
      var t = await r13('scene-template-list');
      if (t.ok) {
        var m = /^SCENES=(.*)$/m.exec(t.out), names = m && m[1] ? m[1].split(',').filter(Boolean) : [];
        tmplSel.replaceChildren();
        names.forEach(function (n) { var o = document.createElement('option'); o.value = n; o.textContent = T(n); tmplSel.append(o); });
      }
    }
    var btnLoad = btn13('刷新场景中心', load, ctx);
    var btnDefault = btn13('设为默认场景', async function () {
      if (!idIn.value.trim()) throw Error('请填写场景编号');
      var r = await r13('scene-default-set ' + idIn.value.trim());
      if (!r.ok) throw Error('设置失败：' + (r.err || '命令不可用')); await load(); ctx.say('已设为默认场景');
    }, ctx);
    var btnApply = btn13('立即切换到此场景', async function () {
      if (!idIn.value.trim()) throw Error('请填写场景编号');
      if (!confirm('立即应用场景 ' + idIn.value.trim() + '？可能改变调试状态。')) return;
      var r = await r13('scene-quick-apply ' + idIn.value.trim());
      if (!r.ok) throw Error('切换失败：' + (r.err || '命令不可用')); await load(); ctx.say('场景已切换');
    }, ctx);
    var btnQuick = btn13('保存首页快捷场景', async function () {
      var ids = quickIn.value.trim().replace(/,/g, ' ').split(/\s+/).filter(Boolean);
      if (ids.length > 8) throw Error('首页快捷场景最多 8 个');
      if (ids.some(function (id) { return !/^[A-Za-z0-9_.-]+$/.test(id); })) throw Error('场景编号包含非法字符');
      var r = await r13('scene-quick-set ' + ids.join(' '));
      if (!r.ok) throw Error('保存失败：' + (r.err || '命令不可用')); await load(); ctx.say('首页快捷场景已保存');
    }, ctx);
    var btnAuto = btn13('保存自动切换', async function () {
      var target = autoSel.value === 'manual' ? 'manual' : autoSel.value === 'auto' ? 'auto' : (idIn.value.trim() || 'auto');
      var r = await r13('scene-auto-mode ' + target);
      if (!r.ok) throw Error('保存失败：' + (r.err || '命令不可用'));
      if (target !== 'auto' && target !== 'manual' && condIn.value.trim()) {
        var c = await r13('scene-auto-set ' + target + ' ' + condIn.value.trim().replace(/\s+/g, ''));
        if (!c.ok) throw Error('条件保存失败：' + (c.err || '命令不可用'));
      }
      await load(); ctx.say('自动切换设置已保存');
    }, ctx);
    var btnTmpl = btn13('应用场景模板', async function () {
      if (!tmplSel.value) throw Error('请选择场景模板');
      var r = await r13('scene-template-apply ' + tmplSel.value + (idIn.value.trim() ? ' ' + idIn.value.trim() : ''));
      if (!r.ok) throw Error('应用失败：' + (r.err || '命令不可用')); await load(); ctx.say(r.out || '模板已应用');
    }, ctx);
    var btnDup = btn13('重复与相似检查', async function () {
      var r = await r13('scene-duplicate-check');
      if (!r.ok) throw Error('检查不可用：' + (r.err || '命令不可用'));
      out13.textContent = r.out;
    }, ctx);
    var btnExport = btn13('生成场景导出文本', async function () {
      var r = await r13('scene-export-b64');
      if (!r.ok) throw Error('导出失败：' + (r.err || '命令不可用'));
      var m = /^DATA=(.*)$/m.exec(r.out); dataIn.value = m ? m[1].trim() : r.out;
      out13.textContent = '导出文本包含场景定义与可能的应用包名、用户编号，请勿公开。';
    }, ctx);
    var btnImport = btn13('导入场景文本', async function () {
      var data = dataIn.value.trim(); if (!/^[A-Za-z0-9+/=_-]{8,}$/.test(data)) throw Error('请粘贴有效的场景导出文本');
      if (!confirm('导入场景？选择「确定」替换相似项，或取消保持现有场景。')) return;
      var r = await r13('scene-import-b64 ' + data + ' merge');
      if (!r.ok) throw Error('导入失败：' + (r.err || '命令不可用'));
      out13.textContent = r.out; await load(); ctx.say('场景已导入');
    }, ctx);
    var btnLocalHome = btn13('同步到首页快捷场景', async function () {
      var quick = quickIn.value.trim().replace(/,/g, ' ').split(/\s+/).filter(Boolean);
      var r = await r13('scene-center-get');
      if (!r.ok) throw Error('场景中心不可用');
      var c = parseCenter(r.out), names = {};
      c.scenes.forEach(function (s) { names[s.id] = s.name; });
      var boxEl = $('homeList'); if (!boxEl) return;
      var details = $('homeScenes');
      if (details) details.open = true;
      var targets = quick.length ? quick : Object.keys(names);
      out13.textContent = '首页快捷场景：' + targets.map(function (id) { return (names[id] || id); }).join('、') + '。可在快捷场景中点击切换。';
      if (typeof window.__sceneHomeApply === 'function') window.__sceneHomeApply(targets, names);
    }, ctx);
    box.append(
      note('场景中心统一管理场景预设、默认场景和首页快捷切换。场景使用日期、星期、前台用户、应用名单和电量条件；条件缺失时按保护处理。首页快捷只写入本机快捷按钮。'),
      line(btnLoad), stateOut, listOut,
      h3('场景操作'), labeled('场景编号', idIn), line(btnDefault, btnApply, btnDup),
      h3('首页快捷与自动切换'), labeled('快捷场景编号', quickIn), line(btnQuick, btnLocalHome),
      labeled('自动模式', autoSel), labeled('自动切换条件', condIn), line(btnAuto),
      h3('模板与导入导出'), labeled('场景模板', tmplSel), line(btnTmpl),
      dataIn, line(btnExport, btnImport), out13
    );
    load().catch(function (e) { ctx.say(e.message); });
  });

  finalize13();
})();
