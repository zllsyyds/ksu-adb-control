#!/usr/bin/env python3
"""按 KernelSU 模块规范打包 ZIP。

ZIP 根目录直接包含 module.prop、service.sh 等文件，不会多套一层文件夹。
脚本会保留可执行权限，便于 KernelSU 安装器与运行脚本直接使用。
"""

from __future__ import annotations

import os
import stat
import zipfile
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
OUT_DIR = ROOT / "dist"
PACKAGES_DIR = ROOT / "packages"

# 需要打入模块 ZIP 的文件及权限（不需要把 README、.github 等仓库文件打进去）
FILES: dict[str, int] = {
    "module.prop": 0o644,
    "config.prop": 0o644,
    "customize.sh": 0o755,
    "service.sh": 0o755,
    "hotinstall.sh": 0o755,
    "bin/common.sh": 0o644,
    "bin/usb_watch.sh": 0o755,
    "bin/ctl.sh": 0o755,
    "bin/apply.sh": 0o755,
    "webroot/index.html": 0o644,
    "webroot/locales.js": 0o644,
}

DIRS = ("bin/", "webroot/")


def read_version(module_prop: Path) -> str:
    for line in module_prop.read_text(encoding="utf-8").splitlines():
        if line.startswith("version="):
            return line.split("=", 1)[1].strip().lstrip("v")
    return "unknown"


def build() -> Path:
    for name in FILES:
        path = ROOT / name
        if not path.is_file():
            raise FileNotFoundError(f"缺少模块文件: {name}")

    OUT_DIR.mkdir(parents=True, exist_ok=True)
    version = read_version(ROOT / "module.prop")
    out = OUT_DIR / f"disable_adb_inte-v{version}.zip"

    with zipfile.ZipFile(out, "w", zipfile.ZIP_DEFLATED) as zf:
        for d in DIRS:
            info = zipfile.ZipInfo(d)
            info.compress_type = zipfile.ZIP_STORED
            info.external_attr = (stat.S_IFDIR | 0o755) << 16
            zf.writestr(info, b"")
        for name, mode in FILES.items():
            info = zipfile.ZipInfo(name)
            info.compress_type = zipfile.ZIP_DEFLATED
            info.external_attr = (stat.S_IFREG | mode) << 16
            zf.writestr(info, (ROOT / name).read_bytes())

    # 额外输出固定名称的 ZIP，便于下载/CI 上传
    alias = OUT_DIR / "disable_adb_inte.zip"
    alias.write_bytes(out.read_bytes())
    print(f"built {out} ({out.stat().st_size} bytes)")
    print(f"built {alias} ({alias.stat().st_size} bytes)")

    # 仓库内置下载源：保留当前版本包，供 WebUI 通过 raw/jsDelivr 下载
    PACKAGES_DIR.mkdir(parents=True, exist_ok=True)
    pkg = PACKAGES_DIR / out.name
    pkg.write_bytes(out.read_bytes())
    for old in PACKAGES_DIR.glob("disable_adb_inte-v*.zip"):
        if old.name != pkg.name:
            old.unlink()
    print(f"built {pkg} ({pkg.stat().st_size} bytes)")
    return out


if __name__ == "__main__":
    build()
