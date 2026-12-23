// SPDX-License-Identifier: MIT
import android.content.Context;
import android.database.ContentObserver;
import android.os.Handler;
import android.os.Looper;
import android.provider.Settings;
import android.system.Os;
import java.io.FileDescriptor;
import java.io.FileOutputStream;

public final class AdbObserver {
    static native int listen(String data,String state,String mod);
    static final FileOutputStream pipe = new FileOutputStream(FileDescriptor.out);
    static void send(String line) {
        try { pipe.write((line+"\n").getBytes("US-ASCII")); }
        catch (Exception e) { System.exit(3); }
    }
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
            public void onChange(boolean self) {
                if (!pending) { pending=true; h.postDelayed(notifyChange,60); }
            }
        };
        ctx.getContentResolver().registerContentObserver(
            Settings.Global.getUriFor("adb_enabled"),false,observer);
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
