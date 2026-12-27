// SPDX-FileCopyrightText: 2026 zllsyyds
// SPDX-License-Identifier: MIT
// ctl.sh 用 app_process 按类名调用这三个入口。配对口令通过标准输入传入，不写日志。
import android.debug.IAdbManager;
import android.os.ServiceManager;
import java.util.Scanner;

class PairCancel {
    public static void main(String[] args) {
        IAdbManager.Stub.asInterface(ServiceManager.getService("adb")).disablePairing();
    }
}

class PairQr {
    public static void main(String[] args) {
        IAdbManager adb = IAdbManager.Stub.asInterface(ServiceManager.getService("adb"));
        Scanner input = new Scanner(System.in);
        adb.enablePairingByQrCode(input.nextLine(), input.nextLine());
    }
}

class UnpairHost {
    public static void main(String[] args) {
        // 参数为 ctl.sh 根据用户所选设备核对过的指纹。
        IAdbManager.Stub.asInterface(ServiceManager.getService("adb")).unpairDevice(args[0]);
    }
}
