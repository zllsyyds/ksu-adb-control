# SPDX-FileCopyrightText: 2026 zllsyyds
# SPDX-License-Identifier: MIT
# 在独立临时目录模拟系统状态，不调用真实手机。
import subprocess as s,time,tempfile,shutil,os
from pathlib import Path as P
def wait(f,n=6):
 t=time.monotonic()
 while time.monotonic()-t<n:
  if f():return
  time.sleep(.06)
 raise AssertionError('timeout')
with tempfile.TemporaryDirectory() as root:
 d=P(root);m=d/'mod';shutil.copytree(P(__file__).resolve().parents[2],m,ignore=shutil.ignore_patterns('packages','dist','.git','tests'));st=d/'state';st.mkdir();u=d/'usb';u.mkdir();usb=u/'connected';usb.write_text('1\n');adb=d/'adb';adb.write_text('0\n')
 env=dict(os.environ,PATH=root+':'+os.environ['PATH'],DISABLE_ADB_DATA_DIR=root,USB_SYSFS_ROOT=root,DISABLE_ADB_EXPORT_DIR=root)
 def exe(file,code):
  file.write_text('#!/bin/sh\ncd "$DISABLE_ADB_DATA_DIR"\n'+code+'\n');file.chmod(0o755)
 exe(d/'settings','''case "$1" in
 list) echo adb_enabled=$(cat adb);echo adb_wifi_enabled=0;echo development_settings_enabled=1;;
 get) if [ "$3" = adb_wifi_enabled ];then cat wifi;else cat adb;fi;;
 put) echo "$4" >>writes;if [ -e deny ];then echo SecurityException >&2;exit 1;fi;echo "$4" >adb;;
 esac''')
 exe(d/'getprop','case "$1" in sys.usb.state)echo adb;;sys.usb.config)echo mtp,adb;;init.svc.adbd)echo running;;esac')
 exe(d/'pidof','[ -e missing ] || echo 4567')
 exe(m/'bin/cable-event-x86_64','''echo $$ >helper;echo READY
 while [ -e state/watcher.pid ]; do
 if [ -f trigger ];then rm trigger;echo USB;fi
 sleep .1
 done''')
 def ctl(*args):return s.check_output(['sh',str(m/'bin/ctl.sh'),*args],env=env,text=True,timeout=5)
 def val(f):return f.read_text().strip() if f.exists() else ''
 log=st/'global.log';mode=st/'events.mode'
 def change(v):usb.write_text(str(v)+'\n');(d/'trigger').touch()
 exe(d/'id','cat uid')
 exe(d/'getprop','case "$1" in init.svc.adbd)cat daemon;; *) if [ -f "$1" ];then cat "$1";fi;;esac')
 exe(d/'setprop','echo "$@" >>actions;case "$1" in ctl.stop)echo stopped >daemon;;ctl.start)echo running >daemon;;esac')
 def put(f,v):(d/f).write_text(v+'\n')
 put('uid','0');put('daemon','running');put('wifi','0');put('adb','1')
 cfg=d/'config.prop';cfg.write_text('AUTO_SWITCH=关闭\n')
 act=d/'actions'
 (d/'deny').touch()
 ctl('adb-off');assert not act.exists()
 assert ctl('toggle','STOP_ADBD').strip()=='STOP_ADBD=开启'
 for f,v in [('wifi','1'),('wifi','unknown'),('uid','2000'),('persist.adb.tls_server.enable','1'),('service.adb.tls.port','33773'),('service.adb.tcp.port','5555'),('persist.adb.tcp.port','5555')]:
  put(f,v);ctl('adb-off');assert not act.exists(),f;put(f,'0')
 print('disabled, WiFi, TLS, TCP, unknown, non-root PASS')
 (d/'deny').unlink();put('daemon','stopped');ctl('adb-off');assert not act.exists()
 put('daemon','running');(d/'missing').touch();ctl('adb-off');assert not act.exists();(d/'missing').unlink()
 import threading
 threading.Timer(.78,lambda:put('wifi','1')).start()
 ctl('adb-off');assert not act.exists();put('wifi','0')
 print('normal exit, missing pid, wireless changed PASS')
 ctl('adb-off');assert val(act)=='ctl.stop adbd',val(log)[-900:]
 assert val(adb)=='0'
 print('manual switch 0 PASS')
 ctl('adb-on');act.unlink()
 put('adb','1');(d/'deny').touch()
 ctl('adb-off');assert val(act)=='ctl.stop adbd';assert 'ADBD_SERVICE=stopped' in ctl('status')
 (d/'deny').unlink();ctl('adb-on');assert val(act).endswith('ctl.start adbd')
 print('ordinary success and manual failure/restart PASS')
 cfg.write_text(cfg.read_text().replace('AUTO_SWITCH=关闭','AUTO_SWITCH=开启'))
 w=s.Popen(['sh',str(m/'bin/usb_watch.sh'),str(m)],executable='/bin/bash',env=env)
 try:
  wait(lambda:mode.exists());time.sleep(1)
  (d/'deny').touch();change(0)
  wait(lambda:val(act).count('ctl.stop')==2,8)
  assert 'retry=3' in val(log)
  print('auto fallback PASS')
  (d/'deny').unlink();change(1);wait(lambda:val(act).count('ctl.start')==2)
  print('reconnect PASS')
  time.sleep(1)
  act.unlink()
  change(0)
  wait(lambda:val(act)=='ctl.stop adbd')
  assert val(adb)=='0'
  time.sleep(.65);put('daemon','running')
  wait(lambda:val(act).count('ctl.stop')==2)
  time.sleep(.55);put('daemon','running')
  ctl('adb-off')
  assert val(act).count('ctl.stop')==2
  print('auto switch 0 and relaunch limit PASS')
  (m/'disable').touch();change(0);w.wait(4)
 finally:
  if w.poll()==None:w.kill();w.wait()
  (st/'watcher.pid').unlink(missing_ok=True)
