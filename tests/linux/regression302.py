# SPDX-FileCopyrightText: 2026 zllsyyds
# SPDX-License-Identifier: MIT
"""用独立目录模拟 Android 及 USB 事件。只启动临时模块，不操作真实手机。"""
import os
import shutil
import subprocess
import tempfile
import time
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]


class Regression302(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.d = d = Path(tmp.name)
        self.m = m = d / "mod"
        shutil.copytree(ROOT / "bin", m / "bin")
        self.st = d / "state"
        self.st.mkdir()
        (d / "usb").mkdir()
        self.env = dict(os.environ, PATH=str(d)+":"+os.environ["PATH"],
                        DISABLE_ADB_DATA_DIR=str(d), USB_SYSFS_ROOT=str(d),
                        DISABLE_ADB_EXPORT_DIR=str(d))
        for key, value in {"usb/connected":1, "dev":1, "wifi":0, "adb":0, "awake":0}.items():
            self.write(key, value)
        (d/"sh").symlink_to("/bin/bash")
        self.stub(d/"settings", """
case "$1" in
 list) echo adb_enabled=$(cat adb);echo adb_wifi_enabled=$(cat wifi);echo development_settings_enabled=$(cat dev);;
 get|put)
 case "$3" in
 adb_enabled) k=adb;;
 adb_wifi_enabled) k=wifi;;
 stay_on_while_plugged_in) k=awake;;
 development_settings_enabled) k=dev;;
 *)echo null;exit;;
 esac
 if [ "$1" = get ];then cat "$k";else echo "$4" >"$k"; fi;;
esac""")
        self.stub(d/"getprop", 'case "$1" in sys.usb.state)echo adb;;sys.usb.config)echo mtp,adb;;init.svc.adbd)echo running;;esac')
        self.stub(d/"pidof", "echo $PPID")
        self.stub(m/"bin/cable-event-x86_64", """
echo READY
while [ -e state/watcher.pid ];do
 if [ -f trigger ];then rm -f trigger; echo USB;fi
 sleep .1
done""")
        self.cfg = (ROOT/"config.prop").read_text()

    def stub(self, path, code):
        path.write_text('#!/bin/sh\ncd "$DISABLE_ADB_DATA_DIR"\n'+code+'\n')
        path.chmod(0o755)

    def write(self, key, value):
        (self.d/key).write_text(str(value)+'\n')

    def read(self, key):
        try:
            return (self.d/key).read_text().strip()
        except FileNotFoundError:
            return ""

    def ctl(self, *args, ok=True):
        p = subprocess.run(["sh",str(self.m/"bin/ctl.sh"),*args],env=self.env,
                           capture_output=True,text=True,timeout=12)
        self.assertEqual(p.returncode == 0, ok, (args,p.stdout,p.stderr))
        return p.stdout

    def wait(self, predicate):
        deadline = time.monotonic()+12
        while not predicate():
            if time.monotonic() > deadline:
                self.fail(self.read("state/global.log")[-800:])
            time.sleep(.1)

    def cable(self, plugged):
        self.write("usb/connected",plugged)
        (self.d/"trigger").touch()

    def start(self):
        (self.d/"config.prop").write_text(self.cfg)
        self.process = subprocess.Popen(["sh",str(self.m/"bin/usb_watch.sh"),str(self.m)],
                                        env=self.env, executable="/bin/bash")
        self.addCleanup(self.stop)
        self.wait(lambda:self.read("adb")=="1")
        time.sleep(.8)

    def stop(self):
        (self.m/"disable").touch()
        (self.d/"trigger").touch()
        try:
            self.wait(lambda:not self.read("state/watcher.pid"))
        finally:
            if self.process.poll() is None:
                self.process.terminate()
            self.process.wait(timeout=5)

    def test_audit_does_not_replay_a_dead_monitor(self):
        self.write('config.prop','AUTO_SWITCH=关闭')
        self.write('state/decision.v1','999999 unplug 0 0 none stop 5 0 failed')
        report = self.ctl('audit31')
        self.assertIn('END31=1',report)
        self.assertIn('LIVE31=0',report)
        self.assertIn('NEEDED31=0',report)
        self.assertNotIn('CHECK31=',report)
        self.assertNotIn('TARGET31=',report)
        self.assertEqual(self.read('adb'),'0')
        self.assertEqual(self.read('wifi'),'0')

    def test_session_stop_until_replug(self):
        self.start()
        self.ctl("session","stop")
        self.cable(1)
        self.wait(lambda:self.read("adb")=="0")
        old = self.read("state/watcher.pid")
        self.ctl("restart-watcher")
        self.wait(lambda:self.read("state/watcher.pid") not in ("",old)
                  and self.read("state/decision.v1").startswith(self.read("state/watcher.pid")+" "))
        self.assertEqual(self.read("adb"),"0")
        self.cable(0)
        self.wait(lambda:not self.read("state/connection.v1"))
        self.cable(1)
        self.wait(lambda:self.read("adb")=="1")

    def test_wifi_schedule_and_manual_enable(self):
        self.write("sched13.v1","test 1 weekly 1234567:00:00-24:00 - wifi 1 - - 1")
        self.write("wifi",1)
        self.start()
        self.assertTrue(self.read("state/rules13.block").startswith("0 1 "))
        self.assertEqual(self.read("wifi"),"0")
        self.ctl("wifi-on",ok=False)
        self.assertEqual(self.read("wifi"),"0")
        self.assertEqual(self.read("adb"),"1")

    def test_disable_restores_stay_awake(self):
        self.cfg = self.cfg.replace("PLUG_KEEP_AWAKE=关闭","PLUG_KEEP_AWAKE=开启")
        self.write("awake",5)
        self.start()
        self.assertEqual(self.read("awake"),"7")
        self.ctl("toggle","AUTO_SWITCH")
        self.cable(0)
        self.assertEqual(self.read("awake"),"5")
        self.assertFalse((self.st/"stay_on_prev").exists())

    def test_delay_then_close_developer(self):
        self.write("limits.v1","0 0 0 0 0 0 0 0 0 1 0 0 0 0 0")
        self.cfg = self.cfg.replace("UNPLUG_DELAY=0","UNPLUG_DELAY=3")
        self.start()
        self.cable(0)
        time.sleep(.8)
        self.assertEqual((self.read("adb"),self.read("dev")),("1","1"))
        self.wait(lambda:self.read("adb")=="0")
        time.sleep(1)
        self.assertEqual(self.read("dev"),"0")

    def test_delay_respects_wireless_and_replug(self):
        # 延迟期间重新插入要取消旧任务，下一次拔线也不能中断无线调试。
        self.write("limits.v1","0 0 0 0 0 0 0 0 0 1 0 0 0 0 0")
        self.write("wifi",1)
        self.cfg = self.cfg.replace("UNPLUG_DELAY=0","UNPLUG_DELAY=3")
        self.start()
        self.cable(0)
        time.sleep(.8)
        self.cable(1)
        time.sleep(3.5)
        self.assertEqual((self.read("adb"),self.read("dev")),("1","1"))
        self.cable(0)
        self.wait(lambda:self.read("adb")=="0")
        time.sleep(1)
        self.assertEqual((self.read("wifi"),self.read("dev")),("1","1"))

    def test_manual_wifi_checks_before_first_event(self):
        self.write("sched13.v1","test 1 weekly 1234567:00:00-24:00 - wifi 1 - - 1")
        self.ctl("wifi-on",ok=False)
        self.assertEqual(self.read("wifi"),"0")
        self.write("sched13.v1","test 1 weekly 1234567:00:00-24:00 - usb 1 - - 1")
        self.assertIn("OK",self.ctl("wifi-on"))
        self.assertEqual(self.read("wifi"),"1")

    def test_usb_request_is_not_state(self):
        # 模拟只能写请求、读不到实际 USB 状态的 ROM。恢复失败时必须保留快照。
        subprocess.run(["sh","-c",'''
MODDIR="$1"
. "$MODDIR/bin/common.sh"
adb_get(){ echo 0; }
svc(){ return 1; }
cmd(){ return 1; }
getprop(){ case "$1" in sys.usb.config)cat "$STATE_DIR/request";;sys.usb.state)echo "$actual";;esac; }
setprop(){ echo "$2" > "$STATE_DIR/request"; }
echo ptp >"$STATE_DIR/request"
actual=ptp
RESTORE_USB_MODE=开启
usb_apply_named_mode mtp
[ "$(usb_method_get)" = failed ] || exit 11
actual=
usb_apply_named_mode mtp
[ "$(usb_method_get)" = failed ] || exit 12
usb_restore_mode
[ -f "$USB_PREV_FILE" ] || exit 13
actual=ptp
usb_restore_mode
[ ! -f "$USB_PREV_FILE" ] && [ "$(usb_method_get)" = restore ]
''',"mock",str(self.m)],env=self.env,check=True,timeout=15)


if __name__ == "__main__":
    unittest.main(verbosity=2)
