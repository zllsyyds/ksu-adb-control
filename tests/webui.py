# SPDX-FileCopyrightText: 2026 zllsyyds
# SPDX-License-Identifier: MIT
# 在浏览器里模拟管理器回调和发布 API，网络与设备命令均不出测试页面。
import os
from playwright.sync_api import sync_playwright
from pathlib import Path
with sync_playwright() as pw:
 b=pw.chromium.launch(executable_path=os.environ.get('CHROMIUM'),args=['--disable-gpu','--no-sandbox','--disable-dev-shm-usage'])
 # 小窗、大字、横屏和折叠屏展开尺寸。模拟的是可用视口，不模拟厂商的系统服务。
 for width,height,scale in [(320,640,1.3),(360,840,1),(393,840,1),(844,390,1),(600,840,1.3),(720,800,1),(1024,840,1)]:
  t=b.new_page(viewport=dict(width=width,height=height),locale='zh-CN')
  errors=[];t.on('pageerror',lambda e:errors.append(str(e)))
  t.add_init_script(r"""window.ksu={enableEdgeToEdge(){},toast(s){window.msg=s},moduleInfo(){return {id:'disable_adb_inte'}},exec(cmd,opts,cb){
 let r='';if(cmd.includes('finish-download')){window.completed=cmd;r='DOWNLOAD=ok'}
 if(cmd.includes('toggle STOP_ADBD')){window.toggled=true;r='STOP_ADBD=开启'}
 else if(cmd.includes('watcher-check'))r='WATCHER=1\nWATCHER_NEEDED=1\nUSB=0';
 else if(cmd.includes(' status'))r='WATCHER=1\nWATCHER_NEEDED=1\nUSB=0\nREASON=unplug\nTARGET=0\nADB='+(window.failed?'1':'0')+'\nVERIFY='+(window.failed?'failed':'ok')+'\nUSBFUNCS=adb\nDEV=1\nWIFI_ADB=0\nADBD_SERVICE=running\nADBD_PID=1234\nADBD_UID=0\nMODULE_UID=0\nWATCH_UID=0\nUSB_CONFIG=mtp,adb\nUSB_STATE=adb\nEVENT_MODE=READY';
 else if(cmd.includes('global-log'))r='[CHECK] verify=ok';
 else if(cmd.includes('config.prop'))r='AUTO_SWITCH=开启';
 else if(cmd.includes('shortcut-get'))r='status';
 setTimeout(()=>window[cb](0,r,''),5)
 }}""")
  t.set_default_timeout(10000)
  t.goto((Path(__file__).resolve().parents[1]/'webroot/index.html').as_uri())
  t.wait_for_function("stAdb.innerText.includes('关闭')")
  t.evaluate("scale=>document.documentElement.style.setProperty('--scale21',scale,'important')",str(scale))
  for page in ('functions','records','settings','home','settings'):
   t.locator('[data-page='+page+']').first.click()
   assert t.evaluate('port31.scrollWidth <= port31.clientWidth + 1'),(width,page)
   assert t.locator('.bottom-nav').evaluate('el=>{const r=el.getBoundingClientRect();return r.left>=-1&&r.right<=innerWidth+1&&r.bottom<=innerHeight+1}'),(width,page)
   if page=='functions':
    t.wait_for_selector('.search23 .select-trigger')
    assert t.evaluate('''() => {
      const query=featureFind.getBoundingClientRect()
      const mode=document.querySelector('.search23 .select-trigger').getBoundingClientRect()
      return query.width>100 && mode.width>80 && (query.right<=mode.left+1 || query.bottom<=mode.top+1)
    }'''),width
  # 断网打开关于页面，逐字比对协议原文，包括开头的空行和尖括号。
  t.context.set_offline(True)
  t.get_by_text('关于模块',exact=True).first.click()
  t.locator('#aboutRow').click()
  for i,name in enumerate(['LICENSE','licenses/Apache-2.0.txt','THIRD_PARTY_NOTICES.md']):
   item = t.locator('#licenseInfo details').nth(i)
   item.locator('summary').click()
   assert item.locator('pre').is_visible()
   assert item.locator('pre').text_content() == (Path(__file__).resolve().parents[1]/name).read_text()
   assert t.locator('#aboutModal .modal-panel').evaluate('el=>el.scrollWidth<=el.clientWidth+1')
   item.locator('summary').click()
  t.locator('#aboutClose').click()
  t.context.set_offline(False)
  t.locator('[data-settings-tab=appearance]').click()
  t.locator('[data-look=motion]').first.click()
  t.locator('#scroll29 + span').click()
  assert t.evaluate('document.documentElement.classList.contains("scroll29")')
  t.locator('#scroll29 + span').click()
  assert not t.evaluate('document.documentElement.classList.contains("scroll29")')
  t.evaluate("""() => {
    window.mode='missing';
    window.fetch=async url=>({
      ok:true,
      json:async()=>[
        {tag_name:'v999.0.0',prerelease:true},
        {tag_name:'v998.0.0',draft:true,prerelease:false},
        {tag_name:'v997.0.0',prerelease:false,assets:mode==='missing'?[]:[
          {name:'disable_adb_inte-v997.0.0.zip',state:'uploaded',size:4,digest:'sha256:8dcc7e601606217f3b754766511182a916b17e9a26a94c9d887104eba92e9bb2'}]}
      ],
      arrayBuffer:async()=>new Uint8Array([80,75,3,mode==="bad"?5:4]).buffer
    });
    btnCheckUpdate.click();
  }""")
  t.wait_for_function("updateResult.textContent.includes('缺少可验证')")
  assert not t.locator('#btnBuiltinDownload').count()
  t.evaluate("window.mode='bad'; btnCheckUpdate.click()")
  t.wait_for_function("!!document.getElementById('btnBuiltinDownload')")
  t.evaluate("document.getElementById('btnBuiltinDownload').click()")
  t.wait_for_function("downloadStatus.textContent.includes('失败')")
  assert not t.evaluate('!!window.completed')
  t.evaluate("window.mode='ok'; btnCheckUpdate.click()")
  t.wait_for_function("!!document.getElementById('btnBuiltinDownload')")
  t.evaluate("document.getElementById('btnBuiltinDownload').click()")
  t.wait_for_function("!!window.completed")
  assert 'v997.0.0' in t.evaluate('window.completed')
  t.evaluate("languageSelect.value='en';languageSelect.dispatchEvent(new Event('change'))")
  t.wait_for_function("document.documentElement.lang==='en'")
  assert t.evaluate("Array.from(document.querySelectorAll('[data-module-version]')).every(el=>el.textContent.startsWith(window.ADB_MODULE_VERSION+' ') && !el.textContent.includes('正式版'))")
  assert t.locator('#licenseHeading').text_content()=='Open source licenses'
  assert t.locator('#licenseInfo pre').nth(1).text_content()==(Path(__file__).resolve().parents[1]/'licenses/Apache-2.0.txt').read_text()
  assert not errors,errors
  print(width,height,scale,'导航、滚动条和更新检查通过')
  t.close()
