// SPDX-FileCopyrightText: 2026 zllsyyds
// SPDX-License-Identifier: MIT
/* 功能菜单。按功能创建表单。编辑时先改草稿，保存前比较原值，写入后再读一次。切换页面时旧请求的结果应丢弃。 */
(function(){
'use strict';
const $=id=>document.getElementById(id);
const localStorage=window.isolated14?window.memory14:window.localStorage;
const labels={studio11:['场景计时与试算','持续时间、解除延迟、错过补偿与规则交叉检查'],feeds11:['事件与兼容','按类型订阅、启动记忆与设备探测'],desk11:['布局与本地空间','快捷操作长按、双列卡片与偏好历史'],guides11:['系统排障指南','按品牌检查 USB 设置与授权'],people10:['多用户策略','前台用户、应用选择和独立限制'],signals:['系统信号与保护','开发者选项、网络、内存提醒和排查建议'],sandbox10:['故障演示','模拟限制冲突、写入失败与漏报'],operation:['运行模式','只读、仅记录、手动与省电'],flows:['动作链','事件、动作顺序与冷却'],history9:['配置恢复','撤销配置更改与手动快照'],performance9:['性能采样','进程、内存与系统信息'],limits:['执行策略与报告','触发与恢复、首次解锁、次数限制、应用保护延迟'],inspector:['本机检查','权限、风险、用户编号、检查历史与帮助'],nested:['嵌套条件','多层组合、条件取反和实时试算'],ports:['接口与供电','设备角色、温度、功率曲线和稳定性'],migration:['高级配置档案','本机恢复点、备份迁移和差异预览'],scenarios:['场景中心','按日期、前台用户、应用和电量保护，七天预览'],notices:['提醒与消息','分类、静默时段、通知测试和历史记录'],groups:['组合保护','电量、温度、充电、连接类型与条件取反'],security:['安全与省电','跨重启锁定、温度、防抖、无线保护'],plan:['自动化时间表','每周多时段、模拟测试、导入与分享'],runtime:['运行中心','诊断、会话轨迹、硬件与完整性'],journal:['日志与故障现场','筛选、统计、时间轴和导出'],layout:['个性化与工具','首页布局、外观、导航排序、帮助']};
const menu=$('featureMenu');
for(const [key,[title,hint]] of Object.entries(labels)){
  const el=document.createElement('button');el.type='button';el.dataset.feature=key;el.setAttribute('aria-controls','feature-'+key);
  el.innerHTML='<span><b>'+title+'</b><small class="pinMark" hidden>置顶</small><span class="row-desc">'+hint+'</span></span><small id="fs-'+key+'"></small><span>›</span>';menu.append(el);
  const panel=document.createElement('section');panel.className='card featureDetail suite';panel.dataset.panel=key;panel.id='feature-'+key;panel.hidden=true;panel.setAttribute('aria-label',title);
  panel.innerHTML='<h2>'+title+'</h2><div class="tools" id="box-'+key+'"></div><p class="row-desc" role="status" id="msg-'+key+'"></p>';
  $('pageFunctions').append(panel);
}
let leaveGuard13=null;
const panels13={};
// 供 features13.js 在运行时追加功能页；按钮/面板沿用同一套菜单与详情流程。
function addFeature13(key,title,hint,fn){
 if(typeof key!=='string'||!/^[a-z][a-z0-9]*13$/.test(key)||typeof fn!=='function')return false;
 if(Object.prototype.hasOwnProperty.call(labels,key)||Object.prototype.hasOwnProperty.call(panels13,key))return false;
 labels[key]=[title,hint];panels13[key]=fn;
 if(!menu||!$('pageFunctions'))return true;
 const el=document.createElement('button');el.type='button';el.dataset.feature=key;el.setAttribute('aria-controls','feature-'+key);
 el.innerHTML='<span><b>'+title+'</b><small class="pinMark" hidden>置顶</small><span class="row-desc">'+hint+'</span></span><small id="fs-'+key+'"></small><span>›</span>';
 const panel=document.createElement('section');panel.className='card featureDetail suite';panel.dataset.panel=key;panel.id='feature-'+key;panel.hidden=true;panel.setAttribute('aria-label',title);
 panel.innerHTML='<h2>'+title+'</h2><div class="tools" id="box-'+key+'"></div><p class="row-desc" role="status" id="msg-'+key+'"></p>';
 menu.append(el);$('pageFunctions').append(panel);buttons.push(el);place();
 return true;
}
let api,active='',dirty=false,ready=false,clock=0,seq=0;
// WebUI 扩展功能的版本标记；主线发布时可统一替换此值。
const VERSION13=window.ADB_MODULE_VERSION.slice(1);
const get=(k,d)=>{try{return JSON.parse(Store11.getItem('suite.'+k))??d}catch(_){return d}};
const save=(k,v)=>Store11.setItem('suite.'+k,JSON.stringify(v));
function message(v,key=active){const target=$('msg-'+key);if(target)target.textContent=v;else api.toast(v)}
async function run(s){
  if(!api.bridge)throw Error('管理器未提供执行接口');
  let timeout;
  try{
    const r=await Promise.race([api.run(s),new Promise((_,reject)=>{timeout=setTimeout(()=>reject(Error('操作超时，结果未知，请先刷新状态')),12000)})]);
    if(r.errno!==0)throw Error('系统未确认操作，请检查权限、设备支持及实际状态');
    if(/^(joint-|space-|profile-apply|.*?-set(?: |$)|undo|redo|restore-apply)/.test(s)){
      try{save('audit13',[new Date().toLocaleString()+' · '+s.split(' ')[0],...get('audit13',[])].slice(0,60))}catch(_){}
    }
    return r.out.trim();
  }finally{clearTimeout(timeout)}
}
// bind：准备运行所需的状态或连接。重复初始化时要留意是否产生了重复监听。
function bind(id,fn){
  const b=$(id);b.onclick=async()=>{
    const key=active;b.disabled=true;
    try{await fn()}catch(e){message(e.message,key)}finally{b.disabled=false}
  };
}
const readout=id=>'<div class="readout" id="'+id+'"></div>';
const btn=(id,title)=>'<button type="button" id="'+id+'">'+title+'</button>';
const line=(...items)=>'<div class="tool-line">'+items.join('')+'</div>';
const note=s=>'<p class="row-desc">'+s+'</p>';
function field(id,title,values){
  return '<label class="sx"><span>'+title+'</span><select id="'+id+'">'+values.map(x=>'<option value="'+x[0]+'">'+x[1]+'</option>').join('')+'</select></label>';
}
const flag=[[0,'关闭'],[1,'开启']];
const ranges=a=>a.map(x=>[x,x||'关闭']);
const fields=[
 ['插线稳定时间（秒）',ranges([0,1,2,3,5,10])],['手动关闭保持到拔线',flag],
 ['电池温度上限（℃）',ranges([0,...Array.from({length:31},(_,i)=>30+i)])],['仅充电或满电允许调试',flag],
 ['锁屏关闭无线调试',flag],['开机关闭无线调试',flag],null,
 ['后台档位',[[0,'均衡'],[1,'省电'],[2,'高响应']]],['5 分钟内异常重开锁定阈值',ranges([0,3,5,10])],
 ['全局日志',[[0,'标准'],[1,'精简'],[2,'暂停记录']]],['统计保留天数',ranges([1,7,14,30])],['禁止无线调试',flag]
];
let current='';
async function lockStatus(){
 const rev=seq;
 const locked=await run('lock-status')==='1';if(rev!==seq)return;
 $('lockText').textContent=locked?'USB 已锁定 · 跨重启保持':'USB 未锁定';
 $('lockNow').hidden=locked;$('unlockNow').hidden=!locked;
}
// validNet：先判断输入或环境是否符合要求。调用者需要处理不合格的情况，不能继续当成成功。
function validNet(v){return v==='-'||(v.split('.').length<=8&&v.split('.').every(x=>/^(?:[0-9a-f]{2}){1,32}$/.test(x)))}
async function security(box){
 const rev=seq;
 box.innerHTML=readout('lockText')+line(btn('lockNow','锁定 USB'),btn('unlockNow','解除锁定'),btn('emergency','关闭有线与无线'))+
 note('锁定结束临时会话，阻止模块开启 USB 调试。总开关关闭时不后台纠正外部改动。紧急关闭会锁定 USB 并关闭本次无线调试。')+
 '<fieldset id="proForm" disabled>'+fields.map((f,i)=>f?field('pro'+i,...f):'<label class="sx">可信 Wi-Fi<textarea id="pro6" rows="2" placeholder="每行一个，留空不限制" maxlength="264" style="width:54%"></textarea></label>').join('')+
 note('禁止时段与温度等保护需要开启监听。插线稳定时间与原延迟取较长值。温度或充电状态无法读取时，已启用的相应保护会阻止调试。')+
 note('最多 8 个网络，每行一个名称。填写 Wi-Fi 名称后，网络不匹配或无法识别会关闭无线调试。名称不能验证网络身份。无线保护按需约 10 秒复查，锁屏检查会增加耗电。省电档健康待机时最长 60 秒校准。')+
 line(btn('savePro','保存策略'),btn('defaultPro','载入默认'))+'</fieldset>';
 const form=$('proForm');
 for(const [id,cmd,question] of [['lockNow','lock-usb','关闭并锁定 USB 调试？'],['unlockNow','unlock-usb','解除锁定后可能立即按规则开启，继续吗？'],['emergency','lock-usb','同时断开有线与无线调试？']]){
   bind(id,async()=>{
     if(!confirm(question))return;
     const result=await run(cmd);
     let info=result==='LOCKED'?'已锁定，USB 开关已关闭':result==='OK'?'已解除持久锁定':'已锁定，USB 关闭未确认';
     if(id==='emergency'){try{info+=await run('wifi-off')==='OK'?'，无线已关闭':'，无线未确认'}catch(_){info+='，无线关闭失败'}}
     await lockStatus();if(rev!==seq)return;api.refresh();message(info,'security');
   });
 }
 function display(s){
   const a=s.split(' ');
   if(a.length!==12||!validNet(a[6]))throw Error('策略文件异常，请加载默认值后保存');
   fields.forEach((f,i)=>{const el=$('pro'+i);el.value=f?a[i]:a[i]==='-'?'':a[i].split('.').map(title7).join('\n');if(f&&el.selectedIndex<0)throw Error('策略字段异常')});
 }
 form.oninput=()=>dirty=true;
 bind('defaultPro',()=>{display('0 0 0 0 0 0 - 0 0 0 7 0');dirty=true});
 bind('savePro',async()=>{
   const a=fields.map((f,i)=>$('pro'+i).value);
   a[6]=[...new Set(a[6].split(/\r?\n/).filter(Boolean).map(hex7))].join('.')||'-';
   if(!validNet(a[6])||fields.some((f,i)=>f&&!f[1].some(x=>String(x[0])===a[i])))throw Error('请检查策略，Wi-Fi 最多 8 个，每个名称不超过 32 字节');
   if(!confirm('保存后保护规则可能关闭调试，继续吗？'))return;
   const value=a.join(' ');
   form.disabled=true;try{
   if(await run('suite-get')!==current||rev!==seq)throw Error('配置已被其他页面修改，请重新进入');
   if(await run('suite-set '+value)!=='OK'||await run('suite-get')!==value)throw Error('保存未确认');
   if(rev===seq){current=value;dirty=false;message('策略已保存','security')}
   }finally{form.disabled=false}
 });
 await lockStatus();if(rev!==seq)return;current=await run('suite-get');if(rev!==seq)return;form.disabled=false;display(current);
}
const fmt=n=>String(Math.floor(n/60)).padStart(2,'0')+':'+String(n%60).padStart(2,'0');
const minutes=s=>{const [h,m]=s.split(':').map(Number);return 60*h+m};
const routes={usb:'有线',wifi:'无线',both:'两者'};
// parseWindows：处理场景或时间范围。注意星期、实际日期和跨午夜时段的区别。
function parseWindows(raw){
 if(!raw)return [];
 const rows=raw.split('\n').map(l=>l.split(' '));
 if(rows.length>32||rows.some(a=>a.length!==4||!/^[1-7]{1,7}$/.test(a[0])||!a.slice(1,3).every(s=>/^(0|[1-9]\d{0,3})$/.test(s)&&+s<1440)||!Object.hasOwnProperty.call(routes,a[3])))throw Error('时间表格式错误');
 return rows;
}
let rows=[],original='';
let undo28=[],redo28=[],selected28=new Set();
const encode28=()=>rows.map(r=>r.join(' ')).join('\n');
function edit28(fn){
 const prev=encode28();fn();
 if(prev!==encode28()){undo28.push(prev);if(undo28.length>32)undo28.shift();redo28=[]}
 selected28.clear();dirty=encode28()!==original;renderWindows()
}
function step28(back){
 const a=back?undo28:redo28,b=back?redo28:undo28;
 if(!a.length)return;
 b.push(encode28());rows=parseWindows(a.pop());selected28.clear();dirty=encode28()!==original;renderWindows()
}
function conflicts28(){
 const intervals=rows.map(([days,start,end,route])=>{
   const span=(+end- +start+1440)%1440||1440;
   return [...new Set(days)].flatMap(d=>{
     const t=(+d-1)*1440+ +start;
     return [[t,t+span],[t-10080,t+span-10080]]
   })
 });
 const hits=[];
 for(let i=0;i<rows.length;i++)for(let j=0;j<i;j++){
   const a=rows[i][3],b=rows[j][3];
   if(a!==b&&a!=='both'&&b!=='both')continue;
   if(intervals[i].some(([x,y])=>intervals[j].some(([l,r])=>x<r&&l<y)))hits.push((j+1)+' ↔ '+(i+1))
 }
 return hits
}
// renderWindows：处理场景或时间范围。注意星期、实际日期和跨午夜时段的区别。
function renderWindows(){
 const box=$('windowRows');box.replaceChildren();
 const conflicts=conflicts28();
 $('conflict28').textContent=conflicts.length?'时段重叠 '+conflicts.length+' 组 · '+conflicts.slice(0,8).join('，'):'';
 $('undo28').disabled=!undo28.length;$('redo28').disabled=!redo28.length;
 rows.forEach(([d,b,e,r],i)=>{
   const row=document.createElement('div');row.className='window28';row.dataset.index=i;
   const tick=document.createElement('input');tick.type='checkbox';tick.checked=selected28.has(i);tick.onchange=()=>tick.checked?selected28.add(i):selected28.delete(i);
   const label=document.createElement('label');label.append(tick,document.createTextNode((i+1)+'. 周'+d.split('').map(x=>' 一二三四五六日'[x]).join('、')+' · '+routes[r]+' '+(b===e?'全天':fmt(+b)+' – '+(+b>+e?'次日 ':'')+fmt(+e))));
   const handle=document.createElement('button');handle.type='button';handle.textContent='⠿';handle.style.touchAction='none';handle.setAttribute('aria-label','拖动排序');
   handle.onpointerdown=event=>{
     if(!event.isPrimary||event.button!==0)return;
     handle.setPointerCapture(event.pointerId);
     handle.onpointerup=end=>{
       handle.onpointerup=null;
       const target=document.elementFromPoint(end.clientX,end.clientY)?.closest('.window28');
       if(target&&box.contains(target))edit28(()=>rows.splice(+target.dataset.index,0,...rows.splice(i,1)))
     };
     handle.onpointercancel=()=>handle.onpointerup=null
   };
   row.append(handle,label);
   for(const [title,fn] of [['↑',()=>{if(i)rows.splice(i-1,0,...rows.splice(i,1))}],['↓',()=>{if(i+1<rows.length)rows.splice(i+1,0,...rows.splice(i,1))}],['复制',()=>{if(rows.length<32)rows.splice(i,0,rows[i].slice())}],['删除',()=>rows.splice(i,1)]]){
    const button=document.createElement('button');button.textContent=title;button.onclick=()=>edit28(fn);row.append(button)
   }
   box.append(row)
 });
 $('windowText').value=encode28()
}
async function plan(box){
 const rev=seq;
 box.innerHTML=note('最多 32 条禁止时段。起止相同表示全天，跨午夜归开始日。每项独立生效，只限制调试。需要开启自动监听。')+
 line(btn('all28','全选 / 取消'),btn('undo28','撤销'),btn('redo28','重做'))+
 line(btn('change28','应用下方设置到所选'),btn('remove28','删除所选'))+readout('conflict28')+
 '<div id="windowRows"></div><div class="tool-line" id="weekDays">'+Array.from('一二三四五六日',(d,i)=>'<label><input type="checkbox" checked value="'+(i+1)+'">'+d+'</label>').join('')+'</div>'+
 line('<input id="fromTime" type="time" value="22:00"><input id="toTime" type="time" value="07:00">')+field('channel','关闭对象',Object.entries(routes))+
 line(btn('addWindow','添加时段'),btn('saveWindows','保存时间表'))+
 '<details><summary>导入与分享</summary>'+note('每行依次为星期数字、起止分钟、usb / wifi / both。复制下方文本即可分享。')+'<textarea id="windowText" rows="4"></textarea>'+btn('parseWindows','载入待保存')+'</details>'+
 '<h3>模拟已保存时段</h3>'+field('testDay','星期',Array.from('一二三四五六日',(x,i)=>[i+1,x]))+
 line('<input type="time" id="testClock" value="23:00">',btn('testWindow','模拟'))+readout('testResult');
 box.querySelectorAll('button').forEach(b=>b.disabled=true);
 original=await run('windows-get');if(rev!==seq)return;rows=parseWindows(original);renderWindows();
 box.querySelectorAll('button').forEach(b=>b.disabled=false);
 if(rev!==seq)return;
 undo28=[];redo28=[];selected28.clear();renderWindows();
 $('all28').onclick=()=>{selected28=selected28.size===rows.length?new Set():new Set(rows.keys());renderWindows()};
 $('undo28').onclick=()=>step28(true);$('redo28').onclick=()=>step28(false);
 $('remove28').onclick=()=>{if(selected28.size&&confirm('删除勾选的时段？保存后生效。'))edit28(()=>rows=rows.filter((_,i)=>!selected28.has(i)))};
 bind('change28',()=>{
   const d=Array.from(box.querySelectorAll('#weekDays :checked'),n=>n.value).join('');
   if(!selected28.size||!d||!$('fromTime').value||!$('toTime').value)throw Error('请勾选时段并检查时间');
   const value=[d,String(minutes($('fromTime').value)),String(minutes($('toTime').value)),$('channel').value];
   edit28(()=>{for(const i of selected28)rows[i]=value.slice()})
 });
 bind('addWindow',()=>{
   const d=Array.from(box.querySelectorAll('#weekDays :checked'),n=>n.value).join('');
   if(!d||!$('fromTime').value||!$('toTime').value||rows.length>=32)throw Error('检查日期、时间和条数');
   edit28(()=>rows.push([d,String(minutes($('fromTime').value)),String(minutes($('toTime').value)),$('channel').value]))
 });
 bind('saveWindows',async()=>{
   const content=rows.map(a=>a.join(' ')).join('\n');parseWindows(content);
   if(!confirm('更新禁止时段？当前连接可能断开。'))return;
   if(await run('windows-get')!==original)throw Error('检测到外部修改，请重新载入');
   if(await run('windows-set '+rows.flat().join(' '))!=='OK'||await run('windows-get')!==content)throw Error('未确认保存');
   dirty=false;original=content;message('时间表已保存','plan');
 });
 bind('parseWindows',()=>{edit28(()=>rows=parseWindows($('windowText').value.trim()))});
 bind('testWindow',async()=>{
   const wd=$('testDay').value,min=minutes($('testClock').value);
   if(!/^[1-7]$/.test(wd)||!Number.isInteger(min))throw Error('请选择测试时间');
   const state=api.parse(await run('simulate '+wd+' '+min));
   $('testResult').textContent=['USB','WIFI'].map(k=>k+' · '+(state[k]==='0'?'未命中禁止时段':'命中第 '+state[k]+' 条')).join('\n')+'\n仅计算时间表，不修改系统。';
 });
}
const names={PID:'监听 PID',UPTIME:'运行秒数',CPU_SECONDS:'CPU 累计秒数',PSS:'PSS (KB)',VmRSS:'RSS (KB)',VmHWM:'峰值 RSS (KB)',Threads:'线程数',FDSize:'文件描述符表容量',CHILDREN:'直接子进程数',SESSION_ID:'会话编号',LOCK:'锁屏保护',GUARD:'应用保护',SCHEDULE:'命中时段编号',GROUP:'命中组合编号',TIMEOUT:'插线超时',TARGET:'目标状态',REASON:'生效原因',VERIFY:'执行回读',EVENTS:'累计事件',TIMERS:'定时唤醒',SECURED:'USB 持久锁',MOD_KB:'模块 KB',DATA_KB:'本机数据 KB',EVENT_MODE:'监听方式',USB_STATE:'USB 实际功能',USB_CONFIG:'USB 配置',current_speed:'USB 协商速率',data_role:'数据角色',power_role:'供电角色','battery/temp':'电池温度 (0.1℃)','battery/capacity':'电量 %','battery/current_now':'电池电流 (μA)','battery/voltage_now':'电池电压 (μV)'};
// runtime：处理时间。表示持续时长的数值与日历时间不能直接互相替代。
async function runtime(box){
 const rev=seq;
 box.innerHTML=line(btn('readRuntime','刷新快照'),btn('verifyFiles','校验运行文件'),btn('ipInfo','无线地址'),btn('capInfo','环境检测'),btn('readJSON','统计 JSON'))+readout('capResult')+
 readout('riskNotes')+note('仅在打开或刷新时采集。事件数与轨迹更新到上次裁决变化。未提供的硬件字段不展示。')+readout('runtimeData')+
 '<details><summary>外部自动化与故障排查</summary>'+note('在有 Root 权限的本机终端中使用。Tasker 等工具可调用同一脚本。不要向不可信应用授权。')+
 '<pre class="readout">cd /data/adb/modules/disable_adb_inte\nsh bin/ctl.sh status --json\nsh bin/ctl.sh stats-json\nsh bin/ctl.sh inbox\nsh bin/ctl.sh runtime\nsh bin/ctl.sh session 15\nsh bin/ctl.sh session extend5\nsh bin/ctl.sh lock-usb\nsh bin/ctl.sh unlock-usb</pre>'+note('USB 已关闭而 adbd 在运行时，先排查无线调试与传统 TCP 端口。异常开启可到设置 → 全局日志查询写入线索。监听降级时到设置 → 诊断重新检测。')+'</details>';
 // load：从已有来源取得数据。空值可能意味着尚未配置，也可能是来源暂时不可用。
 async function load(){
  const raw=await run('runtime'),kv=api.parse(raw),tips=[];if(rev!==seq)return;
  if(kv.SCENES&&kv.SCENES!=='0')tips.push('命中场景 '+kv.SCENES.replace(/,$/,''));
  if(kv.MISSING&&kv.MISSING!=='0')tips.push('场景缺少读数 '+kv.MISSING.replace(/,$/,''));
  if(!kv.PID)tips.push('未确认监听进程');
  if(kv.ADBD_UID==='0')tips.push('检测到 Root adbd');
  if(+kv['service.adb.tcp.port']>0||+kv['persist.adb.tcp.port']>0)tips.push('检测到 TCP 调试端口配置，请确认用途');
  if(kv['ro.adb.secure']==='0')tips.push('系统 ADB 授权验证属性为 0');
  if(kv.EVENT_MODE==='POLL')tips.push('当前已降级为轮询');
  const power=Math.abs(Number(kv['battery/current_now'])*Number(kv['battery/voltage_now']))/1e12;
  if(power>0&&power<500)tips.push('电池侧估算功率 '+power.toFixed(2)+' W');
  $('riskNotes').textContent=tips.join('\n');
  $('runtimeData').textContent=raw.split('\n').map(l=>{const [k,v]=l.split('=');return (names[k]||k)+'  '+(v||'未知')}).join('\n');
 }
 bind('readRuntime',load);
 bind('readJSON',async()=>{
   const data=JSON.parse(await run('stats-json'));if(rev!==seq)return;
   $('capResult').textContent=JSON.stringify(data,null,2)
 });
 bind('capInfo',async()=>{
   const el=$('capResult'),data=api.parse(await run('suite-get-stats'));
   el.textContent=['Android API '+(data.API||'未知'),...Object.entries(data).filter(([k])=>!['API','VERSION'].includes(k)).map(([k,v])=>k+' · '+(v==='1'?'可用':'未找到或无权读取')),'仅检查命令与节点可见性，实际权限以执行结果为准。'].join('\n')
 });
 bind('verifyFiles',async()=>{try{await run('check-files');$('riskNotes').textContent='运行文件与包内清单一致'}catch(_){$('riskNotes').textContent='校验不可用或文件有变化，请检查安装包。'}});
 bind('ipInfo',async()=>{
   const addr=await run('wifi-address');
   if(!addr)throw Error('未检测到 WLAN 地址，请使用系统无线调试页面');
   $('riskNotes').textContent=addr;
   if(confirm('复制无线调试地址？'))try{await navigator.clipboard.writeText(addr)}catch(_){message('请长按地址复制')}
 });
 await load()
}
function bulk30(root,rows,draw,flag,busy,change){
 let bar=root.previousElementSibling;
 if(!bar||!bar.classList.contains('batch30')){
   bar=document.createElement('div');bar.className='batch30 tool-line';root.before(bar);
   bar.history30={past:[],future:[],last:JSON.stringify(rows)};
 }
 const h=bar.history30,now=JSON.stringify(rows);
 if(!change&&now!==h.last&&!h.replaying){
   h.past.push(h.last);if(h.past.length>20)h.past.shift();h.future.length=0
 }
 h.last=now;bar.replaceChildren();bar.hidden=!rows.length&&!h.past.length&&!h.future.length;
 if(bar.hidden)return;
 const get=x=>x.a||x;
 const boxes=rows.map((r,i)=>{
   const check=document.createElement('input');check.type='checkbox';check.setAttribute('aria-label','选择 '+(i+1));
   const el=root.children[i*(flag?2:1)];
   (el.querySelector('summary')||el).append(check);
   check.onclick=e=>e.stopPropagation();check.disabled=busy;return check
 });
 const add=(label,fn,disabled=false)=>{
   const b=document.createElement('button');b.type='button';b.textContent=label;b.disabled=busy||disabled;
   b.onclick=fn;bar.append(b)
 };
 add('全选 / 取消',()=>{const v=!boxes.every(b=>b.checked);boxes.forEach(b=>b.checked=v)});
 for(const [title,op] of [['启用所选','1'],['暂停所选','0'],['移到顶部','top'],['删除所选','del']]){
   add(title,()=>{
     const picked=rows.filter((_,i)=>boxes[i].checked);
     if(!picked.length||op==='del'&&!confirm('删除所选？'))return;
     const edit=()=>{
       if(op==='del'||op==='top'){
         const rest=rows.filter(x=>!picked.includes(x));rows.splice(0,rows.length,...(op==='top'?picked:[]),...rest)
       }else picked.forEach(x=>get(x)[flag]=op)
     };
     if(change)change(edit);else{edit();dirty=true;draw()}
   })
 }
 if(!change)for(const [label,a,b] of [['撤销',h.past,h.future],['重做',h.future,h.past]]){
   add(label,()=>{b.push(now);rows.splice(0,rows.length,...JSON.parse(a.pop()));dirty=true;h.replaying=true;try{draw()}finally{h.replaying=false}},!a.length)
 }
 const seen=new Map();
 rows.forEach((row,i)=>{
   const a=get(row);if(a[flag]!=='1')return;
   const key=flag?a[0]:a.slice(1).join(' ');
   if(seen.has(key))bar.append(document.createTextNode((flag?'相同触发条件':'重复规则')+' '+seen.get(key)+' / '+(i+1)+' '));
   else seen.set(key,i+1)
 })
}
async function groups(box){
 const rev=seq;
 const none=['-','不限'];
 const defs=[['电量不高于 (%)',[none,...Array.from({length:101},(_,i)=>[String(i),String(i)])]],['电池温度不低于 (℃)',[none,...Array.from({length:31},(_,i)=>[String(i+30),String(i+30)])]],['电池状态',[none,['1','充电或充满'],['0','未充电']]],['连接类型',[none,['data','数据'],['charger','充电器'],['unknown','未知']]],['无线供电',[none,['1','在线'],['0','离线']]]];
 const controls=(prefix)=>defs.map(([title,options],i)=>field(prefix+i,title,options)).join('');
 box.innerHTML=note('插线时从上到下判断，任一组命中即关闭 USB 调试。已选传感器无读数时按保护处理。名称仅保存在当前 WebUI。')+readout('groupRows')+
 '<fieldset disabled id="groupForm"><input id="groupName" maxlength="24" placeholder="规则名称">'+field('groupHow','组合方式',[['all','全部满足'],['any','任一满足'],['two','至少两项'],['three','至少三项'],['four','至少四项'],['five','五项']])+field('groupInvert','结果取反',[['no','关闭'],['yes','开启']])+controls('gcond')+
 line(btn('groupAdd','添加'),btn('groupSave','保存全部'),btn('groupOff','全部暂停'),btn('groupOn','全部启用'))+
 '<details><summary>测试已保存的组合保护</summary>'+note('输入模拟值，未填写视为未知。这里只测试组合保护，不执行系统操作。')+controls('gtest')+btn('groupTest','开始模拟')+readout('groupResult')+'</details></fieldset>';
 let raw=await run('groups-get');if(rev!==seq)return;
 const stored=get('names',[]);
 const list=raw?raw.split('\n').map((s,i)=>({a:s.split(' '),name:stored?.[i]?.raw===s?stored[i].name:''})):[];
 const allowed=(a)=>a.length===8&&['0','1'].includes(a[0])&&['any','all','two','three','four','five'].includes(a[1])&&['yes','no'].includes(a[2])&&defs.every((d,i)=>d[1].some(o=>o[0]===a[i+3]))&&a.slice(3).filter(x=>x!=='-').length>=({two:2,three:3,four:4,five:5}[a[1]]||1);
 if(list.length>24||list.some(r=>!allowed(r.a)))throw Error('组合规则数据无效');
 $('groupForm').disabled=false;
 const read=prefix=>defs.map((d,i)=>$(prefix+i).value);
 // draw：把当前数据转换成屏幕能显示的元素。重新绘制不代表设置已经写入系统。
 function draw(){
   const root=$('groupRows');root.replaceChildren();
   list.forEach(({a,name},i)=>{
     const el=document.createElement('details'),summary=document.createElement('summary');summary.textContent=(i+1)+'. '+(name||'保护组')+(a[0]==='1'?' · 已启用':' · 已暂停');
     el.append(summary,({all:'全部',two:'至少两项',three:'至少三项',four:'至少四项',five:'五项',any:'任一'})[a[1]]+(a[2]==='yes'?'，取反':'')+'\n'+defs.map(([t,opts],j)=>a[j+3]!=='-'?t+' '+opts.find(v=>v[0]===a[j+3])[1]:'').filter(Boolean).join('\n'));
     const actions=document.createElement('div');actions.className='tool-line';
     for(const [label,op] of [['启停',()=>a[0]=a[0]==='1'?'0':'1'],['上移',()=>{if(i)list.splice(i-1,0,...list.splice(i,1))}],['复制到表单',()=>{
       $('groupName').value=name;$('groupHow').value=a[1];$('groupInvert').value=a[2];defs.forEach((d,j)=>$('gcond'+j).value=a[j+3])
     }],['删除',()=>list.splice(i,1)]]){
       const b=document.createElement('button');b.textContent=label;b.onclick=()=>{op();dirty=true;draw()};actions.append(b)
     }
     el.append(actions);root.append(el);drag10(root,el,i,(a,b)=>{list.splice(b,0,...list.splice(a,1));dirty=true;draw()})
   })
   bulk30(root,list,draw,0,false)
 }
 draw();
 for(const id of ['groupOff','groupOn'])bind(id,()=>{list.forEach(x=>x.a[0]=id==='groupOn'?'1':'0');dirty=true;draw()});
 bind('groupAdd',()=>{
   const a=['1',$('groupHow').value,$('groupInvert').value,...read('gcond')];
   if(!allowed(a)||list.length>=24)throw Error('条件数量不足或已达到 24 组上限');
   list.push({a,name:$('groupName').value.trim()});dirty=true;draw();message('已添加，保存全部后生效')
 });
 bind('groupSave',async()=>{
   if(!confirm('保存并启用所选规则？调试可能断开。'))return;
   const next=list.map(r=>r.a.join(' ')).join('\n');
   if(await run('groups-get')!==raw||rev!==seq||next!==list.map(r=>r.a.join(' ')).join('\n'))throw Error('配置已变化，请重新打开');
   if(await run('groups-set '+list.map(r=>r.a.join(' ')).join(' '))!=='OK'||await run('groups-get')!==next)throw Error('保存未确认');
   raw=next;if(rev!==seq||next!==list.map(r=>r.a.join(' ')).join('\n'))return;dirty=false;save('names',list.map(r=>({raw:r.a.join(' '),name:r.name})));message('组合保护已保存','groups')
 });
 bind('groupTest',async()=>{
   const a=read('gtest');
   if(!allowed(['1','all','no',...a]))throw Error('至少选择一个模拟值');
   const result=await run('groups-test '+a.join(' '));
   $('groupResult').textContent=result==='0'?'未命中':result==='unknown'?'缺少读数，按保护处理':result==='invalid'?'规则损坏':'命中第 '+result+' 组'
 })
}
function appGroups(){
 const box=$('appGroups');
 let records=get('appGroups',[]);
 if(!Array.isArray(records))records=[];
 records=records.filter(r=>r&&typeof r.name==='string'&&Array.isArray(r.apps)&&r.apps.every(p=>typeof p==='string'&&/^[A-Za-z0-9_]+(\.[A-Za-z0-9_]+)+$/.test(p))).slice(0,24);
 // draw：把当前数据转换成屏幕能显示的元素。重新绘制不代表设置已经写入系统。
 function draw(){
   box.replaceChildren();
   records.forEach((r,i)=>{
     const row=document.createElement('div');row.className='tool-line';const name=document.createElement('span');name.textContent=r.name+' ('+r.apps.length+')';row.append(name);
     for(const label of ['加入','移出','删除']){
       const b=document.createElement('button');b.textContent=label;
       b.onclick=async()=>{
         if(label==='删除'){if(confirm('仅删除本地分组？')){records.splice(i,1);save('appGroups',records);draw()}return}
         const list=api.apps();if(!list)return api.toast('请先刷新应用列表');
         const next=new Set(list);r.apps.forEach(p=>label==='加入'?next.add(p):next.delete(p));
         if(!confirm('将分组'+label+'当前保护名单？\n'+list.length+' → '+next.size+' 个包。名单按包名全局生效。'))return;
         b.disabled=true;try{await api.replaceApps(next)}finally{b.disabled=false}
       };
       row.append(b)
     }
     box.append(row)
   })
 }
 $('saveAppsGroup').onclick=()=>{
   const apps=api.apps();
   if(!apps?.length||records.length>=24)return api.toast('请选择应用，最多保存 24 组');
   const name=prompt('保存当前已选名单为本地分组')?.trim().slice(0,24);
   if(name){records.push({name,apps});save('appGroups',records);draw()}
 };
 draw()
}
// journal：按事件记录的位置读取或更新历史，记录过去发生的事情并不会让手机再次执行它。
async function journal(box){
 box.innerHTML=field('sourceLog','记录来源',[['global-log','全局日志'],['faults','故障现场'],['events','执行历史'],['links','连接记录']])+
 field('classLog','筛选',[['','全部'],['issue','异常'],['MANUAL','手动'],['WATCH','监听'],['VERIFY','纠正'],['WIFI','无线']])+
 '<input type="search" placeholder="查找关键词" id="queryLog">'+line(btn('reloadLog','刷新'),btn('autoLog','每 5 秒刷新'),btn('copyLog','复制筛选结果'))+
 note('最多查看最近 250 行全局日志或 20 条故障现场。离开本页或进入后台即停止刷新。复制前请检查隐私信息。')+
 '<div class="readout" id="logView"></div><h3>调试时长统计</h3>'+field('dayRange','最近天数',ranges([1,7,14,30]))+readout('dayView');
 let data=[],daily=[],version=0,lastRaw=null,filterFrame=0;
 const issue=/failed|error|denied|retry=[1-9]|unknown|mismatch|switch_changed|异常|失败/i;
 // render：把当前数据转换成屏幕能显示的元素。重新绘制不代表设置已经写入系统。
 function render(){
   const key=$('queryLog').value.toLowerCase(),type=$('classLog').value;
   const frag=document.createDocumentFragment();
   for(const line of data){
     if(!line.toLowerCase().includes(key)||(type==='issue'?!issue.test(line):!line.includes(type)))continue;
     const el=document.createElement('div');el.textContent=line;if(issue.test(line))el.className='sxBad';frag.append(el);
   }
   if(!frag.childNodes.length)frag.append('没有匹配记录');
   $('logView').replaceChildren(frag)
 }
 // draw：把当前数据转换成屏幕能显示的元素。重新绘制不代表设置已经写入系统。
 function draw(){
   const start=new Date();start.setDate(start.getDate()+1-Number($('dayRange').value));start.setHours(0,0,0,0);
   const view=$('dayView');view.replaceChildren();
   let total=0;
   for(const l of daily){
     const m=/^(\d{4})(\d\d)(\d\d) (\d+) (\d+)$/.exec(l);
     if(!m||new Date(+m[1],+m[2]-1,+m[3])<start)continue;
     const bar=document.createElement('progress');bar.max=Math.max(1,+m[5]);bar.value=+m[4];total+=+m[4];
     view.append(m[2]+'/'+m[3]+' · '+Math.floor(m[4]/60)+' 分钟 ',bar,document.createElement('br'));
   }
   view.prepend(view.childElementCount?'已记录 '+Math.floor(total/60)+' 分钟\n':'暂无统计，请在环境与熄屏中开启。')
 }
 const token=seq;
 // read：从已有来源取得数据。空值可能意味着尚未配置，也可能是来源暂时不可用。
 async function read(){
   const v=++version,id=$('sourceLog').value;
   if(!['global-log','faults','events','links'].includes(id))return;
   const raw=await run(id);
   if(v!==version||token!==seq||document.hidden)return;
   if(lastRaw===id+'|'+raw)return;lastRaw=id+'|'+raw;
   data=raw.split('\n').filter(Boolean).map(s=>s.replace(/^(\d{10})(?=[ |])/,(_,t)=>new Date(+t*1000).toLocaleString())).reverse();render()
 }
 bind('reloadLog',read);$('sourceLog').onchange=()=>$('reloadLog').click();$('classLog').onchange=render;$('queryLog').oninput=()=>{if(!filterFrame)filterFrame=requestAnimationFrame(()=>{filterFrame=0;if(seq===token)render()})};
 bind('copyLog',async()=>{await navigator.clipboard.writeText($('logView').innerText);message('已复制')});
 bind('autoLog',()=>{
  if(clock)pause();else{clock=setInterval(()=>{if(active==='journal'&&!document.hidden)$('reloadLog').click()},5000);$('autoLog').textContent='停止刷新'}
 });
 $('dayRange').onchange=draw;
 await read();if(token!==seq)return;daily=(await run('time-report')).split('\n').reverse();if(token===seq)draw()
}
function pause(){clearInterval(clock);if($('portRun'))$('portRun').disabled=false;clock=0;if($('autoLog'))$('autoLog').textContent='每 5 秒刷新'}
const layoutFields=[
 ['radius','圆角',4,36,20,'px'],['gap','卡片间隔',4,26,12,'px'],['line','文字行高',12,20,15,''],['stroke','图标线宽',10,30,18,''],
 ['shadow','阴影强度',0,30,6,''],['border','边框宽度',0,3,0,'px'],['edge','卡片内边距',10,28,16,'px']
];
const ids=['stUsb','stAdb','stDev','stWatch','stDaemon','stInte','stUsbMode'];
const buttons=Array.from(menu.querySelectorAll('button[data-feature]'));
let order=get('order',[]),pins=get('pins',null);
if(!Array.isArray(order))order=[];
if(!Array.isArray(pins)){pins=[];try{const old=Store11.getItem('adb.pinned.feature');if(old)pins.push(old)}catch(_){}}
function place(){
 buttons.forEach((b,i)=>{
   const k=b.dataset.feature,rank=order.indexOf(k);
   const pinned=pins.includes(k),pos=String((pinned?-100:0)+(rank<0?i+20:rank)),mark=b.querySelector('.pinMark');if(b.style.order!==pos)b.style.order=pos;if(mark.hidden===pinned)mark.hidden=!pinned
 });
 $('featurePin').textContent=pins.includes(active)?'取消置顶':'置顶'
}
const cards8={quickCard:'快捷操作',sessionPanel:'本次连接',quickPanel:'模块快捷操作',eventPanel:'执行记录',overview12:'状态摘要',tools12:'常用入口'};
function widgets12(){
 if($('overview12'))return;
 $('pageHome').insertAdjacentHTML('beforeend','<details class="card tools" id="overview12"><summary>状态摘要</summary><p></p></details><details class="card tools" id="tools12"><summary>常用入口</summary>'+line(btn('events12','事件与兼容'),btn('rules12','场景试算'),btn('recover12','配置恢复'))+'</details>');
 const mirror=()=>{if($('overview12').open)$('overview12').querySelector('p').textContent=['stUsb','stAdb','stWatch','stUsbMode'].map((id,n)=>['USB','调试','监听','模式'][n]+' '+$(id).textContent).join(' · ')};
 const observer=new MutationObserver(mirror);
 $('overview12').ontoggle=()=>{observer.disconnect();if($('overview12').open){mirror();for(const id of ['stUsb','stAdb','stWatch','stUsbMode'])observer.observe($(id),{childList:true,subtree:true,characterData:true})}};
 for(const [id,target] of [['events12','feeds11'],['rules12','studio11'],['recover12','history9']])$(id).onclick=()=>jump12(target)
}
function jump12(target){
 document.querySelector('[data-page="functions"]').click();
 requestAnimationFrame(()=>menu.querySelector('[data-feature="'+target+'"]')?.click())
}
function layoutCards8(v){
 widgets12();
 if(!v.widgets12){v.hiddenCards=[...(Array.isArray(v.hiddenCards)?v.hiddenCards:[]),'overview12','tools12'];v.widgets12=true}
 const list=[...new Set([...(Array.isArray(v.cards)?v.cards:[]),...Object.keys(cards8)])].filter(k=>Object.hasOwnProperty.call(cards8,k));
 let anchor=$('forceBanner');
 for(const k of list){
   const el=$(k);if(anchor.nextElementSibling!==el)anchor.after(el);anchor=el;
   el.classList.toggle('card8Hidden',Array.isArray(v.hiddenCards)&&v.hiddenCards.includes(k))
 }
 return list
}
function applyLook(v){
 const root=document.documentElement;
 root.classList.toggle('sxCustom',!!v.on);
 for(const [key,title,min,max,def,unit] of layoutFields){
   const n=Number(v[key]??def);if(n>=min&&n<=max)root.style.setProperty('--sx-'+key,(unit?n:key==='shadow'?n/100:n/10)+unit)
 }
 root.classList.toggle('sxHigh',!!v.high);
 root.classList.toggle('sxTouch',!!v.touch);
 root.classList.toggle('sxPull',!!v.pull);
 root.dataset.gestureDistance=String(Math.max(45,Math.min(140,+v.distance||70)));
 root.classList.toggle('sxColor',!!v.color);
 root.classList.toggle('sxAuto',!!v.auto);
 root.classList.toggle('sxSpeak',!!v.speak);
 $('decisionText').setAttribute('aria-live',v.speak?'polite':'off');
 root.classList.toggle('sxNoLabels',!!v.labels);
 root.classList.toggle('sxNoMovement',!!v.still);
 ids.forEach(id=>$(id).parentElement.classList.toggle('sxHide',!!v[id]));
 if(Array.isArray(v.status))ids.forEach(id=>$(id).parentElement.style.order=String(v.status.indexOf(id)));
}
function layout(box){
 const storedLook=get('look',{});const v=storedLook&&typeof storedLook==='object'&&!Array.isArray(storedLook)?storedLook:{};
 box.innerHTML='<h3>外观微调</h3>'+note('拖动实时预览，松手保存。双击滑块恢复该项默认值。')+
 [['on','启用卡片微调'],['high','高对比度'],['still','减少动态效果'],['labels','隐藏导航文字'],['touch','增大触控区域'],['pull','首页下拉刷新'],['color','状态增加下划线'],['speak','读屏时播报规则变化'],['auto','性能不足时简化玻璃']].map(([k,t])=>'<label class="sx">'+t+'<input type="checkbox" id="sx'+k+'"></label>').join('')+
 layoutFields.map(([k,t,min,max,d])=>'<label class="sx">'+t+'<input type="range" id="sx'+k+'" min="'+min+'" max="'+max+'" value="'+d+'"></label>').join('')+
 '<label class="sx">横滑触发距离<input id="gesture8" type="range" min="45" max="140" step="5"></label><h3>首页卡片</h3><div id="cards8"></div><h3>首页状态</h3>'+note('取消勾选即可隐藏，告警仍然显示。各区域内独立排序。')+'<div id="sxStates"></div><h3>功能顺序</h3>'+note('可在各功能内多选置顶。')+'<div id="sxOrder"></div>'+line(btn('resetLook','重置本页'),btn('perfTest','测 90 帧'))+readout('perfResult')+line(btn('perfClear','清空测试记录'))+readout('perfHistory');
 function history(){const a=get('performance',[]);return Array.isArray(a)?a.filter(x=>typeof x==='string').slice(0,10):[]}
 function display(){ $('perfHistory').textContent=history().join('\n')||'暂无测试记录' }
 display();bind('perfClear',()=>{save('performance',[]);display()});
 // sync：让已有状态与最新数据保持一致，注意判断新旧结果到达的顺序。
 function sync(){applyLook(v);save('look',v)}
 $('gesture8').value=v.distance||70;$('gesture8').onchange=()=>{v.distance=+$('gesture8').value;sync()};
 // paintCards：把当前数据转换成屏幕能显示的元素。重新绘制不代表设置已经写入系统。
 function paintCards(){
   v.cards=layoutCards8(v);const root=$('cards8');root.replaceChildren();
   const hidden=new Set(Array.isArray(v.hiddenCards)?v.hiddenCards:[]);
   v.cards.forEach((k,i)=>{
     const row=document.createElement('div'),name=document.createElement('span'),toggle=document.createElement('input');
     row.className='local-entry';toggle.type='checkbox';toggle.checked=!hidden.has(k);toggle.setAttribute('aria-label',cards8[k]);name.textContent=cards8[k];
     toggle.onchange=()=>{if(toggle.checked)hidden.delete(k);else hidden.add(k);v.hiddenCards=[...hidden];layoutCards8(v);sync()};
     row.append(toggle,name);
     for(const n of [-1,1]){
       const b=document.createElement('button');b.textContent=n===1?'下移':'上移';b.disabled=!v.cards[i+n];
       b.onclick=()=>{v.cards.splice(i+n,0,...v.cards.splice(i,1));paintCards();sync()};row.append(b)
     }
     drag10(root,row,i,(a,b)=>{v.cards.splice(b,0,...v.cards.splice(a,1));paintCards();sync()});
     root.append(row)
   })
 }
 paintCards();
 for(const k of ['on','high','still','labels','touch','pull','color','speak','auto']){const el=$('sx'+k);el.checked=!!v[k];el.onchange=()=>{v[k]=el.checked;sync()}}
 for(const [k,t,min,max,d] of layoutFields){
  const el=$('sx'+k);el.value=v[k]??d;let frame=0;
  el.oninput=()=>{v[k]=+el.value;if(!frame)frame=requestAnimationFrame(()=>{frame=0;applyLook(v)})};
  el.onchange=sync;el.ondblclick=()=>{el.value=d;v[k]=d;sync()}
 }
 const normalize=(arr,keys)=>Array.from(new Set([...(Array.isArray(arr)?arr:[]),...keys])).filter(x=>keys.includes(x));
 order=normalize(order,buttons.map(b=>b.dataset.feature));
 v.status=normalize(v.status,ids);
 function show(list,target,state){
   const parent=$(target);parent.replaceChildren();
   list.forEach((k,i)=>{
    const row=document.createElement('div'),title=document.createElement('span');row.className='local-entry';
    if(state){
     const el=document.createElement('input');el.type='checkbox';el.checked=!v[k];el.onchange=()=>{v[k]=!el.checked;sync()};
     row.append(el);title.textContent=$(k).previousElementSibling?.textContent||k;
    }else title.textContent=buttons.find(b=>b.dataset.feature===k).querySelector('b').textContent;
    row.append(title);
    for(const step of [-1,1]){
     const b=document.createElement('button');b.textContent=step<0?'↑':'↓';b.disabled=!list[i+step]||(state&&$(k).parentElement.parentElement!==$(list[i+step]).parentElement.parentElement);
     b.onclick=()=>{list.splice(i+step,0,...list.splice(i,1));if(state)sync();else{save('order',order);place()}show(list,target,state)};
     row.append(b)
    }
    parent.append(row)
   })
 }
 show(order,'sxOrder',false);show(v.status,'sxStates',true);
 bind('resetLook',()=>{if(confirm('重置本页布局和置顶？')){pins=[];order=[];save('order',[]);save('pins',[]);save('look',{});ids.forEach(k=>$(k).parentElement.style.order='');applyLook({});place();layout(box)}});
 bind('perfTest',async()=>{
   const times=[],token=seq;
   const tasks=[];let observer;
   try{observer=new PerformanceObserver(items=>{tasks.push(...items.getEntries().map(x=>x.duration))});observer.observe({entryTypes:['longtask']})}catch(_){}
   try{
   for(let i=0;i<=90;i++){const t=await new Promise(requestAnimationFrame);if(token!==seq||document.hidden)return;times.push(t)}
   const gaps=times.slice(1).map((t,i)=>t-times[i]).sort((a,b)=>a-b);
   const long=tasks.length,slow=gaps.filter(n=>n>Math.max(25,gaps[44]*1.7)).length;
   const summary='中位 '+gaps[44].toFixed(1)+' ms · 慢帧 '+slow+'/90'+(window.PerformanceObserver?.supportedEntryTypes?.includes('longtask')?' · 长任务 '+long:'');
   save('performance',[new Date().toLocaleString()+' '+summary,...history()].slice(0,10));display();
   $('perfResult').textContent='帧间隔中位数 '+gaps[44].toFixed(1)+' ms · 最慢 '+gaps[89].toFixed(1)+' ms。测试期间可滑动页面。'
   }finally{if(observer)observer.disconnect()}
 })
}
const input7=(id,label,type='text',extra='')=>'<label class="sx"><span>'+label+'</span><input id="'+id+'" type="'+type+'" '+extra+'></label>';
const date7=d=>[d.getFullYear(),String(d.getMonth()+1).padStart(2,'0'),String(d.getDate()).padStart(2,'0')].join('-');
const hex7=s=>Array.from(new TextEncoder().encode(s),v=>v.toString(16).padStart(2,'0')).join('');
const title7=h=>new TextDecoder().decode(Uint8Array.from(h.match(/../g)||[],x=>parseInt(x,16)));
// check7：先判断输入或环境是否符合要求。调用者需要处理不合格的情况，不能继续当成成功。
function check7(a){
 const [on,h,d,b,e,r,day,p,u,k]=a;
 if(a.length!==10||!a.every(x=>typeof x==='string'&&/^[a-zA-Z0-9_.-]+$/.test(x))||!/^[01]$/.test(on)||!(/^(?:[a-f0-9]{2}){1,72}$/).test(h)||hex7(title7(h))!==h||!/^[1-7]{1,7}$/.test(d)||![b,e].every(x=>/^(0|[1-9]\d{0,3})$/.test(x)&&+x<1440)||!['usb','wifi','both'].includes(r)||!/^(-|20\d{6})$/.test(day)||!/^(-|[1-9]\d?|100)$/.test(p)||!/^(-|0|[1-9]\d{0,5})$/.test(u)||k.length>256||!/^(-|[a-zA-Z0-9_.]{1,160}|(?:allow|deny)-[a-zA-Z0-9_.]+(?:-[a-zA-Z0-9_.]+)*)$/.test(k))throw Error('检查场景名称、时间、电量、用户编号和包名');
 if(day!=='-'&&date7(new Date(+day.slice(0,4),+day.slice(4,6)-1,+day.slice(6))) .replace(/-/g,'')!==day)throw Error('日期无效');
 return a
}
const templates7=[
 ['夜间休息','usb',1320,420,'-'],['外出禁用无线','wifi',0,0,'-'],['低电量','usb',0,0,'20'],['维护期间关闭调试','both',0,0,'-'],['工作日保护','usb',540,1080,'-'],['无线开发时关闭有线','usb',0,0,'-'],['传输时关闭无线','wifi',0,0,'-'],['日常休息时关闭无线','wifi',1380,420,'-'],['安全 · 全天关闭','both',0,0,'-'],['开发 · 工作时间关闭无线','wifi',540,1080,'-'],['充电保护 · 低电量关闭有线','usb',0,0,'15'],['兼容 · 夜间关闭有线','usb',0,360,'-'],['省电 · 低电量关闭两项','both',0,0,'25'],['手动 · 暂停有线','usb',0,0,'-'],['排障 · 停用无线','wifi',0,0,'-']
];
async function scenarios(box){
 const rev=seq;
 box.innerHTML=note('仅在自动监听运行时执行。符合任一场景即关闭所选通道，不主动开启无线。解除限制后 USB 按原规则处理。')+
 '<fieldset disabled id="scForm"><div id="scRows"></div>'+line(btn('scSave','保存场景'),btn('scPause','全部暂停'),btn('all10','全部启用'),btn('scUndo','撤销'),btn('redo10','重做'))+
 readout('overlap10')+line(btn('apps10','核对用户应用'),btn('clean10','移除未安装项'))+readout('missing10')+'<h3 id="scHeading">新建场景</h3>'+field('scPreset','填入模板',[['','选择模板'],...templates7.map(([n],i)=>[i,n])])+input7('scName','名称','text','maxlength="24"')+
 field('scRoute','关闭范围',Object.entries(routes))+input7('scDays','星期 1 至 7','text','value="1234567" maxlength="7" inputmode="numeric"')+
 input7('scDate','指定日期（优先）','date')+input7('scStart','开始','time','value="00:00"')+input7('scEnd','结束','time','value="00:00"')+
 note('起止相同为全天。指定日期不跨到次日，跨夜会覆盖当天凌晨与晚间。下列条件可留空，填写多项时全部满足才生效。')+
 input7('scBattery','电量不高于 %','number','min="1" max="100"')+input7('scUser','前台用户编号','number','min="0"')+field('scMode','前台名单',[['deny','命中时限制'],['allow','名单以外限制']])+'<textarea id="scPackage" placeholder="包名每行一个，留空不限制包名" rows="3" maxlength="250"></textarea>'+note('同一用户的多个场景会叠加。需要区分分身时请填写对应用户编号。名单以外限制只对匹配该用户的前台生效。')+
 note('前台识别依赖系统输出，无法区分所有分屏窗口。条件缺失按保护处理。调试开关作用于整台设备。')+line(btn('scAdd','加入列表'),btn('scReset','清空表单'))+
 '<details><summary>导入与导出</summary>'+note('导入先预览，保存后替换。文本含包名及用户编号。')+'<textarea id="scText" rows="5"></textarea>'+line(btn('scExport','生成文本'),btn('scImport','载入预览'))+'</details></fieldset>'+
 '<h3>七天安排</h3>'+note('列出场景时间范围，电量和前台条件需在执行时判断。')+readout('scWeek')+
 '<h3>模拟已保存的场景和时间表</h3>'+input7('scDay','日期','date')+input7('scMinute','时间','time')+note('使用当前设备的电量与前台信息，不写系统。')+btn('scSim','模拟判定')+readout('scResult');
 let raw=await run('scenes-get');if(rev!==seq)return;
 let list=raw?raw.split('\n').map(x=>check7(x.split(' '))):[],undo=[],redo=[],edit=-1;
 const f=$('scForm'),v=id=>$(id).value,put=(id,x)=>$(id).value=x;
 const today=new Date();put('scDay',date7(today));put('scMinute',fmt(today.getHours()*60+today.getMinutes()));
 f.disabled=false;
 const reset=()=>{edit=-1;put('scMode','deny');for(const id of ['scName','scDate','scPackage','scUser','scBattery','scPreset'])put(id,'');put('scDays','1234567');put('scStart','00:00');put('scEnd','00:00');put('scRoute','usb');$('scHeading').textContent='新建场景';$('scAdd').textContent='加入列表'};
 function change(fn){redo=[];undo.push(JSON.stringify(list));if(undo.length>20)undo.shift();fn();dirty=true;reset();draw()}
 function fill(a,i){
   edit=i;put('scName',title7(a[1]));put('scDays',a[2]);put('scStart',fmt(+a[3]));put('scEnd',fmt(+a[4]));put('scRoute',a[5]);put('scDate',a[6]==='-'?'':a[6].replace(/^(....)(..)(..)$/,'$1-$2-$3'));
   ['scBattery','scUser'].forEach((k,j)=>put(k,a[j+7]==='-'?'':a[j+7]));
   put('scMode',a[9].startsWith('allow-')?'allow':'deny');put('scPackage',a[9]==='-'?'':a[9].replace(/^(allow|deny)-/,'').split('-').join('\n'));
   $('scAdd').textContent=i<0?'加入列表':'更新列表';$('scHeading').textContent=i<0?'新建场景':'编辑第 '+(i+1)+' 项';$('scHeading').scrollIntoView({block:'center'})
 }
 const times=a=>a[3]===a[4]?'全天':fmt(+a[3])+'–'+(+a[3]>+a[4]?(a[6]==='-'?'次日':'同日凌晨 '):'')+fmt(+a[4]);
 // draw：把当前数据转换成屏幕能显示的元素。重新绘制不代表设置已经写入系统。
 function draw(){
   const root=$('scRows');root.replaceChildren();$('scUndo').disabled=!undo.length;
   $('redo10').disabled=!redo.length;
   const same=[];
   for(let i=0;i<list.length;i++)for(let j=0;j<i;j++){
     const a=list[i],b=list[j];if(a[1]===b[1])same.push('同名 '+(j+1)+' / '+(i+1));
     if(a[0]+b[0]==='11'&&a.slice(2).join(' ')===b.slice(2).join(' '))same.push('重复限制 '+(j+1)+' / '+(i+1))
   }
   $('overlap10').textContent=same.slice(0,12).join(' · ');
   if(!list.length)root.textContent='还没有场景';
   list.forEach((a,i)=>{
    const el=document.createElement('details'),summary=document.createElement('summary');
    summary.textContent=(i+1)+'. '+title7(a[1])+' · '+(a[0]==='1'?routes[a[5]]:'已暂停');
    const info=document.createElement('p');info.className='row-desc';info.textContent=[a[6]==='-'?'周 '+a[2]:a[6],times(a),...a.slice(7).map((x,j)=>x==='-'?'':['≤ '+x+'%','用户 '+x,x.replace(/^allow-/,'名单外 ').replace(/^deny-/,'命中 ').replace(/-/g,'、')][j])].filter(Boolean).join(' · ');
    el.append(summary,info);const actions=document.createElement('div');actions.className='tool-line';
    for(const [name,fn] of [['启停',()=>change(()=>a[0]=a[0]==='1'?'0':'1')],['编辑',()=>fill(a,i)],['复制',()=>fill(a,-1)],['上移',()=>i&&change(()=>list.splice(i-1,0,...list.splice(i,1)))],['删除',()=>change(()=>list.splice(i,1))]]){
      const b=document.createElement('button');b.type='button';b.textContent=name;b.onclick=fn;actions.append(b)
    }
    el.append(actions);root.append(el);drag10(root,el,i,(a,b)=>change(()=>list.splice(b,0,...list.splice(a,1))))
   });
   bulk30(root,list,draw,0,edit>=0,change);
   $('scWeek').textContent=Array.from({length:7},(_,i)=>{
     const d=new Date();d.setDate(d.getDate()+i);const day=date7(d),w=d.getDay()||7;
     const entries=[];
     for(const a of list){
       if(a[0]!=='1')continue;
       const name=title7(a[1])+' '+routes[a[5]]+' ';
       if(a[6]==='-'?a[2].includes(String(w)):a[6]===day.replace(/-/g,''))entries.push(name+times(a));
       else if(a[6]==='-'&&+a[3]>+a[4]&&+a[4]&&a[2].includes(String(w===1?7:w-1)))entries.push(name+'至 '+fmt(+a[4]))
     }
     return day.slice(5)+'  '+(entries.join('、')||'无')
   }).join('\n')
 }
 draw();
 $('scPreset').onchange=()=>{if(v('scPreset')==='')return;const [n,r,b,e,p]=templates7[+v('scPreset')];fill(['1',hex7(n),n==='工作日保护'?'12345':'1234567',b,e,r,'-',p,'-','-'],-1)};
 bind('scReset',reset);
 bind('scPause',()=>change(()=>list.forEach(a=>a[0]='0')));
 bind('all10',()=>change(()=>list.forEach(x=>x[0]='1')));
 bind('redo10',()=>{if(redo.length){undo.push(JSON.stringify(list));list=JSON.parse(redo.pop());dirty=true;reset();draw()}});
 // installed：准备运行所需的状态或连接。重复初始化时要留意是否产生了重复监听。
 async function installed(clean){
 const uid=v('scUser'),before=v('scPackage');
 if(!/^(0|[1-9]\d{0,5})$/.test(uid))throw Error('请先填写前台用户编号');
 const pkgs=new Set((await run('packages-user '+uid)).split('\n').filter(s=>/^[a-zA-Z0-9_.]+$/.test(s)));
 if(seq!==rev||uid!==v('scUser')||before!==v('scPackage'))return;
 if(!pkgs.has('android'))throw Error('应用列表不完整，已停止清理');
 const lines=before.split('\n').map(s=>s.trim()).filter(Boolean),miss=lines.filter(k=>!pkgs.has(k)),keep=lines.filter(k=>pkgs.has(k));
 $('missing10').textContent='用户 '+uid+' · 可见 '+pkgs.size+' 项 · 未找到 '+(miss.join('、')||'无');
 if(clean&&miss.length&&keep.length&&confirm('从表单移除这些包名？保存场景后生效。')){put('scPackage',keep.join('\n'));dirty=true}
 if(clean&&!keep.length)message('清空名单会改变规则范围，请手动确认')
 }
 bind('apps10',()=>installed(false));bind('clean10',()=>installed(true));
 bind('scUndo',()=>{if(undo.length){redo.push(JSON.stringify(list));list=JSON.parse(undo.pop());dirty=true;reset();draw()}});
 bind('scAdd',()=>{
   if(list.length>=24&&edit<0)throw Error('最多 24 项');
   const packages=[...new Set(v('scPackage').trim().split(/\s+/).filter(Boolean))];
   if(packages.some(x=>!/^[A-Za-z0-9_.]+$/.test(x)))throw Error('包名只能使用字母、数字、下划线和点');
   if(!packages.length&&v('scMode')==='allow')throw Error('请填写至少一个允许的包名');
   const item=check7([edit<0?'1':list[edit][0],hex7(v('scName').trim()),v('scDays'),String(minutes(v('scStart'))),String(minutes(v('scEnd'))),v('scRoute'),v('scDate').replace(/-/g,'')||'-',...['scBattery','scUser'].map(k=>v(k).trim()||'-'),packages.length?v('scMode')+'-'+packages.join('-'):'-']);
   change(()=>{if(edit<0)list.push(item);else list[edit]=item});message('列表已更新，请保存')
 });
 bind('scExport',()=>{put('scText',JSON.stringify({version:1,scenes:list}));$('scText').select()});
 bind('scImport',()=>{
  if(v('scText').length>32000)throw Error('文件过大');
  const obj=JSON.parse(v('scText'));if(obj?.version!==1||!Array.isArray(obj.scenes)||obj.scenes.length>24)throw Error('格式错误');
  const validated=obj.scenes.map(a=>check7(a));change(()=>list=validated);message('已载入 '+list.length+' 项，保存后生效')
 });
 bind('scSave',async()=>{
   if(!confirm('替换已存场景？可能断开调试。'))return;
   f.disabled=true;
   try{
    const next=list.map(a=>a.join(' ')).join('\n');
    if(await run('scenes-get')!==raw||seq!==rev)throw Error('页面或配置已变化，请重新打开');
    if(await run('scenes-set '+list.flat().join(' '))!=='OK'||await run('scenes-get')!==next)throw Error('未确认保存结果');
    if(seq!==rev)return;
    raw=next;dirty=false;message('场景已保存');api.refresh()
   }finally{f.disabled=false}
 });
 bind('scSim',async()=>{
   const date=v('scDay'),m=minutes(v('scMinute'));
   if(!/^20\d\d-\d\d-\d\d$/.test(date)||!Number.isInteger(m))throw Error('请选择日期时间');
   const data=api.parse(await run('scenes-test '+(new Date(date+'T12:00:00').getDay()||7)+' '+m+' '+date.replace(/-/g,'')));
   if(seq!==rev)return;if(!/^[01]{2}$/.test(data.USB+data.WIFI))throw Error('未取得判定');
   $('scResult').textContent='限制有线 '+(data.USB==='1'?'是':'否')+' · 限制无线 '+(data.WIFI==='1'?'是':'否')+'\n命中场景 '+(data.MATCH==='0'?'无':data.MATCH.replace(/,$/,''))+' · 缺少读数 '+(data.UNKNOWN==='0'?'无':data.UNKNOWN.replace(/,$/,''))
 })
}
async function notices(box){
 const rev=seq;
 box.innerHTML='<fieldset id="notifyForm" disabled>'+field('noticeMode','提醒方式',[['off','关闭'],['local','仅消息中心'],['system','尝试系统通知']])+field('noticeClass','记录范围',[['all','全部'],['fault','异常'],['usb','连接和规则']])+input7('quietFrom','静默开始','time')+input7('quietTo','静默结束','time')+note('同一时刻表示不静默。系统通知最多每分钟一条，权限不足时保留本地记录。测试提醒属于连接类。')+line(btn('noticeSave','保存设置'),btn('noticeTry','测试已保存设置'))+'</fieldset><h3>最近 80 条</h3>'+line(btn('noticeRead','刷新'),btn('noticeEmpty','清空'))+readout('noticeList');
 const f=$('notifyForm');
 const a=(await run('alerts-get')).split(' ');if(rev!==seq)return;
 $('noticeMode').value=a[0];$('noticeClass').value=a[1];$('quietFrom').value=fmt(+a[2]);$('quietTo').value=fmt(+a[3]);f.disabled=false;f.onchange=()=>dirty=true;
 // read：从已有来源取得数据。空值可能意味着尚未配置，也可能是来源暂时不可用。
 async function read(){
  const s=await run('inbox');if(rev!==seq)return;
  $('noticeList').textContent=s.split('\n').reverse().map(l=>l==='local'?'上次系统通知未送出，已转本地':l==='sent'?'上次通知命令已接受，是否显示由系统决定':l.replace(/^(\d+) (usb|fault) /,(_,t,k)=>new Date(t*1000).toLocaleString()+(k==='usb'?' · ':' · 异常 · '))).join('\n')||'暂无记录'
 }
 bind('noticeSave',async()=>{
  const args=[$('noticeMode').value,$('noticeClass').value,minutes($('quietFrom').value),minutes($('quietTo').value)].join(' ');
  if(!/^(off|local|system) (all|usb|fault) \d+ \d+$/.test(args))throw Error('检查时间');
  f.disabled=true;try{
   if(await run('alerts-set '+args)!=='OK'||await run('alerts-get')!==args)throw Error('未确认保存结果');
   if(rev===seq){dirty=false;message('提醒设置已保存')}
  }finally{f.disabled=false}
 });
 bind('noticeTry',async()=>{await run('alerts-test');await read()});
 bind('noticeRead',read);bind('noticeEmpty',async()=>{if(confirm('清空提醒记录？')){await run('inbox-clear');await read()}});
 await read()
}

async function limits(box){
 const rev=seq,keys=['低电量限制 (%)','恢复电量 (%)','过热限制 (℃)','降温恢复 (℃)','主用户首次解锁前限制','系统省电时限制','勿扰时限制','电池健康非正常时限制','接口潮湿或无法判断时限制','拔线后尝试关闭开发者选项','记录会话报告','飞行模式时限制','退出应用保护后等待 (秒)','自动开启次数','自动开启冷却 (秒)'];
 const defaults=keys.map(()=>0).join(' ');
 box.innerHTML=note('限 USB 自动化，总开关开启后运行。传感器条件缺少读数时按保护处理。请先去「本机检查」核实接口，尤其是潮湿检测。')+
 '<fieldset disabled id="limitForm"><h3>触发与恢复</h3>'+note('电量和温度各填两个值，两个都填 0 关闭。电量恢复值更高，温度恢复值更低。温度只读取电池节点。')+
 keys.map((k,i)=>(i===4?'<h3>系统条件</h3>':i===12?'<h3>执行策略</h3>':'')+(i===13?field('lim13',k,[[0,'不限制'],[1,'每次连接一次'],[2,'每天一次'],[3,'每次开机一次']]):i>=4&&i<12?field('lim'+i,k,flag):input7('lim'+i,k,'number','min="0" max="'+(i===12?300:i<2?100:60)+'"'))).join('')+
 note('次数只统计普通自动开启成功，不延迟关闭。应用保护等待 0–300 秒，冷却 0–60 秒。首次解锁指 Android 用户 0。开发者选项只在已确认 USB 关闭、仍断线且无线未占用时尝试关闭。系统查询会增加开销。')+
 line(btn('limSave','保存策略'),btn('limDefault','加载默认'))+'</fieldset><h3>连接结束报告</h3>'+note('开启后最多保留 40 条。时长按监听器观察到的状态估算，重启监听会中断记录。三十秒内连续三次断开可触发异常提醒。')+line(btn('reportRead','读取记录'),btn('reportCopy','复制报告'),btn('reportClear','清空'))+readout('reportView');
 const f=$('limitForm');
 function display(a){a.split(' ').forEach((x,i)=>{if(i<15)$('lim'+i).value=x})}
 let raw=await run('limits-get');if(seq!==rev)return;display(raw);f.disabled=false;f.oninput=()=>dirty=true;
 bind('limDefault',()=>{display(defaults);dirty=true});
 bind('limSave',async()=>{
   const a=keys.map((_,i)=>$('lim'+i).value);
   if(a.some(x=>!/^(0|[1-9]\d{0,2})$/.test(x))||+a[12]>300||+a[14]>60)throw Error('请检查整数和等待时间');
   const [b,r,t,h]=a.map(Number);
   if((b||r)&&!(b>0&&b<r&&r<=100))throw Error('恢复电量须大于低电量限制');
   if((t||h)&&!(h>=20&&h<t&&t<=60))throw Error('恢复温度须至少 20℃，且低于过热限制（最高 60℃）');
   if(!confirm('确定保存？保护生效可能断开调试。'))return;
   const next=a.join(' ');f.disabled=true;
   try{
     if(await run('limits-get')!==raw||rev!==seq)throw Error('配置已变化，需要重新载入');
     if(await run('limits-set '+next)!=='OK'||await run('limits-get')!==next)throw Error('保存未确认');
     if(seq===rev){raw=next;dirty=false;message('执行策略已保存');api.refresh()}
   }finally{f.disabled=false}
 });
 bind('reportRead',async()=>{
   const s=await run('reports');if(rev!==seq)return;
   $('reportView').textContent=s.split('\n').reverse().filter(x=>/^\d+( \d+){4}$/.test(x)).map(x=>{
     const [when,d,live,changes,fails]=x.split(' ').map(Number);
     return new Date(when*1000).toLocaleString()+' → '+new Date((when+d)*1000).toLocaleTimeString()+'\n连接 '+d+' 秒 · 调试约 '+live+' 秒 · 变化 '+changes+' 次 · 失败 '+fails+' 次'
   }).join('\n\n')||'暂无报告'
 });
 bind('reportCopy',async()=>{if(!$('reportView').textContent)throw Error('请先读取记录');await navigator.clipboard.writeText($('reportView').textContent);message('已复制')});
 bind('reportClear',async()=>{if(confirm('清空连接报告？')&&await run('reports-clear')==='OK'&&seq===rev)$('reportView').textContent='已清空'})
}
async function inspector(box){
 const rev=seq;
 box.innerHTML=note('只检查本机开关、属性与最近一次裁决。端口配置不代表端口正在监听。系统未提供的数据标为未知。')+
 line(btn('inspectRead','重新检查'),btn('inspectCopy','复制报告'),btn('inspectUsers','查询用户编号'),btn('resetReader','重测读取接口'))+readout('inspectTips')+readout('inspectRaw')+readout('inspectIds')+
 '<details><summary>本机检查历史</summary>'+note('最多保存 12 次检查摘要。仅在进入本页或手动刷新时更新。')+readout('inspectHistory')+btn('inspectClear','清除历史')+'</details>'+
 '<details><summary>常见问题与排查顺序</summary>'+note('拔线后仍显示开启时，先检查总开关、手动接管、关闭延迟和回读结果。查看运行中心的 adbd 与无线状态，再看故障现场。无线占用时不要强停共享进程。')+note('插线后没有自动开启时，检查安全锁、命中规则、连接类型、次数上限和首次解锁状态。识别受限的设备可关闭不适用的传感器条件。')+note('系统通知受管理器权限和系统限制，失败时可切换为本地提醒。关掉自动监听后后台规则、报告和自动纠正暂停。')+'</details>';
 const labels={READER:'当前首选读取接口',VERSION:'模块版本',FREE_KB:'数据区可用 KB',MODULE_PATH:'模块路径',BOOT:'启动完成',DEBUGGABLE:'系统调试构建',SECURE:'授权验证属性',USB:'有线连接',ADB:'USB 调试',WIFI:'无线调试',DEV:'开发者选项',ADB_SERVICE:'adbd',MODE:'当前 USB 模式',DEFAULT_MODE:'默认 USB 模式',TCP:'TCP 配置',TLS:'TLS 配置',PERSIST_TCP:'持久 TCP 配置',WATER_SUPPORTED:'发现潮湿检测节点',LAST_RULE:'最近规则',VERIFY:'回读结果',TARGET:'目标',EVENTS:'事件次数',TIMERS:'计时唤醒',SCENES:'命中场景',MISSING:'条件缺失',NESTED:'嵌套条件'};
 // load：从已有来源取得数据。空值可能意味着尚未配置，也可能是来源暂时不可用。
 async function load(){
  const raw=await run('local-check');if(rev!==seq)return;
  const k=api.parse(raw),hints=[];
   if(!k.VERSION||(k.VERSION!==VERSION13&&k.VERSION!=='v'+VERSION13))hints.push('模块和界面版本未确认一致，建议重新打开管理器');
  if(k.USB==='0'&&k.ADB==='1')hints.push('拔线后仍开启，检查手动接管与关闭规则');
  if(k.ADB==='0'&&k.ADB_SERVICE==='running')hints.push(k.WIFI==='1'?'无线调试可能正在使用 adbd':'进程仍运行，请确认其他调试用途');
  if(k.SECURE==='0'||k.DEBUGGABLE==='1')hints.push('系统调试属性较宽松，请核对授权设置');
  if(+k.TCP>0||+k.PERSIST_TCP>0)hints.push('检测到传统网络调试配置');
  if(k.VERIFY==='failed')hints.push('最近回读失败，请检查故障现场');
  if(k.FREE_KB&&+k.FREE_KB<10240)hints.push('数据分区可用空间不足 10 MiB');
  const summary=hints.join('；')||'当前可读取字段未发现上述异常';
  $('inspectTips').textContent=summary;
  $('inspectRaw').textContent=Object.keys(labels).map(x=>labels[x]+'  '+(k[x]||'未知')).join('\n');
  const old=get('checks8',[]),history=[new Date().toLocaleString()+' '+summary,...(Array.isArray(old)?old:[])].slice(0,12);
  $('inspectHistory').textContent=history.join('\n');try{save('checks8',history)}catch(_){}
 }
 bind('inspectRead',load);
 bind('resetReader',async()=>{if(await run('reader-reset')==='OK'&&rev===seq)await load()});
 bind('inspectCopy',async()=>{await navigator.clipboard.writeText($('inspectTips').textContent+'\n'+$('inspectRaw').textContent);message('已复制报告')});
 bind('inspectClear',()=>{save('checks8',[]);$('inspectHistory').textContent=''});
 bind('inspectUsers',async()=>{const ids=(await run('users-list')).split('\n').filter(s=>/^\d+$/.test(s));if(seq===rev)$('inspectIds').textContent=ids.length?'可见用户编号 '+ids.join('、'):'系统未返回用户编号'});
 await load()
}

async function nested(box){
 const rev=seq;
 const options=[['r','解除延迟（秒）'],['d','持续满足（秒）'],['and','同时满足'],['or','任一满足'],['not','取反'],['p','电量不高于 (%)'],['t','温度不低于 (℃)'],['charging','正在充电或已充满'],['wireless','无线供电'],['data','数据连接'],['charger','充电器'],['unknown','连接类型未知'],['app','前台命中应用保护名单'],['wlan','存在 Wi-Fi 网络'],['cell','存在移动网络'],['vpn','存在 VPN 网络'],['hotspot','热点开启'],['dev','开发者选项已开'],['flight','飞行模式'],['saver','省电模式'],['dnd','勿扰模式'],['locked','锁屏']];
 const names=Object.fromEntries(options);
 const arity=t=>t==='and'||t==='or'?2:t==='not'||t==='d'||t==='r'?1:0;
 const num=(x,low,high)=>Number.isInteger(+x)&&+x>=low&&+x<=high&&String(+x)===x;
 function tree(raw){
  const stack=[];
  for(const token of raw.split(' ')){
    const k=/^[ptdr]\d+$/.test(token)?token[0]:token,n=arity(k);
    if(!Object.prototype.hasOwnProperty.call(names,k)||stack.length<n||((k==='d'||k==='r')&&!num(token.slice(1),1,3600))||(k==='p'&&!num(token.slice(1),0,100))||(k==='t'&&!num(token.slice(1),30,60)))throw Error('条件格式错误');
    stack.push({token,children:n?stack.splice(-n):[]})
  }
  if(stack.length!==1||raw.split(' ').length>63)throw Error('最多 63 个节点，请检查条件结构');
  return stack[0]
 }
 const flatten=o=>[...o.children.flatMap(flatten),o.token];
 box.innerHTML=note('选择「持续满足」或「解除延迟」可给任意子树加 1–3600 秒延迟，试算初始时延迟尚未到期。命中时禁止 USB 调试。条件可嵌套，其他保护仍独立生效。最终结果未知时也会禁止开启。')+
 '<fieldset disabled id="treeForm">'+field('treeEnabled','嵌套保护',flag)+
 line(btn('treeExample','填入示例'),btn('treeUndo','撤销'),btn('treeRedo','重做'))+
 '<div id="treeRows"></div>'+readout('treePreview')+btn('treeSave','保存条件')+'</fieldset>'+
 '<h3>试算当前编辑内容</h3>'+note('试算不改变手机状态。电量和温度留空表示未知。')+
 input7('treeP','电量 (%)','number','min="0" max="100"')+input7('treeT','电池温度 (℃)','number','min="30" max="60"')+
 field('treeCharging','充电状态',[['-','未知'],[0,'未充电'],[1,'充电']])+field('treeLink','连接类型',[['-','缺读数'],['data','数据'],['charger','充电器'],['unknown','类型未知']])+field('treeWifi','无线供电',[['-','未知'],[0,'否'],[1,'是']])+btn('treeRun','试算')+readout('treeResult');
 let original=await run('nested-get');if(seq!==rev)return;
 const demo='p20 t40 or charging not and';
 let root=tree(original==='off'?demo:original),past=[],future=[];
 const form=$('treeForm');form.disabled=false;$('treeEnabled').value=original==='off'?'0':'1';$('treeEnabled').onchange=()=>dirty=true;
 function show(o){
  const t=o.token,k=/^[ptdr]\d/.test(t)?t[0]:t;
  return o.children.length===2?'('+show(o.children[0])+(k==='or'?' 或 ':' 且 ')+show(o.children[1])+')':k==='r'?'解除延迟 '+t.slice(1)+' 秒 ('+show(o.children[0])+')':k==='d'?'持续 '+t.slice(1)+' 秒 ('+show(o.children[0])+')':k==='not'?'非('+show(o.children[0])+')':names[k]+t.slice(k.length)
 }
 // draw：把当前数据转换成屏幕能显示的元素。重新绘制不代表设置已经写入系统。
 function draw(){
   const rows=$('treeRows');rows.replaceChildren();
   function row(o,depth){
     const k=/^[ptdr]\d/.test(o.token)?o.token[0]:o.token;
     const div=document.createElement('div');div.className='tool-line';div.style.marginInlineStart=Math.min(depth*12,60)+'px';
     const label=document.createElement('span');label.textContent=depth?'↳ '+depth:'根';div.append(label);
     const sel=document.createElement('select');sel.setAttribute('aria-label','第 '+depth+' 层条件');
     for(const [t,n] of options)sel.add(new Option(n,t));sel.value=k;
     sel.onchange=()=>change(()=>{
       const t=sel.value;o.token=t==='r'?'r30':t==='d'?'d30':t==='p'?'p20':t==='t'?'t40':t;
       o.children=o.children.slice(0,arity(t));
       while(o.children.length<arity(t))o.children.push(tree(o.children.length?'charging':'p20'))
     });div.append(sel);
     if(k==='p'||k==='t'||k==='d'||k==='r'){
       const value=document.createElement('input');value.type='number';value.min=(k==='d'||k==='r')?1:k==='p'?0:30;value.max=(k==='d'||k==='r')?3600:k==='p'?100:60;value.value=o.token.slice(1);value.style.width='76px';value.setAttribute('aria-label',names[k]);
       value.onchange=()=>change(()=>o.token=k+value.value);div.append(value)
     }
     rows.append(div);o.children.forEach(c=>row(c,depth+1))
   }
   row(root,0);$('treePreview').textContent=show(root);$('treeUndo').disabled=!past.length;$('treeRedo').disabled=!future.length;$('treeResult').textContent=''
 }
 function change(fn){
   const before=flatten(root).join(' ');
   try{fn();root=tree(flatten(root).join(' '));past.push(before);if(past.length>32)past.shift();future=[];dirty=true;message('修改后请保存')}
   catch(e){root=tree(before);message(e.message)}
   draw()
 }
 draw();bind('treeExample',()=>change(()=>root=tree(demo)));
 for(const [id,undo] of [['treeUndo',true],['treeRedo',false]])bind(id,()=>{const a=undo?past:future,b=undo?future:past;if(!a.length)return;b.push(flatten(root).join(' '));root=tree(a.pop());dirty=true;draw()});
 bind('treeRun',async()=>{
   const p=$('treeP').value,t=$('treeT').value;
   if((p&&!num(p,0,100))||(t&&!num(t,30,60)))throw Error('请检查电量和温度范围');
   const args=[p||'-',t||'-',$('treeCharging').value,$('treeLink').value,$('treeWifi').value,...flatten(root)];
   if(args.some(x=>/[^a-z0-9-]/.test(x)))throw Error('参数无效');
   const x=await run('nested-test '+args.join(' '));
   if(rev===seq)$('treeResult').textContent=({0:'未命中',1:'命中，限制 USB',x:'结果未知，按保护处理'})[x]||'未确认'
 });
 bind('treeSave',async()=>{
   const next=$('treeEnabled').value==='1'?flatten(root).join(' '):'off';
   if(!confirm(next==='off'?'关闭并清除嵌套表达式？':'应用后可能断开 USB 调试，继续吗？'))return;
   form.disabled=true;
   try{
    if(await run('nested-get')!==original||rev!==seq)throw Error('配置已变化，请重新进入');
    if(await run('nested-set '+next)!=='OK'||await run('nested-get')!==next)throw Error('保存未确认');
    if(rev!==seq)return;original=next;dirty=false;message('已保存');api.refresh()
   }finally{form.disabled=false}
 })
}
async function vault8(data,pw,decode=false){
 const c=window.crypto;
 if(!c?.subtle)throw Error('当前 WebView 缺少加密接口，无法处理加密档案');
 if(pw.length<10||pw.length>256)throw Error('密码长度须为 10 至 256 个字符');
 const enc=new TextEncoder(),un=s=>Uint8Array.from(atob(s),x=>x.charCodeAt(0)),b64=a=>{let s='';for(let i=0;i<a.length;i+=8192)s+=String.fromCharCode(...a.subarray(i,i+8192));return btoa(s)};
 const salt=decode?un(data.salt):c.getRandomValues(new Uint8Array(16)),iv=decode?un(data.iv):c.getRandomValues(new Uint8Array(12));
 if(salt.length!==16||iv.length!==12)throw Error('加密档案格式无效');
 const base=await c.subtle.importKey('raw',enc.encode(pw),'PBKDF2',false,['deriveKey']);
 const key=await c.subtle.deriveKey({name:'PBKDF2',hash:'SHA-256',iterations:600000,salt},base,{name:'AES-GCM',length:256},false,['encrypt','decrypt']);
 const params={name:'AES-GCM',iv,additionalData:enc.encode('adb-vault-1')};
 if(decode){
   try{return JSON.parse(new TextDecoder().decode(await c.subtle.decrypt(params,key,un(data.body))))}
   catch(_){throw Error('密码错误或档案已损坏')}
 }
 const body=new Uint8Array(await c.subtle.encrypt(params,key,enc.encode(JSON.stringify(data))));
 return {format:'adb-vault-1',salt:b64(salt),iv:b64(iv),body:b64(body)}
}

async function migration(box){
 const rev=seq;
 box.innerHTML=note('包含安全与省电、时间表、组合保护、场景、提醒、嵌套条件、执行策略和动作链。合并基础配置请用设置中的整合加密备份。文本可能包含网络名、应用包名，勿公开。')+
 input7('device7','档案名称','text','maxlength="36" placeholder="例如 一加 · 日常"')+
 line(btn('saveDevice','存为本机档案'),btn('exportDevice','生成备份文本'))+readout('deviceRows')+
 input7('vaultPass','加密档案密码','password','autocomplete="new-password" maxlength="256"')+line(btn('vaultExport','生成加密文本'))+note('密码至少 10 位。加密仅适用于此按钮生成的文本。本机档案、恢复点和普通文本仍为明文。导入加密文本时填写密码后校验。')+
 '<textarea id="migrate7" rows="6" placeholder="粘贴备份或选择本机档案"></textarea>'+
 line(btn('checkDevice','校验并比较'),btn('applyDevice','恢复高级配置'))+readout('deviceResult')+note('恢复前自动备份当前八项。应用时会覆盖八项设置，可能断开调试。档案最多保留 10 份，存放在本管理器的 WebUI 本地存储。');
 const names=['安全与省电','时间表','组合保护','场景','提醒','嵌套条件','执行策略','动作链'],area=$('migrate7'),result=$('deviceResult'),apply=$('applyDevice');
 let snap,verified;apply.disabled=true;
 const reset=()=>{$('merge28')?.remove();apply.disabled=true;verified=null;result.textContent=''};
 area.oninput=reset;
 const records=()=>{const v=get('profiles7',[]);return Array.isArray(v)?v.filter(x=>typeof x?.name==='string'&&Array.isArray(x.parts)).slice(0,10):[]};
 // draw：把当前数据转换成屏幕能显示的元素。重新绘制不代表设置已经写入系统。
 function draw(){
  const root=$('deviceRows');root.replaceChildren();
  records().forEach((x,i)=>{
   const b=document.createElement('button'),d=document.createElement('button'),row=document.createElement('div');
   row.className='tool-line';b.textContent=x.name+' · '+new Date(x.time).toLocaleString();d.textContent='删除';
   b.onclick=()=>{reset();area.value=JSON.stringify(x)};
   d.onclick=()=>{if(confirm('删除此本机档案？')){save('profiles7',records().filter((_,j)=>j!==i));draw()}};
   const auto=document.createElement('button');auto.textContent='设为本机默认';
   auto.onclick=async()=>{try{const model=api.parse(await run('perf-status')).MODEL;if(!model)throw Error('机型不可用');save('model10.'+model,x.time);message('下次打开本页时自动选择，恢复前可核对差异')}catch(e){message(e.message)}};
   row.append(b,auto,d);root.append(row)
  })
 }
 draw();
 if(records().length)run('perf-status').then(info=>{
  const model=api.parse(info).MODEL,preferred=model&&get('model10.'+model,0);
  const x=records().find(x=>x.time===preferred);
  if(seq===rev&&!area.value&&x){area.value=JSON.stringify(x);message('已选择本机默认档案，校验后可恢复')}
 }).catch(()=>{});
 async function current(){
   const parts=[];
   for(const key of ['suite','windows','groups','scenes','alerts','nested','limits','chains']){
     if(seq!==rev)throw Error('页面已切换');
     parts.push((await run(key+'-get')).replace(/\n/g,' '))
   }
   return parts
 }
  function pack(parts,name){return {format:'adb-advanced-2',source:VERSION13,name:name||'本机',time:Date.now(),parts}}
 function args(parts){
   if(!Array.isArray(parts)||parts.length!==8||parts.some(x=>typeof x!=='string'||x.length>11500||/[^A-Za-z0-9_. -]/.test(x)))throw Error('数据格式无效');
   return parts.map(x=>"'"+x+"'").join(' ')
 }
 const storeProfile=x=>{save('profiles7',[x,...records()].slice(0,10));draw()};
 bind('saveDevice',async()=>{const x=pack(await current(),$('device7').value.trim());if(rev===seq){storeProfile(x);message('档案已保存')}});
 bind('exportDevice',async()=>{const x=pack(await current(),$('device7').value.trim());if(seq!==rev)return;reset();area.value=JSON.stringify(x);area.select()});
 const pass=$('vaultPass');
 if(!window.crypto?.subtle){$('vaultExport').disabled=true;pass.disabled=true;pass.placeholder='WebView 不支持加密'}
 bind('vaultExport',async()=>{
  const password=pass.value;pass.value='';reset();area.value='';
  const data=pack(await current(),$('device7').value.trim());
  const locked=await vault8(data,password);if(rev!==seq)return;
  reset();area.value=JSON.stringify(locked);area.select();message('已生成加密文本')
 });
 bind('checkDevice',async()=>{
   reset();const text=area.value;if(text.length>50000)throw Error('内容过长');
   let x=JSON.parse(text);
   if(x?.format==='adb-vault-1'){const pw=pass.value;pass.value='';x=await vault8(x,pw,true)}
   if(seq!==rev||text!==area.value)return;
   if(x?.format==='adb-advanced-1'&&Array.isArray(x.parts)&&x.parts.length===5)x.parts.push(await run('nested-get'),await run('limits-get'));
   else if(x?.format!=='adb-advanced-2')throw Error('格式不识别');
   if(Array.isArray(x.parts)&&x.parts.length===7)x.parts.push((await run('chains-get')).replace(/\n/g,' '));
   if(await run('profile-check '+args(x.parts))!=='OK')throw Error('模块校验失败');
   const old=await current();if(text!==area.value||rev!==seq)return;
   $('merge28')?.remove();
   const choices=document.createElement('div');choices.id='merge28';result.after(choices);
   const changed=names.map((_,i)=>i).filter(i=>old[i]!==x.parts[i]);
   const pick=new Set(changed),parts29=x.parts.slice();snap=old;
   const labels29={0:fields.map(v=>v?.[0]||'可信网络'),4:['方式','类别','静默开始','静默结束'],6:['低电量','恢复电量','过热','降温恢复','首次解锁','省电模式','勿扰','电池健康','接口潮湿','拔线关开发者选项','会话报告','飞行模式','恢复延迟','次数上限','冷却']};
   // preview：把当前数据转换成屏幕能显示的元素。重新绘制不代表设置已经写入系统。
   function preview(){
     verified=old.map((v,i)=>pick.has(i)?parts29[i]:v);
     result.textContent=pick.size?'将覆盖 '+Array.from(pick,i=>names[i]).join('、'):'与当前设置相同';
     apply.disabled=!pick.size
   }
   for(const i of changed){
     const label=document.createElement('label'),tick=document.createElement('input');
     tick.type='checkbox';tick.checked=true;tick.onchange=()=>{tick.checked?pick.add(i):pick.delete(i);preview()};
     label.append(tick,document.createTextNode(names[i]));choices.append(label);
     const details=document.createElement('details'),summary=document.createElement('summary'),pre=document.createElement('pre');
     summary.textContent='比较 '+names[i];pre.textContent='本机\n'+(old[i]||'—')+'\n备份\n'+(x.parts[i]||'—');pre.className='out27';
     details.append(summary,pre);choices.append(details);
     const sep=' ',left=old[i].split(sep),right=x.parts[i].split(sep);
     const schema={
       1:['星期','开始','结束','通道'],
       2:['启用','组合方式','取反','电量','温度','电池状态','连接类型','无线供电'],
       3:['启用','名称','星期','开始','结束','通道','日期','电量','用户','应用'],
       7:['触发条件','启用','冷却','频率','动作']
     }[i];
     const names29=labels29[i]||(schema&&old[i]&&x.parts[i]&&right.length%schema.length===0?
       right.map((_,j)=>names[i]+' '+(1+Math.floor(j/schema.length))+' · '+schema[j%schema.length]):null);
     if(schema&&left.length===right.length)summary.textContent+=' · 按位置匹配';
     if(schema&&old[i]&&x.parts[i]&&left.length!==right.length&&left.length%schema.length===0&&right.length%schema.length===0){
       const chunks=a=>Array.from({length:a.length/schema.length},(_,j)=>a.slice(j*schema.length,(j+1)*schema.length).join(' '));
       const local=chunks(left),imported=chunks(right),all=Array.from(new Set([...imported,...local]));
       const toggles=[];
       const sync=()=>{
         parts29[i]=all.filter((_,j)=>toggles[j].checked).join(' ');
         tick.checked=parts29[i]!==old[i];tick.indeterminate=tick.checked&&parts29[i]!==x.parts[i];
         tick.checked?pick.add(i):pick.delete(i);preview()
       };
       summary.textContent+=' · 勾选保留项，备份优先';
       for(const row of all){
         const f=document.createElement('label'),input=document.createElement('input');
         input.type='checkbox';input.checked=imported.includes(row);input.onchange=sync;toggles.push(input);
         f.append(input,document.createTextNode((imported.includes(row)?'备份 ':'本机 ')+row));details.insertBefore(f,pre)
       }
       tick.onchange=()=>{const base=tick.checked?imported:local;toggles.forEach((el,j)=>el.checked=base.includes(all[j]));parts29[i]=base.join(' ');tick.checked?pick.add(i):pick.delete(i);preview()}
     }
     if(i===5&&old[i]&&x.parts[i]&&old[i]!=='off'&&x.parts[i]!=='off'){
       const mode=document.createElement('select');
       for(const [value,label] of [['','替换'],['and','同时满足'],['or','任一满足']])mode.add(new Option(label,value));
       mode.onchange=()=>{
         const value=mode.value?[old[i],x.parts[i],mode.value].join(' '):x.parts[i];
         if(value.split(' ').length>63){mode.value='';parts29[i]=x.parts[i];message('合并后超过 63 个节点，已恢复替换方式')}
         else parts29[i]=value;
         tick.checked=true;pick.add(i);preview()
       };
       details.insertBefore(mode,pre)
     }
     if(names29&&left.length===right.length&&left.length===names29.length){
       const controls=[];
       const sync=()=>{parts29[i]=right.map((v,j)=>controls[j]&&!controls[j].checked?left[j]:v).join(sep);
         tick.checked=parts29[i]!==old[i];tick.indeterminate=tick.checked&&parts29[i]!==x.parts[i];
         tick.checked?pick.add(i):pick.delete(i);preview()};
       right.forEach((v,j)=>{
         if(v===left[j])return;
         const f=document.createElement('label'),input=document.createElement('input');
         input.type='checkbox';input.checked=true;input.onchange=sync;controls[j]=input;
         f.append(input,document.createTextNode(names29[j]+(i===0&&j===6?' · 已变更':' · '+left[j]+' → '+v)));details.insertBefore(f,pre)
       });
       tick.onchange=()=>{controls.forEach(el=>el.checked=tick.checked);sync()}
     }
   }
   preview();
 });
 apply.onclick=async()=>{
   if(!verified||!confirm('保存恢复点并覆盖上述设置？只导入可信备份。'))return;
   const values=verified,source=area.value;apply.disabled=true;
   const locked28=Array.from(document.querySelectorAll('#merge28 input,#merge28 select'));
   locked28.forEach(el=>el.disabled=true);area.readOnly=true;
   try{
     const now=await current();
     if(source!==area.value||verified!==values||seq!==rev||JSON.stringify(snap)!==JSON.stringify(now))throw Error('配置变化，请重新比较');
     if(await run('profile-check '+args(values))!=='OK'||verified!==values||seq!==rev||source!==area.value)throw Error('请重新校验所选组合');
     storeProfile(pack(now,'恢复前'));
     if(await run('profile-apply '+args(values))!=='OK')throw Error('恢复未确认，请检查实际状态');
     const after=await current();
     if(JSON.stringify(after)!==JSON.stringify(values))throw Error('回读不一致，请核实或选择恢复前档案');
     reset();result.textContent='已恢复并回读确认';api.refresh()
   }catch(e){reset();result.textContent=e.message}
   finally{area.readOnly=false;locked28.forEach(el=>el.disabled=false)}
 }
}
async function ports(box){
 const rev=seq;
 box.innerHTML=note('按需读取 USB、供电和 Type-C 节点。连续检测每两秒采样一次，最多 30 次，离开后停止。不读取设备序列号。')+
 line(btn('portOnce','单次读取'),btn('portRun','连续检测'),btn('portStop','停止'))+readout('portValue')+
 '<canvas id="portPlot" width="640" height="160" style="width:100%" aria-label="电池估算功率曲线"></canvas>'+readout('portSummary')+readout('portDetail');
 const samples=[];let busy=false;
 const klass={'01':'音频','03':'人机输入','08':'存储','09':'集线器','0e':'视频','ff':'厂商接口'};
 const stop=()=>{clearInterval(clock);clock=0;if(rev===seq)$('portRun').disabled=false};
 async function poll(){
   if(busy||rev!==seq||document.hidden)return;
   busy=true;
   try{
    const raw=await run('port-read');if(rev!==seq||document.hidden)return;
    const data=api.parse(raw),numeric=k=>/^-?\d+$/.test(data[k])?Number(data[k]):NaN;
    const volt=numeric('battery/voltage_now'),amp=numeric('battery/current_now'),temp=numeric('battery/temp');
    const power=volt>1000000&&volt<25000000&&Math.abs(amp)<50000000?Math.abs(volt*amp)/1e12:NaN;
    const link=data.CABLE==='1'?'已连接':data.CABLE==='0'?'未连接':'未知';
    $('portValue').textContent=link+' · 电池温度 '+(Number.isFinite(temp)?(temp/10).toFixed(1)+' ℃':'未知')+' · 电池端估算 '+(Number.isFinite(power)?power.toFixed(2)+' W':'未知');
    samples.push({link,power,t:Date.now()});if(samples.length>30)samples.shift();
    const plot=$('portPlot'),ctx=plot.getContext('2d'),high=Math.max(1,...samples.map(s=>s.power||0));ctx.clearRect(0,0,640,160);ctx.beginPath();ctx.strokeStyle='#528bcb';ctx.lineWidth=4;
    let prev=false;
    samples.forEach(({power},i)=>{if(!Number.isFinite(power)){prev=false;return}const x=6+628*i/29,y=152-power/high*144;if(prev)ctx.lineTo(x,y);else ctx.moveTo(x,y);prev=true});ctx.stroke();
    $('portSummary').textContent=samples.length+' 个样本 · 状态变化 '+samples.filter((s,i)=>i&&s.link!==samples[i-1].link).length+' 次。按 µV、µA 估算电池端功率绝对值，不代表充电器输出。缺失读数留空。';
    $('portDetail').textContent=raw.split('\n').map(l=>l.startsWith('CLASS=')?'USB 接口 · '+(klass[l.slice(6).toLowerCase()]||l.slice(6)):l).join('\n');
    if(samples.length===30)stop()
   }finally{busy=false}
 }
 bind('portOnce',poll);
 $('portStop').onclick=stop;
 $('portRun').onclick=()=>{stop();samples.length=0;$('portRun').disabled=true;const step=()=>poll().catch(e=>{stop();message(e.message,'ports')});clock=setInterval(step,2000);step()};
 await poll()
}

function extras7(){
 const root=document.documentElement;
 if((navigator.deviceMemory&&navigator.deviceMemory<=3)||(navigator.hardwareConcurrency&&navigator.hardwareConcurrency<=4))root.classList.add('sxSlow');
 try{
   let burst=0,last=0;
   const observer=new PerformanceObserver(records=>{
     if(document.hidden||!root.classList.contains('sxAuto'))return;
     for(const t of records.getEntries()){
       burst=t.startTime-last<3000?burst+1:1;last=t.startTime;
       if(burst>=3){root.classList.add('sxSlow');observer.disconnect();break}
     }
   });
   if(PerformanceObserver.supportedEntryTypes.includes('longtask'))observer.observe({entryTypes:['longtask']})
 }catch(_){}
 const find=$('featureFind'),history=document.createElement('div');history.className='tool-line';find.after(history);
 function list(){const entries=get('recentSearch',[]);return Array.isArray(entries)?entries.filter(x=>typeof x==='string').slice(0,5):[]}
 // draw：把当前数据转换成屏幕能显示的元素。重新绘制不代表设置已经写入系统。
 function draw(){
   history.replaceChildren();const entries=list();history.hidden=!entries.length;
   for(const item of entries){
     const b=document.createElement('button');b.textContent=item;b.onclick=()=>{find.value=item;find.dispatchEvent(new Event('input'))};history.append(b)
   }
   if(entries.length){const b=document.createElement('button');b.textContent='清空历史';b.onclick=()=>{save('recentSearch',[]);draw()};history.append(b)}
 }
 draw();menu.addEventListener('click',e=>{
   const q=find.value.trim();if(!q||q.length>36||!e.target.closest('[data-feature]'))return;
   try{save('recentSearch',[q,...list().filter(x=>x!==q)].slice(0,5));draw()}catch(_){}
 });
}
// parseUsers10：把存储或传输用的文本还原成程序可以处理的值。遇到错误格式需要保留失败结果。
function parseUsers10(text){
 if(typeof text!=='string'||text.length>34000)throw Error('用户规则无效');
 const rows=text?text.split('\n').map(l=>l.split(' ')):[];
 if(rows.length>16||new Set(rows.map(r=>r[0])).size!==rows.length||rows.some(r=>r.length!==3||!/^(0|[1-9]\d{0,5})$/.test(r[0])||!['usb','both','wifi'].includes(r[1])||r[2].length>2048||!/^(-|(?:allow|deny)-[a-zA-Z0-9_.]+(?:-[a-zA-Z0-9_.]+)*)$/.test(r[2])))throw Error('请检查用户和应用名单');
 return rows
}
async function people10(box){
 const rev=seq;
 let raw=await run('userguard-get'),rows=parseUsers10(raw);
 const ids=(await run('users-list')).split('\n').filter(v=>/^\d{1,6}$/.test(v));
 if(rev!==seq)return;
 box.innerHTML=note('按前台用户分别保存规则。切换前台后自动匹配。系统调试开关仍由整台设备共享。无法识别用户时采取保守限制。')+readout('peopleRows')+
 input7('uid10','用户编号','number','min="0" max="999999"')+line(btn('loadUser10','读取该用户'),btn('listUser10','查看已安装应用'))+
 field('route10','禁止开启的通道',[['off','移除该用户规则'],['usb','USB 调试'],['wifi','无线调试'],['both','两者']])+
 field('match10','限制条件',[['all','该用户的所有应用'],['allow','名单以外'],['deny','命中名单']])+
 '<textarea id="pkgs10" rows="4" placeholder="每行一个包名"></textarea>'+line(btn('saveUser10','保存该用户规则'))+
 '<input type="search" class="app-search" id="q10" placeholder="筛选可见包名"><div id="pick10" class="tool-line"></div>';
 let pkgs=[],loaded='';
 const uid=()=>{const n=$('uid10').value;if(!/^(0|[1-9]\d{0,5})$/.test(n))throw Error('用户编号无效');return n};
 // load：从已有来源取得数据。空值可能意味着尚未配置，也可能是来源暂时不可用。
 function load(){
   loaded=uid();pkgs=[];$('pick10').replaceChildren();$('q10').value='';
   const r=rows.find(x=>x[0]===loaded),xs=r&&r[2]!=='-'?r[2].split('-'):['all'];
   $('route10').value=r?r[1]:'off';$('match10').value=xs.shift();$('pkgs10').value=xs.join('\n');
   $('peopleRows').textContent='可见用户 '+ids.join('、')+'\n已有独立规则 '+(rows.map(r=>r[0]).join('、')||'无');dirty=false
 }
 $('uid10').value=ids[0]||'0';load();
 // draw：把当前数据转换成屏幕能显示的元素。重新绘制不代表设置已经写入系统。
 function draw(){
  const root=$('pick10'),q=$('q10').value.trim().toLowerCase();root.replaceChildren();
  for(const pkg of pkgs.filter(v=>v.toLowerCase().includes(q)).slice(0,40)){
   const b=document.createElement('button');b.textContent=pkg;b.style.overflowWrap='anywhere';
   b.onclick=()=>{const list=new Set($('pkgs10').value.split('\n').filter(Boolean));if(list.has(pkg))list.delete(pkg);else list.add(pkg);$('pkgs10').value=[...list].join('\n');dirty=true};root.append(b)
  }
 }
 $('q10').oninput=draw;
 $('uid10').oninput=()=>{pkgs=[];$('pick10').replaceChildren();$('pkgs10').value='';$('route10').value='off';$('match10').value='all';loaded='';dirty=false};
 for(const id of ['route10','match10','pkgs10'])$(id).oninput=()=>dirty=true;
 bind('loadUser10',load);
 bind('listUser10',async()=>{const n=uid();if(n!==loaded)throw Error('请先读取该用户');const v=await run('packages-user '+n);if(rev!==seq||n!==loaded)return;pkgs=v.split('\n').filter(k=>/^[a-zA-Z0-9_.]+$/.test(k)).sort();draw();message('可见 '+pkgs.length+' 项，最多展示前 40 个匹配项')});
 bind('saveUser10',async()=>{
  const n=uid(),r=$('route10').value,k=$('match10').value;
  if(n!==loaded)throw Error('请先读取该用户');
  const pk=[...new Set($('pkgs10').value.trim().split(/\s+/).filter(Boolean))];
  if(pk.some(x=>!/^[a-zA-Z0-9_.]+$/.test(x)))throw Error('无效包名');
  const next=rows.filter(x=>x[0]!==n);if(r!=='off')next.push([n,r,k==='all'?'-':k+'-'+pk.join('-')]);
  const text=next.map(a=>a.join(' ')).join('\n');parseUsers10(text);
  if(!confirm('确认更新用户 '+n+' 的限制？可能断开调试。'))return;
  if(await run('userguard-get')!==raw||seq!==rev)throw Error('配置变化，请重新打开');
  if(await run('userguard-set '+text.replace(/\n/g,' '))!=='OK'||await run('userguard-get')!==text)throw Error('未能确认更新');
  if(seq===rev){raw=text;rows=next;load();message('已保存并回读')}
 })
}

async function signals(box){
 const rev=seq;
 box.innerHTML=note('自动监听开启时生效。仅在拔线、USB 调试已关且确认无线未使用时，尝试关闭开发者选项。部分系统关闭开发者选项会重置其他设置。')+
 field('protect10','断线时纠正开发者选项',flag)+field('rss10','监听内存增长提醒（KB）',ranges([0,1024,2048,4096,8192,16384]))+
 line(btn('save10','保存保护'),btn('inspect10','检查系统信号'),btn('repair10','修复并复查'))+readout('sense10')+
 note('内存检查最多每五分钟一次，默认关闭。网络信息是系统报告的可见传输类型，无法证明某个应用的实际路由。')+
 '<h3>排查建议</h3>'+readout('tips10');
 $('save10').disabled=true;
 const m=await run('monitor-get');if(rev!==seq)return;
 const [p,r]=m.split(' ');$('protect10').value=p;$('rss10').value=r;$('save10').disabled=false;
 bind('save10',async()=>{
 const value=$('protect10').value+' '+$('rss10').value;
 if(!/^[01] (0|1024|2048|4096|8192|16384)$/.test(value))throw Error('请选择有效参数');
 if(value.startsWith('1')&&!confirm('断线后会尝试关闭开发者选项。确认开启？'))return;
 if(await run('monitor-set '+value)!=='OK'||await run('monitor-get')!==value)throw Error('保存未确认');message('已保存','signals')});
 bind('repair10',async()=>{
  if(!confirm('检查并修复主配置，重置读取接口，重新启动自动监听？会中断临时会话。'))return;
  const out=$('sense10'),lines=[];
  for(const k of ['restore-save','config-repair','reader-reset','restart-watcher','watcher-check','local-check']){
    if(rev!==seq)return;
    lines.push(k+' · '+(await run(k)));out.textContent=lines.join('\n')
  }
 });
 bind('inspect10',async()=>{
 const d=api.parse(await run('sensors'));if(seq!==rev)return;
 const labels={vpn:'VPN',cell:'移动网络',wlan:'无线局域网',hotspot:'热点',dev:'开发者选项',flight:'飞行模式',saver:'省电',dnd:'勿扰'};
 $('sense10').textContent=Object.keys(labels).map(k=>labels[k]+' · '+({1:'是',0:'否'}[d[k]]||'无法读取')).join('\n')+'\n'+(d.BRAND||'未知')+' · API '+(d.BUILD||'?')+' · 用户 '+(d.USER||'?')+' · 有监听记录的天数 '+(d.DAYS||0);
 const brand=String(d.BRAND).toLowerCase();
 $('tips10').textContent=(/xiaomi|redmi|poco/.test(brand)?'检查开发者选项里的 USB 调试和 USB 调试（安全设置），两项用途不同。':/oppo|realme|oneplus/.test(brand)?'检查系统的 USB 默认配置和连接时弹出的用途选择。观察拔线后调试开关有无被重新打开。':/samsung/.test(brand)?'检查自动拦截器是否限制 USB 命令。无需为了测试降低系统防护。':'检查系统开发者选项、USB 连接提示及数据线是否支持传输。')+'\n若事件监听反复退出，在运行模式中试用兼容模式，再查看全局日志。';
 })
}
function sandbox10(box){
 box.innerHTML=note('模拟演示 · 不读写系统。仅演算当前选择的条件，便于检查场景冲突与故障。')+
 field('simCable','连接',[[1,'已连接'],[0,'未连接']])+field('simRule','插入自动开启',flag)+field('simGuard','安全限制',flag)+field('simRadio','无线调试占用',flag)+field('simFailure','模拟故障',[['none','正常'],['deny','设置写入被拒绝'],['stale','回读不一致'],['loss','事件丢失']])+readout('simOut');
 const draw=()=>{const cable=$('simCable').value==='1',guard=$('simGuard').value==='1',auto=$('simRule').value==='1',wifi=$('simRadio').value==='1';
 const reason=guard?'安全限制优先，要求关闭':!cable?'已断线，按拔线关闭处理':auto?'插线且允许，要求开启':'未启用插线开启，保持原状';
 $('simOut').textContent='模拟结果 · '+reason+'\n'+(guard&&auto&&cable?'开启请求与保护冲突，保护优先。\n':'')+(wifi?'保留共享 adbd。\n':'')+({none:'',deny:'记录失败，检查权限。',stale:'有限重试后复核系统开关。',loss:'等待兜底检查，不假定操作成功。'}[$('simFailure').value])};
 box.onchange=draw;draw()
}
function drag10(parent,node,index,move){
 node.draggable=true;
 const handle=document.createElement('span');handle.className='grip11';handle.textContent='⠿';handle.setAttribute('aria-hidden','true');
 (node.querySelector('summary')||node).prepend(handle);
 let target=-1;
 const clear=()=>{for(const child of parent.children)child.classList.remove('drop11')};
 handle.onpointerdown=e=>{e.stopPropagation();e.preventDefault();handle.setPointerCapture(e.pointerId);target=-1};
 handle.onpointermove=e=>{
   if(!handle.hasPointerCapture(e.pointerId))return;
   const point=document.elementFromPoint(e.clientX,e.clientY);
   const idx=Array.from(parent.children).findIndex(child=>child.contains(point));
   if(idx===target)return;clear();target=idx;
   if(idx!==-1&&idx!==index)parent.children[idx].classList.add('drop11')
 };
 handle.onclick=e=>{e.preventDefault();e.stopPropagation()};
 handle.onpointerup=()=>{clear();if(target!==-1&&index!==target)move(index,target);target=-1};
 handle.onpointercancel=()=>{target=-1;clear()};
 node.ondragstart=e=>{parent.dragIndex=index;e.dataTransfer.effectAllowed='move'};
 node.ondragover=e=>e.preventDefault();
 node.ondrop=e=>{e.preventDefault();const n=parent.dragIndex;parent.dragIndex=null;if(Number.isInteger(n)&&n!==index)move(n,index)};
 node.ondragend=()=>parent.dragIndex=null
}
const keys10=['suite','windows','groups','scenes','alerts','nested','limits','chains'];
// export10：处理某一时刻的数据副本，便于之后对照。副本可能含设备设置，分享前先检查。
async function export10(){
 const out=[];
 for(const k of keys10)out.push((await run(k+'-get')).replace(/\n/g,' '));
 const cal=await run('calendar-get');
 const x={parts:out,timings:(await run('timings-get')).replace(/\n/g,' '),monitor:await run('monitor-get'),users:await run('userguard-get'),env:await run('env-get'),priority:await run('order-get'),shortcut:await run('shortcut-get'),calendar:cal?cal.split('\n').map(v=>v.replace(' ',':')).join(' '):''};
 await import10(x,false);return x
}
async function import10(x,apply){
 if(!x||!Array.isArray(x.parts)||x.parts.length!==8||x.parts.some(s=>typeof s!=='string'||s.length>11500||/[^A-Za-z0-9_. -]/.test(s))||typeof x.monitor!=='string'||!/^[01] (0|1024|2048|4096|8192|16384)$/.test(x.monitor))throw Error('高级设置格式错误');
 parseUsers10(x.users);
 const extra=[x.monitor,x.users.replace(/\n/g,' '),x.env,x.priority,x.shortcut,x.calendar];if(x.timings!==undefined)extra.push(x.timings);
 if(extra.some(t=>typeof t!=='string'||t.length>34000||/[^A-Za-z0-9_.: -]/.test(t)))throw Error('附加规则格式无效');
 const args=[...x.parts,...extra].map(s=>"'"+s+"'").join(' ');
 if(args.length>90000)throw Error('档案过大，请分项恢复');
 if(await run((apply?'profile-apply ':'profile-check ')+args)!=='OK')throw Error('高级配置未通过校验或写入失败');
}

const modes9=[['normal','标准'],['readonly','只读'],['observe','仅记录'],['manual','手动'],['safe','安全'],['compat','兼容'],['diagnostic','诊断'],['eco','省电'],['maintenance','维护'],['demo','演示']];
async function operation(box){
 const rev=seq,m=await run('mode-get');if(seq!==rev)return;
 box.innerHTML=field('m9','运行模式',modes9)+note('切换前请结束临时会话和无线定时。只读和演示暂停自动控制，仅记录保留监听。')+readout('hint9')+line(btn('switch9','应用模式'),btn('observe9','读取观察记录'))+readout('records9');
 box.insertAdjacentHTML('beforeend',line(btn('isolate14',window.isolated14?'退出隔离演示':'进入隔离演示'))+note('独立演示只使用当前页面内存，刷新会清空模拟更改。后台真实规则继续执行，不会暂停设备监听。'));
 bind('isolate14',()=>{sessionStorage.setItem('isolated14',window.isolated14?'0':'1');location.reload()});
 const sel=$('m9');sel.value=m;
 sel.onchange=()=>{$('hint9').textContent=['按现有规则执行','禁止控制与配置写入','记录插拔和开关变化，不改系统设置','暂停监听，允许手动操作','监听生效时保持 USB 调试关闭','跳过合并事件监听','增加诊断日志','延长兜底检查间隔','暂停监听，限制开启操作','首页模拟插拔、无线、锁屏和失败。其他页面为实况只读'][sel.selectedIndex]||'未识别模式，请重新选择'};
 sel.onchange();
 bind('switch9',async()=>{const v=sel.value;if(!modes9.some(x=>x[0]===v)||!confirm('切换模式会改变自动控制，继续？'))return;
 if(await run('mode-set '+v)!==v)throw Error('请重新检查模式');demoView11(v==='demo');message('已切换','operation');api.refresh()});
 bind('observe9',async()=>{const out=$('records9');out.textContent=(await run('observations'))||'暂无记录'});
}
async function flows(box){
 const rev=seq;let raw=await run('chains-get');if(seq!==rev)return;
 const triggers=[['plug','插线'],['unplug','拔线'],['blocked','被拦截'],['corrected','已纠正'],['failed','执行失败'],['expired','到期'],['developer','开发者选项变化'],['radio','无线调试变化']];
 const sc=await run('scenes-get');if(rev!==seq)return;
 const sceneKeys=new Set((sc?sc.split('\n'):[]).map(r=>check7(r.split(' '))[1]));
 for(const r of raw.split('\n'))if(/^scene(?:[a-f0-9]{2}){1,72} /.test(r))sceneKeys.add(r.split(' ')[0].slice(5));
 for(const h of sceneKeys)triggers.push(['scene'+h,'进入场景 · '+title7(h).replace(/[<>&]/g,'')]);
 const actions=[['','跳过'],['log','记日志'],['alert','提醒'],['snapshot','保存现场'],['wifi','关闭无线调试'],['lock','锁定 USB'],['stop','停止后续链']];
 const sets=[triggers,[[1,'开启'],[0,'关闭']],ranges([0,10,30,60,300,900]),[['always','每次'],['plug','每次连接'],['boot','每次开机'],['day','每天']]];
 const rows=raw?raw.split('\n').map(x=>x.split(' ')):[];
 const valid=(a,v)=>a.some(x=>String(x[0])===v);
 // check：先判断输入或环境是否符合要求。调用者需要处理不合格的情况，不能继续当成成功。
 function check(r){
 const steps=(r[4]||'').split('_');
 if(r.length!==5||sets.some((s,i)=>!valid(s,r[i]))||steps.some(v=>!v||!valid(actions,v))||new Set(steps).size!==steps.length||steps.slice(0,-1).includes('stop'))throw Error('请选择动作，避免重复，停止只能放在最后')}
 rows.forEach(check);
 box.innerHTML=note('按场景名称绑定，同名共用，改名后需要重新绑定。按列表顺序执行，最多 12 条。试算仅列出已保存且启用的匹配项，不执行动作，不计算冷却。')+'<div id="rows9"></div>'+sets.map((s,i)=>field('f9'+i,['事件','状态','冷却（秒）','频率'][i],s)).join('')+Array.from({length:6},(_,i)=>field('a9'+i,'动作 '+(i+1),actions)).join('')+line(btn('add9','添加到列表'),btn('test9','试算事件'),btn('write9','保存列表'))+readout('preview9');
 $('a90').value='log';
 let editing=-1;
 // draw：把当前数据转换成屏幕能显示的元素。重新绘制不代表设置已经写入系统。
 function draw(){
 const list=$('rows9');list.replaceChildren();
 rows.forEach((r,i)=>{
 const item=document.createElement('div'),title=(s,v)=>s.find(x=>String(x[0])===v)[1];
 item.textContent=(i+1)+'. '+sets.map((s,k)=>title(s,r[k])+(k===2&&r[k]!=='0'?' 秒':'')).join(' · ')+' / '+r[4].split('_').map(v=>title(actions,v)).join(' → ');
 const bar=document.createElement('div');bar.className='tool-line';
 for(const [name,act] of [['编辑',()=>{sets.forEach((s,j)=>$('f9'+j).value=r[j]);for(let j=0;j<6;j++)$('a9'+j).value=r[4].split('_')[j]||'';editing=i;$('add9').textContent='更新第 '+(i+1)+' 条';message('更新后请保存列表')}],['上移',()=>{if(i)rows.splice(i-1,0,...rows.splice(i,1))}],['删除',()=>rows.splice(i,1)]]){
 const b=document.createElement('button');b.type='button';b.textContent=name;b.disabled=editing>=0;b.onclick=()=>{act();dirty=true;draw()};bar.append(b)}
 list.append(item,bar)});bulk30(list,rows,draw,1,editing>=0)}
 draw();
 bind('add9',()=>{if(editing<0&&rows.length>=12)throw Error('已达上限');const row=sets.map((_,i)=>$('f9'+i).value);row.push(Array.from({length:6},(_,i)=>$('a9'+i).value).filter(Boolean).join('_'));check(row);if(editing>=0){rows[editing]=row;editing=-1;$('add9').textContent='添加到列表'}else rows.push(row);dirty=true;draw();message('已加入，保存后生效')});
 bind('write9',async()=>{if(editing>=0)throw Error('请先更新正在编辑的条目');rows.forEach(check);const data=rows.map(r=>r.join(' ')).join('\n');
 if(!confirm(/wifi|lock/.test(data)?'包含关闭无线调试或锁定 USB 的动作，确认启用这些配置？':'确认覆盖动作链列表？'))return;
 if(await run("chains-get")!==raw||rev!==seq||data!==rows.map(r=>r.join(' ')).join('\n'))throw Error("动作链已变化，请重新载入");
 if(await run('chains-set '+data.replace(/\n/g,' '))!=='OK'||await run('chains-get')!==data)throw Error('保存未确认');raw=data;
 if(rev===seq&&data===rows.map(r=>r.join(' ')).join('\n')){dirty=false;message('已保存')}});
 bind('test9',async()=>{const t=$('f90').value;if(valid(triggers,t))$('preview9').textContent=(await run('chains-test '+t))||'没有匹配项'});
}
const seconds11=[0,1,2,3,5,10,15,30,60,120,300,600,900,1800,3600],grace11=[0,5,15,30,60,120,360];
function timings11(raw){
 const map=new Map();
 if(raw)for(const line of raw.split('\n')){
  const [id,a,b,c,...rest]=line.split(' ');
  if(!/^(?:[a-f0-9]{2}){1,72}$/.test(id)||rest.length||map.has(id)||![a,b,c].every((v,i)=>(i===2?grace11:seconds11).some(t=>String(t)===v)))throw Error('计时规则格式不正确');
  map.set(id,[a,b,c])
 }
 return map
}
function overlaps11(rows){
 const notes=[];
 function rangesFor(a,day){
  const begin=+a[3],end=+a[4],dated=a[6]!=='-';
  const hit=dated?a[6]===day:a[2].includes(String(day));
  if(begin===end)return hit?[[0,1440]]:[];
  if(begin<end)return hit?[[begin,end]]:[];
  return [...(hit?[[begin,1440]]:[]),...((dated?hit:a[2].includes(String((day+5)%7+1)))?[[0,end]]:[])]
 }
 const weekday=d=>new Date(+d.slice(0,4),+d.slice(4,6)-1,+d.slice(6)).getDay()||7;
 for(let i=0;i<rows.length;i++)for(let j=0;j<i;j++){
  const a=rows[j],b=rows[i],key=(j+1)+' / '+(i+1)+' · ';
  if(a[1]===b[1])notes.push(key+'同名，共用动作链。请更名后重绑。');
  if(a[0]+b[0]!=='11'||(a[8]!==b[8]&&!([a[8],b[8]].includes('-'))))continue;
  if(a[6]!==b[6]&&![a[6],b[6]].includes('-'))continue;
  const names=x=>x[9]==='-'||x[9].startsWith('allow-')?null:x[9].replace(/^deny-/,'').split('-');
  const accepts=(x,p)=>x[9]==='-'||(x[9].startsWith('allow-')?!x[9].slice(6).split('-').includes(p):names(x).includes(p));
  const pkgs=names(a)||names(b);
  if(pkgs&&!pkgs.some(p=>accepts(a,p)&&accepts(b,p)))continue;
  const date=a[6]==='-'?b[6]:a[6],days=date==='-'?[1,2,3,4,5,6,7]:[weekday(date)];
  if(!days.some(day=>rangesFor(a,a[6]==='-'?day:date).some(([x,y])=>rangesFor(b,b[6]==='-'?day:date).some(([u,v])=>x<v&&u<y))))continue;
  notes.push(key+(a.slice(2).join(' ')===b.slice(2).join(' ')?'限制完全重复，可停用一条。':a[5]!==b[5]?'可能同时关闭两个通道，建议错开时间。':'限制范围重叠，解除其中一条仍可能被另一条拦截。'))
 }
 return notes
}
async function studio11(box){
 const rev=seq,raw=await run('scenes-get'),saved=await run('timings-get');
 if(rev!==seq)return;
 const rows=raw?raw.split('\n').map(l=>check7(l.split(' '))):[],map=timings11(saved);
 const ids=[...new Set([...rows.map(x=>x[1]),...map.keys()])];
 box.innerHTML=note('按场景名称设置。单应用延迟可在场景中心创建仅包含该包名的场景。改名后需重绑。时间不确定时不补执行。')+
 field('which11','选择场景',ids.map((x,i)=>[x,'场景 '+(i+1)]))+field('in11','持续满足（秒）',ranges(seconds11))+field('out11','解除延迟（秒）',ranges(seconds11))+field('late11','错过后补执行（分钟）',ranges(grace11))+
 note('监听中断后按最近检查点补偿每周或当天指定日期的纯时间段，最长 6 小时。只补限制，不补开启或其他动作。')+
 line(btn('saveTime11','保存计时'))+'<h3>规则交叉检查</h3>'+readout('conflicts11')+
 '<h3>已保存规则试算</h3>'+note('时间表、场景、用户限制、条件组合和嵌套表达式使用以下输入。显示即时限制，不会写入系统，不会等待延迟或执行动作。')+
 input7('date11','日期','date','')+input7('time11','时刻','time','')+input7('user11','前台用户','number','value="0"')+input7('pkg11','前台包名','text','value="com.example"')+
 input7('bat11','电量 %','number','value="80"')+input7('heat11','电池温度 ℃','number','value="35"')+
 field('charge11','充电',flag)+field('link11','连接类型',[['data','数据连接'],['charger','充电器'],['unknown','未知']])+field('wire11','无线充电',flag)+
 '<details><summary>其他条件</summary>'+['应用名单','VPN','移动网络','Wi-Fi','热点','开发者选项','飞行模式','省电','勿扰','锁屏'].map((x,i)=>field('sensor11'+i,x,[[0,'否'],[1,'是'],['x','未知']])).join('')+'</details>'+
 field('stride12','时间轴步长（分钟）',ranges([1,2,5,10,15,30,60]))+field('flip13','切换输入的采样点',ranges([0,...Array.from({length:23},(_,i)=>i+2)]))+line(btn('capture13','记录或替换此采样点'),btn('clear13','清除全部变化'))+readout('captured13')+note('可跨午夜，最多 24 个采样点。选择采样点并记录当时的输入，重复添加多个变化，最后填起始输入。短于步长的变化可能跳过。')+line(btn('sim11','运行试算'),btn('timeline12','回放时间轴'),btn('deep12','检查嵌套与动作链'))+readout('result11');
 const f=$('which11');
 ids.forEach((x,i)=>f.options[i].textContent=title7(x)+(rows.some(a=>a[1]===x)?'':' · 已删除'));
 f.onchange=()=>{const a=map.get(f.value)||['0','0','0'];['in11','out11','late11'].forEach((k,i)=>$(k).value=a[i])};f.onchange();
 $('saveTime11').disabled=!ids.length;
 const notes=overlaps11(rows);
 $('conflicts11').textContent=notes.join('\n')||'没有发现重复或重叠的场景';
 if(!ids.length)message('请先在场景中心保存一个场景');
 const d=new Date();$('date11').value=date7(d);$('time11').value=fmt(d.getHours()*60+d.getMinutes());
 bind('saveTime11',async()=>{
  const id=f.value,vals=['in11','out11','late11'].map(k=>$(k).value);
  if(!ids.includes(id)||rows.filter(x=>x[1]===id).length>1)throw Error('场景名称必须唯一');
  const next=new Map(map);if(vals.join('')==='000')next.delete(id);else next.set(id,vals);
  const data=[...next].map(([k,v])=>k+' '+v.join(' ')).join('\n');timings11(data);
  if(await run('scenes-get')!==raw||await run('timings-get')!==saved||rev!==seq)throw Error('配置已变化，请重新打开');
  if(await run('timings-set '+data.replace(/\n/g,' '))!=='OK'||await run('timings-get')!==data)throw Error('保存未确认');
  if(seq===rev){await studio11(box);if(seq===rev){$('which11').value=id;$('which11').onchange();message('已保存')}}
 });
 bind('deep12',async()=>{
  const expr=await run('nested-get'),rawChains=await run('chains-get');
  if(rev!==seq)return;
  const warnings=[...notes],stack=[];
  try{
   const audit=(await run('global-log')).split('\n').filter(x=>x.includes('[OVERLAP]')).slice(-8);
   if(rev!==seq)return;
   if(audit.length)warnings.push('近期运行时同时命中（不一定冲突）',...audit)
  }catch(_){}

  const terms=expr.split(' '),atoms=[...new Set(terms.filter(t=>!['and','or','not','off',''].includes(t)))];
  if(atoms.length&&atoms.length<=10&&!atoms.some(t=>/^[dr]\d+$/.test(t))){
   let yes=0,valid14=0;
   for(let mask=0;mask<(1<<atoms.length);mask++){
    const hit14=t=>!!(mask&(1<<atoms.indexOf(t)));
    if(atoms.some(t=>/^p[0-9]+$/.test(t)&&hit14(t)&&atoms.some(v=>/^p[0-9]+$/.test(v)&&+v.slice(1)>+t.slice(1)&&!hit14(v))))continue;
    if(atoms.some(t=>/^t[0-9]+$/.test(t)&&hit14(t)&&atoms.some(v=>/^t[0-9]+$/.test(v)&&+v.slice(1)<+t.slice(1)&&!hit14(v))))continue;
    const link14=atoms.filter(t=>['charger','unknown','data'].includes(t));
    if(link14.filter(hit14).length>1||link14.length===3&&!link14.some(hit14))continue;
    valid14++;
    const bits=[];
    for(const t of terms){
     if(t==='not')bits.push(!bits.pop());
     else if(t==='and'||t==='or'){const b=bits.pop(),a=bits.pop();bits.push(t==='and'?a&&b:a||b)}
     else bits.push(!!(mask&(1<<atoms.indexOf(t))))
    }
    if(bits.length===1&&bits[0])yes++
   }
   if(valid14&&(!yes||yes===valid14))warnings.push('所有条件已知时，嵌套规则'+(yes?'恒成立':'恒不成立'))
  }
  for(const token of expr.split(' ')){
   if(token==='off'||!token)continue;
   if(token==='and'||token==='or'){
    const b=stack.pop(),a=stack.pop();
    if(a===b)warnings.push('重复子条件 '+a);
    if(a==='!'+b||b==='!'+a)warnings.push('互反条件 '+a+' / '+b+'，已知值下'+(token==='and'?'不会成立':'总是成立'));
    stack.push('('+[a,b].sort().join(' '+token+' ')+')')
   }else if(token==='not'||/^[dr]\d+$/.test(token)){
    const v=stack.pop();if(token==='not'&&v?.startsWith('!'))warnings.push('存在双重取反');
    stack.push((token==='not'?'!':token+':')+v)
   }else stack.push(token)
  }
  const seen=new Map();
  for(const entry of rawChains.split('\n')){
    const [trigger,on,delay,period,...actions]=entry.split(' ');if(on!=='1')continue;
    const prev=seen.get(trigger)||[],acts=actions.flatMap(a=>a.split("_")).filter(a=>a!=='-'&&a!=='skip');
    if(trigger.startsWith('scene')&&!rows.some(r=>r[0]==='1'&&r[1]===trigger.slice(5)))warnings.push('场景未启用或已删除 '+trigger);
    if(prev.includes('stop'))warnings.push('前一条链可能中止此触发器 '+trigger);
    if(new Set([...prev,...acts]).size<prev.length+acts.length)warnings.push('同一事件动作重复 '+trigger);
    if(acts.includes('stop')&&acts[acts.length-1]!=='stop')warnings.push('停止之后仍有动作 '+trigger);
    seen.set(trigger,prev.concat(acts))
  }
  $('conflicts11').textContent=warnings.join('\n')||'未发现已知冲突'
 });
 const frames14=new Map();
 bind('capture13',()=>{
  const a=['user','pkg','bat','heat','charge','link','wire'].map(k=>$(k+'11').value);
  a.push(Array.from({length:10},(_,i)=>$('sensor11'+i).value).join(''));
  if(a.some(x=>!/^[a-zA-Z0-9_.]+$/.test(x)))throw Error('输入不完整');
  if($('flip13').value==='0')$('flip13').value='2';
  const pos=+$('flip13').value;if(!Number.isInteger(pos)||pos<2||pos>24)throw Error('采样点无效');
  frames14.set(pos,a);
  $('captured13').textContent=[...frames14].sort((a,b)=>a[0]-b[0]).map(([n,v])=>n+' · '+v.join(' · ')).join('\n')
 });
 bind('clear13',()=>{frames14.clear();$('flip13').value='0';$('captured13').textContent=''});
 for(const mode of ['sim11','timeline12'])bind(mode,async()=>{
  const day=$('date11').value,v=k=>$(k+'11').value;
  const args=[new Date(day+'T12:00:00').getDay()||7,minutes(v('time')),day.replace(/-/g,''),v('user'),v('pkg'),v('bat'),v('heat'),v('charge'),v('link'),v('wire'),Array.from({length:10},(_,i)=>$('sensor11'+i).value).join('')];
  if(args.some(x=>!/^[a-zA-Z0-9_.]+$/.test(x)))throw Error('请填写有效的输入值');
  const stride=$('stride12').value;if(!/^(1|2|5|10|15|30|60)$/.test(stride))throw Error('步长错误');
  if(mode==='timeline12')for(const [n,inputs] of [...frames14].sort((a,b)=>a[0]-b[0]))args.push(n,...inputs);
  const result=await run((mode==='sim11'?'replay ':'timeline '+stride+' 24 ')+args.join(' '));if(seq!==rev)return;
  if(mode==='timeline12'){
   $('result11').textContent=result.split('MINUTE=').slice(1).map(row=>{
    const p=api.parse('MINUTE='+row);
    return (p.DATE?p.DATE+' ':'')+fmt(+p.MINUTE)+' · USB '+(p.USB==='1'?'限制':'—')+' · 无线 '+(p.WIFI==='1'?'限制':'—')+' · 场景 '+p.SCENE+' · 嵌套 '+p.NESTED+(p.TIMERS?' · '+p.TIMERS:'')
   }).join('\n')||'没有可用采样';return
  }
  const p=api.parse(result);$('result11').textContent='USB '+(p.USB==='1'?'受限':'此组条件未限制')+' · 无线 '+(p.WIFI==='1'?'受限':'此组条件未限制')+'\n'+result
 })
}
async function feeds11(box){
 const rev=seq,sub=await run('subscription-get'),learn=await run('learn-get');if(rev!==seq)return;
 box.innerHTML=field('events11','本机事件记录',flag)+field('learn11','记忆合并监听启动失败',flag)+
 note('默认关闭。重复握手失败或短时间退出后优先使用兼容模式。自动降级后空闲满半小时可尝试恢复合并监听。关闭记录会清除两份轮转文件。')+
 line(btn('write11','应用设置'))+field('topic11','事件类型',['ALL','USB','ADB','DEV','RADIO','CONTEXT','CONFIG','DECISION','LIMITED'].map(x=>[x,x]))+
 line(btn('pull11','读取最近事件'),btn('resume12','从上次位置读取'),btn('search13','搜索事件与日志'),btn('copy11','复制订阅命令'))+readout('eventRows11')+
 '<h3>设备检查</h3>'+line(btn('probe11','检测可用信号'),btn('explain12','兼容性与授权诊断'),btn('guard11','查看授权保护'))+readout('probeRows11')+note('文件模式不代表正在传输。系统未报告的状态显示 unknown。授权保护检查已保存的公钥变化，无法判断当前连接的是哪台电脑。')+readout('guardState11')+line(btn('adopt11','以当前授权为基准'),btn('release11','停用授权保护'));
 $('events11').value=sub||'0';$('learn11').value=learn||'0';
 bind('write11',async()=>{
  const s=$('events11').value,l=$('learn11').value;
  if(!/^[01]{2}$/.test(s+l)||sub==='1'&&s==='0'&&!confirm('清除事件记录？'))return;
  if(await run('learn-set '+l)!=='OK'||await run('subscription-set '+s)!=='OK')throw Error('设置未确认');
  if(rev===seq){await feeds11(box);message('已保存','feeds11')}
 });
 box.insertAdjacentHTML('beforeend',input7('query13','本机历史关键词','search','maxlength="80"')+readout('hits13'));
 bind('search13',async()=>{
  const q=$('query13').value.trim().toLowerCase();if(!q)throw Error('请填写本机历史关键词');
  const lines=[];
  for(const command of ['records14 global.log.1','records14 events11.jsonl.3','records14 events11.jsonl.2','records14 events11.jsonl.1','records14 events11.jsonl','global-log','events','restore-list','source-history']){
   try{
    const data=await run(command);if(seq!==rev)return;
    for(const row of data.split('\n'))if(row.toLowerCase().includes(q))lines.push(command+' · '+row)
   }catch(_){lines.push(command+' · 当前不可用')}
  }
  if(seq===rev)$('hits13').textContent=(lines.length>300?'共 '+lines.length+' 条，显示最后 300 条\n':'')+lines.slice(-300).join('\n')||'没有匹配的记录'
 });
 const topic=()=>{const v=$('topic11').value;if(!/^[A-Z]+$/.test(v))throw Error('事件类型错误');return v};
 for(const id of ['pull11','resume12'])bind(id,async()=>{
   const t=topic(),key='cursor12.'+t;let saved=get(key,'');
   if(id==='resume12')try{saved=(await run('events-ack '+t+' '+Store11.user))||saved}catch(_){}
   let direct=id==='resume12'&&/^[0-9-]{3,80}$/.test(saved);
   let raw=await run(direct?'events-since '+t+' '+saved:'events-read '+t);
   if(direct&&raw==='GAP'){direct=false;raw=await run('events-read '+t)}
   if(seq!==rev||topic()!==t)return;
   const rows=raw?raw.split('\n'):[],ids=rows.map(s=>{try{return JSON.parse(s).id||s}catch(_){return s}});
   const start=!direct&&id==='resume12'&&saved?ids.lastIndexOf(saved)+1:0;
   const gap=!direct&&id==='resume12'&&saved&&!start;
   $('eventRows11').textContent=(gap?'上次位置已超出可读范围，显示最近记录\n':'')+(rows.slice(start).join('\n')||'暂无记录');
   if(ids.length&&ids[ids.length-1].length<=100){
    const end=ids[ids.length-1];save(key,end);
    if(/^[0-9-]{3,80}$/.test(end))try{await run('events-ack '+t+' '+Store11.user+' '+end)}catch(_){message('仅在此浏览器保存读取位置')}
   }
 });
 bind('copy11',async()=>{const cmd='sh /data/adb/modules/disable_adb_inte/bin/ctl.sh events-follow '+topic();$('eventRows11').textContent=cmd;await navigator.clipboard.writeText(cmd)});
 bind('explain12',async()=>{
   const raw=await run('signals-read');
   if(rev!==seq)return;
   const p=api.parse(raw),lines=[
    '当前电脑身份未知。基准保护'+(p.KEY_GUARD==='enabled'?'已启用':'未确认启用')+'，仅在授权变动后检查。',
    '待撤销 '+(p.LEASES||'未知')+' · USB 或无线占用时延后',
    '写入来源线索 '+(p.WRITER_HINT||'未知')+'，无法确定调用方',
    '系统报告传输 '+(p.TRANSFER_ACTIVITY==='reported'?'进行中':'未知'),
    '通知 '+(p.NOTIFY==='post'?'可尝试跳转设置':'优先查看本地提醒'),
    '多用户共用 USB 开关，分屏、投屏和线材数据仅作提示。',raw
   ];$('probeRows11').textContent=lines.join('\n')
 });
 box.insertAdjacentHTML('beforeend','<h3>后台规则</h3>'+field('background14','后台跟随前台用户档案',flag)+field('evidence14','按两端采样补偿 USB 限制',flag)+note('需要自动监听。切换档案可能开关调试。补偿仅在同一次监听中，时间段前后采样均符合应用、用户和电量条件时执行一次限制，不会开启调试。')+btn('features14','保存后台规则'));
 const prefs14=await run('features14-get');if(seq!==rev)return;
 const bits14=/^[01] [01]$/.test(prefs14)?prefs14.split(' '):['0','0'];
 $('background14').value=bits14[0];$('evidence14').value=bits14[1];
 bind('features14',async()=>{
  const a=$('background14').value,b=$('evidence14').value;
  if(!/^[01]{2}$/.test(a+b))throw Error('参数无效');
  if(a==='1'&&!confirm('将自动套用当前用户及切换后用户的本机档案。请确认所有档案可信，可能断开连接或开启调试。'))return;
  if(await run('features14-set '+a+' '+b)!=='OK')throw Error('保存未确认');
  if(a==='1')localStorage.removeItem('auto13');
  message('已保存')
 });
 const showKeys=async()=>{
   const trusted=await run('trust-get'),current=await run('auth-ids');if(seq!==rev)return;
   $('guardState11').textContent=(trusted?'保护基准 · '+trusted.split('\n').length+' 个公钥':'授权保护未开启')+'\n当前可见 · '+(current||'无')
 };
 bind('guard11',showKeys);
 bind('adopt11',async()=>{
   const ids=(await run('auth-ids')).split('\n');if(!ids.every(x=>/^[0-9a-f]{16}$/.test(x)))throw Error('尚无可用公钥记录');
   if(!confirm('确认已核对这 '+ids.length+' 个公钥？开启后，出现新公钥或记录不可读时将限制 USB 调试。此操作不会授予电脑权限。'))return;
   if(await run('trust-set '+ids.join(' '))!=='OK')throw Error('保存未确认');await showKeys()
 });
 bind('release11',async()=>{if(confirm('确认停用已保存公钥变化保护？')){await run('trust-set off');await showKeys()}});
 bind('probe11',async()=>{$('probeRows11').textContent=await run('signals-read')})
}
const quick11=[['adb-on','开启 USB 调试'],['adb-off','关闭 USB 调试'],['dev-on','开启开发者选项'],['dev-off','关闭开发者选项'],['restart-watcher','重启监听'],['refresh','刷新状态']];
const target11=[['','不设置'],['refresh','刷新状态'],['summary12','查看摘要并刷新'],['check12','刷新并进入事件诊断'],['test12','进入场景试算'],['history12','打开配置恢复'],['all12','展开连接与执行记录'],['fold12','折叠首页详情'],['homeScenes','快捷场景'],['sessionPanel','本次连接'],['quickPanel','模块操作'],['eventPanel','执行记录']];
// demoView11：把当前数据转换成屏幕能显示的元素。重新绘制不代表设置已经写入系统。
function demoView11(on){
 const root=$('pageHome'),existing=$('demoView11');
 root.classList.toggle('simulation11',on);
 if(!on){if(!existing)return;existing.remove();document.querySelectorAll('.preview12').forEach(e=>e.remove());return}
 if(existing)return;
 const el=document.createElement('section');el.id='demoView11';el.className='card suite';
 el.innerHTML='<h2>演示数据</h2>'+note('当前卡片使用本地模拟数据。实际开关保持不变，自动控制暂停。')+
 readout('sampleState11')+line(btn('plug11','模拟插线'),btn('unplug11','模拟拔线'))+
 field('wifi11','模拟无线占用',flag)+field('fail11','模拟写入失败',flag)+field('lock11','模拟锁屏保护',flag)+
 '<h3>本次演示</h3>'+readout('sampleLog11')+line(btn('reset11','重置演示'),btn('live11','返回实况'));
 root.prepend(el);
 for(const id of ['pageFunctions','pageSettings']){
  const view=document.createElement('details');view.className='card tools preview12';
  view.innerHTML='<summary>演示 · '+(id==='pageFunctions'?'规则裁决':'运行诊断')+'</summary><p></p>'+note('下方其他区域仍显示真实配置。');
  view.insertAdjacentHTML('beforeend',line(...['plug11','unplug11','wifi11','fail11','lock11','reset11'].map((k,n)=>btn(id+k,['模拟插线','模拟拔线','切换无线','切换写入结果','切换锁屏','重置演示'][n])))+readout(id+'events13'));
  view.onclick=e=>{
    if(e.target.tagName!=='BUTTON')return;
    const key=e.target.id.slice(id.length),node=$(key);
    if(!node)return;
    if(node.tagName==='SELECT'){node.value=node.value==='1'?'0':'1';draw()}else node.click()
  };
  $(id).prepend(view)
 }
 let plugged=false,adb=false,n=0;
 // draw：把当前数据转换成屏幕能显示的元素。重新绘制不代表设置已经写入系统。
 function draw(){
   const requested=plugged&&$('lock11').value!=='1',wifi=$('wifi11').value==='1';
   if($('fail11').value!=='1')adb=requested;
   const desc=(plugged?'已连接':'未连接')+' · USB 调试'+(adb?'开启':'关闭')+' · '+(wifi?'保留无线服务':adb?'adbd 运行':'adbd 可停止');
   const preview=document.querySelectorAll('.preview12 p:first-of-type');
   if(preview.length===2){
    preview[0].textContent=(requested?'允许插线开启':plugged?'锁屏限制':'拔线关闭')+' · '+(wifi?'禁止强停':'无线未占用');
    preview[1].textContent=desc+' · '+(requested===adb?'回读一致':'操作未生效，检查权限和规则')
   }
   $('sampleState11').textContent=desc+'\n'+(requested===adb?'模拟回读一致':'模拟回读失败，等待复核');
   $('sampleLog11').textContent=[(++n)+' · '+desc,...$('sampleLog11').textContent.split('\n')].slice(0,6).join('\n');
   for(const id of ['pageFunctions','pageSettings'])$(id+'events13').textContent=$('sampleLog11').textContent
 }
 $('plug11').onclick=()=>{plugged=true;draw()};$('unplug11').onclick=()=>{plugged=false;draw()};el.onchange=draw;
 $('reset11').onclick=()=>{plugged=adb=false;n=0;for(const s of el.querySelectorAll('select'))s.value='0';$('sampleLog11').textContent='';draw()};
 $('live11').onclick=async()=>{
   if(!confirm('退出演示并恢复标准模式？已启用的监听规则可能改变调试状态。'))return;
   try{if(await run('mode-set normal')==='normal'){demoView11(false);api.refresh()}}catch(e){api.toast(e.message)}
 };
 draw()
}

function home11(){
 const prefs=get('layout11',{})||{},actions=get('hot11',{})||{};
 const root=$('pageHome');root.classList.toggle('custom11',!!prefs.grid);
 for(const k of Object.keys(cards8)){
  $(k).classList.toggle('half11',!!prefs[k]);
  const n=Number(prefs['size'+k]);$(k).style.setProperty('--card12',[10,16,24].includes(n)?n+'px':'')
 }
 for(const [key] of quick11){
  const b=key==='refresh'?$('btnRefresh'):root.querySelector('[data-action="'+key+'"]');
  if(!b||b.dataset.hold11)continue;
  b.dataset.hold11='1';
  let timer,x,y,held=false;
  const cancel=()=>clearTimeout(timer);
  b.addEventListener('pointerdown',e=>{
    held=false;cancel();const cmds=String((get('hot11',{})||{})[key]||'').split('+');if(cmds.length>4||cmds.some(cmd=>!cmd||!target11.some(a=>a[0]===cmd)))return;
    x=e.clientX;y=e.clientY;
    timer=setTimeout(async()=>{held=true;try{
     const cfg=get('hot11',{}),when=cfg['when'+key]||'any';
     if(when!=='any'){
      const state=api.parse(await run('status'));
      if(!({plug:state.USB==='1',out:state.USB==='0',on:state.ADB==='1',off:state.ADB==='0'})[when])return api.toast('未满足执行条件')
     }
     for(const cmd of cmds){try{
     if(cmd==='refresh')await api.refresh();
     else if(cmd==='summary12'){api.refresh();api.toast('当前 · '+['stUsb','stAdb','stWatch'].map((k,n)=>['数据线','调试','监听'][n]+' '+$(k).textContent).join(' · '))}
     else if(cmd==='check12'){api.refresh();jump12('feeds11')}
     else if(cmd==='test12'||cmd==='history12')jump12(cmd==='test12'?'studio11':'history9');
     else if(cmd==='all12'||cmd==='fold12'){for(const k of ['sessionPanel','quickPanel','eventPanel','overview12','tools12'])if(!$(k).classList.contains('card8Hidden'))$(k).open=cmd==='all12'&&k!=='quickPanel'}
     else{const panel=$(cmd);if(!panel||!panel.getClientRects().length){throw Error('该组件当前已隐藏')}panel.open=true;panel.scrollIntoView({block:'center'})}
    }catch(e){if(cfg['error'+key]!=='continue')throw e;api.toast('已跳过失败步骤')}}}catch(_){api.toast('组合操作未完成')}},560)
  });
  b.addEventListener('pointermove',e=>{if(Math.hypot(x-e.clientX,y-e.clientY)>10)cancel()},{passive:true});
  for(const name of ['pointerleave','pointercancel','pointerup'])b.addEventListener(name,cancel);
  b.addEventListener('click',e=>{if(held&&e.detail!==0){e.preventDefault();e.stopImmediatePropagation();held=false}},true)
 }
}
function desk11(box){
 const prefs=get('layout11',{})||{},actions=get('hot11',{})||{};
 box.innerHTML=note('按编号分别保存本地偏好、壁纸、搜索与查看记录。仅对当前 WebView 的数据分区生效。模块日志和系统开关仍由整台设备共享。')+
 input7('space11','本地用户编号','number','min="0" max="999999"')+line(btn('switch11','切换本地空间'))+note('当前空间 '+Store11.user+'。模块配置档案按编号分别保存在设备上，须手动保存和套用。应用档案将替换全局模块规则，历史与系统配对不会导入。')+line(btn('spaceSave11','保存模块档案'),btn('spaceApply11','应用模块档案'),btn('spaceDelete11','删除档案'))+
 '<h3>卡片布局</h3>'+field('grid11','双列布局（宽屏）',flag)+Object.entries(cards8).map(([k,label])=>field('half'+k,label,[[0,'整行'],[1,'半行']])+field('size'+k,'卡片内边距',[[0,'跟随主题'],[10,'紧凑'],[16,'标准'],[24,'宽松']])).join('')+
 note('在个性化与工具中拖动调整顺序。宽度不足时自动改为单列，重要安全提示固定显示。')+
 '<h3>快捷操作长按</h3>'+quick11.map(([k,label])=>field('hold'+k,label,target11)+field('then'+k,'第二步',target11)+field('third'+k,'第三步',target11)+field('fourth'+k,'第四步',target11)+field('when'+k,'执行条件',[['any','不限'],['plug','已连接'],['out','已拔线'],['on','调试已开'],['off','调试已关']])+field('error'+k,'失败处理',[['stop','停止'],['continue','继续']])).join('')+line(btn('store11','应用布局与长按'))+
 '<h3>本地偏好历史</h3>'+note('可撤销当前空间内的偏好更改。完成所有更改后重新加载。小型更改跨会话保留 12 项。配置恢复支持联合撤销。')+
 line(btn('back11','撤销偏好'),btn('forward11','重做偏好'),btn('reload11','重新加载'));
 box.insertAdjacentHTML('afterbegin',field('follow12','打开及返回时跟随前台用户（仅偏好）',flag)+note('切换会重新加载页面。系统未报告用户时保留当前空间。'));
 $('follow12').value=localStorage.getItem('follow12')||'0';
 $('follow12').onchange=()=>{
   localStorage.setItem('follow12',$('follow12').value);
   if($('follow12').value!=='1'){localStorage.removeItem('auto13');$('auto13').value='0'}else follow12()
 };
 box.insertAdjacentHTML('beforeend','<h3>本地规则档案</h3>'+note('按上方编号保存高级规则到本地空间，整合加密备份会包含所选空间的规则。应用后会覆盖设备高级规则。')+line(btn('saveRules13','记录高级规则'),btn('loadRules13','套用所选规则'))+field('auto13','随前台用户套用本机模块档案',flag)+note('仅在 WebUI 打开或返回、用户变化时尝试。该选项会改动全局调试设置，默认关闭。导入的本地规则不会自动套用。')+readout('audit13'));
 $('audit13').textContent=(Array.isArray(get('audit13',[]))?get('audit13',[]):[]).join('\n');
 $('auto13').value=localStorage.getItem('auto13')||'0';
 $('auto13').onchange=()=>{
  if($('auto13').value==='1'&&($('follow12').value!=='1'||!confirm('在切换用户时应用已保存的设备档案？可能断开或开启调试。请只使用可信档案。')))$('auto13').value='0';
  localStorage.setItem('auto13',$('auto13').value)
 };
 for(const k of ['saveRules13','loadRules13'])bind(k,async()=>{
  const id=$('space11').value;
  if(!/^(0|[1-9]\d{0,5})$/.test(id))throw Error('编号无效');
  const key=(id==='0'?'':'space11.'+id+'.')+'suite.rules13';
  if(k==='saveRules13'){
   if(!confirm('将当前高级规则保存到 '+id+' ？'))return;
   localStorage.setItem(key,JSON.stringify(await export10()));message('已记录')
  }else{
   const x=JSON.parse(localStorage.getItem(key)||'null');await import10(x,false);
   if(!confirm('用 '+id+' 的高级规则替换当前设备规则？'))return;
   await mark12('undo');await import10(x,true);location.reload()
  }
 });
 $('space11').value=Store11.user;
 $('grid11').value=+!!prefs.grid;
 for(const k of Object.keys(cards8)){$('half'+k).value=+!!prefs[k];$('size'+k).value=prefs['size'+k]||0}
 for(const [k] of quick11){const a=String(actions[k]||'').split('+');$('hold'+k).value=a[0];$('then'+k).value=a[1]||'';$('third'+k).value=a[2]||'';$('fourth'+k).value=a[3]||'';$('when'+k).value=actions['when'+k]||'any';$('error'+k).value=actions['error'+k]||'stop'}
 bind('store11',()=>{
  const layout={grid:$('grid11').value==='1'},hot={};
  for(const k of Object.keys(cards8)){layout[k]=$('half'+k).value==='1';layout['size'+k]=+$('size'+k).value}
  for(const [k] of quick11){
   const parts=['hold','then','third','fourth'].map(x=>$(x+k).value).filter(Boolean);
   if(parts.slice(0,-1).some(x=>['test12','check12','history12'].includes(x)))throw Error('页面跳转只能放在最后');
   hot[k]=parts.join('+');hot['when'+k]=$('when'+k).value;hot['error'+k]=$('error'+k).value
  }
  save('layout11',layout);save('hot11',hot);home11();message('已应用')
 });
 for(const [id,key] of [['spaceSave11','save'],['spaceApply11','apply'],['spaceDelete11','delete']])bind(id,async()=>{
  const uid=$('space11').value;
  if(!/^(0|[1-9]\d{0,5})$/.test(uid))throw Error('编号无效');
  if(!confirm(({save:'覆盖对应编号的模块档案？',apply:'将替换当前模块配置并重载，可能断开调试。',delete:'删除此编号的模块档案和旧副本？'})[key]+' · '+uid))return;
  if(await run('space-'+key+' '+uid)!=='OK')throw Error('操作失败，请先确认该编号已有档案');
  if(key==='apply')location.reload();else message('操作完成')
 });
 bind('switch11',()=>{if(!confirm('将重新加载页面，未保存的编辑会丢失。'))return;localStorage.removeItem('follow12');localStorage.removeItem('auto13');Store11.switchUser($('space11').value)});
 for(const k of ['back11','forward11'])bind(k,()=>{message('已更新 '+Store11.step(k==='back11'));home11()});
 bind('reload11',()=>location.reload())
}
function guides11(box){
 const guides=[
 ['一加 / OPPO / realme','检查 USB 默认配置、连接时用途选择和开发者选项。若拔线后重新开启，比较事件记录中的 ADB 与 DEV 时间。'],
 ['小米 / Redmi / POCO','区分 USB 调试、USB 调试（安全设置）和 USB 安装。请先检查普通 USB 调试回读和系统授权窗口。'],
 ['三星','若自动拦截器限制 USB 命令，检查系统安全提示。不要为测试关闭系统防护。'],
 ['华为 / 荣耀','检查 USB 连接方式和仅充电模式调试限制。HDB 与 ADB 可能独立，不能仅据 HDB 状态判断。'],
 ['vivo / iQOO','插线后检查 USB 用途弹窗与调试授权。如果充电状态正常但无数据连接，换数据线复查接口角色。'],
 ['Pixel / AOSP / 类原生','在开发者选项中核对已授权电脑、无线配对和默认 USB 配置。检查系统版本是否允许访问调试服务。'],
 ['其他系统','先查看本机检查中的权限和开关读数，再对比运行中心的事件模式与日志。读取受限时尝试兼容模式。']];
 box.innerHTML=guides.map(([k,v])=>'<details><summary>'+k+'</summary>'+note(v)+'</details>').join('')+
 note('排查顺序：数据线、系统开关、无线占用、模块规则、事件监听、回读。导出日志前请检查隐私信息。')
}

async function history9(box){
 const rev=seq,data=await run('restore-list');if(seq!==rev)return;
 box.innerHTML=note('保留最近 5 份模块配置。恢复会覆盖规则和应用列表，不包括配对、锁、临时会话和浏览器偏好。')+line(btn('point9','新建恢复点'),btn('undo11','撤销配置'),btn('redo11','重做配置'));
 for(const k of ['undo','redo'])bind(k+'11',async()=>{if(confirm('将替换模块配置并重新加载页面，继续？')&&await run(k)==='OK')location.reload()});
 box.insertAdjacentHTML('afterbegin','<h3>联合恢复点</h3>'+note('同时记录本地偏好和设备规则。手动保存后可撤销到该点，重做会还原撤销前状态。导入前的恢复点单独保留。')+line(btn('joint12','保存联合恢复点'),btn('undo12','联合撤销'),btn('redo12','联合重做'),btn('import12','恢复到导入前'),btn('keep12','保留当前配置')));
 bind('keep12',()=>{if(confirm('确认保留当前设置并解除导入中断提示？')){Store11.removeItem('pending12');message('已保留')}});
 box.insertAdjacentHTML('beforeend',field('automatic14','写入前自动保存联合恢复点',flag)+field('repair14','中断超过一分钟后自动回滚',flag)+note('自动恢复点独立保留五份。空间不足时取消对应写入，防止丢失恢复点。仅在重新打开 WebUI 时检查中断。'));
 for(const id of ['automatic14','repair14']){
  $(id).value=Store11.getItem(id)||'0';
  $(id).onchange=()=>{if(id==='repair14'&&$(id).value==='1'&&!confirm('若上一次导入没有完成，将在重新打开时覆盖为导入前配置。继续？'))$(id).value='0';Store11.setItem(id,$(id).value)}
 }
 const points=Array.from({length:10},(_,n)=>{
  let o;try{o=JSON.parse(Store11.getItem('point12.point'+n))}catch(_){}
  return ['point'+n,(n<5?'恢复点 ':'自动点 ')+(n%5+1)+' · '+(o?.time?new Date(+o.time).toLocaleString():'空')]
 });
 box.insertAdjacentHTML('beforeend',field('point13','联合恢复点列表',points)+line(btn('record13','保存到所选位置'),btn('load13','恢复所选位置')));
 for(const k of ['record13','load13'])bind(k,async()=>{
  const name=$('point13').value;if(k==='record13'&&/^point[5-9]$/.test(name))throw Error('自动点由模块管理');if(!/^point[0-9]$/.test(name)||!confirm(k==='record13'?'覆盖所选位置？':'将更改全局规则，可能断开连接。继续？'))return;
  if(k==='record13'){await mark12(name);await history9(box)}
  else{await mark12('redo');await load12(name);location.reload()}
 });
 bind('joint12',async()=>{await mark12('undo');Store11.removeItem('point12.redo');message('已保存')});
 for(const k of ['undo','redo','import'])bind(k+'12',async()=>{
  const o=JSON.parse(Store11.getItem('point12.'+k)||'null');
  if(!o)throw Error('没有对应恢复点');
  if(!confirm('恢复 '+new Date(o.time).toLocaleString()+' 的全局规则和本地空间 '+Object.keys(o.spaces).join(', ')+'？'))return;
  await mark12(k==='redo'?'undo':'redo',Object.keys(o.spaces));await load12(k);location.reload()
 });
 bind('point9',async()=>{await run('restore-save');if(seq===rev)await history9(box)});
 for(const row of data.split('\n')){
 const [slot,time,what]=row.split(' ');if(!/^undo[1-5]$/.test(slot))continue;
 const b=document.createElement('button');b.type='button';b.id=slot;b.textContent='恢复 '+new Date(+time*1000).toLocaleString()+' · '+what;box.append(b);
 bind(slot,async()=>{if(!confirm('恢复这份配置并重新加载？'))return;if(await run('restore-list')!==data)throw Error('恢复点已变化，请重新进入');if(await run('restore-apply '+slot)==='OK')location.reload()})
 }}
async function performance9(box){
 const rev=seq;box.innerHTML=note('仅在打开页面或手动采样时读取。RSS 变化只用于排查，不能据此判断耗电。')+line(btn('sample9','重新采样'))+readout('stats9');
 async function sample(){const report=await run('perf-status')+'\n'+await run('runtime');if(seq!==rev)return;
 const p=api.parse(report),prev=get('prev9',{}),rss=parseInt(p.VmRSS);
 $('stats9').textContent=(p.PID&&p.PID===prev.pid&&Number.isFinite(rss)&&Number.isFinite(prev.rss)?'RSS 较上次变化 '+(rss-prev.rss)+' KB\n':'')+report+'\n'+navigator.userAgent;
 save('prev9',{pid:p.PID,rss})}
 bind('sample9',sample);await sample()
}

function leave(){
 if(typeof leaveGuard13==='function'&&!leaveGuard13())return false;
 if(dirty&&!confirm('有未保存的高级设置，确定放弃？'))return false;
 dirty=false;return true
}
function open(key){
 seq++;const generation=seq;pause();if(['studio11','feeds11','desk11','guides11','people10','signals','sandbox10','operation','flows','history9','performance9','limits','inspector','nested','journal','groups','ports','migration','scenarios','notices','layout','security','runtime'].includes(active)&&key!==active)$('box-'+active).replaceChildren();active=key;place();
 if(typeof window.__adb13OnOpen==='function')try{window.__adb13OnOpen(key)}catch(_){}
 if(!Object.hasOwnProperty.call(labels,key))return;
 const box=$('box-'+key);message('');
 const query=$('featureFind').value.trim().toLowerCase();
 if(query){
   const highlight=()=>{for(const el of box.querySelectorAll('label,button,h3,summary,p'))el.classList.toggle('hit10',el.textContent.toLowerCase().includes(query))};
   highlight();const mo=new MutationObserver(highlight);mo.observe(box,{childList:true,subtree:true});setTimeout(()=>mo.disconnect(),1800)
 }
 Promise.resolve().then(()=>{
  if(generation!==seq)return;
  const fn=panels13[key]||({studio11,feeds11,desk11,guides11,people10,signals,sandbox10,operation,flows,history9,performance9,limits,inspector,nested,ports,migration,scenarios,notices,security,plan,groups,runtime,journal,layout})[key];
  if(fn)return fn(box)
 }).catch(e=>{if(generation===seq)message(e.message)})
}
async function mark12(slot,ids=[]){
 const spaces=Store11.pack([...ids,Store11.user],true);Store11.unpack(spaces);
 const key=Array.from(crypto.getRandomValues(new Uint8Array(8)),x=>x.toString(16).padStart(2,'0')).join('');
 const data=JSON.stringify({key,spaces,time:Date.now()});
 if(slot==='import'&&Store11.getItem('pending12'))throw Error('请先处理上次中断的导入');
 if(await run('joint-save '+Store11.user+' '+slot+' '+key)!=='OK')throw Error('创建联合恢复点失败');
 Store11.setItem('point12.'+slot,data);
 if(slot==='import')Store11.setItem('pending12',key)
}
// load12：从已有来源取得数据。空值可能意味着尚未配置，也可能是来源暂时不可用。
async function load12(slot){
 const o=JSON.parse(Store11.getItem('point12.'+slot)||'null');
 if(!o||!/^[0-9a-f]{16}$/.test(o.key))throw Error('没有对应恢复点');
 Store11.unpack(o.spaces);
 const before=Store11.pack(Object.keys(o.spaces),true);
 try{
  Store11.unpack(o.spaces,true);
  if(await run('joint-load '+Store11.user+' '+slot+' '+o.key)!=='OK')throw Error('模块恢复结果未确认')
 }catch(e){Store11.unpack(before,true);throw e}
 if(slot==='import')Store11.removeItem('pending12')
}
let following13=false;
async function follow12(){
 if(following13)return;following13=true;
 try{
  if(localStorage.getItem('follow12')!=='1'||document.hidden||dirty||$('backupModal')&&!$('backupModal').hidden)return;
  const uid=await run('user-current');
  if(!document.hidden&&!dirty&&$('backupModal')?.hidden&&!Store11.getItem('pending12')&&localStorage.getItem('follow12')==='1'&&/^(0|[1-9]\d{0,5})$/.test(uid)&&uid!==Store11.user){
    if(localStorage.getItem('auto13')==='1'&&!(await run('features14-get')).startsWith('1 ')){
     try{
      if(await run('user-current')!==uid||document.hidden||dirty||!$('backupModal')?.hidden||localStorage.getItem('auto13')!=='1')return;
      if(await run('space-current '+uid)!=='OK')throw Error('未确认');
      if(await run('user-current')!==uid)throw Error('用户已变化')
     }catch(_){api.toast('档案套用结果未确认，请检查当前规则');localStorage.removeItem('auto13')}
    }
    Store11.switchUser(uid)
  }
 }catch(_){}finally{following13=false}
}
let queue14=Promise.resolve();
function before14(){
 const task=queue14.then(async()=>{
  const n=(Number(Store11.getItem('slot14'))||0)%5;
  if(!Number.isInteger(n)||n<0)throw Error('恢复点编号无效');
  await mark12('point'+(5+n));Store11.setItem('slot14',String((n+1)%5))
 });
 queue14=task.catch(()=>{});return task
}
async function history14(){
 const names=(await run('archive14-list')).split('\n').filter(Boolean);
 const result={};
 for(const name of names){
  if(!/^(?:space\.\d+|prev\.\d+|undo[1-5]|redo[1-5]|joint\.\d+\.[a-z0-9]+(?:\.old)?)$/.test(name))throw Error('未知的恢复点名称');
  const files=Object.create(null),raw=await run('archive14-read '+name);
  for(const row of raw.split('\n')){
   const [key,value='']=row.split(' ');
   if(!/^[a-z0-9.]+$/.test(key))throw Error('档案文件名无效');
   files[key]=new TextDecoder('utf-8',{fatal:true}).decode(Uint8Array.from(atob(value),s=>s.charCodeAt(0))).trim()
  }
  if(!files.info)throw Error('档案读取不完整');
  const flat=(k,f='')=>(files[k+'.v1']||f).replace(/\r?\n/g,' ');
  const config={};
  for(const row of (files['config.prop']||'').split('\n')){
   const match=row.match(/^([A-Z_]+)=(.*)$/);if(match)config[match[1]]=match[2]
  }
  const policy=flat('automation','0 0 - - 0 0 all any').split(' ').map((x,n)=>[0,1,4,5].includes(n)?Number(x):x);
  const ext10={parts:keys10.map((k,n)=>flat(k,['0 0 0 0 0 0 - 0 0 0 7 0','','','','off all 0 0','off','0 0 0 0 0 0 0 0 0 0 0 0 0 0 0',''][n])),
    timings:flat('timings'),monitor:flat('monitor','0 0'),users:files['users.v1']||'',env:flat('context','- - all 0 0'),priority:flat('order','quiet timeout context extra'),shortcut:flat('shortcut','status'),calendar:(files['calendar.v1']||'').split('\n').map(s=>s.replace(' ',':')).join(' ')};
  result[name]={schema:1,config,applist:(files['applist.txt']||'').split(/\s+/).filter(Boolean),policy,ext10,created:Number(files.info.split(' ')[0])}
 }
 return result
}
let f13Loading=false;
// 动态加载 界面模块，避免修改由管理器加载的 index.html 脚本列表。
// loadFeatures13：从已有来源取得数据。空值可能意味着尚未配置，也可能是来源暂时不可用。
function loadFeatures13(){
 if(window.__features13Loaded||f13Loading)return;f13Loading=true;
 try{
  if(!document.querySelector('link[data-adb13]')){
   const link=document.createElement('link');link.rel='stylesheet';link.href='features13.css';link.setAttribute('data-adb13','1');document.head.append(link)
  }
 }catch(_){}
 const script=document.createElement('script');script.src='features13.js';script.setAttribute('data-adb13','1');
 script.onload=()=>{f13Loading=false};
 script.onerror=()=>{f13Loading=false;try{api.toast('新功能界面加载失败，请检查模块文件是否完整')}catch(_){}};
 document.head.append(script)
}
window.AdbSuite={history14,before14,mark12,load12,init(a){
 api=a;ready=true;
 const scope=document.createElement('select');scope.setAttribute('aria-label','功能显示范围');scope.className='select-input';
 for(const [v,t] of [['all','专家 · 全部功能'],['basic','基础 · 常用功能'],['pins','仅置顶'],['on21','仅已开启']])scope.add(new Option(t,v));
 scope.value=get('scope10','all');$('featureFind').before(scope);
 function filter10(){
  const simple=['limits','inspector','nested','flows','sandbox10','migration','plan','performance9','runtime','groups','ports','events13','modes13','chains13','sched13','rules13','scenes13','sandbox13','caps13','diag13','logs13','api13','backup13','a11y13'];
  for(const b of buttons){const k=b.dataset.feature;b.classList.toggle('hide10',!$('featureFind').value.trim()&&(scope.value==='on21'?!window.active21?.(k):scope.value==='basic'?simple.includes(k):scope.value==='pins'&&!pins.includes(k)))}
 }
 const style=document.createElement('style');style.textContent='.hide10{display:none!important}.hit10{background:rgba(245,190,60,.25);border-radius:5px}';document.head.append(style);
 window.scope21=()=>{if(scope.value==='on21')filter10()};scope.onchange=()=>{save('scope10',scope.value);filter10()};$('featureFind').addEventListener('input',filter10);filter10();
 $('featurePin').addEventListener('click',()=>queueMicrotask(filter10));
 for(const b of buttons){
   const k=b.dataset.feature;
   let timer,held=false;
   b.addEventListener('pointerdown',()=>{held=false;clearTimeout(timer);timer=setTimeout(()=>{held=true;pins=pins.includes(k)?pins.filter(x=>x!==k):[...pins,k];save('pins',pins);place();filter10();api.toast(pins.includes(k)?'已置顶':'已取消置顶')},650)});
   for(const e of ['pointerup','pointermove','pointercancel','pointerleave'])b.addEventListener(e,()=>clearTimeout(timer));
   b.addEventListener('click',e=>{if(held){held=false;e.preventDefault();e.stopPropagation()}})
 }
 extras7();appGroups();layoutCards8(get('look',{})||{});applyLook(get('look',{})||{});place();home11();follow12();
 document.addEventListener('visibilitychange',()=>{if(!document.hidden)follow12()});
 if(Store11.getItem('pending12')){
   let o;try{o=JSON.parse(Store11.getItem('point12.import')||'null')}catch(_){}
   if(o?.key===Store11.getItem('pending12')&&o.time<Date.now()-60000&&(Store11.getItem('repair14')==='1'||confirm('上次导入可能中断。现在恢复到导入前？这将替换全局配置。')))load12('import').then(()=>location.reload()).catch(()=>api.toast('恢复未确认，请检查配置恢复'));
   else api.toast('上次导入中断，请到配置恢复检查联合恢复点')
 }
 $('featurePin').onclick=()=>{if(!active)return;pins=pins.includes(active)?pins.filter(x=>x!==active):[...pins,active];save('pins',pins);place()};
 bind('addressCopy',async()=>{
    const addr=await run('wifi-address');if(!addr)throw Error('无线地址不可用，请检查系统网络');
    $('pairResult').textContent=addr;try{await navigator.clipboard.writeText(addr);api.toast('地址已复制')}catch(_){api.toast('请长按地址复制')}
 });
 document.addEventListener('visibilitychange',()=>{if(document.hidden)pause()});
 window.addEventListener('pagehide',pause);
 window.addEventListener('pagehide',pause);
 document.querySelectorAll('.nav-btn').forEach(b=>b.addEventListener('dblclick',()=>$('port31').scrollTop=0));
 window.__suite13Host={
  register:addFeature13,
  raw:args=>api.run(args).catch(e=>({errno:-1,out:'',err:''+e})),
  run,
  get,
  save,
  bind,
  field,
  note,
  line,
  btn,
  readout,
  message,
  jump:jump12,
  toast:v=>api.toast(v),
  api:()=>api,
  translate:s=>typeof window.translate12==='function'?window.translate12(s):s,
  setLeaveGuard:fn=>{leaveGuard13=typeof fn==='function'?fn:null},
  setDirty:v=>{dirty=!!v},
  isDirty:()=>dirty,
  buttons:()=>buttons,
  refreshHome:()=>{try{home11()}catch(_){}}
 };
 loadFeatures13();
},leave,open,vault8,export10,import10,demoView11};
})();

