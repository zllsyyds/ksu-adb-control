// SPDX-FileCopyrightText: 2026 zllsyyds
// SPDX-License-Identifier: MIT
/* 系统事件接收。Android 通知设置或网络变化后，这里向监听器发简短消息。短时间内连续变化会合并，避免每次都启动命令。实际运行的是 observer.dex。 */
import android.content.Context;
import android.database.ContentObserver;
import android.os.Handler;
import android.os.Looper;
import android.provider.Settings;
import android.system.Os;
import java.io.FileDescriptor;
import java.io.FileOutputStream;

public final class AdbObserver {
    // 方法在原生动态库中实现。与 Java 共用进程可以减少常驻进程数量。
    static native int listen(String data,String state,String mod);
    static final FileOutputStream pipe = new FileOutputStream(FileDescriptor.out);
    // 将变化写到标准输出。另一端的监听脚本按行读取，每一行只代表一次提醒。
    static void send(String line) {
        try { pipe.write((line+"\n").getBytes("US-ASCII")); }
        catch (Exception e) { System.exit(3); }
    }
    // Android 通过 app_process 启动这里，不依赖额外安装的应用。
    public static void main(String[] args) throws Exception {
        Os.prctl(1, 9, 0, 0, 0); // PR_SET_PDEATHSIG, SIGKILL
        if (Os.getppid()!=Integer.parseInt(args[0])) return;
        if (Looper.myLooper()==null) Looper.prepareMainLooper();
        Class<?> at=Class.forName("android.app.ActivityThread");
        Object thread=at.getMethod("systemMain").invoke(null);
        Context ctx=(Context)at.getMethod("getSystemContext").invoke(thread);
        Handler h=new Handler(Looper.myLooper());
        ContentObserver observer=new ContentObserver(h) {
            boolean pending;
            final Runnable notifyChange=new Runnable() {
                public void run() { pending=false; send("ADB"); }
            };
            // 系统可能连续发出多次同类通知，延迟合并后再读取最终值。
            public void onChange(boolean self) {
                if (!pending) { pending=true; h.postDelayed(notifyChange,60); }
            }
        };
        ctx.getContentResolver().registerContentObserver(
            Settings.Global.getUriFor("adb_enabled"),false,observer);
        // A ROM can reject individual keys. Keep the core observer alive.
        final Runnable limited = new Runnable(){public void run(){send("LIMITED");}};
        for (String key : new String[]{"development_settings_enabled","adb_wifi_enabled","airplane_mode_on","low_power","zen_mode","wifi_on"}) {
            try {
                final String event = key.equals("development_settings_enabled") ? "DEV" :
                    key.equals("adb_wifi_enabled") ? "RADIO" : "CONTEXT";
                ctx.getContentResolver().registerContentObserver(Settings.Global.getUriFor(key),false,new ContentObserver(h) {
                    boolean pending;
                    final Runnable emit=new Runnable(){public void run(){pending=false;send(event);}};
            // 系统可能连续发出多次同类通知，延迟合并后再读取最终值。
                    public void onChange(boolean self){if(!pending){pending=true;h.postDelayed(emit,120);}}
                });
            } catch (RuntimeException unavailable) { h.removeCallbacks(limited); h.postDelayed(limited,2500); }
        }
        if (android.os.Build.VERSION.SDK_INT>=24 && args.length==5 &&
                new java.io.File(args[1],"nested.v1").isFile()) {
            try {
                String expression;
                try (java.io.BufferedReader r=new java.io.BufferedReader(new java.io.FileReader(new java.io.File(args[1],"nested.v1")))){expression=r.readLine();}
                if(expression!=null && expression.matches(".*\\b(vpn|cell|wlan)\\b.*")){
                    android.net.ConnectivityManager cm=(android.net.ConnectivityManager)ctx.getSystemService(Context.CONNECTIVITY_SERVICE);
                    cm.registerDefaultNetworkCallback(new android.net.ConnectivityManager.NetworkCallback(){
                        final Runnable changed=new Runnable(){public void run(){send("CONTEXT");}};
                        private void refresh(){h.removeCallbacks(changed);h.postDelayed(changed,500);}
                        public void onAvailable(android.net.Network n){refresh();}
                        public void onLost(android.net.Network n){refresh();}
                    });
                }
            } catch(Exception ignored){h.removeCallbacks(limited);h.postDelayed(limited,2500);}
        }
        if (args.length==5) {
            String abi=args[4];
            if (!android.os.Process.is64Bit()) {
                if (abi.equals("aarch64")) abi="armv7a";
                if (abi.equals("x86_64")) abi="i686";
            }
            System.load(args[3]+"/bin/events-"+abi+".so");
            new Thread("usb-events") {
                public void run() {
                    try { System.exit(listen(args[1],args[2],args[3])); }
                    finally { Runtime.getRuntime().halt(21); }
                }
            }.start();
        } else send("ADB_READY");
        Looper.loop();
    }
}
