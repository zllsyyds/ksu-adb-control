// SPDX-License-Identifier: MIT
// 连接规则由监听器裁决；页面只展示回读状态、更新本地倒计时。
(function () {
  'use strict';
  const reasons = {
    force_off:'已暂停自动开启',
    network:'连接条件未满足',screen_off:'熄屏超时',screen_unknown:'无法确认屏幕状态',invalid_rules:'环境配置异常',battery:'电量保护',calendar:'日期限制',combined:'电量与日期保护',battery_unknown:'电量未知，自动关闭',locked:'设备已锁屏', guard:'应用保护生效', quiet:'处于定时关闭时段', timeout:'插线已超时',
    disconnect_wait:'等待拔线延迟结束', unplug:'数据线已拔出', stop:'已请求关闭', expired:'临时调试已到期',
    pause:'自动开启已暂停', filtered:'未确认数据连接', delay:'等待延迟开启', temporary:'临时调试',
    connected:'插线自动开启', idle:'没有触发自动操作', manual_on:'手动开启', manual_off:'手动关闭'
  };
  const scenes = { daily:[3,1,'-','-'], dev:[0,0,'-','-'], safe:[10,1,'22:00','07:00'] };
  const key = 'adb_control_snapshots_v1';
  function valid(r) {
    const time = /^(?:[01]\d|2[0-3]):[0-5]\d$/;
    return Array.isArray(r) && (r.length === 4 || (r.length === 8 && Number.isInteger(r[4]) && r[4]>=0 && r[4]<=99 &&
      [0,1].includes(r[5]) && ['all','weekday','weekend'].includes(r[6]) && ['any','both'].includes(r[7]))) && Number.isInteger(r[0]) && r[0] >= 0 && r[0] <= 300 &&
      (r[1] === 0 || r[1] === 1) && typeof r[2] === 'string' && typeof r[3] === 'string' &&
      ((r[2] === '-' && r[3] === '-') || (time.test(r[2]) && time.test(r[3]) && r[2] !== r[3]));
  }
  function values(kv) { return [Number(kv.DELAY), Number(kv.DATA_ONLY), kv.QUIET_START, kv.QUIET_END,Number(kv.LOW||0),Number(kv.FULL||0),kv.DAYS||'all',kv.LOGIC||'any']; }
  function diff(data, current) {
    const changes = [];
    for (const section of ['config', 'appearance']) {
      const old = current[section];
      Object.keys(data[section] || {}).forEach(k => {
        if (Object.prototype.hasOwnProperty.call(old,k) && String(old[k]) !== String(data[section][k])) {
          changes.push(k + '：' + old[k] + ' → ' + String(data[section][k]).slice(0,80));
        }
      });
    }
    if (data.applist) {
      const before = new Set(current.applist), after = new Set(data.applist);
      changes.push('应用列表：新增 ' + [...after].filter(p => !before.has(p)).length + '，移除 ' + [...before].filter(p => !after.has(p)).length);
    }
    if (data.policy && String(data.policy) !== String(current.policy)) changes.push('连接规则：' + current.policy.join(' / ') + ' → ' + data.policy.join(' / '));
    return changes.join('\n');
  }
  window.initControls = function (api) {
    const $ = id => document.getElementById(id);
    const tr = api.translate;
    const text = (id, str) => { const value = tr(str); if ($(id).textContent !== value) $(id).textContent = value; };
    let home = true, countdown, deadline = 0, rules, dirty = false, events = [], storedConfig;
    async function run(cmd) {
      if (!api.bridge) throw Error('当前环境没有 root 执行桥接');
      const r = await api.run(cmd);
      if (r.errno !== 0) throw Error('执行失败，请检查监听、连接状态和权限');
      return r.out.trim();
    }
    function bind(id, fn) {
      const btn = $(id);
      btn.disabled = !api.bridge;
      btn.addEventListener('click', async () => {
        if (btn.disabled) return;
        btn.disabled = true;
        try { await fn(); } catch (e) { api.toast(e.message); }
        finally { btn.disabled = !api.bridge; }
      });
    }
    function drawClock() {
      clearTimeout(countdown);
      if (!home || document.hidden) return;
      const left = Math.max(0,Math.ceil((deadline-Date.now())/1000));
      $('remaining').hidden = !left;
      if (!left) {
        if (deadline) { deadline=0; setTimeout(api.refresh,2100); }
        return;
      }
      text('remaining', Math.floor(left/60) + ':' + String(left%60).padStart(2,'0'));
      countdown = setTimeout(drawClock,1000);
    }
    document.addEventListener('visibilitychange', drawClock);
    function showRules(r) {
      if(r.length===8){
        $('lowStop').value=r[4]; $('fullStop').checked=!!r[5]; $('allowDays').value=r[6]; $('stopLogic').value=r[7];
      }
      $('connectDelay').value = r[0]; $('dataOnly').checked = !!r[1];
      $('useQuiet').checked = r[2] !== '-'; $('clockRange').hidden = !$('useQuiet').checked;
      $('quietStart').value = r[2] === '-' ? '22:00' : r[2];
      $('quietEnd').value = r[3] === '-' ? '07:00' : r[3];
      $('scene').value = Object.keys(scenes).find(k => String(scenes[k]) === String(r.slice(0,4))) || 'custom';
      $('ruleForm').disabled = !api.bridge;
    }
    function status(kv,cached) {
      const forced = !cached && kv.FORCED === '1';
      $('sessionGroup').disabled = !api.bridge || forced || cached || kv.USB !== '1' || kv.WATCHER !== '1';
      const active = !cached && kv.WATCHER === '1';
      const manual = !forced && !cached && /^[01]$/.test(kv.MANUAL);
      const reason = forced ? reasons.force_off : manual ? reasons[kv.MANUAL === '1' ? 'manual_on' : 'manual_off'] : active && reasons[kv.REASON];
      const pending = !forced && active && kv.PENDING === '1';
      const mismatch = forced ? kv.ADB === "1" : !manual && !pending && reason && /^[01]$/.test(kv.TARGET) && /^[01]$/.test(kv.ADB) && kv.ADB !== kv.TARGET;
      $('decision').hidden = !pending && !reason && !(kv.WATCHER === '0' && kv.WATCHER_NEEDED === '1');
      text('decisionText', pending ? (kv.VERIFY === 'retry' && kv.TARGET === '0' ? '正在关闭 USB 调试…' : '正在同步连接状态…') : reason === reasons.temporary && kv.SESSION === 'plug' ? reason + ' · 直到拔线' : reason || '监听未运行，请重启监听');
      const link = {data:'数据连接',charger:'充电器',unknown:'连接类型未知'}[kv.LINK];
      const stamp = manual ? kv.MANUAL_AT : kv.CHANGED;
      text('decisionMeta', pending ? '' : [mismatch ? '实际状态与规则不一致' : '',link,stamp ? new Date(Number(stamp)*1000).toLocaleTimeString() : ''].filter(Boolean).join(' · '));
      text('wirelessState', '无线调试：' + (cached ? '未知' : ({0:'已关闭',1:'已开启'}[kv.WIFI_ADB] || '未知')));
      deadline = !forced && active && Number(kv.REMAIN)>0 ? Date.now()+Number(kv.REMAIN)*1000 : 0;
      drawClock();
      if (!cached && valid(values(kv))) {
        const changed = String(rules) !== String(values(kv));
        rules = values(kv);
        if (changed && !dirty) showRules(rules);
      }
    }
    async function readRules() {
      const r = values(api.parseKV(await run('policy-status')));
      if (!valid(r)) throw Error('读取连接规则失败');
      rules = r;
      return r;
    }
    async function restoreRules(r) {
      if (!valid(r)) return false;
      if(r.length===4)r=r.concat([0,0,'all','any']);
      if (await run('policy-set ' + r.join(' ')) !== 'POLICY=1' || String(await readRules()) !== String(r)) return false;
      dirty = false; showRules(r); return true;
    }
    $('rulePanel').addEventListener('toggle', async () => {
      if (!$('rulePanel').open || dirty || !api.bridge) return;
      try { const r = await readRules(); if (!dirty) showRules(r); } catch(e) { api.toast(e.message); }
    });
    $('ruleForm').addEventListener('input', e => {
      dirty = true;
      if (e.target.id !== 'scene') $('scene').value = 'custom';
      $('clockRange').hidden = !$('useQuiet').checked;
    });
    $('scene').onchange = () => { dirty = true; const r = scenes[$('scene').value]; if (r) showRules(r); };
    bind('saveRules', async () => {
      const on = $('useQuiet').checked;
      const r = [$('connectDelay').valueAsNumber, Number($('dataOnly').checked), on ? $('quietStart').value : '-', on ? $('quietEnd').value : '-', $('lowStop').valueAsNumber,Number($('fullStop').checked),$('allowDays').value,$('stopLogic').value];
      if (!valid(r)) return api.toast('电量请填 0–99，延迟 0–300 秒，起止时间不能相同');
      api.toast(await restoreRules(r) ? '规则已保存' : '规则保存未确认');
    });
    let dates=new Map(),savingDate=false;
    function drawDates(){
      const box=$('dateList');box.textContent='';
      for(const [day,kind] of [...dates].sort()){
        const line=document.createElement('div'),del=document.createElement('button');
        line.className='tool-line';
        del.textContent='移除';del.onclick=()=>editDate(day,null);
        line.append(day.slice(0,4)+'-'+day.slice(4,6)+'-'+day.slice(6)+(kind==='work'?' 工作日':' 休息日'),del);
        box.append(line);
      }
    }
    async function editDate(day,kind){
      if(savingDate)return;
      if(!/^20\d{6}$/.test(day))return api.toast('请选择 2000–2099 年内的日期');
      const next=new Map(dates);
      if(kind)next.set(day,kind);else next.delete(day);
      if(next.size>128)return api.toast('最多设置 128 个日期');
      savingDate=true;$('calendarFields').disabled=true;
      try{
        const args=[...next].map(pair=>pair.join(':')).join(' ');
        if(await run('calendar-set '+args)!=='OK')throw Error('日期保存失败');
        dates=next;drawDates();
      }catch(e){api.toast(e.message)}
      finally{savingDate=false;$('calendarFields').disabled=!api.bridge}
    }
    $('markRest').onclick=()=>editDate($('specialDate').value.replace(/-/g,''),'rest');
    $('markWork').onclick=()=>editDate($('specialDate').value.replace(/-/g,''),'work');
    $('calendarPanel').ontoggle=async()=>{
      if(!$('calendarPanel').open||!api.bridge||savingDate)return;
      $('calendarFields').disabled=true;
      try{
        const data=await run('calendar-get');
        dates=new Map(data.split('\n').filter(line=>/^20\d{6} (work|rest)$/.test(line)).map(line=>line.split(' ')));
        drawDates();$('calendarFields').disabled=false;
      }catch(e){api.toast(e.message)}
    };
    const encodeName=s=>Array.from(new TextEncoder().encode(s),b=>b.toString(16).padStart(2,'0')).join('')||'-';
    function decodeName(hex){
      if(hex==='-')return '';
      if(!/^(?:[0-9a-f]{2}){1,32}$/.test(hex))throw Error('无法读取网络名称');
      return new TextDecoder('utf-8',{fatal:true}).decode(Uint8Array.from(hex.match(/../g),n=>parseInt(n,16)));
    }
    function contextArgs(){
      const name=encodeName($('netName').value), device=$('radioId').value.trim().toUpperCase()||'-';
      if(name.length>64 || (device!=='-'&&!/^(?:[A-F0-9]{2}:){5}[A-F0-9]{2}$/.test(device)))throw Error('网络名最多 32 字节，蓝牙地址格式为 AA:BB:CC:DD:EE:FF');
      const mode=$('combine').value, delay=$('idleSec').value;
      if(!['all','any'].includes(mode)||!['0','15','30','60','120','300','600'].includes(delay))throw Error('选项无效');
      return [name,device,mode,delay,+$('timeOn').checked].join(' ');
    }
    let contextDirty=false,envRevision=0;
    function setContext(data){
      const [name,device,mode,delay,enabled]=data.split(' ');
      $('netName').value=name==='invalid'?'':decodeName(name);
      $('radioId').value=device==='-'?'':device;
      $('combine').value=mode;$('idleSec').value=delay;$('timeOn').checked=enabled==='1';
      $('contextFields').disabled=!api.bridge;
      text('envHint',name==='invalid'?'配置损坏，已限制调试。请重新保存。':'');
    }
    $('contextFields').oninput=()=>{contextDirty=true;envRevision++};
    $('contextPanel').ontoggle=async()=>{
      if(!$('contextPanel').open||!api.bridge||contextDirty)return;
      const id=++envRevision;
      try{const data=await run('env-get');if(id===envRevision)setContext(data)}catch(e){api.toast(e.message)}
    };
    bind('loadWifi',async()=>{const ss=await run('current-wifi');$('netName').value=decodeName(ss);contextDirty=true;envRevision++});
    bind('probeEnv',async()=>{
      const value=contextArgs();
      const match=await run('env-check '+value);
      if(value===contextArgs())text('envHint',match==='YES'?'当前满足连接条件':'未匹配，或系统无法提供连接信息');
    });
    bind('storeEnv',async()=>{
      const value=contextArgs();
      if(!value.startsWith('- - ') && await run('env-check '+value)!=='YES'&&!confirm('当前无法匹配。保存后将限制 USB 调试，继续吗？'))return;
      if(value!==contextArgs())throw Error('内容已更改，请再次保存');
      if(await run('env-set '+value)!=='OK'||await run('env-get')!==value)throw Error('未能确认保存结果');
      contextDirty=value!==contextArgs();
      text('envHint',contextDirty?'还有未保存的修改':($('idleSec').value!=='0'&&storedConfig&&storedConfig.LOCK_CLOSE_ADB==='开启'?'已保存。锁屏立即关闭会优先执行。':'已保存，自动监听运行时生效'));
    });
    const shortcut=$('shortcutMode');
    const wifiLabel=value=>({0:'已关闭',1:'已开启'}[value]||'未知');
    let quickEpoch=0;
    async function updateWireless(){
      const epoch=++quickEpoch;
      const value=await run('wifi-state');
      if(epoch!==quickEpoch)return;
      text('wirelessState','无线调试：'+wifiLabel(value));
      text('quickMessage','无线调试：'+wifiLabel(value));
    }
    $('quickPanel').ontoggle=async()=>{
      if(!$('quickPanel').open||!api.bridge)return;
      try{
        if(shortcut.disabled){
          const value=await run('shortcut-get');
          shortcut.value=value;shortcut.disabled=shortcut.selectedIndex<0;
        }
        await updateWireless();
      }catch(e){api.toast(e.message)}
    };
    bind('saveShortcut',async()=>{
      const value=shortcut.value;
      if(shortcut.disabled||!['status','off','wifi-off','wireless','settings'].includes(value))throw Error('请选择有效操作');
      if(await run('shortcut-set '+value)!=='OK'||await run('shortcut-get')!==value)throw Error('保存未确认');
      api.toast('已保存模块操作');
    });
    bind('panelWifi',()=>run('wireless'));
    bind('panelDev',()=>run('dev-settings'));
    async function stopWireless(){
      if(!confirm('关闭无线调试会断开无线 ADB 连接，继续吗？'))return;
      ++quickEpoch;
      await run('wifi-off');
      await updateWireless();
    }
    bind('panelStop',stopWireless);
    bind('wifiStop',stopWireless);
    bind('authRead',async()=>{
      const out=await run('auth-ids');
      const ids=out.split('\n').filter(id=>/^[0-9a-f]{16}$/.test(id));
      if(out==='unknown'){
        const count=await run('auth-count');
        text('authInfo',/^\d+$/.test(count)?'已保存 '+count+' 条公钥，无法显示标识':'系统未提供可读的授权记录');
        return;
      }
      let previous=null;try{previous=localStorage.getItem('adb.auth.snapshot')}catch(_){}
      const known=new Set((previous||'').split(',').filter(Boolean));
      const removed=Array.from(known).filter(x=>!ids.includes(x)).length;
      const lines=ids.map(id=>id+(previous!==null&&!known.has(id)?'  新增':''));
      text('authInfo',['已保存 '+ids.length+' 个公钥'+(removed?'，移除 '+removed+' 个':'')].concat(lines).join('\n'));
      try{localStorage.setItem('adb.auth.snapshot',ids.join(','))}catch(_){}
    });
    bind('authSettings',()=>run('dev-settings'));
    async function timeReport(){
      const [data,counts]=await Promise.all([run('time-report'),run('count-report')]);
      const lines=[],totals=new Map();
      for(const row of counts.split('\n')){
        const c=row.match(/^(\d{8}) (\d+) (\d+) (\d+)$/);
        if(c)totals.set(c[1],'自动开 '+c[2]+' · 关 '+c[3]+' · 应用保护 '+c[4]);
      }
      for(const row of data.split('\n')){
        const m=row.match(/^(\d{4})(\d\d)(\d\d) (\d+) (\d+)$/);
        if(m)lines.push(m[2]+'/'+m[3]+'   '+Math.floor(m[4]/60)+' 分 '+m[4]%60+' 秒   /   '+Math.floor(m[5]/60)+' 分 '+m[5]%60+' 秒'+'\n'+(totals.get(m[1]+m[2]+m[3])||'本日无已记录的切换'));
      }
      $('dailyTime').textContent=lines.slice(-7).reverse().join('\n')||'暂无记录。在功能页的「环境与熄屏」中开启统计。';
    }
    bind('timeRead',timeReport);
    bind('timeClear',async()=>{if(confirm('清除本机调试时长和自动切换统计？')){await run('time-clear');await timeReport()}});
    $('timePanel').ontoggle=()=>{if($('timePanel').open)$('timeRead').click()};
    const session = $('sessionGroup');
    let sending = false;
    $('sessions').addEventListener('click', async e => {
      let arg = e.target.dataset.session;
      if (!arg || sending || session.disabled) return;
      if (arg === 'custom') arg = $('minutes').value;
      if (!/^(plug|pause|stop|resume)$/.test(arg) && (!/^[1-9]\d{0,3}$/.test(arg) || +arg>1440)) return api.toast('请输入 1–1440 分钟');
      sending = true;
      try {
        const reply = await run('session '+arg);
        if (!reply.startsWith('REQUEST=')) throw Error('请求未确认');
        api.toast('已提交，等待监听器更新'); setTimeout(api.refresh,350); setTimeout(api.refresh,1300);
      } catch (err) { api.toast(err.message); } finally { sending=false; }
    });
    const adbOn = document.querySelector('[data-action="adb-on"]');
    let hold, ignoreClick = false;
    function revealSessions() {
      clearTimeout(hold); ignoreClick = true;
      $('sessionPanel').open = true; $('sessionPanel').scrollIntoView({block:'nearest'});
    }
    adbOn.addEventListener('pointerdown', () => { ignoreClick=false; hold=setTimeout(revealSessions,550); });
    ['pointerup','pointercancel','pointerleave'].forEach(type => adbOn.addEventListener(type, () => clearTimeout(hold)));
    adbOn.addEventListener('contextmenu', e => { e.preventDefault(); revealSessions(); });
    adbOn.addEventListener('click', e => {
      if (ignoreClick && e.detail !== 0) { e.preventDefault(); e.stopImmediatePropagation(); }
      ignoreClick=false;
    },true);
    function renderEvents() {
      const list = $('historyList'), filter = $('eventFilter').value;
      list.textContent = '';
      events.forEach(([epoch,why,adb,usb]) => {
        if (filter !== 'all' && filter !== adb) return;
        const li = document.createElement('li'), time = document.createElement('time');
        time.textContent = new Date(+epoch*1000).toLocaleString();
        li.textContent = (reasons[why] || why) + ' · ADB ' + ({0:'关',1:'开'}[adb] || '未知') + ' · USB ' + ({0:'断开',1:'连接'}[usb] || '未知');
        li.appendChild(time); list.appendChild(li);
      });
      if (!list.children.length) list.textContent = '暂无匹配记录';
    }
    let eventRevision = 0;
    function drawWeek(){
      const box=$('weekChart'); box.textContent='';
      const days=Array.from({length:7},(_,i)=>{
        const d=new Date();d.setDate(d.getDate()-6+i);
        const rows=events.filter(e=>new Date(Number(e[0])*1000).toDateString()===d.toDateString());
        return [d.getMonth()+1+'/'+d.getDate(),rows.length,rows.filter(e=>e[1]==='guard').length];
      });
      const max=Math.max(1,...days.map(d=>d[1]));
      for(const [day,count,guard] of days){
        const row=document.createElement('div'),bar=document.createElement('progress');
        bar.max=max;bar.value=count;bar.style.width='32%';bar.setAttribute('aria-label',day);
        row.append(day+'  ',bar,'  '+count+' 条 · 应用保护 '+guard);box.append(row);
      }
    }
    $('weekly').ontoggle=()=>{if($('weekly').open)drawWeek()};
    async function readEvents() {
      const id = ++eventRevision, data = await run('events');
      if (id !== eventRevision) return;
      events = data.split('\n').map(s => s.split('|')).filter(row => row.length===4 && /^\d+$/.test(row[0]));
      renderEvents(); if($('weekly').open)drawWeek();
    }
    $('eventPanel').ontoggle = () => { if ($('eventPanel').open) $('readEvents').click(); };
    $('eventFilter').onchange = renderEvents;
    bind('readEvents',readEvents);
    bind('clearEvents',async () => { if (confirm(tr('清空本机操作历史？'))) { await run('events-clear'); await readEvents(); } });
    bind('exportEvents',async () => api.toast(await run('events-export')));
    bind('openWireless',async () => { await run('wireless'); });
    const checks = {ROOT:'Root 权限',CONFIG:'配置文件',APPLIST:'应用列表',USB_DETECT:'USB 状态读取',WATCHER:'监听服务',FOREGROUND:'前台应用识别',MANAGER:'管理器'};
    bind('safeReport',async()=>{
      const out=$('safeText'); out.hidden=true;out.value='';
      const kv=api.parseKV(await run('health'));
      out.value=['ADB 智能控制 '+api.version].concat(Object.keys(checks).filter(k=>k!=='MANAGER').map(k=>k+'='+(['0','1','skip'].includes(kv[k])?kv[k]:'unknown'))).join('\n');
      out.hidden=false;out.focus();out.select();
      try{await navigator.clipboard.writeText(out.value);api.toast('脱敏报告已复制')}catch(_){api.toast('已选中报告，可长按复制')}
    });
    bind('checkHealth',async () => {
      const kv = api.parseKV(await run('health'));
      const sec=await run('startup-time');
      if(/^\d+$/.test(sec))text('bootDuration','开机脚本耗时 '+sec+' 秒（含等待系统启动）');
      if (kv.WATCHER_NEEDED === '0') kv.WATCHER = 'skip';
      text('healthList', Object.keys(checks).map(k => checks[k] + '：' + (k==='MANAGER' ? kv[k] || '未知' : ({1:'正常',0:'请检查',skip:'未启用'}[kv[k]] || '未知'))).join('\n'));
      $('recoverWatch').hidden = kv.WATCHER !== '0';
    });
    bind('recoverWatch',async () => { await run('restart-watcher'); setTimeout(() => $('checkHealth').click(),1800); });
    function previous() {
      try { const rows = JSON.parse(localStorage.getItem(key)); return Array.isArray(rows) ? rows.slice(0,3) : []; } catch (_) { return []; }
    }
    function paintBackups() {
      const box = $('snapshots'); box.textContent = '';
      previous().forEach(row => {
        const b = document.createElement('button'); b.textContent = new Date(row.createdAt).toLocaleString();
        b.disabled = !api.bridge;
        b.onclick = () => { api.openBackup('import'); $('backupText').value = JSON.stringify(row,null,2); };
        box.appendChild(b);
      });
      if (!box.children.length) box.textContent = '暂无快照';
    }
    $('clearSnapshots').onclick = () => { if (confirm(tr('清除本机配置快照？'))) { localStorage.removeItem(key); paintBackups(); } };
    paintBackups();
    async function snapshot() {
      const apps = api.apps();
      if (!rules) { try { await readRules(); } catch (_) {} }
      if (!apps || !rules || !storedConfig) { api.toast('当前数据未读全，未生成快照'); return; }
      const state = {app:'disable_adb_inte',version:api.version,config:storedConfig,applist:apps,policy:rules,appearance:api.appearance()};
      const rows = previous();
      if (rows.length && JSON.stringify(Object.assign({},rows[0],{createdAt:undefined})) === JSON.stringify(state)) return;
      state.createdAt = new Date().toISOString();
      try { localStorage.setItem(key,JSON.stringify([state].concat(rows.slice(0,2)))); paintBackups(); }
      catch (_) { api.toast('本机快照保存失败'); }
    }
    async function preview(data) {
      if ('policy' in data && !valid(data.policy)) throw Error('连接规则格式不正确');
      const apps = api.apps();
      if (!apps || !storedConfig) throw Error('请先刷新状态');
      const summary = diff(data,{config:storedConfig,applist:apps,policy:await readRules(),appearance:api.appearance()});
      return confirm(tr('恢复预览') + '\n' + (summary || tr('没有检测到差异')) + '\n\n' + tr('确认恢复？'));
    }
    return { status, readRules, restoreRules, preview, snapshot,
      configLoaded: cfg => { storedConfig = cfg && api.backupConfig(cfg); },
      resetRules: () => { shortcut.value='status';dates.clear();drawDates();envRevision++;contextDirty=false;setContext('- - all 0 0');dirty = false; rules = [0,0,'-','-',0,0,'all','any']; showRules(rules); },
      page: name => { home = name === 'home'; drawClock(); } };
  };
})();
