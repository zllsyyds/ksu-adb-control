#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 zllsyyds
# SPDX-License-Identifier: MIT
# 用与监听器相同的 SDK 构建无线调试桥接。只转换入口类，以免打包 Android 占位接口。
set -euo pipefail
cd "$(dirname "$0")/.."
sdk=${ANDROID_SDK_ROOT:-}
android=${ANDROID_JAR:-$sdk/platforms/android-35/android.jar}
d8=${D8_JAR:-$sdk/build-tools/35.0.0/lib/d8.jar}
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
java -m jdk.compiler/com.sun.tools.javac.Main -encoding UTF-8 -source 8 -target 8 -g:none -classpath "$android" -d "$tmp" scripts/bridge/android/*/*.java scripts/bridge/Bridge.java
java -cp "$d8" com.android.tools.r8.D8 --release --min-api 23 --lib "$android" --output "$tmp" "$tmp"/*.class
install -m644 "$tmp/classes.dex" "${1:-bin/bridge.dex}"
