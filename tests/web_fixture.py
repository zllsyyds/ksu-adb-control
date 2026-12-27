# SPDX-FileCopyrightText: 2026 zllsyyds
# SPDX-License-Identifier: MIT
"""本地 WebUI 测试的模拟管理器。不会执行任何设备命令。"""
BRIDGE = r"""window.ksu={enableEdgeToEdge(){},toast(s){window.msg=s},moduleInfo(){return {id:'disable_adb_inte'}},exec(cmd,opts,cb){
 let r='';if(cmd.includes('finish-download')){window.completed=cmd;r='DOWNLOAD=ok'}
 if(cmd.includes('toggle STOP_ADBD')){window.toggled=true;r='STOP_ADBD=开启'}
 else if(cmd.includes('audit31'))r=window.auditData||'';
 else if(cmd.includes('watcher-check'))r='WATCHER=1\nWATCHER_NEEDED=1\nUSB=0';
 else if(cmd.includes(' status'))r='WATCHER=1\nWATCHER_NEEDED=1\nUSB=0\nREASON=unplug\nTARGET=0\nADB='+(window.failed?'1':'0')+'\nVERIFY='+(window.failed?'failed':'ok')+'\nUSBFUNCS=adb\nDEV=1\nWIFI_ADB=0\nADBD_SERVICE=running\nADBD_PID=1234\nADBD_UID=0\nMODULE_UID=0\nWATCH_UID=0\nUSB_CONFIG=mtp,adb\nUSB_STATE=adb\nEVENT_MODE=READY';
 else if(cmd.includes('global-log'))r='[CHECK] verify=ok';
 else if(cmd.includes('config.prop'))r='AUTO_SWITCH=开启';
 else if(cmd.includes('shortcut-get'))r='status';
 setTimeout(()=>window[cb](0,r,''),5)
 }}"""
