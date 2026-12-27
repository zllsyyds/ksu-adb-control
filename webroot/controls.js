// SPDX-FileCopyrightText: 2026 zllsyyds
// SPDX-License-Identifier: MIT
/* 操作与验收。每个按钮绑定处理函数，run 把请求送到模块。异步返回后需要防止旧结果更新到新页面。验收报告把自动检测与人工填写分开。 */
// 连接规则由监听器裁决；页面只展示回读状态、更新本地倒计时。
(function () {
  'use strict';
  const reasons = {
    low_fence:'低电量保护，等待恢复阈值',hot_fence:'过热保护，等待降温',health_guard:'未确认电池健康状态',water_guard:'未确认接口干燥',initial_unlock:'等待主用户首次解锁',saver_guard:'省电条件限制',zen_guard:'勿扰条件限制',air_guard:'飞行模式限制',guard_wait:'应用保护结束，等待恢复',quota:'本周期已自动开启过',cooldown:'自动开启冷却中',nested:'嵌套条件保护生效',scene:'场景保护生效',invalid_rules:'高级配置无效，已限制调试',group:'组合保护生效',window:'处于禁止时段',hot:'电池温度过高',temp_unknown:'电池温度未知',not_charging:'未确认充电状态',force_off:'已暂停自动开启',
    network:'连接条件未满足',screen_off:'熄屏超时',screen_unknown:'无法确认屏幕状态',battery:'电量保护',calendar:'日期限制',combined:'电量与日期保护',battery_unknown:'电量未知，自动关闭',locked:'设备已锁屏', guard:'应用保护生效', quiet:'处于定时关闭时段', timeout:'插线已超时',
    disconnect_wait:'等待拔线延迟结束', unplug:'数据线已拔出', stop:'已请求关闭', expired:'临时调试已到期',
    pause:'自动开启已暂停', filtered:'未确认数据连接', delay:'等待延迟开启', temporary:'临时调试',
    connected:'插线自动开启', idle:'没有触发自动操作', manual_on:'手动开启', manual_off:'手动关闭'
  };
  const scenes = { daily:[3,1,'-','-'], dev:[0,0,'-','-'], safe:[10,1,'22:00','07:00'] };
  const key = 'adb_control_snapshots_v1';
  // valid：先判断输入或环境是否符合要求。调用者需要处理不合格的情况，不能继续当成成功。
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
    const pending20=new Map();
    function run(cmd) {
      if(cmd==='events-clear'||cmd==='time-clear')pending20.clear();
      if(!['time-report','count-report','links','events'].includes(cmd))return invoke20(cmd);
      if(!pending20.has(cmd))pending20.set(cmd,invoke20(cmd).finally(()=>pending20.delete(cmd)));
      return pending20.get(cmd)
    }
    async function invoke20(cmd) {
      if (!api.bridge) throw Error('当前环境没有 root 执行桥接');
      const r = await api.run(cmd);
      if (r.errno !== 0) throw Error('执行失败，请检查监听、连接状态和权限');
      return r.out.trim();
    }
    // bind：准备运行所需的状态或连接。重复初始化时要留意是否产生了重复监听。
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
    let duration=0,renewShown=false;
    // drawClock：把当前数据转换成屏幕能显示的元素。重新绘制不代表设置已经写入系统。
    function drawClock() {
      clearTimeout(countdown);
      if (!home || document.hidden) return;
      const left = Math.max(0,Math.ceil((deadline-Date.now())/1000));
      $('remaining').hidden = !left;
      $('sessionBar').hidden=!left;
      if(left){$('sessionBar').max=Math.max(duration,left);$('sessionBar').value=left}
      if (!left) {
        if(deadline){deadline=0;setTimeout(()=>{if(home&&!document.hidden&&!deadline)api.refresh()},2100)}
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
      $('ruleForm').disabled = !api.bridge;warn();
    }
    function status(kv,cached) {
      const forced = !cached && kv.FORCED === '1';
      const disabled=!api.bridge || forced || !!cached || kv.USB !== '1' || kv.WATCHER !== '1';
      if($('sessionGroup').disabled!==disabled)$('sessionGroup').disabled=disabled;
      const renew=!disabled&&kv.SESSION==='timer'&&Number(kv.REMAIN)>0;
      if(renew!==renewShown){renewShown=renew;document.querySelectorAll('[data-session^=extend]').forEach(b=>b.hidden=!renew)}
      const active = !cached && kv.WATCHER === '1';
      const manual = !forced && !cached && /^[01]$/.test(kv.MANUAL);
      const reason = forced ? reasons.force_off : manual ? reasons[kv.MANUAL === '1' ? 'manual_on' : 'manual_off'] : active && reasons[kv.REASON];
      const pending = !forced && active && kv.PENDING === '1';
      const mismatch = forced ? kv.ADB === "1" : !manual && !pending && reason && /^[01]$/.test(kv.TARGET) && /^[01]$/.test(kv.ADB) && kv.ADB !== kv.TARGET;
      $('decision').hidden = !pending && !reason && !(kv.WATCHER === '0' && kv.WATCHER_NEEDED === '1');
      $('decisionText').hidden=!!(reason===reasons.unplug&&!pending&&!mismatch&&kv.USB==='0');
      text('decisionText', pending ? (kv.VERIFY === 'retry' && kv.TARGET === '0' ? '正在关闭 USB 调试…' : '正在同步连接状态…') : reason === reasons.temporary && kv.SESSION === 'plug' ? reason + ' · 直到拔线' : reason || '监听未运行，请重启监听');
      const link = {data:'数据连接',charger:'充电器',unknown:'连接类型未知'}[kv.LINK];
      const stamp = manual ? kv.MANUAL_AT : kv.CHANGED;
      text('decisionMeta', pending ? '' : [mismatch ? '实际状态与规则不一致' : '',link,stamp ? new Date(Number(stamp)*1000).toLocaleTimeString() : ''].filter(Boolean).join(' · '));
      text('wirelessState', '无线调试：' + (cached ? '未知' : ({0:'已关闭',1:'已开启'}[kv.WIFI_ADB] || '未知')));
      const oldDeadline=deadline;
      deadline = !forced && active && Number(kv.REMAIN)>0 ? Date.now()+Number(kv.REMAIN)*1000 : 0;
      if(!deadline||Math.abs(oldDeadline-deadline)>2000)duration=Number(kv.REMAIN)||0;
      drawClock();
      const nextRules=!cached&&values(kv);
      if (nextRules && valid(nextRules)) {
        const changed = String(rules) !== String(nextRules);
        rules = nextRules;
        if (changed && !dirty) showRules(rules);
        const summary=nextRules[0]+' 秒 · '+(nextRules[1]?'数据连接':'全部连接');
        if($('fs-rules'))text('fs-rules',summary);
      }
    }
    function ruleIssues(r) {
      if(!valid(r)) return ['请检查时间范围、延迟和电量阈值。'];
      const c=storedConfig||{}, tips=[];
      if(c.AUTO_SWITCH==='关闭')tips.push('总开关已关，自动规则暂不执行。');
      if(Number(c.ADB_TIMEOUT)>0 && r[0]>=Number(c.ADB_TIMEOUT)*60)tips.push('开启延迟不短于插线超时，自动开启不会生效。');
      if(c.UNPLUG_ADB_OFF==='关闭' && c.STOP_ADBD==='开启')tips.push('拔线关闭未启用，拔线时不会自动强停。');
      if(c.PLUG_ADB_ON==='关闭' && r[0])tips.push('插线自动开启已关，延迟仍会影响临时调试。');
      if(r[7]==='both' && (r[6]==='all'||!(r[4]||r[5])))tips.push('同时满足只在电量和日期限制都启用时生效。');
      return tips;
    }
    function warn(){
      const tips=ruleIssues(formRules());
      text('ruleWarning',tips.join('\n'));$('ruleWarning').hidden=!tips.length;
      $('fixRules').hidden=!tips.some(t=>t.startsWith('开启延迟')||t.startsWith('同时满足'));
    }
    $('ruleForm').addEventListener('input',e=>{if(e.target.id!=='sceneName')warn()});
    // readRules：从已有来源取得数据。空值可能意味着尚未配置，也可能是来源暂时不可用。
    async function readRules() {
      const r = values(api.parseKV(await run('policy-status')));
      if (!valid(r)) throw Error('读取连接规则失败');
      rules = r;
      return r;
    }
    // restoreRules：从保存的状态尝试恢复。注意区分恢复文件与让系统重新读取文件。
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
      if(e.target.id==='sceneName')return;
      dirty = true;
      if (e.target.id !== 'scene') $('scene').value = 'custom';
      $('clockRange').hidden = !$('useQuiet').checked;
    });
    $('scene').onchange = () => { dirty = true; const r = scenes[$('scene').value]; if (r) showRules(r); };
    function formRules(){
      const on = $('useQuiet').checked;
      const r = [$('connectDelay').valueAsNumber, Number($('dataOnly').checked), on ? $('quietStart').value : '-', on ? $('quietEnd').value : '-', $('lowStop').valueAsNumber,Number($('fullStop').checked),$('allowDays').value,$('stopLogic').value];
      return r;
    }
    bind('saveRules', async () => {
      const r=formRules();
      if (!valid(r)) return api.toast('电量请填 0–99，延迟 0–300 秒，起止时间不能相同');
      api.toast(await restoreRules(r) ? '规则已保存' : '规则保存未确认');
    });
    // Measured rows: only visible items and a buffer retain DOM and listeners.
    function showRows32(box,rows,render,estimate){
      box._clear32?.();box.replaceChildren();
      if(rows.length<=24){rows.forEach((x,i)=>box.append(render(x,i)));return}
      const list=box.tagName==='OL'||box.tagName==='UL',tag=list?'li':'div';
      const spacer=()=>{const n=document.createElement(tag);n.style.cssText='padding:0;margin:0;border:none;list-style:none;pointer-events:none';n.setAttribute('aria-hidden','true');return n};
      const top=spacer(),bottom=spacer(),live=new Map(),sizes=Array(rows.length).fill(estimate);
      box.classList.add('window32');box.append(top,bottom);box.scrollTop=0;
      let raf=0,dead=false,lastWidth=0;
      function queue(){if(!dead&&!raf)raf=requestAnimationFrame(paint)}
      const resize=typeof ResizeObserver==='function'?new ResizeObserver(queue):null;
      // paint：把当前数据转换成屏幕能显示的元素。重新绘制不代表设置已经写入系统。
      function paint(){
        raf=0;if(dead)return;
        if(box.clientWidth&&box.clientWidth!==lastWidth){lastWidth=box.clientWidth;sizes.fill(estimate)}
        let offset=box.scrollTop,start=0,y=0;
        while(start<rows.length-1&&y+sizes[start]<offset-2*estimate)y+=sizes[start++];
        let end=start,z=y;
        while(end<rows.length&&z<offset+(box.clientHeight||440)+3*estimate)z+=sizes[end++];
        for(const [i,n] of live)if(i<start||i>=end){resize?.unobserve(n);n.remove();live.delete(i)}
        let next=bottom;
        for(let i=end-1;i>=start;i--){
          let n=live.get(i);
          if(!n){n=render(rows[i],i);n.setAttribute('aria-posinset',i+1);n.setAttribute('aria-setsize',rows.length);box.insertBefore(n,next);live.set(i,n);resize?.observe(n)}
          next=n
        }
        top.style.height=y+'px';
        let tail=0;for(let i=end;i<rows.length;i++)tail+=sizes[i];bottom.style.height=tail+'px';
        let shift=0,p=y;
        for(let i=start;i<end;i++){
          const h=live.get(i).offsetHeight;
          if(h&&h!==sizes[i]){if(p+sizes[i]<=offset)shift+=h-sizes[i];sizes[i]=h;queue()}
          p+=sizes[i]
        }
        if(shift)box.scrollTop+=shift
      }
      box._clear32=()=>{dead=true;cancelAnimationFrame(raf);resize?.disconnect();box.removeEventListener('scroll',queue);box.classList.remove('window32');delete box._clear32};
      box.addEventListener('scroll',queue,{passive:true});resize?.observe(box);paint()
    }
    let dates=new Map(),savingDate=false;
    // drawDates：把当前数据转换成屏幕能显示的元素。重新绘制不代表设置已经写入系统。
    function drawDates(){
      const box=$('dateList');box.textContent='';
      showRows32(box,[...dates].sort(),([day,kind])=>{
        const line=document.createElement('div'),del=document.createElement('button');
        line.className='tool-line';
        del.textContent='移除';del.onclick=()=>editDate(day,null);
        line.append(day.slice(0,4)+'-'+day.slice(4,6)+'-'+day.slice(6)+(kind==='work'?' 工作日':' 休息日'),del);
        return line;
      },54)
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
    // decodeName：把存储或传输用的文本还原成程序可以处理的值。遇到错误格式需要保留失败结果。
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
    // updateWireless：处理无线调试相关信息。无线通道和数据线通道要分别判断，不能只看进程是否存在。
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
    // stopWireless：处理无线调试相关信息。无线通道和数据线通道要分别判断，不能只看进程是否存在。
    async function stopWireless(){
      if(!confirm('关闭无线调试会断开无线 ADB 连接，继续吗？'))return;
      ++quickEpoch;
      await run('wifi-off');
      await updateWireless();
    }
    bind('panelStop',stopWireless);
    bind('wifiStop',stopWireless);
    bind('authRead',async()=>{
      $('due32')?.remove();$('knownHosts')._clear32?.();$('knownHosts').replaceChildren();
      const out=await run('auth-ids');
      const ids=out.split('\n').filter(id=>/^[0-9a-f]{16}$/.test(id));
      if(out==='unknown'){
        const count=await run('auth-count');
        text('authInfo',/^\d+$/.test(count)?'已保存 '+count+' 条公钥，无法显示标识':'系统未提供可读的授权记录');
        return;
      }
      let previous=null;try{previous=Store11.getItem('adb.auth.snapshot')}catch(_){}
      const deadlines=new Map((await run('leases').catch(()=>'')).split('\n').map(v=>v.split(' ')));
      const known=new Set((previous||'').split(',').filter(Boolean));
      const idSet32=new Set(ids),removed=Array.from(known).filter(x=>!idSet32.has(x)).length;
      const expired10=[];
      for(const id of ids)try{
        const key='adb.review.'+id,x=JSON.parse(Store11.getItem(key)||'null');
        if(!x||!Number.isFinite(x.first))Store11.setItem(key,JSON.stringify({first:Date.now()}));
        else if(x.until&&x.until<=Date.now())expired10.push(id)
      }catch(_){}
      showRows32($('knownHosts'),ids,id=>{
        const row=document.createElement('div'),label=document.createElement('span'),edit=document.createElement('button');
        row.className='local-entry';
        const nameKey='adb.device.'+id;
        const draw=()=>{let name='';try{name=Store11.getItem(nameKey)||''}catch(_){}
          label.textContent=(name?name+' · ':'')+id+(previous!==null&&!known.has(id)?'  新增':'');};
        edit.textContent='备注';
        edit.onclick=()=>{try{
          const name=prompt('本机备注，留空删除',Store11.getItem(nameKey)||'');
          if(name===null)return;
          if(name.trim())Store11.setItem(nameKey,name.trim().slice(0,32));else Store11.removeItem(nameKey);
          draw();
        }catch(_){api.toast('备注保存失败')}};
        const revoke=document.createElement('button');revoke.textContent='撤销';
        revoke.onclick=async()=>{
          if(!confirm('撤销 '+label.textContent+' 的 ADB 授权？该电脑可能立即断开，下次需要重新授权。'))return;
          revoke.disabled=true;
          try{
            const result=await run('auth-revoke '+id);
            if(result==='OK'||result==='STALE'){
              row.remove();api.toast(result==='OK'?'已确认该公钥被移除':'记录已变化，请重新核对');$('authRead').click();
            }else text('authInfo','未确认撤销，请刷新核对或使用系统授权设置。');
          }catch(_){text('authInfo','无法撤销，请使用系统授权设置。')}
          finally{revoke.disabled=false}
        };
        const review=document.createElement('button'),info=document.createElement('small');
        const reviewKey='adb.review.'+id;
        // readReview：把当前数据转换成屏幕能显示的元素。重新绘制不代表设置已经写入系统。
        function readReview(){
          try{
            let state=JSON.parse(Store11.getItem(reviewKey)||'null');
            if(!state||!Number.isFinite(state.first)){
              state={first:Date.now()};Store11.setItem(reviewKey,JSON.stringify(state))
            }
            const date=t=>new Date(t).toLocaleDateString();
            info.textContent=(state.trusted&&(!state.until||state.until>Date.now())?'本机已标记可信 · ':'待确认 · ')+'首次记录 '+date(state.first)+(state.until?(state.until<=Date.now()?' · 已到复核日期':' · 下次复核 '+date(state.until)):'');
            return state
          }catch(_){info.textContent='本机记录不可用';return null}
        }
        review.textContent='复核';
        review.onclick=()=>{
          const state=readReview();if(!state)return;
          const days=prompt('多少天后提醒复核？输入 0 取消。仅在查看列表时提示，不会自动撤销授权。','30');
          if(days===null)return;
          if(!/^(0|[1-9][0-9]{0,2})$/.test(days))return api.toast('请输入 0 到 999');
          state.until=+days?Date.now()+86400000*Number(days):0;
          try{Store11.setItem(reviewKey,JSON.stringify(state));readReview()}catch(_){api.toast('保存失败')}
        };
        const trust10=document.createElement('button');trust10.textContent='本机信任标记';
        trust10.onclick=()=>{
          const state=readReview();if(!state)return;
          if(!confirm('仅更改本地标记，不改变系统授权，也不代表当前连接的电脑。继续？'))return;
          state.trusted=!state.trusted;
          if(state.trusted&&state.until&&state.until<=Date.now())state.until=0;
          try{Store11.setItem(reviewKey,JSON.stringify(state));readReview()}catch(_){api.toast('无法保存')}
        };
        readReview();
        const expire11=document.createElement('button'),end=deadlines.get(id);
        expire11.textContent=end?'取消到期撤销 · '+new Date(+end*1000).toLocaleString():'定时撤销';
        expire11.onclick=async()=>{
          const v=end?'cancel':prompt('分钟数可选 10、30、60、1440、10080。仅对已授权密钥生效。自动监听需保持开启，无线或有线占用时推迟。','60');
          if(v===null||!['10','30','60','1440','10080','cancel'].includes(v))return;
          if(!confirm(v==='cancel'?'取消定时撤销？':'到期后尝试撤销此公钥，系统可能要求重新授权。确认？'))return;
          try{if(await run('lease '+id+' '+v)!=='OK')throw Error();$('authRead').click()}catch(_){api.toast('请检查监听状态和系统支持')}
        };
        draw();row.append(label,edit,review,trust10,expire11,revoke);row.style.flexWrap='wrap';const item=document.createElement('div');item.append(row,info);return item
      },170);
      if(expired10.length){
        const expire=document.createElement('button');expire.textContent='复查到期授权 · '+expired10.length;
        expire.onclick=async()=>{
          const due=expired10.filter(id=>{try{const x=JSON.parse(Store11.getItem('adb.review.'+id));return x?.until&&x.until<=Date.now()}catch(_){return false}});
          if(!due.length||!confirm('确认撤销以下已到复核日期的系统授权？连接可能断开。\n'+due.join('\n')))return;
          expire.disabled=true;
          try{for(const id of due){if(!/^[a-f0-9]{16}$/.test(id))continue;const res=await run('auth-revoke '+id);if(!['OK','STALE'].includes(res))break}}
          catch(_){api.toast('部分授权未确认')}finally{expire.disabled=false;$('authRead').click()}
        };$('knownHosts').before(expire);expire.id='due32'
      }

      text('authInfo','已保存 '+ids.length+' 个公钥'+(removed?'，移除 '+removed+' 个':''));
      try{
        const timeline=JSON.parse(Store11.getItem('adb.auth.changes')||'[]');
        if(previous!==null&&Array.isArray(timeline)){
          const now=Date.now();
          for(const id of ids.filter(id=>!known.has(id)))timeline.unshift([now,'新增',id]);
          for(const id of [...known].filter(id=>!idSet32.has(id)))timeline.unshift([now,'移除',id]);
          Store11.setItem('adb.auth.changes',JSON.stringify(timeline.slice(0,40)));
        }
        Store11.setItem('adb.auth.snapshot',ids.join(','));
        $('authChanges').textContent=timeline.slice(0,40).map(([when,op,id])=>new Date(when).toLocaleString()+' '+op+' '+id).join('\n')||'暂无变化';
      }catch(_){}
    });
    $('clearAuthChanges').onclick=()=>{if(confirm('清除本机授权变动记录？不会撤销授权。')){Store11.removeItem('adb.auth.changes');Store11.removeItem('adb.auth.snapshot');$('authChanges').textContent=''}};
    bind('clearAliases',async()=>{
      if(!confirm('只清除本机备注，不撤销授权。继续吗？'))return;
      for(const k of Object.keys(localStorage))if(k.startsWith('adb.device.'))Store11.removeItem(k);
      $('authRead').click();
    });
    bind('authSettings',()=>run('dev-settings'));
    let last19=0,busy19=false,rev19=0;
    // reset19：结束当前工作或清理旧状态。检查操作针对的是页面、临时数据还是持久配置。
    function reset19(){rev19++;last19=0;$('report19').replaceChildren();if($('pageRecords').classList.contains('active'))report19()}
    // report19：为定位问题整理运行信息。记录只代表采样当时，不能替代最新回读。
    async function report19(){
      const root=$('report19'),id=rev19;
      if(!root||busy19||Date.now()-last19<15000||document.hidden)return;
      if(!api.bridge){root.textContent='连接管理器后可查看真实统计';return}
      busy19=true;
      if(!root.firstChild)root.textContent='正在读取本机记录…';
      try{
        const [times,counts,links,history]=await Promise.all(['time-report','count-report','links','events'].map(cmd=>run(cmd).catch(()=>null)));
        if(id!==rev19||document.hidden||!$('pageRecords').classList.contains('active'))return;
        const row=(p,tag,t,c='')=>{let e=document.createElement(tag);e.className=c;e.textContent=t;p.append(e);return e};
        const key=d=>[d.getFullYear(),('0'+(d.getMonth()+1)).slice(-2),('0'+d.getDate()).slice(-2)].join('');
        const days=Array.from({length:7},(_,i)=>{const d=new Date();d.setDate(d.getDate()-6+i);return key(d)});
        const today=days[6],ts=new Map();
        for(const l of (times||'').split('\n'))if(/^\d{8} \d+ \d+$/.test(l)){const [k,s]=l.split(' ');ts.set(k,+s)}
        const ct=(counts||'').split('\n').find(l=>l.startsWith(today+' ')&&/^\d{8}( \d+){3,4}$/.test(l))?.split(' ');
        const recent=(links||'').split('\n').filter(l=>/^\d+ [01] \d+ (0|1|unknown)$/.test(l)).map(l=>l.split(' '));
        const n=recent.filter(r=>r[1]==='1'&&key(new Date(+r[0]*1000))===today).length;
        const frag=document.createDocumentFragment(),head=row(frag,'div','','reportHead19');row(head,'strong','今日概览');
        row(head,'button','刷新','editBtn19').onclick=()=>{last19=0;report19()};
        const m=row(frag,'div','','metrics19');
        for(const [name,val] of [['调试时长',ts.has(today)?Math.floor(ts.get(today)/60)+' 分':'—'],['连接次数',n?String(n):'—'],['自动开关',ct?String(+ct[1]+ +ct[2]):'—']]){
          const cell=row(m,'div','');row(cell,'small',name);row(cell,'b',val)
        }
        row(frag,'small','连接次数按最近 2048 条变化统计 · — 表示无数据');
        const tools=row(frag,'div','','period20'),board=row(frag,'div','','board20'),detail=row(frag,'p','','row-desc');
        const select=(p,opts,label)=>{const s=row(p,'select','');s.setAttribute('aria-label',label);for(const [v,t] of opts)s.add(new Option(t,v));return s};
        const switches21=new Map(),links21=new Map();
        for(const l of (counts||'').split('\n')){const c=l.match(/^(\d{8}) (\d+) (\d+) (\d+)(?: (\d+))?$/);if(c)switches21.set(c[1],+c[2]+ +c[3])}
        for(const r of recent){const k=key(new Date(+r[0]*1000));links21.set(k,(links21.get(k)||0)+Number(r[1]))}
        const period=select(tools,[[7,'近 7 天'],[30,'近 30 天'],['today','今天'],['yesterday','昨天'],['week','本周'],['month','本月'],[0,'自定义']],'调试时长范围');
        const style=select(tools,[['bar','柱状图'],['line','折线图']],'图表类型');
        const metric=select(tools,[['time','调试时长'],['links','连接次数'],['auto','自动开关']],'统计项目');
        const dates=row(frag,'div','','period20'),date=(v,label)=>{const f=row(dates,'input','');f.type='date';f.setAttribute('aria-label',label);f.value=iso(v);f.max=iso(today);return f};
        function iso(k){return k.slice(0,4)+'-'+k.slice(4,6)+'-'+k.slice(6)}
        const start=date(days[0],'开始日期'),end=date(today,'结束日期');
        function plot(){
          const values21=metric.value==='time'?ts:metric.value==='links'?links21:switches21, timed=values21===ts;
          board.onscroll=null;board.replaceChildren();detail.textContent='';dates.hidden=period.value!=='0';
          let keys=[];
          if(!dates.hidden){
            if(!start.value||!end.value||start.value>end.value||end.value>end.max){detail.textContent='请选择有效日期';return}
            for(let d=new Date(start.value+'T12:00:00');key(d)<=end.value.replace(/-/g,'')&&keys.length<367;d.setDate(d.getDate()+1))keys.push(key(d));
            if(keys.length>366){detail.textContent='一次最多查看 366 天';return}
          }else if(period.value==='yesterday'){const d=new Date();d.setDate(d.getDate()-1);keys.push(key(d))}
          else for(let i=({today:1,week:(new Date().getDay()||7),month:new Date().getDate()}[period.value]||Number(period.value))-1;i>=0;i--){let d=new Date();d.setDate(d.getDate()-i);keys.push(key(d))}
          if(!keys.some(k=>values21.has(k))){detail.textContent=times===null?'读取失败，请刷新':'此时间段没有对应记录';return}
          detail.textContent='已记录合计 '+(timed?Math.floor(keys.reduce((n,k)=>n+(values21.get(k)||0),0)/60)+' 分':keys.reduce((n,k)=>n+(values21.get(k)||0),0)+' 次');const max=Math.max(1,...keys.map(k=>values21.get(k)||0)),graph=row(board,'div','','graph19');
          graph.style.width='max(100%,'+keys.length*37+'px)';
          const virtual=keys.length>60;
          let picked='',frame=0,last='';
          // paint26：把当前数据转换成屏幕能显示的元素。重新绘制不代表设置已经写入系统。
          function paint26(){
          const start26=virtual?Math.max(0,Math.floor(board.scrollLeft/37)-8):0;
          const stop26=virtual?Math.min(keys.length,start26+Math.max(32,Math.ceil(board.clientWidth/37)+17)):keys.length;
          if(last===start26+':'+stop26)return;
          last=start26+':'+stop26;
          graph.replaceChildren();
          if(virtual){graph.style.boxSizing='border-box';graph.style.paddingLeft=start26*37+'px';graph.style.paddingRight=(keys.length-stop26)*37+'px'}
          let prev=null;
          for(const k of keys.slice(start26,stop26)){
            const s=values21.get(k),cell=row(graph,'button',''),h=s==null?0:Math.round(64*s/max);
            const title=iso(k)+' · '+(s==null?'未记录':!timed?s+' 次':Math.floor(s/3600)+' 小时 '+Math.floor(s%3600/60)+' 分 '+s%60+' 秒');
            cell.setAttribute('aria-label',title);
            if(picked===k)cell.classList.add('pick20');
            cell.onclick=()=>{picked=k;detail.textContent=title;graph.querySelector('.pick20')?.classList.remove('pick20');cell.classList.add('pick20')};
            row(cell,'small',s==null?'—':!timed?s+'次':s<60?s+'秒':Math.floor(s/60)+'分');
            const bar=row(cell,'i','');bar.style.height=h+3+'px';
            if(s==null)bar.style.visibility='hidden';
            else if(style.value==='line'){
              bar.className='point20';
              if(prev)bar.classList.add('line20')
            }else if(s===0)bar.className='zero20';
            prev=s==null?null:{h};row(cell,'small',+k.slice(4,6)+'/'+ +k.slice(6))
          }
          requestAnimationFrame(()=>{if(!graph.isConnected)return;
            if(style.value==='line'){let prev=null;const positions=Array.from(graph.querySelectorAll('i'),dot=>[dot,dot.parentNode.offsetLeft]);
            let prevX=0;for(const [dot,x] of positions){
              if(dot.style.visibility==='hidden'){prev=null;continue}
              if(prev){const dx=x-prevX,dy=parseFloat(prev.style.height)-parseFloat(dot.style.height);dot.style.setProperty('--len',Math.hypot(dx,dy)+'px');dot.style.setProperty('--angle',Math.atan2(-dy,-dx)+'rad')}
              prev=dot;prevX=x
            }}
          });
          }
          paint26();
          if(virtual)board.onscroll=()=>{if(!frame)frame=requestAnimationFrame(()=>{frame=0;if(graph.isConnected)paint26()})};
          requestAnimationFrame(()=>{if(graph.isConnected){board.scrollLeft=board.scrollWidth;paint26()}});
        }
        for(const el of [start,end,period,style,metric])el.onchange=plot;plot();
        row(frag,'h3','操作时间线');
        const level=select(frag,[['all','全部事件'],['normal','正常'],['warn','警告'],['error','错误']],'事件级别');
        const list=row(frag,'div','','list20');
        const rows=(history||'').split('\n').map(l=>l.split('|')).filter(r=>r.length===4&&/^\d+$/.test(r[0])).sort((a,b)=>b[0]-a[0]);
        // timeline：处理时间。表示持续时长的数值与日历时间不能直接互相替代。
        function timeline(expanded=false){
          list._clear32?.();list.replaceChildren();const matched=[];let lastDay='';
          for(const [t,why,adb,usb] of rows){
            const msg=String(reasons[why]||why);
            const kind=/fail|error|异常|失败/i.test(why+msg)?'error':/warn|conflict|冲突|警告|纠正/i.test(why+msg)?'warn':'normal';
            if(level.value!=='all'&&level.value!==kind)continue;
            const key=new Date(+t*1000).toLocaleDateString();
            matched.push({t,why,adb,usb,msg,kind,day:key!==lastDay?key:''});lastDay=key
          }
          showRows32(list,expanded?matched:matched.slice(0,6),({t,why,adb,usb,msg,kind,day})=>{
            const entry=document.createElement('div');if(day)row(entry,'h4',day);
            const item=row(entry,'details','','log20 '+kind);
            const head=row(item,'summary','','event19');
            const d=new Date(+t*1000);row(head,'time',d.toLocaleTimeString([],{hour:'2-digit',minute:'2-digit'}));row(head,'span',msg.slice(0,120));row(head,'small',adb==='1'?'开启':adb==='0'?'关闭':'—');
            row(item,'p',d.toLocaleString()+' · '+why+' · USB '+(usb==='1'?'已连接':usb==='0'?'未连接':'未知'),'row-desc')
            return entry
          },78);
          if(!expanded&&matched.length>6)row(list,'button','查看更多','item19').onclick=()=>timeline(true);
          if(!matched.length)row(list,'p',history===null?'读取失败':'暂无匹配记录','row-desc')
        }
        level.onchange=()=>timeline();timeline()
        root.replaceChildren(frag);last19=Date.now()
      }finally{busy19=false;if(id!==rev19&&$('pageRecords').classList.contains('active'))report19()}
    }

    // timeReport：处理时间。表示持续时长的数值与日历时间不能直接互相替代。
    async function timeReport(){
      const [data,counts]=await Promise.all([run('time-report'),run('count-report')]);
      const lines=[],totals=new Map();
      for(const row of counts.split('\n')){
        const c=row.match(/^(\d{8}) (\d+) (\d+) (\d+)(?: (\d+))?$/);
        if(c)totals.set(c[1],'自动开 '+c[2]+' · 关 '+c[3]+' · 应用保护 '+c[4]+' · 纠正 '+(c[5]||0));
      }
      for(const row of data.split('\n')){
        const m=row.match(/^(\d{4})(\d\d)(\d\d) (\d+) (\d+)$/);
        if(m)lines.push(m[2]+'/'+m[3]+'   '+Math.floor(m[4]/60)+' 分 '+m[4]%60+' 秒   /   '+Math.floor(m[5]/60)+' 分 '+m[5]%60+' 秒'+'\n'+(totals.get(m[1]+m[2]+m[3])||'本日无已记录的切换'));
      }
      const total=data.split('\n').reduce((sum,row)=>{const m=row.match(/^\d{8} (\d+) \d+$/);return sum+(m?Number(m[1]):0)},0);
      $('dailyTime').textContent=(lines.length?'已记录合计 '+Math.floor(total/3600)+' 小时 '+Math.floor(total%3600/60)+' 分\n':'')+(lines.slice(-7).reverse().join('\n')||'暂无记录。在功能页的「环境与熄屏」中开启统计。');
    }
    bind('loadLinks',async()=>{
      const rows=(await run('links')).split('\n').reverse().map(line=>{
        const m=/^(\d+) ([01]) (\d+) ([01]|unknown)$/.exec(line);
        return m?new Date(+m[1]*1000).toLocaleString()+' · '+(m[2]==='1'?'已连接':'已拔出 · '+Math.floor(m[3]/60)+'分'+m[3]%60+'秒')+' · 调试'+({1:'开',0:'关',unknown:'未知'}[m[4]]):'';
      }).filter(Boolean);
      let offset=0;
      // render：把当前数据转换成屏幕能显示的元素。重新绘制不代表设置已经写入系统。
      function render(){
        text('linkRows',rows.slice(offset,offset+80).join('\n')||'暂无记录，请在环境与熄屏中开启统计。');
        $('prevLink27').disabled=offset===0;$('nextLink27').disabled=offset+80>=rows.length;
      }
      $('prevLink27').onclick=()=>{offset=Math.max(0,offset-80);render()};
      $('nextLink27').onclick=()=>{if(offset+80<rows.length){offset+=80;render()}};
      render();
    });
    $('linksPanel').ontoggle=()=>{if($('linksPanel').open)$('loadLinks').click()};
    bind('timeRead',timeReport);
    bind('timeClear',async()=>{if(confirm('清除调试时长、自动切换统计和连接记录？')){await run('time-clear');reset19();text('linkRows','');for(const k of ['prevLink27','nextLink27']){$(k).onclick=null;$(k).disabled=true}await timeReport()}});
    $('timePanel').ontoggle=()=>{if($('timePanel').open)$('timeRead').click()};
    const session = $('sessionGroup');
    let sending = false;
    $('sessions').addEventListener('click', async e => {
      let arg = e.target.dataset.session;
      if (!arg || sending || session.disabled) return;
      if (arg === 'custom') arg = $('minutes').value;
      if(arg==='clock'){
        const clock=$('pauseClock').value;if(!/^\d\d:\d\d$/.test(clock))return api.toast('请选择暂停结束时间');
        const now=new Date(),end=new Date();end.setHours(...clock.split(':').map(Number),0,0);
        if(end<=now)end.setDate(end.getDate()+1);
        const delay=Math.ceil((end-now)/60000);if(delay>1440)return api.toast('暂停时长不能超过一天');
        if(!confirm('暂停普通自动开启约 '+delay+' 分钟，拔线后结束。继续吗？'))return;
        sending=true;
        try{if(!(await run('session pause-min '+delay)).startsWith('REQUEST='))throw Error('暂停未确认');api.toast('已提交暂停');await api.refresh()}catch(e){api.toast(e.message)}finally{sending=false}
        return
      }
      if (!/^(extend5|extend10|extend30|plug|pause|pause10|pause30|stop|resume)$/.test(arg) && (!/^[1-9]\d{0,3}$/.test(arg) || +arg>1440)) return api.toast('请输入 1–1440 分钟');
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
    // renderEvents：把当前数据转换成屏幕能显示的元素。重新绘制不代表设置已经写入系统。
    function renderEvents() {
      const list = $('historyList'), filter = $('eventFilter').value;
      list.textContent = '';
      showRows32(list,events.filter(x=>filter==='all'||filter===x[2]),([epoch,why,adb,usb])=>{
        const li = document.createElement('li'), time = document.createElement('time');
        time.textContent = new Date(+epoch*1000).toLocaleString();
        li.textContent = (reasons[why] || why) + ' · ADB ' + ({0:'关',1:'开'}[adb] || '未知') + ' · USB ' + ({0:'断开',1:'连接'}[usb] || '未知');
        li.appendChild(time);return li;
      },68);
      if (!list.children.length) list.textContent = '暂无匹配记录';
    }
    let eventRevision = 0;
    // drawWeek：把当前数据转换成屏幕能显示的元素。重新绘制不代表设置已经写入系统。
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
    // readEvents：从已有来源取得数据。空值可能意味着尚未配置，也可能是来源暂时不可用。
    async function readEvents() {
      const id = ++eventRevision, data = await run('events');
      if (id !== eventRevision) return;
      events = data.split('\n').map(s => s.split('|')).filter(row => row.length===4 && /^\d+$/.test(row[0]));
      renderEvents(); if($('weekly').open)drawWeek();
    }
    $('eventPanel').ontoggle = () => { if ($('eventPanel').open) $('readEvents').click(); };
    $('eventFilter').onchange = renderEvents;
    bind('readEvents',readEvents);
    bind('clearEvents',async () => { if (confirm(tr('清空本机操作历史？'))) { await run('events-clear');reset19(); await readEvents(); } });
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
      const diagnostic=api.parseKV(await run('status --full'));
      const issues=ruleIssues(values(diagnostic));
      if(diagnostic.EVENT_MODE==='POLL')issues.push('事件监听已回退为轮询，检查系统支持和日志。');
      if(diagnostic.TARGET==='0'&&diagnostic.ADB==='1'&&diagnostic.MANUAL!=='1')issues.push('规则要求关闭，调试仍开启。请查看异常开启记录。');
      if(diagnostic.WIFI_ADB==='1')issues.push('无线调试已开启，adbd 运行可能正常。');
      if(diagnostic.PENDING==='1')issues.push('规则正在同步，请稍后重新检查。');
      if(/^\d+$/.test(sec))text('bootDuration','开机脚本耗时 '+sec+' 秒（含等待系统启动）');
      if (kv.WATCHER_NEEDED === '0') kv.WATCHER = 'skip';
      text('healthList', Object.keys(checks).map(k => checks[k] + '：' + (k==='MANAGER' ? kv[k] || '未知' : ({1:'正常',0:'请检查',skip:'未启用'}[kv[k]] || '未知'))).join('\n'));
      if(issues.length)$('healthList').textContent+='\n\n'+issues.join('\n');
      $('recoverWatch').hidden = kv.WATCHER !== '0';
    });
    bind('recoverWatch',async () => { await run('restart-watcher'); setTimeout(() => $('checkHealth').click(),1800); });
    // 自定义场景只保存校验通过的连接规则，不保存网络标识或设备公钥。
    const sceneKey='adb.rules.scenes.v1';
    // localScenes：处理场景或时间范围。注意星期、实际日期和跨午夜时段的区别。
    function localScenes(){
      let rows;
      try{rows=JSON.parse(Store11.getItem(sceneKey)||'[]')}catch(_){return []}
      return Array.isArray(rows)?rows.filter(x=>x&&typeof x.name==='string'&&valid(x.rules)&&x.rules.length===8).slice(0,12):[];
    }
    const homeList=$('homeList');
    // redrawScenes：处理场景或时间范围。注意星期、实际日期和跨午夜时段的区别。
    function redrawScenes(){
      const records=[{name:'日常',rules:scenes.daily},{name:'开发',rules:scenes.dev},{name:'安全',rules:scenes.safe},...localScenes()];
      homeList.replaceChildren();
      let chosen='';try{chosen=Store11.getItem('adb.defaultScene10')||''}catch(_){}
      const preferred=document.createElement('select');preferred.setAttribute('aria-label','默认快捷场景');
      preferred.add(new Option('选择默认场景',''));records.forEach(r=>preferred.add(new Option(r.name,r.name)));
      preferred.value=chosen;preferred.onchange=()=>{Store11.setItem('adb.defaultScene10',preferred.value);redrawScenes()};homeList.append(preferred);
      records.forEach((record,i)=>{
        const b=document.createElement('button');
        b.type='button';b.textContent=(chosen===record.name?'★ ':'')+record.name;b.disabled=!api.bridge;if(chosen===record.name)b.style.order='-1';
        b.onclick=async()=>{
          if(homeList.disabled||sending)return;
          homeList.disabled=true;
          try{
            const current=await readRules(),next=i<3?record.rules.concat(current.slice(4)):record.rules;
            if(!confirm((dirty?'会替换未保存的设置。\n':'')+'应用「'+record.name+'」？\n延迟 '+next[0]+' 秒 · '+(next[1]?'仅数据连接':'全部连接')+'\n定时关闭 '+(next[2]==='-'?'未启用':next[2]+'–'+next[3])+'\n'+(i<3?'保留当前电量及日期规则。':'同时替换日期和电量规则。')))return;
            if(!await restoreRules(next))throw Error('切换未确认，请刷新');
            api.toast('已切换至'+record.name);await api.refresh();
          }catch(e){api.toast(e.message)}finally{homeList.disabled=false}
        };
        homeList.append(b);
      });
    }
    bind('fixRules',async()=>{
      const r=formRules(),c=storedConfig||{};
      if(!valid(r))return api.toast('请先检查输入值');
      const limit=Number(c.ADB_TIMEOUT)*60;
      if(limit>0&&r[0]>=limit)r[0]=Math.max(0,limit-1);
      if(r[7]==='both'&&(r[6]==='all'||!(r[4]||r[5])))r[7]='any';
      if(String(formRules())===String(r))return api.toast('请按提示检查总开关和插拔动作');
      showRules(r);dirty=true;api.toast('已调整，请核对后保存规则');
    });
    bind('scanModules',async()=>{
      const result=await run('conflict-scan');
      text('scanResult',result?'以下脚本含 ADB 或 USB 控制相关指令，仅供排查：\n'+result:'常见启动脚本中未匹配到相关指令。未扫描二进制或动态脚本。');
    });
    bind('repairConfig',async()=>{
      if(!confirm('检查主配置，按当前解析值修复缺失或异常字段。修改前备份到模块数据目录 config.before-repair。继续吗？'))return;
      const result=await run('config-repair');
      text('scanResult',result==='REPAIRED'?'已备份并修复主配置':result==='CLEAN'?'主配置正常':'修复未确认');
      if(result==='REPAIRED')await api.reloadConfig();
    });
    const aliases={limits:'低电量 高温 过热 恢复 过热阈值 湿度 潮湿 省电 勿扰 断连 开发者选项 飞行模式',inspector:'授权 安全 检查 诊断 排查 设备 版本 用户编号',nested:'嵌套 试算 条件取反 逻辑 电池',scenarios:'场景 日历 星期 时间段 前台 用户 电量 包名 工作日 夜间 自动化',migration:'恢复点 配置 备份 导入 导出 档案 迁移',ports:'充电 电压 电流 功率 温度 数据线 USB 速率 检测 曲线',notices:'通知 静默 提醒 历史 消息',layout:'无障碍 读屏 性能 流畅度 帧率 玻璃 高对比度 导航 排序',groups:'组合条件 规则 取反 至少 充电',security:'安全锁 省电 档位 异常重开 温度 wifi 保护',runtime:'进程 诊断 资源 内存 测试 环境'};
    let entries=[];
    function buildEntries(){
      entries=[];
      for(const b of $('featureMenu').querySelectorAll('[data-feature]')){
        const p=$('feature-'+b.dataset.feature);if(!p)continue;
        entries.push([b,(b.textContent+' '+(aliases[b.dataset.feature]||'')+' '+p.textContent).toLowerCase()]);
      }
    }
    buildEntries();
    let chars21;const map21=()=>chars21??(chars21=new Map(Array.from('一七三上下不与专且业东丟両丢两並个中丰串临丸为主举久么义之乐也习乾了予争事二于互五井些交产享亮人什仅今介仍从仓仕他付代令以们仮件价任份休优会传估似但佈位低住体佔何余作你併使來例供依価侧侵便係促保信修倉個倍倒倣値值假偏做停健側偵偿傍備储傳傾僅像償優儲允元充先光免兜入內全兩八公六共关其具典兼内円册再冒写冲决况冷冻准凌凍减凑几処出击函分切刊划列则刚创初删判別利刪别到制刷刻則削前剛剥剩剪副割劃力办功加务动助効势動務募勢勤勧勾勿包化匯匹区區十升午半华协卓協单南単占卡即却卷卸卻厂历压原去参參叉及友双反収发取受变叠口古句另只叫可台史右号各合同名后向吗否含听启告周味呼命和品哈响員哪唤唯商問啟喚喜單営嗎嘗器噪囊四回因团団囲围固国图圆圍園圓圖土圧在地场址均坏坐块垂型埋域埠執基堆報場塊塗塞填境増增壁壊壓壞士声売处备変复外多夜大天太失头契套奨好如妙妨始威媒子字存学學它守安完官定实実室害家容宽寄密富察實審寫寬寸对导対専将將專尋對導小少尚尝尤就尺尽尾局层居屆届屋屏展属層履屬岐峰崩嵌巢工左差己已布希带帧師帮帯帶常幀幅幕幫干平年并広序库应底店度座庫康廃廊廠延建开异弃弊式引张弱張強弹强弾彈归当录形彩影役往径待很後徑徒従得從御復循微心必忆志応快忽态怎思急性总恆恒恢息悬情惑惯想意感態慢慣慧憩憶懂應懸戏成我或戦截戲戶户戻房所手才打执扩扫扰扱批找承抄把抑投抖折抛抜択护报押抽担拉拒拔拖拟拠拡拦择括拽拿持挂指按振损换捨据捲捷掃授掉排採探接控推掲描提插換握揮援損搜携摄摘摸摺撤播撮擇擊操據擬擴擾攔攝支收改放政故效敏救敗散数整數文料斥断新斷方於施无既日旦旧时昂昇明易星映昧是显時晚晨普景晰晶智暂暑暗暢暫暴曆曖曜曲曳更書替最會有服望朝期木未末本机权材束条来松板极构析枚果枠某染柔查柱査栄标栈栏树校样核根格桁框案桌桜档桥條械检棄棒棕棵検業極楽概榮構様槽樂標模樣権横樱樹橋橙機橫檔檢櫻欄權欠次欢歓歡止正此步歩歴歷歸殊残殘段殿母毎每比毛気水永求汎池決沈沉沒沙没沿況泉法泡波注洗活派流浅测浏浮海浸消润液涵淡深淺添清済渐減渡温測港渲游湊湿満溃源準溫溶溼滑滚滞满滤滾滿漏演漠漸潤潮激濃濾瀏火灰点為热無焦然照熄熱燥父爽片版牌牙物特状狀独猶獨率环现玻珀班現理琥璃環生產用由申电画畅界留略番畫異當疊疑疫痕発發白的皮监盒盖盘監目盲直相省看真眠着知短码破础硬确碍確碼磁礎礙示社祝禁离私种秒积称移程稍種稱稳稿積穩穴空突窓窗立端競符第筆等答策筛签简箇算管箭箱節範篩簡簿籤米类粉粋粗粘精糊系糾紀約紅紋純紙級紛素索紧紫累細紺終組経結絕絞絡給統絶綁継続綠維網綴緊総緑緒線締緣編緩緻縦縮總績繁繞繪繫繰繼續纖纠红纤约级纯纸纹线组细终经绑结绕绘给络绝统继绪续维绿缀缆缓编缘缩缺网置義習翻耀考者而耐耗耳联聞聯聴職聽背胶能脂脈脉脏脑脚脫脱腦膚膠臨自至致臺與舊舗航般色节花芽若英范荣荷获菜華落蓋蓝蔵薄薬藍藏處虚虛號螢衆行衝衡补表被裁装補裝裡製複西要覆見規視覚覧観覺覽觀见观规视览觉角解触觸言訂計訊討訖記訪設許訳診註証評詞詢試詰話該詳誌認語誤說説読調談請論諾證識警議護讀變讓计订认让议记许论设访证评识诊词译试话询该详语误说请诺读调豐象負販責貯費貼資質賴購贈负责败质贴贵费资赖赤走起超越趋趨足距跟跡跨路跳身軌転軸較載輔輕輪輯輸轉轨转轮轴轻载较辅辑输辦辨边込达迁迅过迎运近返还这进远连迟述迷迹追退送适逃逆选透逐途逗這通速造連週進逻逾遅遇遊運遍過道達違遠適遲遵遷選遺避還邊邏邪部都配醒采释釋里重野量金針鈕銷鋭錄錯録鍵鎖鏈鐘鑰针钟钥钮链销锁错键镜長长閉開閒間関閱閲閾闇關闪闭问闲间阅阈队防阴阶阻附际降限除险陰階随隐隔際障隠隨險隱雅集雙離難零電需震露青静靛靜非靠面音響頁頂項順須預頓領頭頻頼題顏願類顯页顶项顺须顿预频题颜额風风飛飞飽餘饋饱馈首験驗驟驻验骤體高鬆魔鮮鲜鳴麼黃黄黑黒默點齐',(ch,i)=>[ch,'yqssxbyzqyddldlbgzfclwwzjjmyzlyxqlyzseyhwjxjcxlrsjjjrccstfdlymfjjrfxyhcgsdbwdztzhyznbsllgyscqbxcbxxcgbdfzzjpztjczcbbccqjxcycyycxgmdrnqlbglggqjdjnyczmxcjkldzldjcjccjhfqkhlzgccspblsbdzskzxqgbsjfghlbgjwdzxsdwmsqqgwbhhpqqsswbhxzxdndzkjqjxqclyyqcccjysfsfqsbdkgjlzjktsyhghtmhxmfhtqgzwhmhphxynhwswqhxdymcqznshytttwggtywyyttyzdczjhzkcxmybzjdbcktstjzzbhyhssmcbbfwdydttstqtjhrmfswmzzcxxtsawgdssshjrkjmfcssxkcdddzjjzxddxsscyjcjwjcjjjwpzsclsqfbqcgzcjybxdzsbddczfmbgpnbgxkydddzkkflcyjkyqbsyzrzqdqddgdlxcyywjdhhjtcdcyfxwxbyzykhtzsjxzhhhxxqhgxygtmghqydyxxcwhzjxhhtfsscdzksrxpzccbytdzpbzhbycdljbtnjklzkzncgzazshsjjjssdpctjktjmtchwhyssxszmzcbczjcjnkrlszsgfzgxmjbsszswlcdxdfyswjrdjsasmyxymsxswcpjxjzzsaczblayqygstzhyfwcqmwmbjqcstlsbjgxmghmrrczzrbzlsxyhgghkazydqtxjqbzkjyjlgrgyclbmyqhysqcjhdjylqqchhhzzcbbllgsccddmmmbmqsyqfcjscmsmykqfpbzxhplqclfhjxryhdsqtqjjjdwcgxycsmkyzwrshgzmlgmlymjrcjnllhhdwrwjrzxrzfspbpywtzzdydlhxbpbxlhlhscyysdhcjllfhyddyyhffbdpjhgpjmmzxskzmzzdmpcyqaqmccasszjlszmjcycszcwgjwxktccldjfdbddcsqjgsgjxjfsjbqmlfcczjhxjjyhwczjfssjzlxgzzjjjjlgtjbjxlwwzjzlxxdybhzzszjfrhxzjxxjhxyjczwxzxzjbjrhgljtjxxwlzlhbysqwzyxfykzenhelwltztbjnzmmznjttnfjlzzztyjphbsjhyryfrhhchlglzbylccxxhyzxchbbbczbzlzfxyfjgsjlgjlgjggsljjjccydjxtqjfsxyzzzpcxsjhgxzrywssddtqlnzsjyhdbrjdrryjxlsfzpszcyshxgxywsqnddfxffzzftzzlgzfzbztgfzlczqcyqqzjgjkltsgzzjzfqljszgzlzqzjfjsbbbydqxgyyjfhzjylcsmjztsstnxtztdztszlzjlycyyybgddwysczqxybhblxbdpxcsslzyljznxrlcljslzyzzynlxscjjzzbkxjgyyyagsbwxjyydfyjzfjjxcxyjsygjzysxyyjslnldxzlqjdjfkmyxydxsxydltpltyylxydxsxdyptyeffffbykbksyyzzyztgsmxxmmhhhhmdq'[i]])));
    const cached12=new Map();
    let scheduled12=0;
    $('featureFind').oninput=e=>{
     if(scheduled12)return;scheduled12=1;
     Promise.resolve().then(()=>{
      scheduled12=0;
      if(entries.length!==$('featureMenu').querySelectorAll('[data-feature]').length)buildEntries();
      const q=$('featureFind').value.trim().toLowerCase();
      let count=0;
      for(const [b,index] of entries){
        const key=b.dataset.feature,extra=({signals:'开发者选项 无线 VPN 内存 热点 省电 勿扰',flows:'场景 触发 开发者 动作链 纠正',scenarios:'重做 批量 用户 分身 应用 名单 清理',nested:'网络 应用 VPN 锁屏 热点'})[key]||'';
        let full='';
        if(q){
         const el=$('feature-'+key);
         const lang=window.searchWords12?.()||'zh-CN',id12=key+'/'+lang;
         if(!cached12.has(id12)){
          const initials=Array.from(b.querySelector('b')?.textContent||'',c=>map21().get(c)||c).join('').replace(/[^a-z0-9]/gi,'');
          const source=initials+' '+key+' '+index+' '+(window.detailIndex11?.[key]||'')+' '+extra;
          cached12.set(id12,(source+' '+(lang!=='zh-CN'?window.translate12(source):'')).toLowerCase())
         }
         const dynamic=[...el.querySelectorAll('input:not([type=password]):not([type=hidden]),select')].slice(0,80).map(v=>v.tagName==='SELECT'?v.selectedOptions[0]?.textContent:v.value).join(' ');
         full=cached12.get(id12)+' '+(el.textContent+' '+dynamic).toLowerCase()
        }
        const match=!q||full.includes(q)||b.textContent.toLowerCase().includes(q);
        const title=b.querySelector('b');
        if(title)title.classList.toggle('queryHit8',!!q&&title.textContent.toLowerCase().includes(q));
        if(b.hidden===match)b.hidden=!match;if(match)count++;
      }
      $('findEmpty').hidden=count!==0;
     });
    };
    function simple(on){
      document.documentElement.classList.toggle('simple-home',on);$('simpleMode').checked=on;
    }
    try{simple(Store11.getItem('adb.simple')==='1')}catch(_){}
    $('simpleMode').onchange=e=>{simple(e.target.checked);try{Store11.setItem('adb.simple',e.target.checked?'1':'0')}catch(_){}};
    // paintScenes：处理场景或时间范围。注意星期、实际日期和跨午夜时段的区别。
    function paintScenes(){
      redrawScenes();
      const box=$('sceneList');
      box.replaceChildren();
      for(const record of localScenes()){
        const row=document.createElement('div'),name=document.createElement('span');
        row.className='local-entry';name.textContent=record.name;row.append(name);
        for(const action of ['载入','删除']){
          const b=document.createElement('button');
          b.type='button';b.textContent=action;
          b.onclick=()=>{
            if(action==='载入'){
              if(dirty&&!confirm('替换尚未保存的连接规则？'))return;
              dirty=true;showRules(record.rules);$('sceneName').value=record.name;
              api.toast('已载入，保存规则后生效');
            }else if(confirm('删除本机场景「'+record.name+'」？')){
              try{Store11.setItem(sceneKey,JSON.stringify(localScenes().filter(x=>x.name!==record.name)));paintScenes()}
              catch(_){api.toast('删除失败')}
            }
          };
          row.append(b);
        }
        box.append(row);
      }
    }
    bind('saveScene',async()=>{
      const name=$('sceneName').value.trim(),r=formRules();
      if(!name||!valid(r))throw Error('请填写场景名称并检查规则');
      const rows=localScenes(),rest=rows.filter(x=>x.name!==name);
      if(rows.length!==rest.length&&!confirm('覆盖同名场景？'))return;
      if(rest.length>=12)throw Error('最多保存 12 个场景');
      Store11.setItem(sceneKey,JSON.stringify([{name,rules:r},...rest]));
      paintScenes();api.toast('场景已存到本机');
    });
    paintScenes();
    let wirelessEpoch=0;
    // wifiInfo：处理无线调试相关信息。无线通道和数据线通道要分别判断，不能只看进程是否存在。
    async function wifiInfo(){
      const seq=++wirelessEpoch,kv=api.parseKV(await run('wifi-info'));
      if(seq!==wirelessEpoch)return;
      const enabled=kv.WIFI==='1',left=Number(kv.LEFT);
      const summary=enabled?'已开启':kv.WIFI==='0'?'已关闭':'状态未知';
      text('fs-radio',summary);
      const lines=['无线调试 · '+summary];
      if(enabled&&/^[1-9][0-9]*$/.test(kv.TLS))lines.push('TLS 端口 · '+kv.TLS);
      lines.push(left>0?'计划关闭 · '+new Date(Date.now()+left*1000).toLocaleTimeString(): '未设置定时关闭');
      if(kv.RUN!=='1')lines.push('监听服务未运行，定时任务无法执行。');
      text('radioState',lines.join('\n'));
    }
    bind('radioOn',async()=>{
      if(!confirm('仅在可信 Wi-Fi 下开启无线调试。已授权的电脑可能重新连接，继续吗？'))return;
      const result=await run('wifi-on');
      await wifiInfo();
      text('pairResult',result==='OK'?'开关已开启，请检查 TLS 端口或系统授权提示。':result==='DEV_OFF'?'请先开启开发者选项。':'未确认开启，请在系统中检查网络授权。');
    });
    const qr=$('studioCode');
    // clearPair：结束当前工作或清理旧状态。检查操作针对的是页面、临时数据还是持久配置。
    function clearPair(){qr.value='';$('studioFile').value=''}
    window.addEventListener('pagehide',clearPair);
    $('studioPanel').ontoggle=()=>{if(!$('studioPanel').open)clearPair()};
    $('studioFile').onchange=async()=>{
      const file=$('studioFile').files[0];if(!file)return;
      clearPair();let bitmap;
      try {
        if(file.size>6*1024*1024)throw Error();
        bitmap=await createImageBitmap(file,{resizeWidth:1000});
        const matches=await new BarcodeDetector({formats:['qr_code']}).detect(bitmap);
        if(matches.length!==1||!matches[0].rawValue.startsWith('WIFI:T:ADB;'))throw Error();
        if($('studioPanel').open)qr.value=matches[0].rawValue;
        text('pairResult','已识别二维码，请确认来自自己的电脑。');
      }catch(_){text('pairResult','无法识别，请粘贴二维码原文或使用系统配对。')}
      finally{if(bitmap)bitmap.close()}
    };
    if(!window.BarcodeDetector)$('studioPicker').hidden=true;
    bind('studioStart',async()=>{
      const parts=/^WIFI:T:ADB;S:(studio-[A-Za-z0-9._-]{1,56});P:([A-Za-z0-9._-]{8,64});;?$/.exec(qr.value.trim());
      clearPair();
      if(!parts){text('pairResult','只支持 Android Studio 的 ADB 二维码。其他格式请使用系统配对。');return}
      if(!confirm('允许 '+parts[1]+' 发起配对？仅接受自己电脑上刚生成的二维码。'))return;
      try{
        const status=await run("pair-qr <<'ADB_QR_INPUT'\n"+parts[1]+'\n'+parts[2]+'\nADB_QR_INPUT\n');
        if(status!=='REQUESTED')throw Error();
        text('pairResult','已提交配对请求。请在电脑上确认连接，或刷新电脑授权列表核对。');
      }catch(_){text('pairResult','未能发起配对。请检查无线调试是否开启，或使用系统配对。')}
    });
    bind('studioCancel',async()=>{
      clearPair();
      if(!confirm('停止系统当前的配对请求？'))return;
      await run('pair-stop');text('pairResult','已请求停止配对，不会撤销既有授权。');
    });
    const names={quiet:'定时关闭',timeout:'插线超时',context:'环境与熄屏',extra:'日期与电量'};
    let order=[],saving=false;
    // renderOrder：把当前数据转换成屏幕能显示的元素。重新绘制不代表设置已经写入系统。
    function renderOrder(){
      const box=$('orderList');box.replaceChildren();
      function move(from,to){
        if(saving||from===to||to<0||to>=order.length)return;
        order.splice(to,0,...order.splice(from,1));renderOrder();text('orderState','顺序尚未保存');
      }
      order.forEach((key,i)=>{
        const row=document.createElement('div'),label=document.createElement('span');
        row.className='local-entry';row.dataset.rank=i;
        label.textContent=(i+1)+' · '+names[key];label.style.touchAction='none';label.style.cursor='grab';
        label.onpointerdown=e=>{if(e.isPrimary)label.setPointerCapture(e.pointerId)};
        label.onpointerup=e=>{
          if(!e.isPrimary)return;
          const dest=document.elementFromPoint(e.clientX,e.clientY)?.closest('[data-rank]');
          if(dest&&box.contains(dest))move(i,Number(dest.dataset.rank));
        };
        row.append(label);
        for(const shift of [-1,1]){
          const b=document.createElement('button');b.textContent=shift<0?'上移':'下移';b.type='button';
          b.disabled=i+shift<0||i+shift>=order.length;b.onclick=()=>move(i,i+shift);row.append(b);
        }
        box.append(row);
      });
    }
    $('orderPanel').ontoggle=async()=>{
      if(!$('orderPanel').open||order.length||!api.bridge)return;
      try{
        const result=(await run('order-get')).split(' ');
        if(result.length!==4||!Object.keys(names).every(k=>result.includes(k)))throw Error();
        if(!order.length){order=result;renderOrder();}
      }catch(_){text('orderState','读取失败，关闭后重试')}
    };
    bind('orderDefault',async()=>{if(!saving){order=Object.keys(names);renderOrder();text('orderState','默认顺序尚未保存')}});
    bind('orderSave',async()=>{
      if(order.length!==4)return;
      saving=true;
      try{
        const wanted=order.join(' ');
        if(await run('order-set '+wanted)!=='OK'||await run('order-get')!==wanted)throw Error('顺序保存失败');
        text('orderState','已保存，下次规则检查时生效');
      }finally{saving=false}
    });
    bind('sourceCheck',async()=>{
      text('sourceRows',await run('source-history')||'系统未提供可识别的开启记录，无法确定来源。');
    });
    bind('radioRefresh',wifiInfo);
    bind('radioSystem',async()=>{await run('wireless')});
    bind('radioOff',async()=>{await stopWireless();await wifiInfo()});
    for(const n of [10,30,60,'cancel']){
      bind(n==='cancel'?'radioCancel':'radio'+n,async()=>{
        if(n!=='cancel'&&!confirm(n+' 分钟后将关闭无线调试，届时无线连接会断开。继续吗？'))return;
        if(await run('wifi-timer '+n)!=='OK')throw Error('定时未确认，请检查无线调试和监听服务');
        await wifiInfo();
      });
    }
    document.addEventListener('visibilitychange',()=>{
      if(document.hidden){clearPair();text('sourceRows','')}
      if(!document.hidden&&!$('feature-radio').hidden&&!$('pageFunctions').hidden&&$('pageFunctions').classList.contains('active'))$('radioRefresh').click();
    });
    bind('correctionRefresh',async()=>{
      text('correctionRows',(await run('corrections')).replace(/rule=([a-z_]+)/g,(_,r)=>reasons[r]||r)||'暂无异常开启记录');
    });
    $('correctionPanel').ontoggle=()=>{text('sourceRows','');if($('correctionPanel').open)$('correctionRefresh').click()};
    // loadUpgrade：从已有来源取得数据。空值可能意味着尚未配置，也可能是来源暂时不可用。
    async function loadUpgrade(which){
      const raw=await run('upgrade-read '+which);
      const data={app:'disable_adb_inte',config:{}};
      let part='';
      for(const line of raw.split(/\r?\n/)){
        if(/^::(config\.prop|automation\.v1|applist\.txt)$/.test(line)){
          part=line.slice(2);if(part==='applist.txt')data.applist=[];continue;
        }
        if(!line.trim()||line.trim().startsWith('#'))continue;
        if(part==='config.prop'){
          const m=line.match(/^([A-Z_0-9]+)=(.*)$/);
          if(m)data.config[m[1]]=m[2].trim();
        }else if(part==='applist.txt')data.applist.push(line.trim());
        else if(part==='automation.v1'){
          const r=line.trim().split(/\s+/).map((a,i)=>[0,1,4,5].includes(i)?Number(a):a);
          if(!valid(r))throw Error('备份中的规则无法识别');
          data.policy=r;
        }
      }
      data.config=api.backupConfig(data.config);
      if(!Object.keys(data.config).length)throw Error('没有可恢复的配置');
      api.openBackup('import');$('backupText').value=JSON.stringify(data,null,2);
    }
    // reviewTools27：把当前数据转换成屏幕能显示的元素。重新绘制不代表设置已经写入系统。
    function reviewTools27(){
      const panel=$('checks27'),body=$('body27');
      let built=false,serial=0;
      const lang=document.documentElement.lang||navigator.language;
      const en=/^en/i.test(lang);
      const label=(a,b)=>en?b:a;
      function el(tag,parent,value,cls){
        const node=document.createElement(tag);
        if(cls)node.className=cls;
        if(value)node.textContent=value;
        parent.append(node);return node
      }
      panel.addEventListener('toggle',()=>{
        if(!panel.open){serial++;body.replaceChildren();built=false;return}
        if(built)return;
        built=true;
        const nav=el('div',body,'','grid27'),output=el('pre',body,'','out27');
        output.setAttribute('role','status');output.setAttribute('dir','auto');output.translate=false;
        const help=el('p',body,label('按需读取，问号表示系统未提供。活动记录仅在开启统计后生成。','Read on demand. ? means unavailable. Activity requires statistics.'),'row-desc');
        const page=el('div',body,'','grid27');
        let saveText='';
        function button(parent,title,fn){
          const b=el('button',parent,title);b.type='button';
          b.onclick=async()=>{
            if(b.disabled)return;
            b.disabled=true;
            const id=++serial;
            try{
              const result=await fn();
              if(id===serial&&result!==undefined){
                saveText=String(result);
                output.textContent=saveText||label('暂无数据','No data');
                output.scrollTop=0
              }
            }catch(e){if(id===serial){saveText='';output.textContent=e.message||label('读取失败','Read failed')}}
            finally{b.disabled=false}
          };
          return b
        }
        const none=label('暂无记录','No records');
        const call=async cmd=>{const value=await run(cmd);return value==='NONE'?none:value};
        function activity(data){
          const now=Date.now()/1000, hours=Array(24).fill(0),groups=new Map(),scenes28=new Map();let observed28=0;
          for(const line of data.split('\n')){
            const [stamp,usb,reason,target,actual,status,wake,scene]=line.split(' ');
            if(!/^\d+$/.test(stamp)||!reason||!status)continue;
            const age=now-Number(stamp);
            if(age<0||age>=86400)continue;
            hours[23-Math.floor(age/3600)]++;observed28++;
            for(const key of new Set((scene||'').split(',').filter(v=>/^[1-9]\d*$/.test(v))))scenes28.set(key,(scenes28.get(key)||0)+1);
            const key=scene&&scene!=="none"?reason+" / "+scene:reason;const g=groups.get(key)||[0,0,0,0];
            g[0]++;if(/^[01]$/.test(target)&&/^[01]$/.test(actual)){g[1]++;if(target===actual)g[2]++}
            g[3]=stamp;groups.set(key,g)
          }
          if(!groups.size)return none;
          return [label('近 24 小时 · 最多 1024 条状态变化','Last 24 hours · up to 1024 changes'),
            label('规则 / 记录 / 目标一致数与可核对数 / 最近一次','Rule / count / match vs known / last'),
            ...Array.from(groups,([k,g])=>(en?k:reasons[k]||k)+' · '+g[0]+' · '+g[2]+'/'+g[1]+' · '+new Date(g[3]*1000).toLocaleTimeString()),
            ...Array.from(scenes28,([k,n])=>label('场景 ','Scene ')+k+' · '+n+'/'+observed28+' · '+(100*n/observed28).toFixed(1)+'%'),
            label('每小时记录量 · 空白时段无采样','Rolling hourly bins · dash means no sample'),
            ...hours.map((n,i)=>new Date((now-(24-i)*3600)*1000).toLocaleTimeString()+'  '+(n||'—'))].join('\n')
        }
        for(const [zh,eng,cmd] of [
          ['配置检查','Configuration','review27 config'],['接口与无线','Ports and wireless','review27 safety'],['运行资源','Resources','review27 health'],['故障对比','Faults','review27 faults'],['规则与小时分布','Rule activity','review27 activity'],['监听性能','Listener','perf-status'],['校验模块','Verify files','check-files'],['连接统计','Connections','links']
        ])button(nav,label(zh,eng),async()=>{
          const value=await call(cmd);
          if(cmd==='review27 activity')return activity(value);
          if(cmd==='review27 config')return label('INVALID 为异常，INVALID_BACKUP 表示另有校验通过的备份。OK 仅代表通过已有格式检查。','INVALID_BACKUP indicates a validated snapshot. OK means format checks only.')+'\n'+value;
          if(cmd==='review27 safety')return label('RESERVED 表示保留无线或未知状态。ANY 表示配置的 TCP 端口存在通配监听，不能据此确认进程归属。速率由系统报告。','RESERVED protects wireless or unknown states. Speed comes from system nodes.')+'\n'+value;
          if(cmd==='links'){
            const list=value.split('\n').filter(s=>/^\d+ [01] \d+ /.test(s)).map(s=>s.split(' ').map(Number));
            if(!list.length)return none;
            const durations=list.filter(x=>x[1]===0&&x[2]>0).map(x=>x[2]);
            return [label('记录范围','Range')+'  '+new Date(list[0][0]*1000).toLocaleString()+' – '+new Date(list[list.length-1][0]*1000).toLocaleString(),
              label('插入 / 拔出','Plug / unplug')+'  '+list.filter(x=>x[1]).length+' / '+list.filter(x=>!x[1]).length,
              label('已知时长样本 / 平均 / 最长','Known durations / average / longest')+'  '+durations.length+' / '+(durations.length?Math.round(durations.reduce((a,b)=>a+b,0)/durations.length)+'s / '+Math.max(...durations)+'s':'—')].join('\n')
          }
          return value
        });
        button(page,label('导出当前结果','Export result'),()=>{
          if(!saveText)return;
          const data=saveText.replace(/(?:bearer\s+|gh[pousr]_)[\w.-]+/gi,'***').replace(/(token|serial|ssid|password|key|package|user|android_id)\s*[:=]\s*[^,;\n]*/gi,'$1=***').replace(/\b(?:[\da-f]{1,4}:){3,7}[\da-f:]+\b/gi,'***').replace(/(?:\/data\/[^\s]+|\b(?:\d{1,3}\.){3}\d{1,3}\b|(?:[\da-f]{2}:){5}[\da-f]{2})/gi,'***');
          const a=document.createElement('a');a.download='adb-review.txt';a.href=URL.createObjectURL(new Blob([data],{type:'text/plain'}));a.click();setTimeout(()=>URL.revokeObjectURL(a.href),20000)
        });
        button(page,label('界面采样','Frame sample'),async()=>{
          let count=0,max=0,last=performance.now(),start=last;
          const gen=serial;
          while(last-start<1200&&gen===serial&&!document.hidden){
            const next=await new Promise(resolve=>requestAnimationFrame(resolve));max=Math.max(max,next-last);last=next;count++
          }
          if(gen!==serial||document.hidden)return;
          const result=new Date().toLocaleString()+'  '+Math.round(1000*count/(last-start))+' fps  '+label('最长帧间隔','Longest interval')+' '+Math.round(max)+'ms';
          try{const old=JSON.parse(localStorage.getItem('adb.samples27')||'[]');old.unshift(result);localStorage.setItem('adb.samples27',JSON.stringify(old.slice(0,8)));return old.slice(0,8).join('\n')}catch{return result}
        });
        const options=el('details',body);el('summary',options,label('日志与卸载','Logs and removal'));
        el('p',options,label('临时详细仅覆盖精简日志，暂停记录时仍保持暂停。卸载清理仅删除全局日志、故障摘要和统计，保留配置。','Verbose overrides reduced logging only. Removal cleanup keeps settings and deletes global logs, fault summaries and statistics.'),'row-desc');
        const opts=el('div',options,'','grid27');
        const get=async()=>{
          const s=await run('options27');
          if(!/^\d+ [01]$/.test(s))throw Error(label('设置读取失败','Cannot load settings'));
          return s.split(' ').map(Number)
        };
        // read：从已有来源取得数据。空值可能意味着尚未配置，也可能是来源暂时不可用。
        async function read(){
          const [until,purge]=await get();
          return label('临时详细至 ','Verbose until ')+(until>Date.now()/1000?new Date(until*1000).toLocaleString():'—')+'\n'+label('卸载清理 ','Cleanup ')+(purge?'ON':'OFF')
        }
        button(opts,label('查看状态','Status'),read);
        for(const minutes of [15,60,0])button(opts,minutes?minutes+' min':label('停止详细','End verbose'),async()=>{
          const [,purge]=await get();
          if(await run('options27-set '+minutes+' '+purge)!=='OK')throw Error('Not saved');
          return read()
        });
        button(opts,label('切换卸载清理','Toggle cleanup'),async()=>{
          const [until,purge]=await get();
          if(!confirm((purge?label('关闭卸载清理','Disable cleanup'):label('启用卸载清理','Enable cleanup'))+'?'))return;
          if(await run('options27-purge '+(1-purge))!=='OK')throw Error('Not saved');
          return read()
        });
        button(nav,label('优化读取方式','Choose reader'),async()=>{
          if(!confirm(label('分别测试两种本机读取方式三次，自动优先使用稳定且更快的一种。不会开关调试。','Compare two local readers three times each and remember the stable one?')))return;
          const result=await run('reader28');
          return result.includes('UNSTABLE')?result+'\n'+label('结果不一致或样本不足，保留原设置','Insufficient or inconsistent results'):result
        });
        let frames29=[],cursor29=0;
        const replay=el('div',body,'','grid27');output.after(replay);
        function show29(){
          const [when,before,after,meta]=frames29[cursor29].split(' | ');
          return [String(cursor29+1)+' / '+frames29.length+'  '+new Date(+when*1000).toLocaleString(),
            label('变化前','Before'),before,label('变化后','After'),after,meta].join('\n')
        }
        button(nav,label('故障前后','Incident history'),async()=>{
          const current=serial;
          const data=await run('incident28');
          if(current!==serial)return;
          replay.replaceChildren();
          frames29=data.split('\n').filter(l=>/^\d+ \| /.test(l)&&l.split(' | ').length===4);
          if(!frames29.length)return none;
          cursor29=frames29.length-1;
          for(const [step,title] of [[-1,label('上一次','Previous')],[1,label('下一次','Next')]])button(replay,title,()=>{cursor29=Math.max(0,Math.min(frames29.length-1,cursor29+step));return show29()});
          button(replay,label('全部记录','All records'),()=>frames29.join('\n'));
          button(replay,label('查看状态变化','Show changes'),()=>{
            const parts=frames29[cursor29].split(' | ');
            const parse=v=>new Map(v.split(/\s+/).filter(x=>x.includes('=')).map(x=>x.split('=')));
            const a=parse(parts[1]),b=parse(parts[2]);
            const delta=Array.from(new Set([...a.keys(),...b.keys()])).filter(k=>a.get(k)!==b.get(k)).map(k=>k+'  '+(a.get(k)??'—')+' → '+(b.get(k)??'—'));
            return parts[0]+' · '+parts[3]+'\n'+(delta.join('\n')||label('无字段变化','No changes'))
          });
          return show29()
        });
        nav.addEventListener('click',()=>replay.replaceChildren(),true);
        button(nav,label('检测源评分','Source checks'),async()=>{
          const lines=(await run('sources28')).split('\n');
          const summary=lines.pop();
          return [summary,label('节点 / 分数 / 有效读数 / 首次读值','Source / score / reads / first value'),
            ...lines.sort((a,b)=>+b.split(' ')[1]- +a.split(' ')[1]),
            label('每次有效读取 30 分，三次一致加 10 分。供电信息不用于认定数据连接。','30 per read plus 10 for consistency. Power does not prove a data link.')].join('\n')
        });
        const storage=el('div',options,'','grid27');
        el('p',options,label('内存模式仅用于全局日志、监听日志、故障摘要及前后记录。统计和独立事件归档仍按各自设置保存。切换不会删除旧日志。','RAM covers global, watcher and incident logs only. Stats and event archives are separate. Existing logs are kept.'),'row-desc');
        const name28=v=>v==='volatile'?label('扩展内存日志','Extended RAM logs'):v==='ram'?label('内存','RAM'):v==='disk'?label('磁盘','Disk'):label('内存不可用，停止记录','RAM unavailable, logging stopped');
        button(storage,label('日志位置','Log location'),async()=>name28(await run('logs28-get')));
        for(const mode of ['ram','disk','volatile']){
          button(storage,label('切换至 ','Use ')+name28(mode),async()=>{
            if(!confirm(label('切换日志位置？','Change log location?')))return;
            if(await run('logs28-set '+mode)!=='OK'||await run('logs28-get')!==mode)throw Error(label('存储未确认','Storage unconfirmed'));
            return name28(mode)
          });
          if(mode==='volatile')continue;
          button(storage,label('清理','Clear ')+name28(mode)+label('日志',' logs'),async()=>{
            if(!confirm(label('删除所选位置的日志及故障摘要？不可撤销。','Delete these logs and incident summaries permanently?')))return;
            if(await run('clean28 '+mode)!=='OK')throw Error('Cleanup failed');
            if(window.logs21)window.logs21('');
            return label('已清理','Cleared')
          })
        }
        el('p',options,label('扩展内存日志还包括事件归档、故障详情、活动、提醒与连接历史。配置、每日汇总、操作状态仍保存在本机。','Extended RAM also covers events, faults, activity, alerts and connection history. Settings, daily totals and live state remain on disk.'),'row-desc');
        const retention=el('div',options,'','grid27');
        function pick29(title,items){
          const wrap=el('label',retention,title),sel=el('select',wrap,'','select-input');
          for(const [id,text] of items)sel.add(new Option(text,id));
          return sel
        }
        const ttl=pick29(label('清理未更新日志','Expire inactive files'),[0,1,3,7,14,30].map(n=>[n,n?n+label(' 天',' d'):label('不自动清理','Off')]));
        const cap=pick29(label('每卷上限','Rotation size'),[32,64,128,256].map(n=>[n,n+' KiB']));
        const budget=pick29(label('日志预算（优先保留活动文件）','Log budget (keep active files)'),[0,256,512,1024,2048,4096].map(n=>[n,n?n+' KiB':label('不限','Unlimited')]));
        ttl.disabled=cap.disabled=budget.disabled=true;
        el('p',options,label('按整个文件最后写入时间清理，保存时立即检查。容量适用于全局日志与事件归档。','Expiry uses the last write of each file. Saving applies it immediately. Size applies to global and event archives.'),'row-desc');
        button(retention,label('读取策略','Read limits'),async()=>{
          const v=await run('retention29-get full'),[a,b,c]=v.split(' ');
          budget.value=c;ttl.value=a;cap.value=b;if(!ttl.value||!cap.value||!budget.value)throw Error('Unavailable');
          ttl.disabled=cap.disabled=budget.disabled=false;return v
        });
        button(retention,label('保存策略','Save limits'),async()=>{
          if(ttl.disabled)return label('请先读取策略','Read limits first');
          if(!confirm(label('保存并清理过期文件和超预算的旧归档？','Save and prune expired files and excess archives?')))return;
          const v=ttl.value+' '+cap.value+' '+budget.value;
          if(await run('retention29-set '+v)!=='OK'||await run('retention29-get full')!==v)throw Error('Unconfirmed');
          return label('已保存','Saved')
        });
        const resets=el('details',body);el('summary',resets,label('高级配置恢复','Advanced recovery'));
        el('p',resets,label('分类重置会移除该类自定义规则，也可能解除原有保护。先导出备份。修复仅替换有校验备份且未通过检查的高级文件。','Reset removes custom rules and can disable protection. Export first. Repair requires a verified snapshot.'),'row-desc');
        const grid=el('div',resets,'','grid27');
        button(grid,label('启动修复设置','Boot repair'),async()=>{
          const current=await run('auto27-get');
          if(!/^[01]$/.test(current))throw Error('Unavailable');
          const next=current==='0'?'1':'0';
          const question=next==='1'?label('启用启动修复？仅检查监听档位、提醒、快捷操作、调度与补执行。无有效备份且配置错误时停止本次自动启动。','Enable repair for monitor, alerts, shortcut, schedule and catch-up? Invalid data without backup stops automatic startup.'):label('关闭启动修复？','Disable startup repair?');
          if(!confirm(question))return current==='1'?'ON':'OFF';
          if(await run('auto27-set '+next)!=='OK'||await run('auto27-get')!==next)throw Error('Not saved');
          return next==='1'?'ON':'OFF'
        });
        for(const [key,zh,eng] of [['scenes','场景','Scenes'],['clock','日历和调度','Schedules'],['logic','组合与动作链','Rule chains'],['alert','提醒','Alerts'],['monitor','监听档位','Monitoring'],['action','快捷操作','Shortcut'],['learning','兼容性学习','Learning'],['limits','电量与安全阈值','Thresholds'],['context','环境与统计','Environment'],['policy','连接规则','Connection rules'],['priority','规则顺序','Priority'],['schedule','高级调度','Advanced schedule'],['subscription','事件订阅','Subscription'],['repair','修复异常配置','Repair invalid files']]){
          const title=label(zh,eng);
          button(grid,title,async()=>{
            if(!confirm(title+'\n'+(key==='repair'?label('从升级快照恢复异常的高级配置？','Repair from upgrade snapshots?'):label('删除该分类的自定义设置并恢复默认？','Remove custom settings in this category?'))))return;
            const ret=await run(key==='repair'?'recover27':'category27 '+key);
            if(ret==='NONE')return label('无需更改','No changes');
            if(ret!=='OK')throw Error(label('操作未确认','Unconfirmed'));
            location.reload()
          })
        }
      })
    }
    function acceptance31(){
      const panel=$('audit31'),body=$('auditBody31');
      let generation=0,session=null,page=0,selection='',result=null;
      const phases=['入口','保存','读取','执行','回读','异常处理'],states=['待人工验证','通过','失败','受限','不支持'];
      function node(tag,parent,label,cls){
        const n=document.createElement(tag);if(cls)n.className=cls;if(label)n.textContent=tr(label)||label;parent.append(n);return n
      }
      function action(parent,title,fn){
        const b=node('button',parent,title);b.type='button';b.onclick=async()=>{
          if(b.disabled)return;b.disabled=true;
          try{await fn()}catch(e){if(b.isConnected)$('auditMsg31').textContent=e.message||'读取失败'}
          finally{b.disabled=false}
        };return b
      }
      function analyze32(v,win,sc,calendar,groups,chains,refs){
        const warnings=[],special=new Map(),labels={extra:'附加条件',quiet:'静默时段',timeout:'超时',context:'环境'};
        const stamp=s=>{if(!/^20\d{6}$/.test(s))return null;const d=Date.UTC(+s.slice(0,4),+s.slice(4,6)-1,+s.slice(6));return new Date(d).toISOString().slice(0,10).replace(/-/g,'')===s?d/86400000:null};
        for(const [day,k] of calendar){
          const n=stamp(day);if(n===null)continue;
          if(special.has(n)&&special.get(n)!==k)warnings.push(day+' · 日历覆盖冲突，按最后一条处理');
          special.set(n,k)
        }
        const weekday=n=>special.has(n)?(special.get(n)==='work'?1:7):((n+3)%7+7)%7+1;
        const valid=r=>/^[1-7]+$/.test(r[0])&&[r[1],r[2]].every(x=>/^\d{1,4}$/.test(x)&&+x<1440)&&['usb','wifi','both'].includes(r[3])&&(r[4]==='-'||stamp(r[4])!==null);
        function ranges(r,day){
          const [days,b,e,,date]=r,start=+b,end=+e,one=date!=='-';
          if(one&&stamp(date)!==day)return [];
          const today=one||days.includes(String(weekday(day))),prev=one||days.includes(String(weekday(day-1)));
          if(start===end)return today?[[0,1440]]:[];
          if(start<end)return today?[[start,end]]:[];
          return [...(prev&&end?[[0,end]]:[]),...(today?[[start,1440]]:[])]
        }
        function intersects(a,b){
          if(a[3]!==b[3]&&a[3]!=='both'&&b[3]!=='both')return false;
          if(+a[6]&&+b[6]&&a[6]!==b[6])return false;
          const date=a[4]!=='-'?a[4]:b[4];
          const days=date!=='-'?[stamp(date)]:[-3,-2,-1,0,1,2,3];
          for(const day of days)for(const [l,r] of ranges(a,day))for(const [x,y] of ranges(b,day))if(l<y&&x<r)return true;
          return false
        }
        const all=[];
        for(const [list,label] of [[win,'时间表'],[sc,'场景']])for(const [i,r] of list.entries()){
          if(!valid(r)){warnings.push(label+' '+(i+1)+' · 数据无效');continue}
          all.push([r,label+' '+(r[5]||i+1)]);
          if(label==='场景'&&r[8]!==r[5])warnings.push(label+' '+r[5]+' · 同名场景共用动作链，检查名称')
        }
        if(/^\d\d:\d\d \d\d:\d\d$/.test(v.QUIET32)){
          const [a,b]=v.QUIET32.split(' ').map(t=>String(+t.slice(0,2)*60 + +t.slice(3)));
          all.push([['1234567',a,b,'usb','-'],'静默时段'])
        }
        for(const [i,[a,name]] of all.entries())for(const [b,other] of all.slice(i+1)){
          if(!intersects(a,b))continue;
          const same=a.slice(0,5).join()===b.slice(0,5).join()&&!+a[7]&&!+b[7];
          warnings.push(name+' 与'+other+(same?' · 限制范围相同，检查关联动作后再合并':' 可能同时限制同一通道。核对场景条件，需要例外时调整时段。'))
        }
        const signatures=new Map();
        for(const [id,...rule] of groups){
          const key=rule.join(' ');
          if(signatures.has(key))warnings.push('组合保护 '+id+' · 重复规则 '+signatures.get(key));
          else signatures.set(key,id)
        }
        const stops=new Map(),known=new Set(refs.map(r=>r[0])),graph=new Map();
        for(const [id,t,gap,frequency,steps,kind] of chains){
          if(t==='scene0')warnings.push('动作链 '+id+' · 未找到启用的关联场景');
          if(!kind&&stops.has(t))warnings.push('动作链 '+id+' · 可能被前序停止动作拦截 '+stops.get(t));
          if(!kind&&steps.split('_').includes('stop'))stops.set(t,id);
          if(steps.split('_').includes('wifi'))warnings.push('动作链 '+id+' · 会关闭无线调试，需保持无线连接时请移除此动作')
        }
        for(const [id,...children] of refs)graph.set(id,children);
        // trace：为定位问题整理运行信息。记录只代表采样当时，不能替代最新回读。
        function trace(id,path){
          if(path.includes(id))return '循环引用';
          if(!known.has(id))return '目标缺失或未启用';
          if(path.length>3)return '超过调用深度';
          for(const next of graph.get(id)||[]){const issue=trace(next,[...path,id]);if(issue)return issue}
        }
        for(const id of known){const why=trace(id,[]);if(why)warnings.push('动作链 '+id+' · '+why)}
        const order=(v.ORDER32||'').split(' ').map(k=>labels[k]).filter(Boolean);
        if(order.length===4)v.priority=['锁定','应用保护',...order,'插拔与会话'].join(' → ');
        return warnings
      }
      function scan(raw){
        const v={},events=[],tests=[],sc=[],win=[],groups32=[],chains32=[],cal32=[],refs32=[];
        for(const line of raw.split('\n')){
          const i=line.indexOf('=');if(i<1)continue;
          const key=line.slice(0,i),value=line.slice(i+1);
          const arr={EV31:events,TEST31:tests,SC31:sc,WIN31:win,GROUP32:groups32,CHAIN32:chains32,CAL32:cal32,REF32:refs32}[key];
          if(Array.isArray(arr))arr.push(value.split(' '));else v[key]=value
        }
        if(v.END31!=='1')throw Error('模块返回不完整，请检查版本、权限和桥接');
        const warnings=analyze32(v,win,sc,cal32,groups32,chains32,refs32);
        const current=session?tests.filter(r=>r[9]===session):tests;
        const timeline=current.map((r,i)=>{
          const prev=current[i-1];
          if(prev&&prev[9]===r[9]&&/^[01]$/.test(prev[8])&&/^[01]$/.test(r[8])&&prev[8]!==r[8])warnings.push('无线调试开关发生变化，需核对原因。');
          return new Date(+r[0]*1000).toLocaleString()+' USB='+r[1]+' ADB='+r[4]+' → 目标 '+r[3]+' · '+r[2]+' / '+r[5]+' · '+r[6]+' '+r[7]+' ms · Wi-Fi='+r[8]
        });
        const checks=['UID31','HASH31','CFG31','LIVE31','USB31','ADB31','WIFI31','DEV31','SDK31','TARGET31','CHECK31'];
        const summary=checks.map((k,i)=>['进程 UID','文件校验','配置校验','监听','线缆','USB 调试','无线调试','开发者选项','系统 API','上次目标','上次回读'][i]+' '+(v[k]||'未知'));
        // 这里显示系统实际返回的值。未知表示没有取得数据，不表示权限已通过。
        summary.push('管理器 '+(v.MANAGER||'未知'),'ABI '+(v.ABI||'未知'),'SELinux '+(v.SELINUX||'未知'),'内存页 '+(v.PAGE300||'未知'));
        if(v.HELPER==='0')warnings.push('当前架构缺少事件程序，需检查备用监听是否正常。');
        if(v.PAGE300==='65536')warnings.push('64 KB 内存页未验证，请核对事件监听。');
        if(v.priority)summary.push(v.priority);
        if(v.UID31!=='0')warnings.push('当前执行桥接没有确认 Root 权限。');
        if(session&&!current.length)warnings.push('本轮尚无样本，请核对监听、日志与插拔事件。');
        if(v.NEEDED31!=='0'&&v.LIVE31!=='1')warnings.push('监听未运行，检查总开关和运行模式。');
        if(v.CHECK31==='failed')warnings.push('上次执行回读失败，请检查故障前后记录。');
        if(v.HASH31==='0')warnings.push('完整性检查失败，检查安装包与安装目录。');
        const local={viewport:document.documentElement.scrollHeight<=innerHeight+1,theme:!!$('scroll29'),storage:false,raf:!!window.requestAnimationFrame,paint:!!window.CSS?.supports('content-visibility','auto')};
        try{local.storage=!!window.localStorage}catch(_){}
        const groups=[["01.01 基础控制", "充电器与电脑分别插拔，验证延时及取消", "USB31 ADB31"], ["01.02 控制优先级", "暂停期间测试手动接管和安全规则优先级", "CFG31"], ["01.03 会话生命周期", "断开重连，确认不会沿用前次计时", "USB31 ADB31"], ["01.04 插拔防抖", "快速插拔时旧任务不能覆盖新状态", "LIVE31 CLOCK31"], ["01.05 临时调试", "到期、续期和拔线提前结束", "USB31 ADB31"], ["01.06 关闭与恢复", "默认关闭，真机须确认无线会话不被中断", "ADB31 WIFI31"], ["01.07 状态展示", "对照系统开关、进程及授权，进程存活不等于有线开启", "USB31 ADB31"], ["02.01 模式控制", "切换后回读，厂商不支持的模式不可视为成功", "USB31 getprop"], ["02.02 数据保护", "仅充电与禁用数据通道需分别验证", "USB31 getprop"], ["02.03 设备识别", "扩展坞与车载设备不能仅依靠供电判别", "USB31 getprop"], ["02.04 接口详情", "核对节点缺失、角色和协商速率", "USB31 getprop"], ["02.05 供电与安全", "缺失传感器不能按零温度处理", "dumpsys"], ["02.06 检测工具", "断开单个检测源后验证降级", "USB31 getprop"], ["03.01 无线控制", "确认无线计时到期不误关有线", "WIFI31"], ["03.02 网络边界", "切换网络及隐藏网络名", "WIFI31"], ["03.03 连接与配对", "TLS配对取决于系统接口，需真机验证", "WIFI31"], ["03.04 授权列表", "撤销后重新读取公钥，不能以点击成功作为依据", "KEYS31"], ["03.05 信任管理", "当前主机身份不可见时不能推断已信任", "KEYS31"], ["03.06 授权统计", "首次观察时间与实际授权时间有区别", "WIFI31"], ["04.01 安全锁", "重启锁定、主动解锁和首次解锁", "ADB31"], ["04.02 异常防护", "其他服务重开时核实退避，不保证识别写入者", "ADB31"], ["04.03 安全扫描", "仅验证本机状态展示，需分辨监听和实际连接", "ADB31"], ["04.04 开发者选项", "核对关闭开发者选项后的系统联动", "DEV31"], ["05.01 应用策略", "验证名单切换和离开应用后的恢复", "pm"], ["05.02 名单管理", "分身及工作资料需分别验证", "pm"], ["05.03 前台识别", "分屏、画中画和切换用户依赖系统可见性", "dumpsys"], ["05.04 系统条件", "核实不可用信号的处理", "settings"], ["05.05 电源条件", "跨阈值反复变化时检查迟滞", "dumpsys"], ["06.01 条件组合", "多层逻辑及空条件的求值", "CFG31"], ["06.02 执行策略", "冷却中重连及每日次数重置", "CFG31"], ["06.03 规则管理", "保存后重开并核对规则顺序", "CFG31"], ["06.04 裁决与解释", "多规则冲突时检查最终裁决说明", "CFG31"], ["06.05 时间表", "跨午夜、节假日与单次例外", "CFG31"], ["06.06 时间校准", "调整时间后不能重复补跑", "CFG31"], ["06.07 规则沙盒", "验证模拟不写入真实系统设置", "CFG31"], ["06.08 场景中心", "场景切换后核对规则和持久化", "CFG31"], ["06.09 运行模式", "只读、演示和维护模式应阻止越权写入", "CFG31"], ["07.01 提醒中心", "对照告警事件和消息中心", "cmd"], ["07.02 通知策略", "静默期、限频和系统通知权限", "cmd"], ["07.03 快捷入口", "管理器操作按钮需对应宿主实测", "cmd"], ["07.04 本地接口", "外部工具需验证返回值与调用权限", "am"], ["08.01 服务概况", "核对进程存活和实际事件到达", "LIVE31"], ["08.02 资源详情", "不可读时不推算内存", "LIVE31 CLOCK31"], ["08.03 运行开销", "统计开销与真实耗电须分开测量", "LIVE31"], ["08.04 开发工具", "不同ROM属性为空时不得虚报", "LIVE31"], ["09.01 异常识别", "对照残留服务、权限异常和无线保留", "LIVE31"], ["09.02 监听健康", "验证异常退出后无双实例", "LIVE31"], ["09.03 冲突排查", "脚本命中仅为线索", "LIVE31"], ["09.04 一键修复", "修复前保留原始文件", "LIVE31"], ["09.05 故障现场", "对照故障前后记录及轮换", "WRITE31"], ["09.06 兼容性学习", "清除缓存后重新探测", "LIVE31"], ["10.01 日志查看", "跟随、暂停、分页及时间顺序", "WRITE31"], ["10.02 筛选与导出", "检查筛选范围和敏感字段", "WRITE31"], ["10.03 存储策略", "验证磁盘满与保留上限", "stat WRITE31"], ["10.04 使用统计", "跨日连接时间及重复插拔", "WRITE31"], ["10.05 执行统计", "统计口径与实际动作对照", "WRITE31"], ["10.06 可视化", "验证长周期图表滑动与选中日期", "WRITE31"], ["11.01 事件中心", "真机验证设置变化与线缆监听共存", "OBS31 LIVE31"], ["11.02 空闲策略", "深度休眠后验证状态补齐", "LIVE31"], ["11.03 减少调用", "测量空闲唤醒和同值重复写入", "settings"], ["11.04 运行档位", "档位切换后核实监听策略", "LIVE31"], ["11.05 依赖说明", "未逐项实测功耗分级", "LIVE31"], ["12.01 导航结构", "保留现有四个主入口，原清单为三个", "viewport"], ["12.02 界面层级", "切换模式后验证筛选和入口可达", "viewport"], ["12.03 首页组件", "检查关闭监听时首页状态", "viewport"], ["12.04 布局编辑", "检查排序、隐藏和重载", "viewport"], ["13.01 主题", "明暗切换后检查自定义色", "theme"], ["13.02 壁纸", "本地图片及独立明暗背景需实机验证", "theme"], ["13.03 卡片与文字", "大字号下检查圆角与字段换行", "theme"], ["13.04 导航栏", "核对全面屏安全区", "theme"], ["13.05 液态玻璃", "滚动降级及不支持模糊时的回退", "theme"], ["13.06 动画与反馈", "系统禁用动画与振动权限", "raf"], ["13.07 无障碍与布局", "TalkBack和大字体验待真机", "viewport"], ["13.08 语言", "检查语言回退，动态文案未完成全部人工校译", "theme"], ["14.01 导航手势", "宿主返回手势冲突待真机", "viewport"], ["14.02 查找管理", "隐藏的合并项不应再次命中", "viewport"], ["14.03 编辑体验", "检查分类恢复不影响其他选项", "viewport"], ["14.04 使用帮助", "离线入口和错误提示需逐项复核", "viewport"], ["14.05 渲染优化", "应用列表和趋势图按窗口显示，日志仍为分页", "paint"], ["14.06 交互调度", "切到后台后确认停止非必要刷新", "viewport"], ["14.07 自适应", "不同WebView及低内存机型待测", "viewport"], ["14.08 性能测试", "需真机测首次加载与持续内存", "raf"], ["15.01 数据一致性", "重复键、空内容和失败恢复", "CFG31"], ["15.02 备份生命周期", "校验失败必须保持原配置", "WRITE31"], ["15.03 导入导出", "旧快照保留预览，完整恢复要求校验信息", "WRITE31"], ["15.04 设备档案", "切换档案需验证设备专属值", "storage"], ["15.05 系统状态归属", "系统或其他软件接管后避免覆盖", "WRITE31"], ["16.01 安装检查", "校验包内文件，实际安装需管理器验证", "HASH31"], ["16.02 升级与卸载", "恢复数据，不替换管理器已安装的模块版本", "WRITE31"], ["16.03 模块信息", "对照版本、路径和占用", "SDK31"], ["16.04 版本保障", "核对前后台版本及桥接失败", "HASH31"], ["16.05 适配矩阵", "宿主、系统版本和各ABI未完成实机矩阵", "getprop"], ["16.06 系统矩阵", "厂商系统、分身及工作资料待实测", "pm"]].map(([name,task,deps])=>{
          const id=name.slice(0,5);
          const missing=deps.split(' ').filter(Boolean).filter(k=>{
            if(k in local)return !local[k];
            // SDK 返回 API 等级，开关的 0 表示确认已关闭。异常文本不算已测。
            if(k==='SDK31')return !/^[1-9]\d{0,2}$/.test(v[k]);
            if(['ADB31','USB31','WIFI31','DEV31'].includes(k))return !['0','1'].includes(v[k]);
            return v[k]!=='1';
          });
          const bad=(deps.split(' ').includes('HASH31')&&v.HASH31==='0')||(id==='15.01'&&v.CFG31==='0');
          const unsupported=id==='03.03'&&+v.SDK31>0&&+v.SDK31<30;
          const status=bad?'失败':unsupported?'不支持':missing.length?'受限':'待人工验证';
          return {name,task,missing,initial:status,status,steps:phases.map(()=>states[0])}
        });
        return {version:window.ADB_MODULE_VERSION.slice(1),time:new Date().toISOString(),summary,warnings:[...new Set(warnings)],timeline,history:events.map(r=>r.join(' ')),groups}
      }
      // draw：把当前数据转换成屏幕能显示的元素。重新绘制不代表设置已经写入系统。
      function draw(){
        const out=$('auditRows31');if(!out||!result)return;out.replaceChildren();
        const rows=result.groups.filter(x=>!selection||x.status===selection);
        page=Math.min(page,Math.max(0,Math.ceil(rows.length/8)-1));
        node('p',out,states.map(k=>k+' '+result.groups.filter(r=>r.status===k).length).join(' · '),'row-desc');
        for(const r of rows.slice(page*8,page*8+8)){
          const item=node('details',out),title=node('summary',item,r.name+' · '+r.status);
          node('p',item,r.task+(r.missing.length?' · 缺少或未确认 '+r.missing.join(', '):''),'row-desc');
          for(const [i,key] of phases.entries()){
            const line=node('label',item,key,'tool-line'),sel=node('select',line);
            for(const st of states)sel.add(new Option(tr(st)||st,st));sel.value=r.steps[i];
            sel.onchange=()=>{
              r.steps[i]=sel.value;
              r.status=['失败','受限','不支持','待人工验证'].find(s=>r.steps.includes(s)||r.initial===s&&s!=='待人工验证')||'通过';
              title.textContent=r.name+' · '+r.status;out.firstChild.textContent=states.map(k=>k+' '+result.groups.filter(g=>g.status===k).length).join(' · ')
            }
          }
        }
        const bar=node('div',out,null,'tool-line');
        action(bar,'上一页',()=>{page--;draw()}).disabled=page===0;
        node('span',bar,(page+1)+' / '+Math.max(1,Math.ceil(rows.length/8)));
        action(bar,'下一页',()=>{page++;draw()}).disabled=(page+1)*8>=rows.length
      }
      panel.addEventListener('toggle',()=>{
        generation++;body.replaceChildren();if(!panel.open)return;
        node('p',body,'自动检查支持条件，六环节需实际验证后标记。重检会重置人工结果，请先导出。观察需开启监听和日志，手动插拔后重新检查。仅测模块处理时间，约 10 ms 精度。','row-desc');
        const bar=node('div',body,null,'grid27'),msg=node('pre',body,null,'out27');msg.id='auditMsg31';
        const view=node('div',body),rows=node('div',body);rows.id='auditRows31';
        // render：把当前数据转换成屏幕能显示的元素。重新绘制不代表设置已经写入系统。
        function render(){
          if(!result)return;view.replaceChildren();
          msg.textContent=result.summary.join(' · ')+'\n'+result.warnings.slice(0,12).join('\n');
          if(result.warnings.length>12){
            const issues=node('details',view);node('summary',issues,'全部提示 · '+result.warnings.length);
            const items=node('div',issues);showRows32(items,result.warnings,msg=>{const p=document.createElement('p');p.textContent=msg;return p},84)
          }
          const history=node('details',view);node('summary',history,'事件回放');
          const lines=result.timeline.length?result.timeline:result.history;
          let pos=lines.length-1;
          const info=node('pre',history,null,'out27'),show=()=>{info.textContent=lines.length?(result.timeline.length?'观察':'活动历史')+' '+(pos+1)+'/'+lines.length+'\n'+lines[pos]:'暂无记录'};
          show();
          action(history,'上一条',()=>{if(pos>0)pos--;show()});action(history,'下一条',()=>{if(pos<lines.length-1)pos++;show()});
          const filter=node('select',view);filter.add(new Option(tr('全部 93 组')||'全部 93 组',''));states.forEach(s=>filter.add(new Option(tr(s)||s,s)));filter.value=selection;
          filter.onchange=()=>{selection=filter.value;page=0;draw()};draw()
        }
        action(bar,'一键检查',async()=>{
          if(result?.groups.some(r=>r.steps.some(x=>x!==states[0]))&&!confirm('重新检查会清除人工标记，继续？'))return;
          const id=generation;msg.textContent='正在读取…';const raw=await run('audit31');if(id!==generation)return;
          result=scan(raw);$('export31')?.remove();page=0;selection='';render()
        }).id='scan31';
        action(bar,'观察 10 分钟',async()=>{
          if(!confirm('记录线缆、调试开关与规则状态，最多 60 条。不会修改调试开关。继续？'))return;
          const r=await run('observe31-set 1');if(!/^OK [0-9]+$/.test(r))throw Error('未确认启动');session=r.split(' ')[1];msg.textContent='已请求观察，请手动插拔后重新检查'
        }).id='start31';
        action(bar,'结束观察',async()=>{if(await run('observe31-set 0')!=='OK')throw Error('停止失败');msg.textContent='观察已结束'}).id='stop31';
        action(bar,'导出验收报告',()=>{
          if(!result)throw Error('请先检查');
          const data=JSON.stringify({...result,phases},null,2);
          const field=$('export31')||node('textarea',body);field.id='export31';field.readOnly=true;field.value=data;field.rows=5;
          msg.textContent='若宿主未下载，请长按下方文本复制。';
          if(typeof URL.createObjectURL!=='function')return;
          const a=document.createElement('a');a.href=URL.createObjectURL(new Blob([data],{type:'application/json'}));a.download='ADB-check-'+window.ADB_MODULE_VERSION.slice(1)+'.json';a.click();setTimeout(()=>URL.revokeObjectURL(a.href),30000)
        }).id='save31';
        render()
      })
    }
    acceptance31();
    reviewTools27();
    const actions26 = {upgradeLast26:'upgrade-restore last',upgradePrev26:'upgrade-restore prev',resetCable26:'reset-section cable',resetUsb26:'reset-section usb',resetApps26:'reset-section apps',resetBoot26:'reset-section boot'};
    for(const [id,command] of Object.entries(actions26))bind(id,async()=>{
      const localize = window.translate12 || (value => value);
      if(!confirm($(id).textContent+'\n'+localize('确认覆盖对应配置并重新加载？')))return;
      if(await run(command)!=='OK')throw Error(localize('恢复失败，请检查配置和快照校验。'));
      location.reload();
    });
    bind('backupLast',()=>loadUpgrade('last'));
    bind('backupPrev',()=>loadUpgrade('prev'));

    for(const k of ['snapCount','snapAge']){
      try{const old=Store11.getItem(k);if([...$(k).options].some(o=>o.value===old))$(k).value=old}catch(_){}
      $(k).onchange=()=>{try{Store11.setItem(k,$(k).value);Store11.setItem(key,JSON.stringify(previous()));paintBackups()}catch(_){api.toast('快照设置保存失败')}};
    }
    function previous() {
      try { const rows = JSON.parse(Store11.getItem(key)); return Array.isArray(rows) ? rows.filter(r=>r&&(!Number($('snapAge').value)||Date.now()-Date.parse(r.createdAt)<Number($('snapAge').value)*86400000)).slice(0,Number($('snapCount').value)) : []; } catch (_) { return []; }
    }
    // paintBackups：处理某一时刻的数据副本，便于之后对照。副本可能含设备设置，分享前先检查。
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
    $('clearSnapshots').onclick = () => { if (confirm(tr('清除本机配置快照？'))) { Store11.removeItem(key); paintBackups(); } };
    paintBackups();
    // snapshot：处理某一时刻的数据副本，便于之后对照。副本可能含设备设置，分享前先检查。
    async function snapshot() {
      const apps = api.apps();
      if (!rules) { try { await readRules(); } catch (_) {} }
      if (!apps || !rules || !storedConfig) { api.toast('当前数据未读全，未生成快照'); return; }
      const state = {app:'disable_adb_inte',version:api.version,config:storedConfig,applist:apps,policy:rules,appearance:api.appearance()};
      const rows = previous();
      if (rows.length && JSON.stringify(Object.assign({},rows[0],{createdAt:undefined})) === JSON.stringify(state)) return;
      state.createdAt = new Date().toISOString();
      try { Store11.setItem(key,JSON.stringify([state].concat(rows.slice(0,Number($('snapCount').value)-1)))); paintBackups(); }
      catch (_) { api.toast('本机快照保存失败'); }
    }
    // preview：把当前数据转换成屏幕能显示的元素。重新绘制不代表设置已经写入系统。
    async function preview(data) {
      if ('policy' in data && !valid(data.policy)) throw Error('连接规则格式不正确');
      const apps = api.apps();
      if (!apps || !storedConfig) throw Error('请先刷新状态');
      const summary = diff(data,{config:storedConfig,applist:apps,policy:await readRules(),appearance:api.appearance()});
      return confirm(tr('恢复预览') + '\n' + (summary || tr('没有检测到差异')) + '\n\n' + tr('确认恢复？'));
    }
    /* ---------- 设置编辑体验 ---------- */
    const edit13 = {undo:[],redo:[],last:JSON.stringify(formRules()),busy:false};
    function pushEdit13(){
      let cur;
      try{cur=JSON.stringify(formRules())}catch(_){return}
      if(edit13.last!==cur){
        edit13.undo.push(edit13.last);
        if(edit13.undo.length>24)edit13.undo.shift();
        edit13.redo=[];
        edit13.last=cur;
      }
      syncEdit13();
    }
    // syncEdit13：让已有状态与最新数据保持一致，注意判断新旧结果到达的顺序。
    function syncEdit13(){
      const u=$('ruleUndo13'),r=$('ruleRedo13');
      if(u)u.disabled=!edit13.undo.length;
      if(r)r.disabled=!edit13.redo.length;
    }
    // restoreEdit13：从保存的状态尝试恢复。注意区分恢复文件与让系统重新读取文件。
    function restoreEdit13(snapshot){
      try{
        const r=JSON.parse(snapshot);
        if(!valid(r))return;
        showRules(r);dirty=true;edit13.last=JSON.stringify(r);
        $('ruleBatch13').value=batchText13(r);
        syncEdit13();
      }catch(_){api.toast('撤销记录无效')}
    }
    const batchKeys13=[['DELAY','延迟开启（秒）'],['DATA_ONLY','仅数据连接允许开启'],['QUIET_START','定时关闭开始'],['QUIET_END','定时关闭结束'],['LOW','低电量关闭（0 为停用）'],['FULL','满电关闭'],['DAYS','允许调试的日期（all / weekday / weekend）'],['LOGIC','电量与日期限制（any / both）']];
    function batchText13(r){
      return batchKeys13.map(([k],i)=>k+'='+String(r[i])).join('\n');
    }
    // parseBatch13：把存储或传输用的文本还原成程序可以处理的值。遇到错误格式需要保留失败结果。
    function parseBatch13(text){
      const out=formRules().slice();
      const index=new Map(batchKeys13.map(([k],i)=>[k,i]));
      String(text||'').split(/\r?\n/).forEach(line=>{
        const s=line.trim();if(!s||s.startsWith('#'))return;
        const m=s.match(/^([A-Z_]+)\s*[=:：]\s*(.*)$/);
        if(!m||!index.has(m[1]))throw Error('无法识别的字段：'+s.slice(0,40));
        const v=m[2].trim(),i=index.get(m[1]);
        if(i===0||i===4){if(!/^\d{1,3}$/.test(v))throw Error(m[1]+' 必须是整数');out[i]=Number(v)}
        else if(i===1||i===5){if(!/^[01]$/.test(v))throw Error(m[1]+' 只能是 0 或 1');out[i]=Number(v)}
        else if(i===2||i===3){if(v!=='-'&&!/^(?:[01]\d|2[0-3]):[0-5]\d$/.test(v))throw Error(m[1]+' 必须是 HH:MM 或 -');out[i]=v}
        else if(i===6){if(!['all','weekday','weekend'].includes(v))throw Error('DAYS 只能是 all / weekday / weekend');out[i]=v}
        else if(i===7){if(!['any','both'].includes(v))throw Error('LOGIC 只能是 any / both');out[i]=v}
      });
      if(!valid(out))throw Error('规则组合无效：延迟 0–300，低电量 0–99，起止时间不能相同');
      if(out[2]==='-'&&out[3]!=='-'||out[2]!=='-'&&out[3]==='-')throw Error('定时开始和结束必须同时填写');
      return out;
    }
    function diffText13(base,next){
      const rows=[];
      batchKeys13.forEach(([k,label],i)=>{
        if(String(base[i])!==String(next[i]))rows.push(label+'：'+base[i]+' → '+next[i]);
      });
      return rows.join('\n');
    }
    (function initEdit13(){
      const panel=$('rulePanel');if(!panel)return;
      const wrap=document.createElement('details');wrap.className='tools';wrap.id='ruleEdit13';
      wrap.innerHTML='<summary>批量编辑与撤销（连接规则）</summary>'+
        '<p class="row-desc">每行一个字段，例如 DELAY=3。应用后先预览差异，再点「保存并重试」写入；写入失败会至多重试两次并回读确认。批量文本不会直接写入系统。</p>'+
        '<textarea id="ruleBatch13" class="backup-text" rows="8" spellcheck="false" autocomplete="off" aria-label="批量编辑连接规则"></textarea>'+
        '<div class="tool-line"><button type="button" id="ruleBatchLoad13">载入当前表单</button><button type="button" id="ruleBatchApply13">应用到表单</button></div>'+
        '<div class="tool-line"><button type="button" id="ruleUndo13">撤销表单更改</button><button type="button" id="ruleRedo13">重做</button><button type="button" id="ruleDiff13">预览差异</button><button type="button" id="ruleRetry13">保存并重试</button></div>'+
        '<p class="row-desc" id="ruleEditMsg13" role="status"></p><div class="readout" id="ruleDiffOut13"></div>';
      panel.append(wrap);
      $('ruleBatch13').value=batchText13(formRules());
      $('ruleForm').addEventListener('input',e=>{if(e.target&&e.target.id!=='sceneName')pushEdit13()});
      panel.addEventListener('toggle',()=>{
        if(!panel.open)return;
        setTimeout(()=>{
          const ta=$('ruleBatch13');if(!ta||!panel.open||document.activeElement===ta)return;
          try{ta.value=batchText13(formRules());edit13.last=JSON.stringify(formRules());syncEdit13()}catch(_){}
        },160);
      });
      $('ruleBatchLoad13').onclick=()=>{
        if(!$('ruleForm').disabled&&dirty&&!confirm('载入当前表单会替换批量文本，继续？'))return;
        $('ruleBatch13').value=batchText13(formRules());$('ruleDiffOut13').textContent='';
      };
      $('ruleBatchApply13').onclick=()=>{
        try{
          const out=parseBatch13($('ruleBatch13').value);
          const diff=diffText13(formRules(),out);
          edit13.undo.push(JSON.stringify(formRules()));if(edit13.undo.length>24)edit13.undo.shift();edit13.redo=[];
          showRules(out);dirty=true;edit13.last=JSON.stringify(out);syncEdit13();
          $('ruleDiffOut13').textContent=diff?'已应用到表单（尚未保存）：\n'+diff:'内容与当前表单相同';
        }catch(e){$('ruleDiffOut13').textContent=e.message}
      };
      $('ruleUndo13').onclick=()=>{
        if(!edit13.undo.length)return;
        edit13.redo.push(JSON.stringify(formRules()));restoreEdit13(edit13.undo.pop());
      };
      $('ruleRedo13').onclick=()=>{
        if(!edit13.redo.length)return;
        edit13.undo.push(JSON.stringify(formRules()));restoreEdit13(edit13.redo.pop());
      };
      $('ruleDiff13').onclick=()=>{
        let base=rules||formRules();
        if(edit13.undo.length){try{base=JSON.parse(edit13.undo[edit13.undo.length-1])}catch(_){}}
        const d=diffText13(base,formRules());
        $('ruleDiffOut13').textContent=d?'与已保存规则相比：\n'+d:'没有未保存的差异';
      };
      $('ruleRetry13').onclick=async()=>{
        if(edit13.busy)return;
        const r=formRules();
        if(!valid(r))return api.toast('电量请填 0–99，延迟 0–300 秒，起止时间不能相同');
        edit13.busy=true;const btn=$('ruleRetry13');btn.disabled=true;
        let ok=false;
        try{
          let old=rules;
          $('ruleDiffOut13').textContent='与已保存规则相比：\n'+(diffText13(old||r,r)||'没有未保存的差异');
          for(let i=1;i<=3&&!ok;i++){
            $('ruleEditMsg13').textContent='第 '+i+' 次尝试'+(i>1?'（等待重试）':'')+'…';
            if(i>1)await new Promise(res=>setTimeout(res,450));
            try{ok=await restoreRules(r);if(!ok&&i<3)await readRules().catch(()=>{})}catch(e){ok=false}
          }
          $('ruleEditMsg13').textContent=ok?'规则已保存并回读确认':'写入未确认，请检查监听和连接状态后重试';
          if(ok){edit13.undo=[];edit13.redo=[];edit13.last=JSON.stringify(r);syncEdit13()}
          api.toast(ok?'规则已保存':'规则保存未确认');
        }finally{edit13.busy=false;btn.disabled=false}
      };
      syncEdit13();
      window.addEventListener('beforeunload',e=>{
        if(!dirty)return;
        try{if(JSON.stringify(formRules())===JSON.stringify(rules))return}catch(_){}
        e.preventDefault();e.returnValue='';
      });
    })();
    try{
      window.__controls13={readRules,restoreRules,preview,
        isDirty:()=>!!dirty,setDirty:v=>{dirty=!!v},
        getRules:()=>formRules(),setRules:r=>{if(valid(r)){showRules(r);dirty=true}},
        formValid:valid,showRules};
    }catch(_){}
    return { report19, status, readRules, restoreRules, preview, snapshot,
      configLoaded: cfg => { storedConfig = cfg && api.backupConfig(cfg);if(rules)warn(); },
      resetRules: () => { order=[];$('orderList').replaceChildren();$('orderPanel').open=false;text('orderState','');shortcut.value='status';dates.clear();drawDates();envRevision++;contextDirty=false;setContext('- - all 0 0');dirty = false; rules = [0,0,'-','-',0,0,'all','any']; showRules(rules); },
      page: name => { home = name === 'home'; drawClock(); } };
  };
})();
