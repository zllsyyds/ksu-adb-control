# SPDX-FileCopyrightText: 2026 zllsyyds
# SPDX-License-Identifier: MIT
"""本地离线切换全部语言。指定 --screenshots 才会重拍文档截图。"""
import os
import sys
from pathlib import Path
from playwright.sync_api import sync_playwright
from web_fixture import BRIDGE

ROOT = Path(__file__).resolve().parents[1]
URL = (ROOT/'webroot/index.html').as_uri()
CHANGE = """code => {
  languageSelect.value = code;
  languageSelect.dispatchEvent(new Event('change'));
}"""


def select(page, code, expected=None):
    page.evaluate(CHANGE, code)
    page.wait_for_function("code=>document.documentElement.lang===code", arg=expected or code)


def pictures(browser):
    page = browser.new_page(viewport={"width": 412, "height": 916}, device_scale_factor=2,
                            locale='zh-CN', color_scheme='light', offline=True)
    page.add_init_script(BRIDGE.replace('USBFUNCS=adb', 'USBFUNCS=mtp').replace('USB_STATE=adb','USB_STATE=mtp')
                         .replace('USB_CONFIG=mtp,adb', 'USB_CONFIG=mtp').replace('ADBD_SERVICE=running','ADBD_SERVICE=stopped')
                         .replace('ADBD_PID=1234','ADBD_PID=').replace('AUTO_SWITCH=开启',r'AUTO_SWITCH=开启\nPLUG_ADB_ON=开启\nUNPLUG_ADB_OFF=开启'))
    page.goto(URL)
    page.wait_for_function("stAdb.innerText.includes('关闭')")
    for name in ('home','functions','plug','records','general','appearance'):
        if name == 'appearance':
            page.emulate_media(color_scheme='dark')
            page.locator('[data-settings-tab=appearance]').click()
        elif name == 'plug':
            page.locator('.index19 button').nth(1).click()
            page.locator('[data-feature=plug]').first.click()
            page.wait_for_selector('#feature-plug')
        else:
            tab = 'settings' if name == 'general' else name
            page.locator(f'[data-page={tab}]').first.click()
        page.wait_for_timeout(580)
        page.evaluate("port31.scrollTop=0")
        page.screenshot(path=ROOT/'assets'/f'{name}.png', animations='disabled')
        print(name, page.locator('body').inner_text()[:48].replace('\n',' '))
    page.close()


