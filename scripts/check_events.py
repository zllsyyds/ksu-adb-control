#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 zllsyyds
# SPDX-License-Identifier: MIT
"""检查监听器的目标架构、入口、DEX 描述符及重编译结果，不执行 Android 文件。"""
import difflib
import hashlib
import os
import re
from pathlib import Path
import struct
import subprocess
import sys

ROOT = Path(__file__).resolve().parents[1]
ARCH = {"aarch64": (2,183), "armv7a": (1,40), "i686": (1,3), "x86_64": (2,62), "riscv64": (2,243)}


def check(path):
    data = path.read_bytes()
    if path.suffix == ".dex":
        if not data.startswith(b"dex\n") or struct.unpack_from("<I", data, 32)[0] != len(data):
            raise ValueError(f"{path}: DEX 文件头异常")
        for key in (b"LAdbObserver;", b"listen", b"main", b"registerContentObserver", b"adb_enabled"):
            if key + b"\0" not in data:
                raise ValueError(f"{path}: 缺少 {key!r}")
    else:
        bits, machine = ARCH[path.stem.split("-")[-1]]
        if data[:6] != b"\x7fELF" + bytes([bits,1]) or struct.unpack_from("<HH", data, 16) != (3,machine):
            raise ValueError(f"{path}: ELF 类型或架构不符")
        # 区分可执行辅助程序与 JNI 动态库，避免文件名正确却装错了二进制。
        headers = subprocess.check_output(["readelf","-lW",path], text=True)
        if ("INTERP" in headers) != (path.suffix != ".so"):
            raise ValueError(f"{path}: ELF 加载方式不符")
        if path.suffix == ".so":
            symbols = subprocess.check_output(["readelf","--dyn-syms","-W",path], text=True)
            if not any(line.endswith(" Java_AdbObserver_listen") and "GLOBAL" in line and "UND" not in line for line in symbols.splitlines()):
                raise ValueError(f"{path}: 缺少 JNI 入口")
    return hashlib.sha256(data).hexdigest()


def dex_code(path):
    # javac 会把注释增删造成的行号变化带入 DEX。只忽略调试位置和文件偏移，
    # 保留类、字段、方法、异常表、操作数、常量及每条指令，不能只比入口名称。
    tool = Path(os.environ["ANDROID_HOME"])/"build-tools/35.0.0/dexdump"
    dump = subprocess.check_output([tool, "-d", path], text=True)
    lines = []
    for line in dump.splitlines():
        line = line.strip()
        if line.startswith(("Processing ", "Opened ", "positions", "locals")):
            continue
        if re.match(r"^0x[\da-f]+ line=", line):
            continue
        line = re.sub(r"^[0-9a-f]+: [^|]*\|", "", line)
        line = re.sub(r"^\[[0-9a-f]+\] ", "", line)
        if line:
            lines.append(line)
    if not any("invoke-" in line for line in lines):
        raise ValueError("DEX 反汇编没有方法调用")
    return lines


def compare_dex(original, rebuilt):
    left, right = dex_code(original), dex_code(rebuilt)
    if left != right:
        diff = difflib.unified_diff(left, right, n=1, lineterm="")
        raise SystemExit("DEX 指令或声明不一致\n" + "\n".join(list(diff)[:100]))
    print("DEX 摘要不同，反汇编指令和声明相符")


if __name__ == "__main__":
    for name in ["observer.dex"] + [pattern.format(arch) for arch in ARCH
                                    for pattern in ("events-{}.so", "cable-event-{}")]:
        digest = check(ROOT/"bin"/name)
        if len(sys.argv) > 1:
            actual = check(Path(sys.argv[1])/name)
            if digest != actual and name.endswith(".dex"):
                compare_dex(ROOT/"bin"/name, Path(sys.argv[1])/name)
            elif digest != actual:
                raise SystemExit(f"{name}: 重建文件与随包文件不一致 {actual} != {digest}")
        print(name, digest)
