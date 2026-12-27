#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 zllsyyds
# SPDX-License-Identifier: MIT
# 在 Linux x86_64 上从仓库源码重建模块监听器。建议使用与 CI 一致的 JDK 21、SDK 35 和 NDK r27c。
# 先在临时目录完成五种架构的编译，再一起替换 bin 下的运行文件。
set -euo pipefail
cd "$(dirname "$0")/.."
sdk=${ANDROID_SDK_ROOT:?请设置 ANDROID_SDK_ROOT}
ndk=${ANDROID_NDK_HOME:-$sdk/ndk/27.2.12479018}
clang="$ndk/toolchains/llvm/prebuilt/linux-x86_64/bin/clang"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
javac -source 8 -target 8 -classpath "$sdk/platforms/android-35/android.jar" -d "$tmp" bin/AdbObserver.java
java -cp "$sdk/build-tools/35.0.0/lib/d8.jar" com.android.tools.r8.D8 --min-api 23 --lib "$sdk/platforms/android-35/android.jar" --output "$tmp" "$tmp"/*.class
for pair in aarch64:aarch64-linux-android23 armv7a:armv7a-linux-androideabi23 i686:i686-linux-android23 x86_64:x86_64-linux-android23 riscv64:riscv64-linux-android35; do
    arch=${pair%:*}
    flags=(--target="${pair#*:}" -Wall -Werror -Oz -Wl,-z,max-page-size=16384 -s bin/cable-event.c)
    "$clang" "${flags[@]}" -DUNIFIED -shared -fPIC -Wl,--no-undefined -o "$tmp/events-$arch.so"
    "$clang" "${flags[@]}" -fPIE -pie -o "$tmp/cable-event-$arch"
done
# CI 传入独立目录，避免重编译覆盖原有包里的文件。
out=${1:-bin}
mkdir -p "$out"
install -m644 "$tmp/classes.dex" "$out/observer.dex"
install -m644 "$tmp"/events-*.so "$out/"
install -m755 "$tmp"/cable-event-* "$out/"
