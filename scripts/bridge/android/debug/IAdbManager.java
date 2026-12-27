// SPDX-FileCopyrightText: 2026 zllsyyds
// SPDX-License-Identifier: MIT
// 仅声明桥接需要的三个系统方法。系统没有对应接口时由 ctl.sh 报告不支持。
package android.debug;
import android.os.IBinder;
public interface IAdbManager {
    void disablePairing();
    void enablePairingByQrCode(String service, String password);
    void unpairDevice(String fingerprint);
    abstract class Stub {
        public static native IAdbManager asInterface(IBinder binder);
    }
}
