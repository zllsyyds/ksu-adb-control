#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 zllsyyds
# SPDX-License-Identifier: MIT
"""检查监听器的目标架构、入口、DEX 描述符及重编译结果，不执行 Android 文件。"""
import hashlib
import json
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
        keys = ((b"LPairCancel;", b"LPairQr;", b"LUnpairHost;", b"disablePairing", b"enablePairingByQrCode", b"unpairDevice")
                if path.name == "bridge.dex" else
                (b"LAdbObserver;", b"listen", b"main", b"registerContentObserver", b"adb_enabled"))
        for key in keys:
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


if __name__ == "__main__":
    ledger = json.loads((ROOT/'docs/android-build.json').read_text())
    files = [*(ROOT/'scripts/bridge').rglob('*.java'), ROOT/'bin/AdbObserver.java', ROOT/'bin/cable-event.c',
             *(ROOT/'scripts').glob('build_*.sh'), *(ROOT/'bin').glob('*.dex'),
             *(ROOT/'bin').glob('events-*.so'), *(ROOT/'bin').glob('cable-event-*')]
    hashes = {p.relative_to(ROOT).as_posix():hashlib.sha256(p.read_bytes()).hexdigest() for p in files}
    if hashes != ledger['sha256']:
        raise SystemExit('Android 构建输入或产物与 docs/android-build.json 不一致')
    for name in ["observer.dex", "bridge.dex"] + [pattern.format(arch) for arch in ARCH
                                    for pattern in ("events-{}.so", "cable-event-{}")]:
        digest = check(ROOT/"bin"/name)
        if len(sys.argv) > 1:
            actual = check(Path(sys.argv[1])/name)
            if digest != actual:
                raise SystemExit(f"{name}: 重建文件与随包文件不一致 {actual} != {digest}")
        print(name, digest)
