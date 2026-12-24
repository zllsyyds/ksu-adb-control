# 构建与检查

当前 main 分支对应正式版 3.0.0，已包含预编译监听器和桥接文件，直接打包，无需 Android SDK 或 NDK。仅修改 WebUI 或脚本时，在仓库根目录运行以下命令即可。需要 Python 3.10+ 和 Node.js 20+。

```sh
python3 scripts/build_zip.py
python3 scripts/check_package.py
```

## 含原生监听器的版本

bridge.dex 使用预编译文件。修改 bin/cable-event.c 或 bin/AdbObserver.java 后，先重编监听器。使用 Linux x86_64、JDK 17、Android SDK Platform 35、Build Tools 35.0.0 和 NDK r27c。将 ANDROID_SDK_ROOT 指向 SDK；若 NDK 单独安装，另设 ANDROID_NDK_HOME。

```sh
bash scripts/build_events.sh
python3 scripts/build_zip.py
python3 scripts/check_package.py
```

编译脚本用 javac 和 D8 生成 DEX，用 NDK Clang 分别生成命令行助手和合并监听用的 JNI 库。打包脚本读取 module.prop。预发布包仅写入本地 dist 目录，频道由维护者手动更新。正式版另存固定文件名和 packages 下的版本包，不覆盖已有的不同内容。

GitHub Actions 在推送和合并请求中只做检查，不创建 Release，也不上传 ZIP。已发布的正式版可以通过 Telegram Release Publisher 补发。
