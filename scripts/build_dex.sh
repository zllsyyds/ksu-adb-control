#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 zllsyyds
# SPDX-License-Identifier: MIT
# 在独立目录编译两个入口，不把占位接口写入手机。
set -euo pipefail
cd "$(dirname "$0")/.."
sdk=${ANDROID_SDK_ROOT:?请设置 ANDROID_SDK_ROOT}
out=${1:-bin}
mkdir -p "$out"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
export LC_ALL=C.UTF-8 TZ=UTC
bash scripts/build_bridge.sh "$tmp/bridge.dex"
android="$sdk/platforms/android-35/android.jar"
java -m jdk.compiler/com.sun.tools.javac.Main -encoding UTF-8 -source 8 -target 8 -g:none -classpath "$android" -d "$tmp" bin/AdbObserver.java
java -cp "$sdk/build-tools/35.0.0/lib/d8.jar" com.android.tools.r8.D8 --release --min-api 23 --lib "$android" --output "$tmp" "$tmp"/*.class
install -m644 "$tmp/classes.dex" "$out/observer.dex"
install -m644 "$tmp/bridge.dex" "$out/bridge.dex"