window.detailIndex11={"studio11": "按场景名称设置 单应用延迟可在场景中心创建仅包含该包名的场景 改名后需重绑 时间不确定时不补执行 选择场景 场景 持续满足（秒） 解除延迟（秒） 错过后补执行（分钟） 补执行只对本次监听内完全错过的每周纯时间段生效 只补限制 不补开启或其他动作 保存计时 规则交叉检查 已保存规则试算 时间表、场景、用户限制、条件组合和嵌套表达式使用以下输入 显示即时限制 不会写入系统 不会等待延迟或执行动作 日期 时刻 前台用户 前台包名 电量 电池温度 充电 连接类型 数据连接 充电器 未知 无线充电 其他条件 应用名单 移动网络 热点 开发者选项 飞行模式 省电 勿扰 锁屏 否 是 运行试算 已删除 没有发现重复或重叠的场景 请先在场景中心保存一个场景 场景名称必须唯一 配置已变化 请重新打开 保存未确认 已保存 请填写有效的输入值 受限 此组条件未限制 无线", "feeds11": "本机事件记录 记忆合并监听启动失败 默认关闭 重复握手失败或短时间退出后 半小时内重启优先使用兼容模式 关闭记录会清除两份轮转文件 应用设置 事件类型 读取最近事件 复制订阅命令 设备检查 检测可用信号 查看授权保护 文件模式不代表正在传输 系统未报告的状态显示 unknown 授权保护检查已保存的公钥变化 无法判断当前连接的是哪台电脑 以当前授权为基准 停用授权保护 清除事件记录 设置未确认 已保存 事件类型错误 暂无记录 保护基准 个公钥 授权保护未开启 n当前可见 无 尚无可用公钥记录 确认已核对这 开启后 出现新公钥或记录不可读时将限制 USB 调试 此操作不会授予电脑权限 保存未确认 确认停用已保存公钥变化保护", "desk11": "按编号分别保存本地偏好、壁纸、搜索与查看记录 仅对当前 WebView 的数据分区生效 模块日志和系统开关仍由整台设备共享 本地用户编号 切换本地空间 卡片布局 双列布局（宽屏） 整行 半行 在个性化与工具中拖动调整顺序 宽度不足时自动改为单列 重要安全提示固定显示 快捷操作长按 应用布局与长按 本地偏好历史 可撤销当前空间内的偏好更改 完成所有更改后重新加载 小型更改跨会话保留 12 项。配置恢复支持联合撤销 撤销偏好 重做偏好 重新加载 已应用 将重新加载页面 未保存的编辑会丢失 已更新", "guides11": "一加 检查 USB 默认配置、连接时用途选择和开发者选项 若拔线后重新开启 比较事件记录中的 ADB 与 DEV 时间 小米 区分 USB 调试、USB 调试（安全设置）和 USB 安装 请先检查普通 USB 调试回读和系统授权窗口 三星 若自动拦截器限制 USB 命令 检查系统安全提示 不要为测试关闭系统防护 华为 荣耀 检查 USB 连接方式和仅充电模式调试限制 HDB 与 ADB 可能独立 不能仅据 HDB 状态判断 插线后检查 USB 用途弹窗与调试授权 如果充电状态正常但无数据连接 换数据线复查接口角色 类原生 在开发者选项中核对已授权电脑、无线配对和默认 USB 配置 检查系统版本是否允许访问调试服务 其他系统 先查看本机检查中的权限和开关读数 再对比运行中心的事件模式与日志 读取受限时尝试兼容模式 排查顺序 数据线、系统开关、无线占用、模块规则、事件监听、回读 导出日志前请检查隐私信息", "people10": "按前台用户分别保存规则 切换前台后自动匹配 系统调试开关仍由整台设备共享 无法识别用户时采取保守限制 用户编号 读取该用户 查看已安装应用 禁止开启的通道 移除该用户规则 USB 调试 无线调试 两者 限制条件 该用户的所有应用 名单以外 命中名单 每行一个包名 保存该用户规则 筛选可见包名 用户编号无效 可见用户 n已有独立规则 无 请先读取该用户 可见 项 最多展示前 40 个匹配项 无效包名 确认更新用户 的限制 可能断开调试 配置变化 请重新打开 未能确认更新 已保存并回读", "signals": "自动监听开启时生效 仅在拔线、USB 调试已关且确认无线未使用时 尝试关闭开发者选项 部分系统关闭开发者选项会重置其他设置 断线时纠正开发者选项 监听内存增长提醒（KB） 保存保护 检查系统信号 修复并复查 内存检查最多每五分钟一次 默认关闭 网络信息是系统报告的可见传输类型 无法证明某个应用的实际路由 排查建议 请选择有效参数 断线后会尝试关闭开发者选项 确认开启 保存未确认 已保存 检查并修复主配置 重置读取接口 重新启动自动监听 会中断临时会话 移动网络 无线局域网 热点 开发者选项 飞行模式 省电 勿扰 是 否 无法读取 未知 用户 有监听记录的天数 检查开发者选项里的 USB 调试和 USB 调试（安全设置） 两项用途不同 检查系统的 USB 默认配置和连接时弹出的用途选择 观察拔线后调试开关有无被重新打开 检查自动拦截器是否限制 USB 命令 无需为了测试降低系统防护 检查系统开发者选项、USB 连接提示及数据线是否支持传输 n若事件监听反复退出 在运行模式中试用兼容模式 再查看全局日志", "sandbox10": "模拟演示 不读写系统 仅演算当前选择的条件 便于检查场景冲突与故障 连接 已连接 未连接 插入自动开启 安全限制 无线调试占用 模拟故障 正常 设置写入被拒绝 回读不一致 事件丢失 安全限制优先 要求关闭 已断线 按拔线关闭处理 插线且允许 要求开启 未启用插线开启 保持原状 模拟结果 开启请求与保护冲突 保护优先 保留共享 adbd 记录失败 检查权限 有限重试后复核系统开关 等待兜底检查 不假定操作成功", "operation": "运行模式 切换前请结束临时会话和无线定时 只读和演示暂停自动控制 仅记录保留监听 应用模式 读取观察记录 按现有规则执行 禁止控制与配置写入 记录插拔和开关变化 不改系统设置 暂停监听 允许手动操作 监听生效时保持 USB 调试关闭 跳过合并事件监听 增加诊断日志 延长兜底检查间隔 限制开启操作 首页模拟插拔、无线、锁屏和失败 其他页面为实况只读 未识别模式 请重新选择 切换模式会改变自动控制 继续 请重新检查模式 已切换 暂无记录", "flows": "插线 拔线 被拦截 已纠正 执行失败 到期 开发者选项变化 无线调试变化 进入场景 跳过 记日志 提醒 保存现场 关闭无线调试 锁定 USB 停止后续链 开启 关闭 每次 每次连接 每次开机 每天 请选择动作 避免重复 停止只能放在最后 按场景名称绑定 同名共用 改名后需要重新绑定 按列表顺序执行 最多 12 条 试算仅列出已保存且启用的匹配项 不执行动作 不计算冷却 事件 状态 冷却（秒） 频率 动作 添加到列表 试算事件 保存列表 秒 编辑 更新第 条 更新后请保存列表 上移 删除 已达上限 已加入 保存后生效 请先更新正在编辑的条目 包含关闭无线调试或锁定 USB 的动作 确认启用这些配置 确认覆盖动作链列表 保存未确认 已保存 没有匹配项", "history9": "保留最近 5 份模块配置 恢复会覆盖规则和应用列表 不包括配对、锁、临时会话和浏览器偏好 新建恢复点 撤销配置 重做配置 将替换模块配置并重新加载页面 继续 恢复 恢复这份配置并重新加载 恢复点已变化 请重新进入 仅在打开页面或手动采样时读取 RSS 变化只用于排查 不能据此判断耗电 重新采样 RSS 较上次变化", "performance9": "仅在打开页面或手动采样时读取 RSS 变化只用于排查 不能据此判断耗电 重新采样 RSS 较上次变化", "limits": "低电量限制 恢复电量 过热限制 降温恢复 主用户首次解锁前限制 系统省电时限制 勿扰时限制 电池健康非正常时限制 接口潮湿或无法判断时限制 拔线后尝试关闭开发者选项 记录会话报告 飞行模式时限制 退出应用保护后等待 秒 自动开启次数 自动开启冷却 限 USB 自动化 总开关开启后运行 传感器条件缺少读数时按保护处理 请先去 本机检查 核实接口 尤其是潮湿检测 触发与恢复 电量和温度各填两个值 两个都填 0 关闭 电量恢复值更高 温度恢复值更低 温度只读取电池节点 系统条件 执行策略 不限制 每次连接一次 每天一次 每次开机一次 次数只统计普通自动开启成功 不延迟关闭 应用保护等待 0 300 秒 冷却 0 60 秒 首次解锁指 Android 用户 0 开发者选项只在已确认 USB 关闭、仍断线且无线未占用时尝试关闭 系统查询会增加开销 保存策略 加载默认 连接结束报告 开启后最多保留 40 条 时长按监听器观察到的状态估算 重启监听会中断记录 三十秒内连续三次断开可触发异常提醒 读取记录 复制报告 清空 请检查整数和等待时间 恢复电量须大于低电量限制 恢复温度须至少 20 且低于过热限制（最高 60 确定保存 保护生效可能断开调试 配置已变化 需要重新载入 保存未确认 执行策略已保存 n连接 调试约 变化 次 失败 暂无报告 请先读取记录 已复制 清空连接报告 已清空", "inspector": "只检查本机开关、属性与最近一次裁决 端口配置不代表端口正在监听 系统未提供的数据标为未知 重新检查 复制报告 查询用户编号 重测读取接口 本机检查历史 最多保存 12 次检查摘要 仅在进入本页或手动刷新时更新 清除历史 常见问题与排查顺序 拔线后仍显示开启时 先检查总开关、手动接管、关闭延迟和回读结果 查看运行中心的 adbd 与无线状态 再看故障现场 无线占用时不要强停共享进程 插线后没有自动开启时 检查安全锁、命中规则、连接类型、次数上限和首次解锁状态 识别受限的设备可关闭不适用的传感器条件 系统通知受管理器权限和系统限制 失败时可切换为本地提醒 关掉自动监听后后台规则、报告和自动纠正暂停 当前首选读取接口 模块版本 数据区可用 KB 模块路径 启动完成 系统调试构建 授权验证属性 有线连接 USB 调试 无线调试 开发者选项 当前 USB 模式 默认 USB 模式 TCP 配置 TLS 配置 持久 TCP 配置 发现潮湿检测节点 最近规则 回读结果 目标 事件次数 计时唤醒 命中场景 条件缺失 嵌套条件 模块和界面版本未确认一致 建议重新打开管理器 拔线后仍开启 检查手动接管与关闭规则 无线调试可能正在使用 adbd 进程仍运行 请确认其他调试用途 系统调试属性较宽松 请核对授权设置 检测到传统网络调试配置 最近回读失败 请检查故障现场 数据分区可用空间不足 10 MiB 当前可读取字段未发现上述异常 未知 已复制报告 可见用户编号 系统未返回用户编号", "nested": "同时满足 任一满足 取反 电量不高于 温度不低于 正在充电或已充满 无线供电 数据连接 充电器 连接类型未知 前台命中应用保护名单 存在 Wi Fi 网络 存在移动网络 存在 VPN 网络 热点开启 开发者选项已开 飞行模式 省电模式 勿扰模式 锁屏 条件格式错误 最多 63 个节点 请检查条件结构 开启后 命中时禁止 USB 调试 条件可嵌套 其他保护仍独立生效 最终结果未知时也会禁止开启 嵌套保护 填入示例 撤销 重做 保存条件 试算当前编辑内容 试算不改变手机状态 电量和温度留空表示未知 电量 电池温度 充电状态 未知 未充电 充电 连接类型 缺读数 数据 类型未知 否 是 试算 或 且 非 根 第 层条件 修改后请保存 请检查电量和温度范围 参数无效 未命中 命中 限制 USB 结果未知 按保护处理 未确认 关闭并清除嵌套表达式 应用后可能断开 USB 调试 继续吗 配置已变化 请重新进入 保存未确认 已保存", "ports": "按需读取 USB、供电和 Type C 节点 连续检测每两秒采样一次 最多 30 次 离开后停止 不读取设备序列号 单次读取 连续检测 停止 电池估算功率曲线 音频 人机输入 存储 集线器 视频 厂商接口 已连接 未连接 未知 电池温度 电池端估算 个样本 状态变化 次 按 A 估算电池端功率绝对值 不代表充电器输出 缺失读数留空 USB 接口", "migration": "包含安全与省电、时间表、组合保护、场景、提醒、嵌套条件、执行策略和动作链 合并基础配置请用设置中的整合加密备份 文本可能包含网络名、应用包名 勿公开 档案名称 例如 一加 日常 存为本机档案 生成备份文本 加密档案密码 生成加密文本 密码至少 10 位 加密仅适用于此按钮生成的文本 本机档案、恢复点和普通文本仍为明文 导入加密文本时填写密码后校验 粘贴备份或选择本机档案 校验并比较 恢复高级配置 恢复前自动备份当前八项 应用时会覆盖八项设置 可能断开调试 档案最多保留 10 份 存放在本管理器的 WebUI 本地存储 安全与省电 时间表 组合保护 场景 提醒 嵌套条件 执行策略 动作链 删除 删除此本机档案 设为本机默认 机型不可用 下次打开本页时自动选择 恢复前可核对差异 已选择本机默认档案 校验后可恢复 页面已切换 本机 数据格式无效 档案已保存 WebView 不支持加密 已生成加密文本 内容过长 格式不识别 模块校验失败 将覆盖 与当前设置相同 保存恢复点并覆盖上述设置 只导入可信备份 配置变化 请重新比较 恢复前 恢复未确认 请检查实际状态 回读不一致 请核实或选择恢复前档案 已恢复并回读确认", "scenarios": "仅在自动监听运行时执行 符合任一场景即关闭所选通道 不主动开启无线 解除限制后 USB 按原规则处理 保存场景 全部暂停 全部启用 撤销 重做 核对用户应用 移除未安装项 新建场景 填入模板 选择模板 名称 关闭范围 星期 1 至 7 指定日期（优先） 开始 结束 起止相同为全天 指定日期不跨到次日 跨夜会覆盖当天凌晨与晚间 下列条件可留空 填写多项时全部满足才生效 电量不高于 前台用户编号 前台名单 命中时限制 名单以外限制 包名每行一个 留空不限制包名 同一用户的多个场景会叠加 需要区分分身时请填写对应用户编号 名单以外限制只对匹配该用户的前台生效 前台识别依赖系统输出 无法区分所有分屏窗口 条件缺失按保护处理 调试开关作用于整台设备 加入列表 清空表单 导入与导出 导入先预览 保存后替换 文本含包名及用户编号 生成文本 载入预览 七天安排 列出场景时间范围 电量和前台条件需在执行时判断 模拟已保存的场景和时间表 日期 时间 使用当前设备的电量与前台信息 不写系统 模拟判定 更新列表 编辑第 项 全天 次日 同日凌晨 同名 重复限制 还没有场景 已暂停 周 用户 名单外 命中 启停 编辑 复制 上移 删除 至 无 工作日保护 请先填写前台用户编号 应用列表不完整 已停止清理 可见 未找到 从表单移除这些包名 保存场景后生效 清空名单会改变规则范围 请手动确认 最多 24 项 包名只能使用字母、数字、下划线和点 请填写至少一个允许的包名 列表已更新 请保存 文件过大 格式错误 已载入 保存后生效 替换已存场景 可能断开调试 页面或配置已变化 请重新打开 未确认保存结果 场景已保存 请选择日期时间 未取得判定 限制有线 是 否 限制无线 n命中场景 缺少读数", "notices": "提醒方式 关闭 仅消息中心 尝试系统通知 记录范围 全部 异常 连接和规则 静默开始 静默结束 同一时刻表示不静默 系统通知最多每分钟一条 权限不足时保留本地记录 测试提醒属于连接类 保存设置 测试已保存设置 最近 80 条 刷新 清空 上次系统通知未送出 已转本地 上次通知命令已接受 是否显示由系统决定 暂无记录 检查时间 未确认保存结果 提醒设置已保存 清空提醒记录", "groups": "不限 电量不高于 电池温度不低于 电池状态 充电或充满 未充电 连接类型 数据 充电器 未知 无线供电 在线 离线 插线时从上到下判断 任一组命中即关闭 USB 调试 已选传感器无读数时按保护处理 名称仅保存在当前 WebUI 规则名称 组合方式 全部满足 任一满足 至少两项 至少三项 至少四项 五项 结果取反 关闭 开启 添加 保存全部 全部暂停 全部启用 测试已保存的组合保护 输入模拟值 未填写视为未知 这里只测试组合保护 不执行系统操作 开始模拟 组合规则数据无效 保护组 已启用 已暂停 全部 任一 取反 启停 上移 复制到表单 删除 条件数量不足或已达到 24 组上限 已添加 保存全部后生效 保存并启用所选规则 调试可能断开 配置已变化 请重新打开 保存未确认 组合保护已保存 至少选择一个模拟值 未命中 缺少读数 按保护处理 规则损坏 命中第 组", "security": "锁定 USB 解除锁定 关闭有线与无线 锁定结束临时会话 阻止模块开启 USB 调试 总开关关闭时不后台纠正外部改动 紧急关闭会锁定 USB 并关闭本次无线调试 可信 Wi 每行一个 留空不限制 禁止时段与温度等保护需要开启监听 插线稳定时间与原延迟取较长值 温度或充电状态无法读取时 已启用的相应保护会阻止调试 最多 8 个网络 每行一个名称 填写 Wi Fi 名称后 网络不匹配或无法识别会关闭无线调试 名称不能验证网络身份 无线保护按需约 10 秒复查 锁屏检查会增加耗电 省电档健康待机时最长 60 秒校准 保存策略 载入默认 关闭并锁定 USB 调试 解除锁定后可能立即按规则开启 继续吗 同时断开有线与无线调试 已锁定 USB 开关已关闭 已解除持久锁定 USB 关闭未确认 无线已关闭 无线未确认 无线关闭失败 策略文件异常 请加载默认值后保存 策略字段异常 请检查策略 Fi 最多 8 个 每个名称不超过 32 字节 保存后保护规则可能关闭调试 配置已被其他页面修改 请重新进入 保存未确认 策略已保存", "plan": "最多 32 条禁止时段 起止相同表示全天 跨午夜归开始日 每项独立生效 只限制调试 需要开启自动监听 一二三四五六日 关闭对象 添加时段 保存时间表 导入与分享 每行依次为星期数字、起止分钟、usb 复制下方文本即可分享 载入待保存 模拟已保存时段 星期 模拟 检查日期、时间和条数 更新禁止时段 当前连接可能断开 检测到外部修改 请重新载入 未确认保存 时间表已保存 请选择测试时间 未命中禁止时段 命中第 条 n仅计算时间表 不修改系统", "runtime": "刷新快照 校验运行文件 无线地址 环境检测 统计 JSON 仅在打开或刷新时采集 事件数与轨迹更新到上次裁决变化 未提供的硬件字段不展示 外部自动化与故障排查 在有 Root 权限的本机终端中使用 Tasker 等工具可调用同一脚本 不要向不可信应用授权 USB 已关闭而 adbd 在运行时 先排查无线调试与传统 TCP 端口 异常开启可到设置 全局日志查询写入线索 监听降级时到设置 诊断重新检测 命中场景 场景缺少读数 未确认监听进程 检测到 Root adbd 检测到 TCP 调试端口配置 请确认用途 系统 ADB 授权验证属性为 0 当前已降级为轮询 电池侧估算功率 未知 可用 未找到或无权读取 仅检查命令与节点可见性 实际权限以执行结果为准 运行文件与包内清单一致 校验不可用或文件有变化 请检查安装包 未检测到 WLAN 地址 请使用系统无线调试页面 复制无线调试地址 请长按地址复制", "journal": "记录来源 全局日志 故障现场 执行历史 连接记录 筛选 全部 异常 手动 监听 纠正 无线 查找关键词 刷新 每 5 秒刷新 复制筛选结果 最多查看最近 250 行全局日志或 20 条故障现场 离开本页或进入后台即停止刷新 复制前请检查隐私信息 调试时长统计 最近天数 失败 没有匹配记录 分钟 已记录 暂无统计 请在环境与熄屏中开启 已复制 停止刷新", "layout": "外观微调 拖动实时预览 松手保存 双击滑块恢复该项默认值 启用卡片微调 高对比度 减少动态效果 隐藏导航文字 增大触控区域 首页下拉刷新 状态增加下划线 读屏时播报规则变化 性能不足时简化玻璃 横滑触发距离 首页卡片 首页状态 取消勾选即可隐藏 告警仍然显示 各区域内独立排序 功能顺序 可在各功能内多选置顶 重置本页 测 90 帧 清空测试记录 暂无测试记录 下移 上移 重置本页布局和置顶 中位 慢帧 长任务 帧间隔中位数 最慢 测试期间可滑动页面"};
