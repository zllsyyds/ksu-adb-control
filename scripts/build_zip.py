#!/usr/bin/env python3
# SPDX-License-Identifier: MIT
"""读取 module.prop 和模块清单，在 dist 中生成安装包。仅正式版写入 packages。"""
import re
import stat
import zipfile
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
OUT_DIR = ROOT / "dist"
PACKAGES_DIR = ROOT / "packages"

# 需要打入模块 ZIP 的文件及权限（不需要把 README、.github 等仓库文件打进去）
FILES: dict[str, int] = {
    "files.sha256": 0o644,
    "bin/limits.sh": 0o644,
    "bin/modes.sh": 0o644,
    "bin/suite.sh": 0o644,
    "bin/plus.sh": 0o644,
    "webroot/suite.js": 0o644,
    "webroot/suite.css": 0o644,
    "module.prop": 0o644,
    "config.prop": 0o644,
    "customize.sh": 0o755,
    "service.sh": 0o755,
    "hotinstall.sh": 0o755,
    "uninstall.sh": 0o755,
    "bin/bridge.dex": 0o444,
    "bin/observer.dex": 0o444,
    "bin/AdbObserver.java": 0o644,
    "bin/cable-event.c": 0o644,
    "bin/common.sh": 0o644,
    "bin/policy.sh": 0o644,
    "bin/health.sh": 0o644,
    "bin/rules13.sh": 0o644,
    "bin/runtime13.sh": 0o644,
    "bin/integrity13.sh": 0o644,
    "bin/usb_watch.sh": 0o755,
    "bin/ctl.sh": 0o755,
    "bin/apply.sh": 0o755,
    "webroot/index.html": 0o644,
    "webroot/languages11.js": 0o644,
    "webroot/locales.js": 0o644,
    "webroot/locales13.js": 0o644,
    "webroot/controls-l10n.js": 0o644,
    "webroot/preferences.js": 0o644,
    "webroot/preferences.css": 0o644,
    "webroot/controls.js": 0o644,
    "webroot/controls.css": 0o644,
    "webroot/features13.js": 0o644,
    "webroot/features13.css": 0o644,
    "webroot/preferences13.js": 0o644,
    "action.sh": 0o755,
    "bin/cable-event-aarch64": 0o755,
    "bin/events-aarch64.so": 0o444,
    "bin/cable-event-armv7a": 0o755,
    "bin/events-armv7a.so": 0o444,
    "bin/cable-event-i686": 0o755,
    "bin/events-i686.so": 0o444,
    "bin/cable-event-x86_64": 0o755,
    "bin/events-x86_64.so": 0o444,
    "bin/cable-event-riscv64": 0o755,
    "bin/events-riscv64.so": 0o444,
}
HAS_EVENTS = True
ABIS = ("aarch64", "armv7a", "i686", "x86_64", "riscv64")
DIRS = ("bin/", "webroot/")


def read_version(module_prop: Path) -> str:
    """拒绝版本缺失和不合规范的文件名。"""
    match = re.search(r"^version=v(\d+\.\d+\.\d+(?:-(?:beta|rc)\.[1-9]\d*)?)$", module_prop.read_text(), re.M)
    if not match:
        raise ValueError("module.prop 版本格式有误")
    return match[1]


def build() -> Path:
    """在本地打包，保留已发布的正式包。"""
    # 打包前先做完整性检查，缺文件时尽早失败并指出具体文件名。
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
            info.create_system = 3
            info.compress_type = zipfile.ZIP_STORED
            info.external_attr = (stat.S_IFDIR | 0o755) << 16
            zf.writestr(info, b"")
        for name, mode in FILES.items():
            info = zipfile.ZipInfo(name)
            info.create_system = 3
            info.compress_type = zipfile.ZIP_DEFLATED
            info.external_attr = (stat.S_IFREG | mode) << 16
            zf.writestr(info, (ROOT / name).read_bytes())

    with zipfile.ZipFile(out) as archive:
        if archive.testzip() or set(archive.namelist()) != set(FILES).union(DIRS):
            raise ValueError("ZIP 校验失败")
        for name, mode in FILES.items():
            if stat.S_IMODE(archive.getinfo(name).external_attr >> 16) != mode:
                raise ValueError(f"权限有误 {name}")
    print(f"built {out} ({out.stat().st_size} bytes)")
    if "-" in version or version.startswith("0."):
        return out
    PACKAGES_DIR.mkdir(parents=True, exist_ok=True)
    pkg = PACKAGES_DIR / out.name
    data = out.read_bytes()
    if pkg.exists() and pkg.read_bytes() != data:
        raise ValueError("已有同名正式包，请核对版本号")
    pkg.write_bytes(data)
    (OUT_DIR / "disable_adb_inte.zip").write_bytes(data)
    return out


if __name__ == "__main__":
    build()
