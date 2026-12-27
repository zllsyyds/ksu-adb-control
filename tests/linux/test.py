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
 get) cat adb;;
 put) echo "$4" >>writes;if [ -e deny ];then echo SecurityException >&2;exit 1;fi;echo "$4" >adb;;
 esac''')
 exe(d/'getprop','case "$1" in sys.usb.state)echo adb;;sys.usb.config)echo mtp,adb;;init.svc.adbd)echo running;;esac')
 exe(d/'pidof','echo $PPID')
 exe(m/'bin/cable-event-x86_64','''echo $$ >helper;echo READY
 while [ -e state/watcher.pid ]; do
 if [ -f trigger ];then rm trigger;echo USB;fi
 sleep .1
 done''')
 def ctl(*args):return s.check_output(['sh',str(m/'bin/ctl.sh'),*args],env=env,text=True,timeout=5)
 def val(f):return f.read_text().strip() if f.exists() else ''
 log=st/'global.log';mode=st/'events.mode'
 def change(v):usb.write_text(str(v)+'\n');(d/'trigger').touch()
 w=s.Popen(['sh',str(m/'bin/usb_watch.sh'),str(m)],executable='/bin/bash',env=env)
 try:
  wait(lambda:val(adb)=='1');time.sleep(1)
  (d/'deny').touch();change(0);wait(lambda:'close=failed' in val(log))
  print('denied passed');(d/'deny').unlink()
  wait(lambda:val(adb)=='0',16);print('recovery passed')
  time.sleep(1);adb.write_text('1\n');(d/'trigger').touch()
  wait(lambda:val(adb)=='0',36);print('rebound passed')
  pid=int(val(d/'helper'));os.kill(pid,9);wait(lambda:'POLL' in val(mode))
  change(1);wait(lambda:val(adb)=='1');wait(lambda:'READY' in val(mode) and val(d/'helper')!=str(pid))
  print('reconnect passed')
  change(0);wait(lambda:val(adb)=='0');time.sleep(1)
  report=P(ctl('export-logs').strip().split('LOG=')[1]).read_text()
  for k in ('ADBD_UID=','MODULE_UID=','EVENT_MODE=READY','VERIFY=ok','ADBD_SERVICE=running','USB_STATE=adb','target=0','result=denied'):assert k in report,k
  print('export passed')
  assert 'ADB=1' in ctl('adb-on');time.sleep(1);assert val(adb)=='1'
  assert 'ADB=0' in ctl('adb-off')
  (m/'disable').touch();(d/'trigger').touch();w.wait(5)
  assert not mode.exists();print('manual and shutdown passed')
 finally:
  print(val(log)[-1500:])
  if w.poll()==None:w.kill();w.wait()
  (st/'watcher.pid').unlink(missing_ok=True)
