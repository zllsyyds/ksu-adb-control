// SPDX-FileCopyrightText: 2026 zllsyyds
// SPDX-License-Identifier: MIT
// 仅供编译器识别系统接口，绝不随桥接代码打包。运行时由 Android 提供实现。
package android.os;
public class ServiceManager {
    public static native IBinder getService(String name);
}