def check(browser):
    page = browser.new_page(viewport={'width':360, 'height':800}, locale='zh-CN', offline=True)
    errors = []
    page.on('pageerror',lambda e: errors.append(str(e)))
    page.add_init_script(BRIDGE)
    page.goto(URL)
    page.wait_for_function("stAdb.innerText.includes('关闭')")
    codes = page.evaluate("Array.from(languageSelect.options, o=>o.value).filter(c=>!['system','zh-CN'].includes(c))")
    assert len(codes) == 22
    assert not page.evaluate("performance.getEntriesByType('resource').some(r=>r.name.includes('/lang-'))")
    page.evaluate("""() => {
      const node=document.createElement('span');
      node.id='languageProbe';node.setAttribute('title','保存');node.textContent='USB 调试';
      document.body.append(node)
    }""")
    # 模拟第二个空间写入时容量不足，先写的空间也应回到原状态。
    assert page.evaluate("""() => {
      const key='adb_control_theme', other='space11.42.'+key;
      const original=Storage.prototype.setItem, before=Store11.pack(['0','42'],true);
      const next=JSON.parse(JSON.stringify(before));
      next['0'].data[key]='light'; next['42'].data[key]='dark';
      let rejected=false;
      Storage.prototype.setItem=function(k,v){
        if(k===other && v==='dark')throw new DOMException('full','QuotaExceededError');
        return original.call(this,k,v);
      };
      try{ Store11.unpack(next,true) }catch(e){ rejected=e.name==='QuotaExceededError' }
      finally{Storage.prototype.setItem=original}
      const after=Store11.pack(['0','42'],true);
      return rejected && after['0'].data[key]===before['0'].data[key] &&
             after['42'].data[key]===before['42'].data[key];
    }""")
    for code in codes:
        select(page, code)
        result = page.evaluate("""code=>{
          const dict=window.__ADB_LOCALES.translations[code];
          return [Object.keys(window.__ADB_LOCALES.translations).length===1,
            licenseHeading.textContent===dict['开源许可'],
            languageProbe.title===dict['保存'], languageProbe.textContent===dict['USB 调试'],
            document.querySelector('[data-page=settings] span:last-child').textContent===dict['设置'],
            document.querySelector('.styles18 button').textContent===dict['原生简约'],
            document.querySelector('.strip18 button').textContent===dict['全部'],
            port31.scrollWidth<=port31.clientWidth+1,languageSelect.value===code]
        }""",code)
        assert all(result), (code,result)
        page.evaluate("languageProbe.textContent='刷新状态'")
        page.wait_for_function("languageProbe.textContent===window.translate12('刷新状态')")
        page.evaluate("languageProbe.textContent='USB 调试'")
    page.evaluate("() => { const fn = " + CHANGE + "; fn('fr'); fn('en'); fn('zh-CN'); }")
    page.wait_for_function("!document.querySelector('script[src^=\"lang-\"]')")
    assert page.evaluate("""document.documentElement.lang==='zh-CN' &&
        languageProbe.textContent==='USB 调试' && languageProbe.title==='保存' &&
        document.querySelector('.strip18 button').textContent==='全部'""")
    # file:// 资源不一定经过网络拦截器。直接让浏览器读取不存在的本地脚本。
    page.evaluate("""() => {
      const append=document.head.append.bind(document.head);
      window.missing=['lang-fr.js'];
      document.head.append=node=>{
        if (node.tagName==='SCRIPT' && missing.some(name=>node.src.endsWith('/'+name))) {
          node.src='lang-unavailable.js';
        }
        return append(node);
      };
    }""")
    page.wait_for_function('Object.keys(window.__ADB_LOCALES.translations).length===0')
    select(page, 'fr','en')
    assert page.evaluate("languageSelect.value==='fr' && licenseHeading.textContent==='Open source licenses'")
    select(page,'zh-CN')
    page.evaluate("missing.push('lang-en.js')")
    select(page,'fr','zh-CN')
    page.wait_for_function("!document.querySelector('script[src^=\"lang-\"]')")
    assert page.evaluate("languageProbe.title==='保存' && languageSelect.value==='fr'")
    page.evaluate("""() => {
      missing.length=0;
      const append=document.head.append.bind(document.head);
      document.head.append=node=>{
        if(node.src?.endsWith('/lang-fr.js')) throw new Error('blocked');
        return append(node);
      };
      window.__ADB_LOCALES.register('fr','outdated',['wrong']);
    }""")
    select(page,'fr','en')
    assert page.evaluate("languageSelect.value==='fr' && Object.keys(__ADB_LOCALES.translations).join()==='en'")
    assert not errors,errors
    print('22 languages, live updates, rapid switching and offline fallback passed')


with sync_playwright() as pw:
    b = pw.chromium.launch(executable_path=os.environ.get('CHROMIUM'),args=['--disable-gpu','--no-sandbox','--disable-dev-shm-usage'])
    if '--screenshots' in sys.argv:
        pictures(b)
    else:
        check(b)
        import tempfile
        import zipfile
        version = next(s.split('=',1)[1] for s in (ROOT/'module.prop').read_text().splitlines() if s.startswith('version='))
        with tempfile.TemporaryDirectory() as tmp, zipfile.ZipFile(ROOT/'dist'/f'disable_adb_inte-{version}.zip') as package:
            for name in package.namelist():
                if name.startswith('webroot/'):
                    package.extract(name, tmp)
            URL = (Path(tmp)/'webroot/index.html').as_uri()
            check(b)
